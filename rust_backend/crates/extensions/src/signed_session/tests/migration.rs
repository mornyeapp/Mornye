use super::*;
use crate::signed_session::migration::{advertised, link_body, link_message};

pub(super) fn prepare(
    gateway: &Gateway,
    host: &Arc<SignedRegistry>,
    id: &str,
) -> Arc<SignedSessionClient> {
    let config = SignedSession {
        base_url: gateway.url.clone(),
        namespace: "example".into(),
        app_version: format!("{id}@1.0.0"),
        platform: "extension".into(),
        ..Default::default()
    };
    let old = host
        .session(
            id,
            config,
            gateway.network.native_session(Duration::from_secs(3)),
        )
        .unwrap();
    let owner = old.load().unwrap().install_id.clone();
    let updated = gateway.client(host, id);
    assert_eq!(updated.load().unwrap().install_id, owner);
    updated.device.as_ref().unwrap().catalog.expire();
    updated
}

fn discovery(gateway: &Gateway) {
    let mut catalog = inventory();
    let packages = catalog["scopes"][0]["packages"].as_array_mut().unwrap();
    let mut other = packages[0].clone();
    other["id"] = "other".into();
    packages.push(other);
    let header = B64.encode(r#"{"device_verification":1,"device_migration_v1":1}"#);
    catalog["fixture_headers"] = format!("X-Mornye-PoW-Discovery: {header}\r\n").into();
    *gateway.discovery.lock().unwrap() = Some(catalog);
}

pub(super) fn linked() -> Reply {
    (200, json!({"v":1,"linked":true}))
}

pub(super) fn enroll(client: &Arc<SignedSessionClient>) {
    assert!(client.preflight(|| Ok(())).unwrap());
    client
        .complete_grant("gr_aaaaaaaaaaaaaaaaaaaaaaaa", || Ok(()))
        .unwrap();
    client.store.link.as_ref().unwrap().finish();
}

#[test]
fn upgrades_link_existing_providers_then_share_one_natural_verification() {
    let dir = tempfile::tempdir().unwrap();
    std::fs::write(dir.path().join(".v2-device-upgrade"), []).unwrap();
    let mut verified = session("renewed");
    verified.1["device_receipt"] =
        format!("1800000000000.sess_{}.{}", "a".repeat(20), "b".repeat(43)).into();
    let gateway = Gateway::new(vec![
        challenge(),
        session("first"),
        linked(),
        challenge(),
        session("second"),
        linked(),
        challenge(),
        verified,
        session("other-renewed"),
    ]);
    discovery(&gateway);
    let host = registry(dir.path(), 1);
    let first = prepare(&gateway, &host, "example");
    let second = prepare(&gateway, &host, "other");
    let a = first.load().unwrap().install_id.clone();
    let b = second.load().unwrap().install_id.clone();
    assert_ne!(a, b);
    enroll(&first);
    enroll(&second);
    for (client, name) in [(&first, "first"), (&second, "second")] {
        let link = client.store.link.as_ref().unwrap();
        assert!(link.confirmed());
        assert!(!client.preflight(|| Ok(())).unwrap());
        assert!(client.device_bound());
        assert_eq!(client.load().unwrap().session_id, name);
        assert_eq!(client.status().unwrap()["install_id"], "");
        let saved = std::fs::read_to_string(client.store.path()).unwrap();
        assert!(!saved.contains("fixture-"));
        assert!(send(client, "/device/migrate", "").is_err());
    }
    drop((first, second, host));
    let host = registry(dir.path(), 1);
    let first = gateway.client(&host, "example");
    let second = gateway.client(&host, "other");
    first.device.as_ref().unwrap().catalog.expire();
    assert!(!first.preflight(|| Ok(())).unwrap());
    assert_eq!(first.load().unwrap().session_id, "first");
    for client in [&first, &second] {
        let mut record = client.load().unwrap();
        record.expires_at = "2001-01-01T00:00:00Z".into();
        client.store.save(&record).unwrap();
    }
    assert!(first.preflight(|| Ok(())).unwrap());
    assert!(second.preflight(|| Ok(())).unwrap());
    first
        .complete_grant("gr_bbbbbbbbbbbbbbbbbbbbbbbb", || Ok(()))
        .unwrap();
    assert!(!second.preflight(|| Ok(())).unwrap());
    assert_eq!(first.load().unwrap().install_id, a);
    assert_eq!(second.load().unwrap().install_id, b);
    assert_eq!(first.load().unwrap().session_id, "renewed");
    assert_eq!(second.load().unwrap().session_id, "other-renewed");
    let requests = gateway.requests.lock().unwrap();
    let links: Vec<_> = requests
        .iter()
        .filter(|r| r.path == "/v2/device/migrate")
        .collect();
    assert_eq!(links.len(), 2);
    let origin = gateway.url.trim_end_matches("/v2");
    for (r, owner) in links.iter().zip([&a, &b]) {
        let h = &r.headers;
        let data: Value = serde_json::from_str(&r.body).unwrap();
        let key = data["key"].as_str().unwrap();
        let mut record = protocol::Record::default();
        record.session_id = h["x-sig-session"].clone();
        record.install_id = owner.clone();
        record.app_version = h["x-sig-app-version"].clone();
        record.platform = "extension".into();
        let digest = hash("archive");
        let message = link_message(
            origin,
            "/v2",
            "example",
            &r.path,
            &record,
            &digest,
            key,
            &h["x-sig-timestamp"],
            &h["x-sig-nonce"],
        )
        .join("\n");
        signature::UnparsedPublicKey::new(&signature::ED25519, B64.decode(key).unwrap())
            .verify(
                message.as_bytes(),
                &B64.decode(data["proof"].as_str().unwrap()).unwrap(),
            )
            .unwrap();
        assert_eq!(h["x-sig-body-sha256"], hash(&r.body));
        assert_eq!(h["x-sig-nonce"].len(), 32);
        assert!(!r.body.contains("fixture-"));
    }
    let last = requests.last().unwrap();
    assert!(last.path.contains(&b));
    assert!(!last.headers["x-mornye-device-receipt"].is_empty());
    let key = &last.headers["x-mornye-device-key"];
    let verify = signature::UnparsedPublicKey::new(&signature::ED25519, B64.decode(key).unwrap());
    let boots: Vec<_> = requests
        .iter()
        .filter(|r| r.headers.contains_key("x-mornye-device-key"))
        .collect();
    assert_eq!(boots.len(), 2);
    for (request, app, owner) in [(boots[0], "example", &a), (boots[1], "other", &b)] {
        assert!(request.path.contains(owner));
        let h = &request.headers;
        assert_eq!(&h["x-mornye-device-key"], key);
        let receipt = h.get("x-mornye-device-receipt").map_or("", String::as_str);
        let message = format!(
            "MORNYE-V2-DEVICE-V1\nbootstrap\n{app}@1.0.0\n{owner}\nextension\n{}\n{}\n{receipt}",
            h["x-mornye-device-time"], h["x-mornye-device-nonce"]
        );
        verify
            .verify(
                message.as_bytes(),
                &B64.decode(&h["x-mornye-device-proof"]).unwrap(),
            )
            .unwrap();
    }
    let exchange = requests
        .iter()
        .rfind(|r| r.path == "/v2/session/exchange")
        .unwrap();
    let data: Value = serde_json::from_str(&exchange.body).unwrap();
    assert_eq!(data["install_id"], a);
    let message = format!(
        "MORNYE-V2-DEVICE-V1\nexchange\nexample@1.0.0\n{a}\nextension\n{}",
        data["grant"].as_str().unwrap()
    );
    verify
        .verify(
            message.as_bytes(),
            &B64.decode(data["device_proof"].as_str().unwrap()).unwrap(),
        )
        .unwrap();
}

#[test]
#[ignore = "requires a private offline gateway fixture"]
fn offline_interoperability() {
    let bytes = std::fs::read(std::env::var("MORNYE_LINK_VECTOR").unwrap()).unwrap();
    let data: Value = serde_json::from_slice(&bytes).unwrap();
    let f = |key: &str| data["fields"][key].as_str().unwrap();
    let mut record = protocol::Record::default();
    record.session_id = f("session_id").into();
    record.install_id = f("install_id").into();
    record.app_version = f("app_version").into();
    record.platform = f("platform").into();
    for vector in data["vectors"].as_array().unwrap() {
        let v = |key: &str| vector[key].as_str().unwrap();
        let message = link_message(
            f("origin"),
            f("basePath"),
            f("namespace"),
            f("path"),
            &record,
            f("pkg"),
            f("key"),
            v("time"),
            v("nonce"),
        )
        .join("\n");
        assert!(message == v("message"));
        signature::UnparsedPublicKey::new(&signature::ED25519, B64.decode(f("key")).unwrap())
            .verify(message.as_bytes(), &B64.decode(v("proof")).unwrap())
            .unwrap();
        let body = link_body(f("pkg"), f("key"), v("proof")).unwrap();
        assert!(body == v("body"));
        assert!(hash(&body) == v("body_sha256"));
    }
}

#[test]
fn discovery_is_independent_of_optional_work_and_strictly_typed() {
    assert!(advertised(
        br#"{"device_verification":1,"device_migration_v1":1}"#
    ));
    for data in [
        r#"{"device_verification":1}"#,
        r#"{"device_migration_v1":1}"#,
        r#"{"device_verification":1,"device_migration_v1":true}"#,
        r#"{"device_verification":1,"device_migration_v1":1,"version":"v1"}"#,
        r#"{"device_verification":1,"device_migration_v1":1,"status":"unavailable"}"#,
        r#"{"device_verification":1,"device_migration_v1":1,"device_migration_v1":1}"#,
    ] {
        assert!(!advertised(data.as_bytes()));
    }
}

#[test]
fn unavailable_rejected_or_ambiguous_enrollment_preserves_legacy_access() {
    for (status, body) in [
        (0, json!({})),
        (200, json!({"linked":true})),
        (200, json!({"v":1,"linked":false})),
        (200, json!({"v":1,"linked":true,"extra":true})),
        (201, linked().1),
        (302, json!({})),
        (401, json!({})),
        (403, json!({})),
        (404, json!({})),
        (409, json!({})),
        (428, json!({})),
        (429, json!({"fixture_headers":"Retry-After: 120\r\n"})),
        (503, json!({})),
    ] {
        let dir = fresh();
        let gateway = Gateway::new(vec![
            challenge(),
            session("legacy"),
            (status, body),
            (200, json!({"ok":true})),
        ]);
        discovery(&gateway);
        let client = prepare(&gateway, &registry(dir.path(), 1), "example");
        let owner = client.load().unwrap().install_id.clone();
        enroll(&client);
        assert!(!client.store.link.as_ref().unwrap().confirmed());
        assert!(!client.preflight(|| Ok(())).unwrap());
        assert!(send(&client, "/device/migrate?x=1", "").is_err());
        assert_eq!(send(&client, "/media", "").unwrap()["ok"], true);
        assert_eq!(client.load().unwrap().install_id, owner);
        assert_eq!(client.load().unwrap().session_id, "legacy");
        assert_eq!(gateway.requests.lock().unwrap().len(), 5);
        assert!(client.device_challenge().is_none());
    }
}

#[test]
fn uncached_discovery_is_only_valid_for_the_operation_that_requested_it() {
    let dir = fresh();
    let gateway = Gateway::new(vec![challenge(), session("old"), linked()]);
    discovery(&gateway);
    {
        let mut data = gateway.discovery.lock().unwrap();
        let catalog = data.as_mut().unwrap();
        let header = catalog["fixture_headers"].as_str().unwrap();
        catalog["fixture_headers"] =
            format!("{header}Cache-Control: no-store, no-transform\r\n").into();
    }
    let client = prepare(&gateway, &registry(dir.path(), 1), "example");
    enroll(&client);
    assert!(client.store.link.as_ref().unwrap().confirmed());
    assert!(!client.preflight(|| Ok(())).unwrap());
    assert!(client.device_bound());
    *gateway.discovery.lock().unwrap() = Some(inventory());
    assert!(!client.preflight(|| Ok(())).unwrap());
    assert!(!client.device_bound());
    assert_eq!(client.load().unwrap().session_id, "old");
    assert_eq!(
        gateway
            .requests
            .lock()
            .unwrap()
            .iter()
            .filter(|r| r.path.starts_with("/.well-known/"))
            .count(),
        3
    );
}

#[test]
fn expired_migration_advertisement_never_enrolls_legacy_sessions() {
    let dir = fresh();
    let gateway = Gateway::new(vec![challenge(), session("old")]);
    discovery(&gateway);
    {
        let mut data = gateway.discovery.lock().unwrap();
        let catalog = data.as_mut().unwrap();
        let header = catalog["fixture_headers"].as_str().unwrap();
        catalog["fixture_headers"] =
            format!("{header}Cache-Control: max-age=1\r\nAge: 2\r\n").into();
    }
    let client = prepare(&gateway, &registry(dir.path(), 1), "example");
    enroll(&client);
    assert!(!client.store.link.as_ref().unwrap().confirmed());
    assert_eq!(gateway.requests.lock().unwrap().len(), 3);
}

#[test]
fn no_discovery_or_unapproved_package_never_registers() {
    for allowed in [false, true] {
        let dir = fresh();
        let gateway = Gateway::new(vec![challenge(), session("legacy")]);
        discovery(&gateway);
        if allowed {
            *gateway.discovery.lock().unwrap() = Some(inventory());
        } else {
            gateway.discovery.lock().unwrap().as_mut().unwrap()["scopes"][0]["packages"][0]["sha256"] =
                hash("unapproved").into();
        }
        let client = prepare(&gateway, &registry(dir.path(), 1), "example");
        enroll(&client);
        assert!(!client.device_bound());
        assert_eq!(client.load().unwrap().session_id, "legacy");
        assert_eq!(gateway.requests.lock().unwrap().len(), 3);
    }
}

#[test]
fn non_free_or_historical_sessions_do_not_trigger_migration() {
    for account in [
        "account", "access", "api_key", "byoa", "promo", "initial", "unknown",
    ] {
        let dir = fresh();
        let mut reply = session("keep");
        if account == "access" {
            reply.1["example_access_expires_at"] = Value::Null;
        } else if account != "unknown" {
            reply.1["auth_type"] = account.into();
        }
        let gateway = Gateway::new(vec![challenge(), reply]);
        discovery(&gateway);
        let client = prepare(&gateway, &registry(dir.path(), 1), "example");
        if account == "unknown" {
            let mut old = client.load().unwrap();
            old.session_id = "keep".into();
            old.session_secret = "fixture".into();
            old.expires_at = "2099-01-01T00:00:00Z".into();
            client.store.save(&old).unwrap();
        } else {
            enroll(&client);
        }
        assert!(!client.preflight(|| Ok(())).unwrap());
        client.store.link.as_ref().unwrap().finish();
        assert_eq!(
            gateway.requests.lock().unwrap().len(),
            if account == "unknown" { 0 } else { 2 }
        );
        assert_eq!(client.load().unwrap().session_id, "keep");
    }
}

#[test]
fn lost_response_retries_on_restart_with_one_worker_and_fresh_signatures() {
    let dir = fresh();
    let mut ack = linked();
    ack.1["delay_ms"] = 150.into();
    let gateway = Gateway::new(vec![challenge(), session("keep"), (0, json!({})), ack]);
    discovery(&gateway);
    let client = prepare(&gateway, &registry(dir.path(), 1), "example");
    enroll(&client);
    let owner = client.load().unwrap().install_id.clone();
    assert!(!client.store.link.as_ref().unwrap().confirmed());
    drop(client);
    let host = registry(dir.path(), 1);
    let first = gateway.client(&host, "example");
    let second = gateway.client(&host, "example");
    first.device.as_ref().unwrap().catalog.expire();
    thread::scope(|scope| {
        for i in 0..16 {
            let client = if i % 2 == 0 { &first } else { &second };
            scope.spawn(move || assert!(!client.preflight(|| Ok(())).unwrap()));
        }
    });
    first.store.link.as_ref().unwrap().finish();
    assert!(second.store.link.as_ref().unwrap().confirmed());
    assert_eq!(second.load().unwrap().install_id, owner);
    let requests = gateway.requests.lock().unwrap();
    let attempts: Vec<_> = requests
        .iter()
        .filter(|r| r.path == "/v2/device/migrate")
        .collect();
    assert_eq!(attempts.len(), 2);
    let read = |idx: usize| serde_json::from_str::<Value>(&attempts[idx].body).unwrap();
    assert_eq!(read(0)["key"], read(1)["key"]);
    assert_ne!(read(0)["proof"], read(1)["proof"]);
    assert_ne!(
        attempts[0].headers["x-sig-nonce"],
        attempts[1].headers["x-sig-nonce"]
    );
}

#[test]
fn clearing_the_session_while_registration_is_in_flight_ignores_late_ack() {
    let dir = fresh();
    let mut ack = linked();
    ack.1["delay_ms"] = 1000.into();
    let gateway = Gateway::new(vec![challenge(), session("active"), ack]);
    discovery(&gateway);
    let client = prepare(&gateway, &registry(dir.path(), 1), "example");
    let owner = client.load().unwrap().install_id.clone();
    assert!(client.preflight(|| Ok(())).unwrap());
    client
        .complete_grant("gr_aaaaaaaaaaaaaaaaaaaaaaaa", || Ok(()))
        .unwrap();
    let started = Instant::now();
    while gateway.requests.lock().unwrap().len() < 4 {
        assert!(started.elapsed() < Duration::from_secs(3));
        thread::sleep(Duration::from_millis(5));
    }
    client.clear().unwrap();
    let link = client.store.link.as_ref().unwrap();
    link.finish();
    assert!(!link.confirmed());
    let current = client.load().unwrap();
    assert_eq!(current.install_id, owner);
    assert!(current.session_id.is_empty());
}

#[test]
fn old_package_or_missing_key_cannot_read_or_overwrite_protected_state_on_load() {
    let dir = fresh();
    let gateway = Gateway::new(vec![challenge(), session("private"), linked()]);
    discovery(&gateway);
    let client = prepare(&gateway, &registry(dir.path(), 1), "example");
    enroll(&client);
    let owner = client.load().unwrap().install_id.clone();
    let slot = client.store.path().to_owned();
    let protected = std::fs::read(&slot).unwrap();
    let mut config = client.config.clone();
    config.shared_device_verification = false;
    let legacy = registry(dir.path(), 1)
        .session("example", config, client.network.clone())
        .unwrap();
    let lost_key = gateway.client(&registry(dir.path(), 2), "example");
    for fallback in [legacy, lost_key] {
        assert!(!fallback.device_bound());
        let record = fallback.load().unwrap();
        assert_eq!(record.install_id, owner);
        assert!(record.session_secret.is_empty());
        assert!(record.session_id.is_empty());
        assert!(record.linked_session.is_empty());
        assert!(std::fs::read(&slot).unwrap() == protected);
    }
    let restored = gateway.client(&registry(dir.path(), 1), "example");
    assert_eq!(restored.load().unwrap().session_id, "private");
    assert_eq!(gateway.requests.lock().unwrap().len(), 4);
}

#[test]
fn a_fresh_free_grant_can_recover_from_a_session_refusal_without_an_extra_prompt() {
    for status in [401, 428] {
        let dir = fresh();
        let gateway = Gateway::new(vec![
            challenge(),
            session("before"),
            (status, json!({})),
            challenge(),
            session("after"),
            linked(),
        ]);
        discovery(&gateway);
        let client = prepare(&gateway, &registry(dir.path(), 1), "example");
        enroll(&client);
        let link = client.store.link.as_ref().unwrap();
        assert!(!link.confirmed());
        assert!(!client.preflight(|| Ok(())).unwrap());
        link.finish();
        assert_eq!(gateway.requests.lock().unwrap().len(), 4);
        let mut old = client.load().unwrap();
        old.expires_at = "2001-01-01T00:00:00Z".into();
        client.store.save(&old).unwrap();
        assert!(client.preflight(|| Ok(())).unwrap());
        client
            .complete_grant("gr_bbbbbbbbbbbbbbbbbbbbbbbb", || Ok(()))
            .unwrap();
        link.finish();
        assert!(link.confirmed());
        assert_eq!(client.load().unwrap().install_id, old.install_id);
        assert_eq!(client.load().unwrap().session_id, "after");
        assert_eq!(gateway.requests.lock().unwrap().len(), 7);
    }
}

#[test]
fn discovery_withdrawal_suspends_device_proofs_but_keeps_the_link_and_old_id() {
    let dir = fresh();
    let gateway = Gateway::new(vec![
        challenge(),
        session("active"),
        linked(),
        session("ordinary"),
    ]);
    discovery(&gateway);
    let client = prepare(&gateway, &registry(dir.path(), 1), "example");
    enroll(&client);
    assert!(!client.preflight(|| Ok(())).unwrap());
    assert!(client.device_bound());
    let mut old = client.load().unwrap();
    old.expires_at = "2001-01-01T00:00:00Z".into();
    client.store.save(&old).unwrap();
    *gateway.discovery.lock().unwrap() = Some(inventory());
    client.device.as_ref().unwrap().catalog.expire();
    assert!(!client.preflight(|| Ok(())).unwrap());
    assert!(!client.device_bound());
    assert!(client.store.link.as_ref().unwrap().confirmed());
    let requests = gateway.requests.lock().unwrap();
    let ordinary = requests.last().unwrap();
    assert!(ordinary.path.contains(&old.install_id));
    assert!(
        !ordinary
            .headers
            .keys()
            .any(|h| h.starts_with("x-mornye-device"))
    );
    assert_eq!(client.load().unwrap().session_id, "ordinary");
}

#[test]
fn legacy_callers_cannot_use_the_host_route_or_read_pending_credentials() {
    let dir = fresh();
    let gateway = Gateway::new(vec![]);
    let client = prepare(&gateway, &registry(dir.path(), 1), "example");
    let mut config = client.config.clone();
    config.shared_device_verification = false;
    let legacy = client
        .registry
        .session("example", config, client.network.clone())
        .unwrap();
    for path in [
        "/device/migrate",
        "/device//Migrate/?x=1",
        "/device/%6digrate",
        "/device%2Fmigrate",
    ] {
        assert!(send(&legacy, path, "").is_err());
        assert!(send(&client, path, "").is_err());
    }
    let status = client.status().unwrap();
    assert_eq!(status["install_id"], "");
    assert_eq!(status["session_id"], "");
    assert!(gateway.requests.lock().unwrap().is_empty());
}

#[test]
fn script_cannot_inject_grants_or_see_credentials_during_an_upgrade() {
    use crate::{RuntimeLimits, environment::ExtensionEnvironment};
    let dir = fresh();
    let gateway = Gateway::new(vec![]);
    let client = prepare(&gateway, &registry(dir.path(), 1), "example");
    let mut record = client.load().unwrap();
    record.session_id = "legacy-session".into();
    record.session_secret = "private-credential".into();
    record.expires_at = "2099-01-01T00:00:00Z".into();
    client.store.save(&record).unwrap();
    let env = ExtensionEnvironment::with_network(
        dir.path(),
        &STANDARD.encode([1; 32]),
        "1",
        gateway.network.clone(),
    )
    .unwrap();
    let manifest = json!({
        "name":"example","version":"1","description":"Synthetic package","type":["download_provider"],
        "permissions":{"storage":true,"network":["127.0.0.1"]},
        "signedSession":{"namespace":"example","baseUrl":gateway.url,"appVersion":"example@1.0.0",
            "platform":"extension","sharedDeviceVerification":true}
    });
    let vm = env
        .load(
            &manifest.to_string(),
            r#"registerExtension({
            run() {
                return {status: session.status(), grant: session.completeGrant('synthetic'),
                        enrollment: session.signedFetch('POST', '/device/migrate', '{}')};
            }
        });"#,
            RuntimeLimits::default(),
        )
        .unwrap();
    let output = vm.call("run", "[]", None, 5000).unwrap();
    let result: Value = serde_json::from_str(&output).unwrap();
    assert_eq!(result["status"]["authenticated"], true);
    assert_eq!(result["grant"]["success"], false);
    assert_eq!(result["enrollment"]["ok"], false);
    for secret in [
        &record.session_id,
        &record.session_secret,
        &record.install_id,
    ] {
        assert!(!output.contains(secret));
    }
    assert!(gateway.requests.lock().unwrap().is_empty());
    env.shutdown();
}
