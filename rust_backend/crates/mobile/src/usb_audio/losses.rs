//! Isochronous transfers that fail in part. A lost packet is a moment of
//! silence, as in the kernel's own audio driver, not the end of the song.

use super::framing::TransferWindow;
use std::time::{Duration, Instant};

/// libusb's transfer and packet status for a device that left.
pub const NO_DEVICE: i32 = 5;

/// With nothing getting through for this long the DAC is taken as lost.
pub const LIMIT: Duration = Duration::from_secs(1);

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Outcome {
    /// Every packet went out whole.
    Sent,
    /// At least one packet got through, but the transfer had gaps.
    Partial,
    /// No complete packet got through.
    Lost,
    /// The device is gone.
    Gone,
}

/// Reads a finished transfer: its own status, then each packet's status and
/// whether the whole packet went out.
pub fn outcome(transfer: i32, packets: impl Iterator<Item = (i32, bool)>) -> Outcome {
    if transfer == NO_DEVICE {
        return Outcome::Gone;
    }
    let mut sent = false;
    let mut lost = false;
    for (status, whole) in packets {
        if status == NO_DEVICE {
            return Outcome::Gone;
        }
        if status == 0 && whole {
            sent = true;
        } else {
            lost = true;
        }
    }
    if transfer != 0 || !sent {
        Outcome::Lost
    } else if lost {
        Outcome::Partial
    } else {
        Outcome::Sent
    }
}

/// All slots completed by one libusb event poll, in any order.
#[derive(Default)]
pub struct Completions {
    pub lost: u64,
    delivered: bool,
}

impl Completions {
    pub fn add(&mut self, result: Outcome) -> Result<(), &'static str> {
        if result == Outcome::Gone {
            return Err("USB device disconnected");
        }
        self.delivered |= matches!(result, Outcome::Sent | Outcome::Partial);
        self.lost += u64::from(matches!(result, Outcome::Lost | Outcome::Partial));
        Ok(())
    }
}

/// Tells scattered losses from an output that no longer works.
#[derive(Default)]
pub struct Losses {
    since: Option<Instant>,
}

impl Losses {
    pub fn sent(&mut self) {
        self.since = None;
    }

    /// Restrict the queue on the first loss. Read the clock only for a poll
    /// with failed transfers and no sign of progress.
    pub fn stalled(
        &mut self,
        completed: Completions,
        window: &mut TransferWindow,
        now: impl FnOnce() -> Instant,
    ) -> bool {
        if completed.lost > 0 {
            window.restrict();
        }
        if completed.delivered {
            self.sent();
            return false;
        }
        if completed.lost == 0 {
            return false;
        }
        let now = now();
        now.duration_since(*self.since.get_or_insert(now)) >= LIMIT
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::usb_audio::{
        descriptors::PacketClock,
        framing::{BASE_TRANSFERS, TRANSFER_MS},
    };

    fn poll(results: &[Outcome]) -> Completions {
        let mut completed = Completions::default();
        for &result in results {
            completed.add(result).unwrap();
        }
        completed
    }

    #[test]
    fn a_clean_transfer_is_sent() {
        assert_eq!(
            outcome(0, [(0, true), (0, true)].into_iter()),
            Outcome::Sent
        );
    }

    #[test]
    fn a_skipped_or_short_packet_is_a_loss_not_the_end() {
        // The host missed one service interval (packet status ERROR).
        assert_eq!(
            outcome(0, [(0, true), (1, false)].into_iter()),
            Outcome::Partial
        );
        assert_eq!(
            outcome(0, [(0, false), (0, true)].into_iter()),
            Outcome::Partial
        );
        assert_eq!(outcome(0, [(0, false)].into_iter()), Outcome::Lost);
        assert_eq!(outcome(0, [(1, true)].into_iter()), Outcome::Lost);
        assert_eq!(outcome(0, std::iter::empty()), Outcome::Lost);
        // The whole transfer failed or timed out.
        assert_eq!(outcome(1, [(0, true)].into_iter()), Outcome::Lost);
        assert_eq!(outcome(2, std::iter::empty()), Outcome::Lost);
    }

    #[test]
    fn a_device_that_left_ends_the_output() {
        assert!(poll(&[Outcome::Sent]).add(Outcome::Gone).is_err());
        assert_eq!(outcome(NO_DEVICE, [(0, true)].into_iter()), Outcome::Gone);
        assert_eq!(
            outcome(0, [(0, true), (NO_DEVICE, false)].into_iter()),
            Outcome::Gone
        );
    }

    #[test]
    fn a_lost_completion_drains_the_reserve_and_stays_at_four() {
        let clock = PacketClock::new(44100, 1000);
        let can_submit = |window: &TransferWindow, pending| {
            window.plan(pending, 4096, 4, &clock, &mut [0; 4]).is_some()
        };
        // A loss can also arrive before the first steady feedback reading.
        for (feedback, depth) in [(false, 8), (true, 8), (true, 4)] {
            let mut window = TransferWindow::new(1000, feedback, TRANSFER_MS);
            for _ in BASE_TRANSFERS..depth {
                window.feedback(true);
            }
            assert!(can_submit(&window, depth - 1));
            assert!(!can_submit(&window, depth));
            let mut losses = Losses::default();
            assert!(!losses.stalled(poll(&[Outcome::Lost]), &mut window, Instant::now));
            // Wait for the reserve to drain before submitting more audio.
            for pending in (BASE_TRANSFERS..depth).rev() {
                assert!(!can_submit(&window, pending));
            }
            losses.sent();
            window.feedback(true);
            assert!(can_submit(&window, BASE_TRANSFERS - 1));
            assert!(!can_submit(&window, BASE_TRANSFERS));
        }
    }

    #[test]
    fn repeated_short_transfers_with_audio_do_not_look_like_a_disconnect() {
        let start = Instant::now();
        let mut losses = Losses::default();
        let mut window = TransferWindow::new(125, false, TRANSFER_MS);
        for i in 0..1000 {
            // One of the 32 high-speed packets in each 4 ms transfer was lost.
            let result = outcome(0, (0..32).map(|packet| (0, packet != i % 32)));
            assert_eq!(result, Outcome::Partial);
            let batch = poll(&[result]);
            assert_eq!(batch.lost, 1);
            assert!(!losses.stalled(batch, &mut window, || start + Duration::from_millis(i * 4)));
        }
    }

    #[test]
    fn progress_in_any_slot_resets_the_deadline_even_after_a_long_poll() {
        use Outcome::{Lost, Partial, Sent};
        let start = Instant::now();
        for results in [[Lost, Sent], [Sent, Lost], [Lost, Partial], [Partial, Lost]] {
            let mut window = TransferWindow::new(125, true, TRANSFER_MS);
            let mut losses = Losses::default();
            assert!(!losses.stalled(poll(&[Lost]), &mut window, || start));
            let batch = poll(&results);
            assert_eq!(batch.lost, if results.contains(&Sent) { 1 } else { 2 });
            assert!(!losses.stalled(batch, &mut window, || start + LIMIT));
            assert!(!losses.stalled(poll(&[Lost]), &mut window, || start + LIMIT * 2));
            assert!(losses.stalled(poll(&[Lost]), &mut window, || start + LIMIT * 3));
        }
    }

    #[test]
    fn only_an_unbroken_second_of_losses_gives_up() {
        let start = Instant::now();
        let mut losses = Losses::default();
        let mut window = TransferWindow::new(125, true, TRANSFER_MS);
        let mut stalled = |ms, outcomes: &[Outcome]| {
            losses.stalled(poll(outcomes), &mut window, || {
                start + Duration::from_millis(ms)
            })
        };
        assert!(!stalled(0, &[Outcome::Lost]));
        assert!(!stalled(900, &[Outcome::Lost]));
        assert!(!stalled(1000, &[Outcome::Sent]));
        assert!(!stalled(1100, &[Outcome::Lost]));
        assert!(!stalled(2000, &[]));
        assert!(stalled(2100, &[Outcome::Lost]));
    }
}
