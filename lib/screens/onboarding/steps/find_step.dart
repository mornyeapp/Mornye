import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/onboarding/onboarding_stage.dart';
import 'package:mornye/screens/onboarding/onboarding_step.dart';

/// A wall of covers that fills the screen. Every letter that is typed takes
/// away what does not match, until one song is left.
class FindStep extends OnboardingStep {
  FindStep(super.host);

  static const _dark = Color(0xFF101513);
  static const _gap = 106.0;
  static const _rows = 12;
  static const _tilt = -9 * math.pi / 180;
  static const _query = 'Starlight';

  /// When the last wrong cover is gone and the song moves to the middle.
  static const _foundAfter = 2.2;
  static const _shapes = [
    SoftShape.cookie4,
    SoftShape.circle,
    SoftShape.flower,
    SoftShape.roundSquare,
    SoftShape.clover,
    SoftShape.cookie9,
    SoftShape.hexagon,
    SoftShape.puff,
    SoftShape.arch,
    SoftShape.sun,
    SoftShape.circle,
    SoftShape.heart,
  ];
  static const _around = [
    SoftShape.clover,
    SoftShape.sun,
    SoftShape.heart,
    SoftShape.flower,
    SoftShape.cookie4,
    SoftShape.circle,
  ];
  static const _aroundColors = [
    Color(0xFFFA7BA5),
    Color(0xFFFFCB2F),
    Color(0xFFC3B3FF),
  ];

  static final _tiles = () {
    final random = math.Random(11);
    return [
      for (var column = 0; column < 7; column++)
        for (var row = 0; row < _rows; row++)
          (
            column: column,
            row: row,
            cover: 1 + (column * 7 + row * 5 + 4) % (SampleMusic.covers - 1),
            shape: _shapes[(column * 3 + row * 4) % _shapes.length],
            goes: random.nextDouble(),
          ),
    ];
  }();

  @override
  OnboardingPage get page => OnboardingPage.find;
  @override
  Color get background => _dark;
  @override
  Color get ink => const Color(0xFFECF6F0);
  @override
  (Color, Color) get echo => (const Color(0xFFFA7BA5), const Color(0xFF6B52D6));
  @override
  String get title => l10n.onboardingFindTitle;
  @override
  String get message => l10n.onboardingFindMessage;

  double get _time => stage.still ? 9 : time;

  /// The middle of a tile on the wall, whose columns run in turns up and
  /// down until the song is found.
  Offset _placeOf(int column, int row, double t) {
    final run = 30 * (t < 1.9 ? t : 1.9 + (1 - math.exp(-(t - 1.9) * 5)) / 5);
    const length = _rows * _gap;
    final along =
        (row * _gap + (column.isOdd ? run : -run) + (column - 1) * 37) %
            length -
        _gap;
    final x = (column - 3) * _gap;
    final y = along - 290 - 3 * _gap;
    return Offset(
      206 + x * math.cos(_tilt) - y * math.sin(_tilt),
      560 + x * math.sin(_tilt) + y * math.cos(_tilt),
    );
  }

  /// The song: where it is on the wall, and then in the middle.
  @override
  HeroPose? get hero {
    final t = _time;
    if (t < _foundAfter) return null;
    final come = stage.still ? 1.0 : springAt(t - _foundAfter, stiffness: 105);
    final settled = come.clamp(0.0, 1.0);
    final from = _placeOf(3, 5, _foundAfter);
    return HeroPose(
      mix(from.dx, 206, come),
      mix(from.dy, 268, come) - math.sin(settled * math.pi) * 30,
      mix(103, 192, come),
      mix(20, 34, settled),
      turn: _tilt * (1 - come),
    );
  }

  @override
  void paintShapes(ShapeBrush brush) {
    final t = _time;
    if (t < _foundAfter + 1.2) _paintWall(brush, t);
    _paintShade(brush.canvas, t);
    final since = t - _foundAfter;
    if (since < 0) return;
    final x = frame.x(206);
    final y = frame.y(268);
    final drift = stage.still ? 0.0 : stage.now;
    brush.fill(
      const Color(0xFF5A44C4),
      SoftShape.cookie9,
      x,
      y,
      144 *
          frame.scale *
          stage.rise(since, after: .1, stiffness: 90, damping: .6),
      drift * .1,
    );
    for (final (i, shape) in _around.indexed) {
      final come = stage.rise(
        since,
        after: .34 + i * .05,
        stiffness: 120,
        damping: .58,
      );
      final angle = i / 6 * math.pi * 2 + drift * .08 + (1 - come) * 1.2;
      final distance = 162 * come * frame.scale;
      brush.fill(
        _aroundColors[i % 3],
        shape,
        x + math.sin(angle) * distance,
        y - math.cos(angle) * distance,
        18 * come * frame.scale,
        shape == SoftShape.heart ? math.sin(drift) * .15 : drift * .2,
      );
    }
  }

  void _paintWall(ShapeBrush brush, double t) {
    // The wall runs from edge to edge on every screen.
    final scale = math.max(frame.scale, stage.width / 412);
    final still = math.min(t, _foundAfter + .3);
    for (final tile in _tiles) {
      final won = tile.column == 3 && tile.row == 5;
      final come = stage.rise(
        t,
        after: .05 + (tile.column + tile.row) * .026,
        stiffness: 170,
      );
      final goes = 1.02 + tile.goes * .95;
      final left = won
          ? (t < _foundAfter ? 1.0 : 0.0)
          : 1 - easeOut(segment(t, goes, goes + .3));
      final size = come * left;
      if (size < .06) continue;
      final at = _placeOf(
        tile.column,
        tile.row,
        won ? math.min(t, _foundAfter) : still,
      );
      final x = frame.centerX + (at.dx - 206) * scale;
      final y = frame.y(at.dy);
      if (y < -80 || y > stage.height + 80) continue;
      if (x < -80 || x > stage.width + 80) continue;
      final grow = won ? 1 + .1 * smooth(segment(t, 1.7, 2.1)) : 1.0;
      if (won) {
        brush.canvas
          ..save()
          ..translate(x, y)
          ..rotate(_tilt)
          ..scale(size * grow * frame.scale);
        brush.tile(0, Offset.zero, 94, 20);
        brush.canvas.restore();
      } else {
        brush.cover(
          tile.cover,
          tile.shape,
          x,
          y,
          47 * size * scale,
          turn: _tilt + (1 - left) * 2.1,
        );
      }
    }
  }

  /// Keeps the words and the button readable over the wall.
  void _paintShade(Canvas canvas, double t) {
    final width = stage.width + 180;
    void shade(Rect rect, List<Color> colors, List<double> stops, bool up) =>
        canvas.drawRect(
          rect,
          Paint()
            ..shader = LinearGradient(
              begin: up ? Alignment.bottomCenter : Alignment.topCenter,
              end: up ? Alignment.topCenter : Alignment.bottomCenter,
              colors: colors,
              stops: stops,
            ).createShader(rect),
        );
    if (stage.sideBySide) {
      final rect = Rect.fromLTWH(-90, 0, stage.width * .62 + 90, stage.height);
      canvas.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            colors: [
              _dark.withValues(alpha: .85),
              _dark.withValues(alpha: .85),
              _dark.withValues(alpha: 0),
            ],
            stops: const [0, .7, 1],
          ).createShader(rect),
      );
      return;
    }
    shade(
      Rect.fromLTWH(-90, 0, width, frame.top + 120),
      [
        _dark.withValues(alpha: .85),
        _dark.withValues(alpha: .85),
        _dark.withValues(alpha: 0),
      ],
      const [0, .58, 1],
      false,
    );
    shade(
      Rect.fromLTWH(-90, stage.height - 230, width, 230),
      [
        _dark.withValues(alpha: .82),
        _dark.withValues(alpha: .75),
        _dark.withValues(alpha: 0),
      ],
      const [0, .42, 1],
      true,
    );
  }

  @override
  void paintScene(ShapeBrush brush) {
    final t = _time;
    _paintField(brush, t);
    final come = stage.rise(
      t,
      after: _foundAfter + .3,
      stiffness: 190,
      damping: .65,
    );
    final opacity = (come * 1.5).clamp(0.0, 1.0);
    brush
      ..text(
        SampleMusic.title(0),
        Offset(206, 482 + (1 - come) * 40),
        size: 30,
        color: ink,
        weight: FontWeight.w700,
        tracking: -.03,
        anchor: .5,
        opacity: opacity,
      )
      ..text(
        SampleMusic.artist(0),
        Offset(206, 522 + (1 - come) * 40),
        size: 17,
        color: ink,
        weight: FontWeight.w500,
        anchor: .5,
        opacity: opacity * .75,
      );
  }

  void _paintField(ShapeBrush brush, double t) {
    final canvas = brush.canvas;
    final come = stage.rise(t, after: .1, stiffness: 170);
    final opacity = (come * 2).clamp(0.0, 1.0);
    if (opacity <= .01) return;
    final typed = (segment(t, .95, 1.95) * _query.length + .01).floor();
    final pulse = 1 + .03 * math.sin(segment(t, 1.95, 2.25) * math.pi);
    canvas
      ..save()
      ..translate(206, 34 - (1 - come) * 50)
      ..scale(mix(.8, 1, come) * pulse);
    brush
      ..box(
        Rect.fromCenter(center: Offset.zero, width: 356, height: 62),
        31,
        const Color(0xFF2A3630).withValues(alpha: opacity),
      )
      ..icon(
        Icons.search,
        const Offset(-145, 0),
        25,
        ink.withValues(alpha: opacity),
      )
      ..text(
        typed == 0 ? l10n.onboardingFindHint : _query.substring(0, typed),
        const Offset(-120, 0),
        size: 20,
        color: ink,
        anchorY: .5,
        maxWidth: 270,
        opacity: opacity * (typed == 0 ? .6 : 1),
      );
    if (typed > 0 && (stage.still || math.sin(stage.now * 7) > -.2)) {
      final end = stage
          .text(_query.substring(0, typed), size: 20, color: ink, maxWidth: 270)
          .width;
      brush.box(
        Rect.fromLTWH(-117 + end, -11.5, 2.5, 23),
        1,
        const Color(0xFFA996FF),
      );
    }
    canvas.restore();
  }

  @override
  Widget build(BuildContext context) => StagePoses(
    step: this,
    sizes: const [Size(356, 62)],
    place: (put) => put(0, 206, 34),
    children: [
      ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          // Types it once more.
          onTap: () => rewind(.5),
        ),
      ),
    ],
  );

  @override
  Path entrance(double f) {
    final path = Path();
    final columns = math.max(4, (stage.width / 103).round());
    final width = stage.width / columns;
    final rows = (stage.height / width).ceil();
    final height = stage.height / rows;
    for (var column = 0; column < columns; column++) {
      for (var parity = 0; parity < 2; parity++) {
        final delay =
            (columns - 1 - column) * .36 / (columns - 1) + parity * .06;
        final along = smooth(segment(f, delay, .5 + delay));
        final size = width * .76 * along;
        if (size <= .3) continue;
        // Every other piece starts as a clover and closes as a circle.
        final closing = smooth(segment(along, .45, .92));
        final outline = column.isOdd == parity.isOdd && closing < .995
            ? softPath([
                for (final radius in SoftShape.clover.radii)
                  mix(radius, 1, closing),
              ])
            : (Path()
                ..addOval(Rect.fromCircle(center: Offset.zero, radius: 1)));
        for (var row = parity; row < rows; row += 2) {
          path.addPath(
            placePath(
              outline,
              (column + .5) * width,
              (row + .5) * height,
              size,
              along * 3,
            ),
            Offset.zero,
          );
        }
      }
    }
    return path;
  }
}
