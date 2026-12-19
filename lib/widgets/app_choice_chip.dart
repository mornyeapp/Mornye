import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart'
    show DesktopScopeCapsule;
import 'package:mornye/widgets/settings_group.dart'
    show SettingsGroupOnSheet, materialPhoneLayout, settingsRowsConnected;

/// A single tonal selection inside a sheet, without a second glass layer.
class AppChoiceChip extends StatelessWidget {
  const AppChoiceChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
    this.singleChoice = false,
    this.icon,
    this.count,
  });

  final Widget label;
  final bool selected;
  final ValueChanged<bool>? onSelected;
  final bool singleChoice;
  final Widget? icon;
  final int? count;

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
      return MaterialExpressiveScope(
        child: Builder(
          builder: (context) {
            final chip = M3EChip(
              label: text.data ?? text.textSpan?.toPlainText() ?? '',
              leading: icon == null ? null : symbolIconWidget(icon!),
              trailing: count == null ? null : Text('$count'),
              type: M3EChipType.filter,
              selected: selected,
              // On phones an unselected chip takes the elevated chip's
              // neutral fill in place of the outline.
              elevated: phone && !selected,
              onPressed: onSelected == null
                  ? null
                  : () => onSelected!(!selected),
            );
            if (!phone) return chip;
            // The theme's pill, as the reduced-motion chip draws it: inverse
            // when selected, else a quiet neutral fill; no outline or shadow.
            final m3e = M3ETheme.of(context);
            return M3ETheme(
              data: m3e.copyWith(
                colorScheme: m3e.colorScheme.copyWith(
                  secondaryContainer: colors.onSurface,
                  onSecondaryContainer: colors.surface,
                  surfaceContainerLow: sheetFill ?? colors.surfaceContainerLow,
                  primary: colors.onSurfaceVariant,
                ),
                chipTheme: m3e.chipTheme.copyWith(
                  cornerRadius: m3e.chipTheme.height / 2,
                  elevatedElevation: 0,
                ),
              ),
              child: chip,
            );
          },
        ),
      );
    }
    if (!context.isMornye) {
      final icon = this.icon == null ? null : symbolIconWidget(this.icon!);
      final content = count == null
          ? label
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [label, const SizedBox(width: 6), Text('$count')],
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
        return ChoiceChip(
          label: content,
          avatar: icon,
          iconTheme: iconTheme,
          color: color,
          selected: selected,
          onSelected: onSelected,
        );
      }
      return FilterChip(
        label: content,
        avatar: icon,
        iconTheme: iconTheme,
        color: color,
        selected: selected,
        onSelected: onSelected,
      );
    }
    final scheme = Theme.of(context).colorScheme;
    if (isDesktopPlatform) {
      // A computer's scope capsule: small and gray, the chosen one darker.
      return Semantics(
        selected: selected,
        child: DesktopScopeCapsule(
          selected: selected,
          onPressed: onSelected == null ? null : () => onSelected!(!selected),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: label),
              if (count != null) ...[const SizedBox(width: 5), Text('$count')],
            ],
          ),
        ),
      );
    }
    final foreground = onSelected == null
        ? scheme.onSurfaceVariant
        : selected
        ? scheme.primary
        : scheme.onSurface;
    return Semantics(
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
              if (icon != null) ...[icon!, const SizedBox(width: 8)],
              if (selected) ...[
                Icon(CupertinoIcons.check_mark, size: 18, color: foreground),
                const SizedBox(width: 8),
              ],
              Flexible(child: label),
              if (count != null) ...[const SizedBox(width: 6), Text('$count')],
            ],
          ),
        ),
      ),
    );
  }
}
