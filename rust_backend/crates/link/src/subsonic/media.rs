//! `stream` and `download`: the original file with single-range support, or
//! an ffmpeg transcode: a cached copy ([`cache`]) that seeks like a file, or
//! for a `timeOffset` a live pipe sent as a chunked body.

#[cfg(feature = "transcode")]
pub(super) mod cache;

/// Clears what an earlier run left in the transcode cache: half written
/// copies, copies over the limits, or all of them when ffmpeg is not set.
pub(crate) fn clean_transcode_cache(config: &crate::types::LinkConfig) {
    #[cfg(feature = "transcode")]
    let dir = config.temp_dir.join(cache::CACHE_DIR);
    #[cfg(feature = "transcode")]
    if config.ffmpeg_path.is_some() {
        cache::trim(&dir, cache::KEEP, cache::MAX_BYTES);
        return;
    }
    #[cfg(not(feature = "transcode"))]
    let dir = config.temp_dir.join("link-transcodes");
    let _ = std::fs::remove_dir_all(dir);
}

#[cfg(feature = "transcode")]
use super::number;
use super::objects::content_type;
use super::{Failure, required};
use crate::catalog::{Catalog, Song};
use crate::source::{self, Lease, OpenError, Readable};
use crate::types::{Body, HttpResponse, Shared, SubsonicRequest, full};
use bytes::Bytes;
#[cfg(not(feature = "transcode"))]
use futures_util::TryStreamExt;
#[cfg(feature = "transcode")]
use futures_util::{Stream, StreamExt, TryStreamExt};
use http::header::{
    ACCEPT_RANGES, CONTENT_DISPOSITION, CONTENT_LENGTH, CONTENT_RANGE, CONTENT_TYPE, ETAG,
    HeaderName, IF_RANGE, RANGE,
};
use http::{HeaderMap, Response};
use http_body_util::{BodyExt, StreamBody};
use hyper::body::Frame;
use std::collections::VecDeque;
#[cfg(any(feature = "transcode", test))]
use std::ffi::{OsStr, OsString};
use std::io::SeekFrom;
use std::path::{Path, PathBuf};
use std::pin::Pin;
#[cfg(feature = "transcode")]
use std::process::Stdio;
use std::sync::{Arc, Mutex, PoisonError};
use std::task::{Context, Poll};
#[cfg(feature = "transcode")]
use std::time::Duration;
use tokio::io::{AsyncRead, AsyncReadExt, AsyncSeekExt, ReadBuf};
#[cfg(feature = "transcode")]
use tokio::process::{Child, ChildStdout, Command};
use tokio::sync::{Semaphore, watch};
use tokio_util::io::ReaderStream;

/// Read size for file and transcode bodies.
const CHUNK: usize = 64 * 1024;
/// How long ffmpeg may take to produce its first bytes before the request
/// fails (live pipe) or gets the estimated length (cached copy).
#[cfg(feature = "transcode")]
const FIRST_CHUNK_TIMEOUT: Duration = Duration::from_secs(20);
/// Above this a `.m4a` or `.mp4` is not AAC (ALAC runs far higher), so it
/// is not sent as is for `format=aac`.
#[cfg(any(feature = "transcode", test))]
const LOSSY_CEILING_KBPS: u32 = 512;

pub(super) async fn stream(
    shared: &Shared,
    catalog: &Catalog,
    request: &SubsonicRequest,
) -> Result<HttpResponse, Failure> {
    let song = song(catalog, request)?;
    #[cfg(feature = "transcode")]
    {
        let plan = plan(
            song,
            request.param("format"),
            number::<u32>(request, "maxBitRate"),
            number::<f64>(request, "timeOffset"),
        );
        // ffmpeg opens the path itself, which it cannot do for a lent file.
        if let (Some(plan), Some(ffmpeg)) = (plan, &shared.config.ffmpeg_path)
            && !source::needs_app(&song.path)
        {
            // A client seeking by time gets a live transcode from there. A
            // failure is an error: the client was promised another codec.
            return if plan.offset_secs.is_some() {
                transcode(ffmpeg, &song.path, &plan)
                    .await
                    .ok_or_else(transcode_failed)
            } else {
                cache::serve(shared, ffmpeg, song, &plan, &request.headers).await
            };
        }
    }
    file_response(
        shared,
        &song.path,
        content_type(&song.suffix),
        &request.headers,
        Vec::new(),
    )
    .await
}

pub(super) async fn download(
    shared: &Shared,
    catalog: &Catalog,
    request: &SubsonicRequest,
) -> Result<HttpResponse, Failure> {
    let song = song(catalog, request)?;
    let name = source::file_name(&song.path, &song.title, &song.suffix);
    let disposition = format!("attachment; filename*=UTF-8''{}", percent_encode(&name));
    // Versioned, so a download that broke off resumes only the same file.
    respond(
        shared,
        &song.path,
        content_type(&song.suffix),
        &request.headers,
        vec![(CONTENT_DISPOSITION, disposition)],
        true,
    )
    .await
}

fn song<'a>(catalog: &'a Catalog, request: &SubsonicRequest) -> Result<&'a Song, Failure> {
    let id = required(request, "id")?;
    catalog
        .song(id)
        .ok_or_else(|| Failure::not_found("Song").with_status(404))
}

/// Serves `path` ([`source::open`]) with `Range` support; a lent file's lease
/// lasts as long as the body. A missing file answers error 70 with HTTP 404,
/// one the app could not lend in time HTTP 503.
pub(super) async fn file_response(
    shared: &Shared,
    path: &Path,
    content_type: &str,
    headers: &HeaderMap,
    extra: Vec<(HeaderName, String)>,
) -> Result<HttpResponse, Failure> {
    respond(shared, path, content_type, headers, extra, false).await
}

/// [`file_response`]; `versioned` adds a strong `ETag` for this version of
/// the file ([`file_etag`]) and honours `If-Range` (contract 13.9): a range
/// asked of another version gets the whole file.
async fn respond(
    shared: &Shared,
    path: &Path,
    content_type: &str,
    headers: &HeaderMap,
    extra: Vec<(HeaderName, String)>,
    versioned: bool,
) -> Result<HttpResponse, Failure> {
    let missing = || Failure::not_found("File").with_status(404);
    let Readable {
        mut file,
        metadata,
        mut lease,
    } = source::open(shared, path)
        .await
        .map_err(|error| match error {
            OpenError::Missing => missing(),
            OpenError::Busy => {
                Failure::new(super::code::GENERIC, "Too many files are open").with_status(503)
            }
        })?;
    let len = metadata.len();
    let etag = if versioned {
        file_etag(&metadata)
    } else {
        None
    };
    let range = headers
        .get(RANGE)
        .and_then(|value| value.to_str().ok())
        .map_or(ByteRange::Full, |value| parse_range(value, len));
    let range = if versioned && !if_range_holds(headers, etag.as_deref()) {
        ByteRange::Full
    } else {
        range
    };
    let mut builder = Response::builder()
        .header(CONTENT_TYPE, content_type)
        .header(ACCEPT_RANGES, "bytes");
    if let Some(etag) = &etag {
        builder = builder.header(ETAG, etag);
    }
    for (name, value) in extra {
        builder = builder.header(name, value);
    }
    let response = match range {
        ByteRange::Full => builder
            .status(200)
            .header(CONTENT_LENGTH, len)
            .body(reader_body(file, lease)),
        ByteRange::Partial(start, end) => {
            // Only the phone's proof request asks (contract 13.9), so the
            // range of a resumed download goes out at once.
            if let Some(etag) = etag.as_deref().filter(|_| versioned)
                && wants_sha256(headers)
            {
                // The server reads its own descriptor: the app's lease, which
                // playback needs too, is not held through the hash.
                drop(lease.take());
                if let Some(digest) = whole_sha256(path, etag, &metadata, &file).await {
                    builder = builder.header(REPR_DIGEST, digest);
                }
            }
            file.seek(SeekFrom::Start(start))
                .await
                .map_err(|_| missing())?;
            builder
                .status(206)
                .header(CONTENT_LENGTH, end - start + 1)
                .header(CONTENT_RANGE, format!("bytes {start}-{end}/{len}"))
                .body(reader_body(file.take(end - start + 1), lease))
        }
        ByteRange::Unsatisfiable => builder
            .status(416)
            .header(CONTENT_RANGE, format!("bytes */{len}"))
            .body(full(Bytes::new())),
    };
    response.map_err(|error| Failure::new(super::code::GENERIC, error.to_string()))
}

/// A strong validator for this version of a file: its size and modification
/// time. None when the system gives no modification time, or gives 0 as some
/// document providers do, as then every version reads the same.
pub(super) fn file_etag(metadata: &std::fs::Metadata) -> Option<String> {
    let modified = metadata
        .modified()
        .ok()?
        .duration_since(std::time::UNIX_EPOCH)
        .ok()?
        .as_nanos();
    if modified == 0 {
        return None;
    }
    Some(format!("\"{:x}-{modified:x}\"", metadata.len()))
}

/// `Repr-Digest` (RFC 9530): the digest of the whole file, whatever range
/// the answer carries.
const REPR_DIGEST: HeaderName = HeaderName::from_static("repr-digest");

/// Whether `Want-Repr-Digest` asks for SHA-256.
fn wants_sha256(headers: &HeaderMap) -> bool {
    headers
        .get_all("want-repr-digest")
        .iter()
        .filter_map(|value| value.to_str().ok())
        .flat_map(|value| value.split(','))
        .any(|item| {
            let (name, weight) = item.split_once('=').unwrap_or((item, "1"));
            name.trim().eq_ignore_ascii_case("sha-256") && weight.trim() != "0"
        })
}

/// What a rewrite of a file cannot keep, where the system tells it: its
/// device, inode and change time.
type Identity = (u64, u64, i64, i64);

#[cfg(unix)]
fn file_identity(metadata: &std::fs::Metadata) -> Option<Identity> {
    use std::os::unix::fs::MetadataExt;
    let changed = (metadata.ctime(), metadata.ctime_nsec());
    (changed != (0, 0)).then_some((metadata.dev(), metadata.ino(), changed.0, changed.1))
}

#[cfg(not(unix))]
fn file_identity(_: &std::fs::Metadata) -> Option<Identity> {
    None
}

/// One version of a file: its path, `ETag` and [`Identity`].
#[derive(Clone, PartialEq, Eq)]
struct Version {
    path: PathBuf,
    etag: String,
    identity: Option<Identity>,
}

impl Version {
    fn of(path: &Path, metadata: &std::fs::Metadata) -> Option<Self> {
        Some(Self {
            path: path.to_owned(),
            etag: file_etag(metadata)?,
            identity: file_identity(metadata),
        })
    }
}

/// Set once a digest under way ends: `Some(None)` when it failed or stopped.
type DigestTell = Arc<watch::Sender<Option<Option<String>>>>;

/// Digests of whole files by [`Version`], only those with an identity:
/// done (newest last, at most [`DIGESTS_KEPT`]) and under way.
struct Digests {
    done: VecDeque<(Version, String)>,
    running: Vec<(Version, DigestTell)>,
}

static DIGESTS: Mutex<Digests> = Mutex::new(Digests {
    done: VecDeque::new(),
    running: Vec::new(),
});
const DIGESTS_KEPT: usize = 64;
/// Files hashed at once; the others wait their turn.
static HASHING: Semaphore = Semaphore::const_new(2);

fn lock_digests() -> std::sync::MutexGuard<'static, Digests> {
    DIGESTS.lock().unwrap_or_else(PoisonError::into_inner)
}

/// The `Repr-Digest` value of all of the file at `path` in version `etag`
/// (opened with `metadata`), read from `file`. It is computed on a blocking
/// thread, at most [`HASHING`] at once, and stops once no request waits
/// for it. A file with an identity has it remembered for the next try.
async fn whole_sha256(
    path: &Path,
    etag: &str,
    metadata: &std::fs::Metadata,
    file: &tokio::fs::File,
) -> Option<String> {
    let version = Version::of(path, metadata).filter(|version| version.etag == etag)?;
    // The clone shares the offset; the caller seeks after this returns.
    let clone = file.try_clone().await.ok()?.into_std().await;
    let mut ready = {
        let mut digests = lock_digests();
        let cached = version.identity.is_some();
        if cached && let Some((_, digest)) = digests.done.iter().find(|(v, _)| *v == version) {
            return Some(digest.clone());
        }
        let running = digests
            .running
            .iter()
            .find(|(v, _)| cached && *v == version);
        if let Some((_, tell)) = running {
            tell.subscribe()
        } else {
            let (tell, ready) = watch::channel(None);
            let tell = Arc::new(tell);
            if cached {
                digests.running.push((version.clone(), Arc::clone(&tell)));
            }
            tokio::spawn(async move {
                let digest = hash(&tell, &version, clone).await;
                let mut digests = lock_digests();
                digests
                    .running
                    .retain(|(_, other)| !Arc::ptr_eq(other, &tell));
                if let Some(digest) = digest.as_ref().filter(|_| cached) {
                    digests.done.push_back((version, digest.clone()));
                    while digests.done.len() > DIGESTS_KEPT {
                        digests.done.pop_front();
                    }
                }
                drop(digests);
                let _ = tell.send(Some(digest));
            });
            ready
        }
    };
    ready
        .wait_for(Option::is_some)
        .await
        .ok()
        .and_then(|digest| digest.clone().flatten())
}

/// Whether a request still waits for `tell`'s digest. Once none does, it is
/// no longer found, so no request joins a hash that is stopping.
fn wanted(tell: &DigestTell) -> bool {
    if tell.receiver_count() > 0 {
        return true;
    }
    let mut digests = lock_digests();
    let wanted = tell.receiver_count() > 0;
    if !wanted {
        digests
            .running
            .retain(|(_, other)| !Arc::ptr_eq(other, tell));
    }
    wanted
}

/// [`sha256_of`] in its turn, while wanted.
async fn hash(tell: &DigestTell, version: &Version, file: std::fs::File) -> Option<String> {
    let _turn = loop {
        tokio::select! {
            turn = HASHING.acquire() => break turn.ok()?,
            () = tell.closed() => {
                if !wanted(tell) {
                    return None;
                }
            }
        }
    };
    let (tell, version) = (Arc::clone(tell), version.clone());
    tokio::task::spawn_blocking(move || sha256_of(file, &version, || wanted(&tell)))
        .await
        .ok()
        .and_then(Result::ok)
        .flatten()
}

/// `sha-256=:<base64>:` of all of `file`, read from its start, if it is
/// still `version` once read and `wanted` held throughout.
fn sha256_of(
    mut file: std::fs::File,
    version: &Version,
    wanted: impl Fn() -> bool,
) -> std::io::Result<Option<String>> {
    use base64::Engine;
    use sha2::Digest;
    use std::io::{Read, Seek};
    #[cfg(test)]
    test_hashing::start(&version.path);
    file.seek(SeekFrom::Start(0))?;
    let mut hasher = sha2::Sha256::new();
    let mut buffer = vec![0; CHUNK];
    loop {
        if !wanted() {
            return Ok(None);
        }
        let read = file.read(&mut buffer)?;
        if read == 0 {
            break;
        }
        hasher.update(&buffer[..read]);
    }
    // Rewritten in place meanwhile: the bytes read are of no one version.
    if Version::of(&version.path, &file.metadata()?).as_ref() != Some(version) {
        return Ok(None);
    }
    let digest = base64::engine::general_purpose::STANDARD.encode(hasher.finalize());
    Ok(Some(format!("sha-256=:{digest}:")))
}

/// Lets a test hold the hash of a path at its start and see which began.
#[cfg(test)]
pub(super) mod test_hashing {
    use std::path::{Path, PathBuf};
    use std::sync::{Mutex, MutexGuard, PoisonError};

    /// Paths whose hash waits at its start while listed, and whose began.
    static HELD: Mutex<Vec<PathBuf>> = Mutex::new(Vec::new());
    static BEGUN: Mutex<Vec<PathBuf>> = Mutex::new(Vec::new());

    fn lock(paths: &'static Mutex<Vec<PathBuf>>) -> MutexGuard<'static, Vec<PathBuf>> {
        paths.lock().unwrap_or_else(PoisonError::into_inner)
    }

    pub(in crate::subsonic) fn begun(path: &Path) -> usize {
        lock(&BEGUN).iter().filter(|p| *p == path).count()
    }

    /// Holds the hash of a path at its start until dropped, a failing
    /// test's too.
    pub(in crate::subsonic) struct Hold(PathBuf);

    impl Hold {
        pub(in crate::subsonic) fn new(path: &Path) -> Self {
            lock(&HELD).push(path.to_owned());
            Self(path.to_owned())
        }
    }

    impl Drop for Hold {
        fn drop(&mut self) {
            lock(&HELD).retain(|p| *p != self.0);
        }
    }

    /// Notes a hash beginning and holds it while its path is listed.
    pub(super) fn start(path: &Path) {
        lock(&BEGUN).push(path.to_owned());
        while lock(&HELD).iter().any(|p| p == path) {
            std::thread::sleep(std::time::Duration::from_millis(2));
        }
    }

    /// Whether a digest of `path` is remembered or under way.
    pub(in crate::subsonic) fn known(path: &Path) -> bool {
        let digests = super::lock_digests();
        digests.done.iter().any(|(v, _)| v.path == path)
            || digests.running.iter().any(|(v, _)| v.path == path)
    }
}

/// Whether a `Range` may be served: no `If-Range`, or one naming `etag`
/// exactly. A date or a weak tag never matches, so it gets the whole file.
pub(super) fn if_range_holds(headers: &HeaderMap, etag: Option<&str>) -> bool {
    let Some(value) = headers.get(IF_RANGE) else {
        return true;
    };
    let value = value.to_str().map(str::trim).unwrap_or_default();
    etag.is_some_and(|etag| value == etag)
}

fn reader_body(
    reader: impl AsyncRead + Unpin + Send + Sync + 'static,
    lease: Option<Lease>,
) -> Body {
    let reader = Leased {
        reader,
        _lease: lease,
    };
    BodyExt::boxed(StreamBody::new(
        ReaderStream::with_capacity(reader, CHUNK).map_ok(Frame::data),
    ))
}

/// A body's reader and the lease keeping its file readable. The stream drops
/// it at the end or after an error, and hyper drops the stream when the
/// client goes away, so the lease ends with the response either way.
struct Leased<R> {
    reader: R,
    _lease: Option<Lease>,
}

impl<R: AsyncRead + Unpin> AsyncRead for Leased<R> {
    fn poll_read(
        self: Pin<&mut Self>,
        cx: &mut Context<'_>,
        buf: &mut ReadBuf<'_>,
    ) -> Poll<std::io::Result<()>> {
        Pin::new(&mut self.get_mut().reader).poll_read(cx, buf)
    }
}

/// The answer to a `Range` header for a `len`-byte file.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(super) enum ByteRange {
    /// No usable range: send everything (also for multi-range requests).
    Full,
    /// Inclusive byte positions.
    Partial(u64, u64),
    Unsatisfiable,
}

pub(super) fn parse_range(header: &str, len: u64) -> ByteRange {
    let header = header.trim();
    let Some(spec) = header
        .get(..6)
        .filter(|unit| unit.eq_ignore_ascii_case("bytes="))
        .map(|_| &header[6..])
    else {
        return ByteRange::Full;
    };
    if spec.contains(',') {
        return ByteRange::Full;
    }
    let Some((first, last)) = spec.split_once('-') else {
        return ByteRange::Full;
    };
    let (first, last) = (first.trim(), last.trim());
    if first.is_empty() {
        let Ok(suffix) = last.parse::<u64>() else {
            return ByteRange::Full;
        };
        if suffix == 0 || len == 0 {
            return ByteRange::Unsatisfiable;
        }
        return ByteRange::Partial(len.saturating_sub(suffix), len - 1);
    }
    let Ok(start) = first.parse::<u64>() else {
        return ByteRange::Full;
    };
    let end = if last.is_empty() {
        u64::MAX
    } else {
        match last.parse::<u64>() {
            Ok(end) if end >= start => end,
            _ => return ByteRange::Full,
        }
    };
    if start >= len {
        return ByteRange::Unsatisfiable;
    }
    ByteRange::Partial(start, end.min(len - 1))
}

/// Transcode targets.
#[cfg(any(feature = "transcode", test))]
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(super) enum Codec {
    Mp3,
    Opus,
    Aac,
}

#[cfg(any(feature = "transcode", test))]
impl Codec {
    fn parse(format: &str) -> Option<Self> {
        match format.trim().to_ascii_lowercase().as_str() {
            "mp3" => Some(Self::Mp3),
            "opus" | "ogg" => Some(Self::Opus),
            "aac" | "m4a" => Some(Self::Aac),
            _ => None,
        }
    }

    /// The codec a file of `suffix` already holds: `.m4a` and `.mp4` count
    /// as AAC and `.ogg` and `.oga` as Opus, as the phone asks for them.
    fn of_suffix(suffix: &str) -> Option<Self> {
        match suffix.to_ascii_lowercase().as_str() {
            "mp3" => Some(Self::Mp3),
            "aac" | "m4a" | "mp4" => Some(Self::Aac),
            "opus" | "ogg" | "oga" => Some(Self::Opus),
            _ => None,
        }
    }

    fn encoder(self) -> &'static str {
        match self {
            Self::Mp3 => "libmp3lame",
            Self::Opus => "libopus",
            Self::Aac => "aac",
        }
    }

    fn muxer(self) -> &'static str {
        match self {
            Self::Mp3 => "mp3",
            Self::Opus => "ogg",
            Self::Aac => "adts",
        }
    }

    #[cfg(feature = "transcode")]
    fn name(self) -> &'static str {
        match self {
            Self::Mp3 => "mp3",
            Self::Opus => "opus",
            Self::Aac => "aac",
        }
    }

    /// The cached copy's extension.
    #[cfg(feature = "transcode")]
    fn extension(self) -> &'static str {
        self.name()
    }

    #[cfg(feature = "transcode")]
    pub(super) fn content_type(self) -> &'static str {
        match self {
            Self::Mp3 => "audio/mpeg",
            Self::Opus => "audio/ogg",
            Self::Aac => "audio/aac",
        }
    }

    fn default_kbps(self) -> u32 {
        match self {
            Self::Mp3 => 320,
            Self::Opus => 160,
            Self::Aac => 256,
        }
    }

    fn max_kbps(self) -> u32 {
        match self {
            Self::Opus => 256,
            Self::Mp3 | Self::Aac => 320,
        }
    }
}

/// A transcode to run instead of serving the file.
#[cfg(any(feature = "transcode", test))]
#[derive(Debug, Clone, PartialEq)]
pub(super) struct Transcode {
    pub(super) codec: Codec,
    pub(super) kbps: u32,
    pub(super) offset_secs: Option<f64>,
}

/// Decides whether `stream` transcodes: never for `format=raw`, nor for a
/// file already in the asked codec and within the cap (converting it again
/// only loses quality); otherwise to `format=mp3|opus|aac`, which other
/// Subsonic clients rely on, or to MP3 when only `maxBitRate` is below the
/// source bit rate. A source of unknown rate that is not lossy counts as
/// over any cap.
#[cfg(any(feature = "transcode", test))]
pub(super) fn plan(
    song: &Song,
    format: Option<&str>,
    max_bit_rate: Option<u32>,
    time_offset: Option<f64>,
) -> Option<Transcode> {
    let format = format.map(str::trim).filter(|format| !format.is_empty());
    if format.is_some_and(|format| format.eq_ignore_ascii_case("raw")) {
        return None;
    }
    let cap = max_bit_rate.filter(|cap| *cap > 0);
    let held = Codec::of_suffix(&song.suffix);
    let source = song.source_kbps();
    let exceeds = cap.is_some_and(|cap| match source {
        Some(source) => source > cap,
        None => held.is_none(),
    });
    let codec = match format.and_then(Codec::parse) {
        Some(codec)
            if held == Some(codec)
                && !exceeds
                && source.is_none_or(|source| source <= LOSSY_CEILING_KBPS) =>
        {
            return None;
        }
        Some(codec) => codec,
        None if exceeds => Codec::Mp3,
        None => return None,
    };
    let kbps = cap
        .map_or(codec.default_kbps(), |cap| cap.min(codec.default_kbps()))
        .clamp(32, codec.max_kbps());
    Some(Transcode {
        codec,
        kbps,
        offset_secs: time_offset.filter(|offset| offset.is_finite() && *offset > 0.0),
    })
}

/// ffmpeg arguments that write `plan` to `output`: a path, or `pipe:1`.
#[cfg(any(feature = "transcode", test))]
pub(super) fn ffmpeg_args(input: &Path, plan: &Transcode, output: &OsStr) -> Vec<OsString> {
    // -y: a copy left half written is replaced.
    let mut args: Vec<OsString> = ["-y", "-nostdin", "-hide_banner", "-loglevel", "error"]
        .into_iter()
        .map(OsString::from)
        .collect();
    if let Some(offset) = plan.offset_secs {
        args.push("-ss".into());
        args.push(format!("{offset:.3}").into());
    }
    args.push("-i".into());
    args.push(input.as_os_str().to_owned());
    for arg in [
        "-map",
        "0:a:0",
        "-vn",
        "-sn",
        "-dn",
        "-map_metadata",
        "-1",
        "-ac",
        "2",
        "-c:a",
        plan.codec.encoder(),
        "-b:a",
    ] {
        args.push(arg.into());
    }
    args.push(format!("{}k", plan.kbps).into());
    match plan.codec {
        // ID3v2.3 is what every player reads.
        Codec::Mp3 => args.extend(["-id3v2_version".into(), "3".into()]),
        // Constant rate: libopus' VBR strays too far for an announced length.
        Codec::Opus => args.extend(["-vbr".into(), "off".into()]),
        Codec::Aac => {}
    }
    args.push("-f".into());
    args.push(plan.codec.muxer().into());
    args.push(output.to_owned());
    args
}

/// The answer when ffmpeg cannot make the asked codec.
#[cfg(feature = "transcode")]
pub(super) fn transcode_failed() -> Failure {
    Failure::new(super::code::GENERIC, "Transcoding failed").with_status(500)
}

/// Starts ffmpeg and answers once it produced its first bytes; `None` when
/// it cannot start or fails before writing.
#[cfg(feature = "transcode")]
async fn transcode(ffmpeg: &Path, input: &Path, plan: &Transcode) -> Option<HttpResponse> {
    let mut child = Command::new(ffmpeg)
        .args(ffmpeg_args(input, plan, OsStr::new("pipe:1")))
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .kill_on_drop(true)
        .spawn()
        .ok()?;
    let mut stream = ReaderStream::with_capacity(child.stdout.take()?, CHUNK);
    let first = match tokio::time::timeout(FIRST_CHUNK_TIMEOUT, stream.next()).await {
        Ok(Some(Ok(chunk))) => chunk,
        _ => return None,
    };
    let body = TranscodeStream {
        first: Some(first),
        stream,
        _child: Mutex::new(child),
    };
    Response::builder()
        .status(200)
        .header(CONTENT_TYPE, plan.codec.content_type())
        .header(ACCEPT_RANGES, "none")
        .body(BodyExt::boxed(StreamBody::new(body.map_ok(Frame::data))))
        .ok()
}

/// ffmpeg's stdout. Dropping it (the client went away or the body ended)
/// drops the child, which `kill_on_drop` terminates.
#[cfg(feature = "transcode")]
struct TranscodeStream {
    first: Option<Bytes>,
    stream: ReaderStream<ChildStdout>,
    /// Only held for its drop; the mutex keeps the body `Sync` whatever the
    /// platform's `Child` is.
    _child: Mutex<Child>,
}

#[cfg(feature = "transcode")]
impl Stream for TranscodeStream {
    type Item = std::io::Result<Bytes>;

    fn poll_next(self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<Option<Self::Item>> {
        let this = self.get_mut();
        if let Some(first) = this.first.take() {
            return Poll::Ready(Some(Ok(first)));
        }
        this.stream.poll_next_unpin(cx)
    }
}

/// RFC 5987 `attr-char` encoding for `filename*`.
fn percent_encode(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    for byte in text.bytes() {
        if byte.is_ascii_alphanumeric() || b"!#$&+-.^_`|~".contains(&byte) {
            out.push(char::from(byte));
        } else {
            out.push_str(&format!("%{byte:02X}"));
        }
    }
    out
}
