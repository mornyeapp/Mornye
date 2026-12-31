import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/tv/tv_room.dart';

/// A page of the television's Material interface. The page below goes behind
/// the room's wall, and a [TvTravelCover] flies in from the cover the page
/// was opened from.
class TvPageRoute<T> extends PageRoute<T> {
  TvPageRoute({
    required this.builder,
    this.from,
    this.wall = true,
    super.settings,
  });

  final WidgetBuilder builder;

  /// Where the cover it opens from stands on the window. Asked again when
  /// the page closes.
  final ValueGetter<Rect?>? from;

  /// Whether the route paints the room's wall. A page with a room of its own
  /// brings its own wall.
  final bool wall;

  AppMotionSpec get _motion => tvMove(navigator!.context);

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration => _motion.duration;

  /// The way of a travelling cover, from 0 at its old place to 1.
  late final Animation<double> travel = CurvedAnimation(
    parent: animation!,
    curve: _motion.curve,
    reverseCurve: _motion.curve.flipped,
  );

  static final _wallIn = CurveTween(curve: const Interval(0, 0.35));

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => Semantics(
    scopesRoute: true,
    explicitChildNodes: true,
    child: Stack(
      fit: StackFit.expand,
      children: [
        if (wall)
          FadeTransition(
            opacity: animation.drive(_wallIn),
            child: const TvRoomWall(),
          ),
        // Old widgets look for a Scaffold, for their messages and ink.
        Scaffold(
          backgroundColor: Colors.transparent,
          resizeToAvoidBottomInset: false,
          body: Builder(builder: builder),
        ),
      ],
    ),
  );
}

/// Opens a page made for the television. [from] is where its cover is now.
TvPageRoute<T> pushTvPage<T>(
  BuildContext context,
  WidgetBuilder builder, {
  ValueGetter<Rect?>? from,
  bool root = false,
  bool wall = true,
}) {
  final route = TvPageRoute<T>(builder: builder, from: from, wall: wall);
  Navigator.of(context, rootNavigator: root).push(route);
  return route;
}

/// Where [context]'s box is on the window.
Rect? tvWindowRect(BuildContext context) {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.attached || !box.hasSize) return null;
  return MatrixUtils.transformRect(
    box.getTransformTo(null),
    Offset.zero & box.size,
  );
}

/// The page's own cover, which comes from the cover the page opened from and
/// goes back to it.
class TvTravelCover extends StatelessWidget {
  const TvTravelCover({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final route = ModalRoute.of(context);
    if (route is! TvPageRoute) return child;
    final from = route.from;
    return from == null
        ? TvArrive(shift: Offset.zero, child: child)
        : _Travel(travel: route.travel, from: from, child: child);
  }
}

class _Travel extends SingleChildRenderObjectWidget {
  const _Travel({
    required this.travel,
    required this.from,
    required super.child,
  });

  final Animation<double> travel;
  final ValueGetter<Rect?> from;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderTravel(travel, from);

  @override
  void updateRenderObject(BuildContext context, _RenderTravel renderObject) =>
      renderObject
        ..travel = travel
        ..from = from;
}

class _RenderTravel extends RenderProxyBox {
  _RenderTravel(this._travel, this.from);

  ValueGetter<Rect?> from;

  Animation<double> _travel;
  set travel(Animation<double> value) {
    if (value == _travel) return;
    if (attached) _travel.removeListener(markNeedsPaint);
    _travel = value;
    if (attached) _travel.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _travel.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _travel.removeListener(markNeedsPaint);
    super.detach();
  }

  Rect? _start;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_travel.value == 1 && _travel.isCompleted) {
      _start = null;
      return super.paint(context, offset);
    }
    final start = _start ??= from();
    if (start == null || size.isEmpty) return super.paint(context, offset);
    final here = Matrix4.tryInvert(getTransformTo(null));
    if (here == null) return super.paint(context, offset);
    final rect = Rect.lerp(
      MatrixUtils.transformRect(here, start),
      Offset.zero & size,
      _travel.value,
    )!;
    final scale = rect.width / size.width;
    context.pushTransform(
      needsCompositing,
      offset,
      Matrix4.translationValues(rect.left, rect.top, 0)
        ..scaleByDouble(scale, scale, 1, 1),
      super.paint,
    );
  }
}

/// What comes in around the cover once its page opens.
class TvArrive extends StatelessWidget {
  const TvArrive({
    super.key,
    this.shift = const Offset(40, 0),
    required this.child,
  });

  final Offset shift;
  final Widget child;

  static final _in = CurveTween(curve: const Interval(0.12, 0.7));

  @override
  Widget build(BuildContext context) {
    final route = ModalRoute.of(context);
    if (route is! TvPageRoute) return child;
    final faded = FadeTransition(
      opacity: route.animation!.drive(_in),
      child: child,
    );
    if (shift == Offset.zero) return faded;
    return AnimatedBuilder(
      animation: route.travel,
      child: RepaintBoundary(child: faded),
      builder: (context, child) => Transform.translate(
        offset: shift * (1 - route.travel.value),
        child: child,
      ),
    );
  }
}
