import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:mornye/theme/app_motion.dart';

/// The jolt that goes through every cover of a page when the whole Library
/// is shuffled.
class CoverKick extends ChangeNotifier {
  CoverKick(TickerProvider vsync) {
    _ticker = vsync.createTicker(_tick);
  }

  static const _length = 1.4;

  late final Ticker _ticker;
  double _seconds = _length;

  bool get _moves => _seconds < _length;

  void kick(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return;
    _seconds = 0;
    _ticker
      ..stop()
      ..start();
  }

  void _tick(Duration elapsed) {
    _seconds = elapsed.inMicroseconds / 1e6 / MotionPace.timeScale;
    if (!_moves) _ticker.stop();
    notifyListeners();
  }

  /// How far cover [index] is turned, from -0.5 to 0.5. Neighbours turn
  /// opposite ways.
  double of(int index) => _moves
      ? math.exp(-3.6 * _seconds) *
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
    return AnimatedBuilder(
      animation: kick,
      child: child,
      builder: (context, child) {
        final now = kick.of(place);
        final scale = 1 + now.abs() * swell;
        return Transform(
          alignment: Alignment.center,
          transform: Matrix4.rotationZ(now * turn)
            ..scaleByDouble(scale, scale, 1, 1),
          child: child,
        );
      },
    );
  }
}
