import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/desk/desk_step.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/onboarding/onboarding_stage.dart';
import 'package:mornye/screens/onboarding/steps/welcome_step.dart';

/// The app's mark in a square of twelve covers and shapes. They turn one at
/// a time, and each one the mouse passes.
class DeskWelcomeStep extends WelcomeStep with DeskStep {
  DeskWelcomeStep(super.host);

  static const _gap = 147.0;
  static const _places = [
    (0, 0), (1, 0), (2, 0), (3, 0), (3, 1), (3, 2), //
    (3, 3), (2, 3), (1, 3), (0, 3), (0, 2), (0, 1),
  ];
  static const _covers = [0, 3, 4, 6, 1, 9];
  static const _coverShapes = [
    SoftShape.square,
    SoftShape.circle,
    SoftShape.clover,
    SoftShape.flower,
  ];
  static const _shapes = [
    SoftShape.clover,
    SoftShape.sun,
    SoftShape.diamond,
    SoftShape.heart,
    SoftShape.arch,
    SoftShape.flower,
  ];
  static const _colors = [
    Color(0xFF4B39A0),
    Color(0xFFC9BCFF),
    Color(0xFF3A2A78),
  ];
  static const _coreShapes = [
    SoftShape.sun,
    SoftShape.cookie12,
    SoftShape.flower,
    SoftShape.cookie9,
  ];

  late final _cells = [
    for (final (i, (column, row)) in _places.indexed)
      _Cell((column - 1.5) * _gap, (row - 1.5) * _gap, i),
  ];
  final _core = ShapeMorph(SoftShape.cookie9, stiffness: 120, damping: .55);
  final _beat = StageSpring(0, stiffness: 300, damping: .35);
  int _beats = 0;
  int _turns = 0;
  double _lastTurn = 0;
  int _hovered = -1;
  bool _seen = false;

  @override
  bool get isBig => true;

  /// The picture opens first, and the words come up beside it.
  @override
  double get wordsTime => stage.still ? time : time - .95;

  @override
  void enter() {
    // A second look at the page skips most of its opening.
    if (_seen) rewind(1.1);
    _seen = true;
    _lastTurn = stage.now;
  }

  @override
  void update() {
    final t = time;
    if (!stage.still && t > 2.4 && stage.now - _lastTurn > .95) {
      _lastTurn = stage.now;
      _turn(_cells[_turns++ * 5 % 12], 1);
    }
    final mouse = switch (stage.pointer) {
      final at? => desk.toScene(at) - const Offset(320, 300),
      null => null,
    };
    final hovered = mouse == null
        ? -1
        : _cells.indexWhere(
            (cell) => (Offset(cell.x, cell.y) - mouse).distance < 62,
          );
    if (hovered != _hovered) {
      _hovered = hovered;
      if (hovered >= 0 && t > 1.4) _turn(_cells[hovered], 1.3);
    }
    for (final cell in _cells) {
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

  void _turn(_Cell cell, double force) {
    cell.count++;
    cell.shape.to(
      cell.cover == null
          ? _shapes[cell.count % _shapes.length]
          : _coverShapes[cell.count % _coverShapes.length],
    );
    cell.spin.target += math.pi * 2;
    cell.pulse.velocity += 5 * force;
  }

  @override
  void paintShapes(ShapeBrush brush) {
    for (final (i, cell) in _cells.indexed) {
      final come = stage.rise(time, after: .55 + i * .045, stiffness: 150);
      final spread = .55 + .45 * come;
      final x = frame.x(320 + cell.x * spread);
      final y = frame.y(300 + cell.y * spread);
      final radius =
          math.max(0.0, 65 * come * (1 + cell.pulse.value * .08)) * frame.scale;
      final turn = cell.spin.value + 1 - come;
      if (cell.cover case final cover?) {
        brush.cover(cover, cell.shape, x, y, radius, turn: turn, fit: 1.06);
      } else {
        brush.fill(cell.color, cell.shape, x, y, radius, turn);
      }
    }
  }

  @override
  void paintScene(ShapeBrush brush) {
    brush.fill(
      ink,
      _core,
      320,
      300,
      142 *
          stage.rise(time, after: .2, stiffness: 190, damping: .55) *
          (1 + _beat.value * .12),
      stage.still ? 0 : -time * .16,
    );
    paintMark(brush.canvas, const Offset(320, 300), 2.5, time - .5);
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

class _Cell {
  _Cell(this.x, this.y, int i)
    : cover = i.isEven ? DeskWelcomeStep._covers[i ~/ 2] : null,
      color = DeskWelcomeStep._colors[i ~/ 2 % 3],
      count = i ~/ 2,
      shape = ShapeMorph(
        i.isEven
            ? DeskWelcomeStep._coverShapes[i ~/ 2 % 4]
            : DeskWelcomeStep._shapes[i ~/ 2],
        stiffness: 130,
        damping: .62,
      );

  final double x;
  final double y;
  final int? cover;
  final Color color;
  final ShapeMorph shape;
  final spin = StageSpring(0, stiffness: 90, damping: .7);
  final pulse = StageSpring(0, stiffness: 260, damping: .4);
  int count;
}
