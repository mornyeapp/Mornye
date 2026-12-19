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

  /// How far along the opening page is solid.
  static const double _solidAt = 0.3;

  /// How close to the card a closing page is gone, so the card itself is
  /// what lands.
  static const double _goneAt = 0.15;

  /// The outline's corners at their roundest, the leaving card's radius.
  static const double _roundest = 28;

  /// The leaving card's scale, and how far it draws in at most on a wide
  /// screen, as [MaterialPhonePageTransitionsBuilder]'s.
  static const double _cardScale = 0.88;
  static const double _cardInset = 32;

  static const Tolerance _settled = Tolerance(distance: 0.002, velocity: 0.02);

  bool _swiping = false;

  /// Where a back swipe let the page go, until it rests.
  double? _releasedAt;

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
    if (!status.isAnimating && !_swiping) _releasedAt = null;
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
      tolerance: _settled,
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
    // Back on the spring, from where the finger left it.
    controller!.animateWith(createSimulation(forward: true)!);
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
      child,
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
    return Rect.fromPoints(
      space.globalToLocal(card.topLeft),
      space.globalToLocal(card.bottomRight),
    );
  }

  /// The outline [t] of the way from [card] to the screen.
  _Pose _growPose(double t, Rect card, Size size, {required bool closing}) {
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
    final from = closing ? _goneAt : 0.0;
    return _Pose(
      rect,
      math.max(radius, 0),
      ((t - from) / (_solidAt - from)).clamp(0.0, 1.0),
    );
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
    if (released != null && controller.status == AnimationStatus.forward) {
      return _Pose.lerp(
        _cardPose(released, size, direction),
        full,
        released >= 1 ? 1 : ((t - released) / (1 - released)).clamp(0.0, 1.0),
      );
    }
    final card = _cardIn(space);
    // A card off the screen: the page leaves as the usual card instead.
    if (card == null || !card.overlaps(Offset.zero & size)) {
      return _cardPose(
        released == null ? t : math.min(t, released),
        size,
        direction,
      );
    }
    if (released == null) {
      return _growPose(
        t,
        card,
        size,
        closing: controller.status == AnimationStatus.reverse,
      );
    }
    final swiped = _cardPose(released, size, direction);
    final way = released <= 0 ? 0.0 : (t / released).clamp(0.0, 1.0);
    final onCard = _growPose(0, card, size, closing: true);
    return _Pose(
      Rect.lerp(onCard.rect, swiped.rect, way)!,
      lerpDouble(onCard.radius, swiped.radius, way)!,
      ((way - _goneAt) / (_solidAt - _goneAt)).clamp(0.0, 1.0),
    );
  }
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
    final animation = route.animation!;
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        // Painted, not built, on every frame: the page itself stays as it is.
        return AnimatedBuilder(
          animation: animation,
          builder: (context, page) {
            final pose = route._pose(
              size,
              route.navigator?.overlay?.context.findRenderObject()
                  as RenderBox?,
              direction,
            );
            final scale = size.width > 0 ? pose.rect.width / size.width : 1.0;
            final at = animation.value.clamp(0.0, 1.0);
            return Stack(
              fit: StackFit.expand,
              children: [
                if (at < 1)
                  ColoredBox(
                    color: Colors.black.withValues(
                      alpha: MaterialCardPageRoute._scrim * at,
                    ),
                  ),
                Transform(
                  transform: Matrix4.diagonal3Values(scale, scale, 1)
                    ..setTranslationRaw(pose.rect.left, pose.rect.top, 0),
                  filterQuality: scale == 1
                      ? null
                      : PageScalePolicy.filterFor(context),
                  child: ClipRRect(
                    clipBehavior: scale == 1 && pose.radius == 0
                        ? Clip.none
                        : Clip.antiAlias,
                    clipper: _OutlineClip(
                      pose.rect.height / scale,
                      pose.radius / scale,
                    ),
                    child: Opacity(opacity: pose.opacity, child: page),
                  ),
                ),
              ],
            );
          },
          // The page stays live, but its outline and scale need not repaint
          // what is inside it.
          child: RepaintBoundary(child: child),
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
