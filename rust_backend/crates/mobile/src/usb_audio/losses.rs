//! Isochronous transfers that fail in part. A lost packet is a moment of
//! silence, as in the kernel's own audio driver, not the end of the song.

use std::time::{Duration, Instant};

/// libusb's transfer and packet status for a device that left.
pub const NO_DEVICE: i32 = 5;

/// With nothing getting through for this long the DAC is taken as lost.
pub const LIMIT: Duration = Duration::from_secs(1);

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Outcome {
    /// Every packet went out whole.
    Sent,
    /// The host skipped or failed at least one packet.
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
    let mut lost = transfer != 0;
    for (status, whole) in packets {
        if status == NO_DEVICE {
            return Outcome::Gone;
        }
        lost |= status != 0 || !whole;
    }
    if lost { Outcome::Lost } else { Outcome::Sent }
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

    /// True once every transfer has failed for [`LIMIT`].
    pub fn lost(&mut self, now: Instant) -> bool {
        now.duration_since(*self.since.get_or_insert(now)) >= LIMIT
    }
}

#[cfg(test)]
mod tests {
    use super::*;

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
            Outcome::Lost
        );
        assert_eq!(outcome(0, [(0, false)].into_iter()), Outcome::Lost);
        // The whole transfer failed or timed out.
        assert_eq!(outcome(1, [(0, true)].into_iter()), Outcome::Lost);
        assert_eq!(outcome(2, std::iter::empty()), Outcome::Lost);
    }

    #[test]
    fn a_device_that_left_ends_the_output() {
        assert_eq!(outcome(NO_DEVICE, [(0, true)].into_iter()), Outcome::Gone);
        assert_eq!(
            outcome(0, [(0, true), (NO_DEVICE, false)].into_iter()),
            Outcome::Gone
        );
    }

    #[test]
    fn only_an_unbroken_second_of_losses_gives_up() {
        let start = Instant::now();
        let mut losses = Losses::default();
        assert!(!losses.lost(start));
        assert!(!losses.lost(start + Duration::from_millis(900)));
        // One transfer that got through starts the count again.
        losses.sent();
        assert!(!losses.lost(start + Duration::from_millis(1100)));
        assert!(!losses.lost(start + Duration::from_millis(2000)));
        assert!(losses.lost(start + Duration::from_millis(2100)));
    }
}
