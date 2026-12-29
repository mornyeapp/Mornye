import 'package:flutter/rendering.dart' show PipelineOwner, RenderTransform;
import 'package:flutter/widgets.dart';

/// A centred scale driven in paint. A grid of selection checks can move
/// together without rebuilding each incoming and outgoing glyph per frame.
class RepaintingScaleTransition extends SingleChildRenderObjectWidget {
  const RepaintingScaleTransition({
    super.key,
    required this.scale,
    this.filterQuality,
    required super.child,
  });

  final Animation<double> scale;

  /// Filter only during the move, when scaling live text would be expensive.
  final FilterQuality? filterQuality;

  @override
  RenderTransform createRenderObject(BuildContext context) =>
      _RenderScale(scale, filterQuality);

  @override
  void updateRenderObject(BuildContext context, RenderTransform renderObject) =>
      (renderObject as _RenderScale).update(scale, filterQuality);
}

class _RenderScale extends RenderTransform {
  _RenderScale(this._animation, this._quality)
    : super(transform: Matrix4.identity(), alignment: Alignment.center);

  Animation<double> _animation;
  FilterQuality? _quality;
  double _drawn = 1;

  void update(Animation<double> animation, FilterQuality? quality) {
    if (!identical(_animation, animation)) {
      if (attached) _animation.removeListener(_move);
      _animation = animation;
      if (attached) _animation.addListener(_move);
    }
    _quality = quality;
    _move();
  }

  void _move() {
    final factor = _animation.value;
    filterQuality = factor == 1 ? null : _quality;
    if (factor == _drawn) return;
    _drawn = factor;
    setIdentity();
    if (factor != 1) scale(factor, factor, 1);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _animation.addListener(_move);
    _move();
  }

  @override
  void detach() {
    _animation.removeListener(_move);
    super.detach();
  }
}
