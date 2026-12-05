use std::future::Future;
use std::path::Path;

use crate::error::Error;
use crate::model::{LocalTrack, RemoteTrack};

/// Where the library is mirrored. Implemented for Telegram in `tg`, and by an
/// in-memory fake in the engine tests.
pub trait Remote: Send + Sync {
    /// Every track already stored, newest information wins on duplicates.
    fn list(&self) -> impl Future<Output = Result<Vec<RemoteTrack>, Error>> + Send;
    fn upload(&self, track: &LocalTrack) -> impl Future<Output = Result<RemoteTrack, Error>> + Send;
    /// Writes the file content to `dest`.
    fn download(&self, track: &RemoteTrack, dest: &Path) -> impl Future<Output = Result<(), Error>> + Send;
}
