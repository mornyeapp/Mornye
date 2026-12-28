import 'dart:math' as math;
import 'dart:typed_data';

/// How strong the low, the middle and the high part of a sound are, 0 to 1.
typedef SoundBand = ({double low, double middle, double high});

/// Splits what the microphone hears into three parts, as it comes in. 16-bit
/// mono PCM at 16 kHz.
///
/// Each part is measured against its own last seconds, so a phone across the
/// room draws as much as one beside the speaker. A quiet room is zero.
class SoundBands {
  static const _sampleRate = 16000;
  static const _hop = 512;

  /// The time one [SoundBand] stands for.
  static const hopSeconds = _hop / _sampleRate;

  /// Below this a room is quiet, and from [_clear] on music plays, in dBFS.
  static const _quiet = -60.0;
  static const _clear = -52.0;

  /// How much of a new level goes into the usual one, a second and a half.
  static const _follows = .024;

  /// A steady tone swings less than this, in dB, and stays near the middle.
  static const _leastSwing = 1.2;

  static final _lowPass = 1 - math.exp(-2 * math.pi * 180 / _sampleRate);
  static final _highPass = 1 - math.exp(-2 * math.pi * 2200 / _sampleRate);

  double _under = 0;
  double _low = 0;
  double _wide = 0;
  double _upper = 0;
  int _samples = 0;
  int? _carry;

  /// The three parts, then the whole sound.
  final _power = List<double>.filled(4, 0);

  /// The usual level of each part, and how far it swings around that.
  final _usual = List<double?>.filled(3, null);
  final _swing = List<double>.filled(3, 4);

  /// The parts of every [hopSeconds] that [pcm] has completed, oldest first.
  List<SoundBand> add(Uint8List pcm) {
    final heard = <SoundBand>[];
    void read(int bits) {
      final value = (bits >= 0x8000 ? bits - 0x10000 : bits) / 32768;
      // Each filter runs twice, or a bass drum moves all three parts.
      _under += (value - _under) * _lowPass;
      _low += (_under - _low) * _lowPass;
      _wide += (value - _wide) * _highPass;
      _upper += (_wide - _upper) * _highPass;
      final middle = _upper - _low;
      final high = value - _wide;
      _power[0] += _low * _low;
      _power[1] += middle * middle;
      _power[2] += high * high;
      _power[3] += value * value;
      if (++_samples == _hop) heard.add(_measure());
    }

    var from = 0;
    if (_carry case final low? when pcm.isNotEmpty) {
      read(low | pcm[0] << 8);
      _carry = null;
      from = 1;
    }
    for (var i = from; i + 1 < pcm.length; i += 2) {
      read(pcm[i] | pcm[i + 1] << 8);
    }
    if ((pcm.length - from).isOdd) _carry = pcm.last;
    return heard;
  }

  SoundBand _measure() {
    double decibels(double power) =>
        power <= 0 ? -100 : 10 * math.log(power / _hop) / math.ln10;
    final music = ((decibels(_power[3]) - _quiet) / (_clear - _quiet)).clamp(
      0.0,
      1.0,
    );
    double part(int band) {
      final level = decibels(_power[band]);
      final usual = _usual[band] ??= level;
      final off = level - usual;
      _usual[band] = usual + off * _follows;
      _swing[band] += (off.abs() - _swing[band]) * _follows;
      final reach = 3.2 * math.max(_swing[band], _leastSwing);
      return music * (.5 + off / reach).clamp(0.0, 1.0);
    }

    final heard = (low: part(0), middle: part(1), high: part(2));
    _power.fillRange(0, _power.length, 0);
    _samples = 0;
    return heard;
  }
}
