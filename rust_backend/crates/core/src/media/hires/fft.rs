//! In-place iterative Cooley-Tukey FFT with precomputed contiguous stage
//! twiddles and bit-reversal permutation, reused across all STFT frames.
//! Also provides a real-to-complex transform using an N/2-point complex FFT
//! so real audio frames run in half the flops while agreeing bin for bin.

pub struct Radix2Fft {
    n: usize,
    stage_re: Vec<f64>,
    stage_im: Vec<f64>,
    reversed: Vec<usize>,
    half: Option<Box<Radix2Fft>>,
    real_re: Vec<f64>,
    real_im: Vec<f64>,
}

impl Radix2Fft {
    /// `n` must be a power of two.
    pub fn new(n: usize) -> Self {
        let mut stage_re = Vec::with_capacity(n.saturating_sub(1));
        let mut stage_im = Vec::with_capacity(n.saturating_sub(1));
        let mut size = 2;
        while size <= n {
            let half = size / 2;
            for k in 0..half {
                let angle = -2.0 * std::f64::consts::PI * k as f64 / size as f64;
                stage_re.push(angle.cos());
                stage_im.push(angle.sin());
            }
            size <<= 1;
        }
        let shift = usize::BITS - n.trailing_zeros();
        let reversed = (0..n)
            .map(|i| i.reverse_bits().checked_shr(shift).unwrap_or(0))
            .collect();
        let (half, real_re, real_im) = if n >= 4 {
            let m = n / 2;
            let mut r_re = Vec::with_capacity(m / 2 + 1);
            let mut r_im = Vec::with_capacity(m / 2 + 1);
            for k in 0..=m / 2 {
                let angle = -2.0 * std::f64::consts::PI * k as f64 / n as f64;
                r_re.push(angle.cos());
                r_im.push(angle.sin());
            }
            (Some(Box::new(Self::new_core(m))), r_re, r_im)
        } else {
            (None, Vec::new(), Vec::new())
        };
        Self {
            n,
            stage_re,
            stage_im,
            reversed,
            half,
            real_re,
            real_im,
        }
    }

    fn new_core(n: usize) -> Self {
        let mut stage_re = Vec::with_capacity(n.saturating_sub(1));
        let mut stage_im = Vec::with_capacity(n.saturating_sub(1));
        let mut size = 2;
        while size <= n {
            let half = size / 2;
            for k in 0..half {
                let angle = -2.0 * std::f64::consts::PI * k as f64 / size as f64;
                stage_re.push(angle.cos());
                stage_im.push(angle.sin());
            }
            size <<= 1;
        }
        let shift = usize::BITS - n.trailing_zeros();
        Self {
            n,
            stage_re,
            stage_im,
            reversed: (0..n)
                .map(|i| i.reverse_bits().checked_shr(shift).unwrap_or(0))
                .collect(),
            half: None,
            real_re: Vec::new(),
            real_im: Vec::new(),
        }
    }

    pub fn transform(&self, re: &mut [f64], im: &mut [f64]) {
        for (i, &j) in self.reversed.iter().enumerate() {
            if i < j {
                re.swap(i, j);
                im.swap(i, j);
            }
        }
        let mut size = 2;
        let mut offset = 0;
        while size <= self.n {
            let half = size / 2;
            let w_re_slice = &self.stage_re[offset..offset + half];
            let w_im_slice = &self.stage_im[offset..offset + half];
            for start in (0..self.n).step_by(size) {
                for k in 0..half {
                    let w_re = w_re_slice[k];
                    let w_im = w_im_slice[k];
                    let a = start + k;
                    let b = a + half;
                    let rb = re[b];
                    let ib = im[b];
                    let t_re = w_re * rb - w_im * ib;
                    let t_im = w_re * ib + w_im * rb;
                    let ra = re[a];
                    let ia = im[a];
                    re[b] = ra - t_re;
                    im[b] = ia - t_im;
                    re[a] = ra + t_re;
                    im[a] = ia + t_im;
                }
            }
            offset += half;
            size <<= 1;
        }
    }

    /// Computes the first `n / 2 + 1` complex bins of an `n`-point real signal
    /// stored in `re[0..n]`. On return, `re[0..=n/2]` and `im[0..=n/2]` hold
    /// the real and imaginary parts of bins `0..=n/2`.
    pub fn transform_real(&self, re: &mut [f64], im: &mut [f64]) {
        let Some(half_fft) = self.half.as_deref() else {
            im[..self.n].fill(0.0);
            self.transform(re, im);
            return;
        };
        let m = self.n / 2;
        // Pack even samples into re[0..m] and odd samples into im[0..m].
        for k in 0..m {
            let even = re[2 * k];
            let odd = re[2 * k + 1];
            re[k] = even;
            im[k] = odd;
        }
        half_fft.transform(&mut re[..m], &mut im[..m]);

        // Unpack bins 0 and m (Nyquist).
        let z0_re = re[0];
        let z0_im = im[0];
        re[0] = z0_re + z0_im;
        im[0] = 0.0;
        re[m] = z0_re - z0_im;
        im[m] = 0.0;

        // Unpack conjugate pairs (k, m - k) for 1 <= k < m / 2.
        let quarter = m / 2;
        for k in 1..quarter {
            let mk = m - k;
            let zk_re = re[k];
            let zk_im = im[k];
            let zmk_re = re[mk];
            let zmk_im = im[mk];

            let even_re = 0.5 * (zk_re + zmk_re);
            let even_im = 0.5 * (zk_im - zmk_im);
            let odd_re = 0.5 * (zk_im + zmk_im);
            let odd_im = -0.5 * (zk_re - zmk_re);

            let w_re = self.real_re[k];
            let w_im = self.real_im[k];
            let t_re = w_re * odd_re - w_im * odd_im;
            let t_im = w_re * odd_im + w_im * odd_re;

            re[k] = even_re + t_re;
            im[k] = even_im + t_im;
            re[mk] = even_re - t_re;
            im[mk] = t_im - even_im;
        }
        if quarter > 0 {
            im[quarter] = -im[quarter];
        }
    }
}

#[cfg(test)]
mod tests {
    use super::Radix2Fft;

    #[test]
    fn transform_real_matches_complex_fft() {
        for n in [2, 4, 8, 16, 256, 1024, 4096] {
            let fft = Radix2Fft::new(n);
            let input: Vec<f64> = (0..n)
                .map(|i| ((i * 7919 % 65537) as f64 - 32768.0) / 32768.0)
                .collect();
            let mut re_full = input.clone();
            let mut im_full = vec![0.0; n];
            fft.transform(&mut re_full, &mut im_full);

            let mut re_real = input;
            let mut im_real = vec![123.456; n];
            fft.transform_real(&mut re_real, &mut im_real);

            for k in 0..=n / 2 {
                assert!(
                    (re_real[k] - re_full[k]).abs() < 1e-11,
                    "n={n} bin={k} re mismatch: {} vs {}",
                    re_real[k],
                    re_full[k]
                );
                assert!(
                    (im_real[k] - im_full[k]).abs() < 1e-11,
                    "n={n} bin={k} im mismatch: {} vs {}",
                    im_real[k],
                    im_full[k]
                );
            }
        }
    }
}
