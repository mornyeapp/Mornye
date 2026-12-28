import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/collection_hero/hero_scope.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/settings_group.dart' show materialPhoneLayout;

/// The most trailing controls a phone page toolbar shows.
const headerToolbarLimit = 2;

/// A phone page toolbar's [sort] and [actions]: all as buttons while they
/// fit [headerToolbarLimit], else [sort] and one More menu with the rest.
///
/// [actions] is built in this widget, so the providers it watches rebuild
/// only the toolbar. Desktop shows every action as a button.
class HeaderToolbarActions extends ConsumerWidget {
  const HeaderToolbarActions({super.key, this.sort, required this.actions});

  final Widget? sort;
  final List<ContextMenuAction> Function(BuildContext context, WidgetRef ref)
  actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = actions(context, ref);
    final fits =
        isDesktopPlatform ||
        (sort == null ? 0 : 1) + all.length <= headerToolbarLimit;
    return HeaderToolbarGroup(
      children: [
        ?sort,
        if (fits)
          for (final action in all)
            HeaderCircleButton(
              icon: action.icon,
              tooltip: action.label,
              onPressed: action.onSelected,
            ),
        if (!fits) HeaderMoreButton(groups: () => [all]),
      ],
    );
  }
}

/// A phone collection toolbar: Share, then the page's one More menu, which
/// [onMore] opens out of the button it is given.
class HeaderShareMore extends StatelessWidget {
  const HeaderShareMore({
    super.key,
    required this.onShare,
    required this.onMore,
  });

  /// Null leaves Share out, on a page with nothing to share yet.
  final VoidCallback? onShare;
  final void Function(BuildContext button) onMore;

  @override
  Widget build(BuildContext context) => HeaderToolbarGroup(
    children: [
      if (onShare != null)
        HeaderCircleButton(
          icon: Icons.ios_share,
          tooltip: context.l10n.trackMetadataShare,
          onPressed: onShare,
        ),
      Builder(
        builder: (button) => HeaderCircleButton(
          icon: Icons.more_horiz,
          tooltip: MaterialLocalizations.of(context).showMenuTooltip,
          onPressed: () => onMore(button),
        ),
      ),
    ],
  );
}

/// Opens a toolbar button's menu under [button].
///
/// [choiceTitle] says the rows are one choice of several, such as a sort
/// order: a Material phone asks it with the choice sheet under that title.
/// [subject] is what the menu is about, over the rows on a Material phone.
Future<bool> showHeaderMenu(
  BuildContext button, {
  required List<List<ContextMenuAction>> groups,
  List<ContextMenuAction> quickActions = const [],
  String? choiceTitle,
  MenuSubject? subject,
}) async {
  if (choiceTitle != null && materialPhoneLayout(button)) {
    final choices = [for (final group in groups) ...group];
    final icons = menuIconsDiffer(choices);
    ContextMenuAction? picked;
    await showAppChoiceSheet<ContextMenuAction?>(
      context: button,
      title: choiceTitle,
      selected: choices.where((choice) => choice.checked).firstOrNull,
      choices: [
        for (final choice in choices)
          AppChoice(choice, icons ? choice.icon : null, choice.label),
      ],
      onSelected: (choice) => picked = choice,
    );
    // After the sheet has gone, as a menu's row runs.
    picked?.onSelected?.call();
    return picked != null;
  }
  return showContextMenu(
    button,
    position:
        contextMenuPositionBelow(button) ??
        contextMenuOriginOf(button) ??
        Offset.zero,
    origin: contextMenuOriginOf(button),
    // Round while it stands alone; a capsule's buttons are marked plain.
    roundControl: true,
    quickActions: quickActions,
    groups: groups,
    subject: subject,
  );
}

/// A page action that comes and goes: it draws its own glass, so none is
/// left behind while [child] shows nothing.
class HeaderPassingAction extends StatelessWidget {
  const HeaderPassingAction({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// Trailing toolbar controls that never touch: 8 dp apart in Material, in
/// one glass capsule in Mornye. Desktop lays them out as before.
class HeaderToolbarGroup extends StatelessWidget {
  const HeaderToolbarGroup({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    if (children.length == 1) return children.single;
    if (isDesktopPlatform) {
      return Row(mainAxisSize: MainAxisSize.min, children: children);
    }
    if (context.isMornye) return MornyeActionCapsule(children: children);
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: [
        // A wide cover's main button docks where the first ones were.
        for (final (index, child) in children.indexed)
          index == children.length - 1
              ? child
              : HeroScope.givesWay(context, child),
      ],
    );
  }
}
