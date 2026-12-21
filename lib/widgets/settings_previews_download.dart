import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/metadata_separators.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/utils/artist_utils.dart';
import 'package:mornye/utils/audio_conversion_utils.dart';
import 'package:mornye/utils/audio_format_utils.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/settings_previews.dart';

double _lerp(double a, double b, double t) => lerpDouble(a, b, t)!;

/// Shrinks [child] laid out at the full width when it is taller than the
/// preview, as a large text size can make it.
class _FitPreview extends StatelessWidget {
  const _FitPreview({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => FittedBox(
      fit: BoxFit.scaleDown,
      child: SizedBox(width: constraints.maxWidth, child: child),
    ),
  );
}

// Shared sizes, so a line, a row or a tag reads the same in every drawing.
const _line = 6.0;
const _thinLine = 4.0;
const _rowGap = 2.0;
const _outer = Radius.circular(12);
const _inner = Radius.circular(4);

/// The corners of row [index] of [count] in a connected list, as the app's
/// boxed lists round them.
BorderRadius _rowCorners(int index, int count) => BorderRadius.vertical(
  top: index == 0 ? _outer : _inner,
  bottom: index == count - 1 ? _outer : _inner,
);

/// Shows [factor] of [child]'s width from its start, so a part can grow into
/// a centred drawing and push the rest aside.
Widget _grow(double factor, Widget child) => ClipRect(
  child: Align(
    alignment: AlignmentDirectional.centerStart,
    widthFactor: factor,
    child: child,
  ),
);

/// A small named tag drawn in a preview, such as a file format or a value.
class _PreviewTag extends StatelessWidget {
  const _PreviewTag({required this.title, this.detail, this.lit = 0});

  final String title;
  final String? detail;

  /// 1 fills the tag with the accent container, 0 leaves it neutral.
  final double lit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tokens = context.tokens;
    final detail = this.detail;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: tokens.gapMd,
        vertical: tokens.gapSm,
      ),
      decoration: BoxDecoration(
        color: Color.lerp(
          colorScheme.surfaceContainerHighest,
          colorScheme.primaryContainer,
          lit,
        ),
        borderRadius: BorderRadius.circular(tokens.radiusThumb + 2),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style:
                (detail == null
                        ? theme.textTheme.labelLarge
                        : theme.textTheme.titleSmall)
                    ?.copyWith(
                      color: colorScheme.onSurface,
                      fontWeight: detail == null ? null : FontWeight.w700,
                    ),
          ),
          if (detail != null)
            Text(
              detail,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }
}

/// A file format with its numbers, as an automatic conversion reads or
/// writes it.
typedef AudioFormatTag = ({String format, String detail});

/// The sample download the conversion preview starts from.
AudioFormatTag autoConvertPreviewSource() => (
  format: autoConvertFormatLabel('flac'),
  detail:
      '${losslessBitDepthLabel(24, originalLabel: '')} · '
      '${losslessSampleRateLabel(96000, originalLabel: '')}',
);

/// What conversion makes of [autoConvertPreviewSource]: limits only lower a
/// value, and Smart Dither applies only when the bit depth goes down.
AudioFormatTag autoConvertPreviewTarget(
  AppLocalizations l10n, {
  required String format,
  required String bitrate,
  required int maxBitDepth,
  required int maxSampleRate,
  required bool smartDither,
  required bool highPass,
}) {
  final label = autoConvertFormatLabel(format);
  if (!isLosslessAutoConvertFormat(format)) {
    return (format: label, detail: '${autoConvertBitrateKbps(bitrate)} kbps');
  }
  const sourceDepth = 24, sourceRate = 96000;
  final depth = maxBitDepth > 0 ? math.min(sourceDepth, maxBitDepth) : 24;
  final rate = maxSampleRate > 0
      ? math.min(sourceRate, maxSampleRate)
      : sourceRate;
  return (
    format: label,
    detail: [
      losslessBitDepthLabel(depth, originalLabel: ''),
      losslessSampleRateLabel(rate, originalLabel: ''),
      if (smartDither && depth < sourceDepth)
        highPass
            ? l10n.trackConvertDitherTriangularHp
            : l10n.trackConvertDitherTriangular,
    ].join(' · '),
  );
}

/// A downloaded file's format tag that, while conversion is [on], moves
/// aside for the tag of the file it becomes.
class AutoConvertPreview extends StatelessWidget {
  const AutoConvertPreview({
    super.key,
    required this.on,
    required this.source,
    required this.target,
  });

  final bool on;
  final AudioFormatTag source;
  final AudioFormatTag target;

  /// The drawing's height: a tag with its numbers.
  static const height = 60.0;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SettingsPreviewMotion<double>(
      value: on ? 1 : 0,
      lerp: _lerp,
      builder: (context, t) {
        final shown = t.clamp(0.0, 1.0);
        // The converted file grows in beside the original, so the pair stays
        // centred; large text or a long detail shrinks it, never cuts it.
        return FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _PreviewTag(title: source.format, detail: source.detail),
              _grow(
                shown,
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 40,
                      child: Opacity(
                        opacity: shown,
                        child: AppIcon(
                          Icons.arrow_forward_rounded,
                          size: 20,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    Opacity(
                      opacity: ((shown - 0.35) / 0.65).clamp(0.0, 1.0),
                      child: _PreviewTag(
                        title: target.format,
                        detail: target.detail,
                        lit: 1,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Three songs in the Downloads list, drawn as its boxed rows: as many run at
/// once as the setting allows, and the rest wait their turn.
class ConcurrentDownloadsPreview extends StatelessWidget {
  const ConcurrentDownloadsPreview({super.key, required this.count});

  final int count;

  static const rows = 3;
  static const _rowHeight = 36.0;

  /// The drawing's height: three rows of the list.
  static const height = rows * _rowHeight + (rows - 1) * _rowGap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SettingsPreviewMotion<PreviewLevels>(
      value: PreviewLevels([
        for (var i = 0; i < rows; i++) i < count ? 1.0 : 0.0,
      ]),
      lerp: PreviewLevels.lerp,
      builder: (context, running) => CustomPaint(
        size: Size.infinite,
        painter: _DownloadRowsPainter(
          running: running.values,
          row: colorScheme.surfaceContainerHighest,
          cover: colorScheme.onSurfaceVariant.withValues(alpha: 0.3),
          title: colorScheme.onSurface.withValues(alpha: 0.7),
          detail: colorScheme.onSurfaceVariant.withValues(alpha: 0.45),
          lit: colorScheme.primary,
          button: colorScheme.outlineVariant,
          glyph: colorScheme.onSurfaceVariant,
          next: colorScheme.primaryContainer,
        ),
      ),
    );
  }
}

class _DownloadRowsPainter extends CustomPainter {
  _DownloadRowsPainter({
    required this.running,
    required this.row,
    required this.cover,
    required this.title,
    required this.detail,
    required this.lit,
    required this.button,
    required this.glyph,
    required this.next,
  });

  /// Per row, 1 while it downloads and 0 while it waits.
  final List<double> running;
  final Color row;
  final Color cover;
  final Color title;
  final Color detail;
  final Color lit;
  final Color button;
  final Color glyph;
  final Color next;

  // Where each running download has got to.
  static const _progress = [0.72, 0.46, 0.22];
  static const _cover = 24.0;
  static const _button = 20.0;

  @override
  void paint(Canvas canvas, Size size) {
    final count = running.length;
    final rowHeight = (size.height - (count - 1) * _rowGap) / count;
    final inset = (rowHeight - _cover) / 2;
    final textLeft = inset + _cover + 10;
    final buttonX = size.width - inset - _button / 2;
    var waitingAhead = 0.0;
    for (final (index, value) in running.indexed) {
      final run = value.clamp(0.0, 1.0);
      final top = index * (rowHeight + _rowGap);
      final rect = Rect.fromLTWH(0, top, size.width, rowHeight);
      canvas.drawRRect(
        _rowCorners(index, count).toRRect(rect),
        Paint()..color = row,
      );
      final coverRect = Rect.fromLTWH(inset, top + inset, _cover, _cover);
      canvas.drawRRect(
        RRect.fromRectAndRadius(coverRect, const Radius.circular(6)),
        Paint()..color = cover,
      );
      if (run > 0) {
        // The cover's progress ring, as the list draws a running download.
        final ring = Rect.fromCircle(center: coverRect.center, radius: 7);
        canvas.drawCircle(
          ring.center,
          7,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = glyph.withValues(alpha: 0.3 * run),
        );
        canvas.drawArc(
          ring,
          -math.pi / 2,
          2 * math.pi * _progress[index % _progress.length],
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..strokeCap = StrokeCap.round
            ..color = lit.withValues(alpha: run),
        );
      }
      // The title and artist, with the progress line under them while it
      // runs; the block stays centred in the row.
      final block = _line + 4 + _thinLine + run * (4 + _thinLine);
      var y = top + (rowHeight - block) / 2;
      final textRight = buttonX - _button / 2 - 10 - _button - 4;
      final textWidth = textRight - textLeft;
      void line(double share, double height, Color color) {
        canvas.drawRRect(
          RRect.fromLTRBR(
            textLeft,
            y,
            textLeft + textWidth * share,
            y + height,
            Radius.circular(height / 2),
          ),
          Paint()..color = color,
        );
      }

      line(0.62 - 0.08 * index, _line, title);
      y += _line + 4;
      line(0.36, _thinLine, detail);
      y += _thinLine + 4;
      if (run > 0) line(0.2, _thinLine, lit.withValues(alpha: run));
      // Stop while it runs, cancel while it waits.
      final center = Offset(buttonX, rect.center.dy);
      canvas.drawCircle(center, _button / 2, Paint()..color = button);
      if (run > 0) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(center: center, width: 7 * run, height: 7 * run),
            const Radius.circular(1),
          ),
          Paint()..color = glyph,
        );
      }
      if (run < 1) {
        final cross = Paint()
          ..color = glyph.withValues(alpha: 1 - run)
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round;
        final arm = 3.0 * (1 - run);
        canvas.drawLine(
          center - Offset(arm, arm),
          center + Offset(arm, arm),
          cross,
        );
        canvas.drawLine(
          center + Offset(arm, -arm),
          center - Offset(arm, -arm),
          cross,
        );
      }
      // A download further back in line also offers to go next.
      final behind = (1 - run) * waitingAhead.clamp(0.0, 1.0);
      if (behind > 0) {
        final skip = center - const Offset(_button + 4, 0);
        canvas.drawCircle(
          skip,
          _button / 2,
          Paint()..color = next.withValues(alpha: next.a * behind),
        );
        final play = Paint()..color = lit.withValues(alpha: behind);
        canvas.drawPath(
          Path()
            ..moveTo(skip.dx - 3.5, skip.dy - 3.5)
            ..lineTo(skip.dx + 1.5, skip.dy)
            ..lineTo(skip.dx - 3.5, skip.dy + 3.5)
            ..close(),
          play,
        );
        canvas.drawRect(
          Rect.fromLTWH(skip.dx + 2, skip.dy - 3.5, 1.6, 7),
          play,
        );
      }
      waitingAhead += 1 - run;
    }
  }

  @override
  bool shouldRepaint(_DownloadRowsPainter old) =>
      !listEquals(old.running, running) ||
      old.row != row ||
      old.cover != cover ||
      old.title != title ||
      old.detail != detail ||
      old.lit != lit ||
      old.button != button ||
      old.glyph != glyph ||
      old.next != next;
}

/// A download over Wi-Fi and one over mobile data; the second pauses while
/// downloads keep to Wi-Fi.
class DownloadNetworkPreview extends StatelessWidget {
  const DownloadNetworkPreview({super.key, required this.wifiOnly});

  final bool wifiOnly;

  /// The drawing's height: two downloads.
  static const height = 56.0;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SettingsPreviewMotion<double>(
      value: wifiOnly ? 1 : 0,
      lerp: _lerp,
      builder: (context, paused) => CustomPaint(
        size: Size.infinite,
        painter: _NetworkPainter(
          paused: paused,
          glyph: colorScheme.onSurfaceVariant,
          track: colorScheme.surfaceContainerHighest,
          fill: colorScheme.primary,
        ),
      ),
    );
  }
}

class _NetworkPainter extends CustomPainter {
  _NetworkPainter({
    required this.paused,
    required this.glyph,
    required this.track,
    required this.fill,
  });

  /// 1 while mobile data downloads are paused.
  final double paused;
  final Color glyph;
  final Color track;
  final Color fill;

  @override
  void paint(Canvas canvas, Size size) {
    final rowHeight = size.height / 2;
    const glyphSide = 20.0;
    const left = glyphSide + 16;
    for (var row = 0; row < 2; row++) {
      // Up a point, as the Wi-Fi glyph on top is shorter than the bars below.
      final center = row * rowHeight + rowHeight / 2 - 1;
      final mobile = row == 1;
      final stopped = mobile ? paused.clamp(0.0, 1.0) : 0.0;
      final glyphColor = glyph.withValues(alpha: 1 - 0.55 * stopped);
      if (mobile) {
        _signal(
          canvas,
          Offset(0, center + glyphSide / 2),
          glyphSide,
          glyphColor,
        );
      } else {
        _wifi(
          canvas,
          Offset(glyphSide / 2, center + glyphSide * 0.4),
          glyphSide,
          glyphColor,
        );
      }
      // The stopped line makes room for its pause mark at the far end.
      final right = size.width - 18 * stopped;
      const half = _line / 2;
      canvas.drawRRect(
        RRect.fromLTRBR(
          left,
          center - half,
          right,
          center + half,
          const Radius.circular(half),
        ),
        Paint()..color = track,
      );
      final progress = mobile ? 0.48 : 0.64;
      canvas.drawRRect(
        RRect.fromLTRBR(
          left,
          center - half,
          left + (right - left) * progress,
          center + half,
          const Radius.circular(half),
        ),
        Paint()
          ..color = Color.lerp(fill, glyph.withValues(alpha: 0.4), stopped)!,
      );
      if (stopped > 0) {
        final pause = Paint()
          ..color = glyph.withValues(alpha: stopped)
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 2.4;
        final x = size.width - 4.2;
        for (final dx in [-3.0, 3.0]) {
          canvas.drawLine(
            Offset(x + dx, center - 5),
            Offset(x + dx, center + 5),
            pause,
          );
        }
      }
    }
  }

  void _wifi(Canvas canvas, Offset base, double side, Color color) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2
      ..color = color;
    for (final radius in [side * 0.25, side * 0.5, side * 0.75]) {
      canvas.drawArc(
        Rect.fromCircle(center: base, radius: radius),
        -math.pi * 0.75,
        math.pi * 0.5,
        false,
        paint,
      );
    }
    canvas.drawCircle(base, 1.8, Paint()..color = color);
  }

  void _signal(Canvas canvas, Offset base, double side, Color color) {
    final paint = Paint()..color = color;
    const bars = 4;
    final width = (side - (bars - 1) * 2) / bars;
    for (var i = 0; i < bars; i++) {
      final height = side * (0.3 + 0.7 * (i + 1) / bars);
      canvas.drawRRect(
        RRect.fromLTRBR(
          base.dx + i * (width + 2),
          base.dy - height,
          base.dx + i * (width + 2) + width,
          base.dy,
          const Radius.circular(1.2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_NetworkPainter old) =>
      old.paused != paused ||
      old.glyph != glyph ||
      old.track != track ||
      old.fill != fill;
}

/// The frequencies of a Hi-Res download that stop short, as an upsampled
/// file's do; while the check is [on] the missing top is marked.
class FakeHiResPreview extends StatelessWidget {
  const FakeHiResPreview({super.key, required this.on});

  final bool on;

  /// The drawing's height.
  static const height = 56.0;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SettingsPreviewMotion<double>(
      value: on ? 1 : 0,
      lerp: _lerp,
      builder: (context, t) => CustomPaint(
        size: Size.infinite,
        painter: _SpectrumPainter(
          check: t,
          bar: colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
          lit: colorScheme.primary,
          mark: colorScheme.outlineVariant,
        ),
      ),
    );
  }
}

class _SpectrumPainter extends CustomPainter {
  _SpectrumPainter({
    required this.check,
    required this.bar,
    required this.lit,
    required this.mark,
  });

  final double check;
  final Color bar;
  final Color lit;
  final Color mark;

  // Where an upsampled 44.1 kHz file ends on a 96 kHz scale.
  static const _cutoff = 22.05 / 48;

  @override
  void paint(Canvas canvas, Size size) {
    const count = 40;
    const gap = 3.0;
    final width = (size.width - gap * (count - 1)) / count;
    final bottom = size.height;
    final shown = check.clamp(0.0, 1.0);
    final barPaint = Paint()..color = Color.lerp(bar, lit, shown)!;
    // A falling slope with some ripple, like music's spectrum; the loudest
    // bar reaches the top.
    double level(int i) {
      final position = (i + 0.5) / count;
      if (position >= _cutoff) return 0;
      return (1 - 0.55 * position / _cutoff) *
          (0.82 + 0.18 * math.sin(i * 1.7));
    }

    final loudest = [for (var i = 0; i < count; i++) level(i)].reduce(math.max);
    for (var i = 0; i < count; i++) {
      final x = i * (width + gap);
      final value = level(i);
      final height = value > 0 ? size.height * value / loudest : 2.0;
      canvas.drawRRect(
        RRect.fromLTRBR(
          x,
          bottom - height,
          x + width,
          bottom,
          Radius.circular(math.min(2, width / 2)),
        ),
        barPaint,
      );
    }
    if (shown <= 0) return;
    // The empty top, outlined where Hi-Res detail should have been.
    final cutX = (count * _cutoff).ceil() * (width + gap) - gap / 2;
    final box = RRect.fromLTRBR(
      cutX + 3,
      size.height * 0.2,
      size.width,
      bottom,
      const Radius.circular(6),
    );
    final outline = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = mark.withValues(alpha: mark.a * shown);
    _dashed(canvas, Path()..addRRect(box), outline);
    final cut = Paint()
      ..color = lit.withValues(alpha: shown)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(cutX, 0), Offset(cutX, bottom), cut);
  }

  void _dashed(Canvas canvas, Path path, Paint paint) {
    for (final metric in path.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 8) {
        canvas.drawPath(metric.extractPath(d, d + 4), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_SpectrumPainter old) =>
      old.check != check ||
      old.bar != bar ||
      old.lit != lit ||
      old.mark != mark;
}

/// The names a download tries in turn, as the download manager does: the
/// [chosen] service, then each [allowed] one in download priority order.
List<String> fallbackOrderNames(
  List<({String id, String name})> providers,
  String chosen,
  bool Function(String id) allowed,
) => [
  for (final provider in providers)
    if (provider.id == chosen) provider.name,
  for (final provider in providers)
    if (provider.id != chosen && allowed(provider.id)) provider.name,
];

/// The services a download tries, as a numbered list: the chosen one lit,
/// then each allowed fallback, which fade without [on].
class FallbackOrderPreview extends StatelessWidget {
  const FallbackOrderPreview({
    super.key,
    required this.names,
    required this.on,
  });

  /// Display names as the services report them, the chosen one first.
  final List<String> names;
  final bool on;

  static const _rows = 3;
  static const _rowHeight = 28.0;

  /// The drawing's height for [count] names; past three, the last row counts
  /// the rest.
  static double heightFor(int count) {
    final rows = count.clamp(1, _rows);
    return rows * _rowHeight + (rows - 1) * _rowGap;
  }

  @override
  Widget build(BuildContext context) {
    if (names.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tokens = context.tokens;
    final visible = names.take(_rows).toList();
    final more = names.length - visible.length;
    return SettingsPreviewMotion<double>(
      value: on ? 1 : 0,
      lerp: _lerp,
      builder: (context, t) {
        final tried = 0.28 + 0.72 * t.clamp(0.0, 1.0);
        // Large text shrinks the list rather than cut its rows.
        return _FitPreview(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: _rowGap,
            children: [
              for (final (index, name) in visible.indexed)
                Opacity(
                  opacity: index == 0 ? 1 : tried,
                  child: Container(
                    constraints: const BoxConstraints(minHeight: _rowHeight),
                    padding: EdgeInsets.symmetric(horizontal: tokens.gapMd),
                    decoration: BoxDecoration(
                      color: index == 0
                          ? colorScheme.primaryContainer
                          : colorScheme.surfaceContainerHighest,
                      borderRadius: _rowCorners(index, visible.length),
                    ),
                    child: Row(
                      spacing: tokens.gapSm,
                      children: [
                        Text(
                          '${index + 1}',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                        Expanded(
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: colorScheme.onSurface,
                            ),
                          ),
                        ),
                        if (more > 0 && index == visible.length - 1)
                          Text(
                            '+$more',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// One optional tag of a downloaded file, named as its switch is.
typedef MetadataTagLine = ({String key, String label, bool on});

@immutable
class _TagCardValues {
  const _TagCardValues(this.embed, this.cover, this.tags);

  final double embed;
  final double cover;
  final PreviewLevels tags;

  static _TagCardValues lerp(_TagCardValues a, _TagCardValues b, double t) =>
      _TagCardValues(
        _lerp(a.embed, b.embed, t),
        _lerp(a.cover, b.cover, t),
        PreviewLevels.lerp(a.tags, b.tags, t),
      );

  @override
  bool operator ==(Object other) =>
      other is _TagCardValues &&
      other.embed == embed &&
      other.cover == cover &&
      other.tags == tags;

  @override
  int get hashCode => Object.hash(embed, cover, tags);
}

/// The share of the largest choice an embedded cover takes, so the drawing
/// keeps the sizes' real proportions. The original keeps the full square.
double embeddedCoverShare(int maxDimension) =>
    maxDimension <= 0 ? 1 : (maxDimension / 2000).clamp(0.2, 1.0);

/// A downloaded file's tags: the cover at its embedded size and a tag per
/// optional field written. Without [embed] the file carries none of them.
class MetadataTagPreview extends StatelessWidget {
  const MetadataTagPreview({
    super.key,
    required this.embed,
    required this.coverDimension,
    required this.coverLabel,
    required this.tags,
  });

  final bool embed;

  /// The embedded cover's largest side in pixels, 0 for the original.
  final int coverDimension;
  final String coverLabel;
  final List<MetadataTagLine> tags;

  /// The drawing's height: the file card with three rows of tags.
  static const height = 112.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tokens = context.tokens;
    return SettingsPreviewMotion<_TagCardValues>(
      value: _TagCardValues(
        embed ? 1 : 0,
        embeddedCoverShare(coverDimension),
        PreviewLevels([for (final tag in tags) tag.on ? 1.0 : 0.0]),
      ),
      lerp: _TagCardValues.lerp,
      builder: (context, values) {
        final filled = values.embed.clamp(0.0, 1.0);
        const slot = 64.0;
        Widget line(double share, double height, Color color) =>
            FractionallySizedBox(
              alignment: AlignmentDirectional.centerStart,
              widthFactor: share,
              child: Container(
                height: height,
                decoration: BoxDecoration(
                  color: Color.lerp(
                    colorScheme.outlineVariant.withValues(alpha: 0.5),
                    color,
                    filled,
                  ),
                  borderRadius: BorderRadius.circular(height / 2),
                ),
              ),
            );
        final cover = slot * values.cover;
        final gap = tokens.gapMd;
        // A file card of its own size, centred; the title line marks its far
        // edge. Large text shrinks it.
        return LayoutBuilder(
          builder: (context, constraints) {
            final details = math.min(constraints.maxWidth - slot - gap, 220.0);
            return FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: gap,
                children: [
                  SizedBox(
                    width: slot,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox.square(
                          dimension: slot,
                          child: CustomPaint(
                            painter: _CoverSlotPainter(
                              side: cover,
                              filled: filled,
                              cover: colorScheme.primary,
                              slot: colorScheme.outlineVariant,
                            ),
                          ),
                        ),
                        SizedBox(height: tokens.gapXs),
                        Opacity(
                          opacity: filled,
                          child: Text(
                            coverLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: details,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        line(
                          1,
                          _line,
                          colorScheme.onSurface.withValues(alpha: 0.75),
                        ),
                        SizedBox(height: tokens.gapXs),
                        line(
                          0.66,
                          _thinLine,
                          colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                        ),
                        SizedBox(height: tokens.gapXs),
                        line(
                          0.45,
                          _thinLine,
                          colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
                        ),
                        SizedBox(height: tokens.gapMd),
                        // Without embedding the file carries none of them.
                        Wrap(
                          spacing: tokens.gapXs,
                          runSpacing: tokens.gapXs,
                          children: [
                            for (final (index, tag) in tags.indexed)
                              _TagPill(
                                key: ValueKey(tag.key),
                                label: tag.label,
                                on: values.tags[index] * filled,
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _TagPill extends StatelessWidget {
  const _TagPill({super.key, required this.label, required this.on});

  final String label;

  /// 1 while the tag is written, 0 while it is left out.
  final double on;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final shown = on.clamp(0.0, 1.0);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: colorScheme.primaryContainer.withValues(alpha: shown),
        borderRadius: BorderRadius.circular(context.tokens.radiusBadge),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 1 - shown),
        ),
      ),
      child: Text(
        label,
        maxLines: 1,
        style: theme.textTheme.labelSmall?.copyWith(
          color: Color.lerp(
            colorScheme.onSurfaceVariant,
            colorScheme.onSurface,
            shown,
          ),
          decoration: shown < 0.5 ? TextDecoration.lineThrough : null,
          decorationColor: colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _CoverSlotPainter extends CustomPainter {
  _CoverSlotPainter({
    required this.side,
    required this.filled,
    required this.cover,
    required this.slot,
  });

  final double side;
  final double filled;
  final Color cover;
  final Color slot;

  @override
  void paint(Canvas canvas, Size size) {
    final frame = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(8),
    ).deflate(0.75);
    final dash = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = slot;
    for (final metric in (Path()..addRRect(frame)).computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 7) {
        canvas.drawPath(metric.extractPath(d, d + 3.5), dash);
      }
    }
    if (filled <= 0) return;
    // The cover sits in the slot's corner, so the sizes compare at a glance.
    canvas.drawRRect(
      RRect.fromLTRBR(
        0,
        size.height - side,
        side,
        size.height,
        Radius.circular(math.min(8, side / 4)),
      ),
      Paint()..color = cover.withValues(alpha: cover.a * filled),
    );
  }

  @override
  bool shouldRepaint(_CoverSlotPainter old) =>
      old.side != side ||
      old.filled != filled ||
      old.cover != cover ||
      old.slot != slot;
}

/// The artist tag values a FLAC or Opus download writes for [credit], with
/// [mode] and [separator] applied in the writers' order.
List<String> artistTagPreviewValues(
  String credit,
  String mode,
  String separator,
) {
  final value = formatMetadataTagValue(
    artistTagValueForMode(credit, mode),
    separator,
  );
  // A custom separator writes one joined value in every mode.
  if (shouldSplitVorbisArtistTags(mode) &&
      MetadataSeparators.validSeparator(separator).isEmpty) {
    return splitArtistTagValues(value);
  }
  return [value];
}

/// The Artist tag of a song by two artists, as the download writes it:
/// one joined value, one value per artist, or the first artist alone.
class ArtistTagPreview extends StatefulWidget {
  const ArtistTagPreview({
    super.key,
    required this.first,
    required this.second,
    required this.values,
  });

  final String first;
  final String second;

  /// The written values, from [artistTagPreviewValues].
  final List<String> values;

  /// The drawing's height: one line of tags.
  static const height = 56.0;

  @override
  State<ArtistTagPreview> createState() => _ArtistTagPreviewState();
}

class _ArtistTagPreviewState extends State<ArtistTagPreview> {
  // The text between the names while joined, kept as the values part.
  String _joiner = ', ';

  @override
  Widget build(BuildContext context) {
    final first = widget.first, second = widget.second;
    final values = widget.values;
    double joined = 0, both = 1;
    var known = true;
    if (values.length == 2 && values[0] == first && values[1] == second) {
      joined = 0;
    } else if (values.length == 1 && values[0] == first) {
      both = 0;
    } else if (values.length == 1 &&
        values[0].startsWith(first) &&
        values[0].endsWith(second) &&
        values[0].length > first.length + second.length) {
      joined = 1;
      _joiner = values[0].substring(
        first.length,
        values[0].length - second.length,
      );
    } else {
      known = false;
    }
    final tokens = context.tokens;
    if (!known) {
      return _FitPreview(
        child: Wrap(
          alignment: WrapAlignment.center,
          spacing: tokens.gapSm,
          children: [
            for (final value in values) _PreviewTag(title: value, lit: 1),
          ],
        ),
      );
    }
    return SettingsPreviewMotion<Offset>(
      value: Offset(joined, both),
      lerp: (a, b, t) => Offset.lerp(a, b, t)!,
      builder: (context, values) =>
          _FitPreview(child: Center(child: _artistLine(context, values))),
    );
  }

  Widget _artistLine(BuildContext context, Offset values) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tokens = context.tokens;
    final joined = values.dx.clamp(0.0, 1.0);
    final both = values.dy.clamp(0.0, 1.0);
    final radius = Radius.circular(tokens.radiusThumb + 2);
    final inner = Radius.circular((tokens.radiusThumb + 2) * (1 - joined));
    final style = theme.textTheme.labelLarge?.copyWith(
      color: colorScheme.onSurface,
    );
    final padding = EdgeInsets.symmetric(
      horizontal: tokens.gapMd,
      vertical: tokens.gapSm,
    );
    Widget piece(String text, BorderRadius corners, EdgeInsets inset) =>
        Container(
          padding: inset,
          decoration: BoxDecoration(
            color: colorScheme.primaryContainer,
            borderRadius: corners,
          ),
          child: Text(text, maxLines: 1, style: style),
        );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        piece(
          widget.first,
          BorderRadius.horizontal(
            left: radius,
            right: both > 0 ? inner : radius,
          ),
          padding.copyWith(right: _lerp(tokens.gapMd, 0, joined * both)),
        ),
        if (both > 0) ...[
          _grow(
            joined,
            piece(
              _joiner,
              BorderRadius.zero,
              padding.copyWith(left: 0, right: 0),
            ),
          ),
          SizedBox(width: tokens.gapSm * (1 - joined)),
          _grow(
            both,
            Opacity(
              opacity: both,
              child: piece(
                widget.second,
                BorderRadius.horizontal(left: inner, right: radius),
                padding.copyWith(left: _lerp(tokens.gapMd, 0, joined)),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
