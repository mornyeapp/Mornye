import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

double _mix(double a, double b, double t) => a + (b - a) * t;

/// The hue, in radians, and the strength of a cover's main colour in Oklab.
typedef LockTint = ({double hue, double chroma});

/// For a song without a cover.
const LockTint lockTintWithoutCover = (hue: 4.97, chroma: .045);

/// The tint a cover of this [color] gives.
LockTint lockTintOf(ui.Color color) {
  double linear(double v) =>
      v <= .04045 ? v / 12.92 : math.pow((v + .055) / 1.055, 2.4).toDouble();
  double root(double v) => math.pow(v, 1 / 3).toDouble();
  final red = linear(color.r);
  final green = linear(color.g);
  final blue = linear(color.b);
  final x = root(.4122 * red + .5363 * green + .0515 * blue);
  final y = root(.2119 * red + .6807 * green + .1074 * blue);
  final z = root(.0883 * red + .2817 * green + .63 * blue);
  final a = 1.978 * x - 2.4286 * y + .4506 * z;
  final b = .0259 * x + .7828 * y - .8087 * z;
  return (hue: math.atan2(b, a), chroma: math.sqrt(a * a + b * b));
}

/// The colours of the page, all of the cover's hue.
class LockColours {
  const LockColours._({
    required this.page,
    required this.container,
    required this.primary,
    required this.onPrimary,
    required this.ink,
    required this.faint,
    required this.rest,
    required this.date,
    required this.digits,
  });

  /// The colours between those of [a] and [b].
  factory LockColours.between(
    LockTint a,
    LockTint b,
    double t, {
    required bool light,
  }) {
    // A role is its lightness and its share of the cover's strength.
    ui.Color role(
      double dark,
      double darkShare,
      double bright,
      double brightShare,
    ) {
      final lightness = light ? bright : dark;
      final share = light ? brightShare : darkShare;
      double part(LockTint tint, double Function(double) of) =>
          math.min(tint.chroma, .15) * share * of(tint.hue);
      return _colour(
        lightness,
        _mix(part(a, math.cos), part(b, math.cos), t),
        _mix(part(a, math.sin), part(b, math.sin), t),
      );
    }

    return LockColours._(
      page: role(.205, .36, .935, .34),
      container: role(.315, .42, .862, .55),
      primary: role(.85, .72, .47, .95),
      onPrimary: role(.25, .55, .99, .03),
      ink: role(.955, .1, .2, .3),
      faint: role(.81, .24, .4, .42),
      rest: role(.42, .5, .76, .5),
      date: role(.88, .5, .38, .8),
      digits: role(.86, .7, .46, .95),
    );
  }

  final ui.Color page;
  final ui.Color container;
  final ui.Color primary;
  final ui.Color onPrimary;
  final ui.Color ink;
  final ui.Color faint;

  /// The part of the song still to come.
  final ui.Color rest;
  final ui.Color date;
  final ui.Color digits;

  static ui.Color _colour(double l, double a, double b) {
    final (red, green, blue) = _linear(l, a, b);
    double shown(double value) {
      final v = value.clamp(0.0, 1.0);
      return v <= .0031308
          ? 12.92 * v
          : 1.055 * math.pow(v, 1 / 2.4).toDouble() - .055;
    }

    return ui.Color.from(
      alpha: 1,
      red: shown(red),
      green: shown(green),
      blue: shown(blue),
    );
  }
}

(double, double, double) _linear(double l, double a, double b) {
  final x = l + .3963 * a + .2158 * b;
  final y = l - .1056 * a - .0639 * b;
  final z = l - .0895 * a - 1.2915 * b;
  final u = x * x * x;
  final v = y * y * y;
  final w = z * z * z;
  return (
    4.0767 * u - 3.3077 * v + .231 * w,
    -1.2685 * u + 2.6098 * v - .3413 * w,
    -.0042 * u - .7034 * v + 1.7076 * w,
  );
}

/// A cover as the lock screen player needs it.
class LockCover {
  LockCover._({
    required this.picture,
    required this.window,
    required this.tint,
    required this.brightTop,
    required this.brightEnd,
  });

  /// A cover the app drew itself, for a picture of the page.
  LockCover.drawn({
    required this.picture,
    required this.window,
    required this.tint,
  }) : brightTop = false,
       brightEnd = false;

  /// The cover itself.
  final ui.Image picture;

  /// The cover to look at through the time: its dark parts are lighter in
  /// their own colour (on a light page, its bright parts darker), so the time
  /// is readable on any cover.
  final ui.Image window;
  final LockTint tint;

  /// Whether dark icons go on the cover where the status bar lies, and where
  /// the gesture bar does.
  final bool brightTop;
  final bool brightEnd;

  static const _windowSide = 448;

  /// Reads the cover in the file at [path], no larger than [side] pixels on
  /// its short side. Null when it is no picture.
  static Future<LockCover?> read(
    String path, {
    required int side,
    required bool light,
  }) async {
    if (path.isEmpty) return null;
    try {
      final buffer = await ui.ImmutableBuffer.fromFilePath(path);
      final codec = await ui.instantiateImageCodecWithSize(
        buffer,
        getTargetSize: (width, height) {
          final short = math.min(width, height);
          if (short <= side) return const ui.TargetImageSize();
          return ui.TargetImageSize(
            width: (width * side / short).round(),
            height: (height * side / short).round(),
          );
        },
      );
      final picture = (await codec.getNextFrame()).image;
      codec.dispose();
      return await of(picture, light: light);
    } on Object {
      // Not a picture, or a file that is gone: the page does without.
      return null;
    }
  }

  /// Takes over [picture], and disposes it when nothing can be read from it.
  static Future<LockCover?> of(ui.Image picture, {required bool light}) async {
    try {
      final small = await _square(picture, _windowSide);
      final data = await small.toByteData();
      small.dispose();
      final pixels = data!.buffer.asUint8List();
      final read = await Isolate.run(() => readLockCover(pixels, light: light));
      return LockCover._(
        picture: picture,
        window: await _image(read.window, _windowSide),
        tint: read.tint,
        brightTop: read.brightTop,
        brightEnd: read.brightEnd,
      );
    } on Object {
      picture.dispose();
      return null;
    }
  }

  static Future<ui.Image> _square(ui.Image image, int side) {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawImageRect(
      image,
      lockCoverSquare(image),
      ui.Rect.fromLTWH(0, 0, side.toDouble(), side.toDouble()),
      ui.Paint()..filterQuality = ui.FilterQuality.medium,
    );
    final picture = recorder.endRecording();
    return picture.toImage(side, side).whenComplete(picture.dispose);
  }

  static Future<ui.Image> _image(Uint8List pixels, int side) {
    final done = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      pixels,
      side,
      side,
      ui.PixelFormat.rgba8888,
      done.complete,
    );
    return done.future;
  }

  void dispose() {
    picture.dispose();
    window.dispose();
  }
}

/// The square in the middle of [image].
ui.Rect lockCoverSquare(ui.Image image) {
  final side = math.min(image.width, image.height).toDouble();
  return ui.Rect.fromCenter(
    center: ui.Offset(image.width / 2, image.height / 2),
    width: side,
    height: side,
  );
}

/// What the page takes from the [rgba] pixels of a square cover.
({Uint8List window, LockTint tint, bool brightTop, bool brightEnd})
readLockCover(Uint8List rgba, {required bool light}) {
  final count = rgba.length ~/ 4;
  final side = math.sqrt(count).round();
  final linear = Float64List(256);
  for (var i = 0; i < 256; i++) {
    final v = i / 255;
    linear[i] = v <= .04045
        ? v / 12.92
        : math.pow((v + .055) / 1.055, 2.4).toDouble();
  }
  // The roots and powers of every pixel, looked up.
  const steps = 4096;
  final root = Float64List(steps + 1);
  final shown = Uint8List(steps + 1);
  for (var i = 0; i <= steps; i++) {
    final v = i / steps;
    root[i] = math.pow(v, 1 / 3).toDouble();
    shown[i] =
        (255 *
                (v <= .0031308
                    ? 12.92 * v
                    : 1.055 * math.pow(v, 1 / 2.4).toDouble() - .055))
            .round();
  }

  final l = Float32List(count);
  final a = Float32List(count);
  final b = Float32List(count);
  const bins = 72;
  final weight = Float64List(bins);
  final strength = Float64List(bins);
  var coloured = 0;
  for (var i = 0, p = 0; i < count; i++, p += 4) {
    final red = linear[rgba[p]];
    final green = linear[rgba[p + 1]];
    final blue = linear[rgba[p + 2]];
    final x =
        root[((.4122 * red + .5363 * green + .0515 * blue) * steps).round()];
    final y =
        root[((.2119 * red + .6807 * green + .1074 * blue) * steps).round()];
    final z =
        root[((.0883 * red + .2817 * green + .63 * blue) * steps).round()];
    l[i] = .2105 * x + .7936 * y - .0041 * z;
    a[i] = 1.978 * x - 2.4286 * y + .4506 * z;
    b[i] = .0259 * x + .7828 * y - .8087 * z;
    final chroma = math.sqrt(a[i] * a[i] + b[i] * b[i]);
    if (chroma < .035) continue;
    coloured++;
    final turn = math.atan2(b[i], a[i]) / (2 * math.pi) + 1;
    final bin = (turn * bins).floor() % bins;
    final vote = chroma - .025;
    weight[bin] += vote;
    strength[bin] += vote * chroma;
  }

  // The hue with the most colour within 15 degrees of it.
  var tint = lockTintWithoutCover;
  var most = 0.0;
  for (var bin = 0; bin < bins; bin++) {
    var sum = 0.0;
    var chroma = 0.0;
    var lean = 0.0;
    for (var d = -3; d <= 3; d++) {
      final near = weight[(bin + d) % bins];
      sum += near;
      chroma += strength[(bin + d) % bins];
      lean += near * d;
    }
    if (sum <= most) continue;
    most = sum;
    tint = (
      hue: (bin + .5 + lean / sum) / bins * 2 * math.pi,
      chroma: chroma / sum,
    );
  }
  // A few coloured pixels do not colour the page of a gray cover.
  final share = (coloured / count / .05).clamp(0.0, 1.0);
  tint = (hue: tint.hue, chroma: most == 0 ? .012 : tint.chroma * share);

  final pull = math.min(tint.chroma, .15) * (light ? .95 : .72);
  final pullA = pull * math.cos(tint.hue);
  final pullB = pull * math.sin(tint.hue);
  final out = Uint8List(rgba.length);
  int level(double value) => shown[(value.clamp(0.0, 1.0) * steps).round()];
  for (var i = 0, p = 0; i < count; i++, p += 4) {
    final from = l[i];
    final to = light
        ? math.min(from, .3 + .36 * from)
        : math.max(from, .485 + .4 * from);
    // A gray that moved takes a little of the page's hue.
    final chroma = math.sqrt(a[i] * a[i] + b[i] * b[i]);
    final take =
        math.min(1.0, (to - from).abs() * 2.2) * math.max(0, 1 - chroma / .1);
    final (red, green, blue) = _linear(
      to,
      a[i] + pullA * take,
      b[i] + pullB * take,
    );
    out[p] = level(red);
    out[p + 1] = level(green);
    out[p + 2] = level(blue);
    out[p + 3] = 255;
  }

  bool bright(double left, double top, double right, double bottom) {
    var sum = 0.0;
    var seen = 0;
    for (var y = (top * side).floor(); y < (bottom * side).floor(); y += 4) {
      for (var x = (left * side).floor(); x < (right * side).floor(); x += 4) {
        sum += l[y * side + x];
        seen++;
      }
    }
    return seen > 0 && sum / seen > .66;
  }

  return (
    window: out,
    tint: tint,
    brightTop: bright(0, 0, 1, .09),
    brightEnd: bright(.3, .95, .7, 1),
  );
}
