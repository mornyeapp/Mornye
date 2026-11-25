import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Updates the shader during paint when [repaint] changes.
class RepaintingShaderMask extends ShaderMask {
  const RepaintingShaderMask({
    super.key,
    required this.repaint,
    this.maskIntersects,
    required super.shaderCallback,
    required super.blendMode,
    required super.child,
  });

  final Listenable repaint;

  /// A mask with no effect on a child outside its bounds can skip its layer.
  final bool Function(RenderBox box, Rect bounds)? maskIntersects;

  @override
  RenderShaderMask createRenderObject(BuildContext context) =>
      _RenderRepaintingShaderMask(
        repaint: repaint,
        maskIntersects: maskIntersects,
        shaderCallback: shaderCallback,
        blendMode: blendMode,
      );

  @override
  void updateRenderObject(BuildContext context, RenderShaderMask renderObject) {
    super.updateRenderObject(context, renderObject);
    (renderObject as _RenderRepaintingShaderMask)
      ..repaint = repaint
      ..maskIntersects = maskIntersects;
  }
}

class _RenderRepaintingShaderMask extends RenderShaderMask {
  _RenderRepaintingShaderMask({
    required Listenable repaint,
    bool Function(RenderBox box, Rect bounds)? maskIntersects,
    required super.shaderCallback,
    required super.blendMode,
  }) : _repaint = repaint,
       _maskIntersects = maskIntersects;

  Listenable _repaint;
  set repaint(Listenable value) {
    if (identical(_repaint, value)) return;
    if (attached) _repaint.removeListener(markNeedsPaint);
    _repaint = value;
    if (attached) _repaint.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  bool Function(RenderBox box, Rect bounds)? _maskIntersects;

  set maskIntersects(bool Function(RenderBox, Rect)? value) {
    if (_maskIntersects == value) return;
    _maskIntersects = value;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _repaint.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _repaint.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final foreground = child;
    final intersects = _maskIntersects;
    if (foreground != null &&
        intersects != null &&
        !intersects(this, foreground.paintBounds)) {
      // Drop any layer retained from a previous intersecting frame.
      layer = null;
      context.paintChild(foreground, offset);
    } else {
      super.paint(context, offset);
    }
  }
}
