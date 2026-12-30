//! Sound to spectrum and back, for two channels at a time.

use crate::pool::{Pool, Scratch};
use std::f64::consts::TAU;
use std::sync::OnceLock;

/// Samples of one frame. A power of four, which [Fourier::run] relies on.
pub const SIZE: usize = 4096;
/// Samples from one frame to the next.
pub const HOP: usize = SIZE / 4;
/// Frequencies kept, all but the highest.
pub const BINS: usize = SIZE / 2;
/// How far a frame begins before the sample its number stands for.
const LEAD: usize = HOP / 2 * 3;
/// What the squared windows of overlapping frames add up to.
const OVERLAP: f32 = 1.5;
/// Keeps the loudness the same in both directions.
const LEVEL: f32 = 1.0 / 64.0;

struct Fourier {
    window: Vec<f32>,
    /// Three factors for every step of every pass, one pass after the other.
    turns: Vec<[(f32, f32); 3]>,
}

/// One frame: real and imaginary parts side by side, with room to work in.
struct Frame {
    re: Vec<f32>,
    im: Vec<f32>,
    re2: Vec<f32>,
    im2: Vec<f32>,
}

impl Scratch for Frame {
    fn new(_: bool) -> Self {
        let zeros = || vec![0.0; SIZE];
        Self {
            re: zeros(),
            im: zeros(),
            re2: zeros(),
            im2: zeros(),
        }
    }
}

impl Fourier {
    fn get() -> &'static Self {
        static ONCE: OnceLock<Fourier> = OnceLock::new();
        ONCE.get_or_init(|| {
            let window = (0..SIZE)
                .map(|i| (0.5 - 0.5 * (TAU * i as f64 / SIZE as f64).cos()) as f32)
                .collect();
            let mut turns = Vec::new();
            let mut size = SIZE;
            while size > 1 {
                for step in 0..size / 4 {
                    turns.push([1, 2, 3].map(|times| {
                        let (sin, cos) = (-TAU * (step * times) as f64 / size as f64).sin_cos();
                        (cos as f32, sin as f32)
                    }));
                }
                size /= 4;
            }
            Self { window, turns }
        })
    }

    /// The transform of `re` and `im` in place, four values at a time.
    fn run(&self, frame: &mut Frame) {
        let (mut size, mut stride) = (SIZE, 1);
        let mut turns = self.turns.as_slice();
        while size > 1 {
            let quarter = size / 4;
            let (now, later) = turns.split_at(quarter);
            turns = later;
            let far = quarter * stride;
            for (step, turn) in now.iter().enumerate() {
                let from = step * stride;
                let [re_a, re_b, re_c, re_d] =
                    [0, 1, 2, 3].map(|part| &frame.re[from + part * far..][..stride]);
                let [im_a, im_b, im_c, im_d] =
                    [0, 1, 2, 3].map(|part| &frame.im[from + part * far..][..stride]);
                let to = 4 * step * stride..4 * (step + 1) * stride;
                let (re_0, rest) = frame.re2[to.clone()].split_at_mut(stride);
                let (re_1, rest) = rest.split_at_mut(stride);
                let (re_2, re_3) = rest.split_at_mut(stride);
                let (im_0, rest) = frame.im2[to].split_at_mut(stride);
                let (im_1, rest) = rest.split_at_mut(stride);
                let (im_2, im_3) = rest.split_at_mut(stride);
                let [(c1, s1), (c2, s2), (c3, s3)] = *turn;
                for i in 0..stride {
                    let (sum_re, sum_im) = (re_a[i] + re_c[i], im_a[i] + im_c[i]);
                    let (gap_re, gap_im) = (re_a[i] - re_c[i], im_a[i] - im_c[i]);
                    let (sum2_re, sum2_im) = (re_b[i] + re_d[i], im_b[i] + im_d[i]);
                    // The second gap, turned by a quarter.
                    let (gap2_re, gap2_im) = (im_d[i] - im_b[i], re_b[i] - re_d[i]);
                    re_0[i] = sum_re + sum2_re;
                    im_0[i] = sum_im + sum2_im;
                    let (re, im) = (gap_re - gap2_re, gap_im - gap2_im);
                    re_1[i] = re * c1 - im * s1;
                    im_1[i] = re * s1 + im * c1;
                    let (re, im) = (sum_re - sum2_re, sum_im - sum2_im);
                    re_2[i] = re * c2 - im * s2;
                    im_2[i] = re * s2 + im * c2;
                    let (re, im) = (gap_re + gap2_re, gap_im + gap2_im);
                    re_3[i] = re * c3 - im * s3;
                    im_3[i] = re * s3 + im * c3;
                }
            }
            std::mem::swap(&mut frame.re, &mut frame.re2);
            std::mem::swap(&mut frame.im, &mut frame.im2);
            size = quarter;
            stride *= 4;
        }
    }
}

/// Reads a sample, mirrored at both ends of the sound.
fn mirrored(sound: &[f32], at: isize) -> f32 {
    let last = sound.len() as isize - 1;
    let at = at.abs();
    sound[if at > last { 2 * last - at } else { at } as usize]
}

/// The spectrum of a sound as rows of `[frequency][left re, left im, right
/// re, right im][frame]`.
pub fn spectrum(pool: &mut Pool, left: &[f32], right: &[f32]) -> Vec<f32> {
    let fourier = Fourier::get();
    let frames = left.len().div_ceil(HOP);
    let mut lines = vec![0.0; frames * 4 * BINS];
    pool.chunks(&mut lines, 4 * BINS, |frame: &mut Frame, index, line| {
        let start = (index * HOP) as isize - LEAD as isize;
        for (i, window) in fourier.window.iter().enumerate() {
            let at = start + i as isize;
            frame.re[i] = mirrored(left, at) * window * LEVEL;
            frame.im[i] = mirrored(right, at) * window * LEVEL;
        }
        fourier.run(frame);
        for (bin, out) in line.as_chunks_mut::<4>().0.iter_mut().enumerate() {
            let other = (SIZE - bin) % SIZE;
            let (re, im) = (frame.re[bin], frame.im[bin]);
            let (re2, im2) = (frame.re[other], frame.im[other]);
            out[0] = (re + re2) / 2.0;
            out[1] = (im - im2) / 2.0;
            out[2] = (im + im2) / 2.0;
            out[3] = (re2 - re) / 2.0;
        }
    });
    let mut spectrum = vec![0.0; lines.len()];
    pool.chunks(&mut spectrum, 4 * frames, |(), bin, out| {
        for (part, out) in out.chunks_exact_mut(frames).enumerate() {
            for (frame, out) in out.iter_mut().enumerate() {
                *out = lines[(frame * BINS + bin) * 4 + part];
            }
        }
    });
    spectrum
}

/// The sound of one of the `sources` a spectrum of `[frequency][source][left
/// re, left im, right re, right im][frame]` holds, added to `left` and
/// `right`.
pub fn add_sound(
    pool: &mut Pool,
    spectrum: &[f32],
    sources: usize,
    source: usize,
    left: &mut [f32],
    right: &mut [f32],
) {
    let fourier = Fourier::get();
    let frames = left.len().div_ceil(HOP);
    let row = sources * 4 * frames;
    let mut sounds = vec![0.0; frames * 2 * SIZE];
    pool.chunks(&mut sounds, 2 * SIZE, |frame: &mut Frame, index, sound| {
        // Real and imaginary parts trade places, which runs it backwards.
        for bin in 0..BINS {
            let at = |part: usize| spectrum[bin * row + (source * 4 + part) * frames + index];
            let [l_re, l_im, r_re, r_im] = [at(0), at(1), at(2), at(3)];
            if bin == 0 {
                frame.im[0] = l_re;
                frame.re[0] = r_re;
            } else {
                frame.im[bin] = l_re - r_im;
                frame.re[bin] = l_im + r_re;
                frame.im[SIZE - bin] = l_re + r_im;
                frame.re[SIZE - bin] = r_re - l_im;
            }
        }
        frame.re[BINS] = 0.0;
        frame.im[BINS] = 0.0;
        fourier.run(frame);
        let (out_left, out_right) = sound.split_at_mut(SIZE);
        for (i, window) in fourier.window.iter().enumerate() {
            let level = window * LEVEL / OVERLAP;
            out_left[i] = frame.im[i] * level;
            out_right[i] = frame.re[i] * level;
        }
    });
    for (index, sound) in sounds.as_chunks::<{ 2 * SIZE }>().0.iter().enumerate() {
        let start = index * HOP;
        let skipped = LEAD.saturating_sub(start);
        let start = start.saturating_sub(LEAD);
        let count = (SIZE - skipped).min(left.len() - start);
        let (from_left, from_right) = sound.split_at(SIZE);
        for (out, from) in [(&mut *left, from_left), (&mut *right, from_right)] {
            let out = &mut out[start..start + count];
            out.iter_mut()
                .zip(&from[skipped..])
                .for_each(|(out, add)| *out += add);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_tone_lands_on_its_frequency_and_comes_back() {
        let mut pool = Pool::new(2).unwrap();
        let count = 20 * HOP - 100;
        let tone = |bin: f64, i: usize| (TAU * bin * i as f64 / SIZE as f64 + 0.3).sin() as f32;
        let left: Vec<f32> = (0..count).map(|i| tone(100.0, i)).collect();
        let right: Vec<f32> = (0..count).map(|i| 0.5 * tone(777.0, i)).collect();
        let spectrum = spectrum(&mut pool, &left, &right);
        let size = |bin: usize, side: usize| {
            let at = |part: usize| spectrum[(bin * 4 + side * 2 + part) * 20 + 9];
            at(0).hypot(at(1))
        };
        // Half the frame times half for the window, at the kept loudness.
        assert!((size(100, 0) - 16.0).abs() < 1e-2 && size(100, 1) < 1e-3);
        assert!((size(777, 1) - 8.0).abs() < 1e-2 && size(777, 0) < 1e-3);

        let mut back = [vec![0.0; count], vec![0.0; count]];
        let [back_left, back_right] = &mut back;
        add_sound(&mut pool, &spectrum, 1, 0, back_left, back_right);
        // The ends miss the frames that lie outside.
        for i in 2 * HOP..count - 3 * HOP {
            assert!((back[0][i] - left[i]).abs() < 1e-4, "{i}");
            assert!((back[1][i] - right[i]).abs() < 1e-4, "{i}");
        }
    }
}
