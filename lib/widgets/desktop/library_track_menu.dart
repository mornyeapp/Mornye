import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/controllers/local_track_batch_actions.dart';
import 'package:mornye/controllers/track_redownload.dart';
import 'package:mornye/services/link/desktop/link_transfer_songs.dart'
    show linkPhoneSongPath;
import 'package:mornye/services/local_track_redownload_service.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/album_track_time.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/file_access.dart';
import 'package:mornye/utils/saf_display_path.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_link_transfer_actions.dart';
import 'package:mornye/widgets/desktop/reveal_action.dart';
import 'package:mornye/widgets/hires_batch_check_sheet.dart';
import 'package:mornye/widgets/library_selection_playback_actions.dart';
import 'package:mornye/widgets/playlist_picker_sheet.dart';
import 'package:mornye/widgets/song_share_sheet.dart' show showSongShare;
import 'package:mornye/widgets/track_collection_quick_actions.dart';
import 'package:mornye/services/network_offline_saver.dart';
import 'package:mornye/widgets/network_offline_actions.dart';
import 'package:mornye/providers/network_upload_provider.dart';
import 'package:mornye/widgets/network_upload_actions.dart';

/// Context menu groups for library files (downloaded or scanned), acting on
/// [items]: the selection the menu was opened on.
///
/// The playback and playlist actions match [LibrarySelectionPlaybackActions];
/// the screen passes its own selection-bar callbacks for the rest, and omits
/// those it does not offer. Mornye Link adds "Send to (phone)" and "Save to
/// this computer" while a phone is connected. Actions that finish with the
/// menu (play, queue, playlist, transfers, album, copy, details) call
/// [onDone] to end the selection; the bulk actions keep it and end it
/// themselves. A menu for a whole album passes [playlistName], which a
/// playlist made from it starts with.
List<List<ContextMenuAction>> libraryTrackMenuGroups(
  BuildContext context,
  WidgetRef ref, {
  required List<UnifiedLibraryItem> items,
  VoidCallback? onPlay,
  VoidCallback? onOpenDetails,
  VoidCallback? onDone,
  VoidCallback? onReEnrich,
  VoidCallback? onConvert,
  VoidCallback? onDelete,
  String? playlistName,
}) {
  if (items.isEmpty) return const [];
  final l10n = context.l10n;
  final root = Navigator.of(context, rootNavigator: true).context;
  final count = items.length;
  final showPlayer = ref.read(playerUiEnabledProvider);
  final trackInfo = count == 1 && onDone != null
      ? _formatTrackInfo(items.single)
      : '';
  // Local files that are not FLAC yet, as the selection bar's Queue FLAC.
  final flacEligible = [
    for (final item in items)
      if (item.localItem case final local?
          when LocalTrackRedownloadService.isFlacUpgradeEligible(local))
        local,
  ];
  // One song can be searched online again; the file stays where it is.
  final redownloadAction = redownloadActionFor(
    root,
    ref,
    items,
    onComplete: onDone,
  );

  Future<void> enqueue({required bool playNext}) async {
    await enqueueLibraryItemsWithFeedback(
      root,
      ref.read(musicPlayerControllerProvider),
      items,
      playNext: playNext,
    );
    onDone?.call();
  }

  return [
    [
      if (onPlay != null)
        ContextMenuAction(
          icon: Icons.play_arrow_rounded,
          label: l10n.trackMetadataPlay,
          onSelected: () {
            onDone?.call();
            onPlay();
          },
        ),
      if (showPlayer)
        ContextMenuAction(
          icon: Icons.playlist_play,
          label: l10n.trackPlayNext,
          onSelected: () => enqueue(playNext: true),
        ),
      if (showPlayer)
        ContextMenuAction(
          icon: Icons.queue_music,
          label: l10n.trackAddToQueue,
          onSelected: () => enqueue(playNext: false),
        ),
    ],
    [
      ContextMenuAction(
        icon: Icons.playlist_add,
        label: l10n.collectionAddToPlaylist,
        onSelected: () {
          final tracks = [for (final item in items) item.toTrack()];
          onDone?.call();
          showAddTracksToPlaylistSheet(
            root,
            ref,
            tracks,
            playlistNamePrefill: playlistName,
          );
        },
      ),
    ],
    desktopLinkTransferActions(context, ref, items, onDone: onDone),
    [
      if (items.any((item) => networkOfflineOrigin(item) != null))
        ContextMenuAction(
          icon: Icons.download_for_offline_outlined,
          label: l10n.offlineSave,
          onSelected: () {
            onDone?.call();
            saveNetworkOffline(root, ref, items);
          },
        ),
      if (networkUploadOffered(
        ref.read(networkUploadConnectionsProvider).value,
        items,
      ))
        ContextMenuAction(
          icon: Icons.cloud_upload_outlined,
          label: l10n.networkUpload,
          onSelected: () {
            onDone?.call();
            uploadToNetworkStorage(root, ref, items);
          },
        ),
    ],
    // One song row (rows end a selection; collection headers pass no onDone).
    if (count == 1 && onDone != null)
      [
        // The service's album, like the song details' Go to album.
        ContextMenuAction(
          icon: Icons.album_outlined,
          label: l10n.homeGoToAlbum,
          onSelected: () {
            onDone();
            navigateToTrackAlbum(root, items.single.toTrack());
          },
        ),
        ContextMenuAction(
          icon: Icons.copy_all_rounded,
          label: l10n.trackOptionCopyTrackAndArtist,
          onSelected: () {
            onDone();
            copyTrackText(root, trackAndArtistText(items.single.toTrack()));
          },
        ),
        if (trackInfo.isNotEmpty)
          ContextMenuAction(
            icon: Icons.article_outlined,
            label: l10n.trackOptionCopyTrackInfo,
            onSelected: () {
              onDone();
              copyTrackText(root, trackInfo);
            },
          ),
        ?revealMenuAction(context, items.single.filePath, before: onDone),
        // Share and Favorite, as the reference app's song menu has.
        ContextMenuAction(
          icon: Icons.ios_share,
          label: l10n.trackMetadataShare,
          onSelected: () {
            onDone();
            final track = items.single.toTrack();
            showSongShare(root, title: track.name, artist: track.artistName);
          },
        ),
      ],
    [
      if (onOpenDetails != null && count == 1)
        ContextMenuAction(
          icon: Icons.info_outline,
          label: l10n.desktopMenuShowDetails,
          onSelected: () {
            onDone?.call();
            onOpenDetails();
          },
        ),
      if (redownloadAction != null)
        ContextMenuAction(
          icon: Icons.download_outlined,
          label: l10n.trackRedownload,
          onSelected: redownloadAction,
        ),
      if (flacEligible.isNotEmpty)
        ContextMenuAction(
          icon: Icons.download_for_offline_outlined,
          label: '${l10n.queueFlacAction} (${flacEligible.length})',
          onSelected: () => queueLocalTracksAsFlac(
            root,
            ref,
            flacEligible,
            isActive: () => root.mounted,
            onComplete: () => onDone?.call(),
          ),
        ),
      if (onReEnrich != null)
        ContextMenuAction(
          icon: Icons.auto_fix_high_outlined,
          label: count == 1
              ? l10n.trackReEnrich
              : '${l10n.trackReEnrich} ($count)',
          onSelected: onReEnrich,
        ),
      if (onConvert != null)
        ContextMenuAction(
          icon: Icons.swap_horiz,
          label: l10n.selectionConvertCount(count),
          onSelected: onConvert,
        ),
      if (count > 1 && hiResCheckableItems(items).isNotEmpty)
        ContextMenuAction(
          icon: Icons.verified_outlined,
          label: l10n.hiResBatchAction,
          onSelected: () {
            onDone?.call();
            showHiResBatchCheckSheet(root, items);
          },
        ),
    ],
    if (count == 1 && onDone != null)
      [_favoriteAction(context, ref, items.single, onDone: onDone)],
    [
      if (items.every((item) => item.historyItem?.originFilePath != null))
        ContextMenuAction(
          icon: Icons.cloud_off_outlined,
          label: l10n.offlineDeleteServer,
          destructive: true,
          onSelected: () {
            onDone?.call();
            deleteOfflineServerCopies(root, ref, items);
          },
        ),
      if (onDelete != null)
        ContextMenuAction(
          icon: Icons.delete_outline,
          label: items.every((item) => item.historyItem?.originFilePath != null)
              ? l10n.offlineRemove
              : l10n.selectionDeleteTracksCount(count),
          destructive: true,
          onSelected: onDelete,
        ),
    ],
  ];
}

/// Formats non-empty track details as clipboard text, one field per line.
String _formatTrackInfo(UnifiedLibraryItem item) {
  final title = _nonEmpty(item.trackName);
  final artist = _nonEmpty(item.artistName);
  final album = _nonEmpty(item.albumName);
  final duration = AlbumTrackTime.compact.label(
    item.historyItem?.duration ?? item.localItem?.duration,
  );
  final fileName = _resolveTrackFileName(item);
  final lines = [
    if (title != null) 'Title: $title',
    if (artist != null) 'Artist: $artist',
    if (album != null) 'Album: $album',
    if (duration != null) 'Duration: $duration',
    if (fileName != null) 'File: $fileName',
  ];
  return lines.join('\n');
}

String? _resolveTrackFileName(UnifiedLibraryItem item) {
  final safName = _nonEmpty(item.historyItem?.safFileName);
  if (safName != null) return safName;

  var path = item.filePath.trim();
  if (path.startsWith('EXISTS:')) path = path.substring(7);
  if (isCueVirtualPath(path)) path = stripCueTrackSuffix(path);
  if (path.isEmpty) return null;

  if (isContentUri(path)) {
    final locationName = resolveSafDocumentLocation(path)?.fileName;
    if (locationName != null && !locationName.contains(':')) {
      return _nonEmpty(locationName);
    }
    final display = formatSafUriForDisplay(path);
    if (!isContentUri(display) &&
        display != '/storage/emulated/0' &&
        display != 'SD Card') {
      return _lastPathSegment(display);
    }
    return null;
  }

  if (path.startsWith('network://')) {
    if (linkPhoneSongPath(path) != null) return null;
    final uri = Uri.tryParse(path);
    if (uri == null || uri.pathSegments.isEmpty) return null;
    return _nonEmpty(uri.pathSegments.last);
  }

  return _lastPathSegment(path);
}

String? _lastPathSegment(String path) {
  final normalized = path.replaceAll('\\', '/');
  return _nonEmpty(normalized.split('/').last);
}

String? _nonEmpty(String? value) {
  final trimmed = value?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

/// Favorite for one song row, in its own group before the delete actions
/// as in the reference app; Material names it Loved.
ContextMenuAction _favoriteAction(
  BuildContext context,
  WidgetRef ref,
  UnifiedLibraryItem item, {
  required VoidCallback onDone,
}) {
  final l10n = context.l10n;
  final track = item.toTrack();
  final loved = ref.read(libraryCollectionsProvider).isLoved(track);
  final mornye = context.isMornye;
  return ContextMenuAction(
    icon: loved ? Icons.star_rounded : Icons.star_outline_rounded,
    label: mornye
        ? (loved ? l10n.mornyeFavorited : l10n.mornyeFavorite)
        : (loved
              ? l10n.trackOptionRemoveFromLoved
              : l10n.trackOptionAddToLoved),
    onSelected: () {
      onDone();
      ref.read(libraryCollectionsProvider.notifier).toggleLoved(track);
    },
  );
}
