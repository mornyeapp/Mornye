//! One gain for the whole PCM frame. Apply it to the outgoing transfer, so
//! turning down also reaches music waiting in the (much longer) decode queue.
use super::UsbOutputFormat;

/// The bottom step of the slider is digital silence.
const MUTE_DB: f64 = -96.0;

/// Clone alongside the transfer clock. A failed submit does not advance the ramp.
#[derive(Clone, Copy)]
pub(super) struct PcmVolume {
    gain: f64,
    target: f64,
    remaining: u32,
    delta: f64,
}

impl Default for PcmVolume {
    fn default() -> Self {
        Self {
            gain: 1.0,
            target: 1.0,
            remaining: 0,
            delta: 0.0,
        }
    }
}

impl PcmVolume {
    pub fn set(&mut self, db: f64, format: &UsbOutputFormat, playing: bool) -> Result<(), String> {
        if format.encoding != "pcm" || !(MUTE_DB..=0.0).contains(&db) {
            return Err("Invalid USB PCM attenuation".into());
        }
        let target = if db == MUTE_DB {
            0.0
        } else {
            10f64.powf(db / 20.0)
        };
        if !playing {
            self.target = target;
            self.settle();
        } else if self.target != target {
            // Slew from the gain actually sent, even for rapid direction changes.
            self.target = target;
            self.remaining = (format.sample_rate / 200).max(1);
            self.delta = (target - self.gain) / f64::from(self.remaining);
        }
        Ok(())
    }

    /// On the next start the very first frame must already be attenuated.
    pub fn settle(&mut self) {
        self.gain = self.target;
        self.remaining = 0;
    }

    pub fn apply(&mut self, bytes: &mut [u8], format: &UsbOutputFormat) {
        if self.remaining == 0 {
            if self.gain == 1.0 {
                return;
            }
            if self.gain == 0.0 {
                bytes.fill(0);
                return;
            }
        }
        let size = usize::from(format.channels) * usize::from(format.subslot);
        for frame in bytes.chunks_exact_mut(size) {
            if self.remaining > 0 {
                self.remaining -= 1;
                self.gain = if self.remaining == 0 {
                    self.target
                } else {
                    self.gain + self.delta
                };
            }
            scale(frame, format, self.gain);
        }
    }
}

/// Signed little-endian PCM, left-justified in each USB subslot. Round at
/// the DAC's actual precision and leave all padding bits clear.
pub(super) fn scale(frame: &mut [u8], format: &UsbOutputFormat, gain: f64) {
    let width = usize::from(format.subslot);
    let shift = 32 - format.bits;
    for sample in frame.chunks_exact_mut(width) {
        let mut word = [0u8; 4];
        word[4 - width..].copy_from_slice(sample);
        let value = i32::from_le_bytes(word) >> shift;
        let scaled = (f64::from(value) * gain).round() as i32;
        sample.copy_from_slice(&(scaled << shift).to_le_bytes()[4 - width..]);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::usb_audio::pcm_boundary::Boundary;

    fn pcm(bits: u8, subslot: u8) -> UsbOutputFormat {
        UsbOutputFormat {
            encoding: "pcm".into(),
            sample_rate: 48_000,
            channels: 2,
            bits,
            subslot,
        }
    }

    #[test]
    fn unity_is_bit_exact_and_lower_levels_preserve_signed_channels_and_padding() {
        for (bits, width) in [(16, 2), (16, 3), (20, 3), (24, 3), (24, 4), (32, 4)] {
            let format = pcm(bits, width);
            let width = usize::from(width);
            let pack = |sample: i32| (sample << (32 - bits)).to_le_bytes()[4 - width..].to_vec();
            let low = i32::MIN >> (32 - bits);
            let high = i32::MAX >> (32 - bits);
            let original = [pack(low), pack(high)].concat();
            let mut level = PcmVolume::default();
            let mut bytes = original.clone();
            level.apply(&mut bytes, &format);
            assert_eq!(bytes, original);
            level.set(-20.0, &format, false).unwrap();
            level.apply(&mut bytes, &format);
            let scaled = |sample: i32| pack((f64::from(sample) / 10.0).round() as i32);
            assert_eq!(bytes, [scaled(low), scaled(high)].concat());
            level.set(MUTE_DB, &format, false).unwrap();
            level.apply(&mut bytes, &format);
            assert!(bytes.iter().all(|b| *b == 0));
            level.set(0.0, &format, false).unwrap();
            let mut restored = original.clone();
            level.apply(&mut restored, &format);
            assert_eq!(restored, original);
        }
    }

    #[test]
    fn a_live_change_ramps_once_across_transfers_even_when_one_is_retried() {
        let format = pcm(16, 2);
        let packet = [24000i16.to_le_bytes(), (-24000i16).to_le_bytes()]
            .concat()
            .repeat(80);
        let mut level = PcmVolume::default();
        level.set(MUTE_DB, &format, false).unwrap();
        level.set(0.0, &format, true).unwrap();
        let mut previous = 0;
        for _ in 0..3 {
            let mut retry = packet.clone();
            let mut unsubmitted = level;
            unsubmitted.apply(&mut retry, &format);
            let mut output = packet.clone();
            level.apply(&mut output, &format);
            assert_eq!(output, retry);
            for frame in output.as_chunks::<4>().0 {
                let left = i16::from_le_bytes([frame[0], frame[1]]);
                let right = i16::from_le_bytes([frame[2], frame[3]]);
                assert_eq!(left, -right);
                assert_eq!(left - previous, 100);
                previous = left;
            }
        }
        assert_eq!(previous, 24000);
        let mut output = packet.clone();
        level.apply(&mut output, &format);
        assert_eq!(output, packet);
        level.set(MUTE_DB, &format, true).unwrap();
        level.apply(&mut output, &format);
        assert_eq!(i16::from_le_bytes([output[0], output[1]]), 23900);
        level.set(0.0, &format, true).unwrap();
        output.copy_from_slice(&packet);
        level.apply(&mut output, &format);
        assert_eq!(i16::from_le_bytes([output[0], output[1]]), 16033);
    }

    #[test]
    fn startup_and_seek_keep_the_cut_on_music_and_the_silence_bridge() {
        let mut format = pcm(16, 2);
        format.channels = 1;
        let mut level = PcmVolume::default();
        level.set(-40.0, &format, false).unwrap();
        let mut boundary = Boundary::default();
        let mut queued = 30000i16.to_le_bytes().repeat(192);
        for available in [queued.len(), queued.len(), 0] {
            let mut out = if available == 0 {
                vec![0; queued.len()]
            } else {
                queued.clone()
            };
            boundary.render(&mut out, available, &format);
            level.apply(&mut out, &format);
            let peak = out
                .as_chunks::<2>()
                .0
                .iter()
                .map(|b| i16::from_le_bytes(*b))
                .max()
                .unwrap();
            assert_eq!(peak, 300);
        }
        level.set(MUTE_DB, &format, true).unwrap();
        level.settle();
        level.apply(&mut queued, &format);
        assert!(queued.iter().all(|b| *b == 0));
    }

    #[test]
    fn refuse_boosts_invalid_numbers_and_every_dsd_carrier() {
        let mut level = PcmVolume::default();
        let mut format = pcm(24, 4);
        for db in [0.01, -96.1, f64::NAN, f64::INFINITY, f64::NEG_INFINITY] {
            assert!(level.set(db, &format, false).is_err());
        }
        for encoding in ["dop", "dsd_be", "dsd_le", "other"] {
            format.encoding = encoding.into();
            assert!(level.set(-40.0, &format, false).is_err());
        }
        assert_eq!(level.gain, 1.0);
    }
}
