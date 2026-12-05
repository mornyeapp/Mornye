use std::path::{Path, PathBuf};

use crate::error::Error;
use crate::model::{MAX_FILE_BYTES, RemoteTrack, SyncMode, safe_join};
use crate::plan::plan;
use crate::remote::Remote;
use crate::scan::{scan_dir, sha256_file};

#[derive(Debug, Clone)]
pub enum Event {
    Scanned { local: usize, remote: usize },
    /// What this pass is about to do, so a UI can show "3 of 40".
    Planned { uploads: usize, downloads: usize },
    Uploaded(String),
    Downloaded(String),
    Failed { path: String, reason: String },
}

#[derive(Debug, Default)]
pub struct Report {
    pub uploaded: usize,
    pub downloaded: usize,
    pub failed: usize,
    pub cancelled: bool,
}

/// Picks `name (2).ext`, `name (3).ext` … when the recorded path is taken by
/// a different file, so a sync never overwrites local music.
fn free_path(wanted: PathBuf) -> PathBuf {
    if !wanted.exists() {
        return wanted;
    }
    let stem = wanted.file_stem().map(|s| s.to_string_lossy().into_owned()).unwrap_or_default();
    let ext = wanted.extension().map(|e| format!(".{}", e.to_string_lossy())).unwrap_or_default();
    (2..)
        .map(|n| wanted.with_file_name(format!("{stem} ({n}){ext}")))
        .find(|p| !p.exists())
        .expect("an unused name exists")
}

async fn fetch<R: Remote>(remote: &R, root: &Path, track: &RemoteTrack) -> Result<(), Error> {
    let wanted = safe_join(root, &track.meta.path)
        .ok_or_else(|| Error::UnsafePath(track.meta.path.clone()))?;
    if let Some(parent) = wanted.parent() {
        tokio::fs::create_dir_all(parent).await?;
    }
    let dest = free_path(wanted);
    let part = dest.with_extension("part");
    let result = async {
        remote.download(track, &part).await?;
        let expected = track.meta.sha256.clone();
        let check = part.clone();
        let actual = tokio::task::spawn_blocking(move || sha256_file(&check))
            .await
            .map_err(|e| Error::Telegram(e.to_string()))??;
        if actual != expected {
            return Err(Error::Integrity(track.meta.path.clone()));
        }
        tokio::fs::rename(&part, &dest).await?;
        Ok(())
    }
    .await;
    if result.is_err() {
        let _ = tokio::fs::remove_file(&part).await;
    }
    result
}

/// Runs one sync pass. A failing file is reported and skipped; the rest of the
/// pass continues, and a later pass retries it.
pub async fn sync<R: Remote>(
    remote: &R,
    root: &Path,
    mode: SyncMode,
    on_event: impl FnMut(Event) + Send,
) -> Result<Report, Error> {
    sync_cancellable(remote, root, mode, on_event, || false).await
}

/// Like [`sync`], and stops before the next file once `cancelled` returns true.
pub async fn sync_cancellable<R: Remote>(
    remote: &R,
    root: &Path,
    mode: SyncMode,
    mut on_event: impl FnMut(Event) + Send,
    cancelled: impl Fn() -> bool + Send,
) -> Result<Report, Error> {
    let scan_root = root.to_path_buf();
    let local = tokio::task::spawn_blocking(move || scan_dir(&scan_root))
        .await
        .map_err(|e| Error::Telegram(e.to_string()))??;
    let listed = remote.list().await?;
    on_event(Event::Scanned { local: local.len(), remote: listed.len() });

    let plan = plan(&local, &listed, mode);
    on_event(Event::Planned { uploads: plan.uploads.len(), downloads: plan.downloads.len() });
    let mut report = Report::default();

    for track in &plan.uploads {
        if cancelled() {
            report.cancelled = true;
            return Ok(report);
        }
        let path = track.meta.path.clone();
        let outcome = if track.meta.size > MAX_FILE_BYTES {
            Err(Error::TooLarge(path.clone()))
        } else {
            remote.upload(track).await.map(|_| ())
        };
        match outcome {
            Ok(()) => {
                report.uploaded += 1;
                on_event(Event::Uploaded(path));
            }
            Err(e) => {
                report.failed += 1;
                on_event(Event::Failed { path, reason: e.to_string() });
            }
        }
    }
    for track in &plan.downloads {
        if cancelled() {
            report.cancelled = true;
            return Ok(report);
        }
        let path = track.meta.path.clone();
        match fetch(remote, root, track).await {
            Ok(()) => {
                report.downloaded += 1;
                on_event(Event::Downloaded(path));
            }
            Err(e) => {
                report.failed += 1;
                on_event(Event::Failed { path, reason: e.to_string() });
            }
        }
    }
    Ok(report)
}

#[cfg(test)]
mod tests {
    use std::sync::Mutex;

    use super::*;
    use crate::model::{LocalTrack, TrackMeta};

    /// A chat held in memory: message id → (meta, bytes).
    #[derive(Default)]
    struct Fake(Mutex<Vec<(i32, TrackMeta, Vec<u8>)>>);

    impl Remote for Fake {
        async fn list(&self) -> Result<Vec<RemoteTrack>, Error> {
            Ok(self.0.lock().unwrap().iter().map(|(id, m, _)| RemoteTrack { id: *id, meta: m.clone() }).collect())
        }
        async fn upload(&self, t: &LocalTrack) -> Result<RemoteTrack, Error> {
            let bytes = std::fs::read(&t.abs)?;
            let mut chat = self.0.lock().unwrap();
            let id = chat.len() as i32 + 1;
            chat.push((id, t.meta.clone(), bytes));
            Ok(RemoteTrack { id, meta: t.meta.clone() })
        }
        async fn download(&self, t: &RemoteTrack, dest: &Path) -> Result<(), Error> {
            let chat = self.0.lock().unwrap();
            let (_, _, bytes) = chat.iter().find(|(id, ..)| *id == t.id).unwrap();
            std::fs::write(dest, bytes)?;
            Ok(())
        }
    }

    #[tokio::test]
    async fn phone_uploads_and_tablet_restores_the_same_tree() {
        let chat = Fake::default();
        let phone = tempfile::tempdir().unwrap();
        std::fs::create_dir_all(phone.path().join("Artist/Album")).unwrap();
        std::fs::write(phone.path().join("Artist/Album/01.flac"), b"one").unwrap();
        std::fs::write(phone.path().join("two.mp3"), b"two").unwrap();

        let up = sync(&chat, phone.path(), SyncMode::Both, |_| {}).await.unwrap();
        assert_eq!((up.uploaded, up.downloaded, up.failed), (2, 0, 0));

        let tablet = tempfile::tempdir().unwrap();
        let down = sync(&chat, tablet.path(), SyncMode::Both, |_| {}).await.unwrap();
        assert_eq!((down.uploaded, down.downloaded, down.failed), (0, 2, 0));
        assert_eq!(std::fs::read(tablet.path().join("Artist/Album/01.flac")).unwrap(), b"one");

        let again = sync(&chat, tablet.path(), SyncMode::Both, |_| {}).await.unwrap();
        assert_eq!((again.uploaded, again.downloaded), (0, 0));
    }

    #[tokio::test]
    async fn corrupt_and_malicious_entries_are_rejected_without_writing() {
        let chat = Fake::default();
        let good = TrackMeta { v: 1, path: "a.mp3".into(), size: 1, sha256: "0".repeat(64) };
        let evil = TrackMeta { v: 1, path: "../escape.mp3".into(), size: 1, sha256: "1".repeat(64) };
        chat.0.lock().unwrap().push((1, good, b"x".to_vec()));
        chat.0.lock().unwrap().push((2, evil, b"x".to_vec()));
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path().join("music");
        std::fs::create_dir(&root).unwrap();

        let mut failures = Vec::new();
        let report = sync(&chat, &root, SyncMode::Download, |e| {
            if let Event::Failed { path, .. } = e {
                failures.push(path);
            }
        })
        .await
        .unwrap();
        assert_eq!((report.downloaded, report.failed), (0, 2));
        assert!(!dir.path().join("escape.mp3").exists());
        assert!(!root.join("a.mp3").exists() && !root.join("a.part").exists());
    }

    #[tokio::test]
    async fn a_taken_name_gets_a_numbered_copy_instead_of_being_overwritten() {
        let chat = Fake::default();
        let bytes = b"remote".to_vec();
        let sha = {
            let d = tempfile::tempdir().unwrap();
            std::fs::write(d.path().join("t.mp3"), &bytes).unwrap();
            sha256_file(&d.path().join("t.mp3")).unwrap()
        };
        chat.0.lock().unwrap().push((1, TrackMeta { v: 1, path: "s.mp3".into(), size: 6, sha256: sha }, bytes));
        let dir = tempfile::tempdir().unwrap();
        std::fs::write(dir.path().join("s.mp3"), b"mine").unwrap();
        let r = sync(&chat, dir.path(), SyncMode::Download, |_| {}).await.unwrap();
        assert_eq!(r.downloaded, 1);
        assert_eq!(std::fs::read(dir.path().join("s.mp3")).unwrap(), b"mine");
        assert_eq!(std::fs::read(dir.path().join("s (2).mp3")).unwrap(), b"remote");
    }
}
