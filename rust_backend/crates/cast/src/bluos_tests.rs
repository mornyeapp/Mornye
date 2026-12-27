//! A local BluOS HTTP receiver. No multicast or real speaker is required.
use crate::discovery::{Device, Kind};
use crate::session::{self, Control, Item, Session};
use crate::status::{Status, state};
use crate::{MediaServer, http};
use ::http::Method;
use serde_json::Value;
use std::sync::{Arc, Mutex};
use std::time::Duration;
use tokio::io::{AsyncBufReadExt, AsyncReadExt, AsyncWriteExt, BufReader};
use tokio::net::{TcpListener, TcpStream};
use tokio::sync::{mpsc, watch};
use tokio::task::JoinHandle;
use tokio::time::timeout;
use url::Url;

const SYNC: &str = r#"<SyncStatus name="Living Room" modelName="NODE" initialized="true"/>"#;
const IDLE: &str =
    r#"<status etag="first &amp; tag"><state>stop</state><volume>35</volume></status>"#;
const STREAM: &str = r#"<status etag="two"><state>stream</state><streamUrl>opaque</streamUrl>
  <volume>35</volume><secs>5</secs><totlen>180</totlen><canSeek>1</canSeek></status>"#;

pub(crate) struct Node {
    pub(crate) device: Device,
    replies: watch::Sender<&'static str>,
    requests: mpsc::UnboundedReceiver<Url>,
    events: mpsc::UnboundedReceiver<Value>,
    changes: mpsc::UnboundedSender<Value>,
    status: Arc<Mutex<Status>>,
    server: JoinHandle<()>,
}

impl Drop for Node {
    fn drop(&mut self) {
        self.server.abort();
    }
}

impl Node {
    pub(crate) async fn idle() -> Self {
        Self::start(SYNC, IDLE).await
    }

    async fn start(sync: &'static str, initial: &'static str) -> Self {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        let (changes, events) = mpsc::unbounded_channel();
        let (seen, requests) = mpsc::unbounded_channel();
        let (replies, current) = watch::channel(initial);
        let server = tokio::spawn(async move {
            while let Ok((connection, _)) = listener.accept().await {
                let seen = seen.clone();
                let current = current.clone();
                tokio::spawn(answer(connection, sync, current, seen));
            }
        });
        Self {
            device: Device::new(
                Kind::Bluos,
                "bluos:test",
                "NODE",
                "",
                addr.ip(),
                addr.port(),
            ),
            replies,
            requests,
            events,
            changes,
            status: Arc::default(),
            server,
        }
    }

    async fn connect(&self) -> Result<Session, String> {
        let changes = self.changes.clone();
        session::connect(
            self.device.clone(),
            Arc::clone(&self.status),
            Arc::new(move |kind, event| {
                assert_eq!(kind, "castStatus");
                let _ = changes.send(event);
            }),
        )
        .await
    }

    fn snapshot(&self) -> Value {
        self.status.lock().unwrap().snapshot()
    }

    async fn until(&mut self, test: impl Fn(&Value) -> bool) -> Value {
        timeout(Duration::from_secs(5), async {
            loop {
                let event = self.events.recv().await.unwrap();
                if test(&event) {
                    return event;
                }
            }
        })
        .await
        .expect("player update")
    }

    fn commands(&mut self) -> Vec<Url> {
        let mut commands = Vec::new();
        while let Ok(url) = self.requests.try_recv() {
            if !matches!(url.path(), "/Status" | "/SyncStatus") {
                commands.push(url);
            }
        }
        commands
    }
}

async fn answer(
    connection: TcpStream,
    sync: &'static str,
    mut current: watch::Receiver<&'static str>,
    seen: mpsc::UnboundedSender<Url>,
) {
    let mut reader = BufReader::new(connection);
    let mut line = String::new();
    if reader.read_line(&mut line).await.unwrap_or_default() == 0 {
        return;
    }
    let target = line
        .strip_prefix("GET ")
        .unwrap()
        .split_whitespace()
        .next()
        .unwrap();
    let url = Url::parse(&format!("http://localhost{target}")).unwrap();
    loop {
        line.clear();
        if reader.read_line(&mut line).await.unwrap_or_default() == 0 {
            return;
        }
        if line.trim().is_empty() {
            break;
        }
    }
    let _ = seen.send(url.clone());
    if url.path() == "/Play"
        && url
            .query_pairs()
            .any(|(key, value)| key == "url" && value.ends_with("/refused.flac"))
    {
        let _ = reader
            .get_mut()
            .write_all(b"HTTP/1.1 415 Unsupported Media Type\r\nContent-Length: 0\r\n\r\n")
            .await;
        return;
    }
    let body = match url.path() {
        "/SyncStatus" => sync,
        "/Status" => {
            if let Some((_, tag)) = url.query_pairs().find(|(key, _)| key == "etag") {
                assert!(url.query_pairs().any(|(k, v)| k == "timeout" && v == "60"));
                let previous = crate::xml::parse(*current.borrow_and_update());
                if previous.child("status").and_then(|e| e.attribute("etag")) == Some(tag.as_ref())
                {
                    // A player may keep /Status open until the state changes.
                    let mut byte = [0];
                    tokio::select! {
                        _ = reader.read(&mut byte) => return,
                        changed = current.changed() => if changed.is_err() { return; }
                    }
                }
            }
            *current.borrow()
        }
        "/Play" => "<state>stream</state>",
        "/Pause" => "<state>pause</state>",
        "/Stop" => "<state>stop</state>",
        "/Volume" => r#"<volume mute="0">48</volume>"#,
        _ => panic!("unexpected BluOS command"),
    };
    let response = format!(
        "HTTP/1.1 200 OK\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
        body.len()
    );
    let _ = reader.get_mut().write_all(response.as_bytes()).await;
}

fn load(url: &str, token: i64) -> Control {
    Control::Load(Box::new(Item {
        url: url.into(),
        mime: "audio/flac".into(),
        token,
        duration: Some(180_000),
        title: "Track".into(),
        artist: String::new(),
        album: String::new(),
        artwork: None,
    }))
}

#[tokio::test]
async fn bluos_stages_without_interrupting_the_receiver_and_pulls_only_registered_audio() {
    let mut node = Node::idle().await;
    let session = node.connect().await.unwrap();
    assert_eq!(node.snapshot()["deviceName"], "Living Room");
    assert_eq!(node.snapshot()["kind"], "bluos");
    assert_eq!(node.snapshot()["volume"], 0.35);
    let file = tempfile::NamedTempFile::new().unwrap();
    std::fs::write(file.path(), b"local audio fixture").unwrap();
    let media = MediaServer::bind(node.device.host).await.unwrap();
    let local = file.path().to_str().unwrap();
    let url = media.register(local, "audio/flac").unwrap();
    assert!(media.serves_audio(&url));
    assert!(!media.serves_audio(&format!("{url}?other")));
    assert!(!media.serves_audio(&media.register(local, "image/jpeg").unwrap()));
    assert!(!media.serves_audio("https://example.invalid/private.flac"));
    session.control(load(&url, 42)).await.unwrap();
    session.control(Control::Pause).await.unwrap();
    assert_eq!(node.snapshot()["state"], state::PAUSED);
    assert!(node.commands().is_empty());

    session.control(Control::Play).await.unwrap();
    session.control(Control::Play).await.unwrap();
    let sent = node.commands();
    assert_eq!(sent.len(), 1);
    assert_eq!(sent[0].path(), "/Play");
    assert!(sent[0].query().unwrap().starts_with("url=http%3A%2F%2F"));
    let (_, stream) = sent[0].query_pairs().next().unwrap();
    assert_eq!(stream, url);
    assert!(!stream.contains(local));
    let audio = http::request(
        Method::GET,
        &Url::parse(&stream).unwrap(),
        &[("Range", "bytes=0-4")],
        String::new(),
        256,
        Duration::from_secs(2),
    )
    .await
    .unwrap();
    assert_eq!(audio.status, 206);
    assert_eq!(audio.body, "local");

    session.control(Control::Pause).await.unwrap();
    assert_eq!(node.snapshot()["state"], state::PAUSED);
    session.control(Control::Play).await.unwrap();
    session.control(Control::Volume(0.48)).await.unwrap();
    assert_eq!(node.snapshot()["volume"], 0.48);
    session.control(Control::Stop).await.unwrap();
    session.control(Control::Disconnect).await.unwrap();
    let sent = node.commands();
    assert_eq!(
        sent.iter().map(Url::path).collect::<Vec<_>>(),
        ["/Pause", "/Play", "/Volume", "/Stop"]
    );
    assert!(sent[1].query().is_none());
    assert_eq!(sent[2].query(), Some("level=48&tell_slaves=0"));
    assert_eq!(node.snapshot()["connected"], false);
    media.clear();
    assert!(!media.serves_audio(&url));
}

#[tokio::test]
async fn bluos_leaves_existing_music_alone_when_a_paused_handoff_is_cancelled() {
    let mut node = Node::start(SYNC, STREAM).await;
    let session = node.connect().await.unwrap();
    session
        .control(load("http://127.0.0.1/media/staged.flac", 2))
        .await
        .unwrap();
    session.control(Control::Seek(12.0)).await.unwrap();
    session.control(Control::Pause).await.unwrap();
    session.control(Control::Disconnect).await.unwrap();
    assert_eq!(node.snapshot()["connected"], false);
    assert!(node.commands().is_empty());
}

#[tokio::test]
async fn bluos_classifies_explicit_rejection_and_allows_the_next_track() {
    let mut node = Node::start(SYNC, STREAM).await;
    let session = node.connect().await.unwrap();
    session
        .control(load("http://127.0.0.1/media/refused.flac", 1))
        .await
        .unwrap();
    assert_eq!(
        session.control(Control::Play).await.unwrap_err(),
        "BLUOS_AUDIO_REFUSED"
    );
    assert_eq!(node.snapshot()["connected"], true);
    session
        .control(load("http://127.0.0.1/media/next.flac", 2))
        .await
        .unwrap();
    session.control(Control::Play).await.unwrap();
    assert_eq!(node.snapshot()["token"], 2);
    assert_eq!(node.snapshot()["state"], state::PLAYING);
    assert_eq!(
        node.commands().iter().map(Url::path).collect::<Vec<_>>(),
        ["/Play", "/Play"]
    );
    session.control(Control::Disconnect).await.unwrap();
}

#[tokio::test]
async fn bluos_lost_connection_ends_control_without_marking_the_song_finished() {
    let mut node = Node::idle().await;
    let session = node.connect().await.unwrap();
    session
        .control(load("http://127.0.0.1/media/song.flac", 1))
        .await
        .unwrap();
    session.control(Control::Play).await.unwrap();
    node.server.abort();
    let ended = node
        .until(|s| s["connected"] == false || s["finished"] == true)
        .await;
    assert_eq!(ended["connected"], false);
    assert_eq!(ended["reason"], "The BluOS player did not respond");
    assert!(session.control(Control::Play).await.is_err());
    assert_eq!(node.commands().len(), 1);
}

#[tokio::test]
async fn bluos_waits_for_stream_capabilities_and_keeps_a_paused_seek_silent() {
    let mut node = Node::start(SYNC, IDLE).await;
    let session = node.connect().await.unwrap();
    session
        .control(load("http://127.0.0.1/media/play.flac", 17))
        .await
        .unwrap();
    session.control(Control::Seek(23.8)).await.unwrap();
    assert!(node.commands().is_empty());
    session.control(Control::Play).await.unwrap();
    node.replies.send_replace(STREAM);
    node.until(|s| s["position"] == 23_000 && s["state"] == state::PLAYING)
        .await;
    // The simulated player confirms the seek before polling again.
    node.replies.send_replace(
        r#"<status etag="three"><state>play</state><streamUrl>opaque</streamUrl>
        <volume>44</volume><secs>23</secs><totlen>180</totlen><canSeek>1</canSeek></status>"#,
    );
    node.until(|s| s["volume"] == 0.44).await;
    let sent = node.commands();
    assert_eq!(sent.len(), 2);
    assert_eq!(sent[1].query(), Some("seek=23"));
    session.control(Control::Pause).await.unwrap();
    session.control(Control::Seek(78.5)).await.unwrap();
    assert_eq!(node.snapshot()["position"], 78_000);
    assert_eq!(node.snapshot()["state"], state::PAUSED);
    assert_eq!(node.commands().len(), 1);
    session.control(Control::Play).await.unwrap();
    assert_eq!(node.commands()[0].query(), Some("seek=78"));
    session.control(Control::Disconnect).await.unwrap();
    assert_eq!(node.commands()[0].path(), "/Stop");
}

#[tokio::test]
async fn bluos_long_poll_does_not_block_commands_or_take_over_another_source() {
    let mut node = Node::start(SYNC, IDLE).await;
    let session = node.connect().await.unwrap();
    session
        .control(load("http://127.0.0.1/media/example.mp3", 4))
        .await
        .unwrap();
    session.control(Control::Play).await.unwrap();
    node.replies.send_replace(STREAM);
    node.until(|s| s["position"].as_i64().unwrap_or_default() >= 5_000)
        .await;
    let mut tags = Vec::new();
    timeout(Duration::from_secs(4), async {
        while tags.len() < 2 {
            let url = node.requests.recv().await.unwrap();
            for (key, value) in url.query_pairs() {
                if key == "etag" {
                    tags.push(value.into_owned());
                }
            }
        }
    })
    .await
    .unwrap();
    assert_eq!(tags, ["first & tag", "two"]);
    timeout(
        Duration::from_secs(1),
        session.control(Control::Volume(0.48)),
    )
    .await
    .unwrap()
    .unwrap();
    node.replies.send_replace(
        r#"<status etag="elsewhere"><state>stream</state><streamUrl>other</streamUrl></status>"#,
    );
    node.until(|s| s["connected"] == false).await;
    assert!(
        node.commands()
            .iter()
            .all(|request| request.path() != "/Stop")
    );
}

#[tokio::test]
async fn bluos_finishes_only_the_current_track_at_the_end() {
    let mut node = Node::start(SYNC, IDLE).await;
    let session = node.connect().await.unwrap();
    session
        .control(load("http://127.0.0.1/media/first.flac", 42))
        .await
        .unwrap();
    session.control(Control::Play).await.unwrap();
    node.replies.send_replace(STREAM);
    node.until(|s| s["position"].as_i64().unwrap_or_default() >= 5_000)
        .await;
    node.replies.send_replace(IDLE);
    let stopped = node.until(|s| s["state"] == state::IDLE).await;
    assert_eq!(stopped["finished"], false);
    session
        .control(load("http://127.0.0.1/media/second.flac", 43))
        .await
        .unwrap();
    session.control(Control::Play).await.unwrap();
    node.replies.send_replace(
        r#"<status etag="four"><state>play</state><streamUrl>next</streamUrl>
      <secs>179</secs><totlen>180</totlen></status>"#,
    );
    node.until(|s| s["position"].as_i64().unwrap_or_default() >= 179_000)
        .await;
    node.replies.send_replace(IDLE);
    let finished = node.until(|s| s["finished"] == true).await;
    assert_eq!(finished["token"], 43);
    assert_eq!(finished["position"], 180_000);
    session.control(Control::Disconnect).await.unwrap();
    let calls = node.commands();
    assert_eq!(calls.len(), 2);
    assert!(calls.iter().all(|call| call.path() == "/Play"));
}

#[tokio::test]
async fn bluos_never_seeks_or_sets_volume_when_the_receiver_disallows_it() {
    let mut node = Node::start(SYNC, IDLE).await;
    let session = node.connect().await.unwrap();
    session
        .control(load("http://127.0.0.1/media/stream.flac", 3))
        .await
        .unwrap();
    session.control(Control::Seek(36.0)).await.unwrap();
    session.control(Control::Play).await.unwrap();
    node.replies.send_replace(
        r#"<status etag="fixed"><state>stream</state><volume>-1</volume>
        <canSeek>0</canSeek><secs>2</secs></status>"#,
    );
    node.until(|s| s["token"] == 3 && s["volume"].is_null())
        .await;
    assert!(session.control(Control::Seek(98.0)).await.is_err());
    assert!(session.control(Control::Volume(0.5)).await.is_err());
    assert!(node.snapshot()["position"].as_i64().unwrap() < 5_000);
    assert_eq!(node.commands().len(), 1);
    session.control(Control::Disconnect).await.unwrap();
}

#[tokio::test]
async fn bluos_refuses_a_secondary_or_invalid_player_without_following_its_addresses() {
    for (sync, status) in [
        (
            r#"<SyncStatus><master port="11000">192.0.2.3</master></SyncStatus>"#,
            IDLE,
        ),
        (r#"<SyncStatus initialized="false"/>"#, IDLE),
        ("<unknown/>", IDLE),
        (SYNC, "<status><state>stream</state></status>"),
        (SYNC, "<html>other service</html>"),
    ] {
        let mut node = Node::start(sync, status).await;
        assert!(node.connect().await.is_err());
        assert_eq!(node.snapshot()["connected"], false);
        assert!(node.commands().is_empty());
    }
}
