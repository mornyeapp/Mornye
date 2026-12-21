import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/selection_buttons_page.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/page_transitions.dart' show SteadyPageRoute;
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/expressive_icon_button.dart';
import 'package:mornye/widgets/motion/rolling_count_text.dart';
import 'package:mornye/widgets/selection_action_button.dart';
import 'package:mornye/widgets/selection_quick_actions.dart';

/// A Material computer's selection bar: one docked toolbar with the first
/// [desktopSelectionSlots] actions and More, labelled as far as room allows.
class DesktopSelectionLine extends ConsumerWidget {
  const DesktopSelectionLine({
    super.key,
    required this.selectedCount,
    required this.allSelected,
    required this.onClose,
    required this.onToggleSelectAll,
    required this.entries,
  });

  final int selectedCount;
  final bool allSelected;
  final VoidCallback onClose;
  final VoidCallback onToggleSelectAll;

  /// Each a [SelectionActionButton] or a [SelectionActionSource].
  final List<Object> entries;

  /// A button's height on the line.
  static const double buttonHeight = 40;

  static const double _padding = 14;
  static const double _iconSize = 18;
  static const double _iconGap = 8;

  /// Drops a "(n)" that repeats the selection count, which the line shows.
  String _plain(String label) {
    final suffix = ' ($selectedCount)';
    return label.endsWith(suffix)
        ? label.substring(0, label.length - suffix.length)
        : label;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final actions = [
      for (final entry in entries)
        if (entry is SelectionActionSource)
          ...entry.selectionActions(context, ref)
        else
          entry as SelectionActionButton,
    ];
    final order = ref.watch(
      settingsProvider.select((s) => s.selectionBarOrder),
    );
    final (:inBar, more: groups) = splitSelectionActions(
      actions,
      order: filledSelectionOrder(order),
      slots: desktopSelectionSlots,
    );
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = context.tokens;
    final l10n = context.l10n;
    final labelStyle = theme.textTheme.labelLarge;
    final buttons = [
      for (final action in inBar)
        (
          icon: action.icon,
          label: _plain(action.label),
          onPressed: action.onPressed,
          destructive: action.destructive,
          more: false,
        ),
      if (groups.isNotEmpty)
        (
          icon: Icons.more_horiz,
          label: MaterialLocalizations.of(context).moreButtonTooltip,
          onPressed: null,
          destructive: false,
          more: true,
        ),
    ];

    Widget button(
      ({
        IconData icon,
        String label,
        VoidCallback? onPressed,
        bool destructive,
        bool more,
      })
      slot, {
      required bool labelled,
    }) {
      final background = slot.destructive
          ? scheme.errorContainer
          : scheme.secondaryContainer;
      final foreground = slot.destructive
          ? scheme.onErrorContainer
          : scheme.onSecondaryContainer;
      Widget draw(VoidCallback? onPressed) => labelled
          ? ExpressiveButton(
              tonal: true,
              onPressed: onPressed,
              icon: Icon(slot.icon, size: _iconSize),
              style: FilledButton.styleFrom(
                backgroundColor: background,
                foregroundColor: foreground,
                minimumSize: const Size(0, buttonHeight),
                padding: const EdgeInsets.symmetric(horizontal: _padding),
                textStyle: labelStyle,
              ),
              child: Text(slot.label, maxLines: 1),
            )
          : ExpressiveIconButton(
              icon: Icon(slot.icon),
              tooltip: slot.label,
              onPressed: onPressed,
              size: buttonHeight,
              iconSize: 20,
              backgroundColor: background,
              foregroundColor: foreground,
            );
      if (!slot.more) return draw(slot.onPressed);
      return Builder(
        builder: (anchor) =>
            draw(() => _openMore(context, anchor, groups, actions)),
      );
    }

    final row = LayoutBuilder(
      builder: (context, constraints) {
        final spacing = tokens.gapSm;
        final scaler = MediaQuery.textScalerOf(context);
        double pill(String label) {
          final painter = TextPainter(
            text: TextSpan(text: label, style: labelStyle),
            textDirection: Directionality.of(context),
            textScaler: scaler,
            maxLines: 1,
          )..layout();
          final text = painter.width.ceil() + 1.0;
          painter.dispose();
          return 2 * _padding + _iconSize + _iconGap + text;
        }

        final widths = [for (final slot in buttons) pill(slot.label)];
        // Short of room, labels go from the end: More's first, then the
        // last action's, and so on; every button stays on the line.
        var total =
            spacing * (buttons.length - 1) + widths.fold(0.0, (a, b) => a + b);
        var labelled = buttons.length;
        while (labelled > 0 && total > constraints.maxWidth) {
          labelled--;
          total += buttonHeight - widths[labelled];
        }
        return Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: spacing,
            children: [
              for (final (index, slot) in buttons.indexed)
                button(slot, labelled: index < labelled),
            ],
          ),
        );
      },
    );

    return Material(
      color: scheme.surfaceContainer,
      child: Padding(
        padding: EdgeInsetsDirectional.fromSTEB(
          tokens.gapSm,
          tokens.gapSm,
          tokens.gapMd,
          tokens.gapSm,
        ),
        child: Row(
          children: [
            ExpressiveIconButton(
              onPressed: onClose,
              tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
              icon: const Icon(Icons.close),
            ),
            SizedBox(width: tokens.gapXs),
            Semantics(
              liveRegion: true,
              // The changed digits roll as songs are picked.
              child: RollingCountText(
                l10n.selectionSelected(selectedCount),
                maxLines: 1,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            SizedBox(width: tokens.gapSm),
            ExpressiveButton(
              text: true,
              onPressed: onToggleSelectAll,
              child: Text(
                allSelected ? l10n.actionDeselect : l10n.actionSelectAll,
                maxLines: 1,
              ),
            ),
            SizedBox(width: tokens.gapMd),
            Expanded(child: row),
          ],
        ),
      ),
    );
  }

  /// More's menu opens above the [line], its edge on the button's end: the
  /// other actions in their groups, then the way to choose the buttons.
  void _openMore(
    BuildContext line,
    BuildContext anchor,
    List<List<SelectionActionButton>> groups,
    List<SelectionActionButton> actions,
  ) {
    final box = anchor.findRenderObject();
    final bar = line.findRenderObject();
    if (box is! RenderBox || !box.hasSize || bar is! RenderBox) return;
    final rtl = Directionality.of(anchor) == TextDirection.rtl;
    final end = box.localToGlobal(
      rtl ? Offset.zero : box.size.topRight(Offset.zero),
    );
    final corner = Offset(end.dx, bar.localToGlobal(Offset.zero).dy);
    final navigator = Navigator.of(anchor, rootNavigator: true);
    showContextMenu(
      anchor,
      position: corner,
      aboveEnd: true,
      groups: [
        for (final group in groups)
          [
            for (final action in group)
              ContextMenuAction(
                icon: action.icon,
                label: _plain(action.label),
                onSelected: action.onPressed,
                destructive: action.destructive,
              ),
          ],
        [
          ContextMenuAction(
            icon: Icons.tune,
            label: anchor.l10n.selectionButtonsCustomize,
            onSelected: () => navigator.push(
              SteadyPageRoute<void>(
                builder: (_) => SelectionButtonsPage(offered: actions),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
