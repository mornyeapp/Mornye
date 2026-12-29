import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/utils/look_curve.dart';
import 'package:mornye/widgets/progress_wave.dart';

double _random(int song, int seed) {
  final value = math.sin(seed * 127.1 + (song % 9973) * 3.7) * 43758.5453;
  return value - value.floorToDouble();
}

/// How tall the [bar]th bar of [song] is in [LookLine.sound], from 0 to 1.
/// Every song has its own shape.
double lookLoudness(int song, int bar) {
  final shift = song % 97;
  double slow(double a, double b) => .5 + .5 * math.sin(bar * a + shift * b);
  return (.16 +
          .84 *
              (slow(.071, 2.1) * .55 + .45 * slow(.023, 5.3)) *
              (.35 + .65 * _random(song, bar)))
      .clamp(.12, 1.0);
}

/// A timeline along [curve], around the middle of its box.
class LookCurvePainter extends CustomPainter {
  LookCurvePainter({
    required this.line,
    required this.curve,
    required this.place,
    required this.hold,
    required this.swell,
    required this.song,
    required this.strong,
    required this.quiet,
    this.phase,
  }) : super(
         repaint: Listenable.merge([
           place,
           hold,
           swell,
           if (line == LookLine.wave || line == LookLine.sound)
             PlayingPhase.wave,
         ]),
       );

  final LookLine line;
  final LookCurve curve;
  final ValueListenable<double> place;
  final Animation<double> hold;
  final Animation<double> swell;
  final int song;
  final Color strong;
  final Color quiet;

  /// How far its wave has moved, for one that is not on [PlayingPhase].
  final double? phase;

  double get _unit => curve.unit;
  double get _phase => (phase ?? PlayingPhase.wave.value) * math.pi * 2;

  double _mix(double from, double to) =>
      (from + (to - from) * hold.value) * _unit;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(size.width / 2, size.height / 2);
    final edge = 3 * _unit;
    final length = curve.length;
    final at = edge + (length - edge * 2) * place.value.clamp(0.0, 1.0);
    switch (line) {
      case LookLine.wave:
        _line(canvas, length, at, 3.4 * _unit * swell.value);
      case LookLine.straight:
        _line(canvas, length, at, 0);
      case LookLine.bar:
        _bar(canvas, length, at);
      case LookLine.sound:
        _sound(canvas, length, at);
    }
  }

  /// The way from [from] to [to], [out] of it at every point.
  Path _way(double from, double to, [double Function(double x)? out]) {
    final steps = math.max(2, ((to - from) / (out == null ? 6 : 1.8)).ceil());
    final path = Path();
    for (var i = 0; i <= steps; i++) {
      final x = from + (to - from) * i / steps;
      final Offset(:dx, :dy) = curve.at(x, out?.call(x) ?? 0);
      i == 0 ? path.moveTo(dx, dy) : path.lineTo(dx, dy);
    }
    return path;
  }

  void _handle(Canvas canvas, double at, double tall, double width) {
    canvas.drawLine(
      curve.at(at, -tall / 2),
      curve.at(at, tall / 2),
      Paint()
        ..color = strong
        ..strokeCap = StrokeCap.round
        ..strokeWidth = width,
    );
  }

  void _line(Canvas canvas, double length, double at, double wave) {
    final width = _mix(4.5, 9);
    final gap = 7 * _unit + width / 2;
    final swing = wave * (1 - hold.value);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = width;
    if (at + gap < length - 2) {
      canvas.drawPath(_way(at + gap, length), paint..color = quiet);
    }
    final end = at - gap;
    if (end > 2) {
      final wavelength = 38 * _unit;
      canvas.drawPath(
        swing < .05
            ? _way(0, end)
            : _way(0, end, (x) {
                final near = math.min(x / 14, (end - x) / 14).clamp(0.0, 1.0);
                return math.sin(x / wavelength * math.pi * 2 - _phase) *
                    swing *
                    near;
              }),
        paint..color = strong,
      );
    }
    _handle(canvas, at, _mix(18, 32), 4 * _unit);
  }

  /// A band along the way with its own corners at both ends.
  Path _band(double from, double to, double half, double first, double last) {
    double corner(double away, double radius) {
      if (away >= radius) return half;
      final left = radius - away;
      return half - radius + math.sqrt(radius * radius - left * left);
    }

    double side(double x) =>
        math.min(corner(x - from, first), corner(to - x, last));

    final long = to - from;
    final places = <double>[];
    // Close together where it is round.
    for (var x = 0.0; x < long;) {
      places.add(from + x);
      x += x < first || long - x < last + 6 ? .7 : 5;
    }
    places.add(to);
    return Path()..addPolygon([
      for (final x in places) curve.at(x, side(x)),
      for (final x in places.reversed) curve.at(x, -side(x)),
    ], true);
  }

  void _bar(Canvas canvas, double length, double at) {
    final half = _mix(20, 28) / 2;
    final gap = 5 * _unit;
    final inner = 4 * _unit;
    final paint = Paint();
    if (length - at - gap > inner) {
      canvas.drawPath(
        _band(at + gap, length, half, inner, half),
        paint..color = quiet,
      );
    }
    if (at - gap > inner) {
      canvas.drawPath(
        _band(0, at - gap, half, half, inner),
        paint..color = strong,
      );
    }
    _handle(canvas, at, half * 2 + _mix(7, 13), _mix(5, 3));
  }

  void _sound(Canvas canvas, double length, double at) {
    final width = 3.4 * _unit;
    final height = 32 * _unit;
    final count = math.max(2, (length / (6 * _unit)).floor());
    final step = length / (count - 1);
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = width;
    for (var i = 0; i < count; i++) {
      final x = i * step;
      final away = (x - at).abs() / _unit;
      final near = math.exp(-away * away / 500);
      final tall = math.max(
        width,
        (lookLoudness(song, i) * (1 + near * .35 * hold.value) +
                    near * .1 * swell.value * math.sin(_phase + i))
                .clamp(.1, 1.08) *
            height,
      );
      final heard = ((at - x) / width + .5).clamp(0.0, 1.0);
      canvas.drawLine(
        curve.at(x, (width - tall) / 2),
        curve.at(x, (tall - width) / 2),
        paint..color = Color.lerp(quiet, strong, heard)!,
      );
    }
    _handle(canvas, at, height + 5 * _unit, 3 * _unit);
  }

  @override
  bool shouldRepaint(LookCurvePainter old) =>
      old.line != line ||
      old.curve != curve ||
      old.place != place ||
      old.song != song ||
      old.strong != strong ||
      old.quiet != quiet;
}
