import 'dart:math' show Random;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/folder_playlists_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/services/folder_playlists.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/utils/adaptive_layout.dart' show wideListInset;
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/widgets/album_detail_header.dart'
    show HeaderCircleButton, HeaderMoreButton;
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/animation_utils.dart'
    show AlbumTrackListSkeleton;
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/collection_find.dart';
import 'package:mornye/widgets/collection_queue_actions.dart';
import 'package:mornye/widgets/collection_scaffold.dart';
import 'package:mornye/widgets/desktop/compact_menu.dart' show CompactMenuPress;
import 'package:mornye/widgets/desktop/context_menu.dart'
    show ContextMenuAction, DesktopContextMenuRegion, MenuKind;
import 'package:mornye/widgets/desktop/library_track_menu.dart'
    show libraryTrackMenuSubject, showLibrarySongMenu;
import 'package:mornye/widgets/desktop/song_drag.dart';
import 'package:mornye/widgets/device_transfer_sheet.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/header_toolbar_actions.dart'
    show HeaderToolbarGroup, showHeaderMenu;
import 'package:mornye/widgets/loaded_sliver_fade_in.dart' show fadeLoadedState;
import 'package:mornye/widgets/motion/rolling_count_text.dart';
import 'package:mornye/widgets/playlist_picker_sheet.dart'
    show promptPlaylistName;
import 'package:mornye/widgets/track_card.dart';
import 'package:mornye/widgets/app_snack_bar.dart';

final _log = AppLogger('FolderPlaylist');

class FolderPlaylistScreen extends ConsumerStatefulWidget {
  const FolderPlaylistScreen({super.key, required this.playlist});
  final FolderPlaylist playlist;

  @override
  ConsumerState<FolderPlaylistScreen> createState() =>
      _FolderPlaylistScreenState();
}

class _FolderPlaylistScreenState extends ConsumerState<FolderPlaylistScreen> {
  final _scroll = ScrollController();

  /// Find narrows the rows; Play and the count keep every song.
  final _find = CollectionFind();
  final _findMatcher = CollectionFindMatcher<UnifiedLibraryItem>(
    (track) => collectionFindSongText(
      track.trackName,
      track.artistName,
      track.albumName,
    ),
  );

  @override
  void initState() {
    super.initState();
    _find.addListener(_findChanged);
  }

  void _findChanged() => setState(() {});

  /// A phone's Find bar takes the header's place, over the list's start.
  void _openFind() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _find.open();
  }

  /// The header and every song come back, from the top.
  void _closeFind() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _find.close();
  }

  @override
  void dispose() {
    _scroll.dispose();
    _find.dispose();
    super.dispose();
  }

  /// Copies [tracks] into a playlist of the app, repeated songs included.
  Future<void> _saveAsPlaylist(List<UnifiedLibraryItem> tracks) async {
    final l10n = context.l10n;
    final name = (await promptPlaylistName(
      context,
      title: l10n.folderPlaylistSave,
      confirmLabel: l10n.dialogSave,
      initialName: widget.playlist.name,
    ))?.trim();
    if (name == null || name.isEmpty || !mounted) return;
    final collections = ref.read(libraryCollectionsProvider.notifier);
    String message;
    try {
      final id = await collections.createPlaylist(name);
      final result = await collections.addTracksToPlaylist(id, [
        for (final track in tracks) track.toTrack(),
      ], preserveOccurrences: true);
      message = l10n.folderPlaylistSaved(result.addedCount, name);
    } catch (error, stack) {
      _log.e('Failed to save a playlist file', error, stack);
      message = l10n.playlistCreateFailed;
    }
    if (mounted) showAppSnackBar(context, content: Text(message));
  }

  @override
  Widget build(BuildContext context) {
    final file = widget.playlist;
    final contents = ref.watch(
      folderPlaylistContentsProvider((
        sourceId: file.source.id,
        relativePath: file.relativePath,
      )),
    );
    final tracks = contents.value?.tracks ?? const <UnifiedLibraryItem>[];
    List<PlayableMedia> media() => [
      for (final track in tracks) playableFromLibrary(track),
    ];
    // Shuffle turns on after a song starts, as on a playlist's page.
    Future<void> play(int index, {bool? shuffle}) async {
      final player = ref.read(musicPlayerControllerProvider);
      try {
        if (shuffle == false) await player.setShuffle(false);
        if (!mounted) return;
        await ref
            .read(playbackProvider.notifier)
            .playMappedQueue(
              tracks,
              playableFromLibrary,
              startIndex: index,
              externalPath: tracks[index].filePath,
            );
        if (shuffle == true) await player.setShuffle(true);
      } catch (error) {
        if (context.mounted) {
          showCannotOpenFileSnackBar(context, error);
        }
      }
    }

    // Material sets the page as an album's: numbered rows in a column of
    // their own on the list's column, and a quiet count line.
    final album = materialRefreshedLayout(context);
    final inset = album ? wideListInset(context) : 0.0;
    final theme = Theme.of(context);
    // The buttons stand from the first frame and answer once the file is read.
    final reading = contents.isLoading && !contents.hasValue;
    final ready = reading || tracks.isNotEmpty;
    final findable =
        reading ||
        !contents.isLoading && !contents.hasError && tracks.length > 1;
    // Where each shown song stands in [tracks], which it plays on through.
    final findRows = findable ? _findMatcher.rows(tracks, _find.query) : null;
    final shown = findRows?.length ?? tracks.length;
    int whole(int index) => findRows?[index] ?? index;
    final skipped =
        (contents.value?.missing ?? 0) + (contents.value?.ambiguous ?? 0);
    Future<void> transfer() async {
      if (reading) return;
      await showDeviceTransfer(
        context,
        media(),
        missing: skipped,
        playlist: (
          title: file.name,
          id: 'folder:${file.source.id}:${file.relativePath}',
        ),
      );
    }

    final canTransfer = deviceTransferSupported && ready;
    void playAll() {
      if (!reading) play(0, shuffle: false);
    }

    void shuffleAll() {
      if (!reading) play(Random().nextInt(tracks.length), shuffle: true);
    }

    final canShuffle = ready && ref.watch(playerUiEnabledProvider);
    // A phone keeps two controls: Play, and More with the rest. A computer
    // has room for all but the queue and saving.
    final subject = tracks.isEmpty
        ? null
        : libraryTrackMenuSubject(context, tracks, title: file.name);
    List<List<ContextMenuAction>> more() => [
      if (!isDesktopPlatform && findable && !reading)
        [collectionFindAction(context, _openFind)],
      if (tracks.isNotEmpty) ...[
        [
          if (!isDesktopPlatform && canShuffle)
            ContextMenuAction(
              icon: Icons.shuffle,
              label: context.l10n.actionShuffle,
              kind: MenuKind.shuffle,
              onSelected: shuffleAll,
            ),
          ...listQueueActions(
            context,
            ref,
            () async => (media: media(), skipped: skipped),
          ),
        ],
        [
          ContextMenuAction(
            icon: Icons.playlist_add,
            label: context.l10n.folderPlaylistSave,
            kind: MenuKind.asks,
            onSelected: () => _saveAsPlaylist(tracks),
          ),
          if (!isDesktopPlatform && canTransfer)
            ContextMenuAction(
              icon: Icons.usb_rounded,
              label: context.l10n.deviceTransfer,
              kind: MenuKind.send,
              hosted: true,
              onSelected: transfer,
            ),
        ],
      ],
    ];
    final header = _find.isOpen && !isDesktopPlatform
        ? CollectionFindBar(find: _find, title: file.name, onClose: _closeFind)
        : AppSliverHeader.page(
            title: file.name,
            actions: isDesktopPlatform
                ? [
                    if (findable)
                      CollectionFindField(find: _find, title: file.name),
                    if (canTransfer)
                      AppIconButton(
                        icon: const Icon(Icons.usb_rounded),
                        tooltip: context.l10n.deviceTransfer,
                        onPressed: transfer,
                      ),
                    if (canShuffle)
                      AppIconButton(
                        icon: const Icon(Icons.shuffle),
                        tooltip: context.l10n.actionShuffle,
                        onPressed: shuffleAll,
                      ),
                    AppIconButton(
                      icon: const Icon(Icons.play_arrow_rounded),
                      tooltip: context.l10n.tooltipPlay,
                      onPressed: ready ? playAll : null,
                    ),
                    if (ready)
                      Builder(
                        builder: (button) => CompactMenuPress(
                          builder: (context, onPressed) => AppIconButton(
                            icon: const Icon(Icons.more_horiz),
                            tooltip: MaterialLocalizations.of(
                              context,
                            ).showMenuTooltip,
                            onPressed: onPressed,
                          ),
                          onOpen: () => showHeaderMenu(
                            button,
                            groups: more(),
                            subject: subject,
                          ),
                        ),
                      ),
                  ]
                : [
                    HeaderToolbarGroup(
                      children: [
                        HeaderCircleButton(
                          icon: Icons.play_arrow_rounded,
                          tooltip: context.l10n.tooltipPlay,
                          onPressed: ready ? playAll : null,
                        ),
                        if (ready)
                          HeaderMoreButton(groups: more, subject: subject),
                      ],
                    ),
                  ],
          );
    // Empty while the file is read, so the songs do not start higher.
    Widget countLine(String text) => SliverToBoxAdapter(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 20 + inset, vertical: 12),
        child: RollingCountText(
          text,
          style: album
              ? theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                )
              : null,
        ),
      ),
    );
    final scaffold = CollectionScaffold(
      scrollController: _scroll,
      isSelectionMode: false,
      onExitSelectionMode: () {},
      rowsHoldPlayer: true,
      appBar: header,
      slivers: fadeLoadedState(
        context,
        loading: contents.isLoading,
        key: const ValueKey('folder-playlist-state'),
        [
          if (contents.isLoading) ...[
            if (album) countLine(''),
            SliverToBoxAdapter(
              child: album
                  ? Padding(
                      padding: EdgeInsets.symmetric(horizontal: inset),
                      child: const AlbumTrackListSkeleton(itemCount: 8),
                    )
                  : const Center(child: AppLoadingIndicator()),
            ),
          ] else if (contents.hasError)
            SliverToBoxAdapter(
              child: ErrorCard(
                error: context.l10n.folderPlaylistReadFailed,
                colorScheme: Theme.of(context).colorScheme,
                onRetry: () => ref.invalidate(folderPlaylistsProvider),
              ),
            )
          // A phone's results start right under its Find bar.
          else if (contents.value case final data? when !_find.isOpen)
            countLine(
              [
                context.l10n.tracksCount(tracks.length),
                if (data.missing > 0)
                  context.l10n.folderPlaylistMissing(data.missing),
                if (data.ambiguous > 0)
                  context.l10n.folderPlaylistAmbiguous(data.ambiguous),
              ].join(' · '),
            ),
          if (findRows != null && findRows.isEmpty)
            const CollectionFindNoMatch(),
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: inset),
            sliver: SliverList.builder(
              itemCount: shown,
              itemBuilder: (context, row) {
                // A found song keeps its number and plays on from there.
                final index = whole(row);
                final track = tracks[index];
                return TrackCardSegment.at(
                  index: row,
                  count: shown,
                  child: DesktopContextMenuRegion(
                    touch: true,
                    onContextMenu: (position) => showLibrarySongMenu(
                      context,
                      ref,
                      track,
                      position,
                      onPlay: () => play(index),
                    ),
                    child: SongDragSource(
                      drag: SongDrag.single(track),
                      child: TrackCard(
                        leadingWidth: 32,
                        leading: SizedBox(
                          width: 32,
                          child: Center(
                            child: Text(
                              '${index + 1}',
                              style: album
                                  ? theme.textTheme.bodyMedium?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                      fontWeight: FontWeight.w500,
                                    )
                                  : null,
                            ),
                          ),
                        ),
                        title: track.trackName,
                        subtitle: Text(track.artistName),
                        style: collectionTrackCardStyle(context),
                        onTap: () => play(index),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
    return PopScope(
      canPop: !_find.isOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _find.isOpen) _closeFind();
      },
      child: scaffold,
    );
  }
}
