//! Pairing without a PIN (`POST /mornye/v1/pair/request` and `pair/wait`).
//! A phone asks; a person allows or denies it on this computer, or the
//! computer allows it at once when it trusts its local network and the phone
//! is on it. As with `pair`, the phone pins the certificate before it sends
//! anything, so a relaying attacker cannot ask in its place.

use crate::store::{DeviceRecord, now_ms, random_bytes};
use std::collections::HashMap;
use std::net::IpAddr;
use std::sync::Mutex;
use std::time::Duration;
use tokio::sync::watch;
use tokio::time::Instant;

/// At most this many requests wait for an answer at once.
pub(crate) const MAX_PENDING: usize = 5;
/// An answered or expired request stays this long for the phone's last wait.
const KEEP_ANSWERED: Duration = Duration::from_secs(60);

/// Where a request stands.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) enum Status {
    Pending,
    Approved(DeviceRecord),
    Denied,
    Expired,
}

impl Status {
    /// The `status` the phone reads.
    pub(crate) fn name(&self) -> &'static str {
        match self {
            Self::Pending => "pending",
            Self::Approved(_) => "approved",
            Self::Denied => "denied",
            Self::Expired => "expired",
        }
    }
}

/// A rejected request.
#[derive(Debug, PartialEq, Eq)]
pub(crate) enum RequestError {
    /// Another request waits from the same address, or too many wait (429).
    RateLimited,
    /// No such waiting request for this device (404).
    NotFound,
    /// No random bytes for the id, or the device could not be stored (500).
    Failed(String),
}

/// A request as `linkPairRequest` reports it to the app.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) struct Opened {
    pub(crate) request_id: String,
    pub(crate) device_id: String,
    pub(crate) name: String,
    pub(crate) platform: String,
    pub(crate) address: IpAddr,
    pub(crate) expires_ms: i64,
    /// False when the same device asked again from the same address and got
    /// the request it already had.
    pub(crate) new: bool,
}

struct Request {
    device_id: String,
    name: String,
    platform: String,
    address: IpAddr,
    expires_at: Instant,
    expires_ms: i64,
    status: watch::Sender<Status>,
}

impl Request {
    fn is_pending(&self) -> bool {
        matches!(*self.status.borrow(), Status::Pending)
    }

    fn opened(&self, request_id: &str, new: bool) -> Opened {
        Opened {
            request_id: request_id.to_owned(),
            device_id: self.device_id.clone(),
            name: self.name.clone(),
            platform: self.platform.clone(),
            address: self.address,
            expires_ms: self.expires_ms,
            new,
        }
    }
}

pub(crate) struct PairRequests {
    requests: Mutex<HashMap<String, Request>>,
    ttl: Duration,
}

impl PairRequests {
    pub(crate) fn new(ttl: Duration) -> Self {
        Self {
            requests: Mutex::default(),
            ttl,
        }
    }

    pub(crate) fn ttl(&self) -> Duration {
        self.ttl
    }

    /// Opens a request from `address`, or returns the one the same device
    /// already has from there.
    pub(crate) fn open(
        &self,
        device_id: &str,
        name: &str,
        platform: &str,
        address: IpAddr,
    ) -> Result<Opened, RequestError> {
        let mut requests = self.requests.lock().expect("link pair requests");
        expire(&mut requests);
        let pending: Vec<(&String, &Request)> = requests
            .iter()
            .filter(|(_, request)| request.is_pending())
            .collect();
        if let Some((id, request)) = pending
            .iter()
            .find(|(_, request)| request.device_id == device_id && request.address == address)
        {
            return Ok(request.opened(id, false));
        }
        if pending.len() >= MAX_PENDING
            || pending
                .iter()
                .any(|(_, request)| request.address == address)
        {
            return Err(RequestError::RateLimited);
        }
        let request_id = crate::auth::hex(&random_bytes::<12>().map_err(RequestError::Failed)?);
        let request = Request {
            device_id: device_id.to_owned(),
            name: name.to_owned(),
            platform: platform.to_owned(),
            address,
            expires_at: Instant::now() + self.ttl,
            expires_ms: now_ms() + self.ttl.as_millis() as i64,
            status: watch::Sender::new(Status::Pending),
        };
        let opened = request.opened(&request_id, true);
        requests.insert(request_id, request);
        Ok(opened)
    }

    /// Allows (`store` pairs the device) or denies a waiting request. Returns
    /// the device it paired, or `None` after a denial; an unknown or already
    /// answered request is `NotFound`.
    pub(crate) fn answer(
        &self,
        request_id: &str,
        allow: bool,
        store: impl FnOnce(&str, &str, &str) -> Result<DeviceRecord, String>,
    ) -> Result<Option<DeviceRecord>, RequestError> {
        let mut requests = self.requests.lock().expect("link pair requests");
        expire(&mut requests);
        let request = requests
            .get(request_id)
            .filter(|request| request.is_pending())
            .ok_or(RequestError::NotFound)?;
        if !allow {
            request.status.send_replace(Status::Denied);
            return Ok(None);
        }
        let record = store(&request.device_id, &request.name, &request.platform)
            .map_err(RequestError::Failed)?;
        request
            .status
            .send_replace(Status::Approved(record.clone()));
        Ok(Some(record))
    }

    /// Marks `request_id` expired when it still waits (the expiry timer, run
    /// once per request). Returns whether it ended unanswered, now or when a
    /// wait found it overdue.
    pub(crate) fn expire(&self, request_id: &str) -> bool {
        let mut requests = self.requests.lock().expect("link pair requests");
        let expired = requests.get(request_id).is_some_and(|request| {
            if request.is_pending() {
                request.status.send_replace(Status::Expired);
            }
            *request.status.borrow() == Status::Expired
        });
        expire(&mut requests);
        expired
    }

    /// The request's status once answered, or as it is after `timeout`.
    pub(crate) async fn wait(
        &self,
        request_id: &str,
        device_id: &str,
        timeout: Duration,
    ) -> Result<Status, RequestError> {
        let (mut receiver, deadline) = {
            let mut requests = self.requests.lock().expect("link pair requests");
            expire(&mut requests);
            let request = requests
                .get(request_id)
                .filter(|request| request.device_id == device_id)
                .ok_or(RequestError::NotFound)?;
            (
                request.status.subscribe(),
                request.expires_at.min(Instant::now() + timeout),
            )
        };
        let answered = tokio::time::timeout_at(deadline, async {
            receiver
                .wait_for(|status| *status != Status::Pending)
                .await
                .map(|status| status.clone())
        })
        .await;
        if let Ok(Ok(status)) = answered {
            return Ok(status);
        }
        let mut requests = self.requests.lock().expect("link pair requests");
        expire(&mut requests);
        Ok(requests
            .get(request_id)
            .map_or(Status::Expired, |request| request.status.borrow().clone()))
    }

    /// Ends every waiting request (the server stops).
    pub(crate) fn clear(&self) {
        let mut requests = self.requests.lock().expect("link pair requests");
        for request in requests.values() {
            if request.is_pending() {
                request.status.send_replace(Status::Expired);
            }
        }
        requests.clear();
    }
}

/// Expires overdue requests and forgets those answered long enough ago.
fn expire(requests: &mut HashMap<String, Request>) {
    let now = Instant::now();
    for request in requests.values() {
        if now >= request.expires_at && request.is_pending() {
            request.status.send_replace(Status::Expired);
        }
    }
    requests.retain(|_, request| now < request.expires_at + KEEP_ANSWERED);
}

/// A private, loopback or link-local address: the local network.
pub(crate) fn is_local_address(address: IpAddr) -> bool {
    match address.to_canonical() {
        IpAddr::V4(ip) => ip.is_private() || ip.is_loopback() || ip.is_link_local(),
        IpAddr::V6(ip) => {
            let first = ip.segments()[0];
            ip.is_loopback()
                // fc00::/7, unique local.
                || (first & 0xfe00) == 0xfc00
                // fe80::/10, link-local.
                || (first & 0xffc0) == 0xfe80
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::net::{Ipv4Addr, Ipv6Addr};
    use std::sync::Arc;

    const PHONE: IpAddr = IpAddr::V4(Ipv4Addr::new(192, 168, 1, 20));

    fn record(device_id: &str, name: &str, platform: &str) -> Result<DeviceRecord, String> {
        Ok(DeviceRecord {
            device_id: device_id.to_owned(),
            name: name.to_owned(),
            platform: platform.to_owned(),
            api_key: "key".to_owned(),
            paired_ms: 1,
            last_seen_ms: None,
        })
    }

    fn address(last: u8) -> IpAddr {
        IpAddr::V4(Ipv4Addr::new(192, 168, 1, last))
    }

    #[test]
    fn asking_again_returns_the_same_request() {
        let requests = PairRequests::new(Duration::from_secs(120));
        let first = requests.open("phone", "Pixel", "android", PHONE).unwrap();
        assert!(first.new);
        assert_eq!(first.request_id.len(), 24);
        let again = requests.open("phone", "Pixel", "android", PHONE).unwrap();
        assert!(!again.new);
        assert_eq!(again.request_id, first.request_id);
        // Another device from the same address waits its turn.
        assert_eq!(
            requests.open("tablet", "Tab", "android", PHONE),
            Err(RequestError::RateLimited)
        );
        // The same device from another address is another request.
        let elsewhere = requests
            .open("phone", "Pixel", "android", address(21))
            .unwrap();
        assert_ne!(elsewhere.request_id, first.request_id);
    }

    #[test]
    fn at_most_five_wait_at_once() {
        let requests = PairRequests::new(Duration::from_secs(120));
        for last in 0..MAX_PENDING as u8 {
            requests
                .open(&format!("phone-{last}"), "P", "ios", address(last))
                .unwrap();
        }
        assert_eq!(
            requests.open("phone-9", "P", "ios", address(99)),
            Err(RequestError::RateLimited)
        );
        let first = requests.open("phone-0", "P", "ios", address(0)).unwrap();
        requests.answer(&first.request_id, false, record).unwrap();
        assert!(requests.open("phone-9", "P", "ios", address(99)).is_ok());
    }

    #[tokio::test]
    async fn waits_for_the_answer() {
        let requests = Arc::new(PairRequests::new(Duration::from_secs(120)));
        let opened = requests.open("phone", "Pixel", "android", PHONE).unwrap();
        assert_eq!(
            requests
                .wait(&opened.request_id, "phone", Duration::from_millis(20))
                .await,
            Ok(Status::Pending)
        );
        assert_eq!(
            requests
                .wait(&opened.request_id, "other", Duration::ZERO)
                .await,
            Err(RequestError::NotFound)
        );
        let waiter = {
            let requests = Arc::clone(&requests);
            let id = opened.request_id.clone();
            tokio::spawn(async move { requests.wait(&id, "phone", Duration::from_secs(5)).await })
        };
        tokio::time::sleep(Duration::from_millis(20)).await;
        let paired = requests.answer(&opened.request_id, true, record).unwrap();
        assert_eq!(paired.unwrap().name, "Pixel");
        assert_eq!(waiter.await.unwrap().unwrap().name(), "approved");
        // Answered once only.
        assert_eq!(
            requests.answer(&opened.request_id, false, record),
            Err(RequestError::NotFound)
        );
    }

    #[tokio::test]
    async fn denies_and_expires() {
        let requests = PairRequests::new(Duration::from_secs(120));
        let denied = requests.open("phone", "Pixel", "android", PHONE).unwrap();
        assert_eq!(requests.answer(&denied.request_id, false, record), Ok(None));
        assert_eq!(
            requests
                .wait(&denied.request_id, "phone", Duration::ZERO)
                .await,
            Ok(Status::Denied)
        );

        let short = PairRequests::new(Duration::from_millis(30));
        let opened = short.open("phone", "Pixel", "android", PHONE).unwrap();
        // The wait ends with the request, before its own timeout.
        assert_eq!(
            short
                .wait(&opened.request_id, "phone", Duration::from_secs(5))
                .await,
            Ok(Status::Expired)
        );
        assert!(short.expire(&opened.request_id));
        assert_eq!(
            short.answer(&opened.request_id, true, record),
            Err(RequestError::NotFound)
        );
        // An expired request frees its address.
        assert!(short.open("tablet", "Tab", "android", PHONE).unwrap().new);
    }

    #[test]
    fn the_expiry_timer_reports_unanswered_requests_only() {
        let requests = PairRequests::new(Duration::from_secs(120));
        let opened = requests.open("phone", "Pixel", "android", PHONE).unwrap();
        assert!(requests.expire(&opened.request_id));
        assert_eq!(
            requests.answer(&opened.request_id, true, record),
            Err(RequestError::NotFound)
        );
        let denied = requests.open("tablet", "Tab", "ios", PHONE).unwrap();
        requests.answer(&denied.request_id, false, record).unwrap();
        assert!(!requests.expire(&denied.request_id));
        requests.clear();
        assert!(!requests.expire(&opened.request_id));
    }

    #[test]
    fn local_addresses() {
        for local in [
            "10.0.0.2",
            "172.16.5.1",
            "192.168.1.20",
            "127.0.0.1",
            "169.254.3.4",
            "::1",
            "fd12:3456::1",
            "fe80::1",
            "::ffff:192.168.1.20",
        ] {
            assert!(is_local_address(local.parse().unwrap()), "{local}");
        }
        for public in ["8.8.8.8", "100.64.0.1", "2001:db8::1", "::ffff:8.8.8.8"] {
            assert!(!is_local_address(public.parse().unwrap()), "{public}");
        }
        assert!(!is_local_address(IpAddr::V6(Ipv6Addr::UNSPECIFIED)));
    }
}
