//! DSF/DFF header metadata and embedded ID3 tags.
//!
//! The Android Direct USB path decodes DSD separately; this reader only feeds
//! library rows, so it validates the container and reports its properties
//! without touching the (usually very large) audio payload.

use super::{CoverArt, exact, file::tag_fields, id3, seek};
use serde_json::Value;
use std::io::{Read, Seek, SeekFrom};
use std::ops::Range;

const DSD_RATES: [u32; 4] = [2_822_400, 5_644_800, 11_289_600, 22_579_200];

struct DsdInfo {
    sample_rate: u32,
    channels: u32,
    duration: i64,
    tag: Option<Range<u64>>,
}

pub(super) fn read_metadata(
    file: &mut (impl Read + Seek),
    format: &str,
    cover: Option<&mut Option<CoverArt>>,
) -> Result<Value, String> {
    seek(file, SeekFrom::Start(0))?;
    let info = match format {
        "dsf" => read_dsf_info(file)?,
        "dff" => read_dff_info(file)?,
        _ => return Err("unsupported DSD container".into()),
    };
    // Stream frames from the selected range. A metadata-only scan can skip
    // pictures by seeking. A bad tag cannot extend into the next DFF chunk.
    let (metadata, artwork) = if let Some(tag) = info.tag {
        seek(file, SeekFrom::Start(tag.start))?;
        let available = (tag.end - tag.start).min(32 << 20);
        id3::v2_with_cover(file, cover.is_some(), Some(available)).unwrap_or_default()
    } else {
        Default::default()
    };
    if let Some(slot) = cover {
        *slot = artwork;
    }
    let mut result = tag_fields(metadata, true)?;
    result.insert("format".into(), format.into());
    result.insert("channels".into(), info.channels.into());
    result.insert("sample_rate".into(), info.sample_rate.into());
    result.insert("bit_depth".into(), 1.into());
    result.insert("duration".into(), info.duration.into());
    Ok(Value::Object(result))
}

fn read_dsf_info(file: &mut (impl Read + Seek)) -> Result<DsdInfo, String> {
    let mut header = [0_u8; 28];
    exact(file, &mut header)?;
    if &header[..4] != b"DSD " {
        return Err("not a DSF file".into());
    }
    if le_u64(&header[4..12]) != 28 {
        return Err("invalid DSF header size".into());
    }
    let length = le_u64(&header[12..20]);
    let tag_offset = le_u64(&header[20..28]);

    let mut fmt = [0_u8; 12];
    exact(file, &mut fmt)?;
    let fmt_size = le_u64(&fmt[4..12]);
    if &fmt[..4] != b"fmt " || fmt_size < 52 {
        return Err("missing DSF format chunk".into());
    }
    let mut body = [0_u8; 40];
    exact(file, &mut body)?;
    if le_u32(&body[..4]) != 1 || le_u32(&body[4..8]) != 0 {
        return Err("unsupported DSF format".into());
    }
    let channels = le_u32(&body[12..16]);
    let rate = le_u32(&body[16..20]);
    let bits = le_u32(&body[20..24]);
    let samples = le_u64(&body[24..32]);
    let block_size = u64::from(le_u32(&body[32..36]));
    validate_channel_count(channels)?;
    validate_rate(rate)?;
    if bits != 1 && bits != 8 {
        return Err("unsupported DSF sample order".into());
    }
    if samples == 0 || !(1..=65_536).contains(&block_size) {
        return Err("invalid DSF sample count or block size".into());
    }

    let end = seek(file, SeekFrom::End(0))?;
    if length > end || fmt_size > length.saturating_sub(28) {
        return Err("truncated DSF file".into());
    }
    // Match the player's block layout without fetching the audio from the NAS.
    let mut position = 28 + fmt_size;
    let blocks = samples.div_ceil(8).div_ceil(block_size);
    let data_end = loop {
        if length - position < 12 {
            return Err("missing DSF data chunk".into());
        }
        seek(file, SeekFrom::Start(position))?;
        let mut header = [0; 12];
        exact(file, &mut header)?;
        let size = le_u64(&header[4..]);
        if size < 12 || size > length - position {
            return Err("invalid DSF chunk size".into());
        }
        position += size;
        if &header[..4] == b"data" {
            if blocks > (size - 12) / block_size / u64::from(channels) {
                return Err("truncated DSF audio".into());
            }
            break position;
        }
    };
    let tag = (data_end..end)
        .contains(&tag_offset)
        .then_some(tag_offset..end);
    let duration = samples
        .checked_div(u64::from(rate))
        .and_then(|value| i64::try_from(value).ok())
        .ok_or("DSF duration overflow")?;
    Ok(DsdInfo {
        sample_rate: rate,
        channels,
        duration,
        tag,
    })
}

fn read_dff_info(file: &mut (impl Read + Seek)) -> Result<DsdInfo, String> {
    let mut header = [0_u8; 16];
    exact(file, &mut header)?;
    if &header[..4] != b"FRM8" || &header[12..16] != b"DSD " {
        return Err("not a DSDIFF file".into());
    }
    let form_size = be_u64(&header[4..12]);
    let form_end = 12_u64
        .checked_add(form_size)
        .ok_or("DSDIFF form size overflow")?;
    let actual_end = seek(file, SeekFrom::End(0))?;
    if form_end < 16 || form_end > actual_end {
        return Err("truncated DSDIFF form".into());
    }

    let mut rate = 0_u32;
    let mut channels = 0_u32;
    let mut compression = [0; 4];
    let mut data_size = None;
    let mut tag = None;
    let mut position = 16_u64;
    while form_end.saturating_sub(position) >= 12 {
        let (id, data) = dff_chunk(file, &mut position, form_end)?;
        match &id {
            b"PROP" => read_dff_prop(file, data, &mut rate, &mut channels, &mut compression)?,
            b"DSD " => data_size = Some(data.end - data.start),
            b"DST " => return Err("compressed DST is not supported".into()),
            b"ID3 " | b"id3 " => tag = Some(data),
            _ => {}
        }
    }
    validate_channel_count(channels)?;
    validate_rate(rate)?;
    if &compression != b"DSD " {
        return Err("compressed DST is not supported".into());
    }
    let bytes = data_size.ok_or("DSDIFF has no DSD audio chunk")?;
    if bytes == 0 || !bytes.is_multiple_of(u64::from(channels)) {
        return Err("incomplete DSDIFF audio".into());
    }
    let per_channel = bytes / u64::from(channels);
    let duration = per_channel
        .checked_mul(8)
        .and_then(|bits| bits.checked_div(u64::from(rate)))
        .and_then(|value| i64::try_from(value).ok())
        .ok_or("DSDIFF duration overflow")?;
    Ok(DsdInfo {
        sample_rate: rate,
        channels,
        duration,
        tag,
    })
}

/// Both DSDIFF forms and their properties use padded big-endian chunks.
/// Leave the reader at the first payload byte and advance the next offset.
fn dff_chunk(
    file: &mut (impl Read + Seek),
    position: &mut u64,
    end: u64,
) -> Result<([u8; 4], Range<u64>), String> {
    seek(file, SeekFrom::Start(*position))?;
    let mut header = [0; 12];
    exact(file, &mut header)?;
    let start = *position + 12;
    let size = be_u64(&header[4..]);
    if size > end - start {
        return Err("truncated DSDIFF chunk".into());
    }
    let data = start..start + size;
    *position = data
        .end
        .checked_add(size & 1)
        .ok_or("invalid DSDIFF padding")?;
    Ok((header[..4].try_into().unwrap(), data))
}

fn read_dff_prop(
    file: &mut (impl Read + Seek),
    data: Range<u64>,
    rate: &mut u32,
    channels: &mut u32,
    compression: &mut [u8; 4],
) -> Result<(), String> {
    if data.end - data.start < 4 {
        return Err("truncated DSDIFF property chunk".into());
    }
    let mut form = [0_u8; 4];
    exact(file, &mut form)?;
    if &form != b"SND " {
        return Ok(());
    }
    let mut position = data.start + 4;
    while data.end.saturating_sub(position) >= 12 {
        let (id, field) = dff_chunk(file, &mut position, data.end)?;
        let size = field.end - field.start;
        match &id {
            b"FS  " if size >= 4 => {
                let mut value = [0_u8; 4];
                exact(file, &mut value)?;
                *rate = u32::from_be_bytes(value);
            }
            b"CHNL" if size >= 2 => {
                let mut value = [0_u8; 2];
                exact(file, &mut value)?;
                *channels = u32::from(u16::from_be_bytes(value));
            }
            b"CMPR" if size >= 4 => exact(file, compression)?,
            _ => {}
        }
    }
    Ok(())
}

fn validate_channel_count(channels: u32) -> Result<(), String> {
    if channels == 0 {
        return Err("DSD channel count is zero".into());
    }
    Ok(())
}

fn validate_rate(rate: u32) -> Result<(), String> {
    if !DSD_RATES.contains(&rate) {
        return Err("unsupported DSD sample rate".into());
    }
    Ok(())
}

fn le_u32(data: &[u8]) -> u32 {
    u32::from_le_bytes(data.try_into().unwrap())
}

fn le_u64(data: &[u8]) -> u64 {
    u64::from_le_bytes(data.try_into().unwrap())
}

fn be_u64(data: &[u8]) -> u64 {
    u64::from_be_bytes(data.try_into().unwrap())
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::tags::read_file_metadata;
    use std::io::Cursor;

    fn dsf(channels: u32, samples: u64, id3: Option<&[u8]>) -> Vec<u8> {
        let audio = samples.div_ceil(8).next_multiple_of(4096) * u64::from(channels);
        let tag_offset = id3.map_or(0, |_| 92 + audio);
        let total = 92 + audio as usize + id3.map_or(0, <[u8]>::len);
        let mut file = vec![0_u8; 92 + audio as usize];
        file[..4].copy_from_slice(b"DSD ");
        file[4..12].copy_from_slice(&28_u64.to_le_bytes());
        file[12..20].copy_from_slice(&(total as u64).to_le_bytes());
        file[20..28].copy_from_slice(&tag_offset.to_le_bytes());
        file[28..32].copy_from_slice(b"fmt ");
        file[32..40].copy_from_slice(&52_u64.to_le_bytes());
        file[40..44].copy_from_slice(&1_u32.to_le_bytes());
        file[44..48].copy_from_slice(&0_u32.to_le_bytes());
        file[48..52].copy_from_slice(
            &match channels {
                1 => 1_u32,
                2 => 2_u32,
                _ => 7_u32,
            }
            .to_le_bytes(),
        );
        file[52..56].copy_from_slice(&channels.to_le_bytes());
        file[56..60].copy_from_slice(&2_822_400_u32.to_le_bytes());
        file[60..64].copy_from_slice(&1_u32.to_le_bytes());
        file[64..72].copy_from_slice(&samples.to_le_bytes());
        file[72..76].copy_from_slice(&4096_u32.to_le_bytes());
        file[80..84].copy_from_slice(b"data");
        file[84..92].copy_from_slice(&(12 + audio).to_le_bytes());
        if let Some(tag) = id3 {
            file.extend_from_slice(tag);
        }
        file
    }

    fn id3(title: &str) -> Vec<u8> {
        let mut body = vec![0_u8];
        body.extend_from_slice(title.as_bytes());
        let mut frame = b"TIT2".to_vec();
        frame.extend_from_slice(&(body.len() as u32).to_be_bytes());
        frame.extend_from_slice(&[0, 0]);
        frame.extend_from_slice(&body);
        let size = frame.len() as u32;
        let mut tag = b"ID3\x03\x00\x00".to_vec();
        tag.extend_from_slice(&[
            ((size >> 21) & 0x7f) as u8,
            ((size >> 14) & 0x7f) as u8,
            ((size >> 7) & 0x7f) as u8,
            (size & 0x7f) as u8,
        ]);
        tag.extend_from_slice(&frame);
        tag
    }

    fn dsf_metadata(bytes: Vec<u8>) -> Result<Value, String> {
        let mut reader = Cursor::new(bytes);
        read_file_metadata(&mut reader, "test.dsf", "test.dsf", &|| Ok(()))
    }

    #[test]
    fn reads_stereo_dsf_header_and_duration() {
        let metadata = dsf_metadata(dsf(2, 2_822_400 * 10, None)).unwrap();
        assert_eq!(metadata["format"], "dsf");
        assert_eq!(metadata["channels"], 2);
        assert_eq!(metadata["sample_rate"], 2_822_400);
        assert_eq!(metadata["bit_depth"], 1);
        assert_eq!(metadata["duration"], 10);
    }

    #[test]
    fn reads_dsf_id3_title_at_the_metadata_pointer() {
        let metadata = dsf_metadata(dsf(2, 2_822_400, Some(&id3("Hallo")))).unwrap();
        assert_eq!(metadata["title"], "Hallo");
        assert_eq!(metadata["duration"], 1);
    }

    #[test]
    fn rereads_a_seekable_source_using_its_display_name() {
        let mut file = Cursor::new(dsf(1, 32, Some(&id3("Mono"))));
        for _ in 0..2 {
            let metadata =
                read_file_metadata(&mut file, "source", "track.DSF", &|| Ok(())).unwrap();
            assert_eq!(metadata["title"], "Mono");
            assert_eq!(metadata["channels"], 1);
        }
    }

    #[test]
    fn rejects_missing_or_incomplete_dsf_audio() {
        assert!(dsf_metadata(dsf(0, 32, None)).is_err());
        let mut missing = dsf(2, 32, None);
        missing.truncate(80);
        missing[12..20].copy_from_slice(&80_u64.to_le_bytes());
        assert!(dsf_metadata(missing).is_err());
        let mut partial = dsf(2, 32, None);
        partial[84..92].copy_from_slice(&(12 + 4096_u64).to_le_bytes());
        assert!(dsf_metadata(partial).is_err());
    }

    #[test]
    fn reads_channels_above_two_for_the_network_filter() {
        let metadata = dsf_metadata(dsf(6, 32, None)).unwrap();
        assert_eq!(metadata["channels"], 6);
    }

    fn chunk(id: &[u8; 4], data: &[u8]) -> Vec<u8> {
        let mut out = id.to_vec();
        out.extend_from_slice(&(data.len() as u64).to_be_bytes());
        out.extend_from_slice(data);
        if data.len() % 2 == 1 {
            out.push(0);
        }
        out
    }

    fn dff(tag: &[u8], compression: &[u8; 4]) -> Vec<u8> {
        let rate = 2_822_400_u32;
        let channels = 2_u16;
        let bytes = u64::from(channels) * u64::from(rate) / 8;
        let mut prop_body = b"SND ".to_vec();
        prop_body.extend_from_slice(&chunk(b"FS  ", &rate.to_be_bytes()));
        let mut channel_data = channels.to_be_bytes().to_vec();
        for channel in 0..channels {
            channel_data.extend_from_slice(&[b'L', b'F', b'L', b'0' + channel as u8]);
        }
        prop_body.extend_from_slice(&chunk(b"CHNL", &channel_data));
        prop_body.extend_from_slice(&chunk(b"CMPR", compression));
        let prop = chunk(b"PROP", &prop_body);
        let mut payload = b"DSD ".to_vec();
        payload.extend_from_slice(&prop);
        payload.extend_from_slice(&chunk(b"ID3 ", tag));
        payload.extend_from_slice(&chunk(b"DSD ", &vec![0; bytes as usize]));
        let mut file = b"FRM8".to_vec();
        file.extend_from_slice(&(payload.len() as u64).to_be_bytes());
        file.extend_from_slice(&payload);
        file
    }

    fn dff_metadata(bytes: Vec<u8>) -> Result<Value, String> {
        read_file_metadata(&mut Cursor::new(bytes), "test.DFF", "", &|| Ok(()))
    }

    #[test]
    fn reads_dff_properties_and_duration() {
        let metadata = dff_metadata(dff(&id3("Song"), b"DSD ")).unwrap();
        assert_eq!(metadata["title"], "Song");
        assert_eq!(metadata["format"], "dff");
        assert_eq!(metadata["channels"], 2);
        assert_eq!(metadata["sample_rate"], 2_822_400);
        assert_eq!(metadata["bit_depth"], 1);
        assert_eq!(metadata["duration"], 1);
    }

    #[test]
    fn dff_id3_cannot_extend_into_the_audio_chunk() {
        let mut tag = id3("Song");
        tag[9] += 12;
        let metadata = dff_metadata(dff(&tag, b"DSD ")).unwrap();
        assert_eq!(metadata["title"], "");
        assert_eq!(metadata["duration"], 1);
    }

    #[test]
    fn rejects_compressed_or_truncated_dff() {
        assert!(dff_metadata(dff(&[], b"DST ")).is_err());
        let mut truncated = dff(&[], b"DSD ");
        truncated.pop();
        assert!(dff_metadata(truncated).is_err());
    }
}
