//! The code both screens show when a phone pairs without a PIN (contract
//! section 3). The phone commits to a random value before it sees the
//! computer's, so someone in between cannot pick values until two codes
//! match. Each side uses the certificate it sees itself.

use base64::{Engine, engine::general_purpose::URL_SAFE_NO_PAD};
use sha2::{Digest, Sha256};

const VERSION: &str = "mornye-link-compare-v1";

/// A random value, or a commitment to one.
pub(crate) type Block = [u8; 32];

/// What the phone sends first: binds it to `value`.
pub(crate) fn commitment(device_id: &str, fingerprint: &str, value: &Block) -> Block {
    hash(
        "commitment",
        &[device_id.as_bytes(), fingerprint.as_bytes(), value],
    )
}

/// The six digits a person compares.
pub(crate) fn code(device_id: &str, fingerprint: &str, phone: &Block, computer: &Block) -> String {
    let hash = hash(
        "code",
        &[
            device_id.as_bytes(),
            fingerprint.as_bytes(),
            phone,
            computer,
        ],
    );
    let number = hash[..8]
        .iter()
        .fold(0u64, |number, byte| number << 8 | u64::from(*byte));
    format!("{:06}", number % 1_000_000)
}

fn hash(purpose: &str, fields: &[&[u8]]) -> Block {
    let mut hash = Sha256::new();
    let purpose = format!("{VERSION} {purpose}");
    for field in std::iter::once(&purpose.as_bytes()).chain(fields) {
        hash.update((field.len() as u64).to_be_bytes());
        hash.update(field);
    }
    hash.finalize().into()
}

pub(crate) fn encode(block: &Block) -> String {
    URL_SAFE_NO_PAD.encode(block)
}

pub(crate) fn decode(text: &str) -> Option<Block> {
    URL_SAFE_NO_PAD.decode(text).ok()?.try_into().ok()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn counting(from: u8) -> Block {
        std::array::from_fn(|index| from + index as u8)
    }

    #[test]
    fn known_values() {
        let fingerprint = "ab".repeat(32);
        let commitment = commitment("phone-1", &fingerprint, &counting(0));
        assert_eq!(
            crate::auth::hex(&commitment),
            "6f2d0df701e56ac811e9ac60e4f88eafd0ef94c8332828d5e6eb589339095f93"
        );
        assert_eq!(
            code("phone-1", &fingerprint, &counting(0), &counting(32)),
            "189987"
        );
    }

    #[test]
    fn everything_changes_the_code() {
        let (phone, computer) = (counting(0), counting(32));
        let shown = code("phone", "fp", &phone, &computer);
        assert_eq!(shown.len(), 6);
        assert!(shown.bytes().all(|digit| digit.is_ascii_digit()));
        for other in [
            code("phone2", "fp", &phone, &computer),
            code("phone", "fq", &phone, &computer),
            code("phone", "fp", &counting(1), &computer),
            code("phone", "fp", &phone, &counting(33)),
            code("phone", "fp", &computer, &phone),
            // The same text split elsewhere.
            code("phonef", "p", &phone, &computer),
        ] {
            assert_ne!(shown, other);
        }
    }

    #[test]
    fn everything_changes_the_commitment() {
        let made = commitment("phone", "fp", &counting(0));
        assert_ne!(made, commitment("phone2", "fp", &counting(0)));
        assert_ne!(made, commitment("phone", "fq", &counting(0)));
        assert_ne!(made, commitment("phone", "fp", &counting(1)));
    }

    #[test]
    fn blocks_have_one_length() {
        let block = counting(7);
        assert_eq!(decode(&encode(&block)), Some(block));
        assert_eq!(decode(""), None);
        assert_eq!(decode(&URL_SAFE_NO_PAD.encode([1; 31])), None);
        assert_eq!(decode("not base64!"), None);
    }
}
