import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart' show mix;
import 'package:mornye/screens/onboarding/onboarding_shapes.dart'
    show SoftShape;

/// Where a picture of the stage stands, measured from the stage's leading
/// edge. [front] is 1 for the large picture, and between while it turns.
typedef StagePlace = ({double start, double width, double front});

/// How the stage divides its width: one large picture and the next ones in
/// their order as strips, smaller the farther they are from it.
@immutable
class StageForm {
  const StageForm._({
    required this.height,
    required this.strips,
    required this.over,
    required this.playRadius,
  });

  factory StageForm.of(double width, {double textScale = 1}) {
    final grown = textScale.clamp(1.0, maxTextScale) - 1;
    final over = width < _besideMinWidth;
    final strips = width < 340
        ? const [48.0]
        : width < 560
        ? const [64.0]
        : over
        ? const [96.0, 64.0]
        : width < 900
        ? const [104.0, 68.0, 48.0]
        : width < 1100
        ? const [136.0, 96.0, 68.0, 50.0]
        : [
            for (final strip in const [176.0, 124.0, 90.0, 68.0, 52.0])
              strip * (width / 1128).clamp(1.0, 1.4),
          ];
    return StageForm._(
      height: 256 + grown * (over ? 60 : 110),
      strips: strips,
      over: over,
      playRadius: over ? 44 : 46,
    );
  }

  /// Tall pictures, one of them nearly as wide as a phone, on a page seen
  /// [viewHeight] high.
  factory StageForm.poster(
    double width, {
    double textScale = 1,
    double viewHeight = double.infinity,
  }) {
    final grown = textScale.clamp(1.0, maxTextScale) - 1;
    final strips = width < 560
        ? const [44.0]
        : width < 700
        ? const [128.0, 56.0]
        : width < 900
        ? const [200.0, 72.0]
        : [width * 0.4 - 88, 72.0];
    final front = strips.fold(width, (rest, strip) => rest - strip - gap);
    final height =
        math.min(
          width < 560
              ? front + 84
              : width < 900
              ? 428.0
              : 396.0,
          math.max(260.0, viewHeight * 0.72),
        ) +
        grown * 70;
    return StageForm._(
      height: height,
      strips: strips,
      over: front < height * 1.3,
      playRadius: width < 560 ? 38 : 42,
    );
  }

  /// The words beside the picture need this much; under it they lie over it.
  static const _besideMinWidth = 740.0;

  static const gap = 8.0;
  static const corner = 30.0;

  /// How much wider a strip gets under the pointer.
  static const reach = 30.0;

  /// The largest text the pictures make room for.
  static const maxTextScale = 1.6;

  final double height;
  final List<double> strips;

  /// The words lie over the picture rather than beside it.
  final bool over;

  /// Half the size of the one button.
  final double playRadius;

  /// The middle of Play, from the large picture's trailing edge and from the
  /// stage's top.
  double get playInset => playRadius * 0.84;
  double get playTop => height - playRadius * 0.8;

  /// The width of the large picture among [count] in all.
  double frontWidth(double width, int count) {
    final shown = math.min(strips.length, count - 1);
    var front = width - gap * shown;
    for (var i = 0; i < shown; i++) {
      front -= strips[i];
    }
    return front;
  }

  /// The first and the last picture seen while [front] is the large one.
  (int, int) window(int front, int count) {
    final shown = math.min(strips.length + 1, count);
    final first = math.min(front, count - shown);
    return (first, first + shown - 1);
  }

  /// Nearest strips come first, and the next picture wins a tie. Count
  /// the strips ahead of [i] on each side instead of sorting on every drag.
  double _strip(int i, int front, int first, int last) {
    final nearer = (i - front).abs() - 1;
    final across = i > front
        ? math.min(nearer, front - first)
        : math.min(nearer + 1, last - front);
    return strips[nearer + across];
  }

  List<StagePlace> _at(int front, int count, double width, int hovered) {
    final (first, last) = window(front, count);
    var giving = 0.0;
    if (hovered >= first && hovered <= last && hovered != front) {
      // The strips beside it give the room, so the large picture and Play
      // stay where they are.
      for (var i = first; i <= last; i++) {
        if (i == front || i == hovered || (i > front) != (hovered > front)) {
          continue;
        }
        giving += _strip(i, front, first, last);
      }
    }
    final places = List<StagePlace>.filled(count, (
      start: -gap,
      width: 0,
      front: 0,
    ));
    var start = 0.0;
    for (var i = first; i <= last; i++) {
      var span = i == front
          ? frontWidth(width, count)
          : _strip(i, front, first, last);
      if (giving > 0 && i != front && (i > front) == (hovered > front)) {
        span = i == hovered ? span + reach : span * (1 - reach / giving);
      }
      places[i] = (start: start, width: span, front: i == front ? 1 : 0);
      start += span + gap;
    }
    if (last + 1 < count) {
      places.fillRange(last + 1, count, (
        start: width + gap,
        width: 0,
        front: 0,
      ));
    }
    return places;
  }

  /// Every picture's place while [along] is in front: a whole number at
  /// rest, and between two while a finger turns them.
  List<StagePlace> places(
    double along,
    int count,
    double width, {
    int hovered = -1,
  }) {
    if (count == 0) return const [];
    final from = along.floor().clamp(0, count - 1);
    final to = math.min(from + 1, count - 1);
    final share = along - from;
    final here = _at(from, count, width, hovered);
    if (share < 0.001 || from == to) return here;
    final next = _at(to, count, width, hovered);
    for (var i = 0; i < count; i++) {
      if (here[i] == next[i]) continue;
      here[i] = (
        start: mix(here[i].start, next[i].start, share),
        width: mix(here[i].width, next[i].width, share),
        front: mix(here[i].front, next[i].front, share),
      );
    }
    return here;
  }

  /// The trailing edge of the large picture while [along] is in front.
  double frontEnd(double along, int count, double width) {
    double end(int front) {
      final (first, last) = window(front, count);
      var edge = width;
      // Only strips after the front move Play in from the trailing edge.
      for (var i = front + 1; i <= last; i++) {
        edge -= gap + _strip(i, front, first, last);
      }
      return edge;
    }

    final from = along.floor().clamp(0, count - 1);
    if (from == along) return end(from);
    final to = math.min(from + 1, count - 1);
    return mix(end(from), end(to), along - from);
  }
}

/// Where the covers of a picture's songs stand, as parts of its size: the
/// middle, the radius and the shape.
const stagePieces = <({double x, double y, double radius, SoftShape shape})>[
  (x: 0.37, y: 0.37, radius: 0.3, shape: SoftShape.cookie9),
  (x: 0.81, y: 0.17, radius: 0.145, shape: SoftShape.clover),
  (x: 0.83, y: 0.5, radius: 0.125, shape: SoftShape.cookie4),
  (x: 0.13, y: 0.8, radius: 0.1, shape: SoftShape.cookie6),
  (x: 0.52, y: 0.77, radius: 0.12, shape: SoftShape.clover),
];

/// A picture's outline: [rect] with round corners, its bottom right one
/// making room for a button at [notch].
Path stageOutline(Rect rect, double corner, Offset notch, double notchRadius) {
  final round = math.min(corner, math.min(rect.width, rect.height) / 2);
  final radius = Radius.circular(round);
  final path = Path()
    ..moveTo(rect.left + round, rect.top)
    ..lineTo(rect.right - round, rect.top)
    ..arcToPoint(Offset(rect.right, rect.top + round), radius: radius);
  final dx = rect.right - notch.dx;
  final dy = rect.bottom - notch.dy;
  final size = notchRadius;
  if (size > 6 && dx.abs() < size && dy.abs() < size) {
    final top = notch.dy - math.sqrt(size * size - dx * dx);
    final side = notch.dx - math.sqrt(size * size - dy * dy);
    final ease = math.min(20.0, size * 0.4);
    final from = math.atan2(top - notch.dy, dx);
    final to = math.atan2(dy, side - notch.dx);
    final slip = ease / size * 1.1;
    final start = from - slip;
    path
      ..lineTo(rect.right, math.max(rect.top + round, top - ease))
      ..quadraticBezierTo(
        rect.right,
        top,
        notch.dx + size * math.cos(start),
        notch.dy + size * math.sin(start),
      )
      ..arcTo(
        Rect.fromCircle(center: notch, radius: size),
        start,
        to + slip - (to > 0 ? 2 * math.pi : 0) - start,
        false,
      )
      ..quadraticBezierTo(
        side,
        rect.bottom,
        math.max(rect.left + round, side - ease),
        rect.bottom,
      );
  } else {
    path
      ..lineTo(rect.right, rect.bottom - round)
      ..arcToPoint(Offset(rect.right - round, rect.bottom), radius: radius);
  }
  return path
    ..lineTo(rect.left + round, rect.bottom)
    ..arcToPoint(Offset(rect.left, rect.bottom - round), radius: radius)
    ..lineTo(rect.left, rect.top + round)
    ..arcToPoint(Offset(rect.left + round, rect.top), radius: radius)
    ..close();
}
