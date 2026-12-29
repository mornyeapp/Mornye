import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/onboarding/onboarding_stage.dart';
import 'package:mornye/screens/onboarding/onboarding_step.dart';

/// Nine places in a square with the app's mark in the middle. Every moment
/// the next place turns into another shape; a tap sends a ripple through all.
class WelcomeStep extends OnboardingStep {
  WelcomeStep(super.host);

  static const _gap = 124.0;
  static const _centerY = 262.0;
  static const _shapes = [
    SoftShape.square,
    SoftShape.clover,
    SoftShape.circle,
    SoftShape.sun,
    SoftShape.diamond,
    SoftShape.heart,
    SoftShape.arch,
    SoftShape.flower,
  ];
  static const _coverShapes = [
    SoftShape.square,
    SoftShape.circle,
    SoftShape.clover,
    SoftShape.flower,
  ];
  static const _coreShapes = [
    SoftShape.sun,
    SoftShape.cookie12,
    SoftShape.flower,
    SoftShape.cookie9,
  ];

  /// The places clockwise from the top left, as they take their turns.
  final _cells = [
    _Cell(-1, -1, SoftShape.square, cover: 0),
    _Cell(0, -1, SoftShape.arch, color: const Color(0xFF4B39A0)),
    _Cell(1, -1, SoftShape.diamond, color: const Color(0xFF3A2A78)),
    _Cell(1, 0, SoftShape.circle, cover: 3),
    _Cell(1, 1, SoftShape.flower, color: const Color(0xFF4B39A0)),
    _Cell(0, 1, SoftShape.clover, cover: 4),
    _Cell(-1, 1, SoftShape.heart, color: const Color(0xFFC9BCFF)),
    _Cell(-1, 0, SoftShape.sun, color: const Color(0xFF3A2A78)),
  ];
  final _core = ShapeMorph(SoftShape.cookie9, stiffness: 120, damping: .55);
  final _beat = StageSpring(0, stiffness: 300, damping: .35);
  int _beats = 0;
  int _turns = 0;
  double _lastTurn = 0;
  bool _seen = false;

  /// The app's mark, in a square of 100.
  static final Path mark = Path()
    ..moveTo(50, 27)
    ..lineTo(50, 68)
    ..moveTo(38, 57)
    ..lineTo(50, 69)
    ..lineTo(62, 57)
    ..moveTo(35, 36)
    ..lineTo(35, 46)
    ..moveTo(65, 36)
    ..lineTo(65, 46);
  static final _strokes = mark.computeMetrics().toList();

  @override
  OnboardingPage get page => OnboardingPage.welcome;
  @override
  Color get background => const Color(0xFF231650);
  @override
  Color get ink => const Color(0xFFEFE9FF);
  @override
  (Color, Color) get echo => (background, background);
  @override
  String get title => l10n.onboardingWelcomeTitle;
  @override
  String get message => l10n.onboardingWelcomeMessage;
  @override
  String get action => l10n.setupGetStarted;

  @override
  double get wordsTime => time - .5;

  @override
  void enter() {
    // A second look at the page skips most of its opening.
    if (_seen) rewind(.7);
    _seen = true;
    _lastTurn = stage.now;
  }

  @override
  void update() {
    final t = time;
    if (!stage.still && t > 2.4 && stage.now - _lastTurn > .95) {
      _lastTurn = stage.now;
      _turnCell(_cells[_turns++ % _cells.length], 1);
    }
    for (final cell in _cells) {
      if (cell.turnAt case final at? when stage.now >= at) {
        cell.turnAt = null;
        _turnCell(cell, 1.6);
      }
      cell.shape.step(stage.frame);
      cell.spin.step(stage.frame);
      cell.pulse.step(stage.frame);
    }
    final beats = (t * 1.25).floor();
    if (!stage.still && beats != _beats && t > 1.6) {
      _beats = beats;
      _beat.velocity = 1.8;
      if (beats % 4 == 0) _core.to(_coreShapes[beats ~/ 4 % 4]);
    }
    _beat.step(stage.frame);
    _core.step(stage.frame);
  }

  void _turnCell(_Cell cell, double force) {
    cell.count++;
    cell.shape.to(
      cell.cover == null
          ? _shapes[(_shapes.indexOf(cell.first) + cell.count * 3) % 8]
          : _coverShapes[(_coverShapes.indexOf(cell.first) + cell.count) % 4],
    );
    cell.spin.target += math.pi * 2;
    cell.pulse.velocity += 5 * force;
  }

  void _ripple(Offset at) {
    HapticFeedback.selectionClick();
    for (final cell in _cells) {
      final distance = (Offset(cell.x * _gap, cell.y * _gap) - at).distance;
      cell.turnAt = stage.now + distance / 520;
    }
  }

  @override
  void paintShapes(ShapeBrush brush) {
    final t = time;
    for (final (i, cell) in _cells.indexed) {
      final come = stage.rise(t, after: .3 + i * .05, stiffness: 150);
      final spread = .55 + .45 * come;
      final x = frame.x(206 + cell.x * _gap * spread);
      final y = frame.y(_centerY + cell.y * _gap * spread);
      final radius = 54 * come * (1 + cell.pulse.value * .08) * frame.scale;
      final turn = cell.spin.value + 1 - come;
      if (cell.cover case final cover?) {
        brush.cover(cover, cell.shape, x, y, radius, turn: turn, fit: 1.06);
      } else {
        brush.fill(cell.color!, cell.shape, x, y, radius, turn);
      }
    }
  }

  @override
  void paintScene(ShapeBrush brush) {
    final t = time;
    final canvas = brush.canvas;
    final size =
        60 *
        stage.rise(t, after: .1, stiffness: 190, damping: .55) *
        (1 + _beat.value * .2);
    ShapeBrush(
      canvas,
      stage,
      loose: false,
    ).fill(ink, _core, 206, _centerY, size, stage.still ? 0 : -t * .16);
    paintMark(canvas, const Offset(206, _centerY), 1.06, t - .3);
  }

  /// The app's mark around [at], drawn stroke by stroke from [t] 0 on.
  @protected
  void paintMark(Canvas canvas, Offset at, double scale, double t) {
    final paint = Paint()
      ..color = background
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas
      ..save()
      ..translate(at.dx - 50 * scale, at.dy - 48 * scale)
      ..scale(scale);
    for (final (i, stroke) in _strokes.indexed) {
      final drawn = stage.still
          ? 1.0
          : easeOut(segment(t, i * .1, .5 + i * .1));
      if (drawn <= .01) continue;
      canvas.drawPath(stroke.extractPath(0, stroke.length * drawn), paint);
    }
    canvas.restore();
  }

  @override
  Widget build(BuildContext context) => StagePoses(
    step: this,
    sizes: const [Size(364, 364)],
    place: (put) => put(0, 206, _centerY),
    children: [
      ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (details) =>
              _ripple(details.localPosition - const Offset(182, 182)),
        ),
      ),
    ],
  );

  @override
  Path entrance(double f) => Path()..addRect(Offset.zero & stage.size);
}

class _Cell {
  _Cell(this.x, this.y, this.first, {this.cover, this.color})
    : shape = ShapeMorph(first, stiffness: 130, damping: .62);

  final double x;
  final double y;
  final SoftShape first;
  final int? cover;
  final Color? color;
  final ShapeMorph shape;
  final spin = StageSpring(0, stiffness: 90, damping: .7);
  final pulse = StageSpring(0, stiffness: 260, damping: .4);
  int count = 0;
  double? turnAt;
}
