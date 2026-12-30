use super::{UsbOutputFormat, descriptors::PacketClock};

pub const MAX_PACKETS: usize = 32;
pub const BASE_TRANSFERS: usize = 4;
/// Exactly this many packets on the bus stopped a phone's USB controller for
/// good. Fewer and more both played.
const STOPPING_PACKETS: usize = 256;

/// Audio already scheduled on the bus keeps playing when the worker runs late.
/// Keep the 4 ms transfer cadence and bound the whole window to `window_ms`.
/// How long that is, is up to [`QueueFit`](super::queue_fit::QueueFit).
pub struct TransferWindow {
    pub packets: usize,
    pub slots: usize,
    target: usize,
    can_grow: bool,
}

impl TransferWindow {
    pub fn new(interval_us: u32, feedback: bool, window_ms: u32) -> Self {
        let packets = (4000 / interval_us).clamp(1, MAX_PACKETS as u32) as usize;
        let transfer_us = interval_us * packets as u32;
        let mut slots = ((window_ms * 1000 / transfer_us) as usize).max(BASE_TRANSFERS);
        if slots * packets == STOPPING_PACKETS {
            slots -= 1;
        }
        Self {
            packets,
            slots,
            target: if feedback { BASE_TRANSFERS } else { slots },
            can_grow: feedback,
        }
    }

    /// Every extra transfer delays the DAC's next rate correction. Grow one
    /// step per steady reading. If the clock starts swinging, let the reserve
    /// drain and keep the original depth until the next start.
    pub fn feedback(&mut self, steady: bool) {
        if !self.can_grow {
            return;
        }
        if steady {
            self.target = (self.target + 1).min(self.slots);
        } else if self.target > BASE_TRANSFERS {
            self.restrict();
        }
    }

    pub fn restrict(&mut self) {
        self.target = BASE_TRANSFERS;
        self.can_grow = false;
    }

    /// Only schedule extra transfers filled entirely with music. At EOF or
    /// on a slow decode, leave the fractional clock and partial data intact.
    pub fn plan(
        &self,
        in_flight: usize,
        queued: usize,
        frame: usize,
        clock: &PacketClock,
        lengths: &mut [usize],
    ) -> Option<(usize, PacketClock)> {
        if in_flight >= self.target {
            return None;
        }
        let mut next = clock.clone();
        let mut total = 0;
        for length in lengths {
            *length = next.next() * frame;
            total += *length;
        }
        if in_flight >= BASE_TRANSFERS && queued < total {
            return None;
        }
        Some((total, next))
    }
}

/// Completes underruns without putting PCM zero words into a DSD stream.
/// DoP markers describe wire frames, so they must continue through silence too.
pub fn finish_transfer(
    bytes: &mut [u8],
    real_bytes: usize,
    format: &UsbOutputFormat,
    marker: &mut u8,
) {
    bytes[real_bytes..].fill(if format.encoding == "pcm" { 0 } else { 0x69 });
    if format.encoding == "dop" {
        let subslot = format.subslot as usize;
        let frame = subslot * format.channels as usize;
        for chunk in bytes.chunks_exact_mut(frame) {
            for sample in chunk.chunks_exact_mut(subslot) {
                sample[subslot - 1] = *marker;
                if subslot == 4 {
                    sample[0] = 0;
                }
            }
            *marker ^= 0xff;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::usb_audio::{descriptors::packet_timing, queue_fit::START_MS};

    #[test]
    fn queued_transfers_cover_a_24_ms_stall_at_every_supported_interval() {
        for speed in 2..=6 {
            for interval in 1..=4 {
                let us = packet_timing(speed, interval).unwrap().interval_us;
                let window = TransferWindow::new(us, false, START_MS);
                assert!((1..=MAX_PACKETS).contains(&window.packets));
                assert!((BASE_TRANSFERS..=7).contains(&window.slots));
                let duration = window.packets * us as usize;
                assert!((28_000..=32_000).contains(&(window.slots * duration)));
                // The worker may be delayed just before a completion.
                assert!((window.target - 1) * duration >= 24_000);
            }
        }
    }

    #[test]
    fn a_chosen_window_schedules_that_much_audio_and_never_less_than_the_base() {
        for (chosen, scheduled) in [(16, 16), (24, 24), (28, 28), (0, 16)] {
            for us in [125, 250, 500, 1000] {
                let window = TransferWindow::new(us, false, chosen);
                let ms = window.slots * window.packets * us as usize / 1000;
                assert_eq!(ms, scheduled, "{chosen} ms at {us} us");
                assert_eq!(window.target, window.slots);
            }
        }
        // A DAC with feedback still starts at the base and grows to it.
        let mut window = TransferWindow::new(125, true, 64);
        assert_eq!(window.target, BASE_TRANSFERS);
        for _ in 0..40 {
            window.feedback(true);
        }
        assert_eq!(window.target, 16);
    }

    #[test]
    fn the_count_that_stops_a_controller_is_never_queued() {
        for us in [125, 250, 500, 1000] {
            for ms in 0..=128 {
                let window = TransferWindow::new(us, false, ms);
                assert_ne!(window.slots * window.packets, STOPPING_PACKETS);
            }
        }
        // One transfer less, not a different length altogether.
        let window = TransferWindow::new(125, false, 32);
        assert_eq!((window.slots, window.packets), (7, 32));
    }

    #[test]
    fn feedback_expands_gradually_and_a_large_correction_drains_the_reserve() {
        let mut clock = PacketClock::new(48000, 125);
        let mut window = TransferWindow::new(125, true, START_MS);
        let mut update = |value: u32, window: &mut TransferWindow| {
            let valid = clock.feedback(&value.to_le_bytes(), true, 125);
            window.feedback(valid && clock.feedback_near_nominal());
            valid
        };
        assert_eq!(window.target, 4);
        assert!(!update(0, &mut window));
        for expected in [5, 6, 7, 7] {
            assert!(update(6 << 16, &mut window));
            assert_eq!(window.target, expected);
        }
        // A 1.5% correction remains valid for the clock.
        assert!(update((6 << 16) * 1015 / 1000, &mut window));
        assert_eq!(window.target, 4);
        assert!(update(6 << 16, &mut window));
        assert_eq!(window.target, 4);
        assert!(window.plan(7, 4096, 4, &clock, &mut [0; 32]).is_none());
    }

    #[test]
    fn a_short_source_never_pads_the_reserve_or_advances_the_packet_clock() {
        let window = TransferWindow::new(1000, false, START_MS);
        let mut clock = PacketClock::new(44100, 1000);
        let mut lengths = [0; 4];
        let mut submit = |pending, queued| {
            let (total, next) = window.plan(pending, queued, 4, &clock, &mut lengths)?;
            clock = next;
            Some(total)
        };
        // Two extra transfers would have moved the 45-frame packet earlier.
        for _ in 0..2 {
            assert_eq!(submit(4, 700), None);
        }
        assert_eq!(submit(4, 704), Some(704));
        // The base window still carries the tail and normal underrun padding.
        assert_eq!(submit(3, 4), Some(704));
        assert_eq!(submit(3, 0), Some(708));
    }

    fn format(encoding: &str, subslot: u8) -> UsbOutputFormat {
        UsbOutputFormat {
            sample_rate: 176400,
            channels: 2,
            bits: 24,
            subslot,
            encoding: encoding.into(),
        }
    }
    #[test]
    fn dop_markers_alternate_across_transfers_and_underruns() {
        let mut marker = 5;
        let mut first = [1, 2, 0, 3, 4, 0];
        finish_transfer(&mut first, 6, &format("dop", 3), &mut marker);
        assert_eq!(first, [1, 2, 5, 3, 4, 5]);
        let mut second = [0; 12];
        finish_transfer(&mut second, 0, &format("dop", 3), &mut marker);
        assert_eq!(
            second,
            [
                0x69, 0x69, 0xfa, 0x69, 0x69, 0xfa, 0x69, 0x69, 5, 0x69, 0x69, 5
            ]
        );
        assert_eq!(marker, 0xfa);
    }
    #[test]
    fn dop32_padding_and_channel_markers_match() {
        let mut data = [0, 1, 2, 0, 0, 3, 4, 0, 0, 0, 0, 0, 0, 0, 0, 0];
        finish_transfer(&mut data, 8, &format("dop", 4), &mut 5);
        assert_eq!(
            data,
            [
                0, 1, 2, 5, 0, 3, 4, 5, 0, 0x69, 0x69, 0xfa, 0, 0x69, 0x69, 0xfa
            ]
        );
    }
    #[test]
    fn native_dsd_and_pcm_keep_original_data_and_use_different_silence() {
        for (encoding, silence) in [("pcm", 0), ("dsd_be", 0x69), ("dsd_le", 0x69)] {
            let mut bytes = [
                1, 2, 3, 4, 5, 6, 7, 8, 255, 255, 255, 255, 255, 255, 255, 255,
            ];
            finish_transfer(&mut bytes, 8, &format(encoding, 4), &mut 5);
            assert_eq!(bytes[..8], [1, 2, 3, 4, 5, 6, 7, 8]);
            assert_eq!(bytes[8..], [silence; 8]);
        }
    }
}
