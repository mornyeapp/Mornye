use super::*;
#[cfg(feature = "transcode")]
use crate::subsonic::media::cache;
use crate::subsonic::media::{ByteRange, Codec, Transcode, ffmpeg_args, parse_range, plan};
use std::ffi::OsStr;
#[cfg(feature = "transcode")]
use std::time::{Duration, Instant};

fn catalog_with(extra: Value) -> Catalog {
    let mut row = json!({
        "id": "s", "title": "T", "artist": "A", "path": "/m/s.flac", "suffix": "flac",
    });
    if let (Some(object), Value::Object(extra)) = (row.as_object_mut(), extra) {
        object.extend(extra);
    }
    Catalog::read(format!("{{\"catalogVersion\":1}}\n{row}").as_bytes()).expect("catalog")
}

fn decide(
    catalog: &Catalog,
    format: Option<&str>,
    cap: Option<u32>,
    offset: Option<f64>,
) -> Option<(Codec, u32, Option<f64>)> {
    plan(catalog.song("s").expect("song"), format, cap, offset)
        .map(|plan| (plan.codec, plan.kbps, plan.offset_secs))
}

#[cfg(feature = "transcode")]
fn which_ffmpeg() -> Option<PathBuf> {
    let output = std::process::Command::new("which")
        .arg("ffmpeg")
        .output()
        .ok()?;
    let path = String::from_utf8(output.stdout).ok()?;
    let path = path.trim();
    (output.status.success() && !path.is_empty()).then(|| PathBuf::from(path))
}

/// A sine WAV of `seconds` at `rate` Hz.
#[cfg(feature = "transcode")]
fn sine_wav(ffmpeg: &Path, path: &Path, seconds: u32, rate: u32) {
    let status = std::process::Command::new(ffmpeg)
        .args(["-nostdin", "-loglevel", "error", "-f", "lavfi", "-i"])
        .arg(format!(
            "sine=frequency=440:duration={seconds}:sample_rate={rate}"
        ))
        .arg("-y")
        .arg(path)
        .status()
        .expect("ffmpeg runs");
    assert!(status.success());
}

#[test]
fn ranges_cover_single_suffix_and_open_forms() {
    assert_eq!(parse_range("bytes=1-2", 4), ByteRange::Partial(1, 2));
    assert_eq!(parse_range("BYTES=0-0", 4), ByteRange::Partial(0, 0));
    assert_eq!(parse_range("bytes=2-", 4), ByteRange::Partial(2, 3));
    assert_eq!(parse_range("bytes=-1", 4), ByteRange::Partial(3, 3));
    assert_eq!(parse_range("bytes=-10", 4), ByteRange::Partial(0, 3));
    assert_eq!(parse_range("bytes=0-100", 4), ByteRange::Partial(0, 3));
    assert_eq!(parse_range("bytes=4-", 4), ByteRange::Unsatisfiable);
    assert_eq!(parse_range("bytes=-0", 4), ByteRange::Unsatisfiable);
    assert_eq!(parse_range("bytes=0-0", 0), ByteRange::Unsatisfiable);
    assert_eq!(parse_range("bytes=0-1,2-3", 4), ByteRange::Full);
    assert_eq!(parse_range("bytes=2-1", 4), ByteRange::Full);
    assert_eq!(parse_range("items=0-1", 4), ByteRange::Full);
    assert_eq!(parse_range("bytes=x-1", 4), ByteRange::Full);
    assert_eq!(parse_range("bytes", 4), ByteRange::Full);
}

#[test]
fn transcode_plans_follow_format_and_bit_rate_caps() {
    let flac = catalog_with(json!({ "bitRate": 1000 }));
    assert_eq!(decide(&flac, None, None, None), None);
    assert_eq!(decide(&flac, Some("raw"), Some(128), None), None);
    assert_eq!(decide(&flac, Some(""), None, None), None);
    assert_eq!(decide(&flac, Some("flac"), None, None), None);
    assert_eq!(
        decide(&flac, Some("mp3"), None, None),
        Some((Codec::Mp3, 320, None))
    );
    assert_eq!(
        decide(&flac, None, Some(128), None),
        Some((Codec::Mp3, 128, None))
    );
    assert_eq!(decide(&flac, None, Some(2000), None), None);
    assert_eq!(decide(&flac, None, Some(0), None), None);
    assert_eq!(
        decide(&flac, Some("opus"), Some(96), None),
        Some((Codec::Opus, 96, None))
    );
    assert_eq!(
        decide(&flac, Some("ogg"), None, None),
        Some((Codec::Opus, 160, None))
    );
    assert_eq!(
        decide(&flac, Some("aac"), Some(16), None),
        Some((Codec::Aac, 32, None))
    );
    assert_eq!(
        decide(&flac, Some("mp3"), None, Some(12.5)),
        Some((Codec::Mp3, 320, Some(12.5)))
    );
    assert_eq!(
        decide(&flac, Some("mp3"), None, Some(-1.0)),
        Some((Codec::Mp3, 320, None))
    );
    let mp3 = catalog_with(json!({ "suffix": "mp3", "bitRate": 256 }));
    assert_eq!(decide(&mp3, Some("mp3"), None, None), None, "already MP3");
    assert_eq!(decide(&mp3, Some("mp3"), Some(320), None), None);
    assert_eq!(
        decide(&mp3, Some("mp3"), Some(128), None),
        Some((Codec::Mp3, 128, None))
    );
    assert_eq!(
        decide(&mp3, None, Some(128), None),
        Some((Codec::Mp3, 128, None))
    );
    let unknown_lossless = catalog_with(json!({}));
    assert_eq!(
        decide(&unknown_lossless, None, Some(320), None),
        Some((Codec::Mp3, 320, None))
    );
    let unknown_lossy = catalog_with(json!({ "suffix": "ogg" }));
    assert_eq!(decide(&unknown_lossy, None, Some(128), None), None);
    let estimated =
        catalog_with(json!({ "suffix": "m4a", "size": 8_000_000, "durationMs": 200_000 }));
    assert_eq!(
        decide(&estimated, None, Some(256), None),
        Some((Codec::Mp3, 256, None))
    );
    assert_eq!(decide(&estimated, None, Some(320), None), None);
    // Another codec asked is honoured: other clients may not play this one.
    assert_eq!(
        decide(&mp3, Some("aac"), Some(320), None),
        Some((Codec::Aac, 256, None))
    );
    assert_eq!(
        decide(&mp3, Some("opus"), None, None),
        Some((Codec::Opus, 160, None))
    );
    assert_eq!(
        decide(&mp3, Some("aac"), Some(128), None),
        Some((Codec::Aac, 128, None))
    );
    assert_eq!(
        decide(&flac, Some("m4a"), None, None),
        Some((Codec::Aac, 256, None))
    );
    // .m4a counts as AAC and .ogg as Opus, as the phone asks for them.
    let m4a = catalog_with(json!({ "suffix": "m4a", "bitRate": 256 }));
    assert_eq!(decide(&m4a, Some("aac"), Some(320), None), None);
    assert_eq!(decide(&m4a, Some("aac"), None, None), None);
    assert_eq!(
        decide(&m4a, Some("mp3"), Some(320), None),
        Some((Codec::Mp3, 320, None))
    );
    let ogg = catalog_with(json!({ "suffix": "ogg", "bitRate": 128 }));
    assert_eq!(decide(&ogg, Some("opus"), Some(128), None), None);
    assert_eq!(
        decide(&ogg, Some("opus"), Some(96), None),
        Some((Codec::Opus, 96, None))
    );
    assert_eq!(
        decide(&unknown_lossy, Some("mp3"), Some(320), None),
        Some((Codec::Mp3, 320, None))
    );
    // An ALAC .m4a is not AAC, even with no cap.
    let alac = catalog_with(json!({ "suffix": "m4a", "bitRate": 900 }));
    assert_eq!(
        decide(&alac, Some("aac"), None, None),
        Some((Codec::Aac, 256, None))
    );
}

#[test]
fn ffmpeg_arguments_write_the_target_to_the_output() {
    let strings = |args: Vec<std::ffi::OsString>| -> Vec<String> {
        args.into_iter()
            .map(|arg| arg.to_string_lossy().into_owned())
            .collect()
    };
    let opus = Transcode {
        codec: Codec::Opus,
        kbps: 96,
        offset_secs: Some(12.5),
    };
    assert_eq!(
        strings(ffmpeg_args(
            Path::new("/m/a b.flac"),
            &opus,
            OsStr::new("pipe:1")
        )),
        [
            "-y",
            "-nostdin",
            "-hide_banner",
            "-loglevel",
            "error",
            "-ss",
            "12.500",
            "-i",
            "/m/a b.flac",
            "-map",
            "0:a:0",
            "-vn",
            "-sn",
            "-dn",
            "-map_metadata",
            "-1",
            "-ac",
            "2",
            "-c:a",
            "libopus",
            "-b:a",
            "96k",
            "-vbr",
            "off",
            "-f",
            "ogg",
            "pipe:1",
        ]
    );
    let mp3 = strings(ffmpeg_args(
        Path::new("/m/x.wav"),
        &Transcode {
            codec: Codec::Mp3,
            kbps: 320,
            offset_secs: None,
        },
        OsStr::new("/cache/x.mp3"),
    ));
    assert!(!mp3.contains(&"-ss".to_owned()));
    assert!(mp3.ends_with(&[
        "-c:a".to_owned(),
        "libmp3lame".to_owned(),
        "-b:a".to_owned(),
        "320k".to_owned(),
        "-id3v2_version".to_owned(),
        "3".to_owned(),
        "-f".to_owned(),
        "mp3".to_owned(),
        "/cache/x.mp3".to_owned(),
    ]));
    let aac = strings(ffmpeg_args(
        Path::new("/m/x.wav"),
        &Transcode {
            codec: Codec::Aac,
            kbps: 256,
            offset_secs: None,
        },
        OsStr::new("pipe:1"),
    ));
    assert!(aac.contains(&"adts".to_owned()));
    assert!(!aac.contains(&"-vbr".to_owned()));
    assert!(aac.contains(&"aac".to_owned()));
}

#[tokio::test]
async fn stream_serves_the_file_with_single_ranges() {
    let fixture = library();
    let full = fixture
        .raw("stream", &[("id", "l:1")], HeaderMap::new())
        .await;
    assert_eq!(full.status, 200);
    assert_eq!(full.header("content-type"), Some("audio/flac"));
    assert_eq!(full.header("content-length"), Some("4"));
    assert_eq!(full.header("accept-ranges"), Some("bytes"));
    assert_eq!(full.body.as_ref(), [0, 1, 2, 3]);
    let part = fixture
        .raw(
            "stream",
            &[("id", "l:1"), ("format", "raw")],
            headers(&[("range", "bytes=1-2")]),
        )
        .await;
    assert_eq!(part.status, 206);
    assert_eq!(part.header("content-range"), Some("bytes 1-2/4"));
    assert_eq!(part.header("content-length"), Some("2"));
    assert_eq!(part.body.as_ref(), [1, 2]);
    let unsatisfiable = fixture
        .raw(
            "stream",
            &[("id", "l:1")],
            headers(&[("range", "bytes=9-")]),
        )
        .await;
    assert_eq!(unsatisfiable.status, 416);
    assert_eq!(unsatisfiable.header("content-range"), Some("bytes */4"));
    assert!(unsatisfiable.body.is_empty());
    let multi = fixture
        .raw(
            "stream",
            &[("id", "l:1")],
            headers(&[("range", "bytes=0-0,2-3")]),
        )
        .await;
    assert_eq!(multi.status, 200);
    assert_eq!(multi.body.len(), 4);
}

#[tokio::test]
async fn download_serves_the_original_with_its_file_name() {
    let fixture = library();
    let full = fixture
        .raw("download", &[("id", "l:1")], HeaderMap::new())
        .await;
    assert_eq!(full.status, 200);
    assert_eq!(
        full.header("content-disposition"),
        Some("attachment; filename*=UTF-8''audio.flac")
    );
    assert_eq!(full.body.as_ref(), [0, 1, 2, 3]);
    let tail = fixture
        .raw(
            "download",
            &[("id", "l:1")],
            headers(&[("range", "bytes=-1")]),
        )
        .await;
    assert_eq!(tail.status, 206);
    assert_eq!(tail.body.as_ref(), [3]);
}

#[tokio::test]
async fn a_download_resumes_only_the_same_version_of_its_file() {
    let mut audio = String::new();
    let fixture = Fixture::new(|dir| {
        audio = write_file(dir, "a.flac", &[0, 1, 2, 3, 4, 5]);
        vec![json!({ "id": "s", "title": "T", "artist": "A", "path": &audio })]
    });
    let full = fixture
        .raw("download", &[("id", "s")], HeaderMap::new())
        .await;
    let etag = full.header("etag").expect("a validator").to_owned();
    assert!(etag.starts_with('"') && !etag.starts_with("W/"));
    let resume = |validator: &str| headers(&[("range", "bytes=4-"), ("if-range", validator)]);

    // Same version: the bytes after those already held.
    let rest = fixture.raw("download", &[("id", "s")], resume(&etag)).await;
    assert_eq!(rest.status, 206);
    assert_eq!(rest.header("content-range"), Some("bytes 4-5/6"));
    assert_eq!(rest.header("etag"), Some(etag.as_str()));
    assert_eq!(rest.body.as_ref(), [4, 5]);

    // Another version, a date or a weak tag: the whole file.
    let weak = format!("W/{etag}");
    for other in ["\"6-0\"", "Sat, 01 Jan 2000 00:00:00 GMT", weak.as_str()] {
        let whole = fixture.raw("download", &[("id", "s")], resume(other)).await;
        assert_eq!(whole.status, 200, "{other}");
        assert_eq!(whole.body.as_ref(), [0, 1, 2, 3, 4, 5]);
    }

    // Rewritten at the same size: a new validator, and the old one gets the
    // whole new file.
    std::fs::write(&audio, [9; 6]).expect("rewrite");
    std::fs::File::options()
        .write(true)
        .open(&audio)
        .and_then(|file| {
            file.set_modified(std::time::SystemTime::UNIX_EPOCH + std::time::Duration::from_secs(1))
        })
        .expect("set time");
    let changed = fixture.raw("download", &[("id", "s")], resume(&etag)).await;
    assert_eq!(changed.status, 200);
    assert_ne!(changed.header("etag"), Some(etag.as_str()));
    assert_eq!(changed.body.as_ref(), [9; 6]);

    // Without If-Range a range is served as before.
    let plain = fixture
        .raw(
            "download",
            &[("id", "s")],
            headers(&[("range", "bytes=5-")]),
        )
        .await;
    assert_eq!(plain.status, 206);
    assert_eq!(plain.body.as_ref(), [9]);
}

#[tokio::test]
async fn a_resumed_download_carries_the_digest_of_the_whole_file() {
    use base64::Engine;
    use sha2::Digest;
    let fixture = Fixture::new(|dir| {
        let audio = write_file(dir, "a.flac", &[0, 1, 2, 3, 4, 5]);
        vec![json!({ "id": "s", "title": "T", "artist": "A", "path": &audio })]
    });
    let etag = fixture
        .raw("download", &[("id", "s")], HeaderMap::new())
        .await
        .header("etag")
        .expect("a validator")
        .to_owned();
    let whole =
        base64::engine::general_purpose::STANDARD.encode(sha2::Sha256::digest([0, 1, 2, 3, 4, 5]));
    let asked = fixture
        .raw(
            "download",
            &[("id", "s")],
            headers(&[
                ("range", "bytes=4-"),
                ("if-range", &etag),
                ("want-repr-digest", "sha-512=3, sha-256=9"),
            ]),
        )
        .await;
    assert_eq!(asked.status, 206);
    assert_eq!(asked.body.as_ref(), [4, 5]);
    assert_eq!(
        asked.header("repr-digest"),
        Some(format!("sha-256=:{whole}:").as_str())
    );

    // Not asked, or asked with weight 0: no digest, and no reading.
    for want in [None, Some("sha-256=0")] {
        let mut ask = vec![("range", "bytes=4-"), ("if-range", etag.as_str())];
        ask.extend(want.map(|want| ("want-repr-digest", want)));
        let reply = fixture.raw("download", &[("id", "s")], headers(&ask)).await;
        assert_eq!(reply.status, 206);
        assert_eq!(reply.header("repr-digest"), None, "{want:?}");
    }
}

/// The phone's proof request for song `id`: its last byte of `len`, and the
/// digest.
async fn proof(fixture: &Fixture, id: &str, len: usize) -> Option<String> {
    let etag = fixture
        .raw("download", &[("id", id)], HeaderMap::new())
        .await
        .header("etag")
        .expect("a validator")
        .to_owned();
    let reply = fixture
        .raw(
            "download",
            &[("id", id)],
            headers(&[
                ("range", &format!("bytes={}-", len - 1)),
                ("if-range", &etag),
                ("want-repr-digest", "sha-256=1"),
            ]),
        )
        .await;
    assert_eq!(reply.status, 206);
    reply.header("repr-digest").map(str::to_owned)
}

fn digest_of(bytes: &[u8]) -> Option<String> {
    use base64::Engine;
    use sha2::Digest;
    let digest = base64::engine::general_purpose::STANDARD.encode(sha2::Sha256::digest(bytes));
    Some(format!("sha-256=:{digest}:"))
}

pub(super) async fn until(what: impl Fn() -> bool) {
    for _ in 0..500 {
        if what() {
            return;
        }
        tokio::time::sleep(std::time::Duration::from_millis(5)).await;
    }
    panic!("never came");
}

#[tokio::test]
async fn a_digest_is_remembered_only_for_the_same_file() {
    use crate::subsonic::media::test_hashing::begun;
    let mut audio = String::new();
    let fixture = Fixture::new(|dir| {
        audio = write_file(dir, "a.flac", &[0, 1, 2, 3, 4, 5]);
        vec![json!({ "id": "s", "title": "T", "artist": "A", "path": &audio })]
    });
    let path = std::path::PathBuf::from(&audio);
    let set_time = |time: std::time::SystemTime| {
        std::fs::File::options()
            .write(true)
            .open(&audio)
            .and_then(|file| file.set_modified(time))
            .expect("set time");
    };
    let first = std::time::UNIX_EPOCH + std::time::Duration::from_secs(1_800_000_000);
    set_time(first);
    assert_eq!(
        proof(&fixture, "s", 6).await,
        digest_of(&[0, 1, 2, 3, 4, 5])
    );
    assert_eq!(
        proof(&fixture, "s", 6).await,
        digest_of(&[0, 1, 2, 3, 4, 5])
    );
    assert_eq!(begun(&path), 1, "hashed once");
    // Same size and time, as a tag editor may leave them: still another file.
    std::fs::write(&audio, [9, 9, 9, 9, 9, 9]).expect("rewrite");
    set_time(first);
    assert_eq!(
        proof(&fixture, "s", 6).await,
        digest_of(&[9, 9, 9, 9, 9, 9])
    );
    assert_eq!(begun(&path), 2);
}

#[tokio::test]
async fn files_are_hashed_two_at_a_time_and_the_rest_wait_their_turn() {
    use crate::subsonic::media::test_hashing::{Hold, begun};
    let mut paths = Vec::new();
    let fixture = Fixture::new(|dir| {
        (0..3)
            .map(|index| {
                let path = write_file(dir, &format!("{index}.flac"), &[index; 4]);
                paths.push(std::path::PathBuf::from(&path));
                json!({ "id": format!("s{index}"), "title": "T", "artist": "A", "path": path })
            })
            .collect()
    });
    let mut holds: Vec<_> = paths.iter().map(|path| Some(Hold::new(path))).collect();
    let check = async {
        until(|| paths.iter().filter(|path| begun(path) == 1).count() >= 2).await;
        tokio::time::sleep(std::time::Duration::from_millis(50)).await;
        let waiting: Vec<_> = (0..3).filter(|at| begun(&paths[*at]) == 0).collect();
        assert_eq!(waiting.len(), 1, "the third waits");
        let first = (0..3).find(|at| *at != waiting[0]).expect("one");
        holds[first] = None;
        until(|| begun(&paths[waiting[0]]) == 1).await;
        holds.clear();
    };
    let (a, b, c, ()) = tokio::join!(
        proof(&fixture, "s0", 4),
        proof(&fixture, "s1", 4),
        proof(&fixture, "s2", 4),
        check,
    );
    assert_eq!([a, b, c], [0, 1, 2].map(|index| digest_of(&[index; 4])));
}

#[tokio::test]
async fn a_hash_nobody_waits_for_stops() {
    use crate::subsonic::media::test_hashing::{Hold, begun, known};
    let mut audio = String::new();
    let fixture = Fixture::new(|dir| {
        audio = write_file(dir, "a.flac", &[3; 8]);
        vec![json!({ "id": "s", "title": "T", "artist": "A", "path": &audio })]
    });
    let path = std::path::PathBuf::from(&audio);
    let held = Hold::new(&path);
    // The phone gives up while the file is being hashed.
    tokio::select! {
        _ = proof(&fixture, "s", 8) => panic!("held"),
        () = until(|| begun(&path) == 1) => {}
    }
    drop(held);
    until(|| !known(&path)).await;
    tokio::time::sleep(std::time::Duration::from_millis(50)).await;
    assert!(!known(&path), "nothing finished or remembered");
    // The next try hashes it again.
    assert_eq!(proof(&fixture, "s", 8).await, digest_of(&[3; 8]));
    assert_eq!(begun(&path), 2);
}

#[tokio::test]
async fn a_file_without_a_modification_time_is_never_resumed() {
    let mut audio = String::new();
    let fixture = Fixture::new(|dir| {
        audio = write_file(dir, "a.flac", &[0, 1, 2, 3, 4, 5]);
        vec![json!({ "id": "s", "title": "T", "artist": "A", "path": &audio })]
    });
    // As some document providers report it: every version reads the same.
    std::fs::File::options()
        .write(true)
        .open(&audio)
        .and_then(|file| file.set_modified(std::time::SystemTime::UNIX_EPOCH))
        .expect("set time");
    let full = fixture
        .raw("download", &[("id", "s")], HeaderMap::new())
        .await;
    assert_eq!(full.header("etag"), None);
    let rest = fixture
        .raw(
            "download",
            &[("id", "s")],
            headers(&[("range", "bytes=4-"), ("if-range", "\"6-0\"")]),
        )
        .await;
    assert_eq!(rest.status, 200);
    assert_eq!(rest.body.as_ref(), [0, 1, 2, 3, 4, 5]);
}

#[tokio::test]
async fn stream_keeps_its_answer_without_a_validator() {
    let fixture = library();
    let reply = fixture
        .raw(
            "stream",
            &[("id", "l:1")],
            headers(&[("range", "bytes=2-"), ("if-range", "\"other\"")]),
        )
        .await;
    assert_eq!(reply.status, 206);
    assert_eq!(reply.header("etag"), None);
    assert_eq!(reply.body.as_ref(), [2, 3]);
}

#[tokio::test]
async fn missing_songs_and_files_answer_404_with_error_70() {
    let fixture = Fixture::new(|dir| {
        vec![json!({
            "id": "gone", "title": "Gone", "artist": "A",
            "path": dir.join("missing.flac").to_string_lossy(),
        })]
    });
    for method in ["stream", "download"] {
        for id in ["gone", "unknown"] {
            let reply = fixture
                .raw(method, &[("f", "json"), ("id", id)], HeaderMap::new())
                .await;
            assert_eq!(reply.status, 404, "{method} {id}");
            assert_eq!(reply.subsonic()["error"]["code"], 70);
        }
    }
    let no_id = fixture
        .raw("stream", &[("f", "json")], HeaderMap::new())
        .await;
    assert_eq!(no_id.status, 200);
    assert_eq!(no_id.subsonic()["error"]["code"], 10);
}

#[tokio::test]
async fn transcode_requests_fall_back_to_the_file_without_ffmpeg() {
    for ffmpeg in [None, Some(PathBuf::from("/nonexistent/ffmpeg"))] {
        let broken = ffmpeg.is_some();
        let fixture = Fixture::with_ffmpeg(ffmpeg, |dir| {
            let audio = write_file(dir, "a.flac", &[9, 8, 7]);
            vec![json!({ "id": "s", "title": "T", "artist": "A", "path": audio, "bitRate": 900 })]
        });
        for offset in ["0", "5"] {
            let reply = fixture
                .raw(
                    "stream",
                    &[("id", "s"), ("format", "mp3"), ("timeOffset", offset)],
                    HeaderMap::new(),
                )
                .await;
            if broken && cfg!(feature = "transcode") {
                // An ffmpeg that cannot start is an error, never the FLAC.
                assert_eq!(reply.status, 500, "timeOffset {offset}");
                assert_ne!(reply.header("content-type"), Some("audio/flac"));
                continue;
            }
            assert_eq!(reply.status, 200);
            assert_eq!(reply.header("content-type"), Some("audio/flac"));
            assert_eq!(reply.body.as_ref(), [9, 8, 7]);
        }
    }
}

#[cfg(feature = "transcode")]
#[tokio::test]
async fn transcodes_with_ffmpeg_when_available() {
    let Some(ffmpeg) = which_ffmpeg() else {
        eprintln!("skipping: ffmpeg not found");
        return;
    };
    let fixture = Fixture::with_ffmpeg(Some(ffmpeg.clone()), |dir| {
        let wav = dir.join("tone.wav");
        sine_wav(&ffmpeg, &wav, 2, 44_100);
        vec![json!({
            "id": "tone", "title": "Tone", "artist": "A", "path": wav.to_string_lossy(),
            "durationMs": 2000,
        })]
    });
    // The whole body keeps the job's client while the short range ends.
    let tone = [("id", "tone"), ("format", "mp3"), ("maxBitRate", "128")];
    let (reply, _) = tokio::join!(
        fixture.raw("stream", &tone, headers(&[("range", "bytes=0-10")])),
        fixture.raw("stream", &tone, HeaderMap::new()),
    );
    // Being written or already whole, the copy answers ranges.
    assert_eq!(reply.status, 206);
    assert_eq!(reply.header("content-type"), Some("audio/mpeg"));
    assert_eq!(reply.header("content-length"), Some("11"));
    assert_eq!(reply.header("accept-ranges"), Some("bytes"));
    assert_eq!(reply.body.len(), 11);
    assert!(
        reply.body.starts_with(b"ID3") || reply.body.first() == Some(&0xFF),
        "an MP3 stream"
    );
    let copy = whole_copy(&fixture).await;
    let copy_len = std::fs::metadata(&copy).expect("copy").len();
    let reply = fixture
        .raw(
            "stream",
            &[("id", "tone"), ("format", "mp3"), ("maxBitRate", "128")],
            HeaderMap::new(),
        )
        .await;
    assert_eq!(reply.status, 200);
    assert_eq!(
        reply.header("content-length"),
        Some(copy_len.to_string().as_str()),
        "a whole copy has its exact length"
    );
    assert_eq!(reply.body.len() as u64, copy_len);
    let offset = fixture
        .raw(
            "stream",
            &[
                ("id", "tone"),
                ("format", "mp3"),
                ("maxBitRate", "128"),
                ("timeOffset", "1"),
            ],
            HeaderMap::new(),
        )
        .await;
    assert_eq!(offset.header("accept-ranges"), Some("none"));
    assert_eq!(offset.header("content-length"), None);
    assert!(
        offset.body.len() < reply.body.len(),
        "{} >= {}",
        offset.body.len(),
        reply.body.len()
    );
    let raw = fixture
        .raw(
            "stream",
            &[("id", "tone"), ("format", "raw")],
            HeaderMap::new(),
        )
        .await;
    assert_eq!(raw.header("content-type"), Some("audio/wav"));
}

/// A stand-in for ffmpeg that writes `abc` (to stdout for `pipe:1`), adds
/// its pid to `pids` and then runs until killed.
#[cfg(all(feature = "transcode", unix))]
fn endless_ffmpeg(dir: &Path, pids: &Path) -> PathBuf {
    use std::os::unix::fs::PermissionsExt;
    let path = dir.join("endless-ffmpeg");
    let script = format!(
        "#!/bin/sh\nfor arg; do out=$arg; done\n\
         if [ \"$out\" = pipe:1 ]; then printf abc; else printf abc > \"$out\"; fi\n\
         echo $$ >> '{}'\nexec sleep 60\n",
        pids.display()
    );
    std::fs::write(&path, script).expect("script");
    std::fs::set_permissions(&path, std::fs::Permissions::from_mode(0o755)).expect("chmod");
    path
}

/// The pids `endless_ffmpeg` wrote, waiting for `count` of them.
#[cfg(all(feature = "transcode", unix))]
async fn pids(path: &Path, count: usize) -> Vec<u32> {
    let deadline = Instant::now() + Duration::from_secs(10);
    loop {
        let pids: Vec<u32> = std::fs::read_to_string(path)
            .unwrap_or_default()
            .lines()
            .filter_map(|line| line.trim().parse().ok())
            .collect();
        if pids.len() >= count {
            return pids;
        }
        assert!(Instant::now() < deadline, "only {} ffmpeg runs", pids.len());
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
}

/// Whether process `pid` still runs (a zombie counts as gone).
#[cfg(all(feature = "transcode", unix))]
fn alive(pid: u32) -> bool {
    std::process::Command::new("ps")
        .args(["-o", "stat=", "-p", &pid.to_string()])
        .output()
        .map(|output| {
            let stat = String::from_utf8_lossy(&output.stdout);
            let stat = stat.trim();
            !stat.is_empty() && !stat.starts_with('Z')
        })
        .unwrap_or(false)
}

#[cfg(all(feature = "transcode", unix))]
async fn wait_until_gone(pid: u32, what: &str) {
    let deadline = Instant::now() + Duration::from_secs(5);
    while alive(pid) {
        assert!(Instant::now() < deadline, "{what}");
        tokio::time::sleep(Duration::from_millis(50)).await;
    }
}

#[cfg(all(feature = "transcode", unix))]
#[tokio::test]
async fn dropping_a_transcode_body_stops_ffmpeg() {
    let scripts = tempfile::tempdir().expect("dir");
    let pid_file = scripts.path().join("pids");
    let ffmpeg = endless_ffmpeg(scripts.path(), &pid_file);
    let fixture = Fixture::with_ffmpeg(Some(ffmpeg), |dir| {
        let audio = write_file(dir, "a.flac", &[9, 8, 7]);
        vec![json!({ "id": "s", "title": "T", "artist": "A", "path": audio, "durationMs": 2000 })]
    });
    // The cached copy first, then the live pipe a timeOffset gets.
    for (index, offset) in ["0", "1"].into_iter().enumerate() {
        let response = fixture
            .response(
                "stream",
                &[("id", "s"), ("format", "opus"), ("timeOffset", offset)],
                HeaderMap::new(),
            )
            .await;
        assert_eq!(response.status(), 200);
        let mut body = response.into_body();
        let frame = body.frame().await.expect("a frame").expect("data");
        assert_eq!(frame.into_data().expect("data").as_ref(), b"abc");
        let pid = pids(&pid_file, index + 1).await[index];
        assert!(alive(pid), "ffmpeg runs while streaming");
        drop(body);
        wait_until_gone(pid, "ffmpeg still running after the body was dropped").await;
    }
    // The stopped copy is not kept.
    let deadline = Instant::now() + Duration::from_secs(5);
    while std::fs::read_dir(transcode_dir(&fixture))
        .expect("cache dir")
        .next()
        .is_some()
    {
        assert!(Instant::now() < deadline, "the stopped copy is removed");
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
}

#[cfg(all(feature = "transcode", unix))]
async fn ask_mp3(fixture: &Fixture, id: String) -> HttpResponse {
    fixture
        .response(
            "stream",
            &[("id", &id), ("format", "mp3")],
            HeaderMap::new(),
        )
        .await
}

#[cfg(all(feature = "transcode", unix))]
#[tokio::test]
async fn only_a_few_transcodes_run_at_once() {
    let scripts = tempfile::tempdir().expect("dir");
    let pid_file = scripts.path().join("pids");
    let ffmpeg = endless_ffmpeg(scripts.path(), &pid_file);
    let songs = cache::MAX_JOBS + 1;
    let fixture = Fixture::with_ffmpeg(Some(ffmpeg), |dir| {
        (0..songs)
            .map(|index| {
                let audio = write_file(dir, &format!("{index}.flac"), &[9, 8, 7]);
                json!({
                    "id": format!("s{index}"), "title": "T", "artist": "A", "path": audio,
                    "durationMs": 2000,
                })
            })
            .collect()
    });
    let ids: Vec<String> = (0..songs).map(|index| format!("s{index}")).collect();
    let ask = |id: &str| ask_mp3(&fixture, id.to_owned());
    let mut playing = Vec::new();
    for id in &ids[..cache::MAX_JOBS] {
        playing.push(ask(id).await);
    }
    let first_pid = pids(&pid_file, cache::MAX_JOBS).await[0];
    // One more waits for a slot rather than starting another ffmpeg.
    let waiting = ask(&ids[cache::MAX_JOBS]);
    tokio::pin!(waiting);
    assert!(
        tokio::time::timeout(Duration::from_millis(800), &mut waiting)
            .await
            .is_err()
    );
    assert_eq!(pids(&pid_file, 0).await.len(), cache::MAX_JOBS);
    // The first listener skips on: its job stops and frees the slot.
    drop(playing.remove(0));
    let started = tokio::time::timeout(Duration::from_secs(10), &mut waiting)
        .await
        .expect("a slot frees once a job has no client");
    assert_eq!(started.status(), 200);
    assert_eq!(pids(&pid_file, songs).await.len(), songs);
    wait_until_gone(first_pid, "the skipped job still runs").await;
}

/// The folder transcoded copies are cached in.
#[cfg(feature = "transcode")]
fn transcode_dir(fixture: &Fixture) -> PathBuf {
    fixture.shared.config.temp_dir.join(cache::CACHE_DIR)
}

/// The fixture's one cached copy, once its job finished writing it.
#[cfg(feature = "transcode")]
async fn whole_copy(fixture: &Fixture) -> PathBuf {
    let dir = transcode_dir(fixture);
    let deadline = Instant::now() + Duration::from_secs(20);
    loop {
        let whole = std::fs::read_dir(&dir).ok().and_then(|entries| {
            entries
                .filter_map(Result::ok)
                .map(|entry| entry.path())
                .find(|path| path.extension().is_some_and(|ext| ext != "ok") && cache::cached(path))
        });
        if let Some(copy) = whole {
            return copy;
        }
        assert!(Instant::now() < deadline, "the copy was never finished");
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
}

/// A stand-in for ffmpeg that writes `abc` to its last argument, waits,
/// appends `def` and exits with `status`, counting its runs in `runs`.
#[cfg(all(feature = "transcode", unix))]
fn fake_ffmpeg(dir: &Path, runs: &Path, status: u8) -> PathBuf {
    use std::os::unix::fs::PermissionsExt;
    let path = dir.join("fake-ffmpeg");
    let script = format!(
        "#!/bin/sh\nfor arg; do out=$arg; done\necho run >> '{}'\n\
         printf abc > \"$out\"\nsleep 0.6\nprintf def >> \"$out\"\nexit {status}\n",
        runs.display()
    );
    std::fs::write(&path, script).expect("script");
    std::fs::set_permissions(&path, std::fs::Permissions::from_mode(0o755)).expect("chmod");
    path
}

/// A FLAC song of 2 s; asked as MP3 it becomes a 320k transcode whose
/// estimated length is 2 * 320 * 125 * 1.01 + 16 KiB.
#[cfg(all(feature = "transcode", unix))]
fn fake_fixture(status: u8) -> (Fixture, PathBuf, tempfile::TempDir) {
    let scripts = tempfile::tempdir().expect("dir");
    let runs = scripts.path().join("runs");
    let ffmpeg = fake_ffmpeg(scripts.path(), &runs, status);
    let fixture = Fixture::with_ffmpeg(Some(ffmpeg), |dir| {
        let audio = write_file(dir, "a.flac", &[9, 8, 7]);
        vec![json!({
            "id": "s", "title": "T", "artist": "A", "path": audio, "durationMs": 2000,
        })]
    });
    (fixture, runs, scripts)
}

#[cfg(all(feature = "transcode", unix))]
const FAKE_ESTIMATE: u64 = 80_800 + 16 * 1024;

#[cfg(all(feature = "transcode", unix))]
fn runs(path: &Path) -> usize {
    std::fs::read_to_string(path).map_or(0, |text| text.lines().count())
}

#[cfg(all(feature = "transcode", unix))]
#[tokio::test]
async fn a_copy_being_written_announces_its_estimate_and_waits_for_ranges() {
    let (fixture, runs_file, _scripts) = fake_fixture(0);
    let mp3 = [("id", "s"), ("format", "mp3")];
    // Bytes 3..=5 are written only after the first ones: the read waits.
    let (waiting, padded, whole) = tokio::join!(
        fixture.raw("stream", &mp3, headers(&[("range", "bytes=3-5")])),
        fixture.raw("stream", &mp3, headers(&[("range", "bytes=0-9")])),
        fixture.raw("stream", &mp3, HeaderMap::new()),
    );
    assert_eq!(runs(&runs_file), 1, "one job serves every request");
    assert_eq!(waiting.status, 206);
    assert_eq!(waiting.header("accept-ranges"), Some("bytes"));
    assert_eq!(
        waiting.header("content-range"),
        Some(format!("bytes 3-5/{FAKE_ESTIMATE}").as_str())
    );
    assert_eq!(waiting.body.as_ref(), b"def");
    // Past what ffmpeg wrote, up to the range's end, come zeros.
    assert_eq!(padded.status, 206);
    assert_eq!(padded.body.as_ref(), b"abcdef\0\0\0\0");
    assert_eq!(whole.status, 200);
    assert_eq!(
        whole.header("content-length"),
        Some(FAKE_ESTIMATE.to_string().as_str())
    );
    assert_eq!(whole.body.len() as u64, FAKE_ESTIMATE);
    assert!(whole.body.starts_with(b"abcdef"));
    assert!(whole.body[6..].iter().all(|byte| *byte == 0));

    // Whole now: served as a file, with its real length.
    let copy = whole_copy(&fixture).await;
    assert_eq!(copy.extension().and_then(|ext| ext.to_str()), Some("mp3"));
    let cached = fixture.raw("stream", &mp3, HeaderMap::new()).await;
    assert_eq!(cached.status, 200);
    assert_eq!(cached.header("content-type"), Some("audio/mpeg"));
    assert_eq!(cached.header("content-length"), Some("6"));
    assert_eq!(cached.body.as_ref(), b"abcdef");
    let part = fixture
        .raw("stream", &mp3, headers(&[("range", "bytes=2-3")]))
        .await;
    assert_eq!(part.status, 206);
    assert_eq!(part.header("content-range"), Some("bytes 2-3/6"));
    assert_eq!(part.body.as_ref(), b"cd");
    let beyond = fixture
        .raw("stream", &mp3, headers(&[("range", "bytes=9-")]))
        .await;
    assert_eq!(beyond.status, 416);
    assert_eq!(beyond.header("content-range"), Some("bytes */6"));
    assert_eq!(runs(&runs_file), 1, "a whole copy is not transcoded again");
}

#[cfg(all(feature = "transcode", unix))]
#[tokio::test]
async fn an_estimate_past_the_copy_is_padded_and_an_unsatisfiable_range_answers_416() {
    let (fixture, _, _scripts) = fake_fixture(0);
    let mp3 = [("id", "s"), ("format", "mp3")];
    let last = FAKE_ESTIMATE - 1;
    let (tail, beyond) = tokio::join!(
        fixture.raw("stream", &mp3, headers(&[("range", "bytes=-4")])),
        fixture.raw(
            "stream",
            &mp3,
            headers(&[("range", &format!("bytes={FAKE_ESTIMATE}-"))])
        ),
    );
    assert_eq!(tail.status, 206);
    assert_eq!(
        tail.header("content-range"),
        Some(format!("bytes {}-{last}/{FAKE_ESTIMATE}", last - 3).as_str())
    );
    assert_eq!(tail.body.as_ref(), [0, 0, 0, 0]);
    assert_eq!(beyond.status, 416);
    assert_eq!(
        beyond.header("content-range"),
        Some(format!("bytes */{FAKE_ESTIMATE}").as_str())
    );
}

#[cfg(all(feature = "transcode", unix))]
#[tokio::test]
async fn a_failed_transcode_leaves_no_copy_and_runs_again() {
    let (fixture, runs_file, _scripts) = fake_fixture(1);
    let mp3 = [("id", "s"), ("format", "mp3")];
    let response = fixture.response("stream", &mp3, HeaderMap::new()).await;
    // The first bytes came before the failure, so the estimate was sent;
    // the body then ends in an error, not in padding.
    assert_eq!(response.status(), 200);
    let mut body = response.into_body();
    let mut received = Vec::new();
    let failed = loop {
        match body.frame().await {
            Some(Ok(frame)) => received.extend_from_slice(&frame.into_data().expect("data")),
            Some(Err(_)) => break true,
            None => break false,
        }
    };
    assert!(failed, "the body fails");
    assert_eq!(received, b"abcdef");
    let deadline = Instant::now() + Duration::from_secs(10);
    while std::fs::read_dir(transcode_dir(&fixture))
        .expect("cache dir")
        .next()
        .is_some()
    {
        assert!(Instant::now() < deadline, "the failed copy is removed");
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    let again = fixture.response("stream", &mp3, HeaderMap::new()).await;
    assert_eq!(runs(&runs_file), 2, "a failed copy is transcoded again");
    assert_eq!(again.status(), 200);
}

#[cfg(all(feature = "transcode", unix))]
#[tokio::test]
async fn a_transcode_that_writes_nothing_answers_an_error() {
    use std::os::unix::fs::PermissionsExt;
    let scripts = tempfile::tempdir().expect("dir");
    let ffmpeg = scripts.path().join("broken-ffmpeg");
    std::fs::write(&ffmpeg, "#!/bin/sh\nexit 1\n").expect("script");
    std::fs::set_permissions(&ffmpeg, std::fs::Permissions::from_mode(0o755)).expect("chmod");
    let fixture = Fixture::with_ffmpeg(Some(ffmpeg), |dir| {
        let audio = write_file(dir, "a.flac", &[9, 8, 7]);
        vec![json!({ "id": "s", "title": "T", "artist": "A", "path": audio, "durationMs": 2000 })]
    });
    for offset in ["0", "1"] {
        let reply = fixture
            .raw(
                "stream",
                &[("id", "s"), ("format", "mp3"), ("timeOffset", offset)],
                HeaderMap::new(),
            )
            .await;
        // Never the FLAC under the MP3 the client asked for.
        assert_eq!(reply.status, 500, "timeOffset {offset}");
        assert_ne!(reply.header("content-type"), Some("audio/flac"));
        assert_ne!(reply.body.as_ref(), [9, 8, 7]);
    }
    assert!(
        std::fs::read_dir(transcode_dir(&fixture))
            .expect("cache dir")
            .next()
            .is_none(),
        "no copy is kept"
    );
}

#[cfg(feature = "transcode")]
#[test]
fn copies_are_keyed_by_file_codec_and_rate() {
    let dir = tempfile::tempdir().expect("dir");
    let song = dir.path().join("a.flac");
    std::fs::write(&song, b"one").expect("song");
    let at = |codec, kbps| {
        let plan = Transcode {
            codec,
            kbps,
            offset_secs: None,
        };
        cache::cache_path(dir.path(), &song, &plan).expect("path")
    };
    let mp3 = at(Codec::Mp3, 320);
    assert_eq!(mp3, at(Codec::Mp3, 320));
    assert_eq!(mp3.extension().and_then(|ext| ext.to_str()), Some("mp3"));
    assert_ne!(mp3, at(Codec::Mp3, 128));
    let opus = at(Codec::Opus, 320);
    assert_eq!(opus.extension().and_then(|ext| ext.to_str()), Some("opus"));
    assert_ne!(
        mp3.file_stem(),
        opus.file_stem(),
        "the codec is part of the key"
    );
    std::fs::write(&song, b"longer").expect("song changes");
    assert_ne!(mp3, at(Codec::Mp3, 320), "a changed file gets a new copy");
}

#[cfg(feature = "transcode")]
#[test]
fn estimates_allow_for_each_codec_overshoot() {
    let plan = |codec, kbps| Transcode {
        codec,
        kbps,
        offset_secs: None,
    };
    assert_eq!(cache::estimated_size(0, &plan(Codec::Mp3, 320)), 0);
    assert_eq!(
        cache::estimated_size(10_000, &plan(Codec::Mp3, 128)),
        161_600 + 16_384
    );
    // 16000 bytes a second, a 27-byte Ogg page and two lacing bytes for
    // each of 50 packets.
    assert_eq!(
        cache::estimated_size(10_000, &plan(Codec::Opus, 128)),
        161_270 + 16_384
    );
    assert_eq!(
        cache::estimated_size(10_000, &plan(Codec::Opus, 256)),
        321_770 + 16_384
    );
    assert_eq!(
        cache::estimated_size(10_000, &plan(Codec::Aac, 128)),
        179_200 + 16_384
    );
}

#[cfg(feature = "transcode")]
#[test]
fn trimming_removes_the_least_recently_played_copies() {
    use std::time::SystemTime;
    let dir = tempfile::tempdir().expect("dir");
    let now = SystemTime::now();
    let copy = |index: u64| {
        let path = dir.path().join(format!("{index}.mp3"));
        std::fs::write(&path, b"x").expect("copy");
        std::fs::write(dir.path().join(format!("{index}.mp3.ok")), b"").expect("marker");
        std::fs::File::options()
            .write(true)
            .open(&path)
            .expect("open")
            .set_modified(now - Duration::from_secs(100 - index))
            .expect("mtime");
        path
    };
    let paths: Vec<PathBuf> = (0..6).map(copy).collect();
    cache::trim(dir.path(), 3, u64::MAX);
    let kept: Vec<bool> = paths.iter().map(|path| path.exists()).collect();
    // The oldest three go.
    assert_eq!(kept, [false, false, false, true, true, true]);
    assert!(!dir.path().join("1.mp3.ok").exists(), "its marker goes too");
    assert!(dir.path().join("3.mp3.ok").exists());
    assert!(cache::cached(&paths[5]));
    assert!(!cache::cached(&paths[1]));
    // The byte cap counts too: two one-byte copies fit in two bytes.
    cache::trim(dir.path(), 300, 2);
    let kept: Vec<bool> = paths.iter().map(|path| path.exists()).collect();
    assert_eq!(kept, [false, false, false, false, true, true]);
}

#[cfg(feature = "transcode")]
#[test]
fn trimming_removes_half_written_copies_no_job_writes() {
    use std::time::SystemTime;
    let dir = tempfile::tempdir().expect("dir");
    let half = |name: &str, age: u64| {
        let path = dir.path().join(name);
        std::fs::write(&path, b"half").expect("copy");
        std::fs::File::options()
            .write(true)
            .open(&path)
            .expect("open")
            .set_modified(SystemTime::now() - Duration::from_secs(age))
            .expect("mtime");
        path
    };
    let left_over = half("left.opus", 120);
    let written = half("written.opus", 120);
    let fresh = half("fresh.opus", 0);
    let orphan = dir.path().join("gone.mp3.ok");
    std::fs::write(&orphan, b"").expect("marker");
    let _job = cache::pretend_running(&written);
    cache::trim(dir.path(), 300, u64::MAX);
    assert!(!left_over.exists(), "a copy no job writes goes");
    assert!(written.exists(), "a job's copy stays");
    assert!(fresh.exists(), "a copy just started stays");
    assert!(!orphan.exists(), "a marker without its copy goes");
}

#[cfg(feature = "transcode")]
#[tokio::test]
async fn the_transcode_cache_is_cleaned_at_start() {
    let with = Fixture::with_ffmpeg(Some(PathBuf::from("/usr/bin/ffmpeg")), |_| Vec::new());
    let dir = transcode_dir(&with);
    std::fs::create_dir_all(&dir).expect("dir");
    let whole = dir.join("a.mp3");
    std::fs::write(&whole, b"x").expect("copy");
    std::fs::write(dir.join("a.mp3.ok"), b"").expect("marker");
    std::fs::write(dir.join("b.mp3.ok"), b"").expect("orphan marker");
    crate::subsonic::clean_transcode_cache(&with.shared.config);
    assert!(
        cache::cached(&whole),
        "a whole copy within the limits stays"
    );
    assert!(!dir.join("b.mp3.ok").exists());
    // Without ffmpeg the copies are of no use.
    let without = Fixture::new(|_| Vec::new());
    let dir = transcode_dir(&without);
    std::fs::create_dir_all(&dir).expect("dir");
    std::fs::write(dir.join("a.mp3"), b"x").expect("copy");
    crate::subsonic::clean_transcode_cache(&without.shared.config);
    assert!(!dir.exists());
}

/// Real ffmpeg: the zeros padding a CBR Opus copy still being written stay
/// within the last 64 KiB, where Ogg players look for the duration.
#[cfg(feature = "transcode")]
#[tokio::test]
async fn opus_estimates_pad_less_than_an_ogg_page_search() {
    let Some(ffmpeg) = which_ffmpeg() else {
        eprintln!("skipping: ffmpeg not found");
        return;
    };
    let dir = tempfile::tempdir().expect("dir");
    let noise = dir.path().join("noise.wav");
    let status = std::process::Command::new(&ffmpeg)
        .args(["-nostdin", "-loglevel", "error", "-f", "lavfi", "-i"])
        .arg("anoisesrc=d=60:c=pink:r=44100")
        .args(["-ac", "2", "-y"])
        .arg(&noise)
        .status()
        .expect("ffmpeg runs");
    assert!(status.success());
    for kbps in [96, 128, 256] {
        let plan = Transcode {
            codec: Codec::Opus,
            kbps,
            offset_secs: None,
        };
        let out = dir.path().join(format!("{kbps}.opus"));
        let status = std::process::Command::new(&ffmpeg)
            .args(ffmpeg_args(&noise, &plan, out.as_os_str()))
            .status()
            .expect("ffmpeg runs");
        assert!(status.success());
        let real = std::fs::metadata(&out).expect("copy").len();
        let estimate = cache::estimated_size(60_000, &plan);
        assert!(
            estimate > real && estimate - real < 64 * 1024,
            "{kbps} kb/s: estimate {estimate}, real {real}"
        );
    }
}

#[cfg(feature = "transcode")]
#[tokio::test]
async fn transcode_offset_is_announced_only_with_ffmpeg() {
    let names = |value: &Value| -> Vec<String> {
        value
            .as_array()
            .expect("list")
            .iter()
            .filter_map(|item| item["name"].as_str().map(str::to_owned))
            .collect()
    };
    let without = Fixture::new(|_| Vec::new())
        .ok("getOpenSubsonicExtensions", &[], "openSubsonicExtensions")
        .await;
    assert!(!names(&without).contains(&"transcodeOffset".to_owned()));
    let with = Fixture::with_ffmpeg(Some(PathBuf::from("/usr/bin/ffmpeg")), |_| Vec::new())
        .ok("getOpenSubsonicExtensions", &[], "openSubsonicExtensions")
        .await;
    assert!(names(&with).contains(&"transcodeOffset".to_owned()));
}
