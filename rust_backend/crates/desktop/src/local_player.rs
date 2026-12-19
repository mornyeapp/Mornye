//! Opt-in, loopback-only transport for desktop accessories. A separate
//! endpoint from Link: no discovery, catalog, file paths or generic RPC.
use crate::call::CallError;
use http_body_util::Full;
use hyper::body::Bytes;
use hyper::server::conn::http1;
use hyper::service::service_fn;
use hyper::{Method, Request, Response, StatusCode, header};
use hyper_util::rt::TokioIo;
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::collections::HashMap;
use std::convert::Infallible;
use std::net::{Ipv4Addr, TcpListener};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::Duration;
use subtle::ConstantTimeEq;
use tokio::sync::{Semaphore, oneshot};
use tokio::time::timeout;

const PORT: u16 = 47821;
type Waiting = Arc<Mutex<HashMap<u64, oneshot::Sender<Value>>>>;
type Body = Full<Bytes>;

struct Server {
    stop: oneshot::Sender<()>,
    worker: thread::JoinHandle<()>,
}

impl Server {
    fn stop(self) {
        let _ = self.stop.send(());
        let _ = self.worker.join();
    }
}

#[derive(Default)]
pub(crate) struct LocalPlayer {
    server: Mutex<Option<Server>>,
    waiting: Waiting,
}

impl LocalPlayer {
    pub(crate) fn start(&self, digest: &str, session: &str) -> Result<(), CallError> {
        self.listen(PORT, digest, session, |args| {
            crate::runtime::inbound("localPlayerRequest", args);
        })
        .map(|_| ())
    }

    fn listen(
        &self,
        port: u16,
        digest: &str,
        session: &str,
        emit: impl Fn(Value) + Send + Sync + 'static,
    ) -> Result<u16, CallError> {
        if digest.len() != 64
            || !digest.bytes().all(|b| b.is_ascii_hexdigit())
            || session.is_empty()
        {
            return Err(CallError::invalid_arguments(
                "Invalid local player configuration",
            ));
        }
        let mut slot = self.server.lock().expect("player server");
        if let Some(server) = slot.take() {
            server.stop();
        }
        let socket = TcpListener::bind((Ipv4Addr::LOCALHOST, port)).map_err(CallError::failure)?;
        let bound = socket.local_addr().map_err(CallError::failure)?;
        socket.set_nonblocking(true).map_err(CallError::failure)?;
        let runtime = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .map_err(CallError::failure)?;
        let listener = {
            let _entered = runtime.enter();
            tokio::net::TcpListener::from_std(socket).map_err(CallError::failure)?
        };
        let (stop, mut stopped) = oneshot::channel();
        let api = Arc::new(Api {
            digest: digest.to_owned(),
            session: session.to_owned(),
            waiting: self.waiting.clone(),
            emit: Box::new(emit),
        });
        let worker = thread::Builder::new()
            .name("local-player".into())
            .spawn(move || {
                runtime.block_on(async {
                    let permits = Arc::new(Semaphore::new(12));
                    loop {
                        let accepted = tokio::select! {
                            _ = &mut stopped => break,
                            next = listener.accept() => next,
                        };
                        let Ok((socket, _)) = accepted else {
                            tokio::time::sleep(Duration::from_millis(100)).await;
                            continue;
                        };
                        let Ok(permit) = permits.clone().try_acquire_owned() else {
                            continue;
                        };
                        let api = api.clone();
                        tokio::spawn(async move {
                            let _permit = permit;
                            let service = service_fn(move |request| api.clone().handle(request));
                            let connection = http1::Builder::new()
                                .keep_alive(false)
                                .max_buf_size(8192)
                                .serve_connection(TokioIo::new(socket), service);
                            let _ = timeout(Duration::from_secs(5), connection).await;
                        });
                    }
                });
                // Dropping this private runtime also cancels existing connections.
            })
            .map_err(CallError::failure)?;
        *slot = Some(Server { stop, worker });
        Ok(bound.port())
    }

    pub(crate) fn stop(&self) {
        if let Some(server) = self.server.lock().expect("player server").take() {
            server.stop();
        }
    }

    pub(crate) fn reply(&self, args: &Value) {
        if let Some(id) = args["id"].as_u64()
            && let Some(sender) = self.waiting.lock().expect("player replies").remove(&id)
        {
            let _ = sender.send(args["result"].clone());
        }
    }
}

struct Api {
    digest: String,
    session: String,
    waiting: Waiting,
    emit: Box<dyn Fn(Value) + Send + Sync>,
}

// Remove pending requests even on a client disconnect or server shutdown.
struct Pending(u64, Waiting);
impl Drop for Pending {
    fn drop(&mut self) {
        self.1.lock().expect("player replies").remove(&self.0);
    }
}

fn route<B>(request: &Request<B>, digest: &str) -> Result<&'static str, StatusCode> {
    let headers = request.headers();
    if headers.contains_key(header::ORIGIN) {
        return Err(StatusCode::FORBIDDEN);
    }
    let token = headers
        .get(header::AUTHORIZATION)
        .and_then(|h| h.to_str().ok())
        .and_then(|value| value.strip_prefix("Bearer "))
        .ok_or(StatusCode::UNAUTHORIZED)?;
    let hash = token_digest(token);
    if !bool::from(hash.as_bytes().ct_eq(digest.as_bytes())) {
        return Err(StatusCode::UNAUTHORIZED);
    }
    if request.uri().query().is_some()
        || headers.contains_key(header::TRANSFER_ENCODING)
        || headers
            .get(header::CONTENT_LENGTH)
            .is_some_and(|h| h != "0")
    {
        return Err(StatusCode::BAD_REQUEST);
    }
    match (request.method(), request.uri().path()) {
        (&Method::GET, "/v1/player") => Ok("status"),
        (&Method::GET, "/v1/artwork") => Ok("artwork"),
        (&Method::POST, path) => [
            "play",
            "pause",
            "playPause",
            "previous",
            "next",
            "volumeUp",
            "volumeDown",
            "lyrics",
            "showLyrics",
            "hideLyrics",
            "shuffle",
            "repeat",
        ]
        .into_iter()
        .find(|name| Some(*name) == path.strip_prefix("/v1/"))
        .ok_or(StatusCode::NOT_FOUND),
        _ => Err(StatusCode::NOT_FOUND),
    }
}

fn token_digest(token: &str) -> String {
    use std::fmt::Write;
    let mut hash = String::with_capacity(64);
    for byte in Sha256::digest(token.as_bytes()) {
        write!(&mut hash, "{byte:02x}").expect("string");
    }
    hash
}

impl Api {
    async fn handle(
        self: Arc<Self>,
        request: Request<hyper::body::Incoming>,
    ) -> Result<Response<Body>, Infallible> {
        static NEXT: AtomicU64 = AtomicU64::new(1);
        let response = |code, body: Value| {
            Response::builder()
                .status(code)
                .header(header::CONTENT_TYPE, "application/json")
                .header(header::CACHE_CONTROL, "no-store")
                .body(Full::new(Bytes::from(body.to_string())))
                .expect("player response")
        };
        let op = match route(&request, &self.digest) {
            Ok(op) => op,
            Err(code) => return Ok(response(code, Value::Null)),
        };
        let id = NEXT.fetch_add(1, Ordering::Relaxed);
        let (sender, receiver) = oneshot::channel();
        self.waiting
            .lock()
            .expect("player replies")
            .insert(id, sender);
        let _pending = Pending(id, self.waiting.clone());
        (self.emit)(json!({"session": self.session, "id": id, "op": op}));
        Ok(match timeout(Duration::from_secs(3), receiver).await {
            Ok(Ok(result)) if !result.is_null() => response(StatusCode::OK, result),
            _ => response(StatusCode::SERVICE_UNAVAILABLE, Value::Null),
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::{Read, Write};
    use std::net::TcpStream;

    fn send(port: u16, method: &str, path: &str, headers: &str) -> String {
        let mut socket = TcpStream::connect((Ipv4Addr::LOCALHOST, port)).unwrap();
        socket
            .set_read_timeout(Some(Duration::from_secs(6)))
            .unwrap();
        write!(
            socket,
            "{method} {path} HTTP/1.1\r\nHost: 127.0.0.1:{port}\r\n{headers}\r\n"
        )
        .unwrap();
        let mut response = String::new();
        socket.read_to_string(&mut response).unwrap();
        response
    }

    #[test]
    fn authenticated_loopback_only_accepts_player_operations() {
        let player = Arc::new(LocalPlayer::default());
        let weak = Arc::downgrade(&player);
        let port = player
            .listen(0, &token_digest("secret"), "session", move |args| {
                assert_eq!(args["session"], "session");
                weak.upgrade()
                    .unwrap()
                    .reply(&json!({"id": args["id"], "result": args["op"]}));
            })
            .unwrap();
        let auth = "Authorization: Bearer secret\r\n";
        for (method, path, headers, code) in [
            ("GET", "/v1/player", "", "401"),
            ("POST", "/v1/next", "Authorization: Bearer wrong\r\n", "401"),
            (
                "GET",
                "/v1/player",
                "Origin: https://example.org\r\nAuthorization: Bearer secret\r\n",
                "403",
            ),
            ("POST", "/v1/next?token=secret", auth, "400"),
            ("GET", "/v1/next", auth, "404"),
            ("POST", "/v1/linkStart", auth, "404"),
        ] {
            assert!(send(port, method, path, headers).starts_with(&format!("HTTP/1.1 {code}")));
        }
        assert!(send(port, "GET", "/v1/player", auth).ends_with("\"status\""));
        assert!(send(port, "GET", "/v1/artwork", auth).ends_with("\"artwork\""));
        for op in [
            "play",
            "pause",
            "playPause",
            "previous",
            "next",
            "volumeUp",
            "volumeDown",
            "lyrics",
            "showLyrics",
            "hideLyrics",
            "shuffle",
            "repeat",
        ] {
            assert!(send(port, "POST", &format!("/v1/{op}"), auth).ends_with(&format!("\"{op}\"")));
        }
        player
            .listen(port, &token_digest("changed"), "other", |_| {})
            .unwrap();
        assert!(send(port, "POST", "/v1/next", auth).starts_with("HTTP/1.1 401"));
        player.stop();
        assert!(TcpStream::connect((Ipv4Addr::LOCALHOST, port)).is_err());
    }
}
