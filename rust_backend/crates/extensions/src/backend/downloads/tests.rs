use super::*;
use crate::environment::ExtensionEnvironment;
use crate::{
    RuntimeLimits,
    backend::{LyricsRequest, MetadataOptions},
};
use mornye_network::{NetworkOptions, NetworkService};
use std::io::{Read, Write};
use std::net::TcpListener;
use std::sync::atomic::{AtomicBool, Ordering};
use std::thread;

const RECORDING: &str = r#"{"recordings":[{"tags":[{"name":"rock","count":1}],"releases":[{"title":"Album","artist-credit":[{"name":"Album Artist"}]}]}]}"#;
const CATALOG: &str = r#"{"id":7,"album":{"id":9},"genres":{"data":[{"name":"Jazz"}]},"label":"Label","copyright":"Copyright"}"#;

#[test]
fn rate_limit_detection_ignores_digits_in_ids() {
    for message in ["HTTP 429", "status 429: slow down", "429 for request"] {
        assert_eq!(native_error_response(message)["error_type"], "rate_limit");
    }
    for message in [
        "Track 1429: not found",
        "File a429; not found",
        "status 4290: not found",
    ] {
        assert_eq!(native_error_response(message)["error_type"], "not_found");
    }
}

#[test]
fn ticketed_transport_errors_stop_replanning_but_catalog_misses_allow_fallback() {
    let mut manifest = ExtensionManifest::default();
    assert!(!stop_resolution(&manifest, "network"));
    let mut session = crate::manifest::SignedSession::default();
    session.endpoints.tickets = "/tickets".into();
    manifest.signed_session = Some(session);
    for kind in [
        "network",
        "timeout",
        "server_busy",
        "clock_skew",
        "rate_limited",
    ] {
        assert!(stop_resolution(&manifest, kind));
    }
    for kind in ["not_found", "quality_unavailable"] {
        assert!(!stop_resolution(&manifest, kind));
    }
}

#[test]
fn excluded_download_tags_override_provider_and_request_fields() {
    let request = DownloadRequest::parse(r#"{"track_name":"Song","genre":"Rock","comment":"old","excluded_download_tags":["genre","comment","title"]}"#).unwrap();
    let tags = download_metadata_fields(
        &request,
        &json!({"genre":"Jazz","comment":"new","composer":"Writer"}),
    );
    assert_eq!(tags["GENRE"], "");
    assert_eq!(tags["COMMENT"], "");
    assert_eq!(tags["TITLE"], "Song");
    assert_eq!(tags["COMPOSER"], "Writer");
}

#[test]
fn contributor_annotations_allow_verified_cross_catalog_durations() {
    let request = DownloadRequest {
        track_name: "Signal (with Guest Artist)".into(),
        artist_name: "Lead Artist".into(),
        isrc: "USAAA2600001".into(),
        duration_ms: 200_000,
        ..Default::default()
    };
    let mut result = json!({"title":"Signal","artist":"Lead Artist", "isrc":"USAAA2600001", "duration_ms":220_000});
    assert!(matches_track(&request, &result, false));
    result["duration_ms"] = 30_000.into();
    assert!(!matches_track(&request, &result, false));
    result["duration_ms"] = 220_000.into();
    result["title"] = "Signal (Live)".into();
    assert!(!matches_track(&request, &result, false));
}

#[test]
fn availability_metadata_preserves_the_catalog_owner() {
    let request = DownloadRequest {
        source: "example.catalog".into(),
        spotify_id: "12345678901".into(),
        track_name: "Signal".into(),
        ..Default::default()
    };
    assert_eq!(host_track(&request)["provider_id"], "example.catalog");
}

#[test]
fn unavailable_catalog_match_reports_the_provider_reason() {
    let directory = tempfile::tempdir().unwrap();
    let sources = directory.path().join("sources");
    let provider = sources.join("example.audio");
    std::fs::create_dir_all(&provider).unwrap();
    std::fs::write(
        provider.join("manifest.json"),
        json!({
            "name":"example.audio", "version":"1", "description":"Generic catalog fixture",
            "type":["download_provider"], "permissions":{"storage":true,"file":true}
        })
        .to_string(),
    )
    .unwrap();
    std::fs::write(
        provider.join("index.js"),
        r#"registerExtension({
        checkAvailability(){return {available:false,reason:'No verified track match found'};},
        download(){throw new Error('unverified track must not download');}
    });"#,
    )
    .unwrap();
    let backend = Backend::new(
        &sources,
        &directory.path().join("data"),
        "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=",
        "1",
        RuntimeLimits::default(),
    )
    .unwrap();
    backend.load_all().unwrap();
    backend.set_enabled("example.audio", true).unwrap();
    backend
        .set_provider_priority("download", vec!["example.audio".into()])
        .unwrap();
    let response = backend.download_by_strategy(&json!({
        "service":"example.audio", "use_extensions":true, "use_fallback":true,
        "output_dir":directory.path().join("output"), "track_name":"Signal", "quality":"best"
    }).to_string(), &|| Ok(())).unwrap();
    let result: Value = serde_json::from_str(&response).unwrap();
    assert_eq!(result["service"], "example.audio");
    assert_eq!(result["error_type"], "not_found");
    assert!(text(&result, "error").contains("No verified track match found"));
    assert!(!text(&result, "error").contains("No extension download providers"));
    // One provider was asked, so the app must not blame every service.
    assert_eq!(result["providers_tried"], 1);
    backend.shutdown();
}

#[test]
fn source_catalog_can_download_as_a_fallback_and_failures_count_distinct_providers() {
    let directory = tempfile::tempdir().unwrap();
    let sources = directory.path().join("sources");
    for name in ["example.first", "example.second"] {
        let provider = sources.join(name);
        std::fs::create_dir_all(&provider).unwrap();
        std::fs::write(
            provider.join("manifest.json"),
            json!({
                "name":name, "version":"1", "description":"Generic catalog fixture",
                "type":["download_provider"], "permissions":{"storage":true,"file":true},
                "skipMetadataEnrichment":true
            })
            .to_string(),
        )
        .unwrap();
        std::fs::write(
            provider.join("index.js"),
            r#"registerExtension({
            enableMatch(){storage.set('available',true);},
            checkAvailability(isrc,title,artist,options){
                if (storage.get('available') && options.track.id === 'source-track') {
                    return {available:true};
                }
                return {available:false,reason:'No verified track match found'};
            },
            download(id,quality,path){
                if (!storage.get('available') || id !== 'source-track') {
                    return {success:false,error_message:'Track not found'};
                }
                path = path.replace(/\\/g, '/');
                file.writeBytes(path,'SUQzZXhhbXBsZSBhdWRpbw==');
                return {success:true,file_path:path,actual_extension:'.mp3'};
            }
        });"#,
        )
        .unwrap();
    }
    let backend = Backend::new(
        &sources,
        &directory.path().join("data"),
        "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=",
        "1",
        RuntimeLimits::default(),
    )
    .unwrap();
    backend.load_all().unwrap();
    backend.set_enabled("example.first", true).unwrap();
    backend.set_enabled("example.second", true).unwrap();
    let output = directory.path().join("output");
    std::fs::create_dir_all(&output).unwrap();
    backend
        .environment()
        .set_allowed_download_directories(std::slice::from_ref(&output))
        .unwrap();
    backend
        .set_provider_priority(
            "download",
            vec!["example.first".into(), "example.second".into()],
        )
        .unwrap();
    let download = |source: &str, fallback: bool| -> Value {
        let response = backend
            .download_by_strategy(
                &json!({
                    "service":"example.first", "source":source, "use_extensions":true, "use_fallback":fallback,
                    "output_dir":output, "track_name":"Signal", "spotify_id":"source-track",
                    "quality":"best"
                })
                .to_string(),
                &|| Ok(()),
            )
            .unwrap();
        serde_json::from_str(&response).unwrap()
    };
    let both = download("example.second", true);
    assert_eq!(both["error_type"], "not_found");
    assert_eq!(both["providers_tried"], 2);
    assert_eq!(both["service"], "example.second");
    backend
        .call("example.second", "enableMatch", "[]", None, 1000)
        .unwrap();
    // With fallback off only the chosen provider is asked.
    let one = download("example.second", false);
    assert_eq!(one["error_type"], "not_found");
    assert_eq!(one["service"], "example.first");
    assert_eq!(one["providers_tried"], 1);
    backend.set_fallback_providers(Some(Vec::new())).unwrap();
    assert_eq!(download("example.second", true)["providers_tried"], 1);
    // A direct attempt followed by a catalog lookup still uses just one provider.
    let retried = download("example.first", false);
    assert_eq!(retried["providers_tried"], 1, "{retried}");
    assert!(!text(&retried, "error").contains("All providers failed"));
    backend
        .set_fallback_providers(Some(vec!["example.second".into()]))
        .unwrap();
    let recovered = download("example.second", true);
    assert_eq!(recovered["success"], true, "{recovered}");
    assert_eq!(recovered["service"], "example.second");
    assert_eq!(
        std::fs::read(text(&recovered, "file_path")).unwrap(),
        b"ID3example audio"
    );
    backend.shutdown();
}

#[test]
fn fallback_uses_all_allowed_download_providers_even_with_incomplete_priority() {
    let directory = tempfile::tempdir().unwrap();
    let sources = directory.path().join("sources");
    let ids = ["example.a", "example.b", "example.c", "example.d"];
    for id in ids {
        let root = sources.join(id);
        std::fs::create_dir_all(&root).unwrap();
        std::fs::write(
            root.join("manifest.json"),
            json!({
                "name":id, "version":"1", "description":"Generic download fixture",
                "type":["download_provider"], "permissions":{"storage":true,"file":true},
                "skipMetadataEnrichment":true
            })
            .to_string(),
        )
        .unwrap();
        std::fs::write(
            root.join("index.js"),
            r#"registerExtension({
                setMode(mode){ storage.set('mode',mode); },
                checkAvailability(){
                    const mode = storage.get('mode');
                    if (mode === 'verify') throw new Error('verification_required');
                    if (mode === 'match' || mode === 'verifyDownload' || mode === 'limited' || mode === 'busy') {
                        return {available:true,track_id:'track'};
                    }
                    return {available:false,reason:'Track not found',skip_fallback:mode === 'stop'};
                },
                download(id,quality,path){
                    if (storage.get('mode') === 'busy') {
                        return {success:false,error_type:'server_busy',error_message:'Server busy',retry_after_seconds:8};
                    }
                    if (storage.get('mode') === 'limited') {
                        return {success:false,error_type:'rate_limit',error_message:'Rate limit',retry_after_seconds:45};
                    }
                    if (storage.get('mode') === 'verifyDownload') {
                        return {success:false,error_type:'verification_required',error_message:'Verify'};
                    }
                    file.writeBytes(path,'SUQzZXhhbXBsZSBhdWRpbw==');
                    return {success:true,file_path:path,actual_extension:'.mp3'};
                }
            });"#,
        )
        .unwrap();
    }
    let backend = Backend::new(
        &sources,
        &directory.path().join("data"),
        "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=",
        "1",
        RuntimeLimits::default(),
    )
    .unwrap();
    backend.load_all().unwrap();
    for id in ids {
        backend.set_enabled(id, true).unwrap();
    }
    let output = directory.path().join("output");
    std::fs::create_dir_all(&output).unwrap();
    backend
        .environment()
        .set_allowed_download_directories(std::slice::from_ref(&output))
        .unwrap();
    let mode = |id: &str, value: &str| {
        backend
            .call(id, "setMode", &json!([value]).to_string(), None, 1000)
            .unwrap();
    };
    let download = |fallback: bool| -> Value {
        let request = json!({
            "service":ids[0], "use_extensions":true, "use_fallback":fallback,
            "track_name":"Signal", "quality":"best", "output_dir":output
        });
        let raw = backend
            .download_by_strategy(&request.to_string(), &|| Ok(()))
            .unwrap();
        serde_json::from_str(&raw).unwrap()
    };

    assert_eq!(download(true)["providers_tried"], 4);
    backend
        .set_provider_priority("download", vec![ids[2].into(), ids[0].into()])
        .unwrap();
    let missing = download(true);
    assert_eq!(missing["providers_tried"], 4);
    assert_eq!(missing["service"], ids[3]);
    assert_eq!(download(false)["providers_tried"], 1);
    // An empty fallback catalog must not hide a failed stream resolution.
    mode(ids[0], "limited");
    let limited = download(true);
    assert_eq!(limited["providers_tried"], 4);
    assert_eq!(limited["service"], ids[0]);
    assert_eq!(limited["error_type"], "rate_limit");
    assert_eq!(limited["retry_after_seconds"], 45);
    mode(ids[0], "busy");
    let busy = download(true);
    assert_eq!(busy["providers_tried"], 1);
    assert_eq!(busy["error_type"], "server_busy");
    assert_eq!(busy["retry_after_seconds"], 8);
    mode(ids[0], "miss");
    backend.set_enabled(ids[3], false).unwrap();
    assert_eq!(download(true)["providers_tried"], 3);
    backend.set_enabled(ids[3], true).unwrap();
    backend
        .set_fallback_providers(Some(vec![ids[1].into()]))
        .unwrap();
    let limited = download(true);
    assert_eq!(limited["providers_tried"], 2);
    assert_eq!(limited["service"], ids[1]);
    backend.set_fallback_providers(None).unwrap();

    mode(ids[2], "stop");
    assert_eq!(download(true)["providers_tried"], 2);
    // Preserve the first challenge when every other provider is unavailable.
    mode(ids[2], "verify");
    mode(ids[1], "verifyDownload");
    let pending = download(true);
    assert_eq!(pending["error_type"], "verification_required", "{pending}");
    assert_eq!(pending["service"], ids[2]);
    assert_eq!(pending["providers_tried"], 4);
    mode(ids[3], "match");
    mode(ids[0], "verify");
    assert_eq!(download(true)["service"], ids[0]);
    mode(ids[0], "miss");
    let recovered = download(true);
    assert_eq!(recovered["success"], true, "{recovered}");
    assert_eq!(recovered["service"], ids[3]);
    backend.shutdown();
}

#[test]
fn download_caller_heartbeat_slows_down_while_the_planner_works() {
    let directory = tempfile::tempdir().unwrap();
    let sources = directory.path().join("sources");
    let provider = sources.join("example.slow");
    std::fs::create_dir_all(&provider).unwrap();
    std::fs::write(
        provider.join("manifest.json"),
        json!({
            "name":"example.slow", "version":"1", "description":"Generic slow fixture",
            "type":["download_provider"]
        })
        .to_string(),
    )
    .unwrap();
    std::fs::write(
        provider.join("index.js"),
        r#"registerExtension({
        checkAvailability(){const end=Date.now()+300;while(Date.now()<end){}
            return {available:false,reason:'No verified track match found'};}
    });"#,
    )
    .unwrap();
    let backend = Backend::new(
        &sources,
        &directory.path().join("data"),
        "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=",
        "1",
        RuntimeLimits::default(),
    )
    .unwrap();
    backend.load_all().unwrap();
    backend.set_enabled("example.slow", true).unwrap();
    backend
        .set_provider_priority("download", vec!["example.slow".into()])
        .unwrap();
    let checks = std::sync::atomic::AtomicUsize::new(0);
    let response = backend
        .download_by_strategy(
            &json!({
                "service":"example.slow", "use_extensions":true, "use_fallback":true,
                "output_dir":directory.path().join("output"), "track_name":"Signal",
                "quality":"best"
            })
            .to_string(),
            &|| {
                checks.fetch_add(1, Ordering::Relaxed);
                Ok(())
            },
        )
        .unwrap();
    let result: Value = serde_json::from_str(&response).unwrap();
    assert_eq!(result["error_type"], "not_found");
    // A 5 ms heartbeat would check about 60 times during the 300 ms call.
    let checks = checks.into_inner();
    assert!(checks <= 20, "{checks} caller checks");
    backend.shutdown();
}

#[test]
fn same_recording_on_another_release_keeps_selected_artwork_and_numbering() {
    let mut request = DownloadRequest {
        album_name: "Album".into(),
        cover_url: "https://example.test/standard.jpg".into(),
        total_tracks: 12,
        ..Default::default()
    };
    let other = json!({"album_name":"Album (Deluxe)", "album":"Album (Deluxe)",
        "isrc":"TEST123", "cover_url":"https://example.test/deluxe.jpg",
        "total_tracks":24, "disc_number":2, "upc":"different-release"});
    for source in [true, false] {
        apply_metadata(&mut request, &other, source);
        assert_eq!(request.isrc, "TEST123");
        assert_eq!(request.cover_url, "https://example.test/standard.jpg");
        assert_eq!(request.disc_number, 0);
    }
    let response = success(
        &request,
        &other,
        "track.flac",
        false,
        &ExtensionManifest::default(),
        &|| Ok(()),
    )
    .unwrap();
    assert_eq!(response["album"], "Album");
    assert_eq!(response["cover_url"], request.cover_url);
    assert_eq!(response["total_tracks"], 12);
    assert_eq!(response["disc_number"], 0);
    assert_eq!(response["upc"], "");
}

#[test]
fn source_enrichment_upgrades_artwork_without_supplemental_artwork_overrides() {
    let mut request = DownloadRequest {
        cover_url: "https://example.test/selected/300.jpg".into(),
        ..Default::default()
    };
    let enriched = json!({"cover_url":"https://example.test/selected/3000.jpg"});
    apply_metadata(&mut request, &enriched, true);
    assert_eq!(request.cover_url, enriched["cover_url"]);
    apply_metadata(&mut request, &json!({"cover_url":""}), true);
    assert_eq!(request.cover_url, enriched["cover_url"]);
    apply_metadata(
        &mut request,
        &json!({"cover_url":"https://example.test/other-release/300.jpg"}),
        false,
    );
    assert_eq!(request.cover_url, enriched["cover_url"]);
    for format in ["flac", "mp3", "opus", "ogg", "m4a"] {
        let response = success(
            &request,
            &json!({"cover_url":"https://example.test/audio-provider/300.jpg"}),
            &format!("track.{format}"),
            false,
            &ExtensionManifest::default(),
            &|| Ok(()),
        )
        .unwrap();
        assert_eq!(response["cover_url"], enriched["cover_url"]);
    }
    request.cover_url.clear();
    apply_metadata(&mut request, &enriched, false);
    assert_eq!(request.cover_url, enriched["cover_url"]);
}

#[test]
fn download_preserves_source_artist_credits_in_response_and_embedded_tags() {
    let manifest = ExtensionManifest {
        name: "audio-provider".into(),
        ..Default::default()
    };
    for (source, provided, expected) in [
        (
            "Lead Artist & Guest Artist",
            "Lead Artist",
            "Lead Artist & Guest Artist",
        ),
        (
            "",
            "Lead Artist & Guest Artist",
            "Lead Artist & Guest Artist",
        ),
        (
            "   ",
            "Lead Artist & Guest Artist",
            "Lead Artist & Guest Artist",
        ),
        (
            "Lead Artist & Guest Artist",
            "",
            "Lead Artist & Guest Artist",
        ),
    ] {
        let request = DownloadRequest {
            track_name: "Track".into(),
            artist_name: source.into(),
            ..Default::default()
        };
        let result = json!({"artist": provided});
        for exists in [false, true] {
            let response = success(&request, &result, "track.flac", exists, &manifest, &|| {
                Ok(())
            })
            .unwrap();
            assert_eq!(response["artist"], expected);
            assert_eq!(
                download_metadata_fields(&request, &response)["ARTIST"],
                expected
            );
        }
    }
}

fn network() -> (Arc<NetworkService>, Arc<rustls::ServerConfig>) {
    let certificate = rcgen::generate_simple_self_signed(vec!["127.0.0.1".into()]).unwrap();
    #[allow(deprecated)]
    let config = rustls::ServerConfig::builder_with_provider(Arc::new(
        rustls::crypto::ring::default_provider(),
    ))
    .with_safe_default_protocol_versions()
    .unwrap()
    .with_no_client_auth()
    .with_single_cert(
        vec![certificate.cert.der().clone()],
        rustls::pki_types::PrivatePkcs8KeyDer::from(certificate.signing_key.serialize_der()).into(),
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

fn server(
    requests: usize,
    body: &'static str,
    config: Arc<rustls::ServerConfig>,
) -> (
    String,
    mpsc::Receiver<()>,
    mpsc::Sender<()>,
    thread::JoinHandle<Vec<String>>,
) {
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    listener.set_nonblocking(true).unwrap();
    let url = format!("https://{}", listener.local_addr().unwrap());
    let (started, ready) = mpsc::channel();
    let (release, released) = mpsc::channel();
    let worker = thread::spawn(move || {
        let deadline = Instant::now() + Duration::from_secs(5);
        let mut paths = Vec::new();
        for index in 0..requests {
            let stream = loop {
                match listener.accept() {
                    Ok((stream, _)) => break stream,
                    Err(error) if error.kind() == std::io::ErrorKind::WouldBlock => {
                        assert!(Instant::now() < deadline, "missing metadata request");
                        thread::sleep(Duration::from_millis(1));
                    }
                    Err(error) => panic!("{error}"),
                }
            };
            stream.set_nonblocking(false).unwrap();
            stream
                .set_read_timeout(Some(Duration::from_secs(2)))
                .unwrap();
            stream
                .set_write_timeout(Some(Duration::from_secs(2)))
                .unwrap();
            let mut stream = rustls::StreamOwned::new(
                rustls::ServerConnection::new(Arc::clone(&config)).unwrap(),
                stream,
            );
            let mut request = [0; 4096];
            let count = stream.read(&mut request).unwrap();
            assert!(count > 0);
            paths.push(
                std::str::from_utf8(&request[..count])
                    .unwrap()
                    .split_whitespace()
                    .nth(1)
                    .unwrap()
                    .to_owned(),
            );
            if index == 0 {
                let _ = started.send(());
                released.recv_timeout(Duration::from_secs(3)).unwrap();
            }
            let _ = write!(
                stream,
                "HTTP/1.1 200 OK\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
                body.len()
            );
        }
        paths
    });
    (url, ready, release, worker)
}

fn backend(
    directory: &Path,
    catalog: String,
    recording: String,
    network: Arc<NetworkService>,
) -> Arc<Backend> {
    let environment = ExtensionEnvironment::with_network(
        &directory.join("data"),
        "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=",
        "1",
        network,
    )
    .unwrap();
    let mut options = MetadataOptions {
        deezer_endpoint: catalog,
        ..Default::default()
    };
    options.musicbrainz.endpoint = recording;
    Arc::new(
        Backend::with_environment(
            &directory.join("sources"),
            environment,
            RuntimeLimits::default(),
            options,
        )
        .unwrap(),
    )
}

#[test]
fn extended_metadata_overlaps_requests_preserves_fields_and_reuses_genre_fallback() {
    for catalog_body in [
        CATALOG,
        r#"{"id":7,"album":{"id":9},"label":"Label","copyright":"Copyright"}"#,
    ] {
        let (network, config) = network();
        let (catalog, catalog_ready, release_catalog, catalog_worker) =
            server(2, catalog_body, Arc::clone(&config));
        let (recording, recording_ready, release_recording, recording_worker) =
            server(1, RECORDING, config);
        let directory = tempfile::tempdir().unwrap();
        let backend = backend(directory.path(), catalog, recording, network);
        let active = Arc::clone(&backend);
        let worker = thread::spawn(move || {
            let mut request = DownloadRequest {
                isrc: "EXAMPLE12345".into(),
                album_name: "Album".into(),
                label: "Existing label".into(),
                ..Default::default()
            };
            active
                .enrich_download_extended(&mut request, &|| Ok(()))
                .unwrap();
            request
        });
        // Neither server replies until both independent requests have started.
        catalog_ready.recv_timeout(Duration::from_secs(2)).unwrap();
        recording_ready
            .recv_timeout(Duration::from_secs(2))
            .unwrap();
        release_catalog.send(()).unwrap();
        release_recording.send(()).unwrap();
        let mut request = worker.join().unwrap();
        assert_eq!(request.album_artist, "Album Artist");
        assert_eq!(request.label, "Existing label");
        assert_eq!(request.copyright, "Copyright");
        assert_eq!(
            request.genre,
            if catalog_body == CATALOG {
                "Jazz"
            } else {
                "Rock"
            }
        );
        assert_eq!(
            catalog_worker.join().unwrap(),
            ["/2.0/track/isrc:EXAMPLE12345", "/2.0/album/9"]
        );
        recording_worker.join().unwrap();
        // Complete input must not query either server, which is now closed.
        backend
            .enrich_download_extended(&mut request, &|| Ok(()))
            .unwrap();
        assert_eq!(request.label, "Existing label");
        backend.shutdown();
    }
}

#[test]
fn extended_metadata_cancellation_joins_both_blocked_requests() {
    for shutdown in [false, true] {
        let (network, config) = network();
        let (catalog, catalog_ready, release_catalog, catalog_worker) =
            server(1, CATALOG, Arc::clone(&config));
        let (recording, recording_ready, release_recording, recording_worker) =
            server(1, RECORDING, config);
        let directory = tempfile::tempdir().unwrap();
        let backend = backend(directory.path(), catalog, recording, network);
        let cancelled = Arc::new(AtomicBool::new(false));
        let stop = Arc::clone(&cancelled);
        let active = Arc::clone(&backend);
        let worker = thread::spawn(move || {
            let mut request = DownloadRequest {
                isrc: "EXAMPLE12345".into(),
                album_name: "Album".into(),
                ..Default::default()
            };
            active.enrich_download_extended(&mut request, &|| {
                active.check()?;
                if stop.load(Ordering::Acquire) {
                    Err("download cancelled".into())
                } else {
                    Ok(())
                }
            })
        });
        catalog_ready.recv_timeout(Duration::from_secs(2)).unwrap();
        recording_ready
            .recv_timeout(Duration::from_secs(2))
            .unwrap();
        if shutdown {
            backend.shutdown();
        } else {
            cancelled.store(true, Ordering::Release);
        }
        let started = Instant::now();
        while !worker.is_finished() {
            assert!(
                started.elapsed() < Duration::from_secs(2),
                "cancel waited for HTTP replies"
            );
            thread::sleep(Duration::from_millis(1));
        }
        let result = worker.join().unwrap();
        if shutdown {
            assert!(result.is_err(), "owner shutdown must cancel metadata");
        } else {
            assert_eq!(result, Err("download cancelled".into()));
        }
        release_catalog.send(()).unwrap();
        release_recording.send(()).unwrap();
        catalog_worker.join().unwrap();
        recording_worker.join().unwrap();
        backend.shutdown();
    }
}

struct GatedServer {
    url: String,
    started: mpsc::Receiver<(String, mpsc::Sender<()>)>,
    stop: Arc<AtomicBool>,
    worker: Option<thread::JoinHandle<Vec<String>>>,
}

impl GatedServer {
    fn new(config: Arc<rustls::ServerConfig>, replies: &[(&str, u16, &str)]) -> Self {
        let replies: std::collections::BTreeMap<_, _> = replies
            .iter()
            .map(|(path, status, body)| (path.to_string(), (*status, body.to_string())))
            .collect();
        let replies = Arc::new(replies);
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        listener.set_nonblocking(true).unwrap();
        let url = format!("https://{}", listener.local_addr().unwrap());
        let stop = Arc::new(AtomicBool::new(false));
        let stopped = stop.clone();
        let (ready, started) = mpsc::channel();
        let worker = thread::spawn(move || {
            let deadline = Instant::now() + Duration::from_secs(8);
            let mut workers = Vec::new();
            while !stopped.load(Ordering::Acquire) && Instant::now() < deadline {
                let stream = match listener.accept() {
                    Ok((stream, _)) => stream,
                    Err(error) if error.kind() == std::io::ErrorKind::WouldBlock => {
                        thread::sleep(Duration::from_millis(1));
                        continue;
                    }
                    Err(error) => panic!("gated fixture accept: {error}"),
                };
                assert!(workers.len() < 8, "unexpected repeated request");
                let config = config.clone();
                let ready = ready.clone();
                let replies = replies.clone();
                workers.push(thread::spawn(move || {
                    stream.set_nonblocking(false).unwrap();
                    stream.set_read_timeout(Some(Duration::from_secs(2))).unwrap();
                    stream.set_write_timeout(Some(Duration::from_secs(2))).unwrap();
                    let mut stream = rustls::StreamOwned::new(
                        rustls::ServerConnection::new(config).unwrap(), stream,
                    );
                    let mut request = Vec::new();
                    while !request.windows(4).any(|part| part == b"\r\n\r\n") {
                        let mut bytes = [0; 4096];
                        let count = stream.read(&mut bytes).unwrap();
                        assert!(count > 0 && request.len() + count <= 8192);
                        request.extend_from_slice(&bytes[..count]);
                    }
                    let path = std::str::from_utf8(&request).unwrap().split_whitespace().nth(1).unwrap()
                        .split('?').next().unwrap().to_owned();
                    let (release, released) = mpsc::channel();
                    ready.send((path.clone(), release)).unwrap();
                    let _ = released.recv_timeout(Duration::from_secs(3));
                    let (status, body) = replies.get(&path).expect("unexpected fixture path");
                    let _ = write!(stream, "HTTP/1.1 {status} Fixture\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}", body.len());
                    path
                }));
            }
            workers
                .into_iter()
                .map(|worker| worker.join().unwrap())
                .collect()
        });
        Self {
            url,
            started,
            stop,
            worker: Some(worker),
        }
    }

    fn next(&self) -> (String, mpsc::Sender<()>) {
        self.started.recv_timeout(Duration::from_secs(2)).unwrap()
    }

    fn finish(&mut self) -> Vec<String> {
        self.stop.store(true, Ordering::Release);
        let mut paths = self.worker.take().unwrap().join().unwrap();
        paths.sort();
        paths
    }
}

impl Drop for GatedServer {
    fn drop(&mut self) {
        self.stop.store(true, Ordering::Release);
        if let Some(worker) = self.worker.take() {
            let _ = worker.join();
        }
    }
}

#[test]
fn reenrich_cover_and_lyrics_overlap_preserve_best_effort_results_and_cancel() {
    for mode in [
        "success",
        "cover_failure",
        "lyrics_failure",
        "missing",
        "instrumental",
        "instrumental_native",
        "instrumental_with_lyrics",
        "word_synced_native",
        "cancel",
    ] {
        let (network, config) = network();
        let mut server = GatedServer::new(
            config,
            &[
                (
                    "/cover",
                    if matches!(
                        mode,
                        "cover_failure" | "instrumental_native" | "word_synced_native"
                    ) {
                        404
                    } else {
                        200
                    },
                    "artwork",
                ),
                (
                    "/lyrics",
                    if matches!(mode, "lyrics_failure" | "missing") {
                        404
                    } else {
                        200
                    },
                    "New lyrics",
                ),
            ],
        );
        let directory = tempfile::tempdir().unwrap();
        let backend = backend(
            directory.path(),
            server.url.clone(),
            server.url.clone(),
            network,
        );
        let archive = directory.path().join("example.lyrics.sflx");
        let mut writer = zip::ZipWriter::new(std::fs::File::create(&archive).unwrap());
        let manifest = json!({"name":"example.lyrics","displayName":"Example Lyrics","version":"1",
            "description":"Generic lyrics fixture","type":["lyrics_provider"],"permissions":{"network":["127.0.0.1"]}});
        let source = format!(
            r#"registerExtension({{fetchLyrics(){{const response=http.get({});
            return response.statusCode===200 ? {} : {{}};}}}});"#,
            json!(format!("{}/lyrics", server.url)),
            if mode.starts_with("instrumental") {
                "{instrumental:true}"
            } else if mode == "word_synced_native" {
                r#"{syncType:"LINE_SYNCED",lines:[
                    {startTimeMs:1000,words:"<00:01.00>New <00:01.50>lyrics<00:02.00>",endTimeMs:2000},
                    {startTimeMs:3000,words:"<00:03.00>Next <00:03.50>line<00:04.00>",endTimeMs:4000}]}"#
            } else {
                "{plainLyrics:response.body}"
            },
        );
        for (name, body) in [
            ("manifest.json", manifest.to_string()),
            ("index.js", source),
        ] {
            writer
                .start_file(name, zip::write::SimpleFileOptions::default())
                .unwrap();
            writer.write_all(body.as_bytes()).unwrap();
        }
        writer.finish().unwrap();
        backend.install(&archive).unwrap();
        backend.set_enabled("example.lyrics", true).unwrap();
        backend
            .set_lyrics_providers_json(r#"["extension:example.lyrics"]"#)
            .unwrap();
        let native = matches!(mode, "instrumental_native" | "word_synced_native");
        let file_name = if native { "track.flac" } else { "track.mp3" };
        let audio = directory.path().join("data").join(file_name);
        let sidecar = directory.path().join("data/track.lrc");
        if native {
            let mut flac = b"fLaC\x80\x00\x00\x22".to_vec();
            flac.extend_from_slice(&[0; 34]);
            flac.extend_from_slice(&[0xff, 0xf8]);
            flac.extend_from_slice(&[0; 32]);
            std::fs::write(&audio, flac).unwrap();
        } else {
            std::fs::write(&audio, "original audio").unwrap();
        }
        let has_existing = !matches!(mode, "missing" | "instrumental" | "instrumental_native");
        if has_existing {
            std::fs::write(&sidecar, "[00:01.00]Old lyrics").unwrap();
            if native {
                backend
                    .embed_lyrics_to_file(file_name, "[00:01.00]Old lyrics", &|| Ok(()))
                    .unwrap();
            }
        }
        let request = json!({"file_path":file_name,"track_name":"Track","artist_name":"Artist",
            "cover_url":format!("{}/cover", server.url),"embed_lyrics":true,"lyrics_mode":"both",
            "update_fields":["cover","lyrics"]})
        .to_string();
        let cancelled = Arc::new(AtomicBool::new(false));
        let stop = cancelled.clone();
        let active = backend.clone();
        let worker = thread::spawn(move || {
            active.reenrich_file(&request, &|| {
                if stop.load(Ordering::Acquire) {
                    Err("reenrich cancelled".into())
                } else {
                    Ok(())
                }
            })
        });
        let first = server.next();
        let second = server.next();
        let mut paths = [first.0.as_str(), second.0.as_str()];
        paths.sort();
        assert_eq!(paths, ["/cover", "/lyrics"]);
        if mode == "cancel" {
            cancelled.store(true, Ordering::Release);
            let deadline = Instant::now() + Duration::from_secs(2);
            while !worker.is_finished() {
                assert!(
                    Instant::now() < deadline,
                    "reenrich cancellation waited for server replies"
                );
                thread::sleep(Duration::from_millis(1));
            }
        } else {
            first.1.send(()).unwrap();
            second.1.send(()).unwrap();
        }
        let result = worker.join().unwrap();
        if mode == "cancel" {
            assert_eq!(result, Err("reenrich cancelled".into()));
            first.1.send(()).unwrap();
            second.1.send(()).unwrap();
        } else {
            let result: Value = serde_json::from_str(&result.unwrap()).unwrap();
            assert_eq!(result["method"], if native { "native" } else { "ffmpeg" });
            assert_eq!(result["write_external_lrc"], mode != "missing");
            let lyrics = result["lyrics"].as_str().unwrap();
            let (status, expected) = match mode {
                "lyrics_failure" | "instrumental_with_lyrics" => ("preserved", "Old lyrics"),
                "missing" => ("not_found", ""),
                "instrumental" | "instrumental_native" => ("instrumental", "[instrumental:true]"),
                "word_synced_native" => ("updated", "<00:01.00>New <00:01.50>lyrics<00:02.00>"),
                _ => ("updated", "New lyrics"),
            };
            assert_eq!(result["lyrics_status"], status);
            if mode == "missing" {
                assert!(lyrics.is_empty());
                assert!(result["metadata"].get("LYRICS").is_none());
            } else {
                assert!(lyrics.contains(expected));
                if !native {
                    assert_eq!(result["metadata"]["LYRICS"], lyrics);
                }
            }
            if !native {
                let cover = result["cover_path"].as_str().unwrap();
                if mode == "cover_failure" {
                    assert!(cover.is_empty());
                } else {
                    assert_eq!(std::fs::read(cover).unwrap(), b"artwork");
                    std::fs::remove_file(cover).unwrap();
                }
            } else {
                let embedded = backend
                    .get_lyrics_lrc(
                        &LyricsRequest {
                            file_path: file_name.into(),
                            ..Default::default()
                        },
                        &|| Ok(()),
                    )
                    .unwrap();
                assert_eq!(embedded, lyrics);
            }
        }
        if !native {
            assert_eq!(std::fs::read(&audio).unwrap(), b"original audio");
        }
        if has_existing {
            assert_eq!(std::fs::read(&sidecar).unwrap(), b"[00:01.00]Old lyrics");
        } else {
            assert!(!sidecar.exists());
        }
        assert!(
            std::fs::read_dir(directory.path().join("data"))
                .unwrap()
                .all(|entry| !entry
                    .unwrap()
                    .file_name()
                    .to_string_lossy()
                    .starts_with("reenrich_cover_"))
        );
        assert_eq!(server.finish(), ["/cover", "/lyrics"]);
        backend.shutdown();
    }
}
