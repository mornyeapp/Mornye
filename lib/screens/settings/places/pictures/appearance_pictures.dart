import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/settings/places/pictures/own_player_picture.dart';
import 'package:mornye/screens/settings/places/pictures/picture_canvas.dart';
import 'package:mornye/screens/settings/places/pictures/picture_facts.dart';
import 'package:mornye/screens/settings/places/pictures/small_app.dart';
import 'package:mornye/theme/app_theme.dart';

/// Theme, layout, text and motion, and the player's look.
class AppearancePictures {
  AppearancePictures(this.kit);

  final PictureCanvas kit;

  PictureFacts get _facts => kit.facts;

  // ---- the player in use, and the one that leaves for it

  late final _own = OwnPlayerPicture(kit);
  late PlayerLook? _player = _facts.player;
  PlayerLook? _playerBefore;

  void clear() => _own.clear();

  // ---- theme

  /// Home as the app looks now. A theme that follows the system is cut in
  /// two, its other half in the colours of the other time of day.
  void theme(Rect room, double open) {
    final app = SmallApp.of(kit, room, open);
    final both = kit.flag('theme both', _facts.themeMode == ThemeMode.system);
    app.show(kit.scheme.surface, () {
      app.home(kit.scheme);
      if (both < .01) return;
      final box = app.box;
      final middle = box.left + box.width * mix(1.35, .5, both);
      final lean = box.width * .2;
      kit.canvas
        ..save()
        ..clipPath(
          Path()..addPolygon([
            Offset(middle + lean, box.top),
            Offset(box.right + lean * 2, box.top),
            Offset(box.right + lean * 2, box.bottom),
            Offset(middle - lean, box.bottom),
          ], true),
        )
        // Cut in one piece: cut one by one, a cover's two halves would show
        // the page between them.
        ..saveLayer(box, Paint());
      app.home(_otherScheme());
      kit.canvas
        ..restore()
        ..restore();
    });
  }

  ({Object key, ColorScheme scheme})? _other;

  /// The scheme the app has at the other time of day.
  ColorScheme _otherScheme() {
    final facts = _facts;
    final dark = !kit.look.isDark;
    final key = (
      dark,
      facts.seed,
      facts.palette,
      facts.wallpaper,
      facts.pureBlack,
      facts.softLight,
    );
    final known = _other;
    if (known != null && known.key == key) return known.scheme;
    final wallpaper = facts.wallpaper;
    final base = switch (wallpaper) {
      null => AppTheme.seedScheme(
        facts.seed,
        dark ? Brightness.dark : Brightness.light,
        palette: facts.palette,
      ),
      _ => dark ? wallpaper.dark : wallpaper.light,
    };
    final scheme = _finished(AppTheme.refreshedScheme(base), dark: dark);
    _other = (key: key, scheme: scheme);
    return scheme;
  }

  /// The two background settings, as DynamicColorWrapper applies them to the
  /// surfaces drawn here.
  ColorScheme _finished(ColorScheme scheme, {required bool dark}) {
    if (dark && _facts.pureBlack) {
      return scheme.copyWith(
        surface: Colors.black,
        onSurface: Colors.white,
        surfaceContainer: const Color(0xFF161616),
      );
    }
    if (!dark && _facts.softLight) {
      final tint = scheme.onSurface.withValues(alpha: .05);
      return scheme.copyWith(
        surface: Color.alphaBlend(tint, scheme.surface),
        surfaceContainer: Color.alphaBlend(tint, scheme.surfaceContainer),
      );
    }
    return scheme;
  }

  // ---- layout

  /// The Library as a grid or a list, as large as the app is drawn.
  void layout(Rect room, double open) {
    final app = SmallApp.of(kit, room, open, above: true);
    final scheme = kit.scheme;
    final u = app.unit;
    final computer = kit.look.computer;
    final grid = kit.flag('layout grid', _facts.libraryGrid);
    final scale = kit.spring('layout scale', _facts.interfaceScale);
    final status = clamped(kit.flag('layout status', !_facts.hideStatusBar));
    app.show(scheme.surface, () {
      kit.placed(app.x, app.y, scale: scale, () {
        final left = computer ? 58.0 : 14.0;
        final top = computer ? 0.0 : 12 * status * u;
        if (!computer) kit.faded(status, () => _statusBar(u));
        kit.text(
          _facts.words.library,
          left * u,
          top + 32 * u,
          18 * u,
          720,
          scheme.onSurface,
        );
        final columns = computer ? 4 : 2;
        final size = computer ? 62.0 : 73.0;
        for (var i = 0; i < 10; i++) {
          final song = i + 1;
          final cell = size + 6;
          final x = mix(left, left + i % columns * cell, grid) * u;
          final y =
              top + mix(46.0 + i * 41, 46 + i ~/ columns * cell, grid) * u;
          final side = mix(34, size, grid) * u;
          if (y * scale > app.box.height) break;
          if (app.belowClip(app.y + y * scale)) continue;
          kit.cover(
            song,
            x + side / 2,
            y + side / 2,
            side / 2,
            corner: mix(8, 13, clamped(grid)) * u,
          );
          kit.faded(1 - grid * 1.6, () {
            final beside = x + 43 * u;
            final width = (computer ? 210 : 104) * u;
            kit
              ..songText(
                song,
                beside,
                y + 15 * u,
                12 * u,
                640,
                scheme.onSurface,
                maxWidth: width,
              )
              ..songText(
                song,
                beside,
                y + 29 * u,
                10 * u,
                500,
                scheme.onSurfaceVariant,
                artist: true,
                maxWidth: width,
              );
          });
        }
      });
      app.bar(scheme, at: 1);
    });
  }

  void _statusBar(double u) {
    final color = kit.scheme.onSurface;
    kit
      ..text('9:12', 16 * u, 15 * u, 8.5 * u, 680, color)
      ..box(154 * u, 8 * u, 13 * u, 7 * u, 2.4 * u, color)
      ..box(167.6 * u, 10 * u, 1.6 * u, 3 * u, .8 * u, color);
  }

  // ---- text and motion

  String? _family;

  static const _hops = [
    SoftShape.cookie9,
    SoftShape.clover,
    SoftShape.sun,
    SoftShape.hexagon,
    SoftShape.flower,
  ];

  /// Two letters in the app's font, and a shape that hops as fast as the app
  /// moves.
  void text(Rect room, double open) {
    final scheme = kit.scheme;
    // Move apart vertically before centring the letters and the track.
    final aspect = room.height / room.width;
    final stack = smooth(segment(aspect, .8, .88));
    final center = smooth(segment(aspect, .88, .96));
    final size = math.min(room.height * mix(.5, .34, stack), room.width * .3);
    final side = kit.isRtl ? -1 : 1;
    double across(double share) =>
        room.center.dx + side * room.width * (share - .5);

    final family = kit.look.fontFamily ?? '';
    final pop = kit.spring('font', 0, stiffness: 200, damping: .5);
    if (_family != null && _family != family) kit.nudge('font', 1);
    _family = family;
    kit.placed(
      across(mix(.3, .5, center)),
      room.top + room.height * mix(.55, .42, stack),
      scale: 1 + pop * .1,
      () => kit.text(
        'Aa',
        0,
        size * .34,
        size,
        720,
        kit.onGround,
        centered: true,
      ),
    );

    final hop = kit.hopTime;
    final turn = hop.floor();
    final along = springAt((hop - turn) * 1.5, stiffness: 90);
    final reach = room.width * mix(.13, .26, center);
    final cx = across(mix(.74, .5, center));
    final cy = room.top + room.height * mix(.5, .74, stack);
    final radius = math.min(room.height * .13, 34.0);
    kit
      ..box(
        cx - reach - radius,
        cy - radius,
        (reach + radius) * 2,
        radius * 2,
        radius,
        scheme.surface.withValues(alpha: .5),
      )
      ..shape(
        kit.morph('hop', _hops[turn % _hops.length]),
        cx + (turn.isOdd ? 1 : -1) * mix(-reach, reach, along),
        cy,
        radius * .86,
        scheme.primary,
        hop * .8,
      );
    kit.faded(kit.flag('snow', _facts.snow), () => _snow(room));
  }

  void _snow(Rect room) {
    final color = kit.onGround.withValues(alpha: .55);
    for (var i = 0; i < 40; i++) {
      final fall = kit.now * (16 + i % 5 * 7) + i * 53;
      kit.dot(
        room.left + i * 37 % 41 / 41 * room.width + math.sin(kit.now + i) * 7,
        room.top + fall % (room.height + 20) - 10,
        1.6 + i % 3,
        color,
      );
    }
  }

  // ---- the player

  /// The player people chose, which fades in over the one before it.
  void player(Rect room, double open) {
    final app = SmallApp.of(kit, room, open, above: true);
    const share = 'player look';
    if (_facts.player != _player) {
      _playerBefore = _player;
      _player = _facts.player;
      kit.nudge(share, 0);
    }
    final here = clamped(kit.spring(share, 1));
    app.show(kit.scheme.surface, () {
      if (here < .99) _show(app, _playerBefore, 1);
      _show(app, _player, here < .99 ? here : 1);
    });
  }

  void _show(SmallApp app, PlayerLook? look, double strength) => look == null
      ? kit.faded(strength, () => _classic(app))
      : _own.paint(look, app.box, strength);

  /// The cover as a card or over the whole screen, in colours that go with it.
  void _classic(SmallApp app) {
    final scheme = kit.scheme;
    final page = Color.lerp(scheme.surface, scheme.primaryContainer, .55)!;
    final full = clamped(kit.flag('player full', _facts.fullScreenCover));
    final moving = clamped(kit.flag('player moving', _facts.movingBackground));
    kit.canvas.drawRect(app.box, kit.fillPaint(page));
    if (moving > .01) _drift(app, scheme, moving);
    final behind = moving > .01 ? null : page;
    if (kit.look.computer) {
      _windowPlayer(app, scheme, behind, full);
    } else {
      _phonePlayer(app, scheme, behind, full);
    }
  }

  void _drift(SmallApp app, ColorScheme scheme, double strength) {
    final box = app.box;
    for (var i = 0; i < 3; i++) {
      final angle = kit.now * .35 * (i.isOdd ? 1 : -1) + i * 2.1;
      kit.dot(
        box.left + box.width * (.5 + .42 * math.cos(angle)),
        box.top + box.height * (.5 + .36 * math.sin(angle * 1.2)),
        box.width * .42,
        (i == 1 ? scheme.primary : scheme.primaryContainer).withValues(
          alpha: (i == 1 ? .2 : .34) * strength,
        ),
      );
    }
  }

  /// Without a [page] colour the background moves, and shows through.
  void _phonePlayer(
    SmallApp app,
    ColorScheme scheme,
    Color? page,
    double full,
  ) {
    final u = app.unit;
    final x = app.x;
    final y = app.y;
    final share = kit.spring('player size', _facts.coverSize);
    final fade = kit.spring('player fade', _facts.coverFade);
    final width = mix(156 * share, 180, full) * u;
    final whole = clamped(kit.flag('player whole', _facts.coverWhole));
    final height = width * mix(1, mix(1.22, 1, whole), full);
    final box = Rect.fromLTWH(
      x + (app.box.width - width) / 2,
      y + mix(40 + (156 - 156 * share) / 2, 0, full) * u,
      width,
      height,
    );
    if (full > .02) {
      kit.fadingCover(
        SmallApp.song,
        box,
        corner: mix(18, 0, full) * u,
        share: fade,
        strength: full,
        sideways: false,
        page: page,
      );
    } else {
      kit.cover(
        SmallApp.song,
        box.center.dx,
        box.center.dy,
        width / 2,
        corner: 18 * u,
      );
    }
    // Leave two lines of headroom for tall glyphs and fallback fonts.
    if (app.belowClip(y + (238 - 34) * u)) return;
    _title(
      app,
      scheme,
      Offset(x + 14 * u, y + 238 * u),
      artistBelow: 17 * u,
      width: 152 * u,
    );
    if (app.belowClip(y + (276 - 8) * u)) return;
    _progress(scheme, Offset(x + 14 * u, y + 276 * u), 152 * u, u);
    final row = y + 315 * u;
    if (app.belowClip(row - 26 * u)) return;
    _pause(scheme, Offset(x + 90 * u, row), 23 * u);
    kit
      ..glyph(Icons.skip_previous, x + 40 * u, row, 26 * u, scheme.onSurface)
      ..glyph(Icons.skip_next, x + 140 * u, row, 26 * u, scheme.onSurface);
  }

  void _windowPlayer(
    SmallApp app,
    ColorScheme scheme,
    Color? page,
    double full,
  ) {
    final u = app.unit;
    final x = app.x;
    final y = app.y;
    final share = kit.spring('player size', _facts.coverSize);
    final fade = kit.spring('player fade', _facts.coverFade);
    final size = mix(130 * share, 233, full) * u;
    final left = x + mix(30, 0, full) * u;
    final top = y + mix((233 - 130 * share) / 2, 0, full) * u;
    final box = Rect.fromLTWH(left, top, size, size);
    final corner = mix(16, 0, full) * u;
    if (full > .02) {
      kit.fadingCover(
        SmallApp.song,
        box,
        corner: corner,
        share: fade,
        strength: full,
        sideways: true,
        page: page,
      );
    } else {
      kit.cover(
        SmallApp.song,
        box.center.dx,
        box.center.dy,
        size / 2,
        corner: corner,
      );
    }
    final beside = x + 196 * u;
    _title(
      app,
      scheme,
      Offset(beside, y + 92 * u),
      artistBelow: 18 * u,
      width: 130 * u,
    );
    _progress(scheme, Offset(beside, y + 134 * u), 116 * u, u);
    _pause(scheme, Offset(beside + 58 * u, y + 172 * u), 20 * u);
    kit.faded(kit.flag('player open', _facts.playerStaysOpen), () {
      kit.box(
        x + 60 * u,
        y + 212 * u,
        220 * u,
        14 * u,
        7 * u,
        scheme.surfaceContainerHigh,
      );
    });
  }

  void _title(
    SmallApp app,
    ColorScheme scheme,
    Offset at, {
    required double artistBelow,
    required double width,
  }) => kit
    ..songText(
      SmallApp.song,
      at.dx,
      at.dy,
      17 * app.unit,
      720,
      scheme.onSurface,
      maxWidth: width,
    )
    ..songText(
      SmallApp.song,
      at.dx,
      at.dy + artistBelow,
      12 * app.unit,
      520,
      scheme.onSurfaceVariant,
      artist: true,
      maxWidth: width,
    );

  void _progress(ColorScheme scheme, Offset at, double width, double u) =>
      kit.wave(
        at.dx,
        at.dy,
        width,
        .4,
        height: 3 * u,
        thickness: 3 * u,
        length: 16 * u,
        color: scheme.primary,
        rest: scheme.outlineVariant,
      );

  void _pause(ColorScheme scheme, Offset at, double radius) => kit
    ..shape(
      SoftShape.cookie9,
      at.dx,
      at.dy,
      radius,
      scheme.primary,
      kit.now * .3,
    )
    ..glyph(Icons.pause, at.dx, at.dy, radius * .9, scheme.onPrimary);
}
