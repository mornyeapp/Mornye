//! Takes a song apart piece by piece while it is being read.

use crate::resample::Resampler;
use crate::{RATE, SEGMENT, SOURCES, Sources, Stopped};
use std::sync::Arc;
use std::sync::atomic::AtomicBool;

/// Samples two segments share, one fading into the next. Longer ones cost
/// more time and sounded no closer to the best the model can do.
const SHARED: usize = RATE as usize;
/// The parts handed out. What they leave of the song is everything else, so
/// the four always add up to the song exactly.
pub const PARTS: usize = 3;
const TAKEN: [usize; PARTS] = [0, 1, 3];

const _: () = assert!(SOURCES == 4 && SHARED * 2 < SEGMENT);

/// Takes one segment of a song apart. [crate::Separator] does it with the
/// model.
pub trait TakeApart: Send + Sync {
    /// `hurry` uses the whole processor instead of a small part of it.
    fn take_apart(
        &self,
        left: &[f32],
        right: &[f32],
        hurry: bool,
        stop: &AtomicBool,
    ) -> Result<Sources, Stopped>;
}

/// Drums, bass and vocals from one place of a song on, at its own rate.
pub struct Stream {
    separator: Arc<dyn TakeApart>,
    into: [Resampler; 2],
    /// The song at the rate of the model, from the next segment on.
    song: [Vec<f32>; 2],
    /// The end of the last segment, which fades into the next one.
    tails: Option<[[Vec<f32>; 2]; PARTS]>,
    back: [[Resampler; 2]; PARTS],
    ended: bool,
    done: bool,
}

/// Parts of the song that follow on the ones handed out before.
pub type Piece = [[Vec<f32>; 2]; PARTS];

impl Stream {
    pub fn new(separator: Arc<dyn TakeApart>, rate: u32) -> Self {
        let rate = rate.max(1);
        Self {
            separator,
            into: std::array::from_fn(|_| Resampler::new(rate, RATE)),
            song: Default::default(),
            tails: None,
            back: std::array::from_fn(|_| std::array::from_fn(|_| Resampler::new(RATE, rate))),
            ended: false,
            done: false,
        }
    }

    /// The next samples of the song. A song with one channel passes it twice.
    pub fn push(&mut self, left: &[f32], right: &[f32]) {
        debug_assert!(left.len() == right.len() && !self.ended);
        for ((into, song), sound) in self.into.iter_mut().zip(&mut self.song).zip([left, right]) {
            into.push(sound);
            into.pull(song);
        }
    }

    /// The song ends here.
    pub fn end(&mut self) {
        if !self.ended {
            self.ended = true;
            for (into, song) in self.into.iter_mut().zip(&mut self.song) {
                into.end();
                into.pull(song);
            }
        }
    }

    /// Whether [Self::next] has enough of the song to go on.
    pub fn is_fed(&self) -> bool {
        self.ended || self.song[0].len() >= SEGMENT
    }

    /// Whether the parts reached the end of the song.
    pub fn is_done(&self) -> bool {
        self.done
    }

    /// The parts of the next piece, or nothing while the song has to be read
    /// further.
    pub fn next(&mut self, hurry: bool, stop: &AtomicBool) -> Result<Option<Piece>, Stopped> {
        if self.done || !self.is_fed() {
            return Ok(None);
        }
        let held = self.song[0].len();
        let last = self.ended && held <= SEGMENT;
        let count = held.min(SEGMENT);
        let mut piece = Piece::default();
        if count > 0 {
            let [left, right] = &self.song;
            let segment = |side: &[f32]| {
                let mut segment = side[..count].to_vec();
                segment.resize(SEGMENT, 0.0);
                segment
            };
            let mut made =
                self.separator
                    .take_apart(&segment(left), &segment(right), hurry, stop)?;
            let ready = if last { count } else { SEGMENT - SHARED };
            let tails = self.tails.take();
            let mut next_tails = Piece::default();
            for (index, source) in TAKEN.into_iter().enumerate() {
                for side in 0..2 {
                    let mut sound = std::mem::take(&mut made[source][side]);
                    if let Some(tails) = &tails {
                        fade(&tails[index][side], &mut sound);
                    }
                    if !last {
                        next_tails[index][side] = sound[ready..].to_vec();
                    }
                    self.back[index][side].push(&sound[..ready]);
                }
            }
            self.tails = (!last).then_some(next_tails);
            self.song
                .iter_mut()
                .for_each(|side| drop(side.drain(..ready)));
        }
        self.done = last;
        for (back, piece) in self.back.iter_mut().zip(&mut piece) {
            for (back, out) in back.iter_mut().zip(piece) {
                if last {
                    back.end();
                }
                back.pull(out);
            }
        }
        Ok(Some(piece))
    }
}

/// Lets the end of one segment go over into the start of the next.
fn fade(from: &[f32], into: &mut [f32]) {
    let step = 1.0 / (from.len() + 1) as f32;
    for (index, (into, from)) in into.iter_mut().zip(from).enumerate() {
        let share = (index + 1) as f32 * step;
        *into = *into * share + from * (1.0 - share);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::atomic::{AtomicUsize, Ordering};

    /// Gives every part a fixed share of the song.
    #[derive(Default)]
    struct Shares(AtomicUsize);

    const SHARES: [f32; SOURCES] = [0.5, 0.25, 0.15, 0.1];

    impl TakeApart for Shares {
        fn take_apart(
            &self,
            left: &[f32],
            right: &[f32],
            _: bool,
            stop: &AtomicBool,
        ) -> Result<Sources, Stopped> {
            assert!(left.len() == SEGMENT && right.len() == SEGMENT);
            self.0.fetch_add(1, Ordering::Relaxed);
            if stop.load(Ordering::Relaxed) {
                return Err(Stopped);
            }
            Ok(SHARES.map(|share| {
                [left, right].map(|side| side.iter().map(|value| value * share).collect())
            }))
        }
    }

    fn song(count: usize) -> Vec<f32> {
        (0..count).map(|i| (i as f32 * 0.031).sin() * 0.7).collect()
    }

    fn take(rate: u32, song: &[f32], piece: usize) -> (Piece, usize) {
        let shares = Arc::new(Shares::default());
        let mut stream = Stream::new(shares.clone(), rate);
        let go = AtomicBool::new(false);
        let mut all = Piece::default();
        let mut add = |piece: Piece| {
            for (all, piece) in all.iter_mut().flatten().zip(piece.into_iter().flatten()) {
                all.extend(piece);
            }
        };
        for part in song.chunks(piece) {
            stream.push(part, part);
            while let Some(piece) = stream.next(true, &go).unwrap() {
                add(piece);
            }
        }
        stream.end();
        while let Some(piece) = stream.next(true, &go).unwrap() {
            add(piece);
        }
        assert!(stream.is_done());
        (all, shares.0.load(Ordering::Relaxed))
    }

    #[test]
    fn the_parts_follow_each_other_without_a_seam() {
        let advance = SEGMENT - SHARED;
        for (count, segments) in [
            (0, 0),
            (1, 1),
            (SEGMENT - 1, 1),
            (SEGMENT, 2),
            (advance * 3 + 1000, 3),
            (advance * 3 + SHARED + 1, 4),
        ] {
            let song = song(count);
            let (parts, made) = take(RATE, &song, 5000);
            assert_eq!(made, segments, "{count}");
            for (part, share) in parts.iter().zip([0.5, 0.25, 0.1]) {
                for side in part {
                    assert_eq!(side.len(), count);
                    assert!(
                        side.iter()
                            .zip(&song)
                            .all(|(a, b)| (a - b * share).abs() < 1e-6)
                    );
                }
            }
        }
    }

    #[test]
    fn a_song_at_another_rate_keeps_its_places() {
        let song = song(48_000 * 20);
        let (parts, _) = take(48_000, &song, 48_000);
        let drums = &parts[0][0];
        assert!(drums.len() >= song.len() && drums.len() < song.len() + 3);
        for i in 300..song.len() - 300 {
            assert!((drums[i] - song[i] * 0.5).abs() < 2e-3, "{i}");
        }
    }

    #[test]
    fn it_can_be_stopped() {
        let mut stream = Stream::new(Arc::new(Shares::default()), RATE);
        stream.push(&song(SEGMENT), &song(SEGMENT));
        assert!(stream.next(true, &AtomicBool::new(true)).is_err());
    }
}
