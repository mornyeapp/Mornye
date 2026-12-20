import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/settings_form.dart' show MornyeSettingsForm;
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;
import 'package:mornye/widgets/slider_hold.dart';

/// The title row above a settings slider, with the slider's current value.
///
/// Material shows the value with its unit in a tonal pill at the trailing
/// end, so it reads without touching the slider. Mornye shows it as iOS
/// detail text in the secondary label color.
class SliderValueHeader extends StatelessWidget {
  const SliderValueHeader({
    super.key,
    required this.title,
    required this.value,
    this.subtitle,
    this.leading,
    this.trailing,
    this.enabled = true,
  });

  final String title;

  /// The formatted value with its unit, such as `45 s` or `+1.5 dB`.
  final String value;

  final String? subtitle;

  /// A glyph before the title, like the settings rows around it.
  final Widget? leading;

  /// A control after the value, such as a reset button.
  final Widget? trailing;

  /// False while the slider is disabled, which dims the row with it.
  final bool enabled;

  static const _tabular = [FontFeature.tabularFigures()];

  /// The width of the longest word of [text], which it keeps on one line.
  static double _longestWord(
    BuildContext context,
    String text,
    TextStyle? style,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final width = painter.minIntrinsicWidth;
    painter.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tokens = context.tokens;
    final disabled = colors.onSurface.withValues(alpha: 0.38);
    final titleStyle = enabled
        ? theme.textTheme.bodyLarge
        : theme.textTheme.bodyLarge?.copyWith(color: disabled);
    // The pill fills with the primary colour while its slider is held.
    Widget pill(double held) => DecoratedBox(
      decoration: ShapeDecoration(
        color: !enabled
            ? colors.onSurface.withValues(alpha: 0.12)
            : held == 0
            ? colors.secondaryContainer
            : Color.lerp(colors.secondaryContainer, colors.primary, held),
        shape: const StadiumBorder(),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: tokens.gapMd,
          vertical: tokens.gapXs,
        ),
        child: Text(
          value,
          style: theme.textTheme.labelLarge?.copyWith(
            color: !enabled
                ? disabled
                : held == 0
                ? colors.onSecondaryContainer
                // The digits cross over mid-way, so they stay legible while
                // the fill passes through the middle tones.
                : Color.lerp(
                    colors.onSecondaryContainer,
                    colors.onPrimary,
                    ((held - 0.4) / 0.2).clamp(0.0, 1.0),
                  ),
            fontFeatures: _tabular,
          ),
        ),
      ),
    );
    final hold = enabled && materialRefreshedLayout(context)
        ? SliderHoldScope.of(context)
        : null;
    final shown = context.isMornye
        ? Text(
            value,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: enabled ? colors.onSurfaceVariant : disabled,
              fontFeatures: _tabular,
            ),
          )
        : hold == null
        ? pill(0)
        : ValueListenableBuilder<bool>(
            valueListenable: hold,
            builder: (context, held, _) => HeldEmphasis(
              held: held,
              alignment: AlignmentDirectional.centerEnd,
              builder: (context, t) => pill(t),
            ),
          );
    return Row(
      children: [
        if (leading != null) ...[leading!, SizedBox(width: tokens.rowIconGap)],
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) => Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: titleStyle),
                      if (subtitle != null)
                        Text(
                          subtitle!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                            fontFeatures: _tabular,
                          ),
                        ),
                    ],
                  ),
                ),
                SizedBox(width: tokens.gapSm),
                // A long value wraps rather than squeeze the title's words.
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: math.max(
                      0,
                      constraints.maxWidth -
                          tokens.gapSm -
                          _longestWord(context, title, titleStyle),
                    ),
                  ),
                  child: shown,
                ),
              ],
            ),
          ),
        ),
        if (trailing != null) ...[
          SizedBox(width: tokens.gapXs),
          if (MornyeSettingsForm.of(context))
            // The form's buttons are 22 pt, not phone touch targets.
            IconButtonTheme(
              data: IconButtonThemeData(
                style: IconButton.styleFrom(
                  fixedSize: const Size.square(22),
                  minimumSize: const Size.square(22),
                  padding: EdgeInsets.zero,
                  iconSize: 15,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ).merge(IconButtonTheme.of(context).style),
              ),
              child: trailing!,
            )
          else
            trailing!,
        ],
      ],
    );
  }
}
