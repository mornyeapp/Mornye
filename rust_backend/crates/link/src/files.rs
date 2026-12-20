//! Song files the phone sends so the desktop can play them
//! (`PUT /mornye/v1/files/<name>`), kept in `<state_dir>/received/`. A body
//! streams into a part file that is renamed into place once complete, and
//! the folder is pruned after every upload so it stays bounded. An upload
//! that names its version goes on from the bytes it left ([`resumable`]).

use crate::types::{HttpResponse, json};
use bytes::Bytes;
use http::Method;
use http_body_util::BodyExt;
use hyper::body::{Body, Incoming};
use serde_json::json as object;
use sha2::{Digest, Sha256};
use std::collections::HashMap;
use std::fs;
use std::io;
use std::path::{Path, PathBuf};
use std::sync::{Arc, LazyLock, Mutex, PoisonError};
use std::time::{Duration, SystemTime, UNIX_EPOCH};
use tokio::io::AsyncWriteExt;
use tokio_util::sync::CancellationToken;

/// Folder under the state dir.
const RECEIVED_DIR: &str = "received";
/// The largest accepted file (413 beyond).
pub(crate) const MAX_UPLOAD: u64 = 2 << 30;
/// Total size of the completed files kept; the oldest go first.
const MAX_RECEIVED: u64 = 4 << 30;
/// Part files left behind by an interrupted upload are removed after this.
const STALE_PART: Duration = Duration::from_secs(60 * 60);
/// Extensions a received file may carry.
const EXTENSIONS: &[&str] = &[
    "flac", "mp3", "m4a", "mp4", "aac", "ogg", "oga", "opus", "wav", "aif", "aiff", "aifc", "wv",
    "ape", "dsf", "dff", "mka", "wma", "webm",
];
/// Ends the name of the part file an upload streams into.
const PART_SUFFIX: &str = ".part";

/// `<state_dir>/received` as an absolute path: where received files are
/// kept, reported to the app as `receivedDir`.
pub fn received_dir(state_dir: &Path) -> PathBuf {
    let dir = state_dir.join(RECEIVED_DIR);
    std::path::absolute(&dir).unwrap_or(dir)
}

/// Whether `name` is 32 lowercase hex digits, a dot and a known audio
/// extension, for example `0123456789abcdef0123456789abcdef.flac`.
pub(crate) fn valid_name(name: &str) -> bool {
    let Some((stem, extension)) = name.split_once('.') else {
        return false;
    };
    stem.len() == 32
        && stem
            .bytes()
            .all(|byte| matches!(byte, b'0'..=b'9' | b'a'..=b'f'))
        && EXTENSIONS.contains(&extension)
}

/// Why an upload was refused.
#[derive(Debug)]
pub(crate) enum ReceiveError {
    /// The body is larger than the limit.
    TooLarge,
    /// The body broke off or could not be read (a client disconnect).
    Unreadable,
    /// The file could not be written.
    Storage(io::Error),
}

/// Stores `body` as `dir/<name>` (at most [`MAX_UPLOAD`] bytes), then prunes
/// `dir`. Returns the bytes written.
pub(crate) async fn upload<B>(dir: &Path, name: &str, body: B) -> Result<u64, ReceiveError>
where
    B: Body<Data = Bytes> + Unpin,
{
    // The parts of a resumable upload of the same name would read as this one.
    remove_resumable_parts(dir, name, None).await;
    let written = receive(dir, name, body, MAX_UPLOAD).await?;
    prune_all(dir, name).await;
    Ok(written)
}

/// Prunes `dir` as [`prune`] and [`prune_resumable`] do, keeping `keep`.
async fn prune_all(dir: &Path, keep: &str) {
    let (dir, keep) = (dir.to_owned(), keep.to_owned());
    let _ = tokio::task::spawn_blocking(move || {
        prune(&dir, MAX_RECEIVED, STALE_PART, &keep);
        prune_resumable(&dir, MAX_RESUMABLE, STALE_RESUMABLE);
    })
    .await;
}

/// Streams `body` into a part file in `dir` and renames it to `dir/<name>`
/// once complete, replacing an earlier copy. Nothing is left behind when it
/// fails or is dropped half way.
pub(crate) async fn receive<B>(
    dir: &Path,
    name: &str,
    mut body: B,
    limit: u64,
) -> Result<u64, ReceiveError>
where
    B: Body<Data = Bytes> + Unpin,
{
    tokio::fs::create_dir_all(dir)
        .await
        .map_err(ReceiveError::Storage)?;
    let path = dir.join(format!(".{name}.{:016x}{PART_SUFFIX}", unique()));
    let mut file = tokio::fs::File::options()
        .write(true)
        .create_new(true)
        .open(&path)
        .await
        .map_err(ReceiveError::Storage)?;
    let part = PartFile { path, kept: false };
    let copied = async {
        let mut written = 0u64;
        while let Some(frame) = body.frame().await {
            let frame = frame.map_err(|_| ReceiveError::Unreadable)?;
            let Ok(data) = frame.into_data() else {
                continue;
            };
            written += data.len() as u64;
            if written > limit {
                return Err(ReceiveError::TooLarge);
            }
            file.write_all(&data).await.map_err(ReceiveError::Storage)?;
        }
        Ok(written)
    }
    .await;
    // Waits for writes still in flight, so the file is closed before it is
    // renamed or removed.
    let flushed = file.flush().await;
    drop(file);
    let written = copied?;
    flushed.map_err(ReceiveError::Storage)?;
    rename_into_place(&part.path, &dir.join(name))
        .await
        .map_err(ReceiveError::Storage)?;
    part.keep();
    Ok(written)
}

/// Renames `from` to `to`. The app streams a file to its player while it
/// arrives, and on Windows an open reader blocks the rename for a moment,
/// so it is retried briefly there.
async fn rename_into_place(from: &Path, to: &Path) -> io::Result<()> {
    let mut retries = if cfg!(windows) { 40 } else { 0 };
    loop {
        match tokio::fs::rename(from, to).await {
            Err(_) if retries > 0 => {
                retries -= 1;
                tokio::time::sleep(Duration::from_millis(50)).await;
            }
            result => return result,
        }
    }
}

/// Removes part files older than `stale_after`, then completed files,
/// oldest modification first, until those left total at most `max_bytes`.
/// `keep` (the file just received) counts toward the total but is never
/// removed. Other files are left alone.
pub(crate) fn prune(dir: &Path, max_bytes: u64, stale_after: Duration, keep: &str) {
    let Ok(entries) = fs::read_dir(dir) else {
        return;
    };
    let now = SystemTime::now();
    let mut total = 0u64;
    let mut files: Vec<(SystemTime, u64, PathBuf)> = Vec::new();
    for entry in entries.filter_map(Result::ok) {
        let Ok(metadata) = entry.metadata() else {
            continue;
        };
        let file_name = entry.file_name();
        let Some(name) = file_name.to_str().filter(|_| metadata.is_file()) else {
            continue;
        };
        let modified = metadata.modified().unwrap_or(now);
        if name.starts_with('.') && name.ends_with(PART_SUFFIX) {
            // Kept longer, by prune_resumable.
            if resumable_part_of(name).is_some() {
                continue;
            }
            if now
                .duration_since(modified)
                .is_ok_and(|age| age > stale_after)
            {
                let _ = fs::remove_file(entry.path());
            }
            continue;
        }
        if !valid_name(name) {
            continue;
        }
        total += metadata.len();
        if name != keep {
            files.push((modified, metadata.len(), entry.path()));
        }
    }
    files.sort();
    for (_, len, path) in files {
        if total <= max_bytes {
            break;
        }
        if fs::remove_file(path).is_ok() {
            total -= len;
        }
    }
}

/// A part file removed on drop unless kept.
struct PartFile {
    path: PathBuf,
    kept: bool,
}

impl PartFile {
    /// The part file was renamed into place: nothing to remove.
    fn keep(mut self) {
        self.kept = true;
    }
}

impl Drop for PartFile {
    fn drop(&mut self) {
        if !self.kept {
            let _ = fs::remove_file(&self.path);
        }
    }
}

/// A random value for part file names, else the time.
fn unique() -> u64 {
    getrandom::u64().unwrap_or_else(|_| {
        SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map_or(0, |elapsed| elapsed.as_nanos() as u64)
    })
}

// Resumable uploads (contract 13.10, host feature `upload.resume`).

/// Marks a resumable part file, `.<name>.r<32 hex>.part`; the hex is a digest
/// of the device, name, version and size, so the same upload finds it again.
const RESUMABLE_MARK: &str = ".r";
/// Resumable part files wait this long for their phone to come back.
const STALE_RESUMABLE: Duration = Duration::from_secs(3 * 24 * 60 * 60);
/// Total size of the resumable part files kept; the oldest go first.
const MAX_RESUMABLE: u64 = 2 << 30;
/// The longest version a phone may name.
const MAX_VERSION: usize = 64;

/// The upload a resumable request belongs to: the paired device sending it,
/// the version of the source the phone names, and its whole size.
pub(crate) struct Resume<'a> {
    pub(crate) device_id: &'a str,
    pub(crate) version: &'a str,
    pub(crate) size: u64,
}

/// Why a resumable upload was refused.
#[derive(Debug)]
pub(crate) enum ResumeError {
    /// It does not start at the bytes held, which it carries.
    Conflict(u64),
    /// Continued from bytes held, the whole file is not the one the phone
    /// named by its SHA-256; its part is gone.
    Mismatch,
    Receive(ReceiveError),
}

/// Whether a request for a received file names a version, which makes it a
/// resumable upload answered by [`resumable`].
pub(crate) fn names_a_version(query: Option<&str>) -> bool {
    query.is_some_and(|query| {
        url::form_urlencoded::parse(query.as_bytes()).any(|(key, _)| key == "version")
    })
}

/// `GET` or `PUT /mornye/v1/files/<name>?version=&size=[&offset=]` from the
/// paired `device_id`. GET answers `{"name","offset"}`: the bytes held of
/// that version. PUT sends the bytes from `offset` to the end and answers as
/// a whole upload does; 409 with the held `offset` when it starts elsewhere,
/// 507 `no_space` when the disk is full. A PUT from an `offset` above 0
/// carries `Repr-Digest` with the SHA-256 of the whole file and gets 422
/// `mismatch` when the joined file is another. A body that breaks off keeps
/// its bytes for the next request.
pub(crate) async fn resumable(
    dir: &Path,
    device_id: &str,
    name: &str,
    request: http::Request<Incoming>,
) -> HttpResponse {
    if !valid_name(name) {
        return refused("The name must be 32 lowercase hex digits and an audio extension");
    }
    let query: HashMap<String, String> =
        url::form_urlencoded::parse(request.uri().query().unwrap_or_default().as_bytes())
            .into_owned()
            .collect();
    let version = query.get("version").map_or("", String::as_str);
    let Some(size) = query
        .get("size")
        .and_then(|size| size.parse::<u64>().ok())
        .filter(|_| valid_version(version))
    else {
        return refused("A resumable upload names its version and size");
    };
    if size > MAX_UPLOAD {
        return json(413, &object!({"error": "too_large"}));
    }
    let resume = Resume {
        device_id,
        version,
        size,
    };
    if request.method() == Method::GET {
        let offset = held(dir, name, &resume).await;
        return json(200, &object!({"name": name, "offset": offset}));
    }
    if request.method() != Method::PUT {
        return json(405, &object!({"error": "method_not_allowed"}));
    }
    let Some(offset) = query
        .get("offset")
        .and_then(|offset| offset.parse::<u64>().ok())
        .filter(|offset| *offset <= size)
    else {
        return refused("A resumable upload names the offset it sends from");
    };
    let whole = repr_sha256(request.headers());
    if offset > 0 && whole.is_none() {
        return refused("A continued upload names the SHA-256 of the whole file");
    }
    let received = receive_resuming(
        dir,
        name,
        &resume,
        offset,
        whole.as_ref(),
        request.into_body(),
    )
    .await;
    prune_all(dir, name).await;
    match received {
        Ok(size) => json(200, &object!({"name": name, "size": size})),
        Err(error) => resumable_failure(error),
    }
}

fn refused(message: &str) -> HttpResponse {
    json(400, &object!({"error": "invalid", "message": message}))
}

/// Whether `error` is the disk being full.
pub(crate) fn is_full(error: &io::Error) -> bool {
    error.kind() == io::ErrorKind::StorageFull
}

/// The answer to an upload, resumable or not, that the full disk stopped.
pub(crate) fn no_space() -> HttpResponse {
    json(
        507,
        &object!({"error": "no_space", "message": "The computer has no room for the file"}),
    )
}

/// The answer to a resumable upload that failed.
fn resumable_failure(error: ResumeError) -> HttpResponse {
    match error {
        ResumeError::Conflict(held) => json(
            409,
            &object!({
                "error": "conflict",
                "message": "The upload does not start at the bytes held",
                "offset": held,
            }),
        ),
        ResumeError::Mismatch => json(
            422,
            &object!({
                "error": "mismatch",
                "message": "The file joined from the bytes held is not the phone's",
            }),
        ),
        ResumeError::Receive(ReceiveError::TooLarge) => json(413, &object!({"error": "too_large"})),
        ResumeError::Receive(ReceiveError::Unreadable) => refused("The body could not be read"),
        ResumeError::Receive(ReceiveError::Storage(error)) if is_full(&error) => no_space(),
        ResumeError::Receive(ReceiveError::Storage(error)) => json(
            500,
            &object!({"error": "internal", "message": format!("The file could not be saved: {error}")}),
        ),
    }
}

/// The SHA-256 a `Repr-Digest` header (RFC 9530) names.
fn repr_sha256(headers: &http::HeaderMap) -> Option<[u8; 32]> {
    use base64::Engine;
    headers
        .get_all("repr-digest")
        .iter()
        .filter_map(|value| value.to_str().ok())
        .flat_map(|value| value.split(','))
        .find_map(|item| {
            let (name, value) = item.split_once('=')?;
            if !name.trim().eq_ignore_ascii_case("sha-256") {
                return None;
            }
            let value = value.trim().strip_prefix(':')?.strip_suffix(':')?;
            base64::engine::general_purpose::STANDARD
                .decode(value)
                .ok()?
                .try_into()
                .ok()
        })
}

/// The SHA-256 of all of the file at `path`, read on a blocking thread.
async fn file_sha256(path: &Path) -> io::Result<[u8; 32]> {
    use std::io::Read;
    let path = path.to_owned();
    tokio::task::spawn_blocking(move || {
        let mut file = fs::File::open(path)?;
        let mut digest = Sha256::new();
        let mut buffer = vec![0; 256 * 1024];
        loop {
            let read = file.read(&mut buffer)?;
            if read == 0 {
                return Ok(digest.finalize().into());
            }
            digest.update(&buffer[..read]);
        }
    })
    .await
    .map_err(io::Error::other)?
}

/// A version is 1 to [`MAX_VERSION`] letters, digits, `.`, `_` or `-`.
fn valid_version(version: &str) -> bool {
    (1..=MAX_VERSION).contains(&version.len())
        && version
            .bytes()
            .all(|byte| byte.is_ascii_alphanumeric() || matches!(byte, b'.' | b'_' | b'-'))
}

/// The part file of the upload `resume` of `name`.
fn resumable_part(dir: &Path, name: &str, resume: &Resume<'_>) -> PathBuf {
    let mut digest = Sha256::new();
    for field in [resume.device_id, name, resume.version] {
        digest.update((field.len() as u64).to_be_bytes());
        digest.update(field.as_bytes());
    }
    digest.update(resume.size.to_be_bytes());
    let key: String = digest.finalize()[..16]
        .iter()
        .map(|byte| format!("{byte:02x}"))
        .collect();
    dir.join(format!(".{name}{RESUMABLE_MARK}{key}{PART_SUFFIX}"))
}

/// The received file name a resumable part file is of, else None.
fn resumable_part_of(file_name: &str) -> Option<&str> {
    let inner = file_name.strip_prefix('.')?.strip_suffix(PART_SUFFIX)?;
    let (name, key) = inner.rsplit_once(RESUMABLE_MARK)?;
    let hex = key
        .bytes()
        .all(|byte| matches!(byte, b'0'..=b'9' | b'a'..=b'f'));
    (key.len() == 32 && hex && valid_name(name)).then_some(name)
}

/// The bytes held of `name` for `resume`, 0 for none. A receive of it still
/// under way (its connection went quiet) is stopped first, and the parts of
/// other versions of `name` go.
pub(crate) async fn held(dir: &Path, name: &str, resume: &Resume<'_>) -> u64 {
    let path = resumable_part(dir, name, resume);
    let _claim = Claim::take(&path).await;
    remove_resumable_parts(dir, name, Some(&path)).await;
    held_len(&path, resume.size).await
}

/// The length of the part file `path`, removed when longer than `size`.
async fn held_len(path: &Path, size: u64) -> u64 {
    match tokio::fs::metadata(path).await {
        Ok(metadata) if metadata.len() <= size => metadata.len(),
        Ok(_) => {
            let _ = tokio::fs::remove_file(path).await;
            0
        }
        Err(_) => 0,
    }
}

/// Appends `body`, the bytes of `resume` from `offset` on, to its part file,
/// and renames it to `dir/<name>` once all `resume.size` bytes are there.
/// Continued from an `offset` above 0, the file must have the SHA-256
/// `whole`. A body that breaks off keeps what it wrote; a body too long, a
/// write that fails or another file removes the part.
pub(crate) async fn receive_resuming<B>(
    dir: &Path,
    name: &str,
    resume: &Resume<'_>,
    offset: u64,
    whole: Option<&[u8; 32]>,
    mut body: B,
) -> Result<u64, ResumeError>
where
    B: Body<Data = Bytes> + Unpin,
{
    let storage = |error| ResumeError::Receive(ReceiveError::Storage(error));
    tokio::fs::create_dir_all(dir).await.map_err(storage)?;
    let path = resumable_part(dir, name, resume);
    let claim = Claim::take(&path).await;
    if claim.stop.is_cancelled() {
        // A newer request for it came while this one waited.
        return Err(ResumeError::Receive(ReceiveError::Unreadable));
    }
    remove_resumable_parts(dir, name, Some(&path)).await;
    let held = held_len(&path, resume.size).await;
    if offset != held {
        return Err(ResumeError::Conflict(held));
    }
    let mut file = tokio::fs::File::options()
        .create(true)
        .append(true)
        .open(&path)
        .await
        .map_err(storage)?;
    let copied = async {
        let mut written = 0u64;
        loop {
            let frame = tokio::select! {
                frame = body.frame() => frame,
                () = claim.stop.cancelled() => return Err(ReceiveError::Unreadable),
            };
            let Some(frame) = frame else {
                return Ok(written);
            };
            let frame = frame.map_err(|_| ReceiveError::Unreadable)?;
            let Ok(data) = frame.into_data() else {
                continue;
            };
            written += data.len() as u64;
            if offset + written > resume.size {
                return Err(ReceiveError::TooLarge);
            }
            file.write_all(&data).await.map_err(ReceiveError::Storage)?;
        }
    }
    .await;
    // Waits for writes still in flight, so the file is closed before it is
    // renamed or removed.
    let flushed = file.flush().await;
    drop(file);
    let received = match (copied, flushed) {
        (Ok(written), Ok(())) if offset + written == resume.size => {
            // Bytes joined to others are proven whole before they count.
            let proven = offset == 0
                || match file_sha256(&path).await {
                    Ok(digest) => whole == Some(&digest),
                    Err(error) => {
                        let _ = tokio::fs::remove_file(&path).await;
                        return Err(ResumeError::Receive(ReceiveError::Storage(error)));
                    }
                };
            if !proven {
                let _ = tokio::fs::remove_file(&path).await;
                return Err(ResumeError::Mismatch);
            }
            rename_into_place(&path, &dir.join(name))
                .await
                .map(|()| resume.size)
                .map_err(ReceiveError::Storage)
        }
        // Ended short: what came stays for the next request.
        (Ok(_), Ok(())) => Err(ReceiveError::Unreadable),
        (Ok(_), Err(error)) => Err(ReceiveError::Storage(error)),
        (Err(error), _) => Err(error),
    };
    if matches!(
        received,
        Err(ReceiveError::TooLarge | ReceiveError::Storage(_))
    ) {
        let _ = tokio::fs::remove_file(&path).await;
    }
    received.map_err(ResumeError::Receive)
}

/// Removes the resumable parts of `name` but `keep` that no receive holds:
/// the bytes of another version, or of another device.
async fn remove_resumable_parts(dir: &Path, name: &str, keep: Option<&Path>) {
    let (dir, name, keep) = (dir.to_owned(), name.to_owned(), keep.map(Path::to_owned));
    let _ = tokio::task::spawn_blocking(move || {
        let Ok(entries) = fs::read_dir(&dir) else {
            return;
        };
        for entry in entries.filter_map(Result::ok) {
            let path = entry.path();
            let file_name = entry.file_name();
            if keep.as_deref() != Some(path.as_path())
                && file_name
                    .to_str()
                    .and_then(resumable_part_of)
                    .is_some_and(|of| of == name)
                && !Claim::held(&path)
            {
                let _ = fs::remove_file(path);
            }
        }
    })
    .await;
}

/// Removes resumable part files older than `stale_after`, then the oldest
/// once the newer ones fill `max_bytes`. Parts a receive holds stay.
pub(crate) fn prune_resumable(dir: &Path, max_bytes: u64, stale_after: Duration) {
    let Ok(entries) = fs::read_dir(dir) else {
        return;
    };
    let now = SystemTime::now();
    let mut parts: Vec<(SystemTime, u64, PathBuf)> = Vec::new();
    for entry in entries.filter_map(Result::ok) {
        let Ok(metadata) = entry.metadata() else {
            continue;
        };
        let file_name = entry.file_name();
        let path = entry.path();
        if !metadata.is_file()
            || file_name.to_str().and_then(resumable_part_of).is_none()
            || Claim::held(&path)
        {
            continue;
        }
        let modified = metadata.modified().unwrap_or(now);
        if now
            .duration_since(modified)
            .is_ok_and(|age| age > stale_after)
        {
            let _ = fs::remove_file(path);
        } else {
            parts.push((modified, metadata.len(), path));
        }
    }
    parts.sort_by_key(|part| std::cmp::Reverse(part.0));
    let mut total = 0u64;
    for (_, len, path) in parts {
        if total + len > max_bytes {
            let _ = fs::remove_file(path);
        } else {
            total += len;
        }
    }
}

/// Resumable receives under way, by part file.
static CLAIMS: LazyLock<Mutex<HashMap<PathBuf, Claimed>>> = LazyLock::new(Default::default);

struct Claimed {
    /// Requests that hold the part or wait for it.
    users: usize,
    stop: CancellationToken,
    free: Arc<tokio::sync::Mutex<()>>,
}

/// One request's hold on a resumable part file. A newer request for the
/// same part stops this one (its connection may have gone quiet without a
/// close) and waits for it to let go.
struct Claim {
    stop: CancellationToken,
    _free: tokio::sync::OwnedMutexGuard<()>,
    _user: User,
}

/// A request counted in [`CLAIMS`] from the moment it asks for a part,
/// until it drops, also while it still waits.
struct User(PathBuf);

impl Claim {
    async fn take(path: &Path) -> Self {
        let (user, stop, free) = {
            let mut claims = CLAIMS.lock().unwrap_or_else(PoisonError::into_inner);
            let claimed = claims.entry(path.to_owned()).or_insert_with(|| Claimed {
                users: 0,
                stop: CancellationToken::new(),
                free: Arc::default(),
            });
            claimed.stop.cancel();
            claimed.users += 1;
            claimed.stop = CancellationToken::new();
            (
                User(path.to_owned()),
                claimed.stop.clone(),
                claimed.free.clone(),
            )
        };
        Self {
            stop,
            _free: free.lock_owned().await,
            _user: user,
        }
    }

    /// Whether a request holds or waits for `path`.
    fn held(path: &Path) -> bool {
        CLAIMS
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
            .contains_key(path)
    }
}

impl Drop for User {
    fn drop(&mut self) {
        let mut claims = CLAIMS.lock().unwrap_or_else(PoisonError::into_inner);
        if let Some(claimed) = claims.get_mut(&self.0) {
            claimed.users -= 1;
            if claimed.users == 0 {
                claims.remove(&self.0);
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use futures_util::StreamExt;
    use http_body_util::{Full, StreamBody};
    use hyper::body::Frame;

    const NAME: &str = "0123456789abcdef0123456789abcdef.flac";

    fn names(dir: &Path) -> Vec<String> {
        let mut names: Vec<String> = fs::read_dir(dir)
            .map(|entries| {
                entries
                    .filter_map(Result::ok)
                    .map(|entry| entry.file_name().to_string_lossy().into_owned())
                    .collect()
            })
            .unwrap_or_default();
        names.sort();
        names
    }

    /// Writes `len` bytes to `dir/name`, modified `age` ago.
    fn aged(dir: &Path, name: &str, len: usize, age: Duration) {
        let path = dir.join(name);
        fs::write(&path, vec![0; len]).expect("write");
        fs::File::options()
            .write(true)
            .open(&path)
            .and_then(|file| file.set_modified(SystemTime::now() - age))
            .expect("set mtime");
    }

    #[test]
    fn names_are_hex_digests_with_an_audio_extension() {
        assert!(valid_name(NAME));
        assert!(valid_name("ffffffffffffffffffffffffffffffff.webm"));
        for name in [
            "0123456789ABCDEF0123456789abcdef.flac",
            "0123456789abcdef0123456789abcde.flac",
            "0123456789abcdef0123456789abcdef0.flac",
            "0123456789abcdef0123456789abcdef.FLAC",
            "0123456789abcdef0123456789abcdef.txt",
            "0123456789abcdef0123456789abcdef.flac.part",
            "0123456789abcdef0123456789abcdef",
            "../123456789abcdef0123456789abcdef.flac",
            "0123456789abcdef/123456789abcdef.flac",
            "",
        ] {
            assert!(!valid_name(name), "{name}");
        }
    }

    #[tokio::test]
    async fn receive_streams_into_place_and_replaces_an_earlier_copy() {
        let dir = tempfile::tempdir().expect("temp dir");
        let target = dir.path().join("received");
        let chunks: Vec<Result<Frame<Bytes>, io::Error>> = vec![
            Ok(Frame::data(Bytes::from_static(b"fLaC"))),
            Ok(Frame::data(Bytes::from_static(b" audio"))),
        ];
        let body = StreamBody::new(futures_util::stream::iter(chunks));
        let written = receive(&target, NAME, body, 100).await.expect("stored");
        assert_eq!(written, 10);
        assert_eq!(fs::read(target.join(NAME)).expect("file"), b"fLaC audio");
        let again = receive(&target, NAME, Full::new(Bytes::from_static(b"new")), 100)
            .await
            .expect("stored");
        assert_eq!(again, 3);
        assert_eq!(fs::read(target.join(NAME)).expect("file"), b"new");
        assert_eq!(names(&target), [NAME]);
    }

    #[tokio::test]
    async fn failed_receives_leave_no_part_file() {
        let dir = tempfile::tempdir().expect("temp dir");
        let large = receive(dir.path(), NAME, Full::new(Bytes::from(vec![1; 11])), 10).await;
        assert!(matches!(large, Err(ReceiveError::TooLarge)), "{large:?}");
        let chunks: Vec<Result<Frame<Bytes>, io::Error>> = vec![
            Ok(Frame::data(Bytes::from_static(b"partial"))),
            Err(io::Error::from(io::ErrorKind::ConnectionReset)),
        ];
        let broken = receive(
            dir.path(),
            NAME,
            StreamBody::new(futures_util::stream::iter(chunks)),
            100,
        )
        .await;
        assert!(
            matches!(broken, Err(ReceiveError::Unreadable)),
            "{broken:?}"
        );
        assert!(names(dir.path()).is_empty(), "{:?}", names(dir.path()));
    }

    #[test]
    fn prune_keeps_the_newest_files_within_the_limit() {
        let dir = tempfile::tempdir().expect("temp dir");
        let hour = Duration::from_secs(60 * 60);
        let file = |digit: char| format!("{}.flac", digit.to_string().repeat(32));
        aged(dir.path(), &file('1'), 40, Duration::from_secs(500));
        aged(dir.path(), &file('2'), 40, Duration::from_secs(400));
        aged(dir.path(), &file('3'), 40, Duration::from_secs(300));
        aged(dir.path(), &file('4'), 40, Duration::from_secs(200));
        // The file just received is the oldest here, yet it stays.
        aged(dir.path(), &file('0'), 40, Duration::from_secs(900));
        aged(dir.path(), &format!(".{}.1.part", file('5')), 40, hour * 2);
        aged(
            dir.path(),
            &format!(".{}.2.part", file('6')),
            40,
            Duration::ZERO,
        );
        aged(dir.path(), "notes.txt", 1000, hour * 2);
        prune(dir.path(), 120, hour, &file('0'));
        assert_eq!(
            names(dir.path()),
            [
                format!(".{}.2.part", file('6')),
                file('0'),
                file('3'),
                file('4'),
                "notes.txt".to_owned(),
            ]
        );
        prune(dir.path(), 1000, hour, &file('0'));
        assert_eq!(names(dir.path()).len(), 5, "within the limit");
    }

    fn upload(version: &str, size: u64) -> Resume<'_> {
        Resume {
            device_id: "phone-1",
            version,
            size,
        }
    }

    /// Sends `bytes`, then breaks off as a dropped connection does.
    fn broken(
        bytes: &[u8],
    ) -> StreamBody<impl futures_util::Stream<Item = io::Result<Frame<Bytes>>>> {
        StreamBody::new(futures_util::stream::iter(vec![
            Ok(Frame::data(Bytes::copy_from_slice(bytes))),
            Err(io::Error::from(io::ErrorKind::ConnectionReset)),
        ]))
    }

    fn sha256(bytes: &[u8]) -> [u8; 32] {
        Sha256::digest(bytes).into()
    }

    #[tokio::test]
    async fn a_resumed_upload_receives_only_the_rest() {
        let dir = tempfile::tempdir().expect("temp dir");
        let source: Vec<u8> = (0..150u8).collect();
        let v1 = upload("v1", 150);
        assert_eq!(held(dir.path(), NAME, &v1).await, 0);
        let first = receive_resuming(dir.path(), NAME, &v1, 0, None, broken(&source[..120])).await;
        assert!(
            matches!(first, Err(ResumeError::Receive(ReceiveError::Unreadable))),
            "{first:?}"
        );
        assert_eq!(held(dir.path(), NAME, &v1).await, 120);
        // The second body is the last 30 bytes alone.
        let rest = Full::new(Bytes::copy_from_slice(&source[120..]));
        let size = receive_resuming(dir.path(), NAME, &v1, 120, Some(&sha256(&source)), rest)
            .await
            .expect("stored");
        assert_eq!(size, 150);
        assert_eq!(fs::read(dir.path().join(NAME)).expect("file"), source);
        assert_eq!(names(dir.path()), [NAME], "no part file left");
    }

    #[tokio::test]
    async fn a_continued_upload_is_kept_only_as_the_file_the_phone_has() {
        let dir = tempfile::tempdir().expect("temp dir");
        let source: Vec<u8> = (0..150u8).collect();
        let v1 = upload("v1", 150);
        let _ = receive_resuming(dir.path(), NAME, &v1, 0, None, broken(&source[..120])).await;
        // Bytes held of another file under the same version, as a tag edit
        // that keeps the size and time leaves them.
        let part = resumable_part(dir.path(), NAME, &v1);
        let mut other = fs::read(&part).expect("part");
        other[0] ^= 1;
        fs::write(&part, other).expect("write");
        let rest = || Full::new(Bytes::copy_from_slice(&source[120..]));
        let joined =
            receive_resuming(dir.path(), NAME, &v1, 120, Some(&sha256(&source)), rest()).await;
        assert!(matches!(joined, Err(ResumeError::Mismatch)), "{joined:?}");
        assert!(names(dir.path()).is_empty(), "{:?}", names(dir.path()));
        let answer = resumable_failure(ResumeError::Mismatch);
        assert_eq!(answer.status(), 422);

        // No digest at all proves nothing either.
        let _ = receive_resuming(dir.path(), NAME, &v1, 0, None, broken(&source[..120])).await;
        let unproven = receive_resuming(dir.path(), NAME, &v1, 120, None, rest()).await;
        assert!(
            matches!(unproven, Err(ResumeError::Mismatch)),
            "{unproven:?}"
        );
        // A file sent whole needs none.
        let whole = Full::new(Bytes::copy_from_slice(&source));
        let size = receive_resuming(dir.path(), NAME, &v1, 0, None, whole)
            .await
            .expect("stored");
        assert_eq!(size, 150);
    }

    #[test]
    fn a_digest_is_read_from_repr_digest() {
        use base64::Engine;
        let digest = sha256(b"fLaC");
        let encoded = base64::engine::general_purpose::STANDARD.encode(digest);
        let mut headers = http::HeaderMap::new();
        assert_eq!(repr_sha256(&headers), None);
        headers.insert(
            "repr-digest",
            format!("sha-512=:AAAA:, SHA-256=:{encoded}:")
                .parse()
                .expect("header"),
        );
        assert_eq!(repr_sha256(&headers), Some(digest));
        headers.insert("repr-digest", "sha-256=:AAAA:".parse().expect("header"));
        assert_eq!(repr_sha256(&headers), None);
    }

    #[tokio::test]
    async fn a_request_that_goes_while_it_waits_for_a_part_leaves_no_claim() {
        let dir = tempfile::tempdir().expect("temp dir");
        let path = resumable_part(dir.path(), NAME, &upload("v1", 10));
        let first = Claim::take(&path).await;
        // The second request's connection closes while it waits.
        let waited = tokio::time::timeout(Duration::from_millis(20), Claim::take(&path)).await;
        assert!(waited.is_err(), "it should still wait");
        assert!(first.stop.is_cancelled(), "the newer request stops it");
        assert!(Claim::held(&path), "still written by the first");
        drop(first);
        assert!(!Claim::held(&path), "the part escapes no cleanup");
        // A third goes on at once.
        let third = Claim::take(&path).await;
        assert!(!third.stop.is_cancelled());
        drop(third);
        assert!(!Claim::held(&path));
    }

    #[tokio::test]
    async fn another_device_version_or_size_starts_over() {
        let dir = tempfile::tempdir().expect("temp dir");
        let v1 = upload("v1", 10);
        let others = [
            Resume {
                device_id: "phone-2",
                version: "v1",
                size: 10,
            },
            upload("v2", 10),
            upload("v1", 12),
        ];
        for other in &others {
            let _ = receive_resuming(dir.path(), NAME, &v1, 0, None, broken(b"fLaC ")).await;
            assert_eq!(held(dir.path(), NAME, &v1).await, 5);
            assert_eq!(held(dir.path(), NAME, other).await, 0);
            // The bytes of the other upload of the name went.
            assert_eq!(held(dir.path(), NAME, &v1).await, 0);
        }
        assert!(names(dir.path()).is_empty(), "{:?}", names(dir.path()));
    }

    #[tokio::test]
    async fn an_upload_from_another_offset_is_refused_with_the_bytes_held() {
        let dir = tempfile::tempdir().expect("temp dir");
        let v1 = upload("v1", 10);
        let _ = receive_resuming(dir.path(), NAME, &v1, 0, None, broken(b"fLaC ")).await;
        for offset in [0, 3, 7] {
            let body = Full::new(Bytes::from(vec![1; 10 - offset as usize]));
            let refused = receive_resuming(dir.path(), NAME, &v1, offset, None, body).await;
            assert!(
                matches!(refused, Err(ResumeError::Conflict(5))),
                "{refused:?}"
            );
        }
        assert_eq!(held(dir.path(), NAME, &v1).await, 5);
    }

    #[tokio::test]
    async fn a_body_too_long_drops_its_part() {
        let dir = tempfile::tempdir().expect("temp dir");
        let v1 = upload("v1", 10);
        let long = Full::new(Bytes::from(vec![1; 11]));
        let refused = receive_resuming(dir.path(), NAME, &v1, 0, None, long).await;
        assert!(
            matches!(refused, Err(ResumeError::Receive(ReceiveError::TooLarge))),
            "{refused:?}"
        );
        assert!(names(dir.path()).is_empty(), "{:?}", names(dir.path()));
    }

    #[tokio::test]
    async fn a_new_request_takes_over_one_that_went_quiet() {
        let dir = tempfile::tempdir().expect("temp dir");
        let v1 = upload("v1", 10);
        // Four bytes, then nothing: the phone's network went away silently.
        let quiet = StreamBody::new(
            futures_util::stream::iter([Ok::<_, io::Error>(Frame::data(Bytes::from_static(
                b"fLaC",
            )))])
            .chain(futures_util::stream::pending()),
        );
        let target = dir.path().to_owned();
        let first = tokio::spawn(async move {
            receive_resuming(&target, NAME, &upload("v1", 10), 0, None, quiet).await
        });
        let part = resumable_part(dir.path(), NAME, &v1);
        for _ in 0..400 {
            if fs::metadata(&part).is_ok_and(|metadata| metadata.len() == 4) {
                break;
            }
            tokio::time::sleep(Duration::from_millis(5)).await;
        }
        assert_eq!(held(dir.path(), NAME, &v1).await, 4);
        let first = first.await.expect("task");
        assert!(
            matches!(first, Err(ResumeError::Receive(ReceiveError::Unreadable))),
            "{first:?}"
        );
        let rest = Full::new(Bytes::from_static(b" audio"));
        let size = receive_resuming(dir.path(), NAME, &v1, 4, Some(&sha256(b"fLaC audio")), rest)
            .await
            .expect("stored");
        assert_eq!(size, 10);
        assert_eq!(
            fs::read(dir.path().join(NAME)).expect("file"),
            b"fLaC audio"
        );
    }

    #[tokio::test]
    async fn a_full_disk_answers_no_space() {
        let full = io::Error::from(io::ErrorKind::StorageFull);
        let response = resumable_failure(ResumeError::Receive(ReceiveError::Storage(full)));
        assert_eq!(response.status(), 507);
        let body = response
            .into_body()
            .collect()
            .await
            .expect("body")
            .to_bytes();
        let answer: serde_json::Value = serde_json::from_slice(&body).expect("JSON");
        assert_eq!(answer["error"], "no_space");
        let other = io::Error::other("broken");
        assert!(!is_full(&other));
        let response = resumable_failure(ResumeError::Receive(ReceiveError::Storage(other)));
        assert_eq!(response.status(), 500);
        // A plain upload answers the same.
        assert!(is_full(&io::Error::from(io::ErrorKind::StorageFull)));
        assert_eq!(no_space().status(), 507);
    }

    #[test]
    fn resumable_parts_wait_days_and_keep_to_their_own_limit() {
        let dir = tempfile::tempdir().expect("temp dir");
        let hour = Duration::from_secs(60 * 60);
        let part = |digit: char| {
            format!(
                ".{}.flac{RESUMABLE_MARK}{}{PART_SUFFIX}",
                digit.to_string().repeat(32),
                "a".repeat(32)
            )
        };
        let plain = format!(".{NAME}.0123456789abcdef{PART_SUFFIX}");
        aged(dir.path(), &part('1'), 40, hour * 24 * 4);
        aged(dir.path(), &part('2'), 40, hour * 30);
        aged(dir.path(), &part('3'), 40, hour * 2);
        aged(dir.path(), &part('4'), 40, hour);
        aged(dir.path(), &plain, 40, hour * 2);
        assert_eq!(resumable_part_of(&part('1')), Some(&part('1')[1..38]));
        assert_eq!(resumable_part_of(&plain), None);
        // The hour that ends a plain part leaves resumable ones be.
        prune(dir.path(), 1000, hour, NAME);
        assert_eq!(names(dir.path()).len(), 4);
        prune_resumable(dir.path(), 80, STALE_RESUMABLE);
        assert_eq!(names(dir.path()), [part('3'), part('4')]);
    }

    #[test]
    fn only_a_query_with_a_version_is_resumable() {
        assert!(names_a_version(Some("version=v1&size=10")));
        assert!(names_a_version(Some("size=10&version=")));
        assert!(!names_a_version(Some("size=10")));
        assert!(!names_a_version(None));
        assert!(valid_version("5f3-18c2e4b1a00"));
        for version in ["", "a b", "../x", &"v".repeat(65)] {
            assert!(!valid_version(version), "{version}");
        }
    }
}
