use super::*;
use crate::RuntimeLimits;
use base64::Engine;

#[test]
fn provider_format_fields_and_returned_path_override_the_planned_extension() {
    let request = DownloadRequest {
        track_name: "Track".into(),
        filename_format: "{title}".into(),
        output_ext: ".flac".into(),
        ..Default::default()
    };
    let manifest = ExtensionManifest::default();
    for (result, expected) in [
        (json!({"file_path":"staged/Track.m4a"}), ".m4a"),
        (json!({"file_path":"staged/Track.MP3"}), ".mp3"),
        (json!({"file_path":"staged/Track.opus"}), ".opus"),
        (json!({"file_path":"staged/Track.mp4"}), ".m4a"),
        (json!({"file_path":"staged/Track.flac"}), ".flac"),
        (
            json!({"file_path":"staged/Track.mp3","actual_container":"audio/mpeg"}),
            ".mp3",
        ),
        (
            json!({"file_path":"staged/Track.m4a","actual_extension":"audio/mp4"}),
            ".m4a",
        ),
        (
            json!({"file_path":"staged/Track.flac","actual_container":"m4a"}),
            ".m4a",
        ),
        (
            json!({"file_path":"staged/Track.flac","output_extension":" MP4 "}),
            ".m4a",
        ),
        (
            json!({"file_path":"staged/Track.m4a","actual_extension":".mp3","output_extension":".flac"}),
            ".mp3",
        ),
        // A FLAC label yields to the container its bytes were probed as.
        (
            json!({"file_path":"staged/Track.flac","actual_extension":".flac","actual_container":"m4a"}),
            ".m4a",
        ),
        (
            json!({"file_path":"staged/Track.flac","output_extension":"flac","actual_container":"mp3"}),
            ".mp3",
        ),
        // An ending that is no audio file never names one.
        (
            json!({"file_path":"staged/Track.exe","actual_extension":"exe","output_extension":"mp3\" -y"}),
            ".flac",
        ),
        (json!({}), ".flac"),
    ] {
        let response = success(
            &request,
            &result,
            "planned/Track.flac",
            false,
            &manifest,
            &|| Ok(()),
        )
        .unwrap();
        assert_eq!(response["actual_extension"], expected);
        assert_eq!(response["resolved_file_name"], format!("Track{expected}"));
    }
}

#[test]
fn downloads_publish_the_actual_container_for_regular_and_explicit_working_paths() {
    // Header-only payloads verify byte-preserving publication; real decodable
    // audio and Flutter metadata finalization are exercised on devices.
    let mut opus = b"OggS\0\x02".to_vec();
    opus.resize(26, 0);
    opus.extend_from_slice(b"\x01\x13OpusHead\x01\x02\x38\x01\x80\xbb\0\0\0\0\0");
    for (returned_extension, payload, expected) in [
        ("m4a", b"\0\0\0\x18ftypM4A fixture".as_slice(), ".m4a"),
        ("mp4", b"\0\0\0\x18ftypM4A fixture".as_slice(), ".m4a"),
        ("mp3", b"ID3example audio".as_slice(), ".mp3"),
        ("opus", b"OggSexample audio".as_slice(), ".opus"),
        ("flac", opus.as_slice(), ".opus"),
        // A legacy provider may leave the requested suffix on MP4 bytes.
        ("flac", b"\0\0\0\x18ftypM4A fixture".as_slice(), ".m4a"),
        // Or on MP3 bytes, which FLAC tags could not be written into.
        (
            "flac",
            b"ID3\x04\0\0\0\0\0\0\xff\xfb\x90\0fixture".as_slice(),
            ".mp3",
        ),
    ] {
        for explicit_path in [false, true] {
            let directory = tempfile::tempdir().unwrap();
            let encoded = base64::engine::general_purpose::STANDARD.encode(payload);
            let (backend, output) = container_fixture(
                directory.path(),
                &format!(
                    "const path=outputPath.replace(/\\.[^.]+$/,'.{returned_extension}');
                    file.writeBytes(path,{encoded});
                    return {{success:true,file_path:path}};",
                    encoded = json!(encoded),
                ),
            );
            let mut request = container_request(&output, returned_extension == "flac");
            if explicit_path {
                request["output_path"] = output.join("working.flac").to_string_lossy().into();
            }
            let raw = backend
                .download_by_strategy(&request.to_string(), &|| Ok(()))
                .unwrap();
            let response: Value = serde_json::from_str(&raw).unwrap();
            assert_eq!(response["success"], true, "{response}");
            assert_eq!(response["actual_extension"], expected, "{response}");
            if payload == opus {
                assert_eq!(response["audio_codec"], "opus", "{response}");
            }
            assert_eq!(response["resolved_file_name"], format!("Track{expected}"));
            let stem = if explicit_path { "working" } else { "Track" };
            let published = output.join(format!("{stem}{expected}"));
            assert_eq!(response["file_path"], published.to_string_lossy().as_ref());
            assert_eq!(std::fs::read(&published).unwrap(), payload);
            assert!(!output.join(format!("{stem}.flac")).exists());
            // Resolving the corrected suffix must never replace a sibling.
            let second: Value = serde_json::from_str(
                &backend
                    .download_by_strategy(&request.to_string(), &|| Ok(()))
                    .unwrap(),
            )
            .unwrap();
            assert_eq!(second["success"], false, "{second}");
            assert_eq!(std::fs::read(&published).unwrap(), payload);
            backend.shutdown();
        }
    }
}

#[test]
fn attempts_of_an_earlier_process_are_removed_once() {
    let directory = tempfile::tempdir().unwrap();
    let (backend, output) = container_fixture(
        directory.path(),
        "const path=outputPath.replace(/\\.[^.]+$/,'.mp3');
        file.writeBytes(path,'SUQzZXhhbXBsZSBhdWRpbw==');
        return {success:true,file_path:path};",
    );
    let downloads = directory.path().join("data/example.audio/downloads");
    let plant = |name: &str| {
        let path = downloads.join(name);
        std::fs::create_dir_all(&path).unwrap();
        std::fs::write(path.join("part.flac"), b"part").unwrap();
        path
    };
    let download = |name: &str| {
        let mut request = container_request(&output, false);
        request["output_path"] = output.join(name).to_string_lossy().into();
        let raw = backend
            .download_by_strategy(&request.to_string(), &|| Ok(()))
            .unwrap();
        let response: Value = serde_json::from_str(&raw).unwrap();
        assert_eq!(response["success"], true, "{response}");
    };

    let killed = plant(".mornye-download-0123-killed");
    let other = plant("kept");
    download("one.flac");
    assert!(!killed.exists());
    assert!(other.exists());

    // From here on such a directory may belong to a download that is running.
    let running = plant(".mornye-download-0123-running");
    download("two.flac");
    assert!(running.exists());
}

#[test]
fn a_lossy_choice_does_not_reuse_or_replace_an_existing_flac() {
    for returns_flac in [false, true] {
        let directory = tempfile::tempdir().unwrap();
        let payload = if returns_flac {
            b"fLaCnew audio".as_slice()
        } else {
            b"OggSnew audio".as_slice()
        };
        let encoded = base64::engine::general_purpose::STANDARD.encode(payload);
        let (backend, output) = container_fixture_with_manifest(
            directory.path(),
            &format!(
                "const path={returns_flac}?outputPath:outputPath.replace(/\\.flac$/,'.opus');
                file.writeBytes(path,'{encoded}');
                return {{success:true,file_path:path}};"
            ),
            |manifest| {
                manifest["qualityOptions"] = json!([{"id":"best","label":"Best audio"}]);
                manifest["capabilities"] = json!({"downloadFallbackTier":"low_res"});
            },
        );
        let original = output.join("Track.flac");
        std::fs::write(&original, b"fLaCexisting audio").unwrap();
        let mut request = container_request(&output, false);
        request["quality"] = "best".into();
        let raw = backend
            .download_by_strategy(&request.to_string(), &|| Ok(()))
            .unwrap();
        let response: Value = serde_json::from_str(&raw).unwrap();
        assert_eq!(std::fs::read(&original).unwrap(), b"fLaCexisting audio");
        assert_ne!(response["already_exists"], true, "{response}");
        if returns_flac {
            assert_eq!(response["success"], false, "{response}");
            assert_eq!(response["error_type"], "file_error", "{response}");
        } else {
            assert_eq!(response["success"], true, "{response}");
            assert_eq!(response["actual_extension"], ".opus");
            assert_eq!(std::fs::read(output.join("Track.opus")).unwrap(), payload);
        }
        backend.shutdown();
    }
}

#[test]
fn a_flac_label_on_unrecognized_bytes_fails_without_publishing() {
    let directory = tempfile::tempdir().unwrap();
    let encoded = base64::engine::general_purpose::STANDARD.encode(b"<!DOCTYPE html>");
    let (backend, output) = container_fixture(
        directory.path(),
        &format!(
            "file.writeBytes(outputPath,{encoded});
            return {{success:true,file_path:outputPath,actual_extension:'.flac'}};",
            encoded = json!(encoded),
        ),
    );
    let raw = backend
        .download_by_strategy(&container_request(&output, true).to_string(), &|| Ok(()))
        .unwrap();
    let response: Value = serde_json::from_str(&raw).unwrap();
    assert_eq!(response["success"], false, "{response}");
    assert!(
        text(&response, "error").contains("is not FLAC audio"),
        "{response}"
    );
    assert_eq!(std::fs::read_dir(&output).unwrap().count(), 0);
    backend.shutdown();
}

#[test]
fn measured_duration_rejects_a_short_file_and_resumes_after_conversion() {
    let directory = tempfile::tempdir().unwrap();
    let audio = |samples: u64| {
        let mut bytes = b"fLaC\x80\0\0\x22".to_vec();
        let mut info = [0; 34];
        info[10..18].copy_from_slice(&((44100_u64 << 44) | (23 << 36) | samples).to_be_bytes());
        bytes.extend_from_slice(&info);
        bytes.extend_from_slice(&[0xff, 0xf8, 0, 0]);
        base64::engine::general_purpose::STANDARD.encode(bytes)
    };
    let alternative = directory.path().join("sources/example.other");
    std::fs::create_dir_all(&alternative).unwrap();
    std::fs::write(
        alternative.join("manifest.json"),
        json!({"name":"example.other","version":"1","description":"Alternative audio",
            "type":["download_provider"],"permissions":{"file":true},"skipMetadataEnrichment":true})
        .to_string(),
    )
    .unwrap();
    std::fs::write(
        alternative.join("index.js"),
        format!("registerExtension({{checkAvailability(){{return {{available:true,track_id:'other'}};}},
            download(id,q,path){{file.writeBytes(path,'{}');return {{success:true,file_path:path}};}}}});",
            audio(227 * 44100)),
    ).unwrap();
    let (backend, output) = container_fixture(directory.path(), &format!(
        "file.writeBytes(outputPath,'{}');return {{success:true,file_path:outputPath,
        title:'Track',artist:'Artist',duration_ms:229000,actual_duration:229,isrc:'USAAA2600001'}};", audio(8_404_093),
    ));
    backend.set_enabled("example.other", true).unwrap();
    backend
        .set_provider_priority(
            "download",
            vec!["example.audio".into(), "example.other".into()],
        )
        .unwrap();
    let mut request = container_request(&output, false);
    request["duration_ms"] = 229000.into();
    request["isrc"] = "USAAA2600001".into();
    let download = |request: &Value| -> Value {
        serde_json::from_str(
            &backend
                .download_by_strategy(&request.to_string(), &|| Ok(()))
                .unwrap(),
        )
        .unwrap()
    };
    let rejected = download(&request);
    assert_eq!(rejected["success"], false, "{rejected}");
    assert!(
        text(&rejected, "error").contains("duration mismatch"),
        "{rejected}"
    );
    assert_eq!(std::fs::read_dir(&output).unwrap().count(), 0);
    request["use_fallback"] = true.into();
    let recovered = download(&request);
    assert_eq!(recovered["service"], "example.other", "{recovered}");
    assert_eq!(recovered["actual_duration"], 227, "{recovered}");
    // A file already owned by the user is reported at its real length.
    request["duration_ms"] = 190000.into();
    let existing = download(&request);
    assert_eq!(existing["already_exists"], true, "{existing}");
    assert_eq!(existing["actual_duration"], 227);
    std::fs::remove_file(text(&existing, "file_path")).unwrap();
    // With no duration filter both candidates pass. Only the exclusion can
    // make the second request choose the alternative.
    request["duration_ms"] = 0.into();
    let first = download(&request);
    assert_eq!(first["actual_duration"], 190);
    assert_eq!(
        first["duration_retry_exclude"],
        json!(["example.audio"]),
        "{first}"
    );
    std::fs::remove_file(text(&first, "file_path")).unwrap();
    // A resumed preflight must offer the same fallback as the normal path.
    request["item_id"] = "example-item".into();
    let prepared = DownloadRequest::parse(&request.to_string()).unwrap();
    backend.cache_prepared(&preparation_key(&prepared), &prepared, false);
    let verified = download(&request);
    assert_eq!(
        verified["duration_retry_exclude"],
        first["duration_retry_exclude"]
    );
    std::fs::remove_file(text(&verified, "file_path")).unwrap();
    request["duration_retry_exclude"] = first["duration_retry_exclude"].clone();
    let resumed = download(&request);
    assert_eq!(resumed["service"], "example.other", "{resumed}");
    assert!(resumed["duration_retry_exclude"].is_null());
    backend.shutdown();
}

/// A download provider running `body` as its download function, with an
/// allowed output directory.
fn container_fixture(directory: &Path, body: &str) -> (Backend, std::path::PathBuf) {
    container_fixture_with_manifest(directory, body, |_| {})
}

fn container_fixture_with_manifest(
    directory: &Path,
    body: &str,
    configure: impl FnOnce(&mut Value),
) -> (Backend, std::path::PathBuf) {
    let source = directory.join("sources/example.audio");
    std::fs::create_dir_all(&source).unwrap();
    let mut manifest = json!({"name":"example.audio","version":"1",
            "description":"Generic native-container fixture","type":["download_provider"],
            "permissions":{"file":true},"skipMetadataEnrichment":true});
    configure(&mut manifest);
    std::fs::write(source.join("manifest.json"), manifest.to_string()).unwrap();
    std::fs::write(
        source.join("index.js"),
        format!(
            "registerExtension({{checkAvailability(){{return {{available:true,track_id:'track'}};}},
            download(trackId,quality,outputPath){{{body}}}}});"
        ),
    )
    .unwrap();
    let backend = Backend::new(
        &directory.join("sources"),
        &directory.join("data"),
        "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=",
        "1",
        RuntimeLimits::default(),
    )
    .unwrap();
    backend.load_all().unwrap();
    backend.set_enabled("example.audio", true).unwrap();
    backend.download_manifest("example.audio").unwrap();
    let output = directory.join("output");
    std::fs::create_dir_all(&output).unwrap();
    backend
        .environment()
        .set_allowed_download_directories(std::slice::from_ref(&output))
        .unwrap();
    (backend, output)
}

fn container_request(output: &Path, embed_metadata: bool) -> Value {
    json!({"service":"example.audio","provider_track_id":"track",
        "use_extensions":true,"use_fallback":false,"output_dir":output,
        "track_name":"Track","artist_name":"Artist","album_name":"Album",
        "filename_format":"{title}","output_ext":".flac","quality":"LOSSLESS",
        "embed_metadata":embed_metadata,"embed_lyrics":false})
}
