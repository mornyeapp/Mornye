//! Keep one immutable IPADIC mapping per process. The ZIP is part of the
//! signed backend, so a cache miss never needs network access.
use lindera_segmenter::{dictionary::load_fs_dictionary, mode::Mode, segmenter::Segmenter};
use sha2::{Digest, Sha256};
use std::{
    fs::{self, File},
    io::{self, Cursor},
    path::Path,
    sync::{Arc, Mutex},
};
use zip::ZipArchive;

const ARCHIVE: &[u8] = include_bytes!("../../data/ipadic.zip");
static READER: Mutex<Option<Arc<Segmenter>>> = Mutex::new(None);

/// Drop the cache's reference. Active jobs keep their mappings until they finish.
pub fn release_reader() {
    if let Ok(mut reader) = READER.lock() {
        *reader = None;
    }
}

pub(super) fn reader(directory: &str) -> Result<Arc<Segmenter>, String> {
    // Serialize initialization only. A transient I/O error must be retryable.
    let mut reader = READER.lock().map_err(|e| e.to_string())?;
    if let Some(existing) = reader.as_ref() {
        return Ok(Arc::clone(existing));
    }
    let segmenter = Arc::new(open(Path::new(directory)).map_err(|e| e.to_string())?);
    *reader = Some(Arc::clone(&segmenter));
    Ok(segmenter)
}

fn mapped(path: &Path) -> io::Result<Segmenter> {
    let dictionary = load_fs_dictionary(path).map_err(io::Error::other)?;
    Ok(Segmenter::new(Mode::Normal, dictionary, None).keep_whitespace(true))
}

type Archive = ZipArchive<Cursor<&'static [u8]>>;

fn version(archive: &Archive) -> String {
    // The central directory records every filename, size and CRC. Key the
    // cache on that manifest without paging the compressed lexicon into RAM.
    let manifest = &ARCHIVE[archive.central_directory_start() as usize..];
    mornye_core::lower_hex(&Sha256::digest(manifest))
}

fn intact(path: &Path, archive: &Archive) -> io::Result<bool> {
    // Check sizes and changes since extraction without paging in the dictionary.
    let completed = fs::metadata(path.join(".complete"))?.modified()?;
    for i in 0..archive.len() {
        let entry = archive.by_index_data(i)?;
        let file = fs::symlink_metadata(path.join(entry.name()?.as_ref()))?;
        if !file.is_file() || file.len() != entry.size() || file.modified()? > completed {
            return Ok(false);
        }
    }
    Ok(true)
}

fn open(cache: &Path) -> io::Result<Segmenter> {
    if !cache.is_absolute() {
        return Err(io::Error::other(
            "Expected an absolute application cache directory",
        ));
    }
    let root = cache.join("mornye-ipadic");
    fs::create_dir_all(&root)?;
    // Another desktop instance can be starting or updating at the same time.
    let lock = File::options()
        .read(true)
        .write(true)
        .create(true)
        .truncate(false)
        .open(root.join(".lock"))?;
    lock.lock()?;
    let mut archive = ZipArchive::new(Cursor::new(ARCHIVE))?;
    let version = version(&archive);
    let path = root.join(&version);
    if intact(&path, &archive).unwrap_or(false)
        && let Ok(segmenter) = mapped(&path)
    {
        return Ok(segmenter);
    }

    // Extract off to the side, then publish a complete directory. Never
    // truncate an existing file: another process may still have it mapped.
    let staging = tempfile::Builder::new()
        .prefix("extract-")
        .tempdir_in(&root)?;
    archive.extract(staging.path())?;
    File::create(staging.path().join(".complete"))?;
    if path.exists() {
        fs::remove_dir_all(&path)?;
    }
    fs::rename(staging.path(), &path)?;
    let segmenter = mapped(&path)?;
    // Remove only old dictionary versions and abandoned staging directories.
    for entry in fs::read_dir(&root)?.flatten() {
        let name = entry.file_name();
        let name = name.to_string_lossy();
        if name != version
            && (name.starts_with("extract-")
                || (name.len() == 64 && name.bytes().all(|c| c.is_ascii_hexdigit())))
        {
            let _ = fs::remove_dir_all(entry.path());
        }
    }
    Ok(segmenter)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reuses_repairs_and_rebuilds_without_invalidating_a_live_mapping() {
        let dir = tempfile::tempdir().unwrap();
        let root = dir.path().join("mornye-ipadic");
        let path = root.join(version(&ZipArchive::new(Cursor::new(ARCHIVE)).unwrap()));
        let stale = root.join("0".repeat(64));
        fs::create_dir_all(&stale).unwrap();
        let first = open(dir.path()).unwrap();
        assert!(!stale.exists());
        let sentinel = path.join("sentinel");
        File::create(&sentinel).unwrap();
        let second = open(dir.path()).unwrap();
        assert!(sentinel.exists());
        drop(second);
        fs::remove_file(path.join("dict.vals")).unwrap();
        let repaired = open(dir.path()).unwrap();
        assert!(!sentinel.exists());
        // A malformed metadata file should also trigger a fresh extraction.
        fs::remove_file(path.join("metadata.json")).unwrap();
        fs::write(path.join("metadata.json"), b"invalid").unwrap();
        drop(open(dir.path()).unwrap());
        fs::remove_dir_all(&root).unwrap();
        let rebuilt = open(dir.path()).unwrap();
        for reader in [&first, &repaired, &rebuilt] {
            assert_eq!(
                super::super::readings(reader, "学校").unwrap(),
                ["学校", "ガッコウ"]
            );
        }
    }

    #[test]
    fn concurrent_openers_share_a_complete_directory() {
        let dir = tempfile::tempdir().unwrap();
        std::thread::scope(|scope| {
            for _ in 0..3 {
                scope.spawn(|| {
                    let reader = open(dir.path()).unwrap();
                    assert_eq!(
                        super::super::readings(&reader, "一人").unwrap(),
                        ["一人", "ヒトリ"]
                    );
                });
            }
        });
    }
}
