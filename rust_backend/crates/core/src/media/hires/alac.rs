//! Apple Lossless in an MP4 file, decoded packet by packet.

use super::{HiResCheckError, StftPlan, WindowAnalysis};
use crate::media::mp4;
use std::fs::File;
use std::io::{Read, Seek, SeekFrom};
use symphonia_codec_alac::AlacDecoder;
use symphonia_core::audio::{Audio, AudioBuffer, GenericAudioBufferRef};
use symphonia_core::codecs::audio::well_known::CODEC_ID_ALAC;
use symphonia_core::codecs::audio::{AudioCodecParameters, AudioDecoder, AudioDecoderOptions};
use symphonia_core::packet::PacketRef;
use symphonia_core::units::{Duration, Timestamp};

/// More than eight channels of uncompressed 32-bit audio in the longest
/// packet the decoder accepts.
const MAX_PACKET_BYTES: u32 = 4 << 20;

pub(super) struct AlacSource<'a> {
    file: &'a mut File,
    decoder: AlacDecoder,
    /// Offset and size of each packet, in playing order.
    packets: Vec<(u64, u32)>,
    next: usize,
    buffer: Vec<u8>,
    pub(super) sample_rate: u32,
    pub(super) channels: u32,
    pub(super) bits: u32,
    /// Frames in every packet but the last, which may hold fewer.
    pub(super) packet_frames: u64,
    pub(super) total_frames: u64,
}

impl<'a> AlacSource<'a> {
    pub(super) fn open(file: &'a mut File) -> Result<Self, HiResCheckError> {
        let Some(track) = mp4::alac_track(file)
            .map_err(|e| HiResCheckError::Failed(format!("could not read audio header: {e}")))?
        else {
            return Err(HiResCheckError::Unsupported);
        };
        let config = track.config;
        let word = |at: usize| u32::from_be_bytes(config[at..at + 4].try_into().expect("4 bytes"));
        let (packet_frames, bits, channels) = (word(0), u32::from(config[5]), config[9]);
        let sample_rate = word(20);
        if packet_frames == 0 || !matches!(bits, 16 | 20 | 24 | 32) || sample_rate == 0 {
            return Err("invalid ALAC configuration".to_string().into());
        }
        let mut params = AudioCodecParameters::new();
        params
            .for_codec(CODEC_ID_ALAC)
            .with_extra_data(config.to_vec().into_boxed_slice());
        let decoder = AlacDecoder::try_new(&params, &AudioDecoderOptions::default())
            .map_err(|e| HiResCheckError::Failed(format!("could not read audio header: {e}")))?;
        Ok(Self {
            file,
            decoder,
            packets: track.packets,
            next: 0,
            buffer: Vec::new(),
            sample_rate,
            channels: u32::from(channels),
            bits,
            packet_frames: u64::from(packet_frames),
            total_frames: (track.seconds * f64::from(sample_rate)).round() as u64,
        })
    }

    /// The next packet, its samples moved up to fill 32 bits; `None` after
    /// the last one.
    pub(super) fn next_block(&mut self) -> Result<Option<&AudioBuffer<i32>>, String> {
        let Some(&(offset, size)) = self.packets.get(self.next) else {
            return Ok(None);
        };
        self.next += 1;
        if size > MAX_PACKET_BYTES {
            return Err("invalid ALAC packet size".into());
        }
        self.buffer.resize(size as usize, 0);
        self.file
            .seek(SeekFrom::Start(offset))
            .and_then(|_| self.file.read_exact(&mut self.buffer))
            .map_err(|e| e.to_string())?;
        let packet = PacketRef::new(0, Timestamp::ZERO, Duration::ZERO, &self.buffer);
        match self.decoder.decode_ref(&packet) {
            Ok(GenericAudioBufferRef::S32(block)) => Ok(Some(block)),
            Ok(_) => Err("unexpected ALAC sample format".into()),
            Err(e) => Err(e.to_string()),
        }
    }

    pub(super) fn analyze_window(
        &mut self,
        start_frame: u64,
        frames: u64,
        analysis: &mut WindowAnalysis,
        plan: &mut StftPlan,
        check: &dyn Fn() -> Result<(), String>,
    ) -> Result<(), String> {
        let shift = 32 - self.bits;
        let scale = 1.0 / 2f64.powi(self.bits as i32 - 1);
        let end = start_frame + frames;
        self.next = (start_frame / self.packet_frames) as usize;
        let mut first = self.next as u64 * self.packet_frames;
        while first < end {
            if self.next.is_multiple_of(64) {
                check()?;
            }
            let block = match self.next_block() {
                Ok(Some(block)) => block,
                Ok(None) => break,
                Err(error) if analysis.channels[0].count > 0 => {
                    analysis.decode_error = Some(error);
                    break;
                }
                Err(error) => return Err(error),
            };
            let n = block.frames() as u64;
            if first + n > start_frame {
                let from = start_frame.saturating_sub(first) as usize;
                let to = n.min(end - first) as usize;
                for (channel, samples) in analysis.channels.iter_mut().zip(block.iter_planes()) {
                    for &sample in &samples[from..to] {
                        let value = sample >> shift;
                        channel.push(
                            (f64::from(value) * scale) as f32,
                            Some(value),
                            plan,
                            check,
                        )?;
                    }
                }
            }
            first += n;
        }
        Ok(())
    }
}
