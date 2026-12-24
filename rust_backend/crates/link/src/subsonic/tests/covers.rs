use super::*;
use crate::subsonic::covers::{
    CACHE_DIR, Resizes, TRIM_SLACK, count_stored, embeds_picture, read_picture, trim_cache,
};
use std::io::{Cursor, Read, Seek, SeekFrom};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::time::Duration;

fn cached_files(fixture: &Fixture) -> Vec<PathBuf> {
    std::fs::read_dir(fixture.shared.config.temp_dir.join(CACHE_DIR))
        .map(|entries| {
            entries
                .filter_map(Result::ok)
                .map(|entry| entry.path())
                .collect()
        })
        .unwrap_or_default()
}

#[tokio::test]
async fn cover_art_serves_the_original_for_album_song_and_artist_ids() {
    let fixture = library();
    let original = png(64, 32);
    for id in [
        fixture.album_id("l:1"),
        "l:1".to_owned(),
        "l:2".to_owned(),
        fixture.artist_id("The Band"),
    ] {
        let reply = fixture
            .raw("getCoverArt", &[("id", &id)], HeaderMap::new())
            .await;
        assert_eq!(reply.status, 200, "{id}");
        assert_eq!(reply.header("content-type"), Some("image/png"));
        assert_eq!(reply.body.as_ref(), original.as_slice());
        assert!(reply.header("etag").is_some());
    }
    assert!(cached_files(&fixture).is_empty(), "no size, no cache");
}

#[tokio::test]
async fn cover_art_resizes_to_jpeg_keeping_the_aspect_ratio_and_caches() {
    let fixture = library();
    let id = fixture.album_id("l:1");
    let reply = fixture
        .raw(
            "getCoverArt",
            &[("id", &id), ("size", "16")],
            HeaderMap::new(),
        )
        .await;
    assert_eq!(reply.status, 200);
    assert_eq!(reply.header("content-type"), Some("image/jpeg"));
    assert!(reply.body.starts_with(&[0xFF, 0xD8, 0xFF]));
    let image = image::load_from_memory(&reply.body).expect("decodes");
    assert_eq!((image.width(), image.height()), (16, 8));
    let cached = cached_files(&fixture);
    assert_eq!(cached.len(), 1);
    assert_eq!(
        std::fs::read(&cached[0]).expect("cache file"),
        reply.body.as_ref()
    );
    let modified = std::fs::metadata(&cached[0])
        .and_then(|meta| meta.modified())
        .expect("mtime");
    let again = fixture
        .raw(
            "getCoverArt",
            &[("id", &id), ("size", "16")],
            HeaderMap::new(),
        )
        .await;
    assert_eq!(again.body, reply.body);
    assert_eq!(cached_files(&fixture), cached);
    assert_eq!(
        std::fs::metadata(&cached[0])
            .and_then(|meta| meta.modified())
            .expect("mtime"),
        modified,
        "served from the cache"
    );
    let larger = fixture
        .raw(
            "getCoverArt",
            &[("id", &id), ("size", "500")],
            HeaderMap::new(),
        )
        .await;
    assert_eq!(
        larger.header("content-type"),
        Some("image/png"),
        "never upscaled"
    );
    assert_eq!(cached_files(&fixture).len(), 1);
}

#[tokio::test]
async fn cover_art_answers_304_for_a_matching_etag() {
    let fixture = library();
    let id = fixture.album_id("l:1");
    let first = fixture
        .raw("getCoverArt", &[("id", &id)], HeaderMap::new())
        .await;
    let etag = first.header("etag").expect("etag").to_owned();
    let cached = fixture
        .raw(
            "getCoverArt",
            &[("id", &id)],
            headers(&[("if-none-match", &etag)]),
        )
        .await;
    assert_eq!(cached.status, 304);
    assert!(cached.body.is_empty());
    let resized = fixture
        .raw(
            "getCoverArt",
            &[("id", &id), ("size", "16")],
            headers(&[("if-none-match", &etag)]),
        )
        .await;
    assert_eq!(resized.status, 200, "a different size has a different tag");
}

#[tokio::test]
async fn cover_art_without_an_image_is_error_70_with_http_404() {
    let fixture = library();
    for id in ["l:40", "l:10", "unknown", &fixture.album_id("l:10")] {
        let reply = fixture
            .raw(
                "getCoverArt",
                &[("f", "json"), ("id", id)],
                HeaderMap::new(),
            )
            .await;
        assert_eq!(reply.status, 404, "{id}");
        assert_eq!(reply.subsonic()["error"]["code"], 70);
    }
    let xml = fixture
        .raw("getCoverArt", &[("id", "unknown")], HeaderMap::new())
        .await;
    assert_eq!(xml.status, 404);
    assert!(xml.text().contains("code=\"70\""));
    let gone = Fixture::new(|dir| {
        vec![json!({
            "id": "s", "title": "T", "artist": "A", "path": "/m/s.flac",
            "coverPath": dir.join("deleted.jpg").to_string_lossy(),
        })]
    });
    let reply = gone
        .raw(
            "getCoverArt",
            &[("f", "json"), ("id", "s")],
            HeaderMap::new(),
        )
        .await;
    assert_eq!(reply.status, 404);
}

#[tokio::test]
async fn undecodable_covers_are_served_as_they_are() {
    let fixture = Fixture::new(|dir| {
        let cover = write_file(dir, "cover.jpg", b"\xFF\xD8\xFFnot really a jpeg");
        vec![
            json!({ "id": "s", "title": "T", "artist": "A", "path": "/m/s.flac", "coverPath": cover }),
        ]
    });
    let reply = fixture
        .raw(
            "getCoverArt",
            &[("id", "s"), ("size", "32")],
            HeaderMap::new(),
        )
        .await;
    assert_eq!(reply.status, 200);
    assert_eq!(reply.header("content-type"), Some("image/jpeg"));
    assert_eq!(reply.body.as_ref(), b"\xFF\xD8\xFFnot really a jpeg");
}

#[tokio::test]
async fn a_cover_path_to_another_kind_of_file_is_not_served() {
    let fixture = Fixture::new(|dir| {
        let secret = write_file(dir, "cover.jpg", b"-----BEGIN EXAMPLE KEY-----");
        vec![
            json!({ "id": "s", "title": "T", "artist": "A", "path": "/m/s.flac", "coverPath": secret }),
        ]
    });
    let reply = fixture
        .raw("getCoverArt", &[("id", "s")], HeaderMap::new())
        .await;
    assert_eq!(reply.status, 404);
}

/// A minimal FLAC file: STREAMINFO, then `block` as the last metadata block
/// of type `kind`, then a frame sync code.
pub(super) fn flac(kind: u8, block: &[u8]) -> Vec<u8> {
    let mut bytes = b"fLaC".to_vec();
    bytes.extend_from_slice(&[0, 0, 0, 34]);
    bytes.extend_from_slice(&[0; 34]);
    let length = u32::try_from(block.len())
        .expect("block length")
        .to_be_bytes();
    bytes.push(0x80 | kind);
    bytes.extend_from_slice(&length[1..]);
    bytes.extend_from_slice(block);
    bytes.extend_from_slice(&[0xFF, 0xF8, 0, 0]);
    bytes
}

/// A FLAC PICTURE block holding `image` as the front cover.
fn picture_block(image: &[u8]) -> Vec<u8> {
    let mime = b"image/png";
    let mut block = Vec::new();
    block.extend_from_slice(&3u32.to_be_bytes());
    block.extend_from_slice(&u32::try_from(mime.len()).expect("mime").to_be_bytes());
    block.extend_from_slice(mime);
    block.extend_from_slice(&0u32.to_be_bytes());
    block.extend_from_slice(&[0; 16]);
    block.extend_from_slice(&u32::try_from(image.len()).expect("image").to_be_bytes());
    block.extend_from_slice(image);
    block
}

/// A FLAC with `image` embedded, and one of the same length without a
/// picture (a PADDING block instead).
pub(super) fn flac_pair(image: &[u8]) -> (Vec<u8>, Vec<u8>) {
    let picture = picture_block(image);
    (flac(6, &picture), flac(1, &vec![0; picture.len()]))
}

#[tokio::test]
async fn cover_art_serves_a_picture_embedded_in_the_audio_file() {
    let original = png(40, 20);
    let fixture = Fixture::new(|dir| {
        let (with, without) = flac_pair(&original);
        let bare = write_file(dir, "1.flac", &without);
        let embedded = write_file(dir, "2.flac", &with);
        vec![
            json!({ "id": "s1", "title": "One", "artist": "A", "album": "X", "track": 1, "path": bare }),
            json!({ "id": "s2", "title": "Two", "artist": "A", "album": "X", "track": 2, "path": embedded }),
        ]
    });
    let album = fixture.album_id("s1");
    let artist = fixture.artist_id("A");
    let song = fixture.ok("getSong", &[("id", "s1")], "song").await;
    assert_eq!(song["coverArt"], album.as_str());
    for id in [album.as_str(), "s1", "s2", artist.as_str()] {
        let reply = fixture
            .raw("getCoverArt", &[("id", id)], HeaderMap::new())
            .await;
        assert_eq!(reply.status, 200, "{id}");
        assert_eq!(reply.header("content-type"), Some("image/png"));
        assert_eq!(reply.body.as_ref(), original.as_slice(), "{id}");
    }
    let cached = cached_files(&fixture);
    assert_eq!(cached.len(), 1, "{cached:?}");
    assert_eq!(cached[0].extension().and_then(|e| e.to_str()), Some("png"));
    let resized = fixture
        .raw(
            "getCoverArt",
            &[("id", &album), ("size", "10")],
            HeaderMap::new(),
        )
        .await;
    assert_eq!(resized.status, 200);
    assert_eq!(resized.header("content-type"), Some("image/jpeg"));
    let image = image::load_from_memory(&resized.body).expect("decodes");
    assert_eq!((image.width(), image.height()), (10, 5));
    assert_eq!(cached_files(&fixture).len(), 2);
}

#[tokio::test]
async fn cover_art_without_any_picture_is_404_and_remembered() {
    let original = png(8, 8);
    let (with, without) = flac_pair(&original);
    let fixture = Fixture::new(|dir| {
        let bare = write_file(dir, "bare.flac", &without);
        vec![json!({ "id": "s", "title": "T", "artist": "A", "album": "X", "path": bare })]
    });
    let path = fixture.catalog().song("s").expect("song").path.clone();
    let missing = json_cover(&fixture, "s").await;
    assert_eq!(missing.status, 404);
    assert_eq!(missing.subsonic()["error"]["code"], 70);

    // Same path, size and mtime: not read again.
    let modified = std::fs::metadata(&path)
        .and_then(|meta| meta.modified())
        .expect("mtime");
    std::fs::write(&path, &with).expect("rewrite");
    let set_mtime = |time: std::time::SystemTime| {
        std::fs::File::options()
            .write(true)
            .open(&path)
            .and_then(|file| file.set_modified(time))
            .expect("set mtime");
    };
    set_mtime(modified);
    assert_eq!(json_cover(&fixture, "s").await.status, 404, "remembered");

    set_mtime(modified + std::time::Duration::from_secs(5));
    let found = json_cover(&fixture, "s").await;
    assert_eq!(found.status, 200);
    assert_eq!(found.body.as_ref(), original.as_slice());
    assert_eq!(cached_files(&fixture).len(), 1);
}

#[test]
fn embeds_picture_tells_files_with_a_picture_from_the_rest() {
    let dir = tempfile::tempdir().expect("temp dir");
    let (with, without) = flac_pair(&png(8, 8));
    let embedded = write_file(dir.path(), "with.FLAC", &with);
    let bare = write_file(dir.path(), "bare.flac", &without);
    let other = write_file(dir.path(), "song.xyz", &with);
    assert_eq!(embeds_picture(Path::new(&embedded)), Some(true));
    assert_eq!(embeds_picture(Path::new(&bare)), Some(false));
    // A format the server cannot read pictures from has none to serve.
    assert_eq!(embeds_picture(Path::new(&other)), Some(false));
    assert_eq!(embeds_picture(&dir.path().join("gone.flac")), None);
    assert_eq!(embeds_picture(dir.path()), None);
}

/// Bytes whose reads fail from `after` on, like a disk that went away.
struct Failing {
    bytes: Cursor<Vec<u8>>,
    after: u64,
}

impl Read for Failing {
    fn read(&mut self, buffer: &mut [u8]) -> std::io::Result<usize> {
        let left = self.after.saturating_sub(self.bytes.position());
        if left == 0 {
            return Err(std::io::Error::other("disk gone"));
        }
        let take = buffer
            .len()
            .min(usize::try_from(left).unwrap_or(usize::MAX));
        self.bytes.read(&mut buffer[..take])
    }
}

impl Seek for Failing {
    fn seek(&mut self, position: SeekFrom) -> std::io::Result<u64> {
        self.bytes.seek(position)
    }
}

#[test]
fn a_failed_read_is_not_a_file_without_a_picture() {
    let (with, without) = flac_pair(&png(8, 8));
    assert!(matches!(
        read_picture(Cursor::new(with.clone()), "flac"),
        Ok(Some(_))
    ));
    assert!(matches!(
        read_picture(Cursor::new(without), "flac"),
        Ok(None)
    ));
    let failing = Failing {
        bytes: Cursor::new(with),
        after: 12,
    };
    assert!(read_picture(failing, "flac").is_err(), "not remembered");
}

#[tokio::test]
async fn a_missing_cover_file_falls_back_to_the_embedded_picture() {
    let original = png(40, 20);
    let fixture = Fixture::new(|dir| {
        let (with, _) = flac_pair(&original);
        let embedded = write_file(dir, "1.flac", &with);
        vec![json!({
            "id": "s1", "title": "One", "artist": "A", "album": "X", "path": embedded,
            "coverPath": dir.join("pruned.jpg").to_string_lossy(),
        })]
    });
    let album = fixture.album_id("s1");
    for id in ["s1", album.as_str()] {
        let reply = json_cover(&fixture, id).await;
        assert_eq!(reply.status, 200, "{id}");
        assert_eq!(reply.header("content-type"), Some("image/png"));
        assert_eq!(reply.body.as_ref(), original.as_slice(), "{id}");
    }
    let resized = small_cover(&fixture, "s1", HeaderMap::new()).await;
    assert_eq!(resized.status, 200);
    let image = image::load_from_memory(&resized.body).expect("decodes");
    assert_eq!((image.width(), image.height()), (10, 5));
}

#[tokio::test]
async fn a_missing_song_cover_file_falls_back_to_the_album_cover_file() {
    let original = png(24, 24);
    let fixture = Fixture::new(|dir| {
        let (_, without) = flac_pair(&original);
        let bare = write_file(dir, "bare.flac", &without);
        let cover = write_file(dir, "album.png", &original);
        vec![
            json!({ "id": "s1", "title": "One", "artist": "A", "album": "X", "track": 1,
                    "path": bare, "coverPath": cover }),
            json!({ "id": "s2", "title": "Two", "artist": "A", "album": "X", "track": 2,
                    "path": bare, "coverPath": dir.join("pruned.jpg").to_string_lossy() }),
        ]
    });
    let reply = json_cover(&fixture, "s2").await;
    assert_eq!(reply.status, 200);
    assert_eq!(reply.body.as_ref(), original.as_slice());
    let album = json_cover(&fixture, &fixture.album_id("s1")).await;
    assert_eq!(album.header("etag"), reply.header("etag"), "one image");
}

#[tokio::test]
async fn an_extracted_picture_keeps_its_etag_and_resized_copy_once_trimmed() {
    let original = png(40, 20);
    let fixture = Fixture::new(|dir| {
        let (with, _) = flac_pair(&original);
        let embedded = write_file(dir, "1.flac", &with);
        vec![json!({ "id": "s1", "title": "One", "artist": "A", "album": "X", "path": embedded })]
    });
    let album = fixture.album_id("s1");
    let first = small_cover(&fixture, &album, HeaderMap::new()).await;
    assert_eq!(first.status, 200);
    let etag = first.header("etag").expect("etag").to_owned();
    let song = small_cover(&fixture, "s1", HeaderMap::new()).await;
    assert_eq!(
        song.header("etag"),
        Some(etag.as_str()),
        "both ids, one image"
    );
    assert_eq!(song.body, first.body);
    let cached = cached_files(&fixture);
    assert_eq!(
        cached.len(),
        2,
        "the extracted picture and one resized copy"
    );

    // The cache trims the extracted picture (it is the oldest).
    let extracted = cached
        .iter()
        .find(|path| path.extension().and_then(|e| e.to_str()) == Some("png"))
        .expect("extracted picture");
    std::fs::remove_file(extracted).expect("trim");
    let revalidated = small_cover(&fixture, &album, headers(&[("if-none-match", &etag)])).await;
    assert_eq!(revalidated.status, 304, "the same image keeps its tag");
    let again = small_cover(&fixture, "s1", HeaderMap::new()).await;
    assert_eq!(again.header("etag"), Some(etag.as_str()));
    assert_eq!(again.body, first.body);
    assert_eq!(cached_files(&fixture).len(), 2, "no second resized copy");
}

/// `getCoverArt` of `id` at size 10.
async fn small_cover(fixture: &Fixture, id: &str, headers: HeaderMap) -> Reply {
    fixture
        .raw("getCoverArt", &[("id", id), ("size", "10")], headers)
        .await
}

pub(super) async fn json_cover(fixture: &Fixture, id: &str) -> Reply {
    fixture
        .raw(
            "getCoverArt",
            &[("f", "json"), ("id", id)],
            HeaderMap::new(),
        )
        .await
}

#[test]
fn trim_cache_removes_the_oldest_covers() {
    let dir = tempfile::tempdir().expect("temp dir");
    let base = std::time::SystemTime::now() - std::time::Duration::from_secs(100);
    for index in 0..5u64 {
        let path = dir.path().join(format!("{index}.jpg"));
        std::fs::write(&path, [0]).expect("write");
        let file = std::fs::File::options()
            .write(true)
            .open(&path)
            .expect("open");
        file.set_modified(base + std::time::Duration::from_secs(index))
            .expect("set mtime");
    }
    std::fs::write(dir.path().join("note.txt"), [0]).expect("write");
    trim_cache(dir.path(), 2);
    let mut left: Vec<String> = std::fs::read_dir(dir.path())
        .expect("list")
        .filter_map(Result::ok)
        .map(|entry| entry.file_name().to_string_lossy().into_owned())
        .collect();
    left.sort();
    assert_eq!(left, ["3.jpg", "4.jpg", "note.txt"]);
}

#[test]
fn the_cover_cache_is_listed_again_only_past_the_slack() {
    let dir = tempfile::tempdir().expect("temp dir");
    let covers = || {
        std::fs::read_dir(dir.path())
            .expect("list")
            .filter_map(Result::ok)
            .count()
    };
    let store = |index: usize| {
        std::fs::write(dir.path().join(format!("{index}.jpg")), [0]).expect("write");
        count_stored(dir.path(), 2);
    };
    std::fs::write(dir.path().join("old.jpg"), [0]).expect("write");
    std::fs::write(dir.path().join("older.jpg"), [0]).expect("write");
    store(0);
    assert_eq!(covers(), 2, "the first cover lists and trims");
    for index in 1..=TRIM_SLACK {
        store(index);
    }
    assert_eq!(covers(), 2 + TRIM_SLACK, "not listed again");
    store(TRIM_SLACK + 1);
    assert_eq!(covers(), 2, "trimmed once past the slack");
    for index in 0..10 * TRIM_SLACK {
        store(TRIM_SLACK + 2 + index);
        assert!(covers() <= 2 + TRIM_SLACK, "stays bounded");
    }
}

#[tokio::test]
async fn identical_resizes_share_one_run() {
    static RUNS: AtomicUsize = AtomicUsize::new(0);
    let resizes = Resizes::new(2);
    let target = PathBuf::from("/cache/same.jpg");
    let made = futures_util::future::join_all((0..8).map(|_| {
        let resizes = &resizes;
        let target = target.clone();
        async move {
            let made = target.clone();
            resizes
                .run(&target, move || {
                    RUNS.fetch_add(1, Ordering::SeqCst);
                    std::thread::sleep(Duration::from_millis(100));
                    Some((made, "image/jpeg"))
                })
                .await
        }
    }))
    .await;
    assert_eq!(RUNS.load(Ordering::SeqCst), 1);
    assert!(
        made.iter()
            .all(|made| made == &Some((target.clone(), "image/jpeg")))
    );
}

#[tokio::test]
async fn resizes_run_at_most_two_at_once() {
    static RUNNING: AtomicUsize = AtomicUsize::new(0);
    static PEAK: AtomicUsize = AtomicUsize::new(0);
    let resizes = Resizes::new(2);
    futures_util::future::join_all((0..8).map(|index| {
        let target = PathBuf::from(format!("/cache/{index}.jpg"));
        let resizes = &resizes;
        async move {
            resizes
                .run(&target, || {
                    let running = RUNNING.fetch_add(1, Ordering::SeqCst) + 1;
                    PEAK.fetch_max(running, Ordering::SeqCst);
                    std::thread::sleep(Duration::from_millis(50));
                    RUNNING.fetch_sub(1, Ordering::SeqCst);
                    None
                })
                .await
        }
    }))
    .await;
    assert_eq!(PEAK.load(Ordering::SeqCst), 2);
}

#[tokio::test]
async fn concurrent_requests_for_one_size_serve_one_resized_copy() {
    let fixture = library();
    let id = fixture.album_id("l:1");
    let params = [("id", id.as_str()), ("size", "16")];
    let replies = futures_util::future::join_all(
        (0..6).map(|_| fixture.raw("getCoverArt", &params, HeaderMap::new())),
    )
    .await;
    let cached = cached_files(&fixture);
    assert_eq!(cached.len(), 1);
    let stored = std::fs::read(&cached[0]).expect("cache file");
    for reply in &replies {
        assert_eq!(reply.status, 200);
        assert_eq!(reply.header("content-type"), Some("image/jpeg"));
        assert_eq!(reply.body.as_ref(), stored.as_slice());
    }
}
