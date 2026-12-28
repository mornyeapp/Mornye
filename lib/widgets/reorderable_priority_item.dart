import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/scaled_drag_proxy.dart';
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/sliver_layout_info_builder.dart';

/// Room before a form priority row's title for its number.
const double _formNumberSlot = 28;

/// A desktop form's dragged row: lifted on a rounded fill, not scaled.
Widget formDragProxy(Widget child, int index, Animation<double> animation) =>
    Builder(
      builder: (context) => Material(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(6),
        elevation: 3,
        child: child,
      ),
    );

/// How a priority list's dragged row looks: scaled on a phone, lifted in
/// the desktop form.
ReorderItemProxyDecorator priorityDragProxy(BuildContext context) {
  if (MornyeSettingsForm.of(context)) return formDragProxy;
  if (!MornyeSettingsTheme.desktopList(context)) return ScaledDragProxy.plain;
  // The dragged row builds outside the page, so it takes the page's themes.
  final themes = InheritedTheme.capture(from: context, to: null);
  return (child, index, animation) =>
      themes.wrap(formDragProxy(child, index, animation));
}

/// Pads a priority list's rows: the phone's side margins, or the desktop
/// form's control column with the row numbers just before it.
class SliverPriorityPadding extends StatelessWidget {
  const SliverPriorityPadding({super.key, required this.sliver});

  final Widget sliver;

  @override
  Widget build(BuildContext context) {
    if (MornyeSettingsTheme.desktopList(context)) {
      return SliverPadding(
        padding: const EdgeInsets.symmetric(
          horizontal: MornyeSettingsTheme.desktopColumnEdge,
        ),
        sliver: sliver,
      );
    }
    if (!MornyeSettingsForm.of(context)) {
      return SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: 16 + wideListInset(context)),
        sliver: sliver,
      );
    }
    return SliverLayoutInfoBuilder<double>(
      select: (constraints) => constraints.crossAxisExtent,
      builder: (context, width) {
        final column = settingsFormColumn(width);
        return SliverPadding(
          padding: EdgeInsetsDirectional.only(
            start: column.controls - _formNumberSlot,
            end: column.right,
          ),
          sliver: sliver,
        );
      },
    );
  }
}

/// A disabled provider in the desktop form: an unchecked row lined up with
/// the numbered rows above it.
class FormPriorityOffRow extends StatelessWidget {
  const FormPriorityOffRow({
    super.key,
    required this.name,
    required this.subtitle,
    required this.onChecked,
  });

  final String name;
  final String subtitle;
  final ValueChanged<bool> onChecked;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.only(start: _formNumberSlot),
    child: SettingsFormCheckRow(
      title: name,
      note: subtitle,
      value: false,
      onChanged: onChecked,
    ),
  );
}

/// Corners of row [first] to [last] of a priority list: Material joins the
/// rows into one connected list, Mornye keeps separate rounded rows.
BorderRadius priorityRowRadius(
  BuildContext context, {
  required bool first,
  required bool last,
}) => context.isMornye
    ? BorderRadius.circular(16)
    : connectedRowRadius(context, first: first, last: last);

/// Space under a priority list row: the connected gap between Material rows,
/// the list's own spacing after its last row and between Mornye rows.
double priorityRowGap(BuildContext context, {required bool last}) =>
    context.isMornye || last ? 8 : 2;

/// Shared numbered, draggable row used by provider-priority reorder lists.
class ReorderablePriorityItem extends StatelessWidget {
  final int index;
  final bool isFirst;
  final bool isLast;
  final IconData icon;
  final Color iconColor;
  final String name;
  final String subtitle;
  final Widget? trailing;

  /// Draws the desktop form's row. Passed in, since the drag proxy builds
  /// outside the form's scope.
  final bool form;

  /// In the form, a checked box before the title in place of [trailing].
  final ValueChanged<bool>? onChecked;

  const ReorderablePriorityItem({
    super.key,
    required this.index,
    required this.isFirst,
    required this.isLast,
    required this.icon,
    required this.iconColor,
    required this.name,
    required this.subtitle,
    this.trailing,
    this.form = false,
    this.onChecked,
  });

  /// The form's row: its number, the name over its note (or a checkbox row),
  /// and a small handle; the whole row drags.
  Widget _formRow(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final onChecked = this.onChecked;
    final trailing = this.trailing;
    return ReorderableDragStartListener(
      index: index,
      child: MouseRegion(
        cursor: SystemMouseCursors.grab,
        // The number and handle sit on the title's line.
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            SizedBox(
              width: _formNumberSlot - 8,
              child: Text(
                '${index + 1}',
                textAlign: TextAlign.end,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: onChecked != null
                  ? SettingsFormCheckRow(
                      title: name,
                      note: subtitle,
                      value: true,
                      onChanged: onChecked,
                    )
                  : Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(name, style: theme.textTheme.bodyLarge),
                          Text(subtitle, style: theme.textTheme.bodyMedium),
                        ],
                      ),
                    ),
            ),
            if (onChecked == null && trailing != null) trailing,
            const SizedBox(width: 8),
            SizedBox.square(
              dimension: 22,
              child: Center(
                child: AppIcon.adaptive(
                  Icons.drag_handle,
                  size: 14,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// A computer's Settings row: a gray number, the name over its note, a
  /// small handle and a hairline below, in the run's gray group box; the
  /// whole row drags.
  Widget _desktopRow(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tokens = context.tokens;
    final trailing = this.trailing;
    const end = Radius.circular(MornyeSettingsTheme.desktopGroupRadius);
    return ReorderableDragStartListener(
      index: index,
      child: MouseRegion(
        cursor: SystemMouseCursors.grab,
        child: Material(
          color: MornyeSettingsTheme.desktopGroupColor(context),
          borderRadius: BorderRadius.vertical(
            top: isFirst ? end : Radius.zero,
            bottom: isLast ? end : Radius.zero,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: tokens.rowPaddingH,
                  vertical: tokens.rowPaddingV,
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 22,
                      child: Text(
                        '${index + 1}',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(name, style: theme.textTheme.bodyLarge),
                          Text(
                            subtitle,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (trailing != null) ...[
                      trailing,
                      const SizedBox(width: 8),
                    ],
                    AppIcon.adaptive(
                      Icons.drag_handle,
                      size: 16,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
              if (!isLast)
                Divider(
                  height: 1,
                  indent: tokens.rowPaddingH,
                  endIndent: tokens.rowPaddingH,
                  color: colorScheme.outlineVariant,
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (form) return _formRow(context);
    if (MornyeSettingsTheme.desktopList(context)) return _desktopRow(context);
    final colorScheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Refreshed Material rows take the fill of every other settings group.
    final backgroundColor = materialRefreshedLayout(context)
        ? settingsGroupColor(context)
        : isDark
        ? Color.alphaBlend(
            Colors.white.withValues(alpha: 0.05),
            colorScheme.surface,
          )
        : colorScheme.surfaceContainerHigh;

    return Padding(
      padding: EdgeInsets.only(bottom: priorityRowGap(context, last: isLast)),
      child: Material(
        color: backgroundColor,
        borderRadius: priorityRowRadius(context, first: isFirst, last: isLast),
        child: ReorderableDragStartListener(
          index: index,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: isFirst
                        ? colorScheme.primaryContainer
                        : colorScheme.surfaceContainerHighest,
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: Text(
                      '${index + 1}',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: isFirst
                            ? colorScheme.onPrimaryContainer
                            : colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Icon(context.adaptiveIcon(icon), color: iconColor),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      Text(
                        subtitle,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (trailing != null) ...[trailing!, const SizedBox(width: 4)],
                Icon(
                  context.adaptiveIcon(Icons.drag_handle),
                  color: colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
