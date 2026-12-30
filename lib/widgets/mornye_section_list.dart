import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// Fixed height rows with a sparse set of headings. A jump only searches
/// the headings, even when several thousand rows separate two letters.
@immutable
class MornyeSectionLayout {
  const MornyeSectionLayout({
    required this.starts,
    required this.rows,
    required this.row,
    required this.header,
    this.lastHeader,
  });

  /// First row in each section, excluding headings. The first rows can
  /// also stand on their own before the first heading.
  final List<int> starts;
  final int rows;
  final double row;
  final double header;

  /// A ranked list of artists has just a gap after the favorites.
  final double? lastHeader;

  int get count => rows + starts.length;
  double get extent => rows * row + _headersBefore(starts.length);

  double _height(int section) =>
      section == starts.length - 1 ? lastHeader ?? header : header;

  double _headersBefore(int letters) =>
      letters == 0 ? 0 : (letters - 1) * header + _height(letters - 1);

  int _preceding(bool Function(int section) before) {
    var low = 0;
    var high = starts.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      before(middle) ? low = middle + 1 : high = middle;
    }
    return low;
  }

  /// Which heading or row occupies child [index].
  ({int? letter, int row}) at(int index) {
    final letters = _preceding((i) => starts[i] + i < index);
    return letters < starts.length && starts[letters] + letters == index
        ? (letter: letters, row: starts[letters])
        : (letter: null, row: index - letters);
  }

  double offsetOf(int index) {
    final letters = _preceding((i) => starts[i] + i < index);
    return _headersBefore(letters) + (index - letters) * row;
  }

  double offsetOfLetter(int letter) => starts[letter] * row + letter * header;

  int indexAt(double offset) {
    final letters = _preceding((i) => offsetOfLetter(i) <= offset);
    if (letters == 0) return (offset / row).floor();
    final letter = letters - 1;
    final inside = offset - offsetOfLetter(letter) - _height(letter);
    final first = starts[letter] + letter;
    return inside < 0 ? first : first + 1 + (inside / row).floor();
  }

  @override
  bool operator ==(Object other) =>
      other is MornyeSectionLayout &&
      other.rows == rows &&
      other.row == row &&
      other.header == header &&
      other.lastHeader == lastHeader &&
      listEquals(other.starts, starts);

  @override
  int get hashCode => Object.hash(rows, row, header, lastHeader, starts.length);
}

class SliverMornyeSections extends SliverMultiBoxAdaptorWidget {
  const SliverMornyeSections({
    super.key,
    required super.delegate,
    required this.layout,
  });

  final MornyeSectionLayout layout;

  @override
  RenderSliverMultiBoxAdaptor createRenderObject(BuildContext context) =>
      _RenderSections(
        childManager: context as SliverMultiBoxAdaptorElement,
        layout: layout,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderSliverMultiBoxAdaptor renderObject,
  ) => (renderObject as _RenderSections).places = layout;
}

class _RenderSections extends RenderSliverFixedExtentBoxAdaptor {
  _RenderSections({
    required super.childManager,
    required MornyeSectionLayout layout,
  }) : _layout = layout;

  MornyeSectionLayout _layout;
  set places(MornyeSectionLayout value) {
    if (_layout == value) return;
    _layout = value;
    markNeedsLayout();
  }

  @override
  double? get itemExtent => null;

  @override
  ItemExtentBuilder get itemExtentBuilder => (index, _) {
    if (index >= _layout.count) return null;
    final letter = _layout.at(index).letter;
    return letter == null ? _layout.row : _layout._height(letter);
  };

  @override
  double indexToLayoutOffset(double itemExtent, int index) =>
      _layout.offsetOf(index);

  @override
  int getMinChildIndexForScrollOffset(double scrollOffset, double itemExtent) =>
      math.min(_layout.indexAt(scrollOffset), math.max(0, _layout.count - 1));

  @override
  int getMaxChildIndexForScrollOffset(double scrollOffset, double itemExtent) =>
      math.min(_layout.indexAt(scrollOffset), math.max(0, _layout.count - 1));

  @override
  double computeMaxScrollOffset(
    SliverConstraints constraints,
    double itemExtent,
  ) => _layout.extent;

  @override
  double estimateMaxScrollOffset(
    SliverConstraints constraints, {
    int? firstIndex,
    int? lastIndex,
    double? leadingScrollOffset,
    double? trailingScrollOffset,
  }) => _layout.extent;
}
