import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/player_track_navigation.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/mornye_context_menu.dart';
import 'package:mornye/widgets/mornye_player_actions_sheet.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/player_kinds/player_kind_actions.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/playlist_picker_sheet.dart';
import 'package:mornye/widgets/song_share_sheet.dart';

/// The menu a held Mornye mini player opens: what is playing, over the
/// actions that need no player screen. [bounds] is the bar on screen,
/// [onLift] hides the bar while its card is up, and [onOpenPlayer] opens
/// the full player, as a tap on the preview does.
Future<void> showMiniPlayerHoldMenu(
  BuildContext context,
  WidgetRef ref, {
  required MediaItem mediaItem,
  required Rect? bounds,
  required VoidCallback onOpenPlayer,
  ValueChanged<bool>? onLift,
}) async {
  final kind = mediaKindOf(mediaItem);
  final colorScheme = Theme.of(context).colorScheme;
  final subtitle = playerSubtitle(context, ref, mediaItem, listen: false);
  final action = await showMornyeContextMenu<String>(
    context: context,
    anchor: bounds,
    onLift: bounds == null ? null : onLift,
    preview: Builder(
      builder: (previewContext) => MornyeMenuPreview(
        // The bar's own picture is there from the first frame; the sharper
        // one draws over it once decoded.
        cover: Stack(
          fit: StackFit.expand,
          children: [
            for (final scale in const [1, 2])
              PlayerArtwork(
                artUri: mediaItem.artUri?.toString(),
                colorScheme: colorScheme,
                cacheWidth: PlayerArtwork.miniCacheWidth * scale,
                iconSize: 32,
                crossfade: null,
              ),
          ],
        ),
        title: mediaItem.title,
        subtitle: subtitle,
        caption: kind.isSong ? mediaItem.album : null,
        onTap: () => Navigator.of(previewContext).pop('open'),
      ),
    ),
    builder: (_) => _MiniPlayerHoldMenu(mediaItem: mediaItem),
  );
  if (action == null || !context.mounted) return;
  switch (action) {
    case 'open':
      onOpenPlayer();
    case 'favorite':
      await _withTrack(
        context,
        ref,
        mediaItem,
        (track) =>
            ref.read(libraryCollectionsProvider.notifier).toggleLoved(track),
      );
    case 'playlist':
      await _withTrack(
        context,
        ref,
        mediaItem,
        (track) => showAddTrackToPlaylistSheet(context, ref, track),
      );
    case 'share':
      await showSongShare(
        context,
        title: mediaItem.title,
        artist: mediaItem.artist ?? '',
      );
    case 'album':
      await openPlayingAlbum(
        context,
        ref,
        mediaItem: mediaItem,
        source: mediaItem.extras?['source']?.toString() ?? '',
      );
    case 'artist':
      await openPlayingArtist(context, ref, mediaItem);
    case 'stationFavorite':
      await togglePlayerStationFavorite(context, ref, mediaItem);
    case 'bookmark':
      await addPlayerBookmark(context, ref, mediaItem);
    case 'markPlayed':
      await markPlayerEpisodePlayed(context, ref, mediaItem);
    case 'show':
      await openPlayerShow(context, ref, mediaItem);
    case 'book':
      openPlayerBook(context, ref, mediaItem);
  }
}

/// Runs [act] on the Library's own record of [item], as the player does.
Future<void> _withTrack(
  BuildContext context,
  WidgetRef ref,
  MediaItem item,
  Future<Object?> Function(Track track) act,
) async {
  try {
    final provider = playerCollectionTrackProvider(item);
    if (ref.read(provider).hasError) ref.invalidate(provider);
    final track = await ref.read(provider.future);
    if (!context.mounted) return;
    await act(track);
  } catch (error) {
    if (!context.mounted) return;
    showAppSnackBar(
      context,
      content: Text(context.l10n.snackbarError(context.friendlyError(error))),
    );
  }
}

class _MiniPlayerHoldMenu extends ConsumerWidget {
  const _MiniPlayerHoldMenu({required this.mediaItem});

  final MediaItem mediaItem;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final kind = mediaKindOf(mediaItem);
    MornyeMenuAction action(
      String value,
      String label,
      IconData icon, {
      String? subtitle,
      bool selected = false,
    }) => MornyeMenuAction(
      icon: icon,
      label: label,
      subtitle: subtitle,
      selected: selected,
      onPressed: () => Navigator.of(context).pop(value),
    );
    if (!kind.isSong) {
      return MornyeContextMenu(
        groups: [mornyePlayerKindActions(context, ref, mediaItem, kind)],
      );
    }
    final track = ref.watch(playerCollectionTrackProvider(mediaItem)).value;
    final loved = ref.watch(
      libraryCollectionsProvider.select(
        (state) => track != null && state.isLoved(track),
      ),
    );
    final album = (mediaItem.album ?? '').trim();
    final artist = (mediaItem.artist ?? '').trim();
    return MornyeContextMenu(
      quickActions: [
        action(
          'favorite',
          loved ? l10n.mornyeFavorited : l10n.mornyeFavorite,
          CupertinoIcons.star_fill,
          selected: loved,
        ),
        action('share', l10n.trackMetadataShare, CupertinoIcons.share_solid),
      ],
      groups: [
        [
          action(
            'playlist',
            l10n.collectionAddToPlaylist,
            CupertinoIcons.text_badge_plus,
          ),
        ],
        [
          if (album.isNotEmpty)
            action(
              'album',
              l10n.homeGoToAlbum,
              CupertinoIcons.square_stack,
              subtitle: album,
            ),
          if (artist.isNotEmpty)
            action(
              'artist',
              l10n.mornyeGoToArtist,
              CupertinoIcons.mic,
              subtitle: artist,
            ),
        ],
      ],
    );
  }
}
