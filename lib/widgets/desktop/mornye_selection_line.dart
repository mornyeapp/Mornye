import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart'
    show DesktopGlyphButton;
import 'package:mornye/widgets/desktop/detail_header.dart'
    show desktopDetailBottomInset;
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/mornye_context_menu.dart';
import 'package:mornye/widgets/mornye_selection_bar.dart';
import 'package:mornye/widgets/selection_action_button.dart';
import 'package:mornye/widgets/selection_bottom_bar.dart'
    show SelectionOverlayHost;

/// A Mornye computer's selection bar: one line of glass above the player
/// with what is selected, the usual actions in words, a menu of the others,
/// Delete and close.
class MornyeSelectionLine extends ConsumerWidget {
  const MornyeSelectionLine({
    super.key,
    required this.selectedCount,
    required this.allSelected,
    required this.onClose,
    required this.onToggleSelectAll,
    required this.entries,
    this.summary,
  });

  final int selectedCount;
  final bool allSelected;
  final VoidCallback onClose;
  final VoidCallback onToggleSelectAll;

  /// Each a [SelectionActionButton] or a [SelectionActionSource].
  final List<Object> entries;

  /// Replaces "n selected".
  final String? summary;

  static const double height = 44;
  static const double _iconSize = 16;
  static const double _iconGap = 7;
  static const double _padding = 10;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final actions = mornyePickActions(
      selectionBarActions(entries, context, ref),
    );
    final editsFiles = actions.more
        .expand((group) => group)
        .any((action) => action.id == SelectionActionId.editDetails);
    final base = theme.textTheme.bodyMedium!.copyWith(
      fontSize: 13,
      color: scheme.onSurface,
    );
    final label = base.copyWith(fontWeight: FontWeight.w500);
    final red = scheme.brightness == Brightness.dark
        ? CupertinoColors.systemRed.darkColor
        : CupertinoColors.systemRed.color;
    final slots = [
      for (final action in actions.inBar)
        (
          icon: action.icon,
          label: plainSelectionLabel(action.label, selectedCount),
          onPressed: action.onPressed,
          menu: false,
        ),
      // Select All stays here: a computer has its key for it.
      (
        icon: editsFiles ? Icons.tune : Icons.more_horiz,
        label: editsFiles
            ? l10n.mornyeEditFiles
            : MaterialLocalizations.of(context).moreButtonTooltip,
        onPressed: null,
        menu: true,
      ),
    ];

    double measure(String text) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: label),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      final width = painter.width.ceilToDouble() + 1;
      painter.dispose();
      return width;
    }

    const bare = 2 * _padding + _iconSize;
    final widths = [
      for (final slot in slots) bare + _iconGap + measure(slot.label),
    ];

    Widget button(int index, {required bool labelled}) {
      final slot = slots[index];
      Widget draw(VoidCallback? onPressed) {
        final color = onPressed == null
            ? scheme.onSurface.withValues(alpha: 0.35)
            : scheme.onSurface;
        final face = CupertinoButton(
          padding: const EdgeInsets.symmetric(horizontal: _padding),
          minimumSize: const Size(0, height),
          pressedOpacity: 0.4,
          onPressed: onPressed,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(mornyeIconFor(slot.icon), size: _iconSize, color: color),
              if (labelled) ...[
                const SizedBox(width: _iconGap),
                Text(
                  slot.label,
                  maxLines: 1,
                  style: label.copyWith(color: color),
                ),
              ],
            ],
          ),
        );
        return labelled ? face : Tooltip(message: slot.label, child: face);
      }

      if (!slot.menu) return draw(slot.onPressed);
      return Builder(
        builder: (anchor) => draw(() => _openMenu(anchor, actions.more)),
      );
    }

    final divider = SizedBox(
      width: 17,
      height: 18,
      child: Center(
        child: SizedBox(
          width: 1,
          height: 18,
          child: ColoredBox(color: scheme.onSurface.withValues(alpha: 0.16)),
        ),
      ),
    );
    final bin = actions.bin;
    final closeTip = MaterialLocalizations.of(context).closeButtonTooltip;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, desktopDetailBottomInset),
      child: Center(
        heightFactor: 1,
        child: MornyeGlassPanel.desktopPanel(
          key: const ValueKey('mornye-selection-line'),
          radius: height / 2,
          child: SizedBox(
            height: height,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: 18, end: 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      summary ?? l10n.selectionSelected(selectedCount),
                      maxLines: 1,
                      style: base.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                  divider,
                  Flexible(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        // Short of room, words go from the end.
                        var total = widths.fold(0.0, (a, b) => a + b);
                        var labelled = slots.length;
                        while (labelled > 0 && total > constraints.maxWidth) {
                          labelled--;
                          total += bare - widths[labelled];
                        }
                        return Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (var i = 0; i < slots.length; i++)
                              button(i, labelled: i < labelled),
                          ],
                        );
                      },
                    ),
                  ),
                  divider,
                  if (bin != null)
                    Tooltip(
                      message: bin.label,
                      child: DesktopGlyphButton(
                        icon: Icons.delete_outline,
                        label: bin.label,
                        size: 32,
                        glyphSize: 16,
                        color: red,
                        onPressed: bin.onPressed,
                      ),
                    ),
                  Tooltip(
                    message: closeTip,
                    child: DesktopGlyphButton(
                      icon: CupertinoIcons.xmark,
                      label: closeTip,
                      size: 32,
                      onPressed: onClose,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _openMenu(
    BuildContext anchor,
    List<List<SelectionActionButton>> groups,
  ) {
    final l10n = anchor.l10n;
    SelectionOverlayHost.keepFor(
      anchor,
      showMornyeContextMenu<void>(
        context: anchor,
        preferAbove: true,
        builder: (menu) => MornyeContextMenu(
          dense: true,
          groups: [
            ...mornyePickMenuGroups(menu, groups, count: selectedCount),
            [
              MornyeMenuAction(
                icon: Icons.select_all,
                label: allSelected ? l10n.actionDeselect : l10n.actionSelectAll,
                onPressed: () {
                  Navigator.of(menu).pop();
                  onToggleSelectAll();
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}
