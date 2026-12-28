use mornye_core::tags::{read_audio_tags, read_file_metadata, read_library_metadata_with_cover};
use std::io::Cursor;

fn syncsafe(size: usize) -> [u8; 4] {
    [
        (size >> 21 & 127) as u8,
        (size >> 14 & 127) as u8,
        (size >> 7 & 127) as u8,
        (size & 127) as u8,
    ]
}

fn text_frame(id: &str, value: impl AsRef<[u8]>) -> Vec<u8> {
    let mut data = vec![3];
    data.extend(value.as_ref());
    let mut frame = id.as_bytes().to_vec();
    frame.extend(syncsafe(data.len()));
    frame.extend([0, 0]);
    frame.extend(data);
    frame
}

fn tag(frames: Vec<Vec<u8>>) -> Vec<u8> {
    let body: Vec<u8> = frames.concat();
    let mut tag = b"ID3\x04\0\0".to_vec();
    tag.extend(syncsafe(body.len()));
    tag.extend(body);
    tag
}

#[test]
fn id3v24_artist_frames_keep_every_value() {
    let source = tag(vec![
        text_frame("TIT2", "Song\0Ignored"),
        text_frame("TPE1", "Simon & Garfunkel\0Paul Simon\0paul simon\0"),
        text_frame("TPE2", "Album One\0Album Two"),
    ]);
    let tags = read_audio_tags(&mut Cursor::new(source), "mp3", &|| Ok(())).unwrap();
    assert_eq!(tags.title, "Song");
    assert_eq!(tags.artist, "Simon & Garfunkel, Paul Simon");
    assert_eq!(tags.album_artist, "Album One, Album Two");
}

#[test]
fn id3_single_artist_value_is_unchanged() {
    let source = tag(vec![text_frame("TPE1", "AC/DC")]);
    let tags = read_audio_tags(&mut Cursor::new(source), "mp3", &|| Ok(())).unwrap();
    assert_eq!(tags.artist, "AC/DC");
}

#[test]
fn mislabeled_utf8_keeps_western_and_unicode_credits_in_the_library_and_details() {
    // A tagger copied Windows bytes into a UTF-8 frame. The second artist
    // really is UTF-8, so decoding the whole frame as Latin-1 breaks it.
    let source = tag(vec![
        text_frame("TIT2", "Étude"),
        text_frame("TPE1", b"B\xfclow\0Zo\xc3\xab\0D\x92Angelo"),
        text_frame("TPE2", b"B\xfclow"),
    ]);
    let (row, _) = read_library_metadata_with_cover(
        &mut Cursor::new(&source),
        r"C:\Music\song.mp3",
        "song.mp3",
        "scan",
        0,
        &|| Ok(()),
    )
    .unwrap();
    let file = read_file_metadata(&mut Cursor::new(&source), "song.mp3", "", &|| Ok(())).unwrap();
    assert_eq!(row["trackName"], "Étude");
    assert_eq!(row["artistName"], "Bülow, Zoë, D’Angelo");
    assert_eq!(row["albumArtist"], "Bülow");
    assert_eq!(file["artist"], row["artistName"]);
    assert_eq!(file["album_artist"], row["albumArtist"]);
}

#[test]
fn damaged_utf8_does_not_reinterpret_valid_unicode_in_the_same_credit() {
    let source = tag(vec![
        text_frame("TIT2", "Title \u{fffd}"),
        text_frame("TPE1", b"B\xfclow & Zo\xc3\xab"),
    ]);
    let tags = read_audio_tags(&mut Cursor::new(source), "mp3", &|| Ok(())).unwrap();
    assert_eq!(tags.title, "Title \u{fffd}");
    assert_eq!(tags.artist, "Bülow & Zoë");
}
