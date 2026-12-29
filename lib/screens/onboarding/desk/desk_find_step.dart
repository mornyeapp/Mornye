import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/desk/desk_step.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/onboarding/onboarding_stage.dart';
import 'package:mornye/screens/onboarding/onboarding_step.dart';
import 'package:mornye/screens/onboarding/steps/find_step.dart';

/// The whole window is a wall of covers, and the field really takes what is
/// typed: every letter clears more of the wall until one song is left.
class DeskFindStep extends FindStep with DeskStep {
  DeskFindStep(super.host);

  static const _spacing = 142.0;
  static const _cover = 126.0;
  static const _speed = 34.0;
  static const _around = [
    SoftShape.clover,
    SoftShape.sun,
    SoftShape.heart,
    SoftShape.flower,
    SoftShape.cookie4,
    SoftShape.circle,
    SoftShape.clover,
    SoftShape.heart,
  ];
  static const _colors = [
    Color(0xFFFA7BA5),
    Color(0xFFFFCB2F),
    Color(0xFFC3B3FF),
    Color(0xFF7FD6CF),
  ];

  // Kept here, as the page loses its widgets' state once it has come in.
  final _text = TextEditingController();
  final _focus = FocusNode(debugLabel: 'Find a song');
  final _jolt = StageSpring(0, stiffness: 260, damping: .35);

  var _wall = const <_Tile>[];
  int _columns = 0;
  int _rows = 0;

  /// How far the columns have run, and how fast they do.
  double _run = 0;
  double _pace = _speed;

  /// The share of the wall that is typed away.
  double _cleared = 0;
  double? _foundAt;

  /// When the wall came back, as the field was emptied.
  double _backAt = -99;
  double _editedAt = 0;
  bool _touched = false;
  String _shown = '';

  double get _since => switch (_foundAt) {
    final at? => stage.now - at,
    null => -1,
  };
  int get _letters => _text.text.trim().length;

  @override
  double get controlsHeight => 70;

  @override
  bool get waitingWhileStill =>
      super.waitingWhileStill ||
      (_foundAt != null ? _since < 1 : _touched && _letters > 2);

  @override
  void enter() {
    _reset();
    _backAt = -99;
    _touched = false;
    _shown = '';
    _text.clear();
    _pace = _speed;
  }

  void _reset() {
    _foundAt = null;
    _cleared = 0;
    _backAt = stage.now;
    for (final tile in _wall) {
      tile.goneAt = null;
    }
  }

  void _find() {
    if (_foundAt != null) return;
    _foundAt = stage.now + (stage.still ? 0 : .22);
    _cleared = 1;
    _jolt.velocity = 4;
  }

  @override
  void update() {
    _arrange();
    // Only while nothing else has the focus, and until the page rests.
    if (leaving == 0 &&
        time > .5 &&
        time < 2.4 &&
        !stage.isRead &&
        _focus.context != null &&
        FocusManager.instance.primaryFocus is FocusScopeNode) {
      _focus.requestFocus();
    }
    if (!_touched) {
      if (!stage.isRead && leaving == 0) _demonstrate();
    } else if (_foundAt == null) {
      _cleared = (_letters / 7).clamp(0.0, 1.0) * .92;
      if (_letters > 2 && stage.now - _editedAt > .7) _find();
    }
    if (!stage.still) {
      final aim = _since >= 0 ? 0.0 : _speed;
      _pace += (aim - _pace) * (1 - math.exp(-stage.frame * 5));
      _run += _pace * stage.frame;
    }
    for (final tile in _wall) {
      if (!tile.wins && _cleared > .06 + tile.goes * .84) {
        tile.goneAt ??= stage.now;
      }
    }
    _jolt.step(stage.frame);
  }

  /// Types the name of a song once.
  void _demonstrate() {
    final count = stage.still
        ? FindStep.query.length
        : (segment(time, 1.5, 2.7) * FindStep.query.length + .01).floor();
    if (count == _shown.length) return;
    _shown = FindStep.query.substring(0, count);
    _write(_shown);
    _cleared = count / FindStep.query.length;
    if (count == FindStep.query.length) _find();
  }

  void _write(String text) => _text.value = TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: text.length),
  );

  /// The first own letter takes the place of what the step typed.
  void _onTyped(String value) {
    if (!_touched) {
      _touched = true;
      if (_shown.isNotEmpty && !isComposing) {
        _reset();
        if (value.startsWith(_shown)) _write(value.substring(_shown.length));
      }
    }
    _editedAt = stage.now;
    if (_letters == 0 && (_foundAt != null || _cleared > 0)) _reset();
    host.refresh();
  }

  @override
  bool get isEditing => _focus.hasFocus;
  @override
  bool get isComposing => _text.value.isComposingRangeValid;

  /// A letter goes into the field wherever the focus is.
  @override
  bool press(KeyEvent event) {
    final character = event.character;
    final keys = HardwareKeyboard.instance;
    if (_focus.hasFocus ||
        event is KeyUpEvent ||
        character == null ||
        character.trim().isEmpty ||
        keys.isControlPressed ||
        keys.isMetaPressed) {
      return false;
    }
    final code = character.codeUnitAt(0);
    if (code < 0x20 || code == 0x7F || (code >= 0xF700 && code < 0xF900)) {
      return false;
    }
    _focus.requestFocus();
    final typed = _text.text + character;
    _write(typed);
    _onTyped(typed);
    return true;
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  // ---- the picture

  /// Fills the window with tiles, a few more than fit.
  void _arrange() {
    final columns = (stage.width / _spacing).ceil() + 2;
    final rows = ((stage.height + stage.width * .16) / _spacing).ceil() + 2;
    if (columns == _columns && rows == _rows) return;
    _columns = columns;
    _rows = rows;
    final random = math.Random(11);
    final wins = ((columns * .66).round(), (rows * .4).round());
    const shapes = FindStep.shapes;
    _wall = [
      for (var column = 0; column < columns; column++)
        for (var row = 0; row < rows; row++)
          _Tile(
            column,
            row,
            cover: 1 + (column * 7 + row * 5 + 4) % (SampleMusic.covers - 1),
            shape: shapes[(column * 3 + row * 4) % shapes.length],
            goes: random.nextDouble(),
            wins: (column, row) == wins,
          ),
    ];
  }

  /// The middle of a tile on the stage. The columns run in turns up and down.
  Offset _placeOf(_Tile tile) {
    final length = _rows * _spacing;
    final along =
        (tile.row * _spacing +
                (tile.column.isOdd ? _run : -_run) +
                tile.column * 53) %
            length -
        length / 2;
    final x = (tile.column - (_columns - 1) / 2) * _spacing;
    final cos = math.cos(FindStep.tilt);
    final sin = math.sin(FindStep.tilt);
    return Offset(
      stage.width / 2 + x * cos - along * sin,
      stage.height / 2 + x * sin + along * cos,
    );
  }

  /// The song leaves its place on the wall for the middle of the picture.
  @override
  HeroPose? get hero {
    final since = _since;
    if (since < 0 || _wall.isEmpty) return null;
    final come = stage.rise(since, stiffness: 105);
    final settled = come.clamp(0.0, 1.0);
    final from = desk.toScene(_placeOf(_wall.firstWhere((tile) => tile.wins)));
    return HeroPose(
      mix(from.dx, 320, come),
      mix(from.dy, 236, come) - math.sin(settled * math.pi) * 40,
      mix(_cover * 1.08 / frame.scale, 272, come),
      mix(29 / frame.scale, 44, settled),
      turn: FindStep.tilt * (1 - come),
    );
  }

  @override
  void paintShapes(ShapeBrush brush) {
    final since = _since;
    if (since < 1.2) _paintWall(brush);
    _paintShade(brush.canvas);
    if (since < 0) return;
    final x = frame.x(320);
    final y = frame.y(236);
    final scale = frame.scale;
    final drift = stage.still ? 0.0 : stage.now;
    brush.fill(
      const Color(0xFF5A44C4),
      SoftShape.cookie9,
      x,
      y,
      206 * scale * stage.rise(since, after: .1, stiffness: 90, damping: .6),
      drift * .1,
    );
    for (final (i, shape) in _around.indexed) {
      final come = stage.rise(
        since,
        after: .34 + i * .05,
        stiffness: 120,
        damping: .58,
      );
      final angle = i / 8 * math.pi * 2 + drift * .08 + (1 - come) * 1.2;
      final distance = 228 * come * scale;
      brush.fill(
        _colors[i % _colors.length],
        shape,
        x + math.sin(angle) * distance,
        y - math.cos(angle) * distance,
        24 * come * scale,
        shape == SoftShape.heart ? math.sin(drift) * .15 : drift * .2,
      );
    }
  }

  void _paintWall(ShapeBrush brush) {
    final shown = math.min(time, stage.now - _backAt);
    for (final tile in _wall) {
      final goneAt = tile.goneAt;
      final left = tile.wins
          ? (_since < 0 ? 1.0 : 0.0)
          : goneAt == null
          ? 1.0
          : stage.still
          ? 0.0
          : 1 - easeOut((stage.now - goneAt) / .3);
      if (left <= .05) continue;
      final at = _placeOf(tile);
      if (at.dy < -90 || at.dy > stage.height + 90) continue;
      if (at.dx < -90 || at.dx > stage.width + 90) continue;
      final size =
          left *
          stage.rise(
            shown,
            after: .05 + (_columns - tile.column + tile.row) * .022,
            stiffness: 170,
          );
      if (size <= .05) continue;
      if (tile.wins) {
        brush.canvas
          ..save()
          ..translate(at.dx, at.dy)
          ..rotate(FindStep.tilt)
          ..scale(size * (_cleared >= 1 ? 1.08 : 1));
        brush.tile(0, Offset.zero, _cover, 27);
        brush.canvas.restore();
      } else {
        brush.cover(
          tile.cover,
          tile.shape,
          at.dx,
          at.dy,
          _cover / 2 * size,
          turn: FindStep.tilt + (1 - left) * 2.1,
        );
      }
    }
  }

  /// Keeps the words, the field and the foot readable over the wall.
  void _paintShade(Canvas canvas) {
    final page = Rect.fromLTRB(-90, 0, stage.width + 90, stage.height);
    void shade(Rect rect, Alignment from, Alignment to, List<double> parts) {
      canvas.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: from,
            end: to,
            colors: [
              background.withValues(alpha: parts[0]),
              background.withValues(alpha: parts[1]),
              background.withValues(alpha: 0),
            ],
            stops: [0, parts[2], 1],
          ).createShader(rect),
      );
    }

    if (wide) {
      final dark = stage.wordsLeft + stage.columnWidth * .72 + 90;
      final end = stage.wordsLeft + stage.columnWidth + 250 + 90;
      shade(
        Rect.fromLTWH(page.left, 0, end, page.height),
        Alignment.centerLeft,
        Alignment.centerRight,
        [.95, .9, dark / end],
      );
      shade(
        Rect.fromLTRB(page.left, 0, page.right, 84),
        Alignment.topCenter,
        Alignment.bottomCenter,
        const [.78, .39, .5],
      );
    } else {
      final dark = controlsTop + controlsHeight + 24;
      shade(
        Rect.fromLTRB(page.left, 0, page.right, dark + 180),
        Alignment.topCenter,
        Alignment.bottomCenter,
        [.95, .88, dark / (dark + 180)],
      );
    }
    shade(
      Rect.fromLTRB(page.left, page.bottom - 190, page.right, page.bottom),
      Alignment.bottomCenter,
      Alignment.topCenter,
      const [.88, .44, .5],
    );
  }

  @override
  void paintScene(ShapeBrush brush) {
    final come = stage.rise(_since, after: .3, stiffness: 190, damping: .65);
    final opacity = (come * 1.5).clamp(0.0, 1.0);
    brush
      ..text(
        SampleMusic.title(0),
        Offset(320, 530 + (1 - come) * 50),
        size: 38,
        color: ink,
        weight: FontWeight.w700,
        tracking: -.032,
        anchor: .5,
        anchorY: .5,
        opacity: opacity,
      )
      ..text(
        SampleMusic.artist(0),
        Offset(320, 568 + (1 - come) * 50),
        size: 20,
        color: ink,
        weight: FontWeight.w500,
        anchor: .5,
        anchorY: .5,
        opacity: opacity * .78,
      );
  }

  @override
  Widget build(BuildContext context) => DeskControls(
    step: this,
    places: [Rect.fromLTWH(0, 0, stage.columnWidth, 70)],
    scaleOf: (_) => 1 + _jolt.value * .02,
    children: [
      GestureDetector(
        onTap: _focus.requestFocus,
        child: MouseRegion(
          cursor: SystemMouseCursors.text,
          child: Material(
            color: const Color(0xFF2F3C36),
            shape: const StadiumBorder(),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 25),
              child: Row(
                children: [
                  Icon(Icons.search, size: 29, color: ink),
                  const SizedBox(width: 15),
                  Expanded(
                    child: TextField(
                      controller: _text,
                      focusNode: _focus,
                      onChanged: _onTyped,
                      autocorrect: false,
                      enableSuggestions: false,
                      cursorColor: const Color(0xFFA996FF),
                      cursorWidth: 2.5,
                      style: stage.buttonFont(22).copyWith(color: ink),
                      decoration: InputDecoration(
                        isCollapsed: true,
                        filled: false,
                        contentPadding: EdgeInsets.zero,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        hintText: l10n.onboardingFindHint,
                        hintStyle: stage
                            .buttonFont(22)
                            .copyWith(color: ink.withValues(alpha: .6)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ],
  );

  @override
  Path entrance(double f) {
    final path = Path();
    final columns = math.max(5, (stage.width / 128).round());
    final width = stage.width / columns;
    final rows = (stage.height / width).ceil();
    final height = stage.height / rows;
    final reach = Offset(width, height).distance / 2 * 1.06;
    for (var column = 0; column < columns; column++) {
      for (var parity = 0; parity < 2; parity++) {
        final delay = (columns - 1 - column) / columns * .42 + parity * .05;
        final along = smooth(segment(f, delay, .5 + delay));
        final size = reach * along;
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
          addPlacedPath(
            path,
            outline,
            (column + .5) * width,
            (row + .5) * height,
            size,
            along * 3,
          );
        }
      }
    }
    return path;
  }
}

class _Tile {
  _Tile(
    this.column,
    this.row, {
    required this.cover,
    required this.shape,
    required this.goes,
    required this.wins,
  });

  final int column;
  final int row;
  final int cover;
  final SoftShape shape;

  /// When it leaves on the way to the song that is found, 0 to 1.
  final double goes;
  final bool wins;
  double? goneAt;
}
