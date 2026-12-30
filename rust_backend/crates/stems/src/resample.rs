//! Changes the sample rate without moving the sound in time.

use std::f64::consts::PI;

/// Zero crossings of the filter on each side.
const REACH: usize = 24;
/// How much of the lower rate's range is kept.
const KEPT: f64 = 0.95;

fn divisor(a: u32, b: u32) -> u32 {
    if b == 0 { a } else { divisor(b, a % b) }
}

/// One channel, fed piece by piece.
pub struct Resampler {
    up: u64,
    down: u64,
    /// Samples the filter reads before and after its middle.
    half: usize,
    /// A filter for every place an output can have between two inputs.
    filters: Vec<f32>,
    input: Vec<f32>,
    /// The place of the first sample held in `input`, which can lie before
    /// the sound.
    held: i64,
    next: u64,
    /// How many samples went in, and whether more follow.
    fed: u64,
    ended: bool,
}

impl Resampler {
    pub fn new(from: u32, to: u32) -> Self {
        let common = divisor(from, to).max(1);
        let (up, down) = (to / common, from / common);
        if up == down {
            return Self::with(1, 1, 0, vec![1.0]);
        }
        let scale = (f64::from(to) / f64::from(from)).min(1.0) * KEPT;
        let half = (REACH as f64 / scale).ceil() as usize;
        let mut filters = Vec::with_capacity(up as usize * 2 * half);
        for place in 0..up {
            let start = filters.len();
            for tap in 0..2 * half {
                let at = tap as f64 - (half - 1) as f64 - f64::from(place) / f64::from(up);
                let wave = if at == 0.0 {
                    1.0
                } else {
                    (PI * at * scale).sin() / (PI * at * scale)
                };
                let edge = (PI * at / half as f64).cos();
                // A Blackman window.
                let window = if at.abs() < half as f64 {
                    0.42 + 0.5 * edge + 0.08 * (2.0 * PI * at / half as f64).cos()
                } else {
                    0.0
                };
                filters.push((wave * window * scale) as f32);
            }
            // Keeps silence silent: every filter lets a steady level through.
            let sum: f32 = filters[start..].iter().sum();
            filters[start..].iter_mut().for_each(|value| *value /= sum);
        }
        Self::with(up.into(), down.into(), half, filters)
    }

    fn with(up: u64, down: u64, half: usize, filters: Vec<f32>) -> Self {
        let before = half.saturating_sub(1);
        Self {
            up,
            down,
            half,
            filters,
            input: vec![0.0; before],
            held: -(before as i64),
            next: 0,
            fed: 0,
            ended: false,
        }
    }

    pub fn push(&mut self, sound: &[f32]) {
        self.input.extend_from_slice(sound);
        self.fed += sound.len() as u64;
    }

    /// No more sound follows; the filter reads silence after it.
    pub fn end(&mut self) {
        if !self.ended {
            self.ended = true;
            self.input.resize(self.input.len() + self.half, 0.0);
        }
    }

    /// Moves everything that can be made so far to the end of `out`.
    pub fn pull(&mut self, out: &mut Vec<f32>) {
        if self.half == 0 {
            out.append(&mut self.input);
            return;
        }
        let taps = 2 * self.half;
        let most = self.fed * self.up;
        loop {
            let place = self.next * self.down;
            if self.ended && place >= most {
                break;
            }
            let first = (place / self.up) as i64 - (self.half as i64 - 1) - self.held;
            let first = first as usize;
            let Some(input) = self.input.get(first..first + taps) else {
                break;
            };
            let filter = &self.filters[(place % self.up) as usize * taps..][..taps];
            out.push(dot(input, filter));
            self.next += 1;
        }
        let first = (self.next * self.down / self.up) as i64 - (self.half as i64 - 1) - self.held;
        let used = (first as usize).min(self.input.len());
        self.input.drain(..used);
        self.held += used as i64;
    }
}

fn dot(a: &[f32], b: &[f32]) -> f32 {
    let mut lanes = [0.0f32; 8];
    let (a, rest_a) = a.as_chunks::<8>();
    let (b, rest_b) = b.as_chunks::<8>();
    for (a, b) in a.iter().zip(b) {
        for ((lane, a), b) in lanes.iter_mut().zip(a).zip(b) {
            *lane += a * b;
        }
    }
    lanes.iter().sum::<f32>() + rest_a.iter().zip(rest_b).map(|(a, b)| a * b).sum::<f32>()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn tone(rate: u32, count: usize) -> Vec<f32> {
        (0..count)
            .map(|i| (2.0 * PI * 997.0 * i as f64 / f64::from(rate)).sin() as f32)
            .collect()
    }

    fn change(from: u32, to: u32, sound: &[f32], piece: usize) -> Vec<f32> {
        let mut resampler = Resampler::new(from, to);
        let mut out = Vec::new();
        for part in sound.chunks(piece) {
            resampler.push(part);
            resampler.pull(&mut out);
        }
        resampler.end();
        resampler.pull(&mut out);
        out
    }

    #[test]
    fn a_tone_stays_in_its_place() {
        for (from, to) in [
            (44_100, 44_100),
            (48_000, 44_100),
            (44_100, 48_000),
            (192_000, 44_100),
            (22_050, 44_100),
        ] {
            let count = from as usize / 4;
            let out = change(from, to, &tone(from, count), 1000);
            assert_eq!(out.len(), (count * to as usize).div_ceil(from as usize));
            let want = tone(to, out.len());
            let edge = 200;
            for i in edge..out.len() - edge {
                assert!(
                    (out[i] - want[i]).abs() < 2e-3,
                    "{from} {to} {i} {} {}",
                    out[i],
                    want[i]
                );
            }
        }
    }

    #[test]
    fn the_size_of_the_pieces_changes_nothing() {
        let sound = tone(48_000, 5000);
        assert_eq!(
            change(48_000, 44_100, &sound, 7),
            change(48_000, 44_100, &sound, 5000)
        );
    }
}
