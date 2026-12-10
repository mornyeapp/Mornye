use mornye_core::tags::read_audio_tags;
use std::io::Cursor;

fn syncsafe(size: usize) -> [u8; 4] {
    [
        (size >> 21 & 127) as u8,
        (size >> 14 & 127) as u8,
        (size >> 7 & 127) as u8,
        (size & 127) as u8,
    ]
}

fn text_frame(id: &str, value: &str) -> Vec<u8> {
    let mut data = vec![3];
    data.extend(value.as_bytes());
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
