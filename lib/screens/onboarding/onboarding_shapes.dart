import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';

const int _points = 96;
const double _turn = math.pi * 2;

typedef _Outline = double Function(double angle);

/// A closed outline around a middle point, one unit wide on each side.
abstract interface class SoftOutline {
  /// Distances from the middle, clockwise from the top.
  List<double> get radii;

  Path get path;
}

/// The soft shapes of the first run. Each is a list of distances from its
/// middle, so any of them can turn into any other.
enum SoftShape implements SoftOutline {
  circle,
  square,
  roundSquare,
  diamond,
  triangle,
  pentagon,
  hexagon,
  pill,
  arch,
  cookie4,
  cookie6,
  cookie7,
  cookie9,
  cookie12,
  clover,
  flower,
  puff,
  burst,
  sun,
  star,
  heart;

  static final _radii = <SoftShape, List<double>>{};
  static final _paths = <SoftShape, Path>{};

  @override
  List<double> get radii => _radii[this] ??= _measure();

  @override
  Path get path => _paths[this] ??= softPath(radii);

  List<double> _measure() {
    final (outline, size) = switch (this) {
      circle => ((_) => 1.0, .94),
      square => (_regular(4, 9, -_turn / 8), 1.12),
      roundSquare => (_regular(4, 16, -_turn / 8), 1.0),
      diamond => (_regular(4, 11), 1.1),
      triangle => (_regular(3, 9), 1.16),
      pentagon => (_regular(5, 13), 1.02),
      hexagon => (_regular(6, 16), 1.0),
      pill => (
        _cut(const [
          (0, .5),
          (_turn / 2, .5),
          (_turn / 4, 1),
          (-_turn / 4, 1),
        ], 6),
        1.06,
      ),
      arch => (
        _cut(
          const [(_turn / 2, .8), (_turn / 4, .72), (-_turn / 4, .72)],
          14,
          circle: 1,
        ),
        1.02,
      ),
      cookie4 => (_cookie(4, .11), 1.0),
      cookie6 => (_cookie(6, .09), 1.0),
      cookie7 => (_cookie(7, .085), 1.0),
      cookie9 => (_cookie(9, .08), 1.0),
      cookie12 => (_cookie(12, .055), 1.0),
      clover => (_ring(4, .5, .5, start: _turn / 8), 1.04),
      flower => (_ring(8, .68, .33, middle: .72), 1.0),
      puff => (_ring(6, .56, .44, middle: .6), 1.02),
      burst => (_spikes(12, .17), 1.06),
      sun => (_spikes(8, .13), 1.04),
      star => (_spikes(5, .24), 1.1),
      heart => (_heart(), 1.02),
    };
    final measured = [
      for (var i = 0; i < _points; i++) outline(i / _points * _turn),
    ];
    final widest = measured.reduce(math.max);
    return [for (final radius in measured) radius / widest * size];
  }

  static num _power(double base, num exponent) => math.pow(base, exponent);

  /// Straight sides at a distance along an angle, their corners rounded.
  static _Outline _cut(
    List<(double, double)> sides,
    double sharpness, {
    double? circle,
  }) => (angle) {
    var sum = circle == null ? 0.0 : _power(circle, -sharpness).toDouble();
    for (final (at, distance) in sides) {
      final toward = math.cos(angle - at);
      if (toward > 0) sum += _power(toward / distance, sharpness);
    }
    return _power(sum, -1 / sharpness).toDouble();
  };

  static _Outline _regular(int sides, double sharpness, [double start = 0]) =>
      _cut([
        for (var i = 0; i < sides; i++) (start + (i + .5) * _turn / sides, 1),
      ], sharpness);

  /// Circles set in a ring and melted together.
  static _Outline _ring(
    int count,
    double distance,
    double radius, {
    double? middle,
    double start = 0,
  }) {
    final circles = [
      for (var i = 0; i < count; i++)
        (start + i * _turn / count, distance, radius),
      if (middle != null) (0.0, 0.0, middle),
    ];
    return (angle) {
      var sum = 0.0;
      for (final (at, away, size) in circles) {
        final side = away * math.sin(angle - at);
        final inside = size * size - side * side;
        if (inside <= 0) continue;
        final reach = away * math.cos(angle - at) + math.sqrt(inside);
        if (reach > 0) sum += _power(reach, 14);
      }
      return _power(sum, 1 / 14).toDouble();
    };
  }

  static _Outline _cookie(int waves, double depth) =>
      (angle) => 1 - depth + depth * math.cos(waves * angle);

  static _Outline _spikes(int count, double depth) =>
      (angle) =>
          1 -
          depth +
          depth * math.asin(math.sin(count * angle + _turn / 4) * .955) / 1.27;

  static _Outline _heart() {
    final outline = [
      for (var i = 0; i < 720; i++)
        () {
          final t = i / 720 * _turn;
          final x = 16 * _power(math.sin(t), 3).toDouble();
          final y =
              -(13 * math.cos(t) -
                  5 * math.cos(2 * t) -
                  2 * math.cos(3 * t) -
                  math.cos(4 * t)) -
              1;
          return (
            (math.atan2(x, -y) + _turn) % _turn,
            math.sqrt(x * x + y * y),
          );
        }(),
    ];
    return (angle) {
      var nearest = 9.0;
      var radius = 0.0;
      for (final (at, distance) in outline) {
        final gap = ((at - angle + _turn * 1.5) % _turn - _turn / 2).abs();
        if (gap < nearest - 1e-6) {
          nearest = gap;
          radius = distance;
        }
      }
      return radius;
    };
  }
}

/// The directions of an outline's points, by how many it has.
final _rings = <int, List<Offset>>{};

/// The outline through the middles of its points, so it has no corners.
Path softPath(List<double> radii) {
  final count = radii.length;
  if (count == 0) return Path();
  final ring = _rings[count] ??= [
    for (var i = 0; i < count; i++)
      Offset(math.sin(i / count * _turn), -math.cos(i / count * _turn)),
  ];
  final path = Path();
  // Carry the previous control point along the outline. The last one
  // determines both the initial move and the closing curve.
  final last = count - 1;
  final radius = radii[last];
  final lastX = ring[last].dx * radius;
  final lastY = ring[last].dy * radius;
  var x = lastX;
  var y = lastY;
  late double startX;
  late double startY;
  for (var i = 0; i < count; i++) {
    final r = i == last ? radius : radii[i];
    final nextX = ring[i].dx * r;
    final nextY = ring[i].dy * r;
    final middleX = (x + nextX) / 2;
    final middleY = (y + nextY) / 2;
    if (i == 0) {
      startX = middleX;
      startY = middleY;
      path.moveTo(startX, startY);
    } else {
      path.quadraticBezierTo(x, y, middleX, middleY);
    }
    x = nextX;
    y = nextY;
  }
  path.quadraticBezierTo(lastX, lastY, startX, startY);
  return path..close();
}

/// [radii] of any other source as an outline.
class SoftRadii implements SoftOutline {
  SoftRadii(this.radii);

  @override
  final List<double> radii;

  @override
  late final Path path = softPath(radii);
}

/// Puts a unit [path] at a place on the screen.
Path placePath(
  Path path,
  double x,
  double y,
  double radius, [
  double turn = 0,
]) => path.transform(_placement(x, y, radius, turn));

/// Adds a contour directly. Composed entrances can contain many contours
/// and need no temporary transformed Path for each one.
void addPlacedPath(
  Path group,
  Path contour,
  double x,
  double y,
  double radius,
  double turn,
) => group.addPath(
  contour,
  Offset.zero,
  matrix4: _placement(x, y, radius, turn),
);

Float64List _placement(double x, double y, double radius, double turn) {
  final cos = math.cos(turn) * radius;
  final sin = math.sin(turn) * radius;
  return Float64List(16)
    ..[0] = cos
    ..[1] = sin
    ..[4] = -sin
    ..[5] = cos
    ..[10] = 1
    ..[12] = x
    ..[13] = y
    ..[15] = 1;
}

/// A shape on its way to another one, on a spring.
class ShapeMorph implements SoftOutline {
  ShapeMorph(SoftShape shape, {double stiffness = 210, double damping = .6})
    : _shape = shape,
      _from = shape.radii,
      _spring = StageSpring(1, stiffness: stiffness, damping: damping);

  SoftShape _shape;
  List<double> _from;
  final StageSpring _spring;
  Path? _path;

  SoftShape get shape => _shape;

  bool get isResting => _spring.value == 1 && _spring.velocity == 0;

  void to(SoftShape shape) {
    if (shape == _shape) return;
    _from = radii;
    _shape = shape;
    _path = null;
    _spring
      ..value = 0
      ..target = 1
      ..velocity = 0;
  }

  void step(double seconds) {
    if (isResting) return;
    _spring.step(seconds);
    _path = null;
  }

  @override
  List<double> get radii {
    if (isResting) return _shape.radii;
    final to = _shape.radii;
    final along = _spring.value;
    return [
      for (var i = 0; i < _points; i++) _from[i] + (to[i] - _from[i]) * along,
    ];
  }

  @override
  Path get path => isResting ? _shape.path : _path ??= softPath(radii);
}

/// Clips to a [SoftShape] at any size.
class SoftShapeClipper extends CustomClipper<Path> {
  const SoftShapeClipper(this.shape);

  final SoftShape shape;

  @override
  Path getClip(Size size) => placePath(
    shape.path,
    size.width / 2,
    size.height / 2,
    size.shortestSide / 2,
  );

  @override
  bool shouldReclip(SoftShapeClipper oldClipper) => oldClipper.shape != shape;
}
