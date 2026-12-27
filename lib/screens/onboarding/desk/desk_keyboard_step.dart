import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/desk/desk_step.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_stage.dart';
import 'package:mornye/screens/onboarding/onboarding_step.dart';
import 'package:mornye/widgets/desktop/desktop_commands.dart';

enum _Key {
  // From the left of the picture, in the order they come up.
  modifier(0, 454, 116),
  space(124, 454, 262),
  left(398, 454, 78),
  down(480, 454, 78),
  right(562, 454, 78),
  up(480, 372, 78);

  const _Key(this.x, this.y, this.width);

  final double x;
  final double y;
  final double width;
}

/// Only on a computer: the real keys press the painted ones, and the song
/// answers as it does in the app.
class DeskKeyboardStep extends OnboardingStep with DeskStep {
  DeskKeyboardStep(super.host);

  static const _ink = Color(0xFF2C2000);
  static const _light = Color(0xFFFFE08A);
  static const _songs = [0, 3, 6, 9, 13];
  static const _colors = [
    Color(0xFFE0457A),
    Color(0xFF7A5AF0),
    Color(0xFF2C2000),
    Color(0xFFFF7A42),
  ];

  /// What the step presses by itself, and when.
  static const _shows = [
    (1.6, _Key.space),
    (3.1, _Key.right),
    (4.5, _Key.up),
    (4.8, _Key.up),
    (5.1, _Key.up),
  ];

  final _pressed = {
    for (final key in _Key.values)
      key: StageSpring(0, stiffness: 900, damping: .55),
  };
  final _upAt = <_Key, double>{};
  final _place = StageSpring(0, stiffness: 170, damping: .7);
  final _loud = StageSpring(.5, stiffness: 200, damping: .6);
  final _plays = StageSpring(0, stiffness: 170, damping: .6);
  final _jolt = StageSpring(0, stiffness: 260, damping: .3);

  bool _playing = false;
  int _song = 0;
  int _volume = 50;
  int _showed = 0;
  bool _touched = false;

  String _said = '';
  String _formerSaid = '';
  double _saidAt = -9;

  @override
  OnboardingPage get page => OnboardingPage.keyboard;
  @override
  Color get background => const Color(0xFFFFCB2F);
  @override
  Color get ink => _ink;
  @override
  (Color, Color) get echo => (const Color(0xFFE0457A), const Color(0xFFFFF3CC));
  @override
  String get title => l10n.onboardingKeyboardTitle;
  @override
  String get message => l10n.onboardingKeyboardMessage(_modifier);

  static bool get _isMac => defaultTargetPlatform == TargetPlatform.macOS;
  static String get _modifier => _isMac ? '⌘' : 'Ctrl';

  @override
  double get controlsHeight => 180;

  @override
  void enter() {
    _playing = false;
    _song = 0;
    _volume = 50;
    _showed = 0;
    _place.jump(0);
    _loud.jump(.5);
    _plays.jump(0);
    _said = _formerSaid = SampleMusic.title(_songs.first);
    _saidAt = -9;
  }

  @override
  void leave() => _touched = true;

  @override
  void update() {
    if (!_touched && !stage.isRead && !stage.still && leaving == 0) {
      while (_showed < _shows.length && time > _shows[_showed].$1) {
        _use(_shows[_showed++].$2);
      }
    }
    for (final MapEntry(key: key, value: spring) in _pressed.entries) {
      if ((_upAt[key] ?? double.infinity) < stage.now) {
        spring.target = 0;
        _upAt.remove(key);
      }
      spring.step(stage.frame);
    }
    _place
      ..target = _song.toDouble()
      ..step(stage.frame);
    _loud
      ..target = _volume / 100
      ..step(stage.frame);
    _plays
      ..target = _playing ? 1 : 0
      ..step(stage.frame);
    _jolt.step(stage.frame);
  }

  /// A key goes down, on the real keyboard, under the mouse or by itself.
  void _use(_Key key) {
    _push(key);
    if (key == _Key.modifier) return;
    if (key != _Key.space) _push(_Key.modifier);
    switch (key) {
      case _Key.space:
        _playing = !_playing;
        _say(_playing ? l10n.linkDevicePlaying : l10n.linkDevicePaused);
        _jolt.velocity = 4;
      case _Key.left || _Key.right:
        final step = key == _Key.right ? 1 : -1;
        _song = (_song + step).clamp(0, _songs.length - 1);
        _say(SampleMusic.title(_songs[_song]));
      case _Key.up || _Key.down:
        _volume = (_volume + (key == _Key.up ? 10 : -10)).clamp(0, 100);
        _say(l10n.onboardingVolume(_volume));
        _jolt.velocity = key == _Key.up ? 3 : -2;
      case _Key.modifier:
    }
  }

  void _push(_Key key) {
    _pressed[key]!.target = 1;
    _upAt[key] = stage.now + .17;
  }

  void _say(String text) {
    _formerSaid = _said;
    _said = text;
    _saidAt = stage.now;
  }

  void _press(_Key key) {
    _touched = true;
    _use(key);
    host.refresh();
  }

  @override
  bool press(KeyEvent event) {
    if (event is KeyUpEvent) return false;
    final key = switch (event.logicalKey) {
      LogicalKeyboardKey.space => _Key.space,
      LogicalKeyboardKey.arrowLeft => _Key.left,
      LogicalKeyboardKey.arrowRight => _Key.right,
      LogicalKeyboardKey.arrowUp => _Key.up,
      LogicalKeyboardKey.arrowDown => _Key.down,
      LogicalKeyboardKey.controlLeft ||
      LogicalKeyboardKey.controlRight => _isMac ? null : _Key.modifier,
      LogicalKeyboardKey.metaLeft ||
      LogicalKeyboardKey.metaRight => _isMac ? _Key.modifier : null,
      _ => null,
    };
    if (key == null) return false;
    // Only the volume goes on while its key is held.
    if (event is KeyDownEvent || key == _Key.up || key == _Key.down) {
      _press(key);
    }
    return key != _Key.modifier;
  }

  /// The menu of a Mac and the media keys come as commands.
  @override
  void command(DesktopCommand command) {
    final key = switch (command) {
      DesktopCommand.playPause => _Key.space,
      DesktopCommand.next => _Key.right,
      DesktopCommand.previous => _Key.left,
      DesktopCommand.volumeUp => _Key.up,
      DesktopCommand.volumeDown => _Key.down,
      _ => null,
    };
    if (key != null) _press(key);
  }

  // ---- the picture

  static const _middle = 170.0;

  /// How a cover [away] places from the one that plays stands: its size, and
  /// how clearly it shows. Neighbours shrink away before they can overlap.
  static (double, double) _standOf(double away) => (
    math.max(.02, 1 - away.abs() * .76),
    ((.98 - away.abs()) * 6).clamp(0.0, 1.0),
  );

  @override
  HeroPose get hero {
    final away = -_place.value;
    final (size, opacity) = _standOf(away);
    return HeroPose(
      320 + away * 152,
      _middle,
      176 * size * (1 + _jolt.value * .01),
      34 * size,
      turn: away * 10 * math.pi / 180,
      opacity: opacity,
    );
  }

  @override
  void paintShapes(ShapeBrush brush) {
    final scale = frame.scale;
    final plays = _plays.value.clamp(0.0, 1.2);
    for (var k = 0; k < 10; k++) {
      final side = k < 5 ? -1 : 1;
      final i = k % 5;
      final come = stage.rise(time, after: .16 + i * .05, stiffness: 150);
      final beat = stage.still
          ? .3 + i * 7 % 4 * .2
          : math
                .sin(
                  stage.now * (3.1 + i * 7 % 4 * .55) +
                      i * 1.7 +
                      (side > 0 ? .9 : 0),
                )
                .abs();
      final height =
          25 +
          plays *
              (26 + 210 * _loud.value * (.32 + .68 * beat) * (1 - i * .1)) *
              .72;
      brush.bar(
        _colors[i % _colors.length],
        frame.x(320.0 + side * (132 + i * 40)),
        frame.y(_middle),
        25 * come * scale,
        height * come * scale,
      );
    }
  }

  @override
  void paintScene(ShapeBrush brush) {
    final canvas = brush.canvas;
    for (final (i, song) in _songs.indexed.skip(1)) {
      final away = i - _place.value;
      final (size, opacity) = _standOf(away);
      if (opacity <= .01) continue;
      canvas
        ..save()
        ..translate(320 + away * 152, _middle)
        ..rotate(away * 10 * math.pi / 180)
        ..scale(size + (i == _song ? _jolt.value * .01 : 0));
      if (opacity < .99) {
        canvas.saveLayer(
          const Rect.fromLTWH(-90, -90, 180, 180),
          Paint()..color = Colors.black.withValues(alpha: opacity),
        );
      }
      brush.tile(song, Offset.zero, 176, 34);
      if (opacity < .99) canvas.restore();
      canvas.restore();
    }
    _paintSaid(brush);
  }

  void _paintSaid(ShapeBrush brush) {
    final come = stage.rise(time, after: .2, stiffness: 170, damping: .65);
    final opacity = (come * 2).clamp(0.0, 1.0);
    final roll = _formerSaid == _said
        ? 1.0
        : stage.rise(stage.now - _saidAt, stiffness: 260, damping: .85);
    final canvas = brush.canvas
      ..save()
      ..translate(320, 306 + (1 - come) * 30)
      ..clipRect(const Rect.fromLTWH(-280, -17, 560, 34));
    void line(String text, double y) => brush.text(
      text,
      Offset(0, y),
      size: 21,
      color: _ink,
      weight: FontWeight.w700,
      tracking: -.01,
      maxWidth: 540,
      anchor: .5,
      anchorY: .5,
      opacity: opacity,
    );
    if (roll < .98) line(_formerSaid, roll * -36);
    line(_said, (1 - roll) * 36);
    canvas.restore();
  }

  // ---- the controls

  /// The keys of a shortcut one by one, as they are printed on the keyboard.
  static List<String> _capsOf(DesktopCommand command) {
    final shortcut = desktopCommandShortcut(command);
    if (shortcut == null) return const [];
    final label = desktopShortcutLabel(shortcut);
    if (!_isMac) {
      return [
        for (final part in label.split('+'))
          if (part.isNotEmpty) part,
      ];
    }
    final signs = RegExp('[⌃⌥⇧⌘]');
    return [
      for (final sign in signs.allMatches(label)) sign[0]!,
      label.replaceAll(signs, ''),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final rows = [
      (l10n.mornyeSearch, DesktopCommand.search),
      (l10n.desktopMenuMiniPlayer, DesktopCommand.miniPlayer),
      (l10n.desktopWindowFullscreen, DesktopCommand.fullScreen),
    ];
    return Stack(
      fit: StackFit.expand,
      children: [
        // What the keys did, for a screen reader.
        IgnorePointer(
          child: Semantics(
            container: true,
            liveRegion: true,
            label: _said,
            child: const SizedBox.expand(),
          ),
        ),
        DeskControls(
          step: this,
          places: [
            for (var i = 0; i < rows.length; i++)
              Rect.fromLTWH(0, i * 61, stage.columnWidth, 58),
          ],
          children: [
            for (final (i, (name, command)) in rows.indexed)
              _buildRow(name, _capsOf(command), deskRowRadius(i, rows.length)),
          ],
        ),
        StagePoses(
          step: this,
          sizes: [for (final key in _Key.values) Size(key.width, 78)],
          place: (put) {
            for (final (i, key) in _Key.values.indexed) {
              final come = stage.rise(
                time,
                after: .3 + i * .055,
                stiffness: 170,
              );
              put(
                i,
                key.x + key.width / 2,
                key.y + 39 + (1 - come) * 220,
                opacity: (come * 2).clamp(0.0, 1.0),
              );
            }
          },
          children: [
            for (final key in _Key.values)
              Semantics(
                button: true,
                container: true,
                label: _nameOf(key),
                onTap: () => _press(key),
                child: MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    onTapDown: (_) => _press(key),
                    child: CustomPaint(painter: _KeyPainter(this, key)),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  String _nameOf(_Key key) => switch (key) {
    _Key.modifier => _modifier,
    _Key.space => l10n.desktopMenuPlayPause,
    _Key.left => l10n.nowPlayingPreviousTrack,
    _Key.right => l10n.nowPlayingNextTrack,
    _Key.up => l10n.desktopVolumeUp,
    _Key.down => l10n.desktopVolumeDown,
  };

  Widget _buildRow(String name, List<String> caps, BorderRadius radius) =>
      DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xFFFFBB00),
          borderRadius: radius,
        ),
        child: Padding(
          padding: const EdgeInsets.only(left: 24, right: 16),
          child: Row(
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    name,
                    maxLines: 1,
                    style: stage.buttonFont(17.5).copyWith(color: _ink),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              for (final (i, cap) in caps.indexed) ...[
                if (i > 0) const SizedBox(width: 5),
                Container(
                  height: 32,
                  constraints: const BoxConstraints(minWidth: 34),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: _ink,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Center(
                    widthFactor: 1,
                    child: Text(
                      cap,
                      maxLines: 1,
                      style: stage.buttonFont(15).copyWith(color: _light),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      );

  /// Rows of keys grow from the bottom and close into one ground.
  @override
  Path entrance(double f) {
    final path = Path();
    final rows = math.max(4, (stage.height / 160).round());
    final side = stage.height / rows;
    final columns = (stage.width / side).ceil() + 1;
    for (var row = 0; row < rows; row++) {
      for (var column = -1; column < columns; column++) {
        final x = (column + .5 + (row.isOdd ? .5 : .12)) * side;
        final delay =
            (rows - 1 - row) / rows * .22 +
            (x - stage.width * .62).abs() / stage.width * .34;
        final along = smooth(segment(f, delay, .46 + delay));
        if (along <= .01) continue;
        final size = (side + 2) * along;
        path.addRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(x, (row + .5) * side + (1 - along) * 60),
              width: size,
              height: size,
            ),
            Radius.circular(
              mix(side * .3 * along, .1, smooth(segment(along, .8, 1))),
            ),
          ),
        );
      }
    }
    return path;
  }
}

/// A key that sinks into its base while it is pressed.
class _KeyPainter extends CustomPainter {
  _KeyPainter(this.step, this.key) : super(repaint: step.stage);

  final DeskKeyboardStep step;
  final _Key key;

  @override
  void paint(Canvas canvas, Size size) {
    final down = step._pressed[key]!.value;
    final face = Rect.fromLTWH(0, down * 8, size.width, size.height - 9);
    final brush = ShapeBrush(canvas, step.stage, loose: false)
      ..box(
        Rect.fromLTWH(0, 9, size.width, size.height - 9),
        20,
        const Color(0xFFD99A00),
      )
      ..box(
        face,
        20,
        Color.lerp(
          DeskKeyboardStep._ink,
          const Color(0xFFE0457A),
          down.clamp(0.0, 1.0),
        )!,
      );
    final icon = switch (key) {
      _Key.left => Icons.arrow_back,
      _Key.right => Icons.arrow_forward,
      _Key.up => Icons.arrow_upward,
      _Key.down => Icons.arrow_downward,
      _ => null,
    };
    if (icon != null) {
      brush.icon(icon, face.center, 30, DeskKeyboardStep._light);
    } else {
      brush.text(
        key == _Key.space ? 'Space' : DeskKeyboardStep._modifier,
        face.center,
        size: 19,
        color: DeskKeyboardStep._light,
        weight: FontWeight.w700,
        anchor: .5,
        anchorY: .5,
      );
    }
  }

  @override
  bool shouldRepaint(_KeyPainter oldDelegate) => true;
}
