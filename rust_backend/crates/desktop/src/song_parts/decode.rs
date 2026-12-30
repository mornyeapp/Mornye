//! Reads the song from a place on with the bundled FFmpeg.

use std::io::{self, Read};
use std::path::Path;
use std::process::{Child, Command, Stdio};

/// Rates the parts are handed out in; FFmpeg takes the closest one.
const RATES: &str = "8000|11025|12000|16000|22050|24000|32000|44100|48000|64000|88200|96000";

/// Frames of a left and a right sample. It ends with the song.
pub(super) struct Decoded {
    pub(super) rate: u32,
    sound: Box<dyn Read + Send>,
    child: Option<Child>,
}

impl Decoded {
    #[cfg(test)]
    pub(super) fn from_reader(rate: u32, sound: impl Read + Send + 'static) -> Self {
        Self {
            rate,
            sound: Box::new(sound),
            child: None,
        }
    }

    /// Up to `count` samples; fewer only at the end.
    pub(super) fn read(&mut self, count: usize) -> io::Result<Vec<f32>> {
        let mut bytes = Vec::with_capacity(count * 4);
        (&mut self.sound)
            .take(count as u64 * 4)
            .read_to_end(&mut bytes)?;
        if bytes.len() < count * 4
            && let Some(mut child) = self.child.take()
        {
            let status = child.wait()?;
            if !status.success() {
                return Err(io::Error::other(format!("FFmpeg stopped: {status}")));
            }
        }
        let (values, _) = bytes.as_chunks::<4>();
        Ok(values
            .iter()
            .map(|value| f32::from_le_bytes(*value))
            .collect())
    }
}

impl Drop for Decoded {
    fn drop(&mut self) {
        if let Some(mut child) = self.child.take() {
            let _ = child.kill();
            let _ = child.wait();
        }
    }
}

/// Decodes `source` from `second` on. Whole seconds are a sample at every
/// rate, so the song keeps its places.
pub(super) fn decode(ffmpeg: &Path, source: &str, second: u64) -> io::Result<Decoded> {
    let mut command = Command::new(ffmpeg);
    command.args(["-nostdin", "-hide_banner", "-v", "quiet"]);
    // A seek to the start would lose the first frame of an MP4 file.
    if second > 0 {
        command.args(["-ss", &second.to_string()]);
    }
    command
        .args(["-i", source])
        .args(["-map", "0:a:0", "-af"])
        // A gap after the start stays in place, as in the player.
        .arg(format!(
            "aresample=async=1:first_pts=0,aformat=sample_rates={RATES}"
        ))
        .args(["-ac", "2", "-c:a", "pcm_f32le", "-f", "wav", "pipe:1"])
        .stdin(Stdio::null())
        .stdout(Stdio::piped())
        .stderr(Stdio::null());
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        const CREATE_NO_WINDOW: u32 = 0x0800_0000;
        command.creation_flags(CREATE_NO_WINDOW);
    }
    let mut child = command.spawn()?;
    let sound = child.stdout.take().expect("piped output");
    let mut decoded = Decoded {
        rate: 0,
        sound: Box::new(io::BufReader::with_capacity(1 << 16, sound)),
        child: Some(child),
    };
    decoded.rate = wav_rate(&mut decoded.sound)?;
    Ok(decoded)
}

/// Reads a WAV up to its samples and returns its rate.
fn wav_rate(wav: &mut impl Read) -> io::Result<u32> {
    let mut riff = [0; 12];
    wav.read_exact(&mut riff)?;
    let mut rate = 0;
    loop {
        let mut head = [0; 8];
        wav.read_exact(&mut head)?;
        let size = u32::from_le_bytes([head[4], head[5], head[6], head[7]]);
        if &head[..4] == b"data" {
            return match rate {
                0 => Err(io::Error::other("No sample rate")),
                rate => Ok(rate),
            };
        }
        let mut chunk = Vec::new();
        wav.take(u64::from(size.next_multiple_of(2)))
            .read_to_end(&mut chunk)?;
        if &head[..4] == b"fmt " && chunk.len() >= 8 {
            rate = u32::from_le_bytes([chunk[4], chunk[5], chunk[6], chunk[7]]);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_rate_comes_from_the_header() {
        let mut wav = b"RIFF\xff\xff\xff\xffWAVEfmt \x10\0\0\0".to_vec();
        wav.extend([3, 0, 2, 0]);
        wav.extend(48_000u32.to_le_bytes());
        wav.extend([0; 8]);
        wav.extend(b"LIST\x03\0\0\0abc\0data\xff\xff\xff\xff\x01\x02");
        let mut wav = wav.as_slice();
        assert_eq!(wav_rate(&mut wav).expect("rate"), 48_000);
        assert_eq!(wav, [1, 2]);
        assert!(wav_rate(&mut b"RIFF".as_slice()).is_err());
    }

    #[test]
    fn it_reads_whole_samples_up_to_the_end() {
        let bytes: Vec<u8> = [0.5f32, -0.5, 0.25]
            .iter()
            .flat_map(|value| value.to_le_bytes())
            .collect();
        let mut song = Decoded::from_reader(8000, io::Cursor::new(bytes));
        assert_eq!(song.read(2).expect("read"), [0.5, -0.5]);
        assert_eq!(song.read(2).expect("read"), [0.25]);
        assert!(song.read(2).expect("read").is_empty());
    }
}
