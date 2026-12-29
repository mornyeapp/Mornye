//! Real-world file shapes that Library scans used to drop as unreadable.

use mornye_core::tags::{
    extract_cover, read_file_metadata, read_file_metadata_with_cover, read_library_metadata,
    rewrite_audio_tags,
};
use serde_json::Value;
use std::io::{self, Cursor, Read, Seek, SeekFrom};

fn id3v23(frames: &[(&[u8; 4], impl AsRef<[u8]>)]) -> Vec<u8> {
    let mut body = Vec::new();
    for (id, text) in frames {
        let text = text.as_ref();
        body.extend(*id);
        body.extend(((text.len() + 1) as u32).to_be_bytes());
        // Frame flags, then ISO-8859-1 text.
        body.extend([0, 0, 0]);
        body.extend(text);
    }
    let size = body.len() as u32;
    let mut tag = b"ID3\x03\0\0".to_vec();
    tag.extend([21, 14, 7, 0].map(|shift| (size >> shift) as u8 & 0x7f));
    tag.extend(body);
    tag
}

/// AAC-LC, 44.1 kHz stereo, about 128 kbit/s: 431 frames are 10 seconds.
fn adts(frames: usize) -> Vec<u8> {
    let length = 371_usize;
    let mut frame = vec![0; length];
    frame[..7].copy_from_slice(&[
        0xff,
        0xf1,
        0x50,
        0x80 | (length >> 11) as u8,
        (length >> 3) as u8,
        ((length & 7) << 5) as u8 | 0x1f,
        0xfc,
    ]);
    frame.repeat(frames)
}

fn vorbis_comments(comments: &[String]) -> Vec<u8> {
    let mut data = 6_u32.to_le_bytes().to_vec();
    data.extend(b"vendor");
    data.extend((comments.len() as u32).to_le_bytes());
    for comment in comments {
        data.extend((comment.len() as u32).to_le_bytes());
        data.extend(comment.as_bytes());
    }
    data
}

fn flac(comments: &[String]) -> Vec<u8> {
    let mut data = b"fLaC\0\0\0\x22".to_vec();
    let mut info = [0; 34];
    let packed = (44_100_u64 << 44) | (1_u64 << 41) | (15_u64 << 36) | 441_000;
    info[10..18].copy_from_slice(&packed.to_be_bytes());
    data.extend(info);
    let block = vorbis_comments(comments);
    data.push(0x84);
    data.extend(&(block.len() as u32).to_be_bytes()[1..]);
    data.extend(block);
    data.extend([0xff, 0xf8]);
    data
}

fn ogg_page(flags: u8, granule: u64, sequence: u32, lacing: &[u8], data: &[u8]) -> Vec<u8> {
    let mut page = b"OggS\0".to_vec();
    page.push(flags);
    page.extend(granule.to_le_bytes());
    page.extend(1_u32.to_le_bytes());
    page.extend(sequence.to_le_bytes());
    // The readers do not check the CRC.
    page.extend([0; 4]);
    page.push(lacing.len() as u8);
    page.extend(lacing);
    page.extend(data);
    page
}

/// A 10-second Opus stream whose comment header is laced across pages of
/// `segments_per_page` segments, as taggers such as mutagen write it.
fn opus(comments: Option<&[String]>, segments_per_page: usize) -> Vec<u8> {
    let mut head = b"OpusHead\x01\x02".to_vec();
    head.extend(312_u16.to_le_bytes());
    head.extend(48_000_u32.to_le_bytes());
    head.extend([0, 0, 0]);
    let mut stream = ogg_page(0x02, 0, 0, &[head.len() as u8], &head);
    let mut sequence = 1;
    if let Some(comments) = comments {
        let packet = [b"OpusTags".as_slice(), &vorbis_comments(comments)].concat();
        let mut lacing = vec![255; packet.len() / 255];
        lacing.push((packet.len() % 255) as u8);
        let mut offset = 0;
        for (index, chunk) in lacing.chunks(segments_per_page).enumerate() {
            let length: usize = chunk.iter().map(|value| *value as usize).sum();
            let flags = if index == 0 { 0 } else { 0x01 };
            stream.extend(ogg_page(
                flags,
                0,
                sequence,
                chunk,
                &packet[offset..offset + length],
            ));
            offset += length;
            sequence += 1;
        }
    }
    stream.extend(ogg_page(0x04, 480_312, sequence, &[3], &[0xfc, 0, 0]));
    stream
}

fn picture_comment(size: usize) -> String {
    use base64::Engine;
    let mut block = 3_u32.to_be_bytes().to_vec();
    block.extend(10_u32.to_be_bytes());
    block.extend(b"image/jpeg");
    block.extend(0_u32.to_be_bytes());
    block.extend([0; 16]);
    block.extend((size as u32).to_be_bytes());
    let mut image = vec![0x42; size];
    image[..2].copy_from_slice(&[0xff, 0xd8]);
    block.extend(image);
    format!(
        "METADATA_BLOCK_PICTURE={}",
        base64::engine::general_purpose::STANDARD.encode(block)
    )
}

fn scan(data: &[u8], hint: &str) -> Value {
    read_library_metadata(
        &mut Cursor::new(data.to_vec()),
        "/proc/self/fd/42",
        hint,
        "scan",
        0,
        &|| Ok(()),
    )
    .unwrap()
}

fn assert_readable(metadata: &Value) {
    assert!(metadata.get("metadataFromFilename").is_none(), "{metadata}");
    assert!(metadata.get("metadataReadError").is_none(), "{metadata}");
}

#[test]
fn scan_recognizes_audio_behind_an_alias_or_incorrect_extension() {
    let comments = ["TITLE=From tags".into()];
    let mut head = b"\x01vorbis".to_vec();
    head.extend([0, 0, 0, 0, 2]);
    head.extend(44_100_u32.to_le_bytes());
    head.extend([0; 14]);
    let mut vorbis = ogg_page(2, 0, 0, &[head.len() as u8], &head);
    let fields = [b"\x03vorbis".as_slice(), &vorbis_comments(&comments)].concat();
    vorbis.extend(ogg_page(0, 0, 1, &[fields.len() as u8], &fields));
    for (bytes, hint, expected) in [
        (flac(&comments), "Name.mp3", "flac"),
        (
            [id3v23(&[(b"TIT2", "Prefix")]), flac(&comments)].concat(),
            "Name.mp3",
            "flac",
        ),
        (opus(Some(&comments), 255), "Name.OGA", "opus"),
        (opus(Some(&comments), 255), "Name.m4a", "opus"),
        (vorbis, "Name.opus", "ogg"),
    ] {
        let tags = scan(&bytes, hint);
        assert_readable(&tags);
        assert_eq!(tags["trackName"], "From tags", "{hint}");
        assert_eq!(tags["format"], expected, "{hint}");
        let file =
            read_file_metadata_with_cover(&mut Cursor::new(bytes), hint, "", None, &|| Ok(()))
                .unwrap();
        assert_eq!(file["title"], "From tags", "{hint}");
        assert_eq!(file["format"], expected, "{hint}");
        if expected == "ogg" {
            assert_eq!(file["audio_codec"], "vorbis");
        }
    }
    for hint in ["Name.ADTS", "Name.mp3"] {
        let tags = scan(&adts(100), hint);
        assert_readable(&tags);
        assert_eq!(tags["format"], "aac");
        assert_eq!(tags["sampleRate"], 44_100);
    }
}

#[test]
fn tagless_pcm_caps_the_scan_at_the_container_boundary() {
    let mut wav = b"RIFF\x34\0\0\0WAVEfmt \x10\0\0\0".to_vec();
    wav.extend([1, 0, 2, 0]);
    wav.extend(48_000_u32.to_le_bytes());
    wav.extend(192_000_u32.to_le_bytes());
    wav.extend([4, 0, 16, 0]);
    wav.extend(b"data\x10\0\0\0");
    wav.extend([0; 16]);
    for hint in ["Song.WAVE", "Song.mp3", "Song.wav"] {
        let tags = scan(&wav, hint);
        assert_readable(&tags);
        assert_eq!(tags["format"], "wav");
        assert_eq!(tags["bitDepth"], 16);
        assert_eq!(tags["sampleRate"], 48_000);
    }
    wav.pop();
    for hint in ["Song.wave", "Song.mp3", "Song.wav"] {
        assert_eq!(scan(&wav, hint)["metadataFromFilename"], true, "{hint}");
        assert!(
            read_file_metadata_with_cover(&mut Cursor::new(&wav), hint, "", None, &|| Ok(()))
                .is_err(),
            "{hint}"
        );
    }
}

#[test]
fn raw_dolby_needs_three_matching_frames_even_when_it_has_a_title() {
    for (hint, expected, header, length) in [
        ("Song.AC3", "ac3", [0x0b, 0x77, 0, 0, 0x14, 0x40], 768),
        ("Song.ec3", "eac3", [0x0b, 0x77, 1, 0x7f, 0x34, 0x87], 768),
        ("Song.ac4", "ac4", [0xac, 0x40, 0, 32, 0, 0], 36),
        ("Song.ac4", "ac4", [0xac, 0x41, 0, 32, 0, 0], 38),
    ] {
        let mut frame = header.to_vec();
        frame.resize(length, 0);
        let mut audio = frame.repeat(3);
        let tags = scan(&audio, hint);
        assert_readable(&tags);
        assert_eq!(tags["format"], expected);
        assert_eq!(tags["trackName"], "Song");
        let mut with_id3 = id3v23(&[(b"TIT2", "Embedded title")]);
        with_id3.extend(&audio);
        let tags = scan(&with_id3, hint);
        assert_eq!(tags["trackName"], "Embedded title");
        let file =
            read_file_metadata_with_cover(&mut Cursor::new(&audio), hint, "", None, &|| Ok(()))
                .unwrap();
        assert_eq!(file["audio_codec"], expected);
        with_id3.pop();
        assert_eq!(scan(&with_id3, hint)["metadataFromFilename"], true);
        audio[length] = 0;
        assert_eq!(scan(&audio, hint)["metadataFromFilename"], true);
        assert!(
            read_file_metadata_with_cover(&mut Cursor::new(audio), hint, "", None, &|| Ok(()))
                .is_err()
        );
    }
}

#[test]
fn wavpack_audio_without_ape_tags_needs_a_complete_pcm_block() {
    let mut block = b"wvpk\x34\0\0\0\x10\x04\0\0".to_vec();
    block.extend(96_000_u32.to_le_bytes());
    block.extend(0_u32.to_le_bytes());
    block.extend(1024_u32.to_le_bytes());
    block.extend(0x0500_1801_u32.to_le_bytes());
    block.resize(60, 0);
    let tags = scan(&block, "Track.wv");
    assert_readable(&tags);
    assert_eq!(tags["format"], "wv");
    assert_eq!(tags["bitDepth"], 16);
    assert_eq!(tags["sampleRate"], 48_000);
    assert_eq!(tags["duration"], 2);
    block[27] |= 0x80;
    assert_eq!(scan(&block, "Track.wv")["metadataFromFilename"], true);
    block[27] &= 0x7f;
    block.pop();
    assert_eq!(scan(&block, "Track.wv")["metadataFromFilename"], true);
}

#[test]
fn corrupt_flac_comments_do_not_hide_audio_or_excuse_missing_frames() {
    let mut bytes = flac(&["TITLE=Broken".into()]);
    // The Vorbis vendor length exceeds the comment block, not the audio.
    bytes[46..50].copy_from_slice(&u32::MAX.to_le_bytes());
    let tags = scan(&bytes, "Song.flac");
    assert_readable(&tags);
    assert_eq!(tags["trackName"], "Song");
    assert_eq!(tags["sampleRate"], 44_100);
    bytes.truncate(bytes.len() - 2);
    assert_eq!(scan(&bytes, "Song.flac")["metadataFromFilename"], true);
}

#[test]
fn untagged_adts_aac_is_read_from_its_frames() {
    let metadata = scan(&adts(431), "Artist - Title.aac");
    assert_readable(&metadata);
    assert_eq!(metadata["trackName"], "Artist - Title");
    assert_eq!(metadata["artistName"], "Unknown Artist");
    assert_eq!(metadata["format"], "aac");
    assert_eq!(metadata["sampleRate"], 44_100);
    assert_eq!(metadata["duration"], 10);
    assert_eq!(metadata["duration_estimated"], true);
    assert_eq!(metadata["bitrate"], 127);
}

#[test]
fn adts_aac_behind_an_id3_tag_keeps_its_tags() {
    let data = [
        id3v23(&[(b"TIT2", "Song"), (b"TPE1", "Singer"), (b"TALB", "Record")]),
        adts(431),
    ]
    .concat();
    let metadata = scan(&data, "track.aac");
    assert_readable(&metadata);
    assert_eq!(metadata["trackName"], "Song");
    assert_eq!(metadata["artistName"], "Singer");
    assert_eq!(metadata["albumName"], "Record");
    assert_eq!(metadata["sampleRate"], 44_100);
    assert_eq!(metadata["duration"], 10);

    let details = read_file_metadata(&mut Cursor::new(data), "track.aac", "", &|| Ok(())).unwrap();
    assert_eq!(details["title"], "Song");
    assert_eq!(details["format"], "aac");
    assert_eq!(details["audio_codec"], "aac");
    assert_eq!(details["sample_rate"], 44_100);
    assert_eq!(details["bitrate"], 127);
}

fn flac_block(kind: u8, last: bool, body: &[u8]) -> Vec<u8> {
    let mut block = vec![kind | if last { 0x80 } else { 0 }];
    block.extend(&(body.len() as u32).to_be_bytes()[1..]);
    block.extend(body);
    block
}

/// Bytes of a picture, as FLAC's PICTURE block and APEv2 items hold them.
fn cover_bytes(size: usize) -> Vec<u8> {
    let mut picture = 3_u32.to_be_bytes().to_vec();
    picture.extend(10_u32.to_be_bytes());
    picture.extend(b"image/jpeg");
    picture.extend([0; 20]);
    picture.extend((size as u32).to_be_bytes());
    picture.extend(vec![0x42; size]);
    picture
}

/// An APEv2 tag with a header and footer around `items` bytes.
fn ape_tag(items: usize) -> Vec<u8> {
    let field = |flags: u32| {
        let mut field = b"APETAGEX".to_vec();
        field.extend(2000_u32.to_le_bytes());
        field.extend((items as u32 + 32).to_le_bytes());
        field.extend(1_u32.to_le_bytes());
        field.extend(flags.to_le_bytes());
        field.extend([0; 8]);
        field
    };
    [field(0xa000_0000), vec![0x41; items], field(0x8000_0000)].concat()
}

fn id3v1() -> Vec<u8> {
    [b"TAG".as_slice(), &[0x20; 125]].concat()
}

#[test]
fn legacy_mp3_text_survives_library_and_network_metadata_reads() {
    let ukrainian: &[u8] = b"\xd3\xea\xf0\xe0\xbf\xed\xf1\xfc\xea\xe0 \xef\xb3\xf1\xed\xff";
    let russian: &[u8] = b"\xd0\xf3\xf1\xf1\xea\xe0\xff \xec\xf3\xe7\xfb\xea\xe0";
    let mut v1 = id3v1();
    v1[3..3 + ukrainian.len()].copy_from_slice(ukrainian);
    v1[33..33 + russian.len()].copy_from_slice(russian);
    let v2 = id3v23(&[(b"TIT2", ukrainian), (b"TPE1", russian)]);
    for source in [v1, v2] {
        let local = scan(&source, "song.mp3");
        let network =
            read_file_metadata(&mut Cursor::new(source), "song.mp3", "", &|| Ok(())).unwrap();
        assert_eq!(local["trackName"], "Українська пісня");
        assert_eq!(network["title"], "Українська пісня");
        assert_eq!(network["artist"], "Русская музыка");
    }

    let western = id3v23(&[
        (b"TIT2", b"Cr\xe8me br\xfbl\xe9e au caf\xe9".as_slice()),
        (b"TPE1", "Björk".as_bytes()),
    ]);
    let local = scan(&western, "song.mp3");
    assert_eq!(local["trackName"], "Crème brûlée au café");
    assert_eq!(local["artistName"], "Björk");
}

#[test]
fn flac_bitrate_counts_frames_without_pictures_padding_or_tags() {
    // 10 seconds of 44.1 kHz audio in 1,250,000 bytes of frames: 1000 kbit/s.
    let mut info = [0; 34];
    let packed = (44_100_u64 << 44) | (1_u64 << 41) | (15_u64 << 36) | 441_000;
    info[10..18].copy_from_slice(&packed.to_be_bytes());
    let mut frames = vec![0; 1_250_000];
    frames[..2].copy_from_slice(&[0xff, 0xf8]);
    let data = [
        b"fLaC".to_vec(),
        flac_block(0, false, &info),
        flac_block(4, false, &vorbis_comments(&["TITLE=Song".into()])),
        flac_block(6, false, &cover_bytes(600_000)),
        flac_block(1, true, &[0; 8192]),
        frames,
        ape_tag(200_000),
        id3v1(),
    ]
    .concat();
    let metadata = scan(&data, "song.flac");
    assert_readable(&metadata);
    assert_eq!(metadata["bitrate"], 1000);
    let details = read_file_metadata(&mut Cursor::new(&data), "song.flac", "", &|| Ok(())).unwrap();
    assert_eq!(details["bitrate"], 1000);
}

#[test]
fn opus_bitrate_leaves_out_a_cover_in_its_tags() {
    let mut data = opus(Some(&[picture_comment(300_000)]), 255);
    // Drop the short closing page and end on four audio pages instead.
    data.truncate(data.len() - 31);
    let packet = vec![0xfc; 40_000];
    let mut lacing = vec![255; packet.len() / 255];
    lacing.push((packet.len() % 255) as u8);
    let sequence = 1 + data.windows(4).filter(|window| window == b"OggS").count() as u32;
    for page in 0..4_u32 {
        let granule = 312 + 120_000 * u64::from(page + 1);
        let flags = if page == 3 { 0x04 } else { 0 };
        data.extend(ogg_page(flags, granule, sequence + page, &lacing, &packet));
    }
    // Pages with their headers, over the 10 seconds after the pre-skip.
    let audio = 4 * (27 + lacing.len() + packet.len());
    let expected = audio * 8 / 10 / 1000;
    let metadata = scan(&data, "song.opus");
    assert_readable(&metadata);
    assert_eq!(metadata["bitrate"], expected);
    let details = read_file_metadata(&mut Cursor::new(&data), "song.opus", "", &|| Ok(())).unwrap();
    assert_eq!(details["bitrate"], expected);
}

#[test]
fn mp3_bitrate_leaves_out_tags_after_the_frames() {
    // An MPEG-1 Layer III frame whose Xing header counts frames but not bytes:
    // 383 frames of 1152 samples at 44.1 kHz.
    let mut frames = vec![0; 160_000];
    frames[..4].copy_from_slice(&[0xff, 0xfb, 0x90, 0x00]);
    frames[36..40].copy_from_slice(b"Xing");
    frames[40..44].copy_from_slice(&1_u32.to_be_bytes());
    frames[44..48].copy_from_slice(&383_u32.to_be_bytes());
    let data = [frames, ape_tag(300_000), id3v1()].concat();
    let seconds = 383.0 * 1152.0 / 44_100.0;
    let expected = (160_000.0 * 8.0 / seconds) as i64 / 1000;
    let metadata = scan(&data, "song.mp3");
    assert_eq!(metadata["bitrate"], expected);
    let details = read_file_metadata(&mut Cursor::new(&data), "song.mp3", "", &|| Ok(())).unwrap();
    assert_eq!(details["bitrate"], expected);
    assert_eq!(details["duration"], 10);
    assert!(details.get("duration_estimated").is_none());
    assert!(metadata.get("duration_estimated").is_none());
}

#[test]
fn mp3_without_frame_counts_reports_an_estimate() {
    let mut data = vec![0; 160_000];
    data[..4].copy_from_slice(&[0xff, 0xfb, 0x90, 0x00]);
    let metadata = scan(&data, "song.mp3");
    let details = read_file_metadata(&mut Cursor::new(&data), "song.mp3", "", &|| Ok(())).unwrap();
    assert_eq!(metadata["duration_estimated"], true);
    assert_eq!(details["duration_estimated"], true);
}

#[test]
fn flac_behind_an_id3_tag_keeps_its_vorbis_comments() {
    let data = [
        id3v23(&[(b"TIT2", "Ignored")]),
        flac(&["TITLE=Song".into(), "ARTIST=Singer".into()]),
    ]
    .concat();
    let metadata = scan(&data, "track.flac");
    assert_readable(&metadata);
    assert_eq!(metadata["trackName"], "Song");
    assert_eq!(metadata["artistName"], "Singer");
    assert_eq!(metadata["sampleRate"], 44_100);
    assert_eq!(metadata["bitDepth"], 16);
    assert_eq!(metadata["duration"], 10);
}

#[test]
fn opus_comments_after_a_large_cover_on_small_pages_are_read() {
    let comments = [
        picture_comment(400 * 1024),
        "TITLE=Song".into(),
        "ARTIST=Singer".into(),
    ];
    // About 135 pages of 4 KiB, well past the old 80-page window.
    let data = opus(Some(&comments), 16);
    let metadata = scan(&data, "track.opus");
    assert_readable(&metadata);
    assert_eq!(metadata["trackName"], "Song");
    assert_eq!(metadata["artistName"], "Singer");
    assert_eq!(metadata["sampleRate"], 48_000);
    assert_eq!(metadata["duration"], 10);
    let cover = extract_cover(&mut Cursor::new(data), "opus", &|| Ok(())).unwrap();
    assert_eq!(cover.data.len(), 400 * 1024);
}

#[test]
fn opus_replaygain_after_many_comments_is_read_by_scan_and_playback() {
    let mut comments: Vec<_> = (0..120)
        .map(|index| format!("CUSTOM_CREDIT_{index}=Example credit"))
        .collect();
    comments.extend([
        picture_comment(600 * 1024),
        "TITLE=Normalized song".into(),
        "r128_track_gain=-2816".into(),
        "R128_ALBUM_GAIN=-2304".into(),
    ]);
    let data = opus(Some(&comments), 16);
    let metadata = scan(&data, "Tagged.opus");
    assert_readable(&metadata);
    assert_eq!(metadata["replaygain_track_gain"], "-6.00 dB");
    assert_eq!(metadata["replaygain_album_gain"], "-4.00 dB");
    assert_eq!(metadata["trackName"], "Normalized song");
    for hint in ["Tagged.opus", "Tagged.ogg"] {
        let details = read_file_metadata(
            &mut Cursor::new(&data),
            "/proc/self/fd/42",
            hint,
            &|| Ok(()),
        )
        .unwrap();
        assert_eq!(details["replaygain_track_gain"], "-6.00 dB");
        assert_eq!(details["replaygain_album_gain"], "-4.00 dB");
    }
    let cover = extract_cover(&mut Cursor::new(&data), "opus", &|| Ok(())).unwrap();
    assert_eq!(cover.data.len(), 600 * 1024);
}

#[test]
fn opus_prefers_r128_over_legacy_gains_in_either_comment_order() {
    let mut comments = vec![
        "R128_TRACK_GAIN=-3072".into(),
        "R128_ALBUM_GAIN=-2048".into(),
        "REPLAYGAIN_TRACK_GAIN=-1.00 dB".into(),
        "REPLAYGAIN_ALBUM_GAIN=-2.00 dB".into(),
    ];
    for _ in 0..2 {
        let data = opus(Some(&comments), 255);
        let details =
            read_file_metadata(&mut Cursor::new(data), "Tagged.opus", "", &|| Ok(())).unwrap();
        assert_eq!(details["replaygain_track_gain"], "-7.00 dB");
        assert_eq!(details["replaygain_album_gain"], "-3.00 dB");
        comments.reverse();
    }
}

#[test]
fn opus_invalid_r128_does_not_hide_valid_legacy_gain() {
    for value in ["", "NaN", "32768", "-32769", "-3.0", "-3 dB"] {
        let data = opus(
            Some(&[
                "REPLAYGAIN_TRACK_GAIN=-6.00 dB".into(),
                format!("R128_TRACK_GAIN={value}"),
                "r128_album_gain=+00256".into(),
            ]),
            255,
        );
        let details =
            read_file_metadata(&mut Cursor::new(data), "Tagged.opus", "", &|| Ok(())).unwrap();
        assert_eq!(details["replaygain_track_gain"], "-6.00 dB", "{value}");
        assert_eq!(details["replaygain_album_gain"], "6.00 dB", "{value}");
    }
}

#[test]
fn opus_r128_is_additional_to_the_decoder_header_gain() {
    let mut data = opus(Some(&["R128_TRACK_GAIN=-2816".into()]), 255);
    let head = data
        .windows(8)
        .position(|bytes| bytes == b"OpusHead")
        .unwrap();
    data[head + 16..head + 18].copy_from_slice(&(-1536_i16).to_le_bytes());
    let details =
        read_file_metadata(&mut Cursor::new(&data), "Tagged.opus", "", &|| Ok(())).unwrap();
    // The decoder already applies the -6 dB header gain. Normalization applies
    // only the additional -6 dB at Mornye's -18 LUFS reference.
    assert_eq!(details["replaygain_track_gain"], "-6.00 dB");
    let mut rewritten = Vec::new();
    rewrite_audio_tags(
        &mut Cursor::new(&data),
        &mut rewritten,
        "opus",
        &[("title".into(), "Renamed song".into())].into(),
        None,
        &|| Ok(()),
    )
    .unwrap();
    assert_eq!(&rewritten[head..head + 19], &data[head..head + 19]);
}

#[test]
fn opus_with_high_resolution_artwork_remains_readable() {
    // Base64 expands an 8 MiB picture past the old 10 MiB packet limit;
    // a 13 MiB picture also exceeds the old 16 MiB header read window.
    for size in [8 * 1024 * 1024, 13 * 1024 * 1024] {
        let data = opus(
            Some(&[
                picture_comment(size),
                "TITLE=Converted song".into(),
                "ARTIST=Example artist".into(),
            ]),
            255,
        );
        let metadata = scan(&data, "Converted.opus");
        assert_readable(&metadata);
        assert_eq!(metadata["trackName"], "Converted song");
        assert_eq!(metadata["artistName"], "Example artist");
        assert_eq!(metadata["duration"], 10);
        let cover = extract_cover(&mut Cursor::new(&data), "opus", &|| Ok(())).unwrap();
        assert_eq!(cover.data.len(), size);

        // Automatic download conversion uses the native tag writer. Its
        // completed output must be readable by the scanner too.
        let mut rewritten = Vec::new();
        rewrite_audio_tags(
            &mut Cursor::new(&data),
            &mut rewritten,
            "opus",
            &[("title".into(), "Retagged song".into())].into(),
            Some(&cover.data),
            &|| Ok(()),
        )
        .unwrap();
        let metadata = scan(&rewritten, "Retagged.opus");
        assert_readable(&metadata);
        assert_eq!(metadata["trackName"], "Retagged song");
        assert_eq!(metadata["artistName"], "Example artist");
        assert_eq!(metadata["duration"], 10);
        let details = read_file_metadata(
            &mut Cursor::new(&rewritten),
            "/proc/self/fd/42",
            "Retagged.opus",
            &|| Ok(()),
        )
        .unwrap();
        assert_eq!(details["title"], "Retagged song");
        assert_eq!(details["audio_codec"], "opus");
    }
}

#[test]
fn manual_opus_cover_replacement_remains_readable() {
    let source = opus(
        Some(&["TITLE=Original song".into(), "ARTIST=Example artist".into()]),
        255,
    );
    assert_readable(&scan(&source, "Manual.opus"));
    let mut cover = vec![0x42; 8 * 1024 * 1024];
    cover[..2].copy_from_slice(&[0xff, 0xd8]);
    let mut edited = Vec::new();
    rewrite_audio_tags(
        &mut Cursor::new(&source),
        &mut edited,
        "ogg",
        &[("title".into(), "Manually edited song".into())].into(),
        Some(&cover),
        &|| Ok(()),
    )
    .unwrap();
    let metadata = scan(&edited, "Manual.opus");
    assert_readable(&metadata);
    assert_eq!(metadata["trackName"], "Manually edited song");
    assert_eq!(metadata["artistName"], "Example artist");
    let metadata = read_file_metadata(
        &mut Cursor::new(&edited),
        "/proc/self/fd/42",
        "Manual.opus",
        &|| Ok(()),
    )
    .unwrap();
    assert_eq!(metadata["title"], "Manually edited song");
    let artwork = extract_cover(&mut Cursor::new(&edited), "opus", &|| Ok(())).unwrap();
    assert_eq!(artwork.data, cover);
}

#[test]
fn opus_without_title_or_artist_keeps_its_other_tags() {
    let metadata = scan(&opus(Some(&["ALBUM=Record".into()]), 255), "Song.opus");
    assert_readable(&metadata);
    assert_eq!(metadata["trackName"], "Song");
    assert_eq!(metadata["artistName"], "Unknown Artist");
    assert_eq!(metadata["albumName"], "Record");

    let untagged = scan(&opus(Some(&[]), 255), "Untagged.opus");
    assert_readable(&untagged);
    assert_eq!(untagged["trackName"], "Untagged");
    assert_eq!(untagged["duration"], 10);
}

#[test]
fn unreadable_streams_are_still_rejected() {
    // An Opus stream cut off before its mandatory comment header.
    let truncated = scan(&opus(None, 255), "Song.opus");
    assert_eq!(truncated["metadataFromFilename"], true);
    for hint in ["Song.aac", "Song.flac"] {
        let data = [id3v23(&[(b"TIT2", "Song")]), vec![0; 512]].concat();
        let metadata = scan(&data, hint);
        assert_eq!(metadata["metadataFromFilename"], true, "{hint}");
    }
}

/// Interrupts every other call and returns at most three bytes, like a slow
/// provider descriptor under load.
struct Choppy {
    data: Cursor<Vec<u8>>,
    interrupt: bool,
}

impl Read for Choppy {
    fn read(&mut self, buffer: &mut [u8]) -> io::Result<usize> {
        self.interrupt = !self.interrupt;
        if self.interrupt {
            return Err(io::ErrorKind::Interrupted.into());
        }
        let length = buffer.len().min(3);
        self.data.read(&mut buffer[..length])
    }
}

impl Seek for Choppy {
    fn seek(&mut self, position: SeekFrom) -> io::Result<u64> {
        self.data.seek(position)
    }
}

#[test]
fn interrupted_and_short_reads_give_the_same_result() {
    let cover = picture_comment(64 * 1024);
    for (data, hint) in [
        (adts(431), "track.aac"),
        (
            [id3v23(&[(b"TIT2", "Song")]), adts(431)].concat(),
            "track.aac",
        ),
        (
            [
                id3v23(&[(b"TIT2", "Ignored")]),
                flac(&["TITLE=Song".into()]),
            ]
            .concat(),
            "track.flac",
        ),
        (
            opus(Some(&[cover.clone(), "TITLE=Song".into()]), 16),
            "track.opus",
        ),
    ] {
        let expected = scan(&data, hint);
        let actual = read_library_metadata(
            &mut Choppy {
                data: Cursor::new(data),
                interrupt: false,
            },
            "/proc/self/fd/42",
            hint,
            "scan",
            0,
            &|| Ok(()),
        )
        .unwrap();
        assert_eq!(actual, expected, "{hint}");
    }
}
