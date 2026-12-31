import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/tv/tv_room.dart';

/// A Material page that draws its own entrance. Its opening and closing
/// both follow the current preference, even if it changes on the page.
///
/// On a small motion budget it slides in as the ordinary pages around it do,
/// and draws itself at the end of its own entrance meanwhile.
abstract class MaterialMotionRoute<T> extends PageRoute<T>
    with MaterialRouteTransitionMixin<T>, SteadyStartRoute<T> {
  MaterialMotionRoute({super.fullscreenDialog});

  @override
  bool get smoothFrameGaps => true;

  /// Whether these pages slide in for [context].
  static bool slidesIn(BuildContext context) =>
      MaterialMotionScope.of(context, MotionArea.pages) ==
          MaterialMotionTier.low &&
      !MaterialMotionScope.reduced(context);

  /// How far the page around [context] is open, for what it draws itself.
  static Animation<double>? entranceOf(BuildContext context) =>
      switch (ModalRoute.of(context)) {
        final MaterialMotionRoute<dynamic> route => route.entrance,
        final route => route?.animation,
      };

  @protected
  bool get still => MaterialMotionScope.reduced(navigator!.context);

  /// Whether the page slides as a whole this time.
  bool get slides => _slides;
  bool _slides = false;

  /// The page's own entrance, which rests at its end while the page slides.
  Animation<double> get entrance => _entrance;
  final _entrance = ProxyAnimation();

  @protected
  Animation<double> get entranceClock => animation!;

  void _chooseEntrance() =>
      _entrance.parent = _slides ? kAlwaysCompleteAnimation : entranceClock;

  @override
  void install() {
    _slides = slidesIn(navigator!.context);
    super.install();
    _chooseEntrance();
  }

  @override
  bool get maintainState => true;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final page = super.buildPage(context, animation, secondaryAnimation);
    return tvRoom(context) ? TvPageFrame(child: page) : page;
  }

  // The page below moves aside only for a slide.
  @override
  bool canTransitionFrom(TransitionRoute<dynamic> previousRoute) =>
      _slides && super.canTransitionFrom(previousRoute);

  @override
  DelegatedTransitionBuilder? get delegatedTransition =>
      _slides ? super.delegatedTransition : null;

  @protected
  Duration get openingTime;
  @protected
  Duration get closingTime => openingTime;

  @override
  Duration get transitionDuration => still
      ? Duration.zero
      : _slides
      ? super.transitionDuration
      : openingTime;
  @override
  Duration get reverseTransitionDuration => still
      ? Duration.zero
      : _slides
      ? super.reverseTransitionDuration
      : closingTime;

  @protected
  Simulation? simulation({required bool forward}) => null;

  @override
  Simulation? createSimulation({required bool forward}) {
    _slides = slidesIn(navigator!.context);
    _chooseEntrance();
    // Without a simulation Flutter uses the durations stored on push.
    // Refresh both when the same page is closed under a new preference.
    controller!
      ..duration = transitionDuration
      ..reverseDuration = reverseTransitionDuration;
    return still || _slides ? null : simulation(forward: forward);
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // Follow the motion preference of this very page.
    if (MaterialMotionScope.reduced(context) && controller!.isAnimating) {
      settleRouteAfterBuild(controller!, () => navigator != null && still);
    }
    final page = buildMotion(context, _entrance, child);
    return _slides
        ? super.buildTransitions(context, animation, secondaryAnimation, page)
        : page;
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
