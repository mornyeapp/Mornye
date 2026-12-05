//! Telegram transport over MTProto (pure Rust, no TDLib binary), signed in as
//! the user so that files up to 2 GB work in both directions. The Bot API
//! cannot do that: bots download at most 20 MB.
//!
//! The user's own API id and hash come from my.telegram.org. They are passed
//! in by the app and never stored in this crate. The session file is the
//! login, so the app must keep it in private storage.

use std::path::Path;
use std::sync::Arc;

use grammers_client::media::Media;
use grammers_client::message::InputMessage;
use grammers_client::tl;
use grammers_client::{Client, SignInError};
use grammers_mtsender::SenderPool;
use grammers_session::storages::SqliteSession;
use grammers_session::types::PeerRef;
use tokio::task::JoinHandle;

use crate::error::Error;
use crate::model::{LocalTrack, RemoteTrack, TrackMeta};
use crate::remote::Remote;

fn tg<E: std::fmt::Display>(e: E) -> Error {
    Error::Telegram(e.to_string())
}

pub struct TelegramRemote {
    client: Client,
    api_hash: String,
    chat: PeerRef,
    runner: JoinHandle<()>,
}

/// Where the second login step stands.
pub enum LoginStep {
    SignedIn,
    /// The account has two-step verification; call [`TelegramRemote::submit_password`].
    PasswordRequired { hint: Option<String> },
}

impl TelegramRemote {
    /// Opens (or creates) the session file and connects. Files go to "Saved
    /// Messages", which only the user can see and which syncs everywhere.
    pub async fn connect(session_path: &Path, api_id: i32, api_hash: &str) -> Result<Self, Error> {
        let session = Arc::new(SqliteSession::open(session_path).await.map_err(tg)?);
        let SenderPool { runner, handle, .. } = SenderPool::new(Arc::clone(&session), api_id);
        let client = Client::new(handle);
        let runner = tokio::spawn(runner.run());
        let chat = PeerRef::from(tl::types::InputPeerSelf {});
        Ok(Self { client, api_hash: api_hash.to_owned(), chat, runner })
    }

    pub async fn is_signed_in(&self) -> Result<bool, Error> {
        self.client.is_authorized().await.map_err(tg)
    }

    /// Asks Telegram to send a login code to the user's other devices. The
    /// token is kept by the caller until the code is typed in.
    pub async fn request_code(&self, phone: &str) -> Result<grammers_client::client::LoginToken, Error> {
        self.client.request_login_code(phone, &self.api_hash).await.map_err(tg)
    }

    pub async fn submit_code(
        &self,
        token: &grammers_client::client::LoginToken,
        code: &str,
    ) -> Result<(LoginStep, Option<grammers_client::client::PasswordToken>), Error> {
        match self.client.sign_in(token, code.trim()).await {
            Ok(_) => Ok((LoginStep::SignedIn, None)),
            Err(SignInError::PasswordRequired(t)) => {
                let hint = t.hint().map(str::to_owned);
                Ok((LoginStep::PasswordRequired { hint }, Some(t)))
            }
            Err(e) => Err(Error::Auth(e.to_string())),
        }
    }

    pub async fn submit_password(
        &self,
        token: grammers_client::client::PasswordToken,
        password: &str,
    ) -> Result<(), Error> {
        self.client
            .check_password(token, password.as_bytes())
            .await
            .map(|_| ())
            .map_err(|e| Error::Auth(e.to_string()))
    }

    pub async fn sign_out(&self) -> Result<(), Error> {
        self.client.sign_out().await.map(|_| ()).map_err(tg)
    }
}

impl Drop for TelegramRemote {
    fn drop(&mut self) {
        self.runner.abort();
    }
}

impl Remote for TelegramRemote {
    async fn list(&self) -> Result<Vec<RemoteTrack>, Error> {
        let mut out = Vec::new();
        let mut messages = self.client.iter_messages(self.chat);
        while let Some(msg) = messages.next().await.map_err(tg)? {
            if msg.media().is_none() {
                continue;
            }
            if let Some(meta) = TrackMeta::from_caption(msg.text()) {
                out.push(RemoteTrack { id: msg.id(), meta });
            }
        }
        Ok(out)
    }

    async fn upload(&self, track: &LocalTrack) -> Result<RemoteTrack, Error> {
        let name = track
            .abs
            .file_name()
            .map(|n| n.to_string_lossy().into_owned())
            .unwrap_or_else(|| "track".into());
        let mut file = tokio::fs::File::open(&track.abs).await?;
        let size = usize::try_from(track.meta.size).map_err(tg)?;
        let uploaded = self.client.upload_stream(&mut file, size, name).await?;
        let message = InputMessage::new().text(track.meta.caption()).file(uploaded);
        let sent = self.client.send_message(self.chat, message).await.map_err(tg)?;
        Ok(RemoteTrack { id: sent.id(), meta: track.meta.clone() })
    }

    async fn download(&self, track: &RemoteTrack, dest: &Path) -> Result<(), Error> {
        let found = self
            .client
            .get_messages_by_id(self.chat, &[track.id])
            .await
            .map_err(tg)?;
        let media = found
            .into_iter()
            .flatten()
            .next()
            .and_then(|m| m.media())
            .ok_or_else(|| Error::Telegram(format!("message {} no longer has a file", track.id)))?;
        match media {
            Media::Document(_) => self.client.download_media(&media, dest).await.map_err(tg),
            _ => Err(Error::Telegram(format!("message {} is not a document", track.id))),
        }
    }
}
