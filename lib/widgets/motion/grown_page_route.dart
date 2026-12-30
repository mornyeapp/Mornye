import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/motion/material_motion_route.dart';

/// A page that grows out of something on the page below, on a spring, and
/// that a finger can put back. The page draws its own opening.
abstract class GrownPageRoute extends MaterialMotionRoute<void>
    implements SwipedBackRoute {
  /// How far the page is open, past 1 where the spring runs over.
  Animation<double> get opening => entrance;

  @override
  Animation<double> get entranceClock => controller!.view;

  /// How far the page has taken its place from the one below. A page that
  /// slides over leaves everything there as it is.
  Animation<double> get taken => slides ? kAlwaysDismissedAnimation : opening;

  NavigatorState? _heldBy;

  /// A tap can catch the source while the old page is still shrinking.
  /// A popped route cannot be pushed again. Start its successor where the
  /// previous motion left off.
  @protected
  double get initialOpening => 0;

  @override
  AnimationController createAnimationController() {
    final clock = super.createAnimationController();
    if (initialOpening > 0 && !still) clock.value = initialOpening;
    return clock;
  }

  @protected
  double? takeOpening({required double coveredAt}) {
    final clock = controller;
    if (isActive ||
        clock == null ||
        clock.status != AnimationStatus.reverse ||
        clock.value >= coveredAt) {
      return null;
    }
    final opening = clock.value;
    clock.value = 0;
    return opening;
  }

  @override
  Duration get openingTime => const Duration(milliseconds: 600);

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
  Simulation simulation({required bool forward}) {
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
    if (_heldBy == null) {
      _heldBy = navigator;
      _heldBy!.didStartUserGesture();
    }
    controller!.value = opened;
  }

  /// The finger let go: the page closes, or stands again.
  void letGo({required bool close}) {
    final navigator = _heldBy;
    _heldBy = null;
    if (navigator == null || !navigator.mounted) return;
    if (close && canFinishBackSwipe(this)) {
      navigator.pop();
    } else if (isActive && !still) {
      controller!.animateWith(simulation(forward: true));
    } else if (isActive) {
      controller!.value = 1;
    }
    navigator.didStopUserGesture();
  }

  // Opening an editor can remove the edge while the finger is still down.
  // The navigator may outlive the whole page too. Release it after layout,
  // once any last pointer cancellation has had a chance to finish the drag.
  void _releaseAfterRemoval() {
    if (_heldBy != null) scheduleMicrotask(() => letGo(close: false));
  }

  @override
  void dispose() {
    _releaseAfterRemoval();
    super.dispose();
  }

  /// The same resistance to a pull from the top or a swipe from the edge.
  static const pullCurve = MotionCubic(Curves.easeOutCubic);

  @override
  double backSwipeValue(double progress) => slides
      ? MaterialPhonePageTransitionsBuilder.backSwipeValue(progress)
      : 1 - .42 * pullCurve.transform(progress.clamp(0.0, 1.0));

  /// Where [box] is in the page's own room, or null while it has no place.
  /// One that is [folded] away still has a place without any height.
  Rect? placeOf(RenderObject? box, {bool folded = false}) => boundsOf(
    box,
    within: navigator?.context.findRenderObject(),
    folded: folded,
  );

  /// A press can scale the source as well as moving its top left corner.
  static Rect? boundsOf(
    RenderObject? box, {
    required RenderObject? within,
    bool folded = false,
  }) {
    if (within == null || box is! RenderBox || !box.attached || !box.hasSize) {
      return null;
    }
    final rect = MatrixUtils.transformRect(
      box.getTransformTo(within),
      Offset.zero & box.size,
    );
    final has = folded ? rect.width > 0 : !rect.isEmpty;
    return rect.isFinite && has ? rect : null;
  }
}

/// The leading edge of a page without a system back swipe of its own, in a
/// [Stack]. Android and computers need none.
class GrownPageEdgeBack extends StatefulWidget {
  const GrownPageEdgeBack({super.key, required this.route});

  final GrownPageRoute route;

  @override
  State<GrownPageEdgeBack> createState() => _GrownPageEdgeBackState();
}

class _GrownPageEdgeBackState extends State<GrownPageEdgeBack> {
  static const double _width = 22;
  double _drawn = 0;
  double _from = 1;
  double _reach = 1;

  @override
  void dispose() {
    widget.route._releaseAfterRemoval();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // A sliding page has the edge of an ordinary one around it.
    if (isDesktopPlatform || widget.route.slides) {
      return const SizedBox.shrink();
    }
    final forward = Directionality.of(context) == TextDirection.ltr ? 1 : -1;
    final route = widget.route;
    return PositionedDirectional(
      start: 0,
      top: 0,
      bottom: 0,
      width: _width,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerCancel: (_) => route.letGo(close: false),
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          dragStartBehavior: DragStartBehavior.down,
          onHorizontalDragStart: (_) {
            // Catch an opening page where it is. A resize during the drag
            // must not reinterpret the distance the finger already drew.
            _drawn = 0;
            _from = route.opening.value;
            _reach = math.max(1, MediaQuery.widthOf(context) * .9);
          },
          onHorizontalDragUpdate: (details) {
            _drawn = math.max(0, _drawn + details.primaryDelta! * forward);
            route.holdAt(_from * route.backSwipeValue(_drawn / _reach));
          },
          onHorizontalDragEnd: (details) => route.letGo(
            close: _drawn > 100 || details.primaryVelocity! * forward > 550,
          ),
          onHorizontalDragCancel: () => route.letGo(close: false),
        ),
      ),
    );
  }
}
