use super::StagedFile;
use cap_std::fs::{Dir, MetadataExt, OpenOptions, OpenOptionsExt};
use rustix::io::Errno;
use std::ffi::OsStr;
use std::io::{self, Read, Seek, Write};

pub(super) fn publish_new(
    stage: &mut StagedFile,
    check: &dyn Fn() -> Result<(), String>,
) -> io::Result<()> {
    publish_new_with(stage, check, |parent, name, target| {
        rustix::fs::renameat_with(
            parent,
            name,
            parent,
            target,
            rustix::fs::RenameFlags::NOREPLACE,
        )
    })
}

fn publish_new_with(
    stage: &mut StagedFile,
    check: &dyn Fn() -> Result<(), String>,
    rename: impl FnOnce(&Dir, &str, &OsStr) -> Result<(), Errno>,
) -> io::Result<()> {
    match rename(&stage.parent, &stage.name, &stage.target) {
        Ok(()) => Ok(()),
        Err(error)
            if [Errno::INVAL, Errno::NOSYS, Errno::OPNOTSUPP, Errno::NOTSUP].contains(&error) =>
        {
            // Some mounted filesystems cannot rename with NOREPLACE. Linking
            // the completed stage is also atomic and refuses an existing name.
            if let Err(error) = stage
                .parent
                .hard_link(&stage.name, &stage.parent, &stage.target)
            {
                let unsupported = [Errno::NOTSUP, Errno::OPNOTSUPP, Errno::PERM, Errno::NOSYS];
                if !unsupported
                    .iter()
                    .any(|code| Some(code.raw_os_error()) == error.raw_os_error())
                {
                    return Err(error);
                }
                copy_new(stage, check)?;
            }
            // Publication has succeeded. A cleanup failure must not turn a
            // completed download into a failure or remove the published file.
            let _ = stage.parent.remove_file(&stage.name);
            Ok(())
        }
        Err(error) => Err(error.into()),
    }
}

// FAT and exFAT can lack both operations. An exclusive create reserves the
// final name even when another download is trying to publish it.
fn copy_new(stage: &mut StagedFile, check: &dyn Fn() -> Result<(), String>) -> io::Result<()> {
    stage.file.rewind()?;
    let mut target = stage.parent.open_with(
        &stage.target,
        OpenOptions::new()
            .write(true)
            .create_new(true)
            .mode(stage.file.metadata()?.mode() & 0o666),
    )?;
    let result = (|| {
        let mut buffer = [0; 64 * 1024];
        loop {
            check().map_err(io::Error::other)?;
            let count = stage.file.read(&mut buffer)?;
            if count == 0 {
                return target.sync_all();
            }
            target.write_all(&buffer[..count])?;
        }
    })();
    if result.is_err()
        && let (Ok(created), Ok(current)) = (
            target.metadata(),
            stage.parent.symlink_metadata(&stage.target),
        )
        && created.dev() == current.dev()
        && created.ino() == current.ino()
    {
        let _ = stage.parent.remove_file(&stage.target);
    }
    result
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::files::FileRegistry;
    use cap_std::fs::MetadataExt;
    use std::io::Write;
    use std::os::unix::fs::symlink;
    use std::sync::Arc;

    #[test]
    fn unsupported_exclusive_rename_publishes_complete_audio_without_copying() {
        for error in [Errno::INVAL, Errno::NOSYS, Errno::OPNOTSUPP, Errno::NOTSUP] {
            let root = tempfile::tempdir().unwrap();
            let files = Arc::new(FileRegistry::default())
                .extension(root.path())
                .unwrap();
            let path = files.resolve("音乐 album/Björk 🎵.opus").unwrap();
            let mut stage = path.stage().unwrap();
            stage.file.write_all(b"complete audio").unwrap();
            stage.file.sync_all().unwrap();
            let original = stage.file.metadata().unwrap();
            let staging_path = path.absolute.parent().unwrap().join(&stage.name);

            publish_new_with(&mut stage, &|| Ok(()), |_, _, _| Err(error)).unwrap();
            drop(stage);

            assert_eq!(std::fs::read(&path.absolute).unwrap(), b"complete audio");
            let published = path.metadata().unwrap();
            assert_eq!(original.dev(), published.dev());
            assert_eq!(original.ino(), published.ino());
            assert!(!staging_path.exists());
            assert_eq!(
                std::fs::read_dir(path.absolute.parent().unwrap())
                    .unwrap()
                    .count(),
                1
            );
        }
    }

    #[test]
    fn fallback_preserves_destinations_created_during_exclusive_rename() {
        for kind in ["file", "directory", "symlink", "dangling symlink"] {
            let root = tempfile::tempdir().unwrap();
            let files = Arc::new(FileRegistry::default())
                .extension(root.path())
                .unwrap();
            let path = files.resolve("track.flac").unwrap();
            let mut stage = path.stage().unwrap();
            stage.file.write_all(b"new audio").unwrap();
            std::fs::write(root.path().join("existing.flac"), b"existing audio").unwrap();
            let error = publish_new_with(&mut stage, &|| Ok(()), |_, _, _| {
                match kind {
                    "file" => std::fs::write(&path.absolute, b"other publisher").unwrap(),
                    "directory" => std::fs::create_dir(&path.absolute).unwrap(),
                    "symlink" => symlink("existing.flac", &path.absolute).unwrap(),
                    _ => symlink("missing.flac", &path.absolute).unwrap(),
                }
                Err(Errno::INVAL)
            })
            .unwrap_err();
            assert_eq!(error.kind(), io::ErrorKind::AlreadyExists, "{kind}");
            drop(stage);

            match kind {
                "file" => assert_eq!(std::fs::read(&path.absolute).unwrap(), b"other publisher"),
                "directory" => assert!(path.absolute.is_dir()),
                "symlink" => assert_eq!(
                    std::fs::read_link(&path.absolute).unwrap(),
                    std::path::Path::new("existing.flac")
                ),
                _ => assert_eq!(
                    std::fs::read_link(&path.absolute).unwrap(),
                    std::path::Path::new("missing.flac")
                ),
            }
            assert_eq!(
                std::fs::read(root.path().join("existing.flac")).unwrap(),
                b"existing audio"
            );
            assert_eq!(std::fs::read_dir(root.path()).unwrap().count(), 2);
        }
    }

    #[test]
    fn publication_does_not_hide_other_rename_errors() {
        for error in [Errno::ACCESS, Errno::IO, Errno::NOSPC, Errno::EXIST] {
            let root = tempfile::tempdir().unwrap();
            let files = Arc::new(FileRegistry::default())
                .extension(root.path())
                .unwrap();
            let path = files.resolve("track.flac").unwrap();
            let mut stage = path.stage().unwrap();
            let actual =
                publish_new_with(&mut stage, &|| Ok(()), |_, _, _| Err(error)).unwrap_err();
            assert_eq!(actual.raw_os_error(), Some(error.raw_os_error()));
            drop(stage);
            assert!(!path.absolute.exists());
            assert_eq!(std::fs::read_dir(root.path()).unwrap().count(), 0);
        }
    }

    #[test]
    fn fallback_uses_the_open_parent_after_its_directory_is_renamed() {
        let root = tempfile::tempdir().unwrap();
        let files = Arc::new(FileRegistry::default())
            .extension(root.path())
            .unwrap();
        let path = files.resolve("album/track.flac").unwrap();
        let mut stage = path.stage().unwrap();
        stage.file.write_all(b"complete audio").unwrap();
        std::fs::rename(root.path().join("album"), root.path().join("moved")).unwrap();
        std::fs::create_dir(root.path().join("album")).unwrap();

        publish_new_with(&mut stage, &|| Ok(()), |_, _, _| Err(Errno::INVAL)).unwrap();
        drop(stage);

        assert_eq!(
            std::fs::read(root.path().join("moved/track.flac")).unwrap(),
            b"complete audio"
        );
        assert_eq!(
            std::fs::read_dir(root.path().join("moved"))
                .unwrap()
                .count(),
            1
        );
        assert_eq!(
            std::fs::read_dir(root.path().join("album"))
                .unwrap()
                .count(),
            0
        );
    }

    #[test]
    fn no_link_copy_preserves_collisions_and_cleans_cancelled_output() {
        let root = tempfile::tempdir().unwrap();
        let files = Arc::new(FileRegistry::default())
            .extension(root.path())
            .unwrap();
        let path = files.resolve("Album/track.flac").unwrap();
        let mut stage = path.stage().unwrap();
        stage.file.write_all(b"complete audio").unwrap();
        let cancel_after_write = || {
            if path.metadata().unwrap().len() > 0 {
                return Err("cancelled".into());
            }
            Ok(())
        };
        assert!(copy_new(&mut stage, &cancel_after_write).is_err());
        assert!(!path.absolute.exists());
        copy_new(&mut stage, &|| Ok(())).unwrap();
        stage.file.write_all(b"second").unwrap();
        assert_eq!(
            copy_new(&mut stage, &|| Ok(())).unwrap_err().kind(),
            io::ErrorKind::AlreadyExists
        );
        assert_eq!(std::fs::read(&path.absolute).unwrap(), b"complete audio");
    }
}
