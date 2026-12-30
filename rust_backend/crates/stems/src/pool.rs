//! A few threads that stay alive between the steps of the network.
#![allow(unsafe_code)]

use std::panic::{AssertUnwindSafe, catch_unwind, resume_unwind};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{Arc, Condvar, Mutex, MutexGuard, PoisonError};
use std::thread::JoinHandle;

type Job = &'static (dyn Fn() + Sync);

#[derive(Default)]
struct State {
    job: Option<Job>,
    round: u64,
    busy: usize,
    failed: bool,
    closed: bool,
}

#[derive(Default)]
struct Shared {
    state: Mutex<State>,
    start: Condvar,
    done: Condvar,
}

impl Shared {
    fn state(&self) -> MutexGuard<'_, State> {
        self.state.lock().unwrap_or_else(PoisonError::into_inner)
    }
}

/// Memory a thread keeps while it goes from chunk to chunk.
pub trait Scratch {
    /// `exact` asks for arithmetic without the shortcuts of half precision.
    fn new(exact: bool) -> Self;
}

impl Scratch for () {
    fn new(_: bool) -> Self {}
}

pub struct Pool {
    /// What the threads tell their [Scratch].
    pub exact: bool,
    /// How many of the threads take chunks.
    pub width: usize,
    shared: Arc<Shared>,
    threads: Vec<JoinHandle<()>>,
}

impl Pool {
    /// `threads` counts the caller, so one thread starts no others.
    pub fn new(threads: usize) -> std::io::Result<Self> {
        let shared = Arc::new(Shared::default());
        let mut pool = Self {
            exact: false,
            width: threads.max(1),
            shared,
            threads: Vec::new(),
        };
        for _ in 1..threads.max(1) {
            let shared = pool.shared.clone();
            pool.threads.push(
                std::thread::Builder::new()
                    .name("song parts".into())
                    .spawn(move || work(&shared))?,
            );
        }
        Ok(pool)
    }

    /// How many threads there are, with the caller.
    pub fn threads(&self) -> usize {
        self.threads.len() + 1
    }

    /// Runs `job` once on every thread and returns when all of them are done.
    pub fn run(&mut self, job: &(dyn Fn() + Sync)) {
        if self.threads.is_empty() {
            return job();
        }
        // SAFETY: the job is dropped from the shared state below, after the
        // last thread left it, also when a part of the work panics.
        let shared_job = unsafe { std::mem::transmute::<&(dyn Fn() + Sync), Job>(job) };
        {
            let mut state = self.shared.state();
            state.job = Some(shared_job);
            state.round += 1;
            state.busy = self.threads.len();
            state.failed = false;
        }
        self.shared.start.notify_all();
        let own = catch_unwind(AssertUnwindSafe(job));
        let mut state = self.shared.state();
        while state.busy > 0 {
            state = self
                .shared
                .done
                .wait(state)
                .unwrap_or_else(PoisonError::into_inner);
        }
        state.job = None;
        let failed = state.failed;
        drop(state);
        if let Err(panic) = own {
            resume_unwind(panic);
        }
        assert!(!failed, "a part of the work failed");
    }

    /// Calls `each` with the number and contents of every chunk of `data`.
    pub fn chunks<S: Scratch>(
        &mut self,
        data: &mut [f32],
        size: usize,
        each: impl Fn(&mut S, usize, &mut [f32]) + Sync,
    ) {
        let exact = self.exact;
        let left = Mutex::new(data.chunks_mut(size).enumerate());
        let here = AtomicUsize::new(0);
        let width = self.width;
        self.run(&|| {
            if here.fetch_add(1, Ordering::Relaxed) >= width {
                return;
            }
            let mut own = S::new(exact);
            loop {
                let next = left.lock().unwrap_or_else(PoisonError::into_inner).next();
                let Some((index, chunk)) = next else { break };
                each(&mut own, index, chunk);
            }
        });
    }
}

impl Drop for Pool {
    fn drop(&mut self) {
        self.shared.state().closed = true;
        self.shared.start.notify_all();
        for thread in self.threads.drain(..) {
            let _ = thread.join();
        }
    }
}

fn work(shared: &Shared) {
    let mut seen = 0;
    loop {
        let job = {
            let mut state = shared.state();
            while !state.closed && state.round == seen {
                state = shared
                    .start
                    .wait(state)
                    .unwrap_or_else(PoisonError::into_inner);
            }
            if state.closed {
                return;
            }
            seen = state.round;
            state.job
        };
        let failed = job.is_some_and(|job| catch_unwind(AssertUnwindSafe(job)).is_err());
        let mut state = shared.state();
        state.failed |= failed;
        state.busy -= 1;
        if state.busy == 0 {
            shared.done.notify_one();
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn every_chunk_is_worked_on_once() {
        let mut pool = Pool::new(4).unwrap();
        for _ in 0..200 {
            let mut data = vec![0.0; 1003];
            pool.chunks(&mut data, 10, |(), index, chunk| {
                chunk
                    .iter_mut()
                    .for_each(|value| *value += index as f32 + 1.0);
            });
            assert!(
                data.iter()
                    .enumerate()
                    .all(|(i, v)| *v == (i / 10) as f32 + 1.0)
            );
        }
    }

    #[test]
    fn a_failure_reaches_the_caller_and_the_pool_goes_on() {
        let mut pool = Pool::new(3).unwrap();
        let mut data = vec![0.0; 30];
        let failed = catch_unwind(AssertUnwindSafe(|| {
            pool.chunks(&mut data, 1, |(), index, _| assert!(index != 7));
        }));
        assert!(failed.is_err());
        pool.chunks(&mut data, 1, |(), _, chunk| chunk[0] = 1.0);
        assert!(data.iter().all(|value| *value == 1.0));
    }
}
