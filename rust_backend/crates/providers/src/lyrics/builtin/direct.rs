//! Built-in lyrics providers that query their services directly (QQ Music, Kugou, Genius).

mod catalog;

use super::*;
use crate::lyrics::http;
use base64::{
    Engine, alphabet,
    engine::general_purpose::{GeneralPurpose, GeneralPurposeConfig},
};
use catalog::Search;
use html5ever::tendril::TendrilSink;
use mornye_core::lyrics::lrc;
use scraper::{Html, HtmlTreeSink, Node};

fn base64_text(text: &str, raw: bool) -> Result<String, LyricsError> {
    // Go accepts nonzero padding bits and ignores CR/LF, but not other spaces.
    let input: Vec<_> = text
        .bytes()
        .filter(|byte| !matches!(byte, b'\r' | b'\n'))
        .collect();
    let padding = if raw {
        base64::engine::DecodePaddingMode::RequireNone
    } else {
        base64::engine::DecodePaddingMode::RequireCanonical
    };
    let engine = GeneralPurpose::new(
        &alphabet::STANDARD,
        GeneralPurposeConfig::new()
            .with_decode_allow_trailing_bits(true)
            .with_decode_padding_mode(padding),
    );
    engine
        .decode(input)
        .map(|bytes| text_from_bytes(&bytes))
        .map_err(|error| LyricsError::Unavailable(format!("invalid base64 lyrics: {error}")))
}

impl BuiltinLyricsClient {
    pub(super) fn direct(
        &self,
        provider: &str,
        request: &SearchRequest,
        check: &Check<'_>,
        retry: bool,
    ) -> Result<LyricsResponse, LyricsError> {
        let search = Search::new(provider, request, retry);
        match provider {
            "qqmusic" => self.qqmusic(&search, check),
            "kugou" => self.kugou(&search, check),
            "genius" => self.genius(&search, check),
            _ => unreachable!(),
        }
    }

    fn direct_json<T: serde::de::DeserializeOwned>(
        &self,
        endpoint: &str,
        params: Params,
        check: &Check<'_>,
    ) -> Result<T, LyricsError> {
        let mut get = Request::new(endpoint);
        get.params = params;
        get.max_bytes = 2 << 20;
        get.unavailable_errors = true;
        if endpoint.starts_with("https://c.y.qq.com/") {
            get.headers
                .insert("Referer".into(), "https://y.qq.com/".into());
            get.headers
                .insert("User-Agent".into(), http::BROWSER_UA.into());
        }
        let response = self.http.get(get, check)?;
        // HTML error pages and truncated JSON do not mean the song is absent.
        http::decode(&response.body, false, check).map_err(|err| match err {
            LyricsError::Other(_) => LyricsError::Unavailable("invalid lyrics response".into()),
            other => other,
        })
    }

    fn qq_suggestions(
        &self,
        query: &str,
        check: &Check<'_>,
    ) -> Result<models::QqSuggestionData, LyricsError> {
        // The desktop search CGI now answers HTTP 500. Search suggestions
        // still list songs, without durations, so the song detail CGI checks
        // the length of the best few title and artist matches.
        let response: models::QqSearch = self.direct_json(
            "https://c.y.qq.com/splcloud/fcgi-bin/smartbox_new.fcg",
            pairs(&[("format", "json"), ("key", query)]),
            check,
        )?;
        if response.code != 0 {
            return Err(LyricsError::Unavailable(format!(
                "QQ Music search returned code {}",
                response.code
            )));
        }
        Ok(response.data)
    }

    fn qqmusic(
        &self,
        search: &Search<'_>,
        check: &Check<'_>,
    ) -> Result<LyricsResponse, LyricsError> {
        let mut alias = None;
        let mut checked = Vec::new();
        let selected = search.find(check, |query| {
            let data = self.qq_suggestions(query, check)?;
            if search.alias_query(query) {
                let mut singers = data.singer.itemlist.unwrap_or_default();
                if singers.len() == 1 {
                    alias = singers
                        .pop()
                        .filter(|s| !s.mid.trim().is_empty() && catalog::east_asian(&s.name));
                }
            }
            let mut songs: Vec<_> = data
                .song
                .itemlist
                .unwrap_or_default()
                .into_iter()
                .filter(|song| !song.mid.trim().is_empty())
                .filter_map(|song| {
                    let mut rank = search.rank(&song.name, &song.singer, 0.0);
                    if rank.is_none() && song.singer.contains('/') {
                        rank = search.rank(&song.name, &song.singer.replace('/', ", "), 0.0);
                    }
                    if rank.is_none()
                        && !alias
                            .as_ref()
                            .is_some_and(|s| song.singer == s.name && search.same_title(&song.name))
                    {
                        return None;
                    }
                    Some((song, rank))
                })
                .collect();
            // Stable for equal scores. Unconfirmed aliases come last.
            songs.sort_by_key(|(_, rank)| std::cmp::Reverse(*rank));
            for (song, rank) in songs {
                if search.request.duration <= 0.0 {
                    return Ok(Some(song));
                }
                if checked.contains(&song.mid) {
                    continue;
                }
                checked.push(song.mid.clone());
                let detail = self.qq_detail(&song.mid, check)?;
                if let Some(singer) = alias.as_ref().filter(|_| rank.is_none()) {
                    if detail
                        .as_ref()
                        .is_some_and(|record| confirmed_alias(search, &song, record, singer))
                    {
                        return Ok(Some(song));
                    }
                } else if detail.is_none_or(|record| {
                    matching::duration_matches(record.interval as f64, search.request.duration)
                }) {
                    return Ok(Some(song));
                }
                if checked.len() == 3 {
                    return Err(LyricsError::NotFound(
                        "no matching recording on QQ Music".into(),
                    ));
                }
            }
            Ok(None)
        })?;
        let params = pairs(&[
            ("format", "json"),
            ("inCharset", "utf8"),
            ("outCharset", "utf-8"),
            ("notice", "0"),
            ("platform", "yqq.json"),
            ("needNewCode", "0"),
            ("songmid", &selected.mid),
            ("songid", &selected.id),
        ]);
        let response: models::QqLyrics = self.direct_json(
            "https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg",
            params,
            check,
        )?;
        if response.code != 0 || response.retcode != 0 {
            return Err(LyricsError::Unavailable(format!(
                "QQ Music lyrics returned code {}",
                response.code
            )));
        }
        let raw = response.lyric.trim();
        if raw.is_empty() {
            return Err(LyricsError::NotFound(
                "QQ Music returned empty lyrics".into(),
            ));
        }
        let text = if raw.starts_with('[') {
            raw.into()
        } else {
            base64_text(raw, false).or_else(|_| base64_text(raw, true))?
        };
        from_text(&text, "QQ Music", "QQ Music Direct")
    }

    fn qq_detail(
        &self,
        mid: &str,
        check: &Check<'_>,
    ) -> Result<Option<models::QqSong>, LyricsError> {
        let response: models::QqSongDetail = self.direct_json(
            "https://c.y.qq.com/v8/fcg-bin/fcg_play_single_song.fcg",
            pairs(&[("format", "json"), ("songmid", mid)]),
            check,
        )?;
        if response.code != 0 {
            return Err(LyricsError::Unavailable(format!(
                "QQ Music details returned code {}",
                response.code
            )));
        }
        Ok(response
            .data
            .unwrap_or_default()
            .into_iter()
            .find(|song| song.mid == mid))
    }

    fn kugou(&self, search: &Search<'_>, check: &Check<'_>) -> Result<LyricsResponse, LyricsError> {
        let rounded = (search.request.duration * 1000.0).round();
        let milliseconds =
            if !rounded.is_finite() || rounded >= -(i64::MIN as f64) || rounded < i64::MIN as f64 {
                i64::MIN
            } else {
                rounded as i64
            };
        let song = search.find(check, |query| {
            let params = pairs(&[
                ("ver", "1"),
                ("man", "yes"),
                ("client", "pc"),
                ("keyword", query),
                ("duration", &milliseconds.to_string()),
                ("hash", ""),
            ]);
            let response: models::KugouSearch =
                self.direct_json("https://lyrics.kugou.com/search", params, check)?;
            if response.status != 200 || (response.errcode != 0 && response.errcode != 200) {
                return Err(LyricsError::Unavailable(
                    if response.errmsg.trim().is_empty() {
                        format!("status {}/error {}", response.status, response.errcode)
                    } else {
                        response.errmsg.trim().into()
                    },
                ));
            }
            Ok(best_kugou(search, response.candidates.unwrap_or_default()))
        })?;
        let params = pairs(&[
            ("ver", "1"),
            ("client", "pc"),
            ("id", &song.id),
            ("accesskey", &song.accesskey),
            ("fmt", "lrc"),
            ("charset", "utf8"),
        ]);
        let response: models::KugouLyrics =
            self.direct_json("https://lyrics.kugou.com/download", params, check)?;
        if response.status != 200 || response.error_code != 0 {
            return Err(LyricsError::Unavailable(
                if response.info.trim().is_empty() {
                    format!("status {}/error {}", response.status, response.error_code)
                } else {
                    response.info.trim().into()
                },
            ));
        }
        from_text(
            &base64_text(&response.content, false)?,
            "Kugou",
            "Kugou Direct",
        )
    }

    fn genius(
        &self,
        search: &Search<'_>,
        check: &Check<'_>,
    ) -> Result<LyricsResponse, LyricsError> {
        let url = search.find(check, |query| {
            let response: models::GeniusSearch = self.direct_json(
                "https://genius.com/api/search/multi",
                pairs(&[("q", query), ("per_page", "5")]),
                check,
            )?;
            let sections = response
                .response
                .sections
                .ok_or_else(|| LyricsError::Unavailable("invalid Genius search response".into()))?;
            let mut best = None;
            let mut best_score = None;
            for section in sections {
                for hit in section.hits.unwrap_or_default() {
                    let song = hit.result;
                    if hit.kind != "song" || !genius_song_url(song.url.trim()) {
                        continue;
                    }
                    let artist = if song.primary_artist_names.trim().is_empty() {
                        &song.artist_names
                    } else {
                        &song.primary_artist_names
                    };
                    let Some(score) = search.rank(&song.title, artist, 0.0) else {
                        continue;
                    };
                    if Some(score) > best_score {
                        best = Some(song.url.trim().to_owned());
                        best_score = Some(score);
                    }
                }
            }
            Ok(best)
        })?;
        let mut get = Request::new(&url);
        get.max_bytes = 8 << 20;
        get.unavailable_errors = true;
        get.headers = pairs(&[
            ("Accept", "text/html,application/xhtml+xml"),
            ("Accept-Language", "en-US,en;q=0.9"),
            ("User-Agent", http::BROWSER_UA),
        ]);
        let text = genius_text(&text_from_bytes(&self.http.get(get, check)?.body), check)?;
        from_text(&text, "Genius", "Genius Direct")
    }
}

// A translated artist name needs stronger evidence than a text match.
// Only accept the very same singer and recording, including its length.
fn confirmed_alias(
    search: &Search<'_>,
    song: &models::QqSuggestion,
    record: &models::QqSong,
    singer: &models::QqSinger,
) -> bool {
    record.mid == song.mid
        && search.same_title(&record.name)
        && record.interval > 0
        && (record.interval as f64 - search.request.duration).abs() <= 2.0
        && record.singer.as_deref().is_some_and(
            |singers| matches!(singers, [s] if s.mid == singer.mid && s.name == singer.name),
        )
}

fn best_kugou(search: &Search<'_>, songs: Vec<models::KugouSong>) -> Option<models::KugouSong> {
    songs
        .into_iter()
        .filter(|song| !song.id.trim().is_empty() && !song.accesskey.trim().is_empty())
        .filter_map(|song| {
            let rank = search.rank(&song.song, &song.singer, song.duration / 1000.0)?;
            Some((rank, song))
        })
        .min_by_key(|(rank, _)| std::cmp::Reverse(*rank))
        .map(|(_, song)| song)
}

fn genius_song_url(value: &str) -> bool {
    url::Url::parse(value).is_ok_and(|url| {
        url.scheme() == "https"
            && matches!(url.host_str(), Some("genius.com" | "www.genius.com"))
            && url.username().is_empty()
            && url.password().is_none()
            && url.port().is_none()
    })
}

pub fn genius_text(text: &str, check: &Check<'_>) -> Result<String, LyricsError> {
    check().map_err(LyricsError::Cancelled)?;
    if text.len() > 8 << 20 {
        return Err(LyricsError::Unavailable(
            "Genius page exceeds input limit".into(),
        ));
    }
    let mut parser =
        html5ever::parse_document(HtmlTreeSink::new(Html::new_document()), Default::default());
    let mut start = 0;
    while start < text.len() {
        check().map_err(LyricsError::Cancelled)?;
        let end = text.floor_char_boundary((start + 4096).min(text.len()));
        parser.process(text[start..end].into());
        start = end;
        if parser.tokenizer.sink.sink.0.borrow().tree.nodes().len() > 100_000 {
            return Err(LyricsError::Unavailable(
                "Genius page exceeds HTML node limit".into(),
            ));
        }
    }
    let html = parser.finish();
    let mut found = false;
    let mut sections = Vec::new();
    let mut total = 0;
    for container in html.tree.root().descendants().filter(|node| {
        node.value().as_element().is_some_and(|element| {
            element.name() == "div" && element.attr("data-lyrics-container") == Some("true")
        })
    }) {
        found = true;
        let mut text = String::new();
        let mut stack = vec![container];
        while let Some(node) = stack.pop() {
            check().map_err(LyricsError::Cancelled)?;
            if node
                .value()
                .as_element()
                .is_some_and(|element| element.attr("data-exclude-from-selection") == Some("true"))
            {
                continue;
            }
            match node.value() {
                Node::Text(value) => text.push_str(&value.text),
                Node::Element(element) if element.name() == "br" => text.push('\n'),
                _ => stack.extend(node.children().rev()),
            }
            if text.len() + total > 8 << 20 {
                return Err(LyricsError::Unavailable(
                    "Genius lyrics exceed output limit".into(),
                ));
            }
        }
        let normalized = text.replace('\u{a0}', " ");
        let normalized = normalized.trim();
        if lrc::has_usable_content(normalized) {
            total += normalized.len() + 1;
            sections.push(normalized.to_owned());
        }
    }
    if !found {
        return Err(LyricsError::NotFound(
            "Genius page has no lyrics container".into(),
        ));
    }
    if sections.is_empty() {
        return Err(LyricsError::NotFound(
            "Genius page returned empty lyrics".into(),
        ));
    }
    Ok(sections.join("\n"))
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::atomic::{AtomicUsize, Ordering};

    #[test]
    fn html_parsing_observes_cancellation_and_bounds_nodes_and_bytes() {
        let checks = AtomicUsize::new(0);
        let html = "<div>Example</div>".repeat(20_000);
        let result = genius_text(&html, &|| {
            if checks.fetch_add(1, Ordering::AcqRel) >= 3 {
                Err("cancel HTML parser".into())
            } else {
                Ok(())
            }
        });
        assert_eq!(
            result,
            Err(LyricsError::Cancelled("cancel HTML parser".into()))
        );
        assert!(matches!(
            genius_text(&" ".repeat((8 << 20) + 1), &|| Ok(())),
            Err(LyricsError::Unavailable(_))
        ));
        assert!(matches!(
            genius_text(&"<i></i>".repeat(100_001), &|| Ok(())),
            Err(LyricsError::Unavailable(_))
        ));
    }

    #[test]
    fn base64_keeps_go_padding_bits_linebreaks_and_raw_fallback() {
        assert_eq!(base64_text("Zh==\r\n", false).unwrap(), "f");
        assert_eq!(base64_text("Zh", true).unwrap(), "f");
        assert!(base64_text("Zh", false).is_err());
        assert!(base64_text("Z h==", false).is_err());
        assert!(base64_text("Zg==", true).is_err());
    }

    #[test]
    fn qq_alias_needs_both_catalog_ids_and_the_recording_length() {
        let request = SearchRequest {
            track: "城市".into(),
            artist: "Band".into(),
            duration: 210.0,
            ..Default::default()
        };
        let search = Search::new("qqmusic", &request, true);
        let results: models::QqSearch = http::decode(
            r#"{"data":{"singer":{"itemlist":[{"mid":"band","name":"樂團"}]},"song":{"itemlist":[{"mid":"song","name":"城市","singer":"樂團"}]}}}"#.as_bytes(),
            false, &|| Ok(()),
        ).unwrap();
        let singer = results.data.singer.itemlist.unwrap().remove(0);
        let song = results.data.song.itemlist.unwrap().remove(0);
        let mut record = models::QqSong {
            mid: song.mid.clone(),
            name: song.name.clone(),
            singer: Some(vec![singer.clone()]),
            interval: 211,
            ..Default::default()
        };
        let matches = |r: &models::QqSong| confirmed_alias(&search, &song, r, &singer);
        assert!(matches(&record));
        record.interval = 219;
        assert!(!matches(&record));
        record.interval = 210;
        record.mid = "alternate".into();
        assert!(!matches(&record));
        record.mid = song.mid.clone();
        record.singer.as_mut().unwrap()[0].mid = "other".into();
        assert!(!matches(&record));
        record.singer = None;
        assert!(!matches(&record));
    }

    #[test]
    fn kugou_skips_unusable_results_and_prefers_the_closest_duet() {
        let request = SearchRequest {
            track: "Song".into(),
            artist: "Main, Guest".into(),
            duration: 210.0,
            ..Default::default()
        };
        let search = Search::new("kugou", &request, true);
        let song = |id: &str, key: &str, singer: &str, duration| models::KugouSong {
            song: "Song".into(),
            id: id.into(),
            accesskey: key.into(),
            singer: singer.into(),
            duration,
        };
        let songs = vec![
            song("invalid", "", "Main、Guest", 210000.0),
            song("", "test", "Main、Guest", 210000.0),
            song("solo", "test", "Main", 210000.0),
            song("edited", "test", "Main、Guest", 218000.0),
            song("first", "test", "Main,Guest", 209999.0),
            song("tied", "test", "Main、Guest", 210001.0),
        ];
        assert_eq!(best_kugou(&search, songs).unwrap().id, "first");
        assert!(best_kugou(&search, vec![song("short", "test", "Main", 90000.0)]).is_none());
    }

    #[test]
    fn genius_reads_only_visible_lyrics_from_its_song_pages() {
        assert!(genius_song_url("https://genius.com/Artist-example-lyrics"));
        assert!(!genius_song_url("https://example.org/lyrics"));
        assert!(!genius_song_url("http://genius.com/lyrics"));
        let html = r#"<p>Header</p><div data-lyrics-container="true">First<br><a>Second</a>
        <span data-exclude-from-selection="true">Aside</span></div>
        <div data-lyrics-container="true">Third</div>"#;
        assert_eq!(
            genius_text(html, &|| Ok(())).unwrap(),
            "First\nSecond\nThird"
        );
        assert!(matches!(
            genius_text("<p>Nothing here</p>", &|| Ok(())),
            Err(LyricsError::NotFound(_))
        ));
    }

    #[test]
    #[ignore = "requires live Kugou access"]
    fn live_kugou_returns_timed_lyrics_for_a_duet() {
        let client = BuiltinLyricsClient::new(&NetworkService::new().unwrap(), "");
        let request = SearchRequest {
            track: "Die With A Smile".into(),
            artist: "Lady Gaga, Bruno Mars".into(),
            duration: 251.0,
            ..Default::default()
        };
        let result = client.fetch("kugou", &request, &|| Ok(())).unwrap();
        assert_eq!(result.source, "Kugou Direct");
        assert!(result.is_synced());
    }

    #[test]
    #[ignore = "requires live Genius access"]
    fn live_genius_finds_a_bilingual_title() {
        let client = BuiltinLyricsClient::new(&NetworkService::new().unwrap(), "");
        let request = SearchRequest {
            track: "アイドル".into(),
            artist: "YOASOBI".into(),
            duration: 213.0,
            ..Default::default()
        };
        let result = client.fetch("genius", &request, &|| Ok(())).unwrap();
        assert_eq!(result.source, "Genius Direct");
        assert!(result.has_usable_text());
    }

    #[test]
    #[ignore = "requires live QQ Music access"]
    fn live_qqmusic_matches_by_suggestion_and_checks_length() {
        let network = NetworkService::new().unwrap();
        let client = BuiltinLyricsClient::new(&network, "");
        let mut request = SearchRequest {
            track: "晴天".into(),
            artist: "周杰伦".into(),
            duration: 269.0,
            ..SearchRequest::default()
        };
        let lyrics = client.fetch("qqmusic", &request, &|| Ok(())).unwrap();
        assert!(lyrics.is_synced());
        assert_eq!(lyrics.source, "QQ Music Direct");
        request.duration = 120.0;
        assert!(matches!(
            client.fetch("qqmusic", &request, &|| Ok(())),
            Err(LyricsError::NotFound(_))
        ));
    }
}
