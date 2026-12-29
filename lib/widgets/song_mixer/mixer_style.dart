import 'dart:math' as math;

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/song_mixer_provider.dart';
import 'package:mornye/services/song_parts.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_symbols.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/theme/mornye_theme.dart';

/// The colours and the shape of the mixer in each style: Material's thick
/// sliders with a handle, or plain filled tiles.
@immutable
class MixerStyle {
  const MixerStyle._({
    required this.scheme,
    required this.tiles,
    required this.fills,
    required this.tracks,
    required this.onFills,
    required this.onTracks,
    required this.handles,
    required this.changed,
    required this.open,
  });

  factory MixerStyle.of(BuildContext context, ColorScheme scheme) =>
      context.isMornye
      ? MixerStyle._tiles(scheme)
      : MixerStyle._sliders(scheme);

  factory MixerStyle._sliders(ColorScheme c) {
    final dark = c.brightness == Brightness.dark;
    Color mix(Color a, Color b, double t) => Color.lerp(a, b, t)!;
    Color track(Color container) =>
        mix(c.surfaceContainerHighest, container, dark ? 0.35 : 0.5);
    return MixerStyle._(
      scheme: c,
      tiles: false,
      fills: (
        vocals: mix(c.primaryContainer, c.primary, dark ? 0.14 : 0.22),
        music: mix(c.tertiaryContainer, c.tertiary, dark ? 0.08 : 0.2),
      ),
      tracks: (
        vocals: track(c.primaryContainer),
        music: track(c.tertiaryContainer),
      ),
      onFills: (vocals: c.onPrimaryContainer, music: c.onTertiaryContainer),
      onTracks: (vocals: c.onSurface, music: c.onSurface),
      handles: (vocals: c.primary, music: c.tertiary),
      changed: (on: c.onPrimaryContainer, fill: c.primaryContainer),
      open: (on: c.onPrimary, fill: c.primary),
    );
  }

  factory MixerStyle._tiles(ColorScheme c) {
    final on = c.onSurface;
    final ink = Color.lerp(c.surface, Colors.black, 0.5)!;
    final fill = on.withValues(alpha: 0.92);
    final track = on.withValues(alpha: 0.16);
    return MixerStyle._(
      scheme: c,
      tiles: true,
      fills: (vocals: fill, music: fill),
      tracks: (vocals: track, music: track),
      onFills: (
        vocals: ink.withValues(alpha: 0.62),
        music: ink.withValues(alpha: 0.62),
      ),
      onTracks: (vocals: on, music: on),
      handles: (vocals: on, music: on),
      changed: (on: on, fill: on.withValues(alpha: 0.34)),
      open: (on: c.surface, fill: on.withValues(alpha: 0.85)),
    );
  }

  final ColorScheme scheme;

  /// Filled tiles without a gap, a handle or a bubble.
  final bool tiles;
  final ({Color vocals, Color music}) fills, tracks, onFills, onTracks, handles;

  /// A button of the mixer that is not chosen.
  Color get rest => scheme.onSurface.withValues(alpha: 0.16);

  /// The player's button with a part turned down, and with the mixer open.
  final ({Color on, Color fill}) changed, open;

  static Color pick(({Color vocals, Color music}) of, SongPart part) =>
      part == SongPart.vocals ? of.vocals : of.music;

  @override
  bool operator ==(Object other) =>
      other is MixerStyle && other.scheme == scheme && other.tiles == tiles;

  @override
  int get hashCode => Object.hash(scheme, tiles);
}

/// How a song is mixed, in the words of the mixer.
String songLevelsLabel(AppLocalizations l10n, SongLevels levels) {
  if (levels == SongLevels.whole) return l10n.songMixerWhole;
  if (levels == SongLevels.musicOnly) return l10n.songMixerMusicOnly;
  if (levels == SongLevels.vocalsOnly) return l10n.songMixerVocalsOnly;
  String part(String name, double level) => '$name ${(level * 100).round()}%';
  return [
    if (levels.vocals < 1) part(l10n.songPartVocals, levels.vocals),
    if (levels.music < 1) part(l10n.songPartMusic, levels.music),
  ].join(' \u00b7 ');
}

/// A spring that a finger can redirect at any moment.
class MixerSpring {
  MixerSpring(this.value, this.stiffness, this.damping) : target = value;

  double value;
  double target;
  double velocity = 0;
  final double stiffness;

  /// 1 comes to rest without passing the target.
  final double damping;

  bool get resting => value == target && velocity == 0;

  void jump(double to) {
    value = target = to;
    velocity = 0;
  }

  void step(double seconds) {
    if (resting) return;
    final friction = 2 * damping * math.sqrt(stiffness);
    for (var left = math.min(seconds, 0.1); left > 0; left -= 1 / 240) {
      final dt = math.min(left, 1 / 240);
      velocity += (stiffness * (target - value) - friction * velocity) * dt;
      value += velocity * dt;
    }
    if ((value - target).abs() < 0.0005 && velocity.abs() < 0.005) {
      jump(target);
    }
  }
}

/// How far [value] is from [a] to [b], from 0 to 1.
double mixerRamp(double value, double a, double b) =>
    ((value - a) / (b - a)).clamp(0.0, 1.0);

double mixerSmooth(double t) {
  final v = t.clamp(0.0, 1.0);
  return v * v * (3 - 2 * v);
}

/// [seconds] of a frame at the pace chosen in Settings.
double mixerPace(double seconds) => seconds / MotionPace.timeScale;

/// The least change of a slider that a press may be before it is a slide.
const double mixerSlop = 6;

/// A slider catches its ends, with a tick of the phone as it does.
double mixerCaught(double level, double before) {
  final caught = level > 0.965
      ? 1.0
      : level < 0.035
      ? 0.0
      : level;
  if ((caught == 0 || caught == 1) && caught != before) {
    HapticFeedback.selectionClick();
  }
  return caught;
}

/// Sets one part of the song, and remembers where to bring it back to.
class MixerLevels {
  final _last = {for (final part in SongPart.values) part: 1.0};

  double of(SongPart part) => playbackSongLevels.value.of(part);

  void set(SongPart part, double level) {
    final before = of(part);
    playbackSongLevels.value = playbackSongLevels.value.withPart(
      part,
      mixerCaught(level.clamp(0.0, 1.0), before),
    );
  }

  /// A finger let go of [part], which stood at [from] before.
  void keep(SongPart part, double from) {
    final level = of(part);
    if (level > 0.1) {
      _last[part] = level;
    } else if (from > 0.1) {
      _last[part] = from;
    }
  }

  /// Silences [part], or brings back the level it had.
  void toggle(SongPart part) {
    final before = of(part);
    playbackSongLevels.value = playbackSongLevels.value.withPart(
      part,
      before > 0.02 ? 0 : _last[part]!,
    );
    keep(part, before);
    HapticFeedback.lightImpact();
  }
}

/// The app's own glyph for [icon], as the canvas needs it.
({IconData icon, bool filled}) mixerGlyph(BuildContext context, IconData icon) {
  if (context.isMornye) return (icon: mornyeIconFor(icon), filled: true);
  return materialSymbolFor(icon) ?? (icon: icon, filled: true);
}

void paintMixerGlyph(
  Canvas canvas,
  ({IconData icon, bool filled}) glyph,
  Offset center,
  double size,
  Color color, {

  /// From 0 to 1: how much of the line through it is drawn, over [behind].
  double crossed = 0,
  Color behind = Colors.transparent,
}) {
  final icon = glyph.icon;
  final painter = TextPainter(
    textDirection: TextDirection.ltr,
    text: TextSpan(
      text: String.fromCharCode(icon.codePoint),
      style: TextStyle(
        inherit: false,
        color: color,
        fontSize: size,
        fontFamily: icon.fontFamily,
        package: icon.fontPackage,
        fontVariations: [
          FontVariation('FILL', glyph.filled ? 1 : 0),
          FontVariation('opsz', size.clamp(20, 48)),
        ],
      ),
    ),
  )..layout();
  painter.paint(canvas, center - Offset(painter.width / 2, painter.height / 2));
  painter.dispose();
  if (crossed <= 0.01) return;
  final scale = size / 24;
  final from = center + Offset(-8.6, -8.6) * scale;
  final to = Offset.lerp(from, center + Offset(8.6, 8.6) * scale, crossed)!;
  final line = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;
  canvas
    ..drawLine(
      from,
      to,
      line
        ..color = behind
        ..strokeWidth = 5 * scale,
    )
    ..drawLine(
      from,
      to,
      line
        ..color = color
        ..strokeWidth = 2.1 * scale,
    );
}

/// The voice as a line: how far it swings [along] the way from its mark.
double vocalSwing(SongPartsMeter meter, double along, double phase) =>
    17 *
    math.pow(meter.loudness(SongPart.vocals, along / 190), 0.8) *
    math.sin(along / 34 * 2 * math.pi - phase * 3.4);
