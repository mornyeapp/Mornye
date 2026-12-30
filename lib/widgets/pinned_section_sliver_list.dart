import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Immutable items in display order, excluding section headers, and the
/// inputs that affect their heights. Omit for lists with unrelated lead rows.
typedef PinnedRowLayout = ({List<Object> items, Object style});

/// Sizes of identical parts of skipped rows, valid for one layout pass.
/// A part's key must cover its text, style and available width.
class PinnedRowMeasurements {
  PinnedRowMeasurements._();

  final _sizes = <Object, Size>{};

  Widget reuse(Object key, Widget Function() build) {
    final size = _sizes[key];
    if (size != null) return SizedBox.fromSize(size: size);
    return _RecordSize(onLayout: (size) => _sizes[key] = size, child: build());
  }
}

class _RecordSize extends SingleChildRenderObjectWidget {
  const _RecordSize({required this.onLayout, required super.child});

  final ValueChanged<Size> onLayout;

  @override
  _RenderRecordSize createRenderObject(BuildContext context) =>
      _RenderRecordSize(onLayout);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderRecordSize renderObject,
  ) {
    renderObject.onLayout = onLayout;
  }
}

class _RenderRecordSize extends RenderProxyBox {
  _RenderRecordSize(this.onLayout);

  ValueChanged<Size> onLayout;

  @override
  void performLayout() {
    super.performLayout();
    onLayout(size);
  }
}

/// A vertical lazy list whose section headers pin and push one another away.
///
/// Only the active header is retained outside the viewport. Headers and rows
/// share one delegate, so offscreen sections do not build a sample track.
class PinnedSectionSliverList extends SliverList {
  const PinnedSectionSliverList({
    super.key,
    required super.delegate,
    required this.headerIndexes,
    this.rowLayout,
    this.measureSkippedRows = false,
  });

  /// Sorted indexes of header children in [delegate].
  final List<int> headerIndexes;

  /// Allows the measured prefix to survive an append of more of the same
  /// kind of row. Other lists start over when the delegate changes.
  final PinnedRowLayout? rowLayout;

  /// Offer [measurementsOf] to mutable lists too. Unlike [rowLayout], this
  /// does not preserve offsets across a rebuild of the delegate.
  final bool measureSkippedRows;

  /// A long forward jump needs the height of intervening rows only. The
  /// delegate can omit controls and images if it preserves their dimensions.
  /// Consult this synchronously in the delegate with its own build context.
  static PinnedRowMeasurements? measurementsOf(BuildContext context) {
    if (context is! SliverMultiBoxAdaptorElement) return null;
    final list = context.renderObject;
    if (list is! _RenderPinnedSectionList || !list._measuring) return null;
    return list._measurements ??= PinnedRowMeasurements._();
  }

  @override
  RenderSliverList createRenderObject(BuildContext context) =>
      _RenderPinnedSectionList(
        childManager: context as SliverMultiBoxAdaptorElement,
        headerIndexes: headerIndexes,
        rowLayout: rowLayout,
        measureSkippedRows: measureSkippedRows,
      );

  @override
  void updateRenderObject(BuildContext context, RenderSliverList renderObject) {
    (renderObject as _RenderPinnedSectionList)
      ..measureSkippedRows = measureSkippedRows
      ..updateSections(headerIndexes, rowLayout);
  }
}

class _RenderPinnedSectionList extends RenderSliverList
    implements RenderAbstractViewport {
  _RenderPinnedSectionList({
    required super.childManager,
    required List<int> headerIndexes,
    required PinnedRowLayout? rowLayout,
    required this.measureSkippedRows,
  }) : _headerIndexes = headerIndexes,
       _rowLayout = rowLayout;

  List<int> _headerIndexes;
  PinnedRowLayout? _rowLayout;
  bool measureSkippedRows;
  RenderBox? _header;
  double? _pinnedOffset;

  // Exact end offsets of the contiguous prefix already scrolled past.
  // Keep the numbers only. A row can include a cover and live playback UI.
  final _rowEnds = <double>[];
  double? _measuredWidth;
  bool _layingOut = false;
  bool _measuring = false;
  PinnedRowMeasurements? _measurements;

  bool _keepsPrefix(List<int> headers, PinnedRowLayout? layout) {
    final old = _rowLayout;
    if (old == null || layout == null || old.style != layout.style) {
      return false;
    }
    if (headers.length < _headerIndexes.length ||
        layout.items.length < old.items.length) {
      return false;
    }
    for (var i = 0; i < _headerIndexes.length; i++) {
      if (headers[i] != _headerIndexes[i]) return false;
    }
    final previousCount = old.items.length + _headerIndexes.length;
    if (headers.length > _headerIndexes.length &&
        headers[_headerIndexes.length] < previousCount) {
      return false;
    }
    if (identical(layout.items, old.items)) return true;
    // Compare only through the measured rows and their next neighbour.
    // A section ending at that boundary changes its last card's margin.
    final count = math.min(old.items.length, _rowEnds.length + 1);
    for (var i = 0; i < count; i++) {
      if (!identical(layout.items[i], old.items[i])) return false;
    }
    return true;
  }

  void updateSections(List<int> value, PinnedRowLayout? layout) {
    if (_rowEnds.isNotEmpty) {
      if (!_keepsPrefix(value, layout)) {
        _rowEnds.clear();
      } else if (_rowEnds.length ==
          _rowLayout!.items.length + _headerIndexes.length) {
        // The final card can lose its trailing group margin on append.
        _rowEnds.removeLast();
      }
    }
    _rowLayout = layout;
    if (listEquals(value, _headerIndexes)) return;
    _headerIndexes = value;
    super.markNeedsLayout();
  }

  // Return the slot in the sorted header list, so one search gives us
  // both the pinned header and the next one that can push it away.
  int _sectionAt(int childIndex) {
    var low = 0;
    var high = _headerIndexes.length;
    while (low < high) {
      final middle = (low + high) ~/ 2;
      if (_headerIndexes[middle] <= childIndex) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return low - 1;
  }

  RenderBox? _visibleOrCachedChild(int index) {
    final first = firstChild;
    if (first == null ||
        index < indexOf(first) ||
        index > indexOf(lastChild!)) {
      return null;
    }
    for (RenderBox? child = first; child != null; child = childAfter(child)) {
      if (indexOf(child) == index) return child;
    }
    return null;
  }

  @override
  void markNeedsLayout() {
    // A child can request a new layout after its text or size changes.
    // Inserting and removing rows during layout also marks the list dirty.
    if (!_layingOut && _rowEnds.isNotEmpty) {
      final first = firstChild;
      if (_rowLayout == null || first == null) {
        _rowEnds.clear();
      } else {
        // A mounted child may have changed. The immutable rows before it
        // still have the same data and layout inputs.
        _rowEnds.length = math.min(_rowEnds.length, indexOf(first));
      }
    }
    super.markNeedsLayout();
  }

  @override
  void collectGarbage(int leadingGarbage, int trailingGarbage) {
    // RenderSliverList has just laid out these rows, even on a long jump.
    var child = firstChild;
    for (var i = 0; i < leadingGarbage && child != null; i++) {
      final index = indexOf(child);
      if (index > _rowEnds.length) break;
      final offset = super.childScrollOffset(child);
      if (offset == null || !child.hasSize) break;
      final end = offset + child.size.height;
      if (index < _rowEnds.length && _rowEnds[index] != end) {
        _rowEnds.length = index;
      }
      if (index == _rowEnds.length) _rowEnds.add(end);
      child = childAfter(child);
    }
    super.collectGarbage(leadingGarbage, trailingGarbage);
  }

  @override
  RenderBox? insertAndLayoutChild(
    BoxConstraints childConstraints, {
    required RenderBox? after,
    bool parentUsesSize = false,
  }) {
    RenderBox? insert() => super.insertAndLayoutChild(
      childConstraints,
      after: after,
      parentUsesSize: parentUsesSize,
    );

    // RenderSliverList walks unmeasured rows until the first one ending
    // inside its cache. It also keeps the last row on a jump past the end.
    if ((_rowLayout == null && !measureSkippedRows) ||
        after == null ||
        after != lastChild ||
        indexOf(after) + 2 >= (childManager.estimatedChildCount ?? 0)) {
      return insert();
    }
    final start = constraints.scrollOffset + constraints.cacheOrigin;
    final gap = start - (childScrollOffset(after)! + after.size.height);
    // Near the cache, prefer the full card. The previous height only
    // chooses the builder. Each new row still gets its own measurement.
    if (gap <= after.size.height) return insert();

    _measuring = true;
    final RenderBox? child;
    try {
      child = insert();
    } finally {
      _measuring = false;
    }
    if (child != null && child.size.height >= gap) {
      // Even an unusually tall row must be complete in its first frame.
      super.collectGarbage(0, 1);
      return insert();
    }
    return child;
  }

  void _resumeMeasuredRange() {
    final first = firstChild;
    if (first == null) return;
    final start = constraints.scrollOffset + constraints.cacheOrigin;
    final end = start + constraints.remainingCacheExtent;
    if ((childScrollOffset(first) ?? 0) >= end && indexOf(first) > 0) {
      // The start is always known, even immediately after a data change.
      if (start == 0) {
        super.collectGarbage(0, childCount);
        return;
      }
      if (_rowEnds.isEmpty || _rowEnds.last < start) return;
    } else {
      final last = indexOf(lastChild!);
      if (last >= _rowEnds.length || _rowEnds[last] >= start) return;
    }

    // The old and new cache ranges are disjoint. Start at the first row
    // ending at or past the target, or walk on from the last known offset.
    var low = 0;
    var high = _rowEnds.length;
    while (low < high) {
      final mid = (low + high) ~/ 2;
      if (_rowEnds[mid] < start) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    super.collectGarbage(0, childCount);
    if (low > 0) addInitialChild(index: low, layoutOffset: _rowEnds[low - 1]);
  }

  @override
  void performLayout() {
    assert(constraints.axisDirection == AxisDirection.down);
    assert(constraints.growthDirection == GrowthDirection.forward);
    if (_measuredWidth != constraints.crossAxisExtent) {
      _rowEnds.clear();
      _measuredWidth = constraints.crossAxisExtent;
    }
    _layingOut = true;
    try {
      _layoutRows();
    } finally {
      _measurements = null;
      _layingOut = false;
    }
  }

  void _layoutRows() {
    _pinnedOffset = null;
    _resumeMeasuredRange();
    super.performLayout();
    if (geometry!.scrollOffsetCorrection != null) return;
    if (_headerIndexes.isEmpty && _header == null) return;
    final oldHeader = _header?.parent == this ? _header : null;
    final pin = math.max(0.0, constraints.overlap);
    final leadingOffset = constraints.scrollOffset + pin;
    RenderBox? firstVisible;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      if (childScrollOffset(child)! + child.size.height > leadingOffset) {
        firstVisible = child;
        break;
      }
    }
    final section = firstVisible == null
        ? -1
        : _sectionAt(indexOf(firstVisible));
    RenderBox? header;
    if (section >= 0) {
      final headerIndex = _headerIndexes[section];
      header = oldHeader != null && indexOf(oldHeader) == headerIndex
          ? oldHeader
          : _visibleOrCachedChild(headerIndex);
      if (header == null) {
        // Reverse scrolling can enter a section whose header was discarded.
        // Materialize only that header, then move it to the keep-alive bucket
        // before the list's next layout so its normal children stay contiguous.
        invokeLayoutCallback<SliverConstraints>((_) {
          childManager.createChild(headerIndex, after: null);
          final created = firstChild;
          if (created == null || indexOf(created) != headerIndex) return;
          final data = created.parentData! as SliverMultiBoxAdaptorParentData;
          // Its natural offset is unknown. A keyed replacement must not
          // inherit a synthetic offset and shift the list after a rebuild.
          data
            ..keepAlive = true
            ..layoutOffset = null;
          header = created;
        });
        if (header != null) super.collectGarbage(1, 0);
      }
    }
    if (oldHeader != null && oldHeader != header) {
      final data = oldHeader.parentData! as SliverMultiBoxAdaptorParentData;
      data.keepAlive = false;
      // The list already collected its ordinary children in performLayout.
      // Only a header released from the keep-alive bucket needs another pass.
      if (data.keptAlive) super.collectGarbage(0, 0);
    }
    _header = header;
    if (header != null) {
      final data = header!.parentData! as SliverMultiBoxAdaptorParentData;
      data.keepAlive = true;
      if (data.keptAlive || !header!.hasSize) {
        header!.layout(constraints.asBoxConstraints(), parentUsesSize: true);
      }
      final natural = data.keptAlive
          ? -header!.size.height
          : childScrollOffset(header!)! - constraints.scrollOffset;
      if (natural < pin) {
        var offset = math.min(
          pin,
          geometry!.scrollExtent -
              constraints.scrollOffset -
              header!.size.height,
        );
        if (section + 1 < _headerIndexes.length) {
          final next = _visibleOrCachedChild(_headerIndexes[section + 1]);
          if (next != null) {
            offset = math.min(
              offset,
              childScrollOffset(next)! -
                  constraints.scrollOffset -
                  header!.size.height,
            );
          }
        }
        _pinnedOffset = offset;
      }
    }
  }

  @override
  double childMainAxisPosition(RenderBox child) =>
      child == _header && _pinnedOffset != null
      ? _pinnedOffset!
      : super.childMainAxisPosition(child);

  @override
  double? childScrollOffset(RenderObject child) =>
      child == _header && _pinnedOffset != null
      ? constraints.scrollOffset + _pinnedOffset!
      : super.childScrollOffset(child);

  RenderBox? _directChild(RenderObject target) {
    var child = target;
    while (child.parent != this) {
      final parent = child.parent;
      if (parent == null) return null;
      child = parent;
    }
    return child is RenderBox ? child : null;
  }

  double _revealObstruction(RenderObject target) {
    final child = _directChild(target);
    if (child == null) return 0;
    final section = _sectionAt(indexOf(child));
    if (section < 0) return 0;
    final headerIndex = _headerIndexes[section];
    if (headerIndex == indexOf(child)) return 0;
    final header = _header;
    if (header != null && indexOf(header) == headerIndex) {
      return header.size.height;
    }
    return _visibleOrCachedChild(headerIndex)?.size.height ?? 0;
  }

  @override
  RevealedOffset getOffsetToReveal(
    RenderObject target,
    double alignment, {
    Rect? rect,
    Axis? axis,
  }) {
    final viewport = RenderAbstractViewport.of(parent);
    final revealed = viewport.getOffsetToReveal(
      target,
      alignment,
      rect: rect,
      axis: axis,
    );
    if (_directChild(target) == _header &&
        _pinnedOffset != null &&
        viewport is RenderViewportBase) {
      final correction = math.min(
        0.0,
        _pinnedOffset! - math.max(0.0, constraints.overlap),
      );
      final targetRect = MatrixUtils.transformRect(
        target.getTransformTo(viewport),
        rect ?? target.paintBounds,
      );
      return RevealedOffset(
        offset: viewport.offset.pixels + correction,
        rect: targetRect.translate(0, -correction),
      );
    }
    // Only rows in this list are obstructed. Advertising a sliver-wide
    // obstruction would also classify every row as pinned and affect later
    // slivers, so apply the header inset to this target's reveal instead.
    final inset = _revealObstruction(target) * (1 - alignment);
    return RevealedOffset(
      offset: revealed.offset - inset,
      rect: revealed.rect.translate(0, inset),
    );
  }

  @override
  void showOnScreen({
    RenderObject? descendant,
    Rect? rect,
    Duration duration = Duration.zero,
    Curve curve = Curves.ease,
  }) {
    final child = descendant == null ? null : _directChild(descendant);
    final inset = descendant == null ? 0.0 : _revealObstruction(descendant);
    if (child != null && inset > 0) {
      final targetRect = MatrixUtils.transformRect(
        descendant!.getTransformTo(child),
        rect ?? descendant.paintBounds,
      );
      super.showOnScreen(
        descendant: child,
        rect: Rect.fromLTRB(
          targetRect.left,
          targetRect.top - inset,
          targetRect.right,
          targetRect.bottom,
        ),
        duration: duration,
        curve: curve,
      );
      return;
    }
    super.showOnScreen(
      descendant: descendant,
      rect: rect,
      duration: duration,
      curve: curve,
    );
  }

  @override
  bool paintsChild(RenderBox child) =>
      (child == _header && _pinnedOffset != null) || super.paintsChild(child);

  @override
  void paint(PaintingContext context, Offset offset) {
    for (var child = firstChild; child != null; child = childAfter(child)) {
      if (child == _header && _pinnedOffset != null) continue;
      final y = childMainAxisPosition(child);
      if (y < constraints.remainingPaintExtent && y + child.size.height > 0) {
        context.paintChild(child, offset + Offset(0, y));
      }
    }
    final header = _header;
    final y = _pinnedOffset;
    if (header != null && y != null && y + header.size.height > 0) {
      context.paintChild(header, offset + Offset(0, y));
    }
  }

  @override
  bool hitTestChildren(
    SliverHitTestResult result, {
    required double mainAxisPosition,
    required double crossAxisPosition,
  }) {
    final header = _header;
    if (header != null &&
        _pinnedOffset != null &&
        hitTestBoxChild(
          BoxHitTestResult.wrap(result),
          header,
          mainAxisPosition: mainAxisPosition,
          crossAxisPosition: crossAxisPosition,
        )) {
      return true;
    }
    return super.hitTestChildren(
      result,
      mainAxisPosition: mainAxisPosition,
      crossAxisPosition: crossAxisPosition,
    );
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    super.visitChildrenForSemantics(visitor);
    final header = _header;
    if (header != null &&
        _pinnedOffset != null &&
        (header.parentData! as SliverMultiBoxAdaptorParentData).keptAlive) {
      visitor(header);
    }
  }
}
