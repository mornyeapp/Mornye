import 'package:flutter/widgets.dart';

/// Comes to rest at a multiple of [extent], a flick at least one further on.
class FeedSnapPhysics extends ScrollPhysics {
  const FeedSnapPhysics({required this.extent, super.parent});

  final double extent;

  @override
  FeedSnapPhysics applyTo(ScrollPhysics? ancestor) =>
      FeedSnapPhysics(extent: extent, parent: buildParent(ancestor));

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    if (position.outOfRange || extent <= 0) {
      return super.createBallisticSimulation(position, velocity);
    }
    final tolerance = toleranceFor(position);
    final at = position.pixels / extent;
    final page = velocity.abs() > tolerance.velocity
        ? (at + 0.5 * velocity.sign).round()
        : at.round();
    final target = (page * extent).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if ((target - position.pixels).abs() < tolerance.distance) return null;
    return ScrollSpringSimulation(
      spring,
      position.pixels,
      target,
      velocity,
      tolerance: tolerance,
    );
  }

  @override
  bool get allowImplicitScrolling => false;
}
