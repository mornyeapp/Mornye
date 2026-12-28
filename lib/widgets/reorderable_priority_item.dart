import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/reorder_lift.dart' show reorderPickUpTick;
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

/// How a priority list's dragged row looks: scaled on a phone, off its group
/// in the Mornye style, lifted in the desktop form.
ReorderItemProxyDecorator priorityDragProxy(BuildContext context) {
  if (MornyeSettingsForm.of(context)) return formDragProxy;
  if (!MornyeSettingsTheme.desktopList(context)) {
    if (!context.isMornye) return ScaledDragProxy.plain;
    return (child, index, animation) => ScaledDragProxy(
      animation: animation,
      child: PriorityGroupLift(animation: animation, child: child),
    );
  }
  // The dragged row builds outside the page, so it takes the page's themes.
  final themes = InheritedTheme.capture(from: context, to: null);
  return (child, index, animation) =>
      themes.wrap(formDragProxy(child, index, animation));
}

/// A priority list's `onReorderStart`: [reorderPickUpTick], and the same tick
/// on a Mornye phone or tablet, whose held row lifts here as well.
void Function(int)? priorityPickUpTick(BuildContext context) =>
    context.isMornye && !isDesktopPlatform
    ? (_) => HapticFeedback.selectionClick()
    : reorderPickUpTick(context);

/// A row held off its Mornye group: its corners round and a soft shadow
/// parts it from the rows it passes. A dark page hides a shadow, so there
/// the row turns lighter as well.
class PriorityGroupLift extends StatelessWidget {
  const PriorityGroupLift({
    super.key,
    required this.animation,
    required this.child,
  });

  /// The animation a list hands its `proxyDecorator`.
  final Animation<double> animation;
  final Widget child;

  static const double _corner = 14;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    // Under the wider corners of the group's first and last row.
    final fill = settingsGroupColor(context);
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final value = animation.value;
        final t = still
            ? (value > 0 ? 1.0 : 0.0)
            : Curves.easeOut.transform(value);
        final corners = BorderRadius.circular(_corner * t);
        return DecoratedBox(
          decoration: BoxDecoration(
            color: fill.withValues(alpha: fill.a * t),
            borderRadius: corners,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: (dark ? 0.5 : 0.18) * t),
                blurRadius: 18,
                offset: const Offset(0, 5),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: corners,
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: dark ? 0.08 * t : 0),
              ),
              child: child,
            ),
          ),
        );
      },
    );
  }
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

/// Corners of row [first] to [last] of a priority list: Material connects
/// the rows, Mornye joins them into one of its groups.
BorderRadius priorityRowRadius(
  BuildContext context, {
  required bool first,
  required bool last,
}) {
  if (!context.isMornye) {
    return connectedRowRadius(context, first: first, last: last);
  }
  final end = MornyeSettingsTheme.desktopList(context)
      ? const Radius.circular(MornyeSettingsTheme.desktopGroupRadius)
      : SettingsGroup.mornyeCorner;
  return BorderRadius.vertical(
    top: first ? end : Radius.zero,
    bottom: last ? end : Radius.zero,
  );
}

/// Space under a priority list row: the connected gap between Material rows,
/// none between Mornye's, the list's own spacing after its last row. A
/// lifted row takes its space along, so a Mornye phone's last row has none.
double priorityRowGap(BuildContext context, {required bool last}) {
  if (!context.isMornye) return last ? 8 : 2;
  return last && MornyeSettingsTheme.desktopList(context) ? 8 : 0;
}

/// The line under a row of a Mornye priority list, from the row's text at
/// [indent] on. Material's rows are parted by their gap.
Widget priorityRowLine(
  BuildContext context, {
  required bool last,
  double? indent,
}) => last || !context.isMornye
    ? const SizedBox.shrink()
    : Divider(
        height: 1,
        indent: indent ?? context.tokens.rowPaddingH,
        endIndent: context.tokens.rowPaddingH,
        color: settingsLineColor(context),
      );

/// A row of an order on a Mornye phone or tablet: the name over its note and
/// a handle. Holding the row drags it too, so a swipe still scrolls. Without
/// an [index] the row has no place in the order and reads as set aside.
class PriorityGroupRow extends StatelessWidget {
  const PriorityGroupRow({
    super.key,
    this.index,
    required this.isFirst,
    required this.isLast,
    required this.name,
    required this.subtitle,
    this.trailing,
    this.onTap,
  });

  final int? index;
  final bool isFirst;
  final bool isLast;
  final String name;
  final String subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final index = this.index;
    final trailing = this.trailing;
    final row = Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 10, 4, 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: index == null ? colorScheme.onSurfaceVariant : null,
                  ),
                ),
                Text(
                  subtitle,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing],
          // Without a handle the switch keeps its place in the column.
          if (index == null)
            const SizedBox(width: 48)
          else
            ReorderableDragStartListener(
              index: index,
              child: SizedBox.square(
                dimension: 48,
                child: Icon(
                  context.adaptiveIcon(Icons.drag_handle),
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
    return Padding(
      padding: EdgeInsets.only(bottom: priorityRowGap(context, last: isLast)),
      child: Material(
        color: settingsGroupColor(context),
        borderRadius: priorityRowRadius(context, first: isFirst, last: isLast),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (index == null)
              InkWell(onTap: onTap, child: row)
            else
              ReorderableDelayedDragStartListener(index: index, child: row),
            priorityRowLine(context, last: isLast),
          ],
        ),
      ),
    );
  }
}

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
    if (context.isMornye) {
      return PriorityGroupRow(
        index: index,
        isFirst: isFirst,
        isLast: isLast,
        name: name,
        subtitle: subtitle,
        trailing: trailing,
      );
    }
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
