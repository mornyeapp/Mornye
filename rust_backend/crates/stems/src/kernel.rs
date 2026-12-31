//! Matrix products, where nearly all the time of the network goes.
#![allow(unsafe_code)]

use crate::pool::Scratch;

/// A matrix read from `data` with its own distance between rows and columns.
#[derive(Clone, Copy)]
pub struct Mat<'a> {
    pub data: &'a [f32],
    pub row: usize,
    pub col: usize,
}

impl<'a> Mat<'a> {
    pub fn rows(data: &'a [f32], row: usize) -> Self {
        Self { data, row, col: 1 }
    }

    /// The same numbers with rows and columns swapped.
    pub fn flipped(self) -> Self {
        Self {
            data: self.data,
            row: self.col,
            col: self.row,
        }
    }
}

/// Memory a thread reuses from product to product.
#[cfg_attr(all(target_vendor = "apple", not(test)), expect(dead_code))]
pub struct Packs {
    a: Vec<f32>,
    b: Vec<f32>,
    halves: [Vec<u16>; 2],
    #[cfg_attr(not(target_arch = "aarch64"), allow(dead_code))]
    exact: bool,
}

impl Scratch for Packs {
    fn new(exact: bool) -> Self {
        Self {
            a: Vec::new(),
            b: Vec::new(),
            halves: Default::default(),
            exact,
        }
    }
}

/// `out = a * b`, with `a` of m by k and `b` of k by n. The rows of `out` lie
/// `row` apart.
#[allow(clippy::too_many_arguments)]
pub fn multiply(
    m: usize,
    k: usize,
    n: usize,
    a: Mat,
    b: Mat,
    out: &mut [f32],
    row: usize,
    packs: &mut Packs,
) {
    if m == 0 || n == 0 {
        return;
    }
    assert!(k > 0 && row >= n && out.len() >= (m - 1) * row + n);
    assert!(a.data.len() > (m - 1) * a.row + (k - 1) * a.col);
    assert!(b.data.len() > (k - 1) * b.row + (n - 1) * b.col);
    backend::multiply(m, k, n, a, b, out, row, packs);
}

/// Whether this processor is quick enough at arithmetic to try at all.
pub fn is_supported() -> bool {
    backend::is_supported()
}

#[cfg(target_vendor = "apple")]
mod backend {
    use super::{Mat, Packs};
    use std::ffi::c_int;

    #[link(name = "Accelerate", kind = "framework")]
    unsafe extern "C" {
        fn cblas_sgemm(
            order: c_int,
            flip_a: c_int,
            flip_b: c_int,
            m: c_int,
            n: c_int,
            k: c_int,
            alpha: f32,
            a: *const f32,
            a_row: c_int,
            b: *const f32,
            b_row: c_int,
            beta: f32,
            c: *mut f32,
            c_row: c_int,
        );
    }

    pub fn is_supported() -> bool {
        true
    }

    /// The distance between rows, and whether the matrix has to be flipped.
    fn layout(mat: Mat) -> (c_int, c_int) {
        const AS_IT_IS: c_int = 111;
        const FLIPPED: c_int = 112;
        if mat.col == 1 {
            (mat.row as c_int, AS_IT_IS)
        } else {
            assert_eq!(mat.row, 1);
            (mat.col as c_int, FLIPPED)
        }
    }

    #[allow(clippy::too_many_arguments)]
    pub fn multiply(
        m: usize,
        k: usize,
        n: usize,
        a: Mat,
        b: Mat,
        out: &mut [f32],
        row: usize,
        _: &mut Packs,
    ) {
        const BY_ROWS: c_int = 101;
        let (a_row, flip_a) = layout(a);
        let (b_row, flip_b) = layout(b);
        // SAFETY: the caller checked that every row and column is inside.
        unsafe {
            cblas_sgemm(
                BY_ROWS,
                flip_a,
                flip_b,
                m as c_int,
                n as c_int,
                k as c_int,
                1.0,
                a.data.as_ptr(),
                a_row,
                b.data.as_ptr(),
                b_row,
                0.0,
                out.as_mut_ptr(),
                row as c_int,
            );
        }
    }
}

#[cfg(not(target_vendor = "apple"))]
mod backend {
    use super::{Mat, Packs, packed};

    pub fn is_supported() -> bool {
        packed::is_supported()
    }

    #[allow(clippy::too_many_arguments)]
    pub fn multiply(
        m: usize,
        k: usize,
        n: usize,
        a: Mat,
        b: Mat,
        out: &mut [f32],
        row: usize,
        packs: &mut Packs,
    ) {
        packed::multiply(m, k, n, a, b, out, row, packs);
    }
}

/// The product for processors without a system library of their own. Both
/// matrices are copied into strips that the innermost loop reads in order.
#[cfg(any(test, not(target_vendor = "apple")))]
mod packed {
    use super::{Mat, Packs};
    #[cfg(target_arch = "aarch64")]
    use crate::math::widen;

    /// Columns of `a` taken at a time, so a strip of `b` stays in the
    /// smallest cache.
    const DEPTH: usize = 256;
    /// Rows of `a` taken at a time, for the second cache.
    const HEIGHT: usize = 96;

    /// A way to add up products for `M` rows and `N` columns at a time.
    pub trait Arithmetic<const M: usize, const N: usize, const TILE: usize> {
        type Number;

        /// The numbers of a packed strip the way [Self::kernel] reads them.
        fn ready<'a>(pack: &'a [f32], spare: &'a mut Vec<u16>) -> &'a [Self::Number];

        /// # Safety
        /// `a` holds `depth * M` numbers and `b` `depth * N`, and the
        /// processor has the instructions.
        unsafe fn kernel(
            depth: usize,
            a: *const Self::Number,
            b: *const Self::Number,
            out: &mut [f32; TILE],
        );
    }

    pub struct Full;

    #[cfg(target_arch = "aarch64")]
    mod arch {
        use core::arch::aarch64::*;
        use core::arch::asm;

        pub const MR: usize = 8;
        pub const NR: usize = 12;
        pub const TILE: usize = MR * NR;

        pub fn is_supported() -> bool {
            true
        }

        /// # Safety
        /// See [super::Arithmetic::kernel].
        pub unsafe fn kernel(depth: usize, a: *const f32, b: *const f32, out: &mut [f32; TILE]) {
            unsafe {
                let mut sum = [[vdupq_n_f32(0.0); 3]; MR];
                for step in 0..depth {
                    let a = a.add(step * MR);
                    let b = b.add(step * NR);
                    let (low, high) = (vld1q_f32(a), vld1q_f32(a.add(4)));
                    let b = [vld1q_f32(b), vld1q_f32(b.add(4)), vld1q_f32(b.add(8))];
                    macro_rules! rows {
                        ($from:expr, $half:expr, $($lane:literal)*) => {$(
                            let row = &mut sum[$from + $lane];
                            row[0] = vfmaq_laneq_f32::<$lane>(row[0], b[0], $half);
                            row[1] = vfmaq_laneq_f32::<$lane>(row[1], b[1], $half);
                            row[2] = vfmaq_laneq_f32::<$lane>(row[2], b[2], $half);
                        )*};
                    }
                    rows!(0, low, 0 1 2 3);
                    rows!(4, high, 0 1 2 3);
                }
                for (row, sum) in sum.iter().enumerate() {
                    for (part, value) in sum.iter().enumerate() {
                        vst1q_f32(out.as_mut_ptr().add(row * NR + part * 4), *value);
                    }
                }
            }
        }

        pub fn has_halves() -> bool {
            std::arch::is_aarch64_feature_detected!("fp16")
        }

        /// # Safety
        /// `a` holds `depth * 8` halves and `b` `depth * 24`, and
        /// [has_halves] said yes.
        pub unsafe fn add_up_halves(
            depth: usize,
            a: *const u16,
            b: *const u16,
            out: &mut [u16; 192],
        ) {
            // SAFETY: the caller promised what is read; `out` is as large as
            // the 24 registers.
            unsafe {
                asm!(
                    ".arch_extension fp16",
                    "movi v8.16b, #0",
                    "movi v9.16b, #0",
                    "movi v10.16b, #0",
                    "movi v11.16b, #0",
                    "movi v12.16b, #0",
                    "movi v13.16b, #0",
                    "movi v14.16b, #0",
                    "movi v15.16b, #0",
                    "movi v16.16b, #0",
                    "movi v17.16b, #0",
                    "movi v18.16b, #0",
                    "movi v19.16b, #0",
                    "movi v20.16b, #0",
                    "movi v21.16b, #0",
                    "movi v22.16b, #0",
                    "movi v23.16b, #0",
                    "movi v24.16b, #0",
                    "movi v25.16b, #0",
                    "movi v26.16b, #0",
                    "movi v27.16b, #0",
                    "movi v28.16b, #0",
                    "movi v29.16b, #0",
                    "movi v30.16b, #0",
                    "movi v31.16b, #0",
                    "2:",
                    "ldr q0, [{a}], #16",
                    "ldp q1, q2, [{b}], #32",
                    "ldr q3, [{b}], #16",
                    "fmla v8.8h, v1.8h, v0.h[0]",
                    "fmla v9.8h, v2.8h, v0.h[0]",
                    "fmla v10.8h, v3.8h, v0.h[0]",
                    "fmla v11.8h, v1.8h, v0.h[1]",
                    "fmla v12.8h, v2.8h, v0.h[1]",
                    "fmla v13.8h, v3.8h, v0.h[1]",
                    "fmla v14.8h, v1.8h, v0.h[2]",
                    "fmla v15.8h, v2.8h, v0.h[2]",
                    "fmla v16.8h, v3.8h, v0.h[2]",
                    "fmla v17.8h, v1.8h, v0.h[3]",
                    "fmla v18.8h, v2.8h, v0.h[3]",
                    "fmla v19.8h, v3.8h, v0.h[3]",
                    "fmla v20.8h, v1.8h, v0.h[4]",
                    "fmla v21.8h, v2.8h, v0.h[4]",
                    "fmla v22.8h, v3.8h, v0.h[4]",
                    "fmla v23.8h, v1.8h, v0.h[5]",
                    "fmla v24.8h, v2.8h, v0.h[5]",
                    "fmla v25.8h, v3.8h, v0.h[5]",
                    "fmla v26.8h, v1.8h, v0.h[6]",
                    "fmla v27.8h, v2.8h, v0.h[6]",
                    "fmla v28.8h, v3.8h, v0.h[6]",
                    "fmla v29.8h, v1.8h, v0.h[7]",
                    "fmla v30.8h, v2.8h, v0.h[7]",
                    "fmla v31.8h, v3.8h, v0.h[7]",
                    "subs {depth}, {depth}, #1",
                    "b.ne 2b",
                    "stp q8, q9, [{out}], #32",
                    "stp q10, q11, [{out}], #32",
                    "stp q12, q13, [{out}], #32",
                    "stp q14, q15, [{out}], #32",
                    "stp q16, q17, [{out}], #32",
                    "stp q18, q19, [{out}], #32",
                    "stp q20, q21, [{out}], #32",
                    "stp q22, q23, [{out}], #32",
                    "stp q24, q25, [{out}], #32",
                    "stp q26, q27, [{out}], #32",
                    "stp q28, q29, [{out}], #32",
                    "stp q30, q31, [{out}], #32",
                    a = inout(reg) a => _,
                    b = inout(reg) b => _,
                    depth = inout(reg) depth => _,
                    out = inout(reg) out.as_mut_ptr() => _,
                    out("v0") _, out("v1") _, out("v2") _, out("v3") _,
                    out("v8") _, out("v9") _, out("v10") _, out("v11") _,
                    out("v12") _, out("v13") _, out("v14") _, out("v15") _,
                    out("v16") _, out("v17") _, out("v18") _, out("v19") _,
                    out("v20") _, out("v21") _, out("v22") _, out("v23") _,
                    out("v24") _, out("v25") _, out("v26") _, out("v27") _,
                    out("v28") _, out("v29") _, out("v30") _, out("v31") _,
                    options(nostack),
                );
            }
        }
    }

    #[cfg(target_arch = "x86_64")]
    mod arch {
        use core::arch::x86_64::*;

        pub const MR: usize = 6;
        pub const NR: usize = 16;
        pub const TILE: usize = MR * NR;

        pub fn is_supported() -> bool {
            is_x86_feature_detected!("avx2") && is_x86_feature_detected!("fma")
        }

        /// # Safety
        /// See [super::Arithmetic::kernel].
        #[target_feature(enable = "avx2,fma")]
        pub unsafe fn kernel(depth: usize, a: *const f32, b: *const f32, out: &mut [f32; TILE]) {
            unsafe {
                let mut sum = [[_mm256_setzero_ps(); 2]; MR];
                for step in 0..depth {
                    let a = a.add(step * MR);
                    let b = b.add(step * NR);
                    let (left, right) = (_mm256_loadu_ps(b), _mm256_loadu_ps(b.add(8)));
                    macro_rules! rows {
                        ($($row:literal)*) => {$(
                            let value = _mm256_broadcast_ss(&*a.add($row));
                            sum[$row][0] = _mm256_fmadd_ps(value, left, sum[$row][0]);
                            sum[$row][1] = _mm256_fmadd_ps(value, right, sum[$row][1]);
                        )*};
                    }
                    rows!(0 1 2 3 4 5);
                }
                for (row, sum) in sum.iter().enumerate() {
                    _mm256_storeu_ps(out.as_mut_ptr().add(row * NR), sum[0]);
                    _mm256_storeu_ps(out.as_mut_ptr().add(row * NR + 8), sum[1]);
                }
            }
        }
    }

    #[cfg(not(any(target_arch = "aarch64", target_arch = "x86_64")))]
    mod arch {
        pub const MR: usize = 4;
        pub const NR: usize = 4;
        pub const TILE: usize = MR * NR;

        /// Other processors only build it.
        pub fn is_supported() -> bool {
            false
        }

        /// # Safety
        /// See [super::Arithmetic::kernel].
        pub unsafe fn kernel(depth: usize, a: *const f32, b: *const f32, out: &mut [f32; TILE]) {
            out.fill(0.0);
            for step in 0..depth {
                for row in 0..MR {
                    for col in 0..NR {
                        let (a, b) = unsafe { (*a.add(step * MR + row), *b.add(step * NR + col)) };
                        out[row * NR + col] += a * b;
                    }
                }
            }
        }
    }

    pub use arch::is_supported;
    use arch::{MR, NR, TILE};

    impl Arithmetic<MR, NR, TILE> for Full {
        type Number = f32;

        fn ready<'a>(pack: &'a [f32], _: &'a mut Vec<u16>) -> &'a [f32] {
            pack
        }

        unsafe fn kernel(depth: usize, a: *const f32, b: *const f32, out: &mut [f32; TILE]) {
            unsafe { arch::kernel(depth, a, b, out) }
        }
    }

    /// Half precision, which ARM processors from 2018 on add up twice as
    /// fast. The numbers are exact to a thousandth, far below what is heard
    /// in the parts, but large ones overflow.
    #[cfg(target_arch = "aarch64")]
    pub struct Half;

    #[cfg(target_arch = "aarch64")]
    impl Arithmetic<8, 24, 192> for Half {
        type Number = u16;

        fn ready<'a>(pack: &'a [f32], spare: &'a mut Vec<u16>) -> &'a [u16] {
            use core::arch::asm;
            if spare.len() < pack.len() {
                spare.resize(pack.len(), 0);
            }
            let halves = &mut spare[..pack.len()];
            let (from, rest) = pack.as_chunks::<8>();
            let (into, _) = halves.as_chunks_mut::<8>();
            assert!(rest.is_empty());
            for (from, into) in from.iter().zip(into) {
                // SAFETY: reads and writes the eight numbers of each side.
                unsafe {
                    asm!(
                        "ldp {low:q}, {high:q}, [{from}]",
                        "fcvtn {low:v}.4h, {low:v}.4s",
                        "fcvtn2 {low:v}.8h, {high:v}.4s",
                        "str {low:q}, [{into}]",
                        from = in(reg) from.as_ptr(),
                        into = in(reg) into.as_mut_ptr(),
                        low = out(vreg) _,
                        high = out(vreg) _,
                        options(nostack, preserves_flags),
                    );
                }
            }
            halves
        }

        unsafe fn kernel(depth: usize, a: *const u16, b: *const u16, out: &mut [f32; 192]) {
            let mut halves = [0u16; 192];
            // SAFETY: reads what the caller promised and writes the 24
            // registers it adds up in.
            unsafe { arch::add_up_halves(depth, a, b, &mut halves) };
            for (out, half) in out.iter_mut().zip(halves) {
                *out = widen(half);
            }
        }
    }

    /// Copies strips of `W` columns, row by row, filled up with zeros.
    fn pack<'a, const W: usize>(
        mat: Mat,
        from: usize,
        depth: usize,
        total: usize,
        out: &'a mut Vec<f32>,
    ) -> &'a [f32] {
        let size = total.div_ceil(W) * W * depth;
        if out.len() < size {
            out.resize(size, 0.0);
        }
        let out = &mut out[..size];
        for (strip, out) in out.chunks_exact_mut(W * depth).enumerate() {
            let start = from * mat.row + strip * W * mat.col;
            let count = W.min(total - strip * W);
            let (lines, _) = out.as_chunks_mut::<W>();
            if count == W && mat.col == 1 {
                for (line, from) in lines.iter_mut().zip(mat.data[start..].chunks(mat.row)) {
                    line.copy_from_slice(&from[..W]);
                }
            } else {
                lines.iter_mut().for_each(|line| line[count..].fill(0.0));
                for column in 0..count {
                    let from = mat.data[start + column * mat.col..].iter().step_by(mat.row);
                    for (line, value) in lines.iter_mut().zip(from) {
                        line[column] = *value;
                    }
                }
            }
        }
        out
    }

    #[allow(clippy::too_many_arguments)]
    pub fn multiply(
        m: usize,
        k: usize,
        n: usize,
        a: Mat,
        b: Mat,
        out: &mut [f32],
        row: usize,
        packs: &mut Packs,
    ) {
        assert!(is_supported());
        #[cfg(target_arch = "aarch64")]
        if !packs.exact && arch::has_halves() {
            return product::<8, 24, 192, Half>(m, k, n, a, b, out, row, packs);
        }
        product::<MR, NR, TILE, Full>(m, k, n, a, b, out, row, packs);
    }

    #[allow(clippy::too_many_arguments)]
    fn product<const M: usize, const N: usize, const TILE: usize, A: Arithmetic<M, N, TILE>>(
        m: usize,
        k: usize,
        n: usize,
        a: Mat,
        b: Mat,
        out: &mut [f32],
        row: usize,
        packs: &mut Packs,
    ) {
        let mut tile = [0.0; TILE];
        let [halves_a, halves_b] = &mut packs.halves;
        for from in (0..k).step_by(DEPTH) {
            let depth = DEPTH.min(k - from);
            let strips = A::ready(pack::<N>(b, from, depth, n, &mut packs.b), halves_b);
            for top in (0..m).step_by(HEIGHT) {
                let height = HEIGHT.min(m - top);
                let block = Mat {
                    data: &a.data[top * a.row..],
                    ..a
                };
                let groups = pack::<M>(block.flipped(), from, depth, height, &mut packs.a);
                let groups = A::ready(groups, halves_a);
                for (strip, b) in strips.chunks_exact(N * depth).enumerate() {
                    let left = strip * N;
                    let width = N.min(n - left);
                    for (group, a) in groups.chunks_exact(M * depth).enumerate() {
                        // SAFETY: both strips were cut to the size it needs,
                        // and the instructions were looked for.
                        unsafe { A::kernel(depth, a.as_ptr(), b.as_ptr(), &mut tile) };
                        let first = top + group * M;
                        for line in 0..M.min(m - first) {
                            let start = (first + line) * row + left;
                            let out = &mut out[start..start + width];
                            let tile = &tile[line * N..line * N + width];
                            if from == 0 {
                                out.copy_from_slice(tile);
                            } else {
                                out.iter_mut().zip(tile).for_each(|(out, add)| *out += add);
                            }
                        }
                    }
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn numbers(count: usize) -> Vec<f32> {
        let mut seed = 7u32;
        (0..count)
            .map(|_| {
                seed = seed.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
                (seed >> 16) as f32 / 65536.0 - 0.5
            })
            .collect()
    }

    #[test]
    fn products_agree_with_the_plain_sum() {
        let mut packs = [false, true].map(Packs::new);
        for (m, k, n) in [
            (1, 1, 1),
            (7, 300, 13),
            (97, 5, 24),
            (16, 513, 12),
            (100, 64, 37),
        ] {
            let (a, b) = (numbers(m * k), numbers(k * n));
            for flip in [false, true] {
                // The same matrix, stored the other way around.
                let stored: Vec<f32> = if flip {
                    (0..m * k).map(|i| a[(i % m) * k + i / m]).collect()
                } else {
                    a.clone()
                };
                let mat = if flip {
                    Mat::rows(&stored, m).flipped()
                } else {
                    Mat::rows(&stored, k)
                };
                let row = n + 3;
                for (way, most) in [(0, 2e-2), (1, 1e-4), (2, 1e-4)] {
                    let mut out = vec![9.0; m * row];
                    let b = Mat::rows(&b, n);
                    match way {
                        2 => multiply(m, k, n, mat, b, &mut out, row, &mut packs[1]),
                        _ => packed::multiply(m, k, n, mat, b, &mut out, row, &mut packs[way]),
                    }
                    for i in 0..m {
                        for j in 0..row {
                            let want = if j < n {
                                (0..k)
                                    .map(|p| a[i * k + p] as f64 * b.data[p * n + j] as f64)
                                    .sum()
                            } else {
                                9.0
                            };
                            assert!((out[i * row + j] as f64 - want).abs() < most);
                        }
                    }
                }
            }
        }
    }
}
