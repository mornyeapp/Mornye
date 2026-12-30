//! How much audio one phone keeps on the bus for one DAC, found while playing.
//!
//! Too little leaves a gap whenever the worker runs late. Too much can stop
//! the phone's USB controller: on an Android 17 phone every song went silent
//! after a second with exactly 256 packets queued, and played with 224.

/// Where a DAC nothing is known about starts: the most that stays clear of
/// the 256 packets a controller keeps in one piece.
pub const START_MS: u32 = 28;

/// Each step up is taken once the one before it left a gap.
const STEPS: [u32; 4] = [16, 24, START_MS, 64];

/// The most a user can pick.
const CHOSEN_MAX_MS: u32 = 128;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct QueueFit {
    depth_ms: u32,
    /// The least that stopped the controller, or zero.
    limit_ms: u32,
    /// The most a gap may lead to.
    most_ms: u32,
}

impl QueueFit {
    /// `chosen_ms` is the user's own setting, `learned_ms` and `limit_ms` what
    /// earlier songs found out; zero stands for none.
    pub fn new(chosen_ms: u32, learned_ms: u32, limit_ms: u32) -> Self {
        let depth_ms = match chosen_ms {
            0 if STEPS.contains(&learned_ms) => learned_ms,
            0 => START_MS,
            _ => chosen_ms.min(CHOSEN_MAX_MS),
        };
        let mut fit = Self {
            depth_ms,
            limit_ms,
            most_ms: if chosen_ms == 0 { STEPS[3] } else { depth_ms },
        };
        if fit.is_refused(depth_ms) {
            fit.depth_ms = fit.below();
        }
        fit
    }

    /// A DAC that steers the packet rate hears of a deep queue too late.
    pub fn follow_feedback(&mut self) {
        self.most_ms = self.most_ms.min(self.depth_ms.max(START_MS));
    }

    pub fn depth_ms(&self) -> u32 {
        self.depth_ms
    }

    pub fn limit_ms(&self) -> u32 {
        self.limit_ms
    }

    /// The deepest this can still get, for buffers allocated once.
    pub fn deepest_ms(&self) -> u32 {
        self.most_ms.max(self.depth_ms)
    }

    /// The bus ran dry with music waiting. True when there is a deeper step.
    pub fn ran_dry(&mut self) -> bool {
        let next = STEPS.into_iter().find(|ms| *ms > self.depth_ms);
        match next {
            Some(ms) if ms <= self.most_ms && !self.is_refused(ms) => {
                self.depth_ms = ms;
                true
            }
            _ => false,
        }
    }

    /// The controller stopped at this depth. The shallowest step has nothing
    /// below it, so there the depth was not the reason.
    pub fn stopped(&mut self) {
        if self.depth_ms > STEPS[0] {
            self.limit_ms = self.depth_ms;
            self.depth_ms = self.below();
        }
    }

    fn is_refused(&self, ms: u32) -> bool {
        self.limit_ms > 0 && ms >= self.limit_ms
    }

    fn below(&self) -> u32 {
        STEPS
            .into_iter()
            .rev()
            .find(|ms| *ms < self.limit_ms)
            .unwrap_or(STEPS[0])
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_gap_leads_to_a_deeper_queue_until_the_last_step() {
        let mut fit = QueueFit::new(0, 0, 0);
        assert_eq!(fit.depth_ms(), START_MS);
        assert!(fit.ran_dry());
        assert_eq!(fit.depth_ms(), 64);
        assert!(!fit.ran_dry());
        assert_eq!(fit.deepest_ms(), 64);
    }

    #[test]
    fn a_stopped_controller_leads_to_a_shallower_queue_and_is_not_tried_again() {
        let mut fit = QueueFit::new(0, 64, 0);
        fit.stopped();
        assert_eq!((fit.depth_ms(), fit.limit_ms()), (START_MS, 64));
        assert!(!fit.ran_dry());
        fit.stopped();
        assert_eq!((fit.depth_ms(), fit.limit_ms()), (24, START_MS));
        fit.stopped();
        fit.stopped();
        assert_eq!((fit.depth_ms(), fit.limit_ms()), (16, 24));
        // The next song starts where this one ended.
        assert_eq!(QueueFit::new(0, 16, 24).depth_ms(), 16);
        assert_eq!(QueueFit::new(0, 0, 24).depth_ms(), 16);
    }

    #[test]
    fn a_step_up_after_a_shallow_start_stays_under_the_limit() {
        let mut fit = QueueFit::new(0, 16, START_MS);
        assert!(fit.ran_dry());
        assert_eq!(fit.depth_ms(), 24);
        assert!(!fit.ran_dry());
    }

    #[test]
    fn a_chosen_depth_only_changes_when_the_controller_stops() {
        let mut fit = QueueFit::new(128, 16, 0);
        assert_eq!((fit.depth_ms(), fit.deepest_ms()), (128, 128));
        assert!(!fit.ran_dry());
        fit.stopped();
        assert_eq!((fit.depth_ms(), fit.limit_ms()), (64, 128));
        assert!(!QueueFit::new(16, 0, 0).ran_dry());
        assert_eq!(QueueFit::new(9000, 0, 0).depth_ms(), 128);
        assert_eq!(QueueFit::new(64, 0, 64).depth_ms(), START_MS);
    }

    #[test]
    fn a_dac_with_feedback_never_goes_past_the_start_on_its_own() {
        let mut fit = QueueFit::new(0, 0, 0);
        fit.follow_feedback();
        assert!(!fit.ran_dry());
        let mut chosen = QueueFit::new(64, 0, 0);
        chosen.follow_feedback();
        assert_eq!(chosen.depth_ms(), 64);
    }

    #[test]
    fn a_remembered_depth_that_is_no_step_is_ignored() {
        assert_eq!(QueueFit::new(0, 32, 0).depth_ms(), START_MS);
    }
}
