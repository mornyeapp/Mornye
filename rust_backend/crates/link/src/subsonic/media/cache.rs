//! Transcodes written once into `<temp_dir>/link-transcodes/` and served
//! from there, as Mornye-Python does (mornye/core/stream_transcode.py): a
//! song played again starts at once and seeks like a file (HTTP ranges,
//! exact length).
//!
//! While the first copy is still being written the answer carries an
//! estimated length (the codecs run near constant bit rate), a range asking
//! for bytes not written yet waits for them, and the end is padded with
//! zeros or cut to the estimate, which every MP3, ADTS and Ogg decoder
//! skips. One ffmpeg job writes each copy, shared by every request for it.

use super::{ByteRange, Codec, FIRST_CHUNK_TIMEOUT, Transcode, ffmpeg_args, file_response};
use crate::catalog::{Song, hex};
use crate::types::{Body, HttpResponse, Shared, full};
use bytes::Bytes;
use futures_util::{Stream, TryStreamExt};
use http::header::{ACCEPT_RANGES, CONTENT_LENGTH, CONTENT_RANGE, CONTENT_TYPE, RANGE};
use http::{HeaderMap, Response};
use http_body_util::{BodyExt, StreamBody};
use hyper::body::Frame;
use sha2::{Digest, Sha256};
use std::collections::{HashMap, HashSet};
use std::ffi::OsStr;
use std::io::{self, SeekFrom};
use std::path::{Path, PathBuf};
use std::pin::Pin;
use std::process::Stdio;
use std::sync::{Arc, LazyLock, Mutex, MutexGuard, PoisonError};
use std::task::{Context, Poll};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};
use tokio::io::{AsyncReadExt, AsyncSeekExt};
use tokio::process::Command;
use tokio::sync::watch;

/// Cache folder under the temp dir.
pub(in crate::subsonic) const CACHE_DIR: &str = "link-transcodes";
/// Copies kept; the least recently played go first.
pub(in crate::subsonic) const KEEP: usize = 300;
/// A read waiting for bytes gives up when the copy grew none for this long.
const STALL: Duration = Duration::from_secs(30);
/// The longest one transcode may run.
const JOB_TIMEOUT: Duration = Duration::from_secs(30 * 60);
const POLL: Duration = Duration::from_millis(50);
const CHUNK: usize = 64 * 1024;
/// Added to an estimated length, so the end is padded rather than cut.
const ESTIMATE_SLACK: u64 = 16 * 1024;
const MARKER: &str = "ok";

/// Copies being written, by path.
static JOBS: LazyLock<Mutex<HashMap<PathBuf, Arc<Job>>>> = LazyLock::new(Mutex::default);

fn jobs() -> MutexGuard<'static, HashMap<PathBuf, Arc<Job>>> {
    JOBS.lock().unwrap_or_else(PoisonError::into_inner)
}

/// Answers `stream` with the `plan` copy of `song`, written now unless it
/// is cached; `None` when ffmpeg failed, so the caller sends the file.
pub(in crate::subsonic) async fn serve(
    shared: &Shared,
    ffmpeg: &Path,
    song: &Song,
    plan: &Transcode,
    headers: &HeaderMap,
) -> Option<HttpResponse> {
    let dir = shared.config.temp_dir.join(CACHE_DIR);
    tokio::fs::create_dir_all(&dir).await.ok()?;
    let dest = cache_path(&dir, &song.path, plan).ok()?;
    let content_type = plan.codec.content_type();
    let Some(job) = job_for(ffmpeg, &song.path, plan, &dest, &dir) else {
        touch(&dest);
        return file_response(shared, &dest, content_type, headers, Vec::new())
            .await
            .ok();
    };
    wait_for_bytes(&job, FIRST_CHUNK_TIMEOUT).await;
    match job.outcome() {
        Some(false) => return None,
        Some(true) => {
            return file_response(shared, &dest, content_type, headers, Vec::new())
                .await
                .ok();
        }
        None => {}
    }
    let size = estimated_size(song.duration_ms.unwrap_or(0), plan);
    let builder = Response::builder().header(CONTENT_TYPE, content_type);
    let response = if size == 0 {
        builder
            .status(200)
            .header(ACCEPT_RANGES, "none")
            .body(growing_body(job, 0, None))
    } else {
        // An estimated length, so the player can seek.
        let range = headers
            .get(RANGE)
            .and_then(|value| value.to_str().ok())
            .map_or(ByteRange::Full, |value| super::parse_range(value, size));
        let builder = builder.header(ACCEPT_RANGES, "bytes");
        match range {
            ByteRange::Full => builder
                .status(200)
                .header(CONTENT_LENGTH, size)
                .body(growing_body(job, 0, Some(size - 1))),
            ByteRange::Partial(start, end) => builder
                .status(206)
                .header(CONTENT_LENGTH, end - start + 1)
                .header(CONTENT_RANGE, format!("bytes {start}-{end}/{size}"))
                .body(growing_body(job, start, Some(end))),
            ByteRange::Unsatisfiable => builder
                .status(416)
                .header(CONTENT_RANGE, format!("bytes */{size}"))
                .body(full(Bytes::new())),
        }
    };
    response.ok()
}

/// The length announced for a copy still being written: a little over what
/// `plan` makes of `duration_ms`, 0 when the duration is unknown.
pub(in crate::subsonic) fn estimated_size(duration_ms: u64, plan: &Transcode) -> u64 {
    if duration_ms == 0 {
        return 0;
    }
    let bytes = duration_ms as f64 / 1000.0 * f64::from(plan.kbps) * 125.0 * overshoot(plan.codec);
    bytes as u64 + ESTIMATE_SLACK
}

/// How far over its nominal rate a copy may come out (measured with ffmpeg
/// on tones and noise): MP3 is exact, CBR Opus within 1%, ffmpeg's AAC up
/// to 8% over.
fn overshoot(codec: Codec) -> f64 {
    match codec {
        Codec::Mp3 => 1.01,
        Codec::Aac => 1.12,
        Codec::Opus => 1.02,
    }
}

/// Where the `plan` copy of `src` is kept: a new name when the file, the
/// codec or the rate changes.
pub(in crate::subsonic) fn cache_path(
    dir: &Path,
    src: &Path,
    plan: &Transcode,
) -> io::Result<PathBuf> {
    let metadata = std::fs::metadata(src)?;
    let mtime = metadata
        .modified()?
        .duration_since(UNIX_EPOCH)
        .map_or(0, |since| since.as_nanos());
    let key = format!(
        "{}|{mtime}|{}|{}|{}",
        src.display(),
        metadata.len(),
        plan.codec.name(),
        plan.kbps
    );
    let digest = hex(&Sha256::digest(key.as_bytes()));
    Ok(dir.join(format!("{}.{}", &digest[..24], plan.codec.extension())))
}

fn marker(path: &Path) -> PathBuf {
    let mut name = path.as_os_str().to_owned();
    name.push(".");
    name.push(MARKER);
    PathBuf::from(name)
}

/// Whether the copy at `path` is whole.
pub(in crate::subsonic) fn cached(path: &Path) -> bool {
    path.is_file() && marker(path).is_file()
}

/// Marks a whole copy as just played, so the cache keeps it longer.
fn touch(path: &Path) {
    if let Ok(file) = std::fs::File::options().write(true).open(path) {
        let _ = file.set_modified(SystemTime::now());
    }
}

/// ffmpeg writing one copy.
struct Job {
    dest: PathBuf,
    /// None while ffmpeg runs, then whether the copy is whole.
    outcome: watch::Sender<Option<bool>>,
}

impl Job {
    fn outcome(&self) -> Option<bool> {
        *self.outcome.borrow()
    }
}

/// The job writing the `plan` copy of `src` to `dest`, started now unless
/// one runs; `None` when the copy is already whole.
fn job_for(
    ffmpeg: &Path,
    src: &Path,
    plan: &Transcode,
    dest: &Path,
    dir: &Path,
) -> Option<Arc<Job>> {
    let mut running = jobs();
    if let Some(job) = running.get(dest) {
        return Some(Arc::clone(job));
    }
    if cached(dest) {
        return None;
    }
    // A copy left half written (the server stopped mid-way) must not be
    // read before ffmpeg starts over.
    let _ = std::fs::remove_file(marker(dest));
    let _ = std::fs::remove_file(dest);
    let job = Arc::new(Job {
        dest: dest.to_owned(),
        outcome: watch::channel(None).0,
    });
    running.insert(dest.to_owned(), Arc::clone(&job));
    drop(running);
    let finish = Finish {
        job: Arc::clone(&job),
        dir: dir.to_owned(),
        ok: false,
    };
    let mut command = Command::new(ffmpeg);
    command
        .args(ffmpeg_args(src, plan, dest.as_os_str()))
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .kill_on_drop(true);
    tokio::spawn(run(command, finish));
    Some(job)
}

async fn run(mut command: Command, mut finish: Finish) {
    let status = tokio::time::timeout(JOB_TIMEOUT, command.status()).await;
    finish.ok = matches!(status, Ok(Ok(status)) if status.success()) && finish.job.dest.is_file();
}

/// Ends a job however its task ends, a runtime shutting down included: a
/// whole copy gets its marker, a failed one is removed, and the cache is
/// trimmed.
struct Finish {
    job: Arc<Job>,
    dir: PathBuf,
    ok: bool,
}

impl Drop for Finish {
    fn drop(&mut self) {
        let dest = &self.job.dest;
        if self.ok {
            self.ok = std::fs::write(marker(dest), b"").is_ok();
        }
        if !self.ok {
            // Windows refuses while a reader has it open; the next request
            // starts over anyway.
            let _ = std::fs::remove_file(dest);
        }
        self.job.outcome.send_replace(Some(self.ok));
        let busy: HashSet<PathBuf> = {
            let mut running = jobs();
            if running
                .get(dest)
                .is_some_and(|job| Arc::ptr_eq(job, &self.job))
            {
                running.remove(dest);
            }
            running.keys().cloned().collect()
        };
        trim(&self.dir, KEEP, &busy);
    }
}

/// Removes the least recently played copies beyond `keep`, never one in
/// `busy`.
pub(in crate::subsonic) fn trim(dir: &Path, keep: usize, busy: &HashSet<PathBuf>) {
    let Ok(entries) = std::fs::read_dir(dir) else {
        return;
    };
    let mut copies: Vec<(SystemTime, PathBuf)> = entries
        .filter_map(Result::ok)
        .map(|entry| entry.path())
        .filter(|path| path.extension() != Some(OsStr::new(MARKER)))
        .filter_map(|path| {
            let modified = std::fs::metadata(&path).ok()?.modified().ok()?;
            Some((modified, path))
        })
        .collect();
    if copies.len() <= keep {
        return;
    }
    copies.sort();
    let excess = copies.len() - keep;
    for (_, old) in copies.into_iter().take(excess) {
        if busy.contains(&old) {
            continue;
        }
        let _ = std::fs::remove_file(marker(&old));
        let _ = std::fs::remove_file(&old);
    }
}

/// Waits until the copy has a byte, the job ended, or `timeout` passed.
async fn wait_for_bytes(job: &Job, timeout: Duration) {
    let deadline = Instant::now() + timeout;
    while job.outcome().is_none() && Instant::now() < deadline {
        if tokio::fs::metadata(&job.dest)
            .await
            .is_ok_and(|metadata| metadata.len() > 0)
        {
            return;
        }
        tokio::time::sleep(POLL).await;
    }
}

/// Bytes `start..=end` (to the end of the copy when `end` is None) of the
/// copy `job` writes, waiting for those not written yet. Past the copy's
/// end, up to `end`, come zeros; bytes past `end` are never sent.
fn growing_body(job: Arc<Job>, start: u64, end: Option<u64>) -> Body {
    let growing = Growing {
        job,
        file: None,
        position: start,
        end,
        last_growth: Instant::now(),
        done: false,
    };
    let stream = futures_util::stream::unfold(growing, |mut growing| async move {
        let item = growing.next().await?;
        Some((item, growing))
    });
    let stream = SyncStream(Mutex::new(Box::pin(stream)));
    BodyExt::boxed(StreamBody::new(stream.map_ok(Frame::data)))
}

struct Growing {
    job: Arc<Job>,
    file: Option<tokio::fs::File>,
    position: u64,
    end: Option<u64>,
    last_growth: Instant,
    done: bool,
}

impl Growing {
    async fn next(&mut self) -> Option<io::Result<Bytes>> {
        if self.done {
            return None;
        }
        let item = self.read().await;
        if !matches!(item, Some(Ok(_))) {
            self.done = true;
        }
        item
    }

    async fn read(&mut self) -> Option<io::Result<Bytes>> {
        loop {
            let want = match self.end {
                Some(end) if self.position > end => return None,
                Some(end) => {
                    usize::try_from(end - self.position + 1).map_or(CHUNK, |n| n.min(CHUNK))
                }
                None => CHUNK,
            };
            let file = match &mut self.file {
                Some(file) => file,
                None => match tokio::fs::File::open(&self.job.dest).await {
                    Ok(file) => self.file.insert(file),
                    Err(error) if error.kind() == io::ErrorKind::NotFound => {
                        if self.job.outcome().is_some() {
                            return None;
                        }
                        tokio::time::sleep(POLL).await;
                        continue;
                    }
                    Err(error) => return Some(Err(error)),
                },
            };
            match read_at(file, self.position, want).await {
                Ok(data) if !data.is_empty() => {
                    self.position += data.len() as u64;
                    self.last_growth = Instant::now();
                    return Some(Ok(data));
                }
                Ok(_) => {}
                Err(error) => return Some(Err(error)),
            }
            match self.job.outcome() {
                Some(ok) => {
                    // Read once more: the last bytes may have landed just now.
                    match read_at(file, self.position, want).await {
                        Ok(data) if !data.is_empty() => {
                            self.position += data.len() as u64;
                            return Some(Ok(data));
                        }
                        Ok(_) => {}
                        Err(error) => return Some(Err(error)),
                    }
                    if !ok || self.end.is_none() {
                        return None;
                    }
                    self.position += want as u64;
                    return Some(Ok(Bytes::from(vec![0; want])));
                }
                None if self.last_growth.elapsed() > STALL => {
                    return Some(Err(io::Error::new(
                        io::ErrorKind::TimedOut,
                        "the transcode stopped growing",
                    )));
                }
                None => tokio::time::sleep(POLL).await,
            }
        }
    }
}

async fn read_at(file: &mut tokio::fs::File, position: u64, want: usize) -> io::Result<Bytes> {
    file.seek(SeekFrom::Start(position)).await?;
    let mut buffer = vec![0; want];
    let read = file.read(&mut buffer).await?;
    buffer.truncate(read);
    Ok(Bytes::from(buffer))
}

type BoxedStream = Pin<Box<dyn Stream<Item = io::Result<Bytes>> + Send>>;

/// A `Send` stream made `Sync`, as a response body must be: it is only ever
/// polled through `&mut`, so the mutex is never contended.
struct SyncStream(Mutex<BoxedStream>);

impl Stream for SyncStream {
    type Item = io::Result<Bytes>;

    fn poll_next(self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<Option<Self::Item>> {
        self.get_mut()
            .0
            .get_mut()
            .unwrap_or_else(PoisonError::into_inner)
            .as_mut()
            .poll_next(cx)
    }
}
