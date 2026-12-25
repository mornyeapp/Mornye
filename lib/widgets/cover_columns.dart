import 'dart:math' as math;

import 'package:flutter/rendering.dart';

/// How the Library sets its covers at one of [coverColumnSteps].
typedef CoverColumnsLook = ({
  double gap,
  double margin,
  double radius,

  /// Whether each cover is named under it.
  bool named,

  /// Whether that name takes the larger of the two text sizes.
  bool large,

  /// About how wide a cover is on a wide page, null where the step is the
  /// number of columns itself.
  double? side,
});

/// The steps the covers change size in, from the largest to the smallest.
/// Each is a number of columns on a phone and a size on wider pages.
const coverColumnSteps = [2, 3, 4, 6];

CoverColumnsLook coverColumnsLook(int columns, {bool wide = false}) {
  CoverColumnsLook look(
    double gap,
    double radius, {
    double margin = 16,
    bool named = true,
    bool large = false,
    double? side,
  }) => (
    gap: gap,
    margin: margin,
    radius: radius,
    named: named,
    large: large,
    side: side,
  );
  if (wide) {
    return switch (columns) {
      <= 2 => look(18, 26, large: true, side: 230),
      3 => look(16, 20, large: true, side: 164),
      4 => look(14, 15, side: 118),
      _ => look(6, 11, named: false, side: 82),
    };
  }
  return switch (columns) {
    <= 2 => look(12, 24, large: true),
    3 => look(10, 18),
    4 => look(7, 13, margin: 14, named: false),
    _ => look(4, 9, margin: 8, named: false),
  };
}

/// The nearest of [coverColumnSteps] to a stored [columns].
int coverColumnStep(int columns) => coverColumnSteps.reduce(
  (best, step) => (step - columns).abs() < (best - columns).abs() ? step : best,
);

/// Square covers in even columns, each with [caption] under it: [columns]
/// of them on a page [across] wide, and as many more as keep that size on a
/// wider one.
class CoverColumnsDelegate extends SliverGridDelegate {
  const CoverColumnsDelegate({
    required this.columns,
    required this.across,
    required this.gap,
    this.rowGap,
    this.caption = 0,
    this.headroom = 0,
    this.height,
  });

  /// Covers about [side] wide, however wide the page is.
  const CoverColumnsDelegate.sized({
    required double side,
    required this.gap,
    this.rowGap,
    this.caption = 0,
    this.headroom = 0,
    this.height,
  }) : columns = 1,
       across = side;

  final int columns;
  final double across;
  final double gap;

  /// Between rows, where it is not [gap].
  final double? rowGap;
  final double caption;

  /// The room over each cover, as a share of its side.
  final double headroom;

  /// Every cell's height, in place of a square and its [caption].
  final double? height;

  double _height(double side) => height ?? side * (1 + headroom) + caption;

  /// How many covers a row [width] wide holds, how wide each is and how far
  /// apart two rows start.
  ({int count, double side, double stride}) measure(double width) {
    final count = across <= 0
        ? columns
        : math.max(columns, (columns * (width + gap) / (across + gap)).round());
    final side = math.max(0.0, (width - gap * (count - 1)) / count);
    return (
      count: count,
      side: side,
      stride: _height(side) + (rowGap ?? gap),
    );
  }

  @override
  SliverGridRegularTileLayout getLayout(SliverConstraints constraints) {
    final cells = measure(constraints.crossAxisExtent);
    return SliverGridRegularTileLayout(
      crossAxisCount: cells.count,
      mainAxisStride: cells.stride,
      crossAxisStride: cells.side + gap,
      childMainAxisExtent: _height(cells.side),
      childCrossAxisExtent: cells.side,
      reverseCrossAxis: axisDirectionIsReversed(constraints.crossAxisDirection),
    );
  }

  @override
  bool shouldRelayout(CoverColumnsDelegate oldDelegate) =>
      oldDelegate.columns != columns ||
      oldDelegate.across != across ||
      oldDelegate.gap != gap ||
      oldDelegate.rowGap != rowGap ||
      oldDelegate.caption != caption ||
      oldDelegate.headroom != headroom ||
      oldDelegate.height != height;
}
