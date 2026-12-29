use super::*;
use mornye_core::cancellation::{CancellationDomain, CancellationRegistry, RequestLease};

fn enabled() -> Reply {
    enabled_with(discovery())
}

fn enabled_with(mut info: Value) -> Reply {
    info["pow_download_v1"] = json!({
        "version":1, "optional":true, "algorithms":["sha256-lz-v1"],
        "offer_transport":"response_header", "offer_header":"X-Mornye-Download-PoW",
        "answer_path":"/v2/pow/download/answer", "max_bits":16, "max_ttl_ms":60000,
        "max_in_flight":1
    });
    let mut catalog = inventory();
    let encoded = B64.encode(info.to_string());
    catalog["fixture_headers"] = format!("X-Mornye-PoW-Discovery: {encoded}\r\n").into();
    (200, catalog)
}

fn ticket() -> Reply {
    (200, json!({"ticket_id":"example-ticket"}))
}

fn song() -> Reply {
    song_with_op(OP)
}

fn song_with_op(op: &str) -> Reply {
    let mut challenge = offer().1["pow_v2"].clone();
    challenge["op"] = op.into();
    challenge["expires_at_ms"] = 1800000060000_u64.into();
    let value = B64.encode(challenge.to_string());
    (
        200,
        json!({"ok":true, "fixture_headers": format!("x-MoRnYe-Download-PoW: {value}\r\n")}),
    )
}

fn download(client: &Arc<SignedSessionClient>, lease: &Arc<RequestLease>) -> Value {
    let response = send(client, "/tickets", "").unwrap();
    let body: Value = serde_json::from_str(response["body"].as_str().unwrap()).unwrap();
    let ticket = body["ticket_id"].as_str().unwrap();
    client
        .signed_fetch_with_timeout(
            "POST",
            "/dl/example",
            "{}",
            &BTreeMap::from([("X-Sig-Ticket".into(), ticket.into())]),
            None,
            Some(lease),
            || Ok(()),
        )
        .unwrap()
}

fn action(client: &SignedSessionClient) -> String {
    format!(
        "{}.{}",
        client.registry.auth.now() / 1_000_000,
        "bc".repeat(16)
    )
}

#[test]
fn paused_phone_keeps_the_session_and_downloads_then_resumes_only_new_work() {
    let dir = fresh();
    let gateway = Gateway::new(vec![
        enabled(),
        offer(),
        ticket(),
        song(),
        ticket(),
        song(),
        accepted(),
    ]);
    let client = with_receipt(&gateway, dir.path());
    let cancellation = CancellationRegistry::new(CancellationDomain::Download);
    for (id, paused) in [("first", true), ("second", false)] {
        client.registry.set_optional_work_power(paused, true);
        let seed = action(&client).replace("bc", if paused { "bc" } else { "de" });
        let lease = Arc::new(cancellation.acquire(id).unwrap().with_download_action(seed));
        assert_eq!(download(&client, &lease)["ok"], true);
        finished(&client);
        assert!(client.load().unwrap().usable(client.registry.auth.now()));
        if paused {
            assert_eq!(gateway.requests.lock().unwrap().len(), 4);
        }
    }
    let requests = gateway.requests.lock().unwrap();
    assert_eq!(requests.len(), 7);
    assert!(!requests[3].headers.contains_key("x-mornye-download-id"));
    assert!(requests[5].headers.contains_key("x-mornye-download-id"));
    assert_eq!(requests[6].path, "/v2/pow/download/answer");
}

#[test]
fn one_ticket_and_one_background_answer_even_when_the_answer_is_retried() {
    let dir = fresh();
    let gateway = Gateway::new(vec![
        enabled(),
        session("current"),
        ticket(),
        song(),
        (503, json!({})),
        accepted(),
    ]);
    let client = with_receipt(&gateway, dir.path());
    let cancellation = CancellationRegistry::new(CancellationDomain::Download);
    let local = action(&client);
    let lease = Arc::new(
        cancellation
            .acquire("private-queue-id")
            .unwrap()
            .with_download_action(local.clone()),
    );
    let reply = download(&client, &lease);
    assert_eq!(reply["ok"], true);
    assert!(
        !reply
            .to_string()
            .to_lowercase()
            .contains("x-mornye-download")
    );
    finished(&client);
    let requests = gateway.requests.lock().unwrap();
    assert_eq!(requests.len(), 6);
    let origin = gateway.url.trim_end_matches("/v2");
    let init = &requests[1].headers;
    let key = signature::UnparsedPublicKey::new(
        &signature::ED25519,
        B64.decode(&init["x-mornye-device-key"]).unwrap(),
    );
    let package = hash("archive");
    let verify = |text: String, signed: &str| {
        key.verify(text.as_bytes(), &B64.decode(signed).unwrap())
            .unwrap()
    };
    assert_eq!(init["x-mornye-download-pow-opt-in"], "1");
    verify(
        format!(
            "MORNYE-V2-DOWNLOAD-POW-OPT-1\n{origin}\n/v2\nexample\nfree\n{package}\n{}",
            init["x-mornye-pow-opt-signature"]
        ),
        &init["x-mornye-download-pow-opt-signature"],
    );
    assert!(!requests[2].headers.contains_key("x-mornye-download-id"));
    let h = &requests[3].headers;
    let id = &h["x-mornye-download-id"];
    assert_eq!(id.len(), 32);
    assert_ne!(id, &local[14..]);
    assert_eq!(h["x-sig-ticket"], "example-ticket");
    verify(
        format!(
            "MORNYE-V2-DOWNLOAD-POW-REQUEST-1\n{origin}\n/v2\nexample\ncurrent\n{package}\n{id}\n{}",
            h["x-sig-signature"]
        ),
        &h["x-mornye-download-signature"],
    );
    for answer in &requests[4..] {
        let h = &answer.headers;
        assert_eq!(answer.path, "/v2/pow/download/answer");
        assert_eq!(answer.method, "POST");
        assert!(!h.contains_key("x-sig-ticket"));
        assert_eq!(&h["x-mornye-download-id"], id);
        let body: Value = serde_json::from_str(&answer.body).unwrap();
        assert_eq!(body.as_object().unwrap().len(), 4);
        assert_eq!(body["op"], OP);
        let digest = Sha256::new()
            .chain_update([0u8; 24])
            .chain_update(body["counter"].as_u64().unwrap().to_be_bytes())
            .finalize();
        assert_eq!(digest[0], 0);
        verify(
            format!(
                "MORNYE-V2-DOWNLOAD-POW-ANSWER-1\n{origin}\n/v2\nexample\ncurrent\n{package}\n{id}\n{}\n{}\n{}",
                h["x-sig-timestamp"],
                h["x-sig-nonce"],
                hash(&answer.body)
            ),
            &h["x-mornye-download-pow-answer-signature"],
        );
    }
    assert_eq!(requests[4].body, requests[5].body);
    assert_ne!(
        requests[4].headers["x-sig-nonce"],
        requests[5].headers["x-sig-nonce"]
    );
    assert_eq!(
        client.registry.progress.snapshot().unwrap(),
        r#"{"items":{}}"#
    );
}

#[test]
fn legacy_account_and_stale_actions_never_submit_or_expose_offers() {
    for case in [
        "legacy",
        "account",
        "access",
        "expired",
        "missing",
        "duplicate",
        "bad_header",
        "error",
    ] {
        let dir = fresh();
        let mut auth = session("current");
        let mut reply = song();
        match case {
            "account" => auth.1["auth_type"] = "example_account".into(),
            "access" => auth.1["example_access_expires_at"] = Value::Null,
            "duplicate" => {
                reply.1["fixture_headers"] = reply.1["fixture_headers"]
                    .as_str()
                    .unwrap()
                    .repeat(2)
                    .into()
            }
            "bad_header" => {
                reply.1["fixture_headers"] = "X-Mornye-Download-PoW: invalid\r\n".into()
            }
            "error" => reply.0 = 403,
            _ => (),
        }
        let gateway = Gateway::new(vec![
            if case == "legacy" {
                advertised()
            } else {
                enabled()
            },
            auth,
            ticket(),
            reply,
        ]);
        let client = with_receipt(&gateway, dir.path());
        let cancellation = CancellationRegistry::new(CancellationDomain::Download);
        let seed = match case {
            "expired" => format!("1000000000000.{}", "a".repeat(32)),
            "missing" => String::new(),
            _ => action(&client),
        };
        let lease = Arc::new(
            cancellation
                .acquire("private")
                .unwrap()
                .with_download_action(seed),
        );
        let result = download(&client, &lease);
        finished(&client);
        assert!(
            !result
                .to_string()
                .to_lowercase()
                .contains("x-mornye-download")
        );
        let requests = gateway.requests.lock().unwrap();
        assert_eq!(requests.len(), 4, "{case}");
        if matches!(
            case,
            "legacy" | "account" | "access" | "expired" | "missing"
        ) {
            assert!(
                !requests[3].headers.contains_key("x-mornye-download-id"),
                "{case}"
            );
        }
        assert!(client.load().unwrap().usable(client.registry.auth.now()));
    }
}

#[test]
fn busy_retry_and_replacement_preserve_one_action_and_429_ends_optional_work() {
    let dir = fresh();
    let gateway = Gateway::new(vec![
        enabled(),
        session("current"),
        ticket(),
        (429, json!({"code":"V2_BUSY"})),
        (403, json!({"code":"TICKET_INVALID","retryable":true})),
        (200, json!({"ticket_id":"replacement"})),
        song(),
        (429, json!({"code":"V2_BUSY"})),
    ]);
    let client = with_receipt(&gateway, dir.path());
    let cancellation = CancellationRegistry::new(CancellationDomain::Download);
    let lease = Arc::new(
        cancellation
            .acquire("item")
            .unwrap()
            .with_download_action(action(&client)),
    );
    assert_eq!(download(&client, &lease)["ok"], true);
    finished(&client);
    let requests = gateway.requests.lock().unwrap();
    assert_eq!(requests.len(), 8);
    let cid = &requests[3].headers["x-mornye-download-id"];
    for i in [4, 6, 7] {
        assert_eq!(&requests[i].headers["x-mornye-download-id"], cid);
    }
    assert_ne!(
        requests[3].headers["x-mornye-download-signature"],
        requests[4].headers["x-mornye-download-signature"]
    );
    assert!(!requests[5].headers.contains_key("x-mornye-download-id"));
    assert_eq!(requests[6].headers["x-sig-ticket"], "replacement");
    assert!(client.load().unwrap().usable(client.registry.auth.now()));
}

#[test]
fn cancelling_after_resolution_stops_the_worker_without_holding_the_queue_lease() {
    let dir = fresh();
    let gateway = Gateway::new(vec![
        enabled(),
        session("current"),
        ticket(),
        song(),
        (200, json!({"delay_ms":4000})),
    ]);
    let client = with_receipt(&gateway, dir.path());
    let cancellation = CancellationRegistry::new(CancellationDomain::Download);
    let lease = Arc::new(
        cancellation
            .acquire("item")
            .unwrap()
            .with_download_action(action(&client)),
    );
    let start = Instant::now();
    assert_eq!(download(&client, &lease)["ok"], true);
    while gateway.requests.lock().unwrap().len() < 5 {
        assert!(start.elapsed() < Duration::from_secs(2));
        thread::sleep(Duration::from_millis(5));
    }
    let stop = Instant::now();
    cancellation.cancel("item").unwrap();
    drop(lease);
    assert!(
        !cancellation
            .acquire("item")
            .unwrap()
            .is_cancelled()
            .unwrap()
    );
    finished(&client);
    assert!(stop.elapsed() < Duration::from_secs(1));
    assert_eq!(gateway.requests.lock().unwrap().len(), 5);
}

#[test]
fn parallel_offers_have_one_waiting_slot_and_stop_on_expiry_or_power_pause() {
    for mode in ["normal", "expired", "paused"] {
        let dir = fresh();
        let mut slow = accepted();
        slow.1["delay_ms"] = 350.into();
        let gateway = Gateway::new(vec![
            enabled(),
            challenge(),
            session("current"),
            slow,
            accepted(),
        ]);
        let client = enrolled(&gateway, dir.path());
        if mode == "paused" {
            client.registry.set_optional_work_power(false, true);
        }
        assert!(client.preflight(|| Ok(())).unwrap());
        client
            .complete_grant(&format!("gr_{}", "g".repeat(24)), || Ok(()))
            .unwrap();
        let session = client.load().unwrap();
        let policy = client.authorize(&|| Ok(())).unwrap();
        let cancellation = CancellationRegistry::new(CancellationDomain::Download);
        let local = action(&client);
        let submit = |seed: &str, op: &str, ttl: u64, url: String| {
            let lease = Arc::new(
                cancellation
                    .acquire(seed)
                    .unwrap()
                    .with_download_action(local.replace("bc", seed)),
            );
            let binding = client
                .download_binding(
                    &mut client.scope.lock().unwrap(),
                    &session,
                    policy,
                    Some(&lease),
                )
                .unwrap();
            let mut c = offer().1["pow_v2"].clone();
            c["op"] = op.into();
            c["expires_at_ms"] = (1800000000000 + ttl).into();
            let reply = mornye_network::HttpResponse {
                status: 200,
                status_text: String::new(),
                url,
                body: vec![],
                headers: BTreeMap::from([(
                    "X-Mornye-Download-PoW".into(),
                    vec![B64.encode(c.to_string())],
                )]),
            };
            binding.accept(&client, &reply, &session, Some(&lease), &|| Ok(()));
        };
        let url = format!("{}/dl/example", gateway.url);
        submit(
            "11",
            &"1".repeat(32),
            60000,
            "https://other.example.test/v2/dl/example".into(),
        );
        submit("22", OP, 60000, url.clone());
        let start = Instant::now();
        while gateway.requests.lock().unwrap().len() < 4 {
            assert!(start.elapsed() < Duration::from_secs(2));
            thread::sleep(Duration::from_millis(5));
        }
        submit("22", OP, 60000, url.clone());
        submit(
            "33",
            &"3".repeat(32),
            if mode == "expired" { 2 } else { 60000 },
            url.clone(),
        );
        submit("44", &"4".repeat(32), 60000, url);
        if mode == "paused" {
            client.registry.set_optional_work_power(true, true);
            client.registry.set_optional_work_power(false, true);
        }
        finished(&client);
        let requests = gateway.requests.lock().unwrap();
        assert_eq!(requests.len(), if mode == "normal" { 5 } else { 4 });
        assert!(requests[3].body.contains(OP));
        if mode == "normal" {
            assert!(requests[4].body.contains(&"3".repeat(32)));
        }
    }
}

#[test]
fn only_song_start_routes_are_eligible() {
    use crate::signed_session::pow::song_initiation;
    assert!(song_initiation("POST", "/dl/example"));
    assert!(song_initiation("POST", "/dl/example/download"));
    assert!(song_initiation("GET", "/dl/example/manifests/entry"));
    for path in [
        "/tickets",
        "/dl/example/status",
        "/dl/example/manifests/",
        "/dl/example/manifests/entry/file",
        "/dl/example/segments/1",
        "/metadata",
    ] {
        for method in ["GET", "POST"] {
            assert!(!song_initiation(method, path));
        }
    }
}

#[test]
fn refresh_stops_download_proofs_without_forcing_a_new_bootstrap() {
    let dir = fresh();
    let mut rotated = session("current");
    rotated.1["session_secret"] = "rotated".into();
    let gateway = Gateway::new(vec![
        enabled(),
        session("current"),
        rotated,
        ticket(),
        song(),
    ]);
    let client = with_receipt(&gateway, dir.path());
    assert!(!client.preflight(|| Ok(())).unwrap());
    let mut record = client.load().unwrap();
    assert!(!record.download_pow_package.is_empty());
    record.refresh_after = "2000-01-01T00:00:00Z".into();
    client.store.save(&record).unwrap();
    let cancellation = CancellationRegistry::new(CancellationDomain::Download);
    let lease = Arc::new(
        cancellation
            .acquire("item")
            .unwrap()
            .with_download_action(action(&client)),
    );
    assert_eq!(download(&client, &lease)["ok"], true);
    finished(&client);
    let calls = gateway.requests.lock().unwrap();
    assert_eq!(calls.len(), 5);
    assert_eq!(calls[2].path, "/v2/session/refresh");
    assert!(!calls[4].headers.contains_key("x-mornye-download-id"));
    assert!(client.load().unwrap().download_pow_package.is_empty());
}

#[test]
fn legacy_session_waits_for_the_next_natural_exchange() {
    let dir = fresh();
    let gateway = Gateway::new(vec![
        advertised(),
        session("current"),
        enabled(),
        ticket(),
        song(),
    ]);
    let client = with_receipt(&gateway, dir.path());
    assert!(!client.preflight(|| Ok(())).unwrap());
    drop(client);
    let client = enrolled(&gateway, dir.path());
    let cancellation = CancellationRegistry::new(CancellationDomain::Download);
    let lease = Arc::new(
        cancellation
            .acquire("item")
            .unwrap()
            .with_download_action(action(&client)),
    );
    assert_eq!(download(&client, &lease)["ok"], true);
    finished(&client);
    let requests = gateway.requests.lock().unwrap();
    assert_eq!(requests.len(), 5);
    assert!(!requests[4].headers.contains_key("x-mornye-download-id"));
}

fn migration_catalog() -> Value {
    let mut info = discovery();
    info["device_migration_v1"] = 1.into();
    let (_, mut catalog) = enabled_with(info);
    let header = catalog["fixture_headers"].as_str().unwrap();
    catalog["fixture_headers"] =
        format!("{header}Cache-Control: no-store, no-transform\r\n").into();
    let packages = catalog["scopes"][0]["packages"].as_array_mut().unwrap();
    let mut peer = packages[0].clone();
    peer["id"] = "other".into();
    packages.push(peer);
    catalog
}

#[test]
fn first_use_of_a_provider_accepts_work_with_a_migrated_peers_receipt() {
    use super::super::migration;

    let dir = tempfile::tempdir().unwrap();
    std::fs::write(dir.path().join(".v2-device-upgrade"), []).unwrap();
    let receipt = format!("1800000000000.sess_{}.{}", "a".repeat(20), "b".repeat(43));
    let mut renewal = session("renewed");
    renewal.1["device_receipt"] = receipt.clone().into();
    let gateway = Gateway::new(vec![
        challenge(),
        session("old"),
        migration::linked(),
        challenge(),
        renewal,
        offer(),
        accepted(),
    ]);
    *gateway.discovery.lock().unwrap() = Some(migration_catalog());
    let host = registry(dir.path(), 1);
    let old = migration::prepare(&gateway, &host, "other");
    migration::enroll(&old);
    let mut record = old.load().unwrap();
    record.expires_at = "2001-01-01T00:00:00Z".into();
    old.store.save(&record).unwrap();
    assert!(old.preflight(|| Ok(())).unwrap());
    old.complete_grant("gr_bbbbbbbbbbbbbbbbbbbbbbbb", || Ok(()))
        .unwrap();

    let new = gateway.configured_client(&host, "example", true);
    new.device.as_ref().unwrap().catalog.expire();
    assert!(new.store.link.is_none());
    assert!(!new.preflight(|| Ok(())).unwrap());
    finished(&new);
    assert_eq!(old.load().unwrap().install_id, record.install_id);
    assert_ne!(new.load().unwrap().install_id, record.install_id);
    let requests = gateway.requests.lock().unwrap();
    let calls: Vec<_> = requests
        .iter()
        .filter(|r| r.path.starts_with("/v2/"))
        .collect();
    assert_eq!(calls.len(), 7);
    let origin = gateway.url.trim_end_matches("/v2");
    let key = B64
        .decode(&calls[3].headers["x-mornye-device-key"])
        .unwrap();
    assert_eq!(calls[5].headers["x-mornye-device-key"], B64.encode(&key));
    assert_eq!(calls[5].headers["x-mornye-device-receipt"], receipt);
    assert_eq!(calls[5].headers["x-mornye-download-pow-opt-in"], "1");
    assert_opt_in(calls[5], origin, &key);
    assert_answer(&new, calls[6], origin, &key);
}

#[test]
fn migrated_providers_negotiate_session_and_song_work_after_natural_renewal() {
    use super::super::migration;

    let dir = tempfile::tempdir().unwrap();
    std::fs::write(dir.path().join(".v2-device-upgrade"), []).unwrap();
    let receipt = format!("1800000000000.sess_{}.{}", "a".repeat(20), "b".repeat(43));
    let mut renewal = offer();
    renewal.1["device_receipt"] = receipt.clone().into();
    let op = "fedcba9876543210fedcba9876543210";
    let mut ack = accepted();
    ack.1["op"] = op.into();
    let gateway = Gateway::new(vec![
        challenge(),
        session("old-first"),
        migration::linked(),
        challenge(),
        session("old-second"),
        migration::linked(),
        ticket(),
        (200, json!({"ok":true})),
        challenge(),
        renewal,
        accepted(),
        (200, json!({"ticket_id":"first-ticket"})),
        (404, json!({"ok":false})),
        session("renewed-peer"),
        ticket(),
        song_with_op(op),
        ack,
    ]);
    *gateway.discovery.lock().unwrap() = Some(migration_catalog());
    let host = registry(dir.path(), 1);
    let mut owners = Vec::new();
    for id in ["example", "other"] {
        let old = migration::prepare(&gateway, &host, id);
        owners.push(old.load().unwrap().install_id.clone());
        let client = gateway.configured_client(&host, id, true);
        client.device.as_ref().unwrap().catalog.expire();
        migration::enroll(&client);
        assert!(client.store.link.as_ref().unwrap().confirmed());
    }
    drop(host);
    let host = registry(dir.path(), 1);
    let first = gateway.configured_client(&host, "example", true);
    let second = gateway.configured_client(&host, "other", true);
    first.device.as_ref().unwrap().catalog.expire();
    let cancellation = CancellationRegistry::new(CancellationDomain::Download);
    let lease = Arc::new(
        cancellation
            .acquire("item")
            .unwrap()
            .with_download_action(action(&first)),
    );
    // Enrollment must not turn the still-valid legacy session into a new one.
    assert_eq!(download(&first, &lease)["ok"], true);
    drop(lease);
    assert_ne!(owners[0], owners[1]);
    for (client, owner) in [&first, &second].into_iter().zip(&owners) {
        let mut record = client.load().unwrap();
        assert_eq!(&record.install_id, owner);
        assert!(record.download_pow_package.is_empty());
        record.expires_at = "2001-01-01T00:00:00Z".into();
        client.store.save(&record).unwrap();
    }
    assert!(first.preflight(|| Ok(())).unwrap());
    first
        .complete_grant("gr_bbbbbbbbbbbbbbbbbbbbbbbb", || Ok(()))
        .unwrap();
    finished(&first);
    let lease = Arc::new(
        cancellation
            .acquire("next-item")
            .unwrap()
            .with_download_action(action(&first).replace("bc", "de")),
    );
    assert_eq!(download(&first, &lease)["statusCode"], 404);
    assert!(!second.preflight(|| Ok(())).unwrap());
    assert_eq!(download(&second, &lease)["ok"], true);
    finished(&second);
    let requests = gateway.requests.lock().unwrap();
    let calls: Vec<_> = requests
        .iter()
        .filter(|r| r.path.starts_with("/v2/"))
        .collect();
    assert_eq!(calls.len(), 17);
    let origin = gateway.url.trim_end_matches("/v2");
    let key = B64
        .decode(&calls[8].headers["x-mornye-device-key"])
        .unwrap();
    for i in [2, 5] {
        assert_eq!(calls[i].path, "/v2/device/migrate");
        let link: Value = serde_json::from_str(&calls[i].body).unwrap();
        assert_eq!(link["key"], B64.encode(&key));
    }
    assert_eq!(calls[7].headers["x-sig-session"], "old-first");
    assert!(!calls[7].headers.contains_key("x-mornye-download-id"));
    assert!(calls[8].path.contains(&owners[0]));
    assert_opt_in(calls[9], origin, &key);
    assert_answer(&first, calls[10], origin, &key);
    assert!(calls[13].path.contains(&owners[1]));
    assert_eq!(calls[13].headers["x-mornye-device-receipt"], receipt);
    assert_opt_in(calls[13], origin, &key);
    for i in [9, 13] {
        assert_eq!(calls[i].headers["x-mornye-download-pow-opt-in"], "1");
    }
    assert_eq!(calls[11].path, "/v2/tickets");
    assert_eq!(calls[14].path, "/v2/tickets");
    let h = &calls[15].headers;
    let id = &h["x-mornye-download-id"];
    // The queue action survives fallback, while the tickets and sessions do not cross providers.
    assert_eq!(calls[12].headers["x-sig-session"], "current");
    assert_eq!(&calls[12].headers["x-mornye-download-id"], id);
    assert_eq!(calls[12].headers["x-sig-ticket"], "first-ticket");
    assert_eq!(h["x-sig-ticket"], "example-ticket");
    let answer = calls[16];
    assert_eq!(answer.path, "/v2/pow/download/answer");
    assert_eq!(&answer.headers["x-mornye-download-id"], id);
    for c in &calls[14..] {
        assert_eq!(c.headers["x-sig-session"], "renewed-peer");
    }
    let package = hash("archive");
    let verifier = signature::UnparsedPublicKey::new(&signature::ED25519, &key);
    let request = format!(
        "MORNYE-V2-DOWNLOAD-POW-REQUEST-1\n{origin}\n/v2\nexample\nrenewed-peer\n{package}\n{id}\n{}",
        h["x-sig-signature"]
    );
    verifier
        .verify(
            request.as_bytes(),
            &B64.decode(&h["x-mornye-download-signature"]).unwrap(),
        )
        .unwrap();
    let body: Value = serde_json::from_str(&answer.body).unwrap();
    assert_eq!(body["op"], op);
    let digest = Sha256::new()
        .chain_update([0u8; 24])
        .chain_update(body["counter"].as_u64().unwrap().to_be_bytes())
        .finalize();
    assert_eq!(digest[0], 0);
    let message = format!(
        "MORNYE-V2-DOWNLOAD-POW-ANSWER-1\n{origin}\n/v2\nexample\nrenewed-peer\n{package}\n{id}\n{}\n{}\n{}",
        answer.headers["x-sig-timestamp"],
        answer.headers["x-sig-nonce"],
        hash(&answer.body)
    );
    verifier
        .verify(
            message.as_bytes(),
            &B64.decode(&answer.headers["x-mornye-download-pow-answer-signature"])
                .unwrap(),
        )
        .unwrap();
}

#[test]
fn same_gateway_fallback_keeps_the_action_but_never_shares_it_with_another_gateway() {
    let dir = fresh();
    let mut catalog = enabled();
    let packages = catalog.1["scopes"][0]["packages"].as_array_mut().unwrap();
    let mut other = packages[0].clone();
    other["id"] = "other".into();
    packages.push(other);
    let plain = || (200, json!({"ok":true}));
    let gateway = Gateway::new(vec![
        catalog,
        session("first"),
        ticket(),
        plain(),
        session("second"),
        ticket(),
        plain(),
    ]);
    let different = Gateway::new(vec![enabled(), session("third"), ticket(), plain()]);
    let first = with_receipt(&gateway, dir.path());
    let second = gateway.configured_client(&first.registry, "other", true);
    first.device.as_ref().unwrap().catalog.expire();
    let third = with_receipt(&different, dir.path());
    let cancellation = CancellationRegistry::new(CancellationDomain::Download);
    let lease = Arc::new(
        cancellation
            .acquire("item")
            .unwrap()
            .with_download_action(action(&first)),
    );
    for client in [&first, &second, &third] {
        assert_eq!(download(client, &lease)["ok"], true);
    }
    let requests = gateway.requests.lock().unwrap();
    let a = &requests[3].headers;
    let b = &requests[6].headers;
    let other = different.requests.lock().unwrap();
    let c = &other[3].headers;
    assert_eq!(a["x-mornye-download-id"], b["x-mornye-download-id"]);
    assert_ne!(a["x-sig-session"], b["x-sig-session"]);
    assert_ne!(a["x-mornye-download-id"], c["x-mornye-download-id"]);
}

#[test]
fn installed_package_receives_only_the_download_result_from_the_queue() {
    use crate::{RuntimeLimits, backend::Backend, environment::ExtensionEnvironment};
    let dir = fresh();
    let sources = tempfile::tempdir().unwrap();
    let gateway = Gateway::new(vec![
        challenge(),
        session("current"),
        ticket(),
        song(),
        accepted(),
    ]);
    let env = ExtensionEnvironment::with_network(
        dir.path(),
        &STANDARD.encode([1; 32]),
        "1",
        gateway.network.clone(),
    )
    .unwrap();
    let backend = Backend::with_environment(
        &sources.path().join("sources"),
        env,
        RuntimeLimits::default(),
        Default::default(),
    )
    .unwrap();
    let manifest = json!({
        "name":"example","version":"1","description":"Queue fixture","type":["download_provider"],
        "skipMetadataEnrichment":true,
        "permissions":{"storage":true,"file":true,"network":["127.0.0.1"]},
        "signedSession":{"namespace":"example","baseUrl":gateway.url,"appVersion":"example@1",
            "platform":"extension","sharedDeviceVerification":true,"proofOfWork":true,
            "endpoints":{"tickets":"/tickets"}}
    });
    let script = r#"registerExtension({
        finish(){ return session.completeGrant(); },
        checkAvailability(){ return {available:true}; },
        download(id,quality,path){
            const issued = session.signedFetch("POST","/tickets",{id});
            const handle = JSON.parse(issued.body).ticket_id;
            const response = session.signedFetch("POST","/dl/example",{id},{"X-Sig-Ticket":handle});
            if (!response.ok || JSON.stringify(response).toLowerCase().includes("x-mornye-download")) {
                throw new Error("Invalid response");
            }
            file.writeBytes(path,"SUQzZXhhbXBsZSBhdWRpbw==");
            return {success:true,file_path:path,actual_extension:".mp3"};
        }
    });"#;
    let (path, entry) = write_fixture(
        dir.path(),
        "example",
        "1",
        manifest.to_string(),
        script.into(),
    );
    let mut catalog = enabled().1;
    catalog["scopes"][0]["packages"][0] = entry;
    *gateway.discovery.lock().unwrap() = Some(catalog);
    backend.install(&path).unwrap();
    backend.set_enabled("example", true).unwrap();
    let output = dir.path().join("output");
    std::fs::create_dir_all(&output).unwrap();
    backend
        .environment()
        .set_allowed_download_directories(std::slice::from_ref(&output))
        .unwrap();
    backend.get_extension_pending_auth_json("example").unwrap();
    backend
        .environment()
        .set_session_grant("example", &format!("gr_{}", "g".repeat(24)))
        .unwrap();
    let finished = backend.call("example", "finish", "[]", None, 5000).unwrap();
    assert_eq!(
        serde_json::from_str::<Value>(&finished).unwrap()["success"],
        true,
        "{finished}"
    );
    let now = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .unwrap()
        .as_millis();
    let raw = json!({
        "service":"example", "source":"example", "use_extensions":true,
        "output_dir":output, "track_name":"Sample", "spotify_id":"source-track",
        "quality":"best", "item_id":"item",
        "download_action":format!("{now}.{}", "ab".repeat(16))
    });
    let result = backend
        .download_by_strategy(&raw.to_string(), &|| Ok(()))
        .unwrap();
    assert_eq!(
        serde_json::from_str::<Value>(&result).unwrap()["success"],
        true,
        "{result}"
    );
    let start = Instant::now();
    while gateway.requests.lock().unwrap().len() < 6 && start.elapsed() < Duration::from_secs(2) {
        thread::sleep(Duration::from_millis(5));
    }
    backend.shutdown();
    let requests = gateway.requests.lock().unwrap();
    assert_eq!(requests.len(), 6);
    assert_eq!(requests[5].path, "/v2/pow/download/answer");
    assert_eq!(
        requests[4].headers["x-mornye-download-id"],
        requests[5].headers["x-mornye-download-id"]
    );
}

#[test]
fn action_survives_restart_and_new_actions_have_distinct_ids() {
    let dir = fresh();
    let plain = || (200, json!({"ok":true}));
    let gateway = Gateway::new(vec![
        enabled(),
        session("current"),
        ticket(),
        plain(),
        enabled(),
        ticket(),
        plain(),
        ticket(),
        plain(),
    ]);
    let cancellation = CancellationRegistry::new(CancellationDomain::Download);
    let client = with_receipt(&gateway, dir.path());
    let local = action(&client);
    let run = |client: &Arc<SignedSessionClient>, seed: String| {
        let lease = Arc::new(
            cancellation
                .acquire("queue-id")
                .unwrap()
                .with_download_action(seed),
        );
        assert_eq!(download(client, &lease)["ok"], true);
    };
    run(&client, local.clone());
    drop(client);
    let client = enrolled(&gateway, dir.path());
    run(&client, local.clone());
    run(&client, local.replace("bc", "cd"));
    let requests = gateway.requests.lock().unwrap();
    assert_eq!(requests.len(), 9);
    let ids: Vec<_> = requests
        .iter()
        .filter_map(|r| r.headers.get("x-mornye-download-id"))
        .collect();
    assert_eq!(ids.len(), 3);
    assert_eq!(ids[0], ids[1]);
    assert_ne!(ids[1], ids[2]);
}
