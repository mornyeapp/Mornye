//! DSF/DFF header metadata and DSF ID3 tags.
//!
//! The Android Direct USB path decodes DSD separately; this reader only feeds
//! library rows, so it validates the container and reports its properties
//! without touching the (usually very large) audio payload.

use super::{AudioMetadata, CoverArt, exact, file::tag_fields, id3, v2_tag_length};
use serde_json::Value;
use std::io::{Cursor, Read, Seek, SeekFrom};

const DSD_RATES: [u32; 4] = [2_822_400, 5_644_800, 11_289_600, 22_579_200];

struct DsdInfo {
    sample_rate: u32,
    channels: u32,
    duration: i64,
    tag_offset: Option<u64>,
}

pub(super) fn read_metadata(
    file: &mut (impl Read + Seek),
    format: &str,
    cover: Option<&mut Option<CoverArt>>,
) -> Result<Value, String> {
    let info = match format {
        "dsf" => read_dsf_info(file)?,
        "dff" => read_dff_info(file)?,
        _ => return Err("unsupported DSD container".into()),
    };
    let mut metadata = AudioMetadata::default();
    if let Some(offset) = info.tag_offset {
        metadata = read_id3(file, offset, cover);
    }
    let mut result = tag_fields(metadata, true)?;
    result.insert("format".into(), format.into());
    result.insert("channels".into(), info.channels.into());
    result.insert("sample_rate".into(), info.sample_rate.into());
    result.insert("bit_depth".into(), 1.into());
    result.insert("duration".into(), info.duration.into());
    Ok(Value::Object(result))
}

/// ID3 readers start the tag at offset zero of their reader; DSF stores the
/// tag at an arbitrary file offset. Stage only the tag itself, bounded by the
/// frame header, as a cursor.
fn read_id3(
    file: &mut (impl Read + Seek),
    offset: u64,
    cover: Option<&mut Option<CoverArt>>,
) -> AudioMetadata {
    let parsed = (|| -> Result<AudioMetadata, String> {
        file.seek(SeekFrom::Start(offset))
            .map_err(|error| error.to_string())?;
        let mut header = [0_u8; 10];
        exact(file, &mut header)?;
        let length = v2_tag_length(&header).ok_or("invalid ID3 tag header")?;
        if !(10..=32 * 1024 * 1024).contains(&length) {
            return Err("ID3 tag is too large".into());
        }
        let mut bytes = Vec::with_capacity(length as usize);
        bytes.extend_from_slice(&header);
        let mut rest = vec![0_u8; (length - 10) as usize];
        exact(file, &mut rest)?;
        bytes.extend_from_slice(&rest);
        let mut tag = Cursor::new(bytes);
        match cover {
            Some(slot) => id3::read_with_cover(&mut tag, slot),
            None => id3::read(&mut tag),
        }
    })();
    parsed.unwrap_or_default()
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
    let tag_offset = le_u64(&header[20..28]);

    let mut fmt = [0_u8; 12];
    exact(file, &mut fmt)?;
    if &fmt[..4] != b"fmt " || le_u64(&fmt[4..12]) < 52 {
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
    validate_channel_count(channels)?;
    validate_rate(rate)?;
    if bits != 1 && bits != 8 {
        return Err("unsupported DSF sample order".into());
    }
    if samples == 0 {
        return Err("DSF contains no samples".into());
    }

    let end = file
        .seek(SeekFrom::End(0))
        .map_err(|error| error.to_string())?;
    let tag_offset = (tag_offset > 0 && tag_offset < end).then_some(tag_offset);
    let duration = samples
        .checked_div(u64::from(rate))
        .and_then(|value| i64::try_from(value).ok())
        .ok_or("DSF duration overflow")?;
    Ok(DsdInfo {
        sample_rate: rate,
        channels,
        duration,
        tag_offset,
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
    let actual_end = file
        .seek(SeekFrom::End(0))
        .map_err(|error| error.to_string())?;
    let end = form_end.min(actual_end);
    if end < 16 {
        return Err("truncated DSDIFF form".into());
    }

    let mut rate = 0_u32;
    let mut channels = 0_u32;
    let mut compression = String::new();
    let mut data_size = None;
    let mut tag_offset = None;
    let mut position = 16_u64;
    while position + 12 <= end {
        file.seek(SeekFrom::Start(position))
            .map_err(|error| error.to_string())?;
        let mut chunk = [0_u8; 12];
        exact(file, &mut chunk)?;
        let id = &chunk[..4];
        let size = be_u64(&chunk[4..12]);
        let data_start = position + 12;
        let data_end = data_start
            .checked_add(size)
            .ok_or("DSDIFF chunk size overflow")?;
        if data_end > end {
            return Err("truncated DSDIFF chunk".into());
        }
        match id {
            b"PROP" => read_dff_prop(
                file,
                data_start,
                data_end,
                &mut rate,
                &mut channels,
                &mut compression,
            )?,
            b"DSD " => data_size = Some(size),
            b"DST " => return Err("compressed DST is not supported".into()),
            b"ID3 " | b"id3 " => tag_offset = Some(data_start),
            _ => {}
        }
        let next = data_end
            .checked_add(size & 1)
            .ok_or("DSDIFF chunk padding overflow")?;
        if next <= position {
            return Err("DSDIFF chunk does not advance".into());
        }
        position = next;
    }
    validate_channel_count(channels)?;
    validate_rate(rate)?;
    if !compression.is_empty() && compression != "DSD " {
        return Err("compressed DST is not supported".into());
    }
    let bytes = data_size.ok_or("DSDIFF has no DSD audio chunk")?;
    let per_channel = bytes
        .checked_div(u64::from(channels))
        .ok_or("DSDIFF channel count is zero")?;
    let duration = per_channel
        .checked_mul(8)
        .and_then(|bits| bits.checked_div(u64::from(rate)))
        .and_then(|value| i64::try_from(value).ok())
        .ok_or("DSDIFF duration overflow")?;
    let tag_offset = tag_offset.and_then(|offset| (offset < actual_end).then_some(offset));
    Ok(DsdInfo {
        sample_rate: rate,
        channels,
        duration,
        tag_offset,
    })
}

fn read_dff_prop(
    file: &mut (impl Read + Seek),
    start: u64,
    end: u64,
    rate: &mut u32,
    channels: &mut u32,
    compression: &mut String,
) -> Result<(), String> {
    if start + 4 > end {
        return Err("truncated DSDIFF property chunk".into());
    }
    file.seek(SeekFrom::Start(start))
        .map_err(|error| error.to_string())?;
    let mut form = [0_u8; 4];
    exact(file, &mut form)?;
    if &form != b"SND " {
        return Ok(());
    }
    let mut position = start + 4;
    while position + 12 <= end {
        file.seek(SeekFrom::Start(position))
            .map_err(|error| error.to_string())?;
        let mut chunk = [0_u8; 12];
        exact(file, &mut chunk)?;
        let id = &chunk[..4];
        let size = be_u64(&chunk[4..12]);
        let data_start = position + 12;
        let data_end = data_start
            .checked_add(size)
            .ok_or("DSDIFF property size overflow")?;
        if data_end > end {
            return Err("truncated DSDIFF property".into());
        }
        match id {
            b"FS  " if size >= 4 => {
                file.seek(SeekFrom::Start(data_start))
                    .map_err(|error| error.to_string())?;
                let mut value = [0_u8; 4];
                exact(file, &mut value)?;
                *rate = u32::from_be_bytes(value);
            }
            b"CHNL" if size >= 2 => {
                file.seek(SeekFrom::Start(data_start))
                    .map_err(|error| error.to_string())?;
                let mut value = [0_u8; 2];
                exact(file, &mut value)?;
                *channels = u32::from(u16::from_be_bytes(value));
            }
            b"CMPR" if size >= 4 => {
                file.seek(SeekFrom::Start(data_start))
                    .map_err(|error| error.to_string())?;
                let mut value = [0_u8; 4];
                exact(file, &mut value)?;
                *compression = String::from_utf8_lossy(&value).into_owned();
            }
            _ => {}
        }
        let next = data_end
            .checked_add(size & 1)
            .ok_or("DSDIFF property padding overflow")?;
        if next <= position {
            return Err("DSDIFF property does not advance".into());
        }
        position = next;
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
        let tag_offset = id3.map(|_| 80_u64).unwrap_or(0);
        let total = 80 + id3.map_or(0, <[u8]>::len);
        let mut file = vec![0_u8; 80];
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
        let mut bytes = dsf(2, 2_822_400 * 10, None);
        let tag = id3("Hallo");
        bytes[20..28].copy_from_slice(&80_u64.to_le_bytes());
        bytes[12..20].copy_from_slice(&((80 + tag.len()) as u64).to_le_bytes());
        bytes.extend_from_slice(&tag);
        let metadata = dsf_metadata(bytes).unwrap();
        assert_eq!(metadata["title"], "Hallo");
        assert_eq!(metadata["duration"], 10);
    }

    #[test]
    fn reads_channels_above_two_for_the_network_filter() {
        let metadata = dsf_metadata(dsf(6, 2_822_400 * 10, None)).unwrap();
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

    #[test]
    fn reads_dff_properties_and_duration() {
        let rate = 2_822_400_u32;
        let channels = 2_u16;
        let seconds = 1_u64;
        let bytes = u64::from(channels) * u64::from(rate) / 8 * seconds;
        let mut prop_body = b"SND ".to_vec();
        prop_body.extend_from_slice(&chunk(b"FS  ", &rate.to_be_bytes()));
        let mut channel_data = channels.to_be_bytes().to_vec();
        for channel in 0..channels {
            channel_data.extend_from_slice(&[b'L', b'F', b'L', b'0' + channel as u8]);
        }
        prop_body.extend_from_slice(&chunk(b"CHNL", &channel_data));
        prop_body.extend_from_slice(&chunk(b"CMPR", b"DSD "));
        let prop = chunk(b"PROP", &prop_body);
        let mut payload = b"DSD ".to_vec();
        payload.extend_from_slice(&prop);
        let mut data = bytes.to_be_bytes().to_vec();
        data.extend(std::iter::repeat_n(0_u8, bytes as usize));
        payload.extend_from_slice(&chunk(b"DSD ", &data));
        let mut file = b"FRM8".to_vec();
        file.extend_from_slice(&(payload.len() as u64).to_be_bytes());
        file.extend_from_slice(&payload);
        let mut reader = Cursor::new(file);
        let metadata = read_file_metadata(&mut reader, "test.dff", "test.dff", &|| Ok(())).unwrap();
        assert_eq!(metadata["format"], "dff");
        assert_eq!(metadata["channels"], 2);
        assert_eq!(metadata["sample_rate"], 2_822_400);
        assert_eq!(metadata["bit_depth"], 1);
        assert_eq!(metadata["duration"], 1);
    }
}
