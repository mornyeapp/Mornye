use super::*;
use crate::signed_session::pow::{Offer, Policy};

const OP: &str = "00112233445566778899aabbccddeeff";
const CHALLENGE: &str = "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA";

mod download;

fn discovery() -> Value {
    json!({
        "status":"ok", "version":"v2", "device_verification":1,
        "pow_v2":{"version":1,"optional":true,"algorithms":["sha256-lz-v1"],
            "free_bootstrap_offer":false,"post_session_offer":true,"max_bits":16,
            "max_ttl_ms":30000,"answer_path":"/v2/pow/answer"}
    })
}

fn advertised() -> Reply {
    let mut catalog = inventory();
    let encoded = B64.encode(discovery().to_string());
    catalog["fixture_headers"] = format!("X-Mornye-PoW-Discovery: {encoded}\r\n").into();
    (200, catalog)
}

fn offer() -> Reply {
    let mut reply = session("current");
    reply.1["pow_v2"] = json!({
        "eligible":true,"v":1,"alg":"sha256-lz-v1","op":OP,"challenge":CHALLENGE,
        "bits":8,"server_time_ms":1800000000000_u64,"expires_at_ms":1800000030000_u64
    });
    reply
}

fn accepted() -> Reply {
    (200, json!({"accepted":true,"v":1,"op":OP}))
}

fn enrolled(gateway: &Gateway, dir: &Path) -> Arc<SignedSessionClient> {
    let client = gateway.configured_client(&registry(dir, 1), "example", true);
    client.device.as_ref().unwrap().catalog.expire();
    client
}

fn finished(client: &SignedSessionClient) {
    if let Some(worker) = client
        .device
        .as_ref()
        .unwrap()
        .pow_worker
        .lock()
        .unwrap()
        .take()
    {
        worker.join().unwrap();
    }
}

fn with_receipt(gateway: &Gateway, dir: &Path) -> Arc<SignedSessionClient> {
    let client = enrolled(gateway, dir);
    let receipt = format!("1800000000000.sess_{}.{}", "a".repeat(20), "b".repeat(43));
    client
        .device
        .as_ref()
        .unwrap()
        .complete(Some(&receipt))
        .unwrap();
    client
}

fn assert_opt_in(request: &Request, origin: &str, key: &[u8]) {
    let h = &request.headers;
    assert_eq!(h["x-mornye-auth-intent"], "free");
    assert_eq!(h["x-mornye-pow-opt-in"], "1");
    assert_eq!(h["x-mornye-package-sha256"], hash("archive"));
    let proof = if request.method == "GET" {
        h["x-mornye-device-proof"].clone()
    } else {
        let body: Value = serde_json::from_str(&request.body).unwrap();
        body["device_proof"].as_str().unwrap().to_owned()
    };
    let text = format!(
        "MORNYE-V2-POW-OPT-1\n{origin}\n/v2\nexample\nfree\n{}\n{proof}",
        hash("archive")
    );
    signature::UnparsedPublicKey::new(&signature::ED25519, key)
        .verify(
            text.as_bytes(),
            &B64.decode(&h["x-mornye-pow-opt-signature"]).unwrap(),
        )
        .unwrap();
}

fn assert_answer(client: &SignedSessionClient, request: &Request, origin: &str, key: &[u8]) {
    let h = &request.headers;
    assert_eq!(request.method, "POST");
    assert_eq!(request.path, "/v2/pow/answer");
    assert_eq!(h["content-type"], "application/json");
    assert_eq!(h["x-sig-session"], "current");
    assert_eq!(h["x-sig-app-version"], "example@1.0.0");
    assert_eq!(h["x-sig-platform"], "extension");
    assert!(!h.contains_key("x-sig-ticket"));
    assert!(!h.contains_key("x-mornye-device-receipt"));
    let body: Value = serde_json::from_str(&request.body).unwrap();
    let counter = body["counter"].as_u64().unwrap();
    assert!(counter < 262_144);
    assert_eq!(
        request.body,
        format!(r#"{{"v":1,"op":"{OP}","challenge":"{CHALLENGE}","counter":{counter}}}"#)
    );
    let mut input = B64.decode(CHALLENGE).unwrap();
    input.extend(counter.to_be_bytes());
    assert_eq!(Sha256::digest(input)[0], 0);
    let digest = hash(&request.body);
    assert_eq!(h["x-sig-body-sha256"], digest);
    let timestamp = &h["x-sig-timestamp"];
    let nonce = &h["x-sig-nonce"];
    assert_eq!(nonce.len(), 32);
    let expected = protocol::signed_headers(
        &client.config,
        &client.load().unwrap(),
        "POST",
        &format!("{origin}/v2/pow/answer"),
        request.body.as_bytes(),
        protocol::parse_time(timestamp).unwrap(),
        nonce,
    )
    .unwrap();
    assert_eq!(h["x-sig-signature"], expected["X-Sig-Signature"]);
    let text = format!(
        "MORNYE-V2-POW-ANSWER-1\n{origin}\n/v2\nexample\ncurrent\n{}\n{timestamp}\n{nonce}\n{digest}",
        hash("archive")
    );
    signature::UnparsedPublicKey::new(&signature::ED25519, key)
        .verify(
            text.as_bytes(),
            &B64.decode(&h["x-mornye-pow-answer-signature"]).unwrap(),
        )
        .unwrap();
}

#[test]
fn receipt_bootstrap_single_flight_and_lost_response_keep_the_same_answer() {
    let dir = fresh();
    let gateway = Gateway::new(vec![advertised(), offer(), (0, json!({})), accepted()]);
    let client = enrolled(&gateway, dir.path());
    let receipt = format!("1800000000000.sess_{}.{}", "a".repeat(20), "b".repeat(43));
    client
        .device
        .as_ref()
        .unwrap()
        .complete(Some(&receipt))
        .unwrap();
    thread::scope(|s| {
        for _ in 0..6 {
            s.spawn(|| assert!(!client.preflight(|| Ok(())).unwrap()));
        }
    });
    finished(&client);
    let requests = gateway.requests.lock().unwrap();
    assert_eq!(requests.len(), 4);
    let origin = gateway.url.trim_end_matches("/v2");
    let key = B64
        .decode(&requests[1].headers["x-mornye-device-key"])
        .unwrap();
    assert_eq!(requests[1].headers["x-mornye-device-receipt"], receipt);
    assert_opt_in(&requests[1], origin, &key);
    for answer in &requests[2..] {
        assert_answer(&client, answer, origin, &key);
    }
    assert_eq!(requests[2].body, requests[3].body);
    for header in [
        "x-sig-nonce",
        "x-sig-signature",
        "x-mornye-pow-answer-signature",
    ] {
        assert_ne!(requests[2].headers[header], requests[3].headers[header]);
    }
}

#[test]
fn exchange_only_answers_after_grant_and_never_replays_after_restart() {
    let dir = fresh();
    let gateway = Gateway::new(vec![advertised(), challenge(), offer(), accepted()]);
    let client = enrolled(&gateway, dir.path());
    assert!(client.preflight(|| Ok(())).unwrap());
    assert_eq!(gateway.requests.lock().unwrap().len(), 2);
    let grant = format!("gr_{}", "g".repeat(24));
    for _ in 0..2 {
        client.complete_grant(&grant, || Ok(())).unwrap();
    }
    finished(&client);
    let origin = gateway.url.trim_end_matches("/v2");
    {
        let requests = gateway.requests.lock().unwrap();
        assert_eq!(requests.len(), 4);
        let key = B64
            .decode(&requests[1].headers["x-mornye-device-key"])
            .unwrap();
        assert_eq!(requests[2].path, "/v2/session/exchange");
        assert_opt_in(&requests[2], origin, &key);
        assert_answer(&client, &requests[3], origin, &key);
    }
    drop(client);
    let reopened = gateway.client(&registry(dir.path(), 1), "example");
    assert!(!reopened.preflight(|| Ok(())).unwrap());
    assert_eq!(gateway.requests.lock().unwrap().len(), 4);
}

#[test]
fn only_a_supported_package_and_current_discovery_can_enable_work() {
    for scenario in [
        "legacy",
        "missing",
        "duplicate",
        "invalid",
        "no_receipt",
        "redirect_path",
    ] {
        let dir = fresh();
        let mut catalog = advertised();
        match scenario {
            "missing" => catalog.1 = inventory(),
            "duplicate" => {
                catalog.1["fixture_headers"] = catalog.1["fixture_headers"]
                    .as_str()
                    .unwrap()
                    .repeat(2)
                    .into();
            }
            "invalid" => catalog.1["fixture_headers"] = "X-Mornye-PoW-Discovery: %bad\r\n".into(),
            "redirect_path" => {
                let mut health = discovery();
                health["pow_v2"]["answer_path"] = "https://example.invalid/answer".into();
                catalog.1["fixture_headers"] = format!(
                    "X-Mornye-PoW-Discovery: {}\r\n",
                    B64.encode(health.to_string())
                )
                .into();
            }
            _ => {}
        }
        let gateway = Gateway::new(vec![catalog, offer()]);
        let client = match scenario {
            "legacy" => {
                let old = gateway.client(&registry(dir.path(), 1), "example");
                old.device.as_ref().unwrap().catalog.expire();
                old
            }
            "no_receipt" => enrolled(&gateway, dir.path()),
            _ => with_receipt(&gateway, dir.path()),
        };
        assert!(!client.preflight(|| Ok(())).unwrap());
        finished(&client);
        assert_eq!(
            client.registry.progress.snapshot().unwrap(),
            r#"{"items":{}}"#
        );
        let requests = gateway.requests.lock().unwrap();
        assert_eq!(requests.len(), 2, "{scenario}");
        if scenario != "no_receipt" {
            assert!(
                !requests[1]
                    .headers
                    .keys()
                    .any(|key| key.starts_with("x-mornye-pow")
                        || key == "x-mornye-auth-intent"
                        || key == "x-mornye-package-sha256"),
                "{scenario}"
            );
        }
    }
}

#[test]
fn unsupported_auth_and_invalid_work_cannot_change_a_valid_session() {
    for (field, value) in [
        ("auth_type", json!("example_account")),
        ("auth_type", json!("byoa")),
        ("auth_type", json!("api_key")),
        ("auth_type", Value::Null),
        ("example_access_expires_at", json!("2099-01-01T00:00:00Z")),
        ("Other_Access_Expires_At", Value::Null),
        ("bits", json!(0)),
        ("bits", json!(17)),
        ("bits", json!("8")),
        ("eligible", json!(false)),
        ("op", json!("ABC")),
        ("alg", json!("other")),
        ("expires_at_ms", json!(1800000030001_u64)),
        ("expires_at_ms", json!(1799999999999_u64)),
        ("challenge", json!("!".repeat(32))),
    ] {
        let dir = fresh();
        let mut reply = offer();
        if field == "auth_type" || field.to_ascii_lowercase().ends_with("_access_expires_at") {
            reply.1[field] = value;
        } else {
            reply.1["pow_v2"][field] = value;
        }
        let gateway = Gateway::new(vec![advertised(), reply]);
        let client = with_receipt(&gateway, dir.path());
        assert!(!client.preflight(|| Ok(())).unwrap());
        finished(&client);
        assert_eq!(client.status().unwrap()["authenticated"], true);
        assert_eq!(gateway.requests.lock().unwrap().len(), 2, "{field}");
    }
}

#[test]
fn response_errors_never_retry_or_start_another_login_or_ticket() {
    for status in [200, 302, 400, 401, 403, 404, 405, 409, 410, 429, 503] {
        let dir = fresh();
        let gateway = Gateway::new(vec![
            advertised(),
            offer(),
            (status, json!({"accepted":true, "op":"other", "v":1})),
        ]);
        let client = with_receipt(&gateway, dir.path());
        assert!(!client.preflight(|| Ok(())).unwrap());
        finished(&client);
        assert!(!client.preflight(|| Ok(())).unwrap());
        assert!(client.device_challenge().is_none());
        assert_eq!(gateway.requests.lock().unwrap().len(), 3, "{status}");
    }
}

#[test]
fn slow_check_is_in_the_background_and_cancellation_clears_progress() {
    use mornye_core::cancellation::{CancellationDomain, CancellationRegistry};
    let dir = fresh();
    let mut slow = accepted();
    slow.1["delay_ms"] = 5000.into();
    let gateway = Gateway::new(vec![advertised(), offer(), slow]);
    let client = with_receipt(&gateway, dir.path());
    let cancellation = CancellationRegistry::new(CancellationDomain::Download);
    let lease = Arc::new(cancellation.acquire("item").unwrap());
    let start = Instant::now();
    assert!(
        !client
            .preflight_with_lease(Some(&lease), || Ok(()))
            .unwrap()
    );
    assert!(start.elapsed() < Duration::from_secs(1));
    let progress = &client.registry.progress;
    assert_eq!(progress.snapshot().unwrap(), r#"{"items":{}}"#);
    let event = progress.wait_delta(0, 1600).unwrap();
    assert!(start.elapsed() >= Duration::from_secs(1));
    assert!(
        event.contains(r#""checking_sessions":{"example":1}"#),
        "{event}"
    );
    assert!(!client.preflight(|| Ok(())).unwrap());
    let cancel = Instant::now();
    cancellation.cancel("item").unwrap();
    finished(&client);
    assert!(cancel.elapsed() < Duration::from_millis(500));
    assert_eq!(progress.snapshot().unwrap(), r#"{"items":{}}"#);
    assert_eq!(gateway.requests.lock().unwrap().len(), 3);
    assert!(client.load().unwrap().usable(client.registry.auth.now()));
}

#[test]
fn power_pause_logout_unload_and_shutdown_stop_work_without_replays() {
    for mode in ["power", "logout", "unload", "shutdown"] {
        let dir = fresh();
        let gateway = Gateway::new(vec![advertised(), offer(), (200, json!({"delay_ms":4000}))]);
        let client = with_receipt(&gateway, dir.path());
        if mode == "power" {
            client.registry.set_optional_work_power(false, true);
        }
        assert!(!client.preflight(|| Ok(())).unwrap());
        let start = Instant::now();
        while gateway.requests.lock().unwrap().len() < 3 {
            assert!(start.elapsed() < Duration::from_secs(1));
            thread::sleep(Duration::from_millis(5));
        }
        match mode {
            "power" => {
                client.registry.set_optional_work_power(true, true);
                client.registry.set_optional_work_power(false, true);
                assert!(client.load().unwrap().usable(client.registry.auth.now()));
            }
            "logout" => client.clear().unwrap(),
            "unload" => client.registry.forget_extension("example"),
            _ => client.registry.shutdown(),
        }
        finished(&client);
        assert!(start.elapsed() < Duration::from_secs(1));
        assert_eq!(gateway.requests.lock().unwrap().len(), 3);
    }
}

#[test]
fn session_routes_and_proof_headers_are_not_script_controls() {
    let dir = fresh();
    let gateway = Gateway::new(vec![advertised(), session("current")]);
    let client = with_receipt(&gateway, dir.path());
    assert!(!client.preflight(|| Ok(())).unwrap());
    assert!(send(&client, "/PoW/answer/?query", "").is_err());
    assert!(send(&client, "/pow/download/answer", "").is_err());
    for header in [
        "X-Mornye-Download-PoW-Answer-Signature",
        "X-Mornye-Download-ID",
        "x-mornye-download-signature",
        "X-Mornye-Download-PoW-Opt-In",
        "X-Mornye-PoW-Answer-Signature",
        "x-mornye-package-sha256",
        "X-Mornye-Auth-Intent",
        "X-Mornye-PoW-Opt-In",
    ] {
        let extras = BTreeMap::from([(header.to_owned(), "sample".into())]);
        assert!(
            client
                .signed_fetch("POST", "/media", "{}", &extras, || Ok(()))
                .is_err()
        );
    }
    assert_eq!(gateway.requests.lock().unwrap().len(), 2);
}

#[test]
fn catalog_no_store_is_per_request_and_duplicate_versions_are_denied() {
    let mut catalog = advertised();
    let header = catalog.1["fixture_headers"].as_str().unwrap();
    catalog.1["fixture_headers"] = format!("{header}Cache-Control: private, no-store\r\n").into();
    let mut ambiguous = inventory();
    let packages = ambiguous["scopes"][0]["packages"].as_array_mut().unwrap();
    packages.push(packages[0].clone());
    let gateway = Gateway::new(vec![catalog, (200, ambiguous)]);
    let (catalog, network) = gateway.catalog();
    let package = fixture_package("example");
    assert!(
        catalog
            .authorize(&network, &package, &|| Ok(()))
            .unwrap()
            .pow
            .is_some()
    );
    assert!(catalog.authorize(&network, &package, &|| Ok(())).is_err());
    assert_eq!(gateway.requests.lock().unwrap().len(), 2);
}

#[test]
fn expiry_limits_and_duplicate_fields_fail_closed_without_a_network_request() {
    let policy = Policy::from_headers(&BTreeMap::from([(
        "X-Mornye-PoW-Discovery".into(),
        vec![B64.encode(discovery().to_string())],
    )]));
    let data = offer().1;
    let record: protocol::Record = serde_json::from_value(data.clone()).unwrap();
    let raw = data.to_string();
    let duplicate = raw.replace("\"op\":", r#""op":"duplicate","op":"#);
    assert!(Offer::parse(policy, duplicate.as_bytes(), &record, Instant::now()).is_none());
    let stale = Offer::parse(
        policy,
        raw.as_bytes(),
        &record,
        Instant::now() - Duration::from_secs(31),
    )
    .unwrap();
    assert!(stale.solve(&|| Ok(()), Duration::from_secs(2)).is_none());
    let active = Offer::parse(policy, raw.as_bytes(), &record, Instant::now()).unwrap();
    assert!(
        active
            .solve(&|| Err("cancelled".into()), Duration::from_secs(2))
            .is_none()
    );
    let mut broken = discovery();
    broken["pow_v2"]["max_bits"] = 17.into();
    assert!(
        Policy::from_headers(&BTreeMap::from([(
            "x-mornye-pow-discovery".into(),
            vec![B64.encode(broken.to_string())]
        )]))
        .is_none()
    );
}

#[test]
#[ignore = "requires the independent gateway's synthetic test vector"]
fn gateway_interoperability_fixture() {
    let file = std::env::var_os("MORNYE_POW_VECTOR").unwrap();
    let data: Value = serde_json::from_slice(&std::fs::read(file).unwrap()).unwrap();
    assert_eq!(data["fixture_only"], true);
    let text = |field: &str| data[field].as_str().unwrap();
    let h = &data["catalog"];
    let policy = Policy::from_headers(&BTreeMap::from([(
        h["discovery_header"].as_str().unwrap().to_owned(),
        vec![h["discovery_value"].as_str().unwrap().to_owned()],
    )]));
    let session = &data["session_fragment"];
    let mut record: protocol::Record = serde_json::from_value(session.clone()).unwrap();
    record.session_secret = text("public_hmac_test_label_utf8").to_owned();
    let work = Offer::parse(
        policy,
        session.to_string().as_bytes(),
        &record,
        Instant::now(),
    )
    .unwrap();
    let body = work.solve(&|| Ok(()), Duration::from_secs(2)).unwrap();
    assert_eq!(body, data["cases"]["valid"]["body_utf8"]);
    let key = signature::UnparsedPublicKey::new(
        &signature::ED25519,
        B64.decode(text("device_public_key_base64url")).unwrap(),
    );
    let verify = |message: &str, proof: &Value| {
        key.verify(
            message.as_bytes(),
            &B64.decode(proof.as_str().unwrap()).unwrap(),
        )
        .unwrap();
    };
    for name in ["bootstrap", "exchange"] {
        let sample = &data[name];
        let headers = &sample["headers"];
        let proof = if name == "bootstrap" {
            &headers["X-Mornye-Device-Proof"]
        } else {
            &sample["body"]["device_proof"]
        };
        verify(sample["device_message_utf8"].as_str().unwrap(), proof);
        verify(
            sample["opt_message_utf8"].as_str().unwrap(),
            &headers["X-Mornye-PoW-Opt-Signature"],
        );
    }
    for name in ["invalid_first", "valid", "retry", "different_after_success"] {
        let case = &data["cases"][name];
        let headers = &case["headers"];
        let (prefix, _) = headers
            .as_object()
            .unwrap()
            .keys()
            .find_map(|name| name.split_once("body-sha256"))
            .unwrap();
        let config = SignedSession {
            scheme_label: case["hmac_message_utf8"]
                .as_str()
                .unwrap()
                .lines()
                .next()
                .unwrap()
                .into(),
            header_prefix: prefix.to_owned(),
            app_version: text("app_version").to_owned(),
            platform: "extension".into(),
            time_window_seconds: data["window_seconds"].as_i64().unwrap() as isize,
            ..Default::default()
        };
        let value = |field: &str| headers[format!("{prefix}{field}")].as_str().unwrap();
        let signed = protocol::signed_headers(
            &config,
            &record,
            "POST",
            &format!("{}/v2/pow/answer", text("origin")),
            case["body_utf8"].as_str().unwrap().as_bytes(),
            protocol::parse_time(value("timestamp")).unwrap(),
            value("nonce"),
        )
        .unwrap();
        for (name, value) in signed {
            assert_eq!(headers[name.to_ascii_lowercase()], value);
        }
        let message = [
            "MORNYE-V2-POW-ANSWER-1",
            text("origin"),
            text("base_path"),
            text("namespace"),
            &record.session_id,
            h["entry"]["sha256"].as_str().unwrap(),
            value("timestamp"),
            value("nonce"),
            value("body-sha256"),
        ]
        .join("\n");
        assert_eq!(case["answer_message_utf8"], message);
        verify(&message, &headers["x-mornye-pow-answer-signature"]);
    }
}

#[test]
fn two_lost_replies_stop_without_changing_session_or_progress() {
    let dir = fresh();
    let gateway = Gateway::new(vec![advertised(), offer(), (0, json!({})), (0, json!({}))]);
    let client = with_receipt(&gateway, dir.path());
    assert!(!client.preflight(|| Ok(())).unwrap());
    finished(&client);
    assert_eq!(gateway.requests.lock().unwrap().len(), 4);
    assert!(!client.preflight(|| Ok(())).unwrap());
    assert_eq!(
        client.registry.progress.snapshot().unwrap(),
        r#"{"items":{}}"#
    );
}

#[test]
fn approved_versions_keep_distinct_permissions_and_refresh_cannot_offer_work() {
    let mut catalog = advertised();
    let packages = catalog.1["scopes"][0]["packages"].as_array_mut().unwrap();
    let mut previous = packages[0].clone();
    previous["version"] = "0".into();
    previous["sha256"] = hash("previous").into();
    packages.push(previous);
    let gateway = Gateway::new(vec![catalog, session("first"), offer()]);
    let dir = fresh();
    let client = with_receipt(&gateway, dir.path());
    assert!(!client.preflight(|| Ok(())).unwrap());
    let mut record = client.load().unwrap();
    record.expires_at = (time::OffsetDateTime::now_utc() + time::Duration::minutes(40))
        .format(&time::format_description::well_known::Rfc3339)
        .unwrap();
    client.store.save(&record).unwrap();
    client.refresh(&|| Ok(())).unwrap();
    finished(&client);
    let calls = gateway.requests.lock().unwrap();
    assert_eq!(calls.len(), 3);
    assert_eq!(calls[1].headers["x-mornye-package-sha256"], hash("archive"));
    assert_eq!(calls[2].path, "/v2/session/refresh");
    assert!(!calls[2].headers.contains_key("x-mornye-pow-opt-in"));
    assert_eq!(client.load().unwrap().session_id, "current");
}
