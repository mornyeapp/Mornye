//! When each word of lyrics that only have line times is sung, heard in 16 kHz mono signed 16-bit little-endian PCM.
use serde::Deserialize;
use serde_json::{Value, json};
use std::fs::File;
use std::io::{Read, Seek, SeekFrom};
use std::ops::Range;
use std::path::Path;
use std::sync::Arc;
use tinyasr::model::Model;
use tinyasr::model::known::{Cutter, FRAME, Known};
use tinyasr::par;

const RATE: f64 = 16_000.0;
// Songs of up to an hour, as the haptics and tempo jobs leave longer files out.
const MAX_BYTES: u64 = 16_000 * 2 * 3_601;
const MAX_WORDS: usize = 20_000;
/// Lines are heard together up to this many seconds, with a little sound around them.
const CLIP: f64 = 20.0;
const AROUND: f64 = 0.6;
/// The last words of a line are often sung after the next one's time.
const LATE: f64 = 0.5;
/// How much later than halfway from the word before a word is sung, measured on songs with known word times.
const LATER: f64 = 0.112;
const LEAST_WORD: f64 = 0.06;
/// Lines the model is less sure of than this are wrong half of the time.
const SURE_LINE: f64 = 0.14;
/// A song in another language or with other lyrics has nearly all its lines under it, a right one at most half.
const SURE_SONG: f64 = 0.35;

type Check<'a> = &'a (dyn Fn() -> Result<(), String> + Sync);

#[derive(Deserialize)]
struct Request {
    model: String,
    path: String,
    /// The language of the lyrics; without one the model's languages are compared.
    #[serde(default)]
    language: Option<String>,
    lines: Vec<Line>,
}

#[derive(Deserialize)]
struct Line {
    start: u64,
    end: u64,
    /// The line's text in the parts that light up, spaces included.
    words: Vec<String>,
}

impl Line {
    fn span(&self) -> (f64, f64) {
        let start = self.start as f64 / 1000.0;
        // a long rest before the next line belongs to no word
        let most = 6.0 + 1.5 * self.words.len() as f64;
        (
            start,
            (self.end as f64 / 1000.0).clamp(start + 0.3, start + most),
        )
    }
}

/// Where a word was heard: its first and last sound in seconds and how sure the model is of it.
#[derive(Clone, Copy, Debug)]
struct Heard {
    first: f64,
    last: f64,
    sure: f64,
}

struct Song {
    file: File,
    samples: u64,
}

impl Song {
    fn open(path: &str) -> Result<Self, String> {
        let file = File::open(path).map_err(|e| e.to_string())?;
        let data = file.metadata().map_err(|e| e.to_string())?;
        if !data.is_file() || data.len() > MAX_BYTES {
            return Err("Invalid word timing PCM file or size".into());
        }
        Ok(Self {
            samples: data.len() / 2,
            file,
        })
    }

    fn read(&mut self, from: f64, to: f64) -> Result<Vec<f32>, String> {
        let at = |t: f64| ((t.max(0.0) * RATE) as u64).min(self.samples);
        let (from, to) = (at(from), at(to));
        let mut bytes = vec![0; (to.saturating_sub(from) * 2) as usize];
        self.file
            .seek(SeekFrom::Start(from * 2))
            .and_then(|_| self.file.read_exact(&mut bytes))
            .map_err(|e| e.to_string())?;
        Ok(bytes
            .as_chunks::<2>()
            .0
            .iter()
            .map(|b| f32::from(i16::from_le_bytes(*b)) / 32768.0)
            .collect())
    }
}

pub(crate) fn execute(request: &Value, check: Check<'_>) -> Result<Value, String> {
    let request = Request::deserialize(request).map_err(|e| e.to_string())?;
    if request.lines.iter().map(|l| l.words.len()).sum::<usize>() > MAX_WORDS {
        return Err("Too many words to time".into());
    }
    let mut song = Song::open(&request.path)?;
    check()?;
    let model = Model::from_file(Path::new(&request.model)).map_err(|e| e.to_string())?;
    check()?;
    // Half the cores: the song keeps playing and the page keeps moving.
    let cores = std::thread::available_parallelism().map_or(2, usize::from);
    let pool = Arc::new(par::Exec::Pool(par::Pool::new((cores / 2).clamp(1, 4))));
    par::enter(Some(&pool), || {
        let lines = &request.lines;
        let given = request
            .language
            .as_deref()
            .and_then(|l| model.langs.iter().position(|k| same_language(&k.code, l)));
        let mut language = match given {
            Some(language) => language,
            None => likeliest(&model, &mut song, lines, None, check)?.0,
        };
        let mut heard = listen(
            &model,
            language,
            &mut song,
            lines,
            &clips(lines),
            &mut None,
            check,
        )?;
        let mut sure = known_share(&heard);
        if sure < SURE_SONG && given.is_some() && model.langs.len() > 1 {
            // The lyrics may be in a neighbour language of the same model.
            let (other, least) = likeliest(&model, &mut song, lines, given, check)?;
            if least >= SURE_LINE {
                let again = listen(
                    &model,
                    other,
                    &mut song,
                    lines,
                    &clips(lines),
                    &mut None,
                    check,
                )?;
                if known_share(&again) > sure {
                    (language, sure, heard) = (other, known_share(&again), again);
                }
            }
        }
        let times = if sure < SURE_SONG {
            vec![None; lines.len()]
        } else {
            word_times(lines, &heard)
        };
        Ok(json!({
            "language": model.langs[language].code,
            "sure": (sure * 1000.0).round() / 1000.0,
            "lines": times,
        }))
    })
}

fn same_language(code: &str, wanted: &str) -> bool {
    let base = |s: &str| s.split(['-', '_']).next().unwrap_or("").to_lowercase();
    code.eq_ignore_ascii_case(wanted) || base(code) == base(wanted)
}

/// The lines heard together, none of them cut.
fn clips(lines: &[Line]) -> Vec<Range<usize>> {
    let mut clips = Vec::new();
    let mut from = 0;
    while from < lines.len() {
        let base = lines[from].span().0 - AROUND;
        let mut to = from + 1;
        while to < lines.len() {
            let (start, end) = lines[to].span();
            if start < lines[to - 1].span().0 || end + LATE - base > CLIP {
                break;
            }
            to += 1;
        }
        clips.push(from..to);
        from = to;
    }
    clips
}

/// The language of the model, other than `not`, that fits a few clips of the song best, and how well it does.
fn likeliest(
    model: &Model,
    song: &mut Song,
    lines: &[Line],
    not: Option<usize>,
    check: Check<'_>,
) -> Result<(usize, f64), String> {
    let all = clips(lines);
    let picked: Vec<_> = all
        .iter()
        .skip(all.len() / 4)
        .chain(&all)
        .take(2)
        .cloned()
        .collect();
    let mut best = (not.unwrap_or(0), -1.0);
    let mut sound = Some(Vec::new());
    for language in (0..model.langs.len()).filter(|&l| Some(l) != not) {
        let heard = listen(model, language, song, lines, &picked, &mut sound, check)?;
        let sure = median(heard.iter().filter_map(|l| line_sure(l)).collect()).unwrap_or(0.0);
        if sure > best.1 {
            best = (language, sure);
        }
    }
    Ok(best)
}

/// Hears `clips` of the song. `sound` keeps the clips read for another language.
fn listen(
    model: &Model,
    language: usize,
    song: &mut Song,
    lines: &[Line],
    clips: &[Range<usize>],
    sound: &mut Option<Vec<Vec<f32>>>,
    check: Check<'_>,
) -> Result<Vec<Vec<Option<Heard>>>, String> {
    let cutter = model.cutter(language);
    let mut heard: Vec<Vec<Option<Heard>>> =
        lines.iter().map(|l| vec![None; l.words.len()]).collect();
    for (n, clip) in clips.iter().enumerate() {
        check()?;
        let base = (lines[clip.start].span().0 - AROUND).max(0.0);
        let end = lines[clip.clone()]
            .iter()
            .fold(base, |end, l| end.max(l.span().1));
        let (mut tokens, mut owners) = (Vec::new(), Vec::new());
        for l in clip.clone() {
            let (from, to) = lines[l].span();
            let frame = |t: f64| ((t - base) / FRAME).max(0.0) as usize;
            for (word, id) in cut(&cutter, &lines[l].words) {
                tokens.push(Known {
                    id,
                    from: frame(from),
                    to: frame(to + LATE),
                });
                owners.push((l, word));
            }
        }
        let read;
        let audio = match sound.as_ref().and_then(|s| s.get(n)) {
            Some(audio) => audio,
            None => {
                read = song.read(base, end + LATE + AROUND)?;
                match sound {
                    Some(sound) => {
                        sound.push(read);
                        &sound[n]
                    }
                    None => &read,
                }
            }
        };
        let Some(placed) = model.place(audio, language, &tokens) else {
            continue;
        };
        let mut word = 0;
        while word < owners.len() {
            let owner = owners[word];
            let next = owners[word..]
                .iter()
                .position(|o| *o != owner)
                .map_or(owners.len(), |n| word + n);
            let (first, last) = (placed[word].0, placed[next - 1].0);
            let sum: f32 = placed[word..next].iter().map(|p| p.1).sum();
            heard[owner.0][owner.1] = Some(Heard {
                first: base + first as f64 * FRAME,
                last: base + last as f64 * FRAME,
                sure: f64::from(sum / (next - word) as f32).exp(),
            });
            word = next;
        }
    }
    Ok(heard)
}

/// The tokens of a line, each with the word it begins in. Words of a script without spaces share one run of text.
fn cut(cutter: &Cutter<'_>, words: &[String]) -> Vec<(usize, u32)> {
    let text = words.concat();
    // The model writes sentences: a line in capitals would be spelled out.
    let capitals = text.chars().filter(|c| c.is_uppercase()).count();
    let shouted = capitals > 3 && !text.chars().any(char::is_lowercase);
    let ends: Vec<usize> = words
        .iter()
        .scan(0, |at, w| {
            *at += w.len();
            Some(*at)
        })
        .collect();
    let mut tokens = Vec::new();
    let mut at = 0;
    for run in text.split(char::is_whitespace) {
        for (id, byte) in cutter.cut(run, shouted) {
            tokens.push((ends.partition_point(|&end| end <= at + byte), id));
        }
        at += run.len();
        at += text[at..].chars().next().map_or(0, char::len_utf8);
    }
    // `▁` alone, before a sign the model cannot write, is no word.
    tokens.retain(|t| t.0 < words.len());
    tokens
}

fn line_sure(line: &[Option<Heard>]) -> Option<f64> {
    let sure: Vec<f64> = line.iter().flatten().map(|w| w.sure).collect();
    (!sure.is_empty()).then(|| sure.iter().sum::<f64>() / sure.len() as f64)
}

/// The share of the lines the model is sure of.
fn known_share(heard: &[Vec<Option<Heard>>]) -> f64 {
    let sure: Vec<f64> = heard.iter().filter_map(|l| line_sure(l)).collect();
    let known = sure.iter().filter(|&&s| s >= SURE_LINE).count();
    known as f64 / sure.len().max(1) as f64
}

fn median(mut values: Vec<f64>) -> Option<f64> {
    let middle = values.len() / 2;
    (!values.is_empty()).then(|| *values.select_nth_unstable_by(middle, f64::total_cmp).1)
}

/// The start of every word in milliseconds, or null for a line that stays whole.
fn word_times(lines: &[Line], heard: &[Vec<Option<Heard>>]) -> Vec<Option<Vec<u64>>> {
    let kept = |l: &usize| {
        lines[*l].words.len() > 1 && line_sure(&heard[*l]).is_some_and(|s| s >= SURE_LINE)
    };
    // The first word begins with its line, which tells how late the model writes in this song.
    let delay = median(
        (0..lines.len())
            .filter(kept)
            .filter_map(|l| Some(heard[l].first()?.as_ref()?.first - lines[l].span().0))
            .collect(),
    )
    .unwrap_or(0.0);
    (0..lines.len())
        .map(|l| {
            if !kept(&l) {
                return None;
            }
            let (start, end) = lines[l].span();
            let words = &heard[l];
            let mut times: Vec<Option<f64>> = vec![None; words.len()];
            times[0] = Some(start);
            let mut before = words[0].map(|w| w.last);
            for (time, word) in times.iter_mut().zip(words).skip(1) {
                if let Some(word) = word {
                    let halfway = before.map_or(word.first, |b| (word.first + b) / 2.0);
                    *time = Some(halfway - delay + LATER);
                    before = Some(word.last);
                }
            }
            Some(in_order(&times, start, end))
        })
        .collect()
}

/// Fills in the words that were not heard and keeps every word after the one before it.
fn in_order(times: &[Option<f64>], start: f64, end: f64) -> Vec<u64> {
    let count = times.len();
    let least = LEAST_WORD.min((end - start) / (count as f64 + 1.0));
    let mut out = vec![start; count];
    let mut from = 0;
    while from < count {
        let next = (from + 1..count).find(|&i| times[i].is_some());
        let to = next.unwrap_or(count);
        let until = next
            .and_then(|i| times[i])
            .unwrap_or_else(|| end.min(out[from] + 0.4 * (to - from) as f64));
        for i in from + 1..=to.min(count - 1) {
            let share = (i - from) as f64 / (to - from) as f64;
            let time = out[from] + (until - out[from]) * share;
            // room for the words that follow before the line ends
            let latest = end - least * (count - i) as f64;
            out[i] = time.min(latest).max(out[i - 1] + least);
        }
        from = to;
    }
    out.iter().map(|t| (t * 1000.0).round() as u64).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn line(start: u64, end: u64, words: &[&str]) -> Line {
        Line {
            start,
            end,
            words: words.iter().map(|w| w.to_string()).collect(),
        }
    }

    fn word(first: f64, last: f64, sure: f64) -> Option<Heard> {
        Some(Heard { first, last, sure })
    }

    #[test]
    fn lines_are_heard_in_clips_that_never_cut_one() {
        let lines: Vec<_> = (0..12)
            .map(|i| line(i * 4_000, i * 4_000 + 4_000, &["one ", "two"]))
            .collect();
        assert_eq!(clips(&lines), [0..4, 4..8, 8..12]);
        // A line back in time opens a clip of its own.
        let lines = [
            line(5_000, 6_000, &["a"]),
            line(1_000, 2_000, &["b"]),
            line(2_000, 90_000, &["c"]),
        ];
        assert_eq!(clips(&lines), [0..1, 1..3]);
        assert_eq!(lines[2].span(), (2.0, 9.5));
        assert!(clips(&[]).is_empty());
    }

    #[test]
    fn words_start_halfway_from_the_word_before_less_the_delay_of_the_model() {
        let lines = [
            line(10_000, 13_000, &["one ", "two ", "three"]),
            line(13_000, 16_000, &["four ", "five"]),
            line(16_000, 18_000, &["six ", "seven"]),
            line(18_000, 20_000, &["eight"]),
        ];
        let heard = [
            vec![
                word(10.5, 10.7, 0.6),
                word(11.3, 11.5, 0.5),
                word(12.1, 12.3, 0.4),
            ],
            vec![word(13.5, 13.7, 0.3), word(14.7, 14.9, 0.3)],
            vec![word(16.9, 17.0, 0.05), word(17.2, 17.4, 0.1)],
            vec![word(18.5, 18.6, 0.9)],
        ];
        assert_eq!(
            word_times(&lines, &heard),
            [
                Some(vec![10_000, 10_612, 11_412]),
                Some(vec![13_000, 13_812]),
                // Too unsure, and a line of one word: both stay whole.
                None,
                None,
            ]
        );
        assert_eq!(known_share(&heard), 0.75);
    }

    #[test]
    fn words_that_were_not_heard_share_the_time_between_their_neighbours() {
        assert_eq!(
            in_order(&[Some(1.0), None, None, Some(2.5), None], 1.0, 4.0),
            [1_000, 1_500, 2_000, 2_500, 2_900]
        );
        // Never before the word in front and never after the line.
        assert_eq!(
            in_order(&[Some(1.0), Some(0.2), Some(9.0)], 1.0, 2.0),
            [1_000, 1_060, 1_940]
        );
        assert_eq!(
            in_order(&[Some(1.0), None, None], 1.0, 1.02),
            [1_000, 1_007, 1_013]
        );
    }

    #[test]
    fn languages_match_with_and_without_their_script() {
        assert!(same_language("sr-Cyrl", "sr"));
        assert!(same_language("zh", "zh-Hant"));
        assert!(!same_language("es", "en"));
    }

    #[test]
    fn a_missing_model_or_a_cancelled_job_is_an_error() {
        let pcm = tempfile::NamedTempFile::new().unwrap();
        let request = json!({"model": "/nowhere.tzf", "path": pcm.path(), "lines": []});
        assert!(execute(&request, &|| Ok(())).is_err());
        assert_eq!(
            execute(&request, &|| Err("cancelled".into())).unwrap_err(),
            "cancelled"
        );
    }
}
