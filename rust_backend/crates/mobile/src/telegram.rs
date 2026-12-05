//! Telegram library sync for Android and iOS: the same `telegram*` methods
//! the desktop runs (`mornye_telegram::service`). Progress arrives as
//! `{"method":"telegramEvent","arguments":{…}}` JSON from `next_event`, which
//! the platform host pulls on a thread, as it does for Mornye Link.

use mornye_telegram::service::Service;
use serde_json::Value;
use std::collections::VecDeque;
use std::sync::{Arc, Condvar, Mutex};
use std::time::Duration;

/// A sync emits one event per song. Past this many unread, the oldest go
/// first; only a host that stopped reading reaches it.
const MAX_QUEUED_EVENTS: usize = 4096;

#[derive(Debug, thiserror::Error, uniffi::Error)]
#[uniffi(flat_error)]
pub enum TelegramBridgeError {
    #[error("{0}")]
    Failed(String),
}

#[derive(Default)]
struct Events {
    queue: Mutex<VecDeque<String>>,
    ready: Condvar,
}

#[derive(uniffi::Object)]
pub struct TelegramBridge {
    service: Service,
    events: Arc<Events>,
}

#[uniffi::export]
impl TelegramBridge {
    #[uniffi::constructor]
    pub fn new() -> Arc<Self> {
        let events = Arc::new(Events::default());
        let sink = Arc::clone(&events);
        let service = Service::new(Arc::new(move |method, arguments| {
            let mut queue = sink.queue.lock().expect("telegram events");
            if queue.len() == MAX_QUEUED_EVENTS {
                queue.pop_front();
            }
            queue.push_back(
                serde_json::json!({"method": method, "arguments": arguments}).to_string(),
            );
            sink.ready.notify_all();
        }));
        Arc::new(Self { service, events })
    }

    /// Runs a `telegram*` method with JSON arguments; answers JSON.
    pub fn call(&self, method: String, args_json: String) -> Result<String, TelegramBridgeError> {
        let args = if args_json.trim().is_empty() {
            Value::Null
        } else {
            serde_json::from_str(&args_json)
                .map_err(|error| TelegramBridgeError::Failed(error.to_string()))?
        };
        self.service
            .call(&method, &args)
            .map(|value| value.to_string())
            .map_err(TelegramBridgeError::Failed)
    }

    /// The next `{"method","arguments"}` JSON, or none after `timeout_ms`.
    pub fn next_event(&self, timeout_ms: u64) -> Option<String> {
        let queue = self.events.queue.lock().expect("telegram events");
        let (mut queue, _) = self
            .events
            .ready
            .wait_timeout_while(queue, Duration::from_millis(timeout_ms), |queue| {
                queue.is_empty()
            })
            .expect("telegram events");
        queue.pop_front()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn answers_status_and_rejects_bad_calls() {
        let bridge = TelegramBridge::new();
        let status: Value =
            serde_json::from_str(&bridge.call("telegramStatus".into(), String::new()).unwrap())
                .unwrap();
        assert_eq!(status["signedIn"], false);
        assert!(bridge.call("telegramStatus".into(), "{bad".into()).is_err());
        assert!(bridge.call("telegramRequestCode".into(), "{}".into()).is_err());
        assert!(bridge.next_event(0).is_none());
    }
}
