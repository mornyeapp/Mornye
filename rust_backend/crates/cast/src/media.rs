//! The HTTP server a Cast receiver streams from. Only registered media is
//! exposed, through unguessable URLs on the interface that reaches the
//! receiver, so source paths and NAS credentials stay on this device. Files
//! are sent as they are (single byte ranges for seeking); URLs, such as the
//! app's loopback proxy for network songs, are relayed.

use bytes::Bytes;
use futures_util::TryStreamExt;
use http::header::{
    ACCEPT_ENCODING, ACCEPT_RANGES, ACCESS_CONTROL_ALLOW_HEADERS, ACCESS_CONTROL_ALLOW_METHODS,
    ACCESS_CONTROL_ALLOW_ORIGIN, ACCESS_CONTROL_EXPOSE_HEADERS, CACHE_CONTROL, CONTENT_LENGTH,
    CONTENT_RANGE, CONTENT_TYPE, HeaderMap, HeaderValue, RANGE, USER_AGENT,
};
use http::{Method, Request, Response, StatusCode, Uri};
use http_body_util::combinators::BoxBody;
use http_body_util::{BodyExt, Empty, StreamBody};
use hyper::body::{Frame, Incoming};
use hyper::server::conn::http1;
use hyper::service::service_fn;
use hyper_rustls::{HttpsConnector, HttpsConnectorBuilder};
use hyper_util::client::legacy::{Client, connect::HttpConnector};
use hyper_util::rt::{TokioExecutor, TokioIo, TokioTimer};
use std::collections::HashMap;
use std::convert::Infallible;
use std::io::{self, SeekFrom};
use std::net::{IpAddr, Ipv4Addr, Ipv6Addr, SocketAddr, UdpSocket};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;
use tokio::io::{AsyncRead, AsyncReadExt, AsyncSeekExt};
use tokio::net::TcpListener;
use tokio_util::io::ReaderStream;
use tokio_util::sync::CancellationToken;

type Body = BoxBody<Bytes, io::Error>;
type RelayClient = Client<HttpsConnector<HttpConnector>, Empty<Bytes>>;

/// Read size for file bodies.
const CHUNK: usize = 64 * 1024;
/// The port Cast receivers listen on, used only to pick the local route.
const CAST_PORT: u16 = 8009;

#[derive(Clone)]
enum Location {
    File(PathBuf),
    Url(Uri),
}

#[derive(Clone)]
struct Source {
    location: Location,
    mime: HeaderValue,
}

struct Shared {
    sources: Mutex<HashMap<String, Source>>,
    client: RelayClient,
    /// Answer every request as DLNA renderers expect, not only those asking.
    dlna: AtomicBool,
    /// The renderer's `SinkProtocolInfo`, whose spelling of a type the
    /// answer uses, as the DIDL sent to it does.
    sink: Mutex<String>,
    log: Mutex<Option<MediaLog>>,
    logged: Mutex<String>,
}

/// Receives `(level, message)` for each request: `debug`, `info` or `warn`.
pub type MediaLog = Arc<dyn Fn(&str, &str) + Send + Sync>;

/// DLNA content features of every answer: byte ranges but no time seeking,
/// not transcoded, streaming and background transfer, DLNA 1.5.
pub(crate) const DLNA_FEATURES: &str =
    "DLNA.ORG_OP=01;DLNA.ORG_CI=0;DLNA.ORG_FLAGS=01700000000000000000000000000000";
/// The same for pictures, which are fetched interactively.
const DLNA_IMAGE_FEATURES: &str =
    "DLNA.ORG_OP=01;DLNA.ORG_CI=0;DLNA.ORG_FLAGS=00F00000000000000000000000000000";
const CONTENT_FEATURES: &str = "contentfeatures.dlna.org";
const TRANSFER_MODE: &str = "transfermode.dlna.org";
const TIME_SEEK: &str = "timeseekrange.dlna.org";

pub(crate) fn dlna_features(mime: &str) -> &'static str {
    if mime.starts_with("image/") {
        DLNA_IMAGE_FEATURES
    } else {
        DLNA_FEATURES
    }
}

/// A running media server; dropping it stops listening and ends every
/// response in flight.
pub struct MediaServer {
    shared: Arc<Shared>,
    local: SocketAddr,
    shutdown: CancellationToken,
}

impl MediaServer {
    /// Listens on `address` with an OS-assigned port, inside a Tokio runtime,
    /// which then runs the server. The app binds the address a receiver can
    /// reach; tests bind loopback.
    pub async fn bind(address: IpAddr) -> io::Result<Self> {
        let listener = TcpListener::bind(SocketAddr::new(address, 0)).await?;
        let local = listener.local_addr()?;
        let shared = Arc::new(Shared {
            sources: Mutex::default(),
            client: relay_client()?,
            dlna: AtomicBool::new(false),
            sink: Mutex::default(),
            log: Mutex::default(),
            logged: Mutex::default(),
        });
        let shutdown = CancellationToken::new();
        tokio::spawn(accept(listener, Arc::clone(&shared), shutdown.clone()));
        Ok(Self {
            shared,
            local,
            shutdown,
        })
    }

    /// Exposes `source`, a file path or an `http(s)` URL, and answers the URL
    /// the receiver loads it from.
    pub fn register(&self, source: &str, mime: &str) -> io::Result<String> {
        let invalid = |message: &str| io::Error::new(io::ErrorKind::InvalidInput, message);
        let mime = HeaderValue::from_str(mime).map_err(|_| invalid("invalid media type"))?;
        let location = if source.starts_with("http://") || source.starts_with("https://") {
            Location::Url(source.parse().map_err(|_| invalid("invalid media URL"))?)
        } else if let Some(path) = source.strip_prefix("file://") {
            Location::File(PathBuf::from(percent_decode(path)))
        } else {
            Location::File(PathBuf::from(source))
        };
        let token = token()?;
        // Some renderers tell the type by the URL's extension.
        let extension = extension(mime.to_str().unwrap_or_default());
        self.shared
            .sources
            .lock()
            .expect("cast media sources")
            .insert(token.clone(), Source { location, mime });
        Ok(format!("http://{}/media/{token}{extension}", self.local))
    }

    /// Only pass a URL we minted for currently shared audio to a player
    /// that takes a stream URL directly. Never forward an upstream URL.
    pub(crate) fn serves_audio(&self, url: &str) -> bool {
        let Some(name) = url.strip_prefix(&format!("http://{}/media/", self.local)) else {
            return false;
        };
        let token = name.split('.').next().unwrap_or_default();
        let sources = self.shared.sources.lock().expect("cast media sources");
        sources.get(token).is_some_and(|source| {
            let mime = source.mime.to_str().unwrap_or_default();
            mime.starts_with("audio/") && &name[token.len()..] == extension(mime)
        })
    }

    /// Withdraws every registered URL.
    pub fn clear(&self) {
        self.shared
            .sources
            .lock()
            .expect("cast media sources")
            .clear();
    }

    pub fn address(&self) -> SocketAddr {
        self.local
    }

    /// Logs each request line and its answer, without source paths.
    pub fn set_log(&self, log: MediaLog) {
        *self.shared.log.lock().expect("cast media log") = Some(log);
    }

    /// Adds the DLNA headers to every answer while a DLNA renderer with
    /// `SinkProtocolInfo` `sink` is the receiver, and spells each type as it
    /// lists it; requests carrying DLNA headers get the headers regardless.
    pub fn set_dlna(&self, sink: Option<&str>) {
        *self.shared.sink.lock().expect("cast media sink") = sink.unwrap_or_default().to_owned();
        self.shared.dlna.store(sink.is_some(), Ordering::Relaxed);
    }
}

impl Drop for MediaServer {
    fn drop(&mut self) {
        self.shutdown.cancel();
    }
}

/// The local address `receiver` can reach. An interface on the receiver's own
/// network wins: a VPN can own the route to the LAN (Android routes each app
/// through its VPN), and a receiver cannot reach the VPN's address.
pub(crate) fn local_address_towards(receiver: IpAddr) -> io::Result<IpAddr> {
    let interfaces = if_addrs::get_if_addrs().unwrap_or_default();
    let on_link = interfaces
        .iter()
        .filter(|interface| !interface.is_loopback() && !interface.is_p2p())
        .map(|interface| match &interface.addr {
            if_addrs::IfAddr::V4(address) => (IpAddr::V4(address.ip), address.prefixlen),
            if_addrs::IfAddr::V6(address) => (IpAddr::V6(address.ip), address.prefixlen),
        });
    match address_sharing_network(on_link, receiver) {
        Some(address) => Ok(address),
        None => routed_address_towards(receiver),
    }
}

/// The address among `(address, prefix length)` whose network holds
/// `receiver`, the narrowest network first. Link-local IPv6 is left to the
/// route: every interface has that network.
fn address_sharing_network(
    addresses: impl Iterator<Item = (IpAddr, u8)>,
    receiver: IpAddr,
) -> Option<IpAddr> {
    let bits = |address: IpAddr| match address {
        IpAddr::V4(address) => u128::from(u32::from(address)) << 96,
        IpAddr::V6(address) => u128::from(address),
    };
    addresses
        .filter(|&(address, prefix)| {
            let link_local =
                matches!(address, IpAddr::V6(address) if address.is_unicast_link_local());
            address.is_ipv4() == receiver.is_ipv4()
                && !link_local
                && (1..=128).contains(&prefix)
                && (bits(address) ^ bits(receiver)) >> (128 - u32::from(prefix)) == 0
        })
        .max_by_key(|&(_, prefix)| prefix)
        .map(|(address, _)| address)
}

/// The local address the OS would use to reach `receiver`. Connecting a UDP
/// socket only selects the route; nothing is sent.
fn routed_address_towards(receiver: IpAddr) -> io::Result<IpAddr> {
    let any = match receiver {
        IpAddr::V4(_) => IpAddr::V4(Ipv4Addr::UNSPECIFIED),
        IpAddr::V6(_) => IpAddr::V6(Ipv6Addr::UNSPECIFIED),
    };
    let socket = UdpSocket::bind(SocketAddr::new(any, 0))?;
    socket.connect(SocketAddr::new(receiver, CAST_PORT))?;
    Ok(socket.local_addr()?.ip())
}

/// The file extension, dot included, of the types the app casts; empty for
/// any other.
fn extension(mime: &str) -> &'static str {
    match mime.to_ascii_lowercase().as_str() {
        "audio/flac" | "audio/x-flac" => ".flac",
        "audio/mpeg" | "audio/mp3" => ".mp3",
        "audio/mp4" | "audio/x-m4a" | "audio/m4a" => ".m4a",
        "audio/aac" | "audio/aacp" => ".aac",
        "audio/ogg" => ".ogg",
        "audio/wav" | "audio/x-wav" | "audio/wave" => ".wav",
        "audio/webm" => ".webm",
        "image/jpeg" => ".jpg",
        "image/png" => ".png",
        _ => "",
    }
}

/// A DLNA time range from the very start with no end: `npt=0-`, also
/// written `npt=0.000-` or `npt=00:00:00.000-`.
fn from_start(range: &HeaderValue) -> bool {
    let Some(range) = range.to_str().ok().map(str::trim) else {
        return false;
    };
    let Some(times) = range
        .get(..4)
        .filter(|unit| unit.eq_ignore_ascii_case("npt="))
        .map(|_| &range[4..])
    else {
        return false;
    };
    let Some((start, end)) = times.split_once('-') else {
        return false;
    };
    let start = start.trim();
    end.trim().is_empty()
        && start.starts_with('0')
        && start.chars().all(|c| matches!(c, '0' | ':' | '.'))
}

fn token() -> io::Result<String> {
    let mut bytes = [0u8; 24];
    getrandom::fill(&mut bytes).map_err(|error| io::Error::other(error.to_string()))?;
    Ok(bytes.iter().map(|byte| format!("{byte:02x}")).collect())
}

fn percent_decode(text: &str) -> String {
    let bytes = text.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut index = 0;
    while index < bytes.len() {
        let hex = |at: usize| (bytes.get(at).copied()).and_then(|byte| (byte as char).to_digit(16));
        if bytes[index] == b'%'
            && let (Some(high), Some(low)) = (hex(index + 1), hex(index + 2))
        {
            out.push((high * 16 + low) as u8);
            index += 3;
        } else {
            out.push(bytes[index]);
            index += 1;
        }
    }
    String::from_utf8_lossy(&out).into_owned()
}

fn relay_client() -> io::Result<RelayClient> {
    let mut http = HttpConnector::new();
    http.enforce_http(false);
    http.set_connect_timeout(Some(Duration::from_secs(10)));
    http.set_nodelay(true);
    let connector = HttpsConnectorBuilder::new()
        .with_tls_config(mornye_network::tls_client_config()?)
        .https_or_http()
        .enable_http1()
        .wrap_connector(http);
    Ok(Client::builder(TokioExecutor::new())
        .pool_timer(TokioTimer::new())
        .pool_idle_timeout(Duration::from_secs(30))
        .build(connector))
}

async fn accept(listener: TcpListener, shared: Arc<Shared>, shutdown: CancellationToken) {
    loop {
        let stream = tokio::select! {
            () = shutdown.cancelled() => return,
            accepted = listener.accept() => match accepted {
                Ok((stream, _)) => stream,
                Err(_) => {
                    // Out of descriptors and similar: back off, keep serving.
                    tokio::time::sleep(Duration::from_millis(100)).await;
                    continue;
                }
            },
        };
        let _ = stream.set_nodelay(true);
        let shared = Arc::clone(&shared);
        let shutdown = shutdown.clone();
        tokio::spawn(async move {
            let service = service_fn(move |request| {
                let shared = Arc::clone(&shared);
                async move { Ok::<_, Infallible>(handle(&shared, request).await) }
            });
            // Title case for renderers that compare header names exactly.
            let connection = http1::Builder::new()
                .timer(TokioTimer::new())
                .title_case_headers(true)
                .header_read_timeout(Duration::from_secs(30))
                .serve_connection(TokioIo::new(stream), service);
            tokio::select! {
                _ = connection => {}
                () = shutdown.cancelled() => {}
            }
        });
    }
}

async fn handle(shared: &Shared, request: Request<Incoming>) -> Response<Body> {
    // A seek or track change can close an in-flight receiver request, and a
    // relayed source can fail; the receiver retries or reports the error.
    let mut response = respond(shared, &request)
        .await
        .unwrap_or_else(|_| status(StatusCode::BAD_GATEWAY));
    let asked = request
        .headers()
        .keys()
        .any(|name| name.as_str().ends_with(".dlna.org"));
    if response.status().is_success() && (asked || shared.dlna.load(Ordering::Relaxed)) {
        add_dlna_headers(response.headers_mut(), request.headers());
    }
    let headers = response.headers_mut();
    headers.insert(ACCESS_CONTROL_ALLOW_ORIGIN, HeaderValue::from_static("*"));
    headers.insert(
        ACCESS_CONTROL_ALLOW_HEADERS,
        HeaderValue::from_static("Range"),
    );
    headers.insert(
        ACCESS_CONTROL_EXPOSE_HEADERS,
        HeaderValue::from_static("Content-Range, Accept-Ranges"),
    );
    headers.insert(CACHE_CONTROL, HeaderValue::from_static("no-store"));
    let log = shared.log.lock().expect("cast media log").clone();
    // Renderers fetch a song in many ranges: one line per kind of request.
    let kind = format!(
        "{} {} {}",
        request.method(),
        request.uri().path(),
        response.status()
    );
    let mut logged = shared.logged.lock().expect("cast media logged");
    if let Some(log) = log
        && *logged != kind
    {
        let level = if response.status().is_success() {
            "debug"
        } else {
            "warn"
        };
        log(level, &request_line(&request, response.status()));
        *logged = kind;
    }
    drop(logged);
    response
}

/// `GET /media/1a2b3c4d*.flac HTTP/1.1 [range: bytes=0-] -> 206`, with the
/// headers that tell renderers apart; the token is cut short.
fn request_line(request: &Request<Incoming>, answer: StatusCode) -> String {
    let path = request.uri().path();
    let path = match path.strip_prefix("/media/") {
        Some(name) => {
            let (token, extension) = name.split_once('.').unwrap_or((name, ""));
            let start: String = token.chars().take(8).collect();
            let dot = if extension.is_empty() { "" } else { "." };
            format!("/media/{start}*{dot}{extension}")
        }
        None => path.chars().take(40).collect(),
    };
    let mut line = format!(
        "Media server: {} {path} {:?}",
        request.method(),
        request.version()
    );
    let headers = request.headers();
    for name in [
        RANGE.as_str(),
        TIME_SEEK,
        TRANSFER_MODE,
        "getcontentfeatures.dlna.org",
        USER_AGENT.as_str(),
    ] {
        if let Some(value) = headers.get(name).and_then(|value| value.to_str().ok()) {
            let value: String = value.chars().take(80).collect();
            line.push_str(&format!(" [{name}: {value}]"));
        }
    }
    line.push_str(&format!(" -> {}", answer.as_u16()));
    line
}

async fn respond(shared: &Shared, request: &Request<Incoming>) -> io::Result<Response<Body>> {
    let source = request
        .uri()
        .path()
        .strip_prefix("/media/")
        .and_then(|name| {
            let token = name.split_once('.').map_or(name, |(token, _)| token);
            shared
                .sources
                .lock()
                .expect("cast media sources")
                .get(token)
                .cloned()
        });
    let Some(mut source) = source else {
        return Ok(status(StatusCode::NOT_FOUND));
    };
    // Only byte ranges are offered; DLNA has a time range refused this way,
    // but one from the start asks for the whole file.
    if let Some(range) = request.headers().get(TIME_SEEK)
        && !from_start(range)
    {
        return Ok(status(StatusCode::NOT_ACCEPTABLE));
    }
    if shared.dlna.load(Ordering::Relaxed) {
        let sink = shared.sink.lock().expect("cast media sink");
        let mime = source.mime.to_str().unwrap_or_default();
        if let Ok(spelled) = HeaderValue::from_str(&crate::dlna::sink_mime(&sink, mime)) {
            source.mime = spelled;
        }
    }
    let head = match *request.method() {
        Method::GET => false,
        Method::HEAD => true,
        Method::OPTIONS => {
            let mut response = status(StatusCode::NO_CONTENT);
            response.headers_mut().insert(
                ACCESS_CONTROL_ALLOW_METHODS,
                HeaderValue::from_static("GET, HEAD, OPTIONS"),
            );
            return Ok(response);
        }
        _ => return Ok(status(StatusCode::METHOD_NOT_ALLOWED)),
    };
    let range = request.headers().get(RANGE);
    match source.location {
        Location::File(path) => file(path, source.mime, range, head).await,
        Location::Url(uri) => relay(&shared.client, uri, source.mime, range, head).await,
    }
}

async fn file(
    path: PathBuf,
    mime: HeaderValue,
    range: Option<&HeaderValue>,
    head: bool,
) -> io::Result<Response<Body>> {
    let Ok(mut file) = tokio::fs::File::open(&path).await else {
        return Ok(status(StatusCode::NOT_FOUND));
    };
    let len = file.metadata().await?.len();
    let mut builder = Response::builder()
        .header(CONTENT_TYPE, mime)
        .header(ACCEPT_RANGES, "bytes");
    let range = range
        .and_then(|value| value.to_str().ok())
        .map_or(ByteRange::Full, |value| parse_range(value, len));
    let (start, end) = match range {
        ByteRange::Full => (0, len),
        ByteRange::Partial(start, last) => {
            builder = builder
                .status(StatusCode::PARTIAL_CONTENT)
                .header(CONTENT_RANGE, format!("bytes {start}-{last}/{len}"));
            (start, last + 1)
        }
        ByteRange::Unsatisfiable => {
            return builder
                .status(StatusCode::RANGE_NOT_SATISFIABLE)
                .header(CONTENT_RANGE, format!("bytes */{len}"))
                .body(empty())
                .map_err(io::Error::other);
        }
    };
    let body = if head || start == end {
        empty()
    } else {
        file.seek(SeekFrom::Start(start)).await?;
        reader_body(file.take(end - start))
    };
    builder
        .header(CONTENT_LENGTH, end - start)
        .body(body)
        .map_err(io::Error::other)
}

async fn relay(
    client: &RelayClient,
    uri: Uri,
    mime: HeaderValue,
    range: Option<&HeaderValue>,
    head: bool,
) -> io::Result<Response<Body>> {
    let ask = |method: Method| {
        let mut upstream = Request::builder()
            .method(method)
            .uri(uri.clone())
            .header(ACCEPT_ENCODING, "identity");
        if let Some(range) = range {
            upstream = upstream.header(RANGE, range);
        }
        upstream.body(Empty::new()).map_err(io::Error::other)
    };
    let method = if head { Method::HEAD } else { Method::GET };
    let mut reply = client
        .request(ask(method)?)
        .await
        .map_err(io::Error::other)?;
    // Renderers probe with HEAD; a source without it answers its GET headers.
    if head
        && matches!(
            reply.status(),
            StatusCode::METHOD_NOT_ALLOWED | StatusCode::NOT_IMPLEMENTED
        )
    {
        reply = client
            .request(ask(Method::GET)?)
            .await
            .map_err(io::Error::other)?;
    }
    let mut builder = Response::builder()
        .status(reply.status())
        .header(CONTENT_TYPE, mime);
    for name in [CONTENT_RANGE, ACCEPT_RANGES, CONTENT_LENGTH] {
        if let Some(value) = reply.headers().get(&name) {
            builder = builder.header(name, value);
        }
    }
    let body = if head {
        empty()
    } else {
        reply.into_body().map_err(io::Error::other).boxed()
    };
    builder.body(body).map_err(io::Error::other)
}

/// What DLNA renderers look for: the transfer mode they asked for (or the
/// one fitting the media) and the content features.
fn add_dlna_headers(headers: &mut HeaderMap, request: &HeaderMap) {
    let mime = headers
        .get(CONTENT_TYPE)
        .and_then(|value| value.to_str().ok())
        .unwrap_or_default();
    let features = dlna_features(mime);
    let fitting = if mime.starts_with("image/") {
        "Interactive"
    } else {
        "Streaming"
    };
    let mode = request
        .get(TRANSFER_MODE)
        .and_then(|value| value.to_str().ok())
        .and_then(|asked| {
            ["Streaming", "Interactive", "Background"]
                .into_iter()
                .find(|mode| mode.eq_ignore_ascii_case(asked.trim()))
        })
        .unwrap_or(fitting);
    headers.insert(TRANSFER_MODE, HeaderValue::from_static(mode));
    headers.insert(CONTENT_FEATURES, HeaderValue::from_static(features));
}

fn reader_body(reader: impl AsyncRead + Send + Sync + 'static) -> Body {
    BodyExt::boxed(StreamBody::new(
        ReaderStream::with_capacity(reader, CHUNK).map_ok(Frame::data),
    ))
}

fn empty() -> Body {
    Empty::new().map_err(|never| match never {}).boxed()
}

fn status(code: StatusCode) -> Response<Body> {
    let mut response = Response::new(empty());
    *response.status_mut() = code;
    response
}

/// The answer to a `Range` header for a `len`-byte file.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum ByteRange {
    /// No usable range: send everything (also for multi-range requests).
    Full,
    /// Inclusive byte positions.
    Partial(u64, u64),
    Unsatisfiable,
}

fn parse_range(header: &str, len: u64) -> ByteRange {
    let header = header.trim();
    let Some(spec) = header
        .get(..6)
        .filter(|unit| unit.eq_ignore_ascii_case("bytes="))
        .map(|_| &header[6..])
    else {
        return ByteRange::Full;
    };
    let Some((first, last)) = spec.split_once('-').filter(|_| !spec.contains(',')) else {
        return ByteRange::Full;
    };
    let (first, last) = (first.trim(), last.trim());
    if first.is_empty() {
        return match last.parse::<u64>() {
            Ok(0) => ByteRange::Unsatisfiable,
            Ok(_) if len == 0 => ByteRange::Unsatisfiable,
            Ok(suffix) => ByteRange::Partial(len.saturating_sub(suffix), len - 1),
            Err(_) => ByteRange::Full,
        };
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ranges_follow_rfc_9110_single_ranges() {
        assert_eq!(parse_range("bytes=1-2", 4), ByteRange::Partial(1, 2));
        assert_eq!(parse_range("bytes=2-", 4), ByteRange::Partial(2, 3));
        assert_eq!(parse_range("bytes=-1", 4), ByteRange::Partial(3, 3));
        assert_eq!(parse_range("bytes=-10", 4), ByteRange::Partial(0, 3));
        assert_eq!(parse_range("bytes=1-99", 4), ByteRange::Partial(1, 3));
        assert_eq!(parse_range("bytes=4-", 4), ByteRange::Unsatisfiable);
        assert_eq!(parse_range("bytes=-0", 4), ByteRange::Unsatisfiable);
        assert_eq!(parse_range("bytes=0-1,2-3", 4), ByteRange::Full);
        assert_eq!(parse_range("items=0-1", 4), ByteRange::Full);
        assert_eq!(parse_range("bytes=3-1", 4), ByteRange::Full);
    }

    #[test]
    fn the_receiver_is_served_from_its_own_network() {
        let v4 = |text: &str, prefix| (text.parse::<IpAddr>().unwrap(), prefix);
        let tv: IpAddr = "192.168.1.50".parse().unwrap();
        let chosen = |addresses: &[(IpAddr, u8)]| {
            address_sharing_network(addresses.iter().copied(), tv).map(|ip| ip.to_string())
        };
        // A VPN address is never offered to a TV on the Wi-Fi network.
        assert_eq!(
            chosen(&[v4("10.8.0.2", 32), v4("192.168.1.7", 24)]).as_deref(),
            Some("192.168.1.7")
        );
        // The narrowest network that holds the TV wins.
        assert_eq!(
            chosen(&[v4("192.168.200.1", 16), v4("192.168.1.7", 24)]).as_deref(),
            Some("192.168.1.7")
        );
        // No shared network: the route decides.
        assert_eq!(chosen(&[v4("10.8.0.2", 24), v4("192.168.2.7", 24)]), None);
        assert_eq!(chosen(&[v4("192.168.1.7", 0), v4("fd00::7", 64)]), None);

        let v6_tv: IpAddr = "fd00::50".parse().unwrap();
        let v6 = [v4("192.168.1.7", 24), v4("fe80::7", 64), v4("fd00::7", 64)];
        assert_eq!(
            address_sharing_network(v6.iter().copied(), v6_tv),
            Some("fd00::7".parse().unwrap())
        );
        let link_local: IpAddr = "fe80::50".parse().unwrap();
        assert_eq!(
            address_sharing_network(v6.iter().copied(), link_local),
            None
        );
    }

    #[test]
    fn only_a_time_range_from_the_start_is_taken() {
        let range = |text: &'static str| from_start(&HeaderValue::from_static(text));
        assert!(range("npt=0-"));
        assert!(range(" NPT=0.000- "));
        assert!(range("npt=00:00:00.000-"));
        assert!(!range("npt=10.0-"));
        assert!(!range("npt=0-30"));
        assert!(!range("npt=-"));
        assert!(!range("bytes=0-"));
    }

    #[test]
    fn urls_carry_the_extension_of_the_types_the_app_casts() {
        assert_eq!(extension("audio/flac"), ".flac");
        assert_eq!(extension("Audio/X-FLAC"), ".flac");
        assert_eq!(extension("audio/mp4"), ".m4a");
        assert_eq!(extension("image/jpeg"), ".jpg");
        assert_eq!(extension("audio/x-unknown"), "");
    }

    #[test]
    fn file_urls_decode_to_paths() {
        assert_eq!(percent_decode("/a%20b/%E3%81%82.flac"), "/a b/あ.flac");
        assert_eq!(percent_decode("/100%"), "/100%");
    }
}
