use super::{AudioQuality, flac_quality, read_at};
use std::io::{Read, Seek, SeekFrom};

pub(crate) struct Reader<'a, R> {
    pub(crate) file: &'a mut R,
    pub(crate) size: u64,
    pub(crate) check: &'a dyn Fn() -> Result<(), String>,
}

#[derive(Clone, Copy)]
pub(crate) struct Atom {
    pub(crate) start: u64,
    pub(crate) end: u64,
    pub(crate) payload: u64,
    pub(crate) kind: [u8; 4],
}

/// Album pictures in covr are metadata, outside the movie's tracks.
pub(crate) fn has_video_track(file: &mut (impl Read + Seek), is_m4a: bool) -> Result<bool, String> {
    let size = file.seek(SeekFrom::End(0)).map_err(|e| e.to_string())?;
    let mut reader = Reader {
        file,
        size,
        check: &|| Ok(()),
    };
    let Some(moov) = reader.find(0, size, b"moov")? else {
        return Ok(false);
    };
    let mut next = moov.payload;
    let mut has_visual_track = false;
    let mut has_audio = false;
    while let Some(track) = reader.find(next, moov.end, b"trak")? {
        next = track.end;
        let Some(media) = reader.find(track.payload, track.end, b"mdia")? else {
            continue;
        };
        let Some(handler) = reader.find(media.payload, media.end, b"hdlr")? else {
            continue;
        };
        if handler.end - handler.payload >= 12 {
            match &read_at::<4>(reader.file, handler.payload + 8)? {
                b"soun" => has_audio = true,
                b"vide" => {
                    if !reader
                        .is_non_motion_track(media, moov, is_m4a)
                        .unwrap_or(false)
                    {
                        return Ok(true);
                    }
                    has_visual_track = true;
                }
                _ => {}
            }
        }
    }
    Ok(has_visual_track && !has_audio)
}

pub(super) fn probe(
    file: &mut (impl Read + Seek),
    check: &dyn Fn() -> Result<(), String>,
) -> Result<AudioQuality, String> {
    let size = file.seek(SeekFrom::End(0)).map_err(|e| e.to_string())?;
    let mut reader = Reader { file, size, check };
    let moov = reader
        .find(0, size, b"moov")
        .map_err(|e| format!("failed to find moov atom: {e}"))?
        .ok_or("moov atom not found")?;
    let mut duration = reader
        .find(moov.payload, moov.end, b"mvhd")
        .ok()
        .flatten()
        .map_or(0, |atom| reader.duration(atom).unwrap_or(0));
    if duration <= 0 {
        let _ = reader.track_duration(moov.payload, moov.end, 0, &mut duration);
    }
    let (offset, kind) = reader.sample_entry(moov)?;
    let bytes = read_at::<32>(reader.file, offset)
        .map_err(|e| format!("failed to read audio sample entry: {e}"))?;
    let mut rate = u16::from_be_bytes(bytes[28..30].try_into().unwrap()) as i64;
    let mut depth = 0;
    if &kind == b"alac" || &kind == b"fLaC" {
        depth = u16::from_be_bytes(bytes[22..24].try_into().unwrap()) as i64;
        if let Some((bits, hz, samples)) = reader.specific_config(offset, &kind) {
            if bits > 0 {
                depth = bits;
            }
            if hz > 0 {
                rate = hz;
            }
            if samples > 0 && rate > 0 && duration <= 0 {
                duration = samples / rate;
            }
        }
    }
    (reader.check)()?;
    let bitrate = if let Some(bps) = reader
        .audio_entry_bitrate(offset)
        .or_else(|| reader.audio_sample_bitrate(moov, offset).ok().flatten())
    {
        (bps / 1000.0).round() as i64
    } else if duration > 0
        && let Some(bytes) = reader.media_data_bytes()
    {
        // The cover lives in moov; mdat holds the media alone.
        (bytes as f64 * 8.0 / duration as f64 / 1000.0).round() as i64
    } else {
        0
    };
    Ok(AudioQuality {
        bit_depth: depth,
        sample_rate: rate,
        duration,
        bitrate: if bitrate < 16 { 0 } else { bitrate },
        codec: match &kind {
            b"mp4a" => "aac",
            b"alac" => "alac",
            b"fLaC" => "flac",
            b"ec-3" => "eac3",
            b"ac-3" => "ac3",
            b"ac-4" => "ac4",
            b"Opus" => "opus",
            _ => unreachable!("recognized sample entry"),
        }
        .into(),
        // Go leaves total_samples zero for MP4, even when dfLa contains it.
        total_samples: 0,
    })
}

/// The most packets a track's tables may list: a day of audio at 192 kHz.
const MAX_PACKETS: u32 = 1 << 22;

/// An Apple Lossless track, with where each of its packets lies.
pub(super) struct AlacTrack {
    pub(super) config: [u8; 24],
    pub(super) seconds: f64,
    /// Offset and size, in playing order.
    pub(super) packets: Vec<(u64, u32)>,
}

/// The first Apple Lossless track of the file, if it has one.
pub(super) fn alac_track(file: &mut (impl Read + Seek)) -> Result<Option<AlacTrack>, String> {
    let size = file.seek(SeekFrom::End(0)).map_err(|e| e.to_string())?;
    let mut reader = Reader {
        file,
        size,
        check: &|| Ok(()),
    };
    let moov = reader
        .find(0, size, b"moov")?
        .ok_or("moov atom not found")?;
    let mut next = moov.payload;
    while let Some(track) = reader.find(next, moov.end, b"trak")? {
        next = track.end;
        let Some(media) = reader.find(track.payload, track.end, b"mdia")? else {
            continue;
        };
        let Some(table) = reader.sample_table(media)? else {
            continue;
        };
        let Some(config) = reader.alac_config(table)? else {
            continue;
        };
        let header = reader
            .find(media.payload, media.end, b"mdhd")?
            .ok_or("mdhd atom not found")?;
        let seconds = reader.duration_seconds(header)?;
        let packets = reader.packets(table)?;
        if packets.is_empty() && reader.find(moov.payload, moov.end, b"mvex")?.is_some() {
            return Err("fragmented M4A files cannot be read".into());
        }
        return Ok(Some(AlacTrack {
            config,
            seconds,
            packets,
        }));
    }
    Ok(None)
}

impl<R: Read + Seek> Reader<'_, R> {
    fn alac_config(&mut self, table: Atom) -> Result<Option<[u8; 24]>, String> {
        let Some(desc) = self.find(table.payload, table.end, b"stsd")? else {
            return Ok(None);
        };
        if desc.end - desc.payload < 16 {
            return Ok(None);
        }
        let entry = self.atom(desc.payload + 8, desc.end)?;
        if &entry.kind != b"alac" {
            return Ok(None);
        }
        let config = self
            .find(entry.payload + 28, entry.end, b"alac")?
            .filter(|config| config.end - config.payload >= 28)
            .ok_or("ALAC configuration not found")?;
        read_at(self.file, config.payload + 4).map(Some)
    }

    /// Where the sample tables place each packet of a track.
    fn packets(&mut self, table: Atom) -> Result<Vec<(u64, u32)>, String> {
        let sizes = self
            .sample_box(table, b"stsz")?
            .ok_or("stsz atom not found")?;
        let runs = self
            .sample_box(table, b"stsc")?
            .ok_or("stsc atom not found")?;
        let chunks: Vec<u64> = if let Some(offsets) = self.sample_box(table, b"stco")? {
            words(&offsets[4..]).map(u64::from).collect()
        } else {
            let offsets = self
                .sample_box(table, b"co64")?
                .ok_or("stco atom not found")?;
            let (offsets, _) = offsets[4..].as_chunks::<8>();
            offsets.iter().copied().map(u64::from_be_bytes).collect()
        };
        let mut head = words(&sizes);
        let (fixed, count) = (head.next().unwrap_or(0), head.next().unwrap_or(0));
        if count > MAX_PACKETS {
            return Err("too many packets in M4A file".into());
        }
        let listed = head.take(if fixed == 0 { count as usize } else { 0 });
        let constant = std::iter::repeat_n(fixed, if fixed == 0 { 0 } else { count as usize });
        let mut sizes = listed.chain(constant);
        // Each run: its first chunk, counted from 1, and the packets a chunk
        // holds from there on.
        let (runs, _) = runs[4..].as_chunks::<12>();
        let mut runs = runs
            .iter()
            .map(|run| {
                let mut run = words(run);
                (run.next().unwrap_or(0), run.next().unwrap_or(0))
            })
            .peekable();
        let mut per_chunk = 0;
        let mut packets = Vec::with_capacity(sizes.size_hint().0);
        for (number, mut offset) in (1..).zip(chunks) {
            while let Some((_, held)) = runs.next_if(|&(first, _)| first <= number) {
                per_chunk = held;
            }
            for size in sizes.by_ref().take(per_chunk as usize) {
                packets.push((offset, size));
                offset = offset.saturating_add(u64::from(size));
            }
        }
        if packets.len() != count as usize {
            return Err("incomplete sample tables in M4A file".into());
        }
        Ok(packets)
    }

    /// The contents of a sample table box, after its version and flags.
    fn sample_box(&mut self, table: Atom, kind: &[u8; 4]) -> Result<Option<Vec<u8>>, String> {
        let Some(atom) = self.find(table.payload, table.end, kind)? else {
            return Ok(None);
        };
        let length = atom.end - atom.payload;
        if atom.end > self.size || !(8..=u64::from(MAX_PACKETS) * 12 + 12).contains(&length) {
            return Err(format!(
                "invalid atom size for {}",
                String::from_utf8_lossy(kind)
            ));
        }
        let mut bytes = vec![0; length as usize - 4];
        self.file
            .seek(SeekFrom::Start(atom.payload + 4))
            .and_then(|_| self.file.read_exact(&mut bytes))
            .map_err(|e| e.to_string())?;
        Ok(Some(bytes))
    }

    fn audio_entry_bitrate(&mut self, offset: u64) -> Option<f64> {
        let entry = self.atom(offset.checked_sub(4)?, self.size).ok()?;
        let atom = self.find(offset + 32, entry.end, b"btrt").ok()??;
        if atom.end - atom.payload < 12 {
            return None;
        }
        let rate = u32::from_be_bytes(read_at(self.file, atom.payload + 8).ok()?);
        (rate > 0).then_some(f64::from(rate))
    }

    fn media_data_bytes(&mut self) -> Option<u64> {
        let (mut start, mut bytes) = (0, 0);
        while start + 8 <= self.size {
            let atom = self.atom(start, self.size).ok()?;
            if &atom.kind == b"mdat" {
                bytes += atom.end.min(self.size) - atom.payload;
            }
            start = atom.end;
        }
        (bytes > 0).then_some(bytes)
    }

    fn sample_table(&mut self, media: Atom) -> Result<Option<Atom>, String> {
        let Some(info) = self.find(media.payload, media.end, b"minf")? else {
            return Ok(None);
        };
        self.find(info.payload, info.end, b"stbl")
    }

    // Sum only this stream's compressed samples. Covers, padding and other
    // tracks can account for most of the bytes in a short recording.
    fn audio_sample_bitrate(&mut self, moov: Atom, offset: u64) -> Result<Option<f64>, String> {
        let mut next = moov.payload;
        while let Some(track) = self.find(next, moov.end, b"trak")? {
            next = track.end;
            if !(track.payload..track.end).contains(&offset) {
                continue;
            }
            let Some(media) = self.find(track.payload, track.end, b"mdia")? else {
                break;
            };
            let Some(header) = self.find(media.payload, media.end, b"mdhd")? else {
                break;
            };
            let seconds = self.duration_seconds(header)?;
            let Some(table) = self.sample_table(media)? else {
                break;
            };
            let Some(sizes) = self.find(table.payload, table.end, b"stsz")? else {
                break;
            };
            if seconds <= 0.0 || sizes.end > self.size || sizes.end - sizes.payload < 12 {
                break;
            }
            let fixed = u64::from(u32::from_be_bytes(read_at(self.file, sizes.payload + 4)?));
            let count = u64::from(u32::from_be_bytes(read_at(self.file, sizes.payload + 8)?));
            let mut bytes = fixed * count;
            if fixed == 0 {
                let mut remaining = count * 4;
                if remaining > sizes.end - sizes.payload - 12 {
                    break;
                }
                let mut buffer = [0; 4096];
                // The preceding read ended immediately before the size table.
                while remaining > 0 {
                    (self.check)()?;
                    let n = remaining.min(buffer.len() as u64) as usize;
                    self.file
                        .read_exact(&mut buffer[..n])
                        .map_err(|e| e.to_string())?;
                    for size in buffer[..n].as_chunks::<4>().0 {
                        bytes += u64::from(u32::from_be_bytes(*size));
                    }
                    remaining -= n as u64;
                }
            }
            return Ok((bytes > 0).then_some(bytes as f64 * 8.0 / seconds));
        }
        Ok(None)
    }

    fn is_non_motion_track(
        &mut self,
        media: Atom,
        moov: Atom,
        is_m4a: bool,
    ) -> Result<bool, String> {
        let Some(table) = self.sample_table(media)? else {
            return Ok(false);
        };
        let sizes = match self.find(table.payload, table.end, b"stsz")? {
            Some(atom) => Some(atom),
            None => self.find(table.payload, table.end, b"stz2")?,
        };
        let Some(sizes) = sizes else { return Ok(false) };
        if sizes.end - sizes.payload < 12 {
            return Ok(false);
        }
        let count = u32::from_be_bytes(read_at(self.file, sizes.payload + 8)?);
        if count > 1 {
            return Ok(false);
        }
        // An M4A remux can retain an empty track or one poster frame in the
        // original codec. Fragmented files can have more frames outside moov.
        let complete_m4a = is_m4a && self.find(moov.payload, moov.end, b"mvex")?.is_none();
        if count == 0 {
            return Ok(complete_m4a);
        }
        let Some(desc) = self.find(table.payload, table.end, b"stsd")? else {
            return Ok(false);
        };
        if desc.end - desc.payload < 16 {
            return Ok(false);
        }
        let codec = read_at::<4>(self.file, desc.payload + 12)?;
        Ok(matches!(&codec, b"jpeg" | b"mjpg" | b"png ")
            || (complete_m4a && u32::from_be_bytes(read_at(self.file, desc.payload + 4)?) == 1))
    }

    pub(crate) fn atom(&mut self, offset: u64, end: u64) -> Result<Atom, String> {
        (self.check)()?;
        if offset.checked_add(8).is_none_or(|value| value > self.size) {
            return Err("unexpected EOF".into());
        }
        let bytes = read_at::<8>(self.file, offset)?;
        let kind: [u8; 4] = bytes[4..8].try_into().unwrap();
        let mut size = u32::from_be_bytes(bytes[..4].try_into().unwrap()) as u64;
        let mut header = 8;
        if size == 1 {
            if offset.checked_add(16).is_none_or(|value| value > self.size) {
                return Err("unexpected EOF".into());
            }
            size = u64::from_be_bytes(read_at::<8>(self.file, offset + 8)?);
            header = 16;
        } else if size == 0 {
            size = end.saturating_sub(offset);
        }
        if size < header || offset.checked_add(size).is_none() || size > i64::MAX as u64 {
            return Err(format!(
                "invalid atom size for {}",
                String::from_utf8_lossy(&kind)
            ));
        }
        Ok(Atom {
            start: offset,
            end: offset + size,
            payload: offset + header,
            kind,
        })
    }

    fn find(&mut self, mut start: u64, end: u64, kind: &[u8; 4]) -> Result<Option<Atom>, String> {
        while start.checked_add(8).is_some_and(|value| value <= end) {
            let atom = self.atom(start, end)?;
            if &atom.kind == kind {
                return Ok(Some(atom));
            }
            start = atom.end;
        }
        Ok(None)
    }

    fn duration(&mut self, atom: Atom) -> Result<i64, String> {
        Ok(self.duration_seconds(atom)?.round() as i64)
    }

    fn duration_seconds(&mut self, atom: Atom) -> Result<f64, String> {
        let version = read_at::<1>(self.file, atom.payload)?[0];
        let (scale, duration) = if version == 1 {
            let bytes = read_at::<32>(self.file, atom.payload)?;
            (
                u32::from_be_bytes(bytes[20..24].try_into().unwrap()),
                u64::from_be_bytes(bytes[24..32].try_into().unwrap()),
            )
        } else {
            let bytes = read_at::<20>(self.file, atom.payload)?;
            (
                u32::from_be_bytes(bytes[12..16].try_into().unwrap()),
                u32::from_be_bytes(bytes[16..20].try_into().unwrap()) as u64,
            )
        };
        Ok(if scale > 0 {
            duration as f64 / scale as f64
        } else {
            0.0
        })
    }

    fn track_duration(
        &mut self,
        mut start: u64,
        end: u64,
        depth: usize,
        best: &mut i64,
    ) -> Result<(), String> {
        if depth >= 32 {
            return Err("MP4 nesting exceeds 32 levels".into());
        }
        while start.checked_add(8).is_some_and(|value| value <= end) {
            let atom = self.atom(start, end)?;
            match &atom.kind {
                b"mdhd" => *best = (*best).max(self.duration(atom).unwrap_or(0)),
                b"trak" | b"mdia" => {
                    self.track_duration(atom.payload, atom.end, depth + 1, best)?
                }
                _ => {}
            }
            start = atom.end;
        }
        Ok(())
    }

    // Walks the box tree so large udta/covr/stsz boxes are skipped by seeking;
    // the byte scan remains for files that nest entries unexpectedly.
    fn sample_entry(&mut self, atom: Atom) -> Result<(u64, [u8; 4]), String> {
        if let Ok(Some(found)) = self.find_sample_entry(atom.payload, atom.end, 0) {
            return Ok(found);
        }
        self.sample_entry_scan(atom)
    }

    fn find_sample_entry(
        &mut self,
        mut start: u64,
        end: u64,
        depth: usize,
    ) -> Result<Option<(u64, [u8; 4])>, String> {
        if depth >= 32 {
            return Ok(None);
        }
        while start.checked_add(8).is_some_and(|value| value <= end) {
            let atom = self.atom(start, end)?;
            match &atom.kind {
                b"mp4a" | b"alac" | b"fLaC" | b"ec-3" | b"ac-3" | b"ac-4" | b"Opus" => {
                    let absolute = atom.start + 4;
                    if absolute
                        .checked_add(32)
                        .is_none_or(|value| value > self.size)
                    {
                        return Err("audio info not found in M4A file".into());
                    }
                    return Ok(Some((absolute, atom.kind)));
                }
                b"trak" | b"mdia" | b"minf" | b"stbl" | b"dinf" => {
                    if let Some(found) =
                        self.find_sample_entry(atom.payload, atom.end, depth + 1)?
                    {
                        return Ok(Some(found));
                    }
                }
                b"stsd" => {
                    if let Some(children) = atom.payload.checked_add(8)
                        && children < atom.end
                        && let Some(found) =
                            self.find_sample_entry(children, atom.end, depth + 1)?
                    {
                        return Ok(Some(found));
                    }
                }
                _ => {}
            }
            start = atom.end;
        }
        Ok(None)
    }

    // Match Go's earliest recognized byte pattern, including chunk boundaries.
    // Do not load moov/mdat in full: some files put large covers in moov.
    fn sample_entry_scan(&mut self, atom: Atom) -> Result<(u64, [u8; 4]), String> {
        let mut offset = atom.start;
        let mut data = vec![0; 65536 + 3];
        let mut tail = 0;
        while offset < atom.end {
            (self.check)()?;
            let length = (atom.end - offset).min(65536) as usize;
            self.file
                .seek(SeekFrom::Start(offset))
                .map_err(|e| e.to_string())?;
            let n = self
                .file
                .read(&mut data[tail..tail + length])
                .map_err(|e| format!("failed to read M4A atom data: {e}"))?;
            if n == 0 {
                break;
            }
            for (index, bytes) in data[..tail + n].windows(4).enumerate() {
                if matches!(
                    bytes,
                    b"mp4a" | b"alac" | b"fLaC" | b"ec-3" | b"ac-3" | b"ac-4" | b"Opus"
                ) {
                    let absolute = offset - tail as u64 + index as u64;
                    if absolute
                        .checked_add(32)
                        .is_none_or(|value| value > self.size)
                    {
                        return Err("audio info not found in M4A file".into());
                    }
                    return Ok((absolute, bytes.try_into().unwrap()));
                }
            }
            let end = tail + n;
            tail = end.min(3);
            data.copy_within(end - tail..end, 0);
            offset += n as u64;
        }
        Err("audio info not found in M4A file".into())
    }

    fn specific_config(&mut self, offset: u64, kind: &[u8; 4]) -> Option<(i64, i64, i64)> {
        let entry = self.atom(offset.checked_sub(4)?, self.size).ok()?;
        let config = self
            .find(
                offset + 32,
                entry.end,
                if kind == b"alac" { b"alac" } else { b"dfLa" },
            )
            .ok()??;
        let size = config.end.saturating_sub(config.payload);
        // Go reads the entire config. Only these fixed fields are needed, and
        // malformed size declarations must not cause file-sized allocations.
        if config.end > self.size {
            return None;
        }
        if kind == b"alac" {
            if size < 24 {
                return None;
            }
            let bytes = read_at::<24>(self.file, config.payload).ok()?;
            let bits = bytes[5] as i64;
            let rate = u32::from_be_bytes(bytes[20..24].try_into().unwrap()) as i64;
            if bits > 0 && rate > 0 {
                return Some((bits, rate, 0));
            }
            if size < 28 {
                return None;
            }
            let bytes = read_at::<24>(self.file, config.payload + 4).ok()?;
            let bits = bytes[5] as i64;
            let rate = u32::from_be_bytes(bytes[20..24].try_into().unwrap()) as i64;
            return (bits > 0 && rate > 0).then_some((bits, rate, 0));
        }
        let mut position = config.payload + 4;
        while position
            .checked_add(4)
            .is_some_and(|value| value <= config.end)
        {
            (self.check)().ok()?;
            let bytes = read_at::<4>(self.file, position).ok()?;
            let length = u32::from_be_bytes([0, bytes[1], bytes[2], bytes[3]]) as u64;
            let next = position.checked_add(4 + length)?;
            if next > config.end {
                return None;
            }
            if bytes[0] & 0x7f == 0 && length >= 34 {
                let quality = flac_quality(&read_at::<34>(self.file, position + 4).ok()?);
                return Some((
                    quality.bit_depth,
                    quality.sample_rate,
                    quality.total_samples,
                ));
            }
            position = next;
        }
        None
    }
}

fn words(bytes: &[u8]) -> impl Iterator<Item = u32> + '_ {
    let (words, _) = bytes.as_chunks::<4>();
    words.iter().copied().map(u32::from_be_bytes)
}
