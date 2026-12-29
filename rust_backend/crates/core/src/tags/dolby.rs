//! Raw Dolby streams have no MP4 atoms and often have no tags. Check
//! consecutive frame boundaries before accepting a filename as the title.

use super::{AudioMetadata, CoverArt, id3, read_prefix, seek};
use crate::media::AudioQuality;
use std::io::{Read, Seek, SeekFrom};

// ATSC A/52, AC-3 syncinfo and Annex E. AC-3 sizes are in 16-bit words.
fn ac3(header: &[u8; 7]) -> Option<(&'static str, i64, u64)> {
    let bsid = header[5] >> 3;
    let fscod = usize::from(header[4] >> 6);
    let rates = [48000, 44100, 32000];
    if bsid <= 10 {
        let code = header[4] & 63;
        let kbps = [
            32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 384, 448, 512, 576, 640,
        ];
        let bitrate = kbps.get(usize::from(code / 2))?;
        let rate = *rates.get(fscod)?;
        let words = match fscod {
            0 => bitrate * 2,
            1 => bitrate * 320 / 147 + u64::from(code & 1),
            _ => bitrate * 3,
        };
        Some(("ac3", rate >> bsid.saturating_sub(8), words * 2))
    } else if bsid <= 16 && header[2] >> 6 != 3 {
        let words = (u16::from_be_bytes([header[2], header[3]]) & 0x7ff) + 1;
        let rate = if fscod == 3 {
            rates.get(usize::from((header[4] >> 4) & 3))? / 2
        } else {
            rates[fscod]
        };
        Some(("eac3", rate, u64::from(words) * 2))
    } else {
        None
    }
}

// ETSI TS 103 190. The payload length excludes the sync header and CRC.
fn frame(header: &[u8; 7]) -> Option<(&'static str, i64, u64)> {
    match &header[..2] {
        [0x0b, 0x77] => ac3(header),
        [0xac, 0x40 | 0x41] => {
            let short = u16::from_be_bytes([header[2], header[3]]);
            let (prefix, size) = if short == u16::MAX {
                (
                    7,
                    u64::from(u32::from_be_bytes([0, header[4], header[5], header[6]])),
                )
            } else {
                (4, u64::from(short))
            };
            let crc = if header[1] == 0x41 { 2 } else { 0 };
            // The sample rate is in the AC-4 payload. Do not guess it.
            (size >= 4).then_some(("ac4", 0, prefix + size + crc))
        }
        _ => None,
    }
}

pub(super) fn read(
    reader: &mut (impl Read + Seek),
    cover: Option<&mut Option<CoverArt>>,
    quality: &mut Option<AudioQuality>,
) -> Result<AudioMetadata, String> {
    let length = seek(reader, SeekFrom::End(0))?;
    let mut prefix = [0; 10];
    let read = read_prefix(reader, 0, &mut prefix)?;
    let tag = id3::v2_tag_length(&prefix[..read]);
    let mut offset = tag.unwrap_or(0);
    let mut stream = None;
    for _ in 0..3 {
        let mut header = [0; 7];
        if read_prefix(reader, offset, &mut header)? < header.len() {
            return Err("truncated Dolby sync header".into());
        }
        let (codec, rate, bytes) = frame(&header).ok_or("invalid Dolby sync header")?;
        if bytes < 8
            || bytes > length.saturating_sub(offset)
            || stream.is_some_and(|info| info != (codec, rate))
        {
            return Err("incomplete or inconsistent Dolby frames".into());
        }
        stream = Some((codec, rate));
        offset += bytes;
    }
    let (codec, sample_rate) = stream.ok_or("missing Dolby frames")?;
    *quality = Some(AudioQuality {
        codec: codec.into(),
        sample_rate,
        ..AudioQuality::default()
    });
    if tag.is_none() {
        return Ok(AudioMetadata::default());
    }
    seek(reader, SeekFrom::Start(0))?;
    Ok(match cover {
        Some(slot) => id3::read_with_cover(reader, slot),
        None => id3::read(reader),
    }
    .unwrap_or_default())
}
