//! The pairing window (contract section 3). The computer shows a 6-digit PIN
//! to type and a code to scan with a longer secret, and the phone runs one
//! [`pake`] exchange with either: `pair/start` swaps the
//! two messages, `pair/finish` the two confirmations. Someone in between
//! shows the phone another certificate, so neither confirmation fits. Only a
//! finished exchange tests a PIN, and five wrong ones end the window.

use crate::auth::hex;
use crate::pake::{self, Confirmations, Context, Method};
use crate::store::{now_ms, random_bytes};
use std::collections::HashMap;
use std::net::IpAddr;
use std::sync::Mutex;
use std::time::{Duration, Instant};

const MAX_ATTEMPTS: u32 = 5;
/// At most this many exchanges are open at once, one for each address.
const MAX_SESSIONS: usize = 8;

/// Why a pairing window ended (`linkPairingEnded.reason`).
pub(crate) const PAIRED: &str = "paired";
pub(crate) const EXPIRED: &str = "expired";
pub(crate) const ATTEMPTS: &str = "attempts";
pub(crate) const CANCELLED: &str = "cancelled";

/// A rejected `pair/start` or `pair/finish`.
#[derive(Debug, PartialEq, Eq)]
pub(crate) enum PairError {
    /// More than one start per interval from the same address, or too many
    /// exchanges are open (429).
    RateLimited,
    /// No open window (403 `pairing_closed`).
    Closed,
    /// The phone's message is not one (400).
    Invalid,
    /// No such exchange: used, expired, from another address or of an
    /// earlier window (403 `session_expired`).
    NoSession,
    /// The confirmation does not match (403 `bad_proof`).
    BadProof,
    /// The device could not be stored (500).
    Failed(String),
}

/// An open window, as `linkBeginPairing` reports it.
pub(crate) struct Opened {
    pub(crate) pin: String,
    /// 128 random bits for the code to scan.
    pub(crate) secret: String,
    pub(crate) expires_ms: i64,
    pub(crate) generation: u64,
}

/// What `pair/start` answers.
#[derive(Debug, PartialEq, Eq)]
pub(crate) struct Started {
    pub(crate) session: String,
    pub(crate) message: String,
}

/// An exchange between its `start` and its `finish`.
struct Session {
    peer: IpAddr,
    device_id: String,
    expires_at: Instant,
    confirmations: Confirmations,
}

struct Window {
    pin: String,
    secret: String,
    expires_at: Instant,
    attempts: u32,
    generation: u64,
    sessions: HashMap<String, Session>,
}

#[derive(Default)]
struct State {
    window: Option<Window>,
    generation: u64,
    /// Last accepted start per address, for the rate limit.
    recent: HashMap<IpAddr, Instant>,
}

impl State {
    /// The window open at `now`. Without one, the reason to report when it
    /// ended only now.
    fn open(&mut self, now: Instant) -> Result<&mut Window, Option<&'static str>> {
        if self
            .window
            .as_ref()
            .is_some_and(|window| now >= window.expires_at)
        {
            self.window = None;
            return Err(Some(EXPIRED));
        }
        self.window.as_mut().ok_or(None)
    }
}

pub(crate) struct Pairing {
    state: Mutex<State>,
    ttl: Duration,
    interval: Duration,
    session_ttl: Duration,
}

impl Pairing {
    pub(crate) fn new(ttl: Duration, interval: Duration, session_ttl: Duration) -> Self {
        Self {
            state: Mutex::default(),
            ttl,
            interval,
            session_ttl,
        }
    }

    /// Opens a new window with a fresh PIN, replacing any open one.
    pub(crate) fn begin(&self) -> Result<Opened, String> {
        let pin = new_pin()?;
        let secret = hex(&random_bytes::<16>()?);
        let mut state = self.state.lock().expect("link pairing");
        state.generation += 1;
        let generation = state.generation;
        state.window = Some(Window {
            pin: pin.clone(),
            secret: secret.clone(),
            expires_at: Instant::now() + self.ttl,
            attempts: 0,
            generation,
            sessions: HashMap::new(),
        });
        Ok(Opened {
            pin,
            secret,
            expires_ms: now_ms() + self.ttl.as_millis() as i64,
            generation,
        })
    }

    pub(crate) fn ttl(&self) -> Duration {
        self.ttl
    }

    /// Closes the window. Returns whether one was open.
    pub(crate) fn end(&self) -> bool {
        self.state
            .lock()
            .expect("link pairing")
            .window
            .take()
            .is_some()
    }

    /// Closes the window opened as `generation` when it is still open (the
    /// expiry timer). Returns whether it was.
    pub(crate) fn expire(&self, generation: u64) -> bool {
        let mut state = self.state.lock().expect("link pairing");
        if state
            .window
            .as_ref()
            .is_some_and(|window| window.generation == generation)
        {
            state.window = None;
            return true;
        }
        false
    }

    pub(crate) fn is_open(&self) -> bool {
        self.state
            .lock()
            .expect("link pairing")
            .window
            .as_ref()
            .is_some_and(|window| Instant::now() < window.expires_at)
    }

    /// Answers the message a phone at `peer` starts an exchange with. It
    /// learns nothing about the PIN from the answer, and starting again
    /// drops the address's earlier exchange. Also returns the reason to
    /// report when this request ended the window.
    pub(crate) fn start(
        &self,
        peer: IpAddr,
        context: &Context,
        message: &str,
    ) -> (Result<Started, PairError>, Option<&'static str>) {
        let now = Instant::now();
        let mut state = self.state.lock().expect("link pairing");
        let interval = self.interval;
        state
            .recent
            .retain(|_, at| now.duration_since(*at) < interval);
        if state.recent.contains_key(&peer) {
            return (Err(PairError::RateLimited), None);
        }
        if !interval.is_zero() {
            state.recent.insert(peer, now);
        }
        let window = match state.open(now) {
            Ok(window) => window,
            Err(ended) => return (Err(PairError::Closed), ended),
        };
        window
            .sessions
            .retain(|_, session| now < session.expires_at && session.peer != peer);
        if window.sessions.len() >= MAX_SESSIONS {
            return (Err(PairError::RateLimited), None);
        }
        let secret = match context.method {
            Method::Pin => &window.pin,
            Method::Qr => &window.secret,
        };
        let Some((message, confirmations)) = pake::answer(context, secret, message) else {
            return (Err(PairError::Invalid), None);
        };
        let session = match random_bytes::<16>() {
            Ok(bytes) => hex(&bytes),
            Err(error) => return (Err(PairError::Failed(error)), None),
        };
        window.sessions.insert(
            session.clone(),
            Session {
                peer,
                device_id: context.device_id.clone(),
                expires_at: now + self.session_ttl,
                confirmations,
            },
        );
        (Ok(Started { session, message }), None)
    }

    /// Checks the phone's confirmation for `session`, which is gone
    /// afterwards. When it is right, `store` gets the device ID while the
    /// window is still held; the window closes only when it succeeds.
    /// Returns what it stored with the computer's own confirmation, and the
    /// reason to report when this request ended the window.
    pub(crate) fn finish<T>(
        &self,
        peer: IpAddr,
        session: &str,
        confirm: &str,
        store: impl FnOnce(&str) -> Result<T, String>,
    ) -> (Result<(T, String), PairError>, Option<&'static str>) {
        let now = Instant::now();
        let mut state = self.state.lock().expect("link pairing");
        let window = match state.open(now) {
            Ok(window) => window,
            Err(ended) => return (Err(PairError::Closed), ended),
        };
        let Some(session) = window
            .sessions
            .remove(session)
            .filter(|session| session.peer == peer && now < session.expires_at)
        else {
            return (Err(PairError::NoSession), None);
        };
        if !session.confirmations.is_phone(confirm) {
            window.attempts += 1;
            if window.attempts >= MAX_ATTEMPTS {
                state.window = None;
                return (Err(PairError::BadProof), Some(ATTEMPTS));
            }
            return (Err(PairError::BadProof), None);
        }
        match store(&session.device_id) {
            Ok(value) => {
                state.window = None;
                (Ok((value, session.confirmations.computer())), Some(PAIRED))
            }
            Err(error) => (Err(PairError::Failed(error)), None),
        }
    }
}

/// Six uniformly random digits.
fn new_pin() -> Result<String, String> {
    // The largest multiple of 1e6 below 2^32, so every PIN is equally likely.
    const LIMIT: u32 = 4_294_000_000;
    loop {
        let value = u32::from_le_bytes(random_bytes::<4>()?);
        if value < LIMIT {
            return Ok(format!("{:06}", value % 1_000_000));
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::pake::Phone;
    use std::net::Ipv4Addr;

    const PEER: IpAddr = IpAddr::V4(Ipv4Addr::LOCALHOST);
    const MINUTE: Duration = Duration::from_secs(60);

    fn context() -> Context {
        Context {
            method: Method::Pin,
            device_id: "phone".to_owned(),
            server_id: "server".to_owned(),
            fingerprint: "fp".to_owned(),
        }
    }

    fn address(last: u8) -> IpAddr {
        IpAddr::V4(Ipv4Addr::new(192, 168, 1, last))
    }

    /// Starts an exchange from `peer` as a phone that typed `pin`: the
    /// session and what the phone derived.
    fn start(
        pairing: &Pairing,
        peer: IpAddr,
        phone: Context,
        pin: &str,
    ) -> Result<(String, Confirmations), PairError> {
        let (phone, message) = Phone::start(phone, pin);
        let started = pairing.start(peer, &context(), &message).0?;
        let confirmations = phone.finish(&started.message).unwrap();
        Ok((started.session, confirmations))
    }

    /// Finishes as the phone, which checks the computer's confirmation.
    fn finish(
        pairing: &Pairing,
        peer: IpAddr,
        session: &str,
        phone: &Confirmations,
    ) -> (Result<(), PairError>, Option<&'static str>) {
        let (result, ended) = pairing.finish(peer, session, &phone.phone(), |device_id| {
            assert_eq!(device_id, "phone");
            Ok(())
        });
        let result = result.map(|((), confirm)| assert!(phone.is_computer(&confirm)));
        (result, ended)
    }

    fn pair(pairing: &Pairing, pin: &str) -> (Result<(), PairError>, Option<&'static str>) {
        match start(pairing, PEER, context(), pin) {
            Ok((session, phone)) => finish(pairing, PEER, &session, &phone),
            Err(error) => (Err(error), None),
        }
    }

    fn wrong(pin: &str) -> &'static str {
        if pin == "000000" { "111111" } else { "000000" }
    }

    #[test]
    fn pins_have_six_digits() {
        let pin = new_pin().unwrap();
        assert_eq!(pin.len(), 6);
        assert!(pin.chars().all(|c| c.is_ascii_digit()));
    }

    #[test]
    fn pairs_once_with_the_shown_pin() {
        let pairing = Pairing::new(MINUTE, Duration::ZERO, MINUTE);
        assert_eq!(pair(&pairing, "123456").0, Err(PairError::Closed));
        let opened = pairing.begin().unwrap();
        assert!(pairing.is_open());
        assert_eq!(pair(&pairing, &opened.pin), (Ok(()), Some(PAIRED)));
        assert!(!pairing.is_open());
        assert_eq!(pair(&pairing, &opened.pin).0, Err(PairError::Closed));
    }

    #[test]
    fn a_scanned_secret_pairs_like_the_pin() {
        let scanned = || Context {
            method: Method::Qr,
            ..context()
        };
        let pairing = Pairing::new(MINUTE, Duration::ZERO, MINUTE);
        let opened = pairing.begin().unwrap();
        assert_eq!(opened.secret.len(), 32);
        let run = |secret: &str| {
            let (phone, message) = Phone::start(scanned(), secret);
            let started = pairing.start(PEER, &scanned(), &message).0.unwrap();
            let phone = phone.finish(&started.message).unwrap();
            finish(&pairing, PEER, &started.session, &phone)
        };
        // The PIN does not stand for the secret, nor an earlier window's.
        assert_eq!(run(&opened.pin), (Err(PairError::BadProof), None));
        let next = pairing.begin().unwrap();
        assert_ne!(next.secret, opened.secret);
        assert_eq!(run(&opened.secret), (Err(PairError::BadProof), None));
        assert_eq!(run(&next.secret), (Ok(()), Some(PAIRED)));
    }

    #[test]
    fn keeps_the_window_when_storing_fails() {
        let pairing = Pairing::new(MINUTE, Duration::ZERO, MINUTE);
        let opened = pairing.begin().unwrap();
        let (session, phone) = start(&pairing, PEER, context(), &opened.pin).unwrap();
        let (result, ended) = pairing.finish(PEER, &session, &phone.phone(), |_| {
            Err::<(), _>("disk full".to_owned())
        });
        assert_eq!(result, Err(PairError::Failed("disk full".to_owned())));
        assert_eq!(ended, None);
        assert!(pairing.is_open());
        assert_eq!(pair(&pairing, &opened.pin).0, Ok(()));
    }

    #[test]
    fn ends_after_five_wrong_pins() {
        let pairing = Pairing::new(MINUTE, Duration::ZERO, MINUTE);
        let opened = pairing.begin().unwrap();
        for _ in 0..4 {
            assert_eq!(
                pair(&pairing, wrong(&opened.pin)),
                (Err(PairError::BadProof), None)
            );
        }
        assert_eq!(
            pair(&pairing, wrong(&opened.pin)),
            (Err(PairError::BadProof), Some(ATTEMPTS))
        );
        // The sixth try is refused, also with the right PIN.
        assert_eq!(pair(&pairing, &opened.pin).0, Err(PairError::Closed));
    }

    #[test]
    fn another_certificate_fails_with_the_right_pin() {
        let pairing = Pairing::new(MINUTE, Duration::ZERO, MINUTE);
        let opened = pairing.begin().unwrap();
        let relayed = Context {
            fingerprint: "relay".to_owned(),
            ..context()
        };
        let (session, phone) = start(&pairing, PEER, relayed, &opened.pin).unwrap();
        assert_eq!(
            finish(&pairing, PEER, &session, &phone).0,
            Err(PairError::BadProof)
        );
    }

    #[test]
    fn an_exchange_works_once_for_its_address_and_window() {
        let pairing = Pairing::new(MINUTE, Duration::ZERO, MINUTE);
        let opened = pairing.begin().unwrap();
        let store_nothing = |_: &str| -> Result<(), String> { panic!("stored a device") };

        // A wrong confirmation uses it up: the right one comes too late.
        let (session, phone) = start(&pairing, PEER, context(), &opened.pin).unwrap();
        assert_eq!(
            pairing.finish(PEER, &session, "wrong", store_nothing).0,
            Err(PairError::BadProof)
        );
        assert_eq!(
            pairing
                .finish(PEER, &session, &phone.phone(), store_nothing)
                .0,
            Err(PairError::NoSession)
        );

        // From another address.
        let (session, phone) = start(&pairing, PEER, context(), &opened.pin).unwrap();
        assert_eq!(
            finish(&pairing, address(9), &session, &phone).0,
            Err(PairError::NoSession)
        );

        // Replaced by the address's next start.
        let (first, phone) = start(&pairing, PEER, context(), &opened.pin).unwrap();
        start(&pairing, PEER, context(), &opened.pin).unwrap();
        assert_eq!(
            finish(&pairing, PEER, &first, &phone).0,
            Err(PairError::NoSession)
        );

        // Of an earlier window.
        let (session, phone) = start(&pairing, PEER, context(), &opened.pin).unwrap();
        pairing.begin().unwrap();
        assert_eq!(
            finish(&pairing, PEER, &session, &phone).0,
            Err(PairError::NoSession)
        );
    }

    #[test]
    fn exchanges_expire_and_are_capped() {
        let expired = Pairing::new(MINUTE, Duration::ZERO, Duration::ZERO);
        let opened = expired.begin().unwrap();
        assert_eq!(pair(&expired, &opened.pin).0, Err(PairError::NoSession));

        let pairing = Pairing::new(MINUTE, Duration::ZERO, MINUTE);
        let opened = pairing.begin().unwrap();
        for last in 0..MAX_SESSIONS as u8 {
            start(&pairing, address(last), context(), "000000").unwrap();
        }
        assert_eq!(pair(&pairing, &opened.pin).0, Err(PairError::RateLimited));
        // Abandoned ones cost no attempt, and an address keeps its place.
        let (session, phone) = start(&pairing, address(0), context(), &opened.pin).unwrap();
        assert_eq!(
            finish(&pairing, address(0), &session, &phone),
            (Ok(()), Some(PAIRED))
        );
    }

    #[test]
    fn a_broken_message_is_no_attempt() {
        let pairing = Pairing::new(MINUTE, Duration::ZERO, MINUTE);
        let opened = pairing.begin().unwrap();
        for _ in 0..2 * MAX_ATTEMPTS {
            assert_eq!(
                pairing.start(PEER, &context(), "AAAA").0,
                Err(PairError::Invalid)
            );
        }
        assert_eq!(pair(&pairing, &opened.pin).0, Ok(()));
    }

    #[test]
    fn expires_and_rate_limits() {
        let pairing = Pairing::new(Duration::ZERO, MINUTE, MINUTE);
        let opened = pairing.begin().unwrap();
        assert!(!pairing.is_open());
        assert_eq!(
            pairing.start(PEER, &context(), "AAAA"),
            (Err(PairError::Closed), Some(EXPIRED))
        );
        assert_eq!(
            pairing.start(PEER, &context(), "AAAA").0,
            Err(PairError::RateLimited)
        );
        assert!(!pairing.expire(opened.generation));
        let next = pairing.begin().unwrap();
        assert!(pairing.expire(next.generation));
        assert!(!pairing.end());
    }
}
