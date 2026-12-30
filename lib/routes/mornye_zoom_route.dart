import 'dart:async' show scheduleMicrotask;
import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoPageTransition, CupertinoRouteTransitionMixin;
import 'package:flutter/gestures.dart'
    show DragStartBehavior, HorizontalDragGestureRecognizer, kPrimaryButton;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/routes/card_page_route.dart';
import 'package:mornye/routes/material_card_route.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/settings_group.dart' show materialPhoneLayout;

/// A card whose tap opens a page with [pushCardPage]. In the Mornye style on
/// phones and tablets that page zooms out of this card, and on a Material
/// Android phone it grows out of it.
class MornyeZoomSource extends StatefulWidget {
  const MornyeZoomSource({super.key, this.radius = 0, required this.child});

  /// The card's corner radius, which the opening page starts from.
  final double radius;

  final Widget child;

  @override
  State<MornyeZoomSource> createState() => _MornyeZoomSourceState();
}

class _MornyeZoomSourceState extends State<MornyeZoomSource> {
  /// The card a pointer was just lifted from, until the tap it ends has run.
  static _MornyeZoomSourceState? _lifted;

  void _handlePointerUp(PointerUpEvent event) {
    _lifted = this;
    // A tap runs in the same event dispatch as the lift.
    scheduleMicrotask(() {
      if (identical(_lifted, this)) _lifted = null;
    });
  }

  /// The card's bounds on screen, or null once it is gone.
  Rect? get bounds {
    if (!mounted) return null;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
  }

  @override
  Widget build(BuildContext context) =>
      Listener(onPointerUp: _handlePointerUp, child: widget.child);
}

/// The card just tapped, held for a page that opens after an await.
final class TappedCard {
  const TappedCard._(this._source);

  final _MornyeZoomSourceState? _source;
}

/// Takes the [MornyeZoomSource] just tapped, if any, so a page opened later
/// still zooms out of it.
TappedCard takeTappedCard() {
  final source = _MornyeZoomSourceState._lifted;
  _MornyeZoomSourceState._lifted = null;
  return TappedCard._(source);
}

/// The route a card opens its page on: a zoom out of the [MornyeZoomSource]
/// just tapped (or [card]) in the Mornye style on phones and tablets, a page
/// growing out of it on a Material Android phone, and the usual push
/// elsewhere or when no card on screen was tapped.
PageRoute<T> cardPageRoute<T>(
  NavigatorState navigator,
  WidgetBuilder builder, {
  TappedCard? card,
}) {
  final source = (card ?? takeTappedCard())._source;
  final bounds = isDesktopPlatform ? null : source?.bounds;
  if (source == null ||
      bounds == null ||
      !identical(Navigator.maybeOf(source.context), navigator)) {
    return SteadyPageRoute<T>(builder: builder);
  }
  if (!source.context.isMornye) {
    return _materialGrows(source.context, navigator, bounds)
        ? MaterialCardPageRoute<T>(
            builder: builder,
            cardBounds: () => source.bounds,
            cardRadius: source.widget.radius,
          )
        : SteadyPageRoute<T>(builder: builder);
  }
  return MornyeZoomPageRoute<T>(
    builder: builder,
    cardBounds: () => source.bounds,
    cardRadius: source.widget.radius,
  );
}

/// Whether a Material page grows out of [card]: on an Android phone, whose
/// pages follow the system back swipe, and only from a card on screen.
/// On a low budget use the usual full-size slide. Reduced motion keeps
/// the card route's immediate open and close.
bool _materialGrows(BuildContext context, NavigatorState navigator, Rect card) {
  if (!materialPhoneLayout(context) ||
      Theme.of(context).platform != TargetPlatform.android ||
      (MaterialMotionScope.of(context, MotionArea.pages) ==
              MaterialMotionTier.low &&
          !MediaQuery.disableAnimationsOf(context))) {
    return false;
  }
  final space = navigator.overlay?.context.findRenderObject();
  if (space is! RenderBox || !space.hasSize) return false;
  final shown = MatrixUtils.transformRect(
    space.getTransformTo(null),
    Offset.zero & space.size,
  );
  // Most of it in sight: a card mostly scrolled away opens the usual way.
  final seen = card.intersect(shown);
  return !seen.isEmpty && seen.height >= card.height / 2;
}

Future<T?> pushCardPage<T>(
  BuildContext context,
  WidgetBuilder builder, {
  TappedCard? card,
}) {
  final navigator = Navigator.of(context);
  return navigator.push(cardPageRoute<T>(navigator, builder, card: card));
}

/// A page that zooms out of the card it was opened from, as the platform's
/// music app opens an album: the whole page, scaled to the card's width with
/// its top on the card's, grows to fill the screen on [MornyeMotion]'s
/// standard spring while the page below dims. Closing shrinks it back onto
/// the card, and a back swipe shrinks it under the finger.
class MornyeZoomPageRoute<T> extends CardPageRoute<T> {
  MornyeZoomPageRoute({
    required super.builder,
    required super.cardBounds,
    super.cardRadius,
    super.settings,
  });

  /// How dark the page below gets.
  static const double _scrim = 0.2;

  /// How far along the opening page is solid, about 70 ms into the spring.
  static const double _solidAt = 0.35;

  /// How close to the card a closing page is gone, so its slow last stretch
  /// does not linger as a ghost over the cards below.
  static const double _goneAt = 0.1;

  /// The corner radius of a page on its way, at its roundest.
  static const double _roundest = 32;

  /// How much a full back swipe shrinks the page.
  static const double _swipeShrink = 0.4;

  /// The value of the route's animation for a system back swipe at
  /// [progress].
  static double backSwipeValue(double progress) => 1 - progress.clamp(0.0, 1.0);

  @override
  SpringDescription get spring => MornyeMotion.standardSpring;

  // Only the spring uses this clock. An edge swipe sets the value directly.
  @override
  bool get smoothFrameGaps => true;

  @override
  Duration get transitionDuration => MornyeMotion.standard.duration;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => _ZoomTransition(
    route: this,
    // A page pushed over this one moves it aside as it would any other.
    child: CupertinoPageTransition(
      primaryRouteAnimation: kAlwaysCompleteAnimation,
      secondaryRouteAnimation: secondaryAnimation,
      linearTransition: navigator?.userGestureInProgress ?? false,
      child: entrance(child),
    ),
  );

  // Only a page sliding in moves this one; a card zooming over it or the
  // player growing over it leaves it where it is.
  @override
  bool canTransitionTo(TransitionRoute<dynamic> nextRoute) =>
      nextRoute is PageRoute &&
      !nextRoute.fullscreenDialog &&
      (nextRoute is MaterialRouteTransitionMixin ||
          nextRoute is CupertinoRouteTransitionMixin);

  @override
  bool didPop(T? result) {
    if (dragging) {
      // Closed some other way mid-swipe: it leaves from where the finger was.
      dragging = false;
      releasedAt = controller!.value;
      navigator?.didStopUserGesture();
    }
    final popped = super.didPop(result);
    if (popped) poppedAt = controller!.value;
    return popped;
  }

  @override
  void handleStartBackGesture({double progress = 0}) {
    _startDrag();
    controller!.value = progress;
  }

  @override
  void handleUpdateBackGestureProgress({required double progress}) {
    if (dragging && isCurrent) controller!.value = progress;
  }

  @override
  void handleCommitBackGesture() => _endDrag(pop: true);

  @override
  void handleCancelBackGesture() => _endDrag(pop: false);

  /// A return straightens the corners along the whole remaining pull.
  /// A finger catching the page follows that path in either direction.
  double _roundOver = .1;

  bool _takeEdge() {
    if (!isCurrent || dragging || navigator!.userGestureInProgress) {
      return false;
    }
    if (popGestureEnabled) return true;
    // Only catch our own cancelled swipe. A page entering, leaving or
    // guarding edits still has its usual protection.
    if (releasedAt == null || poppedAt != null || !canFinishBackSwipe(this)) {
      return false;
    }
    controller!.stop();
    return true;
  }

  void _resumeReturn() {
    if (releasedAt != null && isActive && poppedAt == null && !dragging) {
      controller!.animateWith(createSimulation(forward: true)!);
    }
  }

  bool _startDrag() {
    if (dragging) return false;
    final released = releasedAt;
    _roundOver = released == null ? .1 : math.max(_roundOver, 1 - released);
    dragging = true;
    releasedAt = null;
    navigator!.didStartUserGesture();
    return true;
  }

  void _dragBy(double delta) {
    if (dragging && isCurrent) controller!.value -= delta;
  }

  /// Ends an edge swipe let go at [velocity] screen widths a second toward
  /// closing, deciding as the system's page swipe does.
  void _release(double velocity) {
    if (!dragging) return;
    _endDrag(
      pop: velocity.abs() >= 1 ? velocity > 0 : controller!.value < 0.5,
      velocity: -velocity,
    );
  }

  void _endDrag({required bool pop, double velocity = 0}) {
    if (!dragging) return;
    dragging = false;
    final navigator = this.navigator!;
    releasedAt = controller!.value;
    if (pop && canFinishBackSwipe(this)) {
      releaseVelocity = math.min(velocity, 0);
      navigator.pop();
    } else if (isActive) {
      releaseVelocity = math.max(velocity, 0);
      controller!.animateWith(createSimulation(forward: true)!);
    }
    navigator.didStopUserGesture();
  }

  /// A swipe whose detector went away mid-drag gives its gesture back.
  void _abandonDrag() {
    if (!dragging) return;
    dragging = false;
    final navigator = this.navigator;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (navigator?.mounted ?? false) navigator!.didStopUserGesture();
    });
  }

  /// The whole page at the card's width, its top on the card's.
  @override
  Rect cardIn(Size size) {
    // A card off the screen: the page shrinks toward the middle instead.
    final card =
        super.cardIn(size) ??
        Rect.fromCenter(
          center: size.center(Offset.zero),
          width: size.width / 2,
          height: size.height / 2,
        );
    return Rect.fromLTWH(
      card.left,
      card.top,
      card.width,
      size.height * card.width / size.width,
    );
  }

  @override
  double pageOpacity(double t, {bool closing = false}) {
    // A partially open page leaves from the opacity it reached. Keep the
    // exit slope and shorten just the invisible tail of an early close.
    final from = closing
        ? _goneAt * ((poppedAt ?? 1) / _solidAt).clamp(0.0, 1.0)
        : 0.0;
    return ((t - from) / (closing ? _solidAt - _goneAt : _solidAt)).clamp(
      0.0,
      1.0,
    );
  }

  /// The page under a back swipe: smaller as the finger goes, its trailing
  /// edge on the screen's.
  @override
  CardPose swipePose(double t, Size size, TextDirection direction) {
    final pulled = (1 - t).clamp(0.0, 1.0);
    final scale = 1 - _swipeShrink * pulled;
    final width = size.width * scale;
    final height = size.height * scale;
    return CardPose(
      Rect.fromLTWH(
        direction == TextDirection.ltr ? size.width - width : 0,
        (size.height - height) / 2,
        width,
        height,
      ),
      _roundest * (pulled / _roundOver).clamp(0.0, 1.0),
      1,
    );
  }
}

/// The zooming page over a scrim, with the back swipe's edge above it.
class _ZoomTransition extends StatefulWidget {
  const _ZoomTransition({required this.route, required this.child});

  final MornyeZoomPageRoute<dynamic> route;
  final Widget child;

  @override
  State<_ZoomTransition> createState() => _ZoomTransitionState();
}

class _ZoomTransitionState extends State<_ZoomTransition> {
  /// The edge a back swipe starts from, at least this wide.
  static const double _edge = 20;

  int? _pointer;
  bool _started = false;
  bool _moved = false;

  late final HorizontalDragGestureRecognizer _recognizer =
      HorizontalDragGestureRecognizer(debugOwner: this)
        ..dragStartBehavior = DragStartBehavior.down
        ..onStart = _handleDragStart
        ..onUpdate = _handleDragUpdate
        ..onEnd = _finishEdge
        ..onCancel = _finishEdge;

  @override
  void dispose() {
    _recognizer.dispose();
    widget.route._abandonDrag();
    super.dispose();
  }

  double _logical(double value) =>
      Directionality.of(context) == TextDirection.rtl ? -value : value;

  void _handleDragStart(DragStartDetails details) {
    final route = widget.route;
    if (_pointer == null || !canFinishBackSwipe(route)) return;
    _started = route._startDrag();
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    if (!_started) return;
    _moved = true;
    widget.route._dragBy(_logical(details.primaryDelta! / context.size!.width));
  }

  void _finishEdge([DragEndDetails? end]) {
    if (_pointer == null) return;
    _pointer = null;
    if (!_started) {
      widget.route._resumeReturn();
    } else if (end == null || !_moved) {
      widget.route._endDrag(pop: false);
    } else {
      widget.route._release(
        _logical(end.velocity.pixelsPerSecond.dx / context.size!.width),
      );
    }
    _started = false;
  }

  void _handlePointerDown(PointerDownEvent event) {
    if (_pointer != null || event.buttons != kPrimaryButton) return;
    if (!widget.route._takeEdge()) return;
    _pointer = event.pointer;
    _moved = false;
    _recognizer.addPointer(event);
  }

  @override
  Widget build(BuildContext context) {
    final route = widget.route;
    final direction = Directionality.of(context);
    final padding = MediaQuery.paddingOf(context);
    final edge = direction == TextDirection.rtl ? padding.right : padding.left;
    return Stack(
      fit: StackFit.expand,
      children: [
        route.buildCardTransition(
          direction: direction,
          roundest: MornyeZoomPageRoute._roundest,
          scrim: MornyeZoomPageRoute._scrim,
          cropToCard: false,
          child: widget.child,
        ),
        PositionedDirectional(
          start: 0,
          width: math.max(edge, _edge),
          top: 0,
          bottom: 0,
          child: Listener(
            onPointerDown: _handlePointerDown,
            // A cancelled pointer can still produce a drag end after the
            // recognizer wins. Never turn that end into a pop.
            onPointerCancel: (event) {
              if (event.pointer == _pointer) _finishEdge();
            },
            behavior: HitTestBehavior.translucent,
          ),
        ),
      ],
    );
  }
}
