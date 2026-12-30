import 'package:flutter/widgets.dart';
import 'package:mornye/widgets/motion/grown_page_route.dart';

/// Lets a finger at the top of a page's list draw the whole page down, back
/// toward what it grew out of.
class PlacePull {
  PlacePull(this.route);

  final GrownPageRoute route;

  /// The travel at which the page is half way back.
  static const double _reach = 460;

  /// Where letting go closes the page, by distance or by speed.
  static const double _closeAt = 100;
  static const double _closeSpeed = 550;

  double _pulled = 0;
  double _from = 1;
  bool get isActive => _pulled > 0;

  late final ScrollPhysics physics = _PullPhysics(this);

  /// Takes what a finger's move of [offset] pulls, and returns the rest.
  /// A page that slid in has nothing to be drawn back to.
  double take(ScrollMetrics position, double offset) {
    if (!isActive) {
      if (offset <= 0 ||
          position.pixels > position.minScrollExtent ||
          !route.isCurrent ||
          route.slides ||
          route.navigator!.userGestureInProgress ||
          !route.opening.isForwardOrCompleted) {
        return offset;
      }
      // Catch an opening or returning page where it is. Only this pull's
      // distance and velocity decide whether to dismiss it.
      _from = route.opening.value;
    }
    final before = _pulled;
    _pulled = (before + offset).clamp(0, double.infinity);
    final progress = GrownPageRoute.pullCurve.transform(
      (_pulled / _reach).clamp(0, 1),
    );
    route.holdAt(_from * (1 - .5 * progress));
    if (_pulled == 0) route.letGo(close: false);
    return offset - (_pulled - before);
  }

  /// The finger left the list at [velocity], downward when positive.
  /// A cancellation has no velocity and never closes the page.
  void release(double? velocity) {
    if (!isActive) return;
    final close =
        velocity != null && (_pulled > _closeAt || velocity > _closeSpeed);
    _pulled = 0;
    route.letGo(close: close);
  }
}

class _PullPhysics extends ScrollPhysics {
  const _PullPhysics(this.pull, {super.parent});

  final PlacePull pull;

  @override
  _PullPhysics applyTo(ScrollPhysics? ancestor) =>
      _PullPhysics(pull, parent: buildParent(ancestor));

  @override
  bool shouldAcceptUserOffset(ScrollMetrics position) => true;

  @override
  double applyPhysicsToUserOffset(ScrollMetrics position, double offset) {
    final left = pull.take(position, offset);
    return left == 0 ? 0 : super.applyPhysicsToUserOffset(position, left);
  }

  // The list stays where it is while the page is what moves.
  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) => pull.isActive
      ? null
      : super.createBallisticSimulation(position, velocity);
}
