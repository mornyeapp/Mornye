//! Signed session coordination: shared in-flight requests and per-session challenge state.

use super::{RecordStore, RuntimeHints, catalog, device, protocol};
use crate::auth::{AuthRegistry, PendingAuthRequest};
use crate::environment::PackageSource;
use crate::manifest::SignedSession;
use crate::storage::StorageMasterKey;
use mornye_network::{HttpRequest, HttpResponse, NetworkSession};
use serde_json::{Value, json};
use std::collections::{BTreeMap, BTreeSet};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Condvar, Mutex};
use std::time::{Duration, Instant};
use zeroize::Zeroizing;

pub(super) type Check<'a> = &'a dyn Fn() -> Result<(), String>;

#[derive(Default)]
pub(super) struct Flight {
    result: Mutex<Option<Result<(), String>>>,
    done: Condvar,
}

impl Flight {
    pub fn finish(&self, result: Result<(), String>) {
        *self.result.lock().expect("signed session flight lock") = Some(result);
        self.done.notify_all();
    }

    /// Ends the flight with its owner's `result`. A cancelled owner must not
    /// cancel the operations that wait for it: one of them takes over.
    pub fn finish_as<T>(&self, result: &Result<T, String>, owner: &Result<(), String>) {
        self.finish(match result {
            Err(error) if owner.is_ok() => Err(error.clone()),
            _ => Ok(()),
        });
    }

    pub fn wait(&self, check: Check<'_>) -> Result<(), String> {
        let mut result = self.result.lock().expect("signed session flight lock");
        loop {
            check()?;
            if let Some(result) = &*result {
                return result.clone();
            }
            result = self
                .done
                .wait_timeout(result, Duration::from_millis(10))
                .expect("signed session flight wait")
                .0;
        }
    }
}

#[derive(Default)]
pub(super) struct State {
    pub clear_generation: u64,
    pub completed_grant: String,
    pub blocked_generation: String,
    pub challenge: Option<PendingAuthRequest>,
    pub pending_ids: BTreeSet<String>,
    pub bootstrap: Option<Arc<Flight>>,
    pub refresh: Option<Arc<Flight>>,
    pub exchange: Option<Arc<Flight>>,
    // Dropping this marker invalidates work after logout, refresh or replacement.
    pub pow_session: Option<(String, Arc<()>)>,
    pub last_work: Option<[u8; 32]>,
    pub(super) link: Option<Arc<super::migration::Link>>,
}

impl State {
    pub fn blocked(&self, record: &protocol::Record) -> bool {
        let generation = record.generation();
        !generation.is_empty() && self.blocked_generation == generation
    }

    pub fn clear_challenge(&mut self, auth: &AuthRegistry) {
        for id in &self.pending_ids {
            auth.clear_pending(id);
        }
        self.pending_ids.clear();
        self.challenge = None;
    }

    pub fn remember(&mut self, pending: PendingAuthRequest) {
        self.pending_ids.insert(pending.extension_id.clone());
        self.challenge = Some(pending);
    }
}

pub struct SignedRegistry {
    root: PathBuf,
    pub(super) auth: Arc<AuthRegistry>,
    hints: Mutex<RuntimeHints>,
    scopes: Mutex<BTreeMap<PathBuf, Arc<Mutex<State>>>>,
    pub(super) grants: Mutex<BTreeMap<String, Zeroizing<String>>>,
    devices: Mutex<BTreeMap<catalog::Scope, Arc<device::Device>>>,
    master: Option<Arc<StorageMasterKey>>,
    logs: Arc<crate::logging::LogBuffer>,
    pub(crate) progress: Arc<mornye_core::progress::ProgressRegistry>,
    pub(super) power: super::power::PowerBudget,
    closed: AtomicBool,
}

impl SignedRegistry {
    pub fn new(root: &Path, auth: Arc<AuthRegistry>) -> Arc<Self> {
        Self::with_host(root, auth, None, Arc::default())
    }

    pub(crate) fn with_host(
        root: &Path,
        auth: Arc<AuthRegistry>,
        master: Option<Arc<StorageMasterKey>>,
        logs: Arc<crate::logging::LogBuffer>,
    ) -> Arc<Self> {
        Arc::new(Self {
            root: root.to_owned(),
            auth,
            hints: Mutex::default(),
            scopes: Mutex::default(),
            grants: Mutex::default(),
            devices: Mutex::default(),
            master,
            logs,
            progress: Arc::default(),
            power: Default::default(),
            closed: AtomicBool::new(false),
        })
    }

    pub(crate) fn set_optional_work_power(&self, paused: bool, constrained: bool) {
        self.power.update(paused, constrained);
    }

    pub fn set_runtime_state(&self, raw: &str) -> Result<(), String> {
        self.check()?;
        *self.hints.lock().expect("session hints lock") = RuntimeHints::parse(raw);
        Ok(())
    }

    pub fn set_grant(&self, id: &str, grant: &str) -> Result<(), String> {
        let mut grants = self.grants.lock().expect("session grants lock");
        self.check()?;
        if !id.trim().is_empty() && !grant.trim().is_empty() {
            grants.insert(id.trim().into(), Zeroizing::new(grant.trim().into()));
        }
        Ok(())
    }

    pub fn session(
        self: &Arc<Self>,
        id: &str,
        config: SignedSession,
        network: Arc<NetworkSession>,
    ) -> Result<Arc<SignedSessionClient>, String> {
        self.session_for_source(id, config, network, "", PackageSource::default())
    }

    fn device_for(
        &self,
        config: &SignedSession,
        master: &StorageMasterKey,
    ) -> Result<Option<Arc<device::Device>>, String> {
        let scope = catalog::Scope::parse(&config.base_url, &config.namespace)?;
        let mut devices = self.devices.lock().expect("verification gateways");
        if let Some(active) = devices.get(&scope) {
            return Ok(Some(active.clone()));
        }
        let device = device::Device::open(&self.root, master, scope.clone())?;
        if let Some(active) = &device {
            devices.insert(scope, active.clone());
        }
        Ok(device)
    }

    pub(crate) fn session_for_source(
        self: &Arc<Self>,
        id: &str,
        config: SignedSession,
        network: Arc<NetworkSession>,
        version: &str,
        source: PackageSource<'_>,
    ) -> Result<Arc<SignedSessionClient>, String> {
        self.check()?;
        // Retired test packages must never fall through to ordinary V2.
        if config.staging_free_transfer {
            return Err("Unsupported test package".into());
        }
        let requested = protocol::requests_device(&config);
        let config = protocol::defaults(config);
        let mut store = RecordStore::open(&self.root, &config)?;
        let legacy = if requested {
            store.legacy_record()?
        } else {
            None
        };
        let device = if requested && let Some(master) = self.master.as_ref() {
            let device = match self.device_for(&config, master) {
                Err(_) if legacy.is_some() => None,
                result => result?,
            };
            if legacy.is_none()
                && let Some(active) = &device
            {
                store.bind_device(id, &active.install_id, master);
            }
            device
        } else {
            None
        };
        let package = device
            .as_ref()
            .map(|_| catalog::Package::from_source(id, version, source));
        let mut scopes = self.scopes.lock().expect("signed session scopes lock");
        self.check()?;
        let scope = Arc::clone(scopes.entry(store.path().to_owned()).or_default());
        drop(scopes);
        if let (Some(previous), Some(device), Some(master)) =
            (legacy, device.as_ref(), self.master.as_ref())
        {
            // The old slot remains the authority for this provider's quota.
            let mut state = scope.lock().expect("signed session coordinator lock");
            let link = state.link.get_or_insert_with(|| {
                Arc::new(super::migration::Link::new(
                    master, device, id, &previous, &config,
                ))
            });
            if !link.matches(id, &previous, device, &config) {
                return Err("incompatible provider installation".into());
            }
            if !previous.linked_session.is_empty() {
                link.open(&previous)?;
            }
            store.link = Some(link.clone());
        }
        Ok(Arc::new(SignedSessionClient {
            id: id.to_owned(),
            registry: Arc::clone(self),
            device,
            package,
            config,
            store,
            scope,
            network,
            issued: Mutex::default(),
            migration_enabled: AtomicBool::new(false),
            verification_url: Mutex::new(String::new()),
        }))
    }

    pub(super) fn check(&self) -> Result<(), String> {
        if self.closed.load(Ordering::Acquire) {
            Err("extension environment closed".into())
        } else {
            Ok(())
        }
    }

    pub fn shutdown(&self) {
        self.closed.store(true, Ordering::Release);
        for device in self.devices.lock().expect("verification gateways").values() {
            if let Some(worker) = device.pow_worker.lock().expect("proof worker").take() {
                let _ = worker.join();
            }
        }
        self.grants.lock().expect("session grants lock").clear();
        for state in self
            .scopes
            .lock()
            .expect("signed session scopes lock")
            .values()
        {
            let link = {
                let mut state = state.lock().expect("signed session coordinator lock");
                state.clear_challenge(&self.auth);
                state.link.clone()
            };
            if let Some(link) = link {
                link.finish();
            }
        }
    }

    pub(crate) fn forget_extension(&self, id: &str) {
        self.grants.lock().expect("session grants lock").remove(id);
        // Session records can be shared by multiple extensions through their
        // manifest namespace. Only remove this extension's pending challenge.
        for scope in self
            .scopes
            .lock()
            .expect("signed session scopes lock")
            .values()
        {
            let mut state = scope.lock().expect("signed session coordinator lock");
            state.pending_ids.remove(id);
            if let Some(link) = state.link.as_ref() {
                link.cancel(id);
            }
            if state
                .pow_session
                .as_ref()
                .is_some_and(|(owner, _)| owner == id)
            {
                state.pow_session = None;
            }
            if state
                .challenge
                .as_ref()
                .is_some_and(|pending| pending.extension_id == id)
            {
                state.challenge = None;
            }
        }
    }
}

pub struct SignedSessionClient {
    pub(super) device: Option<Arc<device::Device>>,
    pub(super) package: Option<catalog::Package>,
    pub(super) id: String,
    pub(super) registry: Arc<SignedRegistry>,
    pub(super) config: SignedSession,
    pub(super) store: RecordStore,
    pub(super) scope: Arc<Mutex<State>>,
    pub(super) network: Arc<NetworkSession>,
    pub(super) issued: Mutex<Option<super::fetch::IssuedTicket>>,
    migration_enabled: AtomicBool,
    verification_url: Mutex<String>,
}

impl SignedSessionClient {
    pub(super) fn active_device(&self) -> Option<&Arc<device::Device>> {
        self.device.as_ref().filter(|_| {
            self.store.link.as_ref().is_none_or(|link| {
                link.confirmed() && self.migration_enabled.load(Ordering::Acquire)
            })
        })
    }

    pub(crate) fn device_bound(&self) -> bool {
        self.active_device().is_some()
    }

    // Host-only grants and ticket handles also apply before enrollment and
    // when a previously opted-in provider falls back to ordinary verification.
    pub(crate) fn host_managed(&self) -> bool {
        protocol::requests_device(&self.config)
    }

    pub(crate) fn device_challenge(&self) -> Option<PendingAuthRequest> {
        self.active_device()?.pending(&self.registry.auth)
    }
    pub(super) fn diagnostic(&self, event: &'static str) {
        let _ = self.registry.logs.add("debug", "SignedSession", event);
    }
    pub(super) fn check(&self, check: Check<'_>) -> Result<(), String> {
        self.registry.check()?;
        check()
    }

    pub(super) fn authorize(&self, check: Check<'_>) -> Result<Option<super::pow::Policy>, String> {
        self.check(check)?;
        if self
            .store
            .link
            .as_ref()
            .is_some_and(|link| !link.confirmed())
        {
            return Ok(None);
        }
        if let Some(device) = &self.device {
            let package = self
                .package
                .as_ref()
                .ok_or("Shared verification unavailable")?;
            let approval = device
                .catalog
                .authorize(&self.network, package, &|| self.check(check));
            if self.store.link.is_some() {
                self.migration_enabled.store(
                    approval.as_ref().is_ok_and(|a| a.migration),
                    Ordering::Release,
                );
            }
            return Ok(approval?.pow);
        }
        Ok(None)
    }

    pub(super) fn load(&self) -> Result<protocol::Record, String> {
        self.store
            .load(&self.registry.hints.lock().expect("session hints lock"))
    }

    pub fn status(&self) -> Result<Value, String> {
        self.status_with_check(&|| Ok(()))
    }

    pub(crate) fn status_with_check(&self, check: Check<'_>) -> Result<Value, String> {
        self.authorize(check)?;
        let state = self.scope.lock().expect("signed session coordinator lock");
        let record = self.load()?;
        let blocked = state.blocked(&record);
        Ok(
            json!({"authenticated":record.usable(self.registry.auth.now()) && !blocked, "verification_required":blocked,
            "expires_at":record.expires_at,
            "install_id":if self.host_managed() { "" } else { &record.install_id },
            "session_id":if self.host_managed() { "" } else { &record.session_id },
            "app_version":self.config.app_version,"platform":self.config.platform}),
        )
    }

    pub fn clear(&self) -> Result<(), String> {
        self.clear_with_check(&|| Ok(()))
    }

    pub(crate) fn clear_with_check(&self, check: Check<'_>) -> Result<(), String> {
        self.authorize(check)?;
        if let Some(link) = &self.store.link {
            link.cancel(&self.id);
        }
        self.issued.lock().expect("issued ticket").take();
        let mut state = self.scope.lock().expect("signed session coordinator lock");
        let mut record = self.load()?;
        record.clear();
        self.store.save(&record)?;
        state.pow_session = None;
        state.clear_generation = state.clear_generation.wrapping_add(1);
        state.completed_grant.clear();
        state.blocked_generation.clear();
        state.clear_challenge(&self.registry.auth);
        self.registry
            .grants
            .lock()
            .expect("session grants lock")
            .remove(&self.id);
        self.registry.auth.clear_pending(&self.id);
        Ok(())
    }

    pub fn take_verification_url(&self) -> String {
        std::mem::take(
            &mut self
                .verification_url
                .lock()
                .expect("signed session verification URL lock"),
        )
    }

    pub(super) fn verification_required(&self, url: String) -> Value {
        if !url.is_empty() {
            *self
                .verification_url
                .lock()
                .expect("signed session verification URL lock") = url.clone();
        }
        if self.host_managed() {
            return json!({"ok":false,"needsVerification":true,"error":"VERIFY_REQUIRED"});
        }
        json!({"ok":false,"needsVerification":true,"error":"VERIFY_REQUIRED","open_auth_url":url,"auth_url":url})
    }

    #[allow(clippy::too_many_arguments)]
    pub(super) fn request(
        &self,
        method: &str,
        url: String,
        body: String,
        mut headers: BTreeMap<String, String>,
        device_proof: Option<&str>,
        timeout: Option<Duration>,
        check: Check<'_>,
    ) -> Result<(HttpResponse, Option<super::pow::Policy>), String> {
        if super::migration::reserved(&url) {
            return Err("reserved signed route".into());
        }
        if let Some(device) = &self.device
            && !device.catalog.scope.contains(&url)
        {
            return Err("Request outside verification gateway".into());
        }
        let advertised = self.authorize(check)?;
        if device_proof.is_some() && !self.device_bound() {
            return Err("Shared verification unavailable".into());
        }
        let policy =
            device_proof.and_then(|proof| self.opt_in_pow(&mut headers, proof, advertised));
        // Header matching is case-insensitive on the wire. Normalize before
        // applying extension overrides so a lowercase override cannot coexist.
        headers = headers
            .into_iter()
            .map(|(key, value)| (key.to_ascii_lowercase(), value))
            .collect();
        headers
            .entry("accept".into())
            .or_insert_with(|| "application/json".into());
        self.network
            .signed_request(
                HttpRequest {
                    url,
                    method: method.into(),
                    body,
                    headers,
                    default_json: false,
                    user_agent: format!("Mornye/{}", self.config.app_version),
                },
                timeout,
                || self.check(check),
            )
            .map(|response| (response, policy))
    }

    #[allow(clippy::too_many_arguments)]
    pub(super) fn signed_request(
        &self,
        record: &protocol::Record,
        method: &str,
        path: &str,
        body: &str,
        extras: &BTreeMap<String, String>,
        download: Option<&super::pow::Download>,
        timeout: Option<Duration>,
        check: Check<'_>,
    ) -> Result<HttpResponse, String> {
        let url = protocol::endpoint(&self.config, path)?;
        let mut headers: BTreeMap<_, _> = protocol::signed_headers(
            &self.config,
            record,
            method,
            &url,
            body.as_bytes(),
            self.registry.auth.now(),
            &protocol::random_hex(12)?,
        )?
        .into_iter()
        .map(|(key, value)| (key.to_ascii_lowercase(), value))
        .collect();
        if !body.is_empty() {
            headers.insert("content-type".into(), "application/json".into());
        }
        for (key, value) in extras {
            let key = key.to_ascii_lowercase();
            if (headers.contains_key(&key) && key != "content-type")
                || key.starts_with("x-mornye-device-")
                || key.starts_with("x-mornye-pow")
                || super::pow::host_header(&key)
                || matches!(
                    key.as_str(),
                    "x-mornye-auth-intent" | "x-mornye-package-sha256"
                )
                || matches!(
                    key.as_str(),
                    "host" | "content-length" | "transfer-encoding"
                )
            {
                return Err("cannot override signed request headers".into());
            }
            headers.insert(key, value.clone());
        }
        if let Some(download) = download {
            self.sign_download(download, record, &mut headers);
        }
        self.request(method, url, body.into(), headers, None, timeout, check)
            .map(|(response, _)| response)
    }

    pub(super) fn wait(&self, delay: Duration, check: Check<'_>) -> Result<(), String> {
        let end = Instant::now() + delay;
        loop {
            self.check(check)?;
            let Some(remaining) = end.checked_duration_since(Instant::now()) else {
                return Ok(());
            };
            std::thread::sleep(remaining.min(Duration::from_millis(10)));
        }
    }
}
