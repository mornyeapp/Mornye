//! The network of Hybrid Transformer Demucs (HTDemucs): one branch reads the
//! spectrum, one the sound itself, and they meet in a transformer.
//!
//! The architecture follows `demucs/htdemucs.py` of Demucs (MIT License).
//! Every frequency of the spectrum and every stretch of the sound is a block
//! of `[channel][time]`, so one thread works on a block without the others.

use crate::Stopped;
use crate::fourier::{self, BINS};
use crate::kernel::{Mat, Packs, multiply};
use crate::math::{Norm, Stats, gelu_all, layer_norm, softmax};
use crate::pool::{Pool, Scratch};
use crate::weights::{ModelError, Weights};
use std::sync::Mutex;
use std::sync::atomic::{AtomicBool, Ordering};

/// Samples the network takes at a time: 7.8 seconds.
pub const SEGMENT: usize = 343_980;
/// Drums, bass, everything else, vocals.
pub const SOURCES: usize = 4;

const FRAMES: usize = SEGMENT.div_ceil(fourier::HOP);
/// Real and imaginary parts of the left and the right channel.
const PARTS: usize = 4;
const LAYERS: usize = 4;
const CHANNELS: [usize; LAYERS] = [48, 96, 192, 384];
/// Rows of the spectrum left where the branches meet.
const LOW_ROWS: usize = BINS >> (2 * LAYERS);
/// Samples of the sound in one block.
const BLOCK: usize = 192;
/// Channels of the transformer.
const WIDTH: usize = 512;
const HIDDEN: usize = 4 * WIDTH;
const HEADS: usize = 8;
const HEAD: usize = WIDTH / HEADS;
const DEPTH: usize = 5;
/// Tokens a thread takes at a time.
const TOKENS: usize = 64;
const KERNEL: usize = 8;
const STRIDE: usize = 4;
const PAD: usize = KERNEL / 4;

/// Blocks of `[channel][length]`: the rows of the spectrum, or the stretches
/// of the sound, whose last one is filled up with zeros.
struct Blocks {
    channels: usize,
    length: usize,
    data: Vec<f32>,
}

impl Blocks {
    fn new(channels: usize, length: usize, count: usize) -> Self {
        Self {
            channels,
            length,
            data: vec![0.0; channels * length * count],
        }
    }

    fn sound(channels: usize, time: usize) -> Self {
        Self::new(channels, BLOCK, time.div_ceil(BLOCK))
    }

    fn size(&self) -> usize {
        self.channels * self.length
    }

    fn row(&self, block: usize, channel: usize) -> &[f32] {
        &self.data[(block * self.channels + channel) * self.length..][..self.length]
    }

    /// Copies `out.len()` samples of a channel from `start` on, across the
    /// blocks of a sound of `time` samples and with zeros around it.
    fn read(&self, time: usize, channel: usize, start: isize, out: &mut [f32]) {
        let mut done = 0;
        while done < out.len() {
            let at = start + done as isize;
            if at < 0 {
                let count = (at.unsigned_abs()).min(out.len() - done);
                out[done..done + count].fill(0.0);
                done += count;
            } else if at as usize >= time {
                out[done..].fill(0.0);
                return;
            } else {
                let at = at as usize;
                let from = at % self.length;
                let count = (self.length - from).min(time - at).min(out.len() - done);
                out[done..done + count]
                    .copy_from_slice(&self.row(at / self.length, channel)[from..from + count]);
                done += count;
            }
        }
    }
}

/// What a thread reuses between blocks.
struct Room {
    packs: Packs,
    input: Vec<f32>,
    middle: Vec<f32>,
    wide: Vec<f32>,
    line: Vec<f32>,
}

impl Scratch for Room {
    fn new(exact: bool) -> Self {
        let empty = Vec::new;
        Self {
            packs: Packs::new(exact),
            input: empty(),
            middle: empty(),
            wide: empty(),
            line: empty(),
        }
    }
}

/// Room for `size` numbers whose old values do not matter.
fn room(data: &mut Vec<f32>, size: usize) -> &mut [f32] {
    if data.len() < size {
        data.resize(size, 0.0);
    }
    &mut data[..size]
}

/// Weights and shifts of one layer.
struct Layer {
    weight: Vec<f32>,
    bias: Vec<f32>,
}

impl Layer {
    fn new(weights: &Weights, name: &str) -> Self {
        Self {
            weight: weights.get(&format!("{name}.weight")),
            bias: weights.get(&format!("{name}.bias")),
        }
    }

    /// Multiplies `input`, rows of `n`, and adds the shifts.
    fn run(&self, input: &[f32], n: usize, out: &mut [f32], packs: &mut Packs) {
        let rows = self.bias.len();
        let depth = self.weight.len() / rows;
        let weight = Mat::rows(&self.weight, depth);
        multiply(rows, depth, n, weight, Mat::rows(input, n), out, n, packs);
        for (out, bias) in out.chunks_exact_mut(n).zip(&self.bias) {
            out.iter_mut().for_each(|out| *out += bias);
        }
    }

    /// The same for a token in every row of `input`.
    fn run_tokens(&self, input: &[f32], out: &mut [f32], packs: &mut Packs) {
        let width = self.bias.len();
        let depth = self.weight.len() / width;
        let count = input.len() / depth;
        let weight = Mat::rows(&self.weight, depth).flipped();
        multiply(
            count,
            depth,
            width,
            Mat::rows(input, depth),
            weight,
            out,
            width,
            packs,
        );
        for out in out.chunks_exact_mut(width) {
            out.iter_mut()
                .zip(&self.bias)
                .for_each(|(out, bias)| *out += bias);
        }
    }
}

/// Scales and shifts every row of `data` the way a group norm does.
fn normalize(data: &mut [f32], length: usize, stats: Stats, layer: &Layer) {
    let norm = Norm::of(stats);
    for ((row, weight), bias) in data
        .chunks_exact_mut(length)
        .zip(&layer.weight)
        .zip(&layer.bias)
    {
        let (scale, shift) = norm.channel(*weight, *bias);
        row.iter_mut()
            .for_each(|value| *value = *value * scale + shift);
    }
}

/// The gated linear unit: the second half of the rows opens the first.
fn gate(input: &[f32], out: &mut [f32]) {
    let (values, gates) = input.split_at(out.len());
    for ((out, value), gate) in out.iter_mut().zip(values).zip(gates) {
        *out = value * crate::math::sigmoid(*gate);
    }
}

/// The two small convolutions with a way around them inside every layer.
struct Residual {
    steps: [ResidualStep; 2],
}

struct ResidualStep {
    narrow: Layer,
    narrow_norm: Layer,
    wide: Layer,
    wide_norm: Layer,
    scale: Vec<f32>,
}

impl Residual {
    fn new(weights: &Weights, name: &str) -> Self {
        let steps = [0, 1].map(|step| {
            let layer = |part| Layer::new(weights, &format!("{name}.dconv.layers.{step}.{part}"));
            ResidualStep {
                narrow: layer(0),
                narrow_norm: layer(1),
                wide: layer(3),
                wide_norm: layer(4),
                scale: weights.get(&format!("{name}.dconv.layers.{step}.6.scale")),
            }
        });
        Self { steps }
    }

    /// For a row of the spectrum, which is normalized by itself.
    fn run_row(&self, data: &mut [f32], length: usize, spare: &mut Room) {
        let channels = data.len() / length;
        let hidden = channels / 8;
        for (step, layers) in self.steps.iter().enumerate() {
            let reach = 1 << step;
            let input = room(&mut spare.input, 3 * data.len());
            for (from, out) in data
                .chunks_exact(length)
                .zip(input.chunks_exact_mut(3 * length))
            {
                let (before, rest) = out.split_at_mut(length);
                let (same, after) = rest.split_at_mut(length);
                before[..reach].fill(0.0);
                before[reach..].copy_from_slice(&from[..length - reach]);
                same.copy_from_slice(from);
                after[..length - reach].copy_from_slice(&from[reach..]);
                after[length - reach..].fill(0.0);
            }
            let middle = room(&mut spare.middle, hidden * length);
            layers.narrow.run(input, length, middle, &mut spare.packs);
            let mut stats = Stats::default();
            stats.add(middle);
            normalize(middle, length, stats, &layers.narrow_norm);
            gelu_all(middle);
            let wide = room(&mut spare.wide, 2 * data.len());
            layers.wide.run(middle, length, wide, &mut spare.packs);
            let mut stats = Stats::default();
            stats.add(wide);
            normalize(wide, length, stats, &layers.wide_norm);
            layers.add_gated(wide, data, length);
        }
    }

    /// For the sound, which is normalized as a whole.
    fn run_sound(&self, pool: &mut Pool, sound: &mut Blocks, time: usize) {
        let channels = sound.channels;
        let hidden = channels / 8;
        for (step, layers) in self.steps.iter().enumerate() {
            let reach = 1isize << step;
            let mut middle = Blocks::sound(hidden, time);
            let from = &*sound;
            let stats = Mutex::new(Stats::default());
            pool.chunks(
                &mut middle.data,
                hidden * BLOCK,
                |spare: &mut Room, block, out| {
                    let input = room(&mut spare.input, 3 * channels * BLOCK);
                    let start = (block * BLOCK) as isize;
                    for (index, row) in input.as_chunks_mut::<BLOCK>().0.iter_mut().enumerate() {
                        let offset = (index % 3) as isize - 1;
                        from.read(time, index / 3, start + offset * reach, row);
                    }
                    layers.narrow.run(input, BLOCK, out, &mut spare.packs);
                    add_stats(&stats, out, time - block * BLOCK);
                },
            );
            let stats = take(stats);
            let mut wide = Blocks::sound(2 * channels, time);
            let wide_stats = Mutex::new(Stats::default());
            let from = &middle;
            pool.chunks(
                &mut wide.data,
                2 * channels * BLOCK,
                |spare: &mut Room, block, out| {
                    let input = room(&mut spare.input, hidden * BLOCK);
                    input.copy_from_slice(&from.data[block * hidden * BLOCK..][..hidden * BLOCK]);
                    normalize(input, BLOCK, stats, &layers.narrow_norm);
                    gelu_all(input);
                    layers.wide.run(input, BLOCK, out, &mut spare.packs);
                    add_stats(&wide_stats, out, time - block * BLOCK);
                },
            );
            let stats = take(wide_stats);
            pool.chunks(
                &mut sound.data,
                channels * BLOCK,
                |spare: &mut Room, block, out| {
                    let size = 2 * channels * BLOCK;
                    let input = room(&mut spare.input, size);
                    input.copy_from_slice(&wide.data[block * size..][..size]);
                    normalize(input, BLOCK, stats, &layers.wide_norm);
                    layers.add_gated(input, out, BLOCK);
                },
            );
        }
    }
}

impl ResidualStep {
    fn add_gated(&self, wide: &[f32], data: &mut [f32], length: usize) {
        let (values, gates) = wide.split_at(data.len());
        let rows = values.chunks_exact(length).zip(gates.chunks_exact(length));
        for ((out, (values, gates)), scale) in
            data.chunks_exact_mut(length).zip(rows).zip(&self.scale)
        {
            for ((out, value), gate) in out.iter_mut().zip(values).zip(gates) {
                *out += scale * value * crate::math::sigmoid(*gate);
            }
        }
    }
}

/// Adds a block of a sound that has `left` samples from this block on.
fn add_stats(stats: &Mutex<Stats>, block: &[f32], left: usize) {
    let mut own = Stats::default();
    for row in block.as_chunks::<BLOCK>().0 {
        own.add(&row[..BLOCK.min(left)]);
    }
    stats
        .lock()
        .unwrap_or_else(|error| error.into_inner())
        .join(own);
}

fn take(stats: Mutex<Stats>) -> Stats {
    stats
        .into_inner()
        .unwrap_or_else(|error| error.into_inner())
}

/// Halves the detail twice over: every output reads eight inputs.
struct Encoder {
    first: Layer,
    rewrite: Layer,
    residual: Residual,
}

impl Encoder {
    fn new(weights: &Weights, name: &str) -> Self {
        Self {
            first: Layer::new(weights, &format!("{name}.conv")),
            rewrite: Layer::new(weights, &format!("{name}.rewrite")),
            residual: Residual::new(weights, name),
        }
    }

    fn run_spectrum(&self, pool: &mut Pool, from: &Blocks) -> Blocks {
        let (channels, length) = (self.first.bias.len(), from.length);
        let rows = from.data.len() / from.size();
        let mut out = Blocks::new(channels, length, rows / STRIDE);
        let size = out.size();
        pool.chunks(&mut out.data, size, |spare: &mut Room, row, out| {
            let mut input = std::mem::take(&mut spare.line);
            let rows_in = room(&mut input, from.channels * KERNEL * length);
            for (index, line) in rows_in.chunks_exact_mut(length).enumerate() {
                match (row * STRIDE + index % KERNEL).checked_sub(PAD) {
                    Some(at) if at < rows => line.copy_from_slice(from.row(at, index / KERNEL)),
                    _ => line.fill(0.0),
                }
            }
            self.first.run(rows_in, length, out, &mut spare.packs);
            gelu_all(out);
            self.residual.run_row(out, length, spare);
            let wide = room(&mut input, 2 * size);
            self.rewrite.run(out, length, wide, &mut spare.packs);
            gate(wide, out);
            spare.line = input;
        });
        out
    }

    fn run_sound(&self, pool: &mut Pool, from: &Blocks, time: usize) -> (Blocks, usize) {
        let channels = self.first.bias.len();
        let time_out = time.div_ceil(STRIDE);
        let mut out = Blocks::sound(channels, time_out);
        let size = out.size();
        pool.chunks(&mut out.data, size, |spare: &mut Room, block, out| {
            let line = room(&mut spare.line, STRIDE * (BLOCK - 1) + KERNEL);
            let input = room(&mut spare.input, from.channels * KERNEL * BLOCK);
            for (channel, rows) in input
                .as_chunks_mut::<{ KERNEL * BLOCK }>()
                .0
                .iter_mut()
                .enumerate()
            {
                let start = (block * BLOCK * STRIDE) as isize - PAD as isize;
                from.read(time, channel, start, line);
                for (tap, row) in rows.as_chunks_mut::<BLOCK>().0.iter_mut().enumerate() {
                    for (out, value) in row.iter_mut().zip(line[tap..].iter().step_by(STRIDE)) {
                        *out = *value;
                    }
                }
            }
            self.first.run(input, BLOCK, out, &mut spare.packs);
            gelu_all(out);
        });
        self.residual.run_sound(pool, &mut out, time_out);
        pool.chunks(&mut out.data, size, |spare: &mut Room, _, out| {
            let wide = room(&mut spare.wide, 2 * size);
            self.rewrite.run(out, BLOCK, wide, &mut spare.packs);
            gate(wide, out);
        });
        (out, time_out)
    }
}

/// The way back up, joined by what the encoder saw at the same detail.
struct Decoder {
    rewrite: Layer,
    residual: Residual,
    /// The transposed convolution as products: every input group gives two
    /// outputs before its place and two after it, read from the group itself
    /// and the one before.
    halves: [Layer; 2],
    ends: bool,
}

impl Decoder {
    fn new(weights: &Weights, name: &str, index: usize) -> Self {
        let last = Layer::new(weights, &format!("{name}.conv_tr"));
        let (inputs, outputs) = (CHANNELS[LAYERS - 1 - index], last.bias.len());
        let mut weight = vec![0.0; last.weight.len()];
        for (at, value) in last.weight.iter().enumerate() {
            let (input, output, tap) = (at / KERNEL / outputs, at / KERNEL % outputs, at % KERNEL);
            let row = tap % STRIDE * outputs + output;
            weight[(row * 2 + tap / STRIDE) * inputs + input] = *value;
        }
        let bias = last.bias.repeat(PAD);
        let (before, after) = weight.split_at(weight.len() / 2);
        Self {
            rewrite: Layer::new(weights, &format!("{name}.rewrite")),
            residual: Residual::new(weights, name),
            halves: [before, after].map(|half| Layer {
                weight: half.to_vec(),
                bias: bias.clone(),
            }),
            ends: index == LAYERS - 1,
        }
    }

    fn channels(&self) -> usize {
        self.halves[0].bias.len() / PAD
    }

    fn run_spectrum(&self, pool: &mut Pool, mut from: Blocks, skip: Blocks) -> Blocks {
        let (channels, length) = (from.channels, from.length);
        let rows = from.data.len() / from.size();
        from.data
            .iter_mut()
            .zip(&skip.data)
            .for_each(|(value, add)| *value += add);
        drop(skip);
        let mut same = Blocks::new(channels, length, rows);
        let size = same.size();
        pool.chunks(&mut same.data, size, |spare: &mut Room, row, out| {
            let mut input = std::mem::take(&mut spare.line);
            let lines = room(&mut input, channels * 9 * length);
            for (index, line) in lines.chunks_exact_mut(length).enumerate() {
                let (channel, tap) = (index / 9, index % 9);
                match (row + tap / 3).checked_sub(1) {
                    Some(at) if at < rows => {
                        shifted(from.row(at, channel), tap as isize % 3 - 1, line);
                    }
                    _ => line.fill(0.0),
                }
            }
            let wide = room(&mut spare.wide, 2 * size);
            self.rewrite.run(lines, length, wide, &mut spare.packs);
            gate(wide, out);
            spare.line = input;
            self.residual.run_row(out, length, spare);
        });
        drop(from);
        let outputs = self.channels();
        let mut out = Blocks::new(outputs, length, rows * STRIDE);
        let size_out = out.size();
        pool.chunks(
            &mut out.data,
            size_out * STRIDE,
            |spare: &mut Room, chunk, out| {
                // The padding cuts off the start of the first group, so a chunk
                // is the second half of one group and the first of the next.
                for (next, out) in out.chunks_exact_mut(size_out * PAD).enumerate() {
                    let input = room(&mut spare.input, 2 * size);
                    for (part, input) in input.chunks_exact_mut(size).enumerate() {
                        match (chunk + next).checked_sub(part) {
                            Some(row) if row < rows => {
                                input.copy_from_slice(&same.data[row * size..][..size]);
                            }
                            _ => input.fill(0.0),
                        }
                    }
                    self.halves[1 - next].run(input, length, out, &mut spare.packs);
                    if !self.ends {
                        gelu_all(out);
                    }
                }
            },
        );
        out
    }

    /// `time_out` is what the encoder read at the next detail.
    fn run_sound(
        &self,
        pool: &mut Pool,
        mut from: Blocks,
        skip: Blocks,
        time: usize,
        time_out: usize,
    ) -> Blocks {
        let channels = from.channels;
        from.data
            .iter_mut()
            .zip(&skip.data)
            .for_each(|(value, add)| *value += add);
        drop(skip);
        let mut same = Blocks::sound(channels, time);
        let size = same.size();
        pool.chunks(&mut same.data, size, |spare: &mut Room, block, out| {
            let input = room(&mut spare.input, 3 * size);
            for (index, row) in input.as_chunks_mut::<BLOCK>().0.iter_mut().enumerate() {
                let start = (block * BLOCK) as isize + (index % 3) as isize - 1;
                from.read(time, index / 3, start, row);
            }
            let wide = room(&mut spare.wide, 2 * size);
            self.rewrite.run(input, BLOCK, wide, &mut spare.packs);
            gate(wide, out);
        });
        drop(from);
        self.residual.run_sound(pool, &mut same, time);
        let outputs = self.channels();
        let mut out = Blocks::sound(outputs, time_out);
        let size_out = out.size();
        pool.chunks(
            &mut out.data,
            size_out * STRIDE,
            |spare: &mut Room, chunk, out| {
                // One group more than fits, for the half cut off by the padding.
                let groups = BLOCK + 1;
                let input = room(&mut spare.input, 2 * channels * groups);
                let (now, before) = input.split_at_mut(channels * groups);
                for (channel, (now, before)) in now
                    .chunks_exact_mut(groups)
                    .zip(before.chunks_exact_mut(groups))
                    .enumerate()
                {
                    let start = (chunk * BLOCK) as isize;
                    same.read(time, channel, start, now);
                    same.read(time, channel, start - 1, before);
                }
                let made = room(&mut spare.middle, outputs * STRIDE * groups);
                let half = outputs * PAD * groups;
                for (layer, made) in self.halves.iter().zip(made.chunks_exact_mut(half)) {
                    layer.run(input, groups, made, &mut spare.packs);
                }
                if !self.ends {
                    gelu_all(made);
                }
                for (block, out) in out.chunks_exact_mut(size_out).enumerate() {
                    for (channel, out) in out.as_chunks_mut::<BLOCK>().0.iter_mut().enumerate() {
                        for (index, out) in out.iter_mut().enumerate() {
                            let at = block * BLOCK + index + PAD;
                            let row = at % STRIDE * outputs + channel;
                            *out = made[row * groups + at / STRIDE];
                        }
                    }
                }
            },
        );
        out
    }
}

/// Copies a row moved by one step at most, with zero where it runs out.
fn shifted(from: &[f32], by: isize, out: &mut [f32]) {
    let last = from.len() - 1;
    match by {
        -1 => {
            out[0] = 0.0;
            out[1..].copy_from_slice(&from[..last]);
        }
        1 => {
            out[..last].copy_from_slice(&from[1..]);
            out[last] = 0.0;
        }
        _ => out.copy_from_slice(from),
    }
}

/// One layer of the transformer. `norms` holds the norm of the tokens, of
/// those they listen to, and of the second half.
struct Attention {
    norms: [Layer; 3],
    ask: Layer,
    offer: Layer,
    give: Layer,
    join: Layer,
    first: Layer,
    second: Layer,
    scales: [Vec<f32>; 2],
    ends: Layer,
}

impl Attention {
    fn new(weights: &Weights, name: &str, crossed: bool) -> Self {
        let layer = |part: &str| Layer::new(weights, &format!("{name}.{part}"));
        let attention = if crossed { "cross_attn" } else { "self_attn" };
        let weight = weights.get(&format!("{name}.{attention}.in_proj_weight"));
        let bias = weights.get(&format!("{name}.{attention}.in_proj_bias"));
        let part = |index: usize| Layer {
            weight: weight[index * WIDTH * WIDTH..][..WIDTH * WIDTH].to_vec(),
            bias: bias[index * WIDTH..][..WIDTH].to_vec(),
        };
        let norms = if crossed {
            ["norm1", "norm2", "norm3"]
        } else {
            ["norm1", "norm1", "norm2"]
        };
        Self {
            norms: norms.map(layer),
            ask: part(0),
            offer: part(1),
            give: part(2),
            join: layer(&format!("{attention}.out_proj")),
            first: layer("linear1"),
            second: layer("linear2"),
            scales: ["gamma_1", "gamma_2"].map(|part| weights.get(&format!("{name}.{part}.scale"))),
            ends: layer("norm_out"),
        }
    }

    /// Normalizes tokens and multiplies them.
    fn project(&self, pool: &mut Pool, tokens: &[f32], norm: &Layer, layer: &Layer) -> Vec<f32> {
        let mut out = vec![0.0; tokens.len()];
        pool.chunks(&mut out, TOKENS * WIDTH, |spare: &mut Room, index, out| {
            let from = &tokens[index * TOKENS * WIDTH..][..out.len()];
            let input = normalized(from, norm, &mut spare.input);
            layer.run_tokens(input, out, &mut spare.packs);
        });
        out
    }

    /// Lets `tokens` listen to `others`, or to themselves.
    fn run(&self, pool: &mut Pool, tokens: &mut [f32], others: Option<&[f32]>) {
        let heard = others.unwrap_or(tokens);
        let count = heard.len() / WIDTH;
        let ask = self.project(pool, tokens, &self.norms[0], &self.ask);
        let offer = self.project(pool, heard, &self.norms[1], &self.offer);
        // What the tokens offer, with a row for every channel.
        let mut offers = vec![0.0; offer.len()];
        pool.chunks(&mut offers, count, |(), channel, out| {
            for (out, token) in out.iter_mut().zip(offer.as_chunks::<WIDTH>().0) {
                *out = token[channel];
            }
        });
        drop(offer);
        let give = self.project(pool, heard, &self.norms[1], &self.give);
        let stats = Mutex::new(Stats::default());
        pool.chunks(tokens, TOKENS * WIDTH, |spare: &mut Room, index, out| {
            let rows = out.len() / WIDTH;
            let ask = &ask[index * TOKENS * WIDTH..][..out.len()];
            let scores = room(&mut spare.wide, rows * count);
            let mixed = room(&mut spare.middle, out.len());
            for head in 0..HEADS {
                let packs = &mut spare.packs;
                let offer = Mat::rows(&offers[head * HEAD * count..], count);
                multiply(
                    rows,
                    HEAD,
                    count,
                    part(ask, head),
                    offer,
                    scores,
                    count,
                    packs,
                );
                for row in scores.chunks_exact_mut(count) {
                    row.iter_mut()
                        .for_each(|score| *score *= 1.0 / (HEAD as f32).sqrt());
                    softmax(row);
                }
                let mixed = &mut mixed[head * HEAD..];
                let scores = Mat::rows(scores, count);
                multiply(
                    rows,
                    count,
                    HEAD,
                    scores,
                    part(&give, head),
                    mixed,
                    WIDTH,
                    packs,
                );
            }
            let joined = room(&mut spare.input, out.len());
            self.join.run_tokens(mixed, joined, &mut spare.packs);
            add_scaled(out, joined, &self.scales[0]);

            let input = normalized(out, &self.norms[2], &mut spare.input);
            let hidden = room(&mut spare.wide, rows * HIDDEN);
            self.first.run_tokens(input, hidden, &mut spare.packs);
            gelu_all(hidden);
            let made = room(&mut spare.middle, out.len());
            self.second.run_tokens(hidden, made, &mut spare.packs);
            add_scaled(out, made, &self.scales[1]);
            let mut own = Stats::default();
            own.add(out);
            stats
                .lock()
                .unwrap_or_else(|error| error.into_inner())
                .join(own);
        });
        let norm = Norm::of(take(stats));
        let channels: Vec<_> = (self.ends.weight.iter().zip(&self.ends.bias))
            .map(|(weight, bias)| norm.channel(*weight, *bias))
            .collect();
        pool.chunks(tokens, TOKENS * WIDTH, |(), _, out| {
            for token in out.as_chunks_mut::<WIDTH>().0 {
                for (value, (scale, shift)) in token.iter_mut().zip(&channels) {
                    *value = *value * scale + shift;
                }
            }
        });
    }
}

/// What one head of the attention sees of every token.
fn part(tokens: &[f32], head: usize) -> Mat<'_> {
    Mat::rows(&tokens[head * HEAD..], WIDTH)
}

fn normalized<'a>(tokens: &[f32], norm: &Layer, out: &'a mut Vec<f32>) -> &'a [f32] {
    let out = room(out, tokens.len());
    for (from, out) in tokens
        .as_chunks::<WIDTH>()
        .0
        .iter()
        .zip(out.as_chunks_mut::<WIDTH>().0)
    {
        layer_norm(from, &norm.weight, &norm.bias, out);
    }
    out
}

fn add_scaled(tokens: &mut [f32], add: &[f32], scales: &[f32]) {
    for (token, add) in tokens
        .as_chunks_mut::<WIDTH>()
        .0
        .iter_mut()
        .zip(add.as_chunks::<WIDTH>().0)
    {
        for ((value, add), scale) in token.iter_mut().zip(add).zip(scales) {
            *value += add * scale;
        }
    }
}

/// Where a token stands: waves of 128 lengths, sine and cosine in turn.
fn add_place(token: &mut [f32], place: usize) {
    for (index, pair) in token.as_chunks_mut::<2>().0.iter_mut().enumerate() {
        let pace = (-(10_000f64.ln()) * (2 * index) as f64 / (WIDTH / 2) as f64).exp();
        let (sin, cos) = (place as f64 * pace).sin_cos();
        pair[0] += sin as f32;
        pair[1] += cos as f32;
    }
}

pub struct Network {
    weights: Weights,
}

impl Network {
    pub fn new(weights: Weights) -> Result<Self, ModelError> {
        check(&weights)?;
        Ok(Self { weights })
    }

    /// Takes one segment of sound apart. `stop` ends it early.
    pub fn run(
        &self,
        pool: &mut Pool,
        left: &[f32],
        right: &[f32],
        stop: &AtomicBool,
    ) -> Result<[[Vec<f32>; 2]; SOURCES], Stopped> {
        assert!(left.len() == SEGMENT && right.len() == SEGMENT);
        let weights = &self.weights;
        let go_on = || {
            if stop.load(Ordering::Relaxed) {
                Err(Stopped)
            } else {
                Ok(())
            }
        };

        let mut rows = Blocks {
            channels: PARTS,
            length: FRAMES,
            data: fourier::spectrum(pool, left, right),
        };
        let row_level = Level::of(&[&rows.data]);
        rows.data
            .iter_mut()
            .for_each(|value| *value = row_level.even(*value));
        let level = Level::of(&[left, right]);
        let mut sound = Blocks::sound(2, SEGMENT);
        for (block, out) in sound
            .data
            .as_chunks_mut::<{ 2 * BLOCK }>()
            .0
            .iter_mut()
            .enumerate()
        {
            let (lines, _) = out.as_chunks_mut::<BLOCK>();
            for (side, out) in [left, right].into_iter().zip(lines) {
                for (value, out) in side[block * BLOCK..].iter().zip(out) {
                    *out = level.even(*value);
                }
            }
        }

        let mut times = vec![SEGMENT];
        let (mut row_skips, mut sound_skips) = (Vec::new(), Vec::new());
        for index in 0..LAYERS {
            go_on()?;
            let encoder = Encoder::new(weights, &format!("tencoder.{index}"));
            let (next, time) = encoder.run_sound(pool, &sound, times[index]);
            sound_skips.push(std::mem::replace(&mut sound, next));
            times.push(time);
            go_on()?;
            let encoder = Encoder::new(weights, &format!("encoder.{index}"));
            let mut next = encoder.run_spectrum(pool, &rows);
            if index == 0 {
                self.add_pitch(&mut next);
            }
            row_skips.push(std::mem::replace(&mut rows, next));
        }
        // The first of each is the input itself, which no decoder reads.
        let rows_low = clone(&rows);
        let sound_low = clone(&sound);
        row_skips.remove(0);
        sound_skips.remove(0);
        row_skips.push(rows_low);
        sound_skips.push(sound_low);

        self.transform(pool, &mut rows, &mut sound, times[LAYERS], &go_on)?;

        for index in 0..LAYERS {
            go_on()?;
            let decoder = Decoder::new(weights, &format!("decoder.{index}"), index);
            let skip = row_skips.pop().unwrap_or_else(|| unreachable!());
            rows = decoder.run_spectrum(pool, rows, skip);
            go_on()?;
            let decoder = Decoder::new(weights, &format!("tdecoder.{index}"), index);
            let skip = sound_skips.pop().unwrap_or_else(|| unreachable!());
            let time = LAYERS - index;
            sound = decoder.run_sound(pool, sound, skip, times[time], times[time - 1]);
        }
        go_on()?;
        rows.data
            .iter_mut()
            .for_each(|value| *value = row_level.back(*value));
        Ok(std::array::from_fn(|source| {
            let mut out: [Vec<f32>; 2] = std::array::from_fn(|side| {
                let mut out = vec![0.0; SEGMENT];
                sound.read(SEGMENT, source * 2 + side, 0, &mut out);
                out.iter_mut().for_each(|value| *value = level.back(*value));
                out
            });
            let [left, right] = &mut out;
            fourier::add_sound(pool, &rows.data, SOURCES, source, left, right);
            out
        }))
    }

    /// Tells every row of the spectrum how high it lies.
    fn add_pitch(&self, rows: &mut Blocks) {
        const SCALE: f32 = 10.0 * 0.2;
        let table = self.weights.get("freq_emb.embedding.weight");
        for (row, table) in rows
            .data
            .chunks_exact_mut(rows.channels * rows.length)
            .zip(table.as_chunks::<{ CHANNELS[0] }>().0)
        {
            for (line, add) in row.chunks_exact_mut(rows.length).zip(table) {
                line.iter_mut().for_each(|value| *value += add * SCALE);
            }
        }
    }

    /// The part where both branches listen to each other.
    fn transform(
        &self,
        pool: &mut Pool,
        rows: &mut Blocks,
        sound: &mut Blocks,
        time: usize,
        go_on: &dyn Fn() -> Result<(), Stopped>,
    ) -> Result<(), Stopped> {
        let weights = &self.weights;
        let layer = |name: &str| Layer::new(weights, name);
        let bottom = CHANNELS[LAYERS - 1];
        let row_at = |rows: &Blocks, frame: usize, channel: usize| {
            rows.row(frame % LOW_ROWS, channel)[frame / LOW_ROWS]
        };

        let up = layer("channel_upsampler");
        let norm = layer("crosstransformer.norm_in");
        let mut tones = vec![0.0; FRAMES * LOW_ROWS * WIDTH];
        let from = &*rows;
        pool.chunks(
            &mut tones,
            TOKENS * WIDTH,
            |spare: &mut Room, index, out| {
                let input = room(&mut spare.line, out.len() / WIDTH * bottom);
                for (token, input) in input.chunks_exact_mut(bottom).enumerate() {
                    for (channel, value) in input.iter_mut().enumerate() {
                        *value = row_at(from, index * TOKENS + token, channel);
                    }
                }
                let made = room(&mut spare.middle, out.len());
                up.run_tokens(input, made, &mut spare.packs);
                out.copy_from_slice(normalized(made, &norm, &mut spare.input));
                for (token, out) in out.as_chunks_mut::<WIDTH>().0.iter_mut().enumerate() {
                    let at = index * TOKENS + token;
                    let (frame, row) = out.split_at_mut(WIDTH / 2);
                    add_place(frame, at / LOW_ROWS);
                    add_place(row, at % LOW_ROWS);
                }
            },
        );

        let up = layer("channel_upsampler_t");
        let norm = layer("crosstransformer.norm_in_t");
        let mut waves = vec![0.0; time * WIDTH];
        let from = &*sound;
        pool.chunks(
            &mut waves,
            TOKENS * WIDTH,
            |spare: &mut Room, index, out| {
                let input = room(&mut spare.line, out.len() / WIDTH * bottom);
                for (token, input) in input.chunks_exact_mut(bottom).enumerate() {
                    let at = index * TOKENS + token;
                    for (channel, value) in input.iter_mut().enumerate() {
                        *value = from.row(at / BLOCK, channel)[at % BLOCK];
                    }
                }
                let made = room(&mut spare.middle, out.len());
                up.run_tokens(input, made, &mut spare.packs);
                out.copy_from_slice(normalized(made, &norm, &mut spare.input));
                for (token, out) in out.as_chunks_mut::<WIDTH>().0.iter_mut().enumerate() {
                    let place = (index * TOKENS + token) as f64;
                    let half = WIDTH / 2;
                    for wave in 0..half {
                        let pace = 10_000f64.powf(wave as f64 / (half - 1) as f64);
                        let (sin, cos) = (place / pace).sin_cos();
                        out[wave] += cos as f32;
                        out[half + wave] += sin as f32;
                    }
                }
            },
        );

        for index in 0..DEPTH {
            go_on()?;
            let crossed = index % 2 == 1;
            let before = crossed.then(|| tones.clone());
            let layer = |branch| {
                Attention::new(
                    weights,
                    &format!("crosstransformer.{branch}.{index}"),
                    crossed,
                )
            };
            layer("layers").run(pool, &mut tones, crossed.then_some(&waves));
            go_on()?;
            layer("layers_t").run(pool, &mut waves, before.as_deref());
        }

        let down = layer("channel_downsampler");
        let size = rows.size();
        pool.chunks(&mut rows.data, size, |packs: &mut Packs, row, out| {
            let tokens = Mat {
                data: &tones[row * WIDTH..],
                row: 1,
                col: LOW_ROWS * WIDTH,
            };
            down.run_flipped(tokens, FRAMES, out, FRAMES, packs);
        });
        let down = layer("channel_downsampler_t");
        let size = sound.size();
        pool.chunks(&mut sound.data, size, |packs: &mut Packs, block, out| {
            let from = &waves[block * BLOCK * WIDTH..];
            let count = BLOCK.min(from.len() / WIDTH);
            down.run_flipped(
                Mat {
                    data: from,
                    row: 1,
                    col: WIDTH,
                },
                count,
                out,
                BLOCK,
                packs,
            );
        });
        Ok(())
    }
}

impl Layer {
    /// Tokens in, rows of channels out.
    fn run_flipped(&self, tokens: Mat, n: usize, out: &mut [f32], row: usize, packs: &mut Packs) {
        let rows = self.bias.len();
        let depth = self.weight.len() / rows;
        multiply(
            rows,
            depth,
            n,
            Mat::rows(&self.weight, depth),
            tokens,
            out,
            row,
            packs,
        );
        for (out, bias) in out.chunks_exact_mut(row).zip(&self.bias) {
            out[..n].iter_mut().for_each(|out| *out += bias);
        }
    }
}

fn clone(blocks: &Blocks) -> Blocks {
    Blocks {
        data: blocks.data.clone(),
        ..*blocks
    }
}

/// How loud a segment is, so quiet and loud songs look alike to the network.
#[derive(Clone, Copy)]
struct Level {
    mean: f32,
    spread: f32,
}

impl Level {
    fn of(parts: &[&[f32]]) -> Self {
        let mut stats = Stats::default();
        for chunk in parts.iter().flat_map(|part| part.chunks(4096)) {
            stats.add(chunk);
        }
        Self {
            mean: stats.mean(),
            spread: stats.variance(1).sqrt(),
        }
    }

    fn even(self, value: f32) -> f32 {
        (value - self.mean) / (1e-5 + self.spread)
    }

    fn back(self, value: f32) -> f32 {
        value * self.spread + self.mean
    }
}

/// Checks every shape the network reads, so nothing is out of place later.
fn check(weights: &Weights) -> Result<(), ModelError> {
    let expect = |name: String, shape: &[usize]| weights.expect(&name, shape);
    let layer = |name: String, shape: &[usize], outputs: usize| {
        expect(format!("{name}.weight"), shape)?;
        expect(format!("{name}.bias"), &[outputs])
    };
    for (index, channels) in CHANNELS.into_iter().enumerate() {
        let back = LAYERS - 1 - index;
        for (branch, inputs, taps) in [("t", 2, &[][..]), ("", PARTS, &[1][..])] {
            let inputs = if index == 0 {
                inputs
            } else {
                CHANNELS[index - 1]
            };
            let outputs = if index == 0 { inputs * SOURCES } else { inputs };
            let encoder = format!("{branch}encoder.{index}");
            let decoder = format!("{branch}decoder.{back}");
            let kernel = [&[KERNEL], taps].concat();
            let one = vec![1; kernel.len()];
            let three = vec![3; kernel.len()];
            let shape = |out, input, kernel: &[usize]| [&[out, input], kernel].concat();
            layer(
                format!("{encoder}.conv"),
                &shape(channels, inputs, &kernel),
                channels,
            )?;
            layer(
                format!("{encoder}.rewrite"),
                &shape(2 * channels, channels, &one),
                2 * channels,
            )?;
            layer(
                format!("{decoder}.rewrite"),
                &shape(2 * channels, channels, &three),
                2 * channels,
            )?;
            layer(
                format!("{decoder}.conv_tr"),
                &shape(channels, outputs, &kernel),
                outputs,
            )?;
            for name in [encoder, decoder] {
                for step in 0..2 {
                    let name = format!("{name}.dconv.layers.{step}");
                    let (hidden, wide) = (channels / 8, 2 * channels);
                    layer(format!("{name}.0"), &[hidden, channels, 3], hidden)?;
                    layer(format!("{name}.1"), &[hidden], hidden)?;
                    layer(format!("{name}.3"), &[wide, hidden, 1], wide)?;
                    layer(format!("{name}.4"), &[wide], wide)?;
                    expect(format!("{name}.6.scale"), &[channels])?;
                }
            }
        }
    }
    expect(
        "freq_emb.embedding.weight".into(),
        &[BINS / STRIDE, CHANNELS[0]],
    )?;
    let bottom = CHANNELS[LAYERS - 1];
    for end in ["", "_t"] {
        layer(
            format!("channel_upsampler{end}"),
            &[WIDTH, bottom, 1],
            WIDTH,
        )?;
        layer(
            format!("channel_downsampler{end}"),
            &[bottom, WIDTH, 1],
            bottom,
        )?;
        layer(format!("crosstransformer.norm_in{end}"), &[WIDTH], WIDTH)?;
        for index in 0..DEPTH {
            let name = format!("crosstransformer.layers{end}.{index}");
            let (attention, norms) = if index % 2 == 1 {
                ("cross_attn", 3)
            } else {
                ("self_attn", 2)
            };
            expect(
                format!("{name}.{attention}.in_proj_weight"),
                &[3 * WIDTH, WIDTH],
            )?;
            expect(format!("{name}.{attention}.in_proj_bias"), &[3 * WIDTH])?;
            layer(
                format!("{name}.{attention}.out_proj"),
                &[WIDTH, WIDTH],
                WIDTH,
            )?;
            layer(format!("{name}.linear1"), &[HIDDEN, WIDTH], HIDDEN)?;
            layer(format!("{name}.linear2"), &[WIDTH, HIDDEN], WIDTH)?;
            for norm in 1..=norms {
                layer(format!("{name}.norm{norm}"), &[WIDTH], WIDTH)?;
            }
            layer(format!("{name}.norm_out"), &[WIDTH], WIDTH)?;
            expect(format!("{name}.gamma_1.scale"), &[WIDTH])?;
            expect(format!("{name}.gamma_2.scale"), &[WIDTH])?;
        }
    }
    Ok(())
}
