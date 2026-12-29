//! Signed session exchanges: preflight, bootstrap, grant completion, and token refresh.

use super::coordinator::{Check, Flight, SignedSessionClient};
use super::pow::{Job, Offer};
use super::protocol::{self, Record};
use crate::auth::{PendingAuthRequest, callback_state};
use mornye_core::cancellation::RequestLease;
use mornye_network::{query, url::UrlParts};
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::collections::BTreeMap;
use std::sync::Arc;
use std::time::{Duration, Instant};
use zeroize::Zeroizing;

enum Bootstrap {
    Session(Box<Record>, Option<Box<Offer>>),
    Challenge {
        url: String,
        callback: String,
        state: String,
    },
}

#[derive(Default)]
struct SessionMetadata {
    account_bound: bool,
    other_access: bool,
}

fn response_record(body: &[u8]) -> Result<(Record, SessionMetadata), String> {
    let mut metadata = SessionMetadata::default();
    let fields = protocol::session_fields(
        body,
        &[
            "session_id",
            "session_secret",
            "expires_at",
            "refresh_after",
            "challenge_id",
            "challenge_url",
            "auth_url",
        ],
        |key| {
            // Check presence, including null, without reading or storing
            // account types or interpreting the gateway's access decisions.
            metadata.account_bound |= key == "auth_type"
                || key == "access_expires_at"
                || key.ends_with("_access_expires_at");
            metadata.other_access |= matches!(
                key,
                "api_key_id" | "initial_access" | "promotion" | "promo" | "device_receipt"
            ) || key.ends_with("_promotion");
        },
    )?;
    let record: Record =
        serde_json::from_value(Value::Object(fields)).map_err(|_| "invalid session response")?;
    if !record.refresh_after.is_empty() && protocol::parse_time(&record.refresh_after).is_none() {
        return Err("invalid session refresh time".into());
    }
    Ok((record, metadata))
}

impl SignedSessionClient {
    pub fn preflight(
        self: &Arc<Self>,
        check: impl Fn() -> Result<(), String>,
    ) -> Result<bool, String> {
        self.preflight_with_lease(None, check)
    }

    pub(crate) fn preflight_with_lease(
        self: &Arc<Self>,
        lease: Option<&Arc<RequestLease>>,
        check: impl Fn() -> Result<(), String>,
    ) -> Result<bool, String> {
        self.authorize(&check)?;
        {
            let state = self.scope.lock().expect("signed session coordinator lock");
            let record = self.load()?;
            if record.usable(self.registry.auth.now()) && !state.blocked(&record) {
                drop(state);
                self.schedule_migration(&record);
                return Ok(false);
            }
        }
        let url = self.bootstrap(&check, lease)?;
        if !url.is_empty() {
            return Ok(true);
        }
        let _state = self.scope.lock().expect("signed session coordinator lock");
        if self.load()?.usable(self.registry.auth.now()) {
            Ok(false)
        } else {
            Err(
                "signed-session bootstrap did not return a session or verification challenge"
                    .into(),
            )
        }
    }

    pub(super) fn bootstrap(
        self: &Arc<Self>,
        check: Check<'_>,
        lease: Option<&Arc<RequestLease>>,
    ) -> Result<String, String> {
        let _permit = self
            .active_device()
            .map(|device| device.acquire(&|| self.check(check)))
            .transpose()?;
        if let Some(pending) = self
            .active_device()
            .and_then(|device| device.pending(&self.registry.auth))
        {
            self.diagnostic("joined device challenge");
            return Ok(pending.auth_url);
        }
        loop {
            self.check(check)?;
            let mut state = self.scope.lock().expect("signed session coordinator lock");
            if self.device_bound() && state.challenge.is_some() {
                state.clear_challenge(&self.registry.auth);
            }
            if let Some(challenge) = state.challenge.as_ref().filter(|challenge| {
                !challenge.auth_url.trim().is_empty()
                    && (0..180_000_000_000)
                        .contains(&(self.registry.auth.now() - challenge.created_at))
            }) {
                let mut pending = challenge.clone();
                pending.extension_id = self.id.clone();
                self.registry.auth.register_pending(pending.clone())?;
                state.pending_ids.insert(self.id.clone());
                return Ok(pending.auth_url);
            }
            if state.challenge.is_some() {
                state.clear_challenge(&self.registry.auth);
            }
            if let Some(pending) = self
                .registry
                .auth
                .pending(&self.id)
                .filter(|pending| !self.device_bound() && !pending.auth_url.trim().is_empty())
            {
                let url = pending.auth_url.clone();
                state.remember(pending);
                return Ok(url);
            }
            let record = self
                .load()
                .map_err(|error| format!("load signed-session bootstrap state: {error}"))?;
            if record.usable(self.registry.auth.now()) && !state.blocked(&record) {
                return Ok(String::new());
            }
            if let Some(flight) = state.bootstrap.clone() {
                drop(state);
                flight.wait(&|| self.check(check))?;
                continue;
            }
            let flight = Arc::new(Flight::default());
            state.bootstrap = Some(Arc::clone(&flight));
            let generation = state.clear_generation;
            drop(state);
            let bootstrap = self.perform_bootstrap(&record, check);
            let mut job = None;
            let mut state = self.scope.lock().expect("signed session coordinator lock");
            let result = (|| {
                let bootstrap = bootstrap?;
                self.check(check)?;
                if state.clear_generation != generation {
                    return Err("signed-session bootstrap was superseded by session clear".into());
                }
                let mut latest = self.load()?;
                if latest.usable(self.registry.auth.now())
                    && !latest.same_session(&record)
                    && !state.blocked(&latest)
                {
                    state.clear_challenge(&self.registry.auth);
                    return Ok(String::new());
                }
                match bootstrap {
                    Bootstrap::Session(record, offer) => {
                        self.diagnostic("bootstrap returned provider session");
                        latest.session_id.clone_from(&record.session_id);
                        latest.session_secret.clone_from(&record.session_secret);
                        latest.expires_at.clone_from(&record.expires_at);
                        latest.refresh_after.clone_from(&record.refresh_after);
                        latest.capabilities.clone_from(&record.capabilities);
                        latest.free_grant.clear();
                        latest.download_pow_package = record.download_pow_package.clone();
                        self.store.save(&latest).map_err(|error| {
                            format!("save bootstrapped signed session: {error}")
                        })?;
                        job = Job::install(&mut state, &self.id, latest, offer.map(|work| *work));
                        state.blocked_generation.clear();
                        state.clear_challenge(&self.registry.auth);
                        Ok(String::new())
                    }
                    Bootstrap::Challenge {
                        url,
                        callback,
                        state: nonce,
                    } => {
                        let pending = PendingAuthRequest {
                            extension_id: self.id.clone(),
                            auth_url: url.clone(),
                            callback_url: callback,
                            state: nonce,
                            created_at: self.registry.auth.now(),
                        };
                        if let Some(device) = self.active_device() {
                            device.remember(&pending)?;
                        }
                        self.registry.auth.register_pending(pending.clone())?;
                        self.diagnostic("gateway requested verification");
                        state.remember(pending);
                        Ok(url)
                    }
                }
            })();
            state.bootstrap = None;
            flight.finish(result.as_ref().map(|_| ()).map_err(Clone::clone));
            drop(state);
            drop(_permit);
            if let Some(job) = job {
                job.start(self, lease, check);
            }
            return result;
        }
    }

    fn perform_bootstrap(&self, record: &Record, check: Check<'_>) -> Result<Bootstrap, String> {
        let url = protocol::endpoint(&self.config, &self.config.endpoints.bootstrap)
            .map_err(|error| format!("build signed-session bootstrap URL: {error}"))?;
        let url = protocol::with_query(
            &url,
            &[
                ("app_version", &self.config.app_version),
                ("install_id", &record.install_id),
            ],
        )?;
        let started = Instant::now();
        let mut attempt = 0;
        let (response, policy, received) = loop {
            let headers = self
                .active_device()
                .map(|device| {
                    device.bootstrap_headers(
                        &self.config.app_version,
                        &record.install_id,
                        self.registry.auth.now(),
                    )
                })
                .transpose()?
                .unwrap_or_default();
            let proof = headers.get("x-mornye-device-proof").cloned();
            let has_receipt = headers
                .get("x-mornye-device-receipt")
                .is_some_and(|value| !value.is_empty());
            self.diagnostic("bootstrap request");
            let received = Instant::now();
            let response = self.request(
                "GET",
                url.clone(),
                String::new(),
                headers,
                proof.as_deref(),
                None,
                check,
            );
            self.check(check)?;
            let (response, policy) =
                response.map_err(|_| "signed-session bootstrap network request failed")?;
            if response.status != 429 {
                break (response, policy.filter(|_| has_receipt), received);
            }
            let contract = protocol::ErrorContract::parse(&response.body);
            if contract.code != "V2_BUSY" {
                return Err("GATEWAY_RATE_LIMITED".into());
            }
            let delay = protocol::provider_delay(
                protocol::retry_seconds(&response, &contract, self.registry.auth.now()),
                attempt,
            );
            if !contract.busy(429)
                || attempt >= 2
                || started.elapsed().saturating_add(delay) >= Duration::from_secs(25)
            {
                return Err("SERVER_BUSY".into());
            }
            self.wait(delay, check)?;
            attempt += 1;
        };
        if !(200..300).contains(&response.status) {
            let contract = protocol::ErrorContract::parse(&response.body);
            if response.status == 403 && contract.code == "CLOCK_SKEW" {
                return Err("CLOCK_SKEW".into());
            }
            let mut error = format!(
                "signed-session bootstrap {}returned HTTP {}",
                if response.status >= 500 {
                    "network request "
                } else {
                    ""
                },
                response.status
            );
            let retry = protocol::retry_seconds(&response, &contract, self.registry.auth.now());
            if retry > 0 {
                error += &format!("; retry-after seconds: {retry}");
            }
            return Err(error);
        }
        let body = Zeroizing::new(response.body);
        let (mut record, metadata) = response_record(&body)
            .map_err(|error| format!("decode signed-session bootstrap response: {error}"))?;
        let boot = protocol::object_fields(
            &body,
            &[
                "auth_url",
                "challenge_url",
                "challenge_id",
                "device_receipt",
            ],
            &[],
            &["device_verification"],
        )
        .map_err(|error| format!("decode signed-session bootstrap response: {error}"))?;
        if !record.session_id.is_empty() || !record.session_secret.is_empty() {
            if !record.usable(self.registry.auth.now())
                || protocol::parse_time(&record.expires_at).is_none()
            {
                return Err("invalid or expired bootstrap session".into());
            }
            if let Some(device) = self.active_device() {
                if boot.contains_key("challenge_id") {
                    return Err("ambiguous verification response".into());
                }
                device.complete(boot.get("device_receipt").and_then(Value::as_str))?;
            }
            let policy = policy.filter(|_| !metadata.account_bound);
            self.note_download_negotiation(&mut record, policy, &body);
            let offer = Offer::parse(policy, &body, &record, received);
            return Ok(Bootstrap::Session(Box::new(record), offer.map(Box::new)));
        }
        let text = |key| boot.get(key).and_then(Value::as_str).unwrap_or("");
        let mut auth_url = text("auth_url").to_owned();
        if auth_url.is_empty() {
            auth_url = text("challenge_url").to_owned();
        }
        if self.device_bound() {
            if boot.get("device_verification").and_then(Value::as_i64) != Some(1)
                || text("challenge_id").trim().is_empty()
                || text("challenge_id").len() > 512
            {
                return Err("gateway did not issue a device challenge".into());
            }
            // Construct the official HTTPS challenge from its ID. Never
            // accept a response-supplied origin, callback, or client state.
            auth_url.clear();
        }
        let mut state = callback_state()
            .map_err(|error| format!("prepare signed-session callback state: {error}"))?;
        if let Some(url) = UrlParts::parse(&auth_url) {
            let values = query::parse(&url.raw_query);
            let server_state = values
                .get(b"state".as_slice())
                .and_then(|values| values.first())
                .map(|bytes| crate::host::decode_go_utf8(bytes))
                .unwrap_or_default();
            if !server_state.trim().is_empty() {
                state = server_state.trim().to_owned();
            } else if !auth_url.is_empty() {
                auth_url = protocol::with_query(&auth_url, &[("state", &state)])?;
            }
        }
        let callback = protocol::with_query(&self.config.callback_url, &[("state", &state)])
            .map_err(|error| format!("prepare signed-session callback: {error}"))?;
        if auth_url.is_empty() && !text("challenge_id").is_empty() {
            auth_url = protocol::challenge_url(&self.config, text("challenge_id"), &state)
                .unwrap_or_default();
        }
        if auth_url.is_empty() {
            return Err(
                "signed-session bootstrap did not return a session or verification challenge"
                    .into(),
            );
        }
        self.network
            .validate_auth_url(&auth_url, || self.check(check))?;
        Ok(Bootstrap::Challenge {
            url: auth_url,
            callback,
            state,
        })
    }

    pub fn complete_grant(
        self: &Arc<Self>,
        grant: &str,
        check: impl Fn() -> Result<(), String>,
    ) -> Result<(), String> {
        self.authorize(&check)?;
        self.registry.set_grant(&self.id, grant)?;
        let grant = self
            .registry
            .grants
            .lock()
            .expect("session grants lock")
            .get(&self.id)
            .cloned()
            .filter(|grant| !grant.is_empty())
            .ok_or("no pending grant")?;
        let end = Instant::now() + Duration::from_secs(30);
        let check = || {
            self.check(&check)?;
            if Instant::now() >= end {
                Err("context deadline exceeded".into())
            } else {
                Ok(())
            }
        };
        self.exchange(&grant, &check)?;
        let mut grants = self.registry.grants.lock().expect("session grants lock");
        // A newer callback can arrive during HTTP. Do not discard its grant.
        if grants
            .get(&self.id)
            .is_some_and(|pending| pending.as_str() == grant.as_str())
        {
            grants.remove(&self.id);
        }
        Ok(())
    }

    fn exchange(self: &Arc<Self>, grant: &str, check: Check<'_>) -> Result<(), String> {
        let generation = self
            .scope
            .lock()
            .expect("signed session coordinator lock")
            .clear_generation;
        let flight = loop {
            self.check(check)?;
            let mut state = self.scope.lock().expect("signed session coordinator lock");
            if let Some(flight) = state.exchange.clone() {
                drop(state);
                // Exchange slots serialize different grants. The preceding
                // grant's failure is not the outcome of this new operation.
                let _ = flight.wait(&|| self.check(check));
                self.check(check)?;
            } else {
                let flight = Arc::new(Flight::default());
                state.exchange = Some(Arc::clone(&flight));
                break flight;
            }
        };
        let result = self.exchange_owned(grant, generation, check);
        self.scope
            .lock()
            .expect("signed session coordinator lock")
            .exchange = None;
        flight.finish(result.as_ref().map(|_| ()).map_err(Clone::clone));
        if let Some(job) = result? {
            job.start(self, None, check);
        }
        if self.store.link.is_some() {
            let state = self.scope.lock().expect("signed session coordinator lock");
            if let Ok(record) = self.load() {
                drop(state);
                self.schedule_migration(&record);
            }
        }
        Ok(())
    }

    fn exchange_owned(
        &self,
        grant: &str,
        generation: u64,
        check: Check<'_>,
    ) -> Result<Option<Job>, String> {
        let _permit = self
            .active_device()
            .map(|device| device.acquire(&|| self.check(check)))
            .transpose()?;
        let grant_hash =
            crate::binary::encode(&Sha256::digest(grant), "hex").expect("hex encoding");
        let (record, legacy_challenge) = {
            let state = self.scope.lock().expect("signed session coordinator lock");
            if state.clear_generation != generation {
                return Err("signed-session exchange was superseded by session clear".into());
            }
            let record = self.load()?;
            if state.completed_grant == grant_hash && record.usable(self.registry.auth.now()) {
                // A duplicate callback must never dismiss a newer checkpoint.
                if state.blocked(&record) || state.challenge.is_some() {
                    return Err("grant was already used".into());
                }
                return Ok(None);
            }
            let legacy_challenge = self
                .store
                .link
                .as_ref()
                .is_some_and(|link| !link.confirmed())
                && (state
                    .challenge
                    .as_ref()
                    .is_some_and(|challenge| challenge.extension_id == self.id)
                    || self.registry.auth.pending(&self.id).is_some());
            (record, legacy_challenge)
        };
        let url = protocol::endpoint(&self.config, &self.config.endpoints.exchange)?;
        let headers = BTreeMap::from([("content-type".into(), "application/json".into())]);
        let mut input = json!({"grant":grant,"install_id":record.install_id,"app_version":self.config.app_version,"platform":self.config.platform});
        if let Some(device) = self.active_device() {
            if !device
                .pending(&self.registry.auth)
                .is_some_and(|pending| pending.extension_id == self.id)
            {
                return Err("no matching verification in progress".into());
            }
            let proof =
                device.exchange_proof(&self.config.app_version, &record.install_id, grant)?;
            input["device_proof"] = proof.into();
        }
        let proof = input["device_proof"].as_str().map(str::to_owned);
        let body = Zeroizing::new(input.to_string());
        drop(input);
        let mut receipt = None;
        let mut exchanged = None;
        for attempt in 0..3 {
            let received = Instant::now();
            let (response, policy) = self.request(
                "POST",
                url.clone(),
                body.to_string(),
                headers.clone(),
                proof.as_deref(),
                None,
                check,
            )?;
            let contract = protocol::ErrorContract::parse(&response.body);
            let retry = protocol::retry_seconds(&response, &contract, self.registry.auth.now());
            if contract.busy(response.status) && retry < 30 && attempt < 2 {
                self.wait(protocol::provider_delay(retry, attempt), check)?;
                continue;
            }
            if !(200..300).contains(&response.status) {
                if response.status == 403 && contract.code == "CLOCK_SKEW" {
                    return Err("CLOCK_SKEW".into());
                }
                let mut error = format!("session exchange failed: HTTP {}", response.status);
                if retry > 0 {
                    error += &format!("; retry-after seconds: {retry}");
                }
                return Err(error);
            }
            let bytes = Zeroizing::new(response.body);
            if self.device_bound() {
                let fields = protocol::object_fields(&bytes, &["device_receipt"], &[], &[])?;
                receipt = fields
                    .get("device_receipt")
                    .and_then(Value::as_str)
                    .map(|value| Zeroizing::new(value.to_owned()));
            }
            let (mut session, metadata) =
                response_record(&bytes).map_err(|_| "invalid session exchange response")?;
            let policy = policy.filter(|_| !metadata.account_bound);
            if legacy_challenge && !metadata.account_bound && !metadata.other_access {
                session.free_grant = session.generation();
            }
            self.note_download_negotiation(&mut session, policy, &bytes);
            let offer = Offer::parse(policy, &bytes, &session, received);
            exchanged = Some((session, offer));
            break;
        }
        let (exchanged, offer) = exchanged.ok_or("session exchange did not complete")?;
        if !exchanged.usable(self.registry.auth.now())
            || protocol::parse_time(&exchanged.expires_at).is_none()
        {
            return Err("session exchange response missing session fields".into());
        }
        self.check(check)?;
        let mut state = self.scope.lock().expect("signed session coordinator lock");
        if state.clear_generation != generation {
            return Err("signed-session exchange was superseded by session clear".into());
        }
        let mut latest = self.load()?;
        let mut job = None;
        if !(latest.usable(self.registry.auth.now())
            && (state.completed_grant == grant_hash || !latest.same_session(&record)))
        {
            latest.session_id.clone_from(&exchanged.session_id);
            latest.session_secret.clone_from(&exchanged.session_secret);
            latest.expires_at.clone_from(&exchanged.expires_at);
            latest.refresh_after.clone_from(&exchanged.refresh_after);
            latest.capabilities.clone_from(&exchanged.capabilities);
            latest.free_grant.clone_from(&exchanged.free_grant);
            latest.download_pow_package = exchanged.download_pow_package.clone();
            if let Some(device) = self.active_device() {
                device.complete(receipt.as_ref().map(|value| value.as_str()))?;
            }
            self.store.save(&latest)?;
            job = Job::install(&mut state, &self.id, latest, offer);
            state.completed_grant = grant_hash;
            self.diagnostic("verification completed");
        }
        state.blocked_generation.clear();
        state.clear_challenge(&self.registry.auth);
        self.registry.auth.clear_pending(&self.id);
        Ok(job)
    }

    pub(super) fn refresh(&self, check: Check<'_>) -> Result<(), String> {
        loop {
            self.check(check)?;
            let mut state = self.scope.lock().expect("signed session coordinator lock");
            let record = self.load()?;
            if state.blocked(&record) || !record.refresh_due(&self.config, self.registry.auth.now())
            {
                return Ok(());
            }
            if let Some(flight) = state.refresh.clone() {
                drop(state);
                flight.wait(&|| self.check(check))?;
                continue;
            }
            let flight = Arc::new(Flight::default());
            state.refresh = Some(Arc::clone(&flight));
            let generation = state.clear_generation;
            drop(state);
            let response = self.signed_request(
                &record,
                "POST",
                &self.config.endpoints.refresh,
                &json!({"install_id":record.install_id}).to_string(),
                &BTreeMap::new(),
                None,
                None,
                check,
            );
            let mut state = self.scope.lock().expect("signed session coordinator lock");
            let result = (|| {
                let response = response?;
                if !(200..300).contains(&response.status) {
                    return Err(format!("session refresh failed: HTTP {}", response.status));
                }
                let (refreshed, _) = response_record(&Zeroizing::new(response.body))?;
                self.check(check)?;
                if state.clear_generation != generation {
                    return Err("signed-session refresh was superseded by session clear".into());
                }
                let mut latest = self.load()?;
                if latest.same_session(&record) && !state.blocked(&latest) {
                    if refreshed.session_id.is_empty() != refreshed.session_secret.is_empty()
                        || (!refreshed.expires_at.is_empty()
                            && protocol::parse_time(&refreshed.expires_at)
                                .is_none_or(|expires| expires <= self.registry.auth.now()))
                    {
                        return Err("invalid session refresh response".into());
                    }
                    // A refreshed session keeps ordinary download rights, but
                    // only a fresh bootstrap or grant can negotiate song work.
                    let mut changed =
                        !latest.download_pow_package.is_empty() || !latest.free_grant.is_empty();
                    latest.free_grant.clear();
                    latest.download_pow_package.clear();
                    if !refreshed.capabilities.is_empty()
                        && refreshed.capabilities != latest.capabilities
                    {
                        latest.capabilities.clone_from(&refreshed.capabilities);
                        changed = true;
                    }
                    for (field, value) in [
                        (&mut latest.refresh_after, &refreshed.refresh_after),
                        (&mut latest.session_id, &refreshed.session_id),
                        (&mut latest.session_secret, &refreshed.session_secret),
                        (&mut latest.expires_at, &refreshed.expires_at),
                    ] {
                        if !value.is_empty() && field != value {
                            field.clone_from(value);
                            changed = true;
                        }
                    }
                    if changed {
                        self.store.save(&latest)?;
                        state.pow_session = None;
                    }
                }
                Ok(())
            })();
            state.refresh = None;
            flight.finish(result.clone());
            return result;
        }
    }
}
