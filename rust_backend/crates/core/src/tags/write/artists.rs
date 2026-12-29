use super::Fields;
use crate::matching::lowercase;
use regex::Regex;
use std::borrow::Cow;
use std::collections::BTreeSet;
use std::sync::LazyLock;

pub(super) fn primary_artist_mode(mode: &str) -> bool {
    mode.trim().eq_ignore_ascii_case("primary")
}

/// Group names that hold a separator, kept whole when a credit names one
/// completely. Flat provider credits have no artist IDs. Keep in sync with
/// artist_utils.dart and NativeFinalizationPolicy.kt.
const ARTIST_GROUP_NAMES: &[&str] = &[
    "Above & Beyond",
    "Belle & Sebastian",
    "Blood, Sweat & Tears",
    "Brooks & Dunn",
    "Chase & Status",
    "Crosby, Stills & Nash",
    "Crosby, Stills, Nash & Young",
    "Daryl Hall & John Oates",
    "Earth, Wind & Fire",
    "Echo & the Bunnymen",
    "Emerson, Lake & Palmer",
    "Hall & Oates",
    "Iron & Wine",
    "Kool & the Gang",
    "Mumford & Sons",
    "Peter, Paul and Mary",
    "Peter, Paul & Mary",
    "Sam & Dave",
    "Simon & Garfunkel",
    "Sly & the Family Stone",
    "Tyler, the Creator",
];

/// Same separators as artist_utils.dart and NativeFinalizationPolicy.kt.
static SEPARATOR: LazyLock<Regex> = LazyLock::new(|| {
    Regex::new(
        r"(?i)\s*[,;\x00]\s*|\s+&\s+|\s+x\s+|\s+(?:feat(?:uring|ured|ure)?|ft|with)\.?(?:\s+|$)",
    )
    .unwrap()
});

fn artist_credits(value: &str) -> Vec<String> {
    static GROUPS: LazyLock<(BTreeSet<String>, usize)> = LazyLock::new(|| {
        let keys = ARTIST_GROUP_NAMES
            .iter()
            .map(|name| lowercase(name))
            .collect();
        let parts = ARTIST_GROUP_NAMES
            .iter()
            .map(|name| SEPARATOR.split(name).count())
            .max()
            .unwrap_or(1);
        (keys, parts)
    });
    let (groups, max_parts) = &*GROUPS;
    let value = value.trim();
    // (start, end, separator after) of each part between separators.
    let mut parts = Vec::new();
    let mut start = 0;
    for separator in SEPARATOR.find_iter(value) {
        parts.push((start, separator.start(), separator.as_str().trim()));
        start = separator.end();
    }
    parts.push((start, value.len(), ""));
    let part = |index: usize| lowercase(value[parts[index].0..parts[index].1].trim());

    let mut credits = Vec::new();
    let mut i = 0;
    while i < parts.len() {
        let mut last = i;
        if matches!(parts[i].2, "," | "&") {
            let mut key = part(i);
            let mut j = i + 1;
            while j < parts.len() && j - i < *max_parts && matches!(parts[j - 1].2, "," | "&") {
                key.push_str(if parts[j - 1].2 == "," { ", " } else { " & " });
                key.push_str(&part(j));
                if groups.contains(&key) {
                    last = j;
                }
                j += 1;
            }
        }
        let credit = value[parts[i].0..parts[last].1].trim();
        if !credit.is_empty() {
            credits.push(credit.to_owned());
        }
        i = last + 1;
    }
    credits
}

pub(super) fn primary_artist(value: &str) -> String {
    artist_credits(value)
        .into_iter()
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

/// Individual credits, preserving group names that contain separators.
pub fn split_artists(value: &str) -> Vec<String> {
    let value = value.trim();
    if value.is_empty() {
        return Vec::new();
    }
    let mut seen = BTreeSet::new();
    let mut result: Vec<String> = artist_credits(value)
        .into_iter()
        .filter(|part| seen.insert(lowercase(part)))
        .collect();
    if result.is_empty() {
        result.push(value.into());
    }
    result
}
