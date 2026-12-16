use containr::TrackKind;
use containr::mp4::{Brand, MuxOptions, Muxer, PacketIn, SampleEntrySpec, TrackSpec};
use std::fs::File;
use std::io::{BufRead, BufReader, Read, Write};
use std::path::Path;

/// Package FFmpeg's decrypted, stream-copied packets using the source's
/// Dolby sample description. Only one packet needs to fit in memory.
pub(crate) fn mux(
    directory: &str,
    entry: &[u8],
    check: &dyn Fn() -> Result<(), String>,
) -> Result<(), Box<dyn std::error::Error>> {
    if entry.len() < 36 || entry.len() > 65536 || entry.get(4..8) != Some(b"ac-4") {
        return Err("invalid AC-4 sample description".into());
    }
    let dir = Path::new(directory);
    let mut payload = BufReader::new(File::open(dir.join("packets.bin"))?);
    let frames = BufReader::new(File::open(dir.join("packets.crc"))?);
    let output = File::options()
        .read(true)
        .write(true)
        .create_new(true)
        .open(dir.join("audio.partial.mp4"))?;
    let mut muxer = Muxer::new(
        output,
        MuxOptions {
            brand: Brand::Mp42,
            ..MuxOptions::default()
        },
    )?;
    let mut rate = None;
    let mut track = None;
    let mut ac4 = false;
    let mut next_dts = 0i64;
    let mut data = Vec::new();
    for line in frames.lines() {
        check()?;
        let line = line?;
        if let Some(value) = line.strip_prefix("#tb 0: 1/") {
            rate = Some(value.trim().parse::<u32>()?);
        } else if line.starts_with("#codec_id 0:") {
            ac4 = line.trim_end() == "#codec_id 0: ac4";
        } else if !line.starts_with('#') && !line.is_empty() {
            let mut fields = line.split(',').map(str::trim);
            if !ac4 || fields.next() != Some("0") {
                return Err("expected one AC-4 stream".into());
            }
            let dts: i64 = fields.next().ok_or("missing DTS")?.parse()?;
            let pts: i64 = fields.next().ok_or("missing PTS")?.parse()?;
            let duration: u32 = fields.next().ok_or("missing duration")?.parse()?;
            let size: usize = fields.next().ok_or("missing size")?.parse()?;
            if dts != next_dts || pts != dts || duration == 0 || !(1..=0x1000000).contains(&size) {
                return Err("unsupported AC-4 packet timing or size".into());
            }
            fields.next().ok_or("missing checksum")?;
            let sync = match fields.next() {
                None => true,
                Some("F=0x0") if fields.next().is_none() => false,
                _ => return Err("unsupported AC-4 packet side data".into()),
            };
            let id = match track {
                Some(id) => id,
                None => {
                    let spec = TrackSpec::new(
                        TrackKind::Audio,
                        rate.ok_or("missing track timescale")?,
                        SampleEntrySpec::Raw(entry.to_vec()),
                    );
                    let id = muxer.add_track(spec)?;
                    track = Some(id);
                    id
                }
            };
            data.resize(size, 0);
            payload.read_exact(&mut data)?;
            muxer.write_packet(
                id,
                &PacketIn {
                    data: &data,
                    pts,
                    dts,
                    duration: Some(duration.into()),
                    sync,
                },
            )?;
            next_dts = dts
                .checked_add(duration.into())
                .ok_or("duration overflow")?;
        }
    }
    if track.is_none() || !payload.fill_buf()?.is_empty() {
        return Err("AC-4 packet manifest does not match the payload".into());
    }
    muxer.finish()?.flush()?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;

    #[test]
    fn writes_original_sample_entry_and_packets_to_an_iso_mp4() {
        let dir = tempfile::tempdir().unwrap();
        let mut entry = vec![0; 45];
        entry[..4].copy_from_slice(&45u32.to_be_bytes());
        entry[4..8].copy_from_slice(b"ac-4");
        entry[15] = 1;
        entry[24..26].copy_from_slice(&6u16.to_be_bytes());
        entry[32..36].copy_from_slice(&(48000u32 << 16).to_be_bytes());
        entry[36..40].copy_from_slice(&9u32.to_be_bytes());
        entry[40..44].copy_from_slice(b"dac4");
        fs::write(dir.path().join("packets.bin"), b"firstsecond").unwrap();
        fs::write(
            dir.path().join("packets.crc"),
            "#tb 0: 1/48000\n#codec_id 0: ac4\n0,0,0,1920,5,0x0\n0,1920,1920,1920,6,0x0, F=0x0\n",
        )
        .unwrap();
        mux(dir.path().to_str().unwrap(), &entry, &|| Ok(())).unwrap();
        let mp4 = fs::read(dir.path().join("audio.partial.mp4")).unwrap();
        assert_eq!(&mp4[4..12], b"ftypmp42");
        assert!(mp4.windows(entry.len()).any(|bytes| bytes == entry));
        assert!(mp4.windows(11).any(|bytes| bytes == b"firstsecond"));
    }
}
