import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/material_symbols.dart';
import 'package:mornye/widgets/settings_group.dart' show settingsGroupColor;
import 'package:mornye/widgets/settings_previews.dart';

// Drawings of what the Playback and Podcasts options do, for a Material
// phone. Each moves to a new value with SettingsPreviewMotion.

/// The numbers a drawing animates between.
@immutable
class _Mix {
  const _Mix(this.values);

  final List<double> values;

  double operator [](int index) => values[index];

  static _Mix lerp(_Mix a, _Mix b, double t) => _Mix([
    for (var index = 0; index < b.values.length; index++)
      lerpDouble(index < a.values.length ? a[index] : b[index], b[index], t)!,
  ]);

  @override
  bool operator ==(Object other) =>
      other is _Mix && listEquals(other.values, values);

  @override
  int get hashCode => Object.hashAll(values);
}

/// What a drawing paints with: the colour roles, the group's own fill
/// beneath it and a small label style for numbers.
@immutable
class _Pen {
  _Pen(BuildContext context)
    : scheme = Theme.of(context).colorScheme,
      ground = settingsGroupColor(context),
      label = (Theme.of(context).textTheme.labelSmall ?? const TextStyle())
          .copyWith(fontSize: 8.5, fontWeight: FontWeight.w700, height: 1);

  final ColorScheme scheme;
  final Color ground;
  final TextStyle label;

  Color get strong => scheme.onSurface;
  Color get quiet => scheme.onSurfaceVariant;
  Color get faint => scheme.outlineVariant;
  Color get accent => scheme.primary;
  Color get accentFill => scheme.primaryContainer;
  Color get fill => scheme.surfaceContainerHighest;

  /// The bar's selected pill and what sits on it.
  Color get chosen => scheme.secondaryContainer;
  Color get onChosen => scheme.onSecondaryContainer;

  @override
  bool operator ==(Object other) =>
      other is _Pen &&
      other.scheme == scheme &&
      other.ground == ground &&
      other.label == label;

  @override
  int get hashCode => Object.hash(scheme, ground, label);
}

typedef _Draw = void Function(Canvas canvas, Size size, _Mix mix, _Pen pen);

/// A drawing that moves to [target] and paints itself with [draw].
Widget _sketch(BuildContext context, List<double> target, _Draw draw) {
  final pen = _Pen(context);
  return SettingsPreviewMotion<_Mix>(
    value: _Mix(target),
    lerp: _Mix.lerp,
    builder: (context, mix) =>
        CustomPaint(size: Size.infinite, painter: _Sketch(mix, pen, draw)),
  );
}

class _Sketch extends CustomPainter {
  _Sketch(this.mix, this.pen, this.draw);

  final _Mix mix;
  final _Pen pen;
  final _Draw draw;

  @override
  void paint(Canvas canvas, Size size) => draw(canvas, size, mix, pen);

  @override
  bool shouldRepaint(_Sketch old) =>
      old.mix != mix || old.pen != pen || old.draw != draw;
}

Color _alpha(Color color, double opacity) =>
    color.withValues(alpha: color.a * opacity.clamp(0.0, 1.0));

Paint _stroke(Color color, double width) => Paint()
  ..color = color
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..strokeCap = StrokeCap.round;

void _line(Canvas canvas, Offset a, Offset b, Color color, double width) {
  if (color.a <= 0) return;
  canvas.drawLine(a, b, _stroke(color, width));
}

/// A dotted line from [a] to [b], for something waiting or paused.
void _dots(Canvas canvas, Offset a, Offset b, Color color, {double gap = 6}) {
  if (color.a <= 0) return;
  final length = (b - a).distance;
  if (length <= 0) return;
  final paint = Paint()..color = color;
  for (var d = 0.0; d <= length; d += gap) {
    canvas.drawCircle(Offset.lerp(a, b, d / length)!, 1.3, paint);
  }
}

/// A dashed line from [a] to [b].
void _dashes(Canvas canvas, Offset a, Offset b, Color color, double width) {
  if (color.a <= 0) return;
  final length = (b - a).distance;
  if (length <= 0) return;
  final paint = _stroke(color, width)..strokeCap = StrokeCap.butt;
  for (var d = 0.0; d < length; d += 8) {
    canvas.drawLine(
      Offset.lerp(a, b, d / length)!,
      Offset.lerp(a, b, math.min(d + 4, length) / length)!,
      paint,
    );
  }
}

/// An app icon drawn the way [AppIcon] shows it on a Material page.
void _glyph(
  Canvas canvas,
  IconData icon,
  Offset center,
  double size,
  Color color,
) {
  if (color.a <= 0) return;
  final symbol = materialSymbolFor(icon);
  final glyph = symbol?.icon ?? icon;
  final painter = TextPainter(
    text: TextSpan(
      text: String.fromCharCode(glyph.codePoint),
      style: TextStyle(
        inherit: false,
        fontFamily: glyph.fontFamily,
        package: glyph.fontPackage,
        fontSize: size,
        height: 1,
        color: color,
        fontVariations: symbol == null
            ? null
            : [
                FontVariation('FILL', symbol.filled ? 1 : 0),
                FontVariation('opsz', size.clamp(20, 48).toDouble()),
              ],
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  painter.paint(canvas, center - Offset(painter.width / 2, painter.height / 2));
  painter.dispose();
}

/// [text] centred on [center], for a number that is the setting itself.
void _text(Canvas canvas, String text, Offset center, TextStyle style) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();
  painter.paint(canvas, center - Offset(painter.width / 2, painter.height / 2));
  painter.dispose();
}

/// A round button glyph drawn over a disc of the group's fill, so lines
/// passing behind it stop at its edge.
void _marker(
  Canvas canvas,
  _Pen pen,
  IconData icon,
  Offset center,
  double size,
  Color color,
) {
  canvas.drawCircle(center, size * 0.62, Paint()..color = pen.ground);
  _glyph(canvas, icon, center, size, color);
}

/// A title line over a subtitle line from [start], the title [width] long;
/// the subtitle leaves [indent] at its start for a mark.
void _titleLines(
  Canvas canvas,
  _Pen pen,
  Offset start,
  double width, {
  double gap = 6,
  double indent = 0,
  double opacity = 1,
  Color? title,
}) {
  _line(
    canvas,
    start,
    start + Offset(width, 0),
    _alpha(title ?? pen.strong, 0.85 * opacity),
    3,
  );
  _line(
    canvas,
    start + Offset(indent, gap),
    start + Offset(indent + width * 0.55, gap),
    _alpha(pen.quiet, 0.6 * opacity),
    2.5,
  );
}

// The app's boxed list rows, scaled down; every list drawing uses them.
const _rowHeight = 18.0;
const _rowStep = _rowHeight + 2;

/// Runs [paint] clipped to the box with a list's outer corners, so rows
/// sliding past its top or bottom edge go under it.
void _listWindow(Canvas canvas, Size size, VoidCallback paint) {
  canvas.save();
  canvas.clipRRect(
    RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(6)),
  );
  paint();
  canvas.restore();
}

/// A list row as the app draws it: a cover, a title over a subtitle and
/// [trailing] glyphs at the right edge, then [reserved] empty places for
/// glyphs drawn by the caller, at [opacity]. [first] and [last] (0 to 1)
/// round the corners of a row that ends its group.
void _listRow(
  Canvas canvas,
  _Pen pen,
  Rect rect, {
  required Color cover,
  Color? surface,
  Color? title,
  double first = 0,
  double last = 0,
  double titleShare = 0.6,
  double subtitleIndent = 0,
  List<(IconData, Color)> trailing = const [],
  int reserved = 0,
  double opacity = 1,
}) {
  if (opacity <= 0.01) return;
  Radius corner(double end) =>
      Radius.circular(lerpDouble(2, 6, end.clamp(0.0, 1.0))!);
  canvas.drawRRect(
    RRect.fromRectAndCorners(
      rect,
      topLeft: corner(first),
      topRight: corner(first),
      bottomLeft: corner(last),
      bottomRight: corner(last),
    ),
    Paint()..color = _alpha(surface ?? pen.fill, opacity),
  );
  final side = rect.height - 6;
  final art = Rect.fromLTWH(rect.left + 3, rect.top + 3, side, side);
  canvas.drawRRect(
    RRect.fromRectAndRadius(art, const Radius.circular(3)),
    Paint()..color = _alpha(cover, opacity),
  );
  // The lines scale with the row and leave the trailing glyphs their room.
  final left = art.right + 6;
  final slots = trailing.length + reserved;
  final span = rect.right - 10 - slots * 18 - left;
  _titleLines(
    canvas,
    pen,
    Offset(left, rect.top + 6),
    span * titleShare,
    indent: subtitleIndent,
    opacity: opacity,
    title: title,
  );
  for (final (index, (icon, color)) in trailing.indexed) {
    final x = rect.right - 12 - (slots - 1 - index) * 18;
    _glyph(canvas, icon, Offset(x, rect.center.dy), 13, _alpha(color, opacity));
  }
}

// Volume ---------------------------------------------------------------------

/// Songs as bars, evened out to the dashed target ([preamp]) while [on]:
/// per song or per [album]; quiet songs rise only with [boost].
class NormalizationPreview extends StatelessWidget {
  const NormalizationPreview({
    super.key,
    required this.on,
    required this.album,
    required this.boost,
    required this.preamp,
  });

  /// The height of its box on the page.
  static const double height = 56;

  final bool on;
  final bool album;
  final bool boost;

  /// Decibels, -15 to +6.
  final double preamp;

  @override
  Widget build(BuildContext context) => _sketch(context, [
    on ? 1 : 0,
    album ? 1 : 0,
    boost ? 1 : 0,
    preamp.clamp(-15, 6).toDouble(),
  ], _paintNormalization);
}

// Three albums of five songs: loud, quiet and in between.
const _loudness = [
  0.78, 0.92, 0.66, 1.0, 0.84, //
  0.34, 0.46, 0.3, 0.52, 0.4, //
  0.7, 0.56, 0.8, 0.62, 0.74,
];
const _albumSongs = 5;

void _paintNormalization(Canvas canvas, Size size, _Mix mix, _Pen pen) {
  final on = mix[0], album = mix[1], boost = mix[2];
  final target = (0.62 + mix[3] * 0.024).clamp(0.22, 0.9);
  const barWidth = 8.0;
  final count = _loudness.length;
  final albums = count ~/ _albumSongs;
  // One empty step between albums.
  final step = (size.width - barWidth) / (count - 1 + albums - 1);
  final center = size.height / 2;
  double gain(double loudness) {
    final gain = target - loudness;
    return gain > 0 ? gain * boost : gain;
  }

  final albumLoudness = [
    for (var index = 0; index < albums; index++)
      _loudness
              .skip(index * _albumSongs)
              .take(_albumSongs)
              .reduce((a, b) => a + b) /
          _albumSongs,
  ];
  final paint = Paint()
    ..color = Color.lerp(_alpha(pen.quiet, 0.6), pen.accent, on)!;
  // While leveling, an outline keeps each song's own loudness in view.
  final ghost = _stroke(_alpha(pen.faint, on), 1.2);
  RRect bar(double left, double height) => RRect.fromLTRBR(
    left,
    center - height / 2,
    left + barWidth,
    center + height / 2,
    const Radius.circular(barWidth / 2),
  );
  for (var index = 0; index < count; index++) {
    final own = _loudness[index];
    final perSong = own + gain(own);
    final perAlbum = own + gain(albumLoudness[index ~/ _albumSongs]);
    final leveled = lerpDouble(perSong, perAlbum, album)!.clamp(0.12, 1.0);
    final height = size.height * lerpDouble(own, leveled, on)!;
    final left = (index + index ~/ _albumSongs) * step;
    if (on > 0) {
      canvas.drawRRect(bar(left, size.height * own).deflate(0.6), ghost);
    }
    canvas.drawRRect(bar(left, height), paint);
  }
  if (on <= 0) return;
  // Dashes at the target level once normalization is on.
  final guide = _alpha(pen.scheme.outline, 0.6 * on);
  for (final y in [
    center - size.height * target / 2 - 4,
    center + size.height * target / 2 + 4,
  ]) {
    _dashes(canvas, Offset(0, y), Offset(size.width, y), guide, 1.5);
  }
}

/// The player's volume row with a mark at [level] percent: while [on] the
/// handle waits there, where a prompt asks before it goes louder.
class LoudVolumePreview extends StatelessWidget {
  const LoudVolumePreview({super.key, required this.on, required this.level});

  /// The height of its box on the page.
  static const double height = 36;

  final bool on;
  final int level;

  @override
  Widget build(BuildContext context) =>
      _sketch(context, [on ? 1 : 0, level.toDouble()], _paintLoudVolume);
}

/// The player's volume row at [y]: the quiet speaker, the track and the
/// loud speaker. Returns the track's ends.
(double, double) _volumeRow(Canvas canvas, _Pen pen, Size size, double y) {
  _glyph(canvas, Icons.volume_mute_rounded, Offset(9, y), 18, pen.quiet);
  _glyph(
    canvas,
    Icons.volume_up_rounded,
    Offset(size.width - 10, y),
    18,
    pen.quiet,
  );
  return (30, size.width - 30);
}

/// The volume handle, an upright bar as the app's sliders draw it.
void _volumeHandle(Canvas canvas, _Pen pen, double x, double y) =>
    _line(canvas, Offset(x, y - 11), Offset(x, y + 11), pen.accent, 4);

void _paintLoudVolume(Canvas canvas, Size size, _Mix mix, _Pen pen) {
  final on = mix[0];
  final y = size.height / 2;
  final (left, right) = _volumeRow(canvas, pen, size, y);
  // Unasked, the handle runs on to a loud level; asked, it waits at the mark.
  final mark = lerpDouble(left, right, mix[1] / 100)!;
  final handle = lerpDouble(lerpDouble(left, right, 0.92)!, mark, on)!;
  _line(canvas, Offset(left, y), Offset(handle, y), pen.accent, 6);
  _line(
    canvas,
    Offset(handle, y),
    Offset(right, y),
    _alpha(pen.fill, 1 - on),
    6,
  );
  // Past the mark the track asks first: an ear, then a dashed stretch.
  _dashes(
    canvas,
    Offset(handle + 30, y),
    Offset(right, y),
    _alpha(pen.quiet, 0.7 * on),
    3,
  );
  _volumeHandle(canvas, pen, handle, y);
  if (on <= 0) return;
  final ear = Offset(handle + 17, y);
  final radius = 11 * (0.6 + 0.4 * on);
  canvas.drawCircle(ear, radius, Paint()..color = _alpha(pen.fill, on));
  _glyph(canvas, Icons.hearing, ear, 14 * on, _alpha(pen.strong, on));
}

/// The player's volume row with its steps: the phone's coarse ones, or 1%
/// steps while [fine].
class FineVolumePreview extends StatelessWidget {
  const FineVolumePreview({super.key, required this.fine});

  /// The height of its box in the row.
  static const double height = 32;

  final bool fine;

  @override
  Widget build(BuildContext context) =>
      _sketch(context, [fine ? 1 : 0], _paintFineVolume);
}

void _paintFineVolume(Canvas canvas, Size size, _Mix mix, _Pen pen) {
  final fine = mix[0];
  // The ticks above the track and the handle across it, centred together.
  final y = size.height / 2 + 1.8;
  final (left, right) = _volumeRow(canvas, pen, size, y);
  const coarseSteps = 15;
  const fineSteps = 100;
  const wanted = 0.47;
  void ticks(int steps, double opacity) {
    final color = _alpha(pen.quiet, 0.55 * opacity);
    for (var step = 0; step <= steps; step++) {
      final x = lerpDouble(left, right, step / steps)!;
      _line(canvas, Offset(x, y - 16), Offset(x, y - 12), color, 1.2);
    }
  }

  ticks(coarseSteps, 1 - fine);
  ticks(fineSteps, fine);
  final coarse = (wanted * coarseSteps).round() / coarseSteps;
  final value = lerpDouble(
    left,
    right,
    lerpDouble(coarse, (wanted * fineSteps).round() / fineSteps, fine)!,
  )!;
  _line(canvas, Offset(left, y), Offset(right, y), pen.fill, 6);
  _line(canvas, Offset(left, y), Offset(value, y), pen.accent, 6);
  _volumeHandle(canvas, pen, value, y);
}

// Audio output ---------------------------------------------------------------

/// A listener in headphones. Off, the sound sits at the ears; while [on] it
/// spreads around the head.
class SpatialAudioPreview extends StatelessWidget {
  const SpatialAudioPreview({super.key, required this.on});

  /// The height of its box on the page.
  static const double height = 80;

  final bool on;

  @override
  Widget build(BuildContext context) =>
      _sketch(context, [on ? 1 : 0], _paintSpatial);
}

// Where each source stands while spatial audio is off: three at each ear,
// one above the other.
const _atEars = [(-1, -1), (-1, 0), (1, -1), (1, 1), (1, 0), (-1, 1)];

void _paintSpatial(Canvas canvas, Size size, _Mix mix, _Pen pen) {
  final on = mix[0];
  final center = size.center(Offset.zero);
  const head = 13.0;
  const ear = head * 1.18;
  final rx = math.min(size.width / 2 - 10, size.height * 1.5);
  final ry = size.height / 2 - 8;
  // Six sources around the head, from the left through the top and back.
  for (var index = 0; index < 6; index++) {
    final angle = math.pi + index * (2 * math.pi / 6) + math.pi / 6;
    final around = center + Offset(math.cos(angle) * rx, math.sin(angle) * ry);
    final (side, row) = _atEars[index];
    final atEar = center + Offset(side * (ear + 12), row * ry);
    final source = Offset.lerp(atEar, around, on)!;
    canvas.drawCircle(
      source,
      3.5,
      Paint()..color = Color.lerp(pen.quiet, pen.accent, on)!,
    );
    if (on <= 0) continue;
    // Two short waves facing the listener.
    final toward = center - source;
    final facing = math.atan2(toward.dy, toward.dx);
    for (final radius in [7.0, 11.0]) {
      canvas.drawArc(
        Rect.fromCircle(center: source, radius: radius),
        facing - 0.6,
        1.2,
        false,
        _stroke(_alpha(pen.accent, on * (radius < 9 ? 0.8 : 0.45)), 1.6),
      );
    }
  }
  // The head with its headphones.
  canvas.drawCircle(center, head, Paint()..color = pen.fill);
  canvas.drawArc(
    Rect.fromCircle(center: center, radius: ear),
    math.pi * 1.08,
    math.pi * 0.84,
    false,
    _stroke(pen.quiet, 2.5),
  );
  for (final side in [-1.0, 1.0]) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: center + Offset(side * ear, 0),
          width: head * 0.42,
          height: head * 0.9,
        ),
        Radius.circular(head * 0.2),
      ),
      Paint()..color = pen.quiet,
    );
  }
}

/// A waveform with a quiet stretch in the middle that closes while
/// [skipping].
class SkipSilencePreview extends StatelessWidget {
  const SkipSilencePreview({super.key, required this.skipping});

  /// The height of its box on the page.
  static const double height = 40;

  final bool skipping;

  @override
  Widget build(BuildContext context) =>
      _sketch(context, [skipping ? 1 : 0], _paintSkipSilence);
}

void _paintSkipSilence(Canvas canvas, Size size, _Mix mix, _Pen pen) {
  final skip = mix[0];
  const before = 20;
  const silence = 9;
  // Places across the box; the last bar ends at its right edge.
  const places = 47;
  final barWidth = math.min(3.5, size.width / places * 0.6);
  final step = (size.width - barWidth) / (places - 1);
  final center = size.height / 2;
  final paint = Paint()..color = _alpha(pen.quiet, 0.75);
  double height(int index) =>
      size.height *
      (0.22 + 0.72 * (math.sin(index * 1.7) * math.cos(index * 0.6)).abs());
  void bar(double place, int index, double opacity) {
    final h = height(index);
    final x = place * step;
    canvas.drawRRect(
      RRect.fromLTRBR(
        x,
        center - h / 2,
        x + barWidth,
        center + h / 2,
        Radius.circular(barWidth / 2),
      ),
      opacity >= 1 ? paint : (Paint()..color = _alpha(paint.color, opacity)),
    );
  }

  for (var index = 0; index < before; index++) {
    bar(index.toDouble(), index, 1);
  }
  // The quiet stretch shrinks to one step; more of the song comes in at
  // the right, so the waveform still spans the box.
  final gap = lerpDouble(silence, 1, skip)!;
  final silent = Paint()..color = _alpha(pen.faint, 1 - skip);
  for (var index = 0; index < silence; index++) {
    final x = before * step + (index + 0.5) * gap * step / silence;
    canvas.drawCircle(Offset(x, center), 1.4, silent);
  }
  for (var index = 0; ; index++) {
    final place = before + gap + index;
    if (place > places) break;
    // A bar fades in over its last step before the edge.
    bar(place, before + silence + index, (places - place).clamp(0.0, 1.0));
  }
  if (skip > 0) {
    final join = (before - 0.5 + gap / 2) * step + barWidth / 2;
    _line(
      canvas,
      Offset(join, center - size.height / 2 + 2),
      Offset(join, center + size.height / 2 - 2),
      _alpha(pen.accent, skip),
      2,
    );
  }
}

/// How sound reaches the output.
enum OutputPath {
  /// Through the system mixer, which may resample and mix it.
  mixed,

  /// Through the system, untouched.
  untouched,

  /// Around the system, straight to the output.
  direct,
}

/// The app and the output with the system mixer between and below them,
/// and the path the sound takes. A [usb] output is a USB DAC.
class OutputPathPreview extends StatelessWidget {
  const OutputPathPreview({super.key, required this.path, required this.usb});

  /// The height of its box on the page.
  static const double height = 60;

  final OutputPath path;
  final bool usb;

  @override
  Widget build(BuildContext context) => _sketch(context, [
    path == OutputPath.mixed ? 1 : 0,
    path == OutputPath.direct ? 1 : 0,
    usb ? 1 : 0,
  ], _paintOutputPath);
}

void _paintOutputPath(Canvas canvas, Size size, _Mix mix, _Pen pen) {
  final mixed = mix[0], direct = mix[1], usb = mix[2];
  const radius = 15.0;
  // The app and the output at the top, the mixer between and below them:
  // the sound dips through the mixer, or goes straight across over it.
  final reach = math.min(110.0, size.width / 2 - radius - 8);
  final app = Offset(size.width / 2 - reach, radius + 2);
  final output = Offset(size.width / 2 + reach, radius + 2);
  final mixer = Offset(size.width / 2, size.height - radius - 2);
  final through = Color.lerp(pen.accent, _alpha(pen.quiet, 0.7), mixed)!;
  final viaMixer = _alpha(through, 1 - direct);
  _line(canvas, app, mixer, viaMixer, 2.5);
  // Out of the mixer changed (wavy) or as it came in.
  final out = output - mixer;
  final length = out.distance;
  final along = out / length;
  final across = Offset(-along.dy, along.dx);
  final wave = Path()..moveTo(mixer.dx, mixer.dy);
  for (var d = 2.0; d <= length; d += 2) {
    final ease = math.min(1.0, math.min(d, length - d) / 12);
    final point =
        mixer + along * d + across * (math.sin(d / 4) * 2.6 * mixed * ease);
    wave.lineTo(point.dx, point.dy);
  }
  canvas.drawPath(wave, _stroke(viaMixer, 2.5));
  _line(canvas, app, output, _alpha(pen.accent, direct), 2.5);
  void node(Offset center, double opacity) {
    canvas.drawCircle(center, radius, Paint()..color = pen.ground);
    canvas.drawCircle(
      center,
      radius,
      Paint()..color = _alpha(pen.fill, opacity),
    );
  }

  node(app, 1);
  _glyph(canvas, Icons.music_note, app, 16, pen.strong);
  final mixerShown = 0.35 + 0.65 * mixed;
  node(mixer, 0.6 + 0.4 * mixerShown);
  _glyph(canvas, Icons.tune, mixer, 16, _alpha(pen.quiet, mixerShown));
  // Untouched, the path runs on through the mixer as it came in.
  final untouched = _alpha(pen.accent, (1 - mixed) * (1 - direct));
  if (untouched.a > 0) {
    final into = (app - mixer) / (app - mixer).distance;
    _line(canvas, mixer + into * radius * 0.6, mixer, untouched, 2.5);
    _line(canvas, mixer, mixer + along * radius * 0.6, untouched, 2.5);
  }
  node(output, 1);
  _glyph(canvas, Icons.headphones, output, 16, _alpha(pen.strong, 1 - usb));
  _glyph(canvas, Icons.usb, output, 16, _alpha(pen.strong, usb));
}

// Between songs --------------------------------------------------------------

/// What happens between two songs: a pause, a seamless join, or a blend
/// whose overlap is [blendLength] long (0 short to 1 long).
class SongChangePreview extends StatelessWidget {
  const SongChangePreview({
    super.key,
    required this.mode,
    required this.blendLength,
  });

  /// The height of its box on the page.
  static const double height = 40;

  final TransitionPreviewMode mode;
  final double blendLength;

  @override
  Widget build(BuildContext context) {
    final (separation, blend) = switch (mode) {
      TransitionPreviewMode.pause => (1.0, 0.0),
      TransitionPreviewMode.gapless => (0.0, 0.0),
      TransitionPreviewMode.blend => (0.0, 1.0),
    };
    return _sketch(context, [
      separation,
      blend,
      blendLength.clamp(0, 1).toDouble(),
    ], _paintSongChange);
  }
}

/// The length of a blend of [seconds], 0 to 1 for the drawing; 0 seconds
/// (automatic) draws a typical one.
double blendLengthOf(int seconds) {
  if (seconds <= 0) return 0.27;
  return math.sqrt(((seconds - 3) / 57).clamp(0, 1));
}

void _paintSongChange(Canvas canvas, Size size, _Mix mix, _Pen pen) {
  final separation = mix[0], blend = mix[1];
  final reach = 0.06 + 0.3 * mix[2];
  final width = size.width;
  const barHeight = 16.0;
  const radius = 5.0;
  final middle = width / 2;
  // The ending song on the upper lane, the next on the lower: a pause
  // leaves a gap, gapless meets at one point, a blend overlaps.
  final gap = separation * width * 0.1;
  final overlap = blend * width * reach;
  final taper = overlap * 1.4;
  const lane = barHeight / 2 + 2;
  final center = size.height / 2;
  _dots(
    canvas,
    Offset(middle - gap / 2 + 6, center),
    Offset(middle + gap / 2 - 6, center),
    _alpha(pen.faint, separation * separation),
  );

  void bar({
    required double left,
    required double right,
    required double y,
    required Color color,
    required bool fadesOut,
  }) {
    final top = y - barHeight / 2;
    final bottom = y + barHeight / 2;
    final paint = Paint()..color = color;
    final end = barHeight * (1 - 0.75 * blend);
    final soft = Radius.circular(radius * (1 - blend));
    final round = Radius.circular(radius);
    final flatLeft = fadesOut ? left : left + taper;
    final flatRight = fadesOut ? right - taper : right;
    canvas.drawRRect(
      RRect.fromLTRBAndCorners(
        flatLeft,
        top,
        flatRight,
        bottom,
        topLeft: fadesOut ? round : soft,
        bottomLeft: fadesOut ? round : soft,
        topRight: fadesOut ? soft : round,
        bottomRight: fadesOut ? soft : round,
      ),
      paint,
    );
    if (taper <= 0) return;
    final edge = fadesOut ? right : left;
    final join = fadesOut ? flatRight - 0.5 : flatLeft + 0.5;
    canvas.drawPath(
      Path()
        ..moveTo(join, top)
        ..lineTo(edge, y - end / 2)
        ..lineTo(edge, y + end / 2)
        ..lineTo(join, bottom)
        ..close(),
      paint,
    );
  }

  bar(
    left: 0,
    right: middle - gap / 2 + overlap,
    y: center - lane,
    color: pen.accent,
    fadesOut: true,
  );
  bar(
    left: middle + gap / 2 - overlap,
    right: width,
    y: center + lane,
    color: _alpha(pen.quiet, 0.6),
    fadesOut: false,
  );
}

// Up next --------------------------------------------------------------------

/// The queue, then the songs Autoplay adds once it ends while [on]. With
/// more [randomness] they look less like the song playing.
class AutoplayPreview extends StatelessWidget {
  const AutoplayPreview({
    super.key,
    required this.on,
    required this.randomness,
  });

  /// The height of its box on the page.
  static const double height = 98;

  final bool on;
  final double randomness;

  @override
  Widget build(BuildContext context) => _sketch(context, [
    on ? 1 : 0,
    randomness.clamp(0, 1).toDouble(),
  ], _paintAutoplay);
}

void _paintAutoplay(Canvas canvas, Size size, _Mix mix, _Pen pen) {
  final on = mix[0], random = mix[1];
  final width = size.width;
  final handle = [(Icons.drag_handle, pen.quiet)];
  // The queue's last rows and its end; Autoplay scrolls the list on to the
  // songs it adds after the end.
  final scroll = 2 * _rowStep * on;
  _listWindow(canvas, size, () {
    final queue = [
      (cover: pen.accent, share: 0.62),
      (cover: _alpha(pen.quiet, 0.5), share: 0.5),
      (cover: _alpha(pen.quiet, 0.75), share: 0.56),
      (cover: _alpha(pen.quiet, 0.35), share: 0.44),
    ];
    for (final (index, row) in queue.indexed) {
      _listRow(
        canvas,
        pen,
        Rect.fromLTWH(0, index * _rowStep - scroll, width, _rowHeight),
        cover: row.cover,
        // The playing song is the first row.
        surface: index == 0 ? pen.accentFill : null,
        last: index == queue.length - 1 ? 1 : 0,
        titleShare: row.share,
        trailing: handle,
      );
    }
    final line = queue.length * _rowStep + 8 - scroll;
    _dashes(canvas, Offset(0, line), Offset(width, line), pen.faint, 1.2);
    // The songs Autoplay adds come into view one after another.
    final varied = [pen.quiet, _alpha(pen.quiet, 0.4), pen.accentFill];
    for (var index = 0; index < 3; index++) {
      final related = _alpha(pen.accent, 0.55 - index * 0.1);
      _listRow(
        canvas,
        pen,
        Rect.fromLTWH(0, line + 10 + index * _rowStep, width, _rowHeight),
        cover: Color.lerp(related, varied[index], random)!,
        first: index == 0 ? 1 : 0,
        titleShare: [0.5, 0.42, 0.56][index],
        trailing: handle,
        opacity: ((on - index * 0.15) / 0.7).clamp(0.0, 1.0),
      );
    }
    // Where the queue ends: a stop button, or Autoplay carrying on.
    final mark = Offset(width / 2, line);
    final stop = _alpha(pen.scheme.outline, 1 - on);
    canvas.drawCircle(mark, 11, Paint()..color = pen.ground);
    if (stop.a > 0) canvas.drawCircle(mark, 8.5, _stroke(stop, 1.4));
    _glyph(canvas, Icons.stop, mark, 13, stop);
    _glyph(canvas, Icons.auto_awesome, mark, 16, _alpha(pen.accent, on));
  });
}

/// A queue with one song added again to play next: its first place closes
/// while [noDuplicates], and the drag handles go while [locked].
class QueuePreview extends StatelessWidget {
  const QueuePreview({
    super.key,
    required this.noDuplicates,
    required this.locked,
  });

  /// The height of its box on the page.
  static const double height = 98;

  final bool noDuplicates;
  final bool locked;

  @override
  Widget build(BuildContext context) =>
      _sketch(context, [noDuplicates ? 1 : 0, locked ? 1 : 0], _paintQueue);
}

void _paintQueue(Canvas canvas, Size size, _Mix mix, _Pen pen) {
  final once = mix[0], locked = mix[1];
  final width = size.width;
  final same = pen.accent;
  // The playing song, the song added again, one more, its first place and
  // the songs after it, which move up as that place closes.
  final rows = <({Color cover, double share, double room, bool added})>[
    (cover: _alpha(pen.quiet, 0.5), share: 0.62, room: 1, added: false),
    (cover: same, share: 0.5, room: 1, added: true),
    (cover: _alpha(pen.quiet, 0.75), share: 0.44, room: 1, added: false),
    (cover: same, share: 0.5, room: 1 - once, added: false),
    (cover: _alpha(pen.quiet, 0.35), share: 0.4, room: 1, added: false),
    (cover: _alpha(pen.quiet, 0.6), share: 0.54, room: 1, added: false),
  ];
  _listWindow(canvas, size, () {
    var y = 0.0;
    for (final (index, row) in rows.indexed) {
      if (row.room > 0.01) {
        canvas.save();
        canvas.clipRect(Rect.fromLTWH(0, y, width, _rowStep * row.room));
        _listRow(
          canvas,
          pen,
          Rect.fromLTWH(0, y, width, _rowHeight),
          cover: row.cover,
          surface: index == 0 ? pen.accentFill : null,
          title: row.added ? pen.accent : null,
          titleShare: row.share,
          trailing: [(Icons.drag_handle, _alpha(pen.quiet, 1 - locked))],
          opacity: row.room,
        );
        canvas.restore();
      }
      y += _rowStep * row.room;
    }
    // Locked, the playing row shows why the handles went.
    _glyph(
      canvas,
      Icons.lock_outline,
      Offset(width - 12, _rowHeight / 2),
      13,
      _alpha(pen.strong, locked),
    );
  });
}

// Controls and headphones ----------------------------------------------------

/// Two timelines for [mode]: playing music unplugged and plugged back in,
/// and paused music when headphones connect. Thick lines play, dots wait.
class HeadphonesPreview extends StatelessWidget {
  const HeadphonesPreview({super.key, required this.mode});

  /// The height of its box on the page.
  static const double height = 56;

  final String mode;

  @override
  Widget build(BuildContext context) => _sketch(context, [
    mode == 'off' ? 0 : 1,
    mode == 'always' ? 1 : 0,
  ], _paintHeadphones);
}

void _paintHeadphones(Canvas canvas, Size size, _Mix mix, _Pen pen) {
  const start = 26.0;
  final end = size.width - 6;
  final unplug = lerpDouble(start, end, 0.36)!;
  final plug = lerpDouble(start, end, 0.68)!;
  final playing = pen.accent;
  final waiting = _alpha(pen.quiet, 0.55);
  void lane(double y, IconData first, double resumed, {required bool played}) {
    _glyph(canvas, first, Offset(10, y), 17, pen.quiet);
    if (played) {
      _line(canvas, Offset(start, y), Offset(unplug, y), playing, 5);
      _dots(canvas, Offset(unplug, y), Offset(plug, y), waiting);
    } else {
      _dots(canvas, Offset(start, y), Offset(plug, y), waiting);
    }
    final resume = lerpDouble(plug, end, resumed)!;
    if (resumed > 0) {
      _line(canvas, Offset(plug, y), Offset(resume, y), playing, 5);
    }
    if (resume + 6 < end) {
      _dots(canvas, Offset(resume + 6, y), Offset(end, y), waiting);
    }
  }

  final top = size.height / 2 - 14;
  final bottom = size.height / 2 + 14;
  lane(top, Icons.play_arrow, mix[0], played: true);
  lane(bottom, Icons.pause, mix[1], played: false);
  // Unplugged: the headphones struck through.
  _marker(canvas, pen, Icons.headphones, Offset(unplug, top), 16, pen.quiet);
  _line(
    canvas,
    Offset(unplug - 6, top + 6),
    Offset(unplug + 6, top - 6),
    pen.strong,
    1.8,
  );
  for (final y in [top, bottom]) {
    _marker(canvas, pen, Icons.headphones, Offset(plug, y), 16, pen.strong);
  }
}

/// The app's card swiped away from recent apps, and the player
/// notification, which goes with it while [stops].
class RecentsStopPreview extends StatelessWidget with SettingsMockup {
  const RecentsStopPreview({super.key, required this.stops});

  /// The height of its box in the row.
  static const double height = 64;

  final bool stops;

  @override
  Widget build(BuildContext context) =>
      _sketch(context, [stops ? 1 : 0], _paintRecents);
}

/// The app's screen in [frame], small: Home's shelf, the mini player and
/// the floating bar with Home open.
void _appThumbnail(Canvas canvas, _Pen pen, Rect frame) {
  final outer = RRect.fromRectAndRadius(frame, const Radius.circular(5));
  canvas.drawRRect(outer, Paint()..color = pen.ground);
  final inner = frame.deflate(3);
  _line(
    canvas,
    inner.topLeft + const Offset(1.5, 3),
    inner.topLeft + Offset(inner.width * 0.55, 3),
    _alpha(pen.strong, 0.7),
    2.5,
  );
  final tile = (inner.width - 3) / 2;
  for (var index = 0; index < 2; index++) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          inner.left + index * (tile + 3),
          inner.top + 8,
          tile,
          tile,
        ),
        const Radius.circular(2.5),
      ),
      Paint()..color = pen.fill,
    );
  }
  final bar = Rect.fromLTWH(inner.left, inner.bottom - 7, inner.width, 7);
  final mini = bar.shift(const Offset(0, -9));
  for (final part in [mini, bar]) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(part, const Radius.circular(3.5)),
      Paint()..color = pen.fill,
    );
  }
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromLTWH(mini.left + 1.5, mini.top + 1.5, 4, 4),
      const Radius.circular(1),
    ),
    Paint()..color = _alpha(pen.accent, 0.7),
  );
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromLTWH(bar.left + 1.5, bar.top + 1.5, 11, 4),
      const Radius.circular(2),
    ),
    Paint()..color = pen.strong,
  );
  canvas.drawRRect(outer.deflate(0.6), _stroke(pen.faint, 1.2));
}

void _paintRecents(Canvas canvas, Size size, _Mix mix, _Pen pen) {
  final stops = mix[0];
  // The app's card in recent apps, swiped up, beside the player
  // notification that goes with it while [stops]; the pair sits centred.
  const cardSize = Size(34, 50);
  const gap = 22.0;
  final noteWidth = math.min(156.0, size.width * 0.5);
  final left = (size.width - cardSize.width - gap - noteWidth) / 2;
  final card = Offset(left, 0) & cardSize;
  _appThumbnail(canvas, pen, card);
  _glyph(
    canvas,
    Icons.arrow_upward,
    Offset(card.center.dx, card.bottom + 8),
    14,
    pen.quiet,
  );
  final note = Rect.fromLTWH(
    card.right + gap,
    (size.height - 44) / 2,
    noteWidth,
    44,
  );
  final shape = RRect.fromRectAndRadius(note, const Radius.circular(12));
  canvas.drawRRect(shape, Paint()..color = _alpha(pen.fill, 1 - stops));
  if (stops > 0) {
    final outline = Path()..addRRect(shape);
    for (final metric in outline.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 7) {
        canvas.drawPath(
          metric.extractPath(d, d + 3.5),
          _stroke(_alpha(pen.faint, stops), 1.2),
        );
      }
    }
  }
  // The system's media controls: cover, title and artist, play button and
  // timeline.
  final shown = 1 - stops;
  final cover = Rect.fromLTWH(note.left + 8, note.top + 7, 20, 20);
  canvas.drawRRect(
    RRect.fromRectAndRadius(cover, const Radius.circular(5)),
    Paint()..color = _alpha(pen.accent, 0.6 * shown),
  );
  final play = Offset(note.right - 18, cover.center.dy);
  _titleLines(
    canvas,
    pen,
    Offset(cover.right + 7, cover.top + 5),
    (play.dx - 16 - cover.right - 7) * 0.8,
    gap: 7,
    opacity: shown,
  );
  canvas.drawCircle(play, 10, Paint()..color = _alpha(pen.accent, shown));
  _glyph(canvas, Icons.pause, play, 13, _alpha(pen.ground, shown));
  final timeline = note.bottom - 9;
  _line(
    canvas,
    Offset(note.left + 9, timeline),
    Offset(note.right - 9, timeline),
    _alpha(pen.faint, shown),
    2.5,
  );
  _line(
    canvas,
    Offset(note.left + 9, timeline),
    Offset(lerpDouble(note.left + 9, note.right - 9, 0.4)!, timeline),
    _alpha(pen.accent, shown),
    2.5,
  );
}

/// The player's controls for an episode with [back] and [forward] skips;
/// the playhead steps back a little on resuming while [rewind].
class SkipButtonsPreview extends StatelessWidget {
  const SkipButtonsPreview({
    super.key,
    required this.back,
    required this.forward,
    required this.rewind,
  });

  /// The height of its box on the page.
  static const double height = 56;

  final int back;
  final int forward;
  final bool rewind;

  @override
  Widget build(BuildContext context) => _sketch(context, [
    back.toDouble(),
    forward.toDouble(),
    rewind ? 1 : 0,
  ], _paintSkipButtons);
}

void _paintSkipButtons(Canvas canvas, Size size, _Mix mix, _Pen pen) {
  final width = size.width;
  // The timeline: the playhead steps back a little on resuming while
  // rewinding.
  const timeline = 8.0;
  final stopped = width * 0.52;
  final head = stopped - 14 * mix[2];
  _line(canvas, Offset(2, timeline), Offset(width - 2, timeline), pen.faint, 3);
  _line(canvas, Offset(2, timeline), Offset(head, timeline), pen.accent, 3);
  if (mix[2] > 0) {
    canvas.drawCircle(
      Offset(stopped, timeline),
      2.5,
      Paint()..color = _alpha(pen.quiet, 0.7 * mix[2]),
    );
  }
  _line(
    canvas,
    Offset(head, timeline - 6),
    Offset(head, timeline + 6),
    pen.accent,
    3,
  );
  // The episode controls as the player lays them out: previous and next
  // small at the ends, the seconds skips in boxes beside the play button.
  const top = 22.0;
  const tall = 32.0;
  const side = 21.0;
  const gap = 4.0;
  final unit = (width - 2 * (side + gap) - 2 * gap) / (68 + 104 + 68);
  var x = 0.0;
  void small(IconData icon) {
    final center = Offset(x + side / 2, top + tall / 2);
    canvas.drawCircle(center, side / 2, Paint()..color = pen.fill);
    _glyph(canvas, icon, center, 12, pen.quiet);
    x += side + gap;
  }

  Rect box(double share, double radius, Color color) {
    final rect = Rect.fromLTWH(x, top, share * unit, tall);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(radius)),
      Paint()..color = color,
    );
    x = rect.right + gap;
    return rect;
  }

  small(Icons.skip_previous);
  _skipSeconds(canvas, pen, box(68, 10, pen.fill).center, mix[0], false);
  _glyph(
    canvas,
    Icons.pause,
    box(104, tall / 2, pen.accent).center,
    18,
    pen.ground,
  );
  _skipSeconds(canvas, pen, box(68, 10, pen.fill).center, mix[1], true);
  small(Icons.skip_next);
}

/// The player's seconds skip: a circular arrow, turned round [forward],
/// with its [seconds] inside.
void _skipSeconds(
  Canvas canvas,
  _Pen pen,
  Offset center,
  double seconds,
  bool forward,
) {
  const size = 26.0;
  canvas.save();
  if (forward) {
    canvas.translate(center.dx * 2, 0);
    canvas.scale(-1, 1);
  }
  _glyph(canvas, Icons.replay_rounded, center, size, pen.strong);
  canvas.restore();
  _text(
    canvas,
    '${seconds.round()}',
    center + const Offset(0, size * 0.08),
    pen.label.copyWith(color: pen.strong, fontSize: size * 0.3),
  );
}

/// A song's beats as bars; while [on], beats above the [sensitivity] line
/// pulse below as strongly as [strength].
class HapticsPreview extends StatelessWidget {
  const HapticsPreview({
    super.key,
    required this.on,
    required this.sensitivity,
    required this.strength,
  });

  /// The height of its box on the page.
  static const double height = 56;

  final bool on;
  final double sensitivity;
  final double strength;

  @override
  Widget build(BuildContext context) => _sketch(context, [
    on ? 1 : 0,
    sensitivity.clamp(0, 1).toDouble(),
    strength.clamp(0, 1).toDouble(),
  ], _paintHaptics);
}

const _beats = [
  1.0, 0.35, 0.55, 0.3, 0.82, 0.4, 0.62, 0.28, //
  0.95, 0.33, 0.48, 0.38, 0.74, 0.3, 0.58, 0.26,
];

void _paintHaptics(Canvas canvas, Size size, _Mix mix, _Pen pen) {
  final on = mix[0];
  // The beats above, the phone's vibration in a lane under them.
  final lane = Rect.fromLTWH(0, size.height - 16, size.width, 14);
  canvas.drawRRect(
    RRect.fromRectAndRadius(lane, const Radius.circular(7)),
    Paint()..color = pen.fill,
  );
  final base = lane.top - 6;
  final tallest = base - 2;
  // Higher sensitivity lowers the line, so more beats pulse.
  final threshold = 0.25 + 0.6 * (1 - mix[1]);
  final step = size.width / _beats.length;
  final barWidth = math.min(7.0, step * 0.5);
  for (final (index, beat) in _beats.indexed) {
    final x = index * step + (step - barWidth) / 2;
    // Fades in over a small margin so a moving line does not pop.
    final pulses = on * ((beat - threshold) / 0.06).clamp(0.0, 1.0);
    canvas.drawRRect(
      RRect.fromLTRBR(
        x,
        base - tallest * beat,
        x + barWidth,
        base,
        Radius.circular(barWidth / 2),
      ),
      Paint()..color = Color.lerp(_alpha(pen.quiet, 0.55), pen.accent, pulses)!,
    );
    if (pulses <= 0) continue;
    // A short zigzag in the lane under the beat, as tall as the strength.
    final amplitude = 1.5 + 3.5 * mix[2];
    final middle = x + barWidth / 2;
    final y = lane.center.dy;
    final zigzag = Path()..moveTo(middle - 6, y);
    for (var k = 0; k < 4; k++) {
      zigzag.lineTo(
        middle - 4.5 + k * 3,
        y + (k.isEven ? -amplitude : amplitude),
      );
    }
    zigzag.lineTo(middle + 6, y);
    canvas.drawPath(zigzag, _stroke(_alpha(pen.accent, pulses), 1.5));
  }
  _dashes(
    canvas,
    Offset(0, base - tallest * threshold),
    Offset(size.width, base - tallest * threshold),
    _alpha(pen.scheme.outline, 0.6 * on),
    1.2,
  );
}

// Player screen --------------------------------------------------------------

/// The player showing idle lyrics upright (the controls fold while
/// [autoHide], the compact player unfolds while [compact]) and on its side
/// (the cover beside the lyrics while [artBeside]).
class LyricsViewPreview extends StatelessWidget with SettingsMockup {
  const LyricsViewPreview({
    super.key,
    required this.compact,
    required this.autoHide,
    required this.artBeside,
  });

  /// The height of its box on the page.
  static const double height = 112;

  final bool compact;
  final bool autoHide;
  final bool artBeside;

  @override
  Widget build(BuildContext context) => _sketch(context, [
    autoHide ? 1 : 0,
    compact ? 1 : 0,
    artBeside ? 1 : 0,
  ], _paintLyricsView);
}

void _paintLyricsView(Canvas canvas, Size size, _Mix mix, _Pen pen) {
  final hide = mix[0], compact = mix[1], art = mix[2];
  final height = size.height;
  final tall = Size(height * 0.5, height);
  final wide = Size(height, height * 0.5);
  const gap = 28.0;
  final left = (size.width - tall.width - gap - wide.width) / 2;
  final upright = Offset(left, 0) & tall;
  final side =
      Offset(left + tall.width + gap, (height - wide.height) / 2) & wide;

  /// Lyric lines down [area], the sung one in the accent; a line fades in
  /// as the area grows to hold it.
  void lyrics(Rect area, double opacity) {
    for (var index = 0; ; index++) {
      final y = area.top + 4 + index * 8.0;
      final room = ((area.bottom - 2 - y) / 4).clamp(0.0, 1.0) * opacity;
      if (room <= 0) break;
      final share = [0.7, 0.55, 0.8, 0.5, 0.66, 0.6, 0.74][index % 7];
      _line(
        canvas,
        Offset(area.left, y),
        Offset(area.left + area.width * share, y),
        index == 2 ? _alpha(pen.accent, room) : _alpha(pen.quiet, 0.45 * room),
        3,
      );
    }
  }

  /// The player's controls from [origin], [width] wide: title and artist,
  /// the timeline and previous, play and next in their boxes. [dense] is
  /// the compact player: the title alone and smaller buttons.
  void controls(
    Offset origin,
    double width,
    double opacity, {
    bool dense = false,
  }) {
    if (opacity <= 0.01) return;
    if (dense) {
      _line(
        canvas,
        origin,
        origin + Offset(width * 0.5, 0),
        _alpha(pen.strong, 0.85 * opacity),
        3,
      );
    } else {
      _titleLines(canvas, pen, origin, width * 0.62, gap: 5, opacity: opacity);
    }
    final timeline = origin.dy + (dense ? 5 : 12);
    _line(
      canvas,
      Offset(origin.dx, timeline),
      Offset(origin.dx + width, timeline),
      _alpha(pen.faint, opacity),
      2,
    );
    _line(
      canvas,
      Offset(origin.dx, timeline),
      Offset(origin.dx + width * 0.35, timeline),
      _alpha(pen.accent, opacity),
      2,
    );
    final tall = dense ? 6.0 : 9.0;
    final shares = dense ? [48.0, 64.0, 48.0] : [68.0, 104.0, 68.0];
    final span = dense ? width * 0.62 : width;
    final unit = (span - 4) / shares.reduce((a, b) => a + b);
    var x = origin.dx + (width - span) / 2;
    for (final (index, share) in shares.indexed) {
      final box = Rect.fromLTWH(x, timeline + 5, share * unit, tall);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          box,
          Radius.circular(index == 1 ? tall / 2 : tall / 3),
        ),
        Paint()..color = _alpha(index == 1 ? pen.accent : pen.fill, opacity),
      );
      x = box.right + 2;
    }
  }

  void phone(Rect bounds, VoidCallback content) {
    final outer = RRect.fromRectAndRadius(bounds, const Radius.circular(10));
    canvas.drawRRect(outer, Paint()..color = pen.ground);
    canvas.save();
    canvas.clipRRect(outer);
    content();
    canvas.restore();
    canvas.drawRRect(outer.deflate(0.75), _stroke(pen.faint, 1.5));
  }

  phone(upright, () {
    final inner = upright.deflate(6);
    // The full controls fold away while hiding and the compact player may
    // unfold in their place; the lyrics take the room they leave.
    final small = hide * compact;
    final full = 1 - hide;
    controls(
      Offset(inner.left, upright.bottom - 33 + 40 * hide),
      inner.width,
      full,
    );
    controls(
      Offset(inner.left, upright.bottom - 22 + 24 * (1 - small)),
      inner.width,
      small,
      dense: true,
    );
    final bottom = lerpDouble(
      upright.bottom - 41,
      lerpDouble(upright.bottom - 8, upright.bottom - 32, compact)!,
      hide,
    )!;
    lyrics(Rect.fromLTRB(inner.left, upright.top + 10, inner.right, bottom), 1);
  });

  phone(side, () {
    final half = side.width / 2;
    final pane = Rect.fromLTWH(side.left, side.top, half, side.height);
    final other = pane.shift(Offset(half, 0));
    // Lyrics beside the controls, or the cover beside the title and lyrics.
    final plain = 1 - art;
    lyrics(pane.deflate(6).shift(const Offset(0, 2)), plain);
    controls(
      Offset(other.left + 6, other.top + 15.75),
      other.width - 12,
      plain,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: pane.center, width: 40, height: 40),
        const Radius.circular(4),
      ),
      Paint()..color = _alpha(pen.accent, art),
    );
    _titleLines(
      canvas,
      pen,
      Offset(other.left + 6, other.top + 9),
      (other.width - 12) * 0.62,
      gap: 5,
      opacity: art,
    );
    lyrics(
      Rect.fromLTRB(
        other.left + 6,
        other.top + 18,
        other.right - 6,
        other.bottom - 2,
      ),
      art,
    );
  });
}

// Podcasts and audiobooks ----------------------------------------------------

/// The bottom of the phone screen with the mini player and the floating
/// bar, which gains a Radio tab while [on].
class RadioTabPreview extends StatelessWidget with SettingsMockup {
  const RadioTabPreview({super.key, required this.on});

  /// The height of its box on the page.
  static const double height = 88;

  final bool on;

  @override
  Widget build(BuildContext context) =>
      _sketch(context, [on ? 1 : 0], _paintRadioTab);
}

void _paintRadioTab(Canvas canvas, Size size, _Mix mix, _Pen pen) {
  final radio = mix[0];
  // The bottom of the phone, which runs on above the box: Home's shelf,
  // the mini player and the floating bar.
  canvas.clipRect(Offset.zero & size);
  final frameWidth = math.min(size.width - 40, 232.0);
  final frame = Rect.fromLTWH(
    (size.width - frameWidth) / 2,
    -16,
    frameWidth,
    size.height + 16,
  );
  final outer = RRect.fromRectAndRadius(frame, const Radius.circular(10));
  canvas.drawRRect(outer, Paint()..color = pen.ground);
  final inner = Rect.fromLTRB(
    frame.left + 8,
    0,
    frame.right - 8,
    size.height - 8,
  );
  final tile = (inner.width - 12) / 3;
  for (var index = 0; index < 3; index++) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(inner.left + index * (tile + 6), -24, tile, 32),
        const Radius.circular(5),
      ),
      Paint()..color = _alpha(pen.fill, 0.7),
    );
  }
  final bar = Rect.fromLTRB(
    inner.left,
    inner.bottom - 34,
    inner.right,
    inner.bottom,
  );
  final mini = Rect.fromLTRB(bar.left, bar.top - 32, bar.right, bar.top - 6);
  for (final (part, radius) in [(mini, 10.0), (bar, 17.0)]) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(part, Radius.circular(radius)),
      Paint()..color = pen.fill,
    );
  }
  // The mini player: cover, title over artist, play and next.
  final cover = Rect.fromLTWH(mini.left + 4, mini.top + 4, 18, 18);
  canvas.drawRRect(
    RRect.fromRectAndRadius(cover, const Radius.circular(4)),
    Paint()..color = _alpha(pen.accent, 0.6),
  );
  _titleLines(
    canvas,
    pen,
    Offset(cover.right + 7, mini.top + 9),
    (mini.right - 52 - cover.right - 7) * 0.7,
    gap: 7,
  );
  _glyph(
    canvas,
    Icons.play_arrow,
    Offset(mini.right - 34, mini.center.dy),
    15,
    pen.strong,
  );
  _glyph(
    canvas,
    Icons.skip_next,
    Offset(mini.right - 14, mini.center.dy),
    15,
    pen.strong,
  );
  // The bar: Home open as a wider pill with its label; the other tabs
  // share the rest, and Radio takes its place among them.
  const inset = 4.0, icon = 14.0, pad = 9.0, label = 22.0, labelGap = 5.0;
  final pill = Rect.fromLTWH(
    bar.left + inset,
    bar.top + inset,
    pad + icon + labelGap + label + pad,
    bar.height - 2 * inset,
  );
  canvas.drawRRect(
    RRect.fromRectAndRadius(pill, Radius.circular(pill.height / 2)),
    Paint()..color = pen.chosen,
  );
  final y = bar.center.dy;
  _glyph(
    canvas,
    Icons.home,
    Offset(pill.left + pad + icon / 2, y),
    icon,
    pen.onChosen,
  );
  final labelLeft = pill.left + pad + icon + labelGap;
  _line(
    canvas,
    Offset(labelLeft, y),
    Offset(labelLeft + label, y),
    pen.onChosen,
    3,
  );
  final slot = (bar.right - inset - pill.right) / (2 + radio);
  var x = pill.right;
  void tab(IconData glyph, double share) {
    if (share > 0.01) {
      _glyph(
        canvas,
        glyph,
        Offset(x + slot * share / 2, y),
        icon * (0.5 + 0.5 * share),
        _alpha(pen.quiet, share),
      );
    }
    x += slot * share;
  }

  tab(Icons.library_music_outlined, 1);
  tab(Icons.radio_outlined, radio);
  tab(Icons.search, 1);
  canvas.drawRRect(outer.deflate(0.75), _stroke(pen.faint, 1.5));
}

/// A show's episodes: a new one arrives while [check], with [notify] and
/// [download] marks; a played one loses its download while [removePlayed].
class EpisodesPreview extends StatelessWidget {
  const EpisodesPreview({
    super.key,
    required this.check,
    required this.notify,
    required this.download,
    required this.removePlayed,
  });

  /// The height of its box on the page.
  static const double height = 58;

  final bool check;
  final bool notify;
  final bool download;
  final bool removePlayed;

  @override
  Widget build(BuildContext context) => _sketch(context, [
    check ? 1 : 0,
    notify ? 1 : 0,
    download ? 1 : 0,
    removePlayed ? 1 : 0,
  ], _paintEpisodes);
}

void _paintEpisodes(Canvas canvas, Size size, _Mix mix, _Pen pen) {
  final arrives = mix[0], notify = mix[1], saved = mix[2], removed = mix[3];
  final width = size.width;
  // The newest episode slides in at the top while it arrives by itself and
  // pushes the oldest out at the bottom.
  final top = -_rowStep * (1 - arrives);
  // The download button at a row's end: downloaded in the accent.
  void download(Rect row, double done, double opacity) {
    final center = Offset(row.right - 12, row.center.dy);
    _glyph(
      canvas,
      Icons.download_outlined,
      center,
      13,
      _alpha(pen.quiet, (1 - done) * opacity),
    );
    _glyph(
      canvas,
      Icons.download_done,
      center,
      13,
      _alpha(pen.accent, done * opacity),
    );
  }

  _listWindow(canvas, size, () {
    // New, in the accent before its date, with a bell while notifying.
    final fresh = Rect.fromLTWH(0, top, width, _rowHeight);
    _listRow(
      canvas,
      pen,
      fresh,
      cover: _alpha(pen.accent, 0.6),
      titleShare: 0.62,
      subtitleIndent: 11,
      trailing: [(Icons.notifications, _alpha(pen.quiet, notify))],
      reserved: 1,
      opacity: arrives,
    );
    _line(
      canvas,
      fresh.topLeft + const Offset(21, 12),
      fresh.topLeft + const Offset(29, 12),
      _alpha(pen.accent, arrives),
      2.5,
    );
    download(fresh, saved, arrives);
    final older = Rect.fromLTWH(0, top + _rowStep, width, _rowHeight);
    _listRow(
      canvas,
      pen,
      older,
      cover: _alpha(pen.quiet, 0.45),
      titleShare: 0.5,
      reserved: 1,
    );
    download(older, 1, 1);
    // Played episodes: a check before the date, and their downloads kept
    // or removed.
    for (var index = 2; index < 4; index++) {
      final played = Rect.fromLTWH(
        0,
        top + index * _rowStep,
        width,
        _rowHeight,
      );
      _listRow(
        canvas,
        pen,
        played,
        cover: _alpha(pen.quiet, 0.25),
        title: _alpha(pen.strong, 0.55),
        titleShare: index == 2 ? 0.56 : 0.46,
        subtitleIndent: 11,
        reserved: 1,
      );
      _glyph(
        canvas,
        Icons.check_circle,
        played.topLeft + const Offset(25, 12),
        8,
        pen.quiet,
      );
      download(played, 1 - removed, 1);
    }
  });
}
