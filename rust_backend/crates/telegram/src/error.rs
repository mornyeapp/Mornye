use std::io;

#[derive(Debug, thiserror::Error)]
pub enum Error {
    #[error("i/o error: {0}")]
    Io(#[from] io::Error),
    #[error("telegram error: {0}")]
    Telegram(String),
    #[error("not signed in: {0}")]
    Auth(String),
    #[error("{0} is larger than Telegram allows (2 GB)")]
    TooLarge(String),
    #[error("downloaded file does not match its recorded checksum: {0}")]
    Integrity(String),
    #[error("remote path is not safe to write: {0}")]
    UnsafePath(String),
}
