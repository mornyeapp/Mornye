import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// A head that shrinks from [max] to [min] as the list goes up, and then
/// stays. Unlike a pinned header under another one it gives way from the
/// moment it reaches the bar above, so that nothing slides under it before.
class ShelfHeadSliver extends SingleChildRenderObjectWidget {
  const ShelfHeadSliver({
    super.key,
    required this.max,
    required this.min,
    super.child,
  }) : assert(min <= max);

  final double max;
  final double min;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      RenderShelfHead(max, min);

  @override
  void updateRenderObject(BuildContext context, RenderShelfHead renderObject) =>
      renderObject
        ..max = max
        ..min = min;
}

class RenderShelfHead extends RenderSliverSingleBoxAdapter {
  RenderShelfHead(this._max, this._min);

  double _max;
  set max(double value) {
    if (_max == value) return;
    _max = value;
    markNeedsLayout();
  }

  double _min;
  set min(double value) {
    if (_min == value) return;
    _min = value;
    markNeedsLayout();
  }

  /// How far the page has moved when its title is gone and this head stands
  /// under the bar, still at its tallest.
  double restingOffset(double bar) =>
      math.max(0, constraints.precedingScrollExtent - bar);

  /// How far it has moved when this head is at its smallest.
  double pinnedOffset(double bar) => restingOffset(bar) + _max - _min;

  @override
  void performLayout() {
    final constraints = this.constraints;
    final covered = math.max(0.0, constraints.overlap);
    final height = math.max(_min, _max - constraints.scrollOffset - covered);
    child!.layout(
      BoxConstraints.tightFor(
        width: constraints.crossAxisExtent,
        height: height,
      ),
    );
    (child!.parentData! as SliverPhysicalParentData).paintOffset = Offset(
      0,
      covered,
    );
    final painted = math.min(
      covered + height,
      constraints.remainingPaintExtent,
    );
    geometry = SliverGeometry(
      scrollExtent: _max,
      paintExtent: painted,
      layoutExtent: (_max - constraints.scrollOffset).clamp(0.0, painted),
      maxPaintExtent: math.max(_max, painted),
      maxScrollObstructionExtent: _min,
      cacheExtent: calculateCacheOffset(constraints, from: 0, to: _max),
      hasVisualOverflow: true,
    );
  }

  @override
  double childMainAxisPosition(RenderBox child) =>
      math.max(0, constraints.overlap);
}
