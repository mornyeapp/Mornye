import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/onboarding/stage_step.dart';

class _Radii extends ListBase<double> {
  _Radii(this.values);

  final List<double> values;
  int reads = 0;

  @override
  int get length => values.length;

  @override
  set length(int value) => throw UnsupportedError('read only');

  @override
  double operator [](int index) {
    reads++;
    return values[index];
  }

  @override
  void operator []=(int index, double value) =>
      throw UnsupportedError('read only');
}

void main() {
  test('a changing outline reads each radius just once', () {
    final radii = _Radii(SoftShape.cookie9.radii);
    final path = softPath(radii);
    expect(path.contains(Offset.zero), isTrue);
    expect(radii.reads, radii.length);
  });

  test('an outline joins the same midpoints clockwise and closes the seam', () {
    for (final values in [
      [1.0, 1.5, .4, 2.0, .2],
      SoftShape.heart.radii,
      SoftShape.flower.radii,
    ]) {
      final points = [
        for (final (i, radius) in values.indexed)
          Offset(
            math.sin(i / values.length * (2 * math.pi)) * radius,
            -math.cos(i / values.length * (2 * math.pi)) * radius,
          ),
      ];
      final start = (points.first + points.last) / 2;
      final expected = Path()..moveTo(start.dx, start.dy);
      for (final (i, point) in points.indexed) {
        final end = (point + points[(i + 1) % points.length]) / 2;
        expected.quadraticBezierTo(point.dx, point.dy, end.dx, end.dy);
      }
      expected.close();
      final actual = softPath(values);
      expect(actual.computeMetrics().single.isClosed, isTrue);
      expect(actual.getBounds(), expected.getBounds());
      expect(
        Path.combine(PathOperation.xor, expected, actual).computeMetrics(),
        isEmpty,
      );
    }
  });

  test('the entrance places each outline like the matching single shape', () {
    for (final shape in SoftShape.values) {
      final group = Path();
      StageStep.grow(group, shape, 134, 89, 57.5, .22);
      StageStep.grow(group, shape, 340, 172, 31);
      final separate = Path()
        ..addPath(placePath(shape.path, 134, 89, 57.5, .22), Offset.zero)
        ..addPath(placePath(shape.path, 340, 172, 31), Offset.zero);
      expect(group.getBounds(), separate.getBounds(), reason: shape.name);
      expect(group.computeMetrics().length, 2);
      expect(
        Path.combine(PathOperation.xor, separate, group).computeMetrics(),
        isEmpty,
        reason: shape.name,
      );
    }
  });
}
