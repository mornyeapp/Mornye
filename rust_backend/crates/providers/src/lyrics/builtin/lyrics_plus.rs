//! The Lyrics Plus (KPOE) servers.

use super::*;
use crate::lyrics::http;
use mornye_core::lyrics::payloads;

impl BuiltinLyricsClient {
    pub fn lyrics_plus(
        &self,
        request: &SearchRequest,
        isrc: &str,
        check: &Check<'_>,
    ) -> Result<LyricsResponse, LyricsError> {
        if request.track.trim().is_empty() || request.artist.trim().is_empty() {
            return Err(LyricsError::Other(
                "lyricsplus: missing track or artist".into(),
            ));
        }
        let mut last = LyricsError::NotFound("lyricsplus: no lyrics found".into());
        for endpoint in [
            "https://lyricsplus.prjktla.my.id/v2/lyrics/get",
            "https://lyricsplus.binimum.org/v2/lyrics/get",
        ] {
            match self.lyrics_plus_server(endpoint, request, isrc, check) {
                Ok(lyrics) if lyrics.has_usable_text() => return Ok(lyrics),
                Err(error @ LyricsError::Cancelled(_)) => return Err(error),
                Err(error) => last = error,
                _ => {}
            }
        }
        Err(last)
    }

    fn lyrics_plus_server(
        &self,
        endpoint: &str,
        request: &SearchRequest,
        isrc: &str,
        check: &Check<'_>,
    ) -> Result<LyricsResponse, LyricsError> {
        let mut get = Request::new(endpoint);
        get.allowed = &[200, 404];
        get.params = pairs(&[("title", &request.track), ("artist", &request.artist)]);
        if request.duration > 0.0 {
            get.params
                .insert("duration".into(), format!("{:.3}", request.duration));
        }
        if !isrc.trim().is_empty() {
            get.params.insert("isrc".into(), isrc.trim().into());
        }
        let response = self.http.get(get, check)?;
        if response.status == 404 {
            if !isrc.trim().is_empty() {
                return self.lyrics_plus_server(endpoint, request, "", check);
            }
            return Err(LyricsError::NotFound("lyrics not found".into()));
        }
        let payload: payloads::KpoeResponse = http::decode(&response.body, true, check)?;
        if payload.lyrics.as_ref().is_none_or(Vec::is_empty) {
            return Err(LyricsError::Other("lyricsplus returned no lines".into()));
        }
        let text = payloads::format_kpoe(
            &payload,
            request.options.multi_person_word_by_word,
            request.options.apple_elrc_word_sync,
        );
        if text.trim().is_empty() {
            return Err(LyricsError::Other(
                "lyricsplus produced empty lyrics".into(),
            ));
        }
        Ok(LyricsResponse::from_text(&text, "LyricsPlus", "LyricsPlus"))
    }
}
