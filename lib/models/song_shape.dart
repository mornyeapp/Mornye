import 'dart:math' as math;

/// The outline a song draws while the app listens to it: a petal for every
/// beat of a round of four seconds, the same on three sides.
class SongShape {
  const SongShape(this.petals);

  /// Where a petal stands in the round and how far it comes out, both from
  /// 0 to 1, in the order of the round.
  final List<({double at, double height})> petals;

  /// Seconds in a round.
  static const round = 4.0;
  static const sides = 3;

  /// The points of one side, and of the whole outline.
  static const sidePoints = 64;
  static const points = sidePoints * sides;

  /// The radius of the outline where nothing was heard.
  static const base = .62;

  /// How far a petal reaches beside it, as a share of the round.
  static const _reach = .16;

  /// A shape for a song that was identified before shapes were kept. The
  /// same [key] always gives the same one.
  factory SongShape.fromKey(String key) {
    var hash = 0x811c9dc5;
    for (final unit in key.codeUnits) {
      hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
    }
    final random = math.Random(hash);
    final count = const [2, 3, 3, 4, 4][random.nextInt(5)];
    final strongest = random.nextInt(count);
    return SongShape([
      for (var i = 0; i < count; i++)
        (
          at: (i + .5 + (random.nextDouble() - .5) * .36) / count,
          height: i == strongest ? 1 : .3 + random.nextDouble() * .62,
        ),
    ]);
  }

  /// Positions and heights in turn, in hundredths.
  static SongShape? fromJson(Object? value) {
    if (value is! List || value.length < 4 || value.length.isOdd) return null;
    final petals = <({double at, double height})>[];
    for (var i = 0; i < value.length; i += 2) {
      final (at, height) = (value[i], value[i + 1]);
      if (at is! num || height is! num) return null;
      petals.add((
        at: (at / 100).clamp(0.0, .99),
        height: (height / 100).clamp(0.0, 1.0),
      ));
    }
    petals.sort((a, b) => a.at.compareTo(b.at));
    return SongShape(petals);
  }

  List<int> toJson() => [
    for (final petal in petals) ...[
      (petal.at * 100).round() % 100,
      (petal.height * 100).round(),
    ],
  ];

  /// How far one side comes out along the round, 0 to 1: round petals with a
  /// soft valley between two that stand close.
  List<double> get side {
    if (petals.isEmpty) return List.filled(sidePoints, 0);
    final count = petals.length;
    var values = List<double>.generate(sidePoints, (i) {
      final at = i / sidePoints;
      var best = 0.0;
      for (var p = 0; p < count; p++) {
        final petal = petals[p];
        final along = (at - petal.at + 1.5) % 1 - .5;
        final next = petals[(p + (along > 0 ? 1 : count - 1)) % count];
        var gap = count == 1
            ? 1.0
            : (along > 0 ? next.at - petal.at : petal.at - next.at) % 1;
        if (gap == 0) gap = 1;
        final reach = math.min(gap / 2, _reach);
        final way = along.abs() / reach;
        if (way >= 1) continue;
        final low = gap / 2 <= _reach
            ? math.min(petal.height, next.height) * .22
            : 0.0;
        final round = math.sqrt(1 - math.pow(way, 2.3));
        best = math.max(best, low + (petal.height - low) * round);
      }
      return best;
    });
    for (var pass = 0; pass < 9; pass++) {
      values = [
        for (var i = 0; i < sidePoints; i++)
          (values[(i + sidePoints - 1) % sidePoints] +
                  values[i] * 2 +
                  values[(i + 1) % sidePoints]) /
              4,
      ];
    }
    return values;
  }

  /// The whole outline as distances from its middle, clockwise from the top.
  List<double> get radii => outline(side);

  static List<double> outline(List<double> side) => [
    for (var i = 0; i < points; i++) base + (1 - base) * side[i % sidePoints],
  ];
}
