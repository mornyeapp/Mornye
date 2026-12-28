import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Color, Rect;

import 'package:mornye/widgets/lock_player/lock_digits.dart';

/// The size of type the clock's measures are written down in.
const _drawnAt = 120.0;

/// How far a digit reaches over the baseline, and the line around it under it.
const _rise = 90.0;
const _fall = 6.0;

/// How far around the clock its glass looks at what is behind it.
const _reach = 58.0;

/// What a clock of [text] in type of [size] looks through, around its left end
/// on the baseline, and how large a pixel of it is.
({Rect room, double pixel}) lockClockRoom(String text, double size) {
  final s = size / _drawnAt;
  return (
    room: Rect.fromLTRB(
      -_reach * s,
      -(_rise + _reach) * s,
      lockTimeWidth(text, size) + _reach * s,
      (_fall + _reach) * s,
    ),
    pixel: s,
  );
}

/// Two digits stand this much closer together than their widths.
const _closer = 2.24;
const _colonWidth = 26.52;
const _colonMiddle = 12.8;
const _colonRadius = 9.0;
const _colonHeights = [-63.83, -21.0];

/// The width of [text], such as 9:41, in type of [size].
double lockTimeWidth(String text, double size) {
  var width = 0.0;
  for (var i = 0; i < text.length; i++) {
    width += _advance(text, i);
  }
  return width * size / _drawnAt;
}

double _advance(String text, int i) {
  if (text[i] == ':') return _colonWidth;
  final beside = i + 1 < text.length && text[i + 1] != ':';
  return (lockDigitOutlines[text[i]]?.$1 ?? 0) - (beside ? _closer : 0);
}

/// Goes along the outlines of [text] in type of [size], its left end on the
/// baseline at 0, 0.
void lockTimeOutline(
  String text,
  double size, {
  required void Function(double x, double y) move,
  required void Function(
    double x1,
    double y1,
    double x2,
    double y2,
    double x,
    double y,
  )
  curve,
}) {
  final s = size / _drawnAt;
  var x = 0.0;
  for (var i = 0; i < text.length; i++) {
    if (text[i] == ':') {
      // Four curves draw a circle to within a thousandth of its radius.
      const r = _colonRadius;
      const k = r * .5523;
      final cx = (x + _colonMiddle) * s;
      for (final y in _colonHeights) {
        final cy = y * s;
        void quarter(
          double ax,
          double ay,
          double bx,
          double by,
          double px,
          double py,
        ) => curve(
          cx + ax * s,
          cy + ay * s,
          cx + bx * s,
          cy + by * s,
          cx + px * s,
          cy + py * s,
        );
        move(cx + r * s, cy);
        quarter(r, k, k, r, 0, r);
        quarter(-k, r, -r, k, -r, 0);
        quarter(-r, -k, -k, -r, 0, -r);
        quarter(k, -r, r, -k, r, 0);
      }
    } else if (lockDigitOutlines[text[i]] case (_, final outline)) {
      for (final part in outline.split('M').skip(1)) {
        final curves = part.split('C');
        double at(List<String> numbers, int n) =>
            double.parse(numbers[n]) * s + (n.isEven ? x * s : 0);
        final start = curves.first.trim().split(' ');
        move(at(start, 0), at(start, 1));
        for (final next in curves.skip(1)) {
          final to = next.trim().split(' ');
          curve(
            at(to, 0),
            at(to, 1),
            at(to, 2),
            at(to, 3),
            at(to, 4),
            at(to, 5),
          );
        }
      }
    }
    x += _advance(text, i);
  }
}

/// A clock to make of glass, [sharpness] pixels for each unit. [behind] are
/// the RGBA pixels of its [lockClockRoom], [width] in a row.
typedef LockClockOrder = ({
  String text,
  double size,
  double sharpness,
  Uint8List behind,
  int width,
  double hue,
  double strength,
});

/// Pixels to draw at [left] and [top] of the clock's left end on its baseline.
typedef LockGlassPicture = ({
  Uint8List pixels,
  int width,
  int height,
  double left,
  double top,
});

/// The clock of glass, by the measures of the one on an iPhone: the picture
/// behind it soft and lighter, bent in along the edge, with a bright lip on
/// its sides and a thin dark line around.
LockGlassPicture drawLockClock(LockClockOrder order) {
  final (:text, :size, :sharpness, :behind, :width, :hue, :strength) = order;
  final s = size / _drawnAt;
  // Twice as fine as it is shown, so that the lip and the line stay smooth.
  final fine = sharpness * 2;
  final pad = 3.0 * s;
  final left = -pad;
  final top = -_rise * s - pad;
  final across = ((lockTimeWidth(text, size) + 2 * pad) * sharpness).ceil();
  final down = (((_rise + _fall) * s + 2 * pad) * sharpness).ceil();
  final w = across * 2;
  final h = down * 2;
  final depth = _depths(text, size, left, top, fine, w, h);

  final height = behind.length ~/ 4 ~/ width;
  final soft = _blurred(behind, width, height, 6.7);

  final vivid = ((strength - .62) / .38).clamp(0.0, 1.0);
  final keep = 1 - .5 * vivid;
  final (tr, tg, tb) = _hsl(hue, .45 * math.min(1, strength * 1.4), .72);
  final tone = .2126 * tr + .7152 * tg + .0722 * tb;
  final lift = .352 + (.43 - .352) * vivid;
  final lifts = [tr / tone * lift, tg / tone * lift, tb / tone * lift];

  final near = math.max(1, (.45 * fine * s).round());
  double deep(int x, int y) => depth[y.clamp(0, h - 1) * w + x.clamp(0, w - 1)];
  // The sums of the four fine pixels that make one.
  final sums = Float32List(across * down * 4);
  final seen = Float64List(3);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final d = depth[y * w + x];
      if (d < -1.2 * s) continue;
      final sum = ((y >> 1) * across + (x >> 1)) * 4;
      final inside = (.5 + d * fine).clamp(0.0, 1.0);
      final px = (x / fine + left) / s + _reach;
      final py = (y / fine + top) / s + _reach + _rise;
      final d0 = d / s;
      var line = 0.0;
      if (inside < 1) {
        final at =
            (py.floor().clamp(0, height - 1) * width +
                px.floor().clamp(0, width - 1)) *
            3;
        final bright =
            .2126 * soft[at] + .7152 * soft[at + 1] + .0722 * soft[at + 2];
        final t = ((d0 + 1.1) / .4).clamp(0.0, 1.0);
        line = math.min(.5, .1 / math.max(.05, bright)) * t * t * (3 - 2 * t);
      }
      if (inside == 0) {
        sums[sum + 3] += line;
        continue;
      }
      var nx = 0.0;
      var ny = 0.0;
      if (d0 < 6) {
        for (final e in [near, near * 2]) {
          nx -= deep(x + e, y) - deep(x - e, y);
          ny -= deep(x, y + e) - deep(x, y - e);
        }
        final length = math.sqrt(nx * nx + ny * ny);
        if (length > 0) {
          nx /= length;
          ny /= length;
        }
      }
      final edge = (1 - d0 / 5.33).clamp(0.0, 1.0);
      final off = -43.3 * edge * edge;
      final u = (px + nx * off - .5).clamp(0.0, width - 1.01);
      final v = (py + ny * off - .5).clamp(0.0, height - 1.01);
      final ux = u.floor();
      final vy = v.floor();
      final fu = u - ux;
      final fv = v - vy;
      final at = (vy * width + ux) * 3;
      final under = at + width * 3;
      for (var c = 0; c < 3; c++) {
        seen[c] =
            (soft[at + c] * (1 - fu) + soft[at + 3 + c] * fu) * (1 - fv) +
            (soft[under + c] * (1 - fu) + soft[under + 3 + c] * fu) * fv;
      }
      final gray = .2126 * seen[0] + .7152 * seen[1] + .0722 * seen[2];
      final lipAt = (d0 - .5) / .36;
      final lip = math.exp(-lipAt * lipAt) * (.05 + .2 * nx * nx);
      for (var c = 0; c < 3; c++) {
        final g = gray + (seen[c] - gray) * keep;
        var q = lifts[c] + g * (.985 - .13 * g) + lip;
        if (q > .9) q = .9 + .1 * (1 - math.exp(-(q - .9) / .1));
        sums[sum + c] += q * inside;
      }
      sums[sum + 3] += inside + line * (1 - inside);
    }
  }
  final pixels = Uint8List(sums.length);
  for (var i = 0; i < sums.length; i++) {
    pixels[i] = (sums[i] * 63.75).round().clamp(0, 255);
  }
  return (pixels: pixels, width: across, height: down, left: left, top: top);
}

/// How far each pixel lies inside the outline of [text], in units; less than
/// nothing outside, and far away where no edge is near.
Float32List _depths(
  String text,
  double size,
  double left,
  double top,
  double fine,
  int w,
  int h,
) {
  // Straight pieces, in pixels.
  final pieces = <double>[];
  var x0 = 0.0;
  var y0 = 0.0;
  var startX = 0.0;
  var startY = 0.0;
  void to(double x, double y) {
    pieces.addAll([x0, y0, x, y]);
    x0 = x;
    y0 = y;
  }

  void close() {
    if (x0 != startX || y0 != startY) to(startX, startY);
  }

  lockTimeOutline(
    text,
    size,
    move: (x, y) {
      close();
      x0 = startX = (x - left) * fine;
      y0 = startY = (y - top) * fine;
    },
    curve: (x1, y1, x2, y2, x, y) {
      final ax = x0;
      final ay = y0;
      final bx = (x1 - left) * fine;
      final by = (y1 - top) * fine;
      final cx = (x2 - left) * fine;
      final cy = (y2 - top) * fine;
      final dx = (x - left) * fine;
      final dy = (y - top) * fine;
      final long =
          (bx - ax).abs() +
          (by - ay).abs() +
          (cx - bx).abs() +
          (cy - by).abs() +
          (dx - cx).abs() +
          (dy - cy).abs();
      final steps = math.max(2, (math.sqrt(long) * 1.2).ceil());
      for (var i = 1; i <= steps; i++) {
        final t = i / steps;
        final r = 1 - t;
        final p = r * r * r;
        final q = 3 * r * r * t;
        final o = 3 * r * t * t;
        final n = t * t * t;
        to(
          p * ax + q * bx + o * cx + n * dx,
          p * ay + q * by + o * cy + n * dy,
        );
      }
    },
  );
  close();

  // The nearest edge, for the pixels close enough to one to need it.
  final s = size / _drawnAt;
  final reach = 7 * s * fine;
  final far = reach * reach;
  final nearest = Float32List(w * h)..fillRange(0, w * h, far);
  // Each row's crossings tell which pixels lie inside.
  final crossings = List.generate(h, (_) => <double>[]);
  for (var i = 0; i < pieces.length; i += 4) {
    final ax = pieces[i];
    final ay = pieces[i + 1];
    final bx = pieces[i + 2];
    final by = pieces[i + 3];
    final ux = bx - ax;
    final uy = by - ay;
    final long = ux * ux + uy * uy;
    if (long == 0) continue;
    final fromX = math.max(0, (math.min(ax, bx) - reach).floor());
    final toX = math.min(w - 1, (math.max(ax, bx) + reach).ceil());
    final fromY = math.max(0, (math.min(ay, by) - reach).floor());
    final toY = math.min(h - 1, (math.max(ay, by) + reach).ceil());
    for (var y = fromY; y <= toY; y++) {
      final py = y + .5 - ay;
      for (var x = fromX; x <= toX; x++) {
        final px = x + .5 - ax;
        final t = ((px * ux + py * uy) / long).clamp(0.0, 1.0);
        final qx = px - ux * t;
        final qy = py - uy * t;
        final square = qx * qx + qy * qy;
        final at = y * w + x;
        if (square < nearest[at]) nearest[at] = square;
      }
    }
    final low = math.min(ay, by);
    final high = math.max(ay, by);
    final first = math.max(0, (low - .5).ceil());
    for (var y = first; y < h && y + .5 < high; y++) {
      crossings[y].add(ax + ux * (y + .5 - ay) / uy);
    }
  }
  final depth = Float32List(w * h);
  for (var y = 0; y < h; y++) {
    final row = crossings[y]..sort();
    var next = 0;
    for (var x = 0; x < w; x++) {
      while (next < row.length && row[next] < x + .5) {
        next++;
      }
      final distance = math.sqrt(nearest[y * w + x]) / fine;
      depth[y * w + x] = next.isOdd ? distance : -distance;
    }
  }
  return depth;
}

/// A card of glass over the RGBA pixels [behind] it, [width] in a row.
typedef LockCardOrder = ({Uint8List behind, int width, double radius});

/// What shows through the card: soft, and bent in along its rim.
Uint8List drawLockCard(LockCardOrder order) {
  final (:behind, :width, :radius) = order;
  final height = behind.length ~/ 4 ~/ width;
  final bent = Uint8List(behind.length);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final px = x + .5 - width / 2;
      final py = y + .5 - height / 2;
      final qx = px.abs() - (width / 2 - radius);
      final qy = py.abs() - (height / 2 - radius);
      var nx = 0.0;
      var ny = 0.0;
      double out;
      if (qx > 0 && qy > 0) {
        final length = math.sqrt(qx * qx + qy * qy);
        out = length - radius;
        nx = qx / length * px.sign;
        ny = qy / length * py.sign;
      } else {
        out = math.max(qx, qy) - radius;
        qx > qy ? nx = px.sign : ny = py.sign;
      }
      final t = (1 + out / 24).clamp(0.0, 1.0);
      final off = -23 * t * t * t;
      final u = (x + nx * off).round().clamp(0, width - 1);
      final v = (y + ny * off).round().clamp(0, height - 1);
      final from = (v * width + u) * 4;
      final to = (y * width + x) * 4;
      bent
        ..[to] = behind[from]
        ..[to + 1] = behind[from + 1]
        ..[to + 2] = behind[from + 2];
    }
  }
  final soft = _blurred(bent, width, height, 7);
  final pixels = Uint8List(behind.length);
  for (var i = 0, p = 0; p < pixels.length; i += 3, p += 4) {
    final gray = .2126 * soft[i] + .7152 * soft[i + 1] + .0722 * soft[i + 2];
    for (var c = 0; c < 3; c++) {
      final value = gray + (soft[i + c] - gray) * 1.08;
      pixels[p + c] = (value * 255).round().clamp(0, 255);
    }
    pixels[p + 3] = 255;
  }
  return pixels;
}

/// The red, green and blue of [rgba], each from 0 to 1 and blurred by [by]
/// pixels. The picture goes on past its edges as it ends there.
Float32List _blurred(Uint8List rgba, int width, int height, double by) {
  final from = Float32List(width * height * 3);
  for (var i = 0, p = 0; p < rgba.length; i += 3, p += 4) {
    from[i] = rgba[p] / 255;
    from[i + 1] = rgba[p + 1] / 255;
    from[i + 2] = rgba[p + 2] / 255;
  }
  return lockBlur(from, width, height, 3, by);
}

/// Blurs [pixels] of [channels] values each by [by] pixels.
Float32List lockBlur(
  Float32List pixels,
  int width,
  int height,
  int channels,
  double by,
) {
  final reach = (by * 3).ceil();
  final weights = Float64List(reach + 1);
  var sum = 0.0;
  for (var i = 0; i <= reach; i++) {
    weights[i] = math.exp(-i * i / (2 * by * by));
    sum += i == 0 ? weights[i] : 2 * weights[i];
  }
  for (var i = 0; i <= reach; i++) {
    weights[i] /= sum;
  }
  Float32List along(Float32List from, int count, int step, int rows, int skip) {
    final to = Float32List(from.length);
    for (var row = 0; row < rows; row++) {
      for (var i = 0; i < count; i++) {
        final at = (row * skip + i * step) * channels;
        for (var c = 0; c < channels; c++) {
          var value = from[at + c] * weights[0];
          for (var k = 1; k <= reach; k++) {
            final before = (row * skip + math.max(0, i - k) * step) * channels;
            final after =
                (row * skip + math.min(count - 1, i + k) * step) * channels;
            value += (from[before + c] + from[after + c]) * weights[k];
          }
          to[at + c] = value;
        }
      }
    }
    return to;
  }

  return along(along(pixels, width, 1, height, width), height, width, width, 1);
}

/// Red, green and blue of a [hue] from 0 to 1.
(double, double, double) _hsl(double hue, double strength, double lightness) {
  double part(int o) {
    final k = (o + hue * 12) % 12;
    return lightness -
        strength *
            math.min(lightness, 1 - lightness) *
            math.max(-1, math.min(math.min(k - 3, 9 - k), 1));
  }

  return (part(0), part(8), part(4));
}

/// A cover's main hue, from 0 to 1, how strong that is, how bright the cover
/// is on the whole and where it is brightest, and the colour it has there.
typedef LockTone = ({
  double hue,
  double strength,
  double mean,
  double high,
  (double, double, double) glare,
});

/// What the page takes from the pixels of a square cover: two soft pictures of
/// it for the background, the second a disc that fades out at its edge.
typedef LockGroundPixels = ({
  Uint8List whole,
  Uint8List disc,
  int side,
  LockTone tone,
});

/// The disc's picture is this much larger than the disc.
const lockDiscRoom = 1.44;

LockGroundPixels readLockGround(Uint8List rgba) {
  const side = 144;
  final count = rgba.length ~/ 4;
  final wide = math.sqrt(count).round();

  // The cover in small, each pixel the middle of those it stands for.
  Float32List small(int to) {
    final out = Float32List(to * to * 4);
    for (var y = 0; y < to; y++) {
      final y0 = y * wide ~/ to;
      final y1 = math.max(y0 + 1, (y + 1) * wide ~/ to);
      for (var x = 0; x < to; x++) {
        final x0 = x * wide ~/ to;
        final x1 = math.max(x0 + 1, (x + 1) * wide ~/ to);
        final at = (y * to + x) * 4;
        for (var v = y0; v < y1; v++) {
          for (var u = x0; u < x1; u++) {
            final p = (v * wide + u) * 4;
            out[at] += rgba[p];
            out[at + 1] += rgba[p + 1];
            out[at + 2] += rgba[p + 2];
          }
        }
        final all = (y1 - y0) * (x1 - x0) * 255;
        out[at] /= all;
        out[at + 1] /= all;
        out[at + 2] /= all;
        out[at + 3] = 1;
      }
    }
    return out;
  }

  Uint8List shown(Float32List from) {
    final to = Uint8List(from.length);
    for (var p = 0; p < from.length; p += 4) {
      final alpha = from[p + 3];
      final gray = .213 * from[p] + .715 * from[p + 1] + .072 * from[p + 2];
      for (var c = 0; c < 3; c++) {
        final value = gray + (from[p + c] - gray) * 1.18;
        to[p + c] = (value.clamp(0.0, alpha) * 255).round();
      }
      to[p + 3] = (alpha * 255).round();
    }
    return to;
  }

  final whole = small(side);
  final disc = Float32List(side * side * 4);
  final within = side / lockDiscRoom;
  final edge = (side - within) / 2;
  final inner = small(within.round());
  final inners = within.round();
  for (var y = 0; y < inners; y++) {
    for (var x = 0; x < inners; x++) {
      final dx = x + .5 - inners / 2;
      final dy = y + .5 - inners / 2;
      final alpha = (inners / 2 - math.sqrt(dx * dx + dy * dy) + .5).clamp(
        0.0,
        1.0,
      );
      if (alpha == 0) continue;
      final to = ((y + edge.floor()) * side + x + edge.floor()) * 4;
      final from = (y * inners + x) * 4;
      for (var c = 0; c < 4; c++) {
        disc[to + c] = inner[from + c] * alpha;
      }
    }
  }

  return (
    whole: shown(lockBlur(whole, side, side, 4, side * .05)),
    disc: shown(lockBlur(disc, side, side, 4, within * .075)),
    side: side,
    tone: _toneOf(small(24)),
  );
}

/// The tone of a cover that is all of one colour.
LockTone lockToneOf(double red, double green, double blue) => _toneOf(
  Float32List(24 * 24 * 4)..setAll(0, [
    for (var i = 0; i < 24 * 24; i++) ...[red, green, blue, 1],
  ]),
);

/// By the hue that most of the colour in [pixels] is of.
LockTone _toneOf(Float32List pixels) {
  const bins = 24;
  final votes = List.generate(bins, (_) => Float64List(4));
  final levels = <(double, int)>[];
  for (var p = 0; p < pixels.length; p += 4) {
    final (h, s, l) = _toHsl(pixels[p], pixels[p + 1], pixels[p + 2]);
    final weight = s * s * (1 - (l - .5).abs());
    final bin = votes[math.min(bins - 1, (h * bins).floor())];
    bin[0] += weight;
    for (var c = 0; c < 3; c++) {
      bin[c + 1] += pixels[p + c] * weight;
    }
    levels.add((_brightness(pixels[p], pixels[p + 1], pixels[p + 2]), p));
  }
  final most = votes.reduce((a, b) => b[0] > a[0] ? b : a);
  // A few coloured pixels do not colour a gray cover.
  final (hue, strength, _) = most[0] < 2
      ? (0.0, 0.0, 0.0)
      : _toHsl(most[1] / most[0], most[2] / most[0], most[3] / most[0]);
  levels.sort((a, b) => a.$1.compareTo(b.$1));
  final bright = levels.sublist(levels.length * 9 ~/ 10);
  double shine(int c) =>
      bright.fold(0.0, (sum, one) => sum + pixels[one.$2 + c]) / bright.length;
  return (
    hue: hue,
    strength: strength,
    mean: levels.fold(0.0, (sum, one) => sum + one.$1) / levels.length,
    high: bright.first.$1,
    glare: (shine(0), shine(1), shine(2)),
  );
}

/// How bright a colour is, as the contrast rules for the web count it.
double _brightness(double red, double green, double blue) {
  double linear(double v) =>
      v <= .04045 ? v / 12.92 : math.pow((v + .055) / 1.055, 2.4).toDouble();
  return .2126 * linear(red) + .7152 * linear(green) + .0722 * linear(blue);
}

(double, double, double) _toHsl(double r, double g, double b) {
  final most = math.max(r, math.max(g, b));
  final least = math.min(r, math.min(g, b));
  final range = most - least;
  final l = (most + least) / 2;
  if (range < .002) return (0, 0, l);
  final sixth = most == r
      ? (g - b) / range
      : most == g
      ? (b - r) / range + 2
      : (r - g) / range + 4;
  return ((sixth / 6 + 1) % 1, range / (1 - (2 * l - 1).abs()), l);
}

/// Where down the page the colours of [lockShade] stand.
const lockShadeStops = [0.0, .34, .62, 1.0];

/// What the page is multiplied by, so that white words over a cover of this
/// [tone] keep their contrast. [sharp] is 1 where the cover itself fills the
/// page, 0 where soft ones do.
List<Color> lockShade(LockTone tone, double sharp) {
  final (:hue, :strength, :mean, :high, :glare) = tone;
  final light = math.max(.1, mean * .75 + high * .15 + .03);
  final shade = (1 - math.pow(.1 / light, .46)).clamp(.16, .62).toDouble();
  Color dark(double soft, double sharply, {double contrast = 3.4}) {
    final by = soft + (sharply - soft) * sharp;
    final s = math.min(strength, .62);
    final (red, green, blue) = _hsl(
      hue,
      s,
      1 - by * (1 - .2 * strength) - s * .06 * by,
    );
    // A bright yellow or green takes more than its share of black.
    final seen = _brightness(red * glare.$1, green * glare.$2, blue * glare.$3);
    final k = math
        .pow(
          math.min(1, (1.05 / contrast - .05) / math.max(seen, .001)),
          1 / 2.3,
        )
        .toDouble();
    return Color.from(alpha: 1, red: red * k, green: green * k, blue: blue * k);
  }

  return [
    dark(shade, shade * .95),
    // No words stand there.
    dark(shade, shade * .72, contrast: 3.4 - 1.2 * sharp),
    dark(shade, shade * .85 + .05),
    dark(shade + .05, shade + .18),
  ];
}
