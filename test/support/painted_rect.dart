import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// The part of [finder]'s widget left on screen by every clip above it, in
/// global coordinates; empty when a clip hides it.
Rect paintedRect(WidgetTester tester, Finder finder) {
  RenderObject child = tester.renderObject(finder);
  var rect = MatrixUtils.transformRect(
    child.getTransformTo(null),
    child.paintBounds,
  );
  for (var parent = child.parent; parent != null; parent = parent.parent) {
    final clip = parent.describeApproximatePaintClip(child);
    if (clip != null) {
      rect = rect.intersect(
        MatrixUtils.transformRect(parent.getTransformTo(null), clip),
      );
    }
    child = parent;
  }
  return rect.width > 0 && rect.height > 0 ? rect : Rect.zero;
}
