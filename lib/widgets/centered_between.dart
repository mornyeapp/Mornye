import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

enum CenteredSlot { left, center, right }

/// [left] and [right] at the ends of a line and [center] in the middle of
/// the line itself, not of the room they leave: ends of unequal width do
/// not push it aside. A center too wide for that moves only as far as it
/// must to stay clear of them.
class CenteredBetween
    extends SlottedMultiChildRenderObjectWidget<CenteredSlot, RenderBox> {
  const CenteredBetween({
    super.key,
    required this.left,
    required this.center,
    required this.right,
    this.alignTop = false,
  });

  final Widget left;
  final Widget center;
  final Widget right;

  /// Hangs the three from the line's top instead of its middle.
  final bool alignTop;

  @override
  Iterable<CenteredSlot> get slots => CenteredSlot.values;

  @override
  Widget childForSlot(CenteredSlot slot) => switch (slot) {
    CenteredSlot.left => left,
    CenteredSlot.center => center,
    CenteredSlot.right => right,
  };

  @override
  SlottedContainerRenderObjectMixin<CenteredSlot, RenderBox> createRenderObject(
    BuildContext context,
  ) => _RenderCenteredBetween(alignTop: alignTop);

  @override
  void updateRenderObject(
    BuildContext context,
    SlottedContainerRenderObjectMixin<CenteredSlot, RenderBox> renderObject,
  ) => (renderObject as _RenderCenteredBetween).alignTop = alignTop;
}

class _RenderCenteredBetween extends RenderBox
    with SlottedContainerRenderObjectMixin<CenteredSlot, RenderBox> {
  _RenderCenteredBetween({required bool alignTop}) : _alignTop = alignTop;

  bool _alignTop;
  set alignTop(bool value) {
    if (_alignTop == value) return;
    _alignTop = value;
    markNeedsLayout();
  }

  RenderBox get _left => childForSlot(CenteredSlot.left)!;
  RenderBox get _center => childForSlot(CenteredSlot.center)!;
  RenderBox get _right => childForSlot(CenteredSlot.right)!;

  @override
  Iterable<RenderBox> get children => [
    ?childForSlot(CenteredSlot.left),
    ?childForSlot(CenteredSlot.center),
    ?childForSlot(CenteredSlot.right),
  ];

  ({Size size, Size left, Size center, Size right}) _measure(
    BoxConstraints constraints,
    ChildLayouter layout,
  ) {
    final width = constraints.maxWidth;
    assert(width.isFinite, 'CenteredBetween needs a line of known width.');
    final left = layout(_left, BoxConstraints(maxWidth: width));
    final right = layout(
      _right,
      BoxConstraints(maxWidth: math.max(0, width - left.width)),
    );
    final center = layout(
      _center,
      BoxConstraints(maxWidth: math.max(0, width - left.width - right.width)),
    );
    final height = math.max(center.height, math.max(left.height, right.height));
    return (
      size: constraints.constrain(Size(width, height)),
      left: left,
      center: center,
      right: right,
    );
  }

  @override
  void performLayout() {
    final line = _measure(constraints, ChildLayoutHelper.layoutChild);
    size = line.size;
    void place(RenderBox child, double x) {
      (child.parentData! as BoxParentData).offset = Offset(
        x,
        _alignTop ? 0 : (size.height - child.size.height) / 2,
      );
    }

    final end = size.width - line.right.width;
    place(_left, 0);
    place(_right, end);
    place(
      _center,
      math.max(
        line.left.width,
        math.min((size.width - line.center.width) / 2, end - line.center.width),
      ),
    );
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _measure(constraints, ChildLayoutHelper.dryLayoutChild).size;

  double _sum(double Function(RenderBox child) of) =>
      of(_left) + of(_center) + of(_right);

  @override
  double computeMinIntrinsicWidth(double height) =>
      _sum((child) => child.getMinIntrinsicWidth(height));

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _sum((child) => child.getMaxIntrinsicWidth(height));

  @override
  double computeMinIntrinsicHeight(double width) => _height(width);

  @override
  double computeMaxIntrinsicHeight(double width) => _height(width);

  double _height(double width) => width.isFinite
      ? getDryLayout(BoxConstraints(maxWidth: width)).height
      : children.fold(
          0,
          (height, child) =>
              math.max(height, child.getMaxIntrinsicHeight(width)),
        );

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final child in children) {
      context.paintChild(
        child,
        offset + (child.parentData! as BoxParentData).offset,
      );
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (final child in children) {
      final hit = result.addWithPaintOffset(
        offset: (child.parentData! as BoxParentData).offset,
        position: position,
        hitTest: (result, position) =>
            child.hitTest(result, position: position),
      );
      if (hit) return true;
    }
    return false;
  }
}
