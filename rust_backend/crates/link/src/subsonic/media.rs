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
    ACCEPT_RANGES, CONTENT_DISPOSITION, CONTENT_LENGTH, CONTENT_RANGE, CONTENT_TYPE, HeaderName,
    RANGE,
};
use http::{HeaderMap, Response};
use http_body_util::{BodyExt, StreamBody};
use hyper::body::Frame;
#[cfg(any(feature = "transcode", test))]
use std::ffi::{OsStr, OsString};
use std::io::SeekFrom;
use std::path::Path;
use std::pin::Pin;
#[cfg(feature = "transcode")]
use std::process::Stdio;
#[cfg(feature = "transcode")]
use std::sync::Mutex;
use std::task::{Context, Poll};
#[cfg(feature = "transcode")]
use std::time::Duration;
use tokio::io::{AsyncRead, AsyncReadExt, AsyncSeekExt, ReadBuf};
#[cfg(feature = "transcode")]
use tokio::process::{Child, ChildStdout, Command};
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
    file_response(
        shared,
        &song.path,
        content_type(&song.suffix),
        &request.headers,
        vec![(CONTENT_DISPOSITION, disposition)],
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
    let missing = || Failure::not_found("File").with_status(404);
    let Readable {
        mut file,
        metadata,
        lease,
    } = source::open(shared, path)
        .await
        .map_err(|error| match error {
            OpenError::Missing => missing(),
            OpenError::Busy => {
                Failure::new(super::code::GENERIC, "Too many files are open").with_status(503)
            }
        })?;
    let len = metadata.len();
    let range = headers
        .get(RANGE)
        .and_then(|value| value.to_str().ok())
        .map_or(ByteRange::Full, |value| parse_range(value, len));
    let mut builder = Response::builder()
        .header(CONTENT_TYPE, content_type)
        .header(ACCEPT_RANGES, "bytes");
    for (name, value) in extra {
        builder = builder.header(name, value);
    }
    let response = match range {
        ByteRange::Full => builder
            .status(200)
            .header(CONTENT_LENGTH, len)
            .body(reader_body(file, lease)),
        ByteRange::Partial(start, end) => {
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
