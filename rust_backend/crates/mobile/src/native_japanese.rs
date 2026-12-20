//! Offline Japanese readings. Dart aligns each original span to its lyric timestamps.
mod cache;
mod supplement;

pub use cache::release_reader;
use lindera_segmenter::segmenter::Segmenter;
use serde_json::{Map, Value};
use std::borrow::Cow;

pub(super) fn execute(
    request: &Value,
    check: &dyn Fn() -> Result<(), String>,
) -> Result<Value, String> {
    let lines = request["lines"].as_array().ok_or("expected lines")?;
    let mut reader = None;
    let mut rows = Map::new();
    for value in lines {
        check()?;
        let line = value.as_str().ok_or("expected lyric text")?;
        // Bound the working set for malformed lyrics, using Dart string lengths.
        if line.is_empty() || line.encode_utf16().count() > 2048 || rows.contains_key(line) {
            continue;
        }
        let segmenter = match &reader {
            Some(loaded) => loaded,
            None => {
                let directory = request["cache_directory"]
                    .as_str()
                    .ok_or("expected cache_directory")?;
                let loaded = cache::reader(directory)?;
                check()?;
                reader.insert(loaded)
            }
        };
        if let Ok(parts) = readings(segmenter, line) {
            rows.insert(line.to_owned(), Value::Array(parts));
        }
    }
    Ok(Value::Object(rows))
}

struct Word<'a> {
    surface: &'a str,
    pos: &'a str,
    kind: &'a str,
    base: &'a str,
    reading: &'a str,
    pronunciation: &'a str,
}

fn readings(segmenter: &Segmenter, line: &str) -> Result<Vec<Value>, String> {
    let mut tokens = segmenter
        .segment(Cow::Borrowed(line))
        .map_err(|e| e.to_string())?;
    let words: Vec<_> = tokens
        .iter_mut()
        .map(|token| {
            let surface = &line[token.byte_start..token.byte_end];
            // IPADIC fields 0, 1, 6, 7 and 8. Unknown words only have a POS.
            let mut fields = token.details_iter();
            Word {
                surface,
                pos: fields.next().unwrap_or_default(),
                kind: fields.next().unwrap_or_default(),
                base: fields.nth(4).unwrap_or_default(),
                reading: fields.next().unwrap_or_default(),
                pronunciation: fields.next().unwrap_or_default(),
            }
        })
        .collect();

    let mut parts = Vec::with_capacity(words.len() * 2);
    let mut previous_word = false;
    let mut i = 0;
    while i < words.len() {
        let word = &words[i];
        let next = words.get(i + 1);
        let mut surface = word.surface;
        let mut reading = word.reading;
        if matches!(surface, "一" | "二")
            && next.is_some_and(|w| w.surface == "人")
            && (i == 0 || words[i - 1].kind != "数")
        {
            (surface, reading) = if surface == "一" {
                ("一人", "ヒトリ")
            } else {
                ("二人", "フタリ")
            };
            i += 1;
        } else if surface == "何"
            && next.is_some_and(|w| w.pos == "助動詞" && matches!(w.base, "だ" | "です"))
        {
            reading = "ナン";
        } else if word.pos == "助詞" || matches!(surface, "こんにちは" | "こんばんは") {
            reading = word.pronunciation;
        }
        if matches!(reading, "" | "*")
            && word.pos != "記号"
            && let Some((extra, spelling, kana)) =
                supplement::longest(surface, words[i + 1..].iter().map(|w| w.surface))
        {
            surface = spelling;
            reading = kana;
            i += extra;
        }
        if matches!(reading, "" | "*") || word.pos == "記号" {
            reading = surface;
        }
        // A word separator belongs to the reading only. Source spans must
        // concatenate to the exact original text, including Latin whitespace.
        let is_word = surface.chars().next().is_some_and(char::is_alphanumeric);
        let separate = previous_word
            && is_word
            && word.pos != "助動詞"
            && !reading.starts_with(['ッ', 'っ'])
            && !matches!(word.kind, "接尾" | "非自立" | "接続助詞");
        parts.push(Value::from(surface));
        parts.push(if separate {
            Value::String(format!(" {reading}"))
        } else {
            Value::from(reading)
        });
        previous_word = is_word && !reading.ends_with(['ッ', 'っ']) && word.pos != "接頭詞";
        i += 1;
    }
    Ok(parts)
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn read(line: &str) -> Value {
        let cache = tempfile::tempdir().unwrap();
        let request = json!({"operation": "japanese_readings", "lines": [line], "cache_directory": cache.path()});
        let result = crate::run_native_data_job(request.to_string(), Vec::new(), None).unwrap();
        serde_json::from_str::<Value>(&result).unwrap()[line].take()
    }

    #[test]
    fn returns_original_spans_and_kana() {
        assert_eq!(
            read("君の名前"),
            json!(["君", "キミ", "の", " ノ", "名前", " ナマエ"])
        );
        assert_eq!(
            read("わたしはきみへ"),
            json!([
                "わたし",
                "ワタシ",
                "は",
                " ワ",
                "きみ",
                " キミ",
                "へ",
                " エ"
            ])
        );
        assert_eq!(
            read("学校へ行く"),
            json!(["学校", "ガッコウ", "へ", " エ", "行く", " イク"])
        );
        assert_eq!(
            read("歌っている"),
            json!(["歌っ", "ウタッ", "て", "テ", "いる", "イル"])
        );
        assert_eq!(
            read("君と Hello！"),
            json!([
                "君", "キミ", "と", " ト", " ", " ", "Hello", "Hello", "！", "！"
            ])
        );
    }

    #[test]
    fn fills_unknown_stems_without_changing_known_words_or_guessing_ambiguous_ones() {
        assert_eq!(
            read("胸が騒めく"),
            json!(["胸", "ムネ", "が", " ガ", "騒めく", " ザワメク"])
        );
        assert_eq!(read("騒ぐ"), json!(["騒ぐ", "サワグ"]));
        assert_eq!(read("嗤う")[1], "嗤");
    }

    #[test]
    fn counters_and_greetings() {
        assert_eq!(read("一人"), json!(["一人", "ヒトリ"]));
        assert_eq!(read("二人"), json!(["二人", "フタリ"]));
        assert!(
            !read("十二人")
                .as_array()
                .unwrap()
                .contains(&json!("フタリ"))
        );
        assert_eq!(read("こんにちは"), json!(["こんにちは", "コンニチワ"]));
    }

    #[test]
    fn nan_before_copulas_and_attached_small_tsu() {
        assert_eq!(
            read("何だっけ"),
            json!(["何", "ナン", "だ", "ダ", "っけ", "ッケ"])
        );
        for line in ["何でしょう", "何だったの"] {
            assert_eq!(read(line)[1], "ナン");
        }
        for line in ["何が", "何を"] {
            assert_eq!(read(line)[1], "ナニ");
        }
    }

    #[test]
    fn bounds_lines_independently_and_honours_cancellation() {
        let cache = tempfile::tempdir().unwrap();
        let request = json!({"cache_directory": cache.path(), "lines": ["", "𠮷".repeat(1025), "一人", "一人"]});
        assert_eq!(
            execute(&request, &|| Ok(())).unwrap(),
            json!({"一人":["一人", "ヒトリ"]})
        );
        assert_eq!(
            execute(&request, &|| Err("cancelled".into())).unwrap_err(),
            "cancelled"
        );
    }
}
