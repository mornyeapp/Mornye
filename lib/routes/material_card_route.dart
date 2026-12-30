import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/routes/card_page_route.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/utils/android_tv.dart';

/// A Material phone page that grows out of the card it was opened from.
///
/// Its outline goes from the card's to the screen's on the slow spatial
/// spring, and the page, drawn at the outline's width with its top on the
/// outline's, fades in over the card within the first third of the way.
/// Back shrinks it onto the card, which shows through again in the last
/// stretch. A back swipe draws it in under the finger as any Material page,
/// and a card that is gone sends it off as the usual card.
class MaterialCardPageRoute<T> extends CardPageRoute<T> {
  MaterialCardPageRoute({
    required super.builder,
    required super.cardBounds,
    super.cardRadius,
    super.settings,
  });

  // Only the spring uses this clock. Swipes still set the position directly.
  @override
  bool get smoothFrameGaps => true;

  /// How dark the page below gets, as under a pushed Material page.
  static const double _scrim = 0.32;

  /// The same fade in either direction so an interrupted opening continues
  /// at the opacity already on screen.
  static const double _solidAt = 0.3;

  @override
  double pageOpacity(double t, {bool closing = false}) =>
      (t / _solidAt).clamp(0.0, 1.0);

  /// The outline's corners at their roundest, the leaving card's radius.
  static const double _roundest = 28;

  /// The leaving card's scale, and how far it draws in at most on a wide
  /// screen, as [MaterialPhonePageTransitionsBuilder]'s.
  static const double _cardScale = 0.88;
  static const double _cardInset = 32;

  // End the pop as the page's alpha rounds to zero. Waiting for the spring's
  // velocity to settle would leave an invisible scrim intercepting taps.
  @override
  Tolerance get closingTolerance => const Tolerance(
    distance: _solidAt * 0.5 / 255,
    velocity: double.infinity,
  );

  @override
  SpringDescription get spring =>
      MotionPace.spring(Springs.standardSlowSpatial);

  @override
  Duration get transitionDuration =>
      MotionPace.duration(const Duration(milliseconds: 500));

  @override
  void handleStartBackGesture({double progress = 0}) {
    dragging = true;
    releasedAt = null;
    super.handleStartBackGesture(progress: progress);
  }

  @override
  void handleCommitBackGesture() {
    _release();
    super.handleCommitBackGesture();
  }

  @override
  void handleCancelBackGesture() {
    _release();
    // Another Back may already have popped the page during the gesture.
    if (isActive) controller!.animateWith(createSimulation(forward: true)!);
    navigator?.didStopUserGesture();
  }

  void _release() {
    if (!dragging) return;
    dragging = false;
    releasedAt = controller!.value;
  }

  @override
  bool didPop(T? result) {
    _release();
    if (releasedAt != null) poppedAt = controller!.value;
    return super.didPop(result);
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => buildCardTransition(
    direction: Directionality.of(context),
    roundest: _roundest,
    scrim: _scrim,
    cropToCard: true,
    // A page pushed over this one moves it aside as it would any other.
    child: const MaterialPhonePageTransitionsBuilder().buildTransitions(
      this,
      context,
      kAlwaysCompleteAnimation,
      secondaryAnimation,
      entrance(child),
    ),
  );

  // Only a page sliding in moves this one; a card growing over it leaves it
  // where it is.
  @override
  bool canTransitionTo(TransitionRoute<dynamic> nextRoute) =>
      nextRoute is PageRoute &&
      !nextRoute.fullscreenDialog &&
      nextRoute is MaterialRouteTransitionMixin;

  /// The usual Material leaving card at [t]: drawn in and rounded first,
  /// then off to the trailing side.
  @override
  CardPose swipePose(double t, Size size, TextDirection direction) {
    final time = (1 - t).clamp(0.0, 1.0);
    final drawnIn = MaterialPhonePageTransitionsBuilder.drawIn.transform(time);
    var shrink = 1 - _cardScale;
    if (size.width > 0 && !isAndroidTv) {
      shrink = math.min(shrink, _cardInset * 2 / size.width);
    }
    final scale = 1 - shrink * drawnIn;
    final away =
        MaterialPhonePageTransitionsBuilder.slideOff.transform(time) *
        size.width;
    final center = size.center(Offset.zero);
    return CardPose(
      Rect.fromCenter(
        center: center.translate(
          direction == TextDirection.rtl ? -away : away,
          0,
        ),
        width: size.width * scale,
        height: size.height * scale,
      ),
      _roundest * drawnIn,
      1,
    );
  }
}
