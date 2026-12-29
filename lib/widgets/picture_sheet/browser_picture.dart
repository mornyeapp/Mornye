import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/picture_sheet/sheet_pen.dart';

/// The browser has a question for an extension: a pulse goes over to it and
/// comes back with the answer.
class BrowserPicture extends SheetPicture {
  const BrowserPicture();

  @override
  void paint(SheetPen pen, Rect room) {
    final done = pen.moment == SheetMoment.done;
    final scale =
        math.min(room.width / 380, room.height / 200) *
        (room.height > room.width ? 1.12 : 1);
    final upright = room.height > room.width * 1.1;
    final cx = room.center.dx;
    final cy = room.top + room.height * (pen.phone ? .55 : .5);
    final side = pen.isRtl ? -1 : 1;
    final from = upright
        ? Offset(cx, cy + 104 * scale)
        : Offset(cx - 108 * scale * side, cy);
    final to = upright
        ? Offset(cx, cy - 62 * scale)
        : Offset(cx + 66 * scale * side, cy);
    final width = 154 * scale;
    final height = 108 * scale;
    final confirmed = clamped(
      pen.spring('confirmed', done ? 1 : 0, stiffness: 170, damping: .55),
    );

    final gap = 50 * scale;
    final length = (to - from).distance - gap - (upright ? height : width) / 2;
    pen.faded(pen.open * 3 - 1.2, () {
      for (var i = 0; i < 6; i++) {
        final at = (i + .5) / 6;
        final pulse = done
            ? 1 - clamped(pen.since * 1.6)
            : (pen.open * .55) % 1;
        final near = clamped(1 - (pulse * 1.3 - .15 - at).abs() * 3.4);
        final along = gap + length * at;
        pen.dot(
          upright ? from.dx : from.dx + along * side,
          upright ? from.dy - along : from.dy,
          (2.8 + 2.4 * near) * scale,
          Color.lerp(pen.shade(.28), pen.accent, near)!,
        );
      }
    });

    final shown = pen.arrival(.15, 210, .6);
    pen.shape(
      SoftShape.clover,
      from.dx,
      from.dy,
      40 * scale * shown * (1 + .08 * math.sin(confirmed * math.pi)),
      pen.accent,
      pen.now * .1,
    );
    if (shown > .2) {
      pen
        ..faded(
          1 - confirmed * 1.8,
          () => pen.glyph(
            Icons.extension_rounded,
            from.dx,
            from.dy,
            40 * scale * shown,
            pen.onAccent,
          ),
        )
        ..tick(
          from.dx,
          from.dy,
          44 * scale,
          clamped((confirmed - .45) * 2),
          pen.onAccent,
          width: 3,
        );
    }

    final opened = pen.arrival(.28, 210, .64);
    if (opened < .02) return;
    pen.placed(
      to.dx,
      to.dy,
      () => _paintWindow(pen, width, height, scale, done),
      scale: opened,
    );
  }

  static void _paintWindow(
    SheetPen pen,
    double width,
    double height,
    double scale,
    bool done,
  ) {
    final scheme = pen.scheme;
    final left = -width / 2;
    final top = -height / 2;
    Color line(double share) =>
        Color.lerp(scheme.surfaceContainerHigh, scheme.onSurface, share)!;
    pen.box(left, top, width, height, 20 * scale, scheme.surfaceContainerLow);
    for (var i = 0; i < 3; i++) {
      pen.dot(
        left + (17 + i * 11) * scale,
        top + 16 * scale,
        3.4 * scale,
        line(.28),
      );
    }
    pen.box(
      left + 54 * scale,
      top + 9 * scale,
      width - 68 * scale,
      14 * scale,
      7 * scale,
      line(.08),
    );

    // The box that waits to be ticked.
    final x = left + 36 * scale;
    final y = top + 66 * scale;
    final half = 17 * scale;
    final glow = done ? 0.0 : .5 + .5 * math.sin(pen.open * 3.2);
    final spread = half + 5 * glow * scale;
    pen
      ..box(
        x - spread,
        y - spread,
        spread * 2,
        spread * 2,
        14 * scale,
        pen.accent.withValues(alpha: .24 * (1 - glow)),
      )
      ..box(
        x - half,
        y - half,
        half * 2,
        half * 2,
        10 * scale,
        Color.lerp(line(.1), pen.accent, done ? clamped(pen.since * 5) : 0)!,
      );
    if (done) {
      pen.tick(
        x,
        y,
        34 * scale,
        clamped((pen.since - .05) / .22),
        pen.onAccent,
        width: 3.4,
      );
    } else {
      pen.canvas.drawRRect(
        RRect.fromLTRBR(
          x - half,
          y - half,
          x + half,
          y + half,
          Radius.circular(10 * scale),
        ),
        pen.linePaint(pen.accent, 2.6 * scale),
      );
    }
    pen
      ..box(
        left + 66 * scale,
        y - 14 * scale,
        66 * scale,
        10 * scale,
        5 * scale,
        line(.24),
      )
      ..box(
        left + 66 * scale,
        y + 5 * scale,
        42 * scale,
        10 * scale,
        5 * scale,
        line(.14),
      );
  }
}
