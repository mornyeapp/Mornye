import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mornye/models/equalizer_settings.dart';

/// The frequencies a [SoundLine] is read at: evenly spaced for the ear, from
/// the lowest note to the highest.
abstract final class SoundAxis {
  static const points = 121;
  static const low = EqualizerFilter.minFrequency;
  static const high = EqualizerFilter.maxFrequency;
  static final double octaves = math.log(high / low) / math.ln2;

  static final List<double> frequencies = List.unmodifiable([
    for (var i = 0; i < points; i++) frequencyAt(i / (points - 1)),
  ]);

  /// Where [hz] lies, from 0 at the lowest frequency to 1 at the highest.
  static double placeOf(double hz) => math.log(hz / low) / math.ln2 / octaves;

  static double frequencyAt(double place) =>
      low * math.pow(2, place * octaves).toDouble();
}

/// The parts of the sound in words, each from [from] up to the next one.
enum SoundZone {
  deep(20),
  bass(60),
  warmth(200),
  voices(600),
  clarity(3000),
  air(8000);

  const SoundZone(this.from);

  final double from;

  double get to => index + 1 < values.length
      ? values[index + 1].from
      : EqualizerFilter.maxFrequency;

  static SoundZone at(double hz) =>
      values.lastWhere((zone) => hz >= zone.from, orElse: () => deep);
}

/// [settings]' own curve in dB on the [SoundAxis]: its filters together, or a
/// soft line through its bands that never passes them.
Float64List soundCurve(EqualizerSettings settings) => settings.parametric
    ? settings.sampleParametricResponse(SoundAxis.frequencies)
    : _through([
        for (final hz in settings.frequencies) SoundAxis.placeOf(hz),
      ], settings.effectiveGains);

Float64List _through(List<double> x, List<double> y) {
  final count = x.length;
  final rise = [
    for (var i = 0; i < count - 1; i++) (y[i + 1] - y[i]) / (x[i + 1] - x[i]),
  ];
  // A band higher or lower than both its neighbours is a flat top, which
  // keeps the line from passing it.
  final slope = [
    for (var i = 0; i < count; i++)
      i == 0 || i == count - 1 || rise[i - 1] * rise[i] <= 0
          ? 0.0
          : 2 * rise[i - 1] * rise[i] / (rise[i - 1] + rise[i]),
  ];
  final line = Float64List(SoundAxis.points);
  var right = 1;
  for (var i = 0; i < line.length; i++) {
    final at = i / (line.length - 1);
    if (at <= x.first) {
      line[i] = y.first;
      continue;
    }
    if (at >= x.last) {
      line[i] = y.last;
      continue;
    }
    while (at > x[right]) {
      right++;
    }
    final left = right - 1;
    final width = x[right] - x[left];
    final t = (at - x[left]) / width;
    final t2 = t * t, t3 = t2 * t;
    line[i] =
        (2 * t3 - 3 * t2 + 1) * y[left] +
        (t3 - 2 * t2 + t) * width * slope[left] +
        (3 * t2 - 2 * t3) * y[right] +
        (t3 - t2) * width * slope[right];
  }
  return line;
}

/// A curve on its way to another one: every point is a spring of its own and
/// may wait for its turn, so a change runs along the curve as a wave.
class SoundLine {
  SoundLine({this.stiffness = 170, this.damping = .56});

  final value = Float64List(SoundAxis.points);
  final _velocity = Float64List(SoundAxis.points);
  final _target = Float64List(SoundAxis.points);
  final _goal = Float64List(SoundAxis.points);
  final _wait = Float64List(SoundAxis.points);

  double stiffness, damping;

  bool get isResting => _resting;
  bool _resting = true;

  /// The gain at [place], from 0 to 1 along the axis.
  double at(double place) {
    final along = place.clamp(0.0, 1.0) * (value.length - 1);
    final left = math.min(value.length - 2, along.floor());
    return value[left] + (value[left + 1] - value[left]) * (along - left);
  }

  /// Heads for [goal]. With [from] the points leave one after another, the
  /// one at that place first.
  void aim(Float64List goal, {double? from}) {
    _goal.setAll(0, goal);
    for (var i = 0; i < _wait.length; i++) {
      _wait[i] = from == null ? 0 : (i / (_wait.length - 1) - from).abs() * .26;
    }
    _resting = false;
  }

  void jump() {
    value.setAll(0, _goal);
    _target.setAll(0, _goal);
    _wait.fillRange(0, _wait.length, 0);
    _velocity.fillRange(0, _velocity.length, 0);
    _resting = true;
  }

  void step(double seconds) {
    if (_resting || seconds <= 0) return;
    if (seconds.isInfinite) return jump();
    final steps = math.max(1, (seconds / .004).ceil());
    final h = seconds / steps;
    final drag = 2 * damping * math.sqrt(stiffness);
    var moving = false;
    for (var i = 0; i < value.length; i++) {
      if (_wait[i] > 0) {
        _wait[i] -= seconds;
        moving = true;
      } else {
        _target[i] = _goal[i];
      }
      final target = _target[i];
      var x = value[i], v = _velocity[i];
      if (x == target && v == 0) continue;
      for (var n = 0; n < steps; n++) {
        v += (-stiffness * (x - target) - drag * v) * h;
        x += v * h;
      }
      if ((x - target).abs() < 1e-3 && v.abs() < 1e-2) {
        x = target;
        v = 0;
      } else {
        moving = true;
      }
      value[i] = x;
      _velocity[i] = v;
    }
    _resting = !moving;
  }
}

/// [hz] in the steps a hand can aim at, which grow with the frequency.
double roundedFrequency(double hz) {
  final step = hz < 100
      ? 1.0
      : hz < 1000
      ? 5.0
      : hz < 10000
      ? 50.0
      : 100.0;
  return ((hz / step).round() * step).clamp(
    EqualizerFilter.minFrequency,
    EqualizerFilter.maxFrequency,
  );
}

double roundedQ(double q) {
  final step = q < 1
      ? 0.01
      : q < 5
      ? 0.05
      : 0.1;
  return ((q / step).round() * step).clamp(
    EqualizerFilter.minQ,
    EqualizerFilter.maxQ,
  );
}

/// The width of a peak in octaves between the points of half its gain.
double octavesOf(double q) {
  final x = 1 / (2 * q);
  return 2 / math.ln2 * math.log(x + math.sqrt(x * x + 1));
}

double qOfOctaves(double octaves) {
  final x = math.ln2 / 2 * octaves;
  return 1 / (math.exp(x) - math.exp(-x));
}
