import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/collection_track_files_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';

/// Songs of a list that have a file, and how many have none.
typedef ListQueueMedia = ({List<PlayableMedia> media, int skipped});

/// Play next and Add to queue for a whole list; empty while another app plays
/// the music. [load] runs when one is chosen.
List<ContextMenuAction> listQueueActions(
  BuildContext context,
  WidgetRef ref,
  Future<ListQueueMedia> Function() load,
) {
  if (!ref.read(playerUiEnabledProvider)) return const [];
  final l10n = context.l10n;
  final root = Navigator.of(context, rootNavigator: true).context;
  final player = ref.read(musicPlayerControllerProvider);

  Future<void> enqueue({required bool playNext}) async {
    final ListQueueMedia songs;
    try {
      songs = await load();
      await player.enqueueMedia(songs.media, playNext: playNext);
    } catch (error) {
      if (root.mounted) showCannotOpenFileSnackBar(root, error);
      return;
    }
    if (!root.mounted) return;
    final done = playNext
        ? l10n.snackbarPlayingNext
        : l10n.snackbarAddedToQueueGeneric;
    showAppSnackBar(
      root,
      content: Text(
        songs.media.isEmpty
            ? l10n.queueListNoFiles
            : songs.skipped == 0
            ? done
            : l10n.queueListSkipped(done, songs.skipped),
      ),
    );
  }

  return queuePlacementActions(l10n, enqueue);
}

List<ContextMenuAction> queuePlacementActions(
  AppLocalizations l10n,
  void Function({required bool playNext}) enqueue,
) {
  return [
    ContextMenuAction(
      icon: Icons.playlist_play,
      label: l10n.trackPlayNext,
      kind: MenuKind.playNext,
      onSelected: () => enqueue(playNext: true),
    ),
    ContextMenuAction(
      icon: Icons.queue_music,
      label: l10n.trackAddToQueue,
      kind: MenuKind.addToQueue,
      onSelected: () => enqueue(playNext: false),
    ),
  ];
}

/// [listQueueActions] for the songs of a playlist, Loved or the Wishlist,
/// which may have no file here.
List<ContextMenuAction> trackListQueueActions(
  BuildContext context,
  WidgetRef ref,
  Future<List<Track>> Function() load,
) {
  final playback = ref.read(playbackProvider.notifier);
  return listQueueActions(context, ref, () async {
    final tracks = await load();
    final media = await resolveCollectionTrackFiles(playback, tracks);
    return (media: media, skipped: tracks.length - media.length);
  });
}
