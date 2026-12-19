//! Transcodes written once into `<temp_dir>/link-transcodes/` and served
//! from there, as Mornye-Python does (mornye/core/stream_transcode.py): a
//! song played again starts at once and seeks like a file (HTTP ranges,
//! exact length).
//!
//! While the first copy is still being written the answer carries an
//! estimated length (the codecs run near constant bit rate), a range asking
//! for bytes not written yet waits for them, and the end is padded with
//! zeros or cut to the estimate, which every MP3, ADTS and Ogg decoder
//! skips. One ffmpeg job writes each copy, shared by every request for it;
//! a few jobs run at once, and a job nobody reads any more stops.

use super::{
    ByteRange, Codec, FIRST_CHUNK_TIMEOUT, Transcode, ffmpeg_args, file_response, transcode_failed,
};
use crate::catalog::{Song, hex};
use crate::subsonic::Failure;
use crate::types::{Body, HttpResponse, Shared, full};
use bytes::Bytes;
use futures_util::{Stream, TryStreamExt};
use http::header::{ACCEPT_RANGES, CONTENT_LENGTH, CONTENT_RANGE, CONTENT_TYPE, RANGE};
use http::{HeaderMap, Response};
use http_body_util::{BodyExt, StreamBody};
use hyper::body::Frame;
use sha2::{Digest, Sha256};
use std::collections::HashMap;
use std::ffi::OsStr;
use std::io::{self, SeekFrom};
use std::path::{Path, PathBuf};
use std::pin::Pin;
use std::process::Stdio;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{Arc, LazyLock, Mutex, MutexGuard, PoisonError};
use std::task::{Context, Poll};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};
use tokio::io::{AsyncReadExt, AsyncSeekExt};
use tokio::process::Command;
use tokio::sync::{OwnedSemaphorePermit, Semaphore, watch};

/// Cache folder under the temp dir.
pub(in crate::subsonic) const CACHE_DIR: &str = "link-transcodes";
/// Copies kept, and the bytes they may take together (about 100 songs at
/// 320 kb/s); the least recently played go first.
pub(in crate::subsonic) const KEEP: usize = 300;
pub(in crate::subsonic) const MAX_BYTES: u64 = 1024 * 1024 * 1024;
/// ffmpeg jobs running at once for one cache; more wait for a slot.
pub(in crate::subsonic) const MAX_JOBS: usize = 3;
/// A job no client read for this long stops and its copy is deleted; a
/// seek reconnects well within it.
const IDLE_GRACE: Duration = Duration::from_millis(if cfg!(test) { 1000 } else { 5000 });
/// The same while another job waits for a slot, so skipping songs frees it.
const IDLE_GRACE_QUEUED: Duration = Duration::from_millis(if cfg!(test) { 200 } else { 1000 });
/// A read waiting for bytes gives up when the copy grew none for this long;
/// a half written copy this old with no job is left over.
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

/// Job slots, by cache folder.
static QUEUES: LazyLock<Mutex<HashMap<PathBuf, Arc<Queue>>>> = LazyLock::new(Mutex::default);

struct Queue {
    slots: Arc<Semaphore>,
    /// Jobs waiting for a slot.
    waiting: AtomicUsize,
}

fn queue(dir: &Path) -> Arc<Queue> {
    let mut queues = QUEUES.lock().unwrap_or_else(PoisonError::into_inner);
    Arc::clone(queues.entry(dir.to_owned()).or_insert_with(|| {
        Arc::new(Queue {
            slots: Arc::new(Semaphore::new(MAX_JOBS)),
            waiting: AtomicUsize::new(0),
        })
    }))
}

/// Answers `stream` with the `plan` copy of `song`, written now unless it
/// is cached; an error when ffmpeg failed before writing anything.
pub(in crate::subsonic) async fn serve(
    shared: &Shared,
    ffmpeg: &Path,
    song: &Song,
    plan: &Transcode,
    headers: &HeaderMap,
) -> Result<HttpResponse, Failure> {
    let dir = shared.config.temp_dir.join(CACHE_DIR);
    tokio::fs::create_dir_all(&dir)
        .await
        .map_err(|_| transcode_failed())?;
    let dest = cache_path(&dir, &song.path, plan)
        .map_err(|_| Failure::not_found("File").with_status(404))?;
    let content_type = plan.codec.content_type();
    let Some(client) = job_for(ffmpeg, &song.path, plan, &dest, &dir) else {
        touch(&dest);
        return file_response(shared, &dest, content_type, headers, Vec::new()).await;
    };
    wait_for_bytes(&client.0, FIRST_CHUNK_TIMEOUT).await;
    match client.0.outcome() {
        Some(false) => return Err(transcode_failed()),
        Some(true) => {
            return file_response(shared, &dest, content_type, headers, Vec::new()).await;
        }
        None => {}
    }
    let size = estimated_size(song.duration_ms.unwrap_or(0), plan);
    let builder = Response::builder().header(CONTENT_TYPE, content_type);
    let response = if size == 0 {
        builder
            .status(200)
            .header(ACCEPT_RANGES, "none")
            .body(growing_body(client, 0, None))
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
                .body(growing_body(client, 0, Some(size - 1))),
            ByteRange::Partial(start, end) => builder
                .status(206)
                .header(CONTENT_LENGTH, end - start + 1)
                .header(CONTENT_RANGE, format!("bytes {start}-{end}/{size}"))
                .body(growing_body(client, start, Some(end))),
            ByteRange::Unsatisfiable => builder
                .status(416)
                .header(CONTENT_RANGE, format!("bytes */{size}"))
                .body(full(Bytes::new())),
        }
    };
    response.map_err(|error| Failure::new(crate::subsonic::code::GENERIC, error.to_string()))
}

/// The length announced for a copy still being written: a little over what
/// `plan` makes of `duration_ms`, 0 when the duration is unknown.
pub(in crate::subsonic) fn estimated_size(duration_ms: u64, plan: &Transcode) -> u64 {
    if duration_ms == 0 {
        return 0;
    }
    let seconds = duration_ms as f64 / 1000.0;
    let rate = f64::from(plan.kbps) * 125.0;
    let bytes = match plan.codec {
        // CBR Opus is exact; Ogg adds a 27-byte page a second and a lacing
        // byte per 255 bytes of each 20 ms packet. Ogg players look for the
        // duration in the last 64 KiB, so the padding must stay below that.
        Codec::Opus => {
            let lacing = (plan.kbps * 5 / 2 / 255 + 1) * 50;
            seconds * (rate + 27.0 + f64::from(lacing))
        }
        // ffmpeg's MP3 comes out within 1%, its AAC up to 8% over (tones
        // and noise).
        Codec::Mp3 => seconds * rate * 1.01,
        Codec::Aac => seconds * rate * 1.12,
    };
    bytes as u64 + ESTIMATE_SLACK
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
    /// Requests and bodies reading the copy, and since when there were none.
    clients: Mutex<(usize, Instant)>,
}

impl Job {
    fn outcome(&self) -> Option<bool> {
        *self.outcome.borrow()
    }

    fn clients(&self) -> MutexGuard<'_, (usize, Instant)> {
        self.clients.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// Whether no client has read the copy for `grace`.
    fn abandoned(&self, grace: Duration) -> bool {
        let (count, since) = *self.clients();
        count == 0 && since.elapsed() >= grace
    }
}

/// A request or body reading a job's copy.
struct Client(Arc<Job>);

impl Client {
    fn new(job: Arc<Job>) -> Self {
        job.clients().0 += 1;
        Self(job)
    }
}

impl Drop for Client {
    fn drop(&mut self) {
        let mut clients = self.0.clients();
        clients.0 = clients.0.saturating_sub(1);
        if clients.0 == 0 {
            clients.1 = Instant::now();
        }
    }
}

/// A client of the job writing the `plan` copy of `src` to `dest`, started
/// now unless one runs; `None` when the copy is already whole.
fn job_for(ffmpeg: &Path, src: &Path, plan: &Transcode, dest: &Path, dir: &Path) -> Option<Client> {
    let mut running = jobs();
    if let Some(job) = running.get(dest) {
        return Some(Client::new(Arc::clone(job)));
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
        clients: Mutex::new((0, Instant::now())),
    });
    running.insert(dest.to_owned(), Arc::clone(&job));
    let client = Client::new(Arc::clone(&job));
    drop(running);
    let mut command = Command::new(ffmpeg);
    command
        .args(ffmpeg_args(src, plan, dest.as_os_str()))
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .kill_on_drop(true);
    let finish = Finish { job, ok: false };
    tokio::spawn(run(command, finish, queue(dir), dir.to_owned()));
    Some(client)
}

async fn run(mut command: Command, mut finish: Finish, queue: Arc<Queue>, dir: PathBuf) {
    let Some(slot) = wait_for_slot(&finish.job, &queue).await else {
        return;
    };
    finish.ok = encode(&mut command, &finish.job, &queue).await;
    drop(finish);
    drop(slot);
    let _ = tokio::task::spawn_blocking(move || trim(&dir, KEEP, MAX_BYTES)).await;
}

/// A slot to run in, or `None` once nobody waits for the copy any more.
async fn wait_for_slot(job: &Job, queue: &Queue) -> Option<OwnedSemaphorePermit> {
    queue.waiting.fetch_add(1, Ordering::Relaxed);
    let _waiting = Waiting(queue);
    let acquire = Arc::clone(&queue.slots).acquire_owned();
    tokio::pin!(acquire);
    loop {
        tokio::select! {
            slot = &mut acquire => return slot.ok(),
            () = tokio::time::sleep(POLL) => {
                if job.abandoned(IDLE_GRACE_QUEUED) {
                    return None;
                }
            }
        }
    }
}

/// Counts a job waiting for a slot while it lives.
struct Waiting<'a>(&'a Queue);

impl Drop for Waiting<'_> {
    fn drop(&mut self) {
        self.0.waiting.fetch_sub(1, Ordering::Relaxed);
    }
}

/// Runs ffmpeg, stopping it once its clients are gone or it runs too long.
/// Whether it wrote a whole copy.
async fn encode(command: &mut Command, job: &Job, queue: &Queue) -> bool {
    let Ok(mut child) = command.spawn() else {
        return false;
    };
    let deadline = Instant::now() + JOB_TIMEOUT;
    let status = loop {
        tokio::select! {
            status = child.wait() => break status.ok(),
            () = tokio::time::sleep(POLL) => {
                let grace = if queue.waiting.load(Ordering::Relaxed) > 0 {
                    IDLE_GRACE_QUEUED
                } else {
                    IDLE_GRACE
                };
                if job.abandoned(grace) || Instant::now() >= deadline {
                    break None;
                }
            }
        }
    };
    if status.is_none() {
        let _ = child.kill().await;
    }
    status.is_some_and(|status| status.success())
        && std::fs::metadata(&job.dest).is_ok_and(|metadata| metadata.len() > 0)
}

/// Ends a job however its task ends, a runtime shutting down included: a
/// whole copy gets its marker and a failed or stopped one is removed.
struct Finish {
    job: Arc<Job>,
    ok: bool,
}

impl Drop for Finish {
    fn drop(&mut self) {
        let dest = &self.job.dest;
        if self.ok {
            self.ok = std::fs::write(marker(dest), b"").is_ok();
        }
        if !self.ok {
            let _ = std::fs::remove_file(dest);
        }
        self.job.outcome.send_replace(Some(self.ok));
        let mut running = jobs();
        if running
            .get(dest)
            .is_some_and(|job| Arc::ptr_eq(job, &self.job))
        {
            running.remove(dest);
        }
    }
}

/// Removes half written copies no job writes (once [`STALL`] old), markers
/// without a copy, and the least recently played whole copies until at most
/// `keep` remain within `max_bytes`. Runs at start and after each job.
pub(in crate::subsonic) fn trim(dir: &Path, keep: usize, max_bytes: u64) {
    let Ok(entries) = std::fs::read_dir(dir) else {
        return;
    };
    let mut whole: Vec<(SystemTime, u64, PathBuf)> = Vec::new();
    let mut total = 0u64;
    for path in entries.filter_map(Result::ok).map(|entry| entry.path()) {
        let Ok(metadata) = std::fs::metadata(&path) else {
            continue;
        };
        if !metadata.is_file() {
            continue;
        }
        if path.extension() == Some(OsStr::new(MARKER)) {
            if !path.with_extension("").is_file() {
                let _ = std::fs::remove_file(&path);
            }
            continue;
        }
        let modified = metadata.modified().unwrap_or(UNIX_EPOCH);
        if marker(&path).is_file() {
            total += metadata.len();
            whole.push((modified, metadata.len(), path));
            continue;
        }
        // Held across the removal, so no job starts writing it meanwhile.
        let running = jobs();
        let left_over = modified.elapsed().is_ok_and(|age| age > STALL);
        if running.contains_key(&path) || !left_over {
            total += metadata.len();
        } else {
            let _ = std::fs::remove_file(&path);
        }
    }
    whole.sort();
    let mut count = whole.len();
    for (_, len, path) in whole {
        if count <= keep && total <= max_bytes {
            break;
        }
        let _ = std::fs::remove_file(marker(&path));
        let _ = std::fs::remove_file(&path);
        count -= 1;
        total = total.saturating_sub(len);
    }
}

/// `dest` registered as written by a job until this drops (tests).
#[cfg(test)]
pub(in crate::subsonic) struct Held(PathBuf);

#[cfg(test)]
impl Drop for Held {
    fn drop(&mut self) {
        jobs().remove(&self.0);
    }
}

#[cfg(test)]
pub(in crate::subsonic) fn pretend_running(dest: &Path) -> Held {
    let job = Arc::new(Job {
        dest: dest.to_owned(),
        outcome: watch::channel(None).0,
        clients: Mutex::new((1, Instant::now())),
    });
    jobs().insert(dest.to_owned(), job);
    Held(dest.to_owned())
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
/// copy `client`'s job writes, waiting for those not written yet. Past the
/// copy's end, up to `end`, come zeros; bytes past `end` are never sent.
fn growing_body(client: Client, start: u64, end: Option<u64>) -> Body {
    let growing = Growing {
        client,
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
    /// Keeps the job running while this body is read.
    client: Client,
    file: Option<tokio::fs::File>,
    position: u64,
    end: Option<u64>,
    last_growth: Instant,
    done: bool,
}

/// What a body reading a copy whose job failed ends with, so the client
/// sees an error rather than a short song.
fn failed() -> io::Error {
    io::Error::other("the transcode failed")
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
        let job = Arc::clone(&self.client.0);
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
                None => match tokio::fs::File::open(&job.dest).await {
                    Ok(file) => self.file.insert(file),
                    Err(error) if error.kind() == io::ErrorKind::NotFound => {
                        match job.outcome() {
                            Some(true) => return None,
                            Some(false) => return Some(Err(failed())),
                            None => {}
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
            match job.outcome() {
                Some(ok) => {
                    if !ok {
                        return Some(Err(failed()));
                    }
                    // Read once more: the last bytes may have landed just now.
                    match read_at(file, self.position, want).await {
                        Ok(data) if !data.is_empty() => {
                            self.position += data.len() as u64;
                            return Some(Ok(data));
                        }
                        Ok(_) => {}
                        Err(error) => return Some(Err(error)),
                    }
                    // An open-ended read stops; a range is padded to its end.
                    self.end?;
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
