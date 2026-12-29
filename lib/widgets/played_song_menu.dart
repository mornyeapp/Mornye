import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/listening_rewind_provider.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/library_track_menu.dart'
    show showLibrarySongMenu;
import 'package:mornye/widgets/played_songs_actions.dart';

/// The days a list of the listening record is of, and what they are called.
typedef ListeningStretch = ({DateTime start, DateTime end, String name});

/// The menu of a song in a list of the listening record: what the Library
/// offers for it, and taking it out of the record of [stretch].
Future<void> showPlayedSongMenu(
  BuildContext context,
  WidgetRef ref,
  Offset position, {
  required PlayedSongsList songs,
  required ListeningTrack track,
  required ListeningStretch stretch,
  VoidCallback? onPlay,
  VoidCallback? onRemoved,
}) {
  final l10n = context.l10n;
  // The row can be gone before the record is read again.
  final container = ProviderScope.containerOf(context, listen: false);
  final root = Navigator.of(context, rootNavigator: true).context;
  final remove = ContextMenuAction(
    icon: Icons.remove_circle_outline,
    label: l10n.listeningStatsRemoveSong,
    destructive: true,
    kind: MenuKind.asks,
    onSelected: () async {
      final confirmed = await showAppConfirmDialog(
        root,
        title: l10n.listeningStatsRemoveSong,
        message: l10n.listeningStatsRemoveSongMessage(
          track.title,
          stretch.name,
        ),
        confirmLabel: l10n.dialogRemove,
        destructive: true,
        filled: false,
      );
      if (!confirmed) return;
      try {
        // What was heard of it a moment ago goes as well.
        await listeningRecorder.flush();
        await ListeningStatisticsStore.instance.removeSong(
          track.key,
          stretch.start,
          stretch.end,
        );
      } on Object {
        if (root.mounted) {
          showAppSnackBar(root, content: Text(l10n.listeningStatsClearError));
        }
        return;
      }
      listeningRecordProviders.forEach(container.invalidate);
      onRemoved?.call();
    },
  );
  final item = songs.itemOf(track);
  final play = onPlay ?? songs.playFrom(track);
  if (item != null && play != null) {
    return showLibrarySongMenu(
      context,
      ref,
      item,
      position,
      onPlay: play,
      more: [remove],
    );
  }
  return showContextMenu(
    context,
    position: position,
    title: track.title,
    subtitle: track.artist,
    subject: MenuSubject(
      title: track.title,
      subtitle: track.artist,
      art: track.artwork,
      icon: Icons.music_note,
    ),
    groups: [
      [remove],
    ],
  );
}
