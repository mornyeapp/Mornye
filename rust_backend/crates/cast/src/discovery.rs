//! The receivers on the local network, of every kind the app asked for. Each
//! kind browses on its own (mDNS for Google Cast, FCast and BluOS, SSDP for DLNA)
//! into one shared list, and one kind failing to start leaves the others.

use crate::{dlna, mdns};
use serde::Serialize;
use std::collections::{BTreeMap, BTreeSet};
use std::net::IpAddr;
use std::sync::{Arc, Mutex};
use tokio::runtime::Handle;

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum Kind {
    Cast,
    Dlna,
    Fcast,
    Bluos,
    Roku,
}

impl Kind {
    pub(crate) const ALL: [Self; 5] =
        [Self::Cast, Self::Dlna, Self::Fcast, Self::Bluos, Self::Roku];

    pub(crate) fn parse(name: &str) -> Option<Self> {
        Self::ALL
            .into_iter()
            .find(|kind| kind.name().eq_ignore_ascii_case(name))
    }

    pub(crate) fn name(self) -> &'static str {
        match self {
            Self::Cast => "cast",
            Self::Dlna => "dlna",
            Self::Fcast => "fcast",
            Self::Bluos => "bluos",
            Self::Roku => "roku",
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct Device {
    /// Google Cast ids as the receiver gives them; other kinds are prefixed
    /// with their kind (`dlna:<UDN>`, `fcast:<name>`).
    pub id: String,
    pub name: String,
    pub model: String,
    pub host: IpAddr,
    pub port: u16,
    pub kind: Kind,
    /// Where a DLNA renderer's description lives.
    #[serde(skip)]
    pub(crate) location: Option<String>,
}

impl Device {
    pub(crate) fn new(
        kind: Kind,
        id: &str,
        name: &str,
        model: &str,
        host: IpAddr,
        port: u16,
    ) -> Self {
        Self {
            id: id.into(),
            name: name.into(),
            model: model.into(),
            host,
            port,
            kind,
            location: None,
        }
    }
}

type Devices = Arc<Mutex<BTreeMap<String, Device>>>;
type Changed = Arc<dyn Fn(Vec<Device>) + Send + Sync>;

/// The shared device list and the app's change callback.
#[derive(Clone)]
pub(crate) struct Registry {
    devices: Devices,
    changed: Changed,
}

impl Registry {
    pub(crate) fn new(
        devices: Devices,
        changed: impl Fn(Vec<Device>) + Send + Sync + 'static,
    ) -> Self {
        Self {
            devices,
            changed: Arc::new(changed),
        }
    }

    pub(crate) fn upsert(&self, device: Device) {
        let changed = {
            let mut list = self.devices.lock().expect("cast devices");
            (list.get(&device.id) != Some(&device))
                .then(|| list.insert(device.id.clone(), device))
                .is_some()
        };
        if changed {
            self.notify();
        }
    }

    pub(crate) fn remove(&self, id: &str) {
        let removed = self
            .devices
            .lock()
            .expect("cast devices")
            .remove(id)
            .is_some();
        if removed {
            self.notify();
        }
    }

    pub(crate) fn retain(&self, keep: impl Fn(&Device) -> bool) {
        let removed = {
            let mut list = self.devices.lock().expect("cast devices");
            let before = list.len();
            list.retain(|_, device| keep(device));
            list.len() != before
        };
        if removed {
            self.notify();
        }
    }

    fn notify(&self) {
        let list = self
            .devices
            .lock()
            .expect("cast devices")
            .values()
            .cloned()
            .collect();
        (self.changed)(list);
    }
}

/// The running browses; dropping one stops it.
pub(crate) struct Discovery {
    registry: Registry,
    running: BTreeMap<Kind, Box<dyn Send>>,
    #[cfg(any(target_os = "ios", test))]
    bonjour: mdns::Instances,
}

impl Discovery {
    pub(crate) fn new(registry: Registry) -> Self {
        Self {
            registry,
            running: BTreeMap::new(),
            #[cfg(any(target_os = "ios", test))]
            bonjour: mdns::Instances::default(),
        }
    }

    /// iOS resolves declared service types with system Bonjour. Ignore late
    /// events after the picker closes or switches to a different protocol.
    #[cfg(any(target_os = "ios", test))]
    pub(crate) fn bluos_bonjour(&mut self, event: &serde_json::Value) {
        if !self.running.contains_key(&Kind::Bluos) {
            return;
        }
        let (Some(ty @ ("_musc._tcp" | "_musp._tcp")), Some(name)) =
            (event["type"].as_str(), event["name"].as_str())
        else {
            return;
        };
        let device = event["port"].as_u64().and_then(|port| {
            let addresses = event["addresses"]
                .as_array()?
                .iter()
                .filter_map(|a| a.as_str()?.parse().ok());
            crate::bluos::endpoint(name, port.try_into().ok()?, addresses)
        });
        self.bonjour
            .update(&self.registry, format!("{name}.{ty}"), device);
    }

    /// Browses for exactly `kinds`. Fails only when nothing could start.
    pub(crate) fn set(&mut self, kinds: &BTreeSet<Kind>, runtime: &Handle) -> Result<(), String> {
        self.running.retain(|kind, _| kinds.contains(kind));
        #[cfg(any(target_os = "ios", test))]
        if !kinds.contains(&Kind::Bluos) {
            self.bonjour = mdns::Instances::default();
        }
        self.registry.retain(|device| kinds.contains(&device.kind));
        let mut failures = Vec::new();
        for &kind in kinds {
            if self.running.contains_key(&kind) {
                continue;
            }
            let registry = self.registry.clone();
            let started: Result<Box<dyn Send>, String> = match kind {
                Kind::Cast => mdns::Browse::start(runtime, &mdns::GOOGLE_CAST, registry).map(boxed),
                Kind::Fcast => mdns::Browse::start(runtime, &mdns::FCAST, registry).map(boxed),
                Kind::Bluos if cfg!(target_os = "ios") => Ok(boxed(())),
                Kind::Bluos => mdns::Browse::start(runtime, &mdns::BLUOS, registry).map(boxed),
                Kind::Dlna => dlna::Browse::start(runtime, registry).map(boxed),
                // Roku documents no way for another device to play a URL.
                Kind::Roku => continue,
            };
            match started {
                Ok(browse) => {
                    self.running.insert(kind, browse);
                }
                Err(error) => failures.push(error),
            }
        }
        match failures.into_iter().next() {
            Some(error) if self.running.is_empty() => Err(error),
            _ => Ok(()),
        }
    }
}

fn boxed(browse: impl Send + 'static) -> Box<dyn Send> {
    Box::new(browse)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bluos_bonjour_only_accepts_active_local_service_records() {
        let devices = Arc::new(Mutex::new(BTreeMap::new()));
        let mut running = Discovery::new(Registry::new(Arc::clone(&devices), |_| {}));
        let event = serde_json::json!({"type": "_musc._tcp", "name": "Den",
            "addresses": ["::1", "127.0.0.1", "192.168.1.4"], "port": 11000});
        running.bluos_bonjour(&event);
        assert!(devices.lock().unwrap().is_empty());
        running.running.insert(Kind::Bluos, boxed(()));
        running.bluos_bonjour(&event);
        assert!(
            devices
                .lock()
                .unwrap()
                .contains_key("bluos:192.168.1.4:11000")
        );
        running.bluos_bonjour(&serde_json::json!({"type": "_other._tcp", "name": "Other",
            "addresses": ["192.168.1.5"], "port": 11000}));
        running.bluos_bonjour(&serde_json::json!({"type": "_musp._tcp", "name": "Other",
            "addresses": ["127.0.0.1", "192.0.2.1"], "port": 11000}));
        assert_eq!(devices.lock().unwrap().len(), 1);
        running.bluos_bonjour(&serde_json::json!({"type": "_musc._tcp", "name": "Den"}));
        assert!(devices.lock().unwrap().is_empty());
    }

    #[test]
    fn kinds_have_the_contract_names() {
        assert_eq!(Kind::parse("DLNA"), Some(Kind::Dlna));
        assert_eq!(Kind::parse("BluOS"), Some(Kind::Bluos));
        assert_eq!(Kind::parse("airplay"), None);
        let device = Device::new(
            Kind::Fcast,
            "fcast:Den",
            "Den",
            "FCast",
            "192.0.2.4".parse().unwrap(),
            46899,
        );
        assert_eq!(
            serde_json::to_value(&device).unwrap(),
            serde_json::json!({"id": "fcast:Den", "name": "Den", "model": "FCast",
                "host": "192.0.2.4", "port": 46899, "kind": "fcast"})
        );
        // Google Cast devices say their kind too.
        let cast = Device::new(Kind::Cast, "abc", "Hall", "", device.host, 8009);
        assert_eq!(serde_json::to_value(&cast).unwrap()["kind"], "cast");
    }

    #[test]
    fn the_registry_tells_the_app_only_about_changes() {
        let calls = Arc::new(Mutex::new(Vec::new()));
        let seen = Arc::clone(&calls);
        let registry = Registry::new(Arc::default(), move |list: Vec<Device>| {
            seen.lock().unwrap().push(list.len());
        });
        let host = "192.0.2.4".parse().unwrap();
        let device = Device::new(Kind::Dlna, "dlna:uuid:1", "Den", "", host, 80);
        registry.upsert(device.clone());
        registry.upsert(device);
        registry.upsert(Device::new(Kind::Cast, "c1", "Hall", "", host, 8009));
        registry.retain(|device| device.kind == Kind::Cast);
        registry.remove("missing");
        assert_eq!(*calls.lock().unwrap(), [1, 2, 1]);
    }
}
