import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/settings/places/pictures/picture_canvas.dart';

export 'package:mornye/screens/onboarding/onboarding_motion.dart';
export 'package:mornye/screens/onboarding/onboarding_shapes.dart';
export 'package:mornye/screens/settings/places/pictures/picture_canvas.dart';
export 'package:mornye/screens/settings/places/pictures/picture_look.dart';

/// Where a sheet stands, which its picture tells along with its words.
enum SheetMoment { offer, working, failed, done }

/// The picture at the top or at the side of a sheet. It says one thing and
/// goes on moving with what happens in the sheet.
@immutable
abstract class SheetPicture {
  const SheetPicture();

  /// Whether it speaks in the colours of an error from the start.
  bool get urgent => false;

  /// Whether one calm shape stands behind it.
  bool get backed => false;

  void paint(SheetPen pen, Rect room);
}

/// What the pictures of sheets share beyond [PictureCanvas]: the colours of
/// their ground and how long a sheet has been open.
class SheetPen extends PictureCanvas {
  // Past every entrance, for reduced motion.
  static const _settled = 60.0;

  double _open = 0;
  double _since = 0;
  SheetMoment _moment = SheetMoment.offer;

  /// Whether it sits on top of a phone's sheet, under the handle.
  bool phone = false;

  /// How much of the work is done, null while that is not known.
  double? progress;

  /// Seconds since the sheet opened.
  double get open => _open;

  /// Seconds since [moment] began.
  double get since => _since;

  SheetMoment get moment => _moment;
  void show(SheetMoment value) {
    // A picture already shown in full must stay there when motion resumes.
    if (look.still) {
      _open = _since = _settled;
    } else if (value != _moment) {
      _since = 0;
    }
    _moment = value;
  }

  /// Whether an entrance or a change still runs, which wants every frame.
  bool get isBusy => isSettling || _open < 2.4 || _since < 2.4;

  @override
  void step(double seconds, double drift) {
    super.step(seconds, drift);
    _open += seconds;
    _since += seconds;
  }

  // ---- colours

  late Color ground;

  /// The main colour on [ground], and what is read on it.
  late Color accent;
  late Color onAccent;

  bool get isDark => look.isDark;

  /// [ground] with [share] of what is read on it.
  Color shade(double share) => Color.lerp(ground, onGround, share)!;

  void _mixColours(bool urgent) {
    final failed = clamped(
      spring(
        'error',
        urgent || moment == SheetMoment.failed ? 1 : 0,
        stiffness: 160,
        damping: .95,
      ),
    );
    Color of(Color calm, Color error) => Color.lerp(calm, error, failed)!;
    ground = of(scheme.primaryContainer, scheme.errorContainer);
    onGround = of(scheme.onPrimaryContainer, scheme.onErrorContainer);
    accent = of(scheme.primary, scheme.error);
    onAccent = of(scheme.onPrimary, scheme.onError);
  }

  static bool hasRoom(Size size) => size.shortestSide >= 4;

  void draw(SheetPicture picture, Canvas on, Size size) {
    if (!hasRoom(size)) return;
    canvas = on;
    type.dress(look);
    _mixColours(picture.urgent);
    final room = Offset.zero & size;
    canvas
      ..save()
      ..clipRect(room, doAntiAlias: false)
      ..drawRect(room, fillPaint(ground));
    if (picture.backed) {
      shape(
        SoftShape.cookie12,
        room.center.dx,
        room.center.dy,
        isTall(room) ? room.width * .56 : room.height * .62,
        shade(.06),
        now * .05,
      );
    }
    picture.paint(this, room);
    canvas.restore();
  }

  /// Whether [room] is a panel beside the words.
  static bool isTall(Rect room) => room.height > room.width * .9;

  // ---- parts

  /// A cover or shape that arrives a little after the sheet.
  double arrival(double after, double stiffness, double damping) =>
      springAt(open - after, stiffness: stiffness, damping: damping);

  /// The tick around [x], [y], [size] wide, [drawn] of it.
  void tick(
    double x,
    double y,
    double size,
    double drawn,
    Color color, {
    double width = 3.2,
  }) {
    if (drawn <= 0) return;
    const start = Offset(-7, .5);
    const knee = Offset(-2.2, 5.3);
    const end = Offset(7.4, -5.2);
    final first = (knee - start).distance;
    final second = (end - knee).distance;
    final length = clamped(drawn) * (first + second);
    final path = Path()..moveTo(start.dx, start.dy);
    final down = Offset.lerp(start, knee, clamped(length / first))!;
    path.lineTo(down.dx, down.dy);
    if (length > first) {
      final up = Offset.lerp(knee, end, (length - first) / second)!;
      path.lineTo(up.dx, up.dy);
    }
    placed(x, y, () => stroke(path, width, color), scale: size / 24);
  }

  /// The outline of [outline] around [x], [y].
  void ring(
    SoftOutline outline,
    double x,
    double y,
    double radius,
    double width,
    Color color, [
    double turn = 0,
  ]) => stroke(placePath(outline.path, x, y, radius, turn), width, color);

  /// What lies under a moving surface at [y], [half] to each side of the
  /// middle and down to [bottom].
  Path water(
    double half,
    double y,
    double bottom, {
    required double swell,
    required double length,
    double speed = 2.2,
  }) {
    final path = Path()..moveTo(-half - 4, bottom);
    for (var x = -half - 4; x <= half + 4; x += 3) {
      path.lineTo(x, y + math.sin(x / length + now * speed) * swell);
    }
    return path
      ..lineTo(half + 4, bottom)
      ..close();
  }

  /// A shape that fills like a glass up to [level]. What [words] writes on
  /// it changes its colour at the surface.
  void vessel(
    SoftOutline outline,
    double x,
    double y,
    double radius,
    double turn,
    double level, {
    required double swell,
    required Color rest,
    void Function(Color color)? words,
  }) {
    final path = placePath(outline.path, 0, 0, radius, turn);
    placed(x, y, () {
      canvas.drawPath(path, fillPaint(rest));
      words?.call(onGround);
      if (level <= .004) return;
      final top = level >= .995
          ? -radius - 40
          : radius * 1.04 - radius * 2.08 * level;
      canvas
        ..save()
        ..clipPath(path);
      if (swell > .2 && level < .995) {
        faded(
          .35,
          () => canvas.drawPath(
            water(
              radius,
              top - swell * .7,
              radius + 6,
              swell: swell,
              length: radius * .42,
              speed: -1.7,
            ),
            fillPaint(accent),
          ),
        );
      }
      canvas
        ..clipPath(
          water(radius, top, radius + 6, swell: swell, length: radius * .36),
        )
        ..drawPaint(fillPaint(accent));
      words?.call(onAccent);
      canvas.restore();
    });
  }

  /// [path] as a row of dots that walk along it.
  void dots(Path path, double gap, double radius, Color color) {
    final paint = fillPaint(color);
    for (final metric in path.computeMetrics()) {
      final count = (metric.length / gap).floor();
      final step = metric.length / count;
      final first = (now * 8) % step;
      for (var i = 0; i < count; i++) {
        final at = metric.getTangentForOffset(first + i * step);
        if (at != null) canvas.drawCircle(at.position, radius, paint);
      }
    }
  }
}
