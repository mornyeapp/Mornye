import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';

/// Light on what a player draws: the grooves of a record, the sheen of a CD
/// and its mirror, and the grain of paper.
enum LookTexture { vinyl, sheen, mirror, grain }

/// Works the textures out once, away from the interface, and keeps them.
abstract final class LookTextures {
  static final _images = <LookTexture, ui.Image>{};
  static final _asked = <LookTexture>{};

  /// Tells when another texture is there.
  static final ready = ChangeNotifier();

  static ui.Image? of(LookTexture texture) {
    final image = _images[texture];
    if (image == null && _asked.add(texture)) unawaited(_make(texture));
    return image;
  }

  static int _side(LookTexture texture) => switch (texture) {
    LookTexture.vinyl => 960,
    LookTexture.sheen || LookTexture.mirror => 640,
    LookTexture.grain => 160,
  };

  static Future<void> _make(LookTexture texture) async {
    final side = _side(texture);
    try {
      final pixels = await Isolate.run(() => lookTexturePixels(texture, side));
      final done = Completer<ui.Image>();
      ui.decodeImageFromPixels(
        pixels,
        side,
        side,
        ui.PixelFormat.rgba8888,
        done.complete,
      );
      _images[texture] = await done.future;
      // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
      ready.notifyListeners();
    } catch (error) {
      debugPrint('LookTextures: $error');
      _asked.remove(texture);
    }
  }
}

double _random(int seed) {
  var s = seed & 0xffffffff;
  s = ((s ^ (s >> 15)) * 0x2c1b3c6d) & 0xffffffff;
  s = ((s ^ (s >> 12)) * 0x297a2d39) & 0xffffffff;
  return (s ^ (s >> 15)) / 4294967296;
}

double _bell(double a, double w) => math.exp(-(a * a) / (w * w));
double _turned(double a) => math.atan2(math.sin(a), math.cos(a));

/// Where a record has a smooth gap between two songs, of its radius.
const lookRecordGaps = [.52, .655, .8];

/// [texture] as premultiplied RGBA, [side] pixels wide and tall.
@visibleForTesting
Uint8List lookTexturePixels(LookTexture texture, int side) {
  final out = Uint8List(side * side * 4);
  // The light depends on the angle alone and the grooves on the distance
  // alone, so both are read from tables.
  const angles = 2048;
  const rings = 2048;
  final light = Float64List(angles + 1);
  final near = Float64List(angles + 1);
  for (var i = 0; i <= angles; i++) {
    final a = i / angles * math.pi * 2 - math.pi;
    final d1 = _turned(a + (texture == LookTexture.vinyl ? .95 : 1));
    final d2 = _turned(a - (texture == LookTexture.vinyl ? 2.2 : 2.14));
    near[i] = d1.abs() < d2.abs() ? d1 : d2;
    light[i] = switch (texture) {
      LookTexture.vinyl =>
        _bell(d1, .2) * .5 +
            _bell(d1, .55) * .13 +
            _bell(d2, .24) * .4 +
            _bell(d2, .6) * .12 +
            _bell(_turned(a - .5), .1) * .1,
      _ =>
        _bell(d1, .2) * .42 +
            _bell(d1, .7) * .12 +
            _bell(d2, .24) * .34 +
            _bell(d2, .75) * .1,
    };
  }
  final grooves = Float64List(rings + 1);
  final loud = Float64List(rings + 1);
  if (texture == LookTexture.vinyl) {
    for (var i = 0; i <= rings; i++) {
      final r = i / rings;
      final at = r * 420;
      final k = at.floor();
      final a = _random(k * 7 + 3);
      grooves[i] = a + (_random(k * 7 + 10) - a) * (at - k);
      loud[i] = .55 + .45 * _random((r * 46).floor() + 91);
    }
  }
  void put(int at, double r, double g, double b, double a) {
    final alpha = a.clamp(0.0, 1.0);
    int channel(double value) => (value.clamp(0.0, 1.0) * alpha * 255).round();
    out[at] = channel(r);
    out[at + 1] = channel(g);
    out[at + 2] = channel(b);
    out[at + 3] = (alpha * 255).round();
  }

  for (var y = 0; y < side; y++) {
    for (var x = 0; x < side; x++) {
      final at = (y * side + x) * 4;
      if (texture == LookTexture.grain) {
        final v = _random(x * 733 + y * 9973);
        put(at, v, v, v, .07);
        continue;
      }
      final dx = (x + .5) / side * 2 - 1;
      final dy = (y + .5) / side * 2 - 1;
      final r = math.sqrt(dx * dx + dy * dy);
      if (r > 1) continue;
      final turn = ((math.atan2(dy, dx) + math.pi) / (math.pi * 2) * angles)
          .round();
      final h = light[turn];
      final edge = ((1 - r) * side / 2).clamp(0.0, 1.0);
      switch (texture) {
        case LookTexture.vinyl:
          final ring = (r * rings).round();
          final g = grooves[ring];
          final l = loud[ring];
          final run = r < .415;
          final gap = lookRecordGaps.any((gap) => (r - gap).abs() < .0045);
          double v;
          if (r > .968) {
            v = .055 + _bell(r - .984, .009) * (.16 + h * .7);
          } else {
            v = .05 + (run ? .012 : (g - .5) * .03 * l);
            v += run
                ? h * .55
                : gap
                ? h * .3 + .02
                : h * (.42 + .58 * g) * l;
          }
          put(at, v, v * .99, v * 1.02, edge);
        case LookTexture.sheen:
          if (r < .13) continue;
          final d = near[turn];
          if (r > .21 && r < .325) {
            final t = d * 3.2 + r * 14;
            put(
              at,
              .62 + .3 * math.cos(t),
              .62 + .3 * math.cos(t - 2.1),
              .62 + .3 * math.cos(t + 2.1),
              math.min(1, _bell(d, .75) * .6) * edge,
            );
          } else {
            put(at, 1, 1, 1, h * edge);
          }
        case LookTexture.mirror:
          if (r < .325) continue;
          final d = near[turn];
          final m = _bell(d, .62) * .3;
          final t = d * 4.4 + r * 5.2;
          final l = .7 + .1 * _bell(d, .16) + .025 * math.sin(r * 160);
          put(
            at,
            l + m * math.cos(t),
            l + m * math.cos(t - 2.1),
            l + .02 + m * math.cos(t + 2.1),
            edge,
          );
        case LookTexture.grain:
      }
    }
  }
  return out;
}
