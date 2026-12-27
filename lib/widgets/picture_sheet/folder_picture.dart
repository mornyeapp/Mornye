import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/picture_sheet/sheet_pen.dart';

/// The download folder: a dotted line where a [lost] one should stand, or a
/// lock on one that asks to be chosen again. Once it is back, the covers that
/// wait for it drop in.
class FolderPicture extends SheetPicture {
  const FolderPicture({required this.lost});

  final bool lost;

  @override
  bool get backed => true;

  static const _covers = [
    (5, -1.12, -.62),
    (13, -.4, -1.02),
    (3, .42, -.98),
    (7, 1.12, -.6),
  ];

  @override
  void paint(SheetPen pen, Rect room) {
    final found = pen.moment == SheetMoment.done;
    final scale =
        math.min(room.width / 330, room.height / 216) *
        (room.height > room.width ? 1.05 : 1);
    final width = 150 * scale;
    final height = 96 * scale;
    final cx = room.center.dx;
    final cy = room.top + room.height * (pen.phone ? .7 : .66);
    final there = lost
        ? pen.spring('there', found ? 1 : 0, stiffness: 170, damping: .62)
        : 1.0;
    final grown =
        clamped(pen.arrival(.15, 170, .7)) *
        (found && pen.since > .5 && pen.since < 1.5
            ? 1 + .025 * math.sin((pen.since - .5) * 18)
            : 1);
    final body = _folder(cx, cy, width, height, scale, grown);

    if (there < .99) {
      pen.faded(
        1 - there,
        () => pen.dots(
          body,
          10 * scale,
          1.6 * scale,
          pen.onGround.withValues(alpha: .62),
        ),
      );
    }
    pen.faded(
      there * 1.4,
      () => pen.canvas.drawPath(
        body,
        pen.fillPaint(Color.lerp(pen.ground, pen.accent, .5)!),
      ),
    );

    for (final (i, (cover, dx, dy)) in _covers.indexed) {
      final shown = pen.arrival(.3 + i * .07, 210, .6);
      final falls = found
          ? smooth(segment(pen.since, .42 + i * .13, .95 + i * .13))
          : 0.0;
      pen.faded(shown * 1.4, () {
        pen.placed(
          mix(cx + dx * 92 * scale, cx + (i - 1.5) * 27 * scale, falls),
          mix(
                cy +
                    dy * 88 * scale +
                    math.sin(pen.now * 1.4 + i * 1.7) * 5 * scale,
                cy - height * .47,
                falls * falls,
              ) -
              math.sin(falls * math.pi) * 26 * scale,
          () => pen.cover(
            cover,
            0,
            0,
            25 * scale * shown * mix(1, .92, falls),
            corner: 11 * scale,
          ),
          turn: mix(
            math.sin(pen.now * .9 + i * 2) * .1,
            (i - 1.5) * .07,
            falls,
          ),
        );
      });
    }

    if (there <= .02) return;
    pen.faded(there * 1.4, () {
      pen.box(
        cx - width / 2 * grown,
        cy - height * .24 * grown,
        width * grown,
        height * .74 * grown,
        18 * scale,
        pen.accent,
      );
      final middle = cy + height * .13;
      if (!lost) {
        final opens = found ? smooth(segment(pen.since, .1, .4)) : 0.0;
        final wait = pen.open % 3;
        pen.faded(
          1 - opens,
          () => pen.glyph(
            Icons.lock_rounded,
            cx,
            middle,
            34 * scale,
            pen.onAccent,
            turn: !found && wait > 2.4 ? math.sin((wait - 2.4) * 30) * .12 : 0,
          ),
        );
      }
      if (found) {
        pen.tick(
          cx,
          middle,
          36 * scale,
          clamped((pen.since - 1.25) / .3),
          pen.onAccent,
          width: 3,
        );
      }
    });
  }

  static Path _folder(
    double cx,
    double cy,
    double width,
    double height,
    double scale,
    double grown,
  ) {
    final left = cx - width / 2 * grown;
    final top = cy - height / 2 * grown;
    final w = width * grown;
    final right = left + w;
    final bottom = top + height * grown;
    final round = Radius.circular(18 * scale);
    final corner = 18 * scale;
    final tab = 13 * scale;
    final lip = top - 15 * scale;
    return Path()
      ..moveTo(left, bottom - corner)
      ..lineTo(left, lip + tab)
      ..arcToPoint(Offset(left + tab, lip), radius: Radius.circular(tab))
      ..lineTo(left + w * .32, lip)
      ..quadraticBezierTo(left + w * .39, lip, left + w * .43, top - 6 * scale)
      ..quadraticBezierTo(left + w * .46, top, left + w * .52, top)
      ..lineTo(right - corner, top)
      ..arcToPoint(Offset(right, top + corner), radius: round)
      ..lineTo(right, bottom - corner)
      ..arcToPoint(Offset(right - corner, bottom), radius: round)
      ..lineTo(left + corner, bottom)
      ..arcToPoint(Offset(left, bottom - corner), radius: round)
      ..close();
  }
}
