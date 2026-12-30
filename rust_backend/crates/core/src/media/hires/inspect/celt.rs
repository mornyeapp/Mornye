//! Finds the frame grid of Opus in decoded audio.
//!
//! For music, Opus codes 20 ms at a time with the CELT transform: 960
//! coefficients from a window that is flat but for 120 samples at either
//! end, over audio with its treble raised. Taken again at the codec's own
//! frame alignment, two things show that no other alignment has:
//!
//! - Coefficients the codec gave no bits to are zero again.
//! - Nothing is left above 20 kHz, where Opus codes nothing. At any other
//!   alignment the short slopes of the window splash into that band.
//!
//! The splash is a smooth function of the alignment and the zeros a sharp
//! one. So the splash also finds the grid of audio that was cut after a
//! change of sample rate, where frames start between two samples: around
//! its lowest point the zeros are looked for in steps of a fraction.

use super::resample::Resampler;
use super::{Verdict, strength};
use std::f64::consts::PI;

/// The rate Opus works at.
pub(super) const RATE: u32 = 48_000;
/// Coefficients per frame, samples from one frame to the next, and so the
/// alignments to tell apart.
pub(super) const FRAME: usize = 960;
const OVERLAP: usize = 120;
/// Samples the window spans, zeros aside, and the zeros before it.
const SPAN: usize = FRAME + OVERLAP;
const LEAD: usize = (FRAME - OVERLAP) / 2;
const HALF: usize = FRAME / 2;
/// Frames read in a row at every alignment of one excerpt.
const FRAMES: usize = 2;
/// Samples of an excerpt at [`RATE`]: one before the first frame, for the
/// filter that raises the treble.
pub(super) const EXCERPT: usize = 1 + FRAMES * FRAME + SPAN - 1;
/// Excerpts transformed, out of the candidates on offer.
pub(super) const EXCERPTS: usize = 12;
/// The decoder's de-emphasis, undone before the transform.
const EMPHASIS: f32 = 0.850_006_1;

/// Zeros are counted between these lines, 25 Hz each: 8.3 to 20 kHz.
const FIRST_LINE: usize = 333;
const CODED_LINES: usize = 800;
/// Lines the splash is measured in, clear of the last coded one and of the
/// filter a 44.1 kHz file ends with.
const SPLASH: std::ops::Range<usize> = 804..848;
/// A line is loud from this many noise units on average over the
/// alignments, and a zero below the second figure.
const LOUD: f32 = 30.0;
const ZERO: f32 = 3.0;
/// Alignments that average is taken over: every 60th.
const PROBE: usize = 60;
/// Loud lines needed before their zeros mean anything.
const MIN_LOUD: f64 = 2_000.0;

/// The score and ratio from which a peak of the zeros counts as the grid:
/// at the alignment where the splash is lowest, near it, and anywhere else.
/// Music that was never lossy stays below 4.6 and 1.35. Audio of another
/// codec has reached 9.2 and 1.85 by chance, never near a low splash; dither
/// that hides the splash leaves Opus above 20 and 5.
const FOUND_AT_SPLASH: (f64, f64) = (8.0, 1.2);
const FOUND_NEAR_SPLASH: (f64, f64) = (8.0, 1.6);
const FOUND_ALONE: (f64, f64) = (16.0, 2.5);
/// What such a peak takes to be a hint.
const HINT: (f64, f64) = (9.0, 2.0);
/// Alignments on either side the zeros' own level is taken over.
const DRIFT_REACH: usize = 12;
/// From this far below its median the splash points to an alignment, and
/// from the second figure it is a hint by itself.
const SPLASH_LOW: f64 = 4.0;
const SPLASH_HINT: f64 = 8.0;
/// How far around the lowest splash, and how finely, a grid between two
/// samples is looked for.
const FINE_REACH: usize = 20;
const FINE_STEPS: usize = 24;

/// Signals transformed side by side, which lets the compiler use vector
/// instructions throughout.
const LANES: usize = 8;
type Lane = [f32; LANES];

/// The transform of one frame: a 960-point DCT-IV by way of a 480-point
/// complex DFT.
struct Transform {
    slope: [f32; OVERLAP],
    /// `(cos, sin)` before and after the DFT.
    twist: Vec<(f32, f32)>,
    /// The roots of unity of order [`HALF`].
    roots: Vec<(f32, f32)>,
}

const RADICES: [usize; 5] = [5, 3, 4, 4, 2];
const _: () = assert!(RADICES[0] * RADICES[1] * RADICES[2] * RADICES[3] * RADICES[4] == HALF);

/// Working memory of a transform.
struct Work {
    folded: Vec<Lane>,
    re: Vec<Lane>,
    im: Vec<Lane>,
    other_re: Vec<Lane>,
    other_im: Vec<Lane>,
    lines: Vec<Lane>,
}

impl Work {
    fn new() -> Self {
        Self {
            folded: vec![[0.0; LANES]; FRAME],
            re: vec![[0.0; LANES]; HALF],
            im: vec![[0.0; LANES]; HALF],
            other_re: vec![[0.0; LANES]; HALF],
            other_im: vec![[0.0; LANES]; HALF],
            lines: vec![[0.0; LANES]; FRAME],
        }
    }
}

fn slope() -> [f64; OVERLAP] {
    std::array::from_fn(|i| {
        let sine = (PI * (i as f64 + 0.5) / (2 * OVERLAP) as f64).sin();
        (PI / 2.0 * sine * sine).sin()
    })
}

impl Transform {
    fn new() -> Self {
        let turn = |angle: f64| {
            let (sin, cos) = angle.sin_cos();
            (cos as f32, sin as f32)
        };
        Self {
            slope: slope().map(|v| v as f32),
            twist: (0..HALF)
                .map(|n| turn(-PI * (8 * n + 1) as f64 / (8 * FRAME) as f64))
                .collect(),
            roots: (0..HALF)
                .map(|n| turn(-2.0 * PI * n as f64 / HALF as f64))
                .collect(),
        }
    }

    /// The coefficients of the frame `at` gives sample by sample, scaled so
    /// that white noise keeps its variance, into `work.lines`.
    fn lines(&self, at: impl Fn(usize) -> Lane, work: &mut Work) {
        // The window's flat part and slopes, folded to one frame.
        let sample = |t: usize| -> Lane {
            // `t` counts from the start of the window with its zeros.
            let Some(i) = t.checked_sub(LEAD).filter(|i| *i < SPAN) else {
                return [0.0; LANES];
            };
            let weight = if i < OVERLAP {
                self.slope[i]
            } else if i >= FRAME {
                self.slope[SPAN - 1 - i]
            } else {
                1.0
            };
            at(i).map(|v| v * weight)
        };
        for n in 0..HALF {
            let (c, d) = (sample(3 * HALF - 1 - n), sample(3 * HALF + n));
            work.folded[n] = std::array::from_fn(|l| -c[l] - d[l]);
            let (a, b) = (sample(n), sample(FRAME - 1 - n));
            work.folded[HALF + n] = std::array::from_fn(|l| a[l] - b[l]);
        }
        for n in 0..HALF {
            let (cos, sin) = self.twist[n];
            let (x, y) = (&work.folded[2 * n], &work.folded[FRAME - 1 - 2 * n]);
            work.re[n] = std::array::from_fn(|l| x[l] * cos - y[l] * sin);
            work.im[n] = std::array::from_fn(|l| x[l] * sin + y[l] * cos);
        }
        self.dft(work);
        let scale = (2.0 / FRAME as f32).sqrt();
        for k in 0..HALF {
            let (cos, sin) = self.twist[k];
            let (cos, sin) = (cos * scale, sin * scale);
            let (x, y) = (&work.re[k], &work.im[k]);
            work.lines[2 * k] = std::array::from_fn(|l| x[l] * cos - y[l] * sin);
            work.lines[FRAME - 1 - 2 * k] = std::array::from_fn(|l| -(x[l] * sin + y[l] * cos));
        }
    }

    /// The DFT of `re` and `im` in place, one factor of its length at a time.
    fn dft(&self, work: &mut Work) {
        let (mut length, mut stride) = (HALF, 1);
        for radix in RADICES {
            let rest = length / radix;
            for p in 0..rest {
                for j in 0..radix {
                    // Input `i` turns by `i * j / radix`, the sum by
                    // `j * p / length`.
                    let turns: [(f32, f32); 5] = std::array::from_fn(|i| {
                        let turn = (i * j * (HALF / radix) + j * p * stride) % HALF;
                        self.roots[turn]
                    });
                    for q in 0..stride {
                        let (mut sum_re, mut sum_im) = ([0.0; LANES], [0.0; LANES]);
                        for (i, (cos, sin)) in turns[..radix].iter().enumerate() {
                            let from = q + stride * (p + rest * i);
                            let (x, y) = (&work.re[from], &work.im[from]);
                            for l in 0..LANES {
                                sum_re[l] += x[l] * cos - y[l] * sin;
                                sum_im[l] += x[l] * sin + y[l] * cos;
                            }
                        }
                        let to = q + stride * (radix * p + j);
                        work.other_re[to] = sum_re;
                        work.other_im[to] = sum_im;
                    }
                }
            }
            std::mem::swap(&mut work.re, &mut work.other_re);
            std::mem::swap(&mut work.im, &mut work.other_im);
            length = rest;
            stride *= radix;
        }
    }
}

/// What 16-bit rounding leaves in each line once the treble is raised.
fn noise() -> [f32; FRAME] {
    let rounding = 2f64.powi(-15) / 12f64.sqrt();
    let emphasis = f64::from(EMPHASIS);
    std::array::from_fn(|k| {
        let turn = PI * (k as f64 + 0.5) / FRAME as f64;
        (rounding * (1.0 + emphasis * emphasis - 2.0 * emphasis * turn.cos()).sqrt()) as f32
    })
}

/// One excerpt of one channel as the file holds it, and where it starts.
pub(super) struct Source<'a> {
    pub start: u64,
    pub samples: &'a [f32],
}

/// Up to [`LANES`] excerpts at [`RATE`], treble raised, sample by sample.
/// Sample 0 falls on a whole number of frames from the start of the file.
struct Batch {
    samples: Vec<Lane>,
}

fn batches(sources: &[Source], sample_rate: u32, shift: f64) -> Vec<Batch> {
    let resampler =
        (sample_rate != RATE || shift != 0.0).then(|| Resampler::new(sample_rate, RATE, shift));
    let read = |source: &Source| -> Option<Vec<f32>> {
        match &resampler {
            Some(resampler) => resampler.read(source.samples, source.start, FRAME, EXCERPT),
            None => {
                let first = (source.start.next_multiple_of(FRAME as u64) - source.start) as usize;
                source
                    .samples
                    .get(first..first + EXCERPT)
                    .map(<[f32]>::to_vec)
            }
        }
    };
    let read: Vec<Vec<f32>> = sources.iter().filter_map(read).collect();
    read.chunks(LANES)
        .map(|excerpts| {
            let mut samples = vec![[0.0; LANES]; EXCERPT - 1];
            for (l, excerpt) in excerpts.iter().enumerate() {
                for (lane, pair) in samples.iter_mut().zip(excerpt.windows(2)) {
                    lane[l] = pair[1] - EMPHASIS * pair[0];
                }
            }
            Batch { samples }
        })
        .collect()
}

/// Which lines of a frame are loud, as 1 or 0.
type Loud = Vec<Lane>;

struct Scanner {
    transform: Transform,
    work: Work,
    noise: [f32; FRAME],
}

impl Scanner {
    /// The coefficients, in noise units, of frame `frame` of a batch at
    /// `alignment`. The first sample of a batch is sample 1 of its excerpt.
    fn lines(&mut self, batch: &Batch, frame: usize, alignment: usize) -> &[Lane] {
        let first = frame * FRAME + (alignment + FRAME - 1) % FRAME;
        let samples = &batch.samples[first..first + SPAN];
        self.transform.lines(|i| samples[i], &mut self.work);
        for (line, noise) in self.work.lines.iter_mut().zip(&self.noise) {
            for value in line {
                *value /= noise;
            }
        }
        &self.work.lines
    }

    fn loud(&mut self, batch: &Batch, frame: usize) -> Loud {
        let mut power = vec![[0.0f32; LANES]; CODED_LINES - FIRST_LINE];
        for alignment in (0..FRAME).step_by(PROBE) {
            let lines = self.lines(batch, frame, alignment);
            for (sum, line) in power.iter_mut().zip(&lines[FIRST_LINE..CODED_LINES]) {
                for l in 0..LANES {
                    sum[l] += line[l] * line[l];
                }
            }
        }
        let limit = LOUD * LOUD * (FRAME / PROBE) as f32;
        power
            .into_iter()
            .map(|sum| sum.map(|v| f32::from(u8::from(v >= limit))))
            .collect()
    }

    /// Loud lines that are zero at `alignment`, over the lanes.
    fn zeros(&mut self, batch: &Batch, loud: &Loud, frame: usize, alignment: usize) -> f64 {
        let lines = self.lines(batch, frame, alignment);
        let mut zeros = [0.0f32; LANES];
        for (line, loud) in lines[FIRST_LINE..CODED_LINES].iter().zip(loud) {
            for l in 0..LANES {
                zeros[l] += f32::from(u8::from(line[l].abs() < ZERO)) * loud[l];
            }
        }
        f64::from(zeros.iter().sum::<f32>())
    }

    /// The level above the coded band at the alignment transformed last, in
    /// dB, added up over the lanes.
    fn splash(&self) -> f64 {
        let mut power = [0.0f32; LANES];
        for line in &self.work.lines[SPLASH] {
            for l in 0..LANES {
                power[l] += line[l] * line[l];
            }
        }
        power
            .iter()
            .map(|sum| 10.0 * f64::from(sum / SPLASH.len() as f32 + 1e-3).log10())
            .sum()
    }
}

/// What the scan made of the alignments.
#[derive(Debug, Clone, Copy, PartialEq)]
pub(super) struct Frames {
    pub verdict: Verdict,
    /// The peak of the zeros above its surroundings, in robust deviations.
    pub score: f64,
    /// That peak against the highest share of zeros away from it.
    pub ratio: f64,
    /// How far the splash sinks below its median, in robust deviations.
    pub splash: f64,
    /// Samples at [`RATE`] from the start of the file to a frame.
    pub offset: f64,
    /// The score and ratio this peak must reach to count as found.
    pub needed: (f64, f64),
}

impl Frames {
    fn new((score, ratio): (f64, f64), offset: f64, splash: f64, lowest: usize) -> Self {
        let apart = (offset - lowest as f64).abs();
        let apart = apart.min(FRAME as f64 - apart);
        let needed = if splash < SPLASH_LOW || apart > FINE_REACH as f64 + 1.0 {
            FOUND_ALONE
        } else if apart > 1.0 {
            FOUND_NEAR_SPLASH
        } else {
            FOUND_AT_SPLASH
        };
        let mut frames = Self {
            verdict: Verdict::None,
            score,
            ratio,
            splash,
            offset,
            needed,
        };
        if frames.strength() >= 1.0 {
            frames.verdict = Verdict::Found;
        } else if splash >= SPLASH_HINT || (score >= HINT.0 && ratio >= HINT.1) {
            frames.verdict = Verdict::Suspected;
        }
        frames
    }

    /// How far the peak stands out against what it takes: 1 is enough.
    pub(super) fn strength(&self) -> f64 {
        strength((self.score, self.ratio), self.needed)
    }
}

/// The shares of zeros over all alignments, to judge a peak against. They
/// drift with the music under the window; a grid is one alignment wide.
struct Spread {
    /// The median around each alignment.
    drift: Vec<f64>,
    peak: usize,
    deviation: f64,
    highest: f64,
}

impl Spread {
    fn of(values: &[f64]) -> Self {
        let count = values.len();
        let around = |at: usize, reach: usize| {
            (0..=2 * reach).map(move |i| (at + count + i - reach) % count)
        };
        let drift: Vec<f64> = (0..count)
            .map(|at| median_of(around(at, DRIFT_REACH).map(|i| values[i]).collect()))
            .collect();
        let risen: Vec<f64> = values.iter().zip(&drift).map(|(v, d)| v - d).collect();
        let peak = highest(&risen);
        let mut away = risen.clone();
        for at in around(peak, 2) {
            away[at] = 0.0;
        }
        Self {
            drift,
            peak,
            deviation: 1.4826 * median_of(risen.iter().map(|v| v.abs()).collect()),
            highest: away[highest(&away)],
        }
    }

    /// Score and ratio of a share of zeros at an alignment.
    fn judge(&self, value: f64, alignment: usize) -> (f64, f64) {
        let risen = value - self.drift[alignment];
        (
            risen / (self.deviation + 1e-4),
            (risen + 1e-3) / (self.highest + 1e-3),
        )
    }
}

fn highest(values: &[f64]) -> usize {
    (0..values.len()).fold(0, |best, a| if values[a] > values[best] { a } else { best })
}

fn median_of(mut values: Vec<f64>) -> f64 {
    super::super::evidence::median_in_place(&mut values)
}

/// Looks for the frame grid in `sources`, excerpts at `sample_rate` of one
/// or two channels. `None` when the audio is too quiet up high to say.
pub(super) fn scan(
    sources: &[Source],
    sample_rate: u32,
    check: &dyn Fn() -> Result<(), String>,
) -> Result<Option<Frames>, String> {
    let mut scanner = Scanner {
        transform: Transform::new(),
        work: Work::new(),
        noise: noise(),
    };
    let whole = batches(sources, sample_rate, 0.0);
    let mut loud: Vec<[Loud; FRAMES]> = Vec::with_capacity(whole.len());
    for batch in &whole {
        check()?;
        loud.push(std::array::from_fn(|frame| scanner.loud(batch, frame)));
    }
    let total: f64 = loud
        .iter()
        .flatten()
        .flatten()
        .flatten()
        .map(|v| f64::from(*v))
        .sum();
    if total < MIN_LOUD {
        return Ok(None);
    }

    let mut zeros = vec![0.0f64; FRAME];
    let mut splash = vec![0.0f64; FRAME];
    for (batch, loud) in whole.iter().zip(&loud) {
        for alignment in 0..FRAME {
            if alignment % 64 == 0 {
                check()?;
            }
            for (frame, loud) in loud.iter().enumerate() {
                zeros[alignment] += scanner.zeros(batch, loud, frame, alignment) / total;
                splash[alignment] += scanner.splash();
            }
        }
    }
    let spread = Spread::of(&zeros);

    let lanes = (whole.len() * FRAMES * LANES) as f64;
    let sunk: Vec<f64> = splash.iter().map(|sum| -sum / lanes).collect();
    let lowest = highest(&sunk);
    let sunk_median = median_of(sunk.clone());
    let sunk_deviation = 1.4826 * median_of(sunk.iter().map(|v| (v - sunk_median).abs()).collect());
    let splash = (sunk[lowest] - sunk_median) / (sunk_deviation + 0.05);
    let peak = spread.judge(zeros[spread.peak], spread.peak);
    let mut frames = Frames::new(peak, spread.peak as f64, splash, lowest);
    if frames.verdict != Verdict::Found && splash >= SPLASH_LOW {
        for step in 1..FINE_STEPS {
            check()?;
            let shift = step as f64 / FINE_STEPS as f64;
            let between = batches(sources, sample_rate, shift);
            for near in 0..=2 * FINE_REACH {
                let alignment = (lowest + FRAME + near - FINE_REACH) % FRAME;
                let mut share = 0.0;
                for (batch, loud) in between.iter().zip(&loud) {
                    for (frame, loud) in loud.iter().enumerate() {
                        share += scanner.zeros(batch, loud, frame, alignment) / total;
                    }
                }
                let peak = spread.judge(share, alignment);
                let closer = Frames::new(peak, alignment as f64 + shift, splash, lowest);
                if closer.strength() > frames.strength() {
                    frames = closer;
                }
            }
        }
    }
    Ok(Some(frames))
}

#[cfg(test)]
pub(in crate::media::hires) mod testing {
    use super::*;

    /// The window from its first sample that is not zero.
    fn window(i: usize) -> f64 {
        slope().get(i.min(SPAN - 1 - i)).copied().unwrap_or(1.0)
    }

    /// The transform by its definition: `table[k][i]` is what sample `i` of
    /// the window adds to line `k`.
    pub(super) fn table(lines: usize) -> Vec<Vec<f64>> {
        let scale = (2.0 / FRAME as f64).sqrt();
        let window: Vec<f64> = (0..SPAN).map(window).collect();
        let turns: Vec<f64> = (0..8 * FRAME)
            .map(|turn| (PI * turn as f64 / (4 * FRAME) as f64).cos())
            .collect();
        (0..lines)
            .map(|k| {
                (0..SPAN)
                    .map(|i| {
                        let turn = (2 * (LEAD + i) + 1 + FRAME) * (2 * k + 1);
                        scale * window[i] * turns[turn % turns.len()]
                    })
                    .collect()
            })
            .collect()
    }

    /// `signal`, at 48 kHz, as Opus leaves it when bits are scarce: frames
    /// from sample `offset` on, each coefficient rounded to a multiple of
    /// twice the level around it, and nothing above 20 kHz.
    pub(in crate::media::hires) fn through_celt(signal: &[f64], offset: usize) -> Vec<f64> {
        const BAND: usize = 40;
        let emphasis = f64::from(EMPHASIS);
        let table = table(CODED_LINES);
        let mut raised = signal.to_vec();
        for (value, before) in raised[1..].iter_mut().zip(signal) {
            *value -= emphasis * before;
        }
        let mut out = vec![0.0; signal.len()];
        for start in (offset..=signal.len() - SPAN).step_by(FRAME) {
            let input = &raised[start..start + SPAN];
            let mut lines: Vec<f64> = table
                .iter()
                .map(|wave| wave.iter().zip(input).map(|(w, v)| w * v).sum())
                .collect();
            for band in lines.chunks_mut(BAND) {
                let power: f64 = band.iter().map(|line| line * line).sum();
                let step = 2.0 * (power / BAND as f64).sqrt();
                for line in band {
                    *line = (*line / step).round() * step;
                }
            }
            for (wave, line) in table.iter().zip(&lines) {
                for (value, w) in out[start..].iter_mut().zip(wave) {
                    *value += w * line;
                }
            }
        }
        for n in 1..out.len() {
            out[n] += emphasis * out[n - 1];
        }
        out
    }
}

#[cfg(test)]
mod tests {
    use super::super::layer3::testing::lcg;
    use super::*;

    fn noise(len: usize, seed: u32) -> Vec<f64> {
        lcg(len, seed)
            .iter()
            .map(|v| f64::from(*v) / 131_072.0)
            .collect()
    }

    /// What a scan makes of six excerpts of `signal`, rounded to 16 bits.
    fn scanned(signal: &[f64]) -> Option<Frames> {
        let rounded: Vec<f32> = signal
            .iter()
            .map(|v| ((v * 32_768.0).round() / 32_768.0) as f32)
            .collect();
        let sources: Vec<Source> = (1..7)
            .map(|i| i * 4_608)
            .map(|start| Source {
                start: start as u64,
                samples: &rounded[start..start + 4_608],
            })
            .collect();
        scan(&sources, RATE, &|| Ok(())).expect("scan")
    }

    #[test]
    fn the_transform_is_the_one_the_codec_defines() {
        let input = noise(SPAN, 5);
        let mut work = Work::new();
        // A different signal in every lane.
        let lane = |i: usize| std::array::from_fn(|l| input[(i + 7 * l) % SPAN] as f32);
        Transform::new().lines(lane, &mut work);
        for (k, wave) in testing::table(FRAME).iter().enumerate() {
            for l in [0, LANES - 1] {
                let expected: f64 = (0..SPAN).map(|i| wave[i] * f64::from(lane(i)[l])).sum();
                let line = f64::from(work.lines[k][l]);
                assert!((line - expected).abs() < 1e-4, "{k}: {line} {expected}");
            }
        }
    }

    #[test]
    fn the_frame_grid_is_found_where_it_lies() {
        for offset in [1, 648] {
            let coded = testing::through_celt(&noise(9 * 4_608, 21), offset);
            let frames = scanned(&coded).expect("enough audio");
            assert_eq!(frames.verdict, Verdict::Found, "{frames:?}");
            assert_eq!(frames.offset, offset as f64, "{frames:?}");
        }
    }

    #[test]
    fn audio_that_was_never_coded_shows_no_grid() {
        let frames = scanned(&noise(9 * 4_608, 33)).expect("enough audio");
        assert_eq!(frames.verdict, Verdict::None, "{frames:?}");
        assert!(
            frames.score < 6.0 && frames.splash < SPLASH_LOW,
            "{frames:?}"
        );
    }

    #[test]
    fn a_peak_away_from_the_splash_must_stand_out_further() {
        let verdict =
            |peak, offset, splash, lowest| Frames::new(peak, offset, splash, lowest).verdict;
        // The splash agrees, also across the end of a frame.
        assert_eq!(verdict((9.0, 1.3), 648.0, 5.0, 648), Verdict::Found);
        assert_eq!(verdict((9.0, 1.7), 0.5, 5.0, 950), Verdict::Found);
        assert_eq!(verdict((9.0, 1.3), 0.5, 5.0, 950), Verdict::None);
        // A peak by chance, as another codec's audio has had.
        assert_eq!(verdict((9.2, 1.63), 812.0, 1.7, 854), Verdict::None);
        assert_eq!(verdict((9.2, 1.63), 812.0, 5.0, 854), Verdict::None);
        assert_eq!(verdict((11.7, 3.1), 649.0, 1.6, 619), Verdict::Suspected);
        assert_eq!(verdict((24.8, 5.3), 648.0, 1.6, 300), Verdict::Found);
        assert_eq!(verdict((3.0, 1.1), 700.0, 9.0, 100), Verdict::Suspected);
    }

    #[test]
    fn audio_without_treble_is_not_judged() {
        let hum: Vec<f64> = (0..9 * 4_608)
            .map(|i| 0.4 * (2.0 * PI * 200.0 * i as f64 / f64::from(RATE)).sin())
            .collect();
        assert_eq!(scanned(&hum), None);
    }
}
