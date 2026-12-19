import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart'
    show DesktopScopeCapsule;
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/settings_group.dart'
    show SettingsGroupOnSheet, materialPhoneLayout, settingsRowsConnected;

/// A single tonal selection inside a sheet, without a second glass layer.
///
/// On a Material phone the chip gives under a press and its fill and label
/// ease to the new selection.
class AppChoiceChip extends StatelessWidget {
  const AppChoiceChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
    this.singleChoice = false,
    this.icon,
    this.count,
    this.leading,
    this.recommended = false,
  });

  final Widget label;
  final bool selected;
  final ValueChanged<bool>? onSelected;
  final bool singleChoice;
  final Widget? icon;
  final int? count;

  /// Drawn before the label in place of [icon] and not tinted: a service's
  /// picture (about 18 dp) or a status dot ([AppChoiceChipDot]).
  final Widget? leading;

  /// Marks the choice the app suggests with a small star after the label;
  /// screen readers hear it too.
  final bool recommended;

  static const _still = AppMotionSpec(Duration.zero, Curves.linear);

  /// The star of a [recommended] chip, in the size and colour around it.
  Widget _star(BuildContext context, {double? size, Color? color}) => Tooltip(
    message: context.l10n.choiceRecommended,
    excludeFromSemantics: true,
    child: AppIcon(Icons.star_rounded, size: size, color: color),
  );

  /// A [recommended] chip is heard as one, with the mark as its hint.
  Widget _announced(BuildContext context, Widget chip) => recommended
      ? MergeSemantics(
          child: Semantics(hint: context.l10n.choiceRecommended, child: chip),
        )
      : chip;

  /// The theme of a phone chip [shown] of the way to chosen: the quiet fill
  /// and label ease into the inverse pill, and back.
  static M3EThemeData _phoneTheme(
    M3EThemeData m3e,
    ColorScheme colors, {
    required Color quiet,
    required bool selected,
    required double shown,
  }) {
    Color mix(Color rest, Color chosen) => shown <= 0
        ? rest
        : shown >= 1
        ? chosen
        : Color.lerp(rest, chosen, shown)!;
    final scheme = m3e.colorScheme;
    return m3e.copyWith(
      colorScheme: selected
          ? scheme.copyWith(
              secondaryContainer: mix(quiet, colors.onSurface),
              onSecondaryContainer: mix(
                colors.onSurfaceVariant,
                colors.surface,
              ),
              surfaceContainerLow: quiet,
              primary: colors.onSurfaceVariant,
            )
          : scheme.copyWith(
              secondaryContainer: colors.onSurface,
              onSecondaryContainer: colors.surface,
              surfaceContainerLow: mix(quiet, colors.onSurface),
              onSurfaceVariant: mix(scheme.onSurfaceVariant, colors.surface),
              primary: mix(colors.onSurfaceVariant, colors.surface),
            ),
      chipTheme: m3e.chipTheme.copyWith(
        cornerRadius: m3e.chipTheme.height / 2,
        elevatedElevation: 0,
      ),
    );
  }

  /// Straight on a phone sheet a quiet chip takes the step a group takes
  /// there, so it shows without a box; in a group it keeps the theme's fill.
  static Color? _sheetFill(BuildContext context) =>
      materialPhoneLayout(context) &&
          SettingsGroupOnSheet.of(context) &&
          !settingsRowsConnected(context)
      ? Theme.of(context).colorScheme.surfaceContainerHigh
      : null;

  @override
  Widget build(BuildContext context) {
    if (materialExpressiveEnabled(context) && label is Text) {
      final text = label as Text;
      final colors = Theme.of(context).colorScheme;
      final phone = materialPhoneLayout(context);
      final sheetFill = _sheetFill(context);
      final trailing = recommended
          ? Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: [if (count != null) Text('$count'), _star(context)],
            )
          : count == null
          ? null
          : Text('$count');
      return MaterialExpressiveScope(
        child: Builder(
          builder: (context) {
            final chip = M3EChip(
              label: text.data ?? text.textSpan?.toPlainText() ?? '',
              leading:
                  leading ?? (icon == null ? null : symbolIconWidget(icon!)),
              trailing: trailing,
              type: M3EChipType.filter,
              selected: selected,
              // On phones an unselected chip takes the elevated chip's
              // neutral fill in place of the outline.
              elevated: phone && !selected,
              onPressed: onSelected == null
                  ? null
                  : () => onSelected!(!selected),
            );
            if (!phone) return _announced(context, chip);
            // The theme's pill, as the reduced-motion chip draws it: inverse
            // when selected, else a quiet neutral fill; no outline or shadow.
            // A change of selection eases between the two on the effects
            // spring, and the chip gives under a press.
            final m3e = M3ETheme.of(context);
            final ease = AppMotion.effects(context, _still);
            return _announced(
              context,
              PhonePressGive(
                enabled: onSelected != null,
                child: TweenAnimationBuilder<double>(
                  tween: Tween(end: selected ? 1 : 0),
                  duration: ease.duration,
                  curve: ease.curve,
                  child: chip,
                  builder: (context, shown, chip) => M3ETheme(
                    data: _phoneTheme(
                      m3e,
                      colors,
                      quiet: sheetFill ?? colors.surfaceContainerLow,
                      selected: selected,
                      shown: shown,
                    ),
                    child: chip!,
                  ),
                ),
              ),
            );
          },
        ),
      );
    }
    if (!context.isMornye) {
      final icon =
          leading ?? (this.icon == null ? null : symbolIconWidget(this.icon!));
      final content = count == null && !recommended
          ? label
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                label,
                if (count != null) ...[
                  const SizedBox(width: 6),
                  Text('$count'),
                ],
                if (recommended) ...[
                  const SizedBox(width: 6),
                  _star(context, size: 16),
                ],
              ],
            );
      // The icon follows the label of the refreshed theme's inverse pill.
      final colors = Theme.of(context).colorScheme;
      final iconTheme = isDesktopPlatform
          ? null
          : IconThemeData(
              color: selected ? colors.surface : colors.onSurfaceVariant,
            );
      final sheetFill = _sheetFill(context);
      final themed = ChipTheme.of(context).color;
      final color = sheetFill == null
          ? null
          : WidgetStateProperty.resolveWith<Color?>(
              (states) =>
                  states.contains(WidgetState.selected) ||
                      states.contains(WidgetState.disabled)
                  ? themed?.resolve(states)
                  : sheetFill,
            );
      if (singleChoice) {
        return _announced(
          context,
          ChoiceChip(
            label: content,
            avatar: icon,
            iconTheme: iconTheme,
            color: color,
            selected: selected,
            onSelected: onSelected,
          ),
        );
      }
      return _announced(
        context,
        FilterChip(
          label: content,
          avatar: icon,
          iconTheme: iconTheme,
          color: color,
          selected: selected,
          onSelected: onSelected,
        ),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    if (isDesktopPlatform) {
      // A computer's scope capsule: small and gray, the chosen one darker.
      return _announced(
        context,
        Semantics(
          selected: selected,
          child: DesktopScopeCapsule(
            selected: selected,
            onPressed: onSelected == null ? null : () => onSelected!(!selected),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (leading != null) ...[leading!, const SizedBox(width: 5)],
                Flexible(child: label),
                if (count != null) ...[
                  const SizedBox(width: 5),
                  Text('$count'),
                ],
                if (recommended) ...[
                  const SizedBox(width: 5),
                  _star(context, size: 12),
                ],
              ],
            ),
          ),
        ),
      );
    }
    final foreground = onSelected == null
        ? scheme.onSurfaceVariant
        : selected
        ? scheme.primary
        : scheme.onSurface;
    return _announced(
      context,
      Semantics(
        selected: selected,
        child: CupertinoButton(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          borderRadius: BorderRadius.circular(24),
          color: selected
              ? scheme.primary.withValues(alpha: 0.12)
              : MornyeTheme.controlFill(context),
          disabledColor: MornyeTheme.controlFill(context, enabled: false),
          onPressed: onSelected == null ? null : () => onSelected!(!selected),
          child: DefaultTextStyle(
            style: Theme.of(context).textTheme.bodyMedium!.copyWith(
              color: foreground,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (leading != null) ...[
                  leading!,
                  const SizedBox(width: 8),
                ] else if (icon != null) ...[
                  icon!,
                  const SizedBox(width: 8),
                ],
                if (selected) ...[
                  Icon(CupertinoIcons.check_mark, size: 18, color: foreground),
                  const SizedBox(width: 8),
                ],
                Flexible(child: label),
                if (count != null) ...[
                  const SizedBox(width: 6),
                  Text('$count'),
                ],
                if (recommended) ...[
                  const SizedBox(width: 6),
                  _star(context, size: 12, color: foreground),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A small round status mark for [AppChoiceChip.leading], such as whether a
/// service answers; the caller names the state in [tooltip].
class AppChoiceChipDot extends StatelessWidget {
  const AppChoiceChipDot({super.key, required this.color, this.tooltip});

  final Color color;

  /// What the dot means, shown on a long press and read by screen readers.
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final dot = SizedBox.square(
      dimension: 8,
      child: DecoratedBox(
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
    );
    final message = tooltip;
    return message == null ? dot : Tooltip(message: message, child: dot);
  }
}
