//! A gateway may approve packages only for its own HTTPS origin and scope.

use super::coordinator::{Check, Flight};
use super::pow::Policy;
use crate::environment::PackageSource;
use mornye_network::{HttpRequest, NetworkSession, url::UrlParts};
use serde::Deserialize;
use sha2::{Digest, Sha256};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

const TTL: Duration = Duration::from_secs(15 * 60);
const BACKOFF: Duration = Duration::from_secs(15);
const TIMEOUT: Duration = Duration::from_secs(5);
const MAX_BYTES: usize = 256 * 1024;
const UNAVAILABLE: &str = "Extension verification unavailable. Try again shortly.";
/// Names the network, by which the app offers the song again once it is back.
const UNREACHABLE: &str = "Extension verification unavailable: network request failed.";
const DENIED: &str = "This extension version is not approved for shared verification.";
const DISCOVERY: &str = "/.well-known/mornye-device-catalog.json";

#[derive(Clone, PartialEq, Eq, PartialOrd, Ord)]
pub(super) struct Scope {
    pub(super) origin: String,
    pub(super) base_path: String,
    pub(super) namespace: String,
}

impl Scope {
    pub(super) fn parse(base: &str, namespace: &str) -> Result<Self, String> {
        let invalid = "Invalid verification gateway";
        let parts = UrlParts::parse(base).ok_or(invalid)?;
        let url = url::Url::parse(base).map_err(|_| invalid)?;
        // Both the HTTP transport and URL parser must agree on the literal
        // path. Reject escaped separators, dot segments and host aliases.
        let origin = url.origin().ascii_serialization();
        let path = url.path();
        let authority = format!("https://{}", parts.authority());
        if parts.scheme != "https"
            || parts.has_credentials
            || parts.hostname.is_empty()
            || parts.hostname.ends_with('.')
            || url.port() == Some(0)
            || !base.is_ascii()
            || base.contains(['?', '#', '\\', '%'])
            || base.bytes().any(|c| c.is_ascii_whitespace())
            || !(authority.eq_ignore_ascii_case(&origin)
                || (url.port().is_none()
                    && authority.eq_ignore_ascii_case(&format!("{origin}:443"))))
            || !(parts.raw_path == path || (parts.raw_path.is_empty() && path == "/"))
            || !valid_path(path)
            || namespace.is_empty()
            || super::protocol::namespace(namespace) != namespace
        {
            return Err(invalid.into());
        }
        Ok(Self {
            origin,
            base_path: path.into(),
            namespace: namespace.into(),
        })
    }

    pub(super) fn key(&self) -> String {
        let name = format!("{}\n{}\n{}", self.origin, self.base_path, self.namespace);
        mornye_core::lower_hex(&Sha256::digest(name.as_bytes()))
    }

    pub(super) fn contains(&self, target: &str) -> bool {
        let Ok(url) = url::Url::parse(target) else {
            return false;
        };
        url.origin().ascii_serialization() == self.origin
            && (self.base_path == "/"
                || url
                    .path()
                    .strip_prefix(&self.base_path)
                    .is_some_and(|rest| rest.is_empty() || rest.starts_with('/')))
    }
}

fn valid_path(path: &str) -> bool {
    path == "/"
        || path.strip_prefix('/').is_some_and(|tail| {
            tail.split('/').all(|part| {
                !matches!(part, "" | "." | "..")
                    && part
                        .bytes()
                        .all(|c| c.is_ascii_alphanumeric() || b"-._~".contains(&c))
            })
        })
}

#[derive(Deserialize, PartialEq, Eq)]
#[serde(deny_unknown_fields, rename_all = "camelCase")]
pub(super) struct Package {
    id: String,
    version: String,
    pub(super) sha256: String,
    manifest_sha256: String,
    script_sha256: String,
}

impl Package {
    pub(super) fn from_source(id: &str, version: &str, source: PackageSource<'_>) -> Self {
        let hash = |text: &str| mornye_core::lower_hex(&Sha256::digest(text.as_bytes()));
        Self {
            id: id.into(),
            version: version.into(),
            sha256: source.archive_sha256.unwrap_or_default().into(),
            manifest_sha256: hash(source.manifest),
            script_sha256: hash(source.script),
        }
    }

    fn valid(&self) -> bool {
        !self.id.is_empty()
            && !self.version.is_empty()
            && [&self.sha256, &self.manifest_sha256, &self.script_sha256]
                .iter()
                .all(|digest| {
                    digest.len() == 64
                        && digest
                            .bytes()
                            .all(|b| b.is_ascii_hexdigit() && !b.is_ascii_uppercase())
                })
    }
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Inventory {
    version: u32,
    scopes: Vec<Approval>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields, rename_all = "camelCase")]
struct Approval {
    base_path: String,
    namespace: String,
    packages: Vec<Package>,
}

#[derive(Default)]
struct State {
    current: Option<(Instant, Approved)>,
    /// When and why the last request failed.
    failed: Option<(Instant, String)>,
    loading: Option<Arc<Flight>>,
}

struct Approved {
    packages: Vec<Package>,
    pow: Option<Policy>,
    migration: bool,
    ttl: Duration,
}

// Returned only to the caller whose package was checked. A no-store response
// can authorize this operation without entering the shared cache.
pub(super) struct Authorization {
    pub(super) pow: Option<Policy>,
    pub(super) migration: bool,
    uncached: bool,
}

impl Approved {
    fn authorize(&self, package: &Package) -> Result<Authorization, String> {
        if !self.packages.contains(package) {
            return Err(DENIED.into());
        }
        Ok(Authorization {
            pow: self.pow,
            migration: self.migration,
            uncached: self.ttl.is_zero(),
        })
    }
}

// None means fresh but not reusable. An exhausted max-age is stale.
fn cache_lifetime(headers: &std::collections::BTreeMap<String, Vec<String>>) -> Option<Duration> {
    let mut ttl = TTL;
    let mut age = Duration::ZERO;
    let mut single_use = false;
    for (name, values) in headers {
        if name.eq_ignore_ascii_case("age") {
            for value in values {
                age = age.max(Duration::from_secs(
                    value.trim().parse().unwrap_or(u64::MAX),
                ));
            }
        } else if name.eq_ignore_ascii_case("cache-control") {
            for field in values.iter().flat_map(|value| value.split(',')) {
                let (key, value) = field.split_once('=').unwrap_or((field, ""));
                match key.trim().to_ascii_lowercase().as_str() {
                    "no-store" | "no-cache" => single_use = true,
                    "max-age" => {
                        ttl = ttl.min(Duration::from_secs(
                            value.trim().trim_matches('"').parse().unwrap_or(0),
                        ))
                    }
                    _ => {}
                }
            }
        }
    }
    if ttl <= age || (single_use && !age.is_zero()) {
        Some(Duration::ZERO)
    } else if single_use {
        None
    } else {
        Some(ttl - age)
    }
}

pub(super) struct Catalog {
    pub(super) scope: Scope,
    url: String,
    state: Mutex<State>,
}

impl Catalog {
    #[cfg(test)]
    pub(super) fn seed(&self, packages: Vec<Package>) {
        self.state.lock().unwrap().current = Some((
            Instant::now(),
            Approved {
                packages,
                pow: None,
                migration: false,
                ttl: TTL,
            },
        ));
    }

    #[cfg(test)]
    pub(super) fn expire(&self) {
        self.state.lock().unwrap().current.as_mut().unwrap().0 -= TTL;
    }

    pub(super) fn new(scope: Scope) -> Self {
        Self {
            url: format!("{}{DISCOVERY}", scope.origin),
            scope,
            state: Mutex::default(),
        }
    }

    // Optional work may use an already authorized snapshot, never trigger discovery.
    pub(super) fn permits_answer(&self, package: &Package, policy: Policy) -> bool {
        let Ok(state) = self.state.lock() else {
            return false;
        };
        if let Some((loaded, approved)) = &state.current {
            return loaded.elapsed() < approved.ttl
                && approved.packages.contains(package)
                && approved.pow == Some(policy);
        }
        // An uncached authorization belongs only to the ongoing operation.
        state.failed.is_none() && state.loading.is_none()
    }

    fn fetch(&self, network: &NetworkSession, check: Check<'_>) -> Result<Approved, String> {
        let mut stream = network
            .without_redirects(Some(TIMEOUT))
            .open_response_stream(
                HttpRequest {
                    method: "GET".into(),
                    url: self.url.clone(),
                    body: String::new(),
                    headers: [
                        ("accept".into(), "application/json".into()),
                        ("cache-control".into(), "no-cache".into()),
                    ]
                    .into(),
                    default_json: false,
                    user_agent: "Mornye/1".into(),
                },
                check,
            )
            .map_err(|_| UNREACHABLE)?;
        if stream.response.status != 200 {
            return Err(UNAVAILABLE.into());
        }
        let data = stream
            .read_limited(MAX_BYTES, &mut [0; 8192], check)
            .map_err(|_| UNREACHABLE)?
            .ok_or(UNAVAILABLE)?;
        let inventory: Inventory = serde_json::from_slice(&data).map_err(|_| UNAVAILABLE)?;
        if inventory.version != 1 {
            return Err(UNAVAILABLE.into());
        }
        let mut selected = None;
        let mut seen = std::collections::BTreeSet::new();
        for entry in inventory.scopes {
            let mut versions = std::collections::BTreeSet::new();
            if !valid_path(&entry.base_path)
                || entry.namespace.is_empty()
                || super::protocol::namespace(&entry.namespace) != entry.namespace
                || !entry
                    .packages
                    .iter()
                    .all(|p| p.valid() && versions.insert((&p.id, &p.version)))
                || !seen.insert((entry.base_path.clone(), entry.namespace.clone()))
            {
                return Err(UNAVAILABLE.into());
            }
            if entry.base_path == self.scope.base_path && entry.namespace == self.scope.namespace {
                selected = Some(entry.packages);
            }
        }
        let discovery = Policy::discovery(&stream.response.headers);
        let lifetime = cache_lifetime(&stream.response.headers);
        Ok(Approved {
            packages: selected.unwrap_or_default(),
            pow: discovery.as_deref().and_then(Policy::decode),
            migration: lifetime != Some(Duration::ZERO)
                && discovery
                    .as_deref()
                    .is_some_and(super::migration::advertised),
            ttl: lifetime.unwrap_or_default(),
        })
    }

    pub(super) fn permits_migration(
        &self,
        package: &Package,
        authorization: &Authorization,
    ) -> bool {
        if !authorization.migration {
            return false;
        }
        self.state.lock().is_ok_and(|state| {
            if let Some((loaded, approved)) = &state.current {
                approved.migration
                    && loaded.elapsed() < approved.ttl
                    && approved.packages.contains(package)
            } else {
                authorization.uncached && state.failed.is_none()
            }
        })
    }

    // Check at use, including for long-lived VMs. Never hold a session lock
    // during network I/O. Revocations apply to all VMs at the next refresh.
    pub(super) fn authorize(
        &self,
        network: &NetworkSession,
        package: &Package,
        check: Check<'_>,
    ) -> Result<Authorization, String> {
        // Share approvals only. Each caller must have its own network grant,
        // including on a cache hit or after an extension has been unloaded.
        if !package.valid() || network.validate_url(&self.url).is_err() {
            return Err(DENIED.into());
        }
        loop {
            check()?;
            let mut state = self.state.lock().expect("catalog state");
            if let Some((loaded, inventory)) = &state.current
                && loaded.elapsed() < inventory.ttl
            {
                return inventory.authorize(package);
            }
            if let Some((at, reason)) = &state.failed
                && at.elapsed() < BACKOFF
            {
                return Err(reason.clone());
            }
            if let Some(flight) = state.loading.clone() {
                drop(state);
                flight.wait(check)?;
                continue;
            }
            let flight = Arc::new(Flight::default());
            state.loading = Some(flight.clone());
            state.current = None;
            drop(state);

            let result = self.fetch(network, check);
            let active = check();
            let mut state = self.state.lock().expect("catalog state");
            state.loading = None;
            let decision = match result {
                Ok(inventory) => {
                    let approved = inventory.authorize(package);
                    if !inventory.ttl.is_zero() {
                        state.current = Some((Instant::now(), inventory));
                    }
                    state.failed = None;
                    approved
                }
                Err(error) => {
                    if active.is_ok() {
                        state.failed = Some((Instant::now(), error.clone()));
                    }
                    Err(error)
                }
            };
            drop(state);
            // A cancelled owner must not poison unrelated waiting operations.
            flight.finish(Ok(()));
            active?;
            return decision;
        }
    }
}
