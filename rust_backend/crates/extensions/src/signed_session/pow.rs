//! Optional post-session work. Failure must never feed back into V2 authentication.

use super::{
    SignedSessionClient,
    coordinator::{Check, State},
    protocol::{self, Record},
};
use base64::{Engine, engine::general_purpose::URL_SAFE_NO_PAD as B64};
use mornye_core::cancellation::{CancellationDomain, RequestLease};
use mornye_network::HttpRequest;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::{
    cell::RefCell,
    collections::BTreeMap,
    sync::{Arc, Weak},
    time::{Duration, Instant},
};

const ALGORITHM: &str = "sha256-lz-v1";
const ANSWER: &str = "/pow/answer";
const MAX_BITS: u8 = 16;
const MAX_TTL: u64 = 30_000;
const MAX_WORK: Duration = Duration::from_secs(2);

#[derive(Deserialize)]
struct Health {
    status: String,
    version: String,
    device_verification: u8,
    pow_v2: Capabilities,
}

#[derive(Deserialize)]
struct Capabilities {
    version: u8,
    optional: bool,
    algorithms: Vec<String>,
    free_bootstrap_offer: bool,
    post_session_offer: bool,
    max_bits: u8,
    max_ttl_ms: u64,
    answer_path: String,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) struct Policy {
    bits: u8,
    ttl: u64,
}

impl Policy {
    pub(super) fn from_headers(headers: &BTreeMap<String, Vec<String>>) -> Option<Self> {
        let mut values = headers
            .iter()
            .filter(|(key, _)| key.eq_ignore_ascii_case("x-mornye-pow-discovery"))
            .flat_map(|(_, values)| values);
        let value = values.next()?;
        if values.next().is_some() || value.len() > 2048 {
            return None;
        }
        Self::decode(&B64.decode(value).ok()?)
    }

    fn decode(bytes: &[u8]) -> Option<Self> {
        let health: Health = serde_json::from_slice(bytes).ok()?;
        let p = health.pow_v2;
        (health.status == "ok"
            && health.version == "v2"
            && health.device_verification == 1
            && p.version == 1
            && p.optional
            && !p.free_bootstrap_offer
            && p.post_session_offer
            && p.algorithms.iter().any(|alg| alg == ALGORITHM)
            && (1..=MAX_BITS).contains(&p.max_bits)
            && (1..=MAX_TTL).contains(&p.max_ttl_ms)
            && p.answer_path == "/v2/pow/answer")
            .then_some(Self {
                bits: p.max_bits,
                ttl: p.max_ttl_ms,
            })
    }
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Challenge {
    eligible: bool,
    v: u8,
    alg: String,
    op: String,
    challenge: String,
    bits: u8,
    server_time_ms: u64,
    expires_at_ms: u64,
}

#[derive(Deserialize)]
struct SessionOffer {
    session_id: String,
    #[serde(default, deserialize_with = "present")]
    auth_type: bool,
    #[serde(default, deserialize_with = "present")]
    supporter_access_expires_at: bool,
    pow_v2: Challenge,
}

fn present<'de, D: serde::Deserializer<'de>>(decoder: D) -> Result<bool, D::Error> {
    serde::de::IgnoredAny::deserialize(decoder)?;
    Ok(true)
}

pub(super) struct Offer {
    op: String,
    challenge: [u8; 24],
    policy: Policy,
    bits: u8,
    expires: Instant,
}

#[derive(Serialize)]
struct Answer<'a> {
    v: u8,
    op: &'a str,
    challenge: String,
    counter: u64,
}

#[derive(Deserialize)]
struct Confirmation {
    v: u8,
    op: String,
    accepted: bool,
}

impl Offer {
    pub(super) fn parse(
        policy: Option<Policy>,
        body: &[u8],
        record: &Record,
        received: Instant,
    ) -> Option<Self> {
        let policy = policy?;
        if body.len() > 64 * 1024 {
            return None;
        }
        let session: SessionOffer = serde_json::from_slice(body).ok()?;
        let c = session.pow_v2;
        let lifetime = c.expires_at_ms.checked_sub(c.server_time_ms)?;
        if session.session_id != record.session_id
            || session.auth_type
            || session.supporter_access_expires_at
            || session.session_id.is_empty()
            || !session.session_id.bytes().all(|b| b.is_ascii_graphic())
            || !c.eligible
            || c.v != 1
            || c.alg != ALGORITHM
            || c.op.len() != 32
            || !c
                .op
                .bytes()
                .all(|b| b.is_ascii_hexdigit() && !b.is_ascii_uppercase())
            || c.challenge.len() != 32
            || !(1..=policy.bits).contains(&c.bits)
            || c.server_time_ms == 0
            || !(1..=policy.ttl).contains(&lifetime)
        {
            return None;
        }
        Some(Self {
            op: c.op,
            challenge: B64.decode(c.challenge).ok()?.try_into().ok()?,
            policy,
            bits: c.bits,
            expires: received + Duration::from_millis(lifetime),
        })
    }

    pub(super) fn solve(&self, check: Check<'_>) -> Option<String> {
        let deadline = self.expires.min(Instant::now() + MAX_WORK);
        let mut input = [0u8; 32];
        input[..24].copy_from_slice(&self.challenge);
        for counter in 0..262_144u64 {
            if counter % 128 == 0 {
                check().ok()?;
                if Instant::now() >= deadline {
                    return None;
                }
            }
            input[24..].copy_from_slice(&counter.to_be_bytes());
            let digest = Sha256::digest(input);
            if u16::from_be_bytes([digest[0], digest[1]]).leading_zeros() >= u32::from(self.bits) {
                check().ok()?;
                if Instant::now() >= deadline {
                    return None;
                }
                return serde_json::to_string(&Answer {
                    v: 1,
                    op: &self.op,
                    challenge: B64.encode(self.challenge),
                    counter,
                })
                .ok();
            }
        }
        None
    }
}

pub(super) struct Job {
    offer: Offer,
    record: Record,
    current: Weak<()>,
}

impl Job {
    // Only a session that actually won the persistence race may answer.
    pub(super) fn install(
        state: &mut State,
        owner: &str,
        record: Record,
        offer: Option<Offer>,
    ) -> Option<Self> {
        let Some(offer) = offer else {
            state.pow_session = None;
            return None;
        };
        let work = Sha256::new()
            .chain_update(&record.session_id)
            .chain_update(&offer.op)
            .finalize()
            .into();
        if state.last_work == Some(work) {
            return None;
        }
        state.last_work = Some(work);
        let (_, marker) = state.pow_session.insert((owner.to_owned(), Arc::new(())));
        Some(Self {
            offer,
            record,
            current: Arc::downgrade(marker),
        })
    }

    pub(super) fn start(
        self,
        client: &Arc<SignedSessionClient>,
        lease: Option<&Arc<RequestLease>>,
        check: Check<'_>,
    ) {
        let Some(device) = &client.device else { return };
        // Never queue optional work behind another provider or block the download.
        let Ok(mut worker) = device.pow_worker.try_lock() else {
            return;
        };
        if worker.as_ref().is_some_and(|thread| !thread.is_finished())
            || client.check(check).is_err()
            || Instant::now() >= self.offer.expires
        {
            return;
        }
        let lease = lease
            .filter(|lease| lease.domain() == CancellationDomain::Download)
            .map(Arc::downgrade);
        let owner = client.clone();
        *worker = std::thread::Builder::new()
            .name("session-check".into())
            .spawn(move || self.run(&owner, lease))
            .ok();
    }

    fn run(self, client: &SignedSessionClient, lease: Option<Weak<RequestLease>>) {
        let (Some(device), Some(package)) = (&client.device, &client.package) else {
            return;
        };
        let started = Instant::now();
        let visible = RefCell::new(None);
        let valid = || {
            client.registry.check()?;
            if let Some(lease) = &lease {
                lease
                    .upgrade()
                    .ok_or("download finished")?
                    .check_active()
                    .map_err(|err| err.to_string())?;
            }
            if self.current.strong_count() == 0 || Instant::now() >= self.offer.expires {
                return Err("optional work expired".into());
            }
            if started.elapsed() >= Duration::from_secs(1) && visible.borrow().is_none() {
                *visible.borrow_mut() = client.registry.progress.checking_session(&client.id).ok();
            }
            Ok(())
        };
        let Some(body) = self.offer.solve(&valid) else {
            return;
        };
        for attempt in 0..2 {
            if valid().is_err()
                || !self.record.usable(client.registry.auth.now())
                || !device.catalog.permits_answer(package, self.offer.policy)
            {
                return;
            }
            match self.submit(client, &body, &valid) {
                Some(true) => {
                    client.diagnostic("optional proof accepted");
                    return;
                }
                None if attempt == 0 && valid().is_ok() => {
                    client.diagnostic("optional proof response interrupted");
                }
                _ => return,
            }
        }
    }

    // Only a lost response is ambiguous. A rejection is final even on 429/503.
    fn submit(&self, client: &SignedSessionClient, body: &str, check: Check<'_>) -> Option<bool> {
        let Ok(request) = client.pow_request(&self.record, body) else {
            return Some(false);
        };
        let timeout = self
            .offer
            .expires
            .saturating_duration_since(Instant::now())
            .min(Duration::from_secs(2));
        if timeout.is_zero() || check().is_err() {
            return Some(false);
        }
        let network = client.network.without_redirects(Some(timeout));
        let mut stream = match network.open_response_stream(request, check) {
            Ok(stream) => stream,
            Err(err) if err.contains("redirect") => return Some(false),
            Err(_) => return None,
        };
        if stream.response.status != 200 {
            return Some(false);
        }
        let Some(bytes) = stream.read_limited(4096, &mut [0; 4096], check).ok()? else {
            return Some(false);
        };
        Some(
            serde_json::from_slice::<Confirmation>(&bytes)
                .is_ok_and(|reply| reply.v == 1 && reply.accepted && reply.op == self.offer.op),
        )
    }
}

impl SignedSessionClient {
    pub(super) fn opt_in_pow(
        &self,
        headers: &mut BTreeMap<String, String>,
        proof: &str,
        advertised: Option<Policy>,
    ) -> Option<Policy> {
        let policy = advertised?;
        if !self.config.proof_of_work {
            return None;
        }
        let device = self.device.as_ref()?;
        let package = self.package.as_ref()?;
        let catalog = &device.catalog;
        if catalog.scope.base_path != "/v2"
            || self.config.endpoints.bootstrap != "/bootstrap"
            || self.config.endpoints.exchange != "/session/exchange"
            || self.config.header_prefix.is_empty()
        {
            return None;
        }
        let scope = &device.catalog.scope;
        let digest = &package.sha256;
        let signature = device.sign(&[
            "MORNYE-V2-POW-OPT-1",
            &scope.origin,
            &scope.base_path,
            &scope.namespace,
            "free",
            digest,
            proof,
        ]);
        headers.insert("x-mornye-auth-intent".into(), "free".into());
        headers.insert("x-mornye-pow-opt-in".into(), "1".into());
        headers.insert("x-mornye-package-sha256".into(), digest.clone());
        headers.insert("x-mornye-pow-opt-signature".into(), signature);
        Some(policy)
    }

    fn pow_request(&self, record: &Record, body: &str) -> Result<HttpRequest, String> {
        let device = self.device.as_ref().ok_or("missing device")?;
        let package = self.package.as_ref().ok_or("missing package")?;
        let scope = &device.catalog.scope;
        let url = protocol::endpoint(&self.config, ANSWER)?;
        if !scope.contains(&url) || url != format!("{}/v2/pow/answer", scope.origin) {
            return Err("invalid proof target".into());
        }
        let mut headers = protocol::signed_headers(
            &self.config,
            record,
            "POST",
            &url,
            body.as_bytes(),
            self.registry.auth.now(),
            &protocol::random_hex(16)?,
        )?;
        let field = |name: &str| {
            headers
                .get(&format!("{}{name}", self.config.header_prefix))
                .map(String::as_str)
                .ok_or("missing signed field")
        };
        let proof = device.sign(&[
            "MORNYE-V2-POW-ANSWER-1",
            &scope.origin,
            &scope.base_path,
            &scope.namespace,
            &record.session_id,
            &package.sha256,
            field("Timestamp")?,
            field("Nonce")?,
            field("Body-SHA256")?,
        ]);
        headers.insert("X-Mornye-PoW-Answer-Signature".into(), proof);
        headers.insert("Content-Type".into(), "application/json".into());
        Ok(HttpRequest {
            method: "POST".into(),
            url,
            body: body.into(),
            headers,
            default_json: false,
            user_agent: format!("Mornye/{}", self.config.app_version),
        })
    }
}
