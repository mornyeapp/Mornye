//! UniDic CWJ forms that IPADIC cannot start reading. Generated offline by
//! scripts/build_japanese_readings.py. No second tokenizer or network access.
use flate2::read::GzDecoder;
use std::{io::Read, sync::LazyLock};

const GZIP: &[u8] = include_bytes!("../../data/japanese_readings.tsv.gz");

// Allocate only on the first unresolved kanji. Both columns borrow the same
// UTF-8 buffer, avoiding a separate string allocation for every spelling.
static DATA: LazyLock<String> = LazyLock::new(|| {
    let mut text = String::new();
    if GzDecoder::new(GZIP).read_to_string(&mut text).is_err() {
        return String::new();
    }
    text
});

static ENTRIES: LazyLock<Box<[(&str, &str)]>> = LazyLock::new(|| {
    DATA.lines()
        .filter_map(|line| line.split_once('\t'))
        .collect()
});

/// Match whole IPADIC tokens only. The longest spelling wins, and its exact
/// source text stays paired with the reading for Dart's karaoke alignment.
pub(super) fn longest<'a>(
    first: &'a str,
    rest: impl Iterator<Item = &'a str>,
) -> Option<(usize, &'static str, &'static str)> {
    if !matches!(first.chars().next(), Some('一'..='龯' | '々')) {
        return None;
    }
    let entries = &*ENTRIES;
    let mut candidate = String::new();
    let mut best = None;
    for (index, span) in std::iter::once(first).chain(rest).enumerate() {
        candidate.push_str(span);
        let i = entries.partition_point(|(key, _)| *key < candidate.as_str());
        let Some(&(key, kana)) = entries.get(i) else {
            break;
        };
        if !key.starts_with(&candidate) {
            break;
        }
        if key == candidate {
            best = Some((index, key, kana));
        }
    }
    best
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn generated_table_is_sorted_unique_and_nonempty() {
        assert!(!ENTRIES.is_empty());
        assert!(ENTRIES.windows(2).all(|pair| pair[0].0 < pair[1].0));
        assert!(
            ENTRIES
                .iter()
                .all(|(key, kana)| !key.is_empty() && !kana.is_empty())
        );
    }

    #[test]
    fn takes_longest_complete_span_or_declines() {
        assert_eq!(
            longest("騒", ["めき", "立つ", "の"].into_iter()),
            Some((2, "騒めき立つ", "ザワメキタツ"))
        );
        assert_eq!(longest("騒", ["めくの"].into_iter()), None);
        assert_eq!(longest("嗤", ["う"].into_iter()), None);
        assert_eq!(longest("Hello", ["騒めく"].into_iter()), None);
    }
}
