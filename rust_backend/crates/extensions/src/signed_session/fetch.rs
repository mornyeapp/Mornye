use super::coordinator::SignedSessionClient;
use super::protocol::{self, ErrorContract};
use serde_json::Value;
use std::collections::BTreeMap;
use std::sync::Arc;
use std::time::{Duration, Instant};
use zeroize::Zeroizing;

// Only the last issue in this VM is eligible for an explicit replacement.
// Remove it before redemption, including on cancellation and unknown outcomes.
pub(super) struct IssuedTicket {
    id: Zeroizing<String>,
    handle: Option<String>,
    generation: String,
    body: Zeroizing<String>,
    timeout: Option<Duration>,
}

fn ticket_id(bytes: &[u8]) -> Option<Zeroizing<String>> {
    let fields = protocol::object_fields(bytes, &["ticket_id", "ticket"], &[], &[]).ok()?;
    let id = fields
        .get("ticket_id")
        .or_else(|| fields.get("ticket"))?
        .as_str()?;
    if id.is_empty() || id.len() > 4096 || !id.bytes().all(|c| c.is_ascii_graphic()) {
        return None;
    }
    Some(Zeroizing::new(id.to_owned()))
}

impl SignedSessionClient {
    pub fn signed_fetch(
        self: &Arc<Self>,
        method: &str,
        path: &str,
        body: &str,
        headers: &BTreeMap<String, String>,
        check: impl Fn() -> Result<(), String>,
    ) -> Result<Value, String> {
        self.signed_fetch_with_timeout(method, path, body, headers, None, None, check)
    }

    #[allow(clippy::too_many_arguments)]
    pub(crate) fn signed_fetch_with_timeout(
        self: &Arc<Self>,
        method: &str,
        path: &str,
        body: &str,
        headers: &BTreeMap<String, String>,
        timeout: Option<Duration>,
        lease: Option<&Arc<mornye_core::cancellation::RequestLease>>,
        check: impl Fn() -> Result<(), String>,
    ) -> Result<Value, String> {
        let advertised = self.authorize(&check)?;
        let method = method.trim().to_uppercase();
        let route = path.split('?').next().unwrap_or_default();
        if super::migration::reserved(route) {
            return Err("reserved signed route".into());
        }
        if self.host_managed() {
            let endpoints = &self.config.endpoints;
            if route
                .trim_matches('/')
                .to_ascii_lowercase()
                .starts_with("pow/")
                || !route.starts_with('/')
                || route.contains("//")
                || route.contains("..")
                || !route
                    .bytes()
                    .all(|c| c.is_ascii_alphanumeric() || b"/.-_".contains(&c))
                || [
                    &endpoints.bootstrap,
                    &endpoints.exchange,
                    &endpoints.refresh,
                    &endpoints.challenge,
                ]
                .iter()
                .any(|auth| route.trim_end_matches('/').eq_ignore_ascii_case(auth))
            {
                return Err("reserved or invalid signed route".into());
            }
        }
        let ticket_header = format!("{}Ticket", self.config.header_prefix);
        let ticket = headers
            .iter()
            .find(|(key, _)| key.eq_ignore_ascii_case(&ticket_header));
        let ticketed = ticket.is_some();
        let mint = method == "POST"
            && path == self.config.endpoints.tickets
            && !path.is_empty()
            && headers.is_empty()
            && body.len() <= 4096;
        let mut issued = if mint || ticketed {
            self.issued.lock().expect("issued ticket").take()
        } else {
            None
        };
        if self.host_managed() && ticketed && issued.is_none() {
            return Err("no pending ticket for this operation".into());
        }
        if mint {
            self.diagnostic("ticket request");
        }
        let mut record = {
            let _state = self.scope.lock().expect("signed session coordinator lock");
            self.load()?
        };
        if mint {
            self.schedule_migration(&record);
        }
        // A ticket belongs to the issuing session. Do not rotate that session
        // between issue and redemption, or change it during a busy retry.
        if !ticketed && record.refresh_due(&self.config, self.registry.auth.now()) {
            let _ = self.refresh(&check);
            self.check(&check)?;
        }
        let mut download = None;
        {
            let mut state = self.scope.lock().expect("signed session coordinator lock");
            if !ticketed && record.refresh_due(&self.config, self.registry.auth.now()) {
                record = self.load()?;
            }
            if !record.usable(self.registry.auth.now()) || state.blocked(&record) {
                drop(state);
                let url = self.bootstrap(&check, lease)?;
                if !url.is_empty() {
                    return Ok(self.verification_required(url));
                }
                let state = self.scope.lock().expect("signed session coordinator lock");
                record = self.load()?;
                if !record.usable(self.registry.auth.now()) || state.blocked(&record) {
                    return Err("gateway did not issue a usable session".into());
                }
            } else if ticketed
                && path == route
                && super::pow::song_initiation(&method, route)
                && !headers.keys().any(|k| k.eq_ignore_ascii_case("range"))
            {
                download = self.download_binding(&mut state, &record, advertised, lease);
            }
        }
        let mut request_headers = std::borrow::Cow::Borrowed(headers);
        if let (Some(saved), Some((key, id))) = (&issued, ticket) {
            if saved.handle.as_deref().unwrap_or(&saved.id) != id
                || saved.generation != record.generation()
            {
                return Err("ticket does not match issuing session".into());
            }
            if saved.handle.is_some() {
                request_headers
                    .to_mut()
                    .insert(key.clone(), saved.id.to_string());
            }
        }
        let started = Instant::now();
        let mut session_retries = 0;
        let mut provider_retries = 0;
        let mut request_auth_retry = false;
        loop {
            let result = self.signed_request(
                &record,
                &method,
                path,
                body,
                &request_headers,
                download.as_ref(),
                timeout,
                &check,
            );
            let mut response = match result {
                Err(_) if mint || (ticketed && !self.config.endpoints.tickets.is_empty()) => {
                    self.check(&check)?;
                    self.diagnostic("signed operation outcome unknown");
                    return Err("Network request interrupted during download resolution".into());
                }
                other => other?,
            };
            if let Some(binding) = &download {
                binding.accept(self, &response, &record, lease, &check);
            }
            if mint
                && response.status == 200
                && let Some(id) = ticket_id(&response.body)
            {
                // The extension can pass this one-use handle back to its
                // own runtime without ever seeing the gateway credential.
                let handle = if self.host_managed() {
                    let handle = protocol::random_hex(16)?;
                    let mut visible = serde_json::json!({"ticket_id":handle});
                    if let Ok(fields) =
                        protocol::object_fields(&response.body, &[], &[], &["expires_in"])
                        && let Some(expires) = fields.get("expires_in")
                    {
                        visible["expires_in"] = expires.clone();
                    }
                    response.body = visible.to_string().into_bytes();
                    response.headers.clear();
                    Some(handle)
                } else {
                    None
                };
                *self.issued.lock().expect("issued ticket") = Some(IssuedTicket {
                    id,
                    handle,
                    generation: record.generation(),
                    body: Zeroizing::new(body.to_owned()),
                    timeout,
                });
            }
            let contract = if (200..300).contains(&response.status) {
                ErrorContract::default()
            } else {
                ErrorContract::parse(&response.body)
            };
            let now = self.registry.auth.now();
            if response.status == 403 && contract.code == "CLOCK_SKEW" {
                return Err("CLOCK_SKEW".into());
            }
            if contract.replace_ticket(response.status)
                && method == "POST"
                && let (Some(saved), Some((key, _))) = (issued.take(), ticket)
            {
                let delay =
                    protocol::provider_delay(protocol::retry_seconds(&response, &contract, now), 0);
                if started.elapsed().saturating_add(delay) >= Duration::from_secs(50) {
                    return Ok(protocol::response_value(response, &contract, now));
                }
                self.wait(delay, &check)?;
                {
                    let state = self.scope.lock().expect("signed session coordinator lock");
                    if !self.load()?.same_session(&record)
                        || state.blocked(&record)
                        || !record.usable(self.registry.auth.now())
                    {
                        return Err("ticket session changed".into());
                    }
                }
                self.diagnostic("gateway authorized ticket replacement");
                let replacement = self.signed_request(
                    &record,
                    "POST",
                    &self.config.endpoints.tickets,
                    &saved.body,
                    &BTreeMap::new(),
                    None,
                    saved.timeout,
                    &check,
                )?;
                if replacement.status != 200 {
                    let failure = ErrorContract::parse(&replacement.body);
                    return Ok(protocol::response_value(
                        replacement,
                        &failure,
                        self.registry.auth.now(),
                    ));
                }
                let id = ticket_id(&replacement.body)
                    .filter(|id| id != &saved.id)
                    .ok_or("invalid replacement ticket")?;
                request_headers.to_mut().insert(key.clone(), id.to_string());
                continue;
            }
            let busy = contract.busy(response.status);
            if busy || contract.provider_retry(response.status) {
                let delay = protocol::provider_delay(
                    protocol::retry_seconds(&response, &contract, now),
                    provider_retries,
                );
                if provider_retries >= (if busy { 4 } else { 2 })
                    || started.elapsed().saturating_add(delay) >= Duration::from_secs(50)
                {
                    return Ok(protocol::response_value(response, &contract, now));
                }
                provider_retries += 1;
                self.diagnostic("waiting for signed operation retry");
                self.wait(delay, &check)?;
                continue;
            }
            if contract.request_auth_invalid(response.status) {
                let _state = self.scope.lock().expect("signed session coordinator lock");
                let latest = self.load()?;
                if !ticketed
                    && !request_auth_retry
                    && latest.usable(self.registry.auth.now())
                    && !latest.same_session(&record)
                {
                    request_auth_retry = true;
                    record = latest;
                    continue;
                }
                return Ok(protocol::response_value(response, &contract, now));
            }
            let action = contract.gateway_action(response.status);
            if action.is_empty() || session_retries >= 1 {
                return Ok(protocol::response_value(response, &contract, now));
            }
            let mut state = self.scope.lock().expect("signed session coordinator lock");
            let mut latest = self.load()?;
            if latest.usable(self.registry.auth.now()) && !latest.same_session(&record) {
                if ticketed || session_retries >= 1 {
                    return Err("signed-session retry limit reached".into());
                }
                session_retries += 1;
                record = latest;
                continue;
            }
            if action == "bootstrap_session" && latest.same_session(&record) {
                state.pow_session = None;
                state.blocked_generation.clear();
                latest.clear();
                self.store.save(&latest)?;
            } else if action == "verify" && latest.same_session(&record) {
                state.pow_session = None;
                state.blocked_generation = record.generation();
            }
            drop(state);
            let url = self.bootstrap(&check, lease)?;
            if !url.is_empty() {
                return Ok(self.verification_required(url));
            }
            let _state = self.scope.lock().expect("signed session coordinator lock");
            let bootstrapped = self.load()?;
            if !ticketed
                && bootstrapped.usable(self.registry.auth.now())
                && !bootstrapped.same_session(&record)
                && session_retries < 1
            {
                session_retries += 1;
                record = bootstrapped;
                continue;
            }
            return Ok(protocol::response_value(response, &contract, now));
        }
    }
}

#[cfg(test)]
mod signed_session_mint_tests {
    use crate::auth::AuthRegistry;
    use crate::manifest::SignedSession;
    use crate::signed_session::SignedRegistry;
    use mornye_network::NetworkService;
    use std::collections::BTreeMap;
    use std::net::TcpListener;
    use std::sync::Arc;
    use std::sync::atomic::{AtomicBool, Ordering};
    use std::time::{Duration, Instant};

    #[test]
    fn bootstrap_failure_does_not_create_a_challenge_for_missing_expired_or_blocked_sessions() {
        let directory = tempfile::tempdir().unwrap();
        let network = NetworkService::new().unwrap();
        let registry = SignedRegistry::new(directory.path(), Arc::new(AuthRegistry::default()));
        let client = registry
            .session(
                "example.session",
                SignedSession {
                    namespace: "example-session".into(),
                    base_url: "https://127.0.0.1".into(),
                    ..Default::default()
                },
                network.native_session(Duration::from_secs(2)),
            )
            .unwrap();
        // Private network access stays denied, so bootstrap fails without
        // contacting a real gateway or depending on an external service.
        for state in ["missing", "expired", "blocked"] {
            let mut record = client.load().unwrap();
            if state != "missing" {
                record.session_id = "example-session-id".into();
                record.session_secret = "example-session-secret".into();
                record.expires_at = if state == "expired" {
                    "2000-01-01T00:00:00Z"
                } else {
                    "2099-01-01T00:00:00Z"
                }
                .into();
                client.store.save(&record).unwrap();
            }
            if state == "blocked" {
                client.scope.lock().unwrap().blocked_generation = record.generation();
            }
            let result = client
                .signed_fetch("GET", "/track", "", &BTreeMap::new(), || Ok(()))
                .unwrap_err();
            assert!(result.contains("network request"), "{state}");
            assert!(registry.auth.pending("example.session").is_none());
            assert!(client.take_verification_url().is_empty());
        }
    }

    #[test]
    fn signed_fetch_does_not_turn_in_flight_cancellation_into_verification() {
        let directory = tempfile::tempdir().unwrap();
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        listener.set_nonblocking(true).unwrap();
        let base_url = format!("https://{}", listener.local_addr().unwrap());
        let cancelled = Arc::new(AtomicBool::new(false));
        let cancel = Arc::clone(&cancelled);
        let server = std::thread::spawn(move || {
            let deadline = Instant::now() + Duration::from_secs(5);
            while Instant::now() < deadline {
                match listener.accept() {
                    Ok((stream, _)) => {
                        cancel.store(true, Ordering::Release);
                        drop(stream);
                        return;
                    }
                    Err(error) if error.kind() == std::io::ErrorKind::WouldBlock => {
                        std::thread::sleep(Duration::from_millis(1));
                    }
                    Err(error) => panic!("session fixture accept: {error}"),
                }
            }
            panic!("bootstrap did not contact the session fixture");
        });
        let network = NetworkService::new().unwrap();
        network.set_allow_private_network(true);
        let registry = SignedRegistry::new(directory.path(), Arc::new(AuthRegistry::default()));
        let client = registry
            .session(
                "example.session",
                SignedSession {
                    namespace: "example-session".into(),
                    base_url,
                    ..Default::default()
                },
                network.native_session(Duration::from_secs(2)),
            )
            .unwrap();
        let result = client.signed_fetch("GET", "/track", "", &BTreeMap::new(), || {
            if cancelled.load(Ordering::Acquire) {
                Err("download cancelled".into())
            } else {
                Ok(())
            }
        });
        server.join().unwrap();
        assert_eq!(result.unwrap_err(), "download cancelled");
    }
}
