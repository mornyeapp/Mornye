//! The small steps between the matrix products. Written so the compiler can
//! turn every loop into vector instructions.

/// Half precision to single, for the numbers a model holds (no infinities).
pub fn widen(half: u16) -> f32 {
    let bits = u32::from(half);
    // The exponents of the two formats start 112 apart.
    let size = f32::from_bits((bits & 0x7fff) << 13) * f32::from_bits((127 + 112) << 23);
    f32::from_bits(size.to_bits() | (bits & 0x8000) << 16)
}

/// The Gaussian error linear unit, right to about one millionth.
#[inline(always)]
fn gelu(x: f32) -> f32 {
    let near = x.clamp(-5.6, 5.6);
    let u = near * near;
    let over = (((8.571_792e-6 * u + 4.871_426_5e-4) * u + 6.672_324_6e-3) * u + 6.494_491_5e-2)
        * u
        + 0.398_945_36;
    let under = ((((6.879_157e-7 * u + 1.748_320_4e-4) * u + 3.720_055_3e-3) * u + 4.664_513_5e-2)
        * u
        + 0.329_467_4)
        * u
        + 1.0;
    x * (0.5 + near * over / under)
}

pub fn gelu_all(data: &mut [f32]) {
    for value in data {
        *value = gelu(*value);
    }
}

/// `e` to the power of `x`, for `x` up to 80; small ones end at zero.
#[inline(always)]
fn exp(x: f32) -> f32 {
    // Adding this leaves the nearest whole number in the lowest bits.
    const ROUND: f32 = 12_582_912.0;
    let x = x.max(-87.0);
    let shifted = x * std::f32::consts::LOG2_E + ROUND;
    let whole = shifted - ROUND;
    let r = x - whole * 0.693_359_4 + whole * 2.121_944_4e-4;
    let part = ((((1.987_569_1e-4 * r + 1.398_199_9e-3) * r + 8.333_452e-3) * r + 4.166_579_6e-2)
        * r
        + 0.166_666_66)
        * r
        + 0.5;
    let part = (part * r + 1.0) * r + 1.0;
    f32::from_bits(part.to_bits().wrapping_add(shifted.to_bits() << 23))
}

/// How far open a gate is, from 0 to 1.
#[inline(always)]
pub fn sigmoid(x: f32) -> f32 {
    1.0 / (1.0 + exp(-x.clamp(-40.0, 40.0)))
}

/// Turns scores into shares that add up to one.
pub fn softmax(row: &mut [f32]) {
    let most = fold(row, f32::MIN, f32::max);
    for value in row.iter_mut() {
        *value = exp(*value - most);
    }
    let whole = 1.0 / fold(row, 0.0, |a, b| a + b);
    for value in row {
        *value *= whole;
    }
}

/// Joins numbers in eight lanes, which the compiler may not do by itself.
#[inline(always)]
fn fold(data: &[f32], start: f32, join: impl Fn(f32, f32) -> f32) -> f32 {
    let mut lanes = [start; 8];
    let (chunks, rest) = data.as_chunks::<8>();
    for chunk in chunks {
        for (lane, value) in lanes.iter_mut().zip(chunk) {
            *lane = join(*lane, *value);
        }
    }
    let rest = rest.iter().fold(start, |a, b| join(a, *b));
    lanes.into_iter().fold(rest, join)
}

/// Sum and sum of squares, enough to know the mean and the spread.
#[derive(Clone, Copy, Default)]
pub struct Stats {
    pub count: usize,
    pub sum: f64,
    pub squares: f64,
}

impl Stats {
    pub fn add(&mut self, data: &[f32]) {
        self.count += data.len();
        self.sum += f64::from(fold(data, 0.0, |a, b| a + b));
        self.squares += f64::from(fold_squares(data));
    }

    pub fn join(&mut self, other: Self) {
        self.count += other.count;
        self.sum += other.sum;
        self.squares += other.squares;
    }

    pub fn mean(self) -> f32 {
        (self.sum / self.count as f64) as f32
    }

    /// The variance with `count - less` in the divisor.
    pub fn variance(self, less: usize) -> f32 {
        let count = self.count as f64;
        ((self.squares - self.sum * self.sum / count).max(0.0) / (count - less as f64)) as f32
    }
}

fn fold_squares(data: &[f32]) -> f32 {
    let mut lanes = [0.0f32; 8];
    let (chunks, rest) = data.as_chunks::<8>();
    for chunk in chunks {
        for (lane, value) in lanes.iter_mut().zip(chunk) {
            *lane += value * value;
        }
    }
    lanes.iter().sum::<f32>() + rest.iter().map(|v| v * v).sum::<f32>()
}

/// What a normalization layer does to one channel: `x * scale + shift`.
#[derive(Clone, Copy)]
pub struct Norm {
    over: f32,
    mean: f32,
}

impl Norm {
    const LEAST: f32 = 1e-5;

    pub fn of(stats: Stats) -> Self {
        Self {
            over: 1.0 / (stats.variance(0) + Self::LEAST).sqrt(),
            mean: stats.mean(),
        }
    }

    pub fn channel(self, weight: f32, bias: f32) -> (f32, f32) {
        let scale = self.over * weight;
        (scale, bias - self.mean * scale)
    }
}

/// `out = in * weight + bias` after bringing the row to mean 0, spread 1.
pub fn layer_norm(input: &[f32], weight: &[f32], bias: &[f32], out: &mut [f32]) {
    let mut stats = Stats::default();
    stats.add(input);
    let norm = Norm::of(stats);
    for (((out, x), weight), bias) in out.iter_mut().zip(input).zip(weight).zip(bias) {
        *out = (*x - norm.mean) * norm.over * *weight + *bias;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn half_precision_widens_exactly() {
        for (half, want) in [
            (0x0000, 0.0),
            (0x3c00, 1.0),
            (0xc000, -2.0),
            (0x3555, 0.333_251_95),
            (0x0001, 5.960_464_5e-8),
            (0x83ff, -6.097_555e-5),
            (0x7bff, 65504.0),
        ] {
            assert_eq!(widen(half), want, "{half:x}");
        }
    }

    #[test]
    fn the_activation_is_the_exact_one() {
        // From the error function: x, x * (1 + erf(x / sqrt 2)) / 2.
        for (x, want) in [
            (-8.0, 0.0),
            (-3.0, -0.004_049_694),
            (-0.75, -0.169_970_51),
            (0.0, 0.0),
            (0.5, 0.345_731_23),
            (2.0, 1.954_499_7),
            (30.0, 30.0),
        ] {
            let error = (gelu(x) - want).abs() / x.abs().max(1.0);
            assert!(error < 2e-6, "{x}: {} {want}", gelu(x));
        }
    }

    #[test]
    fn shares_add_up_to_one() {
        let mut row: Vec<f32> = (0..1000).map(|i| (i % 37) as f32 * 0.9 - 700.0).collect();
        let want: Vec<f64> = (0..1000)
            .map(|i| ((i % 37) as f64 * 0.9 - 32.4).exp())
            .collect();
        let whole: f64 = want.iter().sum();
        softmax(&mut row);
        for (got, want) in row.iter().zip(want) {
            assert!((*got as f64 - want / whole).abs() < 1e-6);
        }
    }

    #[test]
    fn a_normalized_row_has_mean_zero_and_spread_one() {
        let input: Vec<f32> = (0..100).map(|i| (i * i % 71) as f32 + 40.0).collect();
        let mut out = vec![0.0; 100];
        layer_norm(&input, &[1.0; 100], &[0.0; 100], &mut out);
        let mut stats = Stats::default();
        stats.add(&out);
        assert!(stats.mean().abs() < 1e-5 && (stats.variance(0) - 1.0).abs() < 1e-4);
    }
}
