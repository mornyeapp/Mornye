import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/material_motion.dart';

class AudioQualityBadge extends StatelessWidget {
  final String label;
  final ColorScheme colorScheme;

  const AudioQualityBadge({
    super.key,
    required this.label,
    required this.colorScheme,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: colorScheme.primaryContainer,
        borderRadius: context.tokens.borderRadiusBadge,
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: context.tokens.badgeFontSize,
          fontWeight: FontWeight.w600,
          color: colorScheme.onPrimaryContainer,
          height: 1.3,
        ),
      ),
    );
  }
}

class ExplicitBadge extends StatelessWidget {
  final ColorScheme colorScheme;

  const ExplicitBadge({super.key, required this.colorScheme});

  @override
  Widget build(BuildContext context) {
    final label = context.l10n.metadataExplicitValue;
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        label: label,
        child: ExcludeSemantics(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colorScheme.onSurfaceVariant.withValues(alpha: 0.85),
                borderRadius: context.tokens.borderRadiusBadge,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: Text(
                    'E',
                    style: TextStyle(
                      fontSize: context.tokens.badgeFontSize,
                      fontWeight: FontWeight.w700,
                      color: colorScheme.surface,
                      height: 1.0,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The reference app's explicit mark in its grids and shelves: a square as
/// tall as the title's capitals, in the details' tone, with the E cut out.
class ExplicitCutMark extends StatelessWidget {
  const ExplicitCutMark({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Tooltip(
      message: context.l10n.metadataExplicitValue,
      excludeFromSemantics: true,
      child: CustomPaint(
        size: Size.square(size),
        painter: _ExplicitCutMarkPainter(
          color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
          family: theme.textTheme.bodyMedium?.fontFamily,
        ),
      ),
    );
  }
}

class _ExplicitCutMarkPainter extends CustomPainter {
  const _ExplicitCutMarkPainter({required this.color, required this.family});

  final Color color;
  final String? family;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = Offset.zero & size;
    canvas.saveLayer(bounds, Paint());
    canvas.drawRRect(
      RRect.fromRectAndRadius(bounds, const Radius.circular(1.5)),
      Paint()..color = color,
    );
    // Measured: a 6pt E in a 7.8pt square, a little larger in larger ones.
    final letter = TextPainter(
      text: TextSpan(
        text: 'E',
        style: TextStyle(
          fontFamily: family,
          fontSize: 6 + (size.height - 7.8) * 0.3,
          height: 1,
          fontWeight: FontWeight.w600,
          foreground: Paint()..blendMode = BlendMode.dstOut,
        ),
      ),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.noScaling,
    )..layout();
    letter.paint(
      canvas,
      Offset(
        (size.width - letter.width) / 2,
        (size.height - letter.height) / 2,
      ),
    );
    letter.dispose();
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ExplicitCutMarkPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.family != family;
}

/// A one-line title ending with [ExplicitCutMark] on its baseline; a long
/// title is cut short before the mark, so the mark stays.
class ExplicitMarkedTitle extends StatelessWidget {
  const ExplicitMarkedTitle({
    super.key,
    required this.title,
    required this.explicit,
    required this.style,
  });

  final String title;
  final bool explicit;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      // A cut title ends at its ellipsis, so the mark follows it closely.
      textWidthBasis: explicit
          ? TextWidthBasis.longestLine
          : TextWidthBasis.parent,
      style: style,
    );
    if (!explicit) return text;
    // The square is the capitals' height; the gap scales with it.
    final size = (style?.fontSize ?? 13) * 0.71;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Flexible(child: text),
        // The zero-width space gives this line the title's font metrics.
        Text.rich(
          TextSpan(
            text: '​',
            children: [
              WidgetSpan(
                alignment: PlaceholderAlignment.baseline,
                baseline: TextBaseline.alphabetic,
                child: Padding(
                  padding: EdgeInsetsDirectional.only(start: size * 0.58),
                  child: ExplicitCutMark(size: size),
                ),
              ),
            ],
          ),
          style: style,
        ),
      ],
    );
  }
}

class ExplicitTrackTitle extends StatelessWidget {
  final String title;
  final bool explicit;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow overflow;
  final ColorScheme? colorScheme;

  /// Drawn instead of the phone badge, [badgeGap] after the title and
  /// centered on its line.
  final Widget? badge;
  final double badgeGap;

  /// Whether a badge that comes now grows in beside the words, which stay.
  final bool badgeGrows;

  const ExplicitTrackTitle({
    super.key,
    required this.title,
    required this.explicit,
    this.style,
    this.textAlign,
    this.maxLines,
    this.overflow = TextOverflow.clip,
    this.colorScheme,
    this.badge,
    this.badgeGap = 4,
    this.badgeGrows = false,
  });

  @override
  Widget build(BuildContext context) {
    final badge = this.badge;
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: title),
          if (explicit && badge != null)
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: _TitleBadge(
                grows: badgeGrows,
                child: Padding(
                  padding: EdgeInsetsDirectional.only(start: badgeGap),
                  child: badge,
                ),
              ),
            )
          else if (explicit)
            WidgetSpan(
              alignment: PlaceholderAlignment.baseline,
              baseline: TextBaseline.alphabetic,
              child: Transform.translate(
                offset: const Offset(0, -2),
                child: _TitleBadge(
                  grows: badgeGrows,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(start: 6),
                    child: ExplicitBadge(
                      colorScheme: colorScheme ?? Theme.of(context).colorScheme,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      style: style,
      textAlign: textAlign,
      maxLines: maxLines,
      overflow: overflow,
    );
  }
}

/// Makes its own room at the end of the title while it [grows].
class _TitleBadge extends StatelessWidget {
  const _TitleBadge({required this.grows, required this.child});

  final bool grows;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!grows) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: MaterialMotionScope.allows(context, MaterialMotionTier.mid)
          ? MotionPace.duration(const Duration(milliseconds: 360))
          : Duration.zero,
      curve: Curves.easeOutCubic,
      child: child,
      builder: (context, shown, child) => Align(
        alignment: AlignmentDirectional.centerStart,
        widthFactor: shown,
        heightFactor: 1,
        child: Opacity(
          opacity: shown,
          child: Transform.scale(scale: 0.4 + 0.6 * shown, child: child),
        ),
      ),
    );
  }
}

class DolbyAtmosBadge extends StatelessWidget {
  final ColorScheme colorScheme;

  const DolbyAtmosBadge({super.key, required this.colorScheme});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
      // Sits beside the quality badge, which keeps the only accent role.
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest,
        borderRadius: context.tokens.borderRadiusBadge,
      ),
      child: DolbyAtmosLogo(color: colorScheme.onSurfaceVariant),
    );
  }
}

class DolbyAtmosLogo extends StatelessWidget {
  const DolbyAtmosLogo({
    super.key,
    required this.color,
    this.size = const Size(14, 10),
  });

  final Color color;
  final Size size;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Dolby Atmos',
    child: CustomPaint(
      size: size,
      painter: DolbyLogoPainter(color: color),
    ),
  );
}

class DolbyLogoPainter extends CustomPainter {
  final Color color;

  DolbyLogoPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    final h = size.height;
    final w = size.width;
    final cy = h / 2;

    final leftPath = Path()
      ..moveTo(w * 0.08, 0)
      ..lineTo(w * 0.08, h)
      ..lineTo(w * 0.20, h)
      ..arcToPoint(
        Offset(w * 0.20, 0),
        radius: Radius.elliptical(w * 0.25, cy),
        clockwise: false,
      )
      ..close();
    canvas.drawPath(leftPath, paint);

    final rightPath = Path()
      ..moveTo(w * 0.92, 0)
      ..lineTo(w * 0.92, h)
      ..lineTo(w * 0.80, h)
      ..arcToPoint(
        Offset(w * 0.80, 0),
        radius: Radius.elliptical(w * 0.25, cy),
        clockwise: true,
      )
      ..close();
    canvas.drawPath(rightPath, paint);
  }

  @override
  bool shouldRepaint(DolbyLogoPainter oldDelegate) =>
      color != oldDelegate.color;
}

/// Keeps artist text and optional track badges responsive on narrow rows.
///
/// A [Row] with a flexible artist still overflows when the badges themselves
/// need more room than remains. [Wrap] moves whole badges to another run while
/// keeping the artist constrained and ellipsized when it alone is too long.
class TrackMetadataBadgesLine extends StatelessWidget {
  const TrackMetadataBadgesLine({
    super.key,
    required this.primary,
    this.badges = const [],
  });

  final Widget primary;
  final List<Widget> badges;

  @override
  Widget build(BuildContext context) {
    if (badges.isEmpty) return primary;

    return LayoutBuilder(
      builder: (context, constraints) => Wrap(
        spacing: 6,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: constraints.maxWidth),
            child: primary,
          ),
          ...badges,
        ],
      ),
    );
  }
}

/// Returns the quality-related badge widgets for a track. Spacing and wrapping
/// belong to [TrackMetadataBadgesLine] so the group stays responsive.
List<Widget> buildQualityBadges({
  required String? audioQuality,
  required String? audioModes,
  required ColorScheme colorScheme,
  bool explicit = false,
}) {
  final badges = <Widget>[];
  if (explicit) {
    badges.add(ExplicitBadge(colorScheme: colorScheme));
  }
  if (audioQuality != null && audioQuality.isNotEmpty) {
    badges.add(
      AudioQualityBadge(label: audioQuality, colorScheme: colorScheme),
    );
  }
  if (audioModes != null && audioModes.contains('DOLBY_ATMOS')) {
    badges.add(DolbyAtmosBadge(colorScheme: colorScheme));
  }
  return badges;
}
