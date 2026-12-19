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

List<double> _lerpList(List<double> a, List<double> b, double t) => [
  for (var i = 0; i < b.length; i++) _lerp(i < a.length ? a[i] : 0, b[i], t),
];

/// Shrinks [child] laid out at the full width when it is taller than the
/// preview, as a large text size can make it.
class _FitPreview extends StatelessWidget {
  const _FitPreview({required this.child, this.alignment = Alignment.center});

  final Widget child;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => FittedBox(
      fit: BoxFit.scaleDown,
      alignment: alignment,
      child: SizedBox(width: constraints.maxWidth, child: child),
    ),
  );
}

/// A small named tag drawn in a preview, such as a file format or a service.
class _PreviewTag extends StatelessWidget {
  const _PreviewTag({
    required this.title,
    this.detail,
    this.lit = 0,
    this.maxWidth,
  });

  final String title;
  final String? detail;

  /// 1 fills the tag with the accent container, 0 leaves it neutral.
  final double lit;
  final double? maxWidth;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tokens = context.tokens;
    final detail = this.detail;
    return Container(
      constraints: BoxConstraints(maxWidth: maxWidth ?? double.infinity),
      padding: EdgeInsets.symmetric(
        horizontal: tokens.gapMd,
        vertical: detail == null ? tokens.gapSm - 2 : tokens.gapSm,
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

/// One choice of download quality: its own name and what it means in
/// numbers, both as the app labels it.
typedef DownloadQualityTier = ({String label, String detail});

@immutable
class _QualityValues {
  const _QualityValues(this.ask, this.chosen);

  final double ask;
  final double chosen;

  static _QualityValues lerp(_QualityValues a, _QualityValues b, double t) =>
      _QualityValues(_lerp(a.ask, b.ask, t), _lerp(a.chosen, b.chosen, t));
}

/// The quality tiers as rising steps with the chosen one lit and named; while
/// every download asks, they become the rows of a small rising sheet.
class DownloadQualityPreview extends StatelessWidget {
  const DownloadQualityPreview({
    super.key,
    required this.tiers,
    required this.chosen,
    required this.ask,
  });

  final List<DownloadQualityTier> tiers;

  /// The index of the tier in use, or -1 for none.
  final int chosen;
  final bool ask;

  @override
  Widget build(BuildContext context) {
    if (tiers.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final picked = chosen >= 0 && chosen < tiers.length ? tiers[chosen] : null;
    return LayoutBuilder(
      builder: (context, constraints) {
        final steps = _stepsWidth(tiers.length, constraints.maxWidth);
        return SettingsPreviewMotion<_QualityValues>(
          value: _QualityValues(ask ? 1 : 0, chosen.toDouble()),
          lerp: _QualityValues.lerp,
          builder: (context, values) => Stack(
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _QualityPainter(
                    count: tiers.length,
                    labels: [for (final tier in tiers) tier.label],
                    label:
                        theme.textTheme.labelMedium?.copyWith(
                          color: colorScheme.onSurface,
                        ) ??
                        TextStyle(color: colorScheme.onSurface),
                    ask: values.ask,
                    chosen: values.chosen,
                    stepsWidth: steps,
                    step: colorScheme.onSurfaceVariant.withValues(alpha: 0.3),
                    lit: colorScheme.primary,
                    sheet: colorScheme.surfaceContainerHighest,
                    line: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              if (picked != null && values.ask < 0.25)
                Positioned(
                  left: steps + context.tokens.gapXl,
                  right: 0,
                  top: 0,
                  bottom: 0,
                  child: Opacity(
                    opacity: (1 - values.ask * 4).clamp(0.0, 1.0),
                    child: _FitPreview(
                      alignment: Alignment.centerLeft,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            picked.label,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: colorScheme.onSurface,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (picked.detail.isNotEmpty)
                            Text(
                              picked.detail,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  static double _stepsWidth(int count, double width) {
    final natural = count * 22.0 + (count - 1) * 8.0;
    return math.min(natural, width * 0.45);
  }
}

class _QualityPainter extends CustomPainter {
  _QualityPainter({
    required this.count,
    required this.labels,
    required this.label,
    required this.ask,
    required this.chosen,
    required this.stepsWidth,
    required this.step,
    required this.lit,
    required this.sheet,
    required this.line,
  });

  final int count;

  /// The tiers' names, as the sheet's rows show them.
  final List<String> labels;
  final TextStyle label;
  final double ask;
  final double chosen;
  final double stepsWidth;
  final Color step;
  final Color lit;
  final Color sheet;
  final Color line;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    // The list the sheet rises over: a few song rows.
    if (ask > 0) {
      final rowPaint = Paint()..color = line.withValues(alpha: 0.16 * ask);
      for (var i = 0; i < 3; i++) {
        final y = 4 + i * (h / 3);
        canvas.drawRRect(
          RRect.fromLTRBR(0, y, 16, y + 16, const Radius.circular(4)),
          rowPaint,
        );
        canvas.drawRRect(
          RRect.fromLTRBR(
            24,
            y + 5,
            w * 0.42,
            y + 11,
            const Radius.circular(3),
          ),
          rowPaint,
        );
      }
    }
    final sheetWidth = math.min(w * 0.62, 220.0);
    final sheetLeft = (w - sheetWidth) / 2;
    final sheetTop = h * (1 - ask);
    if (ask > 0) {
      canvas.drawRRect(
        RRect.fromLTRBAndCorners(
          sheetLeft,
          sheetTop,
          sheetLeft + sheetWidth,
          h + 14,
          topLeft: const Radius.circular(14),
          topRight: const Radius.circular(14),
        ),
        Paint()..color = sheet,
      );
      canvas.drawRRect(
        RRect.fromLTRBR(
          w / 2 - 12,
          sheetTop + 6,
          w / 2 + 12,
          sheetTop + 9,
          const Radius.circular(2),
        ),
        Paint()..color = line.withValues(alpha: 0.4),
      );
    }
    final barWidth = (stepsWidth - (count - 1) * 8) / count;
    final rowTop = 18.0;
    final rowHeight = math.min(18.0, (h - rowTop - 4) / count);
    for (var i = 0; i < count; i++) {
      final stepHeight = h * (0.3 + 0.7 * (i + 1) / count);
      final stepRect = Rect.fromLTWH(
        i * (barWidth + 8),
        h - stepHeight,
        barWidth,
        stepHeight,
      );
      final rowY = sheetTop + rowTop + i * rowHeight + rowHeight / 2;
      final rowRect = Rect.fromLTWH(
        sheetLeft + 16,
        rowY - 3,
        (sheetWidth - 52) * (0.5 + 0.12 * (i % 3)),
        6,
      );
      final rect = Rect.lerp(stepRect, rowRect, ask)!;
      final light = (1 - (i - chosen).abs()).clamp(0.0, 1.0) * (1 - ask);
      // Each step lands as a row of the sheet and turns into its name.
      final named = ((ask - 0.5) * 2).clamp(0.0, 1.0);
      final color = Color.lerp(
        Color.lerp(step, line.withValues(alpha: 0.55), ask),
        lit,
        light,
      )!;
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(_lerp(6, 3, ask))),
        Paint()..color = color.withValues(alpha: color.a * (1 - named)),
      );
      if (named > 0 && i < labels.length) {
        final painter = TextPainter(
          text: TextSpan(
            text: labels[i],
            style: label.copyWith(
              fontSize: math.min(label.fontSize ?? 12, rowHeight * 0.68),
              color: label.color?.withValues(alpha: named),
            ),
          ),
          maxLines: 1,
          ellipsis: '…',
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: math.max(0, sheetWidth - 52));
        painter.paint(
          canvas,
          Offset(sheetLeft + 16, rowY - painter.height / 2),
        );
        painter.dispose();
      }
      if (ask > 0) {
        canvas.drawCircle(
          Offset(sheetLeft + sheetWidth - 18, rowY),
          4.5,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = line.withValues(alpha: 0.55 * ask),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_QualityPainter old) =>
      old.count != count ||
      !listEquals(old.labels, labels) ||
      old.label != label ||
      old.ask != ask ||
      old.chosen != chosen ||
      old.stepsWidth != stepsWidth ||
      old.step != step ||
      old.lit != lit ||
      old.sheet != sheet ||
      old.line != line;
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

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SettingsPreviewMotion<double>(
      value: on ? 1 : 0,
      lerp: _lerp,
      builder: (context, t) => LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          const arrow = 40.0;
          final tag = math.min((width - arrow) / 2, 168.0);
          final shown = t.clamp(0.0, 1.0);
          // Both tags hug the arrow between them; alone, the file is centered.
          Widget at(double left, Alignment side, Widget child) => Positioned(
            left: left,
            width: tag,
            top: 0,
            bottom: 0,
            child: Align(
              alignment: Alignment.lerp(Alignment.center, side, shown)!,
              // Large text or a long detail shrinks the tag, never cuts it.
              child: FittedBox(fit: BoxFit.scaleDown, child: child),
            ),
          );
          final middle = (width - tag) / 2;
          final arrowLeft = (width - arrow) / 2;
          return Stack(
            clipBehavior: Clip.none,
            children: [
              at(
                _lerp(middle, math.max(0, arrowLeft - tag), t),
                Alignment.centerRight,
                _PreviewTag(title: source.format, detail: source.detail),
              ),
              Positioned(
                left: arrowLeft,
                width: arrow,
                top: 0,
                bottom: 0,
                child: Opacity(
                  opacity: shown,
                  child: Center(
                    child: AppIcon(
                      Icons.arrow_forward_rounded,
                      size: 20,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
              at(
                _lerp(middle, arrowLeft + arrow, t),
                Alignment.centerLeft,
                // It shows once it has slid out from behind the original.
                Opacity(
                  opacity: ((shown - 0.35) / 0.65).clamp(0.0, 1.0),
                  child: _PreviewTag(
                    title: target.format,
                    detail: target.detail,
                    lit: 1,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Three songs in the download list, as many of them moving at once as
/// downloads may run together; the rest wait their turn.
class ConcurrentDownloadsPreview extends StatelessWidget {
  const ConcurrentDownloadsPreview({super.key, required this.count});

  final int count;

  static const rows = 3;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SettingsPreviewMotion<List<double>>(
      value: [for (var i = 0; i < rows; i++) i < count ? 1.0 : 0.0],
      lerp: _lerpList,
      builder: (context, running) => CustomPaint(
        size: Size.infinite,
        painter: _DownloadRowsPainter(
          running: running,
          cover: colorScheme.onSurfaceVariant.withValues(alpha: 0.35),
          title: colorScheme.onSurface.withValues(alpha: 0.7),
          track: colorScheme.surfaceContainerHighest,
          fill: colorScheme.primary,
        ),
      ),
    );
  }
}

class _DownloadRowsPainter extends CustomPainter {
  _DownloadRowsPainter({
    required this.running,
    required this.cover,
    required this.title,
    required this.track,
    required this.fill,
  });

  /// Per row, 1 while it downloads and 0 while it waits.
  final List<double> running;
  final Color cover;
  final Color title;
  final Color track;
  final Color fill;

  // Where each running download has got to.
  static const _progress = [0.72, 0.46, 0.22];

  @override
  void paint(Canvas canvas, Size size) {
    final rowHeight = size.height / running.length;
    final side = math.min(18.0, rowHeight - 6);
    for (final (index, run) in running.indexed) {
      final top = index * rowHeight + (rowHeight - side) / 2;
      final emphasis = 0.45 + 0.55 * run.clamp(0.0, 1.0);
      canvas.drawRRect(
        RRect.fromLTRBR(0, top, side, top + side, const Radius.circular(4)),
        Paint()..color = cover.withValues(alpha: cover.a * emphasis),
      );
      final left = side + 12;
      final titleWidth = size.width * (0.34 - 0.06 * index);
      canvas.drawRRect(
        RRect.fromLTRBR(
          left,
          top + 2,
          left + titleWidth,
          top + 7,
          const Radius.circular(2.5),
        ),
        Paint()..color = title.withValues(alpha: title.a * emphasis),
      );
      final barTop = top + side - 5;
      final barRight = size.width;
      canvas.drawRRect(
        RRect.fromLTRBR(
          left,
          barTop,
          barRight,
          barTop + 4,
          const Radius.circular(2),
        ),
        Paint()..color = track,
      );
      final progress = _progress[index % _progress.length] * run;
      if (progress > 0) {
        canvas.drawRRect(
          RRect.fromLTRBR(
            left,
            barTop,
            left + (barRight - left) * progress,
            barTop + 4,
            const Radius.circular(2),
          ),
          Paint()..color = fill,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_DownloadRowsPainter old) =>
      !listEquals(old.running, running) ||
      old.cover != cover ||
      old.title != title ||
      old.track != track ||
      old.fill != fill;
}

/// A download over Wi-Fi and one over mobile data; the second pauses while
/// downloads keep to Wi-Fi.
class DownloadNetworkPreview extends StatelessWidget {
  const DownloadNetworkPreview({super.key, required this.wifiOnly});

  final bool wifiOnly;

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
      final center = row * rowHeight + rowHeight / 2;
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
      final right = size.width - 16;
      canvas.drawRRect(
        RRect.fromLTRBR(
          left,
          center - 3,
          right,
          center + 3,
          const Radius.circular(3),
        ),
        Paint()..color = track,
      );
      final progress = mobile ? 0.48 : 0.64;
      canvas.drawRRect(
        RRect.fromLTRBR(
          left,
          center - 3,
          left + (right - left) * progress,
          center + 3,
          const Radius.circular(3),
        ),
        Paint()
          ..color = Color.lerp(fill, glyph.withValues(alpha: 0.4), stopped)!,
      );
      if (stopped > 0) {
        // The pause mark at the far end of the stopped download.
        final pause = Paint()
          ..color = glyph.withValues(alpha: stopped)
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 2.4;
        final x = size.width - 6;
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
    for (var i = 0; i < count; i++) {
      final x = i * (width + gap);
      final position = (i + 0.5) / count;
      final double height;
      if (position < _cutoff) {
        // A falling slope with some ripple, like music's spectrum.
        final slope = 1 - 0.55 * position / _cutoff;
        final ripple = 0.82 + 0.18 * math.sin(i * 1.7);
        height = size.height * 0.92 * slope * ripple;
      } else {
        height = 2;
      }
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

/// The services a download tries, in order: the chosen one, then each
/// allowed fallback. Without [on] only the first is tried.
class FallbackOrderPreview extends StatelessWidget {
  const FallbackOrderPreview({
    super.key,
    required this.names,
    required this.on,
  });

  /// Display names as the services report them, the chosen one first.
  final List<String> names;
  final bool on;

  static const _shown = 4;

  @override
  Widget build(BuildContext context) {
    if (names.isEmpty) return const SizedBox.shrink();
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = context.tokens;
    final visible = names.take(_shown).toList();
    final more = names.length - visible.length;
    return SettingsPreviewMotion<double>(
      value: on ? 1 : 0,
      lerp: _lerp,
      builder: (context, t) {
        final tried = 0.28 + 0.72 * t.clamp(0.0, 1.0);
        Widget arrow() => Opacity(
          opacity: tried,
          child: AppIcon(
            Icons.arrow_forward_rounded,
            size: 16,
            color: colorScheme.onSurfaceVariant,
          ),
        );
        return _FitPreview(
          alignment: Alignment.centerLeft,
          child: Wrap(
            spacing: tokens.gapSm - 2,
            runSpacing: tokens.gapSm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final (index, name) in visible.indexed) ...[
                if (index > 0) arrow(),
                Opacity(
                  opacity: index == 0 ? 1 : tried,
                  child: _PreviewTag(
                    title: name,
                    lit: index == 0 ? 1 : 0,
                    maxWidth: 156,
                  ),
                ),
              ],
              if (more > 0) ...[
                arrow(),
                Opacity(
                  opacity: tried,
                  child: _PreviewTag(title: '+$more'),
                ),
              ],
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
  final List<double> tags;

  static _TagCardValues lerp(_TagCardValues a, _TagCardValues b, double t) =>
      _TagCardValues(
        _lerp(a.embed, b.embed, t),
        _lerp(a.cover, b.cover, t),
        _lerpList(a.tags, b.tags, t),
      );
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tokens = context.tokens;
    return SettingsPreviewMotion<_TagCardValues>(
      value: _TagCardValues(embed ? 1 : 0, embeddedCoverShare(coverDimension), [
        for (final tag in tags) tag.on ? 1.0 : 0.0,
      ]),
      lerp: _TagCardValues.lerp,
      builder: (context, values) {
        final filled = values.embed.clamp(0.0, 1.0);
        const slot = 64.0;
        Widget line(double share, double height, Color color) =>
            FractionallySizedBox(
              alignment: Alignment.centerLeft,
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
        return _FitPreview(
          alignment: Alignment.centerLeft,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 88,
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
              SizedBox(width: tokens.gapSm),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(height: tokens.gapXs),
                    line(
                      0.72,
                      8,
                      colorScheme.onSurface.withValues(alpha: 0.75),
                    ),
                    SizedBox(height: tokens.gapSm - 2),
                    line(
                      0.5,
                      6,
                      colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                    ),
                    SizedBox(height: tokens.gapSm - 2),
                    line(
                      0.36,
                      6,
                      colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
                    ),
                    SizedBox(height: tokens.gapMd),
                    Opacity(
                      opacity: filled,
                      child: Wrap(
                        spacing: tokens.gapXs,
                        runSpacing: tokens.gapXs,
                        children: [
                          for (final (index, tag) in tags.indexed)
                            _TagPill(
                              key: ValueKey(tag.key),
                              label: tag.label,
                              on: values.tags[index],
                            ),
                        ],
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
    Widget grow(double factor, Widget child) => ClipRect(
      child: Align(
        alignment: Alignment.centerLeft,
        widthFactor: factor,
        child: child,
      ),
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
          grow(
            joined,
            piece(
              _joiner,
              BorderRadius.zero,
              padding.copyWith(left: 0, right: 0),
            ),
          ),
          SizedBox(width: tokens.gapSm * (1 - joined)),
          grow(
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
