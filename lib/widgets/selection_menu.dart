import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/settings/selection_buttons_page.dart';
import 'package:mornye/theme/page_transitions.dart' show SteadyPageRoute;
import 'package:mornye/widgets/desktop/context_menu.dart'
    show ContextMenuAction;
import 'package:mornye/widgets/selection_action_button.dart';
import 'package:mornye/widgets/song_menu/menu_kind.dart';
import 'package:mornye/widgets/song_menu/song_menu_sheet.dart';

/// More of a Material selection bar of [count] songs: the [groups] without a
/// button there, then the page that chooses the buttons, which draws the bar
/// with what it [offered]. On a wide screen it opens above [at], its end
/// edge on it.
Future<void> showSelectionMoreMenu(
  BuildContext context, {
  Offset? at,
  required int count,
  List<String> covers = const [],
  required List<List<SelectionActionButton>> groups,
  required List<SelectionActionButton> offered,
}) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  await showSongMenu(
    context,
    at: at,
    aboveEnd: true,
    lifts: false,
    menu: (menu, _) => SongMenu(
      flat: true,
      subject: MenuSubject(
        title: menu.l10n.selectionSelected(count),
        arts: covers,
      ),
      groups: [
        for (final group in groups)
          [
            for (final action in group)
              ContextMenuAction(
                icon: action.icon,
                label: _plain(action.label, count),
                kind: _kindOf(action.id),
                destructive: action.destructive,
                onSelected: action.onPressed,
              ),
          ],
        [
          ContextMenuAction(
            icon: Icons.tune,
            label: menu.l10n.selectionButtonsCustomize,
            onSelected: () => navigator.push(
              SteadyPageRoute<void>(
                builder: (_) => SelectionButtonsPage(offered: offered),
              ),
            ),
          ),
        ],
      ],
    ),
  );
}

/// Drops a "(n)" that repeats the count in the header.
String _plain(String label, int count) {
  final suffix = ' ($count)';
  return label.endsWith(suffix)
      ? label.substring(0, label.length - suffix.length)
      : label;
}

MenuKind? _kindOf(SelectionActionId? id) => switch (id) {
  SelectionActionId.playNext => MenuKind.playNext,
  SelectionActionId.addToQueue => MenuKind.addToQueue,
  SelectionActionId.addToPlaylist => MenuKind.addToPlaylist,
  SelectionActionId.download => MenuKind.download,
  SelectionActionId.editDetails => MenuKind.editDetails,
  SelectionActionId.findLyrics => MenuKind.findLyrics,
  SelectionActionId.reEnrich => MenuKind.findDetails,
  SelectionActionId.convert => MenuKind.convert,
  SelectionActionId.hiResCheck => MenuKind.roomyTool,
  SelectionActionId.flacUpgrade ||
  SelectionActionId.downloadAgain ||
  SelectionActionId.replayGain ||
  SelectionActionId.removeReplayGain ||
  SelectionActionId.removeFromList ||
  SelectionActionId.delete ||
  SelectionActionId.removeDownload => MenuKind.asks,
  _ => null,
};
