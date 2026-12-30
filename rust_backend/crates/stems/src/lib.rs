//! Takes a song apart into drums, bass, vocals and everything else, on the
//! device. The model is Hybrid Transformer Demucs (HTDemucs), which people
//! download; this crate runs it without a machine learning runtime.

mod fourier;
mod kernel;
mod math;
mod network;
mod pool;
mod resample;
mod stream;
mod weights;

pub use kernel::is_supported;
pub use network::{SEGMENT, SOURCES};
pub use stream::{PARTS, Piece, Stream, TakeApart};
pub use weights::ModelError;

use kernel::{Mat, Packs, multiply};
use network::Network;
use pool::Pool;
use std::path::Path;
use std::sync::atomic::AtomicBool;
use std::sync::{Mutex, PoisonError};
use std::time::{Duration, Instant};
use weights::Weights;

/// Samples a second the model knows.
pub const RATE: u32 = 44_100;

/// The work was asked to end before it was done.
#[derive(Debug, thiserror::Error)]
#[error("stopped")]
pub struct Stopped;

/// Drums, bass, everything else and vocals, each with a left and a right
/// channel.
pub type Sources = [[Vec<f32>; 2]; SOURCES];

pub struct Separator {
    network: Network,
    /// Two songs take turns, which also keeps the memory of one.
    pool: Mutex<Pool>,
}

impl Separator {
    /// Reads and checks the model, and starts `threads` threads for it.
    pub fn open(model: &Path, threads: usize) -> Result<Self, ModelError> {
        if !is_supported() {
            return Err(ModelError::Processor);
        }
        let network = Network::new(Weights::open(model)?)?;
        Ok(Self {
            network,
            pool: Mutex::new(Pool::new(threads)?),
        })
    }
}

/// The threads that work when there is time, which wakes fewer cores.
const CALM: usize = 2;

/// How many seconds of a song this processor would take apart in a second,
/// guessed from a tenth of a second of the same arithmetic, before anybody
/// downloads the model. None where the model cannot run.
pub fn guess_speed(threads: usize) -> Option<f64> {
    /// Products of one size that take as long as a segment.
    const PRODUCTS: f64 = 5600.0;
    const SIZE: usize = 384;
    const WARM_UP: Duration = Duration::from_millis(40);
    const TRIAL: Duration = Duration::from_millis(70);
    if !is_supported() {
        return None;
    }
    let mut pool = Pool::new(threads).ok()?;
    let given = vec![0.5; SIZE * SIZE];
    let mut time = |least: Duration| {
        let clock = Instant::now();
        let mut done = 0;
        while clock.elapsed() < least {
            let mut out = vec![0.0; SIZE * SIZE * pool.threads()];
            pool.chunks(&mut out, SIZE * SIZE, |packs: &mut Packs, _, out| {
                let given = Mat::rows(&given, SIZE);
                multiply(SIZE, SIZE, SIZE, given, given, out, SIZE, packs);
            });
            done += pool.threads();
        }
        f64::from(done as u32) / clock.elapsed().as_secs_f64()
    };
    time(WARM_UP);
    Some(time(TRIAL) / PRODUCTS * SEGMENT as f64 / f64::from(RATE))
}

fn is_whole(sound: &[f32]) -> bool {
    sound.iter().map(|value| value * 0.0).sum::<f32>() == 0.0
}

impl TakeApart for Separator {
    fn take_apart(
        &self,
        left: &[f32],
        right: &[f32],
        hurry: bool,
        stop: &AtomicBool,
    ) -> Result<Sources, Stopped> {
        let mut pool = self.pool.lock().unwrap_or_else(PoisonError::into_inner);
        pool.width = if hurry { pool.threads() } else { CALM };
        // Half precision could overflow on a song nobody has tried.
        for exact in [false, true] {
            pool.exact = exact;
            let sources = self.network.run(&mut pool, left, right, stop)?;
            if exact || sources.iter().flatten().all(|side| is_whole(side)) {
                return Ok(sources);
            }
        }
        unreachable!()
    }
}
