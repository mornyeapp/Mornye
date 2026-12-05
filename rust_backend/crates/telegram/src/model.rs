use std::path::{Component, Path, PathBuf};

use serde::{Deserialize, Serialize};

pub const AUDIO_EXTENSIONS: &[&str] = &[
    "mp3", "flac", "m4a", "aac", "ogg", "oga", "opus", "wav", "wma", "aif", "aiff", "alac", "ape",
    "wv", "m4b",
];

/// Marks a caption as written by this feature, so unrelated messages in the
/// chat are ignored.
pub const CAPTION_TAG: &str = "#mornyesync";

/// Telegram accepts documents up to 2 GB for regular accounts.
pub const MAX_FILE_BYTES: u64 = 2_000_000_000;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TrackMeta {
    pub v: u32,
    /// Path relative to the music root, always with `/` separators.
    pub path: String,
    pub size: u64,
    /// Lowercase hex SHA-256 of the file content.
    pub sha256: String,
}

impl TrackMeta {
    pub fn caption(&self) -> String {
        let json = serde_json::to_string(self).expect("TrackMeta always serialises");
        format!("{CAPTION_TAG}\n{json}")
    }

    pub fn from_caption(text: &str) -> Option<Self> {
        let rest = text.trim_start().strip_prefix(CAPTION_TAG)?;
        let meta: Self = serde_json::from_str(rest.trim()).ok()?;
        (meta.v == 1 && meta.sha256.len() == 64).then_some(meta)
    }
}

#[derive(Debug, Clone)]
pub struct LocalTrack {
    pub abs: PathBuf,
    pub meta: TrackMeta,
}

#[derive(Debug, Clone)]
pub struct RemoteTrack {
    /// Telegram message id inside the sync chat.
    pub id: i32,
    pub meta: TrackMeta,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SyncMode {
    /// Send new local files to Telegram, never write locally.
    Upload,
    /// Fetch files missing locally, never send.
    Download,
    Both,
}

/// Turns a recorded path into a path under `root`, or `None` if it could
/// escape it. The caption comes from a remote chat, so it is untrusted.
pub fn safe_join(root: &Path, recorded: &str) -> Option<PathBuf> {
    if recorded.is_empty() || recorded.contains('\0') || recorded.contains(':') {
        return None;
    }
    let normalised = recorded.replace('\\', "/");
    let mut out = root.to_path_buf();
    for part in normalised.split('/') {
        if part.is_empty() {
            return None;
        }
        match Path::new(part).components().next() {
            Some(Component::Normal(_)) => out.push(part),
            _ => return None,
        }
    }
    Some(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn caption_round_trips() {
        let meta = TrackMeta { v: 1, path: "A/B/01.flac".into(), size: 5, sha256: "a".repeat(64) };
        assert_eq!(TrackMeta::from_caption(&meta.caption()), Some(meta));
    }

    #[test]
    fn foreign_captions_are_ignored() {
        assert_eq!(TrackMeta::from_caption("holiday photo"), None);
        assert_eq!(TrackMeta::from_caption("#mornyesync\n{not json"), None);
    }

    #[test]
    fn unsafe_paths_are_rejected() {
        let root = Path::new("/music");
        for bad in ["../x", "a/../../x", "/etc/passwd", "C:/x", "a//b", "", "a/./b", "\\\\srv\\x"] {
            assert!(safe_join(root, bad).is_none(), "{bad}");
        }
        assert_eq!(safe_join(root, "A\\B/c.mp3"), Some(PathBuf::from("/music/A/B/c.mp3")));
    }
}
