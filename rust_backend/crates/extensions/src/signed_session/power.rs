//! One non-blocking compute budget for all optional proofs in this environment.

use std::{
    sync::{
        Mutex,
        atomic::{AtomicUsize, Ordering},
    },
    time::{Duration, Instant},
};

const DESKTOP: usize = 0;
const PAUSED: usize = 1;
const MOBILE: usize = 2;
const CONSTRAINED: usize = 3;
const MODE: usize = 3;

pub(super) struct PowerBudget {
    generation: AtomicUsize,
    usage: Mutex<Usage>,
}

impl Default for PowerBudget {
    fn default() -> Self {
        // On phones, wait for the first native power sample.
        let initial = if cfg!(any(target_os = "android", target_os = "ios")) {
            PAUSED
        } else {
            DESKTOP
        };
        Self {
            generation: AtomicUsize::new(initial),
            usage: Mutex::default(),
        }
    }
}

#[derive(Clone, Copy, PartialEq, Eq)]
pub(super) struct Permit(usize);

impl PowerBudget {
    pub(super) fn update(&self, paused: bool, constrained: bool) {
        let mode = if paused {
            PAUSED
        } else if constrained {
            CONSTRAINED
        } else {
            MOBILE
        };
        // Invalidate even queued work across a brief pause/resume. Repeated
        // notifications for the same state must not interrupt a proof.
        let _ = self
            .generation
            .try_update(Ordering::Relaxed, Ordering::Relaxed, |old| {
                (old & MODE != mode).then(|| (old & !MODE).wrapping_add(MODE + 1) | mode)
            });
    }

    pub(super) fn permit(&self) -> Option<Permit> {
        let current = self.generation.load(Ordering::Relaxed);
        (current & MODE != PAUSED).then_some(Permit(current))
    }

    pub(super) fn compute<T>(
        &self,
        permit: Permit,
        song: bool,
        solve: impl FnOnce(Duration) -> Option<T>,
    ) -> Option<T> {
        if self.permit() != Some(permit) {
            return None;
        }
        if permit.0 == DESKTOP {
            return solve(if song {
                Duration::from_millis(50)
            } else {
                Duration::from_secs(2)
            });
        }
        // Never block a download, wait for more credits, or hold this lock
        // during network I/O. Count elapsed time even for unfinished work.
        let mut usage = self.usage.try_lock().ok()?;
        let start = Instant::now();
        let allowance = usage.allowance(start, permit.0 & MODE == CONSTRAINED, song)?;
        let result = solve(allowance);
        usage.used += start.elapsed();
        result
    }
}

#[derive(Default)]
struct Usage {
    last: Option<Instant>,
    used: Duration,
}

impl Usage {
    fn allowance(&mut self, now: Instant, constrained: bool, song: bool) -> Option<Duration> {
        // A small initial burst, then 6 or 12 ms per second across providers.
        // Reserve one third of the burst for session offers.
        let unit = Duration::from_millis(if constrained { 10 } else { 20 });
        let capacity = unit * 6;
        if let Some(last) = self.last.replace(now) {
            let elapsed = now
                .saturating_duration_since(last)
                .min(Duration::from_secs(10));
            let refill = elapsed * (capacity.as_millis() as u32) / 10_000;
            self.used = self.used.min(capacity).saturating_sub(refill);
        }
        let (limit, slice) = if song {
            (unit * 4, unit)
        } else {
            (capacity, unit * 4)
        };
        let available = limit.saturating_sub(self.used).min(slice);
        (available >= Duration::from_millis(1)).then_some(available)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_phones_require_a_power_sample_before_work() {
        let power = PowerBudget::default();
        if cfg!(any(target_os = "android", target_os = "ios")) {
            assert!(power.permit().is_none());
            power.update(false, true);
            let permit = power.permit().unwrap();
            assert_eq!(
                power.compute(permit, false, Some),
                Some(Duration::from_millis(40))
            );
        } else {
            let permit = power.permit().unwrap();
            assert_eq!(
                power.compute(permit, false, Some),
                Some(Duration::from_secs(2))
            );
            assert_eq!(
                power.compute(permit, true, Some),
                Some(Duration::from_millis(50))
            );
        }
    }

    #[test]
    fn bursts_share_one_budget_and_keep_room_for_sessions() {
        let now = Instant::now();
        for (constrained, unit) in [(true, 10), (false, 20)] {
            let unit = Duration::from_millis(unit);
            let mut usage = Usage::default();
            assert_eq!(usage.allowance(now, constrained, false), Some(unit * 4));
            for _ in 0..4 {
                let slice = usage.allowance(now, constrained, true).unwrap();
                assert_eq!(slice, unit);
                usage.used += slice;
            }
            assert_eq!(usage.allowance(now, constrained, true), None);
            let reserved = usage.allowance(now, constrained, false).unwrap();
            assert_eq!(reserved, unit * 2);
            usage.used += reserved;
            assert_eq!(usage.allowance(now, constrained, false), None);
            let next = now + Duration::from_secs(1);
            assert_eq!(
                usage.allowance(next, constrained, false),
                Some(unit * 6 / 10)
            );
            let later = now + Duration::from_secs(60);
            assert_eq!(usage.allowance(later, constrained, true), Some(unit));
        }
    }

    #[test]
    fn sustained_work_stays_bounded_across_repeated_offers() {
        let mut usage = Usage::default();
        let start = Instant::now();
        let mut total = Duration::ZERO;
        for ms in 0..60_000 {
            let now = start + Duration::from_millis(ms);
            if let Some(slice) = usage.allowance(now, true, ms % 5 != 0) {
                total += slice;
                usage.used += slice;
            }
        }
        assert!(total <= Duration::from_millis(60 + 60 * 6));
        assert!(total > Duration::from_millis(400));
    }

    #[test]
    fn parallel_work_is_skipped_and_power_changes_retire_old_permits() {
        let power = PowerBudget::default();
        power.update(false, true);
        let permit = power.permit().unwrap();
        power.update(false, true);
        let computed = power.compute(permit, true, |budget| {
            assert_eq!(budget, Duration::from_millis(10));
            let nested: Option<()> = power.compute(permit, false, |_| panic!("parallel work"));
            assert!(nested.is_none());
            power.update(true, true);
            assert!(power.permit().is_none());
            power.update(false, true);
            assert!(power.permit() != Some(permit));
            None::<()>
        });
        assert!(computed.is_none());
        assert!(power.usage.lock().unwrap().used > Duration::ZERO);
        let stale: Option<()> = power.compute(permit, true, |_| panic!("stale work"));
        assert!(stale.is_none());
        assert!(
            power
                .compute(power.permit().unwrap(), false, Some)
                .is_some()
        );
    }
}
