use super::protocol::{self, Record};
use crate::manifest::SignedSession;
use crate::storage::{StorageMasterKey, decrypt, encrypt};
use serde::Deserialize;
use sha2::{Digest, Sha256};
use std::collections::BTreeMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use zeroize::Zeroizing;

#[derive(Default)]
pub struct RuntimeHints {
    default: String,
    values: BTreeMap<String, String>,
}

impl<'de> Deserialize<'de> for RuntimeHints {
    fn deserialize<D: serde::Deserializer<'de>>(decoder: D) -> Result<Self, D::Error> {
        struct Fields;
        impl<'de> serde::de::Visitor<'de> for Fields {
            type Value = RuntimeHints;
            fn expecting(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
                formatter.write_str("a runtime state object")
            }
            fn visit_unit<E: serde::de::Error>(self) -> Result<Self::Value, E> {
                Ok(RuntimeHints::default())
            }
            fn visit_map<A: serde::de::MapAccess<'de>>(
                self,
                mut map: A,
            ) -> Result<Self::Value, A::Error> {
                let mut result = RuntimeHints::default();
                while let Some(key) = map.next_key::<String>()? {
                    if key.eq_ignore_ascii_case("d") {
                        if let Some(value) = map.next_value::<Option<String>>()? {
                            result.default = value;
                        }
                    } else if key.eq_ignore_ascii_case("s") {
                        match map.next_value::<Option<BTreeMap<String, Option<String>>>>()? {
                            Some(values) => result.values.extend(
                                values
                                    .into_iter()
                                    .map(|(key, value)| (key, value.unwrap_or_default())),
                            ),
                            None => result.values.clear(),
                        }
                    } else {
                        map.next_value::<serde::de::IgnoredAny>()?;
                    }
                }
                Ok(result)
            }
        }
        decoder.deserialize_any(Fields)
    }
}

impl RuntimeHints {
    pub fn parse(raw: &str) -> Self {
        let mut hints: Self = serde_json::from_str(raw).unwrap_or_default();
        hints.default = normalize_hint(&hints.default);
        hints.values = hints
            .values
            .into_iter()
            .filter_map(|(path, value)| {
                let key = path
                    .trim()
                    .trim_end_matches('/')
                    .rsplit('/')
                    .next()
                    .unwrap_or("")
                    .to_owned();
                let value = normalize_hint(&value);
                (!key.is_empty() && key != "." && !value.is_empty()).then_some((key, value))
            })
            .collect();
        hints
    }

    fn get(&self, path: &Path) -> &str {
        path.file_name()
            .and_then(|name| name.to_str())
            .and_then(|name| self.values.get(name))
            .map_or(&self.default, String::as_str)
    }
}

fn normalize_hint(value: &str) -> String {
    let value = value.trim().to_lowercase();
    if value.len() == 32 && value.bytes().all(|byte| byte.is_ascii_hexdigit()) {
        value
    } else {
        String::new()
    }
}

pub struct RecordStore {
    path: PathBuf,
    config: SignedSession,
    device: Option<(String, Zeroizing<[u8; 32]>)>,
    pub(super) link: Option<Arc<super::migration::Link>>,
}

impl RecordStore {
    pub fn open(root: &Path, config: &SignedSession) -> Result<Self, String> {
        let directory = root.join("signed_sessions");
        if directory
            .symlink_metadata()
            .is_ok_and(|metadata| !metadata.is_dir())
        {
            return Err("invalid signed session directory".into());
        }
        let mut builder = fs::DirBuilder::new();
        builder.recursive(true);
        #[cfg(unix)]
        {
            use std::os::unix::fs::DirBuilderExt;
            builder.mode(0o700);
        }
        builder
            .create(&directory)
            .map_err(|error| error.to_string())?;
        let directory = fs::canonicalize(directory).map_err(|error| error.to_string())?;
        Ok(Self {
            path: directory.join(protocol::filename(config)?),
            config: config.clone(),
            device: None,
            link: None,
        })
    }

    pub fn path(&self) -> &Path {
        &self.path
    }

    pub(super) fn legacy_record(&self) -> Result<Option<Record>, String> {
        match self.path.symlink_metadata() {
            Ok(meta) if meta.is_file() && meta.len() <= 1024 * 1024 => {
                let bytes = Zeroizing::new(
                    fs::read(&self.path).map_err(|_| "session storage unavailable")?,
                );
                let record = Record::decode(&bytes).map_err(|_| "invalid signed session record")?;
                if record.install_id.is_empty() {
                    return Err("missing signed session identity".into());
                }
                Ok(Some(record))
            }
            Err(error) if error.kind() == std::io::ErrorKind::NotFound => Ok(None),
            _ => Err("invalid signed session file".into()),
        }
    }

    pub(super) fn bind_device(&mut self, id: &str, install_id: &str, master: &StorageMasterKey) {
        // The old filename normalizes the whole URL to lowercase, including
        // its path. Device providers also need case-sensitive scope and ID.
        let binding = serde_json::to_vec(&(
            install_id,
            id,
            &self.config.app_version,
            &self.config.platform,
        ))
        .expect("string tuple");
        let slot = mornye_core::lower_hex(&Sha256::digest(binding));
        self.path.set_file_name(format!("device-{slot}.enc"));
        let key = master.derive(&slot, "v2-provider-session");
        self.device = Some((install_id.to_owned(), key));
    }

    /// Call while holding this scope's coordinator lock. Preserve the legacy
    /// private JSON record format.
    pub fn load(&self, hints: &RuntimeHints) -> Result<Record, String> {
        let mut record = match fs::symlink_metadata(&self.path) {
            Ok(metadata) => {
                if !metadata.is_file() || metadata.len() > 1024 * 1024 {
                    return Err("invalid signed session file".into());
                }
                let bytes =
                    Zeroizing::new(fs::read(&self.path).map_err(|error| error.to_string())?);
                let bytes = if let Some((_, key)) = &self.device {
                    decrypt(&bytes, key).map_err(|_| "invalid encrypted provider session")?
                } else {
                    bytes
                };
                Record::decode(&bytes).map_err(|_| "invalid signed session record")?
            }
            Err(error) if error.kind() == std::io::ErrorKind::NotFound => Record::default(),
            Err(error) => return Err(error.to_string()),
        };
        let mut changed = false;
        if !record.linked_session.is_empty() {
            if let Some(link) = &self.link {
                record = link.open(&record)?;
            } else {
                // An older package or a missing key can still authenticate
                // normally under the original ID. A read must never overwrite
                // the protected session or expose its credentials.
                if self.device.is_some() || !super::migration::legacy_id(&record.install_id) {
                    return Err("invalid linked session owner".into());
                }
                let mut legacy = Record::default();
                legacy.install_id.clone_from(&record.install_id);
                legacy.normalize_scope(&self.config);
                return Ok(legacy);
            }
        }
        if let Some(link) = &self.link
            && record.install_id != link.owner
        {
            return Err("provider installation changed".into());
        }
        if let Some((install_id, _)) = &self.device {
            if record.install_id.is_empty() {
                record.install_id.clone_from(install_id);
                changed = true;
            } else if record.install_id != *install_id {
                return Err("provider installation mismatch".into());
            }
        } else if record.install_id.starts_with("device-") {
            return Err("device-bound session requires a verified provider".into());
        } else if record.install_id.trim().is_empty() {
            record.install_id = hints.get(&self.path).to_owned();
            if record.install_id.is_empty() {
                record.install_id = protocol::random_hex(16)?;
            }
            changed = true;
        }
        if record.normalize_scope(&self.config) {
            changed = true;
        }
        if changed {
            self.save(&record)?;
        }
        Ok(record)
    }

    pub fn save(&self, record: &Record) -> Result<(), String> {
        if let Some(link) = &self.link
            && link.confirmed()
        {
            return link.save(self.path(), record);
        }
        let bytes =
            Zeroizing::new(serde_json::to_vec_pretty(record).map_err(|error| error.to_string())?);
        let bytes = if let Some((_, key)) = &self.device {
            Zeroizing::new(encrypt(&bytes, key).map_err(|_| "provider encryption failed")?)
        } else {
            bytes
        };
        crate::storage::atomic_write(&self.path, &bytes).map_err(|error| error.to_string())
    }
}
