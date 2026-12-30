//! Recording metadata and formatting used by the native MusicBrainz getters.

mod case_data;
mod casing;

use crate::json::lenient_deserialize;
use crate::matching::lowercase;
use std::collections::BTreeSet;

#[derive(Clone, Debug, Default)]
pub struct Tag {
    pub count: isize,
    pub name: String,
}
lenient_deserialize!(Tag { "count" => count, "name" => name, });

#[derive(Clone, Debug, Default)]
pub struct ArtistCredit {
    pub name: String,
    pub joinphrase: String,
}
lenient_deserialize!(ArtistCredit { "name" => name, "joinphrase" => joinphrase, });

#[derive(Clone, Debug, Default)]
pub struct Release {
    pub title: String,
    pub artist_credit: Option<Vec<ArtistCredit>>,
}
lenient_deserialize!(Release { "title" => title, "artist-credit" => artist_credit, });

#[derive(Clone, Debug, Default)]
pub struct Recording {
    pub tags: Option<Vec<Tag>>,
    pub releases: Option<Vec<Release>>,
}
lenient_deserialize!(Recording { "tags" => tags, "releases" => releases, });

#[derive(Clone, Debug, Default)]
pub struct Response {
    pub recordings: Option<Vec<Recording>>,
}
lenient_deserialize!(Response { "recordings" => recordings, });

pub fn genre(tags: &[Tag]) -> String {
    let mut seen = BTreeSet::new();
    let mut max_count = -1;
    let mut best = String::new();
    for tag in tags {
        let name = tag.name.trim();
        if name.is_empty() || !seen.insert(lowercase(name)) {
            continue;
        }
        if tag.count > max_count {
            max_count = tag.count;
            best = casing::title(name);
        }
    }
    best
}

pub fn artist_credit(credits: &[ArtistCredit]) -> String {
    let mut output = String::new();
    for credit in credits {
        let name = credit.name.trim();
        if !name.is_empty() {
            output.push_str(name);
            output.push_str(&credit.joinphrase);
        }
    }
    output.trim().into()
}

/// The artist of the release named `album_name`, else of the first release
/// that is no compilation: "Various Artists" fits only the album itself.
fn album_artist<'a>(releases: impl Iterator<Item = &'a Release>, album_name: &str) -> String {
    let album = lowercase(album_name.trim());
    let mut other = String::new();
    for release in releases {
        let artist = artist_credit(release.artist_credit.as_deref().unwrap_or_default());
        if artist.is_empty() {
            continue;
        }
        if !album.is_empty() && lowercase(release.title.trim()) == album {
            return artist;
        }
        if other.is_empty() && !artist.eq_ignore_ascii_case("various artists") {
            other = artist;
        }
    }
    other
}

impl Response {
    pub fn genre(&self, isrc: &str) -> Result<String, String> {
        let first = self
            .recordings
            .as_deref()
            .unwrap_or_default()
            .first()
            .ok_or_else(|| format!("no recordings found for ISRC: {isrc}"))?;
        let value = genre(first.tags.as_deref().unwrap_or_default());
        if value.is_empty() {
            Err(format!("no MusicBrainz genre tags found for ISRC: {isrc}"))
        } else {
            Ok(value)
        }
    }

    pub fn album_artist(&self, isrc: &str, album: &str) -> Result<String, String> {
        let releases = self
            .recordings
            .iter()
            .flatten()
            .flat_map(|recording| recording.releases.iter().flatten());
        let artist = album_artist(releases, album);
        if artist.is_empty() {
            Err(format!(
                "no MusicBrainz album artist found for ISRC: {isrc}"
            ))
        } else {
            Ok(artist)
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_compilation_does_not_lend_its_artist_to_another_album() {
        let release = |title: &str, artist: &str| Release {
            title: title.into(),
            artist_credit: Some(vec![ArtistCredit {
                name: artist.into(),
                joinphrase: String::new(),
            }]),
        };
        let recording = |releases| Recording {
            tags: None,
            releases: Some(releases),
        };
        let response = Response {
            recordings: Some(vec![
                recording(vec![
                    release("Best of Summer", "Various Artists"),
                    release("Single", "Solo Artist"),
                ]),
                recording(vec![release("Album", "Example Band")]),
            ]),
        };
        let artist = |album| response.album_artist("ISRC", album).unwrap();
        assert_eq!(artist("album"), "Example Band");
        assert_eq!(artist("Unknown"), "Solo Artist");
        assert_eq!(artist("Best of Summer"), "Various Artists");
        let compilation = Response {
            recordings: Some(vec![recording(vec![release("Mix", "Various Artists")])]),
        };
        assert!(compilation.album_artist("ISRC", "Unknown").is_err());
    }
}
