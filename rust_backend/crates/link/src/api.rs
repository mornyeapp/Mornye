//! Request routing (contract sections 3, 4 and 6.1):
//! - `/rest/<method>` and `/rest/<method>.view`, GET or POST with a form body
//!   merged after the query: Subsonic authentication, then the Subsonic layer;
//! - `GET /mornye/v1/info`, `POST /mornye/v1/pair/start` and `pair/finish`,
//!   no authentication;
//! - `POST /mornye/v1/pair`, how versions before 5.6.0 pair: only tells the
//!   phone to update;
//! - `POST /mornye/v1/pair/request` and `pair/wait`, no authentication, when
//!   the host announces `pair.request` (else 404);
//! - `GET /mornye/v1/ws`, the WebSocket;
//! - `PUT /mornye/v1/files/<name>`: Bearer authentication, then the body is
//!   stored as a received song file;
//! - any other `/mornye/v1/<op>`: Bearer authentication, then forwarded to
//!   the app as `linkRequest` with `_method` added to the arguments.
//!
//! Each authenticated path then asks [`permissions`] what the device may do;
//! a refusal answers 403 `forbidden` (Subsonic: error 50).

use crate::compare;
use crate::files::{self, ReceiveError};
use crate::pair_requests::{RequestError, Status};
use crate::pairing::PairError;
use crate::pake::{Context, Method as PairMethod};
use crate::permissions::{self, Grant, Need, Permissions, Refusal, Surface};
use crate::server::{MAX_BODY, State};
use crate::store::DeviceRecord;
use crate::types::{Device, HttpResponse, SubsonicRequest, json};
use crate::{auth, source, subsonic, ws};
use bytes::Bytes;
use http::{HeaderMap, Method, header};
use http_body_util::{BodyExt, LengthLimitError, Limited};
use hyper::body::Incoming;
use serde_json::{Map, Value, json as object};
use std::net::IpAddr;
use std::sync::Arc;

/// The longest accepted `deviceId` in a pairing request.
const MAX_DEVICE_ID: usize = 200;
/// Pairing keeps this many characters of a device's name and platform.
const MAX_NAME: usize = 80;
const MAX_PLATFORM: usize = 40;

/// Answers one request.
pub(crate) async fn route(
    state: &Arc<State>,
    peer: IpAddr,
    request: http::Request<Incoming>,
) -> HttpResponse {
    let path = request.uri().path().to_owned();
    if let Some(method) = path.strip_prefix("/rest/") {
        return rest(state, method, request).await;
    }
    let Some(op) = path.strip_prefix("/mornye/v1/") else {
        return not_found();
    };
    if let Some(name) = op.strip_prefix("files/") {
        return upload(state, name, request).await;
    }
    match op {
        "info" if request.method() == Method::GET => info(state),
        "pair" if request.method() == Method::POST => update_to_pair(),
        "pair/start" if request.method() == Method::POST => pair_start(state, peer, request).await,
        "pair/finish" if request.method() == Method::POST => {
            pair_finish(state, peer, request).await
        }
        "pair/request" | "pair/reveal" | "pair/wait" if !state.pairs_on_request() => not_found(),
        "pair/request" if request.method() == Method::POST => {
            pair_request(state, peer, request).await
        }
        "pair/reveal" if request.method() == Method::POST => {
            pair_reveal(state, peer, request).await
        }
        "pair/wait" if request.method() == Method::POST => pair_wait(state, request).await,
        "ws" if request.method() == Method::GET => {
            match auth::bearer(&state.store, request.headers()) {
                Some(device) => match permissions::check(&device, Surface::Mornye, Need::Nothing) {
                    Ok(()) => ws::upgrade(state, device, request),
                    Err(refusal) => forbidden(&refusal),
                },
                None => unauthorized(),
            }
        }
        "info" | "pair" | "pair/start" | "pair/finish" | "pair/request" | "pair/reveal"
        | "pair/wait" | "ws" => method_not_allowed(),
        _ => forward(state, op, request).await,
    }
}

async fn rest(state: &Arc<State>, method: &str, request: http::Request<Incoming>) -> HttpResponse {
    if method.contains('/') {
        return not_found();
    }
    if !matches!(*request.method(), Method::GET | Method::HEAD | Method::POST) {
        return method_not_allowed();
    }
    let method = method.strip_suffix(".view").unwrap_or(method).to_owned();
    let (parts, body) = request.into_parts();
    let mut params: Vec<(String, String)> = parts
        .uri
        .query()
        .map(|query| {
            url::form_urlencoded::parse(query.as_bytes())
                .into_owned()
                .collect()
        })
        .unwrap_or_default();
    if parts.method == Method::POST && is_form(&parts.headers) {
        match read_body(&parts.headers, body).await {
            Ok(bytes) => params.extend(url::form_urlencoded::parse(&bytes).into_owned()),
            Err(error) => return error.response(),
        }
    }
    match auth::subsonic(&state.store, &params) {
        Ok(record) => {
            state.store.touch(&record.device_id);
            let need = permissions::for_subsonic(&method);
            if let Err(refusal) = permissions::check(&record, Surface::Subsonic, need) {
                let version = &state.shared.config.app_version;
                return subsonic::refused(version, &params, &method, refusal.permission);
            }
            let request = SubsonicRequest {
                method,
                params,
                headers: parts.headers,
                device: record.device(),
                grant: record.grant(),
            };
            subsonic::handle(&state.shared, request).await
        }
        // OpenSubsonic requires the extension list without credentials, so
        // clients can learn the supported auth methods first.
        Err(_) if method == "getOpenSubsonicExtensions" => {
            let request = SubsonicRequest {
                method,
                params,
                headers: parts.headers,
                device: Device {
                    device_id: String::new(),
                    name: String::new(),
                    platform: String::new(),
                },
                grant: Grant::Only(Permissions::NONE),
            };
            subsonic::handle(&state.shared, request).await
        }
        Err((code, message)) => {
            subsonic::error_response(&state.shared.config.app_version, &params, code, message)
        }
    }
}

/// `GET /mornye/v1/info`: what a phone checks before pairing.
fn info(state: &State) -> HttpResponse {
    let mut info = object!({
        "serverId": state.shared.server_id,
        "name": state.name(),
        "protocol": 1,
        "appVersion": state.shared.config.app_version,
        "fingerprint": state.fingerprint,
        "pairing": state.pairing.is_open(),
    });
    state.shared.config.announce(&mut info);
    json(200, &info)
}

/// `POST /mornye/v1/pair`, how versions before 5.6.0 pair: their proof lets
/// anyone in between find the PIN, so nothing reads it any more. They show
/// "Update Mornye on both devices" only for a reply that names another
/// server; every error status reads as "Pairing failed". They save nothing.
fn update_to_pair() -> HttpResponse {
    json(
        200,
        &object!({
            "error": "update_required",
            "message": "Pairing needs the current version of Mornye",
            "apiKey": "update_required",
            "serverId": "update_required",
        }),
    )
}

/// `POST /mornye/v1/pair/start` `{"deviceId","method","message"}`: the first
/// half of pairing with a PIN. Answers `{"session","message"}`.
async fn pair_start(
    state: &Arc<State>,
    peer: IpAddr,
    request: http::Request<Incoming>,
) -> HttpResponse {
    let body = match json_object(request).await {
        Ok(body) => body,
        Err(error) => return error.response(),
    };
    let text = |key: &str| body.get(key).and_then(Value::as_str).unwrap_or("");
    let device_id = text("deviceId");
    if device_id.trim().is_empty() || device_id.len() > MAX_DEVICE_ID {
        return invalid("deviceId is required");
    }
    let Some(method) = PairMethod::from_name(text("method")) else {
        return invalid("Unknown method");
    };
    let context = Context {
        method,
        device_id: device_id.to_owned(),
        server_id: state.shared.server_id.clone(),
        fingerprint: state.fingerprint.clone(),
    };
    let (result, ended) = state.pairing.start(peer, &context, text("message"));
    if let Some(reason) = ended {
        state.emit_pairing_ended(reason);
    }
    match result {
        Ok(started) => json(
            200,
            &object!({"session": started.session, "message": started.message}),
        ),
        Err(error) => pairing_refused(error),
    }
}

/// `POST /mornye/v1/pair/finish` `{"session","name","platform","confirm"}`:
/// checks the phone's confirmation, stores the device and answers this
/// computer's own confirmation with the API key.
async fn pair_finish(
    state: &Arc<State>,
    peer: IpAddr,
    request: http::Request<Incoming>,
) -> HttpResponse {
    let body = match json_object(request).await {
        Ok(body) => body,
        Err(error) => return error.response(),
    };
    let text = |key: &str| body.get(key).and_then(Value::as_str).unwrap_or("");
    let (result, ended) =
        state
            .pairing
            .finish(peer, text("session"), text("confirm"), |device_id| {
                let (name, platform) = introduction(&body, device_id);
                state.store.upsert(device_id, &name, &platform, true)
            });
    if let Ok((record, _)) = &result {
        state.emit_paired(record);
    }
    if let Some(reason) = ended {
        state.emit_pairing_ended(reason);
    }
    match result {
        Ok((record, confirm)) => json(
            200,
            &object!({
                "confirm": confirm,
                "apiKey": record.api_key,
                "serverId": state.shared.server_id,
                "name": state.name(),
                "fingerprint": state.fingerprint,
            }),
        ),
        Err(error) => pairing_refused(error),
    }
}

fn pairing_refused(error: PairError) -> HttpResponse {
    match error {
        PairError::RateLimited => json(429, &object!({"error": "rate_limited"})),
        PairError::Closed => json(403, &object!({"error": "pairing_closed"})),
        PairError::NoSession => json(403, &object!({"error": "session_expired"})),
        PairError::BadProof => json(403, &object!({"error": "bad_proof"})),
        PairError::Invalid => invalid("The message is not a pairing message"),
        PairError::Failed(message) => {
            json(500, &object!({"error": "internal", "message": message}))
        }
    }
}

/// The name and platform a pairing device gives itself, shortened; its ID
/// stands in for a missing name.
fn introduction(body: &Map<String, Value>, device_id: &str) -> (String, String) {
    let text = |key: &str, limit: usize, fallback: &str| -> String {
        let text: String = body
            .get(key)
            .and_then(Value::as_str)
            .map_or("", str::trim)
            .chars()
            .take(limit)
            .collect();
        if text.is_empty() {
            fallback.to_owned()
        } else {
            text
        }
    };
    (
        text("name", MAX_NAME, device_id),
        text("platform", MAX_PLATFORM, "unknown"),
    )
}

/// `POST /mornye/v1/pair/request` `{"deviceId","commitment"}`: the start of
/// pairing without a PIN. Answers `{"requestId","value"}`, this computer's
/// random value; nobody is asked before `pair/reveal`.
async fn pair_request(
    state: &Arc<State>,
    peer: IpAddr,
    request: http::Request<Incoming>,
) -> HttpResponse {
    let body = match json_object(request).await {
        Ok(body) => body,
        Err(error) => return error.response(),
    };
    let text = |key: &str| body.get(key).and_then(Value::as_str).unwrap_or("");
    let device_id = text("deviceId");
    if device_id.trim().is_empty() || device_id.len() > MAX_DEVICE_ID {
        return invalid("deviceId is required");
    }
    let Some(commitment) = compare::decode(text("commitment")) else {
        return invalid("commitment is required");
    };
    match state.pair_requests.start(device_id, commitment, peer) {
        Ok(asked) => json(
            200,
            &object!({
                "requestId": asked.request_id,
                "value": compare::encode(&asked.value),
            }),
        ),
        Err(error) => request_refused(error),
    }
}

/// `POST /mornye/v1/pair/reveal`
/// `{"requestId","deviceId","name","platform","value"}`: the value the phone
/// committed to. A wrong one is refused (403 `bad_reveal`) and never shown.
/// Approved at once (200, with the API key and `"compared":false`) for a new
/// phone on a trusted network, within the limits of
/// [`crate::pair_requests::PairRequests::take_automatic`]; otherwise 202
/// `{"status":"pending","requestId","expiresMs"}` and the app asks a person
/// (`linkPairRequest`, with the code to compare). 429 when another device
/// waits from that address or [`crate::pair_requests::MAX_PENDING`] wait.
async fn pair_reveal(
    state: &Arc<State>,
    peer: IpAddr,
    request: http::Request<Incoming>,
) -> HttpResponse {
    let body = match json_object(request).await {
        Ok(body) => body,
        Err(error) => return error.response(),
    };
    let text = |key: &str| body.get(key).and_then(Value::as_str).unwrap_or("");
    let revealed = match state.pair_requests.reveal(
        text("requestId"),
        text("deviceId"),
        peer,
        &state.fingerprint,
        text("value"),
    ) {
        Ok(revealed) => revealed,
        Err(error) => return request_refused(error),
    };
    let device_id = &revealed.device_id;
    let (name, platform) = introduction(&body, device_id);
    // A phone already paired is always asked about: pairing replaces its key.
    if !state.store.contains(device_id) && state.pair_requests.take_automatic(peer) {
        match state.store.insert_new(device_id, &name, &platform) {
            Ok(Some(record)) => {
                state.emit_paired(&record);
                return paired(state, &record, false);
            }
            Ok(None) => {}
            Err(message) => {
                return json(500, &object!({"error": "internal", "message": message}));
            }
        }
    }
    let opened = match state.pair_requests.open(revealed, &name, &platform) {
        Ok(opened) => opened,
        Err(error) => return request_refused(error),
    };
    if let Some(replaced) = &opened.replaced {
        emit_request_ended(state, replaced);
    }
    state.shared.host.event(
        "linkPairRequest",
        object!({
            "requestId": opened.request_id,
            "deviceId": opened.device_id,
            "name": opened.name,
            "platform": opened.platform,
            "address": opened.address.to_string(),
            "code": opened.code,
            "expiresMs": opened.expires_ms,
        }),
    );
    let timer = Arc::clone(state);
    let request_id = opened.request_id.clone();
    state.tasks.spawn(async move {
        tokio::select! {
            _ = tokio::time::sleep(timer.pair_requests.ttl()) => {
                if timer.pair_requests.expire(&request_id) {
                    emit_request_ended(&timer, &request_id);
                }
            }
            _ = timer.shutdown.cancelled() => {}
        }
    });
    json(
        202,
        &object!({
            "status": "pending",
            "requestId": opened.request_id,
            "expiresMs": opened.expires_ms,
        }),
    )
}

/// Closes the question about a request nobody answered in time, or that the
/// phone asked again.
fn emit_request_ended(state: &State, request_id: &str) {
    state.shared.host.event(
        "linkPairRequestEnded",
        object!({"requestId": request_id, "status": "expired"}),
    );
}

fn request_refused(error: RequestError) -> HttpResponse {
    match error {
        RequestError::RateLimited => json(429, &object!({"error": "rate_limited"})),
        RequestError::BadReveal => json(403, &object!({"error": "bad_reveal"})),
        RequestError::NotFound => not_found(),
        RequestError::Failed(message) => {
            json(500, &object!({"error": "internal", "message": message}))
        }
    }
}

/// `POST /mornye/v1/pair/wait` `{"requestId","deviceId"}`: holds the
/// connection until the request is answered, or [`crate::Tuning::pair_wait`]
/// at most, then answers its status: `approved` (with the API key and
/// `"compared":true`), `denied`, `expired` or `pending`. 404 for an unknown
/// request.
async fn pair_wait(state: &Arc<State>, request: http::Request<Incoming>) -> HttpResponse {
    let body = match json_object(request).await {
        Ok(body) => body,
        Err(error) => return error.response(),
    };
    let text = |key: &str| body.get(key).and_then(Value::as_str).unwrap_or("");
    let waited = state
        .pair_requests
        .wait(text("requestId"), text("deviceId"), state.tuning.pair_wait)
        .await;
    match waited {
        Ok(Status::Approved(record)) => paired(state, &record, true),
        Ok(status) => json(200, &object!({"status": status.name()})),
        Err(_) => not_found(),
    }
}

/// The reply to an approved pairing without a PIN. `compared` is false when
/// no person saw the code on this computer.
fn paired(state: &State, record: &DeviceRecord, compared: bool) -> HttpResponse {
    json(
        200,
        &object!({
            "status": "approved",
            "compared": compared,
            "apiKey": record.api_key,
            "serverId": state.shared.server_id,
            "name": state.name(),
            "fingerprint": state.fingerprint,
        }),
    )
}

/// The body as a JSON object.
async fn json_object(request: http::Request<Incoming>) -> Result<Map<String, Value>, BodyError> {
    let (parts, body) = request.into_parts();
    let bytes = read_body(&parts.headers, body).await?;
    match serde_json::from_slice::<Value>(&bytes) {
        Ok(Value::Object(map)) => Ok(map),
        _ => Err(BodyError::NotObject),
    }
}

/// Any other `/mornye/v1/<op>`: forwarded to the app.
async fn forward(state: &Arc<State>, op: &str, request: http::Request<Incoming>) -> HttpResponse {
    let Some(record) = auth::bearer(&state.store, request.headers()) else {
        return unauthorized();
    };
    // Only the server itself asks the app to lend it files.
    if source::is_server_op(op)
        || op
            .split('/')
            .any(|segment| segment.is_empty() || segment == "." || segment == "..")
    {
        return not_found();
    }
    let (parts, body) = request.into_parts();
    let post = match parts.method {
        Method::GET => false,
        Method::POST => true,
        _ => return method_not_allowed(),
    };
    // Refused before the body is read, unless the body decides.
    let early = permissions::for_method(op, post);
    if let Some(need) = early
        && let Err(refusal) = permissions::check(&record, Surface::Mornye, need)
    {
        return forbidden(&refusal);
    }
    let (mut args, method) = if post {
        let bytes = match read_body(&parts.headers, body).await {
            Ok(bytes) => bytes,
            Err(error) => return error.response(),
        };
        if bytes.iter().all(u8::is_ascii_whitespace) {
            (Map::new(), "POST")
        } else {
            match serde_json::from_slice::<Value>(&bytes) {
                Ok(Value::Object(map)) => (map, "POST"),
                _ => return invalid("The body must be a JSON object"),
            }
        }
    } else {
        (query_map(parts.uri.query()), "GET")
    };
    // Checked once the body says what it asks: a cancel needs nothing.
    if early.is_none()
        && let Err(refusal) =
            permissions::check(&record, Surface::Mornye, permissions::for_body(op, &args))
    {
        return forbidden(&refusal);
    }
    args.insert("_method".to_owned(), Value::from(method));
    state.store.touch(&record.device_id);
    match state
        .shared
        .host
        .request(op, &record.device_id, Value::Object(args))
        .await
    {
        Ok(reply) => json(200, &reply),
        Err(error) => json(
            error.http_status(),
            &object!({"error": error.code, "message": error.message}),
        ),
    }
}

/// `PUT /mornye/v1/files/<name>[?for=player|transfers]`: a song file from
/// the phone, streamed to `<state_dir>/received/<name>`. Replies
/// `{"name","size"}`; 413 beyond [`files::MAX_UPLOAD`].
async fn upload(state: &Arc<State>, name: &str, request: http::Request<Incoming>) -> HttpResponse {
    let Some(record) = auth::bearer(&state.store, request.headers()) else {
        return unauthorized();
    };
    let purpose = query_map(request.uri().query())
        .get("for")
        .and_then(Value::as_str)
        .map(str::to_owned);
    let need = permissions::for_upload(purpose.as_deref());
    if let Err(refusal) = permissions::check(&record, Surface::Mornye, need) {
        return forbidden(&refusal);
    }
    // Resumable uploads (contract 13.10, feat/link-resume): refused above
    // before any body is read or hashed.
    if files::names_a_version(request.uri().query()) {
        state.store.touch(&record.device_id);
        let dir = files::received_dir(&state.shared.config.state_dir);
        return files::resumable(&dir, &record.device_id, name, request).await;
    }
    if request.method() != Method::PUT {
        return method_not_allowed();
    }
    if !files::valid_name(name) {
        return invalid("The name must be 32 lowercase hex digits and an audio extension");
    }
    if declared_length(request.headers()).is_some_and(|length| length > files::MAX_UPLOAD) {
        return BodyError::TooLarge.response();
    }
    state.store.touch(&record.device_id);
    let dir = files::received_dir(&state.shared.config.state_dir);
    match files::upload(&dir, name, request.into_body()).await {
        Ok(size) => json(200, &object!({"name": name, "size": size})),
        Err(ReceiveError::TooLarge) => BodyError::TooLarge.response(),
        Err(ReceiveError::Unreadable) => BodyError::Unreadable.response(),
        // 507 `no_space` (contract 13.10, feat/link-resume).
        Err(ReceiveError::Storage(error)) if files::is_full(&error) => files::no_space(),
        Err(ReceiveError::Storage(error)) => json(
            500,
            &object!({"error": "internal", "message": format!("The file could not be saved: {error}")}),
        ),
    }
}

/// The query as a JSON object of strings; a repeated key keeps its last
/// value.
fn query_map(query: Option<&str>) -> Map<String, Value> {
    query
        .map(|query| {
            url::form_urlencoded::parse(query.as_bytes())
                .into_owned()
                .map(|(key, value)| (key, Value::String(value)))
                .collect()
        })
        .unwrap_or_default()
}

fn is_form(headers: &HeaderMap) -> bool {
    headers
        .get(header::CONTENT_TYPE)
        .and_then(|value| value.to_str().ok())
        .and_then(|value| value.split(';').next())
        .is_some_and(|value| {
            value
                .trim()
                .eq_ignore_ascii_case("application/x-www-form-urlencoded")
        })
}

/// Why a request body was refused.
enum BodyError {
    TooLarge,
    Unreadable,
    NotObject,
}

impl BodyError {
    fn response(self) -> HttpResponse {
        match self {
            Self::TooLarge => json(413, &object!({"error": "too_large"})),
            Self::Unreadable => invalid("The body could not be read"),
            Self::NotObject => invalid("The body must be a JSON object"),
        }
    }
}

/// The `Content-Length` the client declared.
fn declared_length(headers: &HeaderMap) -> Option<u64> {
    headers
        .get(header::CONTENT_LENGTH)
        .and_then(|value| value.to_str().ok())
        .and_then(|value| value.parse::<u64>().ok())
}

/// The whole body, at most [`MAX_BODY`] bytes (413 beyond).
async fn read_body(headers: &HeaderMap, body: Incoming) -> Result<Bytes, BodyError> {
    if declared_length(headers).is_some_and(|length| length > MAX_BODY as u64) {
        return Err(BodyError::TooLarge);
    }
    match Limited::new(body, MAX_BODY).collect().await {
        Ok(collected) => Ok(collected.to_bytes()),
        Err(error) if error.downcast_ref::<LengthLimitError>().is_some() => {
            Err(BodyError::TooLarge)
        }
        Err(_) => Err(BodyError::Unreadable),
    }
}

fn unauthorized() -> HttpResponse {
    json(401, &object!({"error": "unauthorized"}))
}

/// 403 `{"error":"forbidden","permission","message"}`: the key is valid,
/// the owner has not allowed this.
fn forbidden(refusal: &Refusal) -> HttpResponse {
    json(403, &refusal.body())
}

fn not_found() -> HttpResponse {
    json(404, &object!({"error": "not_found"}))
}

fn method_not_allowed() -> HttpResponse {
    json(405, &object!({"error": "method_not_allowed"}))
}

fn invalid(message: &str) -> HttpResponse {
    json(400, &object!({"error": "invalid", "message": message}))
}
