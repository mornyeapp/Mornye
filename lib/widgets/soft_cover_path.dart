import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';

/// From the middle of a box [halfWidth] and [halfHeight] to its edge, whose
/// corners are rounded by [corner], [angle] clockwise from the top.
double roundedBoxRadius(
  double angle,
  double halfWidth,
  double halfHeight,
  double corner,
) {
  final x = math.sin(angle).abs();
  final y = math.cos(angle).abs();
  final round = corner.clamp(0.0, math.min(halfWidth, halfHeight));
  final edge = math.min(
    x < 1e-6 ? double.infinity : halfWidth / x,
    y < 1e-6 ? double.infinity : halfHeight / y,
  );
  final cx = halfWidth - round;
  final cy = halfHeight - round;
  if (x * edge <= cx || y * edge <= cy) return edge;
  final along = x * cx + y * cy;
  final inside = along * along - (cx * cx + cy * cy - round * round);
  return along + math.sqrt(math.max(0, inside));
}

/// The outline of a square cover [side] wide at the origin, on its way from
/// a box with rounded corners to [outline]: 0 is the box, 1 the outline.
Path softCoverPath(
  double side,
  double corner,
  SoftOutline outline,
  double shape,
) {
  final half = side / 2;
  // The complete outline already has a path at unit size.
  if (shape >= 1) return placePath(outline.path, half, half, half);
  final radii = outline.radii;
  final count = radii.length;
  final points = [
    for (var i = 0; i < count; i++)
      roundedBoxRadius(i / count * math.pi * 2, half, half, corner) *
              (1 - shape) +
          radii[i] * half * shape,
  ];
  return softPath(points).shift(Offset(half, half));
}
