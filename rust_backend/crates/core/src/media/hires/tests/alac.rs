//! ALAC in an MP4 file, against the same audio in FLAC.

use super::*;
use crate::media::hires::inspect::{GRADE_CLEAN, GRADE_CORRUPT};

const RATE: u32 = 96_000;
const PACKET: usize = 4_096;

fn atom(kind: &[u8; 4], parts: &[&[u8]]) -> Vec<u8> {
    let length = 8 + parts.iter().map(|part| part.len()).sum::<usize>();
    let mut out = (length as u32).to_be_bytes().to_vec();
    out.extend_from_slice(kind);
    for part in parts {
        out.extend_from_slice(part);
    }
    out
}

fn words(values: &[u32]) -> Vec<u8> {
    values.iter().flat_map(|v| v.to_be_bytes()).collect()
}

/// One packet of samples stored as they are, the same on both channels.
fn packet(samples: &[i32], bits: u32) -> Vec<u8> {
    let mut out = BitWriter::new();
    out.put(1, 3); // a pair of channels
    out.put(0, 4 + 12);
    let partial = samples.len() < PACKET;
    out.put(u64::from(partial), 1);
    out.put(0, 2);
    out.put(1, 1); // not compressed
    if partial {
        out.put(samples.len() as u64, 32);
    }
    for &sample in samples {
        for _ in 0..2 {
            out.put(sample as u32 as u64, bits);
        }
    }
    out.put(7, 3);
    out.bytes
}

/// Writes a stereo file, two packets to a chunk, on a clock of `timescale`.
fn write_alac(path: &Path, samples: &[i32], bits: u32, timescale: u32) {
    let packets: Vec<Vec<u8>> = samples
        .chunks(PACKET)
        .map(|samples| packet(samples, bits))
        .collect();
    let ftyp = atom(b"ftyp", &[b"M4A \0\0\0\0"]);
    let mut offset = ftyp.len() as u32 + 8;
    let mut chunks = Vec::new();
    for chunk in packets.chunks(2) {
        chunks.push(offset);
        offset += chunk.iter().map(|packet| packet.len() as u32).sum::<u32>();
    }
    let mut config = words(&[0, PACKET as u32]);
    config.extend_from_slice(&[0, bits as u8, 40, 10, 14, 2, 0, 255]);
    config.extend(words(&[0, 0, RATE]));
    let entry = atom(b"alac", &[&[0; 28], &atom(b"alac", &[&config])]);
    let sizes: Vec<u32> = packets.iter().map(|packet| packet.len() as u32).collect();
    let duration = (samples.len() as u64 * u64::from(timescale) / u64::from(RATE)) as u32;
    let table = atom(
        b"stbl",
        &[
            &atom(b"stsd", &[&words(&[0, 1]), &entry]),
            // The last chunk may hold a single packet.
            &atom(b"stsc", &[&words(&[0, 1, 1, 2, 1])]),
            &atom(
                b"stsz",
                &[&words(&[0, 0, sizes.len() as u32]), &words(&sizes)],
            ),
            &atom(
                b"stco",
                &[&words(&[0, chunks.len() as u32]), &words(&chunks)],
            ),
        ],
    );
    let media = atom(
        b"mdia",
        &[
            &atom(b"mdhd", &[&words(&[0, 0, 0, timescale, duration, 0])]),
            &atom(b"minf", &[&table]),
        ],
    );
    let moov = atom(b"moov", &[&atom(b"trak", &[&media])]);
    let mdat = atom(b"mdat", &[&packets.concat()]);
    std::fs::write(path, [ftyp, mdat, moov].concat()).expect("write alac");
}

fn both(dir: &TempDir, samples: &[i32], bits: u32) -> (PathBuf, PathBuf) {
    let (flac, alac) = (dir.file("song.flac"), dir.file("song.m4a"));
    write_flac(&flac, samples, RATE, bits, 2);
    write_alac(&alac, samples, bits, RATE);
    (flac, alac)
}

fn inspect(path: &Path) -> Inspection {
    let file = File::open(path).expect("open fixture");
    inspect_file(file, "", &HiResCheckOptions::default(), &|| Ok(())).expect("inspect")
}

fn preserves(original: &Path, replacement: &Path) -> bool {
    let open = |path: &Path| File::open(path).expect("open fixture");
    replacement_preserves_audio(open(original), open(replacement), &|| Ok(())).expect("compare")
}

#[test]
fn alac_is_judged_like_the_same_audio_in_flac() {
    let dir = TempDir::new("alac-verdict");
    let genuine = quantize(&full_band_noise(200_000, 3), 24);
    let padded = pcm_using_bits(16, 24, 200_000, 1);
    for (samples, verdict) in [(&genuine, VERDICT_GENUINE), (&padded, VERDICT_FAKE)] {
        let (flac, alac) = both(&dir, samples, 24);
        let options = HiResCheckOptions {
            // From the middle of the file, across packets.
            sample_seconds: 1,
            ..HiResCheckOptions::default()
        };
        let sampled = |path: &Path| HiResCheckResult {
            file_path: String::new(),
            ..run_check(path, &options).expect("check")
        };
        assert_eq!(sampled(&alac), sampled(&flac));
        assert_eq!(sampled(&alac).verdict, verdict);

        let (expected, mut whole) = (inspect(&flac), inspect(&alac));
        assert_eq!(whole.report.integrity.status, "unverified");
        assert_eq!(whole.report.integrity.decoded_frames, 200_000);
        whole.report.integrity = expected.report.integrity.clone();
        assert_eq!(whole, expected);
        assert!(preserves(&flac, &alac) && preserves(&alac, &flac));
    }
    assert_eq!(
        inspect(&both(&dir, &genuine, 24).1).report.grade,
        GRADE_CLEAN
    );
}

#[test]
fn a_changed_alac_sample_is_not_the_same_audio() {
    let dir = TempDir::new("alac-changed");
    let mut samples = quantize(&full_band_noise(20_000, 3), 24);
    let (flac, alac) = both(&dir, &samples, 24);
    samples[19_999] ^= 1;
    write_alac(&alac, &samples, 24, RATE);
    assert!(!preserves(&flac, &alac));
}

#[test]
fn a_coarse_container_clock_is_not_missing_audio() {
    let dir = TempDir::new("alac-clock");
    let path = dir.file("song.m4a");
    let samples = quantize(&full_band_noise(200_000, 3), 24);
    write_alac(&path, &samples, 24, 600);
    let report = inspect(&path).report;
    assert_eq!(report.integrity.status, "unverified");
    assert_eq!(report.grade, GRADE_CLEAN);
}

#[test]
fn a_damaged_alac_file_is_reported() {
    let dir = TempDir::new("alac-damaged");
    let path = dir.file("song.m4a");
    write_alac(&path, &quantize(&full_band_noise(60_000, 3), 24), 24, RATE);
    let whole = std::fs::read(&path).expect("alac");
    let mut bytes = whole.clone();
    // An element ALAC does not have, where the ninth packet starts.
    let start = 16 + 8 + 8 * packet(&[0; PACKET], 24).len();
    bytes[start] = 0b0100_0000;
    std::fs::write(&path, &bytes).expect("damaged packet");
    let report = inspect(&path).report;
    assert_eq!(report.integrity.status, "decode_error");
    assert_eq!(report.integrity.decoded_frames, 8 * PACKET as u64);
    assert_eq!(report.grade, GRADE_CORRUPT);

    // Sample tables that promise more packets than they place.
    let mut bytes = whole;
    let runs = bytes.windows(4).position(|kind| kind == b"stsc").unwrap();
    bytes[runs + 19] = 1;
    std::fs::write(&path, &bytes).expect("damaged table");
    assert!(matches!(
        run_check(&path, &HiResCheckOptions::default()),
        Err(HiResCheckError::Failed(_))
    ));
}

#[test]
fn other_codecs_in_an_mp4_file_are_left_out() {
    let dir = TempDir::new("alac-aac");
    let path = dir.file("song.m4a");
    write_alac(&path, &[0; 5_000], 16, RATE);
    let mut bytes = std::fs::read(&path).expect("alac");
    let entry = bytes.windows(4).position(|kind| kind == b"alac").unwrap();
    bytes[entry..entry + 4].copy_from_slice(b"mp4a");
    std::fs::write(&path, &bytes).expect("aac");
    assert_eq!(
        run_check(&path, &HiResCheckOptions::default()),
        Err(HiResCheckError::Unsupported)
    );
}
