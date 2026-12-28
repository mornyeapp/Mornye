import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';

/// The jolt that goes through every cover of a page when the whole Library
/// is shuffled.
class CoverKick extends ChangeNotifier {
  CoverKick(TickerProvider vsync) {
    _ticker = vsync.createTicker(_tick);
  }

  static const _length = 1.4;

  late final Ticker _ticker;
  double _seconds = _length;
  double _strength = 0;

  void kick(BuildContext context) {
    if (!MaterialMotionScope.allows(
          context,
          MaterialMotionTier.high,
          MotionArea.pictures,
        ) ||
        !TickerMode.getValuesNotifier(context).value.enabled) {
      return;
    }
    _seconds = 0;
    _strength = 1;
    _ticker
      ..stop()
      ..start();
  }

  void _tick(Duration elapsed) {
    _seconds = elapsed.inMicroseconds / 1e6 / MotionPace.timeScale;
    if (_seconds >= _length) return _stop();
    _strength = math.exp(-3.6 * _seconds);
    notifyListeners();
  }

  void _stop() {
    if (!_ticker.isActive) return;
    _ticker.stop();
    _strength = 0;
    notifyListeners();
  }

  /// How far cover [index] is turned, from -0.5 to 0.5. Neighbours turn
  /// opposite ways.
  double of(int index) => _strength > 0
      ? _strength *
            math.sin(15 * _seconds + index * 2.1) *
            (index.isEven ? -0.5 : 0.5)
      : 0;

  static CoverKick? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CoverKickScope>()?.kick;

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}

/// Hands a page's [kick] to the covers on it.
class CoverKickScope extends InheritedWidget {
  const CoverKickScope({super.key, required this.kick, required super.child});

  final CoverKick kick;

  @override
  bool updateShouldNotify(CoverKickScope oldWidget) => kick != oldWidget.kick;
}

/// Owns the kick of the page in [child].
class CoverKickHost extends StatefulWidget {
  const CoverKickHost({super.key, required this.child});

  final Widget child;

  @override
  State<CoverKickHost> createState() => _CoverKickHostState();
}

class _CoverKickHostState extends State<CoverKickHost>
    with SingleTickerProviderStateMixin {
  late final _kick = CoverKick(this);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!TickerMode.valuesOf(context).enabled ||
        !MaterialMotionScope.allows(
          context,
          MaterialMotionTier.high,
          MotionArea.pictures,
        )) {
      _kick._stop();
    }
  }

  @override
  void dispose() {
    _kick.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      CoverKickScope(kick: _kick, child: widget.child);
}

/// Tells the cover in [child] its place in a row.
class CoverKickPlace extends InheritedWidget {
  const CoverKickPlace({super.key, required this.index, required super.child});

  final int index;

  static int _of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CoverKickPlace>()?.index ?? 0;

  @override
  bool updateShouldNotify(CoverKickPlace oldWidget) => index != oldWidget.index;
}

/// Cuts a row at its sides only, where its items come and go: a turned cover
/// or a button reaches out above and below it.
class SidesClipper extends CustomClipper<Rect> {
  const SidesClipper({this.sides = 1});

  /// How far something may reach out at the sides.
  final double sides;

  static const _room = 24.0;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(-sides, -_room, size.width + sides, size.height + _room);

  @override
  bool shouldReclip(SidesClipper oldClipper) => sides != oldClipper.sides;
}

/// [child] as cover [index] of a page that can be kicked.
class KickedCover extends StatelessWidget {
  const KickedCover({
    super.key,
    this.index,
    this.turn = 0.16,
    this.swell = 0,
    required this.child,
  });

  /// Null for its [CoverKickPlace].
  final int? index;

  /// How far it turns, in radians, under the hardest kick.
  final double turn;

  /// How much it grows meanwhile, to keep its corners outside its frame.
  final double swell;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final kick = CoverKick.maybeOf(context);
    if (kick == null) return child;
    final place = index ?? CoverKickPlace._of(context);
    return _KickTransform(
      motion: (kick: kick, index: place, turn: turn, swell: swell),
      child: child,
    );
  }
}

typedef _KickMotion = ({CoverKick kick, int index, double turn, double swell});

/// A shuffle moves every cover at once. Only their paint transforms change.
class _KickTransform extends SingleChildRenderObjectWidget {
  const _KickTransform({required this.motion, required super.child});

  final _KickMotion motion;

  @override
  _RenderKick createRenderObject(BuildContext context) => _RenderKick(motion);

  @override
  void updateRenderObject(BuildContext context, _RenderKick renderObject) {
    renderObject.motion = motion;
  }
}

class _RenderKick extends RenderTransform {
  _RenderKick(this._motion) : super(transform: Matrix4.identity());

  _KickMotion _motion;
  set motion(_KickMotion value) {
    if (value == _motion) return;
    if (attached && value.kick != _motion.kick) {
      _motion.kick.removeListener(_move);
      value.kick.addListener(_move);
    }
    _motion = value;
    _move();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _motion.kick.addListener(_move);
    _move();
  }

  @override
  void detach() {
    _motion.kick.removeListener(_move);
    super.detach();
  }

  void _move() {
    final now = _motion.kick.of(_motion.index);
    if (now == 0 && alignment == null) return;
    setIdentity();
    alignment = now == 0 ? null : Alignment.center;
    if (now == 0) return;
    rotateZ(now * _motion.turn);
    if (_motion.swell != 0) {
      final by = 1 + now.abs() * _motion.swell;
      scale(by, by, 1);
    }
  }
}
