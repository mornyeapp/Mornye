//! Per-device permissions end to end (contract section 17): each path a
//! device reaches refuses what its permissions leave out, with the reason,
//! and serves the rest; changes reach live sessions; devices paired before
//! permissions keep their access.

use super::*;
use mornye_link::{Permission, Permissions};

/// `permissions` with what each needs.
fn granting(permissions: &[Permission]) -> Permissions {
    permissions
        .iter()
        .flat_map(|permission| std::iter::once(permission).chain(permission.requires()))
        .fold(Permissions::NONE, |set, permission| set.with(*permission))
}

/// Pairs `device_id`, narrows it to `permissions` and returns its key.
fn narrowed(fixture: &Fixture, device_id: &str, permissions: &[Permission]) -> String {
    let key = fixture.pair(device_id);
    fixture
        .server()
        .set_permissions(device_id, granting(permissions))
        .unwrap();
    key
}

fn assert_refused(response: &Response, permission: &str) {
    assert_eq!(response.status, 403, "{}", response.text());
    let body = response.json();
    assert_eq!(body["error"], "forbidden");
    assert_eq!(body["permission"], permission);
    assert!(body["message"].is_string());
}

/// The Subsonic error of a JSON response, or null when it succeeded.
fn subsonic_error(response: &Response) -> Value {
    response.json()["subsonic-response"]["error"].clone()
}

fn assert_subsonic_refused(response: &Response, permission: &str) {
    let error = subsonic_error(response);
    assert_eq!(error["code"], 50, "{}", response.text());
    assert_eq!(error["permission"], permission);
}

/// Ops `device_id` reached the app with.
fn forwarded(fixture: &Fixture, device_id: &str) -> Vec<String> {
    fixture
        .host
        .requests
        .lock()
        .unwrap()
        .iter()
        .filter(|(_, device, _)| device == device_id)
        .map(|(op, _, _)| op.clone())
        .collect()
}

/// A catalog with the song `s` and its file.
fn with_song(fixture: &Fixture) {
    let audio = fixture.dir.path().join("song.flac");
    std::fs::write(&audio, vec![7u8; 4096]).unwrap();
    let song = json!({
        "id": "s", "title": "Song", "artist": "Band", "album": "Album",
        "suffix": "flac", "path": audio.to_string_lossy(),
    });
    let catalog = fixture.dir.path().join("catalog.ndjson");
    std::fs::write(
        &catalog,
        format!("{}\n{song}\n", json!({"catalogVersion": 1, "count": 1})),
    )
    .unwrap();
    fixture.server().set_catalog(&catalog).unwrap();
}

/// Opens a session whose `hello` names `features`; returns it and the
/// welcome.
fn session_with(fixture: &Fixture, device_id: &str, key: &str, features: Value) -> (Socket, Value) {
    let mut socket = fixture.socket(key);
    let welcome = fixture.run(async {
        let hello = json!({
            "type": "hello",
            "deviceId": device_id,
            "name": "Pixel 9",
            "platform": "android",
            "appVersion": "1.2.3",
            "protocol": 1,
            "features": features,
        });
        socket
            .send(Message::Text(hello.to_string().into()))
            .await
            .unwrap();
        next_json(&mut socket).await
    });
    assert_eq!(welcome["type"], "welcome");
    (socket, welcome)
}

fn send_json(fixture: &Fixture, socket: &mut Socket, message: &Value) {
    fixture
        .run(socket.send(Message::Text(message.to_string().into())))
        .unwrap();
}

/// A push every device receives, sent to `device_id` to mark a point in its
/// stream: the next message it reads must be this one, so nothing came
/// before it.
fn assert_nothing_before_marker(fixture: &Fixture, socket: &mut Socket, device_id: &str) {
    let marker = json!({"type": "command", "action": "marker"});
    assert_eq!(fixture.server().send(Some(device_id), marker.clone()), 1);
    assert_eq!(fixture.run(next_json(socket)), marker);
}

const UPLOAD: &str = "/mornye/v1/files/0123456789abcdef0123456789abcdef.flac";

fn upload(fixture: &Fixture, key: &str) -> Response {
    upload_for(fixture, key, "")
}

/// An upload with the query `query` (`?for=player`).
fn upload_for(fixture: &Fixture, key: &str, query: &str) -> Response {
    fixture.put(
        &format!("{UPLOAD}{query}"),
        Some(key),
        Full::new(Bytes::from_static(b"fLaC....")),
    )
}

#[test]
fn each_forwarded_op_needs_its_permission() {
    let fixture = Fixture::new();
    let cases = [
        (Permission::Player, "command"),
        (Permission::Player, "handoff/play"),
        (Permission::Player, "subsonic/getPlayQueue"),
        (Permission::Catalog, "resolve"),
        (Permission::Transfers, "transfers/offer"),
        (Permission::Transfers, "downloads"),
        (Permission::Transfers, "phone/catalog"),
        (Permission::Collections, "collections"),
        (Permission::Collections, "subsonic/star"),
        (Permission::Settings, "preferences/profile"),
        (Permission::Files, "library/jobs"),
    ];
    for (index, (permission, op)) in cases.into_iter().enumerate() {
        let device = format!("phone-{index}");
        let key = narrowed(&fixture, &device, &[permission]);
        let granted = granting(&[permission]);
        let served = fixture.post_json(&format!("/mornye/v1/{op}"), Some(&key), &json!({}));
        assert_eq!(served.status, 200, "{op}: {}", served.text());
        for (other, other_op) in cases {
            if granted.contains(other) {
                continue;
            }
            let refused =
                fixture.post_json(&format!("/mornye/v1/{other_op}"), Some(&key), &json!({}));
            assert_refused(&refused, other.name());
        }
        // An op this version does not list needs every permission.
        let later = fixture.post_json("/mornye/v1/later/op", Some(&key), &json!({}));
        assert_refused(&later, "all");
        let reached = forwarded(&fixture, &device);
        assert!(
            reached.iter().all(|reached| cases
                .iter()
                .any(|(p, o)| o == reached && granted.contains(*p))),
            "{device} reached {reached:?}"
        );
    }
}

#[test]
fn one_devices_permissions_leave_the_others_alone() {
    let fixture = Fixture::new();
    let narrow = narrowed(&fixture, "narrow", &[]);
    let full = fixture.pair("full");
    assert_refused(&fixture.get("/mornye/v1/state", Some(&narrow)), "player");
    assert_eq!(fixture.get("/mornye/v1/state", Some(&full)).status, 200);
    assert_eq!(
        fixture
            .post_json("/mornye/v1/later/op", Some(&full), &json!({}))
            .status,
        200,
        "a device with every permission reaches ops listed later too"
    );
    assert_eq!(
        fixture.device("full").unwrap()["permissions"],
        json!(Permissions::ALL.names())
    );
    assert_eq!(fixture.device("narrow").unwrap()["permissions"], json!([]));
}

#[test]
fn subsonic_methods_need_their_permission() {
    let fixture = Fixture::new();
    with_song(&fixture);
    let rest =
        |key: &str, call: &str| fixture.get(&format!("/rest/{call}&f=json&apiKey={key}"), None);

    let nothing = narrowed(&fixture, "nothing", &[]);
    assert!(subsonic_error(&rest(&nothing, "ping?")).is_null());
    assert_subsonic_refused(&rest(&nothing, "search3?query="), "catalog");
    let cover = rest(&nothing, "getCoverArt?id=s");
    assert_eq!(cover.status, 403);
    assert_subsonic_refused(&cover, "catalog");

    let catalog = narrowed(&fixture, "catalog", &[Permission::Catalog]);
    let found = rest(&catalog, "search3?query=");
    assert!(subsonic_error(&found).is_null(), "{}", found.text());
    assert!(found.text().contains("\"Song\""));
    let stream = rest(&catalog, "stream?id=s");
    assert_eq!(stream.status, 403);
    assert_subsonic_refused(&stream, "stream");
    assert_eq!(rest(&catalog, "download?id=s").status, 403);
    let playlists = rest(&catalog, "getPlaylists?");
    assert_eq!(
        playlists.status, 200,
        "Subsonic clients read errors from 200"
    );
    assert_subsonic_refused(&playlists, "collections");
    assert_subsonic_refused(&rest(&catalog, "getPlayQueue?"), "player");

    let stream = narrowed(&fixture, "stream", &[Permission::Stream]);
    let played = rest(&stream, "stream?id=s&format=raw");
    assert_eq!(played.status, 200);
    assert_eq!(played.body.len(), 4096);
    assert_eq!(rest(&stream, "download?id=s").status, 200);

    let collections = narrowed(&fixture, "collections", &[Permission::Collections]);
    assert!(subsonic_error(&rest(&collections, "getPlaylists?")).is_null());
    let player = narrowed(&fixture, "player", &[Permission::Player]);
    assert!(subsonic_error(&rest(&player, "getPlayQueue?")).is_null());

    // XML clients get the same error.
    let xml = fixture.get(&format!("/rest/search3?query=&apiKey={nothing}"), None);
    assert!(xml.text().contains("code=\"50\""), "{}", xml.text());
    assert!(
        xml.text().contains("permission=\"catalog\""),
        "{}",
        xml.text()
    );

    assert_eq!(forwarded(&fixture, "catalog"), Vec::<String>::new());
    assert_eq!(
        forwarded(&fixture, "collections"),
        ["subsonic/getPlaylists"]
    );
    assert_eq!(forwarded(&fixture, "player"), ["subsonic/getPlayQueue"]);
}

#[test]
fn uploads_need_the_player_or_transfers() {
    let fixture = Fixture::new();
    let settings = narrowed(&fixture, "settings", &[Permission::Settings]);
    // Without a purpose the host cannot say which one was missing.
    assert_refused(&upload(&fixture, &settings), "all");
    let player = narrowed(&fixture, "player", &[Permission::Player]);
    assert_eq!(upload(&fixture, &player).status, 200);
    let transfers = narrowed(&fixture, "transfers", &[Permission::Transfers]);
    assert_eq!(upload(&fixture, &transfers).status, 200);

    // A phone that says what it sends for hears what it was doing.
    assert_refused(&upload_for(&fixture, &settings, "?for=player"), "player");
    assert_refused(
        &upload_for(&fixture, &settings, "?for=transfers"),
        "transfers",
    );
    assert_eq!(upload_for(&fixture, &player, "?for=player").status, 200);
    assert_refused(
        &upload_for(&fixture, &player, "?for=transfers"),
        "transfers",
    );
    assert_refused(&upload_for(&fixture, &transfers, "?for=player"), "player");
    assert_eq!(
        upload_for(&fixture, &transfers, "?for=files").status,
        200,
        "a purpose this version does not know needs either"
    );
}

#[test]
fn what_a_subsonic_call_asks_the_app_follows_the_table_too() {
    let fixture = Fixture::new();
    with_song(&fixture);
    let rest =
        |key: &str, call: &str| fixture.get(&format!("/rest/{call}&f=json&apiKey={key}"), None);
    let catalog = narrowed(&fixture, "catalog", &[Permission::Catalog]);
    for call in ["getAlbumList2?type=starred", "getAlbumList?type=starred"] {
        let refused = rest(&catalog, call);
        assert_eq!(refused.status, 200, "{call}");
        assert_subsonic_refused(&refused, "collections");
    }
    assert!(subsonic_error(&rest(&catalog, "getAlbumList2?type=newest")).is_null());
    assert_eq!(
        forwarded(&fixture, "catalog"),
        Vec::<String>::new(),
        "the Loved albums were never asked for"
    );

    let collections = narrowed(&fixture, "collections", &[Permission::Collections]);
    let starred = rest(&collections, "getAlbumList2?type=starred");
    assert!(subsonic_error(&starred).is_null(), "{}", starred.text());
    assert_eq!(forwarded(&fixture, "collections"), ["subsonic/getStarred"]);
}

#[test]
fn a_device_may_always_cancel_its_own_file_jobs() {
    let fixture = Fixture::new();
    let key = narrowed(&fixture, "phone", &[Permission::Player]);
    let jobs = "/mornye/v1/library/jobs";
    let cancel = json!({"id": "job-00001", "cancel": true});
    assert_eq!(fixture.post_json(jobs, Some(&key), &cancel).status, 200);
    assert_refused(
        &fixture.post_json(
            jobs,
            Some(&key),
            &json!({"id": "job-00002", "action": "deleteFiles", "songIds": ["l:s"]}),
        ),
        "files",
    );
    // Reading its own jobs shows it nothing else, so it needs nothing too.
    assert_eq!(fixture.get(jobs, Some(&key)).status, 200);
    assert_eq!(
        forwarded(&fixture, "phone"),
        ["library/jobs", "library/jobs"]
    );
    let requests = fixture.host.requests.lock().unwrap().clone();
    let (_, _, args) = requests
        .iter()
        .find(|(op, device, _)| op == "library/jobs" && device == "phone")
        .unwrap();
    assert_eq!(args["cancel"], true);

    // Its job's end reaches it, also once it may no longer change files.
    let features = json!(["permissions"]);
    let (mut socket, _) = session_with(&fixture, "phone", &key, features);
    let job = json!({"type": "library.job", "job": {"id": "job-00001"}});
    assert_eq!(fixture.server().send(Some("phone"), job.clone()), 1);
    assert_eq!(fixture.run(next_json(&mut socket)), job);
}

#[test]
fn a_refused_op_is_answered_before_its_body_is_read() {
    let fixture = Fixture::new();
    let key = narrowed(&fixture, "phone", &[]);
    let request = |path: &str| {
        http::Request::builder()
            .method("POST")
            .uri(path)
            .header("host", "mornye.local")
            .header("authorization", format!("Bearer {key}"))
            .header("content-type", "application/json")
            .header("content-length", "64")
            // A body that never comes.
            .body(StreamBody::new(futures_util::stream::pending::<
                Result<Frame<Bytes>, Infallible>,
            >()))
            .unwrap()
    };
    for path in ["/mornye/v1/preferences", "/mornye/v1/later/op"] {
        let port = fixture.server().port();
        let fingerprint = fixture.server().fingerprint().to_owned();
        let request = request(path);
        let answer = fixture.run(async move {
            tokio::time::timeout(Duration::from_secs(5), send(port, fingerprint, request)).await
        });
        let refused = answer.unwrap_or_else(|_| panic!("{path} waited for its body"));
        assert_eq!(refused.status, 403, "{path}");
    }
    assert!(forwarded(&fixture, "phone").is_empty());
}

#[test]
fn websocket_messages_and_pushes_follow_permissions() {
    let fixture = Fixture::new();
    with_song(&fixture);
    let player = narrowed(&fixture, "player", &[Permission::Player]);
    let catalog = narrowed(&fixture, "catalog", &[Permission::Catalog]);
    let features = json!(["permissions"]);
    let (mut player_socket, welcome) = session_with(&fixture, "player", &player, features.clone());
    assert_eq!(welcome["permissions"], json!(["player"]));
    let (mut catalog_socket, welcome) = session_with(&fixture, "catalog", &catalog, features);
    assert_eq!(welcome["permissions"], json!(["catalog"]));

    // A refused message never reaches the app; the device hears why.
    let changed = json!({"type": "collections.changed"});
    send_json(&fixture, &mut player_socket, &changed);
    assert_eq!(
        fixture.run(next_json(&mut player_socket)),
        json!({"type": "refused", "about": "collections.changed", "permission": "collections"})
    );
    let state = json!({"type": "player.state", "state": {"playing": true}});
    send_json(&fixture, &mut player_socket, &state);
    assert_eq!(
        fixture.host.wait_event("linkMessage", 1),
        json!({"deviceId": "player", "message": state})
    );
    assert_eq!(fixture.host.events("linkMessage").len(), 1);
    // The phone's own refusals reach the app whatever it may do here.
    let refused = json!({"type": "refused", "about": "command", "permission": "player"});
    send_json(&fixture, &mut catalog_socket, &refused);
    assert_eq!(
        fixture.host.wait_event("linkMessage", 2),
        json!({"deviceId": "catalog", "message": refused})
    );
    // A name this version does not know arrives as "all", so a phone
    // cannot make up new names to repeat its notice.
    let made_up = json!({"type": "refused", "about": "command", "permission": "x1"});
    send_json(&fixture, &mut catalog_socket, &made_up);
    assert_eq!(
        fixture.host.wait_event("linkMessage", 3)["message"]["permission"],
        "all"
    );

    // Pushes reach only the devices allowed to see them.
    let pushed = json!({"type": "player.state", "state": {"playing": false}});
    assert_eq!(fixture.server().send(None, pushed.clone()), 1);
    assert_eq!(fixture.run(next_json(&mut player_socket)), pushed);
    with_song(&fixture);
    let catalog_changed = fixture.run(next_json(&mut catalog_socket));
    assert_eq!(catalog_changed["type"], "catalog.changed");
    assert_nothing_before_marker(&fixture, &mut player_socket, "player");
    assert_nothing_before_marker(&fixture, &mut catalog_socket, "catalog");
    assert_eq!(
        fixture
            .server()
            .send(Some("catalog"), json!({"type": "later.push"})),
        0,
        "a push this version does not list needs every permission"
    );
}

#[test]
fn changes_reach_live_sessions_at_once() {
    let fixture = Fixture::new();
    let key = fixture.pair("phone");
    let (mut socket, welcome) = session_with(&fixture, "phone", &key, json!(["permissions"]));
    assert_eq!(welcome["permissions"], json!(Permissions::ALL.names()));
    assert_eq!(fixture.get("/mornye/v1/state", Some(&key)).status, 200);

    let narrowed = fixture
        .server()
        .set_permissions("phone", granting(&[Permission::Catalog]))
        .unwrap();
    assert_eq!(
        narrowed,
        json!({"permissions": ["catalog"], "chosen": ["catalog"]})
    );
    assert_eq!(
        fixture.run(next_json(&mut socket)),
        json!({"type": "permissions", "permissions": ["catalog"]})
    );
    assert_refused(&fixture.get("/mornye/v1/state", Some(&key)), "player");
    let state = json!({"type": "player.state", "state": {}});
    assert_eq!(fixture.server().send(Some("phone"), state.clone()), 0);

    fixture
        .server()
        .set_permissions("phone", Permissions::ALL)
        .unwrap();
    assert_eq!(fixture.run(next_json(&mut socket))["type"], "permissions");
    assert_eq!(fixture.get("/mornye/v1/state", Some(&key)).status, 200);
    assert_eq!(
        fixture
            .post_json("/mornye/v1/later/op", Some(&key), &json!({}))
            .status,
        200,
        "every switch on again is everything, ops listed later included"
    );
    assert_eq!(fixture.server().send(Some("phone"), state), 1);

    // Revoking closes the live session and the key stops working.
    fixture.run(next_json(&mut socket));
    fixture.server().revoke("phone").unwrap();
    assert_eq!(fixture.run(close_code(&mut socket)), 4401);
    assert_eq!(fixture.get("/mornye/v1/state", Some(&key)).status, 401);
    assert!(
        fixture
            .server()
            .set_permissions("phone", Permissions::ALL)
            .is_err()
    );
}

#[test]
fn an_old_peer_works_with_what_it_may_and_fails_cleanly() {
    let fixture = Fixture::new();
    let key = narrowed(&fixture, "old", &[Permission::Player]);
    // An old phone names no features: no new fields or messages reach it.
    let mut socket = fixture.session("old", &key);
    assert_eq!(fixture.get("/mornye/v1/state", Some(&key)).status, 200);
    assert_refused(
        &fixture.get("/mornye/v1/collections", Some(&key)),
        "collections",
    );
    send_json(
        &fixture,
        &mut socket,
        &json!({"type": "collections.changed"}),
    );
    // Frames are handled in order: once this one arrives, the refused one
    // was dropped.
    let state = json!({"type": "player.state", "state": {}});
    send_json(&fixture, &mut socket, &state);
    assert_eq!(fixture.host.wait_event("linkMessage", 1)["message"], state);
    assert_eq!(fixture.host.events("linkMessage").len(), 1);
    fixture
        .server()
        .set_permissions("old", granting(&[Permission::Player, Permission::Settings]))
        .unwrap();
    assert_nothing_before_marker(&fixture, &mut socket, "old");
}

#[test]
fn subsonic_apps_reach_the_subsonic_api_only() {
    let fixture = Fixture::new();
    with_song(&fixture);
    let (device, key) = fixture.subsonic_key();
    let entry = fixture.device(&device).unwrap();
    assert_eq!(entry["permissions"], json!(Permissions::ALL.names()));
    assert_eq!(entry["subsonicOnly"], true);
    for call in [
        "search3?query=",
        "getPlaylists?",
        "getPlayQueue?",
        "star?id=s",
    ] {
        let response = fixture.get(&format!("/rest/{call}&f=json&apiKey={key}"), None);
        assert!(
            subsonic_error(&response).is_null(),
            "{call}: {}",
            response.text()
        );
    }
    assert_eq!(
        fixture
            .get(&format!("/rest/stream?id=s&format=raw&apiKey={key}"), None)
            .status,
        200
    );
    assert_refused(&fixture.get("/mornye/v1/state", Some(&key)), "mornye_api");
    assert_refused(&upload(&fixture, &key), "mornye_api");
    let port = fixture.server().port();
    let fingerprint = fixture.server().fingerprint().to_owned();
    let request = http::Request::builder()
        .uri("/mornye/v1/ws")
        .header("host", "mornye.local")
        .header("authorization", format!("Bearer {key}"))
        .header("connection", "Upgrade")
        .header("upgrade", "websocket")
        .header("sec-websocket-version", "13")
        .header("sec-websocket-key", "dGhlIHNhbXBsZSBub25jZQ==")
        .body(Full::new(Bytes::new()))
        .unwrap();
    assert_refused(&fixture.run(send(port, fingerprint, request)), "mornye_api");

    // The owner can still narrow an app key's Subsonic access.
    fixture
        .server()
        .set_permissions(&device, granting(&[Permission::Catalog]))
        .unwrap();
    let refused = fixture.get(&format!("/rest/getPlaylists?f=json&apiKey={key}"), None);
    assert_subsonic_refused(&refused, "collections");
}

#[test]
fn devices_paired_before_permissions_keep_their_access() {
    let mut fixture = Fixture::idle(test_tuning());
    let state_dir = fixture.dir.path().join("link");
    std::fs::create_dir_all(&state_dir).unwrap();
    let phone_key = "b".repeat(43);
    let app_key = "c".repeat(43);
    std::fs::write(
        state_dir.join("devices.json"),
        json!({"version": 1, "devices": [
            {"deviceId": "old-phone", "name": "Old", "platform": "ios",
             "apiKey": phone_key, "pairedMs": 1},
            {"deviceId": "old-app", "name": "App", "platform": "subsonic",
             "apiKey": app_key, "pairedMs": 2},
        ]})
        .to_string(),
    )
    .unwrap();
    // Read while stopped, as the Devices list does.
    for device in mornye_link::stored_devices(&state_dir)
        .unwrap()
        .as_array()
        .unwrap()
    {
        assert_eq!(device["permissions"], json!(Permissions::ALL.names()));
    }
    fixture.start(free_port());
    with_song(&fixture);

    // Everything is recorded as such: nothing to write, and permissions a
    // later version adds reach these devices too.
    assert!(!state_dir.join("permissions.json").exists());
    for op in ["state", "collections", "library/jobs", "later/op"] {
        assert_eq!(
            fixture
                .get(&format!("/mornye/v1/{op}"), Some(&phone_key))
                .status,
            200,
            "{op}"
        );
    }
    assert_eq!(upload(&fixture, &phone_key).status, 200);
    for key in [&phone_key, &app_key] {
        for call in ["search3?query=", "getPlaylists?", "getPlayQueue?"] {
            let response = fixture.get(&format!("/rest/{call}&f=json&apiKey={key}"), None);
            assert!(subsonic_error(&response).is_null(), "{call}");
        }
    }
    assert_refused(
        &fixture.get("/mornye/v1/state", Some(&app_key)),
        "mornye_api",
    );
}

#[test]
fn pairing_again_keeps_a_narrowed_device_narrow() {
    let fixture = Fixture::new();
    narrowed(&fixture, "phone", &[Permission::Player]);
    let key = fixture.pair("phone");
    assert_eq!(
        fixture.device("phone").unwrap()["permissions"],
        json!(["player"])
    );
    assert_refused(
        &fixture.get("/mornye/v1/collections", Some(&key)),
        "collections",
    );
}

#[test]
fn permissions_change_while_stopped_and_last_across_restarts() {
    let mut fixture = Fixture::new();
    fixture.pair("phone");
    fixture.stop();
    let state_dir = fixture.dir.path().join("link");
    let set = mornye_link::set_permissions_stored(
        &state_dir,
        "phone",
        Permissions::NONE
            .with(Permission::Stream)
            .with(Permission::Player),
    )
    .unwrap();
    assert_eq!(
        set,
        json!({"permissions": ["player"], "chosen": ["player", "stream"]}),
        "streaming needs the Library"
    );
    assert!(mornye_link::set_permissions_stored(&state_dir, "nobody", Permissions::ALL).is_err());
    fixture.start(free_port());
    assert_eq!(
        fixture.device("phone").unwrap()["permissions"],
        json!(["player"])
    );
}

// Resumed transfers (contract 13.8 to 13.10, feat/link-resume).

/// A request whose body never comes, answered within 5 s or the test fails.
fn answered_without_body(fixture: &Fixture, request: http::request::Builder) -> Response {
    let request = request
        .header("host", "mornye.local")
        .header("content-length", "4")
        .body(StreamBody::new(futures_util::stream::pending::<
            Result<Frame<Bytes>, Infallible>,
        >()))
        .unwrap();
    let port = fixture.server().port();
    let fingerprint = fixture.server().fingerprint().to_owned();
    fixture
        .run(async move {
            tokio::time::timeout(Duration::from_secs(5), send(port, fingerprint, request)).await
        })
        .expect("answered before its body")
}

#[test]
fn a_resumed_upload_is_refused_before_its_body_is_read() {
    let fixture = Fixture::new();
    let player = narrowed(&fixture, "player", &[Permission::Player]);
    let transfers = narrowed(&fixture, "transfers", &[Permission::Transfers]);
    let at = |query: &str| format!("{UPLOAD}?{query}");
    let held = "version=v1&size=8&for=transfers";
    assert_refused(&fixture.get(&at(held), Some(&player)), "transfers");
    assert_eq!(fixture.get(&at(held), Some(&transfers)).json()["offset"], 0);
    // The rest of a song, named for Save to this computer, to a device
    // that may only play here: refused before a byte is read or hashed.
    let rest = http::Request::builder()
        .method("PUT")
        .uri(at("version=v1&size=8&offset=4&for=transfers"))
        .header("authorization", format!("Bearer {player}"))
        .header("repr-digest", "sha-256=:AAAA:");
    assert_refused(&answered_without_body(&fixture, rest), "transfers");
    let received = fixture.dir.path().join("link").join("received");
    let parts = std::fs::read_dir(&received).map_or(0, |dir| dir.count());
    assert_eq!(parts, 0, "nothing kept of it");
    assert!(forwarded(&fixture, "player").is_empty());
}

#[test]
fn a_proof_of_a_resumed_download_needs_stream() {
    let fixture = Fixture::new();
    with_song(&fixture);
    let catalog = narrowed(&fixture, "catalog", &[Permission::Catalog]);
    let stream = narrowed(&fixture, "stream", &[Permission::Stream]);
    let proof = |key: &str| {
        let request = http::Request::builder()
            .method("GET")
            .uri(format!("/rest/download?id=s&f=json&apiKey={key}"))
            .header("host", "mornye.local")
            .header("range", "bytes=4095-")
            .header("want-repr-digest", "sha-256=1")
            .body(Full::new(Bytes::new()))
            .unwrap();
        let port = fixture.server().port();
        let fingerprint = fixture.server().fingerprint().to_owned();
        fixture.run(send(port, fingerprint, request))
    };
    let refused = proof(&catalog);
    assert_eq!(refused.status, 403);
    assert_subsonic_refused(&refused, "stream");
    let proven = proof(&stream);
    assert_eq!(proven.status, 206, "{}", proven.text());
    assert_eq!(proven.body.as_ref(), [7]);
}

#[test]
fn a_phone_getting_a_song_ready_is_heard_whatever_it_may_do() {
    let fixture = Fixture::new();
    let key = narrowed(&fixture, "phone", &[]);
    let (mut socket, _) = session_with(&fixture, "phone", &key, json!(["permissions"]));
    // Its answer to this host's files.request, like files.sending.
    let preparing = json!({"type": "files.preparing", "name": "song.flac"});
    send_json(&fixture, &mut socket, &preparing);
    assert_eq!(
        fixture.host.wait_event("linkMessage", 1),
        json!({"deviceId": "phone", "message": preparing})
    );
}
