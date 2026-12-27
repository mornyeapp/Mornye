//! mDNS browses: Google Cast receivers (`_googlecast._tcp`, TXT `id` is a
//! stable device id, `fn` the name the owner gave it, `md` the model),
//! FCast receivers and BluOS players.

use crate::discovery::{Device, Kind, Registry};
use futures_util::{StreamExt, stream};
use mdns_sd::{IfKind, ResolvedService, ServiceDaemon, ServiceEvent};
use std::collections::BTreeMap;
use std::net::IpAddr;
use std::time::Duration;
use tokio::runtime::Handle;
use tokio::task::JoinHandle;

pub(crate) struct Service {
    types: &'static [&'static str],
    /// The device a resolved instance stands for, `None` to skip it.
    parse: fn(&ResolvedService) -> Option<Device>,
}

pub(crate) const GOOGLE_CAST: Service = Service {
    types: &["_googlecast._tcp.local."],
    parse: google_cast,
};

pub(crate) const FCAST: Service = Service {
    types: &["_fcast._tcp.local."],
    parse: crate::fcast::device,
};

pub(crate) const BLUOS: Service = Service {
    types: &["_musc._tcp.local.", "_musp._tcp.local."],
    parse: crate::bluos::device,
};

/// One player can advertise both BluOS services. Forget it only after
/// the last announcement for its endpoint has gone away.
#[derive(Default)]
pub(crate) struct Instances(BTreeMap<String, String>);

impl Instances {
    pub(crate) fn update(&mut self, registry: &Registry, name: String, device: Option<Device>) {
        let old = match device {
            Some(device) => {
                if self.0.get(&name) == Some(&device.id) {
                    registry.upsert(device);
                    return;
                }
                let old = self.0.insert(name, device.id.clone());
                registry.upsert(device);
                old
            }
            None => self.0.remove(&name),
        };
        if let Some(id) = old
            && !self.0.values().any(|other| *other == id)
        {
            registry.remove(&id);
        }
    }
}

/// A running browse; dropping it stops the mDNS daemon.
pub(crate) struct Browse {
    daemon: ServiceDaemon,
    worker: JoinHandle<()>,
    types: &'static [&'static str],
}

impl Browse {
    pub(crate) fn start(
        runtime: &Handle,
        service: &Service,
        registry: Registry,
    ) -> Result<Self, String> {
        let fail = |error: mdns_sd::Error| format!("Device discovery failed: {error}");
        let daemon = ServiceDaemon::new().map_err(fail)?;
        // Receivers answer on IPv4; link-local IPv6 answers only add
        // addresses a sender cannot always route to.
        let _ = daemon.disable_interface(vec![IfKind::IPv6, IfKind::LoopbackV4]);
        let mut streams = Vec::new();
        for ty in service.types {
            match daemon.browse(ty) {
                Ok(events) => streams.push(events.into_stream()),
                Err(error) => {
                    let _ = daemon.shutdown();
                    return Err(fail(error));
                }
            }
        }
        let parse = service.parse;
        let worker = runtime.spawn(async move {
            let mut events = stream::select_all(streams);
            let mut names = Instances::default();
            while let Some(event) = events.next().await {
                match event {
                    ServiceEvent::ServiceResolved(service) => {
                        names.update(&registry, service.fullname.clone(), parse(&service));
                    }
                    ServiceEvent::ServiceRemoved(_, fullname) => {
                        names.update(&registry, fullname, None);
                    }
                    _ => {}
                }
            }
        });
        Ok(Self {
            daemon,
            worker,
            types: service.types,
        })
    }
}

impl Drop for Browse {
    fn drop(&mut self) {
        self.worker.abort();
        for ty in self.types {
            let _ = self.daemon.stop_browse(ty);
        }
        if let Ok(done) = self.daemon.shutdown() {
            let _ = done.recv_timeout(Duration::from_millis(250));
        }
    }
}

pub(crate) fn txt(service: &ResolvedService, key: &str) -> String {
    service
        .txt_properties
        .get_property_val_str(key)
        .unwrap_or_default()
        .to_owned()
}

pub(crate) fn ipv4(service: &ResolvedService) -> Option<IpAddr> {
    service
        .addresses
        .iter()
        .map(|address| address.to_ip_addr())
        .find(IpAddr::is_ipv4)
}

/// The instance label of `name.<service type>`.
pub(crate) fn instance(service: &ResolvedService) -> &str {
    service
        .fullname
        .strip_suffix(service.ty_domain.as_str())
        .map_or(service.fullname.as_str(), |name| name.trim_end_matches('.'))
}

fn google_cast(service: &ResolvedService) -> Option<Device> {
    let host = ipv4(service)?;
    let id = Some(txt(service, "id")).filter(|id| !id.is_empty())?;
    let name = Some(txt(service, "fn"))
        .filter(|name| !name.is_empty())
        .unwrap_or_else(|| instance(service).to_owned());
    Some(Device::new(
        Kind::Cast,
        &id,
        &name,
        &txt(service, "md"),
        host,
        service.port,
    ))
}

#[cfg(test)]
mod tests {
    use super::*;
    use mdns_sd::ServiceInfo;
    use std::sync::{Arc, Mutex};

    #[test]
    fn other_browsers_preserve_receiver_identity_and_address_updates() {
        let devices = Arc::new(Mutex::new(BTreeMap::new()));
        let registry = Registry::new(Arc::clone(&devices), |_| {});
        for (service, id, name) in [
            (&GOOGLE_CAST, "1234", "Bedroom"),
            (&FCAST, "fcast:Speaker", "Speaker"),
        ] {
            let mut instances = Instances::default();
            let mut fullname = String::new();
            for address in ["192.168.1.2", "192.168.1.3"] {
                let txt = [("fn", "Bedroom"), ("id", "1234"), ("md", "Receiver")];
                let resolved = ServiceInfo::new(
                    service.types[0],
                    "Speaker",
                    "host.local.",
                    address,
                    8009,
                    &txt[..],
                )
                .unwrap()
                .as_resolved_service();
                fullname = resolved.fullname.clone();
                instances.update(&registry, fullname.clone(), (service.parse)(&resolved));
                let list = devices.lock().unwrap();
                assert_eq!(list.len(), 1);
                assert_eq!(list[id].name, name);
                assert_eq!(list[id].host.to_string(), address);
            }
            instances.update(&registry, fullname, None);
            assert!(devices.lock().unwrap().is_empty());
        }
    }

    #[test]
    fn bluos_aliases_deduplicate_without_merging_zones_or_losing_early_removals() {
        let devices = Arc::new(Mutex::new(BTreeMap::new()));
        let registry = Registry::new(Arc::clone(&devices), |_| {});
        let mut names = Instances::default();
        let resolve = |ty, address, port| {
            let service = ServiceInfo::new(ty, "Office.1", "node.local.", address, port, None)
                .unwrap()
                .as_resolved_service();
            (service.fullname.clone(), (BLUOS.parse)(&service))
        };
        let (first, zone) = resolve(BLUOS.types[0], "192.168.1.4", 11000);
        let (second, alias) = resolve(BLUOS.types[1], "192.168.1.4", 11000);
        assert_eq!(zone, alias);
        assert_eq!(zone.as_ref().unwrap().name, "Office.1");
        names.update(&registry, first.clone(), zone);
        names.update(&registry, second.clone(), alias);
        assert_eq!(devices.lock().unwrap().len(), 1);
        names.update(&registry, first, None);
        assert_eq!(devices.lock().unwrap().len(), 1);
        let (_, other) = resolve(BLUOS.types[1], "192.168.1.4", 11010);
        names.update(&registry, "Studio".into(), other);
        assert_eq!(devices.lock().unwrap().len(), 2);
        names.update(&registry, second, None);
        let list = devices.lock().unwrap();
        assert_eq!(list.len(), 1);
        assert!(list.contains_key("bluos:192.168.1.4:11010"));
        assert!(resolve(BLUOS.types[0], "203.0.113.7", 11000).1.is_none());
    }
}
