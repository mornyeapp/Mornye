//! JSON facade over the sync engine, shaped like the app's method channel:
//! a method name plus a JSON object in, a JSON value out. Desktop dispatches
//! to it directly; the Android and iOS hosts forward to it the same way.
//!
//! Methods (all names are prefixed `telegram`):
//! - `Status` → `{signedIn, syncing, configured}`
//! - `Connect {apiId, apiHash, sessionPath}` → `{signedIn}`
//! - `RequestCode {phone}` → `{}`
//! - `SubmitCode {code}` → `{status: "signedIn" | "passwordRequired", hint?}`
//! - `SubmitPassword {password}` → `{status: "signedIn"}`
//! - `SignOut` → `{}`
//! - `StartSync {root, mode: "upload" | "download" | "both"}` → `{}`; progress
//!   arrives through the emitter as `telegramEvent` objects.
//! - `CancelSync` → `{}`

use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};

use grammers_client::client::{LoginToken, PasswordToken};
use serde_json::{Value, json};
use tokio::runtime::Runtime;

use crate::engine::{Event, sync_cancellable};
use crate::model::SyncMode;
use crate::tg::{LoginStep, TelegramRemote};

/// Receives `(method, arguments)` pushes for the Dart side.
pub type Emitter = Arc<dyn Fn(&str, Value) + Send + Sync>;

#[derive(Default)]
struct State {
    remote: Option<Arc<TelegramRemote>>,
    login: Option<LoginToken>,
    password: Option<PasswordToken>,
    cancel: Option<Arc<AtomicBool>>,
}

pub struct Service {
    runtime: Runtime,
    state: Arc<Mutex<State>>,
    emit: Emitter,
}

fn text(args: &Value, key: &str) -> Result<String, String> {
    args.get(key)
        .and_then(Value::as_str)
        .map(str::to_owned)
        .filter(|v| !v.is_empty())
        .ok_or_else(|| format!("Missing {key}"))
}

impl Service {
    pub fn new(emit: Emitter) -> Self {
        let runtime = tokio::runtime::Builder::new_multi_thread()
            .worker_threads(2)
            .enable_all()
            .build()
            .expect("telegram runtime");
        Self { runtime, state: Arc::new(Mutex::new(State::default())), emit }
    }

    fn remote(&self) -> Result<Arc<TelegramRemote>, String> {
        self.state
            .lock()
            .expect("telegram state")
            .remote
            .clone()
            .ok_or_else(|| "Telegram is not connected. Add your API ID and hash first.".to_owned())
    }

    /// Runs one method. Blocks the calling thread for network round trips, so
    /// callers use their worker pool, as for the other backend methods.
    pub fn call(&self, method: &str, args: &Value) -> Result<Value, String> {
        match method {
            "telegramStatus" => {
                let state = self.state.lock().expect("telegram state");
                let configured = state.remote.is_some();
                let syncing = state.cancel.is_some();
                let remote = state.remote.clone();
                drop(state);
                let signed_in = match remote {
                    Some(r) => self.runtime.block_on(r.is_signed_in()).unwrap_or(false),
                    None => false,
                };
                Ok(json!({"configured": configured, "signedIn": signed_in, "syncing": syncing}))
            }
            "telegramConnect" => {
                let api_id: i32 = args
                    .get("apiId")
                    .and_then(Value::as_i64)
                    .and_then(|v| i32::try_from(v).ok())
                    .ok_or("Missing apiId")?;
                let hash = text(args, "apiHash")?;
                let path = PathBuf::from(text(args, "sessionPath")?);
                let remote = self
                    .runtime
                    .block_on(TelegramRemote::connect(&path, api_id, &hash))
                    .map_err(|e| e.to_string())?;
                let signed_in = self.runtime.block_on(remote.is_signed_in()).map_err(|e| e.to_string())?;
                self.state.lock().expect("telegram state").remote = Some(Arc::new(remote));
                Ok(json!({"signedIn": signed_in}))
            }
            "telegramRequestCode" => {
                let remote = self.remote()?;
                let token = self
                    .runtime
                    .block_on(remote.request_code(&text(args, "phone")?))
                    .map_err(|e| e.to_string())?;
                self.state.lock().expect("telegram state").login = Some(token);
                Ok(json!({}))
            }
            "telegramSubmitCode" => {
                let remote = self.remote()?;
                let token = self
                    .state
                    .lock()
                    .expect("telegram state")
                    .login
                    .take()
                    .ok_or("Request a code first")?;
                let code = text(args, "code")?;
                let (step, password) = self
                    .runtime
                    .block_on(remote.submit_code(&token, &code))
                    .map_err(|e| {
                        // A wrong code can be retried with the same token.
                        self.state.lock().expect("telegram state").login = Some(token);
                        e.to_string()
                    })?;
                match step {
                    LoginStep::SignedIn => Ok(json!({"status": "signedIn"})),
                    LoginStep::PasswordRequired { hint } => {
                        self.state.lock().expect("telegram state").password = password;
                        Ok(json!({"status": "passwordRequired", "hint": hint}))
                    }
                }
            }
            "telegramSubmitPassword" => {
                let remote = self.remote()?;
                let token = self
                    .state
                    .lock()
                    .expect("telegram state")
                    .password
                    .take()
                    .ok_or("Enter the login code first")?;
                self.runtime
                    .block_on(remote.submit_password(token, &text(args, "password")?))
                    .map_err(|e| e.to_string())?;
                Ok(json!({"status": "signedIn"}))
            }
            "telegramSignOut" => {
                let remote = self.remote()?;
                self.runtime.block_on(remote.sign_out()).map_err(|e| e.to_string())?;
                let mut state = self.state.lock().expect("telegram state");
                *state = State::default();
                Ok(json!({}))
            }
            "telegramStartSync" => self.start_sync(args),
            "telegramCancelSync" => {
                if let Some(flag) = self.state.lock().expect("telegram state").cancel.as_ref() {
                    flag.store(true, Ordering::SeqCst);
                }
                Ok(json!({}))
            }
            other => Err(format!("Unknown Telegram method {other}")),
        }
    }

    fn start_sync(&self, args: &Value) -> Result<Value, String> {
        let remote = self.remote()?;
        let root = PathBuf::from(text(args, "root")?);
        let mode = match text(args, "mode")?.as_str() {
            "upload" => SyncMode::Upload,
            "download" => SyncMode::Download,
            "both" => SyncMode::Both,
            other => return Err(format!("Unknown sync mode {other}")),
        };
        if !root.is_dir() {
            return Err("Choose an existing music folder".to_owned());
        }
        let flag = Arc::new(AtomicBool::new(false));
        {
            let mut state = self.state.lock().expect("telegram state");
            if state.cancel.is_some() {
                return Err("A sync is already running".to_owned());
            }
            state.cancel = Some(Arc::clone(&flag));
        }
        let emit = Arc::clone(&self.emit);
        let state = Arc::clone(&self.state);
        self.runtime.spawn(async move {
            let push = |value: Value| emit("telegramEvent", value);
            let events = |event: Event| {
                push(match event {
                    Event::Scanned { local, remote } => json!({"type": "scanned", "local": local, "remote": remote}),
                    Event::Planned { uploads, downloads } => {
                        json!({"type": "planned", "uploads": uploads, "downloads": downloads})
                    }
                    Event::Uploaded(path) => json!({"type": "uploaded", "path": path}),
                    Event::Downloaded(path) => json!({"type": "downloaded", "path": path}),
                    Event::Failed { path, reason } => json!({"type": "failed", "path": path, "reason": reason}),
                });
            };
            let cancelled = Arc::clone(&flag);
            let result =
                sync_cancellable(remote.as_ref(), &root, mode, events, move || cancelled.load(Ordering::SeqCst)).await;
            state.lock().expect("telegram state").cancel = None;
            push(match result {
                Ok(r) => json!({
                    "type": "done", "uploaded": r.uploaded, "downloaded": r.downloaded,
                    "failed": r.failed, "cancelled": r.cancelled,
                }),
                Err(e) => json!({"type": "error", "reason": e.to_string()}),
            });
        });
        Ok(json!({}))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn service() -> Service {
        Service::new(Arc::new(|_, _| {}))
    }

    #[test]
    fn status_before_connect_is_idle() {
        let s = service().call("telegramStatus", &Value::Null).unwrap();
        assert_eq!(s, json!({"configured": false, "signedIn": false, "syncing": false}));
    }

    #[test]
    fn methods_need_a_connection_and_valid_arguments() {
        let svc = service();
        assert!(svc.call("telegramRequestCode", &json!({"phone": "+10000000000"})).unwrap_err().contains("not connected"));
        assert!(svc.call("telegramConnect", &json!({"apiHash": "x", "sessionPath": "/x"})).unwrap_err().contains("apiId"));
        assert!(svc.call("telegramStartSync", &json!({})).is_err());
        assert!(svc.call("telegramNope", &Value::Null).unwrap_err().contains("Unknown"));
    }
}
