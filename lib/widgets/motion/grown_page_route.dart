import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/utils/desktop_platform.dart';

/// A page that grows out of something on the page below, on a spring, and
/// that a finger can put back. The page draws its own opening.
abstract class GrownPageRoute extends PageRoute<void>
    with SteadyStartRoute<void>
    implements SwipedBackRoute {
  /// How far the page is open, past 1 where the spring runs over.
  Animation<double> get opening => controller!.view;

  bool _held = false;

  bool get _still => MediaQuery.disableAnimationsOf(navigator!.context);

  @override
  Color? get barrierColor => null;
  @override
  String? get barrierLabel => null;
  @override
  bool get maintainState => true;
  @override
  Duration get transitionDuration =>
      _still ? Duration.zero : const Duration(milliseconds: 600);

  static final _open = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 150,
    ratio: .88,
  );
  static final _close = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 210,
    ratio: 1,
  );

  @override
  Simulation? createSimulation({required bool forward}) {
    if (_still) return null;
    return SpringSimulation(
      MotionPace.spring(forward ? _open : _close),
      controller!.value,
      forward ? 1 : 0,
      0,
      tolerance: const Tolerance(distance: .002, velocity: .02),
      snapToEnd: true,
    );
  }

  /// A finger draws the page back to where it came from, [opened] of it left.
  void holdAt(double opened) {
    if (!isCurrent) return;
    if (!_held) {
      _held = true;
      navigator!.didStartUserGesture();
    }
    controller!.value = opened;
  }

  /// The finger let go: the page closes, or stands again.
  void letGo({required bool close}) {
    if (!_held) return;
    _held = false;
    final navigator = this.navigator!;
    if (close && isCurrent) {
      navigator.pop();
    } else if (isActive && !_still) {
      controller!.animateWith(createSimulation(forward: true)!);
    } else if (isActive) {
      controller!.value = 1;
    }
    navigator.didStopUserGesture();
  }

  @override
  double backSwipeValue(double progress) =>
      1 - .42 * Curves.easeOutCubic.transform(progress.clamp(0.0, 1.0));

  /// Where [box] is in the page's own room, or null while it has no place.
  Rect? placeOf(RenderObject? box) {
    final within = navigator?.context.findRenderObject();
    if (within == null || box is! RenderBox || !box.attached || !box.hasSize) {
      return null;
    }
    return box.localToGlobal(Offset.zero, ancestor: within) & box.size;
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;
}

/// 0 up to [from] and 1 past [to], also where the opening springs over.
class OpeningRamp extends Animatable<double> {
  const OpeningRamp(this.from, this.to);

  final double from;
  final double to;

  @override
  double transform(double t) => ((t - from) / (to - from)).clamp(0.0, 1.0);
}

/// The leading edge of a page without a system back swipe of its own, in a
/// [Stack]. Android and computers need none.
class GrownPageEdgeBack extends StatelessWidget {
  const GrownPageEdgeBack({super.key, required this.route});

  final GrownPageRoute route;

  static const double _width = 22;

  @override
  Widget build(BuildContext context) {
    if (isDesktopPlatform) return const SizedBox.shrink();
    final forward = Directionality.of(context) == TextDirection.ltr ? 1 : -1;
    var drawn = 0.0;
    return PositionedDirectional(
      start: 0,
      top: 0,
      bottom: 0,
      width: _width,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        dragStartBehavior: DragStartBehavior.down,
        onHorizontalDragStart: (_) => drawn = 0,
        onHorizontalDragUpdate: (details) {
          drawn = math.max(0, drawn + details.primaryDelta! * forward);
          final width = MediaQuery.widthOf(context);
          route.holdAt(route.backSwipeValue(drawn / (width * .9)));
        },
        onHorizontalDragEnd: (details) => route.letGo(
          close: drawn > 100 || details.primaryVelocity! * forward > 550,
        ),
        onHorizontalDragCancel: () => route.letGo(close: false),
      ),
    );
  }
}
