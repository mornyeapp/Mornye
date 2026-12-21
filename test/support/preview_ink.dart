import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Where a settings drawing leaves its ink inside its box, in logical pixels.
class PreviewInk {
  const PreviewInk(this.box, this.ink);

  /// The drawing area of the preview row.
  final Size box;

  /// The smallest rectangle holding everything the drawing painted.
  final Rect ink;

  double get left => ink.left;
  double get right => box.width - ink.right;
  double get top => ink.top;
  double get bottom => box.height - ink.bottom;

  @override
  String toString() =>
      'box ${box.width.round()} x ${box.height.round()}, empty '
      'left ${left.toStringAsFixed(1)}, right ${right.toStringAsFixed(1)}, '
      'top ${top.toStringAsFixed(1)}, bottom ${bottom.toStringAsFixed(1)}';
}

/// Measures the settled drawing of the `SettingsPreviewRow` found by [row].
/// Pump until the drawing rests first. Text is measured in the test font
/// unless the test loads the app's fonts.
Future<PreviewInk> previewInk(WidgetTester tester, Finder row) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.descendant(of: row, matching: find.byType(RepaintBoundary)).first,
  );
  late final ui.Image image;
  late final List<int> rgba;
  await tester.runAsync(() async {
    image = await boundary.toImage(pixelRatio: 1);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    rgba = bytes!.buffer.asUint8List();
  });
  final width = image.width;
  final height = image.height;
  image.dispose();
  var left = width, top = height, right = -1, bottom = -1;
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      // The box itself paints nothing, so any alpha is the drawing.
      if (rgba[(y * width + x) * 4 + 3] <= 8) continue;
      if (x < left) left = x;
      if (x > right) right = x;
      if (y < top) top = y;
      if (y > bottom) bottom = y;
    }
  }
  expect(right, greaterThanOrEqualTo(0), reason: 'the drawing painted nothing');
  return PreviewInk(
    boundary.size,
    Rect.fromLTRB(left.toDouble(), top.toDouble(), right + 1.0, bottom + 1.0),
  );
}

/// Expects a drawing that sits in the middle of its box and fills it: the
/// same room left and right, the same above and below, and no band wider
/// than [maxEdge] left empty above or below it.
void expectPreviewFits(
  PreviewInk ink, {
  double tolerance = 4,
  double maxEdge = 10,
  String? reason,
}) {
  final where = reason == null ? '$ink' : '$reason: $ink';
  expect(
    (ink.left - ink.right).abs(),
    lessThanOrEqualTo(tolerance),
    reason: 'not centred left to right, $where',
  );
  expect(
    (ink.top - ink.bottom).abs(),
    lessThanOrEqualTo(tolerance),
    reason: 'not centred top to bottom, $where',
  );
  expect(
    ink.top,
    lessThanOrEqualTo(maxEdge),
    reason: 'the box is taller than its drawing, $where',
  );
  expect(
    ink.bottom,
    lessThanOrEqualTo(maxEdge),
    reason: 'the box is taller than its drawing, $where',
  );
}
