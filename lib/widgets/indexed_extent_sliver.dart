import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Geometry for a list whose row heights vary but are known before layout.
/// At a boundary [indexAt] includes the preceding row, like a varied sliver.
abstract interface class IndexedRowSizes {
  double get total;
  double? extent(int index);
  double start(int index);
  int indexAt(double offset);
}

/// Look up both ends of the viewport without walking the whole prefix
/// for every visible child. Each layout uses one snapshot of the sizes.
class IndexedExtentSliver extends SliverVariedExtentList {
  IndexedExtentSliver({super.key, required super.delegate, required this.sizes})
    : super(itemExtentBuilder: (index, _) => sizes.extent(index));

  final IndexedRowSizes sizes;

  @override
  RenderIndexedExtentSliver createRenderObject(BuildContext context) =>
      RenderIndexedExtentSliver(
        childManager: context as SliverMultiBoxAdaptorElement,
        itemExtentBuilder: itemExtentBuilder,
        sizes: sizes,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderIndexedExtentSliver renderObject,
  ) {
    renderObject.sizes = sizes;
    super.updateRenderObject(context, renderObject);
  }
}

class RenderIndexedExtentSliver extends RenderSliverVariedExtentList {
  RenderIndexedExtentSliver({
    required super.childManager,
    required super.itemExtentBuilder,
    required this.sizes,
  });

  IndexedRowSizes sizes;

  @override
  double indexToLayoutOffset(double itemExtent, int index) =>
      sizes.start(index);

  @override
  int getMinChildIndexForScrollOffset(double scrollOffset, double itemExtent) =>
      sizes.indexAt(scrollOffset);

  @override
  int getMaxChildIndexForScrollOffset(double scrollOffset, double itemExtent) =>
      sizes.indexAt(scrollOffset);

  @override
  double computeMaxScrollOffset(
    SliverConstraints constraints,
    double itemExtent,
  ) => sizes.total;

  @override
  double estimateMaxScrollOffset(
    SliverConstraints constraints, {
    int? firstIndex,
    int? lastIndex,
    double? leadingScrollOffset,
    double? trailingScrollOffset,
  }) => sizes.total;
}
