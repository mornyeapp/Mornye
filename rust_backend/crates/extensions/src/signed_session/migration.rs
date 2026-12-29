//! Optional enrollment of an existing free provider identity. The gateway
//! confirms the association. The provider keeps its original install ID.

use super::{
    SignedSessionClient,
    device::Device,
    protocol::{self, Record},
};
use crate::{
    manifest::SignedSession,
    storage::{StorageMasterKey, decrypt, encrypt},
};
use base64::{Engine, engine::general_purpose::URL_SAFE_NO_PAD as B64};
use mornye_network::HttpRequest;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::{
    path::Path,
    sync::{
        Arc, Mutex,
        atomic::{AtomicBool, AtomicU64, Ordering},
    },
    thread::JoinHandle,
    time::{Duration, Instant},
};
use zeroize::Zeroizing;

const ROUTE: &str = "/device/migrate";
const INVALID: &str = "invalid linked provider storage";

pub(super) fn reserved(target: &str) -> bool {
    let path = target.split('?').next().unwrap_or_default().trim();
    let Some(decoded) = mornye_network::url::unescape_path(path) else {
        return true;
    };
    let mut parts = decoded
        .rsplit(|b| matches!(*b, b'/' | b'\\'))
        .filter(|part| !part.is_empty() && *part != b".");
    parts
        .next()
        .is_some_and(|part| part.eq_ignore_ascii_case(b"migrate"))
        && parts
            .next()
            .is_some_and(|part| part.eq_ignore_ascii_case(b"device"))
}

pub(super) fn legacy_id(id: &str) -> bool {
    (16..=128).contains(&id.len())
        && !id.starts_with("device-")
        && id
            .bytes()
            .all(|c| c.is_ascii_alphanumeric() || b"._:-".contains(&c))
}

pub(super) fn advertised(bytes: &[u8]) -> bool {
    #[derive(Deserialize)]
    struct Discovery {
        #[serde(default)]
        status: Option<String>,
        #[serde(default)]
        version: Option<String>,
        device_verification: u8,
        device_migration_v1: u8,
    }
    serde_json::from_slice::<Discovery>(bytes).is_ok_and(|d| {
        d.device_verification == 1
            && d.device_migration_v1 == 1
            && d.status.as_deref().is_none_or(|s| s == "ok")
            && d.version.as_deref().is_none_or(|v| v == "v2")
    })
}

#[derive(Default)]
struct Retry {
    attempts: u32,
    wait: Option<(Instant, Duration)>,
    refused_session: String,
}

impl Retry {
    fn paused(&self, session: &str) -> bool {
        self.refused_session == session
            || self
                .wait
                .is_some_and(|(start, delay)| start.elapsed() < delay)
    }
}

pub(super) struct Link {
    pub(super) owner: String,
    id: String,
    binding: String,
    key: Zeroizing<[u8; 32]>,
    confirmed: AtomicBool,
    generation: AtomicU64,
    retry: Mutex<Retry>,
    worker: Mutex<Option<JoinHandle<()>>>,
}

fn binding(device: &Device, id: &str, record: &Record, config: &SignedSession) -> String {
    let fields = serde_json::to_vec(&(
        device.catalog.scope.key(),
        &device.install_id,
        id,
        &config.app_version,
        &config.platform,
        &record.install_id,
    ))
    .expect("string tuple");
    mornye_core::lower_hex(&Sha256::digest(fields))
}

impl Link {
    pub(super) fn new(
        master: &StorageMasterKey,
        device: &Device,
        id: &str,
        record: &Record,
        config: &SignedSession,
    ) -> Self {
        let binding = binding(device, id, record, config);
        Self {
            owner: record.install_id.clone(),
            id: id.into(),
            key: master.derive(&binding, "v2-linked-provider"),
            binding,
            confirmed: AtomicBool::new(false),
            generation: AtomicU64::new(0),
            retry: Mutex::default(),
            worker: Mutex::default(),
        }
    }

    pub(super) fn matches(
        &self,
        id: &str,
        record: &Record,
        device: &Device,
        config: &SignedSession,
    ) -> bool {
        self.binding == binding(device, id, record, config)
    }

    pub(super) fn confirmed(&self) -> bool {
        self.confirmed.load(Ordering::Acquire)
    }

    pub(super) fn cancel(&self, id: &str) {
        if self.id == id {
            self.generation.fetch_add(1, Ordering::AcqRel);
        }
    }

    pub(super) fn finish(&self) {
        let worker = self.worker.lock().expect("migration worker").take();
        if let Some(worker) = worker {
            let _ = worker.join();
        }
    }

    pub(super) fn open(&self, envelope: &Record) -> Result<Record, String> {
        let sealed = B64.decode(&envelope.linked_session).map_err(|_| INVALID)?;
        let plain = decrypt(&sealed, &self.key).map_err(|_| INVALID)?;
        let record = Record::decode(&plain).map_err(|_| INVALID)?;
        if record.install_id != self.owner
            || envelope.install_id != self.owner
            || !record.linked_session.is_empty()
        {
            return Err(INVALID.into());
        }
        self.confirmed.store(true, Ordering::Release);
        Ok(record)
    }

    // A single atomic replacement keeps the legacy lookup slot and ID.
    // The registration and its session cannot be persisted independently.
    pub(super) fn save(&self, path: &Path, record: &Record) -> Result<(), String> {
        if record.install_id != self.owner || !record.linked_session.is_empty() {
            return Err(INVALID.into());
        }
        let plain = Zeroizing::new(serde_json::to_vec(record).map_err(|_| INVALID)?);
        let sealed = encrypt(&plain, &self.key).map_err(|_| INVALID)?;
        let data = serde_json::to_vec(&serde_json::json!({
            "install_id": self.owner, "linked_session": B64.encode(sealed)
        }))
        .map_err(|_| INVALID)?;
        if data.len() > 1024 * 1024 {
            return Err(INVALID.into());
        }
        crate::storage::atomic_write(path, &data).map_err(|_| INVALID.to_owned())?;
        self.confirmed.store(true, Ordering::Release);
        Ok(())
    }
}

#[derive(Serialize)]
struct Registration<'a> {
    v: u8,
    pkg: &'a str,
    key: &'a str,
    proof: &'a str,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Acknowledgement {
    v: u8,
    linked: bool,
}

#[allow(clippy::too_many_arguments)]
pub(super) fn link_message<'a>(
    origin: &'a str,
    base: &'a str,
    namespace: &'a str,
    path: &'a str,
    record: &'a Record,
    pkg: &'a str,
    key: &'a str,
    time: &'a str,
    nonce: &'a str,
) -> [&'a str; 16] {
    [
        "MORNYE-V2-DEVICE-V1",
        "MORNYE-DEVICE-LINK-1",
        origin,
        base,
        namespace,
        "POST",
        path,
        "free",
        &record.session_id,
        &record.install_id,
        &record.app_version,
        &record.platform,
        pkg,
        key,
        time,
        nonce,
    ]
}

pub(super) fn link_body(pkg: &str, key: &str, proof: &str) -> Result<String, String> {
    serde_json::to_string(&Registration {
        v: 1,
        pkg,
        key,
        proof,
    })
    .map_err(|_| "invalid registration".into())
}

impl SignedSessionClient {
    pub(super) fn schedule_migration(self: &Arc<Self>, record: &Record) {
        let Some(link) = &self.store.link else { return };
        if link.confirmed()
            || record.free_grant.is_empty()
            || !record.usable(self.registry.auth.now())
            || protocol::parse_time(&record.expires_at).is_none()
            || record.free_grant != record.generation()
            || record.install_id != link.owner
            || !legacy_id(&link.owner)
            || [&record.session_id, &record.app_version]
                .iter()
                .any(|s| !s.bytes().all(|b| b.is_ascii_graphic()))
        {
            return;
        }
        let Ok(mut worker) = link.worker.try_lock() else {
            return;
        };
        if worker.as_ref().is_some_and(|h| !h.is_finished())
            || link
                .retry
                .lock()
                .expect("migration retry")
                .paused(&record.free_grant)
        {
            return;
        }
        let client = self.clone();
        let generation = link.generation.load(Ordering::Acquire);
        let expected = record.free_grant.clone();
        *worker = std::thread::Builder::new()
            .name("provider-enrollment".into())
            .spawn(move || {
                let link = client.store.link.as_ref().expect("provider link");
                let result = client.register_device(link, generation, &expected);
                if link.confirmed() || link.generation.load(Ordering::Acquire) != generation {
                    return;
                }
                let mut retry = link.retry.lock().expect("migration retry");
                retry.attempts = (retry.attempts + 1).min(7);
                let backoff =
                    (5u64 << retry.attempts) + u64::from(getrandom::u32().unwrap_or_default() % 5);
                let delay = result.unwrap_or_default();
                // A session refusal waits for a new ordinary grant. Never
                // prompt or refresh the current session for enrollment.
                let seconds = if retry.refused_session == expected {
                    delay
                } else {
                    delay.max(backoff)
                };
                retry.wait = Some((Instant::now(), Duration::from_secs(seconds)));
            })
            .ok();
    }

    fn register_device(&self, link: &Link, generation: u64, expected: &str) -> Result<u64, String> {
        let (Some(device), Some(package)) = (&self.device, &self.package) else {
            return Ok(0);
        };
        let scope = &device.catalog.scope;
        let check = || {
            self.registry.check()?;
            if link.generation.load(Ordering::Acquire) != generation || link.confirmed() {
                return Err("enrollment cancelled".into());
            }
            Ok(())
        };
        let current = |state: &super::coordinator::State| {
            check()?;
            let record = self.load()?;
            if state.blocked(&record)
                || state.challenge.is_some()
                || state.bootstrap.is_some()
                || state.exchange.is_some()
                || state.refresh.is_some()
                || record.install_id != link.owner
                || record.generation() != expected
                || record.free_grant != expected
                || !record.usable(self.registry.auth.now())
            {
                return Err("provider session changed".to_owned());
            }
            Ok(record)
        };
        let approval = device.catalog.authorize(&self.network, package, &check)?;
        if !device.catalog.permits_migration(package, &approval) {
            return Ok(60);
        }
        let record = current(&self.scope.lock().expect("signed session coordinator lock"))?;
        let path = format!("{}{ROUTE}", scope.base_path);
        let url = protocol::endpoint(&self.config, ROUTE)?;
        if url != format!("{}{path}", scope.origin) || !scope.contains(&url) {
            return Ok(3600);
        }
        let now = self.registry.auth.now();
        let timestamp = protocol::timestamp(now)?;
        let nonce = protocol::random_hex(16)?;
        let key = device.public_key();
        let proof = device.sign(&link_message(
            &scope.origin,
            &scope.base_path,
            &scope.namespace,
            &path,
            &record,
            &package.sha256,
            &key,
            &timestamp,
            &nonce,
        ));
        let body = link_body(&package.sha256, &key, &proof)?;
        let mut headers = protocol::signed_headers(
            &self.config,
            &record,
            "POST",
            &url,
            body.as_bytes(),
            now,
            &nonce,
        )?;
        headers.insert("content-type".into(), "application/json".into());
        let response = self
            .network
            .signed_request(
                HttpRequest {
                    method: "POST".into(),
                    url: url.clone(),
                    body,
                    headers,
                    default_json: false,
                    user_agent: format!("Mornye/{}", self.config.app_version),
                },
                Some(Duration::from_secs(8)),
                check,
            )
            .map_err(|_| "enrollment unavailable")?;
        check()?;
        let retry = protocol::retry_seconds(
            &response,
            &protocol::ErrorContract::parse(&response.body),
            self.registry.auth.now(),
        )
        .max(0) as u64;
        if response.status != 200 {
            if matches!(response.status, 401 | 428) {
                link.retry.lock().expect("migration retry").refused_session = expected.to_owned();
                return Ok(retry);
            }
            return Ok(retry.max(match response.status {
                403 | 404 | 409 => 3600,
                _ => 0,
            }));
        }
        if response.url != url
            || response.body.len() > 1024
            || !serde_json::from_slice::<Acknowledgement>(&response.body)
                .is_ok_and(|ack| ack.v == 1 && ack.linked)
            || !device.catalog.permits_migration(package, &approval)
        {
            return Ok(3600);
        }
        let state = self.scope.lock().expect("signed session coordinator lock");
        let mut latest = current(&state)?;
        latest.free_grant.clear();
        link.save(self.store.path(), &latest)?;
        self.diagnostic("provider enrollment confirmed");
        Ok(0)
    }
}
