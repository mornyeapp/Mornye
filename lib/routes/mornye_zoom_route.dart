import 'dart:async' show scheduleMicrotask;
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoPageTransition, CupertinoRouteTransitionMixin;
import 'package:flutter/gestures.dart' show HorizontalDragGestureRecognizer;
import 'package:flutter/physics.dart'
    show Simulation, SpringSimulation, Tolerance;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/routes/card_entrance.dart';
import 'package:mornye/routes/material_card_route.dart';
import 'package:mornye/theme/app_motion.dart';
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
bool _materialGrows(BuildContext context, NavigatorState navigator, Rect card) {
  if (!materialPhoneLayout(context) ||
      Theme.of(context).platform != TargetPlatform.android) {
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
class MornyeZoomPageRoute<T> extends PageRoute<T> with SteadyStartRoute<T> {
  MornyeZoomPageRoute({
    required this.builder,
    required ValueGetter<Rect?> cardBounds,
    this.cardRadius = 0,
    super.settings,
  }) : _cardBounds = cardBounds;

  final WidgetBuilder builder;
  final double cardRadius;

  /// The card's bounds on screen, null once it is gone.
  final ValueGetter<Rect?> _cardBounds;
  Rect? _lastCard;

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

  static const Tolerance _settled = Tolerance(distance: 0.002, velocity: 0.02);

  bool _dragging = false;
  bool _entered = false;

  /// Where a back swipe let the page go, until it rests.
  double? _releasedAt;
  double _releaseVelocity = 0;

  /// Back may interrupt either the opening fade or a returning swipe.
  double? _poppedAt;

  /// The value of the route's animation for a system back swipe at
  /// [progress].
  static double backSwipeValue(double progress) => 1 - progress.clamp(0.0, 1.0);

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration => MornyeMotion.standard.duration;

  @override
  void install() {
    super.install();
    controller!.addStatusListener(_settle);
  }

  // A swipe's release ends where the page rests; a later close zooms again.
  void _settle(AnimationStatus status) {
    if (status.isCompleted) _entered = true;
    if (!status.isAnimating && !_dragging) _releasedAt = null;
  }

  @override
  Simulation? createSimulation({required bool forward}) {
    final velocity = _releaseVelocity;
    _releaseVelocity = 0;
    final end = forward ? 1.0 : 0.0;
    final context = navigator?.context;
    if (context != null &&
        (MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
      return _Settled(end);
    }
    return SpringSimulation(
      MornyeMotion.standardSpring,
      controller!.value,
      end,
      velocity,
      snapToEnd: true,
      tolerance: _settled,
    );
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => Semantics(
    scopesRoute: true,
    explicitChildNodes: true,
    child: builder(context),
  );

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
      child: CardEntrance(opening: !_entered, child: child),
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
    if (_dragging) {
      // Closed some other way mid-swipe: it leaves from where the finger was.
      _dragging = false;
      _releasedAt = controller!.value;
      navigator?.didStopUserGesture();
    }
    final popped = super.didPop(result);
    if (popped) _poppedAt = controller!.value;
    return popped;
  }

  @override
  void handleStartBackGesture({double progress = 0}) {
    _startDrag();
    controller!.value = progress;
  }

  @override
  void handleUpdateBackGestureProgress({required double progress}) {
    if (_dragging && isCurrent) controller!.value = progress;
  }

  @override
  void handleCommitBackGesture() => _endDrag(pop: true);

  @override
  void handleCancelBackGesture() => _endDrag(pop: false);

  void _startDrag() {
    if (_dragging) return;
    _dragging = true;
    _releasedAt = null;
    navigator!.didStartUserGesture();
  }

  void _dragBy(double delta) {
    if (_dragging && isCurrent) controller!.value -= delta;
  }

  /// Ends an edge swipe let go at [velocity] screen widths a second toward
  /// closing, deciding as the system's page swipe does.
  void _release(double velocity) {
    if (!_dragging) return;
    _endDrag(
      pop: velocity.abs() >= 1 ? velocity > 0 : controller!.value < 0.5,
      velocity: -velocity,
    );
  }

  void _endDrag({required bool pop, double velocity = 0}) {
    if (!_dragging) return;
    _dragging = false;
    final navigator = this.navigator!;
    _releasedAt = controller!.value;
    if (pop && isCurrent) {
      _releaseVelocity = math.min(velocity, 0);
      navigator.pop();
    } else if (isActive) {
      _releaseVelocity = math.max(velocity, 0);
      controller!.animateWith(createSimulation(forward: true)!);
    }
    navigator.didStopUserGesture();
  }

  /// A swipe whose detector went away mid-drag gives its gesture back.
  void _abandonDrag() {
    if (!_dragging) return;
    _dragging = false;
    final navigator = this.navigator;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (navigator?.mounted ?? false) navigator!.didStopUserGesture();
    });
  }

  /// The card in [space]'s coordinates, kept from when it was last seen.
  Rect? _cardIn(RenderBox? space) {
    final card = _cardBounds() ?? _lastCard;
    _lastCard = card;
    if (card == null || space == null || !space.attached) return null;
    return MatrixUtils.inverseTransformRect(space.getTransformTo(null), card);
  }

  /// The whole page at the card's width, its top on the card's.
  _Pose _cardPose(Rect card, Size size) => _Pose(
    Rect.fromLTWH(
      card.left,
      card.top,
      card.width,
      size.height * card.width / size.width,
    ),
    cardRadius,
    0,
  );

  _Pose _zoomPose(double t, Rect card, Size size, {bool closing = false}) {
    final rect = Rect.lerp(_cardPose(card, size).rect, Offset.zero & size, t)!;
    // Rounder as it grows, and square where it meets the screen's edges.
    var inset = math.min(
      math.min(rect.left, rect.top),
      size.width - rect.right,
    );
    final below = size.height - rect.bottom;
    if (below >= 0) inset = math.min(inset, below);
    final radius = math.min(
      lerpDouble(cardRadius, _roundest, t)!,
      math.max(inset, cardRadius * (1 - t)),
    );
    // A partially open page leaves from the opacity it reached. Keep the
    // exit slope and shorten just the invisible tail of an early close.
    final from = closing
        ? _goneAt * ((_poppedAt ?? 1) / _solidAt).clamp(0.0, 1.0)
        : 0.0;
    return _Pose(
      rect,
      math.max(radius, 0),
      ((t - from) / (closing ? _solidAt - _goneAt : _solidAt)).clamp(0.0, 1.0),
    );
  }

  /// The page under a back swipe: smaller as the finger goes, its trailing
  /// edge on the screen's.
  _Pose _swipePose(double t, Size size, TextDirection direction) {
    final pulled = (1 - t).clamp(0.0, 1.0);
    final scale = 1 - _swipeShrink * pulled;
    final width = size.width * scale;
    final height = size.height * scale;
    return _Pose(
      Rect.fromLTWH(
        direction == TextDirection.ltr ? size.width - width : 0,
        (size.height - height) / 2,
        width,
        height,
      ),
      _roundest * (pulled * 10).clamp(0.0, 1.0),
      1,
    );
  }

  _Pose _pose(Size size, RenderBox? space, TextDirection direction) {
    final controller = this.controller!;
    final full = _Pose(Offset.zero & size, 0, 1);
    if (!_dragging && controller.isCompleted) return full;
    if (_dragging) return _swipePose(controller.value, size, direction);
    final t = controller.value.clamp(0.0, 1.0);
    final released = _releasedAt;
    final popped = _poppedAt;
    _Pose? swiped;
    if (released != null) {
      swiped = _swipePose(released, size, direction);
      final at = popped ?? t;
      if (at > released) {
        swiped = _Pose.lerp(swiped, full, (at - released) / (1 - released));
      }
      if (popped == null) return swiped;
    }
    var card = _cardIn(space);
    // A card off the screen: the page shrinks toward the middle instead.
    if (card == null || !card.overlaps(Offset.zero & size)) {
      card = Rect.fromCenter(
        center: size.center(Offset.zero),
        width: size.width / 2,
        height: size.height / 2,
      );
    }
    if (swiped == null || popped == null) {
      return _zoomPose(
        t,
        card,
        size,
        closing: controller.status == AnimationStatus.reverse,
      );
    }
    final way = popped <= 0 ? 0.0 : (t / popped).clamp(0.0, 1.0);
    final onCard = _cardPose(card, size);
    return _Pose(
      Rect.lerp(onCard.rect, swiped.rect, way)!,
      lerpDouble(onCard.radius, swiped.radius, way)!,
      (way / _solidAt).clamp(0.0, 1.0),
    );
  }
}

@immutable
class _Pose {
  const _Pose(this.rect, this.radius, this.opacity);

  final Rect rect;
  final double radius;
  final double opacity;

  static _Pose lerp(_Pose a, _Pose b, double t) => _Pose(
    Rect.lerp(a.rect, b.rect, t)!,
    lerpDouble(a.radius, b.radius, t)!,
    lerpDouble(a.opacity, b.opacity, t)!,
  );
}

/// A simulation already at its [end], for reduced motion.
class _Settled extends Simulation {
  _Settled(this.end);

  final double end;

  @override
  double x(double time) => end;

  @override
  double dx(double time) => 0;

  @override
  bool isDone(double time) => true;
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

  late final HorizontalDragGestureRecognizer _recognizer =
      HorizontalDragGestureRecognizer(debugOwner: this)
        ..onStart = _handleDragStart
        ..onUpdate = _handleDragUpdate
        ..onEnd = _handleDragEnd
        ..onCancel = _handleDragCancel;

  @override
  void dispose() {
    _recognizer.dispose();
    widget.route._abandonDrag();
    super.dispose();
  }

  double _logical(double value) =>
      Directionality.of(context) == TextDirection.rtl ? -value : value;

  void _handleDragStart(DragStartDetails details) => widget.route._startDrag();

  void _handleDragUpdate(DragUpdateDetails details) => widget.route._dragBy(
    _logical(details.primaryDelta! / context.size!.width),
  );

  void _handleDragEnd(DragEndDetails details) => widget.route._release(
    _logical(details.velocity.pixelsPerSecond.dx / context.size!.width),
  );

  void _handleDragCancel() => widget.route._release(0);

  void _handlePointerDown(PointerDownEvent event) {
    if (widget.route.popGestureEnabled) _recognizer.addPointer(event);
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
        LayoutBuilder(
          builder: (context, constraints) {
            final size = constraints.biggest;
            final pose = route._pose(
              size,
              route.navigator?.overlay?.context.findRenderObject()
                  as RenderBox?,
              direction,
            );
            final scale = pose.rect.width / size.width;
            return Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(
                  color: Colors.black.withValues(
                    alpha:
                        MornyeZoomPageRoute._scrim *
                        route.animation!.value.clamp(0.0, 1.0),
                  ),
                ),
                Transform(
                  transform: Matrix4.diagonal3Values(scale, scale, 1)
                    ..setTranslationRaw(pose.rect.left, pose.rect.top, 0),
                  // Scaled as a picture: text redrawn at a new size every
                  // frame costs the raster thread its frames.
                  filterQuality: scale == 1 ? null : FilterQuality.low,
                  child: ClipRRect(
                    clipBehavior: pose.radius > 0 ? Clip.antiAlias : Clip.none,
                    borderRadius: BorderRadius.circular(pose.radius / scale),
                    child: Opacity(
                      opacity: pose.opacity,
                      // The page remains live, but moving its clip and scale
                      // need not repaint the album's contents.
                      child: RepaintBoundary(child: widget.child),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
        PositionedDirectional(
          start: 0,
          width: math.max(edge, _edge),
          top: 0,
          bottom: 0,
          child: Listener(
            onPointerDown: _handlePointerDown,
            behavior: HitTestBehavior.translucent,
          ),
        ),
      ],
    );
  }
}
