//! The key exchange behind a pairing PIN (contract section 3): SPAKE2 over
//! Ed25519 from the `spake2` crate, then one confirmation per direction.
//! Each side puts the certificate it sees itself into the exchange, so with
//! someone in between the two keys differ even when the PIN is right, and
//! what was sent gives nothing to try PINs against.

use base64::{Engine, engine::general_purpose::URL_SAFE_NO_PAD};
use hkdf::Hkdf;
use hmac::{Hmac, KeyInit, Mac};
use sha2::{Digest, Sha256};
use spake2::{Ed25519Group, Identity, Password, Spake2};

const VERSION: &str = "mornye-link-pair-v2";

/// Where the shared secret comes from.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum Method {
    /// The six digits a person types.
    Pin,
    /// The random secret inside a code the phone scanned.
    Qr,
}

impl Method {
    pub(crate) fn from_name(name: &str) -> Option<Self> {
        match name {
            "pin" => Some(Self::Pin),
            "qr" => Some(Self::Qr),
            _ => None,
        }
    }

    fn name(self) -> &'static str {
        match self {
            Self::Pin => "pin",
            Self::Qr => "qr",
        }
    }
}

/// Who pairs with whom, as one side sees it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) struct Context {
    pub(crate) method: Method,
    pub(crate) device_id: String,
    pub(crate) server_id: String,
    /// The certificate this side sees: the phone's from its own handshake,
    /// the computer's own.
    pub(crate) fingerprint: String,
}

impl Context {
    fn phone(&self) -> Identity {
        Identity::new(format!("{VERSION}:phone:{}", self.device_id).as_bytes())
    }

    fn computer(&self) -> Identity {
        let (server_id, fingerprint) = (&self.server_id, &self.fingerprint);
        Identity::new(format!("{VERSION}:computer:{server_id}:{fingerprint}").as_bytes())
    }

    fn password(&self, secret: &str) -> Password {
        Password::new(format!("{}:{secret}", self.method.name()))
    }

    /// The hash of everything both sides said and assumed.
    fn transcript(&self, phone_message: &[u8], computer_message: &[u8]) -> [u8; 32] {
        let mut hash = Sha256::new();
        for field in [
            VERSION.as_bytes(),
            self.method.name().as_bytes(),
            self.device_id.as_bytes(),
            self.server_id.as_bytes(),
            self.fingerprint.as_bytes(),
            phone_message,
            computer_message,
        ] {
            hash.update((field.len() as u64).to_be_bytes());
            hash.update(field);
        }
        hash.finalize().into()
    }
}

/// What each side sends to prove it derived the same key. Neither reveals
/// the key or the PIN.
#[derive(Clone)]
pub(crate) struct Confirmations {
    phone: Hmac<Sha256>,
    computer: Hmac<Sha256>,
}

impl Confirmations {
    fn new(key: &[u8], transcript: &[u8; 32]) -> Self {
        let keys = Hkdf::<Sha256>::new(Some(transcript), key);
        let confirmation = |direction: &str| {
            let mut key = [0u8; 32];
            keys.expand(format!("{VERSION} {direction}").as_bytes(), &mut key)
                .expect("32 bytes are a valid HKDF length");
            let mut mac =
                <Hmac<Sha256> as KeyInit>::new_from_slice(&key).expect("HMAC takes any key");
            mac.update(transcript);
            mac
        };
        Self {
            phone: confirmation("phone confirms"),
            computer: confirmation("computer confirms"),
        }
    }

    /// The phone's confirmation, which it sends first.
    pub(crate) fn phone(&self) -> String {
        encode(&self.phone.clone().finalize().into_bytes())
    }

    /// The computer's confirmation, sent only after the phone's was right.
    pub(crate) fn computer(&self) -> String {
        encode(&self.computer.clone().finalize().into_bytes())
    }

    pub(crate) fn is_phone(&self, confirm: &str) -> bool {
        matches(&self.phone, confirm)
    }

    pub(crate) fn is_computer(&self, confirm: &str) -> bool {
        matches(&self.computer, confirm)
    }
}

/// Compares in constant time.
fn matches(mac: &Hmac<Sha256>, confirm: &str) -> bool {
    decode(confirm).is_some_and(|tag| mac.clone().verify_slice(&tag).is_ok())
}

/// The phone's half between its message and the computer's.
pub(crate) struct Phone {
    context: Context,
    exchange: Spake2<Ed25519Group>,
    message: Vec<u8>,
}

impl Phone {
    /// Starts an exchange: the phone's half and the message for the computer.
    pub(crate) fn start(context: Context, secret: &str) -> (Self, String) {
        let (exchange, message) = Spake2::<Ed25519Group>::start_a(
            &context.password(secret),
            &context.phone(),
            &context.computer(),
        );
        let text = encode(&message);
        let phone = Self {
            context,
            exchange,
            message,
        };
        (phone, text)
    }

    /// Takes the computer's message; `None` when it is not one.
    pub(crate) fn finish(self, message: &str) -> Option<Confirmations> {
        let message = decode(message)?;
        let key = self.exchange.finish(&message).ok()?;
        let transcript = self.context.transcript(&self.message, &message);
        Some(Confirmations::new(&key, &transcript))
    }
}

/// The computer's half: its message for the phone and the confirmations to
/// expect and to send. `None` when `message` is not a phone's.
pub(crate) fn answer(
    context: &Context,
    secret: &str,
    message: &str,
) -> Option<(String, Confirmations)> {
    let phone_message = decode(message)?;
    let (exchange, computer_message) = Spake2::<Ed25519Group>::start_b(
        &context.password(secret),
        &context.phone(),
        &context.computer(),
    );
    let key = exchange.finish(&phone_message).ok()?;
    let transcript = context.transcript(&phone_message, &computer_message);
    Some((
        encode(&computer_message),
        Confirmations::new(&key, &transcript),
    ))
}

fn encode(bytes: &[u8]) -> String {
    URL_SAFE_NO_PAD.encode(bytes)
}

fn decode(text: &str) -> Option<Vec<u8>> {
    URL_SAFE_NO_PAD.decode(text).ok()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn context() -> Context {
        Context {
            method: Method::Pin,
            device_id: "phone-1".to_owned(),
            server_id: "server-1".to_owned(),
            fingerprint: "ab".repeat(32),
        }
    }

    /// Runs one exchange: what the phone and the computer derived.
    fn run(
        phone: Context,
        pin: &str,
        computer: &Context,
        shown: &str,
    ) -> (Confirmations, Confirmations) {
        let (phone, message) = Phone::start(phone, pin);
        let (answer, computer) = answer(computer, shown, &message).unwrap();
        (phone.finish(&answer).unwrap(), computer)
    }

    #[test]
    fn the_same_pin_and_certificate_agree() {
        let (phone, computer) = run(context(), "123456", &context(), "123456");
        assert!(computer.is_phone(&phone.phone()));
        assert!(phone.is_computer(&computer.computer()));
        // One confirmation does not stand for the other direction.
        assert_ne!(phone.phone(), computer.computer());
        assert!(!computer.is_phone(&computer.computer()));
        assert!(!phone.is_computer(&phone.phone()));
        assert!(!computer.is_phone(""));
        assert!(!computer.is_phone("not base64!"));
    }

    #[test]
    fn anything_that_differs_fails_on_both_sides() {
        let fails = |phone: Context, pin: &str| {
            let (phone, computer) = run(phone, pin, &context(), "123456");
            assert!(!computer.is_phone(&phone.phone()));
            assert!(!phone.is_computer(&computer.computer()));
        };
        fails(context(), "123457");
        fails(
            Context {
                fingerprint: "cd".repeat(32),
                ..context()
            },
            "123456",
        );
        fails(
            Context {
                device_id: "phone-2".to_owned(),
                ..context()
            },
            "123456",
        );
        fails(
            Context {
                server_id: "server-2".to_owned(),
                ..context()
            },
            "123456",
        );
        fails(
            Context {
                method: Method::Qr,
                ..context()
            },
            "123456",
        );
    }

    #[test]
    fn every_exchange_is_fresh() {
        let (first, _) = run(context(), "123456", &context(), "123456");
        let (_, second) = run(context(), "123456", &context(), "123456");
        assert!(!second.is_phone(&first.phone()));
    }

    #[test]
    fn refuses_what_is_no_message() {
        let (phone, message) = Phone::start(context(), "123456");
        // A phone's own message sent back is not a computer's.
        assert!(phone.finish(&message).is_none());
        for bad in ["", "AAAA", "not base64!", &encode(&[0x41; 34])] {
            assert!(answer(&context(), "123456", bad).is_none(), "{bad}");
        }
        assert_eq!(Method::from_name("proof"), None);
    }
}
