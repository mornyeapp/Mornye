//! Physical/converted path identities shared with Dart's path_match_keys.dart.
//! Opaque SAF document identities decode once and preserve case and extension.
use base64::{Engine, engine::general_purpose::URL_SAFE};
use std::collections::{BTreeSet, VecDeque};
use url::Url;

const ALIASES: &[&str] = &[
    "/storage/emulated/0",
    "/storage/emulated/legacy",
    "/storage/self/primary",
    "/sdcard",
    "/mnt/sdcard",
];
const EXTERNAL_STORAGE: &str = "com.android.externalstorage.documents";
const EXTENSIONS: &[&str] = &[
    ".flac", ".m4a", ".mp3", ".opus", ".ogg", ".wav", ".aiff", ".aif", ".aac",
];

/// Dart's `String.trim` set: Unicode White_Space plus the U+FEFF BOM.
pub(crate) fn dart_whitespace(ch: char) -> bool {
    ch.is_whitespace() || ch == '\u{feff}'
}

pub(crate) fn dart_trim(value: &str) -> &str {
    value.trim_matches(dart_whitespace)
}

/// Dart applies Unicode simple casing, without multi-character expansions or
/// the final-sigma context rules of Rust's full string lowercase operation.
pub(crate) fn dart_lower(value: &str) -> String {
    value
        .chars()
        .map(|ch| ch.to_lowercase().next().unwrap_or(ch))
        .collect()
}

pub(crate) fn dart_upper(value: &str) -> String {
    value
        .chars()
        .map(|ch| {
            let mut upper = ch.to_uppercase();
            let first = upper.next().unwrap_or(ch);
            if upper.next().is_some() { ch } else { first }
        })
        .collect()
}

pub(crate) fn regex_whitespace(ch: char) -> bool {
    matches!(ch,'\u{0009}'..='\u{000d}'|'\u{0020}'|'\u{00a0}'|'\u{1680}'|'\u{2000}'..='\u{200a}'|'\u{2028}'|'\u{2029}'|'\u{202f}'|'\u{205f}'|'\u{3000}'|'\u{feff}')
}

fn decode(value: &str) -> Option<String> {
    let bytes = value.as_bytes();
    let mut decoded = Vec::with_capacity(bytes.len());
    let mut index = 0;
    while index < bytes.len() {
        if bytes[index] == b'%' {
            let high = (*bytes.get(index + 1)? as char).to_digit(16)?;
            let low = (*bytes.get(index + 2)? as char).to_digit(16)?;
            decoded.push((high * 16 + low) as u8);
            index += 3;
        } else {
            decoded.push(bytes[index]);
            index += 1;
        }
    }
    String::from_utf8(decoded).ok()
}

fn dart_uri(value: &str) -> Result<Url, url::ParseError> {
    // Uri.parse escapes stray '%' before pathSegments decodes them. Keeping
    // them unescaped would lose opaque document identities with literal '%'.
    let mut sanitized = String::with_capacity(value.len());
    let bytes = value.as_bytes();
    for (index, ch) in value.char_indices() {
        if ch == '%'
            && !(bytes.get(index + 1).is_some_and(u8::is_ascii_hexdigit)
                && bytes.get(index + 2).is_some_and(u8::is_ascii_hexdigit))
        {
            sanitized.push_str("%25");
        } else {
            sanitized.push(ch);
        }
    }
    Url::parse(&sanitized)
}

fn segments(uri: &Url) -> Option<Vec<String>> {
    uri.path_segments()?.map(decode).collect()
}

fn storage_file(volume: &str, name: &str) -> Option<String> {
    if name.is_empty() {
        return None;
    }
    if volume.eq_ignore_ascii_case("primary") {
        return Some(format!("{}/{name}", ALIASES[0]));
    }
    let (left, right) = volume.split_once('-')?;
    (left.len() == 4
        && right.len() == 4
        && left
            .bytes()
            .chain(right.bytes())
            .all(|b| b.is_ascii_hexdigit()))
    .then(|| format!("/storage/{}/{name}", volume.to_ascii_uppercase()))
}

fn document_keys(uri: &Url) -> Option<(String, String)> {
    if uri.scheme() != "content" {
        return None;
    }
    let authority = &uri[url::Position::BeforeUsername..url::Position::AfterPort];
    if authority.is_empty() {
        return None;
    }
    let parts = segments(uri)?;
    let direct = parts.len() == 2 && parts[0] == "document";
    let tree =
        parts.len() == 4 && parts[0] == "tree" && !parts[1].is_empty() && parts[2] == "document";
    let id = parts.last()?;
    if !(direct || tree) || id.is_empty() {
        return None;
    }
    let document = format!(
        "saf-document:{}:{id}",
        URL_SAFE.encode(dart_lower(authority))
    );
    let file = if authority.eq_ignore_ascii_case(EXTERNAL_STORAGE)
        && let Some((volume, name)) = id.split_once(':')
        && let Some(file) = storage_file(volume, name)
    {
        file
    } else {
        document.clone()
    };
    Some((document, file))
}

// Only use the original path. Recursively decoded, lowercased and extensionless
// search keys can refer to other physical files.
fn android_file(path: &str, keys: &mut BTreeSet<String>) -> Option<String> {
    if path.starts_with("content://") {
        let uri = dart_uri(path).ok()?;
        let (document, file) = document_keys(&uri)?;
        keys.insert(document);
        return uri.fragment().is_none().then_some(file);
    }
    let local;
    let path = if path.starts_with("file:///") {
        let uri = dart_uri(path).ok()?;
        if uri.query().is_some()
            || uri.fragment().is_some()
            || uri.path().to_ascii_lowercase().contains("%2f")
        {
            return None;
        }
        local = decode(uri.path())?;
        &local
    } else {
        path
    };
    for prefix in ALIASES {
        if let Some(name) = path
            .strip_prefix(prefix)
            .and_then(|value| value.strip_prefix('/'))
        {
            return storage_file("primary", name);
        }
    }
    let (volume, name) = path.strip_prefix("/storage/")?.split_once('/')?;
    if volume.eq_ignore_ascii_case("primary") {
        return None;
    }
    storage_file(volume, name)
}

fn storage_documents(uri: &Url) -> Vec<String> {
    if uri.scheme() != "content"
        || !uri
            .host_str()
            .is_some_and(|host| host.eq_ignore_ascii_case(EXTERNAL_STORAGE))
    {
        return Vec::new();
    }
    let Some(parts) = segments(uri) else {
        return Vec::new();
    };
    let index = parts
        .iter()
        .rposition(|s| s == "document")
        .or_else(|| parts.iter().rposition(|s| s == "tree"));
    let Some(index) = index else {
        return Vec::new();
    };
    if index + 1 >= parts.len() {
        return Vec::new();
    }
    let Some(relative) = primary_storage_name(&parts[index + 1..].join("/")) else {
        return Vec::new();
    };
    ALIASES
        .iter()
        .map(|prefix| {
            if relative.is_empty() {
                (*prefix).into()
            } else {
                format!("{prefix}/{relative}")
            }
        })
        .collect()
}

/// Where a document of the shared storage lies in it; None for other volumes.
fn primary_storage_name(id: &str) -> Option<String> {
    let id = decode(id).unwrap_or_else(|| id.to_owned());
    let (volume, relative) = id.split_once(':')?;
    (volume.to_lowercase() == "primary").then(|| {
        relative
            .replace('\\', "/")
            .trim_start_matches('/')
            .to_owned()
    })
}

fn android_aliases(value: &str) -> Vec<String> {
    let normalized = value.replace('\\', "/");
    let lower = dart_lower(&normalized);
    for prefix in ALIASES {
        if lower == *prefix || lower.starts_with(&format!("{prefix}/")) {
            let suffix = &normalized[prefix.len()..];
            return ALIASES
                .iter()
                .map(|alias| format!("{alias}{suffix}"))
                .collect();
        }
    }
    Vec::new()
}

fn uri_text(uri: &Url) -> String {
    // Dart canonicalizes percent escape hex and decodes unreserved ASCII in
    // Uri.parse. url::Url keeps original percent escapes for custom schemes.
    let mut uri = Url::parse(&uri.as_str().replace('\\', "/")).unwrap_or_else(|_| uri.clone());
    if let Some(host) = uri.host_str().map(dart_lower) {
        let _ = uri.set_host(Some(&host));
    }
    let bytes = uri.as_str().as_bytes();
    let mut output = String::with_capacity(bytes.len());
    let mut index = 0;
    while index < bytes.len() {
        if bytes[index] == b'%'
            && index + 2 < bytes.len()
            && let (Some(high), Some(low)) = (
                (bytes[index + 1] as char).to_digit(16),
                (bytes[index + 2] as char).to_digit(16),
            )
        {
            let value = (high * 16 + low) as u8;
            if value.is_ascii_alphanumeric() || b"-._~".contains(&value) {
                output.push(value as char);
            } else {
                output.push_str(&format!("%{value:02X}"));
            }
            index += 3;
        } else {
            let tail = &uri.as_str()[index..];
            let ch = tail.chars().next().expect("URI character");
            output.push(ch);
            index += ch.len_utf8();
        }
    }
    output
}

/// Dart's `withoutWindowsVerbatimPrefix`: `\\?\C:\a` → `C:\a` and
/// `\\?\UNC\server\a` → `\\server\a`, in either separator.
fn without_windows_verbatim_prefix(path: &str) -> Option<String> {
    let bytes = path.as_bytes();
    if path.chars().count() < 6 {
        return None;
    }
    let separator = bytes[0];
    if (separator != b'\\' && separator != b'/')
        || bytes[1] != separator
        || bytes[2] != b'?'
        || bytes[3] != separator
    {
        return None;
    }
    let rest = &path[4..];
    let rest_bytes = rest.as_bytes();
    if rest.chars().count() > 4
        && rest_bytes[..3].eq_ignore_ascii_case(b"UNC")
        && rest_bytes[3] == separator
    {
        let separator = separator as char;
        return Some(format!("{separator}{separator}{}", &rest[4..]));
    }
    (rest_bytes[0].is_ascii_alphabetic() && rest_bytes[1] == b':').then(|| rest.to_owned())
}

pub(crate) fn build(path: &str, android: bool) -> Result<BTreeSet<String>, String> {
    let path = dart_trim(path);
    let cleaned = path.strip_prefix("EXISTS:").map(dart_trim).unwrap_or(path);
    if cleaned.is_empty() {
        return Ok(BTreeSet::new());
    }
    let mut keys = BTreeSet::new();
    let mut visited = BTreeSet::new();
    let mut pending = VecDeque::from([cleaned.to_string()]);
    if let Some(path) = mornye_core::windows_path_identity::identity(cleaned) {
        keys.insert(format!("windows-file:{path}"));
        pending.push_back(path);
    }
    let physical_file = android_file(cleaned, &mut keys);
    while let Some(value) = pending.pop_front() {
        let trimmed = dart_trim(&value);
        if trimmed.is_empty() || !visited.insert(trimmed.to_string()) {
            continue;
        }
        // A malicious string can recursively expose many percent-encoded
        // variants. The existing cache is bounded; keep the native walk bounded.
        if visited.len() > 1024 {
            return Err("Too many Library path aliases".into());
        }
        keys.insert(trimmed.to_string());
        keys.insert(dart_lower(trimmed));
        if trimmed.contains('\\') {
            pending.push_back(trimmed.replace('\\', "/"));
        }
        if let Some(plain) = without_windows_verbatim_prefix(trimmed) {
            pending.push_back(plain);
        }
        if trimmed.contains('%')
            && let Some(decoded) = decode(trimmed)
            && decoded != trimmed
        {
            pending.push_back(decoded);
        }
        if let Ok(uri) = dart_uri(trimmed) {
            // replace(query:null, fragment:null) in Dart retains existing fields.
            // Preserve that behavior; clearing them would change path identity.
            // WHATWG normalizes file://localhost to an empty host. Dart keeps
            // that authority and refuses toFilePath on Unix, so do not invent
            // a local filesystem alias for it.
            let localhost = trimmed
                .get(..16)
                .is_some_and(|v| v.eq_ignore_ascii_case("file://localhost"))
                && (trimmed.len() == 16
                    || trimmed
                        .get(16..17)
                        .is_some_and(|v| ["/", "?", "#"].contains(&v)));
            let text = if localhost {
                let alternate = format!("nativefile{}", &trimmed[4..]);
                let mut uri = dart_uri(&alternate).map_err(|e| e.to_string())?;
                if uri.path().is_empty() {
                    uri.set_path("/");
                }
                uri_text(&uri).replacen("nativefile:", "file:", 1)
            } else {
                uri_text(&uri)
            };
            keys.insert(text.clone());
            keys.insert(dart_lower(&text));
            if uri.scheme() == "file"
                && !localhost
                && uri.query().is_none()
                && uri.fragment().is_none()
                && let Ok(file) = uri.to_file_path()
            {
                pending.push_back(file.to_string_lossy().into_owned());
            }
            pending.extend(storage_documents(&uri));
        } else if trimmed.starts_with('/')
            && let Ok(uri) = Url::from_file_path(trimmed)
        {
            let text = uri_text(&uri);
            keys.insert(text.clone());
            keys.insert(dart_lower(&text));
        }
        if android {
            pending.extend(android_aliases(trimmed));
        }
    }
    if cleaned.starts_with("network://") {
        return Ok(keys);
    }
    let extensionless = keys
        .iter()
        .filter_map(|key| {
            if key.starts_with("windows-file:") {
                return None;
            }
            let lower = dart_lower(key);
            EXTENSIONS
                .iter()
                .find(|extension| lower.ends_with(**extension))
                .map(|extension| key[..key.len() - extension.len()].to_string())
                .filter(|stripped| !stripped.is_empty())
        })
        .collect::<Vec<_>>();
    keys.extend(extensionless);
    if let Some(file) = physical_file {
        keys.insert(format!("android-file:{file}"));
    }
    Ok(keys)
}

/// Dart's `buildStoredPathKeys`: the keys an index has to hold. Whoever has
/// one of those left out also has the key kept in its place.
pub(crate) fn stored(path: &str, android: bool) -> Result<BTreeSet<String>, String> {
    let keys = build(path, android)?;
    // The tracks of a CUE sheet share its document: only their URI differs.
    let is_virtual = path.contains('#');
    Ok(keys
        .iter()
        .filter(|key| !implied_by_other(key, &keys, android, is_virtual))
        .cloned()
        .collect())
}

fn implied_by_other(key: &str, keys: &BTreeSet<String>, android: bool, is_virtual: bool) -> bool {
    let has_lower = |path: String| keys.contains(&dart_lower(&path));
    if key.starts_with('/') {
        return android
            && ALIASES[1..].iter().any(|alias| {
                key.strip_prefix(alias).is_some_and(|name| {
                    name.starts_with('/') && keys.contains(&format!("{}{name}", ALIASES[0]))
                })
            });
    }
    if key.starts_with("file:///") {
        return !key.contains(['?', '#'])
            && !key.to_ascii_lowercase().contains("%2f")
            && decode(&key["file://".len()..]).is_some_and(has_lower);
    }
    if is_virtual {
        return false;
    }
    let document = format!("saf-document:{}:", URL_SAFE.encode(EXTERNAL_STORAGE));
    if let Some(name) = key.strip_prefix(&document).and_then(primary_storage_name) {
        return has_lower(format!("{}/{name}", ALIASES[0]));
    }
    key.starts_with("content://")
        && dart_uri(key)
            .ok()
            .and_then(|uri| storage_documents(&uri).into_iter().next())
            .is_some_and(has_lower)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn stored_keys_answer_every_lookup_of_all_keys() {
        const DOCUMENTS: &str = "content://com.android.externalstorage.documents";
        let mut paths = Vec::new();
        for (name, escaped) in [
            ("Music/Album/01 Song.flac", "Music%2FAlbum%2F01%20Song.flac"),
            ("Music/Album/01 song.opus", "Music%2FAlbum%2F01%20song.opus"),
            ("Music/ALBUM/ÉTÉ.mp3", "Music%2FALBUM%2F%C3%89T%C3%89.mp3"),
            ("Music/album/été.mp3", "Music%2Falbum%2F%C3%A9t%C3%A9.mp3"),
            ("Music/A%20B.mp3", "Music%2FA%2520B.mp3"),
            ("Music/A B.mp3", "Music%2FA%20B.mp3"),
            ("Music/100%.flac", "Music%2F100%25.flac"),
            ("Music/.hidden/a+b.ogg", "Music%2F.hidden%2Fa%2Bb.ogg"),
        ] {
            for root in ALIASES
                .iter()
                .chain(&["/storage/ABCD-1234", "/Volumes/Disk"])
            {
                paths.push(format!("{root}/{name}"));
                paths.push(
                    Url::from_file_path(format!("{root}/{name}"))
                        .unwrap()
                        .into(),
                );
            }
            for id in ["primary", "ABCD-1234"] {
                paths.push(format!("{DOCUMENTS}/document/{id}%3A{escaped}"));
                paths.push(format!("{DOCUMENTS}/document/{id}%3A{escaped}#track01"));
                paths.push(format!(
                    "{DOCUMENTS}/tree/{id}%3AMusic/document/{id}%3A{escaped}"
                ));
            }
            paths.push(format!(
                "content://org.example/document/account%3A{escaped}"
            ));
            paths.push(format!("network://server/{name}"));
            paths.push(format!(r"\\?\C:\{}", name.replace('/', r"\")));
            paths.push(format!(r"C:\{}", name.replace('/', r"\")));
        }
        for android in [true, false] {
            let all = paths.iter().map(|path| build(path, android).unwrap());
            let all = all.collect::<Vec<_>>();
            let kept = paths.iter().map(|path| stored(path, android).unwrap());
            let kept = kept.collect::<Vec<_>>();
            for x in 0..paths.len() {
                assert!(kept[x].is_subset(&all[x]));
                for y in 0..paths.len() {
                    let same = !all[x].is_disjoint(&all[y]);
                    let pair = (&paths[x], &paths[y]);
                    assert_eq!(!kept[x].is_disjoint(&all[y]), same, "lookup {pair:?}");
                    assert_eq!(!kept[x].is_disjoint(&kept[y]), same, "join {pair:?}");
                }
            }
        }
        let song = format!("{DOCUMENTS}/tree/primary%3AMusic/document/primary%3AMusic%2FA.flac");
        assert_eq!(
            stored(&song, true).unwrap().into_iter().collect::<Vec<_>>(),
            [
                "/storage/emulated/0/Music/A",
                "/storage/emulated/0/Music/A.flac",
                "/storage/emulated/0/music/a",
                "/storage/emulated/0/music/a.flac",
                "android-file:/storage/emulated/0/Music/A.flac",
            ]
        );
    }
    #[test]
    fn windows_physical_keys_keep_extensions() {
        let plain = build(r"C:\Music\song.flac", false).unwrap();
        let extended = build(r"\\?\C:\Music\song.flac", false).unwrap();
        assert!(plain.contains("windows-file:C:/Music/song.flac"));
        assert!(extended.contains("windows-file:C:/Music/song.flac"));
        assert!(!extended.contains("windows-file:C:/Music/song"));
    }
    #[test]
    fn android_file_identity_keeps_only_an_exact_original_file() {
        let primary = "android-file:/storage/emulated/0/Music/Album/777.mp3";
        for path in [
            "content://com.android.externalstorage.documents/tree/primary%3AMusic/document/primary%3AMusic%2FAlbum%2F777.mp3",
            "content://com.android.externalstorage.documents/document/primary%3AMusic%2FAlbum%2F777.mp3",
            "/sdcard/Music/Album/777.mp3",
            "/storage/emulated/0/Music/Album/777.mp3",
            "file:///storage/self/primary/Music/Album/%3777.mp3",
        ] {
            let keys = build(path, true).unwrap();
            assert_eq!(
                keys.iter()
                    .filter(|key| key.starts_with("android-file:"))
                    .map(String::as_str)
                    .collect::<Vec<_>>(),
                [primary]
            );
        }
        for path in [
            "/storage/abcd-1234/Music/Album/777.mp3",
            "content://com.android.externalstorage.documents/document/ABCD-1234%3AMusic%2FAlbum%2F777.mp3",
        ] {
            let keys = build(path, true).unwrap();
            assert!(keys.contains("android-file:/storage/ABCD-1234/Music/Album/777.mp3"));
            assert!(!keys.contains(primary));
        }
        let cue = build("content://nas.provider/document/song.cue#track1", true).unwrap();
        assert!(!cue.iter().any(|key| key.starts_with("android-file:")));
    }
    #[test]
    fn saf_document_aliases_keep_opaque_case_and_escape_identity() {
        let direct = build("content://nas.provider/document/Ab%252FC.flac", false).unwrap();
        let tree = build(
            "content://nas.provider/tree/root/document/Ab%252FC.flac",
            false,
        )
        .unwrap();
        let expected = format!(
            "saf-document:{}:Ab%2FC.flac",
            URL_SAFE.encode("nas.provider")
        );
        assert!(direct.contains(&expected));
        assert!(tree.contains(&expected));
        assert!(direct.contains(&format!("android-file:{expected}")));
        assert!(tree.contains(&format!("android-file:{expected}")));
        assert!(!direct.contains(&expected.replace("Ab%2FC", "ab%2fc")));
    }
    #[test]
    fn android_storage_and_converted_paths_share_keys() {
        let direct = build("/sdcard/Music/Café.flac", true).unwrap();
        let converted = build("/storage/emulated/0/Music/Café.opus", true).unwrap();
        let saf = build("content://com.android.externalstorage.documents/tree/primary%3AMusic/document/primary%3AMusic%2FCaf%C3%A9.flac",true).unwrap();
        assert!(
            direct
                .intersection(&converted)
                .any(|key| key == "/storage/emulated/0/Music/Café")
        );
        assert!(
            direct
                .intersection(&saf)
                .any(|key| key == "/storage/emulated/0/Music/Café.flac")
        );
    }
    #[test]
    fn windows_verbatim_paths_share_keys_with_plain_paths() {
        let plain = build(r"C:\Music\Song.flac", false).unwrap();
        let verbatim = build(r"\\?\C:\Music\Song.flac", false).unwrap();
        assert!(verbatim.contains(r"C:\Music\Song.flac"));
        assert!(verbatim.contains("c:/music/song.flac"));
        assert!(plain.is_subset(&verbatim));
        let unc = build(r"\\?\UNC\server\share\Song.flac", false).unwrap();
        assert!(unc.contains(r"\\server\share\Song.flac"));
        assert!(unc.contains("//server/share/song.flac"));
        assert_eq!(
            without_windows_verbatim_prefix(r"\\?\Volume{0}\Song.flac"),
            None
        );
        assert_eq!(
            without_windows_verbatim_prefix("//?/D:/Song.flac").as_deref(),
            Some("D:/Song.flac")
        );
    }

    fn previous_lyrics_whitespace(c: char) -> bool {
        matches!(
            c,
            '\t' | '\n'
                | '\u{000b}'
                | '\u{000c}'
                | '\r'
                | ' '
                | '\u{0085}'
                | '\u{00a0}'
                | '\u{1680}'
                | '\u{2028}'
                | '\u{2029}'
                | '\u{202f}'
                | '\u{205f}'
                | '\u{3000}'
                | '\u{feff}'
        ) || ('\u{2000}'..='\u{200a}').contains(&c)
    }

    #[test]
    fn dart_whitespace_equals_previous_lyrics_set_for_every_scalar() {
        for c in (0..=char::MAX as u32).filter_map(char::from_u32) {
            assert_eq!(dart_whitespace(c), previous_lyrics_whitespace(c), "{c:?}");
        }
        for (input, expected) in [
            ("", ""),
            ("\u{feff}", ""),
            ("\u{feff} a b \u{3000}", "a b"),
            ("\u{0085}x\u{200a}", "x"),
            ("\u{200b}x\u{200b}", "\u{200b}x\u{200b}"),
            ("\u{180e}x", "\u{180e}x"),
            (
                "\t\n\u{000b}\u{000c}\r Caf\u{00e9} \u{1f3b5}\u{00a0}",
                "Caf\u{00e9} \u{1f3b5}",
            ),
        ] {
            assert_eq!(dart_trim(input), expected, "{input:?}");
            assert_eq!(
                dart_trim(input),
                input.trim_matches(previous_lyrics_whitespace),
                "{input:?}"
            );
        }
    }
}
