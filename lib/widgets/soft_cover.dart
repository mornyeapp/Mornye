import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/soft_cover_path.dart';

/// A square cover with rounded corners that turns into [outline] while
/// [shaped], as the one that plays does.
class SoftCover extends StatefulWidget {
  const SoftCover({
    super.key,
    required this.radius,
    required this.outline,
    required this.shaped,
    required this.child,
  });

  final double radius;
  final SoftOutline outline;
  final bool shaped;
  final Widget child;

  @override
  State<SoftCover> createState() => _SoftCoverState();
}

class _SoftCoverState extends State<SoftCover>
    with SingleTickerProviderStateMixin {
  /// Made with the first change: most covers never play while on screen.
  AnimationController? _controller;
  CurvedAnimation? _shape;

  @override
  void didUpdateWidget(SoftCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.shaped == widget.shaped) return;
    final controller = _controller ??= AnimationController(
      vsync: this,
      value: oldWidget.shaped ? 1 : 0,
    );
    final motion = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    _shape?.dispose();
    _shape = CurvedAnimation(
      parent: controller,
      curve: motion.curve,
      reverseCurve: motion.curve.flipped,
    );
    if (motion.duration == Duration.zero) {
      controller.value = widget.shaped ? 1 : 0;
      return;
    }
    controller.duration = motion.duration;
    widget.shaped ? controller.forward() : controller.reverse();
  }

  @override
  void dispose() {
    _shape?.dispose();
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller ?? kAlwaysDismissedAnimation,
    builder: (context, child) => _SoftClip(
      radius: widget.radius,
      outline: widget.outline,
      shape: _shape?.value ?? (widget.shaped ? 1 : 0),
      child: child,
    ),
    child: widget.child,
  );
}

class _SoftClip extends SingleChildRenderObjectWidget {
  const _SoftClip({
    required this.radius,
    required this.outline,
    required this.shape,
    super.child,
  });

  final double radius;
  final SoftOutline outline;
  final double shape;

  @override
  RenderSoftClip createRenderObject(BuildContext context) =>
      RenderSoftClip(radius, outline, shape);

  @override
  void updateRenderObject(BuildContext context, RenderSoftClip renderObject) =>
      renderObject.set(radius, outline, shape);
}

/// Cuts a plain box as a box, which costs less than a path of points.
class RenderSoftClip extends RenderProxyBox {
  RenderSoftClip(this._radius, this._outline, this._shape);

  double _radius;
  SoftOutline _outline;
  double _shape;

  /// The nearest round corner: an outline is closer to a circle.
  double get corner => _shape > 0.5 ? size.shortestSide / 2 : _radius;

  void set(double radius, SoftOutline outline, double shape) {
    if (radius == _radius && outline == _outline && shape == _shape) return;
    _radius = radius;
    _outline = outline;
    _shape = shape;
    markNeedsPaint();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final bounds = Offset.zero & size;
    final old = layer;
    if (_shape <= 0) {
      layer = context.pushClipRRect(
        needsCompositing,
        offset,
        bounds,
        RRect.fromRectAndRadius(bounds, Radius.circular(_radius)),
        super.paint,
        oldLayer: old is ClipRRectLayer ? old : null,
      );
      return;
    }
    layer = context.pushClipPath(
      needsCompositing,
      offset,
      bounds,
      softCoverPath(size.shortestSide, _radius, _outline, _shape),
      super.paint,
      oldLayer: old is ClipPathLayer ? old : null,
    );
  }
}
