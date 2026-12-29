import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/picture_sheet/sheet_pen.dart';

typedef _Stone = ({double x, double y, double radius, SoftShape shape});

/// Too far behind: the app's mark walks over the releases it has missed, a
/// stone for each, as the download comes in.
class CatchUpPicture extends SheetPicture {
  const CatchUpPicture(this.versions);

  /// The version in use, the missed ones and the newest, at most four.
  final List<String> versions;

  /// The versions with a stone: the one in use and the newest [missed], which
  /// come newest first.
  static List<String> stonesOf(String current, List<String> missed) => [
    current,
    ...missed.take(3).toList().reversed,
  ];

  static const _wide = [(.115, .76, 18), (.33, .68, 23), (.555, .55, 29)];
  static const _tall = [(.23, .8, 17), (.7, .69, 21), (.3, .5, 27)];
  static const _shapes = [
    SoftShape.circle,
    SoftShape.cookie4,
    SoftShape.clover,
  ];

  List<_Stone> _stones(Rect room, bool tall, double scale) {
    final spots = tall ? _tall : _wide;
    final (x, y, radius) = tall ? (.62, .29, 62) : (.835, .55, 52);
    final before = versions.length - 1;
    return [
      for (var i = 0; i < before; i++)
        // With fewer releases the ones nearest to the last stone stay.
        () {
          final at = i == 0 ? 0 : i + spots.length - before;
          final (x, y, radius) = spots[at];
          return (
            x: room.left + room.width * x,
            y: room.top + room.height * y,
            radius: radius * scale,
            shape: _shapes[at],
          );
        }(),
      (
        x: room.left + room.width * x,
        y: room.top + room.height * y,
        radius: radius * scale,
        shape: SoftShape.cookie9,
      ),
    ];
  }

  @override
  void paint(SheetPen pen, Rect room) {
    if (versions.length < 2) return;
    final tall = SheetPen.isTall(room);
    final scale = tall
        ? math.min(room.width / 290, room.height / 400)
        : math.min(room.width / 412, room.height / 216);
    final stones = _stones(room, tall, scale);
    final hops = stones.length - 1;
    final offer = pen.moment == SheetMoment.offer;
    final done = pen.moment == SheetMoment.done;
    final share = clamped(
      pen.spring(
        'share',
        done
            ? 1
            : offer
            ? 0
            : pen.progress ?? .5,
        stiffness: 60,
        damping: 1,
      ),
    );
    final way = share * hops;
    final from = math.min(hops - 1, way.floor());
    final along = way - from;
    final hop = smooth(segment(along, .72, 1));

    for (var i = 0; i < hops; i++) {
      _paintSteps(pen, stones[i], stones[i + 1], i, way, scale);
    }
    for (var i = 0; i < stones.length; i++) {
      _paintStone(pen, stones[i], i, i == hops, way, done, scale);
    }
    _paintWalker(pen, stones[from], stones[from + 1], hop, offer, done, scale);
  }

  void _paintSteps(
    SheetPen pen,
    _Stone from,
    _Stone to,
    int index,
    double way,
    double scale,
  ) {
    final shown = clamped(pen.arrival(.28 + index * .12, 160, .9));
    final dx = to.x - from.x;
    final dy = to.y - from.y;
    final length = math.sqrt(dx * dx + dy * dy);
    final start = from.radius + 9 * scale;
    final end = length - to.radius - 9 * scale;
    final count = math.max(2, ((end - start) / (11 * scale)).round());
    for (var i = 0; i <= count; i++) {
      final at = mix(start, end, i / count) / length;
      if (at * 1.05 > shown) break;
      pen.dot(
        from.x + dx * at,
        from.y + dy * at - math.sin(at * math.pi) * 7 * scale,
        2.6 * scale,
        way > index + at * .999 ? pen.accent : pen.shade(.28),
      );
    }
  }

  void _paintStone(
    SheetPen pen,
    _Stone stone,
    int index,
    bool last,
    double way,
    bool done,
    double scale,
  ) {
    final shown = pen.arrival(.16 + index * .12, 210, .58);
    final lands = clamped(
      pen.spring('lands', done ? 1 : 0, stiffness: 120, damping: .5),
    );
    final radius =
        stone.radius * shown * (last ? 1 + .06 * math.sin(lands * math.pi) : 1);
    if (radius < 1) return;
    if (last && done && pen.since < 1.3) {
      final out = easeOut(pen.since / 1.2);
      pen.faded(
        (1 - out) * .55,
        () => pen.ring(
          stone.shape,
          stone.x,
          stone.y,
          radius * (1 + out * .5),
          5,
          pen.accent,
          pen.now * .1,
        ),
      );
    }
    final size = radius * (versions[index].length > 6 ? .4 : .56);
    pen.vessel(
      stone.shape,
      stone.x,
      stone.y,
      radius,
      index == 0
          ? 0
          : last
          ? pen.now * .1
          : pen.now * .16,
      index == 0 || done ? 1 : clamped(way - index + 1),
      swell: last ? 3 : 1.2,
      rest: Color.lerp(
        pen.ground,
        pen.isDark ? pen.scheme.surface : pen.onGround,
        pen.isDark ? .46 : .2,
      )!,
      words: last
          ? (color) => pen.text(
              versions[index],
              0,
              size * .36,
              size,
              780,
              color,
              centered: true,
            )
          : null,
    );
    if (last) return;
    pen.faded(
      shown * 1.4 - .3,
      () => pen.text(
        versions[index],
        stone.x,
        stone.y + stone.radius + 20 * scale,
        13.5 * math.min(1.1, scale),
        640,
        pen.onGround2,
        centered: true,
      ),
    );
  }

  void _paintWalker(
    SheetPen pen,
    _Stone from,
    _Stone to,
    double hop,
    bool offer,
    bool done,
    double scale,
  ) {
    final height = 36 * scale;
    final shown = pen.arrival(.5, 230, .55);
    final wait = offer ? pen.open % 3.1 : 0;
    final itch = wait > 2.3 && wait < 2.75
        ? math.sin((wait - 2.3) / .45 * math.pi)
        : 0.0;
    double top(_Stone stone) =>
        stone.y -
        stone.radius * (stone.shape == SoftShape.cookie9 ? .95 : .98) -
        1;
    final flies = hop > 0 && hop < 1;
    final stretch = flies ? 1 + .1 * math.sin(hop * fullTurn) : 1.0;
    pen.faded(shown * 2, () {
      pen.canvas
        ..save()
        ..translate(
          mix(from.x, to.x, hop),
          mix(top(from), top(to), hop) -
              4 * hop * (1 - hop) * 34 * scale -
              itch * 8 * scale -
              (1 - shown) * 50,
        )
        ..rotate(
          (flies ? math.sin(hop * math.pi) * .16 : 0) +
              (done && pen.since < 1
                  ? math.sin(pen.since * 9) * .12 * (1 - pen.since)
                  : 0),
        )
        ..scale(1 / stretch, stretch);
      pen.mark(0, -height / 2, height, pen.scheme.onSurface);
      pen.canvas.restore();
    });
  }
}
