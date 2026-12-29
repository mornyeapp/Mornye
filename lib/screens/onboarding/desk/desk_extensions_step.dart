import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/desk/desk_step.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/onboarding/onboarding_stage.dart';
import 'package:mornye/screens/onboarding/onboarding_step.dart';
import 'package:mornye/screens/onboarding/steps/extensions_step.dart';

/// One song, and every kind of extension that is added flies over from the
/// list and brings it another piece.
class DeskExtensionsStep extends ExtensionsStep with DeskStep {
  DeskExtensionsStep(super.host);

  static const _ink = Color(0xFF450A26);
  static const _light = Color(0xFFFFD9E5);
  static const _field = Color(0xFF72284A);
  static const _pink = Color(0xFFFF93B6);
  static const _card = Size(548, 446);
  static const _flight = .52;

  final _pieces = [
    _Piece(
      SoftShape.burst,
      const Color(0xFFFF6D9B),
      _ink,
      Icons.search,
      place: const (58, 96, 92),
      slot: const Offset(76, 82),
    ),
    _Piece(
      SoftShape.clover,
      const Color(0xFFFFD23F),
      _ink,
      Icons.info,
      place: const (596, 104, 88),
      slot: const Offset(330, 166),
    ),
    _Piece(
      SoftShape.cookie9,
      const Color(0xFFD6447A),
      Colors.white,
      Icons.music_note,
      place: const (40, 500, 92),
      slot: const Offset(326, 278),
    ),
    _Piece(
      SoftShape.heart,
      const Color(0xFF8E6CF5),
      Colors.white,
      Icons.notes,
      place: const (602, 498, 96),
      slot: const Offset(150, 400),
    ),
  ];
  final _jolt = StageSpring(0, stiffness: 300, damping: .3);
  final _lines = [
    for (var i = 0; i < 3; i++) StageSpring(0, stiffness: 120, damping: 1),
  ];
  bool _touched = false;
  int _shownByItself = 0;

  int get _columns => wide ? 1 : 2;

  @override
  double get controlsHeight => wide ? 289 : 143;

  List<(String, String)> get _labels => [
    (l10n.mornyeSearch, l10n.onboardingExtensionSearchNote),
    (l10n.onboardingExtensionSongInfo, l10n.onboardingExtensionSongInfoNote),
    (l10n.onboardingExtensionSources, l10n.onboardingExtensionSourcesNote),
    (l10n.trackLyrics, l10n.onboardingExtensionLyricsNote),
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
          : ((time - 1.3) / .72).floor().clamp(0, _pieces.length);
      while (_shownByItself < count) {
        _toggle(_pieces[_shownByItself++]);
      }
    }
    for (final piece in _pieces) {
      final since = piece.flyingSince;
      if (since != null && (stage.still || stage.now - since > _flight)) {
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
    final sung = stage.still ? 0 : (stage.now / 1.5).floor() % _lines.length;
    for (final (i, line) in _lines.indexed) {
      line
        ..target = i == sung ? 1 : 0
        ..step(stage.frame);
    }
  }

  void _toggle(_Piece piece) {
    piece
      ..added = !piece.added
      ..press.velocity = 6
      ..arrived = false
      ..flyingSince = piece.added ? stage.now : null;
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
        frame.x(mix(320, x, along)),
        frame.y(mix(300, y, along)),
        radius * size * frame.scale,
        (stage.still ? 0 : stage.now * (i.isOdd ? -.12 : .12)) + size * 2,
      );
    }
  }

  @override
  void paintScene(ShapeBrush brush) {
    final come = stage.rise(time, after: .02, stiffness: 130, damping: .6);
    final opacity = (come * 7).clamp(0.0, 1.0);
    if (opacity <= .01) return;
    final jolt = _jolt.value;
    final canvas = brush.canvas
      ..save()
      ..translate(320, 300 + (1 - come) * 330 + jolt * 5)
      ..rotate(((1 - come) * -9 + jolt * .6) * math.pi / 180)
      ..scale(mix(.8, 1, come) * (1 - jolt * .005))
      ..translate(-_card.width / 2, -_card.height / 2);
    brush
      ..box(Offset.zero & _card, 44, _ink.withValues(alpha: opacity))
      ..tile(4, const Offset(109, 189), 174, 26);
    for (final (i, piece) in _pieces.indexed) {
      final shown = piece.come.value;
      _paintBlank(brush, i, (1 - shown * 1.4).clamp(0.0, 1.0));
      if (shown <= .02) continue;
      final layer = (shown * 1.6).clamp(0.0, 1.0);
      final middle = const [
        Offset(274, 51),
        Offset(360, 142),
        Offset(373, 242),
        Offset(220, 358),
      ][i];
      canvas
        ..save()
        ..translate(middle.dx, middle.dy + (1 - shown) * 18)
        ..scale(mix(.92, 1, shown))
        ..translate(-middle.dx, -middle.dy);
      if (layer < .99) {
        canvas.saveLayer(
          Offset.zero & _card,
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
  }

  void _paintBlank(ShapeBrush brush, int piece, double opacity) {
    if (opacity <= .01) return;
    const places = [
      [(Rect.fromLTWH(22, 22, 504, 58), 29.0)],
      [
        (Rect.fromLTWH(220, 116, 214, 26), 13.0),
        (Rect.fromLTWH(220, 156, 140, 17), 8.5),
      ],
      [
        (Rect.fromLTWH(220, 208, 68, 68), 20.0),
        (Rect.fromLTWH(306, 238, 220, 9), 4.5),
      ],
      [
        (Rect.fromLTWH(22, 312, 390, 18), 9.0),
        (Rect.fromLTWH(22, 350, 300, 18), 9.0),
        (Rect.fromLTWH(22, 388, 350, 18), 9.0),
      ],
    ];
    final color = Colors.white.withValues(alpha: .11 * opacity);
    for (final (rect, radius) in places[piece]) {
      brush.box(rect, radius, color);
    }
  }

  void _paintSearch(ShapeBrush brush, double shown) {
    brush
      ..box(const Rect.fromLTWH(22, 22, 504, 58), 29, _field)
      ..icon(Icons.search, const Offset(54, 51), 25, _light)
      ..text(
        'night',
        const Offset(80, 51),
        size: 19,
        color: _light,
        anchorY: .5,
      );
    for (final (i, cover) in const [4, 7, 10, 16].indexed) {
      final size = (shown * 1.6 - i * .18).clamp(0.0, 1.2);
      if (size > .02) {
        brush.tile(cover, Offset(400 + i * 32, 51), 38 * size, 11 * size);
      }
    }
  }

  void _paintNames(ShapeBrush brush) => brush
    ..text(
      SampleMusic.title(4),
      const Offset(220, 106),
      size: 30,
      color: _light,
      weight: FontWeight.w700,
      tracking: -.025,
    )
    ..text(
      SampleMusic.artist(4),
      const Offset(220, 148),
      size: 18,
      color: _light.withValues(alpha: .75),
      weight: FontWeight.w500,
    );

  void _paintPlayer(ShapeBrush brush) {
    brush
      ..box(const Rect.fromLTWH(220, 208, 68, 68), 22, _pink)
      ..icon(Icons.pause, const Offset(254, 242), 36, _ink)
      ..wave(
        const Rect.fromLTWH(304, 214, 222, 26),
        .18 + (stage.still ? 0 : (time * .03) % .7),
        3.8,
        _pink,
        Colors.white.withValues(alpha: .19),
        stroke: 5,
        length: 24,
      )
      ..box(const Rect.fromLTWH(304, 248, 106, 28), 14, _field)
      ..text(
        'FLAC 24-bit',
        const Offset(357, 262),
        size: 13.5,
        color: _light,
        anchor: .5,
        anchorY: .5,
      );
  }

  void _paintLyrics(ShapeBrush brush) {
    for (final (i, line) in ExtensionsStep.lyrics.indexed) {
      brush.text(
        line,
        Offset(22, 305 + i * 39),
        size: 25,
        color: _light,
        weight: FontWeight.w700,
        tracking: -.015,
        opacity: mix(.42, 1, _lines[i].value),
      );
    }
  }

  /// A piece on its way from its row in the list into the song.
  @override
  void paintOver(ShapeBrush brush) {
    if (stage.still) return;
    final width = stage.columnWidth;
    for (final (i, piece) in _pieces.indexed) {
      final since = piece.flyingSince;
      if (since == null) continue;
      final along = smooth(segment(stage.now, since, since + _flight));
      final arc = math.sin(along * math.pi);
      final from = desk.toScene(
        Offset(
          stage.wordsLeft + 37 + i % _columns * width / 2,
          controlsTop + 35 + i ~/ _columns * 73,
        ),
      );
      final at =
          Offset.lerp(from, piece.slot, along)! +
          Offset(0, -arc * 70 / frame.scale);
      final size = (.56 + arc * .6 + .2 * along) / mix(frame.scale, 1, along);
      brush
        ..fill(piece.color, piece.shape, at.dx, at.dy, 40 * size, along * 3.8)
        ..icon(piece.icon, at, 36 * size, piece.ink);
    }
  }

  @override
  Widget build(BuildContext context) {
    final columns = _columns;
    final width = (stage.columnWidth - 3 * (columns - 1)) / columns;
    return DeskControls(
      step: this,
      places: [
        for (var i = 0; i < _pieces.length; i++)
          Rect.fromLTWH(
            i % columns * (width + 3),
            i ~/ columns * 73,
            width,
            70,
          ),
      ],
      scaleOf: (i) => 1 + _pieces[i].press.value * .03,
      children: [
        for (final (i, piece) in _pieces.indexed)
          DeskButton(
            color: piece.added ? _ink : const Color(0xFFFF97B7),
            ink: piece.added ? _light : _ink,
            toggled: piece.added,
            radius: columns == 1
                ? deskRowRadius(i, _pieces.length)
                : BorderRadius.only(
                    topLeft: Radius.circular(i == 0 ? 26 : 9),
                    topRight: Radius.circular(i == 1 ? 26 : 9),
                    bottomLeft: Radius.circular(i == 2 ? 26 : 9),
                    bottomRight: Radius.circular(i == 3 ? 26 : 9),
                  ),
            onPressed: () {
              _touched = true;
              _toggle(piece);
            },
            child: Padding(
              padding: const EdgeInsets.only(left: 14, right: 20),
              child: Row(
                children: [
                  CustomPaint(
                    size: const Size.square(46),
                    painter: _BadgePainter(piece, stage),
                  ),
                  const SizedBox(width: 15),
                  Expanded(child: _label(_labels[i])),
                  const SizedBox(width: 8),
                  Icon(piece.added ? Icons.check : Icons.add, size: 26),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _label((String, String) label) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: AlignmentDirectional.centerStart,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label.$1,
          maxLines: 1,
          style: const TextStyle(
            fontSize: 18,
            height: 1.25,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (wide)
          Opacity(
            opacity: .78,
            child: Text(
              label.$2,
              maxLines: 1,
              style: const TextStyle(
                fontSize: 14.5,
                height: 1.3,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
      ],
    ),
  );

  @override
  Path entrance(double f) {
    final path = Path();
    final corners = [
      (SoftShape.clover, 0.0, 0.0, 1, .16),
      (SoftShape.puff, stage.width, 0.0, -1, .0),
      (SoftShape.flower, stage.width, stage.height, 1, .06),
      (SoftShape.cookie6, 0.0, stage.height, -1, .2),
    ];
    for (final (shape, x, y, way, after) in corners) {
      OnboardingStep.grow(
        path,
        shape,
        x,
        y,
        stage.diagonal * .78 * OnboardingStep.rush(segment(f, after, 1)),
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
        ..fill(piece.color, piece.shape, 23, 23, 23)
        ..icon(piece.icon, const Offset(23, 23), 24, piece.ink);

  @override
  bool shouldRepaint(_BadgePainter oldDelegate) => oldDelegate.piece != piece;
}
