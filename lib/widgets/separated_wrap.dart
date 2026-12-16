import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Lays [items] out in runs like a [Wrap], with a separator between two items
/// only while both share a run: none hangs at the end or start of a line.
class SeparatedWrap extends MultiChildRenderObjectWidget {
  SeparatedWrap({
    super.key,
    required List<Widget> items,
    required Widget separator,
    this.center = false,
    this.runSpacing = 0,
  }) : super(
         children: [
           for (var i = 0; i < items.length; i++) ...[
             if (i > 0) separator,
             items[i],
           ],
         ],
       );

  /// Centers each run in the width of the widest one.
  final bool center;
  final double runSpacing;

  @override
  RenderSeparatedWrap createRenderObject(BuildContext context) {
    return RenderSeparatedWrap(
      center: center,
      runSpacing: runSpacing,
      textDirection: Directionality.of(context),
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    RenderSeparatedWrap renderObject,
  ) {
    renderObject
      ..center = center
      ..runSpacing = runSpacing
      ..textDirection = Directionality.of(context);
  }
}

class _SeparatedWrapParentData extends ContainerBoxParentData<RenderBox> {
  bool shown = true;
}

/// Children alternate item, separator, item, and so on.
class RenderSeparatedWrap extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _SeparatedWrapParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _SeparatedWrapParentData> {
  RenderSeparatedWrap({
    required bool center,
    required double runSpacing,
    required TextDirection textDirection,
  }) : _center = center,
       _runSpacing = runSpacing,
       _textDirection = textDirection;

  bool _center;
  set center(bool value) {
    if (_center == value) return;
    _center = value;
    markNeedsLayout();
  }

  double _runSpacing;
  set runSpacing(double value) {
    if (_runSpacing == value) return;
    _runSpacing = value;
    markNeedsLayout();
  }

  TextDirection _textDirection;
  set textDirection(TextDirection value) {
    if (_textDirection == value) return;
    _textDirection = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _SeparatedWrapParentData) {
      child.parentData = _SeparatedWrapParentData();
    }
  }

  /// Runs of the children that show, in order; a separator that would open or
  /// close a run is left out.
  List<List<RenderBox>> _runs(
    BoxConstraints constraints,
    Size Function(RenderBox child, BoxConstraints constraints) layoutChild,
    Map<RenderBox, Size> sizes,
  ) {
    final childConstraints = BoxConstraints(maxWidth: constraints.maxWidth);
    final runs = <List<RenderBox>>[];
    var run = <RenderBox>[];
    var runWidth = 0.0;
    RenderBox? separator;
    var index = 0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final size = sizes[child] = layoutChild(child, childConstraints);
      if (index.isOdd) {
        separator = child;
      } else {
        final joined = (separator == null ? 0.0 : sizes[separator]!.width);
        if (run.isNotEmpty &&
            runWidth + joined + size.width > constraints.maxWidth) {
          runs.add(run);
          run = <RenderBox>[];
          runWidth = 0;
        }
        if (run.isNotEmpty && separator != null) {
          run.add(separator);
          runWidth += joined;
        }
        run.add(child);
        runWidth += size.width;
      }
      index++;
    }
    if (run.isNotEmpty) runs.add(run);
    return runs;
  }

  Size _sizeOf(List<List<RenderBox>> runs, Map<RenderBox, Size> sizes) {
    var width = 0.0;
    var height = 0.0;
    for (final run in runs) {
      var runWidth = 0.0;
      var runHeight = 0.0;
      for (final child in run) {
        runWidth += sizes[child]!.width;
        runHeight = math.max(runHeight, sizes[child]!.height);
      }
      width = math.max(width, runWidth);
      height += runHeight;
    }
    if (runs.length > 1) height += _runSpacing * (runs.length - 1);
    return Size(width, height);
  }

  @override
  double computeMinIntrinsicWidth(double height) {
    var width = 0.0;
    var index = 0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      if (index.isEven) {
        width = math.max(width, child.getMaxIntrinsicWidth(double.infinity));
      }
      index++;
    }
    return width;
  }

  @override
  double computeMaxIntrinsicWidth(double height) {
    var width = 0.0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      width += child.getMaxIntrinsicWidth(double.infinity);
    }
    return width;
  }

  @override
  double computeMinIntrinsicHeight(double width) {
    return getDryLayout(BoxConstraints(maxWidth: width)).height;
  }

  @override
  double computeMaxIntrinsicHeight(double width) {
    return getDryLayout(BoxConstraints(maxWidth: width)).height;
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final sizes = <RenderBox, Size>{};
    final runs = _runs(constraints, ChildLayoutHelper.dryLayoutChild, sizes);
    return constraints.constrain(_sizeOf(runs, sizes));
  }

  @override
  void performLayout() {
    final sizes = <RenderBox, Size>{};
    final runs = _runs(constraints, ChildLayoutHelper.layoutChild, sizes);
    size = constraints.constrain(_sizeOf(runs, sizes));

    for (var child = firstChild; child != null; child = childAfter(child)) {
      (child.parentData! as _SeparatedWrapParentData).shown = false;
    }
    final rtl = _textDirection == TextDirection.rtl;
    var y = 0.0;
    for (final run in runs) {
      var runWidth = 0.0;
      var runHeight = 0.0;
      for (final child in run) {
        runWidth += sizes[child]!.width;
        runHeight = math.max(runHeight, sizes[child]!.height);
      }
      var x = _center ? (size.width - runWidth) / 2 : 0.0;
      for (final child in run) {
        final childSize = sizes[child]!;
        final data = child.parentData! as _SeparatedWrapParentData;
        data.shown = true;
        data.offset = Offset(
          rtl ? size.width - x - childSize.width : x,
          y + (runHeight - childSize.height) / 2,
        );
        x += childSize.width;
      }
      y += runHeight + _runSpacing;
    }
  }

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) {
    return defaultComputeDistanceToHighestActualBaseline(baseline);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final data = child.parentData! as _SeparatedWrapParentData;
      if (data.shown) context.paintChild(child, data.offset + offset);
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (var child = lastChild; child != null; child = childBefore(child)) {
      final data = child.parentData! as _SeparatedWrapParentData;
      if (!data.shown) continue;
      final target = child;
      final hit = result.addWithPaintOffset(
        offset: data.offset,
        position: position,
        hitTest: (result, transformed) =>
            target.hitTest(result, position: transformed),
      );
      if (hit) return true;
    }
    return false;
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    for (var child = firstChild; child != null; child = childAfter(child)) {
      if ((child.parentData! as _SeparatedWrapParentData).shown) visitor(child);
    }
  }
}
