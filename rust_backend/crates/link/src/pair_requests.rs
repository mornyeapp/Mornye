//! Pairing without a PIN (`POST /mornye/v1/pair/request`, `pair/reveal` and
//! `pair/wait`). A phone asks, and a person allows or denies it on this
//! computer after comparing the [`compare::code`] both screens show. Pinning
//! the certificate alone does not help here: someone in between can ask in
//! the phone's place, and then the two codes differ. On a network the owner
//! trusts the computer allows a new phone at once and nobody compares.

use crate::compare::{self, Block};
use crate::store::{DeviceRecord, now_ms, random_bytes};
use std::collections::{HashMap, VecDeque};
use std::fmt;
use std::net::{IpAddr, Ipv4Addr, Ipv6Addr};
use std::sync::Mutex;
use std::time::Duration;
use tokio::sync::watch;
use tokio::time::Instant;

/// At most this many requests wait for an answer at once.
pub(crate) const MAX_PENDING: usize = 5;
/// An answered or expired request stays this long for the phone's last wait.
const KEEP_ANSWERED: Duration = Duration::from_secs(60);
/// The phone reveals its value within this time.
const REVEAL_TTL: Duration = Duration::from_secs(30);
/// Starts are limited in this time, for each address and in total. Every
/// start draws a new code, so unlimited ones would find two that match.
const START_WINDOW: Duration = Duration::from_secs(10 * 60);
const MAX_STARTS_PER_ADDRESS: usize = 10;
const MAX_STARTS: usize = 20;
/// One address pairs without asking at most once in this time.
const AUTOMATIC_INTERVAL: Duration = Duration::from_secs(60);
/// At most [`AUTOMATIC_MAX`] phones pair without asking in this time.
const AUTOMATIC_WINDOW: Duration = Duration::from_secs(10 * 60);
const AUTOMATIC_MAX: usize = 5;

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
    /// Another device waits from the same address, or too many wait or
    /// started lately (429).
    RateLimited,
    /// The revealed value is not the one the phone committed to, or was
    /// committed to for another certificate (403 `bad_reveal`).
    BadReveal,
    /// No such waiting request for this device (404).
    NotFound,
    /// No random bytes for the id, or the device could not be stored (500).
    Failed(String),
}

/// What `pair/request` answers.
#[derive(Debug, PartialEq, Eq)]
pub(crate) struct Asked {
    pub(crate) request_id: String,
    /// This computer's random value.
    pub(crate) value: Block,
}

/// A phone that revealed what it committed to; only such a one is shown.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) struct Revealed {
    pub(crate) request_id: String,
    pub(crate) device_id: String,
    pub(crate) address: IpAddr,
    /// The six digits the phone shows too.
    pub(crate) code: String,
}

/// A request as `linkPairRequest` reports it to the app.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) struct Opened {
    pub(crate) request_id: String,
    pub(crate) device_id: String,
    pub(crate) name: String,
    pub(crate) platform: String,
    pub(crate) address: IpAddr,
    pub(crate) code: String,
    pub(crate) expires_ms: i64,
    /// The waiting request of the same device and address this one replaces,
    /// since its code is no longer on the phone.
    pub(crate) replaced: Option<String>,
}

/// A phone that committed to its value and did not reveal it yet.
struct Start {
    device_id: String,
    address: IpAddr,
    commitment: Block,
    value: Block,
    expires_at: Instant,
}

#[derive(Default)]
struct Starts {
    open: HashMap<String, Start>,
    /// Every start of the last [`START_WINDOW`], oldest first.
    recent: VecDeque<(IpAddr, Instant)>,
}

struct Request {
    device_id: String,
    name: String,
    platform: String,
    address: IpAddr,
    expires_at: Instant,
    status: watch::Sender<Status>,
}

impl Request {
    fn is_pending(&self) -> bool {
        matches!(*self.status.borrow(), Status::Pending)
    }
}

pub(crate) struct PairRequests {
    starts: Mutex<Starts>,
    requests: Mutex<HashMap<String, Request>>,
    ttl: Duration,
    /// "Trust this network": the subnets a new phone pairs from without
    /// asking. Empty when off.
    trusted: Mutex<Vec<Subnet>>,
    /// Addresses that paired without asking, oldest first.
    automatic: Mutex<VecDeque<(IpAddr, Instant)>>,
}

impl PairRequests {
    pub(crate) fn new(ttl: Duration) -> Self {
        Self {
            starts: Mutex::default(),
            requests: Mutex::default(),
            ttl,
            trusted: Mutex::default(),
            automatic: Mutex::default(),
        }
    }

    pub(crate) fn ttl(&self) -> Duration {
        self.ttl
    }

    pub(crate) fn set_trusted(&self, subnets: Vec<Subnet>) {
        *self.trusted.lock().expect("link trusted networks") = subnets;
    }

    /// Whether `address` is on a trusted network: a private, unique local or
    /// link-local address inside one of the trusted subnets. Never loopback.
    pub(crate) fn trusts(&self, address: IpAddr) -> bool {
        let address = address.to_canonical();
        is_local_address(address)
            && self
                .trusted
                .lock()
                .expect("link trusted networks")
                .iter()
                .any(|subnet| subnet.contains(address))
    }

    /// Whether a new phone at `address` may pair without asking now, and if
    /// so counts it. False off a trusted network, while `address` has a
    /// request waiting, or past the limits; the phone is then asked about.
    pub(crate) fn take_automatic(&self, address: IpAddr) -> bool {
        if !self.trusts(address) {
            return false;
        }
        {
            let mut requests = self.requests.lock().expect("link pair requests");
            expire(&mut requests);
            if requests
                .values()
                .any(|request| request.is_pending() && request.address == address)
            {
                return false;
            }
        }
        let now = Instant::now();
        let mut automatic = self.automatic.lock().expect("link automatic pairs");
        while automatic
            .front()
            .is_some_and(|(_, at)| now.duration_since(*at) >= AUTOMATIC_WINDOW)
        {
            automatic.pop_front();
        }
        let recent = automatic
            .iter()
            .any(|(from, at)| *from == address && now.duration_since(*at) < AUTOMATIC_INTERVAL);
        if recent || automatic.len() >= AUTOMATIC_MAX {
            return false;
        }
        automatic.push_back((address, now));
        true
    }

    /// Takes a phone's `commitment` and answers this computer's own value.
    /// Nobody is asked before the phone reveals its value. An address has
    /// one start open: a new one replaces it.
    pub(crate) fn start(
        &self,
        device_id: &str,
        commitment: Block,
        address: IpAddr,
    ) -> Result<Asked, RequestError> {
        let now = Instant::now();
        let mut starts = self.starts.lock().expect("link pair starts");
        while starts
            .recent
            .front()
            .is_some_and(|(_, at)| now.duration_since(*at) >= START_WINDOW)
        {
            starts.recent.pop_front();
        }
        let own = starts
            .recent
            .iter()
            .filter(|(from, _)| *from == address)
            .count();
        if own >= MAX_STARTS_PER_ADDRESS || starts.recent.len() >= MAX_STARTS {
            return Err(RequestError::RateLimited);
        }
        let request_id = crate::auth::hex(&random_bytes::<12>().map_err(RequestError::Failed)?);
        let value = random_bytes().map_err(RequestError::Failed)?;
        starts.recent.push_back((address, now));
        starts
            .open
            .retain(|_, start| now < start.expires_at && start.address != address);
        starts.open.insert(
            request_id.clone(),
            Start {
                device_id: device_id.to_owned(),
                address,
                commitment,
                value,
                expires_at: now + REVEAL_TTL,
            },
        );
        Ok(Asked { request_id, value })
    }

    /// Checks the `value` a phone reveals against its commitment, which works
    /// once. `fingerprint` is this computer's own certificate, so a
    /// commitment made for another one fails.
    pub(crate) fn reveal(
        &self,
        request_id: &str,
        device_id: &str,
        address: IpAddr,
        fingerprint: &str,
        value: &str,
    ) -> Result<Revealed, RequestError> {
        let start = self
            .starts
            .lock()
            .expect("link pair starts")
            .open
            .remove(request_id)
            .filter(|start| {
                start.device_id == device_id
                    && start.address == address
                    && Instant::now() < start.expires_at
            })
            .ok_or(RequestError::NotFound)?;
        let value = compare::decode(value)
            .filter(|value| compare::commitment(device_id, fingerprint, value) == start.commitment)
            .ok_or(RequestError::BadReveal)?;
        Ok(Revealed {
            request_id: request_id.to_owned(),
            device_id: start.device_id,
            address,
            code: compare::code(device_id, fingerprint, &value, &start.value),
        })
    }

    /// Opens the request of a phone that revealed its value, for a person to
    /// answer. It replaces the one the same device has from that address.
    pub(crate) fn open(
        &self,
        revealed: Revealed,
        name: &str,
        platform: &str,
    ) -> Result<Opened, RequestError> {
        let Revealed {
            request_id,
            device_id,
            address,
            code,
        } = revealed;
        let mut requests = self.requests.lock().expect("link pair requests");
        expire(&mut requests);
        let replaced = requests
            .iter()
            .find(|(_, request)| {
                request.is_pending() && request.device_id == device_id && request.address == address
            })
            .map(|(id, _)| id.clone());
        if let Some(request) = replaced.as_ref().and_then(|id| requests.remove(id)) {
            request.status.send_replace(Status::Expired);
        }
        let mut pending = requests.values().filter(|request| request.is_pending());
        if pending.clone().count() >= MAX_PENDING
            || pending.any(|request| request.address == address)
        {
            return Err(RequestError::RateLimited);
        }
        requests.insert(
            request_id.clone(),
            Request {
                device_id: device_id.clone(),
                name: name.to_owned(),
                platform: platform.to_owned(),
                address,
                expires_at: Instant::now() + self.ttl,
                status: watch::Sender::new(Status::Pending),
            },
        );
        Ok(Opened {
            request_id,
            device_id,
            name: name.to_owned(),
            platform: platform.to_owned(),
            address,
            code,
            expires_ms: now_ms() + self.ttl.as_millis() as i64,
            replaced,
        })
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
        self.starts.lock().expect("link pair starts").open.clear();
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

/// A private or link-local IPv4 address, or a unique local or link-local
/// IPv6 one. Loopback is not: a local proxy or tunnel makes outside
/// requests arrive from it.
pub(crate) fn is_local_address(address: IpAddr) -> bool {
    match address.to_canonical() {
        IpAddr::V4(ip) => ip.is_private() || ip.is_link_local(),
        IpAddr::V6(ip) => ip.is_unique_local() || ip.is_unicast_link_local(),
    }
}

/// An address range such as `192.168.1.0/24`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) struct Subnet {
    network: IpAddr,
    prefix: u8,
}

impl Subnet {
    /// The subnet of `address` with `prefix` bits, or `None` for a prefix
    /// out of range.
    pub(crate) fn new(address: IpAddr, prefix: u8) -> Option<Self> {
        let network = match address.to_canonical() {
            IpAddr::V4(ip) if prefix <= 32 => {
                let mask = u32::MAX.checked_shl(32 - u32::from(prefix)).unwrap_or(0);
                IpAddr::V4(Ipv4Addr::from(u32::from(ip) & mask))
            }
            IpAddr::V6(ip) if prefix <= 128 => {
                let mask = u128::MAX.checked_shl(128 - u32::from(prefix)).unwrap_or(0);
                IpAddr::V6(Ipv6Addr::from(u128::from(ip) & mask))
            }
            _ => return None,
        };
        Some(Self { network, prefix })
    }

    /// Parses `address/prefix`.
    pub(crate) fn parse(text: &str) -> Option<Self> {
        let (address, prefix) = text.trim().split_once('/')?;
        Self::new(address.parse().ok()?, prefix.parse().ok()?)
    }

    pub(crate) fn contains(&self, address: IpAddr) -> bool {
        Self::new(address, self.prefix).is_some_and(|other| other.network == self.network)
    }

    /// Whether this subnet can be trusted: a private IPv4 range of /8 or
    /// narrower, or a unique local IPv6 range of /48 or narrower. Link-local
    /// ranges are the same on every network, so they are not.
    pub(crate) fn is_trustable(&self) -> bool {
        match self.network {
            IpAddr::V4(ip) => ip.is_private() && self.prefix >= 8,
            IpAddr::V6(ip) => ip.is_unique_local() && self.prefix >= 48,
        }
    }
}

impl fmt::Display for Subnet {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{}/{}", self.network, self.prefix)
    }
}

/// The trustable subnets this computer is on now (its network for "Trust
/// this network").
pub(crate) fn host_subnets() -> Vec<Subnet> {
    let mut subnets: Vec<Subnet> = if_addrs::get_if_addrs()
        .unwrap_or_default()
        .into_iter()
        .filter_map(|interface| match interface.addr {
            if_addrs::IfAddr::V4(addr) => Subnet::new(IpAddr::V4(addr.ip), addr.prefixlen),
            if_addrs::IfAddr::V6(addr) => Subnet::new(IpAddr::V6(addr.ip), addr.prefixlen),
        })
        .filter(Subnet::is_trustable)
        .collect();
    subnets.sort_by_key(|subnet| (subnet.network.is_ipv6(), subnet.network, subnet.prefix));
    subnets.dedup();
    subnets
}

/// The trustable subnets among `texts`, in order, without repeats.
pub(crate) fn parse_subnets<'a>(texts: impl IntoIterator<Item = &'a str>) -> Vec<Subnet> {
    let mut subnets = Vec::new();
    for subnet in texts.into_iter().filter_map(Subnet::parse) {
        if subnet.is_trustable() && !subnets.contains(&subnet) {
            subnets.push(subnet);
        }
    }
    subnets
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
            permissions: None,
        })
    }

    fn address(last: u8) -> IpAddr {
        IpAddr::V4(Ipv4Addr::new(192, 168, 1, last))
    }

    /// The request of a phone at `address` that revealed its value.
    fn open(
        requests: &PairRequests,
        device_id: &str,
        address: IpAddr,
    ) -> Result<Opened, RequestError> {
        let revealed = Revealed {
            request_id: crate::auth::hex(&random_bytes::<12>().unwrap()),
            device_id: device_id.to_owned(),
            address,
            code: "123456".to_owned(),
        };
        requests.open(revealed, "Pixel", "android")
    }

    #[test]
    fn a_reveal_gives_both_sides_the_code() {
        let requests = PairRequests::new(Duration::from_secs(120));
        let value = [7; 32];
        let commitment = compare::commitment("phone", "fp", &value);
        let asked = requests.start("phone", commitment, PHONE).unwrap();
        assert_eq!(asked.request_id.len(), 24);
        let shown = compare::code("phone", "fp", &value, &asked.value);
        let reveal = || {
            requests.reveal(
                &asked.request_id,
                "phone",
                PHONE,
                "fp",
                &compare::encode(&value),
            )
        };
        let revealed = reveal().unwrap();
        assert_eq!(revealed.code, shown);
        // Once only.
        assert_eq!(reveal(), Err(RequestError::NotFound));
        let opened = requests.open(revealed, "Pixel", "android").unwrap();
        assert_eq!(opened.request_id, asked.request_id);
        assert_eq!(opened.code, shown);
        assert_eq!(opened.replaced, None);
        // Every start draws another value.
        let again = requests.start("phone", commitment, PHONE).unwrap();
        assert_ne!(again.value, asked.value);
    }

    #[test]
    fn a_wrong_reveal_ends_the_start() {
        let requests = PairRequests::new(Duration::from_secs(120));
        let value = [7; 32];
        let right = compare::encode(&value);
        let start = |fingerprint: &str| {
            let commitment = compare::commitment("phone", fingerprint, &value);
            let asked = requests.start("phone", commitment, PHONE).unwrap();
            asked.request_id
        };
        let reveal = |id: &str, device_id: &str, address: IpAddr, value: &str| {
            requests.reveal(id, device_id, address, "fp", value)
        };

        let id = start("fp");
        let other = compare::encode(&[8; 32]);
        assert_eq!(
            reveal(&id, "phone", PHONE, &other),
            Err(RequestError::BadReveal)
        );
        assert_eq!(
            reveal(&id, "phone", PHONE, &right),
            Err(RequestError::NotFound)
        );
        // Committed to for the certificate of someone in between.
        let id = start("relay");
        assert_eq!(
            reveal(&id, "phone", PHONE, &right),
            Err(RequestError::BadReveal)
        );
        let id = start("fp");
        assert_eq!(
            reveal(&id, "phone", PHONE, ""),
            Err(RequestError::BadReveal)
        );
        let id = start("fp");
        assert_eq!(
            reveal(&id, "tablet", PHONE, &right),
            Err(RequestError::NotFound)
        );
        let id = start("fp");
        assert_eq!(
            reveal(&id, "phone", address(21), &right),
            Err(RequestError::NotFound)
        );
        // Replaced by the address's next start.
        let id = start("fp");
        start("fp");
        assert_eq!(
            reveal(&id, "phone", PHONE, &right),
            Err(RequestError::NotFound)
        );
    }

    #[tokio::test(start_paused = true)]
    async fn starts_are_limited_and_expire() {
        let requests = PairRequests::new(Duration::from_secs(120));
        let value = [7; 32];
        let commitment = compare::commitment("phone", "fp", &value);
        let asked = requests.start("phone", commitment, PHONE).unwrap();
        tokio::time::advance(REVEAL_TTL).await;
        assert_eq!(
            requests.reveal(
                &asked.request_id,
                "phone",
                PHONE,
                "fp",
                &compare::encode(&value)
            ),
            Err(RequestError::NotFound)
        );

        for _ in 1..MAX_STARTS_PER_ADDRESS {
            requests.start("phone", commitment, PHONE).unwrap();
        }
        assert_eq!(
            requests.start("phone", commitment, PHONE),
            Err(RequestError::RateLimited)
        );
        for last in 0..(MAX_STARTS - MAX_STARTS_PER_ADDRESS) as u8 {
            requests
                .start("phone", commitment, address(100 + last))
                .unwrap();
        }
        assert_eq!(
            requests.start("phone", commitment, address(99)),
            Err(RequestError::RateLimited)
        );
        tokio::time::advance(START_WINDOW).await;
        assert!(requests.start("phone", commitment, PHONE).is_ok());
    }

    #[tokio::test]
    async fn asking_again_replaces_the_request() {
        let requests = PairRequests::new(Duration::from_secs(120));
        let first = open(&requests, "phone", PHONE).unwrap();
        let again = open(&requests, "phone", PHONE).unwrap();
        assert_eq!(again.replaced, Some(first.request_id.clone()));
        // An answer to the old code pairs nothing.
        assert_eq!(
            requests.answer(&first.request_id, true, record),
            Err(RequestError::NotFound)
        );
        assert!(!requests.expire(&first.request_id));
        assert_eq!(
            requests
                .wait(&first.request_id, "phone", Duration::ZERO)
                .await,
            Err(RequestError::NotFound)
        );
        // Another device from the same address waits its turn.
        assert_eq!(
            open(&requests, "tablet", PHONE),
            Err(RequestError::RateLimited)
        );
        // The same device from another address is another request.
        let elsewhere = open(&requests, "phone", address(21)).unwrap();
        assert_eq!(elsewhere.replaced, None);
        assert!(
            requests
                .answer(&again.request_id, true, record)
                .unwrap()
                .is_some()
        );
    }

    #[test]
    fn at_most_five_wait_at_once() {
        let requests = PairRequests::new(Duration::from_secs(120));
        let first = open(&requests, "phone-0", address(0)).unwrap();
        for last in 1..MAX_PENDING as u8 {
            open(&requests, &format!("phone-{last}"), address(last)).unwrap();
        }
        assert_eq!(
            open(&requests, "phone-9", address(99)),
            Err(RequestError::RateLimited)
        );
        requests.answer(&first.request_id, false, record).unwrap();
        assert!(open(&requests, "phone-9", address(99)).is_ok());
    }

    #[tokio::test]
    async fn waits_for_the_answer() {
        let requests = Arc::new(PairRequests::new(Duration::from_secs(120)));
        let opened = open(&requests, "phone", PHONE).unwrap();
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
        let denied = open(&requests, "phone", PHONE).unwrap();
        assert_eq!(requests.answer(&denied.request_id, false, record), Ok(None));
        assert_eq!(
            requests
                .wait(&denied.request_id, "phone", Duration::ZERO)
                .await,
            Ok(Status::Denied)
        );

        let short = PairRequests::new(Duration::from_millis(30));
        let opened = open(&short, "phone", PHONE).unwrap();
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
        assert!(open(&short, "tablet", PHONE).is_ok());
    }

    #[test]
    fn the_expiry_timer_reports_unanswered_requests_only() {
        let requests = PairRequests::new(Duration::from_secs(120));
        let opened = open(&requests, "phone", PHONE).unwrap();
        assert!(requests.expire(&opened.request_id));
        assert_eq!(
            requests.answer(&opened.request_id, true, record),
            Err(RequestError::NotFound)
        );
        let denied = open(&requests, "tablet", PHONE).unwrap();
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
            "169.254.3.4",
            "fd12:3456::1",
            "fe80::1",
            "::ffff:192.168.1.20",
        ] {
            assert!(is_local_address(local.parse().unwrap()), "{local}");
        }
        for other in [
            "8.8.8.8",
            "100.64.0.1",
            "2001:db8::1",
            "::ffff:8.8.8.8",
            "127.0.0.1",
            "::1",
            "::ffff:127.0.0.1",
        ] {
            assert!(!is_local_address(other.parse().unwrap()), "{other}");
        }
        assert!(!is_local_address(IpAddr::V6(Ipv6Addr::UNSPECIFIED)));
    }

    #[test]
    fn subnets() {
        let home = Subnet::parse("192.168.1.77/24").unwrap();
        assert_eq!(home.to_string(), "192.168.1.0/24");
        assert!(home.contains(PHONE));
        assert!(home.contains("::ffff:192.168.1.5".parse().unwrap()));
        assert!(!home.contains("192.168.2.20".parse().unwrap()));
        let ula = Subnet::parse("fd12:3456:789a:1::9/64").unwrap();
        assert_eq!(ula.to_string(), "fd12:3456:789a:1::/64");
        assert!(ula.contains("fd12:3456:789a:1::42".parse().unwrap()));
        assert!(!ula.contains("fd12:3456:789a:2::42".parse().unwrap()));
        assert!(!ula.contains(PHONE));
        for bad in ["192.168.1.0", "192.168.1.0/33", "x/24", "fd00::/129"] {
            assert_eq!(Subnet::parse(bad), None, "{bad}");
        }
        assert_eq!(
            parse_subnets([
                "192.168.1.9/24",
                "192.168.1.0/24",
                "127.0.0.0/8",
                "169.254.0.0/16",
                "fe80::/64",
                "8.8.8.0/24",
                "10.0.0.0/7",
                "fd00::/8",
                "10.1.0.0/16",
            ]),
            vec![home, Subnet::parse("10.1.0.0/16").unwrap()]
        );
        assert!(host_subnets().iter().all(Subnet::is_trustable));
    }

    #[test]
    fn trusts_only_its_networks() {
        let requests = PairRequests::new(Duration::from_secs(120));
        assert!(!requests.trusts(PHONE));
        requests.set_trusted(parse_subnets(["192.168.1.0/24", "127.0.0.0/8"]));
        assert!(requests.trusts(PHONE));
        assert!(requests.trusts("::ffff:192.168.1.20".parse().unwrap()));
        // Another network, and loopback even when listed.
        assert!(!requests.trusts("192.168.0.20".parse().unwrap()));
        assert!(!requests.trusts("127.0.0.1".parse().unwrap()));
        requests.set_trusted(vec![Subnet::parse("127.0.0.0/8").unwrap()]);
        assert!(!requests.trusts("127.0.0.1".parse().unwrap()));
        requests.set_trusted(Vec::new());
        assert!(!requests.trusts(PHONE));
    }

    #[tokio::test(start_paused = true)]
    async fn automatic_pairing_is_limited() {
        let requests = PairRequests::new(Duration::from_secs(120));
        assert!(!requests.take_automatic(PHONE));
        requests.set_trusted(parse_subnets(["192.168.1.0/24"]));
        assert!(requests.take_automatic(PHONE));
        // Once a minute per address.
        assert!(!requests.take_automatic(PHONE));
        tokio::time::advance(AUTOMATIC_INTERVAL).await;
        assert!(requests.take_automatic(PHONE));
        // Five in ten minutes overall.
        for last in 1..AUTOMATIC_MAX as u8 - 1 {
            assert!(requests.take_automatic(address(last)));
        }
        assert!(!requests.take_automatic(address(99)));
        tokio::time::advance(AUTOMATIC_WINDOW).await;
        assert!(requests.take_automatic(address(99)));
        // Not while the address has a request waiting.
        open(&requests, "phone", address(50)).unwrap();
        assert!(!requests.take_automatic(address(50)));
    }
}
