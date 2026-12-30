//! Bridge silence and a nonzero PCM sample without changing any song frame
//! or the hardware volume. Only the USB worker generates these extra frames.
use super::UsbOutputFormat;
use std::time::{Duration, Instant};

/// At most 128 ms of music can already be on the bus. Allow it to finish,
/// but fall back to normal cancellation if the controller stops responding.
const STOP_LIMIT: Duration = Duration::from_millis(200);

pub(super) struct Stop {
    deadline: Instant,
    remaining: usize,
}

impl Stop {
    pub fn new(now: Instant) -> Self {
        Self {
            deadline: now + STOP_LIMIT,
            // One 4 ms transfer for the transition, then 8 ms of digital zero.
            remaining: 3,
        }
    }

    pub fn needs_transfer(&self) -> bool {
        self.remaining > 0
    }

    pub fn submitted(&mut self) {
        self.remaining -= 1;
    }

    pub fn finished(&self, now: Instant, in_flight: usize) -> bool {
        now >= self.deadline || (!self.needs_transfer() && in_flight == 0)
    }
}

/// Copy before preparing a transfer. Commit the copy only after submission
/// succeeds, just like the fractional packet clock and DoP marker.
#[derive(Clone, Copy, Default)]
pub(super) struct Boundary {
    started: bool,
    last: [u8; 8],
    remaining: usize,
}

impl Boundary {
    /// The caller supplies whole PCM frames followed by zero padding. Return
    /// only the bytes consumed from the song, excluding any transition.
    pub fn render(&mut self, bytes: &mut [u8], music: usize, format: &UsbOutputFormat) -> usize {
        let width = usize::from(format.subslot);
        let frame = width * usize::from(format.channels);
        let steps = (format.sample_rate as usize * 3 / 1000).max(1);
        if music > 0 {
            if !self.started {
                self.started = true;
                // Start or resume at silence. The first real frame stays
                // queued for the next transfer, even at a nonzero seek.
                if bytes[..frame].iter().any(|&b| b != 0) {
                    self.last[..frame].copy_from_slice(&bytes[..frame]);
                    self.remaining = steps;
                    let count = steps.min(bytes.len() / frame);
                    let start = bytes.len() - count * frame;
                    bytes[..start].fill(0);
                    for (i, out) in bytes[start..].chunks_exact_mut(frame).enumerate() {
                        self.write(out, format, i, count);
                    }
                    return 0;
                }
            }
            self.last[..frame].copy_from_slice(&bytes[music - frame..music]);
            self.remaining = steps;
        }
        // A partial final transfer may leave only a few frames of padding.
        // Continue from that point when the next transfer carries silence.
        for out in bytes[music..].chunks_exact_mut(frame).take(self.remaining) {
            self.remaining -= 1;
            self.write(out, format, self.remaining, steps);
        }
        music
    }

    fn write(&self, out: &mut [u8], format: &UsbOutputFormat, step: usize, steps: usize) {
        // Smoothstep has zero slope at both ends. USB PCM is signed,
        // little-endian and left-justified in each 2, 3 or 4 byte subslot.
        let t = step as f64 / steps as f64;
        let gain = t * t * (3.0 - 2.0 * t);
        let width = usize::from(format.subslot);
        let shift = 32 - format.bits;
        for (dst, src) in out
            .chunks_exact_mut(width)
            .zip(self.last.chunks_exact(width))
        {
            let mut word = [0u8; 4];
            word[4 - width..].copy_from_slice(src);
            let sample = i32::from_le_bytes(word) >> shift;
            let scaled = (f64::from(sample) * gain).round() as i32;
            dst.copy_from_slice(&(scaled << shift).to_le_bytes()[4 - width..]);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::usb_audio::{
        descriptors::PacketClock,
        framing::{TransferWindow, finish_transfer},
    };

    fn pcm(rate: u32, bits: u8, subslot: u8, channels: u8) -> UsbOutputFormat {
        UsbOutputFormat {
            sample_rate: rate,
            bits,
            channels,
            subslot,
            encoding: "pcm".into(),
        }
    }

    #[test]
    fn pause_and_resume_bridge_both_channels_without_consuming_music() {
        for rate in [8000, 44100, 48000, 96000, 192000, 384000, 768000] {
            for (bits, width) in [(16, 2), (24, 3), (24, 4), (32, 4)] {
                let f = pcm(rate, bits, width, 2);
                let width = usize::from(width);
                let shift = 32 - bits;
                let peak = i32::MAX >> shift;
                let mut frame = Vec::new();
                for sample in [peak, -peak - 1] {
                    frame.extend_from_slice(&(sample << shift).to_le_bytes()[4 - width..]);
                }
                let data = frame.repeat(rate as usize / 250);
                let mut boundary = Boundary::default();
                let mut lead = data.clone();
                assert_eq!(boundary.render(&mut lead, data.len(), &f), 0);
                let mut song = data.clone();
                assert_eq!(boundary.render(&mut song, data.len(), &f), data.len());
                assert_eq!(song, data);
                let mut tail = vec![0; song.len()];
                assert_eq!(boundary.render(&mut tail, 0, &f), 0);
                assert_eq!(&lead[..frame.len()], vec![0; frame.len()]);
                assert!(tail[tail.len() - frame.len()..].iter().all(|&b| b == 0));

                // Include both joins with the real song. At full scale a
                // single step may be at most 1.5 / N plus rounding.
                let steps = rate as i64 * 3 / 1000;
                let bound = (i64::from(peak) + 1) * 3 / (2 * steps) + 1;
                let mut previous = [0i64; 2];
                for packet in [lead, song, tail] {
                    for pair in packet.chunks_exact(frame.len()) {
                        for (channel, bytes) in pair.chunks_exact(width).enumerate() {
                            let mut word = [0; 4];
                            word[4 - width..].copy_from_slice(bytes);
                            let value = i32::from_le_bytes(word);
                            assert_eq!((value >> shift) << shift, value);
                            let sample = i64::from(value >> shift);
                            assert!((sample - previous[channel]).abs() <= bound);
                            assert!(if channel == 0 {
                                sample >= 0
                            } else {
                                sample <= 0
                            });
                            previous[channel] = sample;
                        }
                    }
                }
                assert_eq!(previous, [0, 0]);
            }
        }
    }

    #[test]
    fn short_last_packet_continues_the_transition_across_transfers() {
        let f = pcm(48000, 16, 2, 1);
        let mut boundary = Boundary::default();
        let mut block = [0; 384];
        block[378..380].copy_from_slice(&30000i16.to_le_bytes());
        assert_eq!(boundary.render(&mut block, 380, &f), 380);
        let sample = |b: &[u8]| i16::from_le_bytes([b[0], b[1]]);
        assert_eq!(sample(&block[378..]), 30000);
        assert!(sample(&block[382..]) > 29900);
        let mut next = [0; 384];
        assert_eq!(boundary.render(&mut next, 0, &f), 0);
        assert!((29900..sample(&block[382..])).contains(&sample(&next)));
        assert!(next[282..].iter().all(|&b| b == 0));
        let mut silence = [0; 384];
        boundary.render(&mut silence, 0, &f);
        assert_eq!(silence, [0; 384]);
    }

    #[test]
    fn pause_waits_for_the_tail_but_never_for_the_whole_decode_queue() {
        for window_ms in [16, 32, 128] {
            let f = pcm(44100, 24, 3, 2);
            let window = TransferWindow::new(125, false, window_ms);
            let mut clock = PacketClock::new(f.sample_rate, 125);
            let mut lengths = [0; 32];
            let start = Instant::now();
            let mut stop = Stop::new(start);
            let mut pending = window.slots;
            let mut now = start;
            let mut sent = 0;
            while !stop.finished(now, pending) {
                if stop.needs_transfer()
                    && let Some((bytes, next)) = window.plan(pending, 0, 6, &clock, &mut lengths)
                {
                    let mut padding = vec![1; bytes];
                    finish_transfer(&mut padding, 0, &f, &mut 5);
                    assert!(padding.iter().all(|&b| b == 0));
                    stop.submitted();
                    sent += 1;
                    pending += 1;
                    clock = next;
                }
                pending -= 1;
                now += Duration::from_millis(4);
            }
            assert_eq!(pending, 0);
            assert_eq!(sent, 3);
            // Each of the window's transfers carries 4 ms.
            assert_eq!(
                now - start,
                Duration::from_millis(window.slots as u64 * 4 + 12)
            );
        }
    }

    #[test]
    fn a_stuck_usb_request_falls_back_to_cancellation() {
        let now = Instant::now();
        let stop = Stop::new(now);
        assert!(!stop.finished(now, 0));
        assert!(stop.finished(now + STOP_LIMIT, 8));
    }
}
