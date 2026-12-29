//! Optional proof for an accepted song operation. No provider identifiers,
//! user-facing decisions or transfer retry policy belong here.

use super::{
    ALGORITHM, B64, Challenge, Check, Job, MAX_BITS, Offer, Policy, Record, SignedSessionClient,
};
use crate::signed_session::coordinator::State;
use base64::Engine;
use mornye_core::cancellation::RequestLease;
use mornye_network::HttpResponse;
use serde::Deserialize;
use sha2::{Digest, Sha256};
use std::{
    collections::BTreeMap,
    sync::{Arc, Weak},
    time::Instant,
};

pub(super) const ANSWER: &str = "/pow/download/answer";
pub(super) const ID: &str = "x-mornye-download-id";
const HEADER: &str = "X-Mornye-Download-PoW";

// Match only the protocol's ticket redemption shapes. The gateway selects
// eligible providers and operations for each approved package.
pub(in crate::signed_session) fn song_initiation(method: &str, route: &str) -> bool {
    let Some(tail) = route.strip_prefix("/dl/") else {
        return false;
    };
    let mut parts = tail.split('/');
    if parts.next().is_none_or(str::is_empty) {
        return false;
    }
    match (method, parts.next(), parts.next(), parts.next()) {
        ("POST", None | Some("download"), None, None) => true,
        ("GET", Some("manifests"), Some(id), None) => !id.is_empty(),
        _ => false,
    }
}

pub(in crate::signed_session) fn host_header(name: &str) -> bool {
    name.get(.."x-mornye-download-".len())
        .is_some_and(|prefix| prefix.eq_ignore_ascii_case("x-mornye-download-"))
}

#[derive(Deserialize)]
struct Capability {
    version: u8,
    optional: bool,
    algorithms: Vec<String>,
    offer_transport: String,
    offer_header: String,
    answer_path: String,
    max_bits: u8,
    max_ttl_ms: u64,
    max_in_flight: u8,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) struct Limits {
    pub bits: u8,
    pub ttl: u64,
}

impl Limits {
    pub(super) fn parse(value: serde_json::Value) -> Option<Self> {
        let cap: Capability = serde_json::from_value(value).ok()?;
        (cap.version == 1
            && cap.optional
            && cap.algorithms.iter().any(|name| name == ALGORITHM)
            && cap.offer_transport == "response_header"
            && cap.offer_header.eq_ignore_ascii_case(HEADER)
            && cap.answer_path == "/v2/pow/download/answer"
            && (1..=MAX_BITS).contains(&cap.max_bits)
            && (1..=60_000).contains(&cap.max_ttl_ms)
            && cap.max_in_flight == 1)
            .then_some(Self {
                bits: cap.max_bits,
                ttl: cap.max_ttl_ms,
            })
    }
}

pub(in crate::signed_session) struct Download {
    id: String,
    policy: Policy,
    current: Weak<()>,
}

impl SignedSessionClient {
    pub(in crate::signed_session) fn note_download_negotiation(
        &self,
        record: &mut Record,
        policy: Option<Policy>,
        bytes: &[u8],
    ) {
        if policy.and_then(|p| p.download).is_none() || bytes.len() > 64 * 1024 {
            return;
        }
        // The exchange already filtered optional work for this session.
        if let Some(package) = &self.package {
            record.download_pow_package.clone_from(&package.sha256);
        }
    }

    pub(in crate::signed_session) fn download_binding(
        &self,
        state: &mut State,
        record: &Record,
        policy: Option<Policy>,
        lease: Option<&Arc<RequestLease>>,
    ) -> Option<Download> {
        let policy = policy?;
        policy.download?;
        self.registry.power.permit()?;
        let device = self.active_device()?;
        if !self.config.proof_of_work
            || record.download_pow_package != self.package.as_ref()?.sha256
            || !record.session_id.bytes().all(|b| b.is_ascii_graphic())
        {
            return None;
        }
        let action = lease?.download_action()?;
        let (created, seed) = action.split_once('.')?;
        let age = self.registry.auth.now() / 1_000_000 - created.parse::<u64>().ok()? as i128;
        if !(0..86_400_000).contains(&age)
            || seed.len() != 32
            || !seed
                .bytes()
                .all(|b| b.is_ascii_hexdigit() && !b.is_ascii_uppercase())
        {
            return None;
        }
        // The seed stays on this installation. All providers in one approved
        // gateway scope derive the same ID, even after a worker restart.
        let digest = Sha256::new()
            .chain_update(b"mornye-download-action-v1\n")
            .chain_update(device.catalog.scope.key())
            .chain_update(&device.install_id)
            .chain_update(seed)
            .finalize();
        let (owner, marker) = state
            .pow_session
            .get_or_insert_with(|| (self.id.clone(), Arc::new(())));
        if owner != &self.id {
            return None;
        }
        Some(Download {
            id: mornye_core::lower_hex(&digest[..16]),
            policy,
            current: Arc::downgrade(marker),
        })
    }

    pub(in crate::signed_session) fn sign_download(
        &self,
        binding: &Download,
        record: &Record,
        headers: &mut BTreeMap<String, String>,
    ) {
        let (Some(device), Some(package)) = (&self.device, &self.package) else {
            return;
        };
        let field = format!("{}Signature", self.config.header_prefix).to_ascii_lowercase();
        let Some(signature) = headers.get(&field) else {
            return;
        };
        if binding.current.strong_count() == 0
            || !device.catalog.permits_answer(package, binding.policy)
        {
            return;
        }
        let scope = &device.catalog.scope;
        let proof = device.sign(&[
            "MORNYE-V2-DOWNLOAD-POW-REQUEST-1",
            &scope.origin,
            &scope.base_path,
            &scope.namespace,
            &record.session_id,
            &package.sha256,
            &binding.id,
            signature,
        ]);
        headers.insert(ID.into(), binding.id.clone());
        headers.insert("x-mornye-download-signature".into(), proof);
    }
}

impl Download {
    pub(in crate::signed_session) fn accept(
        &self,
        client: &Arc<SignedSessionClient>,
        response: &HttpResponse,
        record: &Record,
        lease: Option<&Arc<RequestLease>>,
        check: Check<'_>,
    ) {
        if !(200..300).contains(&response.status) || self.current.strong_count() == 0 {
            return;
        }
        let mut values = response
            .headers
            .iter()
            .filter(|(k, _)| k.eq_ignore_ascii_case(HEADER))
            .flat_map(|(_, v)| v);
        let Some(value) = values.next() else { return };
        if values.next().is_some()
            || value.len() > 1024
            || !client
                .device
                .as_ref()
                .is_some_and(|d| d.catalog.scope.contains(&response.url))
        {
            return;
        }
        let Ok(bytes) = B64.decode(value) else { return };
        let Ok(c) = serde_json::from_slice::<Challenge>(&bytes) else {
            return;
        };
        if c.op == self.id {
            return;
        }
        let Some(offer) = Offer::validated(c, self.policy, Instant::now(), Some(self.id.clone()))
        else {
            return;
        };
        Job {
            record: record.clone(),
            current: self.current.clone(),
            offer,
        }
        .start(client, lease, check);
    }
}
