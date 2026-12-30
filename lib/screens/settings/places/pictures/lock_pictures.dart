import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/lock_player_look.dart';
import 'package:mornye/models/lock_player_state.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/settings/places/pictures/own_player_picture.dart';
import 'package:mornye/screens/settings/places/pictures/picture_canvas.dart';
import 'package:mornye/screens/settings/places/pictures/picture_words.dart';
import 'package:mornye/utils/raster_snapshots.dart';
import 'package:mornye/widgets/lock_player/lock_player_cover.dart';
import 'package:mornye/widgets/lock_player/lock_player_scene.dart';
import 'package:mornye/widgets/lock_player/lock_player_stage.dart';

/// The looks of the lock screen player beside each other, the chosen one
/// larger. On a computer they are the page it shows while nobody uses it. One
/// people put together stands between two of the app's own.
class LockPictures {
  LockPictures(this.kit);

  final PictureCanvas kit;

  LockPlayerLook get _look => kit.facts.lockPlayer;
  bool get _isMornye => kit.facts.lockPlayerIsMornye;
  late final _own = OwnPlayerPicture(kit);

  /// What is shown, where null is the one that was put together.
  List<LockPlayerStyle?> get _shown => kit.facts.lockLook == null
      ? LockPlayerStyle.values
      : const [LockPlayerStyle.clock, null, LockPlayerStyle.cover];

  LockPlayerStyle? get _chosen =>
      kit.facts.lockLook == null ? _look.style : null;

  Size get _page => kit.look.computer
      ? const Size(1280, 780)
      : kit.look.tablet
      ? const Size(1160, 780)
      : const Size(360, 776);

  LookForm get _form => kit.look.computer
      ? LookForm.computer
      : kit.look.tablet
      ? LookForm.tablet
      : LookForm.phone;

  void lock(Rect room, double open) {
    final screens = _screensNow();
    final page = _page;
    final on = clamped(kit.flag('lock on', _look.enabled));
    final shown = _shown;
    final chosen = [
      for (final style in shown)
        clamped(kit.flag(('lock look', style), style == _chosen), 0, 1.1),
    ];
    final strength = mix(.62, 1, on);
    if (page.width < page.height) {
      const small = .84;
      const gap = 14.0;
      final sum = chosen.fold(0.0, (sum, at) => sum + mix(small, 1, at));
      final height = math.min(
        room.height * .87,
        (room.width - gap * 4) / sum * page.height / page.width,
      );
      var x = room.center.dx - (height * page.aspectRatio * sum + gap * 2) / 2;
      for (var i = 0; i < chosen.length; i++) {
        final tall = height * mix(small, 1, chosen[i]);
        final wide = tall * page.aspectRatio;
        _screen(
          shown[i],
          screens,
          Rect.fromLTWH(x, room.center.dy - tall / 2, wide, tall),
          mix(.78, 1, chosen[i]) * strength,
          height * .06,
        );
        x += wide + gap;
      }
      return;
    }
    // Wide pages stand behind each other, the chosen one in front.
    final height = math.min(
      room.height * .74,
      room.width * .66 / page.aspectRatio,
    );
    final width = height * page.aspectRatio;
    final reach = math.min(width * .52, (room.width - width * .8) / 2);
    final at = kit.spring('lock at', shown.indexOf(_chosen).toDouble());
    final places = [
      for (var i = 0; i < 3; i++) (index: i, along: (i - at + 1.5) % 3 - 1.5),
    ]..sort((a, b) => b.along.abs().compareTo(a.along.abs()));
    for (final (:index, :along) in places) {
      final away = along.abs();
      final size = mix(1, .74, math.min(1, away));
      _screen(
        shown[index],
        screens,
        Rect.fromCenter(
          center: room.center.translate(
            reach * along * (kit.isRtl ? -1 : 1),
            0,
          ),
          width: width * size,
          height: height * size,
        ),
        clamped((1.5 - away) * 2.4) * strength,
        height * .07 * size,
        dimmed: .35 * math.min(1, away),
      );
    }
  }

  void _screen(
    LockPlayerStyle? style,
    List<ui.Image>? screens,
    Rect box,
    double alpha,
    double corner, {
    double dimmed = 0,
  }) {
    if (alpha < .02) return;
    final outline = RRect.fromRectAndRadius(box, Radius.circular(corner));
    kit.faded(alpha, () {
      final canvas = kit.canvas;
      canvas.drawRRect(
        outline.shift(Offset(0, corner * .35)).inflate(corner * .12),
        kit.fillPaint(kit.scheme.shadow.withValues(alpha: .16)),
      );
      if (style != null && screens == null) {
        canvas.drawRRect(outline, kit.fillPaint(kit.scheme.surface));
        return;
      }
      kit.clipped(
        outline,
        () => style == null
            ? _own.paint(kit.facts.lockLook!, box, 1, form: _form)
            : kit.image(
                screens![style.index],
                box,
                quality: FilterQuality.medium,
              ),
      );
      if (dimmed > .01) {
        canvas.drawRRect(
          outline,
          kit.fillPaint(kit.scheme.surface.withValues(alpha: dimmed)),
        );
      }
    });
  }

  // ---- the screens, drawn once

  List<ui.Image>? _screens;
  Object? _drawnFor;

  /// The pages as they look now, or null while nothing can be drawn ahead.
  List<ui.Image>? _screensNow() {
    final words = kit.facts.words;
    final songs = [kit.songAt(0), kit.songAt(1), kit.songAt(2)];
    final drawnFor = (
      _isMornye,
      kit.scheme,
      _page,
      kit.look.pixelRatio,
      words.locale,
      words.exampleTitle,
      songs[0],
      songs[1],
      songs[2],
    );
    if (_screens != null && _drawnFor == drawnFor) return _screens;
    if (!RasterSnapshots.ready) return null;
    _clearScreens();
    _drawnFor = drawnFor;
    return _screens = [
      for (final style in LockPlayerStyle.values)
        _drawScreen(
          style,
          LockPlayerSong(
            id: style.name,
            title: songs[style.index]?.title ?? words.exampleTitle,
            artist: songs[style.index]?.artist ?? words.exampleArtist,
            length: const Duration(minutes: 3, seconds: 23),
          ),
          words.locale,
        ),
    ];
  }

  ui.Image _drawScreen(
    LockPlayerStyle style,
    LockPlayerSong song,
    String locale,
  ) {
    final page = _page;
    final alone = kit.look.computer;
    final light = !kit.look.isDark;
    final cover = _drawCover(style.index, light: light);
    final scene = _isMornye
        ? LockPlayerScene.mornye(reduced: true, calm: true)
        : LockPlayerScene(reduced: true, calm: true);
    scene
      ..holdsStill = true
      ..setLight(light)
      ..setState(LockPlayerState(song: song, playing: true, canLove: true))
      ..setLayout(
        scene.layoutOf(
          page: page,
          style: style,
          padding: EdgeInsets.zero,
          text: 1,
          leftAlone: alone,
        ),
        jump: true,
      )
      ..setTime('08', '26', _day(locale))
      ..setLyrics(
        LockPlayerLyrics('', [
          for (final (i, line) in PictureWords.lyrics.indexed)
            LockPlayerLine(60.0 + i * 20, line),
        ]),
        on: style == LockPlayerStyle.lyrics,
      )
      ..setOnlyCover(cover)
      ..step(0, 71);
    final sharp =
        kit.look.pixelRatio *
        (page.width < page.height ? 220 : 200) /
        page.height;
    final size = page * sharp;
    final recorder = ui.PictureRecorder();
    scene.paint(Canvas(recorder)..scale(sharp), page);
    final drawn = recorder.endRecording();
    final image = drawn.toImageSync(size.width.ceil(), size.height.ceil());
    drawn.dispose();
    scene.dispose();
    cover.dispose();
    return image;
  }

  String _day(String locale) {
    try {
      return lockPlayerDate(locale, mornye: _isMornye)(DateTime.now());
    } catch (_) {
      // Dates of this language are not loaded: the page does without.
      return '';
    }
  }

  /// One of the pictures' own covers. Seen through the time it is nearer to
  /// the colour of the digits, as a real one is.
  LockCover _drawCover(int index, {required bool light}) {
    const side = 480;
    final box = Offset.zero & Size.square(side.toDouble());
    final color = switch (index) {
      1 => kit.scheme.tertiary,
      _ => kit.scheme.primary,
    };
    final tint = lockTintOf(color);
    ui.Image paint({required bool window}) {
      final recorder = ui.PictureRecorder();
      final page = kit.canvas;
      kit.canvas = Canvas(recorder);
      kit.coverIn(index, box);
      if (window) {
        final digits = LockColours.between(tint, tint, 0, light: light).digits;
        kit.canvas.drawRect(
          box,
          Paint()..color = digits.withValues(alpha: .55),
        );
      }
      kit.canvas = page;
      final drawn = recorder.endRecording();
      final image = drawn.toImageSync(side, side);
      drawn.dispose();
      return image;
    }

    final picture = paint(window: false);
    // In a light theme these covers are pale, whatever their main colour.
    final most = light ? Color.lerp(color, Colors.white, .72)! : color;
    return LockCover.drawn(
      picture: picture,
      window: _isMornye ? null : paint(window: true),
      ground: _isMornye ? LockGround.drawn(picture, most) : null,
      tint: tint,
    );
  }

  void clear() {
    _own.clear();
    _clearScreens();
  }

  void _clearScreens() {
    for (final screen in _screens ?? const <ui.Image>[]) {
      screen.dispose();
    }
    _screens = null;
    _drawnFor = null;
  }
}
