//! Brings an excerpt back to the sample rate a lossy codec worked at.
//!
//! A codec's frame grid falls on whole samples of its own rate only. Audio
//! converted to another rate afterwards still holds the grid, between its
//! samples: read at the codec's rate again, from the same first sample, the
//! grid is back in place.

use std::f64::consts::PI;

/// Source samples read on either side of the point wanted.
const REACH: usize = 64;
/// The filter's edge, against the lower of the two Nyquist frequencies.
const EDGE: f64 = 0.97;
const KAISER_BETA: f64 = 10.0;

/// Source samples that `len` samples at rate `to` take, when the first of
/// them must fall on a multiple of `align`.
pub(super) const fn source_len(len: usize, align: usize, from: u32, to: u32) -> usize {
    ((len + align) as u64 * from as u64).div_ceil(to as u64) as usize + 2 * REACH + 2
}

/// Reads audio of rate `from` at rate `to`.
pub(super) struct Resampler {
    /// Rates over their greatest common divisor.
    from: u64,
    to: u64,
    /// `2 * REACH` weights for each of the `to` places a point can have
    /// between two source samples.
    weights: Vec<[f32; 2 * REACH]>,
    shift: f64,
}

impl Resampler {
    /// Points are read `shift` samples of rate `to`, less than one, late.
    pub(super) fn new(from: u32, to: u32, shift: f64) -> Self {
        let divisor = gcd(from, to);
        let (from, to) = (from / divisor, to / divisor);
        let step = f64::from(from) / f64::from(to);
        let cutoff = EDGE * (1.0 / step).min(1.0);
        let scale = 1.0 / bessel_i0(KAISER_BETA);
        let weights = (0..to)
            .map(|place| {
                let fraction = f64::from(place) / f64::from(to) + shift * step;
                std::array::from_fn(|tap| {
                    let x = tap as f64 + 1.0 - REACH as f64 - fraction;
                    let across = x / (REACH as f64 + 1.0);
                    let window =
                        bessel_i0(KAISER_BETA * (1.0 - across * across).max(0.0).sqrt()) * scale;
                    let sinc = if x == 0.0 {
                        1.0
                    } else {
                        (PI * cutoff * x).sin() / (PI * cutoff * x)
                    };
                    (cutoff * sinc * window) as f32
                })
            })
            .collect();
        Self {
            from: u64::from(from),
            to: u64::from(to),
            weights,
            shift,
        }
    }

    /// `len` samples from the first multiple of `align` that `source`, which
    /// starts at sample `start` of its file, covers. `None` when it is too
    /// short.
    pub(super) fn read(
        &self,
        source: &[f32],
        start: u64,
        align: usize,
        len: usize,
    ) -> Option<Vec<f32>> {
        debug_assert!((0.0..1.0).contains(&self.shift));
        let earliest = ((start + REACH as u64) * self.to).div_ceil(self.from);
        let first = earliest.next_multiple_of(align as u64);
        (first..first + len as u64)
            .map(|index| {
                let point = index * self.from;
                let before = (point / self.to - start) as usize;
                let taps = source.get(before + 1 - REACH..before + 1 + REACH)?;
                let weights = &self.weights[(point % self.to) as usize];
                Some(taps.iter().zip(weights).map(|(s, w)| s * w).sum())
            })
            .collect()
    }
}

fn gcd(a: u32, b: u32) -> u32 {
    if b == 0 { a } else { gcd(b, a % b) }
}

fn bessel_i0(x: f64) -> f64 {
    super::grid::bessel_i0(x)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn tone(hz: f64, rate: u32, start: u64, len: usize) -> Vec<f32> {
        (0..len)
            .map(|i| (2.0 * PI * hz * (start + i as u64) as f64 / f64::from(rate)).sin() as f32)
            .collect()
    }

    #[test]
    fn a_tone_reads_the_same_at_the_other_rate() {
        for (from, to) in [(44_100, 48_000), (48_000, 44_100), (48_000, 48_000)] {
            for shift in [0.0, 0.25] {
                let source = tone(15_000.0, from, 9_216, source_len(500, 960, from, to));
                let read = Resampler::new(from, to, shift)
                    .read(&source, 9_216, 960, 500)
                    .expect("long enough");
                let first = (9_216 * u64::from(to))
                    .div_ceil(u64::from(from))
                    .next_multiple_of(960);
                for (i, value) in read.iter().enumerate() {
                    let time = ((first + i as u64) as f64 + shift) / f64::from(to);
                    let expected = (2.0 * PI * 15_000.0 * time).sin();
                    assert!(
                        (f64::from(*value) - expected).abs() < 1e-4,
                        "{from} to {to} at {i}: {value} {expected}"
                    );
                }
            }
        }
    }

    #[test]
    fn an_excerpt_too_short_gives_nothing() {
        let source = tone(1_000.0, 44_100, 0, 600);
        assert_eq!(
            Resampler::new(44_100, 48_000, 0.0).read(&source, 0, 960, 500),
            None
        );
    }
}
