import 'package:flutter/widgets.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';

/// A Material page that draws its own entrance. Its opening and closing
/// both follow the current preference, even if it changes on the page.
abstract class MaterialMotionRoute<T> extends PageRoute<T>
    with SteadyStartRoute<T> {
  MaterialMotionRoute({super.fullscreenDialog});

  @protected
  bool get still =>
      !MaterialMotionScope.allows(navigator!.context, MaterialMotionTier.mid);

  @override
  Color? get barrierColor => null;
  @override
  String? get barrierLabel => null;
  @override
  bool get maintainState => true;

  @protected
  Duration get openingTime;
  @protected
  Duration get closingTime => openingTime;

  @override
  Duration get transitionDuration => still ? Duration.zero : openingTime;
  @override
  Duration get reverseTransitionDuration => still ? Duration.zero : closingTime;

  @protected
  Simulation? simulation({required bool forward}) => null;

  @override
  Simulation? createSimulation({required bool forward}) {
    // Without a simulation Flutter uses the durations stored on push.
    // Refresh both when the same page is closed under a new preference.
    final skip = still;
    controller!
      ..duration = skip ? Duration.zero : openingTime
      ..reverseDuration = skip ? Duration.zero : closingTime;
    return skip ? null : simulation(forward: forward);
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (!MaterialMotionScope.allows(context, MaterialMotionTier.mid) &&
        controller!.isAnimating) {
      settleRouteAfterBuild(controller!, () => navigator != null && still);
    }
    return buildMotion(context, animation, child);
  }

  @protected
  Widget buildMotion(
    BuildContext context,
    Animation<double> animation,
    Widget child,
  ) => child;
}

/// Material sheets and dialogs keep their route and its contents when the
/// system motion preference changes, including while a sheet is held.
mixin MaterialPopupMotion<T> on PopupRoute<T> {
  bool _reduced = false;

  @protected
  bool get reducedMotion => _reduced;

  @protected
  void motionChanged() {}

  void _readMotion(BuildContext context) {
    final reduced = MaterialMotionScope.reduced(context);
    if (_reduced == reduced) return;
    _reduced = reduced;
    // Flutter also drives the sheet's controller directly on drag release.
    controller!
      ..duration = reduced ? Duration.zero : transitionDuration
      ..reverseDuration = reduced ? Duration.zero : reverseTransitionDuration;
    motionChanged();
  }

  @override
  Simulation? createSimulation({required bool forward}) {
    _readMotion(navigator!.context);
    return super.createSimulation(forward: forward);
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    _readMotion(context);
    if (_reduced && controller!.isAnimating) {
      settleRouteAfterBuild(controller!, () => navigator != null && _reduced);
    }
    return buildMotion(context, animation, child);
  }

  @protected
  Widget buildMotion(
    BuildContext context,
    Animation<double> animation,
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
