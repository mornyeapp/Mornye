import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/controllers/local_track_batch_actions.dart';
import 'package:mornye/controllers/track_redownload.dart';
import 'package:mornye/services/link/link_protocol.dart'
    show isLinkPhoneSourceId;
import 'package:mornye/services/local_track_redownload_service.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/album_track_time.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/screens/track_metadata_screen.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/file_access.dart'
    show isContentUri, stripCueTrackSuffix;
import 'package:mornye/utils/saf_display_path.dart' show formatSafUriForDisplay;
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_link_transfer_actions.dart';
import 'package:mornye/widgets/desktop/reveal_action.dart';
import 'package:mornye/widgets/device_transfer_sheet.dart';
import 'package:mornye/widgets/hires_batch_check_sheet.dart';
import 'package:mornye/widgets/library_selection_playback_actions.dart';
import 'package:mornye/widgets/playlist_picker_sheet.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;
import 'package:mornye/widgets/sheet_pages.dart' show SheetFlow;
import 'package:mornye/widgets/song_share_sheet.dart' show showSongShare;
import 'package:mornye/widgets/track_collection_quick_actions.dart';
import 'package:mornye/widgets/track_detail_actions.dart' show loveAllTracks;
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
  void Function(ReEnrichTask task)? onReEnrich,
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
      ? libraryTrackInfoText(l10n, items.single)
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
          kind: MenuKind.play,
          onSelected: () {
            onDone?.call();
            onPlay();
          },
        ),
      if (showPlayer)
        ContextMenuAction(
          icon: Icons.playlist_play,
          label: l10n.trackPlayNext,
          kind: MenuKind.playNext,
          onSelected: () => enqueue(playNext: true),
        ),
      if (showPlayer)
        ContextMenuAction(
          icon: Icons.queue_music,
          label: l10n.trackAddToQueue,
          kind: MenuKind.addToQueue,
          onSelected: () => enqueue(playNext: false),
        ),
    ],
    [
      ContextMenuAction(
        icon: Icons.playlist_add,
        label: l10n.collectionAddToPlaylist,
        kind: MenuKind.addToPlaylist,
        onSelected: () => _endingWith(
          root,
          () => showAddTracksToPlaylistSheet(root, ref, [
            for (final item in items) item.toTrack(),
          ], playlistNamePrefill: playlistName),
          onDone,
        ),
      ),
    ],
    desktopLinkTransferActions(context, ref, items, onDone: onDone),
    [
      ?deviceTransferAction(
        context,
        items,
        album: playlistName,
        onDone: onDone,
      ),
      if (items.any((item) => networkOfflineOrigin(item) != null))
        ContextMenuAction(
          icon: Icons.download_for_offline_outlined,
          label: l10n.offlineSave,
          kind: MenuKind.asks,
          onSelected: () async {
            onDone?.call();
            await saveNetworkOffline(root, ref, items);
          },
        ),
      if (networkUploadOffered(
        ref.read(networkUploadConnectionsProvider).value,
        items,
      ))
        ContextMenuAction(
          icon: Icons.cloud_upload_outlined,
          label: l10n.networkUpload,
          kind: MenuKind.send,
          hosted: true,
          onSelected: () async {
            onDone?.call();
            await uploadToNetworkStorage(root, ref, items);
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
          kind: MenuKind.album,
          short: _named(items.single.albumName),
          value: _named(items.single.albumName) == null
              ? null
              : l10n.trackAlbum,
          onSelected: () {
            onDone();
            navigateToTrackAlbum(root, items.single.toTrack());
          },
        ),
        if (materialRefreshedLayout(context) &&
            _named(items.single.artistName) != null)
          ContextMenuAction(
            icon: Icons.person_outline_rounded,
            label: l10n.mornyeGoToArtist,
            kind: MenuKind.artist,
            short: items.single.artistName,
            value: l10n.trackArtist,
            onSelected: () {
              onDone();
              navigateToArtistCredits(
                root,
                artistNames: items.single.artistName,
              );
            },
          ),
        ContextMenuAction(
          icon: Icons.copy_all_rounded,
          label: l10n.trackOptionCopyTrackAndArtist,
          kind: MenuKind.copy,
          onSelected: () {
            onDone();
            copyTrackText(root, trackAndArtistText(items.single.toTrack()));
          },
        ),
        if (trackInfo.isNotEmpty)
          ContextMenuAction(
            icon: Icons.article_outlined,
            label: l10n.trackOptionCopyTrackInfo,
            kind: MenuKind.copy,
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
          kind: MenuKind.share,
          hosted: true,
          onSelected: () async {
            onDone();
            final track = items.single.toTrack();
            await showSongShare(
              root,
              title: track.name,
              artist: track.artistName,
            );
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
          kind: MenuKind.hostedTool,
          onSelected: redownloadAction,
        ),
      if (flacEligible.isNotEmpty)
        ContextMenuAction(
          icon: Icons.download_for_offline_outlined,
          label: '${l10n.queueFlacAction} (${flacEligible.length})',
          kind: MenuKind.hostedTool,
          onSelected: () => queueLocalTracksAsFlac(
            root,
            ref,
            flacEligible,
            isActive: () => root.mounted,
            onComplete: () => onDone?.call(),
          ),
        ),
      // One song has its own editor and lyrics on its details page.
      if (onReEnrich != null && count > 1) ...[
        ContextMenuAction(
          icon: Icons.edit_outlined,
          label: '${l10n.selectionEditDetails} ($count)',
          kind: MenuKind.editDetails,
          onSelected: () => onReEnrich(ReEnrichTask.editDetails),
        ),
        ContextMenuAction(
          icon: Icons.lyrics_outlined,
          label: '${l10n.selectionFindLyrics} ($count)',
          kind: MenuKind.findLyrics,
          onSelected: () => onReEnrich(ReEnrichTask.findLyrics),
        ),
      ],
      if (onReEnrich != null)
        ContextMenuAction(
          icon: Icons.auto_fix_high_outlined,
          label: count == 1
              ? l10n.trackReEnrich
              : '${l10n.trackReEnrich} ($count)',
          kind: MenuKind.findDetails,
          onSelected: () => onReEnrich(ReEnrichTask.reEnrich),
        ),
      if (onConvert != null)
        ContextMenuAction(
          icon: Icons.swap_horiz,
          label: l10n.selectionConvertCount(count),
          kind: MenuKind.convert,
          onSelected: onConvert,
        ),
      if (count > 1 && hiResCheckableItems(items).isNotEmpty)
        ContextMenuAction(
          icon: Icons.verified_outlined,
          label: l10n.hiResBatchAction,
          kind: MenuKind.roomyTool,
          onSelected: () =>
              showHiResBatchCheckSheet(root, items, onLeave: onDone),
        ),
    ],
    if (onDone != null)
      [
        lovedMenuAction(context, ref, [
          for (final item in items) item.toTrack(),
        ], onDone: onDone),
      ],
    [
      if (items.every((item) => item.historyItem?.originFilePath != null))
        ContextMenuAction(
          icon: Icons.cloud_off_outlined,
          label: l10n.offlineDeleteServer,
          destructive: true,
          kind: MenuKind.asks,
          onSelected: () => _endingWith(
            root,
            () => deleteOfflineServerCopies(root, ref, items),
            onDone,
          ),
        ),
      if (onDelete != null)
        ContextMenuAction(
          icon: Icons.delete_outline,
          label: items.every((item) => item.historyItem?.originFilePath != null)
              ? l10n.offlineRemove
              : l10n.selectionDeleteTracksCount(count),
          destructive: true,
          kind: MenuKind.asks,
          onSelected: onDelete,
        ),
    ],
  ];
}

/// Runs [action] and then [onDone], which ends the selection. A menu the
/// person went back to keeps it.
Future<void> _endingWith(
  BuildContext context,
  Future<void> Function() action,
  VoidCallback? onDone,
) async {
  final paged = materialRefreshedLayout(context);
  if (!paged) onDone?.call();
  if (await SheetFlow.leavesMenu(action) && paged) onDone?.call();
}

String? _named(String name) => name.trim().isEmpty ? null : name;

/// Covers of [items] for a menu's fan, each album's once.
List<String> menuCoversOf(Iterable<UnifiedLibraryItem> items) =>
    _firstThree(items, _coverOf);

// Stop as soon as the header is full, even for Select all.
List<String> _firstThree(
  Iterable<UnifiedLibraryItem> items,
  String? Function(UnifiedLibraryItem) read,
) {
  final values = <String>{};
  for (final item in items) {
    if (read(item) case final value?) values.add(value);
    if (values.length == 3) break;
  }
  return values.toList();
}

String? _coverOf(UnifiedLibraryItem item) {
  final cover = item.localCoverPath ?? item.coverUrl;
  return cover == null || cover.trim().isEmpty ? null : cover;
}

/// What the header of [libraryTrackMenuGroups] shows of its songs: one
/// song with its quality, or how many there are with a few of their covers.
/// A menu for a whole album or folder gives its own [title] and [subtitle].
MenuSubject libraryTrackMenuSubject(
  BuildContext context,
  List<UnifiedLibraryItem> items, {
  String? title,
  String? subtitle,
}) {
  final count = context.l10n.queueTrackCount(items.length);
  if (title != null || items.length == 1) {
    final song = items.firstOrNull;
    return MenuSubject(
      title: title ?? song!.trackName,
      subtitle: title == null ? song!.artistName : subtitle ?? count,
      note: title == null
          ? song!.quality
          : subtitle == null
          ? null
          : count,
      art: song == null ? null : _coverOf(song),
      songFile: song?.filePath,
      icon: Icons.music_note,
    );
  }
  return MenuSubject(
    title: count,
    subtitle: _firstThree(items, (item) => item.artistName).join(', '),
    arts: menuCoversOf(items),
    icon: Icons.library_music_outlined,
  );
}

/// The menu of one library song where rows have no selection of their own.
/// [more] ends it.
Future<void> showLibrarySongMenu(
  BuildContext context,
  WidgetRef ref,
  UnifiedLibraryItem song,
  Offset position, {
  required VoidCallback onPlay,
  List<ContextMenuAction> more = const [],
}) {
  final page = Scaffold.of(context).context;
  return showContextMenu(
    context,
    position: position,
    title: song.trackName,
    subtitle: song.artistName,
    subject: libraryTrackMenuSubject(context, [song]),
    groups: [
      ...libraryTrackMenuGroups(
        context,
        ref,
        items: [song],
        onPlay: onPlay,
        onDone: () {},
        onOpenDetails: () async {
          await prepareTrackDetailsCover(
            page,
            song.filePath,
            fallback: song.localCoverPath ?? song.coverUrl,
          );
          if (!page.mounted) return;
          await pushPage<void>(
            page,
            (_) => TrackMetadataScreen(
              item: song.historyItem,
              localItem: song.localItem,
            ),
          );
        },
      ),
      more,
    ],
  );
}

/// The clipboard text for one library song. No file access is needed.
String libraryTrackInfoText(AppLocalizations l10n, UnifiedLibraryItem item) {
  final duration = AlbumTrackTime.compact.label(
    item.historyItem?.duration ?? item.localItem?.duration,
  );
  final fields = [
    (l10n.editMetadataFieldTitle, item.trackName),
    (l10n.trackArtist, item.artistName),
    (l10n.trackAlbum, item.albumName),
    (l10n.trackDuration, duration),
    (l10n.desktopMenuFile, _trackFileName(item)),
  ];
  return [
    for (final (label, value) in fields)
      if (value != null && value.trim().isNotEmpty) '$label: ${value.trim()}',
  ].join('\n');
}

/// Keep folders, query parameters and opaque phone document IDs private.
String? _trackFileName(UnifiedLibraryItem item) {
  String nameOf(String path) => path.replaceAll('\\', '/').split('/').last;
  final saved = item.historyItem?.safFileName?.trim();
  if (saved != null && saved.isNotEmpty) return nameOf(saved);
  var path = stripCueTrackSuffix(item.filePath.trim());
  if (path.startsWith('EXISTS:')) path = path.substring(7);
  if (isContentUri(path)) {
    final display = formatSafUriForDisplay(path);
    if (display == path ||
        display == '/storage/emulated/0' ||
        display == 'SD Card') {
      return null;
    }
    return nameOf(display);
  }
  if (!path.contains('://')) return nameOf(path);
  final uri = Uri.tryParse(path);
  if (uri == null ||
      (uri.scheme != 'network' && uri.scheme != 'file') ||
      isLinkPhoneSourceId(uri.host)) {
    return null;
  }
  try {
    return nameOf(uri.pathSegments.lastOrNull ?? '');
  } on FormatException {
    return null;
  }
}

/// Favorite for the picked songs, in its own group before the delete actions
/// as in the reference app; Material names it Loved.
ContextMenuAction lovedMenuAction(
  BuildContext context,
  WidgetRef ref,
  List<Track> tracks, {
  required VoidCallback onDone,
}) {
  final l10n = context.l10n;
  final root = Navigator.of(context, rootNavigator: true).context;
  final mornye = context.isMornye;
  bool allLoved(LibraryCollectionsState all) => tracks.every(all.isLoved);
  // Material's menu has a heart that fills, and stays open for it.
  final heart = materialRefreshedLayout(context);
  ContextMenuAction action(bool loved, [WidgetRef? menu]) => ContextMenuAction(
    icon: heart
        ? (loved ? Icons.favorite : Icons.favorite_border)
        : (loved ? Icons.star_rounded : Icons.star_outline_rounded),
    label: mornye
        ? (loved ? l10n.mornyeFavorited : l10n.mornyeFavorite)
        : (loved
              ? l10n.trackOptionRemoveFromLoved
              : l10n.trackOptionAddToLoved),
    kind: MenuKind.love,
    checked: heart && loved,
    stays: true,
    live: !heart
        ? null
        : (menu) => action(
            menu.watch(libraryCollectionsProvider.select(allLoved)),
            menu,
          ),
    onSelected: () {
      if (!heart) onDone();
      final loves = (menu ?? ref).read(libraryCollectionsProvider.notifier);
      if (tracks.length == 1) {
        loves.toggleLoved(tracks.single);
      } else if (heart) {
        loves.toggleLovedTracks(tracks);
      } else {
        loveAllTracks(root, ref, tracks);
      }
    },
  );

  return action(allLoved(ref.read(libraryCollectionsProvider)));
}
