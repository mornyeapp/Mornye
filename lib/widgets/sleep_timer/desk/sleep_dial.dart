import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/desktop/desktop_wheel_smoother.dart';
import 'package:mornye/widgets/sleep_timer/sleep_flower.dart';

/// Turns the flower [child] with a pointer: a click means the petal under
/// it, a drag round follows the hand on past an hour.
class SleepDial extends StatefulWidget {
  const SleepDial({
    super.key,
    required this.radius,
    required this.secondRow,
    required this.onHover,
    required this.onTurn,
    required this.onSet,
    required this.child,
  });

  /// The flower's radius. [child] is as large as the whole flower.
  final double radius;

  /// Whether the row past an hour is out, which stands between the petals of
  /// the first one and a little further.
  final bool secondRow;

  /// The minutes of the petal under a resting pointer, 0 for none.
  final ValueChanged<int> onHover;

  /// The minutes a drag is at; null as it ends without setting any.
  final ValueChanged<int?> onTurn;

  /// The minutes a click or a finished drag means.
  final ValueChanged<int> onSet;
  final Widget child;

  /// The minutes of the petal at [position], 0 beside the petals.
  static int petalAt(
    Offset position,
    double radius, {
    required bool secondRow,
  }) {
    final distance = _distance(position, radius);
    if (distance < radius * .47 || distance > radius * 1.24) return 0;
    final turned = SleepFlower.angleAt(position, radius) / (2 * math.pi) * 12;
    if (secondRow && distance > radius) {
      return 60 + ((turned - .5) % 12).floor() * 5 + 5;
    }
    return turned.floor() * 5 + 5;
  }

  static double _distance(Offset position, double radius) {
    final middle = SleepFlower.sideFor(radius) / 2;
    return (position - Offset(middle, middle)).distance;
  }

  @override
  State<SleepDial> createState() => _SleepDialState();
}

class _SleepDialState extends State<SleepDial> {
  /// A hand that turns less than this only clicked.
  static const _still = .08;

  int _hovered = 0;
  int? _pointer;
  int _pressed = 0;
  double _angle = 0;
  double _reached = 0;
  double _turned = 0;
  int? _minutes;

  int _petalAt(Offset position) =>
      SleepDial.petalAt(position, widget.radius, secondRow: widget.secondRow);

  void _hover(int minutes) {
    if (_hovered == minutes) return;
    setState(() => _hovered = minutes);
    widget.onHover(minutes);
  }

  void _down(PointerDownEvent event) {
    if (_pointer != null || event.buttons != kPrimaryButton) return;
    final distance = SleepDial._distance(event.localPosition, widget.radius);
    if (distance < widget.radius * .3 || distance > widget.radius * 1.24) {
      return;
    }
    _pointer = event.pointer;
    _pressed = _petalAt(event.localPosition);
    _angle = SleepFlower.angleAt(event.localPosition, widget.radius);
    _reached = _pressed == 0 ? _angle / (2 * math.pi) * 60 : _pressed - 2.5;
    _turned = 0;
    _minutes = null;
  }

  void _move(PointerMoveEvent event) {
    if (event.pointer != _pointer) return;
    final angle = SleepFlower.angleAt(event.localPosition, widget.radius);
    final by = SleepFlower.turn(_angle, angle);
    _angle = angle;
    _turned += by.abs();
    _reached = (_reached + by / (2 * math.pi) * 60).clamp(
      1.0,
      sleepFlowerMaxMinutes - 1.0,
    );
    if (_turned <= _still) return;
    final minutes = _reached ~/ 5 * 5 + 5;
    if (minutes == _minutes) return;
    _minutes = minutes;
    _hover(0);
    widget.onTurn(minutes);
  }

  void _up(PointerEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    final minutes = _minutes ?? _pressed;
    if (event is PointerUpEvent && minutes > 0) {
      _hover(0);
      widget.onSet(minutes);
    } else {
      widget.onTurn(null);
    }
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: _hovered > 0 ? SystemMouseCursors.click : MouseCursor.defer,
    onHover: (event) => _hover(_petalAt(event.localPosition)),
    onExit: (_) => _hover(0),
    child: Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: _up,
      onPointerCancel: _up,
      child: widget.child,
    ),
  );
}

/// Hears a wheel or a trackpad over [child] in whole petals, up is more. The
/// page behind never scrolls with it.
class SleepWheel extends StatefulWidget {
  const SleepWheel({super.key, required this.onPetals, required this.child});

  final ValueChanged<int> onPetals;
  final Widget child;

  @override
  State<SleepWheel> createState() => _SleepWheelState();
}

class _SleepWheelState extends State<SleepWheel> {
  /// How far fingers or a fine wheel go for one petal.
  static const _petal = 36.0;

  /// The least time between two petals of a fine wheel, so one that runs on
  /// by itself does not run away.
  static const _pause = Duration(milliseconds: 60);

  double _run = 0;
  Duration _last = Duration.zero;

  void _collect(double up, Duration time, {Duration pause = Duration.zero}) {
    if (!up.isFinite || up == 0) return;
    if (up.sign != _run.sign) _run = 0;
    _run += up;
    if (_run.abs() < _petal) return;
    if (time - _last < pause) {
      _run = 0;
      return;
    }
    _last = time;
    final petals = (_run / _petal).truncate().clamp(-2, 2);
    _run = _run.remainder(_petal);
    widget.onPetals(petals);
  }

  void _signal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      final up = -event.scrollDelta.dy;
      if (up.abs() < DesktopWheelSmoother.minNotch) {
        _collect(up, event.timeStamp, pause: _pause);
        return;
      }
      _run = 0;
      widget.onPetals(up > 0 ? 1 : -1);
    });
  }

  @override
  Widget build(BuildContext context) => DesktopWheelPassThrough(
    child: Listener(
      onPointerSignal: _signal,
      onPointerPanZoomStart: (_) => _run = 0,
      onPointerPanZoomUpdate: (event) =>
          _collect(-event.panDelta.dy, event.timeStamp),
      child: widget.child,
    ),
  );
}
