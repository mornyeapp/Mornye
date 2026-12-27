import 'dart:math' as math;
import 'dart:typed_data';

/// Sample rate and length of the mono s16le windows [estimateSongTempo]
/// reads.
const songTempoSampleRate = 11025;
const songTempoWindowSeconds = 24;

/// A song's tempo in beats a minute, and how strongly it repeats (0 to 1).
typedef SongTempoEstimate = ({double bpm, double strength});

const _hop = 128;
const _frame = 512;
const _bandCount = 24;
const _framesPerSecond = songTempoSampleRate / _hop;
const _slowest = 50.0, _fastest = 210.0, _common = 130.0;

/// The multiples of a beat a tempo is checked at, with their weights. Half
/// a beat keeps a tempo of three half beats from passing for the beat.
const _multiples = [(0.5, 0.5), (1, 1.0), (2, 1.0), (3, 0.5), (4, 1.0)];

/// Finds the tempo a listener would tap to in several [windows] of a song.
///
/// Every window's onsets are correlated with themselves; the results are
/// added, so a chorus and a verse vote together, and a tempo scores by how
/// well half a beat to four of its beats repeat. Half and double tempos repeat
/// about as well, so the score leans toward [_common].
/// Returns null without enough sound or without any pulse.
SongTempoEstimate? estimateSongTempo(List<Uint8List> windows) {
  final lags = (_framesPerSecond * 60 / _slowest * 4).ceil() + 2;
  final sum = Float64List(lags);
  var used = 0;
  for (final pcm in windows) {
    final onsets = _onsets(pcm);
    if (onsets == null || onsets.length < lags + _framesPerSecond) continue;
    final correlation = _autocorrelation(onsets, lags);
    if (correlation == null) continue;
    for (var i = 0; i < lags; i++) {
      sum[i] += correlation[i];
    }
    used++;
  }
  if (used == 0) return null;

  double at(double lag) {
    final index = lag.floor();
    final fraction = lag - index;
    return (sum[index] * (1 - fraction) + sum[index + 1] * fraction) / used;
  }

  double strength(double bpm) {
    final period = _framesPerSecond * 60 / bpm;
    var total = 0.0, weights = 0.0;
    for (final (beats, weight) in _multiples) {
      total += weight * at(period * beats);
      weights += weight;
    }
    return total / weights;
  }

  double score(double bpm) {
    final octaves = math.log(bpm / _common) / math.ln2 / 0.9;
    return strength(bpm) * math.exp(-0.5 * octaves * octaves);
  }

  var best = _slowest, bestScore = double.negativeInfinity;
  void consider(double bpm) {
    final value = score(bpm);
    if (value > bestScore) {
      best = bpm;
      bestScore = value;
    }
  }

  for (var bpm = _slowest; bpm <= _fastest; bpm += 0.5) {
    consider(bpm);
  }
  final coarse = best;
  for (var step = -10; step <= 10; step++) {
    final bpm = coarse + step * 0.05;
    if (bpm >= _slowest && bpm <= _fastest) consider(bpm);
  }
  return (bpm: best, strength: strength(best).clamp(0.0, 1.0));
}

/// How much new sound starts in each hop of [pcm], evened out so a loud
/// part does not outweigh the rest; null when it is silent or too short.
Float64List? _onsets(Uint8List pcm) {
  final data = ByteData.sublistView(pcm);
  final samples = pcm.length ~/ 2;
  final frames = (samples - _frame) ~/ _hop;
  if (frames < _framesPerSecond * 6) return null;
  final window = Float64List(_frame);
  for (var i = 0; i < _frame; i++) {
    window[i] = 0.5 - 0.5 * math.cos(2 * math.pi * i / _frame);
  }
  final edges = [
    for (var i = 0; i <= _bandCount; i++)
      (2 * math.pow(_frame / 4, i / _bandCount)).round(),
  ];
  final transform = _Fft(_frame);
  final real = Float64List(_frame), imaginary = Float64List(_frame);
  // The two frames before, which overlap this one less than the last does.
  var levels = [for (var i = 0; i < 3; i++) Float64List(_bandCount)];
  final onsets = Float64List(frames);
  var loudest = 0.0;
  for (var frame = 0; frame < frames; frame++) {
    for (var i = 0; i < _frame; i++) {
      final sample = data.getInt16((frame * _hop + i) * 2, Endian.little);
      loudest = math.max(loudest, sample.abs().toDouble());
      real[i] = sample / 32768 * window[i];
      imaginary[i] = 0;
    }
    transform.run(real, imaginary);
    final now = levels[2];
    var onset = 0.0;
    for (var band = 0; band < _bandCount; band++) {
      final from = edges[band];
      final to = math.max(from + 1, edges[band + 1]);
      var level = 0.0;
      for (var bin = from; bin < to; bin++) {
        level += math.sqrt(
          real[bin] * real[bin] + imaginary[bin] * imaginary[bin],
        );
      }
      now[band] = math.log(1 + 20 * level / (to - from));
      onset += math.max(0, now[band] - levels[0][band]);
    }
    if (frame > 1) onsets[frame] = onset;
    levels = [levels[1], now, levels[0]];
  }
  if (loudest < 100) return null;
  final above = Float64List(frames);
  final mean = _movingMean(onsets, 21);
  for (var i = 0; i < frames; i++) {
    above[i] = math.max(0, onsets[i] - mean[i]);
  }
  final power = _movingMean(
    Float64List.fromList([for (final value in above) value * value]),
    86,
  );
  final floor = power.reduce(math.max) * 0.01 + 1e-9;
  for (var i = 0; i < frames; i++) {
    above[i] /= math.sqrt(math.max(floor, power[i]));
  }
  return above;
}

/// The mean of [values] over [radius] places to either side.
Float64List _movingMean(Float64List values, int radius) {
  final sums = Float64List(values.length + 1);
  for (var i = 0; i < values.length; i++) {
    sums[i + 1] = sums[i] + values[i];
  }
  return Float64List.fromList([
    for (var i = 0; i < values.length; i++)
      (sums[math.min(values.length, i + radius + 1)] -
              sums[math.max(0, i - radius)]) /
          (math.min(values.length, i + radius + 1) - math.max(0, i - radius)),
  ]);
}

/// How well [values] match themselves at each lag, 1 at none.
Float64List? _autocorrelation(Float64List values, int lags) {
  final mean = values.reduce((a, b) => a + b) / values.length;
  final centered = Float64List.fromList([
    for (final value in values) value - mean,
  ]);
  final result = Float64List(lags);
  for (var lag = 0; lag < lags; lag++) {
    var dot = 0.0;
    for (var i = lag; i < centered.length; i++) {
      dot += centered[i] * centered[i - lag];
    }
    result[lag] = dot / (centered.length - lag);
  }
  final whole = result[0];
  if (whole < 1e-9) return null;
  for (var lag = 0; lag < lags; lag++) {
    result[lag] /= whole;
  }
  return result;
}

/// An in-place radix-2 Fourier transform of [size] points.
class _Fft {
  _Fft(this.size)
    : _cos = Float64List.fromList([
        for (var i = 0; i < size ~/ 2; i++) math.cos(2 * math.pi * i / size),
      ]),
      _sin = Float64List.fromList([
        for (var i = 0; i < size ~/ 2; i++) math.sin(2 * math.pi * i / size),
      ]);

  final int size;
  final Float64List _cos, _sin;

  void run(Float64List real, Float64List imaginary) {
    for (var i = 1, j = 0; i < size; i++) {
      var bit = size >> 1;
      for (; j & bit != 0; bit >>= 1) {
        j ^= bit;
      }
      j ^= bit;
      if (i < j) {
        final r = real[i];
        real[i] = real[j];
        real[j] = r;
      }
    }
    for (var length = 2; length <= size; length <<= 1) {
      final half = length >> 1, step = size ~/ length;
      for (var start = 0; start < size; start += length) {
        for (var k = 0; k < half; k++) {
          final cos = _cos[k * step], sin = _sin[k * step];
          final even = start + k, odd = even + half;
          final r = real[odd] * cos + imaginary[odd] * sin;
          final i = imaginary[odd] * cos - real[odd] * sin;
          real[odd] = real[even] - r;
          imaginary[odd] = imaginary[even] - i;
          real[even] += r;
          imaginary[even] += i;
        }
      }
    }
  }
}
