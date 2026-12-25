import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_menu_button.dart' show AppMenuItem;
import 'package:mornye/widgets/desktop/context_menu.dart'
    show ContextMenuAction;
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/song_action_sheet.dart';
import 'package:mornye/widgets/song_menu/song_menu_sheet.dart';

/// The [items] of an [AppMenuButton] as a Material phone's bottom sheet of
/// connected rows, in one group. An anchored menu is for a pointer. Completes
/// with the value picked, or null when the sheet was closed. With a [subject]
/// they are the menu of it, each in the place of its kind.
Future<T?> showAppMenuSheet<T extends Object>(
  BuildContext context, {
  required List<AppMenuItem<T>> items,
  MenuSubject? subject,
}) async {
  if (subject == null) {
    return showAppModalBottomSheet<T>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      // The sheet owns the scrolling, so a pull down at the top closes it.
      builder: (_) => AppScrollableSheet(
        builder: (sheet, controller) => SongActionSheet(
          header: const SizedBox.shrink(),
          scrollController: controller,
          groups: [
            [for (final item in items) _rowOf(sheet, item)],
          ],
        ),
      ),
    );
  }
  T? picked;
  await showSongMenu(
    context,
    lifts: false,
    menu: (_, _) => SongMenu(
      subject: subject,
      groups: [
        [
          for (final item in items)
            ContextMenuAction(
              icon: _iconOf(item) ?? Icons.more_horiz,
              label: item.label,
              kind: item.kind,
              checked: item.selected ?? false,
              destructive: item.destructive,
              onSelected: () => picked = item.value,
            ),
        ],
      ],
    ),
  );
  return picked;
}

IconData? _iconOf(AppMenuItem item) => switch (item.leading) {
  Icon(:final icon?) => icon,
  AppIcon(:final icon?) => icon,
  _ => null,
};

Widget _rowOf<T extends Object>(BuildContext sheet, AppMenuItem<T> item) {
  void onTap() => Navigator.pop(sheet, item.value);
  final error = item.destructive ? Theme.of(sheet).colorScheme.error : null;
  final icon = _iconOf(item);
  return item.selected ?? false
      ? SettingsItem.choice(
          icon: icon,
          title: item.label,
          selected: true,
          onTap: onTap,
        )
      : SettingsItem(
          icon: icon,
          iconColor: error,
          title: item.label,
          titleColor: error,
          showChevron: false,
          onTap: onTap,
        );
}
