use std::fs::{self, File};
use std::io::{self, Read};
use std::path::Path;

use sha2::{Digest, Sha256};

use crate::model::{AUDIO_EXTENSIONS, LocalTrack, TrackMeta};

pub fn sha256_file(path: &Path) -> io::Result<String> {
    let mut file = File::open(path)?;
    let mut hasher = Sha256::new();
    let mut buf = vec![0u8; 1 << 20];
    loop {
        let n = file.read(&mut buf)?;
        if n == 0 {
            break;
        }
        hasher.update(&buf[..n]);
    }
    Ok(hasher.finalize().iter().map(|b| format!("{b:02x}")).collect())
}

fn is_audio(path: &Path) -> bool {
    path.extension()
        .and_then(|e| e.to_str())
        .is_some_and(|e| AUDIO_EXTENSIONS.contains(&e.to_ascii_lowercase().as_str()))
}

/// Lists audio files under `root`. Symlinks are not followed, so a link
/// cannot pull in files from outside the library.
pub fn scan_dir(root: &Path) -> io::Result<Vec<LocalTrack>> {
    let mut found = Vec::new();
    let mut stack = vec![root.to_path_buf()];
    while let Some(dir) = stack.pop() {
        for entry in fs::read_dir(&dir)? {
            let entry = entry?;
            let kind = entry.file_type()?;
            let path = entry.path();
            if kind.is_dir() {
                stack.push(path);
            } else if kind.is_file() && is_audio(&path) {
                let rel = path.strip_prefix(root).expect("entry is under root");
                let rel = rel
                    .components()
                    .map(|c| c.as_os_str().to_string_lossy().into_owned())
                    .collect::<Vec<_>>()
                    .join("/");
                let size = entry.metadata()?.len();
                let sha256 = sha256_file(&path)?;
                found.push(LocalTrack { abs: path, meta: TrackMeta { v: 1, path: rel, size, sha256 } });
            }
        }
    }
    found.sort_by(|a, b| a.meta.path.cmp(&b.meta.path));
    Ok(found)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn finds_audio_only_with_relative_paths() {
        let dir = tempfile::tempdir().unwrap();
        fs::create_dir_all(dir.path().join("Artist/Album")).unwrap();
        fs::write(dir.path().join("Artist/Album/01.MP3"), b"abc").unwrap();
        fs::write(dir.path().join("Artist/cover.jpg"), b"img").unwrap();
        let tracks = scan_dir(dir.path()).unwrap();
        assert_eq!(tracks.len(), 1);
        assert_eq!(tracks[0].meta.path, "Artist/Album/01.MP3");
        assert_eq!(tracks[0].meta.size, 3);
        assert_eq!(
            tracks[0].meta.sha256,
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        );
    }
}
