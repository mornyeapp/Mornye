import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';

const int _count = 360;
const double _fullTurn = math.pi * 2;

final List<Offset> _ring = [
  for (var i = 0; i < _count; i++)
    Offset(math.sin(i / _count * _fullTurn), -math.cos(i / _count * _fullTurn)),
];

/// A square picture's outline on its way to a soft shape, with room cut out
/// for the button in its corner.
///
/// [half] is half the picture's side, [top] and [bottom] the corner radii of
/// its upper and lower edge. [melt] goes from the square at 0 to [shape] at
/// 1, which is turned by [turn]. [bite] is a circle around the button, whose
/// edges the outline rounds. Before it melts, points within [tolerance] of a
/// straight line, as those along an edge, are left out.
Path heroOutline({
  required Offset center,
  required double half,
  double top = 0,
  double bottom = 0,
  double melt = 0,
  List<double> shape = const [],
  double turn = 0,
  Offset biteCenter = Offset.zero,
  double biteRadius = 0,
  double tolerance = 0.002,
}) {
  final topRadius = math.max(0.0, math.min(top, half));
  final bottomRadius = math.max(0.0, math.min(bottom, half));
  // A square at rest needs neither the ring of samples nor a polygon clip.
  if (melt <= 0 && biteRadius <= 1) {
    final bounds = Rect.fromCircle(center: center, radius: half);
    final upper = Radius.circular(topRadius);
    final lower = Radius.circular(bottomRadius);
    return Path()..addRRect(
      RRect.fromRectAndCorners(
        bounds,
        topLeft: upper,
        topRight: upper,
        bottomLeft: lower,
        bottomRight: lower,
      ),
    );
  }
  final radii = List<double>.filled(_count, 0);
  final shift = shape.isEmpty
      ? 0.0
      : (-turn / _fullTurn * shape.length) % shape.length;
  for (var i = 0; i < _count; i++) {
    var radius = 0.0;
    if (melt < 1) {
      radius = _squareRadius(
        _ring[i],
        half,
        _ring[i].dy < 0 ? topRadius : bottomRadius,
      );
    }
    if (melt > 0 && shape.isNotEmpty) {
      // The turn is already wrapped, so this crosses the end at most once.
      var at = i / _count * shape.length + shift;
      if (at >= shape.length) at -= shape.length;
      final from = at.floor();
      final to = from + 1 == shape.length ? 0 : from + 1;
      final soft = mix(shape[from], shape[to], at - from) * half;
      radius = melt >= 1 ? soft : mix(radius, soft, melt);
    }
    radii[i] = radius;
  }
  if (biteRadius > 1) _bite(radii, biteCenter - center, biteRadius);
  return Path()..addPolygon([
    if (melt > 0 || tolerance <= 0)
      for (var i = 0; i < _count; i++) center + _ring[i] * radii[i]
    else
      for (final point in outlineCorners(radii, tolerance)) center + point,
  ], true);
}

/// The points of a ring reaching out by [radii] whose lines pass all the
/// others within [tolerance].
@visibleForTesting
List<Offset> outlineCorners(List<double> radii, double tolerance) {
  var from = _ring[0] * radii[0];
  final corners = [from];
  var last = from;
  // The directions out of the last corner that pass every point since.
  var low = Offset.zero;
  var high = Offset.zero;
  var open = false;
  for (var i = 1; i < _count; i++) {
    final point = _ring[i] * radii[i];
    var way = point - from;
    if (open && (_cross(low, way) < 0 || _cross(way, high) < 0)) {
      corners.add(from = last);
      way = point - from;
      open = false;
    }
    last = point;
    final length = way.distance;
    if (length == 0) continue;
    final aside = Offset(-way.dy, way.dx) * (tolerance / length);
    final right = way - aside;
    final left = way + aside;
    if (!open || _cross(low, right) > 0) low = right;
    if (!open || _cross(left, high) > 0) high = left;
    open = true;
  }
  return corners..add(last);
}

double _cross(Offset a, Offset b) => a.dx * b.dy - a.dy * b.dx;

/// How far a rounded square reaches along [toward].
double _squareRadius(Offset toward, double half, double corner) {
  final ax = toward.dx.abs();
  final ay = toward.dy.abs();
  final edge = half / math.max(ax, ay);
  final flat = half - corner;
  if (corner <= 0 || ax * edge <= flat || ay * edge <= flat) return edge;
  final along = flat * (ax + ay);
  return along +
      math.sqrt(math.max(0, along * along - 2 * flat * flat + corner * corner));
}

void _bite(List<double> radii, Offset at, double size) {
  final away = at.distanceSquared;
  final cut = List<double>.filled(_count, 0);
  var first = _count;
  var last = -1;
  for (var i = 0; i < _count; i++) {
    final along = at.dx * _ring[i].dx + at.dy * _ring[i].dy;
    final side = away - along * along;
    if (along <= 0 || side >= size * size) continue;
    final reach = math.max(0.0, along - math.sqrt(size * size - side));
    if (reach >= radii[i]) continue;
    cut[i] = radii[i] - reach;
    if (first == _count) first = i;
    last = i;
  }
  if (last < 0) return;
  // Only the cut and its neighbours change. A cut near the top can wrap
  // around the start of the ring.
  const span = 5;
  const weight = (span + 1) * (span + 1);
  final wraps = first < span || last + span >= _count;
  final end = wraps ? _count : last + span + 1;
  for (var i = wraps ? 0 : first - span; i < end; i++) {
    var sum = 0.0;
    for (var j = -span; j <= span; j++) {
      final part = span + 1 - j.abs();
      sum += cut[(i + j + _count) % _count] * part;
    }
    radii[i] -= sum / weight;
  }
}
