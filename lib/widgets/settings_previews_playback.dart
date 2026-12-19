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

/// A list row: a small cover and a title line, with an optional second line.
void _row(
  Canvas canvas,
  Offset origin,
  double width,
  double height, {
  required Color cover,
  required Color title,
  Color? subtitle,
  double titleShare = 0.55,
}) {
  final radius = Radius.circular(height * 0.22);
  canvas.drawRRect(
    RRect.fromRectAndRadius(origin & Size(height, height), radius),
    Paint()..color = cover,
  );
  final textLeft = origin.dx + height + height * 0.6;
  final textWidth = (width - height * 1.6) * titleShare;
  final second = subtitle != null && subtitle.a > 0;
  final titleY = origin.dy + (second ? height * 0.3 : height / 2);
  _line(
    canvas,
    Offset(textLeft, titleY),
    Offset(textLeft + textWidth, titleY),
    title,
    math.min(3, height * 0.24),
  );
  if (second) {
    final subY = origin.dy + height * 0.76;
    _line(
      canvas,
      Offset(textLeft, subY),
      Offset(textLeft + textWidth * 0.6, subY),
      subtitle,
      math.min(2.5, height * 0.2),
    );
  }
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
  for (var index = 0; index < count; index++) {
    final own = _loudness[index];
    final perSong = own + gain(own);
    final perAlbum = own + gain(albumLoudness[index ~/ _albumSongs]);
    final leveled = lerpDouble(perSong, perAlbum, album)!.clamp(0.12, 1.0);
    final height = size.height * lerpDouble(own, leveled, on)!;
    final left = (index + index ~/ _albumSongs) * step;
    canvas.drawRRect(
      RRect.fromLTRBR(
        left,
        center - height / 2,
        left + barWidth,
        center + height / 2,
        const Radius.circular(barWidth / 2),
      ),
      paint,
    );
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

/// The volume bar with a mark at [level] percent, where a prompt asks
/// before it goes louder while [on].
class LoudVolumePreview extends StatelessWidget {
  const LoudVolumePreview({super.key, required this.on, required this.level});

  final bool on;
  final int level;

  @override
  Widget build(BuildContext context) =>
      _sketch(context, [on ? 1 : 0, level.toDouble()], _paintLoudVolume);
}

void _paintLoudVolume(Canvas canvas, Size size, _Mix mix, _Pen pen) {
  final on = mix[0];
  const left = 4.0;
  final right = size.width - 30;
  final y = size.height * 0.72;
  final mark = lerpDouble(left, right, mix[1] / 100)!;
  _line(canvas, Offset(left, y), Offset(mark, y), pen.accent, 6);
  // Past the mark the bar asks first: a dashed stretch.
  _line(canvas, Offset(mark, y), Offset(right, y), _alpha(pen.fill, 1 - on), 6);
  _dashes(
    canvas,
    Offset(mark + 6, y),
    Offset(right, y),
    _alpha(pen.quiet, 0.7 * on),
    3,
  );
  _glyph(
    canvas,
    Icons.volume_up_outlined,
    Offset(size.width - 12, y),
    18,
    pen.quiet,
  );
  _line(canvas, Offset(mark, y - 9), Offset(mark, y + 9), pen.accent, 4);
  if (on <= 0) return;
  // The prompt above the mark, with an ear for hearing.
  final scale = 0.6 + 0.4 * on;
  final bubble = Rect.fromCenter(
    center: Offset(mark, y - 30 + 6 * (1 - on)),
    width: 30 * scale,
    height: 22 * scale,
  );
  final shape = Path()
    ..addRRect(RRect.fromRectAndRadius(bubble, Radius.circular(8 * scale)))
    ..moveTo(mark - 4 * scale, bubble.bottom)
    ..lineTo(mark, bubble.bottom + 5 * scale)
    ..lineTo(mark + 4 * scale, bubble.bottom)
    ..close();
  canvas.drawPath(shape, Paint()..color = _alpha(pen.fill, on));
  _glyph(
    canvas,
    Icons.hearing,
    bubble.center,
    14 * scale,
    _alpha(pen.strong, on),
  );
}

/// A volume track from [left] to [right] filled up to [value].
void _volumeTrack(
  Canvas canvas,
  _Pen pen,
  double left,
  double right,
  double y,
  double value,
) {
  _line(canvas, Offset(left, y), Offset(right, y), pen.fill, 6);
  _line(canvas, Offset(left, y), Offset(value, y), pen.accent, 6);
}

/// The player's volume bar with its steps: the phone's coarse ones, or
/// 1% steps while [fine].
class FineVolumePreview extends StatelessWidget {
  const FineVolumePreview({super.key, required this.fine});

  final bool fine;

  @override
  Widget build(BuildContext context) =>
      _sketch(context, [fine ? 1 : 0], _paintFineVolume);
}

void _paintFineVolume(Canvas canvas, Size size, _Mix mix, _Pen pen) {
  final fine = mix[0];
  const left = 4.0;
  final right = size.width - 30;
  final y = size.height * 0.7;
  const coarseSteps = 15;
  const fineSteps = 100;
  const wanted = 0.47;
  void ticks(int steps, double opacity) {
    final color = _alpha(pen.quiet, 0.55 * opacity);
    for (var step = 0; step <= steps; step++) {
      final x = lerpDouble(left, right, step / steps)!;
      _line(canvas, Offset(x, y - 16), Offset(x, y - 10), color, 1.2);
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
  _volumeTrack(canvas, pen, left, right, y, value);
  _line(canvas, Offset(value, y - 9), Offset(value, y + 9), pen.accent, 4);
  _glyph(
    canvas,
    Icons.volume_up_outlined,
    Offset(size.width - 12, y),
    18,
    pen.quiet,
  );
}

// Audio output ---------------------------------------------------------------

/// A listener in headphones. Off, the sound sits at the ears; while [on] it
/// spreads around the head.
class SpatialAudioPreview extends StatelessWidget {
  const SpatialAudioPreview({super.key, required this.on});

  final bool on;

  @override
  Widget build(BuildContext context) =>
      _sketch(context, [on ? 1 : 0], _paintSpatial);
}

void _paintSpatial(Canvas canvas, Size size, _Mix mix, _Pen pen) {
  final on = mix[0];
  final center = size.center(Offset.zero);
  final head = size.height * 0.2;
  final ear = head * 1.18;
  final rx = math.min(size.width / 2 - 10, size.height * 1.5);
  final ry = size.height / 2 - 8;
  // Six sources around the head, from the left through the top and back.
  for (var index = 0; index < 6; index++) {
    final angle = math.pi + index * (2 * math.pi / 6) + math.pi / 6;
    final around = center + Offset(math.cos(angle) * rx, math.sin(angle) * ry);
    final side = math.cos(angle) < 0 ? -1 : 1;
    final atEar = center + Offset(side * ear, 0);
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

  final bool skipping;

  @override
  Widget build(BuildContext context) =>
      _sketch(context, [skipping ? 1 : 0], _paintSkipSilence);
}

void _paintSkipSilence(Canvas canvas, Size size, _Mix mix, _Pen pen) {
  final skip = mix[0];
  const before = 20;
  const after = 18;
  const silence = 9;
  final step = size.width / (before + after + silence);
  final barWidth = math.min(3.5, step * 0.6);
  final center = size.height / 2;
  final paint = Paint()..color = _alpha(pen.quiet, 0.75);
  double height(int index) =>
      size.height *
      (0.22 + 0.72 * (math.sin(index * 1.7) * math.cos(index * 0.6)).abs());
  void bar(double x, int index) {
    final h = height(index);
    canvas.drawRRect(
      RRect.fromLTRBR(
        x,
        center - h / 2,
        x + barWidth,
        center + h / 2,
        Radius.circular(barWidth / 2),
      ),
      paint,
    );
  }

  for (var index = 0; index < before; index++) {
    bar(index * step, index);
  }
  // The quiet stretch shrinks to one step.
  final gap = lerpDouble(silence, 1, skip)! * step;
  final silent = Paint()..color = _alpha(pen.faint, 1 - skip);
  for (var index = 0; index < silence; index++) {
    final x = before * step + (index + 0.5) * gap / silence;
    canvas.drawCircle(Offset(x, center), 1.4, silent);
  }
  final start = before * step + gap;
  for (var index = 0; index < after; index++) {
    bar(start + index * step, before + silence + index);
  }
  if (skip > 0) {
    final join = before * step + gap / 2 + barWidth / 2 - step / 2;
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

/// The app, the system mixer and the output in a row, with the path the
/// sound takes between them. A [usb] output is a USB DAC.
class OutputPathPreview extends StatelessWidget {
  const OutputPathPreview({super.key, required this.path, required this.usb});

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
  final radius = math.min(18.0, size.height * 0.25);
  final y = size.height - radius - 4;
  final app = Offset(radius + 8, y);
  final mixer = Offset(size.width / 2, y);
  final output = Offset(size.width - radius - 8, y);
  final through = Color.lerp(pen.accent, _alpha(pen.quiet, 0.7), mixed)!;
  // Into the mixer, then out of it changed (wavy) or as it came in.
  _line(
    canvas,
    app + Offset(radius, 0),
    mixer - Offset(radius, 0),
    _alpha(through, 1 - direct),
    2.5,
  );
  final wave = Path()..moveTo(mixer.dx, y);
  final length = output.dx - radius - mixer.dx;
  for (var d = 0.0; d <= length; d += 2) {
    wave.lineTo(
      mixer.dx + d,
      y + math.sin(d / 4) * 2.6 * mixed * math.min(1, d / 12),
    );
  }
  canvas.drawPath(wave, _stroke(_alpha(through, 1 - direct), 2.5));
  if (mixed < 1) {
    // Untouched, the path runs straight through the mixer.
    _line(
      canvas,
      mixer - Offset(radius, 0),
      mixer,
      _alpha(through, (1 - mixed) * (1 - direct)),
      2.5,
    );
  }
  // Direct output arcs over the system.
  if (direct > 0) {
    final arc = Path()
      ..moveTo(app.dx, app.dy - radius)
      ..quadraticBezierTo(
        mixer.dx,
        app.dy - radius * 3.4,
        output.dx,
        output.dy - radius,
      );
    canvas.drawPath(arc, _stroke(_alpha(pen.accent, direct), 2.5));
  }
  void node(Offset center, double opacity) {
    canvas.drawCircle(
      center,
      radius,
      Paint()..color = _alpha(pen.fill, opacity),
    );
  }

  node(app, 1);
  _glyph(canvas, Icons.music_note, app, radius, pen.strong);
  final mixerShown = 0.35 + 0.65 * mixed;
  node(mixer, 0.6 + 0.4 * mixerShown);
  _glyph(canvas, Icons.tune, mixer, radius, _alpha(pen.quiet, mixerShown));
  if (mixed < 1 && direct < 1) {
    _line(
      canvas,
      mixer - Offset(radius * 0.55, 0),
      mixer + Offset(radius * 0.55, 0),
      _alpha(pen.accent, (1 - mixed) * (1 - direct)),
      2.5,
    );
  }
  node(output, 1);
  _glyph(canvas, Icons.headphones, output, radius, _alpha(pen.strong, 1 - usb));
  _glyph(canvas, Icons.usb, output, radius, _alpha(pen.strong, usb));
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
  final barHeight = math.min(26.0, size.height * 0.4);
  final radius = barHeight * 0.32;
  final middle = width / 2;
  // A pause leaves a clear gap, gapless a hairline seam, a blend overlaps.
  final gap = separation * width * 0.08 + (1 - separation) * (1 - blend) * 2;
  final overlap = blend * width * reach;
  final taper = blend * width * reach * 1.4;
  final lane = (barHeight / 2 + 3) * blend;
  final center = size.height / 2;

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
  final width = math.min(size.width, 280.0);
  final left = (size.width - width) / 2;
  const row = 12.0;
  const gap = 5.0;
  const end = row * 2 + gap + 11;
  // Alone, the queue and its stop sit in the middle; suggestions push them up.
  final top = (size.height - end - 11) / 2 * (1 - on.clamp(0.0, 1.0));
  _row(
    canvas,
    Offset(left, top),
    width,
    row,
    cover: pen.accent,
    title: pen.strong,
    subtitle: _alpha(pen.quiet, 0.6),
  );
  _row(
    canvas,
    Offset(left, top + row + gap),
    width,
    row,
    cover: _alpha(pen.accent, 0.55),
    title: _alpha(pen.strong, 0.75),
    subtitle: _alpha(pen.quiet, 0.5),
    titleShare: 0.45,
  );
  final line = top + end;
  final mark = Offset(left + width / 2, line);
  _dashes(
    canvas,
    Offset(left, line),
    Offset(left + width, line),
    pen.faint,
    1.2,
  );
  // Suggested rows slide out from under the line, one after another.
  final varied = [pen.quiet, pen.faint, pen.accentFill];
  for (var index = 0; index < 3; index++) {
    final grow = ((on - index * 0.15) / 0.7).clamp(0.0, 1.0);
    if (grow <= 0) continue;
    final y = line + 11 + index * (row + gap) - 7 * (1 - grow);
    final related = _alpha(pen.accent, 0.5 - index * 0.08);
    _row(
      canvas,
      Offset(left, y),
      width,
      row,
      cover: _alpha(Color.lerp(related, varied[index], random)!, grow),
      title: _alpha(pen.strong, 0.6 * grow),
      subtitle: _alpha(pen.quiet, 0.4 * grow),
      titleShare: [0.5, 0.4, 0.55][index],
    );
  }
  // Where the queue ends: a stop button, or Autoplay carrying on.
  final stop = _alpha(pen.scheme.outline, 1 - on);
  canvas.drawCircle(mark, 11, Paint()..color = pen.ground);
  if (stop.a > 0) canvas.drawCircle(mark, 8.5, _stroke(stop, 1.4));
  _glyph(canvas, Icons.stop, mark, 13, stop);
  _glyph(canvas, Icons.auto_awesome, mark, 16, _alpha(pen.accent, on));
}

/// A queue with one song added again: its first place closes while
/// [noDuplicates], and the drag handles go while [locked].
class QueuePreview extends StatelessWidget {
  const QueuePreview({
    super.key,
    required this.noDuplicates,
    required this.locked,
  });

  final bool noDuplicates;
  final bool locked;

  @override
  Widget build(BuildContext context) =>
      _sketch(context, [noDuplicates ? 1 : 0, locked ? 1 : 0], _paintQueue);
}

void _paintQueue(Canvas canvas, Size size, _Mix mix, _Pen pen) {
  final once = mix[0], locked = mix[1];
  final width = math.min(size.width, 280.0);
  final left = (size.width - width) / 2;
  const row = 12.0;
  const gap = 6.0;
  final same = pen.accent;
  // The playing song, two more, the song added again, and the new last row.
  final rows = <({Color cover, double share, double height, bool added})>[
    (cover: _alpha(pen.quiet, 0.5), share: 0.5, height: 1, added: false),
    (cover: _alpha(pen.faint, 1), share: 0.42, height: 1, added: false),
    (cover: same, share: 0.48, height: 1 - once, added: false),
    (cover: _alpha(pen.quiet, 0.35), share: 0.38, height: 1, added: false),
    (cover: same, share: 0.48, height: 1, added: true),
  ];
  var y = 0.0;
  for (final entry in rows) {
    if (entry.height <= 0.01) continue;
    canvas.save();
    canvas.clipRect(
      Rect.fromLTWH(0, y, size.width, (row + gap) * entry.height),
    );
    final opacity = entry.height;
    _row(
      canvas,
      Offset(left, y),
      width - 20,
      row,
      cover: _alpha(entry.cover, opacity),
      title: _alpha(entry.added ? pen.accent : pen.strong, 0.8 * opacity),
      titleShare: entry.share,
    );
    _glyph(
      canvas,
      Icons.drag_handle,
      Offset(left + width - 8, y + row / 2),
      13,
      _alpha(pen.quiet, (1 - locked) * opacity),
    );
    canvas.restore();
    y += (row + gap) * entry.height;
  }
  _glyph(
    canvas,
    Icons.lock_outline,
    Offset(left + width - 8, row / 2),
    13,
    _alpha(pen.strong, locked),
  );
}

// Controls and headphones ----------------------------------------------------

/// Two timelines for [mode]: playing music unplugged and plugged back in,
/// and paused music when headphones connect. Thick lines play, dots wait.
class HeadphonesPreview extends StatelessWidget {
  const HeadphonesPreview({super.key, required this.mode});

  final String mode;

  @override
  Widget build(BuildContext context) => _sketch(context, [
    mode == 'off' ? 0 : 1,
    mode == 'always' ? 1 : 0,
  ], _paintHeadphones);
}

void _paintHeadphones(Canvas canvas, Size size, _Mix mix, _Pen pen) {
  final start = 26.0;
  final end = size.width - 4;
  final unplug = lerpDouble(start, end, 0.36)!;
  final plug = lerpDouble(start, end, 0.68)!;
  final playing = pen.accent;
  final waiting = _alpha(pen.quiet, 0.55);
  void lane(double y, IconData first, double resumed, {required bool played}) {
    _glyph(canvas, first, Offset(9, y), 17, pen.quiet);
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
    _dots(canvas, Offset(resume + 6, y), Offset(end, y), waiting);
  }

  final top = size.height * 0.3;
  final bottom = size.height * 0.76;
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
class RecentsStopPreview extends StatelessWidget {
  const RecentsStopPreview({super.key, required this.stops});

  final bool stops;

  @override
  Widget build(BuildContext context) =>
      _sketch(context, [stops ? 1 : 0], _paintRecents);
}

void _paintRecents(Canvas canvas, Size size, _Mix mix, _Pen pen) {
  final stops = mix[0];
  final height = size.height;
  // The app's card, half swiped up, with the swipe below it.
  final card = Rect.fromLTWH(size.width * 0.16, 2, height * 0.42, height * 0.6);
  canvas.drawRRect(
    RRect.fromRectAndRadius(card, const Radius.circular(6)),
    Paint()..color = _alpha(pen.fill, 0.9),
  );
  _row(
    canvas,
    card.topLeft + Offset(card.width * 0.16, card.height * 0.2),
    card.width * 0.9,
    card.width * 0.2,
    cover: _alpha(pen.quiet, 0.5),
    title: _alpha(pen.quiet, 0.5),
  );
  _glyph(
    canvas,
    Icons.arrow_upward,
    Offset(card.center.dx, card.bottom + 10),
    16,
    pen.quiet,
  );
  // The player notification.
  final note = Rect.fromLTWH(
    size.width * 0.44,
    height * 0.5 - 16,
    size.width * 0.5,
    32,
  );
  final shape = RRect.fromRectAndRadius(note, const Radius.circular(10));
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
  final shown = 1 - stops;
  _row(
    canvas,
    note.topLeft + const Offset(8, 8),
    note.width - 40,
    16,
    cover: _alpha(pen.accent, 0.6 * shown),
    title: _alpha(pen.strong, 0.75 * shown),
    subtitle: _alpha(pen.quiet, 0.5 * shown),
  );
  _glyph(
    canvas,
    Icons.equalizer,
    Offset(note.right - 16, note.center.dy),
    16,
    _alpha(pen.accent, shown),
  );
}

/// An episode's notification with [back] and [forward] skip buttons; the
/// playhead steps back a little on resuming while [rewind].
class SkipButtonsPreview extends StatelessWidget {
  const SkipButtonsPreview({
    super.key,
    required this.back,
    required this.forward,
    required this.rewind,
  });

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
  final width = math.min(size.width, 300.0);
  final card = Rect.fromLTWH(
    (size.width - width) / 2,
    (size.height - 56) / 2,
    width,
    56,
  );
  canvas.drawRRect(
    RRect.fromRectAndRadius(card, const Radius.circular(14)),
    Paint()..color = pen.fill,
  );
  const cover = 30.0;
  _row(
    canvas,
    card.topLeft + const Offset(10, 8),
    width * 0.5,
    cover,
    cover: _alpha(pen.accent, 0.55),
    title: _alpha(pen.strong, 0.8),
    subtitle: _alpha(pen.quiet, 0.55),
    titleShare: 0.7,
  );
  final y = card.top + 8 + cover / 2;
  final pause = Offset(card.right - 50, y);
  _skipArrow(canvas, pen, pause - const Offset(30, 0), mix[0], back: true);
  _glyph(canvas, Icons.pause, pause, 22, pen.strong);
  _skipArrow(canvas, pen, pause + const Offset(30, 0), mix[1], back: false);
  // The playhead, a little earlier after a break while rewinding.
  final barY = card.bottom - 8;
  final barLeft = card.left + 10;
  final barRight = card.right - 10;
  final stopped = lerpDouble(barLeft, barRight, 0.52)!;
  final head = stopped - 14 * mix[2];
  _line(canvas, Offset(barLeft, barY), Offset(barRight, barY), pen.faint, 3);
  _line(canvas, Offset(barLeft, barY), Offset(head, barY), pen.accent, 3);
  if (mix[2] > 0) {
    canvas.drawCircle(
      Offset(stopped, barY),
      2.5,
      Paint()..color = _alpha(pen.quiet, 0.7 * mix[2]),
    );
  }
  canvas.drawCircle(Offset(head, barY), 4, Paint()..color = pen.accent);
}

/// A skip button: a circular arrow with its [seconds] inside.
void _skipArrow(
  Canvas canvas,
  _Pen pen,
  Offset center,
  double seconds, {
  required bool back,
}) {
  const radius = 10.0;
  final rect = Rect.fromCircle(center: center, radius: radius);
  // The arrow opens at the top, its head pointing the way it skips.
  final start = back ? -math.pi * 0.35 : -math.pi * 0.65;
  final sweep = back ? math.pi * 1.7 : -math.pi * 1.7;
  canvas.drawArc(rect, start, sweep, false, _stroke(pen.strong, 1.8));
  final tip = center + Offset(math.cos(start), math.sin(start)) * radius;
  final along = back ? 1.0 : -1.0;
  final head = Path()
    ..moveTo(tip.dx + 4 * along, tip.dy - 2.5)
    ..lineTo(tip.dx - 1 * along, tip.dy)
    ..lineTo(tip.dx + 3.5 * along, tip.dy + 3.5)
    ..close();
  canvas.drawPath(head, Paint()..color = pen.strong);
  _text(
    canvas,
    '${seconds.round()}',
    center + const Offset(0, 0.5),
    pen.label.copyWith(color: pen.strong),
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
  final base = size.height * 0.58;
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
    // A short zigzag under the beat, as tall as the strength.
    final amplitude = 2 + 5 * mix[2];
    final middle = x + barWidth / 2;
    final y = base + 6 + amplitude;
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

/// Idle lyrics upright (controls fold while [autoHide], a slim bar stays
/// while [compact]) and on its side (the cover shows while [artBeside]).
class LyricsViewPreview extends StatelessWidget {
  const LyricsViewPreview({
    super.key,
    required this.compact,
    required this.autoHide,
    required this.artBeside,
  });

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

  void lyrics(Rect area, int count) {
    for (var index = 0; index < count; index++) {
      final y = area.top + 4 + index * 8.0;
      if (y > area.bottom - 2) break;
      final share = [0.7, 0.55, 0.8, 0.5, 0.66, 0.6, 0.74][index % 7];
      _line(
        canvas,
        Offset(area.left, y),
        Offset(area.left + area.width * share, y),
        index == 2 ? pen.accent : _alpha(pen.quiet, 0.45),
        3,
      );
    }
  }

  void phone(Rect bounds, void Function() content) {
    final outer = RRect.fromRectAndRadius(bounds, const Radius.circular(10));
    canvas.drawRRect(outer, Paint()..color = pen.scheme.surface);
    canvas.save();
    canvas.clipRRect(outer);
    content();
    canvas.restore();
    canvas.drawRRect(outer.deflate(0.75), _stroke(pen.faint, 1.5));
  }

  phone(upright, () {
    final w = upright.width;
    // The full controls fold away while hiding; a slim bar may stay.
    final controls = 36 * (1 - hide);
    final bar = 14 * hide * compact;
    final room = upright.bottom - controls - bar - 6;
    lyrics(
      Rect.fromLTRB(
        upright.left + 8,
        upright.top + 10,
        upright.right - 6,
        room,
      ),
      12,
    );
    if (controls > 1) {
      final top = upright.bottom - controls;
      final shown = 1 - hide;
      _row(
        canvas,
        Offset(upright.left + 7, top + 4),
        w - 10,
        9,
        cover: _alpha(pen.accent, 0.7 * shown),
        title: _alpha(pen.strong, 0.75 * shown),
      );
      canvas.drawCircle(
        Offset(upright.center.dx, top + 23),
        5,
        Paint()..color = _alpha(pen.strong, 0.85 * shown),
      );
    }
    if (bar > 1) {
      final slim = Rect.fromLTWH(
        upright.left + 5,
        upright.bottom - bar - 4,
        w - 10,
        bar,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(slim, Radius.circular(bar / 2)),
        Paint()..color = _alpha(pen.fill, hide * compact),
      );
      canvas.drawCircle(
        Offset(slim.left + slim.height / 2, slim.center.dy),
        slim.height * 0.28,
        Paint()..color = _alpha(pen.accent, hide * compact),
      );
      _line(
        canvas,
        Offset(slim.left + slim.height, slim.center.dy),
        Offset(slim.right - 6, slim.center.dy),
        _alpha(pen.quiet, 0.6 * hide * compact),
        2,
      );
    }
  });

  phone(side, () {
    final half = side.width / 2;
    final pane = Rect.fromLTWH(side.left, side.top, half, side.height);
    // The cover, or the song's details and controls.
    final coverSide = pane.height - 14;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: pane.center,
          width: coverSide,
          height: coverSide,
        ),
        const Radius.circular(4),
      ),
      Paint()..color = _alpha(pen.accent, art),
    );
    final details = 1 - art;
    _line(
      canvas,
      Offset(pane.left + 9, pane.top + 12),
      Offset(pane.left + half * 0.72, pane.top + 12),
      _alpha(pen.strong, 0.75 * details),
      3,
    );
    _line(
      canvas,
      Offset(pane.left + 9, pane.top + 18),
      Offset(pane.left + half * 0.5, pane.top + 18),
      _alpha(pen.quiet, 0.6 * details),
      3,
    );
    canvas.drawCircle(
      Offset(pane.center.dx, pane.bottom - 14),
      5,
      Paint()..color = _alpha(pen.strong, 0.85 * details),
    );
    lyrics(
      Rect.fromLTRB(
        side.left + half + 4,
        side.top + 8,
        side.right - 6,
        side.bottom - 4,
      ),
      6,
    );
  });
}

// Podcasts and audiobooks ----------------------------------------------------

/// The bottom of a phone screen with its navigation bar, which gains a
/// Radio tab while [on].
class RadioTabPreview extends StatelessWidget {
  const RadioTabPreview({super.key, required this.on});

  final bool on;

  @override
  Widget build(BuildContext context) =>
      _sketch(context, [on ? 1 : 0], _paintRadioTab);
}

void _paintRadioTab(Canvas canvas, Size size, _Mix mix, _Pen pen) {
  final radio = mix[0];
  // The phone runs on above the drawing.
  canvas.clipRect(Offset.zero & size);
  const slot = 46.0;
  final width = slot * (3 + radio) + 12;
  final frameWidth = math.max(width + 28, 200.0);
  final frame = Rect.fromLTWH(
    (size.width - frameWidth) / 2,
    -12,
    frameWidth,
    size.height + 12,
  );
  final outer = RRect.fromRectAndRadius(frame, const Radius.circular(18));
  canvas.drawRRect(outer, Paint()..color = pen.scheme.surface);
  canvas.drawRRect(outer.deflate(0.75), _stroke(pen.faint, 1.5));
  // A little of the page above the bar.
  for (final (index, share) in [0.62, 0.4].indexed) {
    final y = 4.0 + index * 10;
    _line(
      canvas,
      Offset(frame.left + 18, y),
      Offset(frame.left + 18 + (frameWidth - 36) * share, y),
      _alpha(pen.quiet, 0.35),
      3,
    );
  }
  final bar = Rect.fromCenter(
    center: Offset(size.width / 2, size.height - 26),
    width: width,
    height: 40,
  );
  canvas.drawRRect(
    RRect.fromRectAndRadius(bar, const Radius.circular(20)),
    Paint()..color = pen.fill,
  );
  var x = bar.left + 6;
  void tab(IconData icon, double share, {bool selected = false}) {
    final center = Offset(x + slot * share / 2, bar.center.dy);
    if (selected) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: center, width: 36, height: 24),
          const Radius.circular(12),
        ),
        Paint()..color = pen.accentFill,
      );
    }
    _glyph(
      canvas,
      icon,
      center,
      18 * (0.5 + 0.5 * share),
      _alpha(selected ? pen.strong : pen.quiet, share),
    );
    x += slot * share;
  }

  tab(Icons.home, 1, selected: true);
  tab(Icons.library_music_outlined, 1);
  tab(Icons.radio_outlined, radio);
  tab(Icons.search, 1);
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
  final width = math.min(size.width, 280.0);
  final left = (size.width - width) / 2;
  const row = 18.0;
  const gap = 7.0;
  final right = left + width - 8;
  var y = 0.0;
  // The new episode, folding in while it arrives by itself.
  if (arrives > 0.01) {
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, y, size.width, (row + gap) * arrives));
    _row(
      canvas,
      Offset(left, y),
      width - 46,
      row,
      cover: _alpha(pen.accent, 0.6 * arrives),
      title: _alpha(pen.strong, arrives),
      subtitle: _alpha(pen.quiet, 0.55 * arrives),
    );
    canvas.drawCircle(
      Offset(left + row + 4, y + row * 0.3),
      2.5,
      Paint()..color = _alpha(pen.accent, arrives),
    );
    _glyph(
      canvas,
      Icons.notifications,
      Offset(right - 26, y + row / 2),
      16,
      _alpha(pen.quiet, notify * arrives),
    );
    _glyph(
      canvas,
      Icons.download_outlined,
      Offset(right, y + row / 2),
      17,
      _alpha(pen.quiet, (1 - saved) * arrives),
    );
    _glyph(
      canvas,
      Icons.download_done,
      Offset(right, y + row / 2),
      17,
      _alpha(pen.accent, saved * arrives),
    );
    canvas.restore();
    y += (row + gap) * arrives;
  }
  _row(
    canvas,
    Offset(left, y),
    width - 46,
    row,
    cover: _alpha(pen.quiet, 0.45),
    title: _alpha(pen.strong, 0.8),
    subtitle: _alpha(pen.quiet, 0.5),
    titleShare: 0.48,
  );
  _glyph(
    canvas,
    Icons.download_done,
    Offset(right, y + row / 2),
    17,
    pen.quiet,
  );
  y += row + gap;
  // A played episode: dimmed, with a check, its download kept or removed.
  _row(
    canvas,
    Offset(left, y),
    width - 46,
    row,
    cover: _alpha(pen.quiet, 0.25),
    title: _alpha(pen.strong, 0.35),
    subtitle: _alpha(pen.quiet, 0.3),
    titleShare: 0.52,
  );
  _glyph(canvas, Icons.check, Offset(right - 26, y + row / 2), 16, pen.quiet);
  _glyph(
    canvas,
    Icons.download_done,
    Offset(right, y + row / 2),
    17,
    _alpha(pen.quiet, 1 - removed),
  );
}
