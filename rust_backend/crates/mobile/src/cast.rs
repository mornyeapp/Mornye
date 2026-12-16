//! Google Cast for Android and iOS (`mornye_cast::CastService`). Android
//! keeps Google's sender and uses the media server methods; iOS uses the
//! whole service. Events are pulled with `next_event`, as the platforms do
//! for download progress.

use std::collections::VecDeque;
use std::sync::{Arc, Condvar, Mutex};
use std::time::Duration;

/// Events past this many unread are dropped oldest first, log lines before
/// anything else; a status snapshot replaces the ones before it anyway.
const MAX_QUEUED_EVENTS: usize = 64;

#[derive(Debug, thiserror::Error, uniffi::Error)]
#[uniffi(flat_error)]
pub enum CastBridgeError {
    #[error("{0}")]
    Failed(String),
}

#[derive(Default)]
struct Events {
    /// Each event's JSON, and whether it is a log line.
    queue: Mutex<VecDeque<(String, bool)>>,
    ready: Condvar,
}

impl Events {
    fn push(&self, event: &str, payload: serde_json::Value) {
        let mut queue = self.queue.lock().expect("cast events");
        if queue.len() >= MAX_QUEUED_EVENTS {
            let oldest_log = queue.iter().position(|(_, log)| *log);
            match oldest_log {
                Some(index) => queue.remove(index),
                None => queue.pop_front(),
            };
        }
        let text = serde_json::json!({"event": event, "payload": payload}).to_string();
        queue.push_back((text, event == "castLog"));
        self.ready.notify_all();
    }
}

#[derive(uniffi::Object)]
pub struct CastBridge {
    service: mornye_cast::CastService,
    events: Arc<Events>,
}

#[uniffi::export]
impl CastBridge {
    #[uniffi::constructor]
    pub fn new() -> Result<Arc<Self>, CastBridgeError> {
        let events = Arc::new(Events::default());
        let sink = Arc::clone(&events);
        let service =
            mornye_cast::CastService::new(move |event, payload| sink.push(event, payload))
                .map_err(|error| CastBridgeError::Failed(error.to_string()))?;
        Ok(Arc::new(Self { service, events }))
    }

    /// Runs a `CastService` method with JSON arguments; answers JSON.
    pub fn call(&self, method: String, args_json: String) -> Result<String, CastBridgeError> {
        let args = if args_json.trim().is_empty() {
            serde_json::Value::Null
        } else {
            serde_json::from_str(&args_json)
                .map_err(|error| CastBridgeError::Failed(error.to_string()))?
        };
        self.service
            .call(&method, &args)
            .map(|value| value.to_string())
            .map_err(CastBridgeError::Failed)
    }

    /// The next `{"event","payload"}` JSON, or none after `timeout_ms`.
    pub fn next_event(&self, timeout_ms: u64) -> Option<String> {
        let queue = self.events.queue.lock().expect("cast events");
        let (mut queue, _) = self
            .events
            .ready
            .wait_timeout_while(queue, Duration::from_millis(timeout_ms), |queue| {
                queue.is_empty()
            })
            .expect("cast events");
        queue.pop_front().map(|(text, _)| text)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_full_queue_drops_log_lines_before_status_snapshots() {
        let events = Events::default();
        events.push("castStatus", serde_json::json!({"connected": true}));
        for index in 0..MAX_QUEUED_EVENTS {
            events.push(
                "castLog",
                serde_json::json!({"castLog": {"message": index}}),
            );
        }
        let queue = events.queue.lock().unwrap();
        assert_eq!(queue.len(), MAX_QUEUED_EVENTS);
        assert!(queue[0].0.contains("castStatus"), "{}", queue[0].0);
        assert!(queue[1].0.contains("\"message\":1}"), "{}", queue[1].0);
    }
}
