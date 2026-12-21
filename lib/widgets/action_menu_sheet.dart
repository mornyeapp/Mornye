import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_menu_button.dart' show AppMenuItem;
import 'package:mornye/widgets/desktop/context_menu.dart'
    show ContextMenuAction;
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/song_action_sheet.dart';
import 'package:mornye/widgets/track_card.dart' show connectedRunTitleInset;

/// A Material phone's menu: [groups] as a bottom sheet of connected rows,
/// the form the song options take there. An anchored menu is for a pointer.
///
/// [title] names the item the rows act on, with [subtitle] under it, for a
/// menu a held finger opened on one item of many. The chosen row runs after
/// the sheet has gone, so it can open a sheet or a dialog of its own.
/// Completes with whether a row was chosen.
Future<bool> showActionMenuSheet(
  BuildContext context, {
  required List<List<ContextMenuAction>> groups,
  String? title,
  String? subtitle,
}) async {
  final chosen = await _showRows<ContextMenuAction>(
    context,
    title: title,
    subtitle: subtitle,
    groups: [
      for (final group in groups)
        [
          for (final action in group)
            _MenuSheetRow(
              icon: action.icon,
              label: action.label,
              destructive: action.destructive,
              checked: action.checked,
              value: action.onSelected == null ? null : action,
            ),
        ],
    ],
  );
  chosen?.onSelected?.call();
  return chosen != null;
}

/// The [items] of an [AppMenuButton] as that sheet, in one group. Completes
/// with the value picked, or null when the sheet was closed.
Future<T?> showAppMenuSheet<T extends Object>(
  BuildContext context, {
  required List<AppMenuItem<T>> items,
}) => _showRows<T>(
  context,
  groups: [
    [
      for (final item in items)
        _MenuSheetRow(
          icon: switch (item.leading) {
            Icon(:final icon?) => icon,
            AppIcon(:final icon?) => icon,
            _ => null,
          },
          label: item.label,
          destructive: item.destructive,
          checked: item.selected ?? false,
          value: item.value,
        ),
    ],
  ],
);

/// One row of the sheet; a null [value] draws it dimmed and takes no tap.
class _MenuSheetRow<T> {
  const _MenuSheetRow({
    required this.icon,
    required this.label,
    required this.destructive,
    required this.checked,
    required this.value,
  });

  final IconData? icon;
  final String label;
  final bool destructive;
  final bool checked;
  final T? value;
}

Future<T?> _showRows<T>(
  BuildContext context, {
  required List<List<_MenuSheetRow<T>>> groups,
  String? title,
  String? subtitle,
}) => showAppModalBottomSheet<T>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  // The sheet owns the scrolling, so a pull down at the top closes it.
  builder: (_) => AppScrollableSheet(
    builder: (sheet, controller) => SongActionSheet(
      header: title == null || title.isEmpty
          ? const SizedBox.shrink()
          : _MenuSheetTitle(title: title, subtitle: subtitle),
      scrollController: controller,
      groups: [
        for (final group in groups)
          [for (final row in group) _rowOf(sheet, row)],
      ],
    ),
  ),
);

Widget _rowOf<T>(BuildContext sheet, _MenuSheetRow<T> row) {
  final value = row.value;
  final onTap = value == null ? null : () => Navigator.pop(sheet, value);
  final error = row.destructive ? Theme.of(sheet).colorScheme.error : null;
  return SettingsDimmed(
    enabled: value != null,
    child: row.checked
        ? SettingsItem.choice(
            icon: row.icon,
            title: row.label,
            selected: true,
            onTap: onTap,
          )
        : SettingsItem(
            icon: row.icon,
            iconColor: error,
            title: row.label,
            titleColor: error,
            showChevron: false,
            onTap: onTap,
          ),
  );
}

/// The item's name over its rows, set as the song sheet sets a song's.
class _MenuSheetTitle extends StatelessWidget {
  const _MenuSheetTitle({required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final subtitle = this.subtitle;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        connectedRunTitleInset,
        8,
        connectedRunTitleInset,
        12,
      ),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            if (subtitle != null && subtitle.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
