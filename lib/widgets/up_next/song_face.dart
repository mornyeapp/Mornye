import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/widgets.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';

/// Where one song is drawn and how large: as the whole player, the playing
/// card, a row that waits or a small cover among the played ones. Any two
/// can turn into each other.
@immutable
class SongFace {
  const SongFace({
    required this.box,
    required this.topCorner,
    required this.bottomCorner,
    required this.cover,
    required this.coverCorner,
    this.shape = 0,
    this.roundness = 0,
    this.fade = 0,
    required this.words,
    required this.wordsWidth,
    required this.titleSize,
    required this.artistDrop,
    required this.artistSize,
  });

  /// The surface under the song and its corners.
  final Rect box;
  final double topCorner;
  final double bottomCorner;

  /// The cover: a box with corners, or for [shape] 1 the song's own shape
  /// in it, which [roundness] smooths into a circle.
  final Rect cover;
  final double coverCorner;
  final double shape;
  final double roundness;

  /// How much a cover that fills the screen fades out at its foot.
  final double fade;

  /// The start of the title's first line, on its baseline.
  final Offset words;
  final double wordsWidth;
  final double titleSize;

  /// How far under the title's baseline the artist's is.
  final double artistDrop;
  final double artistSize;

  /// [b]'s cover can run ahead or behind at [coverAt].
  static SongFace lerp(SongFace a, SongFace b, double t, {double? coverAt}) {
    double mix(double from, double to) => from + (to - from) * t;
    final c = coverAt ?? t;
    return SongFace(
      box: Rect.lerp(a.box, b.box, t)!,
      topCorner: mix(a.topCorner, b.topCorner),
      bottomCorner: mix(a.bottomCorner, b.bottomCorner),
      cover: Rect.lerp(a.cover, b.cover, c)!,
      coverCorner: lerpDouble(a.coverCorner, b.coverCorner, c)!,
      shape: lerpDouble(a.shape, b.shape, c)!,
      roundness: lerpDouble(a.roundness, b.roundness, c)!,
      fade: lerpDouble(a.fade, b.fade, c)!,
      words: Offset.lerp(a.words, b.words, t)!,
      wordsWidth: mix(a.wordsWidth, b.wordsWidth),
      titleSize: mix(a.titleSize, b.titleSize),
      artistDrop: mix(a.artistDrop, b.artistDrop),
      artistSize: mix(a.artistSize, b.artistSize),
    );
  }

  SongFace shift(Offset by) => SongFace(
    box: box.shift(by),
    topCorner: topCorner,
    bottomCorner: bottomCorner,
    cover: cover.shift(by),
    coverCorner: coverCorner,
    shape: shape,
    roundness: roundness,
    fade: fade,
    words: words + by,
    wordsWidth: wordsWidth,
    titleSize: titleSize,
    artistDrop: artistDrop,
    artistSize: artistSize,
  );

  RRect get surface {
    final most = math.max(0.0, box.shortestSide / 2);
    return RRect.fromRectAndCorners(
      box,
      topLeft: Radius.circular(topCorner.clamp(0, most)),
      topRight: Radius.circular(topCorner.clamp(0, most)),
      bottomLeft: Radius.circular(bottomCorner.clamp(0, most)),
      bottomRight: Radius.circular(bottomCorner.clamp(0, most)),
    );
  }

  /// How far the cover has left its box for the shape: it first shrinks as
  /// a box, whose corners an outline of points would cut.
  double get _shaped {
    final t = ((shape - .3) / .7).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  /// The cover's box while it has no shape of its own yet.
  RRect? get coverBox => _shaped > 0
      ? null
      : RRect.fromRectAndRadius(
          cover,
          Radius.circular(
            coverCorner.clamp(0.0, math.max(0.0, cover.shortestSide / 2)),
          ),
        );

  /// How large the picture is drawn: it reaches past its box for a shape,
  /// whose waves do too.
  double get picture => cover.longestSide * (1 + .06 * _shaped);

  /// The cover's outline toward [outline], turned by [turn].
  Path coverPath(SoftOutline outline, double turn) {
    final shaped = _shaped;
    final radii = outline.radii;
    final count = radii.length;
    final half = cover.shortestSide / 2;
    final steps = turn / (math.pi * 2) * count;
    final whole = steps.floor();
    final part = steps - whole;
    final points = List<double>.filled(count, 0);
    for (var i = 0; i < count; i++) {
      final from = radii[(i - whole) % count];
      final before = radii[(i - whole - 1) % count];
      final own = (from + (before - from) * part) * half;
      final soft = own + (half * .97 - own) * roundness;
      points[i] = shaped >= 1
          ? soft
          : _boxRadius(i / count * math.pi * 2) * (1 - shaped) + soft * shaped;
    }
    return softPath(points).shift(cover.center);
  }

  /// From the cover's middle to the edge of its rounded box, [angle]
  /// clockwise from the top.
  double _boxRadius(double angle) {
    final x = math.sin(angle).abs();
    final y = math.cos(angle).abs();
    final w = cover.width / 2;
    final h = cover.height / 2;
    final corner = coverCorner.clamp(0.0, math.min(w, h));
    final edge = math.min(
      x < 1e-6 ? double.infinity : w / x,
      y < 1e-6 ? double.infinity : h / y,
    );
    final cx = w - corner;
    final cy = h - corner;
    if (x * edge <= cx || y * edge <= cy) return edge;
    final along = x * cx + y * cy;
    final inside = along * along - (cx * cx + cy * cy - corner * corner);
    return along + math.sqrt(math.max(0, inside));
  }
}

const _shapes = [
  SoftShape.cookie9,
  SoftShape.cookie6,
  SoftShape.clover,
  SoftShape.flower,
  SoftShape.cookie7,
  SoftShape.sun,
  SoftShape.cookie4,
  SoftShape.puff,
  SoftShape.cookie12,
  SoftShape.hexagon,
];

/// The shape a song's cover takes while it plays: one for each artist, the
/// same every time.
SoftShape songShapeOf(String artist) {
  var sum = 7;
  for (final unit in artist.trim().toLowerCase().codeUnits) {
    sum = (sum * 31 + unit) & 0x3fffffff;
  }
  return _shapes[sum % _shapes.length];
}
