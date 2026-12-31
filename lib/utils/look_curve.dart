import 'dart:math' as math;
import 'dart:ui' show Offset, Rect, Size;

import 'package:flutter/foundation.dart';
import 'package:mornye/models/player_look.dart';

/// Whether the timeline of [look] runs around the cover. The panel and the
/// queue have a small cover, and words have no edge to follow.
bool lookCurves(PlayerLook look, LookPage page) =>
    look.path != LookPath.line &&
    lookMayCurve(look) &&
    page.parts.contains(LookPart.cover) &&
    page.parts.contains(LookPart.timeline);

/// Whether the timeline of [look] can go around a cover at all.
bool lookMayCurve(PlayerLook look) =>
    look.layout != LookLayout.panel &&
    look.layout != LookLayout.queue &&
    look.art != LookArt.words;

/// A disc's edge is a circle.
LookPath lookPathOn(LookPath path, LookArt art) =>
    path == LookPath.edge && art.disk != null ? LookPath.circle : path;

/// How thick a timeline around something [width] wide is drawn.
double lookCurveUnit(double width) => (width / 390).clamp(.75, 1.5);

Offset _turned(Offset at, double turn) {
  if (turn == 0) return at;
  final cos = math.cos(turn);
  final sin = math.sin(turn);
  return Offset(at.dx * cos - at.dy * sin, at.dx * sin + at.dy * cos);
}

double _corner(PlayerLook look, LookArt art, double w) =>
    art == LookArt.cover && look.finish(art) == LookFinish.soft
    ? math.min(28, w * .14)
    : w * .02;

/// The circle or the frame around [cover] that the timeline runs on: its
/// middle, its size and its turn. [own] is where people moved it, see
/// [lookRingOwn]; [page] turns an arc into the page where the cover is cut.
LookItem lookRing(
  PlayerLook look,
  LookArt art,
  LookItem cover, {
  LookItem? own,
  Size? page,
}) {
  final path = lookPathOn(look.path, art);
  final room = 25 * lookCurveUnit(cover.w * 1.14);
  final tall = cover.w * art.tall;
  var middle = Offset(cover.cx, cover.cy);
  final double w;
  final double h;
  if (art.disk case (final x, final y, final radius)) {
    middle += _turned(Offset(x - .5, y - .5) * cover.w, cover.turn);
    w = h = radius * cover.w * 2 + room * 2;
  } else if (path == LookPath.edge) {
    w = cover.w + room * 2;
    h = tall + room * 2;
  } else {
    final corner = _corner(look, art, cover.w);
    final half =
        Offset(cover.w / 2 - corner, tall / 2 - corner).distance + corner;
    w = h = half * 2 + room * 1.5;
  }
  final turn = path == LookPath.edge ? cover.turn : 0.0;
  if (own != null) {
    final wide = own.w * cover.w;
    return LookItem(
      cx: middle.dx + own.cx * cover.w,
      cy: middle.dy + own.cy * cover.w,
      w: wide,
      h: path == LookPath.edge ? math.max(60, h + wide - w) : wide,
      turn: turn + own.turn,
    );
  }
  return LookItem(
    cx: middle.dx,
    cy: middle.dy,
    w: w,
    h: h,
    turn: path == LookPath.arc && page != null
        ? _inward(middle, w / 2, page)
        : turn,
  );
}

/// An arc lies below the cover; one that would leave the page points to its
/// middle.
double _inward(Offset middle, double radius, Size page) {
  final under = middle.dy + radius < page.height + 8;
  final beside =
      middle.dx - radius > -radius * .12 &&
      middle.dx + radius < page.width + radius * .12;
  if (under && beside) return 0;
  final turn = (page.center(Offset.zero) - middle).direction - math.pi / 2;
  return turn < -math.pi ? turn + math.pi * 2 : turn;
}

/// [ring] in shares of the cover, so it goes along with it.
LookItem lookRingOwn(
  PlayerLook look,
  LookArt art,
  LookItem cover,
  LookItem ring,
) {
  final usual = lookRing(look, art, cover);
  return LookItem(
    cx: (ring.cx - usual.cx) / cover.w,
    cy: (ring.cy - usual.cy) / cover.w,
    w: ring.w / cover.w,
    turn: ring.turn - usual.turn,
  );
}

/// The cover with its timeline around it, as large as both fit into [room].
/// [ax] and [ay] tell where they stand in it. [used] is what they take.
({LookItem cover, LookItem ring, Rect used}) lookFitRing(
  PlayerLook look,
  LookArt art,
  Rect room, {
  double ax = .5,
  double ay = .5,
  double letters = 1,
}) {
  LookItem sized(double side) => LookItem(cx: 0, cy: 0, w: side);
  Rect around(double side) {
    final ring = lookRing(look, art, sized(side));
    final cover = Rect.fromCenter(
      center: Offset.zero,
      width: side,
      height: side * art.tall,
    );
    return lookCurve(
      look,
      art,
      ring,
      letters: letters,
    ).room.shift(Offset(ring.cx, ring.cy)).expandToInclude(cover);
  }

  var side = math.min(room.width, room.height / art.tall);
  var used = around(side);
  for (var i = 0; i < 6; i++) {
    side *= math.min(room.width / used.width, room.height / used.height);
    side = math.max(40, side);
    used = around(side);
  }
  final at = Offset(
    room.left + (room.width - used.width) * ax - used.left,
    room.top + (room.height - used.height) * ay - used.top,
  );
  final cover = LookItem(cx: at.dx, cy: at.dy, w: side);
  return (cover: cover, ring: lookRing(look, art, cover), used: used.shift(at));
}

/// The way of a timeline, from the start of the song to its end. Its points
/// are around the middle of its box and turn with it.
@immutable
class LookCurve {
  LookCurve._({
    required this.path,
    required this.points,
    required this.turn,
    required this.unit,
    this.whole = true,
    this.letters = 1,
  }) : length = _lengthOf(points),
       _normals = _normalsOf(points);

  /// A straight one in the middle of [box].
  factory LookCurve.straight(Size box, {bool rtl = false}) {
    final standing = box.height > box.width;
    final start = standing
        ? Offset(0, -box.height / 2)
        : Offset(box.width / (rtl ? 2 : -2), 0);
    return LookCurve._(
      path: LookPath.line,
      points: [
        for (var i = 0; i < _count; i++)
          Offset.lerp(start, -start, i / (_count - 1))!,
      ],
      turn: 0,
      unit: 1,
    );
  }

  static const _count = 257;

  final LookPath path;

  /// Evenly spaced.
  final List<Offset> points;
  final double turn;

  /// See [lookCurveUnit].
  final double unit;

  /// Whether nothing of it was cut off at the page's edge.
  final bool whole;

  /// How much larger than usual the text beside it is.
  final double letters;
  final double length;
  final List<Offset> _normals;

  /// Whether it goes all around but for the room of its times.
  bool get closed =>
      whole && (path == LookPath.circle || path == LookPath.edge);

  static double _lengthOf(List<Offset> points) {
    var length = 0.0;
    for (var i = 1; i < points.length; i++) {
      length += (points[i] - points[i - 1]).distance;
    }
    return length;
  }

  /// Away from the middle.
  static List<Offset> _normalsOf(List<Offset> points) {
    final last = points.length - 1;
    var out = 0.0;
    final normals = <Offset>[];
    for (var i = 0; i <= last; i++) {
      final along = points[math.min(last, i + 1)] - points[math.max(0, i - 1)];
      final long = math.max(along.distance, .001);
      final normal = Offset(along.dy / long, -along.dx / long);
      out += normal.dx * points[i].dx + normal.dy * points[i].dy;
      normals.add(normal);
    }
    return out < 0 ? [for (final normal in normals) -normal] : normals;
  }

  /// Bends [from] into [to].
  static LookCurve lerp(LookCurve from, LookCurve to, double t) => t == 1
      ? to
      : LookCurve._(
          path: to.path,
          points: [
            for (var i = 0; i < _count; i++)
              Offset.lerp(from.points[i], to.points[i], t)!,
          ],
          turn: to.turn,
          unit: from.unit + (to.unit - from.unit) * t,
          whole: to.whole,
          letters: to.letters,
        );

  /// The point [along] the way, [out] of it.
  Offset at(double along, [double out = 0]) {
    const last = _count - 1;
    final place = (along / math.max(length, .001) * last).clamp(
      0.0,
      last.toDouble(),
    );
    final i = math.min(place.floor(), last - 1);
    final t = place - i;
    final point = Offset.lerp(points[i], points[i + 1], t)!;
    if (out == 0) return point;
    return point + Offset.lerp(_normals[i], _normals[i + 1], t)! * out;
  }

  /// How far [at] is from the way, and which share of it is closest.
  (double, double) nearest(Offset at) {
    var best = 0;
    var least = double.infinity;
    for (var i = 0; i < _count; i++) {
      final away = (points[i] - at).distanceSquared;
      if (away < least) {
        least = away;
        best = i;
      }
    }
    // Between two points, so a slow finger moves it evenly.
    final before = math.max(0, best - 1);
    final after = math.min(_count - 1, best + 1);
    final way = points[after] - points[before];
    final off = at - points[best];
    final step = way.distanceSquared == 0
        ? 0.0
        : (off.dx * way.dx + off.dy * way.dy) /
              way.distanceSquared *
              (after - before);
    return (
      math.sqrt(least),
      ((best + step.clamp(-.5, .5)) / (_count - 1)).clamp(0.0, 1.0),
    );
  }

  /// The share of the song at [at]. A finger that crosses the gap between
  /// the end and the start stays at the side it came from.
  double placeOf(Offset at, {double? before}) {
    final (_, place) = nearest(at);
    if (!closed || before == null || (place - before).abs() < .5) return place;
    return before > .5 ? 1 : 0;
  }

  /// The middle of the time that stands past the start or the end.
  Offset timeAt({required bool end}) {
    final tip = end ? points.last : points.first;
    final inner = end ? points[_count - 4] : points[3];
    final way = (tip - inner) / math.max((tip - inner).distance, .001);
    final seen = _turned(way, turn);
    return tip +
        way * (10 + (20 * seen.dx.abs() + 8 * seen.dy.abs()) * letters);
  }

  /// The middle of what stands between the two times and its width; null
  /// where it has no room.
  (Offset, double)? get between {
    if (!whole || path == LookPath.line || math.cos(turn) < .8) return null;
    if (path == LookPath.arc) {
      return (at(length / 2, 27 * unit), math.min(length * .7, 220));
    }
    final start = timeAt(end: false);
    final apart = (timeAt(end: true) - start).distance;
    final foot = points.first.distance + 2 * unit;
    final (y, width) = path == LookPath.edge
        ? (points.first.dy, apart - 44 * letters)
        // Between the times on a large circle, under them on a small one.
        : apart > 190 * letters
        ? (foot, apart - 8 - 44 * (letters - 1))
        : (math.max(foot, start.dy + 18 * letters), apart + 36 * letters);
    return width < 56 ? null : (Offset(0, y), width);
  }

  /// What it takes around its middle, with what stands beside it.
  Rect get room => _room(turn);

  /// The middle and the size of the box that turns with it.
  (Offset, Size) get box {
    final own = _room(0);
    return (_turned(own.center, turn), own.size);
  }

  Rect _room(double turn) {
    Rect? all;
    void add(Offset at, double x, double y) {
      final rect = Rect.fromCenter(
        center: _turned(at, turn),
        width: x,
        height: y,
      );
      all = all?.expandToInclude(rect) ?? rect;
    }

    for (var i = 0; i < _count; i += 8) {
      add(points[i], 26 * unit, 26 * unit);
    }
    final (wide, tall) = (40 * letters, 20 * letters);
    add(timeAt(end: false), wide, tall);
    add(timeAt(end: true), wide, tall);
    if (between case (final at, _)) add(at, 80, tall);
    return all!;
  }

  /// Where its times stand on the page, for a middle at [middle].
  List<Rect> times(Offset middle) => [
    for (final end in const [false, true])
      Rect.fromCenter(
        center: middle + _turned(timeAt(end: end), turn),
        width: 48 * letters,
        height: 22 * letters,
      ),
  ];
}

/// The way of the timeline on [ring]: all around, half around or along the
/// cover's edge. Of one that leaves [room] the longest part inside it is
/// left.
LookCurve lookCurve(
  PlayerLook look,
  LookArt art,
  LookItem ring, {
  Rect? room,
  bool rtl = false,
  double letters = 1,
}) {
  final path = lookPathOn(look.path, art);
  final radius = ring.w / 2;
  // Larger times leave a wider gap.
  final more = letters - 1;
  final Offset Function(double t) shape;
  final double long;
  switch (path) {
    case LookPath.edge:
      final frame = _Frame(
        ring.w,
        ring.h,
        math.min(
          math.min(ring.w, ring.h) / 2,
          _corner(look, art, ring.w) + ring.w * .06,
        ),
      );
      final gap = math.min(114 + 60 * more, ring.w * (.32 + .08 * more));
      long = frame.length - gap * 2;
      shape = (t) => frame.at(gap + long * t);
    case LookPath.arc:
      const from = math.pi / 18;
      const span = math.pi - from * 2;
      long = span * radius;
      shape = (t) => Offset.fromDirection(from + span * t, radius);
    default:
      // A large circle is almost straight there, and all stands in one row.
      final free =
          (100 + (radius - 190) * .3).clamp(100, 128) * (1 + .3 * more);
      final gap = math.asin(math.min(.66 + .1 * more, free / radius));
      final span = math.pi * 2 - gap * 2;
      long = span * radius;
      shape = (t) => Offset.fromDirection(math.pi / 2 + gap + span * t, radius);
  }

  final middle = Offset(ring.cx, ring.cy);
  Offset seen(double t) => _turned(shape(t), ring.turn) + middle;
  var from = 0.0;
  var to = 1.0;
  if (room != null) {
    const steps = 240;
    var best = (0, -1);
    var start = 0;
    for (var i = 0; i <= steps + 1; i++) {
      if (i <= steps && room.contains(seen(i / steps))) continue;
      if (i - 1 - start > best.$2 - best.$1) best = (start, i - 1);
      start = i + 1;
    }
    final (first, last) = best;
    // Too little of it to use: better all of it.
    if ((last - first) / steps * long > 140) {
      // Room for the times before the page's edge.
      final trim = (6 + 40 * letters) / long;
      if (first > 0) from = first / steps + trim;
      if (last < steps) to = last / steps - trim;
    }
  }
  final whole = from == 0 && to == 1;
  final way = seen(to) - seen(from);
  final back = whole && path != LookPath.arc
      ? rtl
      : way.dx.abs() > way.dy.abs() * .3
      ? (way.dx < 0) != rtl
      : way.dy < 0;
  if (back) (from, to) = (to, from);
  return LookCurve._(
    path: path,
    points: [
      for (var i = 0; i < LookCurve._count; i++)
        shape(from + (to - from) * i / (LookCurve._count - 1)),
    ],
    turn: ring.turn,
    unit: lookCurveUnit(ring.w),
    whole: whole,
    letters: letters,
  );
}

/// A rectangle with round corners, by the way along it from the middle of
/// its lower side over the left.
class _Frame {
  _Frame(this.w, this.h, this.corner)
    : _across = w - corner * 2,
      _up = h - corner * 2,
      _bend = corner * math.pi / 2;

  final double w;
  final double h;
  final double corner;
  final double _across;
  final double _up;
  final double _bend;

  double get length => _across * 2 + _up * 2 + _bend * 4;

  Offset at(double along) {
    var left = along;
    final x = w / 2 - corner;
    final y = h / 2 - corner;
    Offset bend(double x, double y, double from) =>
        Offset(x, y) + Offset.fromDirection(from + left / corner, corner);
    if (left < _across / 2) return Offset(-left, h / 2);
    left -= _across / 2;
    if (left < _bend) return bend(-x, y, math.pi / 2);
    left -= _bend;
    if (left < _up) return Offset(-w / 2, y - left);
    left -= _up;
    if (left < _bend) return bend(-x, -y, math.pi);
    left -= _bend;
    if (left < _across) return Offset(left - x, -h / 2);
    left -= _across;
    if (left < _bend) return bend(x, -y, -math.pi / 2);
    left -= _bend;
    if (left < _up) return Offset(w / 2, left - y);
    left -= _up;
    if (left < _bend) return bend(x, y, 0);
    left -= _bend;
    return Offset(x - left, h / 2);
  }
}
