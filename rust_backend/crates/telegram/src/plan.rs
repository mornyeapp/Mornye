use std::collections::HashSet;

use crate::model::{LocalTrack, RemoteTrack, SyncMode};

#[derive(Debug, Default)]
pub struct Plan {
    pub uploads: Vec<LocalTrack>,
    pub downloads: Vec<RemoteTrack>,
}

/// Files are matched by content hash, not by name, so a renamed or moved file
/// is not sent or fetched again.
pub fn plan(local: &[LocalTrack], remote: &[RemoteTrack], mode: SyncMode) -> Plan {
    let mut plan = Plan::default();
    if mode != SyncMode::Download {
        let remote_hashes: HashSet<&str> = remote.iter().map(|r| r.meta.sha256.as_str()).collect();
        let mut queued = HashSet::new();
        for track in local {
            let hash = track.meta.sha256.as_str();
            if !remote_hashes.contains(hash) && queued.insert(hash) {
                plan.uploads.push(track.clone());
            }
        }
    }
    if mode != SyncMode::Upload {
        let local_hashes: HashSet<&str> = local.iter().map(|l| l.meta.sha256.as_str()).collect();
        let mut queued = HashSet::new();
        for track in remote {
            let hash = track.meta.sha256.as_str();
            if !local_hashes.contains(hash) && queued.insert(hash) {
                plan.downloads.push(track.clone());
            }
        }
    }
    plan
}

#[cfg(test)]
mod tests {
    use std::path::PathBuf;

    use super::*;
    use crate::model::TrackMeta;

    fn meta(path: &str, hash: char) -> TrackMeta {
        TrackMeta { v: 1, path: path.into(), size: 1, sha256: hash.to_string().repeat(64) }
    }
    fn local(path: &str, hash: char) -> LocalTrack {
        LocalTrack { abs: PathBuf::from(path), meta: meta(path, hash) }
    }
    fn remote(id: i32, path: &str, hash: char) -> RemoteTrack {
        RemoteTrack { id, meta: meta(path, hash) }
    }

    #[test]
    fn both_directions_skip_matching_content() {
        let l = [local("a.mp3", 'a'), local("moved/b.mp3", 'b'), local("c.mp3", 'c')];
        let r = [remote(1, "a.mp3", 'a'), remote(2, "b.mp3", 'b'), remote(3, "d.mp3", 'd')];
        let p = plan(&l, &r, SyncMode::Both);
        assert_eq!(p.uploads.iter().map(|t| t.meta.path.as_str()).collect::<Vec<_>>(), ["c.mp3"]);
        assert_eq!(p.downloads.iter().map(|t| t.id).collect::<Vec<_>>(), [3]);
    }

    #[test]
    fn modes_limit_direction_and_duplicates_collapse() {
        let l = [local("x.mp3", 'a'), local("y.mp3", 'a')];
        let r = [remote(1, "p.mp3", 'b'), remote(2, "q.mp3", 'b')];
        let up = plan(&l, &r, SyncMode::Upload);
        assert_eq!((up.uploads.len(), up.downloads.len()), (1, 0));
        let down = plan(&l, &r, SyncMode::Download);
        assert_eq!((down.uploads.len(), down.downloads.len()), (0, 1));
    }
}
