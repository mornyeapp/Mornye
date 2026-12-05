//! Telegram library sync.
//!
//! Mirrors a music folder to a private Telegram chat (normally "Saved
//! Messages") and restores it on another device. Each audio file becomes one
//! document message whose caption carries a small JSON record: the relative
//! path, the size and the SHA-256 of the content. That caption is the only
//! index, so any device signed in to the same account can rebuild the folder
//! without a server of ours.
//!
//! The engine (`scan`, `plan`, `engine`) is independent of Telegram and talks
//! to a [`remote::Remote`]. The MTProto implementation lives in `tg`.

pub mod engine;
pub mod error;
pub mod model;
pub mod plan;
pub mod remote;
pub mod scan;
pub mod service;
pub mod session_store;
pub mod tg;

pub use engine::{Event, Report, sync, sync_cancellable};
pub use error::Error;
pub use model::{LocalTrack, RemoteTrack, SyncMode, TrackMeta};
