import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/onboarding/onboarding_stage.dart';
import 'package:mornye/screens/onboarding/onboarding_step.dart';

/// One song, and every kind of extension that is added brings it another
/// piece. Each kind has a shape of its own.
class ExtensionsStep extends OnboardingStep {
  ExtensionsStep(super.host);

  static const _ink = Color(0xFF450A26);
  static const _light = Color(0xFFFFD9E5);
  static const _card = Rect.fromLTWH(34, 18, 344, 336);
  static const _lyrics = [
    'Every signal says your name',
    'the night is halfway through',
    'and I am coming in clear',
  ];

  final _pieces = [
    _Piece(
      SoftShape.burst,
      const Color(0xFFFF6D9B),
      _ink,
      Icons.search,
      place: const (50, 62, 70),
      slot: const Offset(60, 41),
    ),
    _Piece(
      SoftShape.clover,
      const Color(0xFFFFD23F),
      _ink,
      Icons.info,
      place: const (362, 66, 66),
      slot: const Offset(185, 105),
    ),
    _Piece(
      SoftShape.cookie9,
      const Color(0xFFD6447A),
      Colors.white,
      Icons.music_note,
      place: const (44, 334, 70),
      slot: const Offset(60, 197),
    ),
    _Piece(
      SoftShape.heart,
      const Color(0xFF8E6CF5),
      Colors.white,
      Icons.notes,
      place: const (364, 326, 72),
      slot: const Offset(140, 275),
    ),
  ];
  final _jolt = StageSpring(0, stiffness: 300, damping: .3);
  final _lines = [
    for (final _ in _lyrics) StageSpring(0, stiffness: 120, damping: 1),
  ];
  bool _touched = false;
  int _shownByItself = 0;

  @override
  OnboardingPage get page => OnboardingPage.extensions;
  @override
  Color get background => const Color(0xFFFFB3CA);
  @override
  Color get ink => _ink;
  @override
  (Color, Color) get echo => (const Color(0xFF8E6CF5), const Color(0xFFFFD23F));
  @override
  String get title => l10n.onboardingExtensionsTitle;
  @override
  String get message => l10n.onboardingExtensionsMessage(l10n.navStore);

  List<String> get _labels => [
    l10n.mornyeSearch,
    l10n.onboardingExtensionSongInfo,
    l10n.onboardingExtensionSources,
    l10n.trackLyrics,
  ];

  @override
  void enter() {
    for (final piece in _pieces) {
      piece
        ..added = false
        ..arrived = false
        ..flyingSince = null
        ..come.jump(0)
        ..grow.jump(0);
    }
    _shownByItself = 0;
  }

  @override
  void update() {
    if (!_touched && !stage.isRead) {
      final count = stage.still
          ? 4
          : ((time - .95) / .62).floor().clamp(0, _pieces.length);
      while (_shownByItself < count) {
        _toggle(_pieces[_shownByItself++], quiet: true);
      }
    }
    for (final piece in _pieces) {
      final since = piece.flyingSince;
      if (since != null && (stage.still || stage.now - since > .46)) {
        piece
          ..flyingSince = null
          ..arrived = piece.added;
        if (piece.added) _jolt.velocity = 5;
      }
      piece
        ..come.target = piece.arrived ? 1 : 0
        ..grow.target = piece.arrived ? 1 : 0
        ..come.step(stage.frame)
        ..grow.step(stage.frame)
        ..press.step(stage.frame);
    }
    _jolt.step(stage.frame);
    final sung = (stage.now / 1.5).floor() % _lyrics.length;
    for (final (i, line) in _lines.indexed) {
      line
        ..target = i == (stage.still ? 0 : sung) ? 1 : 0
        ..step(stage.frame);
    }
  }

  void _toggle(_Piece piece, {bool quiet = false}) {
    piece
      ..added = !piece.added
      ..press.velocity = 6;
    if (piece.added) {
      piece.flyingSince = stage.now;
    } else {
      piece
        ..arrived = false
        ..flyingSince = null;
    }
    if (!quiet) HapticFeedback.selectionClick();
    host.refresh();
  }

  @override
  void paintShapes(ShapeBrush brush) {
    for (final (i, piece) in _pieces.indexed) {
      final size = piece.grow.value;
      final along = size.clamp(0.0, 1.4);
      final (x, y, radius) = piece.place;
      brush.fill(
        piece.color,
        piece.shape,
        frame.x(mix(206, x, along)),
        frame.y(mix(186, y, along)),
        radius * size * frame.scale,
        (stage.still ? 0 : stage.now * (i.isOdd ? -.12 : .12)) + size * 2,
      );
    }
  }

  @override
  void paintScene(ShapeBrush brush) {
    final canvas = brush.canvas;
    final come = stage.rise(time, after: .02, stiffness: 130, damping: .6);
    final opacity = (come * 7).clamp(0.0, 1.0);
    if (opacity <= .01) return;
    final jolt = _jolt.value;
    canvas
      ..save()
      ..translate(206, 186 + (1 - come) * 260 + jolt * 5)
      ..rotate(((1 - come) * -9 + jolt * .8) * math.pi / 180)
      ..scale(mix(.8, 1, come) * (1 - jolt * .006))
      ..translate(-_card.width / 2, -_card.height / 2);
    brush.box(Offset.zero & _card.size, 34, _ink.withValues(alpha: opacity));
    brush.tile(4, const Offset(56, 118), 76, 18);
    for (final (i, piece) in _pieces.indexed) {
      final shown = piece.come.value;
      _paintBlank(brush, i, (1 - shown * 1.4).clamp(0.0, 1.0));
      if (shown <= .02) continue;
      final layer = (shown * 1.6).clamp(0.0, 1.0);
      final middle = const [
        Offset(172, 41),
        Offset(200, 118),
        Offset(172, 197),
        Offset(140, 275),
      ][i];
      canvas
        ..save()
        ..translate(middle.dx, middle.dy + (1 - shown) * 14)
        ..scale(mix(.9, 1, shown))
        ..translate(-middle.dx, -middle.dy);
      if (layer < .99) {
        canvas.saveLayer(
          Offset.zero & _card.size,
          Paint()..color = Colors.black.withValues(alpha: layer),
        );
      }
      switch (i) {
        case 0:
          _paintSearch(brush, shown);
        case 1:
          _paintNames(brush);
        case 2:
          _paintPlayer(brush);
        case 3:
          _paintLyrics(brush);
      }
      if (layer < .99) canvas.restore();
      canvas.restore();
    }
    canvas.restore();
    _paintFlying(brush);
  }

  void _paintBlank(ShapeBrush brush, int piece, double opacity) {
    if (opacity <= .01) return;
    const places = [
      [Rect.fromLTWH(18, 18, 308, 46)],
      [Rect.fromLTWH(110, 94, 150, 17), Rect.fromLTWH(110, 124, 96, 13)],
      [Rect.fromLTWH(18, 174, 46, 46), Rect.fromLTWH(80, 192, 246, 8)],
      [
        Rect.fromLTWH(18, 240, 250, 14),
        Rect.fromLTWH(18, 268, 190, 14),
        Rect.fromLTWH(18, 296, 226, 14),
      ],
    ];
    for (final rect in places[piece]) {
      brush.box(
        rect,
        rect.height / 2,
        Colors.white.withValues(alpha: .11 * opacity),
      );
    }
  }

  void _paintSearch(ShapeBrush brush, double shown) {
    brush
      ..box(const Rect.fromLTWH(18, 18, 308, 46), 23, const Color(0xFF72284A))
      ..icon(Icons.search, const Offset(44, 41), 21, _light)
      ..text(
        'night',
        const Offset(64, 41),
        size: 16,
        color: _light,
        anchorY: .5,
      );
    for (final (i, cover) in const [4, 7, 10].indexed) {
      final size = (shown * 1.6 - i * .22).clamp(0.0, 1.2);
      if (size > .02) {
        brush.tile(cover, Offset(246 + i * 29, 41), 32 * size, 9 * size);
      }
    }
  }

  void _paintNames(ShapeBrush brush) => brush
    ..text(
      SampleMusic.title(4),
      const Offset(110, 89),
      size: 20,
      color: _light,
      weight: FontWeight.w700,
      tracking: -.005,
    )
    ..text(
      SampleMusic.artist(4),
      const Offset(110, 119),
      size: 15,
      color: _light.withValues(alpha: .72),
      weight: FontWeight.w500,
    );

  void _paintPlayer(ShapeBrush brush) => brush
    ..box(const Rect.fromLTWH(18, 174, 46, 46), 15, const Color(0xFFFF93B6))
    ..icon(Icons.pause, const Offset(41, 197), 26, _ink)
    ..wave(
      const Rect.fromLTWH(78, 186, 138, 22),
      .18 + (stage.still ? 0 : (time * .03) % .7),
      3.4,
      const Color(0xFFFF93B6),
      Colors.white.withValues(alpha: .19),
      length: 20,
    )
    ..box(const Rect.fromLTWH(226, 182, 100, 30), 15, const Color(0xFF72284A))
    ..text(
      'FLAC 24-bit',
      const Offset(276, 197),
      size: 13,
      color: _light,
      anchor: .5,
      anchorY: .5,
    );

  void _paintLyrics(ShapeBrush brush) {
    for (final (i, line) in _lyrics.indexed) {
      brush.text(
        line,
        Offset(18, 233 + i * 29),
        size: 18,
        color: _light,
        weight: FontWeight.w700,
        tracking: -.01,
        opacity: mix(.42, 1, _lines[i].value),
      );
    }
  }

  /// A piece on its way from its button into the song.
  void _paintFlying(ShapeBrush brush) {
    final loose = ShapeBrush(brush.canvas, stage, loose: false);
    for (final (i, piece) in _pieces.indexed) {
      final since = piece.flyingSince;
      if (since == null || stage.still) continue;
      final u = segment(stage.now, since, since + .46);
      final along = smooth(u);
      final arc = math.sin(along * math.pi);
      final from = Offset(116 + i % 2 * 180 - 56, 424 + (i ~/ 2) * 62);
      final to = _card.topLeft + piece.slot;
      final at =
          Offset.lerp(from, to, along)! +
          Offset(arc * (i.isOdd ? 40 : -34), -arc * 40);
      final size = .5 + arc * .7 + .2 * along;
      loose
        ..fill(piece.color, piece.shape, at.dx, at.dy, 30 * size, along * 3.5)
        ..icon(piece.icon, at, 27 * size, piece.ink);
    }
  }

  @override
  Widget build(BuildContext context) => StagePoses(
    step: this,
    sizes: [for (final _ in _pieces) const Size(176, 58)],
    place: (put) {
      for (final (i, piece) in _pieces.indexed) {
        final come = stage.rise(
          time,
          after: .3 + i * .06,
          stiffness: 190,
          damping: .6,
        );
        put(
          i,
          206 + (i.isOdd ? 90 : -90),
          424 + (i ~/ 2) * 62 + (1 - come) * 130,
          scale: 1 + piece.press.value * .06,
          opacity: (come * 2).clamp(0.0, 1.0),
        );
      }
    },
    children: [
      for (final (i, piece) in _pieces.indexed)
        StageButton(
          color: piece.added ? _ink : const Color(0xFFFF93B4),
          ink: piece.added ? _light : _ink,
          toggled: piece.added,
          radius: BorderRadius.only(
            topLeft: Radius.circular(i == 0 ? 29 : 9),
            topRight: Radius.circular(i == 1 ? 29 : 9),
            bottomLeft: Radius.circular(i == 2 ? 29 : 9),
            bottomRight: Radius.circular(i == 3 ? 29 : 9),
          ),
          onPressed: () {
            _touched = true;
            _toggle(piece);
          },
          child: Padding(
            padding: const EdgeInsets.only(left: 10, right: 13),
            child: Row(
              children: [
                CustomPaint(
                  size: const Size.square(38),
                  painter: _BadgePainter(piece, stage),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      _labels[i],
                      maxLines: 1,
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Icon(piece.added ? Icons.check : Icons.add, size: 22),
              ],
            ),
          ),
        ),
    ],
  );

  @override
  Path entrance(double f) {
    final path = Path();
    final corners = [
      (SoftShape.clover, 0.0, 0.0, 1),
      (SoftShape.puff, stage.width, 0.0, -1),
      (SoftShape.flower, stage.width, stage.height, 1),
      (SoftShape.cookie6, 0.0, stage.height, -1),
    ];
    for (final (i, (shape, x, y, way)) in corners.indexed) {
      OnboardingStep.grow(
        path,
        shape,
        x,
        y,
        760 *
            reach *
            OnboardingStep.rush(segment(f, const [.16, .0, .06, .2][i], 1)),
        way * f * 1.8,
      );
    }
    return path;
  }
}

class _Piece {
  _Piece(
    this.shape,
    this.color,
    this.ink,
    this.icon, {
    required this.place,
    required this.slot,
  });

  final SoftShape shape;
  final Color color;
  final Color ink;
  final IconData icon;

  /// Where its large shape rests behind the song: middle and radius.
  final (double, double, double) place;

  /// Where it lands on the song.
  final Offset slot;
  final come = StageSpring(0, stiffness: 230, damping: .55);
  final grow = StageSpring(0, stiffness: 120, damping: .58);
  final press = StageSpring(0, stiffness: 420, damping: .35);
  bool added = false;
  bool arrived = false;
  double? flyingSince;
}

class _BadgePainter extends CustomPainter {
  const _BadgePainter(this.piece, this.stage);

  final _Piece piece;
  final OnboardingStage stage;

  @override
  void paint(Canvas canvas, Size size) =>
      ShapeBrush(canvas, stage, loose: false)
        ..fill(piece.color, piece.shape, 19, 19, 19)
        ..icon(piece.icon, const Offset(19, 19), 20, piece.ink);

  @override
  bool shouldRepaint(_BadgePainter oldDelegate) => oldDelegate.piece != piece;
}
