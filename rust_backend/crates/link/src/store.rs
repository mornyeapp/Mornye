//! Persistent server state under `<app_support_dir>/link` (contract section
//! 2): `server.json` (server ID, port, name), `devices.json` (paired devices
//! and their API keys) and `permissions.json` (what narrowed devices may
//! do). Files are replaced atomically and are private to the user where the
//! OS supports it.

use crate::permissions::{self, Grant, Permission, Permissions};
use base64::{Engine, engine::general_purpose::URL_SAFE_NO_PAD};
use serde::{Deserialize, Serialize};
use serde_json::{Map, Value, json};
use std::io::Write;
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::time::{SystemTime, UNIX_EPOCH};

const SERVER_FILE: &str = "server.json";
const DEVICES_FILE: &str = "devices.json";
/// `{"version": 1, "devices": {"<deviceId>": [names]}}`, narrowed devices
/// only. A version from before permissions rewrites `devices.json` without
/// fields it does not know, so the choices live apart from it.
const PERMISSIONS_FILE: &str = "permissions.json";
/// `lastSeenMs` is persisted at most this often per device.
const TOUCH_INTERVAL_MS: i64 = 60_000;

/// `server.json`.
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct ServerFile {
    server_id: String,
    #[serde(default)]
    port: u16,
    #[serde(default)]
    name: String,
}

/// `devices.json`.
#[derive(Debug, Default, Serialize, Deserialize)]
struct DevicesFile {
    #[serde(default)]
    devices: Vec<DeviceRecord>,
}

/// A paired phone or a third-party Subsonic app.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct DeviceRecord {
    pub(crate) device_id: String,
    pub(crate) name: String,
    pub(crate) platform: String,
    pub(crate) api_key: String,
    pub(crate) paired_ms: i64,
    /// `None` until the device first authenticates.
    #[serde(default)]
    pub(crate) last_seen_ms: Option<i64>,
    /// The permission names the owner narrowed the device to, from
    /// `permissions.json`; `None` for everything, permissions added later
    /// included. Unknown names are kept as found.
    #[serde(skip)]
    pub(crate) permissions: Option<Vec<String>>,
}

impl DeviceRecord {
    pub(crate) fn device(&self) -> crate::Device {
        crate::Device {
            device_id: self.device_id.clone(),
            name: self.name.clone(),
            platform: self.platform.clone(),
        }
    }

    pub(crate) fn is_subsonic_app(&self) -> bool {
        self.platform == crate::SUBSONIC_PLATFORM
    }

    pub(crate) fn grant(&self) -> Grant {
        match &self.permissions {
            None => Grant::Everything,
            Some(names) => Grant::Only(Permissions::from_names(names.iter().map(String::as_str))),
        }
    }

    /// What the owner allows, each with what it needs.
    pub(crate) fn permissions(&self) -> Permissions {
        self.grant().permissions()
    }

    /// The owner's choices as stored: a permission whose requirement is off
    /// keeps its choice and counts again once the requirement is on.
    pub(crate) fn chosen(&self) -> Permissions {
        self.grant().chosen()
    }

    /// The `linkSetPermissions` answer, and part of a `linkDevices` entry:
    /// what the device may do and what the owner chose.
    pub(crate) fn permissions_json(&self) -> Value {
        json!({
            "permissions": self.permissions().names(),
            "chosen": self.chosen().names(),
        })
    }

    /// One `linkDevices` entry.
    pub(crate) fn to_json(&self, connected: bool) -> Value {
        let mut entry = json!({
            "deviceId": self.device_id,
            "name": self.name,
            "platform": self.platform,
            "pairedMs": self.paired_ms,
            "lastSeenMs": self.last_seen_ms,
            "connected": connected,
            "permissions": self.permissions().names(),
            "chosen": self.chosen().names(),
        });
        if self.is_subsonic_app() && !permissions::SUBSONIC_APPS_REACH_MORNYE_API {
            entry["subsonicOnly"] = Value::Bool(true);
        }
        entry
    }
}

/// What a record stores for `granted`: `None` for every permission this
/// version knows, so permissions added later reach the device too; else the
/// names, keeping those of `previous` this version does not know.
fn stored_choice(granted: Permissions, previous: Option<&[String]>) -> Option<Vec<String>> {
    let mut names: Vec<String> = granted.names().into_iter().map(str::to_owned).collect();
    names.extend(
        previous
            .unwrap_or_default()
            .iter()
            .filter(|name| Permission::from_name(name).is_none())
            .cloned(),
    );
    (granted != Permissions::ALL || names.len() > Permission::ALL.len()).then_some(names)
}

/// Thread-safe owner of both state files.
pub(crate) struct Store {
    dir: PathBuf,
    server: Mutex<ServerFile>,
    devices: Mutex<Devices>,
    /// Held across every `devices.json` write, so writes never overlap or
    /// land out of order. Taken before `devices`.
    saving: Mutex<()>,
    #[cfg(test)]
    writes: std::sync::atomic::AtomicUsize,
}

/// The paired devices as authentication sees them.
struct Devices {
    records: Vec<DeviceRecord>,
    /// A `lastSeenMs` in `records` is not yet in `devices.json`.
    unsaved: bool,
}

impl Store {
    /// Opens `dir`, creating it and a new server ID on first use. An
    /// unreadable file is moved aside to `<name>.bad` and started over.
    pub(crate) fn open(dir: &Path) -> Result<Self, String> {
        create_private_dir(dir)?;
        let server = match read_json::<ServerFile>(&dir.join(SERVER_FILE))? {
            Some(server) if !server.server_id.is_empty() => server,
            _ => {
                let server = ServerFile {
                    server_id: new_uuid()?,
                    port: 0,
                    name: String::new(),
                };
                write_json(&dir.join(SERVER_FILE), &server)?;
                server
            }
        };
        let devices = load_devices(dir)?;
        Ok(Self {
            dir: dir.to_owned(),
            server: Mutex::new(server),
            devices: Mutex::new(Devices {
                records: devices,
                unsaved: false,
            }),
            saving: Mutex::new(()),
            #[cfg(test)]
            writes: std::sync::atomic::AtomicUsize::new(0),
        })
    }

    pub(crate) fn server_id(&self) -> String {
        self.server
            .lock()
            .expect("link server file")
            .server_id
            .clone()
    }

    /// The port of the previous run, or 0.
    pub(crate) fn port(&self) -> u16 {
        self.server.lock().expect("link server file").port
    }

    /// Persists the port and name this run uses.
    pub(crate) fn set_server(&self, port: u16, name: &str) -> Result<(), String> {
        let mut server = self.server.lock().expect("link server file");
        if server.port == port && server.name == name {
            return Ok(());
        }
        let updated = ServerFile {
            server_id: server.server_id.clone(),
            port,
            name: name.to_owned(),
        };
        write_json(&self.dir.join(SERVER_FILE), &updated)?;
        *server = updated;
        Ok(())
    }

    pub(crate) fn devices(&self) -> Vec<DeviceRecord> {
        self.devices.lock().expect("link devices").records.clone()
    }

    /// The device whose key satisfies `matches`. Every key is checked so the
    /// time taken does not reveal which one matched.
    pub(crate) fn find(&self, matches: impl Fn(&str) -> bool) -> Option<DeviceRecord> {
        let devices = self.devices.lock().expect("link devices");
        let mut found = None;
        for record in devices.records.iter() {
            if matches(&record.api_key) && found.is_none() {
                found = Some(record.clone());
            }
        }
        found
    }

    /// Whether `device_id` may do what `need` names on `surface` now; a
    /// device no longer paired may do nothing.
    pub(crate) fn check(
        &self,
        device_id: &str,
        surface: permissions::Surface,
        need: permissions::Need,
    ) -> Result<(), permissions::Refusal> {
        let devices = self.devices.lock().expect("link devices");
        match devices
            .records
            .iter()
            .find(|record| record.device_id == device_id)
        {
            Some(record) => permissions::check(record, surface, need),
            None => Err(permissions::Refusal {
                permission: permissions::ALL,
                message: "This device is no longer paired".to_owned(),
            }),
        }
    }

    /// The record of `device_id`, as authentication would find it now.
    pub(crate) fn get(&self, device_id: &str) -> Option<DeviceRecord> {
        self.devices
            .lock()
            .expect("link devices")
            .records
            .iter()
            .find(|record| record.device_id == device_id)
            .cloned()
    }

    /// Adds `device_id` with a new key, replacing an existing entry and its
    /// key. Returns the new record. Pairing again keeps the permissions.
    pub(crate) fn upsert(
        &self,
        device_id: &str,
        name: &str,
        platform: &str,
        seen: bool,
    ) -> Result<DeviceRecord, String> {
        let now = now_ms();
        let mut record = DeviceRecord {
            device_id: device_id.to_owned(),
            name: name.to_owned(),
            platform: platform.to_owned(),
            api_key: new_api_key()?,
            paired_ms: now,
            last_seen_ms: seen.then_some(now),
            permissions: None,
        };
        let _saving = self.saving.lock().expect("link devices file");
        let mut devices = self.devices.lock().expect("link devices");
        if let Some(existing) = devices
            .records
            .iter()
            .find(|existing| existing.device_id == device_id)
        {
            record.permissions = existing.permissions.clone();
        }
        let mut updated: Vec<DeviceRecord> = devices
            .records
            .iter()
            .filter(|existing| existing.device_id != device_id)
            .cloned()
            .collect();
        updated.push(record.clone());
        self.save(&updated)?;
        devices.records = updated;
        devices.unsaved = false;
        Ok(record)
    }

    /// Adds `device_id` with a new key unless it is already paired: `None`
    /// then, and the existing record and key stay.
    pub(crate) fn insert_new(
        &self,
        device_id: &str,
        name: &str,
        platform: &str,
    ) -> Result<Option<DeviceRecord>, String> {
        let now = now_ms();
        let record = DeviceRecord {
            device_id: device_id.to_owned(),
            name: name.to_owned(),
            platform: platform.to_owned(),
            api_key: new_api_key()?,
            paired_ms: now,
            last_seen_ms: Some(now),
            permissions: None,
        };
        let _saving = self.saving.lock().expect("link devices file");
        let mut devices = self.devices.lock().expect("link devices");
        if devices
            .records
            .iter()
            .any(|existing| existing.device_id == device_id)
        {
            return Ok(None);
        }
        let mut updated = devices.records.clone();
        updated.push(record.clone());
        self.save(&updated)?;
        devices.records = updated;
        devices.unsaved = false;
        Ok(Some(record))
    }

    /// Whether `device_id` is paired.
    pub(crate) fn contains(&self, device_id: &str) -> bool {
        self.devices
            .lock()
            .expect("link devices")
            .records
            .iter()
            .any(|record| record.device_id == device_id)
    }

    /// Removes `device_id`. Returns whether it existed.
    pub(crate) fn remove(&self, device_id: &str) -> Result<bool, String> {
        let _saving = self.saving.lock().expect("link devices file");
        let mut devices = self.devices.lock().expect("link devices");
        let before = devices.records.len();
        let updated: Vec<DeviceRecord> = devices
            .records
            .iter()
            .filter(|record| record.device_id != device_id)
            .cloned()
            .collect();
        if updated.len() == before {
            return Ok(false);
        }
        self.save(&updated)?;
        let narrowed = devices
            .records
            .iter()
            .any(|record| record.device_id == device_id && record.permissions.is_some());
        devices.records = updated;
        devices.unsaved = false;
        if narrowed {
            // Left behind, the entry is dropped at the next open; it can only
            // narrow the device if it pairs again before then.
            let _ = save_permissions(&self.dir, &devices.records);
        }
        Ok(true)
    }

    /// Replaces what `device_id` may do. Returns the updated record, `None`
    /// for a device that is not paired.
    pub(crate) fn set_permissions(
        &self,
        device_id: &str,
        granted: Permissions,
    ) -> Result<Option<DeviceRecord>, String> {
        let _saving = self.saving.lock().expect("link devices file");
        let mut devices = self.devices.lock().expect("link devices");
        let mut updated = devices.records.clone();
        let Some(record) = with_permissions(&mut updated, device_id, granted) else {
            return Ok(None);
        };
        save_permissions(&self.dir, &updated)?;
        devices.records = updated;
        Ok(Some(record))
    }

    /// Records that `device_id` was just seen. Persisted at most once a
    /// minute per device, without holding the lock authentication takes; a
    /// failed write is retried on a later touch.
    pub(crate) fn touch(&self, device_id: &str) {
        let now = now_ms();
        {
            let mut guard = self.devices.lock().expect("link devices");
            let devices = &mut *guard;
            let Some(record) = devices
                .records
                .iter_mut()
                .find(|record| record.device_id == device_id)
            else {
                return;
            };
            if record
                .last_seen_ms
                .is_some_and(|seen| now - seen < TOUCH_INTERVAL_MS)
            {
                if !devices.unsaved {
                    return;
                }
            } else {
                record.last_seen_ms = Some(now);
                devices.unsaved = true;
            }
        }
        blocking(|| self.save_seen());
    }

    /// Writes `devices.json` when a `lastSeenMs` is not in it yet.
    fn save_seen(&self) {
        let _saving = self.saving.lock().expect("link devices file");
        let records = {
            let mut devices = self.devices.lock().expect("link devices");
            if !devices.unsaved {
                return;
            }
            devices.unsaved = false;
            devices.records.clone()
        };
        if self.save(&records).is_err() {
            self.devices.lock().expect("link devices").unsaved = true;
        }
    }

    fn save(&self, records: &[DeviceRecord]) -> Result<(), String> {
        #[cfg(test)]
        self.writes
            .fetch_add(1, std::sync::atomic::Ordering::Relaxed);
        save_devices(&self.dir, records)
    }
}

/// Runs `work` here, handing the other tasks of a multi-thread runtime
/// worker to another thread first.
fn blocking<T>(work: impl FnOnce() -> T) -> T {
    match tokio::runtime::Handle::try_current() {
        Ok(handle) if handle.runtime_flavor() == tokio::runtime::RuntimeFlavor::MultiThread => {
            tokio::task::block_in_place(work)
        }
        _ => work(),
    }
}

/// The devices stored in `dir` without opening a server (for the Devices
/// panel while sharing is off).
pub(crate) fn stored_devices(dir: &Path) -> Result<Vec<DeviceRecord>, String> {
    if !dir.join(DEVICES_FILE).exists() {
        return Ok(Vec::new());
    }
    load_devices(dir)
}

/// Removes `device_id` from the devices stored in `dir`.
pub(crate) fn revoke_stored(dir: &Path, device_id: &str) -> Result<(), String> {
    let devices = stored_devices(dir)?;
    if devices.iter().any(|record| record.device_id == device_id) {
        let updated: Vec<DeviceRecord> = devices
            .into_iter()
            .filter(|record| record.device_id != device_id)
            .collect();
        save_devices(dir, &updated)?;
        let _ = save_permissions(dir, &updated);
    }
    Ok(())
}

/// [`Store::set_permissions`] for the devices stored in `dir`.
pub(crate) fn set_permissions_stored(
    dir: &Path,
    device_id: &str,
    granted: Permissions,
) -> Result<Option<DeviceRecord>, String> {
    let mut devices = stored_devices(dir)?;
    let record = with_permissions(&mut devices, device_id, granted);
    if record.is_some() {
        save_permissions(dir, &devices)?;
    }
    Ok(record)
}

/// Sets what `device_id` may do in `records`.
fn with_permissions(
    records: &mut [DeviceRecord],
    device_id: &str,
    granted: Permissions,
) -> Option<DeviceRecord> {
    let record = records
        .iter_mut()
        .find(|record| record.device_id == device_id)?;
    record.permissions = stored_choice(granted, record.permissions.as_deref());
    Some(record.clone())
}

/// The paired devices with what each may do.
fn load_devices(dir: &Path) -> Result<Vec<DeviceRecord>, String> {
    let mut devices = read_json::<DevicesFile>(&dir.join(DEVICES_FILE))?
        .map(|file| file.devices)
        .unwrap_or_default();
    match load_permissions(dir, &mut devices)? {
        // Nothing is served until the narrowing is written: else the server
        // does not start, and the damaged file is read again next time.
        Found::Damaged => save_permissions(dir, &devices)?,
        // A failed write is tried again at the next open.
        Found::Untidy => {
            let _ = save_permissions(dir, &devices);
        }
        Found::Read => {}
    }
    Ok(devices)
}

/// What [`load_permissions`] found in `permissions.json`.
enum Found {
    /// As written, or no file: no entry is everything.
    Read,
    /// Entries of devices no longer paired, or entries that are not lists of
    /// names, which narrow their devices to nothing until written again.
    Untidy,
    /// A file that cannot be read: every device narrowed to nothing.
    Damaged,
}

/// Fills in what each of `records` may do from `permissions.json`. A device
/// without an entry may do everything. What cannot be read narrows to
/// nothing, never to everything: an entry that is not a list of names, or
/// every device when the file itself cannot be read. A damaged file is
/// copied to `permissions.json.bad` and stays in place until a fresh one
/// replaces it, so it never reads as missing; a `.bad` copy alone counts
/// for nothing.
fn load_permissions(dir: &Path, records: &mut [DeviceRecord]) -> Result<Found, String> {
    let path = dir.join(PERMISSIONS_FILE);
    let file = match std::fs::read(&path) {
        Ok(bytes) => serde_json::from_slice::<Value>(&bytes)
            .ok()
            .and_then(|file| file.get("devices")?.as_object().cloned()),
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => return Ok(Found::Read),
        Err(error) => return Err(format!("Cannot read {}: {error}", path.display())),
    };
    let Some(entries) = file else {
        let mut aside = path.as_os_str().to_owned();
        aside.push(".bad");
        std::fs::copy(&path, &aside)
            .map_err(|error| format!("Cannot copy aside {}: {error}", path.display()))?;
        for record in records.iter_mut() {
            record.permissions = Some(Vec::new());
        }
        return Ok(Found::Damaged);
    };
    let mut rewrite = entries
        .keys()
        .any(|id| !records.iter().any(|record| &record.device_id == id));
    for record in records.iter_mut() {
        record.permissions = match entries.get(&record.device_id) {
            None => None,
            Some(Value::Array(names)) if names.iter().all(Value::is_string) => Some(
                names
                    .iter()
                    .filter_map(Value::as_str)
                    .map(str::to_owned)
                    .collect(),
            ),
            Some(_) => {
                rewrite = true;
                Some(Vec::new())
            }
        };
    }
    Ok(if rewrite { Found::Untidy } else { Found::Read })
}

fn save_devices(dir: &Path, devices: &[DeviceRecord]) -> Result<(), String> {
    write_json(
        &dir.join(DEVICES_FILE),
        &json!({"version": 1, "devices": devices}),
    )
}

#[cfg(test)]
thread_local! {
    /// Fails this thread's `permissions.json` writes.
    static FAIL_PERMISSION_WRITES: std::cell::Cell<bool> = const { std::cell::Cell::new(false) };
}

/// Writes the narrowed devices of `records` to `permissions.json`.
fn save_permissions(dir: &Path, records: &[DeviceRecord]) -> Result<(), String> {
    #[cfg(test)]
    if FAIL_PERMISSION_WRITES.get() {
        return Err("Cannot write permissions.json".to_owned());
    }
    let devices: Map<String, Value> = records
        .iter()
        .filter_map(|record| {
            let names = record.permissions.as_ref()?;
            Some((record.device_id.clone(), json!(names)))
        })
        .collect();
    write_json(
        &dir.join(PERMISSIONS_FILE),
        &json!({"version": 1, "devices": devices}),
    )
}

/// Reads `path`. A missing file is `None`; an unreadable one is moved aside
/// to `<path>.bad` and also reads as `None`.
fn read_json<T: serde::de::DeserializeOwned>(path: &Path) -> Result<Option<T>, String> {
    let bytes = match std::fs::read(path) {
        Ok(bytes) => bytes,
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => return Ok(None),
        Err(error) => return Err(format!("Cannot read {}: {error}", path.display())),
    };
    match serde_json::from_slice(&bytes) {
        Ok(value) => Ok(Some(value)),
        Err(_) => {
            let mut aside = path.as_os_str().to_owned();
            aside.push(".bad");
            std::fs::rename(path, &aside)
                .map_err(|error| format!("Cannot move aside {}: {error}", path.display()))?;
            Ok(None)
        }
    }
}

fn write_json(path: &Path, value: &impl Serialize) -> Result<(), String> {
    let text = serde_json::to_vec_pretty(value).map_err(|error| error.to_string())?;
    write_private(path, &text)
}

/// Creates `dir` (0700 on Unix).
pub(crate) fn create_private_dir(dir: &Path) -> Result<(), String> {
    std::fs::create_dir_all(dir)
        .map_err(|error| format!("Cannot create {}: {error}", dir.display()))?;
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let _ = std::fs::set_permissions(dir, std::fs::Permissions::from_mode(0o700));
    }
    Ok(())
}

/// Replaces `path` atomically: a private temporary file in the same folder,
/// synced, then renamed over the target.
pub(crate) fn write_private(path: &Path, bytes: &[u8]) -> Result<(), String> {
    let fail = |error: std::io::Error| format!("Cannot write {}: {error}", path.display());
    let mut temp = path.as_os_str().to_owned();
    temp.push(format!(".tmp-{}", crate::auth::hex(&random_bytes::<6>()?)));
    let temp = PathBuf::from(temp);
    let mut options = std::fs::OpenOptions::new();
    options.write(true).create_new(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        options.mode(0o600);
    }
    let written = options.open(&temp).and_then(|mut file| {
        file.write_all(bytes)?;
        file.sync_all()
    });
    if let Err(error) = written.and_then(|()| std::fs::rename(&temp, path)) {
        let _ = std::fs::remove_file(&temp);
        return Err(fail(error));
    }
    Ok(())
}

pub(crate) fn now_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|elapsed| elapsed.as_millis() as i64)
        .unwrap_or(0)
}

pub(crate) fn random_bytes<const N: usize>() -> Result<[u8; N], String> {
    let mut bytes = [0u8; N];
    getrandom::fill(&mut bytes).map_err(|error| format!("No system randomness: {error}"))?;
    Ok(bytes)
}

/// A random UUID version 4, lowercase with hyphens.
pub(crate) fn new_uuid() -> Result<String, String> {
    let mut bytes = random_bytes::<16>()?;
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    let hex = crate::auth::hex(&bytes);
    Ok(format!(
        "{}-{}-{}-{}-{}",
        &hex[0..8],
        &hex[8..12],
        &hex[12..16],
        &hex[16..20],
        &hex[20..32]
    ))
}

/// 32 random bytes, base64url without padding.
pub(crate) fn new_api_key() -> Result<String, String> {
    Ok(URL_SAFE_NO_PAD.encode(random_bytes::<32>()?))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn keeps_server_id_and_devices_across_opens() {
        let dir = tempfile::tempdir().unwrap();
        let store = Store::open(dir.path()).unwrap();
        let id = store.server_id();
        assert_eq!(id.len(), 36);
        assert_eq!(&id[14..15], "4");
        store.set_server(47711, "Desk").unwrap();
        let record = store.upsert("phone", "Phone", "android", true).unwrap();
        assert_eq!(record.api_key.len(), 43);

        let reopened = Store::open(dir.path()).unwrap();
        assert_eq!(reopened.server_id(), id);
        assert_eq!(reopened.port(), 47711);
        assert_eq!(reopened.devices(), vec![record.clone()]);

        let replaced = reopened.upsert("phone", "Phone", "android", true).unwrap();
        assert_ne!(replaced.api_key, record.api_key);
        assert_eq!(reopened.devices().len(), 1);
        assert!(reopened.remove("phone").unwrap());
        assert!(!reopened.remove("phone").unwrap());
        assert!(stored_devices(dir.path()).unwrap().is_empty());
    }

    #[test]
    fn insert_new_keeps_a_paired_device() {
        let dir = tempfile::tempdir().unwrap();
        let store = Store::open(dir.path()).unwrap();
        assert!(!store.contains("phone"));
        let record = store.insert_new("phone", "Phone", "ios").unwrap().unwrap();
        assert!(store.contains("phone"));
        assert_eq!(store.insert_new("phone", "Other", "android"), Ok(None));
        assert_eq!(store.devices(), vec![record]);
    }

    #[cfg(unix)]
    #[test]
    fn state_files_are_private() {
        use std::os::unix::fs::PermissionsExt;
        let dir = tempfile::tempdir().unwrap();
        let store = Store::open(dir.path()).unwrap();
        store.upsert("phone", "Phone", "ios", false).unwrap();
        for name in [SERVER_FILE, DEVICES_FILE] {
            let mode = std::fs::metadata(dir.path().join(name))
                .unwrap()
                .permissions()
                .mode();
            assert_eq!(mode & 0o777, 0o600, "{name}");
        }
    }

    #[test]
    fn unreadable_file_is_moved_aside() {
        let dir = tempfile::tempdir().unwrap();
        std::fs::write(dir.path().join(DEVICES_FILE), b"{not json").unwrap();
        let store = Store::open(dir.path()).unwrap();
        assert!(store.devices().is_empty());
        assert!(dir.path().join("devices.json.bad").exists());
    }

    fn writes(store: &Store) -> usize {
        store.writes.load(std::sync::atomic::Ordering::Relaxed)
    }

    /// Waits until `done` holds, at most 5 s.
    fn wait_for(done: impl Fn() -> bool) {
        let deadline = std::time::Instant::now() + std::time::Duration::from_secs(5);
        while !done() {
            assert!(std::time::Instant::now() < deadline, "timed out");
            std::thread::sleep(std::time::Duration::from_millis(5));
        }
    }

    #[test]
    fn a_touch_writes_without_holding_up_authentication_and_coalesces() {
        let dir = tempfile::tempdir().unwrap();
        let store = std::sync::Arc::new(Store::open(dir.path()).unwrap());
        let a = store.upsert("a", "A", "android", false).unwrap();
        store.upsert("b", "B", "subsonic", false).unwrap();
        let before = writes(&store);

        // A write in progress holds the writer lock.
        let writing = store.saving.lock().unwrap();
        let touches: Vec<_> = ["a", "b", "a", "b"]
            .into_iter()
            .map(|device| {
                let store = std::sync::Arc::clone(&store);
                std::thread::spawn(move || store.touch(device))
            })
            .collect();
        let (found, answered) = std::sync::mpsc::channel();
        let finder = std::sync::Arc::clone(&store);
        std::thread::spawn(move || {
            wait_for(|| {
                finder
                    .devices()
                    .iter()
                    .all(|record| record.last_seen_ms.is_some())
            });
            let _ = found.send(finder.find(|key| key == a.api_key).map(|r| r.device_id));
        });
        assert_eq!(
            answered
                .recv_timeout(std::time::Duration::from_secs(10))
                .expect("authentication waited for the write"),
            Some("a".to_owned())
        );
        drop(writing);
        for touch in touches {
            touch.join().unwrap();
        }
        assert_eq!(writes(&store) - before, 1, "both devices in one write");
        assert!(
            stored_devices(dir.path())
                .unwrap()
                .iter()
                .all(|record| record.last_seen_ms.is_some())
        );

        for _ in 0..10 {
            store.touch("a");
            store.touch("b");
        }
        assert_eq!(writes(&store) - before, 1, "once a minute per device");
    }

    #[cfg(unix)]
    #[test]
    fn a_failed_touch_write_is_retried_and_never_brings_back_a_revoked_device() {
        use std::os::unix::fs::PermissionsExt;
        let dir = tempfile::tempdir().unwrap();
        let store = Store::open(dir.path()).unwrap();
        store.upsert("a", "A", "android", false).unwrap();
        store.upsert("b", "B", "android", false).unwrap();
        let mode = |mode| {
            std::fs::set_permissions(dir.path(), std::fs::Permissions::from_mode(mode)).unwrap()
        };
        mode(0o500);
        store.touch("a");
        mode(0o700);
        if stored_devices(dir.path()).unwrap()[0]
            .last_seen_ms
            .is_some()
        {
            return; // The folder stayed writable (running as root).
        }
        store.touch("a");
        let stored = stored_devices(dir.path()).unwrap();
        assert!(stored[0].last_seen_ms.is_some(), "retried");

        assert!(store.remove("b").unwrap());
        store.touch("b");
        store.touch("a");
        let left: Vec<String> = stored_devices(dir.path())
            .unwrap()
            .into_iter()
            .map(|record| record.device_id)
            .collect();
        assert_eq!(left, vec!["a".to_owned()]);
    }

    fn read(dir: &Path, name: &str) -> Value {
        serde_json::from_slice(&std::fs::read(dir.join(name)).unwrap()).unwrap()
    }

    fn write(dir: &Path, name: &str, value: Value) {
        std::fs::write(dir.join(name), value.to_string()).unwrap();
    }

    fn phone(id: &str) -> Value {
        json!({"deviceId": id, "name": "Phone", "platform": "android",
               "apiKey": format!("key-{id}"), "pairedMs": 1})
    }

    #[test]
    fn permissions_keep_names_a_newer_version_wrote() {
        let dir = tempfile::tempdir().unwrap();
        write(
            dir.path(),
            DEVICES_FILE,
            json!({"devices": [phone("phone")]}),
        );
        write(
            dir.path(),
            PERMISSIONS_FILE,
            json!({"devices": {"phone": ["player", "later"]}}),
        );
        let store = Store::open(dir.path()).unwrap();
        assert_eq!(
            store.get("phone").unwrap().permissions().names(),
            ["player"]
        );
        let granted = Permissions::NONE.with(Permission::Catalog);
        let record = store.set_permissions("phone", granted).unwrap().unwrap();
        assert_eq!(
            record.permissions,
            Some(vec!["catalog".to_owned(), "later".to_owned()])
        );
        assert_eq!(store.set_permissions("nobody", granted), Ok(None));
        assert_eq!(stored_devices(dir.path()).unwrap()[0], record);
        // Every switch on keeps the list while it holds a newer name.
        let all = store.set_permissions("phone", Permissions::ALL).unwrap();
        assert_eq!(all.unwrap().grant(), Grant::Only(Permissions::ALL));
    }

    #[test]
    fn an_older_version_rewriting_devices_keeps_the_choices() {
        let dir = tempfile::tempdir().unwrap();
        let store = Store::open(dir.path()).unwrap();
        store.upsert("narrow", "Narrow", "android", false).unwrap();
        store.upsert("full", "Full", "android", false).unwrap();
        let player = Permissions::NONE.with(Permission::Player);
        store.set_permissions("narrow", player).unwrap();
        drop(store);

        // A version from before permissions keeps the fields it knows.
        let mut devices = read(dir.path(), DEVICES_FILE);
        for device in devices["devices"].as_array_mut().unwrap() {
            assert!(device.get("permissions").is_none(), "{device}");
            let device = device.as_object_mut().unwrap();
            device.retain(|key, _| {
                ["deviceId", "name", "platform", "apiKey", "pairedMs"].contains(&key.as_str())
            });
            device.insert("lastSeenMs".to_owned(), json!(5));
        }
        write(dir.path(), DEVICES_FILE, devices);

        let store = Store::open(dir.path()).unwrap();
        assert_eq!(store.get("narrow").unwrap().grant(), Grant::Only(player));
        assert_eq!(store.get("full").unwrap().grant(), Grant::Everything);
        assert_eq!(
            read(dir.path(), PERMISSIONS_FILE)["devices"],
            json!({"narrow": ["player"]})
        );
    }

    #[test]
    fn everything_is_stored_as_such_and_narrowed_devices_as_lists() {
        let dir = tempfile::tempdir().unwrap();
        let store = Store::open(dir.path()).unwrap();
        let paired = store.insert_new("phone", "Phone", "ios").unwrap().unwrap();
        assert_eq!(paired.grant(), Grant::Everything);
        assert!(!dir.path().join(PERMISSIONS_FILE).exists());

        let narrowed = Permissions::ALL.without(Permission::Files);
        store.set_permissions("phone", narrowed).unwrap();
        assert_eq!(
            read(dir.path(), PERMISSIONS_FILE)["devices"]["phone"],
            json!(narrowed.names())
        );
        // Turning every switch on again records everything, which includes
        // permissions a later version adds.
        let record = store
            .set_permissions("phone", Permissions::ALL)
            .unwrap()
            .unwrap();
        assert_eq!(record.grant(), Grant::Everything);
        assert_eq!(
            record.permissions_json()["chosen"],
            json!(Permissions::ALL.names())
        );
        assert_eq!(read(dir.path(), PERMISSIONS_FILE)["devices"], json!({}));
        assert_eq!(
            Store::open(dir.path())
                .unwrap()
                .get("phone")
                .unwrap()
                .grant(),
            Grant::Everything
        );
    }

    #[test]
    fn unreadable_choices_narrow_to_nothing() {
        let dir = tempfile::tempdir().unwrap();
        write(
            dir.path(),
            DEVICES_FILE,
            json!({"devices": [phone("a"), phone("b"), phone("c")]}),
        );
        write(
            dir.path(),
            PERMISSIONS_FILE,
            json!({"devices": {"a": ["player"], "b": "player", "c": [7]}}),
        );
        let store = Store::open(dir.path()).unwrap();
        let player = Permissions::NONE.with(Permission::Player);
        assert_eq!(store.get("a").unwrap().grant(), Grant::Only(player));
        for id in ["b", "c"] {
            assert_eq!(
                store.get(id).unwrap().grant(),
                Grant::Only(Permissions::NONE),
                "{id}"
            );
        }
        assert_eq!(
            read(dir.path(), PERMISSIONS_FILE)["devices"],
            json!({"a": ["player"], "b": [], "c": []})
        );
        drop(store);

        std::fs::write(dir.path().join(PERMISSIONS_FILE), b"{not json").unwrap();
        let store = Store::open(dir.path()).unwrap();
        for record in store.devices() {
            assert_eq!(record.grant(), Grant::Only(Permissions::NONE));
        }
        assert!(dir.path().join("permissions.json.bad").exists());
        assert_eq!(
            read(dir.path(), PERMISSIONS_FILE)["devices"],
            json!({"a": [], "b": [], "c": []}),
            "written out, so the next open does not widen them"
        );
    }

    #[test]
    fn a_damaged_file_never_ends_as_everything() {
        let dir = tempfile::tempdir().unwrap();
        write(dir.path(), DEVICES_FILE, json!({"devices": [phone("a")]}));
        std::fs::write(dir.path().join(PERMISSIONS_FILE), b"{not json").unwrap();
        FAIL_PERMISSION_WRITES.set(true);
        let opened = Store::open(dir.path());
        FAIL_PERMISSION_WRITES.set(false);
        assert!(
            opened.is_err(),
            "nothing is served until the narrowing is written"
        );
        assert_eq!(
            std::fs::read(dir.path().join(PERMISSIONS_FILE)).unwrap(),
            b"{not json",
            "still in place, so the next open narrows again"
        );
        let store = Store::open(dir.path()).unwrap();
        assert_eq!(
            store.get("a").unwrap().grant(),
            Grant::Only(Permissions::NONE)
        );
        drop(store);

        // Deleting the file by hand gives everything back; the copy kept
        // for a look counts for nothing.
        std::fs::remove_file(dir.path().join(PERMISSIONS_FILE)).unwrap();
        assert!(dir.path().join("permissions.json.bad").exists());
        let store = Store::open(dir.path()).unwrap();
        assert_eq!(store.get("a").unwrap().grant(), Grant::Everything);
    }

    #[test]
    fn choices_go_with_their_device() {
        let dir = tempfile::tempdir().unwrap();
        write(
            dir.path(),
            DEVICES_FILE,
            json!({"devices": [phone("kept")]}),
        );
        write(
            dir.path(),
            PERMISSIONS_FILE,
            json!({"devices": {"kept": ["player"], "gone": []}}),
        );
        let store = Store::open(dir.path()).unwrap();
        assert_eq!(
            read(dir.path(), PERMISSIONS_FILE)["devices"],
            json!({"kept": ["player"]}),
            "a device no longer paired is dropped"
        );
        let paired = store.insert_new("gone", "Gone", "ios").unwrap().unwrap();
        assert_eq!(paired.grant(), Grant::Everything, "a new pairing");
        assert!(store.remove("kept").unwrap());
        assert_eq!(read(dir.path(), PERMISSIONS_FILE)["devices"], json!({}));
        let again = store.upsert("kept", "Kept", "android", false).unwrap();
        assert_eq!(again.grant(), Grant::Everything);
    }

    #[test]
    fn revokes_while_stopped() {
        let dir = tempfile::tempdir().unwrap();
        let store = Store::open(dir.path()).unwrap();
        store.upsert("a", "A", "android", false).unwrap();
        store.upsert("b", "B", "subsonic", false).unwrap();
        drop(store);
        revoke_stored(dir.path(), "a").unwrap();
        let left: Vec<String> = stored_devices(dir.path())
            .unwrap()
            .into_iter()
            .map(|record| record.device_id)
            .collect();
        assert_eq!(left, vec!["b".to_owned()]);
    }
}
