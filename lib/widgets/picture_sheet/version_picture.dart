import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/picture_sheet/sheet_pen.dart';

/// A new version. Its icon lands in front of the one in use, is the glass
/// that the download fills, and gets a tick once it is here.
class VersionPicture extends SheetPicture {
  const VersionPicture({
    required this.current,
    required this.next,
    this.amount,
    this.resumes = false,
  });

  final String current;
  final String next;

  /// What the tag says of a download of unknown length.
  final String? amount;

  /// Whether the sheet opens on a download, so the icon is there already.
  final bool resumes;

  static const _sparks = [
    SoftShape.cookie4,
    SoftShape.clover,
    SoftShape.cookie9,
    SoftShape.circle,
  ];

  @override
  void paint(SheetPen pen, Rect room) {
    final narrow = room.width < 200;
    final tall = !narrow && SheetPen.isTall(room);
    final moment = pen.moment;
    final offer = moment == SheetMoment.offer;
    final ready = moment == SheetMoment.done;
    final failed = moment == SheetMoment.failed;

    final loads = pen.spring(
      'loads',
      offer ? 0 : 1,
      stiffness: 130,
      damping: .74,
    );
    final loading = clamped(loads);
    final done = clamped(
      pen.spring('done', ready ? 1 : 0, stiffness: 150, damping: .5),
    );
    final fails = clamped(
      pen.spring('fails', failed ? 1 : 0, stiffness: 160, damping: .9),
    );
    final share = clamped(
      pen.spring(
        'share',
        ready
            ? 1
            : offer
            ? 0
            : pen.progress ?? .5,
        stiffness: 60,
        damping: 1,
      ),
    );

    final size = narrow
        ? 70.0
        : tall
        ? math.min(room.width * .52, 172.0)
        : math.min(118.0, room.height * .55);
    final cx = room.center.dx;
    final cy =
        room.top +
        room.height *
            (narrow
                ? .45
                : tall
                ? .49
                : .485);
    final land = narrow || resumes
        ? pen.arrival(.1, 200, .62)
        : pen.arrival(.5, 165, .6);
    final back = pen.shade(.08);

    final outline = pen.morph('back', switch (moment) {
      SheetMoment.offer => SoftShape.cookie12,
      SheetMoment.working => SoftShape.cookie9,
      SheetMoment.failed => SoftShape.cookie4,
      SheetMoment.done => SoftShape.sun,
    });
    pen.shape(
      outline,
      cx,
      cy,
      (narrow
              ? 62
              : tall
              ? room.width * .58
              : room.height * .62) *
          clamped(pen.arrival(0, 150, .7)) *
          (1 + .05 * math.sin(done * math.pi)),
      back,
      pen.now * .08,
    );

    if (!narrow && loading < .98) {
      _paintCurrent(pen, cx, cy, size, tall, land, loading, back);
    }

    final hop = ready && pen.since < .62
        ? math.sin(pen.since / .62 * math.pi)
        : 0.0;
    final shake = failed && pen.since < .5
        ? math.sin(pen.since * 46) * 7 * (1 - pen.since / .5)
        : 0.0;
    final edge = narrow ? size * land : size * mix(1, 1.12, loads);
    if (edge < 2 || !narrow && land < .01) return;
    final x =
        cx + (narrow ? 0 : mix(size * (tall ? .14 : .36), 0, loads)) + shake;
    final y =
        cy +
        (narrow
            ? 0
            : mix(size * (tall ? .2 : -.02), -size * .04, loads) -
                  (1 - land) * (cy - room.top + size)) +
        math.sin(pen.now * 1.3) * 2.5 * (1 - fails) -
        hop * size * .16;

    if (ready && pen.since < 1.5) {
      _paintSparks(pen, outline, cx, cy, size, narrow);
    }

    final level = mix(1, share, clamped(loads * 1.5));
    pen.canvas
      ..save()
      ..translate(x, y)
      ..rotate(
        (offer ? .07 : 0) * land * (1 - loading) -
            .12 * fails +
            math.sin(pen.since * 10) * .06 * hop,
      )
      ..scale(1 / (1 + hop * .05), 1 + hop * .05);
    if (!narrow && loading < .9) {
      pen.faded(1 - loading, () => _body(pen, edge + 12, back, edge * .3 + 6));
    }
    _paintNew(
      pen,
      edge,
      level,
      loading * (narrow ? 1.8 : 4) * (1 - fails) * (1 - done),
    );
    pen.canvas.restore();

    _paintTag(
      pen,
      x,
      y + size * .5 + (narrow ? 1 : 3),
      narrow,
      clamped(land * 2 - .9),
      loading,
      done,
      ready ? 1 : share,
      back,
    );
  }

  static void _body(SheetPen pen, double edge, Color color, [double? corner]) =>
      pen.box(-edge / 2, -edge / 2, edge, edge, corner ?? edge * .3, color);

  static void _sign(SheetPen pen, double edge, Color color) =>
      pen.mark(0, -edge * .04, edge * .5, color);

  /// The one in use, which steps back once the new one is there.
  void _paintCurrent(
    SheetPen pen,
    double cx,
    double cy,
    double size,
    bool tall,
    double aside,
    double loading,
    Color back,
  ) {
    final shown = pen.arrival(.08, 220, .62);
    final edge = size * mix(1, .78, aside) * mix(1, .7, loading);
    final x = mix(cx - size * (tall ? .3 : .5) * aside, cx, loading);
    final y = mix(
      cy -
          size * (tall ? .52 : -.02) * aside +
          math.sin(pen.now * 1.1 + 2) * 2.5,
      cy,
      loading,
    );
    pen.faded(clamped(shown * 1.5) * (1 - loading * 1.3), () {
      pen.placed(
        x,
        y,
        () {
          _body(pen, edge, pen.shade(.3));
          _sign(pen, edge, pen.ground);
        },
        scale: shown,
        turn: -.2 * aside * (1 - loading),
      );
      pen.faded(
        clamped(aside * 2 - .9),
        () => _tag(
          pen,
          x - edge * (tall ? .3 : .1),
          y + edge * .5,
          27,
          _tagWidth(pen, current, 14.5, 27),
          pen.shade(.16),
          back,
          () => pen.text(
            current,
            0,
            14.5 * .355,
            14.5,
            740,
            pen.onGround,
            centered: true,
          ),
        ),
      );
    });
  }

  void _paintNew(SheetPen pen, double edge, double level, double swell) {
    if (level >= .995) {
      _body(pen, edge, pen.accent);
      _sign(pen, edge, pen.onAccent);
      return;
    }
    _body(
      pen,
      edge,
      pen.isDark
          ? Color.lerp(pen.ground, pen.scheme.surface, .5)!
          : pen.shade(.16),
    );
    _sign(pen, edge, pen.shade(.8));
    if (level <= .004) return;
    final half = edge / 2;
    final top = half - edge * level;
    pen.clipped(
      RRect.fromLTRBR(-half, -half, half, half, Radius.circular(edge * .3)),
      () {
        if (swell > .2) {
          pen.faded(
            .35,
            () => pen.canvas.drawPath(
              pen.water(
                half,
                top - swell * .7,
                edge,
                swell: swell,
                length: edge * .2,
                speed: -1.7,
              ),
              pen.fillPaint(pen.accent),
            ),
          );
        }
        pen.canvas
          ..clipPath(
            pen.water(half, top, edge, swell: swell, length: edge * .17),
          )
          ..drawPaint(pen.fillPaint(pen.accent));
        _sign(pen, edge, pen.onAccent);
      },
    );
  }

  void _paintSparks(
    SheetPen pen,
    SoftOutline outline,
    double cx,
    double cy,
    double size,
    bool narrow,
  ) {
    final along = easeOut((pen.since - .35) / 1.1);
    if (along <= 0) return;
    pen.faded(
      (1 - along) * .55,
      () => pen.ring(
        outline,
        cx,
        cy,
        size * (.62 + along * .62),
        5 * (1 - along) + 1,
        pen.accent,
        pen.now * .1,
      ),
    );
    pen.faded((1 - along) * 1.6, () {
      for (var i = 0; i < 8; i++) {
        final angle = i / 8 * fullTurn + .3;
        final reach = size * (.6 + along * (.62 + .18 * (i % 3)));
        pen.shape(
          _sparks[i % _sparks.length],
          cx + math.cos(angle) * reach,
          cy + math.sin(angle) * reach,
          (narrow ? 3 : 6.5) * (1 - along * .5),
          i.isEven ? pen.onGround : pen.accent,
          along * 3 + i,
        );
      }
    });
  }

  /// The number of the new one, then how much of it is here, then the tick.
  void _paintTag(
    SheetPen pen,
    double x,
    double y,
    bool narrow,
    double shown,
    double loading,
    double done,
    double share,
    Color back,
  ) {
    if (shown <= 0) return;
    final size = narrow ? 13.5 : 19.0;
    final height = (narrow ? 25.0 : 37.0) * mix(1, 1.12, done);
    final amount = pen.progress == null ? this.amount : null;
    // The number is the true one; only the filling takes its time.
    final loaded = amount ?? '${((pen.progress ?? share) * 100).floor()}%';
    final width = mix(
      mix(
        _tagWidth(pen, next, size, height),
        pen.widthOf(amount ?? '100%', size, 740) + height * .66,
        loading,
      ),
      height,
      done,
    );
    pen.faded(
      shown,
      () => _tag(pen, x, y, height, width, pen.onGround, back, () {
        void words(String text, double alpha, double dy) => pen.faded(
          alpha,
          () => pen.text(
            text,
            0,
            size * .355 + dy,
            size,
            740,
            pen.ground,
            centered: true,
          ),
        );
        words(next, 1 - loading * 2, -14 * loading);
        words(
          loaded,
          clamped(loading * 2 - 1) * (1 - done * 2),
          14 * (1 - loading),
        );
        pen.tick(
          0,
          0,
          height * .72,
          clamped((done - .3) * 1.7),
          pen.ground,
          width: 3.4,
        );
      }),
    );
  }

  static double _tagWidth(
    SheetPen pen,
    String text,
    double size,
    double height,
  ) => pen.widthOf(text, size, 740) + height * .82;

  static void _tag(
    SheetPen pen,
    double x,
    double y,
    double height,
    double width,
    Color color,
    Color ring,
    VoidCallback words,
  ) => pen.placed(x, y, () {
    pen
      ..box(
        -width / 2 - 4,
        -height / 2 - 4,
        width + 8,
        height + 8,
        height / 2 + 4,
        ring,
      )
      ..box(-width / 2, -height / 2, width, height, height / 2, color)
      ..clipped(
        RRect.fromLTRBR(
          -width / 2,
          -height / 2,
          width / 2,
          height / 2,
          Radius.circular(height / 2),
        ),
        words,
      );
  });
}
