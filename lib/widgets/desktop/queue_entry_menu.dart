import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/player_track_navigation.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/player_collection_actions.dart';
import 'package:mornye/widgets/song_share_sheet.dart';

/// The right-click menu of [item], the entry at [index] of the play queue
/// whose song at [current] plays, on a Material computer at [position]. A
/// [fixed] queue offers no Play next or removal; the playing song neither.
Future<void> showQueueEntryMenu(
  BuildContext context,
  WidgetRef ref, {
  required MediaItem item,
  required int index,
  required int current,
  required bool fixed,
  required Offset position,
}) async {
  final l10n = context.l10n;
  final controller = ref.read(musicPlayerControllerProvider);
  final editable = !fixed && index != current;
  final song = mediaKindOf(item).isSong;
  final loved = readPlayerItemLoved(ref, item);
  await showContextMenu(
    context,
    position: position,
    groups: [
      // The row's swipe on a touch screen; another device's queue has none.
      if (editable && ref.read(activeRemotePlaybackProvider) == null)
        [
          ContextMenuAction(
            icon: Icons.playlist_play,
            label: l10n.trackPlayNext,
            onSelected: () async {
              if (!await controller.playQueuedItemNext(item)) return;
              if (!context.mounted) return;
              showAppSnackBar(
                context,
                content: Text(context.l10n.snackbarPlayingNext),
              );
            },
          ),
        ],
      if (song) ...[
        [
          ContextMenuAction(
            icon: Icons.playlist_add,
            label: l10n.collectionAddToPlaylist,
            onSelected: () => addPlayerItemToPlaylist(context, ref, item),
          ),
          ContextMenuAction(
            icon: loved ? Icons.star_rounded : Icons.star_outline_rounded,
            label: loved
                ? l10n.trackOptionRemoveFromLoved
                : l10n.trackOptionAddToLoved,
            onSelected: () => togglePlayerItemLoved(context, ref, item),
          ),
        ],
        [
          if ((item.album ?? '').trim().isNotEmpty)
            ContextMenuAction(
              icon: Icons.album_outlined,
              label: l10n.homeGoToAlbum,
              onSelected: () => openPlayingAlbum(
                context,
                ref,
                mediaItem: item,
                source: item.extras?['source']?.toString() ?? '',
              ),
            ),
          if ((item.artist ?? '').trim().isNotEmpty)
            ContextMenuAction(
              icon: Icons.person_outline,
              label: l10n.mornyeGoToArtist,
              onSelected: () => openPlayingArtist(context, ref, item),
            ),
        ],
        [
          ContextMenuAction(
            icon: Icons.ios_share,
            label: l10n.trackMetadataShare,
            onSelected: () => showSongShare(
              context,
              title: item.title,
              artist: item.artist ?? '',
            ),
          ),
        ],
      ],
      if (editable)
        [
          ContextMenuAction(
            icon: Icons.remove_circle_outline,
            label: l10n.queueRemoveEntry,
            destructive: true,
            onSelected: () => controller.removeQueuedItem(item),
          ),
        ],
    ],
  );
}
