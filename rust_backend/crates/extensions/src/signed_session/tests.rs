use super::{
    SignedRegistry, SignedSessionClient,
    catalog::{Catalog, Package, Scope},
    protocol,
};
mod migration;
mod pow;
use crate::environment::PackageSource;
use crate::{auth::AuthRegistry, manifest::SignedSession, storage::StorageMasterKey};
use base64::{
    Engine,
    engine::general_purpose::{STANDARD, URL_SAFE_NO_PAD as B64},
};
use mornye_network::{NetworkOptions, NetworkService};
use ring::signature;
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::{
    collections::BTreeMap,
    io::{BufRead, BufReader, Read, Write},
    net::TcpListener,
    path::Path,
    sync::{
        Arc, Mutex,
        atomic::{AtomicBool, Ordering},
    },
    thread,
    time::{Duration, Instant},
};

fn network() -> (Arc<NetworkService>, Arc<rustls::ServerConfig>) {
    let certificate = rcgen::generate_simple_self_signed(vec!["127.0.0.1".into()]).unwrap();
    #[allow(deprecated)]
    let provider = Arc::new(rustls::crypto::ring::default_provider());
    let config = rustls::ServerConfig::builder_with_provider(provider)
        .with_safe_default_protocol_versions()
        .unwrap()
        .with_no_client_auth()
        .with_single_cert(
            vec![certificate.cert.der().clone()],
            rustls::pki_types::PrivatePkcs8KeyDer::from(certificate.signing_key.serialize_der())
                .into(),
        )
        .unwrap();
    let network = NetworkService::with_options(NetworkOptions {
        extra_root_pem: certificate.cert.pem().into_bytes(),
        doh_upstreams: vec![],
        ..Default::default()
    })
    .unwrap();
    network.set_allow_private_network(true);
    (network, Arc::new(config))
}

struct Request {
    method: String,
    path: String,
    headers: BTreeMap<String, String>,
    body: String,
}
struct Gateway {
    network: Arc<NetworkService>,
    url: String,
    discovery: Arc<Mutex<Option<Value>>>,
    requests: Arc<Mutex<Vec<Request>>>,
    stop: Arc<AtomicBool>,
    worker: Option<thread::JoinHandle<()>>,
}
type Reply = (u16, Value);

impl Gateway {
    fn new(replies: Vec<Reply>) -> Self {
        let (network, config) = network();
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        listener.set_nonblocking(true).unwrap();
        let url = format!("https://{}/v2", listener.local_addr().unwrap());
        let requests = Arc::new(Mutex::new(Vec::new()));
        let seen = requests.clone();
        let discovery = Arc::new(Mutex::new(None::<Value>));
        let catalog = discovery.clone();
        let stop = Arc::new(AtomicBool::new(false));
        let done = stop.clone();
        let worker = thread::spawn(move || {
            let mut responses = replies.into_iter();
            while !done.load(Ordering::Acquire) {
                let Ok((socket, _)) = listener.accept() else {
                    thread::sleep(Duration::from_millis(2));
                    continue;
                };
                socket.set_nonblocking(false).unwrap();
                socket
                    .set_read_timeout(Some(Duration::from_secs(3)))
                    .unwrap();
                let mut stream = BufReader::new(rustls::StreamOwned::new(
                    rustls::ServerConnection::new(config.clone()).unwrap(),
                    socket,
                ));
                let mut line = String::new();
                stream.read_line(&mut line).unwrap();
                let method = line.split_whitespace().next().unwrap().to_owned();
                let path = line.split_whitespace().nth(1).unwrap().to_owned();
                let mut headers = BTreeMap::new();
                loop {
                    line.clear();
                    assert!(stream.read_line(&mut line).unwrap() > 0);
                    if line.trim().is_empty() {
                        break;
                    }
                    let (key, val) = line.split_once(':').unwrap();
                    headers.insert(key.to_ascii_lowercase(), val.trim().to_string());
                }
                let size = headers
                    .get("content-length")
                    .map_or(0, |n| n.parse().unwrap());
                let mut body = vec![0; size];
                stream.read_exact(&mut body).unwrap();
                let predefined = if path == "/.well-known/mornye-device-catalog.json" {
                    catalog.lock().unwrap().clone().map(|value| (200, value))
                } else {
                    None
                };
                seen.lock().unwrap().push(Request {
                    method,
                    path,
                    headers,
                    body: String::from_utf8(body).unwrap(),
                });
                let Some((status, mut data)) = predefined.or_else(|| responses.next()) else {
                    break;
                };
                if status == 0 {
                    continue;
                }
                let delay = Duration::from_millis(
                    data.as_object_mut()
                        .and_then(|fields| fields.remove("delay_ms"))
                        .and_then(|delay| delay.as_u64())
                        .unwrap_or_default(),
                );
                let started = Instant::now();
                while started.elapsed() < delay && !done.load(Ordering::Acquire) {
                    thread::sleep(Duration::from_millis(5));
                }
                let extra = if status == 302 {
                    "Location: /unexpected\r\n".to_owned()
                } else {
                    data.as_object_mut()
                        .and_then(|fields| fields.remove("fixture_headers"))
                        .and_then(|headers| headers.as_str().map(str::to_owned))
                        .unwrap_or_default()
                };
                let body = data.to_string();
                let length = body.len();
                let _ = write!(
                    stream.get_mut(),
                    "HTTP/1.1 {status} Fixture\r\n{extra}Content-Length: {}\r\nConnection: close\r\n\r\n{body}",
                    length
                );
            }
        });
        Self {
            url,
            network,
            discovery,
            requests,
            stop,
            worker: Some(worker),
        }
    }

    fn catalog(&self) -> (Catalog, Arc<mornye_network::NetworkSession>) {
        (
            Catalog::new(Scope::parse(&self.url, "example").unwrap()),
            self.network.native_session(Duration::from_secs(3)),
        )
    }

    fn client(&self, registry: &Arc<SignedRegistry>, id: &str) -> Arc<SignedSessionClient> {
        self.configured_client(registry, id, false)
    }

    fn configured_client(
        &self,
        registry: &Arc<SignedRegistry>,
        id: &str,
        proof_of_work: bool,
    ) -> Arc<SignedSessionClient> {
        let mut config = SignedSession {
            namespace: "example".into(),
            base_url: self.url.clone(),
            app_version: format!("{id}@1.0.0"),
            platform: "extension".into(),
            shared_device_verification: true,
            proof_of_work,
            ..Default::default()
        };
        config.endpoints.tickets = "/tickets".into();
        config.endpoints.refresh = "/session/refresh".into();
        let client = registry
            .session_for_source(
                id,
                config,
                self.network.native_session(Duration::from_secs(3)),
                "1",
                PackageSource {
                    manifest: "manifest",
                    script: "script",
                    archive_sha256: Some(&hash("archive")),
                },
            )
            .unwrap();
        if let Some(device) = &client.device {
            device.catalog.seed(
                [
                    "example",
                    "other",
                    "example.a",
                    "example.b",
                    "example.c",
                    "example.d",
                    "example.e",
                    "example.f",
                ]
                .into_iter()
                .map(fixture_package)
                .collect(),
            );
        }
        client
    }
}

impl Drop for Gateway {
    fn drop(&mut self) {
        self.stop.store(true, Ordering::Release);
        let result = self.worker.take().unwrap().join();
        if !thread::panicking() {
            result.unwrap();
        }
    }
}

fn registry(root: &Path, key: u8) -> Arc<SignedRegistry> {
    let master = Arc::new(StorageMasterKey::from_base64(&STANDARD.encode([key; 32])).unwrap());
    let auth = Arc::new(AuthRegistry::persistent(root, &master));
    SignedRegistry::with_host(root, auth, Some(master), Arc::default())
}

fn hash(bytes: impl AsRef<[u8]>) -> String {
    mornye_core::lower_hex(&Sha256::digest(bytes))
}

fn fixture_package(id: &str) -> Package {
    Package::from_source(
        id,
        "1",
        PackageSource {
            manifest: "manifest",
            script: "script",
            archive_sha256: Some(&hash("archive")),
        },
    )
}

fn inventory() -> Value {
    json!({"version":1, "scopes":[{"basePath":"/v2","namespace":"example","packages":[{
        "id":"example", "version":"1", "sha256":hash("archive"),
        "manifestSha256":hash("manifest"),"scriptSha256":hash("script")
    }]}]})
}

#[test]
fn https_catalog_coalesces_loads_and_rechecks_authorization_after_expiry() {
    let server = Gateway::new(vec![
        (200, inventory()),
        (200, json!({"version":1,"scopes":[]})),
    ]);
    let (catalog, network) = server.catalog();
    let package = fixture_package("example");
    let restricted = server.network.session(
        mornye_network::policy::NetworkPermissions::default(),
        Duration::from_secs(3),
    );
    assert!(
        catalog
            .authorize(&restricted, &package, &|| Ok(()))
            .is_err()
    );
    assert!(server.requests.lock().unwrap().is_empty());
    thread::scope(|scope| {
        for _ in 0..8 {
            scope.spawn(|| catalog.authorize(&network, &package, &|| Ok(())).unwrap());
        }
    });
    assert_eq!(server.requests.lock().unwrap().len(), 1);
    assert!(
        catalog
            .authorize(&restricted, &package, &|| Ok(()))
            .is_err()
    );
    for (id, version, manifest, script, archive) in [
        ("other", "1", "manifest", "script", "archive"),
        ("example", "2", "manifest", "script", "archive"),
        ("example", "1", "modified", "script", "archive"),
        ("example", "1", "manifest", "modified", "archive"),
        ("example", "1", "manifest", "script", "repacked"),
    ] {
        let other = Package::from_source(
            id,
            version,
            PackageSource {
                manifest,
                script,
                archive_sha256: Some(&hash(archive)),
            },
        );
        assert!(catalog.authorize(&network, &other, &|| Ok(())).is_err());
    }
    catalog.expire();
    assert!(catalog.authorize(&network, &package, &|| Ok(())).is_err());
    let requests = server.requests.lock().unwrap();
    assert_eq!(requests.len(), 2);
    for request in requests.iter() {
        assert_eq!(request.path, "/.well-known/mornye-device-catalog.json");
        assert!(request.body.is_empty());
        assert!(
            !request
                .headers
                .keys()
                .any(|key| key.starts_with("x-") || key == "cookie" || key == "authorization")
        );
    }
}

#[test]
fn catalog_rejects_redirects_malformed_responses_and_temporary_failures_without_a_retry_storm() {
    let package = fixture_package("example");
    let mut malformed = inventory();
    malformed["scopes"][0]["packages"][0]["sha256"] = "invalid".into();
    let mut wrong_namespace = inventory();
    wrong_namespace["scopes"][0]["namespace"] = "other".into();
    let mut wrong_path = inventory();
    wrong_path["scopes"][0]["basePath"] = "/V2".into();
    let scope = inventory()["scopes"][0].clone();
    for reply in [
        (302, inventory()),
        (503, inventory()),
        (200, malformed),
        (200, wrong_namespace),
        (200, wrong_path),
        (200, json!({"version":1,"scopes":[scope,scope]})),
        (200, json!({"version":1,"packages":scope["packages"]})),
        (200, json!({"version":2,"scopes":[scope]})),
        (200, json!("x".repeat(300_000))),
    ] {
        let server = Gateway::new(vec![reply]);
        server.network.set_network_compatibility_options(true);
        let (catalog, network) = server.catalog();
        catalog.seed(vec![fixture_package("example")]);
        catalog.expire();
        for _ in 0..2 {
            assert!(catalog.authorize(&network, &package, &|| Ok(())).is_err());
        }
        assert_eq!(server.requests.lock().unwrap().len(), 1);
    }
}

#[test]
fn catalog_rejects_insecure_urls_and_does_not_cache_cancellation() {
    let server = Gateway::new(vec![(200, inventory())]);
    let package = fixture_package("example");
    for url in [
        server.url.replace("https:", "http:"),
        server.url.replace("://", "://user@"),
        format!("{}?q=1", server.url),
        format!("{}#foo", server.url),
        format!("{}/../v2", server.url),
        format!("{}/%2e", server.url),
        format!("{}//v2", server.url),
    ] {
        assert!(Scope::parse(&url, "example").is_err());
    }
    let (catalog, network) = server.catalog();
    assert!(
        catalog
            .authorize(&network, &package, &|| Err("cancelled".into()))
            .is_err()
    );
    assert!(server.requests.lock().unwrap().is_empty());
    assert!(catalog.authorize(&network, &package, &|| Ok(())).is_ok());
}

#[test]
fn unsigned_claims_cannot_use_shared_state_or_trigger_a_gateway_operation() {
    let dir = fresh();
    let gateway = Gateway::new(vec![(200, inventory())]);
    let host = registry(dir.path(), 1);
    let mut config = SignedSession {
        namespace: "example".into(),
        base_url: gateway.url.clone(),
        app_version: "example@1".into(),
        platform: "extension".into(),
        shared_device_verification: true,
        ..Default::default()
    };
    let client = host
        .session_for_source(
            "example",
            config.clone(),
            gateway.network.native_session(Duration::from_secs(3)),
            "1",
            PackageSource {
                manifest: "manifest",
                script: "modified",
                archive_sha256: Some(&hash("archive")),
            },
        )
        .unwrap();
    assert!(client.status().is_err());
    assert!(client.preflight(|| Ok(())).is_err());
    assert!(client.clear().is_err());
    assert!(client.complete_grant("", || Ok(())).is_err());
    assert!(send(&client, "/tickets", "").is_err());
    assert!(client.device_challenge().is_none());
    assert!(!client.store.path().exists());
    let requests = gateway.requests.lock().unwrap();
    assert_eq!(requests.len(), 1);
    assert_eq!(requests[0].path, "/.well-known/mornye-device-catalog.json");
    config.shared_device_verification = false;
    assert!(
        !host
            .session(
                "example",
                config,
                gateway.network.native_session(Duration::from_secs(3))
            )
            .unwrap()
            .device_bound()
    );
}

fn build_fixture(
    root: &Path,
    gateway: &Gateway,
    id: &str,
    version: &str,
    namespace: &str,
    shared: bool,
) -> (std::path::PathBuf, Value) {
    let mut manifest = json!({
        "name":id,"version":version,"description":"Generic test fixture","type":["download_provider"],
        "permissions":{"storage":true,"network":["127.0.0.1"]},
        "signedSession":{"namespace":namespace,"baseUrl":gateway.url,"appVersion":format!("{id}@1"),
            "platform":"extension"}
    });
    if shared {
        manifest["signedSession"]["sharedDeviceVerification"] = true.into();
    }
    let manifest = manifest.to_string();
    let script = format!(
        "registerExtension({{run(){{return session.signedFetch('GET','/item');}}}}); // {version}"
    );
    write_fixture(root, id, version, manifest, script)
}

fn write_fixture(
    root: &Path,
    id: &str,
    version: &str,
    manifest: String,
    script: String,
) -> (std::path::PathBuf, Value) {
    let path = root.join(format!("{id}-{version}.sflx"));
    let mut writer = zip::ZipWriter::new(std::fs::File::create(&path).unwrap());
    for (name, body) in [("manifest.json", &manifest), ("index.js", &script)] {
        writer
            .start_file(name, zip::write::SimpleFileOptions::default())
            .unwrap();
        writer.write_all(body.as_bytes()).unwrap();
    }
    writer.finish().unwrap();
    let entry = json!({"id":id,"version":version,"sha256":hash(std::fs::read(&path).unwrap()),
            "manifestSha256":hash(manifest),"scriptSha256":hash(script)});
    (path, entry)
}

#[test]
fn backend_routes_pending_auth_by_scope_and_legacy_packages_ignore_catalog_outages() {
    use crate::{RuntimeLimits, backend::Backend, environment::ExtensionEnvironment};
    let dir = fresh();
    let sources = tempfile::tempdir().unwrap();
    let gateway = Gateway::new(vec![
        challenge(),
        challenge(),
        (503, json!({})),
        session("legacy"),
        (200, json!({"ok":true})),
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
    let install = |id, ns, shared| {
        let (path, entry) = build_fixture(dir.path(), &gateway, id, "1", ns, shared);
        backend.install(&path).unwrap();
        entry
    };
    let first = install("example.a", "first", true);
    let peer = install("example.b", "first", true);
    let other = install("example.c", "second", true);
    install("example.d", "third", true);
    install("example.old", "third", false);
    *gateway.discovery.lock().unwrap() = Some(json!({"version":1,"scopes":[
        {"basePath":"/v2","namespace":"first","packages":[first, peer]},
        {"basePath":"/v2","namespace":"second","packages":[other]}
    ]}));
    let pending = |id| -> Value {
        serde_json::from_str(&backend.get_extension_pending_auth_json(id).unwrap()).unwrap()
    };
    let owner = pending("example.a");
    assert_eq!(owner["verification_owner"], "example.a");
    assert_eq!(pending("example.b"), owner);
    assert_eq!(pending("example.c")["verification_owner"], "example.c");
    assert_eq!(pending("example.b"), owner);
    *gateway.discovery.lock().unwrap() = None;
    assert!(
        backend
            .get_extension_pending_auth_json("example.d")
            .is_err()
    );
    let legacy: Value = serde_json::from_str(
        &backend
            .call("example.old", "run", "[]", None, 5000)
            .unwrap(),
    )
    .unwrap();
    assert_eq!(legacy["ok"], true);
    let all = gateway.requests.lock().unwrap();
    assert_eq!(all.len(), 7);
    assert_eq!(all[4].path, "/.well-known/mornye-device-catalog.json");
    assert!(all[5].path.starts_with("/v2/bootstrap?"));
    assert!(!all[5].headers.contains_key("x-mornye-device-proof"));
    assert_eq!(all[6].path, "/v2/item");
    drop(all);
    backend.shutdown();
}

#[test]
fn device_catalog_install_upgrade_restart_and_script_replacement() {
    use crate::{RuntimeLimits, environment::ExtensionEnvironment, manager::ExtensionManager};
    let dir = fresh();
    let source_dir = tempfile::tempdir().unwrap();
    let sources = source_dir.path().join("sources");
    let gateway = Gateway::new(vec![
        session("one"),
        (200, json!({"ok":true})),
        (200, json!({"ok":true})),
        (200, json!({"ok":true})),
    ]);
    let id = "example.package";
    let build = |version: &str| build_fixture(dir.path(), &gateway, id, version, "example", true);
    let (v1, first) = build("1");
    let (v2, second) = build("2");
    *gateway.discovery.lock().unwrap() = Some(json!({"version":1,"scopes":[
        {"basePath":"/v2","namespace":"example","packages":[first, second]}
    ]}));
    let open = || {
        let env = ExtensionEnvironment::with_network(
            dir.path(),
            &STANDARD.encode([1; 32]),
            "1",
            gateway.network.clone(),
        )
        .unwrap();
        ExtensionManager::with_environment(&sources, env, RuntimeLimits::default()).unwrap()
    };
    let call = |manager: &ExtensionManager| -> Value {
        serde_json::from_str(&manager.call(id, "run", "[]", None, 5000).unwrap()).unwrap()
    };
    {
        let manager = open();
        manager.install(&v1).unwrap();
        assert!(gateway.requests.lock().unwrap().is_empty());
        assert_eq!(call(&manager)["ok"], true);
        manager.install(&v2).unwrap();
        assert_eq!(call(&manager)["ok"], true);
        manager.shutdown();
    }
    {
        let manager = open();
        manager.load_all().unwrap();
        assert_eq!(call(&manager)["ok"], true);
        manager.shutdown();
    }
    let index = sources.join(id).join("index.js");
    std::fs::OpenOptions::new()
        .append(true)
        .open(index)
        .unwrap()
        .write_all(b"\n// changed")
        .unwrap();
    let manager = open();
    manager.load_all().unwrap();
    let denied = call(&manager);
    assert_eq!(denied["ok"], false);
    assert!(!denied["needsVerification"].as_bool().unwrap_or(false));
    let all = gateway.requests.lock().unwrap();
    assert_eq!(all.len(), 7);
    let requests: Vec<_> = all.iter().filter(|r| r.path.starts_with("/v2/")).collect();
    assert_eq!(requests.len(), 4);
    assert!(requests[0].headers.contains_key("x-mornye-device-proof"));
    assert!(
        requests[1..]
            .iter()
            .all(|request| request.path == "/v2/item")
    );
}

#[test]
fn identity_is_stable_and_never_migrates_existing_profiles() {
    let open = |root: &Path, key: u8| {
        super::device::Device::open(
            root,
            &StorageMasterKey::from_base64(&STANDARD.encode([key; 32])).unwrap(),
            Scope::parse("https://example.test/v2", "example").unwrap(),
        )
    };
    let dir = tempfile::tempdir().unwrap();
    assert!(open(dir.path(), 1).unwrap().is_none());
    let dir = fresh();
    let id = || open(dir.path(), 1).unwrap().unwrap().install_id.clone();
    assert_eq!(id(), id());
    assert!(open(dir.path(), 2).is_err());
    assert_ne!(id(), open(fresh().path(), 2).unwrap().unwrap().install_id);
    std::fs::write(dir.path().join(".v2-device.enc"), [1, 2, 3]).unwrap();
    assert!(open(dir.path(), 1).is_err());
}

#[test]
fn shared_challenge_and_isolated_sessions_survive_restart() {
    let dir = fresh();
    let receipt = format!("1800000000000.sess_{}.{}", "a".repeat(20), "b".repeat(43));
    let mut exchange = session("first");
    exchange.1["device_receipt"] = receipt.clone().into();
    let mut replies = vec![challenge(), exchange];
    replies.extend(vec![(200, json!({"ok":true})); 3]);
    let peers = [
        "example.b",
        "example.c",
        "example.d",
        "example.e",
        "example.f",
    ];
    replies.extend(peers.map(session));
    let gateway = Gateway::new(replies);
    let host = registry(dir.path(), 1);
    let first = gateway.client(&host, "example.a");
    assert!(first.preflight(|| Ok(())).unwrap());
    thread::scope(|scope| {
        for peer in peers {
            let client = gateway.client(&host, peer);
            scope.spawn(move || assert!(client.preflight(|| Ok(())).unwrap()));
        }
    });
    assert_eq!(gateway.requests.lock().unwrap().len(), 1);
    assert_eq!(first.device_challenge().unwrap().extension_id, "example.a");
    host.auth.shutdown();
    host.shutdown();
    drop(first);
    drop(host);
    let host = registry(dir.path(), 1);
    let first = gateway.client(&host, "example.a");
    let grant = format!("gr_{}", "g".repeat(24));
    assert!(
        gateway
            .client(&host, peers[0])
            .complete_grant(&grant, || Ok(()))
            .is_err()
    );
    for _ in 0..2 {
        first.complete_grant(&grant, || Ok(())).unwrap();
    }
    for i in 0..3 {
        assert_eq!(
            send(&first, &format!("/media/{i}"), "").unwrap()["ok"],
            true
        );
    }
    let id = first.load().unwrap().install_id.clone();
    assert!(first.device_challenge().is_none());
    drop(first);
    drop(host);
    let host = registry(dir.path(), 1);
    for peer in peers {
        let client = gateway.client(&host, peer);
        assert!(!client.preflight(|| Ok(())).unwrap());
        let record = client.load().unwrap();
        assert_eq!(record.session_id, peer);
        assert_eq!(record.install_id, id);
        assert_eq!(client.status().unwrap()["install_id"], "");
        assert!(
            !String::from_utf8_lossy(&std::fs::read(client.store.path()).unwrap())
                .contains("fixture-")
        );
    }
    assert_eq!(
        gateway
            .client(&host, "example.a")
            .load()
            .unwrap()
            .session_id,
        "first"
    );
    let requests = gateway.requests.lock().unwrap();
    assert_eq!(requests.len(), 5 + peers.len());
    let key = B64
        .decode(&requests[0].headers["x-mornye-device-key"])
        .unwrap();
    let verifier = signature::UnparsedPublicKey::new(&signature::ED25519, key);
    for (i, req) in requests.iter().enumerate() {
        if i == 1 {
            assert_eq!(req.path, "/v2/session/exchange");
            let data: Value = serde_json::from_str(&req.body).unwrap();
            let message =
                format!("MORNYE-V2-DEVICE-V1\nexchange\nexample.a@1.0.0\n{id}\nextension\n{grant}");
            verifier
                .verify(
                    message.as_bytes(),
                    &B64.decode(data["device_proof"].as_str().unwrap()).unwrap(),
                )
                .unwrap();
        } else if (2..5).contains(&i) {
            assert!(!req.headers.contains_key("x-mornye-device-receipt"));
            assert_eq!(req.headers["x-sig-session"], "first");
        } else {
            let app = if i == 0 { "example.a" } else { peers[i - 5] };
            let h = &req.headers;
            let proof = if i == 0 { "" } else { &receipt };
            assert_eq!(
                h.get("x-mornye-device-receipt").map_or("", String::as_str),
                proof
            );
            let message = format!(
                "MORNYE-V2-DEVICE-V1\nbootstrap\n{app}@1.0.0\n{id}\nextension\n{}\n{}\n{proof}",
                h["x-mornye-device-time"], h["x-mornye-device-nonce"]
            );
            verifier
                .verify(
                    message.as_bytes(),
                    &B64.decode(&h["x-mornye-device-proof"]).unwrap(),
                )
                .unwrap();
        }
    }
}

#[test]
fn busy_keeps_ticket_and_only_explicit_refusal_allows_one_replacement() {
    let dir = fresh();
    let invalid = (403, json!({"code":"TICKET_INVALID","retryable":true}));
    let gateway = Gateway::new(vec![
        session("one"),
        (200, json!({"ticket_id":"a"})),
        (429, json!({"code":"V2_BUSY"})),
        invalid.clone(),
        (200, json!({"ticket_id":"b"})),
        invalid,
    ]);
    let client = gateway.client(&registry(dir.path(), 1), "example");
    let handle = issue(&client);
    assert_ne!(handle, "a");
    assert_eq!(send(&client, "/media", &handle).unwrap()["status"], 403);
    assert!(send(&client, "/media", &handle).is_err());
    assert_eq!(client.status().unwrap()["authenticated"], true);
    let requests = gateway.requests.lock().unwrap();
    assert_eq!(requests.len(), 6);
    assert_eq!(requests[1].body, requests[4].body);
    assert_eq!(requests[2].headers["x-sig-ticket"], "a");
    assert_eq!(requests[3].headers["x-sig-ticket"], "a");
    assert_ne!(
        requests[2].headers["x-sig-nonce"],
        requests[3].headers["x-sig-nonce"]
    );
    assert_eq!(requests[5].headers["x-sig-ticket"], "b");
}

#[test]
fn server_controls_checkpoints() {
    // Use synthetic sequences only. The gateway decides when to challenge.
    for count in [0, 2, 5] {
        let mut replies = vec![session("one")];
        replies.extend(vec![(200, json!({})); count]);
        replies.push((
            428,
            json!({"origin":"gateway","code":"VERIFY_REQUIRED","action":"verify"}),
        ));
        replies.push(challenge());
        let dir = fresh();
        let gateway = Gateway::new(replies);
        let host = registry(dir.path(), 1);
        let client = gateway.client(&host, "example");
        for _ in 0..count {
            assert_eq!(send(&client, "/tickets", "").unwrap()["ok"], true);
        }
        let rejected = send(&client, "/tickets", "").unwrap();
        assert_eq!(rejected["needsVerification"], true);
        assert!(rejected.get("auth_url").is_none());
        assert!(client.preflight(|| Ok(())).unwrap());
        assert_eq!(gateway.requests.lock().unwrap().len(), count + 3);
    }
}

#[test]
fn preserve_session_on_upstream_clock_quota_redirect_and_disconnect() {
    let dir = fresh();
    let gateway = Gateway::new(vec![
        session("one"),
        (
            502,
            json!({"origin":"provider","code":"PROVIDER_AUTH_FAILED"}),
        ),
        (403, json!({"code":"CLOCK_SKEW"})),
        (429, json!({"code":"V2_BUSY","retryable":false})),
        (429, json!({"code":"QUOTA_EXCEEDED","retry_mode":"none"})),
        (302, json!({})),
        (0, json!({})),
    ]);
    let host = registry(dir.path(), 1);
    let client = gateway.client(&host, "example");
    assert_eq!(send(&client, "/media", "").unwrap()["status"], 502);
    assert_eq!(send(&client, "/media", "").unwrap_err(), "CLOCK_SKEW");
    for _ in 0..2 {
        assert_eq!(send(&client, "/media", "").unwrap()["status"], 429);
    }
    assert_eq!(
        send(&client, "/media", "").unwrap_err(),
        "signed request redirect blocked"
    );
    assert!(send(&client, "/media", "").is_err());
    assert!(send(&client, "/session/exchange", "").is_err());
    assert!(send(&client, "https://other.invalid", "").is_err());
    assert_eq!(gateway.requests.lock().unwrap().len(), 7);
    assert!(client.device_challenge().is_none());
    assert!(client.load().unwrap().usable(host.auth.now()));
}

#[test]
fn retry_decisions_fail_closed() {
    for mode in ["none", "unknown"] {
        let contract = protocol::ErrorContract::parse(
            json!({"code":"V2_BUSY","retryable":true,"retry_mode":mode})
                .to_string()
                .as_bytes(),
        );
        assert!(!contract.busy(429));
        let ticket = protocol::ErrorContract::parse(
            json!({"code":"TICKET_INVALID","retryable":true,"retry_mode":mode})
                .to_string()
                .as_bytes(),
        );
        assert!(!ticket.replace_ticket(403));
    }
}

#[test]
fn gateway_keys_receipts_and_pending_owners_are_private_to_the_exact_scope() {
    let dir = fresh();
    let one = Gateway::new(vec![challenge()]);
    let two = Gateway::new(vec![session("two")]);
    let host = registry(dir.path(), 1);
    let first = one.client(&host, "example.a");
    let second = two.client(&host, "example.a");
    let device = first.device.as_ref().unwrap();
    let receipt = format!("1500000000000.sess_{}.{}", "e".repeat(20), "g".repeat(43));
    device.complete(Some(&receipt)).unwrap();
    assert!(first.preflight(|| Ok(())).unwrap());
    assert!(first.device_challenge().is_some());
    assert!(second.device_challenge().is_none());
    assert!(!second.preflight(|| Ok(())).unwrap());
    assert_ne!(first.store.path(), second.store.path());
    assert_ne!(
        first.load().unwrap().install_id,
        second.load().unwrap().install_id
    );
    assert_eq!(
        one.requests.lock().unwrap()[0].headers["x-mornye-device-receipt"],
        receipt
    );
    let requests = two.requests.lock().unwrap();
    assert_eq!(requests.len(), 1);
    assert_eq!(requests[0].headers["x-mornye-device-receipt"], "");
    assert_ne!(
        requests[0].headers["x-mornye-device-key"],
        one.requests.lock().unwrap()[0].headers["x-mornye-device-key"]
    );
    let reopened = registry(dir.path(), 1);
    let again = two.client(&reopened, "example.a");
    assert_eq!(again.load().unwrap().session_id, "two");
    assert_eq!(
        again.load().unwrap().install_id,
        second.load().unwrap().install_id
    );
}

#[test]
fn scope_normalizes_the_default_port_but_keeps_path_case_and_namespace() {
    let parse = |base, ns| Scope::parse(base, ns).unwrap();
    let scope = parse("https://example.test/v2", "group");
    assert_eq!(
        scope.key(),
        parse("https://EXAMPLE.test:443/v2", "group").key()
    );
    assert_ne!(scope.key(), parse("https://example.test/V2", "group").key());
    assert_ne!(scope.key(), parse("https://example.test/v2", "other").key());
    assert!(scope.contains("https://example.test/v2/session?x=1"));
    for url in [
        "https://example.test/v20",
        "https://example.test/v2/../other",
        "https://example.test:8443/v2",
        "https://other.test/v2",
        "http://example.test/v2",
    ] {
        assert!(!scope.contains(url));
    }
}

#[test]
fn old_package_keeps_its_session_across_restart_and_opt_in_without_discovery() {
    for marked in [true, false] {
        let dir = if marked {
            fresh()
        } else {
            tempfile::tempdir().unwrap()
        };
        let gateway = Gateway::new(vec![session("old"), (200, json!({"ok":true}))]);
        let network = gateway.network.native_session(Duration::from_secs(3));
        let id = "example";
        let config: SignedSession = serde_json::from_value(json!({
            "namespace":"example", "baseUrl":gateway.url, "appVersion":"example@1.0.0",
            "platform":"extension"
        }))
        .unwrap();
        assert!(!protocol::requests_device(&config));
        let original = {
            let host = registry(dir.path(), 1);
            let old = host.session(id, config.clone(), network.clone()).unwrap();
            assert!(!old.device_bound());
            assert!(!old.preflight(|| Ok(())).unwrap());
            old.load().unwrap().install_id.clone()
        };
        let host = registry(dir.path(), 1);
        let reopened = host.session(id, config, network).unwrap();
        assert!(!reopened.preflight(|| Ok(())).unwrap());
        let updated = gateway.client(&host, id);
        assert!(!updated.device_bound());
        assert_eq!(updated.load().unwrap().install_id, original);
        assert_eq!(updated.load().unwrap().session_id, "old");
        assert_eq!(send(&updated, "/media", "").unwrap()["ok"], true);
        let requests = gateway.requests.lock().unwrap();
        assert_eq!(requests.len(), 2);
        assert!(requests[0].path.starts_with("/v2/bootstrap?"));
        assert_eq!(requests[1].path, "/v2/media");
        for req in requests.iter() {
            assert!(
                !req.headers
                    .keys()
                    .any(|k| k.starts_with("x-mornye-device-"))
            );
        }
    }
}

#[test]
fn changing_to_an_approved_package_preserves_an_older_scope() {
    let dir = fresh();
    let gateway = Gateway::new(vec![]);
    let host = registry(dir.path(), 1);
    let client = gateway.client(&host, "example");
    let mut legacy_config = client.config.clone();
    legacy_config.shared_device_verification = false;
    let legacy = host
        .session("example", legacy_config, client.network.clone())
        .unwrap();
    let previous = legacy.load().unwrap();
    let updated = gateway.client(&host, "example");
    assert!(!updated.device_bound());
    assert_eq!(updated.load().unwrap().install_id, previous.install_id);
    assert_ne!(
        updated.load().unwrap().install_id,
        client.device.as_ref().unwrap().install_id
    );
}

#[test]
fn expired_receipt_and_unauthorized_gateway_decisions_do_not_loop() {
    let dir = fresh();
    let gateway = Gateway::new(vec![
        session("old"),
        (
            401,
            json!({"origin":"gateway","code":"SESSION_INVALID","action":"bootstrap_session"}),
        ),
        session("recovered"),
        (200, json!({})),
        challenge(),
    ]);
    let host = registry(dir.path(), 1);
    let device = gateway.client(&host, "example").device.clone().unwrap();
    assert!(device.complete(Some("invalid")).is_err());
    let proof = format!("1500000000000.sess_{}.{}", "e".repeat(20), "g".repeat(43));
    device.complete(Some(&proof)).unwrap();
    let client = gateway.client(&host, "example");
    assert_eq!(send(&client, "/tickets", "").unwrap()["ok"], true);
    assert_eq!(client.load().unwrap().session_id, "recovered");
    assert!(gateway.client(&host, "other").preflight(|| Ok(())).unwrap());
    assert_eq!(client.device_challenge().unwrap().extension_id, "other");
    let calls = gateway.requests.lock().unwrap();
    assert_eq!(calls.len(), 5);
    assert_eq!(calls[4].headers["x-mornye-device-receipt"], proof);
}

#[test]
fn refresh_failure_preserves_the_active_session_and_success_only_updates_its_owner() {
    let dir = fresh();
    let gateway = Gateway::new(vec![
        session("first"),
        session("second"),
        (503, json!({})),
        session("renewed"),
    ]);
    let host = registry(dir.path(), 1);
    let a = gateway.client(&host, "example.a");
    let b = gateway.client(&host, "example.b");
    assert!(!a.preflight(|| Ok(())).unwrap());
    assert!(!b.preflight(|| Ok(())).unwrap());
    let mut current = a.load().unwrap();
    current.expires_at = (time::OffsetDateTime::now_utc() + time::Duration::minutes(40))
        .format(&time::format_description::well_known::Rfc3339)
        .unwrap();
    a.store.save(&current).unwrap();
    assert!(a.refresh(&|| Ok(())).is_err());
    assert!(current.same_session(&a.load().unwrap()));
    a.refresh(&|| Ok(())).unwrap();
    assert_eq!(a.load().unwrap().session_id, "renewed");
    a.clear().unwrap();
    assert_eq!(b.load().unwrap().session_id, "second");
    assert!(a.device_challenge().is_none());
}

#[test]
fn cancelling_a_device_waiter_and_a_busy_request_releases_both_slots() {
    let dir = fresh();
    let gateway = Gateway::new(vec![
        session("one"),
        (429, json!({"code":"V2_BUSY","retry_after":8})),
        (200, json!({})),
    ]);
    let host = registry(dir.path(), 1);
    let device = gateway.client(&host, "example").device.clone().unwrap();
    let lock = device.acquire(&|| Ok(())).unwrap();
    let start = Instant::now();
    let check = || {
        if start.elapsed() > Duration::from_millis(30) {
            Err("cancelled".into())
        } else {
            Ok(())
        }
    };
    assert!(device.acquire(&check).is_err());
    drop(lock);
    let client = gateway.client(&host, "example");
    client.preflight(|| Ok(())).unwrap();
    let start = Instant::now();
    let result = client.signed_fetch("POST", "/tickets", "", &BTreeMap::new(), || {
        if start.elapsed() > Duration::from_millis(100) {
            Err("cancelled".into())
        } else {
            Ok(())
        }
    });
    assert!(result.is_err());
    assert!(start.elapsed() < Duration::from_secs(1));
    assert_eq!(send(&client, "/tickets", "").unwrap()["ok"], true);
    assert_eq!(gateway.requests.lock().unwrap().len(), 3);
}

#[test]
fn a_cancelled_owner_hands_its_bootstrap_to_a_waiting_operation() {
    let dir = fresh();
    let gateway = Gateway::new(vec![
        (429, json!({"code":"V2_BUSY","retry_after":8})),
        session("one"),
    ]);
    let host = registry(dir.path(), 1);
    let mut config = gateway.client(&host, "example").config.clone();
    config.shared_device_verification = false;
    let client = host
        .session(
            "single",
            config,
            gateway.network.native_session(Duration::from_secs(3)),
        )
        .unwrap();
    let cancelled = Arc::new(AtomicBool::new(false));
    let owner = {
        let (client, cancelled) = (client.clone(), cancelled.clone());
        thread::spawn(move || {
            client.preflight(move || {
                if cancelled.load(Ordering::Acquire) {
                    Err("download cancelled".into())
                } else {
                    Ok(())
                }
            })
        })
    };
    let started = Instant::now();
    while gateway.requests.lock().unwrap().is_empty() {
        assert!(started.elapsed() < Duration::from_secs(3));
        thread::sleep(Duration::from_millis(5));
    }
    let waiter = {
        let client = client.clone();
        thread::spawn(move || client.preflight(|| Ok(())))
    };
    thread::sleep(Duration::from_millis(100));
    cancelled.store(true, Ordering::Release);
    assert!(owner.join().unwrap().is_err());
    assert!(!waiter.join().unwrap().unwrap());
    assert_eq!(client.load().unwrap().session_id, "one");
}

#[test]
fn bootstrap_retry_signs_again_and_remembers_provider_specific_refresh() {
    let dir = fresh();
    let mut issued = session("one");
    issued.1["refresh_after"] = "2098-12-01T00:00:00Z".into();
    issued.1["capabilities"] = json!(["example.read"]);
    let gateway = Gateway::new(vec![
        (429, json!({"code":"V2_BUSY","retry_after":1})),
        issued,
    ]);
    let host = registry(dir.path(), 1);
    let client = gateway.client(&host, "example");
    let started = Instant::now();
    assert!(!client.preflight(|| Ok(())).unwrap());
    assert!(started.elapsed() >= Duration::from_secs(1));
    let record = client.load().unwrap();
    assert_eq!(record.capabilities, ["example.read"]);
    assert!(!record.refresh_due(&client.config, host.auth.now()));
    let requests = gateway.requests.lock().unwrap();
    assert_eq!(requests.len(), 2);
    assert_ne!(
        requests[0].headers["x-mornye-device-nonce"],
        requests[1].headers["x-mornye-device-nonce"]
    );
}

#[test]
fn failed_bootstrap_and_invalid_receipt_do_not_authorize_a_session() {
    for invalid in [
        json!({"device_verification":1}),
        json!({"session_id":"incomplete","expires_at":"2099-01-01T00:00:00Z"}),
        json!({"session_id":"test","session_secret":"fixture","expires_at":"2099-01-01T00:00:00Z","device_receipt":"invalid"}),
    ] {
        let dir = fresh();
        let gateway = Gateway::new(vec![(200, invalid), challenge()]);
        let host = registry(dir.path(), 1);
        let client = gateway.client(&host, "example");
        assert!(client.preflight(|| Ok(())).is_err());
        assert_eq!(client.status().unwrap()["authenticated"], false);
        assert!(client.device_challenge().is_none());
        assert!(client.preflight(|| Ok(())).unwrap());
        assert_eq!(gateway.requests.lock().unwrap().len(), 2);
    }
}

#[test]
fn three_operations_survive_twelve_capacity_refusals_with_only_three_tickets() {
    let mut replies = vec![session("example")];
    for i in 0..3 {
        replies.push((200, json!({"ticket_id":format!("t{i}")})));
        replies.extend(vec![(429, json!({"code":"V2_BUSY","origin":"gateway"})); 4]);
        replies.push((200, json!({"ok":true})));
    }
    let dir = fresh();
    let gateway = Gateway::new(replies);
    let host = registry(dir.path(), 1);
    let client = gateway.client(&host, "example");
    for _ in 0..3 {
        let handle = issue(&client);
        assert_eq!(send(&client, "/media", &handle).unwrap()["ok"], true);
    }
    let requests = gateway.requests.lock().unwrap();
    assert_eq!(requests.len(), 19);
    for (i, chunk) in requests[1..].as_chunks::<6>().0.iter().enumerate() {
        assert_eq!(chunk[0].path, "/v2/tickets");
        for req in &chunk[1..] {
            assert_eq!(req.headers["x-sig-ticket"], format!("t{i}"));
            assert_eq!(req.path, "/v2/media");
            assert_eq!(req.body, chunk[1].body);
        }
    }
    assert!(client.device_challenge().is_none());
}

fn issue(client: &Arc<SignedSessionClient>) -> String {
    let result = send(client, "/tickets", "").unwrap();
    let body: Value = serde_json::from_str(result["body"].as_str().unwrap()).unwrap();
    body["ticket_id"].as_str().unwrap().to_owned()
}

fn fresh() -> tempfile::TempDir {
    let dir = tempfile::tempdir().unwrap();
    std::fs::write(dir.path().join(".v2-device-install"), []).unwrap();
    dir
}

fn session(name: &str) -> Reply {
    (
        200,
        json!({"session_id":name,"session_secret":format!("fixture-{name}"),"expires_at":"2099-01-01T00:00:00Z"}),
    )
}

fn challenge() -> Reply {
    (
        200,
        json!({"device_verification":1,"challenge_id":"sample"}),
    )
}

fn send(client: &Arc<SignedSessionClient>, path: &str, ticket: &str) -> Result<Value, String> {
    let mut headers = BTreeMap::new();
    if !ticket.is_empty() {
        headers.insert("X-Sig-Ticket".into(), ticket.into());
    }
    client.signed_fetch("POST", path, r#"{"id":"sample"}"#, &headers, || Ok(()))
}

#[test]
fn slow_signed_requests_use_their_own_timeout_and_can_be_cancelled() {
    thread::scope(|scope| {
        for millis in [5000, 10000, 15000, 200, 300] {
            scope.spawn(move || {
                let dir = fresh();
                let gateway = Gateway::new(vec![session("one"), (200, json!({"delay_ms":millis}))]);
                let client = gateway.client(&registry(dir.path(), 1), "example");
                assert!(!client.preflight(|| Ok(())).unwrap());
                let start = Instant::now();
                let timeout = if millis == 200 {
                    Duration::from_millis(50)
                } else {
                    Duration::from_secs(40)
                };
                let result = client.signed_fetch_with_timeout(
                    "POST",
                    "/media",
                    "",
                    &BTreeMap::new(),
                    Some(timeout),
                    None,
                    || {
                        if millis == 300 && start.elapsed() > Duration::from_millis(50) {
                            Err("cancelled".into())
                        } else {
                            Ok(())
                        }
                    },
                );
                assert_eq!(result.is_ok(), millis >= 5000, "delay {millis}");
                assert_eq!(gateway.requests.lock().unwrap().len(), 2);
            });
        }
    });
}
