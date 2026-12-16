//! A bounded wait for cancelled USB transfers to come back.
use std::time::{Duration, Instant};

/// How long cancelled transfers may take before they are given up on.
pub(super) const LIMIT: Duration = Duration::from_secs(2);

/// Calls `poll` until nothing is `pending` or `limit` has passed. True when
/// nothing is pending any more.
pub(super) fn settle(
    limit: Duration,
    mut pending: impl FnMut() -> bool,
    mut poll: impl FnMut(),
) -> bool {
    let deadline = Instant::now() + limit;
    while pending() {
        if Instant::now() >= deadline {
            return false;
        }
        poll();
    }
    true
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::cell::Cell;

    #[test]
    fn nothing_pending_needs_no_poll() {
        let polls = Cell::new(0);
        assert!(settle(LIMIT, || false, || polls.set(polls.get() + 1)));
        assert_eq!(polls.get(), 0);
    }

    #[test]
    fn transfers_that_come_back_settle() {
        let left = Cell::new(3);
        assert!(settle(
            LIMIT,
            || left.get() > 0,
            || left.set(left.get() - 1)
        ));
        assert_eq!(left.get(), 0);
    }

    #[test]
    fn a_transfer_that_never_comes_back_ends_the_wait() {
        let polls = Cell::new(0u64);
        let started = Instant::now();
        let limit = Duration::from_millis(20);
        assert!(!settle(limit, || true, || polls.set(polls.get() + 1)));
        assert!(started.elapsed() >= limit);
        assert!(started.elapsed() < Duration::from_secs(5));
        assert!(polls.get() > 0);
    }
}
