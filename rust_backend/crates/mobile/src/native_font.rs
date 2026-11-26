//! Validate imported SFNT font bytes and compute the persistent custom font ID.
use serde_json::{Value, json};
use sha2::{Digest, Sha256};

const MAX_BYTES: usize = 10 * 1024 * 1024;
const HEADER_BYTES: usize = 12;
const TABLE_BYTES: usize = 16;
const HASH_CHUNK_BYTES: usize = 64 * 1024;
const TTF_SIGNATURE: &[u8; 4] = b"\0\x01\0\0";
const OTF_SIGNATURE: &[u8; 4] = b"OTTO";

pub(crate) fn execute(
    bytes: &[u8],
    check: &(dyn Fn() -> Result<(), String> + Sync),
) -> Result<Value, String> {
    check()?;
    if let Err(message) = validate(bytes) {
        return Ok(json!({"invalid": message}));
    }
    let mut hash = Sha256::new();
    for chunk in bytes.chunks(HASH_CHUNK_BYTES) {
        check()?;
        hash.update(chunk);
    }
    check()?;
    Ok(json!({"sha256": mornye_core::lower_hex(&hash.finalize())}))
}

fn validate(bytes: &[u8]) -> Result<(), &'static str> {
    if !(HEADER_BYTES..=MAX_BYTES).contains(&bytes.len()) {
        return Err("Invalid font size");
    }
    if &bytes[..4] != TTF_SIGNATURE && &bytes[..4] != OTF_SIGNATURE {
        return Err("Expected a TTF or OTF font");
    }
    let count = usize::from(u16::from_be_bytes([bytes[4], bytes[5]]));
    let directory_end = HEADER_BYTES + count * TABLE_BYTES;
    if count == 0 || directory_end > bytes.len() {
        return Err("Invalid font table directory");
    }
    for table in bytes[HEADER_BYTES..directory_end]
        .as_chunks::<TABLE_BYTES>()
        .0
    {
        let offset = u32::from_be_bytes([table[8], table[9], table[10], table[11]]) as usize;
        let length = u32::from_be_bytes([table[12], table[13], table[14], table[15]]) as usize;
        if offset > bytes.len() || length > bytes.len() - offset {
            return Err("Truncated font table");
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::atomic::{AtomicUsize, Ordering};

    fn font(signature: &[u8; 4], size: usize) -> Vec<u8> {
        const TABLE_OFFSET: u32 = (HEADER_BYTES + TABLE_BYTES) as u32;
        let mut bytes = vec![0; size];
        bytes[..4].copy_from_slice(signature);
        bytes[5] = 1;
        bytes[20..24].copy_from_slice(&TABLE_OFFSET.to_be_bytes());
        bytes
    }

    #[test]
    fn accepts_ttf_and_otf_with_zero_length_table_at_end_and_stable_hash() {
        for (signature, sha256) in [
            (
                TTF_SIGNATURE,
                "3e9de011f3770a7bda2159f154945293e407c223ca0ed70c04265411266818a3",
            ),
            (
                OTF_SIGNATURE,
                "2ef9a14600868b910ac56e1eec363600e532cd9230a837f1a7ff20066abbfd11",
            ),
        ] {
            let bytes = font(signature, HEADER_BYTES + TABLE_BYTES);
            assert_eq!(
                execute(&bytes, &|| Ok(())).unwrap(),
                json!({"sha256": sha256})
            );
        }
    }

    #[test]
    fn validates_size_signature_directory_and_table_bounds_in_dart_order() {
        let mut bytes = font(TTF_SIGNATURE, HEADER_BYTES + TABLE_BYTES);
        let assert_invalid = |bytes: &[u8], message| {
            assert_eq!(
                execute(bytes, &|| Ok(())).unwrap(),
                json!({"invalid": message})
            );
        };
        assert_invalid(&bytes[..11], "Invalid font size");
        assert_invalid(&vec![0; MAX_BYTES + 1], "Invalid font size");
        assert_invalid(&[0; 12], "Expected a TTF or OTF font");
        assert_invalid(&bytes[..27], "Invalid font table directory");

        bytes[5] = 0;
        assert_invalid(&bytes, "Invalid font table directory");
        bytes[5] = 1;
        bytes[24..28].copy_from_slice(&1u32.to_be_bytes());
        assert_invalid(&bytes, "Truncated font table");
        bytes[20..24].copy_from_slice(&u32::MAX.to_be_bytes());
        bytes[24..28].copy_from_slice(&0u32.to_be_bytes());
        assert_invalid(&bytes, "Truncated font table");
    }

    #[test]
    fn hashes_all_bytes_up_to_the_limit_and_reports_cancellation() {
        let mut bytes = font(TTF_SIGNATURE, MAX_BYTES);
        bytes[MAX_BYTES - 1] = 42;
        assert_eq!(
            execute(&bytes, &|| Ok(())).unwrap(),
            json!({"sha256": mornye_core::lower_hex(&Sha256::digest(&bytes))})
        );
        let total_chunks = bytes.len() / HASH_CHUNK_BYTES;
        for cancel_at in [0, 2, total_chunks + 1] {
            let calls = AtomicUsize::new(0);
            let result = execute(&bytes, &|| {
                if calls.fetch_add(1, Ordering::Relaxed) == cancel_at {
                    Err("cancelled".into())
                } else {
                    Ok(())
                }
            });
            assert_eq!(result.unwrap_err(), "cancelled");
        }
    }
}
