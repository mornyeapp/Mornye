//! Host-owned proof for new and linked installations. The gateway decides whether
//! a receipt still authorizes a fresh provider session.

use super::catalog::{Catalog, Scope};
use super::coordinator::{Check, Flight};
use super::protocol;
use crate::auth::{AuthRegistry, PendingAuthRequest};
use crate::storage::{StorageMasterKey, atomic_write, decrypt, encrypt};
use base64::{Engine, engine::general_purpose::URL_SAFE_NO_PAD};
use ring::signature::{Ed25519KeyPair, KeyPair};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::collections::BTreeMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};
use zeroize::{Zeroize, Zeroizing};

const SCHEME: &str = "MORNYE-V2-DEVICE-V1";

#[derive(Default, Serialize, Deserialize)]
struct Saved {
    receipt: String,
    owner: String,
    state: String,
}

impl Drop for Saved {
    fn drop(&mut self) {
        self.receipt.zeroize();
        self.state.zeroize();
    }
}

pub(super) struct Device {
    pub catalog: Catalog,
    signing: Ed25519KeyPair,
    key: Zeroizing<[u8; 32]>,
    path: PathBuf,
    pub install_id: String,
    saved: Mutex<Saved>,
    flight: Mutex<Option<Arc<Flight>>>,
    pub(super) pow_worker: Mutex<Option<std::thread::JoinHandle<()>>>,
    pub(super) pow_queue: Mutex<super::pow::Queue>,
}

pub(super) struct Permit<'a>(&'a Device);

impl Drop for Permit<'_> {
    fn drop(&mut self) {
        if let Some(flight) = self.0.flight.lock().expect("device flight").take() {
            flight.finish(Ok(()));
        }
    }
}

impl Device {
    pub fn open(
        root: &Path,
        master: &StorageMasterKey,
        scope: Scope,
    ) -> Result<Option<Arc<Self>>, String> {
        let mut marker = root.join(".v2-device-install");
        if !marker
            .try_exists()
            .map_err(|_| "device verification storage unavailable")?
        {
            marker = root.join(".v2-device-upgrade");
        }
        let anchor = root.join(".v2-device.enc");
        let scope_key = scope.key();
        let path = root.join(format!(".v2-device-{scope_key}.enc"));
        let error = "device verification storage unavailable";
        match marker.symlink_metadata() {
            Ok(metadata) if metadata.is_file() && metadata.len() == 0 => {}
            Err(e)
                if e.kind() == std::io::ErrorKind::NotFound
                    && !anchor.try_exists().map_err(|_| error)?
                    && !path.try_exists().map_err(|_| error)? =>
            {
                return Ok(None);
            }
            _ => return Err(error.into()),
        }
        if root
            .join(".master_key_unsecured")
            .try_exists()
            .map_err(|_| error)?
        {
            return Err(error.into());
        }
        // Keep a single encrypted keyring check, never a global receipt.
        // Do not rebind earlier experimental credentials to an arbitrary gateway.
        let guard = master.derive("host", "v2-gateway-anchor");
        const FORMAT: &[u8] = b"gateway-scopes-v1";
        match anchor.symlink_metadata() {
            Ok(meta) if meta.is_file() && meta.len() <= 4096 => {
                let raw = fs::read(&anchor).map_err(|_| error)?;
                if decrypt(&raw, &guard).map_err(|_| error)?.as_slice() != FORMAT {
                    return Err(error.into());
                }
            }
            Err(e)
                if e.kind() == std::io::ErrorKind::NotFound
                    && !path.try_exists().map_err(|_| error)? =>
            {
                let sealed = encrypt(FORMAT, &guard).map_err(|_| error)?;
                atomic_write(&anchor, &sealed).map_err(|_| error)?;
            }
            _ => return Err(error.into()),
        }
        let seed = master.derive(&scope_key, "v2-device-signing");
        let signing = Ed25519KeyPair::from_seed_unchecked(seed.as_ref()).map_err(|_| error)?;
        let key = master.derive(&scope_key, "v2-device-receipt");
        let saved = match path.symlink_metadata() {
            Ok(meta) if meta.is_file() && meta.len() <= 4096 => {
                let bytes = fs::read(&path).map_err(|_| error)?;
                let plain = decrypt(&bytes, &key).map_err(|_| error)?;
                serde_json::from_slice(&plain).map_err(|_| error)?
            }
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Saved::default(),
            _ => return Err(error.into()),
        };
        let install_id = format!(
            "device-{}",
            mornye_core::lower_hex(&Sha256::digest(signing.public_key().as_ref()))
        );
        Ok(Some(Arc::new(Self {
            catalog: Catalog::new(scope),
            signing,
            key,
            path,
            install_id,
            saved: Mutex::new(saved),
            flight: Mutex::default(),
            pow_worker: Mutex::default(),
            pow_queue: Mutex::default(),
        })))
    }

    pub fn acquire(&self, check: Check<'_>) -> Result<Permit<'_>, String> {
        loop {
            check()?;
            let mut slot = self.flight.lock().expect("device flight");
            if let Some(active) = slot.clone() {
                drop(slot);
                active.wait(check)?;
            } else {
                *slot = Some(Arc::new(Flight::default()));
                return Ok(Permit(self));
            }
        }
    }

    pub fn pending(&self, auth: &AuthRegistry) -> Option<PendingAuthRequest> {
        let saved = self.saved.lock().expect("device receipt");
        auth.pending(&saved.owner).filter(|pending| {
            pending.state == saved.state
                && (0..180_000_000_000).contains(&(auth.now() - pending.created_at))
        })
    }

    fn save(&self, value: Saved) -> Result<(), String> {
        let bytes = Zeroizing::new(serde_json::to_vec(&value).map_err(|_| "invalid device state")?);
        let encrypted = encrypt(&bytes, &self.key).map_err(|_| "device encryption failed")?;
        atomic_write(&self.path, &encrypted).map_err(|_| "device storage failed")?;
        *self.saved.lock().expect("device receipt") = value;
        Ok(())
    }

    pub fn remember(&self, pending: &PendingAuthRequest) -> Result<(), String> {
        let receipt = self.saved.lock().expect("device receipt").receipt.clone();
        self.save(Saved {
            receipt,
            owner: pending.extension_id.clone(),
            state: pending.state.clone(),
        })
    }

    pub fn complete(&self, receipt: Option<&str>) -> Result<(), String> {
        let old = self.saved.lock().expect("device receipt");
        let receipt = match receipt {
            None => old.receipt.clone(),
            Some(value) if receipt_time(value).is_some() => {
                if receipt_time(value) < receipt_time(&old.receipt) {
                    return Err("stale verification response".into());
                }
                value.to_owned()
            }
            Some(_) => return Err("invalid verification response".into()),
        };
        if old.owner.is_empty() && receipt == old.receipt {
            return Ok(());
        }
        drop(old);
        self.save(Saved {
            receipt,
            owner: String::new(),
            state: String::new(),
        })
    }

    pub(super) fn sign(&self, fields: &[&str]) -> String {
        let message = Zeroizing::new(fields.join("\n"));
        URL_SAFE_NO_PAD.encode(self.signing.sign(message.as_bytes()).as_ref())
    }

    pub(super) fn public_key(&self) -> String {
        URL_SAFE_NO_PAD.encode(self.signing.public_key())
    }

    pub fn bootstrap_headers(
        &self,
        app: &str,
        install_id: &str,
        now: i128,
    ) -> Result<BTreeMap<String, String>, String> {
        let time = (now / 1_000_000).to_string();
        if time.len() != 13 || now <= 0 {
            return Err("CLOCK_SKEW".into());
        }
        let nonce = protocol::random_hex(16)?;
        let state = self.saved.lock().expect("device receipt");
        let proof = self.sign(&[
            SCHEME,
            "bootstrap",
            app,
            install_id,
            "extension",
            &time,
            &nonce,
            &state.receipt,
        ]);
        Ok(BTreeMap::from([
            ("x-mornye-device-key".into(), self.public_key()),
            ("x-mornye-device-platform".into(), "extension".into()),
            ("x-mornye-device-time".into(), time),
            ("x-mornye-device-nonce".into(), nonce),
            ("x-mornye-device-receipt".into(), state.receipt.clone()),
            ("x-mornye-device-proof".into(), proof),
        ]))
    }

    pub fn exchange_proof(
        &self,
        app: &str,
        install_id: &str,
        grant: &str,
    ) -> Result<String, String> {
        if !grant
            .strip_prefix("gr_")
            .is_some_and(|token| (20..=64).contains(&token.len()) && token.bytes().all(url_byte))
        {
            return Err("invalid verification grant".into());
        }
        Ok(self.sign(&[SCHEME, "exchange", app, install_id, "extension", grant]))
    }
}

fn url_byte(byte: u8) -> bool {
    byte.is_ascii_alphanumeric() || matches!(byte, b'-' | b'_')
}

fn receipt_time(receipt: &str) -> Option<u64> {
    let (time, rest) = receipt.split_once('.')?;
    let (source, tag) = rest.split_once('.')?;
    let source = source.strip_prefix("sess_")?;
    if time.len() != 13
        || !time.bytes().all(|b| b.is_ascii_digit())
        || source.len() != 20
        || !source.bytes().all(|b| b.is_ascii_alphanumeric())
        || tag.len() != 43
        || !tag.bytes().all(url_byte)
    {
        return None;
    }
    time.parse().ok()
}
