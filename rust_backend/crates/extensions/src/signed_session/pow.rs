//! Optional session and download work. Failure never feeds back into authentication.

mod download;
pub(super) use download::{Download, host_header, song_initiation};

use super::{
    SignedSessionClient,
    coordinator::{Check, State},
    power::Permit,
    protocol::{self, Record},
};
use base64::{Engine, engine::general_purpose::URL_SAFE_NO_PAD as B64};
use mornye_core::cancellation::{CancellationDomain, CancellationSignal, RequestLease};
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

#[derive(Deserialize)]
struct Health {
    status: String,
    version: String,
    device_verification: u8,
    pow_v2: Capabilities,
    #[serde(default)]
    pow_download_v1: serde_json::Value,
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
    download: Option<download::Limits>,
}

impl Policy {
    #[cfg(test)]
    pub(super) fn from_headers(headers: &BTreeMap<String, Vec<String>>) -> Option<Self> {
        Self::decode(&Self::discovery(headers)?)
    }

    pub(super) fn discovery(headers: &BTreeMap<String, Vec<String>>) -> Option<Vec<u8>> {
        let mut values = headers
            .iter()
            .filter(|(key, _)| key.eq_ignore_ascii_case("x-mornye-pow-discovery"))
            .flat_map(|(_, values)| values);
        let value = values.next()?;
        if values.next().is_some() || value.len() > 2048 {
            return None;
        }
        B64.decode(value).ok()
    }

    pub(super) fn decode(bytes: &[u8]) -> Option<Self> {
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
                download: download::Limits::parse(health.pow_download_v1),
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
    pow_v2: Challenge,
}

pub(super) struct Offer {
    op: String,
    challenge: [u8; 24],
    policy: Policy,
    bits: u8,
    expires: Instant,
    download_id: Option<String>,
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
        if session.session_id != record.session_id
            || session.session_id.is_empty()
            || !session.session_id.bytes().all(|b| b.is_ascii_graphic())
        {
            return None;
        }
        Self::validated(c, policy, received, None)
    }

    fn validated(
        c: Challenge,
        policy: Policy,
        received: Instant,
        download_id: Option<String>,
    ) -> Option<Self> {
        let lifetime = c.expires_at_ms.checked_sub(c.server_time_ms)?;
        let (bits, ttl) = if download_id.is_some() {
            let limits = policy.download?;
            (limits.bits, limits.ttl)
        } else {
            (policy.bits, policy.ttl)
        };
        if !c.eligible
            || c.v != 1
            || c.alg != ALGORITHM
            || c.op.len() != 32
            || !c
                .op
                .bytes()
                .all(|b| b.is_ascii_hexdigit() && !b.is_ascii_uppercase())
            || c.challenge.len() != 32
            || !(1..=bits).contains(&c.bits)
            || c.server_time_ms == 0
            || !(1..=ttl).contains(&lifetime)
        {
            return None;
        }
        Some(Self {
            op: c.op,
            challenge: B64.decode(c.challenge).ok()?.try_into().ok()?,
            policy,
            bits: c.bits,
            expires: received + Duration::from_millis(lifetime),
            download_id,
        })
    }

    pub(super) fn solve(&self, check: Check<'_>, budget: Duration) -> Option<String> {
        let deadline = self.expires.min(Instant::now() + budget);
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

struct Pending {
    job: Job,
    permit: Permit,
    client: Arc<SignedSessionClient>,
    lease: Option<(Weak<RequestLease>, CancellationSignal)>,
}

#[derive(Default)]
pub(super) struct Queue {
    running: Option<String>,
    waiting: Option<Pending>,
}

impl Queue {
    fn enqueue(&mut self, next: Pending) {
        if self.running.as_ref() == Some(&next.job.offer.op) {
            return;
        }
        // A session offer may displace a waiting song, never the reverse.
        if self.waiting.is_none()
            || (next.job.offer.download_id.is_none()
                && self
                    .waiting
                    .as_ref()
                    .is_some_and(|p| p.job.offer.download_id.is_some()))
        {
            self.waiting = Some(next);
        }
    }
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
        let Some(permit) = client.registry.power.permit() else {
            return;
        };
        let Ok(mut worker) = device.pow_worker.try_lock() else {
            return;
        };
        if client.check(check).is_err() || Instant::now() >= self.offer.expires {
            return;
        }
        let lease = lease
            .filter(|lease| lease.domain() == CancellationDomain::Download)
            .map(|lease| (Arc::downgrade(lease), lease.cancellation_signal()));
        let pending = Pending {
            job: self,
            permit,
            client: client.clone(),
            lease,
        };
        let Ok(mut queue) = device.pow_queue.lock() else {
            return;
        };
        if queue.running.is_some() {
            queue.enqueue(pending);
            return;
        }
        queue.running = Some(pending.job.offer.op.clone());
        let device = device.clone();
        *worker = std::thread::Builder::new()
            .name("session-check".into())
            .spawn(move || {
                let mut next = pending;
                loop {
                    next.job.run(&next.client, next.lease, next.permit);
                    let Ok(mut queue) = device.pow_queue.lock() else {
                        return;
                    };
                    let Some(job) = queue.waiting.take() else {
                        queue.running = None;
                        return;
                    };
                    queue.running = Some(job.job.offer.op.clone());
                    next = job;
                }
            })
            .ok();
        if worker.is_none() {
            queue.running = None;
        }
    }

    fn run(
        self,
        client: &SignedSessionClient,
        lease: Option<(Weak<RequestLease>, CancellationSignal)>,
        permit: Permit,
    ) {
        let (Some(device), Some(package)) = (&client.device, &client.package) else {
            return;
        };
        let started = Instant::now();
        let visible = RefCell::new(None);
        let valid = || {
            client.registry.check()?;
            if client.registry.power.permit() != Some(permit) {
                return Err("optional work paused".into());
            }
            if let Some((lease, signal)) = &lease {
                if signal.is_cancelled() {
                    return Err("download cancelled".into());
                }
                if let Some(active) = lease.upgrade() {
                    active.check_active().map_err(|err| err.to_string())?;
                } else if self.offer.download_id.is_none() {
                    return Err("download finished".into());
                }
            }
            if self.current.strong_count() == 0 || Instant::now() >= self.offer.expires {
                return Err("optional work expired".into());
            }
            if self.offer.download_id.is_none()
                && started.elapsed() >= Duration::from_secs(1)
                && visible.borrow().is_none()
            {
                *visible.borrow_mut() = client.registry.progress.checking_session(&client.id).ok();
            }
            Ok(())
        };
        if !device.catalog.permits_answer(package, self.offer.policy)
            || !self.record.usable(client.registry.auth.now())
        {
            return;
        }
        let Some(body) =
            client
                .registry
                .power
                .compute(permit, self.offer.download_id.is_some(), |budget| {
                    self.offer.solve(&valid, budget)
                })
        else {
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

    // Download answers also permit a single retry on server errors.
    fn submit(&self, client: &SignedSessionClient, body: &str, check: Check<'_>) -> Option<bool> {
        let Ok(request) = client.pow_request(&self.record, body, self.offer.download_id.as_deref())
        else {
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
        if self.offer.download_id.is_some() && (500..600).contains(&stream.response.status) {
            return None;
        }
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
        let device = self.active_device()?;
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
        if policy.download.is_some() {
            let opt = device.sign(&[
                "MORNYE-V2-DOWNLOAD-POW-OPT-1",
                &scope.origin,
                &scope.base_path,
                &scope.namespace,
                "free",
                digest,
                &signature,
            ]);
            headers.insert("x-mornye-download-pow-opt-in".into(), "1".into());
            headers.insert("x-mornye-download-pow-opt-signature".into(), opt);
        }
        headers.insert("x-mornye-pow-opt-signature".into(), signature);
        Some(policy)
    }

    fn pow_request(
        &self,
        record: &Record,
        body: &str,
        download_id: Option<&str>,
    ) -> Result<HttpRequest, String> {
        let device = self.device.as_ref().ok_or("missing device")?;
        let package = self.package.as_ref().ok_or("missing package")?;
        let scope = &device.catalog.scope;
        let path = if download_id.is_some() {
            download::ANSWER
        } else {
            ANSWER
        };
        let url = protocol::endpoint(&self.config, path)?;
        if !scope.contains(&url) || url != format!("{}/v2{path}", scope.origin) || body.len() > 512
        {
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
        let mut fields = vec![
            if download_id.is_some() {
                "MORNYE-V2-DOWNLOAD-POW-ANSWER-1"
            } else {
                "MORNYE-V2-POW-ANSWER-1"
            },
            &scope.origin,
            &scope.base_path,
            &scope.namespace,
            &record.session_id,
            &package.sha256,
        ];
        fields.extend(download_id);
        fields.extend([field("Timestamp")?, field("Nonce")?, field("Body-SHA256")?]);
        let proof = device.sign(&fields);
        if let Some(cid) = download_id {
            headers.insert(download::ID.into(), cid.into());
            headers.insert("X-Mornye-Download-PoW-Answer-Signature".into(), proof);
        } else {
            headers.insert("X-Mornye-PoW-Answer-Signature".into(), proof);
        }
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
