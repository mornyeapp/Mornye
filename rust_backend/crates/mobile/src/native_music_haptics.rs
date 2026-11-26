//! Music haptic pulse candidates from 4 kHz mono signed 16-bit little-endian PCM.
use serde_json::{Value, json};
use std::f64::consts::TAU;
use std::fs::File;
use std::io::Read;

const SAMPLE_RATE: usize = 4_000;
const HOP: usize = 40;
const FRAME_BYTES: usize = HOP * 2;
// The decoder limits songs to 20 minutes and allows one second of padding.
const MAX_BYTES: usize = SAMPLE_RATE * 2 * 1_201;

type Check<'a> = &'a (dyn Fn() -> Result<(), String> + Sync);

pub(crate) fn execute(request: &Value, check: Check<'_>) -> Result<Value, String> {
    check()?;
    let path = request["path"]
        .as_str()
        .filter(|p| !p.is_empty())
        .ok_or("Missing haptics PCM path")?;
    let metadata = std::fs::metadata(path).map_err(|e| e.to_string())?;
    if !metadata.is_file() || metadata.len() > MAX_BYTES as u64 {
        return Err("Invalid haptics PCM file or size".into());
    }
    let mut file = File::open(path).map_err(|e| e.to_string())?;
    let mut remaining = metadata.len() as usize;
    let frames = remaining / FRAME_BYTES;
    let mut low = Vec::with_capacity(frames);
    let mut high = Vec::with_capacity(frames);
    let low_alpha = (-TAU * 150.0 / SAMPLE_RATE as f64).exp();
    let high_alpha = (-TAU * 400.0 / SAMPLE_RATE as f64).exp();
    let (mut low1, mut low2, mut smooth1, mut smooth2) = (0.0, 0.0, 0.0, 0.0);
    let mut buffer = [0; FRAME_BYTES * 256];
    while remaining > 0 {
        check()?;
        let length = remaining.min(buffer.len());
        file.read_exact(&mut buffer[..length])
            .map_err(|e| e.to_string())?;
        remaining -= length;
        // Blocks end on frame boundaries except for a possible partial last frame.
        for frame in buffer[..length].as_chunks::<FRAME_BYTES>().0 {
            let (mut low_sum, mut high_sum) = (0.0, 0.0);
            for pair in frame.as_chunks::<2>().0 {
                let x = f64::from(i16::from_le_bytes(*pair)) / 32768.0;
                low1 = (1.0 - low_alpha) * x + low_alpha * low1;
                low2 = (1.0 - low_alpha) * low1 + low_alpha * low2;
                smooth1 = (1.0 - high_alpha) * x + high_alpha * smooth1;
                let high1 = x - smooth1;
                smooth2 = (1.0 - high_alpha) * high1 + high_alpha * smooth2;
                let high2 = high1 - smooth2;
                low_sum += low2 * low2;
                high_sum += high2 * high2;
            }
            low.push((low_sum / HOP as f64).sqrt());
            high.push((high_sum / HOP as f64).sqrt());
        }
    }
    if file.read(&mut buffer[..1]).map_err(|e| e.to_string())? != 0 {
        return Err("Haptics PCM changed during analysis".into());
    }
    pulses(&low, &high, check)
}

fn percentile(mut values: Vec<f64>, fraction: f64) -> f64 {
    let index = (values.len() as f64 * fraction) as usize;
    *values.select_nth_unstable_by(index, f64::total_cmp).1
}

fn pulses(low: &[f64], high: &[f64], check: Check<'_>) -> Result<Value, String> {
    check()?;
    let frames = low.len();
    if frames < 8 {
        return Ok(json!({"times": [], "intensity": [], "sharpness": [], "scores": []}));
    }
    let loudness: Vec<_> = low.iter().zip(high).map(|(l, h)| l + h).collect();
    let gate = 0.002_f64.max(percentile(loudness, 0.9) * 0.1);
    let low_ref = percentile(low.to_vec(), 0.9).max(1e-4);
    let high_ref = percentile(high.to_vec(), 0.9).max(1e-4);
    let mut onset = vec![0.0; frames];
    let mut prefix = vec![0.0; frames + 1];
    for i in 2..frames {
        if i % 1024 == 0 {
            check()?;
        }
        onset[i] = (low[i] - low[i - 2]).max(0.0) / low_ref
            + (high[i] - high[i - 2]).max(0.0) / high_ref * 0.3;
        prefix[i + 1] = prefix[i] + onset[i];
    }
    let mut candidates = Vec::new();
    let mut accents = Vec::new();
    for i in 2..frames {
        if i % 1024 == 0 {
            check()?;
        }
        if low[i] + high[i] < gate {
            continue;
        }
        let from = i.saturating_sub(40);
        let to = frames.min(i + 41);
        let threshold = ((prefix[to] - prefix[from]) / (to - from) as f64 * 2.4).max(0.15);
        let value = onset[i];
        if value <= threshold * 0.5
            || onset[i.saturating_sub(3)..frames.min(i + 4)]
                .iter()
                .any(|&x| x > value)
        {
            continue;
        }
        let excess = value - threshold;
        if excess > 0.0 {
            accents.push(excess);
        }
        candidates.push((i, excess, (value / threshold) as f32));
    }
    let reference = if accents.is_empty() {
        1e-6
    } else {
        percentile(accents, 0.95).max(1e-6)
    };
    let mut times = Vec::with_capacity(candidates.len());
    let mut intensity = Vec::with_capacity(candidates.len());
    let mut sharpness = Vec::with_capacity(candidates.len());
    let mut scores = Vec::with_capacity(candidates.len());
    for (n, (i, excess, score)) in candidates.into_iter().enumerate() {
        if n % 1024 == 0 {
            check()?;
        }
        let low_rise = (low[i] - low[i - 2]).max(0.0);
        let high_rise = (high[i] - high[i - 2]).max(0.0);
        let bass = low_rise / (low_rise + high_rise + 1e-9);
        let strength = (excess / reference).clamp(0.0, 1.0).sqrt();
        // Each frame is exactly 10 ms. Scale after the division to fit ARM32.
        times.push(i * (HOP * 1000 / SAMPLE_RATE));
        intensity.push(
            (255.0 * (0.3 + 0.7 * strength) * (0.65 + 0.35 * bass))
                .round()
                .clamp(1.0, 255.0) as u8,
        );
        sharpness.push((255.0 * (1.0 - bass)).round().clamp(0.0, 255.0) as u8);
        scores.push(score);
    }
    check()?;
    Ok(json!({"times": times, "intensity": intensity, "sharpness": sharpness, "scores": scores}))
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Write;
    use std::sync::atomic::{AtomicUsize, Ordering};
    use tempfile::NamedTempFile;

    #[test]
    fn matches_dart_candidates_for_bass_and_treble_with_a_partial_frame() {
        let mut pcm = Vec::new();
        for n in 0..300 * HOP {
            let frame = n / HOP;
            let sample: i16 = match frame % 70 {
                30 | 31 if frame < 140 || n % 2 == 0 => 18_000,
                30 | 31 => -18_000,
                _ => 0,
            };
            pcm.extend(sample.to_le_bytes());
        }
        pcm.extend([255; FRAME_BYTES - 1]);
        let mut file = NamedTempFile::new().unwrap();
        file.write_all(&pcm).unwrap();
        let result = execute(&json!({"path": file.path()}), &|| Ok(())).unwrap();
        // Captured from analyzeHapticPcm using the same signed samples.
        assert_eq!(result["times"], json!([310, 1010, 1700, 2400]));
        assert_eq!(result["intensity"], json!([254, 255, 100, 100]));
        assert_eq!(result["sharpness"], json!([0, 0, 243, 243]));
        assert_eq!(
            result["scores"],
            json!([
                16.0358829498291,
                18.040367126464844,
                17.35713768005371,
                17.35713768005371
            ])
        );
    }

    #[test]
    fn timestamps_near_the_twenty_minute_limit_fit_on_32_bit_targets() {
        let frames = SAMPLE_RATE * 1_200 / HOP;
        let mut low = vec![0.0; frames];
        low[frames - 2] = 1.0;
        let result = pulses(&low, &vec![0.0; frames], &|| Ok(())).unwrap();
        assert_eq!(result["times"], json!([1_199_980]));
    }

    #[test]
    fn handles_silence_empty_and_short_inputs() {
        let file = NamedTempFile::new().unwrap();
        let request = json!({"path": file.path()});
        for size in [0, FRAME_BYTES * 8 - 1, SAMPLE_RATE * 2] {
            file.as_file().set_len(size as u64).unwrap();
            assert_eq!(
                execute(&request, &|| Ok(())).unwrap(),
                json!({"times": [], "intensity": [], "sharpness": [], "scores": []})
            );
        }
    }

    #[test]
    fn rejects_oversize_and_checks_cancellation_between_blocks() {
        let file = NamedTempFile::new().unwrap();
        let request = json!({"path": file.path()});
        file.as_file().set_len(MAX_BYTES as u64 + 1).unwrap();
        assert!(execute(&request, &|| Ok(())).is_err());
        file.as_file().set_len(MAX_BYTES as u64).unwrap();
        let calls = AtomicUsize::new(0);
        assert_eq!(
            execute(&request, &|| {
                if calls.fetch_add(1, Ordering::Relaxed) == 2 {
                    return Err("cancelled".into());
                }
                Ok(())
            }),
            Err("cancelled".into())
        );
    }
}
