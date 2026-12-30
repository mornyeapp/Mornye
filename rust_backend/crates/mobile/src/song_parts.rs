//! Drums, bass and vocals of the song that plays, for the players of every
//! platform. A player reads the song ahead, hands it over and mixes what
//! comes back into the sound at the same place.
use mornye_stems::{ModelError, PARTS, RATE, SEGMENT, Separator, Stream, TakeApart};
use serde_json::{Value, json};
use std::path::Path;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, MutexGuard, PoisonError, Weak};
use std::time::Instant;

#[derive(Debug, thiserror::Error)]
#[cfg_attr(feature = "uniffi", derive(uniffi::Error))]
#[cfg_attr(feature = "uniffi", uniffi(flat_error))]
pub enum SongPartsError {
    #[error("{0}")]
    Model(String),
}

/// The model in use. It leaves the memory with the last song that needs it.
static MODEL: Mutex<Option<(String, Weak<Separator>)>> = Mutex::new(None);

fn separator(path: &str) -> Result<Arc<Separator>, ModelError> {
    let mut model = lock(&MODEL);
    if let Some((held, separator)) = &*model
        && held == path
        && let Some(separator) = separator.upgrade()
    {
        return Ok(separator);
    }
    let separator = Arc::new(Separator::open(Path::new(path), threads())?);
    *model = Some((path.to_owned(), Arc::downgrade(&separator)));
    Ok(separator)
}

/// Leaves a quarter of the processor to the player and the screen.
fn threads() -> usize {
    std::thread::available_parallelism().map_or(1, |all| (all.get() * 3 / 4).clamp(1, 6))
}

fn lock<T>(mutex: &Mutex<T>) -> MutexGuard<'_, T> {
    mutex.lock().unwrap_or_else(PoisonError::into_inner)
}

/// One song from one place on.
#[cfg_attr(feature = "uniffi", derive(uniffi::Object))]
pub struct SongParts {
    stream: Mutex<Stream>,
    stopped: AtomicBool,
}

impl SongParts {
    /// The samples of one frame of [Self::next_frames].
    pub const VALUES: usize = PARTS * 2;

    pub fn start(model: &str, rate: u32) -> Result<Self, SongPartsError> {
        let separator =
            separator(model).map_err(|error| SongPartsError::Model(error.to_string()))?;
        Ok(Self {
            stream: Mutex::new(Stream::new(separator, rate)),
            stopped: AtomicBool::new(false),
        })
    }

    /// Adds frames of a left and a right sample.
    pub fn push_frames(&self, frames: &[f32]) {
        let (frames, _) = frames.as_chunks::<2>();
        let left: Vec<f32> = frames.iter().map(|frame| frame[0]).collect();
        let right: Vec<f32> = frames.iter().map(|frame| frame[1]).collect();
        lock(&self.stream).push(&left, &right);
    }

    /// The next frames of drums, bass and vocals, each left and right. Takes
    /// about a second; nothing comes back when more of the song is needed,
    /// at its end and after [Self::stop]. `hurry` uses more of the processor.
    pub fn next_frames(&self, hurry: bool) -> Option<Vec<f32>> {
        let piece = lock(&self.stream).next(hurry, &self.stopped).ok()??;
        let sides: Vec<&[f32]> = piece.iter().flatten().map(Vec::as_slice).collect();
        let count = sides[0].len();
        let mut frames = vec![0.0; count * Self::VALUES];
        let (all, _) = frames.as_chunks_mut::<{ Self::VALUES }>();
        for (place, side) in sides.into_iter().enumerate() {
            for (frame, value) in all.iter_mut().zip(side) {
                frame[place] = *value;
            }
        }
        Some(frames)
    }
}

#[cfg_attr(feature = "uniffi", uniffi::export)]
impl SongParts {
    /// `rate` is that of the song, which the parts come back in.
    #[cfg_attr(feature = "uniffi", uniffi::constructor)]
    pub fn open(model: String, rate: u32) -> Result<Arc<Self>, SongPartsError> {
        Self::start(&model, rate).map(Arc::new)
    }

    /// [Self::push_frames] with 32-bit floats as little-endian bytes.
    pub fn push(&self, frames: Vec<u8>) {
        let (values, _) = frames.as_chunks::<4>();
        let values: Vec<f32> = values
            .iter()
            .map(|value| f32::from_le_bytes(*value))
            .collect();
        self.push_frames(&values);
    }

    /// The song ends after what was handed over.
    pub fn end(&self) {
        lock(&self.stream).end();
    }

    /// [Self::next_frames] as little-endian bytes.
    pub fn next(&self, hurry: bool) -> Option<Vec<u8>> {
        let frames = self.next_frames(hurry)?;
        Some(frames.into_iter().flat_map(f32::to_le_bytes).collect())
    }

    /// Whether [Self::next] can go on without more of the song.
    pub fn is_fed(&self) -> bool {
        lock(&self.stream).is_fed()
    }

    pub fn is_done(&self) -> bool {
        lock(&self.stream).is_done()
    }

    /// Ends a [Self::next] on another thread within a moment.
    pub fn stop(&self) {
        self.stopped.store(true, Ordering::Relaxed);
    }
}

/// Whether this device could take songs apart, and about how fast, without
/// the model.
pub(crate) fn guess() -> Value {
    json!({"speed": mornye_stems::guess_speed(threads())})
}

/// How many seconds of a song this device takes apart in one second.
pub(crate) fn measure(request: &Value) -> Result<Value, String> {
    let path = request["path"]
        .as_str()
        .filter(|path| !path.is_empty())
        .ok_or("Missing model")?;
    let separator = separator(path).map_err(|error| error.to_string())?;
    // Noise, so no step of the network has it easier than with a song.
    let mut seed = 1u32;
    let sound: Vec<f32> = (0..SEGMENT)
        .map(|_| {
            seed = seed.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
            (seed >> 16) as f32 / 65_536.0 - 0.5
        })
        .collect();
    let clock = Instant::now();
    separator
        .take_apart(&sound, &sound, true, &AtomicBool::new(false))
        .map_err(|error| error.to_string())?;
    let seconds = SEGMENT as f64 / f64::from(RATE);
    Ok(json!({"speed": seconds / clock.elapsed().as_secs_f64().max(1e-3)}))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_file_that_is_no_model_is_refused() {
        let path = std::env::temp_dir().join(format!("mornye-parts-{}", std::process::id()));
        std::fs::write(&path, b"<html>not found</html>").expect("write");
        let name = path.to_string_lossy().into_owned();
        assert!(SongParts::open(name.clone(), 44_100).is_err());
        assert!(measure(&json!({"path": name})).is_err());
        assert!(measure(&json!({})).is_err());
        std::fs::remove_file(&path).expect("remove");
        assert!(SongParts::open(name, 44_100).is_err());
    }
}
