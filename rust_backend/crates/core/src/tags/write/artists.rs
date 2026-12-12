use super::Fields;
use crate::matching::lowercase;
use regex::Regex;
use std::borrow::Cow;
use std::collections::BTreeSet;
use std::sync::LazyLock;

pub(super) fn primary_artist_mode(mode: &str) -> bool {
    mode.trim().eq_ignore_ascii_case("primary")
}

fn artist_credits(value: &str) -> impl Iterator<Item = String> + '_ {
    static SEPARATOR: LazyLock<Regex> = LazyLock::new(|| {
        Regex::new(r"(?i)\s*[,;]\s*|\s+x\s+|\s+(?:feat(?:uring|ured|ure)?|ft|with)\.?(?:\s+|$)")
            .unwrap()
    });
    static AMPERSAND: LazyLock<Regex> = LazyLock::new(|| Regex::new(r"\s+&\s+").unwrap());
    SEPARATOR
        .split(value.trim())
        .map(str::trim)
        .filter(|part| !part.is_empty())
        .flat_map(|credit| {
            let mut parts = AMPERSAND.split(credit).peekable();
            std::iter::from_fn(move || {
                let first = parts.next()?;
                if let Some(second) = parts.peek() {
                    // Flat provider credits have no artist IDs. Match whole
                    // names as in artist_utils.dart and NativeFinalizationPolicy.
                    let pair = format!("{first} & {second}");
                    if pair.eq_ignore_ascii_case("Above & Beyond")
                        || pair.eq_ignore_ascii_case("Simon & Garfunkel")
                    {
                        parts.next();
                        return Some(pair);
                    }
                }
                Some(first.to_owned())
            })
        })
}

pub(super) fn primary_artist(value: &str) -> String {
    artist_credits(value)
        .next()
        .unwrap_or_else(|| value.trim().to_owned())
}

/// Applies the "primary" artist tag mode to editor fields before any format
/// writer runs, so ID3, MP4, APE, RIFF and Vorbis all store the same name.
pub(super) fn artist_mode_fields(fields: &Fields) -> Cow<'_, Fields> {
    let primary = fields
        .get("artist_tag_mode")
        .is_some_and(|mode| primary_artist_mode(mode));
    if !primary
        && ["artist", "album_artist", "composer", "genre"]
            .iter()
            .all(|key| tag_separator(fields, key).is_empty())
    {
        return Cow::Borrowed(fields);
    }
    let mut fields = fields.clone();
    for key in ["artist", "album_artist", "composer", "genre"] {
        let separator = tag_separator(&fields, key).to_owned();
        if let Some(value) = fields.get_mut(key) {
            if primary && matches!(key, "artist" | "album_artist") && !value.trim().is_empty() {
                *value = primary_artist(value);
            }
            *value = super::super::format_metadata_tag_value(value, &separator);
        }
    }
    Cow::Owned(fields)
}

pub(super) fn tag_separator<'a>(fields: &'a Fields, key: &str) -> &'a str {
    let key = match key {
        "ARTIST" | "artist" => "artist_separator",
        "ALBUMARTIST" | "album_artist" => "album_artist_separator",
        "COMPOSER" | "composer" => "composer_separator",
        "GENRE" | "genre" => "genre_separator",
        _ => return "",
    };
    fields
        .get(key)
        .filter(|value| super::super::separators::valid_separator(value))
        .map(String::as_str)
        .unwrap_or_default()
}

pub(super) fn split_artists(value: &str) -> Vec<String> {
    let value = value.trim();
    if value.is_empty() {
        return Vec::new();
    }
    let mut seen = BTreeSet::new();
    let mut result: Vec<String> = artist_credits(value)
        .filter(|part| seen.insert(lowercase(part)))
        .collect();
    if result.is_empty() {
        result.push(value.into());
    }
    result
}
