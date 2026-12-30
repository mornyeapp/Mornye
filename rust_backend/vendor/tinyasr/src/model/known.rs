//! Not part of upstream tinyasr: when a text that is already known is spoken.
//!
//! The recognizer's own scores are searched for the best way to write exactly this text, instead of for the best text
//! (Viterbi over the transducer's lattice). Every token may be held to a stretch of the audio.

use super::*;
use alloc::collections::BTreeSet;

/// Seconds per output frame.
pub const FRAME: f64 = 0.04;

/// A token of the known text and the output frames it may be written in (`from..=to`).
#[derive(Clone, Copy, Debug)]
pub struct Known {
    pub id: u32,
    pub from: usize,
    pub to: usize,
}

/// Cuts text into the pieces one language of the model writes with.
pub struct Cutter<'m> {
    pieces: Vec<(u32, &'m str)>,
    letters: BTreeSet<char>,
}

impl Cutter<'_> {
    /// The tokens of `run`, a text without spaces, each with the byte of `run` it starts at. What the model cannot
    /// write (a sign, a letter of another script) is left out. `lower`: read capitals as small letters.
    pub fn cut(&self, run: &str, lower: bool) -> Vec<(u32, usize)> {
        let mut text = String::from("▁");
        let mut origin = vec![0; text.len()];
        let mut add = |c: char, at: usize| {
            if self.letters.contains(&c) {
                text.push(c);
                origin.resize(text.len(), at);
            }
        };
        for (at, c) in run.char_indices() {
            match c {
                '’' if !self.letters.contains(&c) => add('\'', at),
                _ if lower => c.to_lowercase().for_each(|c| add(c, at)),
                _ => add(c, at),
            }
        }
        // the fewest letters left out, then the fewest pieces, then the most common ones (lowest ids)
        type Cost = (usize, usize, u64);
        let n = text.len();
        let mut best: Vec<Option<(Cost, usize, Option<u32>)>> = vec![None; n + 1];
        best[0] = Some(((0, 0, 0), 0, None));
        for at in 0..n {
            let (Some(((left, count, ids), _, _)), Some(rest)) = (best[at], text.get(at..)) else { continue };
            let mut offer = |to: usize, cost: Cost, id: Option<u32>| {
                if best[to].is_none_or(|b| cost < b.0) {
                    best[to] = Some((cost, at, id));
                }
            };
            for &(id, piece) in &self.pieces {
                if rest.starts_with(piece) {
                    offer(at + piece.len(), (left, count + 1, ids + u64::from(id)), Some(id));
                }
            }
            if let Some(c) = rest.chars().next() {
                offer(at + c.len_utf8(), (left + 1, count, ids), None);
            }
        }
        let mut out = Vec::new();
        let mut at = n;
        while at > 0 {
            let Some((_, from, id)) = best[at] else { break };
            if let Some(id) = id {
                out.push((id, origin[from]));
            }
            at = from;
        }
        out.reverse();
        out
    }
}

impl Model {
    pub fn cutter(&self, lang: usize) -> Cutter<'_> {
        let pieces: Vec<_> = self.joiner.out[lang]
            .1
            .iter()
            .filter(|&&id| id != 0 && id != crate::text::EOU_TOKEN)
            .filter_map(|&id| self.pieces.get(id as usize).map(|p| (id, p.as_str())))
            .filter(|(_, p)| !p.is_empty() && !p.starts_with('<'))
            .collect();
        let letters = pieces.iter().flat_map(|(_, p)| p.chars()).collect();
        Cutter { pieces, letters }
    }

    /// The frame each of `tokens` is written in on the best way through `audio`, and the log probability of writing it
    /// there. None if there is no way to write them all.
    pub fn place(&self, audio: &[f32], lang: usize, tokens: &[Known]) -> Option<Vec<(usize, f32)>> {
        const NO: f32 = -1e30;
        let u = tokens.len();
        let (enc, t) = self.encode_audio(audio, lang)?;
        if u == 0 || t == 0 {
            return None;
        }
        let ep = self.joiner.enc.apply(&enc, t);
        let jd = self.joiner.enc.n();
        let (out, ids) = &self.joiner.out[lang];
        let column = |id: u32| ids.iter().position(|&x| x == id).unwrap_or(0);
        let blank = column(0);
        let mut dec = Decoding::new(self, lang);
        // row: `k` tokens written and standing before a frame. ways: where that was reached from, by a token or not.
        let mut row = vec![NO; t + 1];
        row[0] = 0.0;
        let mut into = vec![(0u32, false); t + 1];
        let mut ways: Vec<Vec<(u32, bool)>> = Vec::with_capacity(u + 1);
        let mut scores: Vec<Vec<f32>> = Vec::with_capacity(u + 1);
        for k in 0..=u {
            let next = tokens.get(k);
            let lo = if k == 0 { 0 } else { tokens[k - 1].from.min(t - 1) };
            let hi = next.map_or(t, |n| (n.to + 1).min(t).max(lo + 1));
            let n = hi - lo;
            let mut h = vec![0.0f32; n * jd];
            for (h, e) in h.chunks_exact_mut(jd).zip(ep[lo * jd..].chunks_exact(jd)) {
                crate::kernels::vector(#[inline(always)] || h.iter_mut().zip(e).zip(&dec.out).for_each(|((v, e), o)| *v = tanh(e + o)));
            }
            let logits = out.apply(&h, n);
            let width = logits.len() / n;
            let jumps = self.dur.as_ref().map(|d| (d.apply(&h, n), d.n()));
            let token = next.map_or(0, |n| column(n.id));
            let (mut then, mut way, mut here) = (vec![NO; t + 1], vec![(0u32, true); t + 1], vec![NO; t + 1]);
            for (f, r) in logits.chunks_exact(width).enumerate() {
                let g = lo + f;
                if row[g] <= NO {
                    continue;
                }
                let z = log_sum(r);
                let (pb, pt) = (row[g] + r[blank] - z, row[g] + r[token] - z);
                here[g] = r[token] - z;
                let one = [0.0f32];
                let (d, dz) = match &jumps {
                    Some((d, w)) => {
                        let d = &d[f * w..(f + 1) * w];
                        (d, log_sum(d))
                    }
                    None => (&one[..], 0.0),
                };
                for (j, &l) in d.iter().enumerate() {
                    // without a duration head a blank moves one frame on and a token none
                    let q = (g + if jumps.is_some() { j } else { 1 }).min(t);
                    if q > g && pb + l - dz > row[q] {
                        row[q] = pb + l - dz;
                        into[q] = (g as u32, false);
                    }
                    let q = (g + j).min(t);
                    if next.is_some_and(|n| g >= n.from) && pt + l - dz > then[q] {
                        then[q] = pt + l - dz;
                        way[q] = (g as u32, true);
                    }
                }
            }
            ways.push(core::mem::replace(&mut into, way));
            scores.push(here);
            if let Some(n) = next {
                row = then;
                self.advance(&mut dec, n.id);
            }
        }
        // the way through all the audio, or the best one that wrote everything
        let mut at = if row[t] > NO { t } else { (0..t).filter(|&f| row[f] > NO).max_by(|&a, &b| row[a].total_cmp(&row[b]))? };
        let mut found = vec![(0, NO); u];
        let mut k = u;
        while k > 0 {
            let (from, token) = ways[k][at];
            let from = from as usize;
            if token {
                k -= 1;
                found[k] = (from, scores[k][from]);
            } else if from >= at {
                return None;
            }
            at = from;
        }
        Some(found)
    }
}

fn log_sum(v: &[f32]) -> f32 {
    crate::kernels::log_sum_exp(v, v.iter().copied().fold(f32::MIN, f32::max))
}
