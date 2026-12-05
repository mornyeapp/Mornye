//! Keeps the Telegram login on disk without SQLite.
//!
//! Only what keeps the user signed in is saved: the home datacenter and the
//! datacenter options with their authorization keys. The peer cache and update
//! state stay in memory, because the sync only talks to "Saved Messages".
//!
//! The file holds an authorization key, which is as good as a password for the
//! account, so it is written with owner-only permissions where the platform
//! supports them. Apps should also keep it in their private data directory.

use std::collections::HashMap;
use std::io;
use std::path::{Path, PathBuf};
use std::sync::Mutex;

use grammers_session::storages::MemorySession;
use grammers_session::types::{DcOption, PeerId, PeerInfo, UpdateState, UpdatesState};
use grammers_session::{BoxFuture, Session, SessionData};
use serde::{Deserialize, Serialize};

#[derive(Default, Serialize, Deserialize)]
struct Saved {
    home_dc: Option<i32>,
    dc_options: HashMap<i32, DcOption>,
}

pub struct FileSession {
    path: PathBuf,
    saved: Mutex<Saved>,
    memory: MemorySession,
}

#[derive(Debug)]
pub struct FileSessionError(String);

impl std::fmt::Display for FileSessionError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(&self.0)
    }
}
impl std::error::Error for FileSessionError {}

fn err(e: impl std::fmt::Display) -> FileSessionError {
    FileSessionError(e.to_string())
}

impl FileSession {
    /// Loads `path` if it exists. A missing or unreadable file starts a new
    /// login rather than failing, since the user can simply sign in again.
    pub fn open(path: &Path) -> Self {
        let saved: Saved = std::fs::read(path)
            .ok()
            .and_then(|bytes| serde_json::from_slice(&bytes).ok())
            .unwrap_or_default();
        let mut data = SessionData::default();
        if let Some(dc) = saved.home_dc {
            data.home_dc = dc;
        }
        data.dc_options.extend(saved.dc_options.clone());
        Self { path: path.to_path_buf(), saved: Mutex::new(saved), memory: MemorySession::from(data) }
    }

    fn persist(&self) -> Result<(), FileSessionError> {
        let json = serde_json::to_vec(&*self.saved.lock().map_err(err)?).map_err(err)?;
        write_private(&self.path, &json).map_err(err)
    }
}

/// Atomic replace, so a crash never leaves half a key on disk.
fn write_private(path: &Path, bytes: &[u8]) -> io::Result<()> {
    if let Some(dir) = path.parent() {
        std::fs::create_dir_all(dir)?;
    }
    let tmp = path.with_extension("tmp");
    #[cfg(unix)]
    {
        use std::io::Write;
        use std::os::unix::fs::OpenOptionsExt;
        let mut file = std::fs::OpenOptions::new().write(true).create(true).truncate(true).mode(0o600).open(&tmp)?;
        file.write_all(bytes)?;
        file.sync_all()?;
    }
    #[cfg(not(unix))]
    std::fs::write(&tmp, bytes)?;
    std::fs::rename(&tmp, path)
}

impl Session for FileSession {
    type Error = FileSessionError;

    fn home_dc_id(&self) -> Result<i32, Self::Error> {
        self.memory.home_dc_id().map_err(err)
    }

    fn set_home_dc_id(&self, dc_id: i32) -> BoxFuture<'_, Result<(), Self::Error>> {
        Box::pin(async move {
            self.memory.set_home_dc_id(dc_id).await.map_err(err)?;
            self.saved.lock().map_err(err)?.home_dc = Some(dc_id);
            self.persist()
        })
    }

    fn dc_option(&self, dc_id: i32) -> Result<Option<DcOption>, Self::Error> {
        self.memory.dc_option(dc_id).map_err(err)
    }

    fn set_dc_option(&self, dc_option: &DcOption) -> BoxFuture<'_, Result<(), Self::Error>> {
        let dc_option = dc_option.clone();
        Box::pin(async move {
            self.memory.set_dc_option(&dc_option).await.map_err(err)?;
            self.saved.lock().map_err(err)?.dc_options.insert(dc_option.id, dc_option);
            self.persist()
        })
    }

    fn peer(&self, peer: PeerId) -> BoxFuture<'_, Result<Option<PeerInfo>, Self::Error>> {
        Box::pin(async move { self.memory.peer(peer).await.map_err(err) })
    }

    fn cache_peer(&self, peer: PeerInfo) -> BoxFuture<'_, Result<(), Self::Error>> {
        Box::pin(async move { self.memory.cache_peer(peer).await.map_err(err) })
    }

    fn updates_state(&self) -> BoxFuture<'_, Result<UpdatesState, Self::Error>> {
        Box::pin(async move { self.memory.updates_state().await.map_err(err) })
    }

    fn set_update_state(&self, update: UpdateState) -> BoxFuture<'_, Result<(), Self::Error>> {
        Box::pin(async move { self.memory.set_update_state(update).await.map_err(err) })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn login_keys_survive_a_restart_and_the_file_is_private() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("nested/tg.session");
        let first = FileSession::open(&path);
        let mut option = first.dc_option(2).unwrap().expect("dc 2 is built in");
        option.auth_key = Some([7u8; 256]);
        first.set_dc_option(&option).await.unwrap();
        first.set_home_dc_id(2).await.unwrap();

        let second = FileSession::open(&path);
        assert_eq!(second.home_dc_id().unwrap(), 2);
        assert_eq!(second.dc_option(2).unwrap().unwrap().auth_key, Some([7u8; 256]));
        #[cfg(unix)]
        {
            use std::os::unix::fs::PermissionsExt;
            assert_eq!(std::fs::metadata(&path).unwrap().permissions().mode() & 0o077, 0);
        }
    }

    #[test]
    fn a_corrupt_file_means_signed_out_not_a_crash() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("tg.session");
        std::fs::write(&path, b"not json").unwrap();
        assert!(FileSession::open(&path).home_dc_id().is_ok());
    }
}
