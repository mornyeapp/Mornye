import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Carries a text field between its two places on a page, in position and in
/// width, without letting go of what is typed in it or of the keyboard. Its
/// key has to be a [GlobalKey], so that it moves along in the tree.
class FieldTravel extends SingleChildRenderObjectWidget {
  const FieldTravel({
    super.key,
    required this.from,
    required this.travel,
    required Widget super.child,
  });

  /// Where it left from, on the screen.
  final Rect? from;

  /// 0 at [from], 1 in its own place.
  final Animation<double> travel;

  /// Where the field of [key] is seen now, on its way or there.
  static Rect? shownOf(GlobalKey key) {
    final box = key.currentContext?.findRenderObject();
    return box is RenderFieldTravel && box.hasSize ? box._shown : null;
  }

  @override
  RenderFieldTravel createRenderObject(BuildContext context) =>
      RenderFieldTravel(from, travel);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderFieldTravel renderObject,
  ) => renderObject
    ..from = from
    ..travel = travel;
}

class RenderFieldTravel extends RenderProxyBox {
  RenderFieldTravel(this._from, this._travel);

  Rect? _from;
  set from(Rect? value) {
    if (value == _from) return;
    _from = value;
    markNeedsLayout();
  }

  Animation<double> _travel;
  set travel(Animation<double> value) {
    if (value == _travel) return;
    if (attached) _travel.removeListener(_moved);
    _travel = value;
    if (attached) _travel.addListener(_moved);
    markNeedsLayout();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _travel.addListener(_moved);
  }

  @override
  void detach() {
    _travel.removeListener(_moved);
    super.detach();
  }

  void _moved() {
    final from = _from;
    if (from != null && hasSize && (from.width - size.width).abs() > .5) {
      markNeedsLayout();
    } else {
      markNeedsPaint();
    }
  }

  // A place on the screen with a size of the page, which may be scaled.
  Rect get _shown => localToGlobal(_shift()) & (child?.size ?? size);

  Offset _shift() {
    final from = _from;
    final left = 1 - _travel.value;
    if (from == null || left <= 0) return Offset.zero;
    return globalToLocal(from.topLeft) * left;
  }

  @override
  void performLayout() {
    final child = this.child!;
    final from = _from;
    final width = constraints.maxWidth;
    final now = from == null || _travel.value >= 1
        ? width
        : ui.lerpDouble(from.width, width, _travel.value)!;
    child.layout(BoxConstraints.tightFor(width: now), parentUsesSize: true);
    size = constraints.constrain(Size(width, child.size.height));
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      context.paintChild(child!, offset + _shift());

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) {
    final shift = _shift();
    transform.translateByDouble(shift.dx, shift.dy, 0, 1);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      result.addWithPaintOffset(
        offset: _shift(),
        position: position,
        hitTest: (result, position) =>
            child!.hitTest(result, position: position),
      );
}
