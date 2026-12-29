import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/physics.dart'
    show Simulation, SpringDescription, SpringSimulation, Tolerance;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/routes/card_entrance.dart';
import 'package:mornye/theme/app_motion.dart';

/// A page opening from a card. Both styles follow the source as it scrolls
/// and can return to it even if Back interrupts a cancelled swipe.
abstract class CardPageRoute<T> extends PageRoute<T> with SteadyStartRoute<T> {
  CardPageRoute({
    required this.builder,
    required ValueGetter<Rect?> cardBounds,
    this.cardRadius = 0,
    super.settings,
  }) : _cardBounds = cardBounds;

  final WidgetBuilder builder;
  final double cardRadius;
  final ValueGetter<Rect?> _cardBounds;
  Rect? _lastCard;
  bool _entered = false;

  @protected
  bool dragging = false;
  @protected
  double? releasedAt;
  @protected
  double? poppedAt;
  @protected
  double releaseVelocity = 0;

  static const _settled = Tolerance(distance: 0.002, velocity: 0.02);
  @protected
  Tolerance get closingTolerance => _settled;
  @protected
  SpringDescription get spring;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  void install() {
    super.install();
    controller!.addStatusListener((status) {
      if (status.isCompleted) _entered = true;
      if (status.isAnimating || dragging) return;
      releasedAt = null;
      poppedAt = null;
    });
  }

  @override
  Simulation? createSimulation({required bool forward}) {
    final velocity = releaseVelocity;
    releaseVelocity = 0;
    final end = forward ? 1.0 : 0.0;
    final context = navigator?.context;
    if (context != null &&
        (MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
      return _Settled(end);
    }
    return SpringSimulation(
      spring,
      controller!.value,
      end,
      velocity,
      snapToEnd: true,
      tolerance: forward ? _settled : closingTolerance,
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

  @protected
  Widget entrance(Widget child) =>
      CardEntrance(opening: !_entered, child: child);

  /// The card in the overlay's coordinates, kept from when it was last seen.
  @protected
  Rect? cardIn(Size size) {
    final space = navigator?.overlay?.context.findRenderObject() as RenderBox?;
    final card = _cardBounds() ?? _lastCard;
    _lastCard = card;
    if (card == null || space == null || !space.attached) return null;
    final rect = MatrixUtils.inverseTransformRect(
      space.getTransformTo(null),
      card,
    );
    return rect.overlaps(Offset.zero & size) ? rect : null;
  }

  @protected
  CardPose swipePose(double t, Size size, TextDirection direction);
  @protected
  double pageOpacity(double t, {bool closing = false});

  CardPose _pose(Size size, TextDirection direction, double roundest) {
    final controller = this.controller!;
    final full = CardPose(Offset.zero & size, 0, 1);
    if (!dragging && controller.isCompleted) return full;
    final t = controller.value.clamp(0.0, 1.0);
    if (dragging) return swipePose(t, size, direction);
    final released = releasedAt;
    final popped = poppedAt;
    CardPose? swiped;
    if (released != null) {
      swiped = swipePose(released, size, direction);
      // A cancelled swipe returns towards the full page until Back takes over.
      final at = popped ?? t;
      if (at > released) {
        swiped = CardPose.lerp(swiped, full, (at - released) / (1 - released));
      }
      if (popped == null) return swiped;
    }
    final card = cardIn(size);
    if (card == null) return swipePose(t, size, direction);
    if (swiped != null && popped != null) {
      final way = popped <= 0 ? 0.0 : (t / popped).clamp(0.0, 1.0);
      return CardPose(
        Rect.lerp(card, swiped.rect, way)!,
        lerpDouble(cardRadius, swiped.radius, way)!,
        pageOpacity(way),
      );
    }
    final rect = Rect.lerp(card, full.rect, t)!;
    // Rounder as it grows, and square where it meets the screen's edges.
    var inset = math.min(
      math.min(rect.left, rect.top),
      size.width - rect.right,
    );
    final below = size.height - rect.bottom;
    if (below >= 0) inset = math.min(inset, below);
    final radius = math.min(
      lerpDouble(cardRadius, roundest, t)!,
      math.max(inset, cardRadius * (1 - t)),
    );
    return CardPose(
      rect,
      math.max(radius, 0),
      pageOpacity(t, closing: controller.status == AnimationStatus.reverse),
    );
  }

  /// Material reveals the live page inside the card's outline. Mornye
  /// scales the whole page as a picture, including the text.
  Widget buildCardTransition({
    required TextDirection direction,
    required double roundest,
    required double scrim,
    required bool cropToCard,
    required Widget child,
  }) => LayoutBuilder(
    builder: (context, constraints) {
      final size = constraints.biggest;
      final pose = _pose(size, direction, roundest);
      final scale = size.width > 0 ? pose.rect.width / size.width : 1.0;
      final at = animation!.value.clamp(0.0, 1.0);
      final radius = pose.radius / scale;
      return Stack(
        fit: StackFit.expand,
        children: [
          if (!cropToCard || at < 1)
            ColoredBox(color: Colors.black.withValues(alpha: scrim * at)),
          Transform(
            transform: Matrix4.diagonal3Values(scale, scale, 1)
              ..setTranslationRaw(pose.rect.left, pose.rect.top, 0),
            filterQuality: cropToCard || scale == 1 ? null : FilterQuality.low,
            child: ClipRRect(
              clipBehavior: pose.radius > 0 || (cropToCard && scale != 1)
                  ? Clip.antiAlias
                  : Clip.none,
              clipper: cropToCard
                  ? _OutlineClip(pose.rect.height / scale, radius)
                  : null,
              borderRadius: cropToCard
                  ? BorderRadius.zero
                  : BorderRadius.circular(radius),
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

@immutable
class CardPose {
  const CardPose(this.rect, this.radius, this.opacity);

  final Rect rect;
  final double radius;
  final double opacity;

  static CardPose lerp(CardPose a, CardPose b, double t) => CardPose(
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

/// The page's top [height] with [radius] corners, in the page's coordinates.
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
