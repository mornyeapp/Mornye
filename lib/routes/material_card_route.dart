import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/physics.dart'
    show Simulation, SpringSimulation, Tolerance;
import 'package:material_3_expressive/material_3_expressive.dart'
    show M3EMotion;
import 'package:material_ui/material_ui.dart';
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
class MaterialCardPageRoute<T> extends PageRoute<T> with SteadyStartRoute<T> {
  MaterialCardPageRoute({
    required this.builder,
    required ValueGetter<Rect?> cardBounds,
    this.cardRadius = 0,
    super.settings,
  }) : _cardBounds = cardBounds;

  final WidgetBuilder builder;

  /// The card's corner radius, which the outline starts from.
  final double cardRadius;

  /// The card's bounds on screen, null once it is gone.
  final ValueGetter<Rect?> _cardBounds;
  Rect? _lastCard;

  /// How dark the page below gets, as under a pushed Material page.
  static const double _scrim = 0.32;

  /// The same fade in either direction so an interrupted opening continues
  /// at the opacity already on screen.
  static const double _solidAt = 0.3;

  static double _opacity(double t) => (t / _solidAt).clamp(0.0, 1.0);

  /// The outline's corners at their roundest, the leaving card's radius.
  static const double _roundest = 28;

  /// The leaving card's scale, and how far it draws in at most on a wide
  /// screen, as [MaterialPhonePageTransitionsBuilder]'s.
  static const double _cardScale = 0.88;
  static const double _cardInset = 32;

  static const Tolerance _settled = Tolerance(distance: 0.002, velocity: 0.02);

  // End the pop as the page's alpha rounds to zero. Waiting for the spring's
  // velocity to settle would leave an invisible scrim intercepting taps.
  static const Tolerance _closed = Tolerance(
    distance: _solidAt * 0.5 / 255,
    velocity: double.infinity,
  );

  bool _swiping = false;
  bool _entered = false;

  /// True only on the first trip from the tile to the full page.
  static bool openingOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_CardEntrance>()?.opening ??
      false;

  /// Where a back swipe let the page go, until it rests.
  double? _releasedAt;

  /// Back can interrupt a cancelled swipe before the page is whole again.
  double? _poppedAt;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration =>
      MotionPace.duration(const Duration(milliseconds: 500));

  @override
  void install() {
    super.install();
    controller!.addStatusListener(_rest);
  }

  void _rest(AnimationStatus status) {
    if (status.isCompleted) _entered = true;
    if (status.isAnimating || _swiping) return;
    _releasedAt = null;
    _poppedAt = null;
  }

  @override
  Simulation? createSimulation({required bool forward}) {
    final end = forward ? 1.0 : 0.0;
    final context = navigator?.context;
    if (context != null &&
        (MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
      return _Settled(end);
    }
    return SpringSimulation(
      MotionPace.spring(M3EMotion.spatialSlow.toDescription()),
      controller!.value,
      end,
      0,
      snapToEnd: true,
      tolerance: forward ? _settled : _closed,
    );
  }

  @override
  void handleStartBackGesture({double progress = 0}) {
    _swiping = true;
    _releasedAt = null;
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
    if (!_swiping) return;
    _swiping = false;
    _releasedAt = controller!.value;
  }

  @override
  bool didPop(T? result) {
    _release();
    if (_releasedAt != null) _poppedAt = controller!.value;
    return super.didPop(result);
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
  ) => _CardTransition(
    route: this,
    // A page pushed over this one moves it aside as it would any other.
    child: const MaterialPhonePageTransitionsBuilder().buildTransitions(
      this,
      context,
      kAlwaysCompleteAnimation,
      secondaryAnimation,
      _CardEntrance(opening: !_entered, child: child),
    ),
  );

  // Only a page sliding in moves this one; a card growing over it leaves it
  // where it is.
  @override
  bool canTransitionTo(TransitionRoute<dynamic> nextRoute) =>
      nextRoute is PageRoute &&
      !nextRoute.fullscreenDialog &&
      nextRoute is MaterialRouteTransitionMixin;

  /// The card in [space]'s coordinates, kept from when it was last seen.
  Rect? _cardIn(RenderBox? space) {
    final card = _cardBounds() ?? _lastCard;
    _lastCard = card;
    if (card == null || space == null || !space.attached) return null;
    // Follow a moving tile, with just one trip up the overlay's ancestors.
    return MatrixUtils.inverseTransformRect(space.getTransformTo(null), card);
  }

  /// The outline [t] of the way from [card] to the screen.
  _Pose _growPose(double t, Rect card, Size size) {
    final rect = Rect.lerp(card, Offset.zero & size, t)!;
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
    return _Pose(rect, math.max(radius, 0), _opacity(t));
  }

  /// The usual Material leaving card at [t]: drawn in and rounded first,
  /// then off to the trailing side.
  _Pose _cardPose(double t, Size size, TextDirection direction) {
    final time = (1 - t).clamp(0.0, 1.0);
    final drawnIn = Easing.standard.transform(time);
    var shrink = 1 - _cardScale;
    if (size.width > 0 && !isAndroidTv) {
      shrink = math.min(shrink, _cardInset * 2 / size.width);
    }
    final scale = 1 - shrink * drawnIn;
    final away = Curves.easeInCubic.transform(time) * size.width;
    final center = size.center(Offset.zero);
    return _Pose(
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

  _Pose _pose(Size size, RenderBox? space, TextDirection direction) {
    final controller = this.controller!;
    final full = _Pose(Offset.zero & size, 0, 1);
    if (!_swiping && controller.isCompleted) return full;
    final t = controller.value.clamp(0.0, 1.0);
    if (_swiping) return _cardPose(t, size, direction);
    final released = _releasedAt;
    final popped = _poppedAt;
    _Pose? swiped;
    if (released != null) {
      swiped = _cardPose(released, size, direction);
      // A cancelled swipe returns towards the full page until Back takes over.
      final at = popped ?? t;
      if (at > released) {
        swiped = _Pose.lerp(swiped, full, (at - released) / (1 - released));
      }
      if (popped == null) return swiped;
    }
    final card = _cardIn(space);
    // A card off the screen: the page leaves as the usual card instead.
    if (card == null || !card.overlaps(Offset.zero & size)) {
      return _cardPose(t, size, direction);
    }
    if (swiped == null || popped == null) return _growPose(t, card, size);
    final way = popped <= 0 ? 0.0 : (t / popped).clamp(0.0, 1.0);
    return _Pose(
      Rect.lerp(card, swiped.rect, way)!,
      lerpDouble(cardRadius, swiped.radius, way)!,
      _opacity(way),
    );
  }
}

/// Let lists resume prefetching once without listening to every frame.
class _CardEntrance extends InheritedWidget {
  const _CardEntrance({required this.opening, required super.child});

  final bool opening;

  @override
  bool updateShouldNotify(_CardEntrance oldWidget) =>
      opening != oldWidget.opening;
}

@immutable
class _Pose {
  const _Pose(this.rect, this.radius, this.opacity);

  /// The outline on screen; the page is drawn at its width, top on its top.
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

/// The growing page over a scrim on the page below.
class _CardTransition extends StatelessWidget {
  const _CardTransition({required this.route, required this.child});

  final MaterialCardPageRoute<dynamic> route;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final direction = Directionality.of(context);
    // ModalRoute already calls buildTransitions on each animation tick.
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final pose = route._pose(
          size,
          route.navigator?.overlay?.context.findRenderObject() as RenderBox?,
          direction,
        );
        final scale = size.width > 0 ? pose.rect.width / size.width : 1.0;
        final at = route.animation!.value.clamp(0.0, 1.0);
        return Stack(
          fit: StackFit.expand,
          children: [
            if (at < 1)
              ColoredBox(
                color: Colors.black.withValues(
                  alpha: MaterialCardPageRoute._scrim * at,
                ),
              ),
            // Scale the live card directly. A filtered transform redraws a
            // full-size intermediate image even for a small clipped tile.
            Transform(
              transform: Matrix4.diagonal3Values(scale, scale, 1)
                ..setTranslationRaw(pose.rect.left, pose.rect.top, 0),
              child: ClipRRect(
                clipBehavior: scale == 1 && pose.radius == 0
                    ? Clip.none
                    : Clip.antiAlias,
                clipper: _OutlineClip(
                  pose.rect.height / scale,
                  pose.radius / scale,
                ),
                // Keep the live page separate from the moving outline.
                child: Opacity(
                  opacity: pose.opacity,
                  child: RepaintBoundary(child: child),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The page's top [height] with [radius] corners, in the page's own
/// coordinates.
class _OutlineClip extends CustomClipper<RRect> {
  const _OutlineClip(this.height, this.radius);

  final double height;
  final double radius;

  @override
  RRect getClip(Size size) => RRect.fromRectAndRadius(
    Rect.fromLTWH(0, 0, size.width, math.min(height, size.height)),
    Radius.circular(radius),
  );

  @override
  bool shouldReclip(_OutlineClip oldClipper) =>
      oldClipper.height != height || oldClipper.radius != radius;
}
