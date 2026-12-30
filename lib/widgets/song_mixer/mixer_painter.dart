import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/song_mixer_provider.dart';
import 'package:mornye/services/song_parts.dart';
import 'package:mornye/widgets/song_mixer/mixer_marks.dart';
import 'package:mornye/widgets/song_mixer/mixer_rows.dart';
import 'package:mornye/widgets/song_mixer/mixer_scene.dart';
import 'package:mornye/widgets/song_mixer/mixer_style.dart';

/// Neighbours of the block that stand as one: the whole song before it comes
/// apart, or the music while it has one slider.
class _Slab {
  _Slab(this.rect, this.level, this.start, this.end, this.colors);

  Rect rect;
  final double level;

  /// How round its outer corners are, from 0 to 1.
  final double start;
  double end;
  final ({Color fill, Color track, Color handle}) colors;
}

/// Draws a [MixerScene]: the block, its sliders, and the sound in them.
class MixerPainter extends CustomPainter {
  MixerPainter({
    required this.scene,
    required this.sound,
    required this.style,
    required this.marks,
    required this.scaler,
    this.focused,
    this.labels = const {},
    this.message,
    this.nameStyle = const TextStyle(),
    this.messageStyle = const TextStyle(),
    this.radius = 26,
  }) : _rows = scene.rows,
       super(repaint: scene);

  final MixerScene scene;

  /// Null where the sliders stand upright.
  final MixerRows? _rows;
  final SongPartsSound Function() sound;
  final MixerStyle style;
  final MixerMarks marks;
  final TextScaler scaler;

  /// The slider that the keyboard moves, where that shows.
  final MixerTrack? Function()? focused;

  /// Under upright sliders, or in those that lie; empty for a mixer without
  /// names.
  final Map<MixerTrack, String> labels;

  /// In the whole block while it waits.
  final String? message;
  final TextStyle nameStyle;
  final TextStyle messageStyle;
  final double radius;

  static const _markSize = 28.0;

  /// The mark's middle over the block's lower edge.
  static const _markBase = 32.0;

  double get _cut => scene.cut.value.clamp(0.0, 1.0);
  double get _fan => scene.fanned.clamp(0.0, 1.0);

  /// How much there is to see of [track] while the music comes apart.
  double _shown(MixerTrack track) => switch (track) {
    MixerTrack.vocals => 1,
    // One after the other: both stand at the same place in the middle.
    MixerTrack.music => (1 - 2 * _fan).clamp(0.0, 1.0),
    _ => (2 * _fan - 1).clamp(0.0, 1.0),
  };

  void _text(
    Canvas canvas,
    MixerTrack? track,
    MixerCaption role,
    String text,
    Offset center,
    TextStyle style,
    Color color, {
    double maxWidth = double.infinity,
    double floor = double.infinity,
    bool scaled = true,
    double? shrunk,

    /// Whether the text starts at [center] in place of standing around it.
    bool starts = false,
  }) {
    if (color.a < 0.01 || maxWidth <= 0) return;
    final painter = scene.caption(track, role)
      ..text = TextSpan(
        text: text,
        style: style.copyWith(color: color),
      )
      ..textAlign = TextAlign.center
      ..textDirection = scene.rtl ? TextDirection.rtl : TextDirection.ltr
      ..textScaler = scaled ? scaler : TextScaler.noScaling
      ..maxLines = shrunk == null ? 2 : 1
      ..ellipsis = '\u2026'
      ..layout(maxWidth: shrunk == null ? maxWidth : double.infinity);
    final middle = Offset(
      !starts
          ? painter.width / 2
          : scene.rtl
          ? painter.width
          : 0,
      painter.height / 2,
    );
    center = Offset(center.dx, math.min(center.dy, floor - middle.dy));
    if (shrunk == null || shrunk == 1) {
      painter.paint(canvas, center - middle);
    } else {
      canvas
        ..save()
        ..translate(center.dx, center.dy)
        ..scale(shrunk);
      painter.paint(canvas, -middle);
      canvas.restore();
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final block = scene.block;
    if (block.isEmpty) return;
    final rows = _rows;
    canvas.save();
    if (scene.turn case final turn?) canvas.transform(turn);
    _slabs().forEach((slab) => _paintSlab(canvas, slab));
    final frame = sound();
    for (final part in SongPart.values) {
      _paintLine(canvas, part, frame);
    }
    final focus = focused?.call();
    if (focus != null) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          scene.rectOfTrack(focus).inflate(5),
          Radius.circular(radius + 5),
        ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = style.scheme.onSurface,
      );
    }
    canvas.restore();
    for (final track in MixerTrack.values) {
      if (_shown(track) <= 0.01) continue;
      if (rows != null) {
        _paintItem(canvas, track, rows);
      } else {
        _paintMark(canvas, track);
        _paintName(canvas, track);
      }
    }
    final wait = scene.waiting.value.clamp(0.0, 1.0) * (1 - _cut);
    if (message case final message? when wait > 0.01) {
      _text(
        canvas,
        null,
        MixerCaption.message,
        message,
        // Where the marks will be: the line stops above it.
        rows == null
            ? Offset(block.width / 2, block.height - _markBase)
            : scene.box.center(Offset.zero),
        messageStyle,
        MixerStyle.pick(style.onFills, SongPart.vocals).withValues(alpha: wait),
        maxWidth: scene.box.width - 48,
        floor: scene.box.height - 10,
      );
    }
    // Over the neighbours, which it may reach into.
    if (!style.tiles) {
      for (final track in MixerTrack.shown(split: scene.split)) {
        _paintBubble(canvas, track);
      }
    }
  }

  double _levelOf(SongPart part) =>
      (1 + (scene.of(part).level.value.clamp(0.0, 1.0) - 1) * _cut) *
      scene.rise.value.clamp(0.0, 1.0);

  List<_Slab> _slabs() {
    final slabs = <_Slab>[];
    // The music leaves the voice's colour as it leaves its side.
    final own = mixerRamp(_cut, 0, 0.4);
    Color of(({Color vocals, Color music}) colors, SongPart part) =>
        part == SongPart.vocals
        ? colors.vocals
        : Color.lerp(colors.vocals, colors.music, own)!;
    for (final part in SongPart.values) {
      final rect = scene.rectOf(part);
      final level = _levelOf(part);
      final open = switch (part) {
        SongPart.vocals => 1.0,
        SongPart.drums => _cut,
        _ => _fan * _cut,
      };
      final colors = (
        fill: of(style.fills, part),
        track: of(style.tracks, part),
        handle: of(style.handles, part),
      );
      final before = slabs.lastOrNull;
      if (before != null &&
          open == 0 &&
          (before.level - level).abs() < 0.002 &&
          before.colors == colors) {
        before
          ..rect = before.rect.expandToInclude(rect)
          ..end = 1;
        continue;
      }
      if (before != null) before.end = open;
      slabs.add(_Slab(rect, level, open, 1, colors));
    }
    return slabs;
  }

  void _paintSlab(Canvas canvas, _Slab slab) {
    final _Slab(:rect, :level, :colors) = slab;
    final (left, right) = scene.rtl
        ? (slab.end, slab.start)
        : (slab.start, slab.end);
    final round = math.min(radius, rect.width / 2);
    final l = Radius.circular(round * left);
    final r = Radius.circular(round * right);
    // The whole block is full to its end, where no handle stands yet.
    final handle = lerpDouble(
      rect.bottom * (1 - level),
      scene.handleAt(level),
      style.tiles ? 0 : mixerRamp(_cut, 0.1, 0.6),
    )!;
    final paint = Paint();
    if (style.tiles) {
      final tile = RRect.fromRectAndCorners(
        rect,
        topLeft: l,
        bottomLeft: l,
        topRight: r,
        bottomRight: r,
      );
      canvas
        ..drawRRect(tile, paint..color = colors.track)
        ..save()
        ..clipRRect(tile)
        ..drawRect(
          Rect.fromLTRB(rect.left, handle, rect.right, rect.bottom),
          paint..color = colors.fill,
        )
        ..restore();
      return;
    }
    final gap = 6 * mixerRamp(_cut, 0.2, 0.9);
    final near = mixerRamp(_cut, 0.1, 0.6);
    Radius edge(Radius corner, double open) =>
        Radius.lerp(corner, Radius.circular(3 * open), near)!;
    void box(double from, double to, Color color, {required bool above}) {
      if (to - from < 1) return;
      final top = above ? (l, r) : (edge(l, left), edge(r, right));
      final bottom = above ? (edge(l, left), edge(r, right)) : (l, r);
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTRB(rect.left, from, rect.right, to),
          topLeft: top.$1,
          topRight: top.$2,
          bottomLeft: bottom.$1,
          bottomRight: bottom.$2,
        ),
        paint..color = color,
      );
    }

    box(0, handle - gap, colors.track, above: true);
    box(
      math.min(rect.bottom, handle + gap),
      rect.bottom,
      colors.fill,
      above: false,
    );
    final bar = mixerRamp(_cut, 0.25, 0.9);
    if (bar < 0.01) return;
    final lies = _rows != null;
    if (lies) {
      // Where a slider that lies ends.
      canvas.drawCircle(
        Offset(rect.center.dx, 14),
        2.2,
        paint
          ..color = colors.handle.withValues(
            alpha: colors.handle.a * bar * mixerRamp(handle, 26, 44),
          ),
      );
    }
    final held = SongPart.values
        .where((part) => rect.contains(scene.rectOf(part).center))
        .map((part) => scene.of(part).held.value)
        .reduce(math.max);
    final thick = 4 - 0.8 * held;
    final past = lies ? 2.5 : 4;
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        Rect.fromLTRB(
          rect.left - past * _cut * left,
          handle - thick / 2,
          rect.right + past * _cut * right,
          handle + thick / 2,
        ),
        topLeft: Radius.circular(2 * left),
        bottomLeft: Radius.circular(2 * left),
        topRight: Radius.circular(2 * right),
        bottomRight: Radius.circular(2 * right),
      ),
      paint..color = colors.handle.withValues(alpha: colors.handle.a * bar),
    );
  }

  /// The sound of [part], from its mark to its handle: the voice as a wave,
  /// the drums as strokes, the bass as a plucked string, the rest a ripple.
  void _paintLine(Canvas canvas, SongPart part, SongPartsSound sound) {
    final rect = scene.rectOf(part);
    final rows = _rows;
    final from =
        rect.bottom - (rows == null ? _markBase + 22 : _lineStart(part, rows));
    final to = scene.handleAt(_levelOf(part)) + (style.tiles ? 14 : 20);
    final length = from - to;
    if (length < 16) return;
    final color = MixerStyle.pick(style.onFills, part);
    var opacity = part == SongPart.vocals ? 1.0 : mixerSmooth(_cut * 2);
    if (rows != null) {
      final low = scene.of(part).low.value.clamp(0.0, 1.0);
      opacity *=
          mixerRamp(length, 16, 46) *
          // Out of sight while the name goes over the handle.
          (1.15 - 5 * low * (1 - low)).clamp(0.0, 1.0) *
          // The message stands in its place.
          (1 - scene.waiting.value.clamp(0.0, 1.0) * (1 - _cut));
    }
    if (opacity < 0.01) return;
    final strength =
        (0.3 + 0.7 * scene.of(part).level.value.clamp(0.0, 1.0)) *
        scene.alive.value.clamp(0.0, 1.0) *
        (rows != null
            ? (rect.width / 65).clamp(0.4, 1.05)
            : rect.height > 240
            ? 1.25
            : 1);
    final phase = scene.phase;
    void line(double x, double Function(double along) swing) {
      final path = Path()..moveTo(x, from);
      for (var along = 0.0; along <= length; along += 2) {
        final ends =
            mixerSmooth(along / 15) * mixerSmooth((length - along) / 15);
        path.lineTo(x + strength * ends * swing(along), from - along);
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.4
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = color.withValues(alpha: color.a * opacity),
      );
    }

    switch (part) {
      case SongPart.vocals:
        // The whole song is one line in the middle, which goes with the voice.
        final middle = scene.block.width / 2;
        line(
          middle + (rect.center.dx - middle) * _cut,
          (along) => vocalSwing(sound, along, phase),
        );
      case SongPart.drums:
        line(
          rect.center.dx,
          (along) =>
              25 *
              math.pow(sound.beat(along / 230), 1.15) *
              math.sin((along - phase * 230) / 11.5 * 2 * math.pi),
        );
      case SongPart.bass:
        final pull = 15 * math.pow(sound.loudness(part), 0.8).toDouble();
        // The space the string swings in.
        final room = Path()..moveTo(rect.center.dx, from);
        for (final side in [1, -1]) {
          for (var step = 0.0; step <= length; step += 4) {
            final along = side > 0 ? step : length - step;
            room.lineTo(
              rect.center.dx +
                  side * pull * strength * math.sin(math.pi * along / length),
              from - along,
            );
          }
        }
        canvas.drawPath(
          room,
          Paint()..color = color.withValues(alpha: color.a * 0.17 * opacity),
        );
        line(
          rect.center.dx,
          (along) =>
              pull * math.sin(math.pi * along / length) * math.cos(phase * 27),
        );
      case SongPart.other:
        line(
          rect.center.dx,
          (along) =>
              9 *
              math.pow(sound.loudness(part, along / 150), 0.8) *
              (math.sin(along / 23 * 2 * math.pi - phase * 2.2) +
                  0.7 * math.sin(along / 38 * 2 * math.pi + phase * 1.4)),
        );
    }
  }

  /// Where the line of [part] begins in a slider that lies: after the name,
  /// or at its start once that is behind the handle.
  double _lineStart(SongPart part, MixerRows rows) {
    final own = MixerTrack.shown(
      split: true,
    ).firstWhere((track) => track.lead == part);
    final joined = part == SongPart.vocals ? own : MixerTrack.music;
    final low = scene.of(part).low.value;
    final rest = low >= 0.5
        ? 20.0
        : lerpDouble(rows.reachOf(joined), rows.reachOf(own), _fan)! +
              16 +
              // On its way back the name still stands farther on.
              low * (_over(_fan < 0.5 ? joined : own, rows) - rows.start);
    return lerpDouble(22, rest, _cut)!;
  }

  /// The mark's place in a slider that lies, once it is over the handle.
  double _over(MixerTrack track, MixerRows rows) => rows.overOf(
    track,
    scene.block.height - scene.handleAt(_levelOf(track.lead)),
    style.tiles ? 0 : 6,
  );

  /// The mark and the name at the start of a slider that lies. A handle that
  /// comes too near sends them over to its other side.
  void _paintItem(Canvas canvas, MixerTrack track, MixerRows rows) {
    final shown = _cut * _shown(track);
    if (shown < 0.02) return;
    final row = scene.toBox(scene.rectOfTrack(track));
    final fader = scene.of(track.lead);
    final length = scene.block.height;
    final handle = length - scene.handleAt(_levelOf(track.lead));
    final gap = style.tiles ? 0.0 : 6.0;
    final low = fader.low.value;
    final at = lerpDouble(rows.start, _over(track, rows), low)!;
    fader.markY = length - at;
    double x(double along) => scene.rtl ? length - along : along;
    final held = style.tiles ? fader.held.value.clamp(0.0, 1.0) : 0.0;
    final named = rows.bringsName(track) ? 1.0 : 1 - low.clamp(0.0, 1.0);
    void side(double from, double to, Color color, double off) {
      if (to <= at - rows.mark || from >= at + rows.reachOf(track)) return;
      canvas
        ..save()
        ..clipRect(
          Rect.fromPoints(Offset(x(from), row.top), Offset(x(to), row.bottom)),
        );
      marks.paint(
        canvas,
        track,
        Offset(x(at), row.center.dy),
        rows.mark,
        color.withValues(alpha: color.a * shown),
        crossed: off,
      );
      void text(MixerCaption role, String text, double alpha) => _text(
        canvas,
        track,
        role,
        text,
        Offset(x(at + rows.toName), row.center.dy),
        rows.nameStyle,
        color.withValues(alpha: color.a * shown * named * alpha),
        scaled: false,
        shrunk: 1,
        starts: true,
      );
      if (rows.named) {
        text(MixerCaption.name, labels[track]!, (1 - 0.38 * off) * (1 - held));
        if (held > 0) text(MixerCaption.level, _percent(fader), held);
      }
      canvas.restore();
    }

    side(0, handle - gap, MixerStyle.pick(style.onFills, track.lead), 0);
    side(
      handle + gap,
      length,
      MixerStyle.pick(style.onTracks, track.lead),
      fader.off.value.clamp(0.0, 1.0),
    );
  }

  /// The mark stands at the foot of its slider. A handle on its way down
  /// wipes it away, and it comes back over the handle.
  void _paintMark(Canvas canvas, MixerTrack track) {
    final shown = _cut * _shown(track);
    if (shown < 0.02) return;
    final rect = scene.rectOfTrack(track);
    final fader = scene.of(track.lead);
    final handle = scene.handleAt(_levelOf(track.lead));
    final gap = style.tiles ? 0.0 : 6.0;
    final foot = rect.bottom - _markBase;
    final low = fader.low.value.clamp(0.0, 1.0);
    final onFill = MixerStyle.pick(style.onFills, track.lead);
    final onTrack = MixerStyle.pick(style.onTracks, track.lead);
    canvas
      ..save()
      ..clipRect(
        Rect.fromLTRB(rect.left, handle + gap, rect.right, rect.bottom),
      );
    marks.paint(
      canvas,
      track,
      Offset(rect.center.dx, foot),
      _markSize,
      onFill.withValues(alpha: onFill.a * shown * (1 - low)),
    );
    canvas.restore();
    final over = handle - gap - _markSize / 2 - 11;
    canvas
      ..save()
      ..clipRect(Rect.fromLTRB(rect.left, 0, rect.right, handle - gap));
    marks.paint(
      canvas,
      track,
      Offset(rect.center.dx, over + (1 - low) * 8),
      _markSize,
      onTrack.withValues(alpha: onTrack.a * shown * low),
      crossed: fader.off.value.clamp(0.0, 1.0),
    );
    canvas.restore();
    fader.markY = low > 0.5 ? over : foot;
  }

  /// One size for all names, so that the longest fits under its slider.
  late final double _nameScale = () {
    var widest = 1.0;
    for (final label in labels.values) {
      final painter = TextPainter(
        text: TextSpan(text: label, style: nameStyle),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      widest = math.max(widest, painter.width);
      painter.dispose();
    }
    // Of its place in the end: it moves there while the song comes apart.
    final slider = scene.place(MixerTrack.vocals);
    return math.min(1.0, (slider.width + 2) / widest);
  }();

  void _paintName(Canvas canvas, MixerTrack track) {
    final label = labels[track];
    if (label == null) return;
    final rect = scene.rectOfTrack(track);
    final fader = scene.of(track.lead);
    final held = style.tiles ? fader.held.value.clamp(0.0, 1.0) : 0.0;
    final center = Offset(
      rect.center.dx,
      rect.bottom + 8 + scaler.scale(20) / 2,
    );
    final color = style.scheme.onSurface;
    final shown = _cut * _shown(track);
    final off = 1 - 0.45 * fader.off.value.clamp(0.0, 1.0);
    _text(
      canvas,
      track,
      MixerCaption.name,
      label,
      center,
      nameStyle,
      color.withValues(alpha: off * shown * (1 - held)),
      shrunk: _nameScale,
    );
    if (held <= 0) return;
    _text(
      canvas,
      track,
      MixerCaption.level,
      _percent(fader),
      center,
      nameStyle,
      color.withValues(alpha: shown * held),
      shrunk: _nameScale,
    );
  }

  static String _percent(MixerFader fader) =>
      '${(fader.level.value.clamp(0.0, 1.0) * 100).round()}%';

  /// The level over the handle, while a finger holds it.
  void _paintBubble(Canvas canvas, MixerTrack track) {
    final fader = scene.of(track.lead);
    final held = fader.held.value;
    if (held < 0.02) return;
    final scale = 0.6 + 0.4 * held;
    final rect = scene.rectOfTrack(track);
    final depth = scene.handleOf(track);
    final foot = _rows == null
        ? Offset(rect.center.dx, depth - 15)
        : Offset(
            (scene.rtl ? depth : scene.box.width - depth).clamp(
              31.0,
              math.max(31.0, scene.box.width - 31),
            ),
            rect.left - 10,
          );
    canvas
      ..save()
      ..translate(foot.dx, foot.dy)
      ..scale(scale);
    final alpha = held.clamp(0.0, 1.0);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(-31, -36, 31, 0),
        const Radius.circular(18),
      ),
      Paint()..color = style.scheme.inverseSurface.withValues(alpha: alpha),
    );
    _text(
      canvas,
      track,
      MixerCaption.bubble,
      _percent(fader),
      const Offset(0, -18),
      nameStyle.copyWith(fontSize: 16, height: 1.2),
      style.scheme.onInverseSurface.withValues(alpha: alpha),
      scaled: false,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(MixerPainter old) =>
      old.scene != scene ||
      old._rows != _rows ||
      old.style != style ||
      old.message != message ||
      old.messageStyle != messageStyle ||
      old.radius != radius ||
      old.scaler != scaler ||
      old.nameStyle != nameStyle ||
      !mapEquals(old.labels, labels);
}
