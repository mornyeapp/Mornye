use mornye_core::tags::{read_audio_tags, rewrite_audio_tags};
use std::collections::BTreeMap;
use std::io::Cursor;

fn atom(kind: &[u8; 4], body: &[u8]) -> Vec<u8> {
    [
        &(body.len() as u32 + 8).to_be_bytes(),
        kind.as_slice(),
        body,
    ]
    .concat()
}

fn m4a(items: &[u8]) -> Vec<u8> {
    let meta = [&[0; 4], atom(b"ilst", items).as_slice()].concat();
    [
        atom(b"ftyp", b"M4A \0\0\0\0"),
        atom(b"moov", &atom(b"udta", &atom(b"meta", &meta))),
    ]
    .concat()
}

fn item(kind: &[u8; 4], value: &[u8]) -> Vec<u8> {
    atom(kind, &atom(b"data", &[&[0; 8], value].concat()))
}

#[test]
fn a_numbered_genre_is_read_from_older_m4a_files() {
    let genre = |items: &[Vec<u8>]| {
        read_audio_tags(&mut Cursor::new(m4a(&items.concat())), "m4a", &|| Ok(()))
            .unwrap()
            .genre
    };
    let title = item(b"\xa9nam", b"Song");
    // The stored number counts from 1: 9 is the ninth genre, Jazz.
    let number = item(b"gnre", &[0, 9]);
    let named = item(b"\xa9gen", b"Night music");
    assert_eq!(genre(&[title.clone(), number.clone()]), "Jazz");
    assert_eq!(genre(&[number, named.clone()]), "Night music");
    assert_eq!(genre(&[title.clone(), item(b"gnre", &[0, 0])]), "");
    assert_eq!(genre(&[title, item(b"gnre", &[0xff, 0xff])]), "");
}

#[test]
fn editing_an_aiff_keeps_the_frames_the_app_does_not_know() {
    let mut frames = Vec::new();
    for (id, value) in [(b"TIT2", "Song"), (b"TBPM", "128"), (b"TKEY", "8A")] {
        frames.extend(id);
        frames.extend([0, 0, 0, value.len() as u8 + 1, 0, 0, 3]);
        frames.extend(value.as_bytes());
    }
    let mut tag = b"ID3\x04\0\0\0\0\0".to_vec();
    tag.push(frames.len() as u8);
    tag.extend(frames);
    if tag.len() % 2 == 1 {
        tag.push(0);
    }
    let chunk = |kind: &[u8; 4], body: &[u8]| {
        [kind.as_slice(), &(body.len() as u32).to_be_bytes(), body].concat()
    };
    let body = [
        b"AIFF".to_vec(),
        chunk(b"SSND", &[0; 16]),
        chunk(b"ID3 ", &tag),
    ]
    .concat();
    let source = chunk(b"FORM", &body);
    for (field, value) in [("title", "New"), ("replaygain_track_gain", "-6.20 dB")] {
        let mut output = Vec::new();
        rewrite_audio_tags(
            &mut Cursor::new(&source),
            &mut output,
            "aiff",
            &BTreeMap::from([(field.to_owned(), value.to_owned())]),
            None,
            &|| Ok(()),
        )
        .unwrap();
        let found = |id: &[u8]| output.windows(id.len()).any(|part| part == id);
        assert!(found(b"TBPM") && found(b"TKEY"), "{field}");
        let metadata = read_audio_tags(&mut Cursor::new(&output), "aiff", &|| Ok(())).unwrap();
        assert_eq!(
            metadata.title,
            if field == "title" { "New" } else { "Song" }
        );
    }
}

#[test]
fn a_wav_without_a_title_keeps_its_volume_and_genre() {
    let chunk = |kind: &[u8; 4], body: &[u8]| {
        [kind.as_slice(), &(body.len() as u32).to_le_bytes(), body].concat()
    };
    let wav = |extra: &[u8]| {
        let mut format = Vec::new();
        for value in [1_u16, 2] {
            format.extend(value.to_le_bytes());
        }
        for value in [44_100_u32, 176_400] {
            format.extend(value.to_le_bytes());
        }
        for value in [4_u16, 16] {
            format.extend(value.to_le_bytes());
        }
        let body = [
            b"WAVE".to_vec(),
            chunk(b"fmt ", &format),
            extra.to_vec(),
            chunk(b"data", &[0; 16]),
        ]
        .concat();
        chunk(b"RIFF", &body)
    };
    let edit = |source: &[u8], field: &str, value: &str| {
        let mut output = Vec::new();
        rewrite_audio_tags(
            &mut Cursor::new(source),
            &mut output,
            "wav",
            &BTreeMap::from([(field.to_owned(), value.to_owned())]),
            None,
            &|| Ok(()),
        )
        .unwrap();
        output
    };
    let read = |source: &[u8]| {
        read_audio_tags(&mut Cursor::new(source.to_vec()), "wav", &|| Ok(())).unwrap()
    };
    let bare = wav(&[]);
    assert!(read_audio_tags(&mut Cursor::new(&bare), "wav", &|| Ok(())).is_err());
    let measured = edit(&bare, "replaygain_track_gain", "-6.20 dB");
    assert_eq!(read(&measured).replay_gain_track_gain, "-6.20 dB");
    let genre = edit(&measured, "genre", "Jazz");
    assert_eq!(read(&genre).replay_gain_track_gain, "-6.20 dB");
    assert_eq!(read(&genre).genre, "Jazz");

    // A tag with the volume alone does not hide a title in the older chunk.
    let info = chunk(
        b"LIST",
        &[b"INFO".to_vec(), chunk(b"INAM", b"Song")].concat(),
    );
    let start = measured
        .windows(4)
        .position(|part| part.eq_ignore_ascii_case(b"id3 "))
        .unwrap();
    let size = u32::from_le_bytes(measured[start + 4..start + 8].try_into().unwrap()) as usize;
    let tag = &measured[start..start + 8 + size + (size & 1)];
    let both = read(&wav(&[info.as_slice(), tag].concat()));
    assert_eq!(both.title, "Song");
    assert_eq!(both.replay_gain_track_gain, "-6.20 dB");
}
