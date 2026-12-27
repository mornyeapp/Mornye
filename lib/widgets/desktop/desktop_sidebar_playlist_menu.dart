import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/home_pin.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/collection_queue_actions.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/hover_play_button.dart';
import 'package:mornye/widgets/home_pin_action.dart';
import 'package:mornye/widgets/playlist_picker_sheet.dart';

/// Opens the menu of [playlist] in the sidebar at [position]: play,
/// shuffle and queue, then open, rename and pin, then delete. [onDeleted] runs
/// once the playlist is gone.
void showSidebarPlaylistMenu(
  BuildContext context,
  WidgetRef ref,
  UserPlaylistCollection playlist,
  Offset position, {
  required VoidCallback onOpen,
  required VoidCallback onDeleted,
}) {
  final l10n = context.l10n;
  final root = Navigator.of(context, rootNavigator: true).context;
  // The sidebar row can disappear while the dialog is open.
  final collections = ref.read(libraryCollectionsProvider.notifier);
  showDesktopPlaylistMenu(
    context,
    ref,
    playlist,
    position,
    pinContext: root,
    onOpen: onOpen,
    onRename: (name) => collections.renamePlaylist(playlist.id, name),
    onDelete: () async {
      final confirmed = await showAppConfirmDialog(
        root,
        title: l10n.collectionDeletePlaylist,
        message: l10n.collectionDeletePlaylistsMessage(1),
        confirmLabel: l10n.dialogDelete,
        destructive: true,
        cancelIsDefault: true,
        errorConfirm: true,
      );
      if (!confirmed) return;
      await collections.deletePlaylists([playlist.id]);
      onDeleted();
      if (!root.mounted) return;
      showAppSnackBar(root, content: Text(l10n.collectionPlaylistsDeleted(1)));
    },
  );
}

/// Shared by the sidebar and Library. Each owns its selection and confirms
/// deletion of the appropriate playlists.
void showDesktopPlaylistMenu(
  BuildContext context,
  WidgetRef ref,
  UserPlaylistCollection playlist,
  Offset position, {
  BuildContext? pinContext,
  required VoidCallback onOpen,
  required Future<void> Function(String name) onRename,
  required VoidCallback onDelete,
}) {
  final l10n = context.l10n;
  final root = Navigator.of(context, rootNavigator: true).context;

  Future<void> play({required bool shuffle}) async {
    try {
      await playSavedPlaylist(ref, playlist.id, shuffle: shuffle);
    } catch (error) {
      if (root.mounted) showCannotOpenFileSnackBar(root, error);
    }
  }

  showContextMenu(
    context,
    position: position,
    subject: MenuSubject(
      title: playlist.name,
      subtitle: l10n.tracksCount(playlist.trackCount),
      art: playlist.coverImagePath ?? playlist.firstSongCover,
      icon: Icons.queue_music,
    ),
    groups: [
      [
        ContextMenuAction(
          icon: Icons.play_arrow_rounded,
          label: l10n.tooltipPlay,
          kind: MenuKind.play,
          onSelected: () => play(shuffle: false),
        ),
        if (ref.read(playerUiEnabledProvider))
          ContextMenuAction(
            icon: Icons.shuffle,
            label: l10n.actionShuffle,
            kind: MenuKind.shuffle,
            onSelected: () => play(shuffle: true),
          ),
        ...trackListQueueActions(
          root,
          ref,
          () => savedPlaylistTracks(ref, playlist.id),
        ),
      ],
      [
        ContextMenuAction(
          icon: Icons.open_in_new,
          label: l10n.desktopMenuOpen,
          onSelected: onOpen,
        ),
        ContextMenuAction(
          icon: Icons.edit_outlined,
          label: l10n.collectionRenamePlaylist,
          kind: MenuKind.rename,
          hosted: true,
          onSelected: () async {
            final name = await promptPlaylistName(
              root,
              title: l10n.collectionRenamePlaylist,
              confirmLabel: l10n.dialogSave,
              initialName: playlist.name,
            );
            if (name != null) await onRename(name);
          },
        ),
        homePinMenuAction(
          pinContext ?? context,
          ref,
          HomePin.playlist(id: playlist.id, name: playlist.name),
        ),
      ],
      [
        ContextMenuAction(
          icon: Icons.delete_outline,
          label: l10n.collectionDeletePlaylist,
          kind: MenuKind.asks,
          destructive: true,
          onSelected: onDelete,
        ),
      ],
    ],
  );
}
