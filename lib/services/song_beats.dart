import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mornye/models/song_shape.dart';

/// Finds the beats in what the microphone hears, as it comes in, and draws a
/// [SongShape] with them. 16-bit mono PCM at 16 kHz.
class SongBeats {
  static const _sampleRate = 16000;

  /// 32 ms, fine enough for a drum hit.
  static const _hop = 512;
  static const _hopSeconds = _hop / _sampleRate;

  /// Petals stand at least and at most this far apart, in seconds.
  static const _closest = .86;
  static const _farthest = 1.6;

  /// The level under which music is hard to make out, and the one from which
  /// it is clear again, in dBFS. Phones record talk in a room at about -52.
  static const _faintBelow = -56.0;
  static const _clearFrom = -52.0;

  final _petals = <({double at, double strength, double time})>[];
  double _power = 0;
  int _samples = 0;
  int? _carry;
  int _hops = 0;

  final _recent = List<double>.filled(3, -80);
  double _usual = 0;
  double _strongest = 0;
  ({double time, double strength})? _candidate;

  /// The first beat is found a moment after the microphone opens, whose own
  /// start is no beat.
  double _lastBeat = .25 - _closest;

  double _level = -80;
  double _clearSince = 0;
  bool _faint = false;

  /// Seconds heard so far.
  double get seconds => _hops * _hopSeconds;

  /// Whether the music is too far away to make out.
  bool get isFaint => _faint;

  /// The beats of the last round, the strongest one at full height.
  SongShape get shape {
    if (_petals.isEmpty) return const SongShape([]);
    final strengths = _petals.map((petal) => petal.strength);
    final high = strengths.reduce(math.max);
    final low = strengths.reduce(math.min);
    // A steady beat keeps petals of nearly one height.
    final contrast = high <= 0 ? 0.0 : ((high - low) / high).clamp(0.0, 1.0);
    final least = .82 - .5 * math.min(1, contrast * 1.4);
    return SongShape([
      for (final petal in _petals)
        (
          at: petal.at,
          height: high == low
              ? .9
              : least + (1 - least) * (petal.strength - low) / (high - low),
        ),
    ]);
  }

  /// Reads on. True when the shape has changed.
  bool add(Uint8List pcm) {
    var changed = false;
    void read(int sample) {
      final value = sample >= 0x8000 ? sample - 0x10000 : sample;
      _power += value * value;
      if (++_samples < _hop) return;
      final rms = math.sqrt(_power / _hop) / 32768;
      _power = 0;
      _samples = 0;
      changed =
          _hear(rms <= 1e-4 ? -80 : 20 * math.log(rms) / math.ln10) || changed;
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
    return changed;
  }

  bool _hear(double level) {
    final now = seconds;
    _hops++;
    // How much louder it got within a tenth of a second.
    final rise = math.max(0.0, level - _recent.reduce(math.min));
    _recent[_hops % _recent.length] = level;
    _follow(level, now);
    if (now < .2) return false;
    _usual += (rise - _usual) * .04;
    _strongest = math.max(rise, _strongest * .996);

    final since = now - _lastBeat;
    if (since < _closest) return false;
    final candidate = _candidate;
    if (candidate == null || rise > candidate.strength) {
      _candidate = (time: now, strength: rise);
    }
    final best = _candidate!;
    // A beat stands out from the rest, and is over its top.
    final beat =
        best.strength > math.max(_usual * 1.8, _strongest * .45) &&
        now - best.time >= _hopSeconds * 2;
    if (!beat && since < _farthest) return false;
    _place(best);
    return true;
  }

  void _follow(double level, double now) {
    _level = _hops == 1 ? level : _level + (level - _level) * .03;
    if (_level >= _clearFrom) {
      if (now - _clearSince > .5) _faint = false;
    } else {
      _clearSince = now;
      if (_level < _faintBelow && now > 2.6) _faint = true;
    }
  }

  void _place(({double time, double strength}) beat) {
    final at = beat.time / SongShape.round % 1;
    // The round before is drawn over up to here and a little ahead.
    _petals
      ..removeWhere(
        (petal) =>
            beat.time - petal.time > SongShape.round - _closest * .8 ||
            petal.time > beat.time,
      )
      ..add((at: at, strength: beat.strength, time: beat.time))
      ..sort((a, b) => a.at.compareTo(b.at));
    _lastBeat = beat.time;
    _candidate = null;
  }
}
