import 'dart:math';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/controllers/local_track_batch_actions.dart';
import 'package:mornye/controllers/selection_mode_mixin.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/home_pin.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/library_directory_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/library_directory_screen.dart';
import 'package:mornye/screens/settings/library_settings_page.dart';
import 'package:mornye/screens/track_metadata_screen.dart';
import 'package:mornye/services/batch_track_actions.dart';
import 'package:mornye/services/library_directory_index.dart';
import 'package:mornye/services/library_search.dart' show LibrarySearchQuery;
import 'package:mornye/services/local_track_redownload_service.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/file_access.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/utils/reveal_in_file_manager.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/album_track_tile.dart' show AlbumTrackPlayButton;
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_refresh_indicator.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/collection_find.dart';
import 'package:mornye/widgets/track_artwork_thumbnail.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_selection.dart';
import 'package:mornye/widgets/desktop/detail_header.dart';
import 'package:mornye/widgets/desktop/hover_play_button.dart';
import 'package:mornye/widgets/desktop/library_track_menu.dart';
import 'package:mornye/widgets/desktop/reveal_action.dart';
import 'package:mornye/widgets/desktop/song_drag.dart';
import 'package:mornye/widgets/desktop/track_table.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/expressive_pressable.dart' show PhonePressable;
import 'package:mornye/widgets/header_toolbar_actions.dart'
    show HeaderToolbarActions;
import 'package:mornye/widgets/home_pin_action.dart';
import 'package:mornye/widgets/library_selection_playback_actions.dart';
import 'package:mornye/widgets/network_offline_actions.dart';
import 'package:mornye/widgets/library_track_selection_bar.dart';
import 'package:mornye/widgets/loaded_sliver_fade_in.dart' show fadeLoadedState;
import 'package:mornye/widgets/local_library_artwork_builder.dart';
import 'package:mornye/widgets/playlist_picker_sheet.dart';
import 'package:mornye/widgets/queue_swipe.dart';
import 'package:mornye/widgets/selection_bottom_bar.dart';
import 'package:mornye/widgets/shelf_tile_ink.dart';
import 'package:mornye/widgets/sliver_layout_info_builder.dart';
import 'package:mornye/widgets/song_row_tap.dart';
import 'package:mornye/widgets/track_card.dart';
import 'package:mornye/widgets/tv_navigation.dart';

/// One Library folder: its path and counts, Play and Shuffle over every
/// song under it, the folders inside it, then its own songs. Without
/// [folderKey] it shows the folder the Folders index opens on.
///
/// Songs keep the Library's actions: long-press selection with the Library
/// selection bar on phones, the song table with click selection and the
/// right-click menu on desktop. Desktop also opens a folder under the album
/// pages' header and shows the folders inside it as a grid of covers;
/// Mornye on a computer lists them as compact rows under a header without
/// artwork.
class LibraryDirectoryView extends ConsumerStatefulWidget {
  const LibraryDirectoryView({
    super.key,
    this.folderKey,
    this.showHeader = true,
  });

  final String? folderKey;

  /// False inside the Material Library pager, which has its own header.
  final bool showHeader;

  @override
  ConsumerState<LibraryDirectoryView> createState() =>
      _LibraryDirectoryViewState();
}

/// Keep the same display order while the folder and Find results stay put.
/// Browsing a large folder only reads the songs needed by visible rows.
class _FolderSongs {
  _FolderSongs(this.items, this.rows);

  final List<UnifiedLibraryItem> items;
  final List<int>? rows;
  late final shown = collectionFindShown(items, rows);
  late final ids = [for (final item in shown) item.id];
  late final _positions = {for (final (i, id) in ids.indexed) id: i};

  // Details pages through one kind of record, in the full folder order.
  // Build that list on the first tap and stop at the first mixed row.
  late final local = _records((item) => item.localItem);
  late final downloads = _records((item) => item.historyItem);

  List<T>? _records<T extends Object>(T? Function(UnifiedLibraryItem) read) {
    final records = <T>[];
    for (final item in items) {
      final record = read(item);
      if (record == null) return null;
      records.add(record);
    }
    return records;
  }

  List<UnifiedLibraryItem> selected(Set<String> selectedIds) {
    if (selectedIds.isEmpty) return const [];
    // A small selection follows folder order even when tapped in reverse.
    // Keep the linear walk for bulk selections and any repeated ids.
    if (selectedIds.length * 2 >= shown.length ||
        _positions.length != shown.length) {
      return [
        for (final item in shown)
          if (selectedIds.contains(item.id)) item,
      ];
    }
    final indices = [for (final id in selectedIds) ?_positions[id]]..sort();
    return [for (final i in indices) shown[i]];
  }
}

class _LibraryDirectoryViewState extends ConsumerState<LibraryDirectoryView>
    with SelectionModeMixin<LibraryDirectoryView> {
  final SelectionOverlayController _selectionOverlay =
      SelectionOverlayController();

  /// Hidden while a sheet or dialog opened from the bar is on screen.
  bool _suppressSelectionBar = false;

  /// The folder's own songs as last built, for the selection and the bar.
  _FolderSongs _songs = _FolderSongs(const [], null);
  int _detailsRequest = 0;
  List<UnifiedLibraryItem> get _items => _songs.items;

  /// Find narrows the folders by name and the songs by title, artists and
  /// album; Play and the counts keep everything.
  final _find = CollectionFind();
  final _songFinder = CollectionFindMatcher<UnifiedLibraryItem>(
    (item) =>
        collectionFindSongText(item.trackName, item.artistName, item.albumName),
  );
  final _folderFinder = CollectionFindMatcher<String>((title) => title);

  /// The shown titles of the last folder list, so Find lowers them once.
  (List<LibraryDirectory>, bool, List<String>)? _folderTitles;

  /// The desktop table's rows Find shows, kept while its words stay.
  (List<TrackTableRow>, List<int>, List<TrackTableRow>)? _shownTable;

  /// Keep the desktop table rows while the list and quality label mode stay
  /// the same, so a click does not walk every song again.
  (
    List<UnifiedLibraryItem>,
    String,
    List<TrackTableRow>,
    Map<String, UnifiedLibraryItem>,
  )?
  _table;

  bool _starting = false;

  @override
  void initState() {
    super.initState();
    _find.addListener(_findChanged);
  }

  @override
  void dispose() {
    _selectionOverlay.dispose();
    _find.dispose();
    super.dispose();
  }

  void _findChanged() => setState(() {});

  /// A phone's Find bar takes the header's place, over the list's start.
  void _openFind() {
    _scrollToTop();
    _find.open();
  }

  /// The header and every row come back, from the top.
  void _closeFind() {
    _scrollToTop();
    _find.close();
  }

  /// The page scrolls on the route's primary controller on a phone.
  void _scrollToTop() {
    final controller = PrimaryScrollController.maybeOf(context);
    if (controller != null && controller.positions.length == 1) {
      controller.jumpTo(0);
    }
  }

  /// A row's title: its name, or for a top-level entry of several volumes
  /// its path.
  String _folderTitle(LibraryDirectory parent, LibraryDirectory folder) =>
      parent.key.isEmpty ? folder.path : folder.name;

  /// What Find reads of each folder: the title it shows, which a Material
  /// computer's grid gives as the name alone.
  List<String> _folderTitlesOf(LibraryDirectory parent) {
    final names = isDesktopPlatform && !context.isMornye;
    final cached = _folderTitles;
    if (cached != null &&
        identical(cached.$1, parent.folders) &&
        cached.$2 == names) {
      return cached.$3;
    }
    final titles = [
      for (final folder in parent.folders)
        names ? folder.name : _folderTitle(parent, folder),
    ];
    _folderTitles = (parent.folders, names, titles);
    return titles;
  }

  List<UnifiedLibraryItem> get _selectedItems => _songs.selected(selectedIds);

  void _finishSelectionAction() {
    if (!mounted) return;
    _suppressSelectionBar = false;
    exitSelectionMode();
    ref.invalidate(libraryDirectoryIndexProvider);
  }

  void _hideSelectionBar() {
    _suppressSelectionBar = true;
    _selectionOverlay.hide();
  }

  Future<void> _restoreSelectionBar({Duration delay = Duration.zero}) async {
    // Wait out the sheet or dialog exit so the bar does not cover it.
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    _suppressSelectionBar = false;
    if (mounted) setState(() {});
  }

  void _syncSelectionBar() {
    if (!mounted) return;
    if (!showsSelectionBar || _suppressSelectionBar) {
      _selectionOverlay.hide();
      return;
    }
    _selectionOverlay.show(context, _buildSelectionBar);
  }

  Widget _buildSelectionBar(BuildContext _) {
    final items = _selectedItems;
    // Select all takes the songs Find shows.
    final shown = _songs.shown;
    final allSelected = shown.isNotEmpty && items.length == shown.length;
    final flacEligible = items.every((item) => item.localItem != null)
        ? items
              .map((item) => item.localItem!)
              .where(LocalTrackRedownloadService.isFlacUpgradeEligible)
              .toList(growable: false)
        : const <LocalLibraryItem>[];
    return LibraryTrackSelectionBar(
      playbackActions: LibrarySelectionPlaybackActions(
        items: items,
        onClose: exitSelectionMode,
      ),
      selectedCount: items.length,
      allSelected: allSelected,
      onClose: exitSelectionMode,
      onToggleSelectAll: allSelected
          ? exitSelectionMode
          : () => selectAll(shown.map((item) => item.id)),
      bottomPadding: MediaQuery.paddingOf(context).bottom,
      flacEligibleCount: flacEligible.length,
      onQueueFlac: () => queueLocalTracksAsFlac(
        context,
        ref,
        flacEligible,
        isActive: () => mounted,
        onComplete: exitSelectionMode,
      ),
      onReEnrich: (task) => _reEnrich(items, task),
      onConvert: () => showBatchConvertSheet(
        context,
        ref,
        items,
        onExitSelectionMode: _finishSelectionAction,
        onSheetOpen: _hideSelectionBar,
        onSheetClosed: (_) =>
            _restoreSelectionBar(delay: const Duration(milliseconds: 260)),
      ),
      onReplayGain: ({required remove}) => runBatchReplayGain(
        context,
        items,
        remove: remove,
        onExitSelectionMode: exitSelectionMode,
        onConfirmOpen: _hideSelectionBar,
        onConfirmClosed: (confirmed) => _restoreSelectionBar(
          delay: confirmed ? Duration.zero : const Duration(milliseconds: 220),
        ),
      ),
      onDelete: () => _delete(items),
    );
  }

  Future<void> _reEnrich(List<UnifiedLibraryItem> items, ReEnrichTask task) =>
      reEnrichLibraryTracks(
        context,
        ref,
        items,
        task: task,
        isActive: () => mounted,
        onSelectionHide: () async => _hideSelectionBar(),
        onSelectionRestore: _restoreSelectionBar,
        onComplete: _finishSelectionAction,
      );

  Future<void> _delete(List<UnifiedLibraryItem> items) => deleteLibraryTracks(
    context,
    ref,
    items,
    isActive: () => mounted,
    onComplete: _finishSelectionAction,
  );

  PlaybackRowKey _playbackKey(UnifiedLibraryItem item) => (
    id: item.historyItem?.id ?? item.localItem?.id ?? item.id,
    path: item.filePath,
  );

  PlayableMedia _media(UnifiedLibraryItem item) => item.localItem != null
      ? playableFromLocal(item.localItem!)
      : playableFromHistory(item.historyItem!);

  /// Plays [items] from [start], or from the top, or shuffled. Another app
  /// would play a CUE track's whole audio file, so the external player
  /// leaves CUE tracks out until they are split.
  Future<void> _play(
    List<UnifiedLibraryItem> items, {
    UnifiedLibraryItem? start,
    bool shuffle = false,
  }) async {
    final external = ref.read(settingsProvider).playerMode != 'internal';
    bool refused(UnifiedLibraryItem item) =>
        external && isCueVirtualPath(item.filePath);
    if (start != null && refused(start)) {
      showAppSnackBar(
        context,
        content: Text(
          context.l10n.trackCueSplitFirst(context.l10n.cueSplitButton),
        ),
      );
      return;
    }
    final playable = items
        .where((item) => item.filePath.trim().isNotEmpty && !refused(item))
        .toList(growable: false);
    if (playable.isEmpty) {
      // A folder of CUE tracks alone would start nothing without a word.
      if (items.any(refused)) {
        showAppSnackBar(
          context,
          content: Text(
            context.l10n.trackCueSplitFirst(context.l10n.cueSplitButton),
          ),
        );
      }
      return;
    }
    final index = start != null
        ? max(0, playable.indexWhere((item) => item.id == start.id))
        : shuffle
        ? Random().nextInt(playable.length)
        : 0;
    try {
      if (start == null) {
        await ref.read(musicPlayerControllerProvider).setShuffle(shuffle);
      }
      await ref
          .read(playbackProvider.notifier)
          .playMediaQueue(
            playable.map(_media),
            startIndex: index,
            externalPath: playable[index].filePath,
          );
    } catch (error) {
      if (mounted) showCannotOpenFileSnackBar(context, error);
    }
  }

  /// Plays every song under [folder]: its own songs, then each folder below.
  Future<void> _playFolder(
    LibraryDirectory folder, {
    bool shuffle = false,
  }) async {
    if (_starting) return;
    _starting = true;
    try {
      final items = await ref.read(libraryDirectoryItemsLoaderProvider)(
        folder.allTracks,
      );
      if (mounted) await _play(items, shuffle: shuffle);
    } catch (error) {
      if (mounted) showCannotOpenFileSnackBar(context, error);
    } finally {
      _starting = false;
    }
  }

  /// Adds every song under [folder] to a playlist the user picks.
  Future<void> _addFolderToPlaylist(LibraryDirectory folder) async {
    try {
      final items = await ref.read(libraryDirectoryItemsLoaderProvider)(
        folder.allTracks,
      );
      if (!mounted || items.isEmpty) return;
      await showAddTracksToPlaylistSheet(
        Navigator.of(context, rootNavigator: true).context,
        ref,
        [for (final item in items) item.toTrack()],
      );
    } catch (error) {
      if (mounted) showCannotOpenFileSnackBar(context, error);
    }
  }

  void _openFolder(LibraryDirectory folder) {
    pushPage<void>(
      context,
      (_) => LibraryDirectoryScreen(folderKey: folder.key),
    );
  }

  Future<void> _openDetails(UnifiedLibraryItem item, {int? index}) async {
    final songs = _songs;
    final request = ++_detailsRequest;
    final page = ShellNavigationService.visibleTabPage(Navigator.of(context));
    await prepareTrackDetailsCover(
      context,
      item.filePath,
      fallback: item.localCoverPath ?? item.coverUrl,
    );
    if (!mounted ||
        request != _detailsRequest ||
        !identical(songs, _songs) ||
        !TickerMode.getValuesNotifier(context).value.enabled ||
        page?.isCurrent == false) {
      return;
    }
    final local = item.localItem == null ? null : songs.local;
    final downloads = item.historyItem == null ? null : songs.downloads;
    final position = local == null && downloads == null
        ? null
        : index ?? songs.items.indexWhere((entry) => entry.id == item.id);
    await pushPage<void>(
      context,
      (_) => TrackMetadataScreen(
        item: item.historyItem,
        localItem: item.localItem,
        localNavigationItems: local,
        historyNavigationItems: downloads,
        navigationIndex: position != null && position >= 0 ? position : null,
      ),
    );
  }

  Future<void> _showFolderMenu(LibraryDirectory folder, Offset position) async {
    final items = await ref.read(libraryDirectoryItemsLoaderProvider)(
      folder.allTracks,
    );
    if (!mounted) return;
    final l10n = context.l10n;
    final groups = libraryTrackMenuGroups(
      context,
      ref,
      items: items,
      onPlay: () => _play(items),
    );
    if (groups.isNotEmpty) {
      groups.first.insert(
        1,
        ContextMenuAction(
          icon: Icons.shuffle,
          label: l10n.actionShuffle,
          onSelected: () => _play(items, shuffle: true),
        ),
      );
    }
    await showContextMenu(
      context,
      position: position,
      title: folder.name,
      groups: [
        [
          ContextMenuAction(
            icon: Icons.folder_open_outlined,
            label: l10n.desktopMenuOpen,
            onSelected: () => _openFolder(folder),
          ),
          homePinMenuAction(
            context,
            ref,
            HomePin.folder(
              key: folder.key,
              name: folder.name,
              path: folder.path,
              cover: folder.cover,
              coverFile: folder.coverFile,
            ),
          ),
          ?revealMenuAction(context, folder.path),
        ],
        ...groups,
      ],
    );
  }

  Future<bool> _showSongMenu(UnifiedLibraryItem item, Offset position) {
    final items = _selectedItems;
    return showContextMenu(
      context,
      position: position,
      groups: libraryTrackMenuGroups(
        context,
        ref,
        items: items,
        onPlay: () => _play(_items, start: item),
        onOpenDetails: () => _openDetails(item),
        onDone: exitSelectionMode,
        onReEnrich: (task) => _reEnrich(items, task),
        onConvert: () => showBatchConvertSheet(
          context,
          ref,
          items,
          onExitSelectionMode: _finishSelectionAction,
        ),
        onDelete: () => _delete(items),
      ),
    );
  }

  String _summary(LibraryDirectory folder) => [
    if (folder.folders.isNotEmpty)
      context.l10n.libraryFolderCount(folder.folders.length),
    if (folder.trackCount > 0) context.l10n.queueTrackCount(folder.trackCount),
  ].join(' · ');

  @override
  Widget build(BuildContext context) {
    _showShuffle = ref.watch(playerUiEnabledProvider);
    final indexValue = ref.watch(libraryDirectoryIndexProvider);
    final index = indexValue.value;
    final key = widget.folderKey;
    final folder = index == null
        ? null
        : (key == null ? index.root : index[key]);
    final title = key == null || folder == null
        ? context.l10n.libraryFolders
        : folder.name;
    // A folder that lost its songs keeps no selectable rows.
    if (folder == null || folder.trackCount == 0) {
      _songs = _FolderSongs(const [], null);
      slideSelectIds = const [];
      pruneSelection(const {});
    }
    final fileList = context.isMornye && isDesktopPlatform;
    // A folder opened on desktop takes the album pages' header; Mornye on a
    // computer gives every folder, the top one too, its compact form.
    final detailHeader =
        isDesktopPlatform &&
        widget.showHeader &&
        (key != null || fileList) &&
        folder != null &&
        folder.trackCount > 0;
    // The Library pager has a search of its own.
    final findable =
        widget.showHeader &&
        folder != null &&
        folder.trackCount > 0 &&
        folder.folders.length + folder.tracks.length > 1;
    final findOpen = findable && _find.isOpen && !isDesktopPlatform;
    final findField = findable && isDesktopPlatform
        ? CollectionFindField(find: _find, title: title)
        : null;
    final List<Widget> body;
    if (folder != null && folder.trackCount > 0) {
      body = _buildFolder(
        context,
        folder,
        summary: !detailHeader && !findOpen,
        query: findable ? _find.query : null,
      );
    } else if (index == null && indexValue.hasError) {
      body = [
        SliverFillRemaining(
          hasScrollBody: false,
          child: fileList
              ? _QuietNote(
                  title: context.l10n.libraryFoldersLoadFailed,
                  actionLabel: context.l10n.dialogRetry,
                  onAction: () => ref.invalidate(libraryDirectoryIndexProvider),
                )
              : materialPhoneLayout(context)
              ? ErrorCard(
                  error: context.l10n.libraryFoldersLoadFailed,
                  colorScheme: Theme.of(context).colorScheme,
                  onRetry: () => ref.invalidate(libraryDirectoryIndexProvider),
                )
              : EmptyState(
                  icon: Icons.error_outline,
                  title: context.l10n.libraryFoldersLoadFailed,
                  action: ExpressiveButton(
                    text: true,
                    icon: const Icon(Icons.refresh),
                    onPressed: () =>
                        ref.invalidate(libraryDirectoryIndexProvider),
                    child: Text(context.l10n.dialogRetry),
                  ),
                ),
        ),
      ];
    } else if (index == null) {
      body = const [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(child: AppLoadingIndicator()),
        ),
      ];
    } else {
      body = [
        SliverFillRemaining(
          hasScrollBody: false,
          child: fileList
              ? _QuietNote(
                  title: key == null
                      ? context.l10n.libraryFoldersEmptyTitle
                      : context.l10n.libraryFolderMissing,
                  message: key == null
                      ? context.l10n.libraryFoldersEmptyMessage
                      : null,
                )
              : key == null
              ? EmptyState(
                  icon: Icons.folder_outlined,
                  title: context.l10n.libraryFoldersEmptyTitle,
                  message: context.l10n.libraryFoldersEmptyMessage,
                  // A phone also opens the settings the note names.
                  action: materialPhoneLayout(context)
                      ? ExpressiveButton(
                          tonal: true,
                          onPressed: () => pushPage<void>(
                            context,
                            (_) => const LibrarySettingsPage(),
                          ),
                          icon: const Icon(Icons.create_new_folder_outlined),
                          child: Text(context.l10n.libraryOpenSettings),
                        )
                      : null,
                )
              : EmptyState(
                  icon: Icons.folder_off_outlined,
                  title: context.l10n.libraryFolderMissing,
                ),
        ),
      ];
    }
    if (showsSelectionBar || _selectionOverlay.isVisible) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncSelectionBar());
    }
    final scrollView = CustomScrollView(
      key: PageStorageKey('library-folder:${key ?? ''}'),
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        if (findOpen)
          CollectionFindBar(find: _find, title: title, onClose: _closeFind)
        else if (detailHeader)
          ..._desktopHeader(context, folder, findField)
        else if (widget.showHeader)
          AppSliverHeader.page(
            title: title,
            actions: findField != null
                ? [findField]
                : findable
                ? [
                    HeaderToolbarActions(
                      actions: (context, _) => [
                        collectionFindAction(context, _openFind),
                      ],
                    ),
                  ]
                : null,
          ),
        AppRefreshIndicator.sliver(),
        ...fadeLoadedState(
          context,
          body,
          loading: index == null && !indexValue.hasError,
          key: const ValueKey('library-folders-state'),
          delayLoading: true,
        ),
        // Same reserve as the Library list, so the last rows can scroll
        // clear of the selection bar; desktop pages scroll under the
        // floating player.
        if (showsSelectionBar)
          const SliverToBoxAdapter(child: SizedBox(height: 100))
        else if (isDesktopPlatform)
          const SliverToBoxAdapter(
            child: SizedBox(height: desktopDetailBottomInset),
          ),
        const NavBarSliverSpacer(),
      ],
    );
    final items = _items;
    final shown = _songs.shown;
    return PopScope(
      canPop: !isSelectionMode && !findOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        // A selection ends first, then Find.
        if (isSelectionMode) {
          exitSelectionMode();
        } else if (findOpen) {
          _closeFind();
        }
      },
      child: DesktopListScope(
        onSelectAll: shown.isEmpty
            ? null
            : () => selectAll(shown.map((item) => item.id)),
        onClearSelection: isSelectionMode ? exitSelectionMode : null,
        onDelete: isSelectionMode ? () => _delete(_selectedItems) : null,
        onActivate: () {
          final anchor = items
              .where((item) => item.id == selectionAnchorId)
              .firstOrNull;
          if (anchor != null) _play(items, start: anchor);
        },
        // Folder and song rows have no flying covers. A route change can
        // skip the folder tree when looking for a Hero.
        child: HeroMode(
          enabled: false,
          child: AppRefreshIndicator(
            onRefresh: () async {
              ref.invalidate(libraryDirectoryIndexProvider);
              await ref.read(libraryDirectoryIndexProvider.future);
            },
            child: scrollView,
          ),
        ),
      ),
    );
  }

  /// Read in build: the header builds its actions in a layout callback.
  bool _showShuffle = true;

  /// Play, Shuffle and, on desktop, Add to Playlist over every song under
  /// [folder].
  Widget _playActions(LibraryDirectory folder) => AlbumPlayActions(
    playLabel: context.l10n.tooltipPlay,
    shuffleTooltip: context.l10n.actionShuffle,
    onPlay: () => _playFolder(folder),
    onShuffle: () => _playFolder(folder, shuffle: true),
    showShuffle: _showShuffle,
    onAddToPlaylist: () => _addFolderToPlaylist(folder),
    onDownload: !folder.key.startsWith('network://')
        ? null
        : () async {
            final items = await ref.read(libraryDirectoryItemsLoaderProvider)(
              folder.allTracks,
            );
            if (mounted) await saveNetworkOffline(context, ref, items);
          },
  );

  /// The album pages' desktop header: the folder's cover, name and path,
  /// its counts and the folder-wide actions.
  /// Mornye on a computer drops the artwork for a file list's header: the
  /// name, a quiet path line, the counts and the album pages' capsules.
  List<Widget> _desktopHeader(
    BuildContext context,
    LibraryDirectory folder,
    Widget? findField,
  ) {
    final fileList = context.isMornye;
    final top = widget.folderKey == null;
    // A volume's top folder is already named by its path; the top view
    // names the path under its own title.
    final showPath =
        folder.key.isNotEmpty && (top ? fileList : folder.name != folder.path);
    return desktopDetailHeaderSlivers(
      context,
      title: top ? context.l10n.libraryFolders : folder.name,
      // A sidebar's root page has nothing to go back to.
      leading: SidebarRootPage.of(context) ? const SizedBox.shrink() : null,
      artwork: fileList
          ? null
          : (context, size) =>
                _FolderArtwork(folder: folder, size: size, radius: 0),
      paletteSource: folder.cover,
      subtitle: !showPath
          ? null
          // Built inside the header, so Material reads its artwork scheme.
          : Builder(
              builder: (header) => Padding(
                padding: EdgeInsets.only(top: fileList ? 2 : 0),
                child: _FolderPath(
                  path: folder.path,
                  style: fileList
                      ? TextStyle(
                          fontSize: 12,
                          height: 15 / 12,
                          color: Theme.of(header).colorScheme.onSurfaceVariant,
                        )
                      : Theme.of(header).textTheme.titleMedium?.copyWith(
                          color: Theme.of(header).colorScheme.onSurfaceVariant,
                        ),
                ),
              ),
            ),
      meta: HeaderMetaRow(
        items: [
          if (folder.folders.isNotEmpty)
            HeaderMetaItem(
              context.l10n.libraryFolderCount(folder.folders.length),
            ),
          HeaderMetaItem(context.l10n.queueTrackCount(folder.trackCount)),
        ],
      ),
      actions: _playActions(folder),
      toolbarSearch: findField,
    );
  }

  /// [query] narrows the folders and songs shown, while Find is offered.
  List<Widget> _buildFolder(
    BuildContext context,
    LibraryDirectory folder, {
    required bool summary,
    LibrarySearchQuery? query,
  }) {
    final tokens = context.tokens;
    final mornye = context.isMornye;
    final desktop = isDesktopPlatform;
    final fileList = mornye && desktop;
    final inset = wideListInset(context);
    // Desktop lines up with the detail header's artwork, Mornye on a
    // computer with the song table's covers, as a playlist's headings do.
    final gutter =
        (fileList
            ? TrackTableLayout.titleStartFor(context)
            : mornye || desktop
            ? 20.0
            : tokens.gapLg) +
        inset;
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    final songsValue = folder.tracks.isEmpty
        ? null
        : ref.watch(libraryDirectoryTracksProvider(folder.key));
    final items = songsValue?.value ?? const <UnifiedLibraryItem>[];
    // Where the shown folders and songs stand in their whole lists.
    final folderRows = query == null || query.terms.isEmpty
        ? null
        : _folderFinder.rows(_folderTitlesOf(folder), query);
    final songRows = query == null ? null : _songFinder.rows(items, query);
    final folders = collectionFindShown(folder.folders, folderRows);
    if (items.isEmpty ||
        !identical(items, _items) ||
        !identical(songRows, _songs.rows)) {
      _songs = _FolderSongs(items, songRows);
      slideSelectIds = const [];
      if ((songsValue == null || songsValue.hasValue) &&
          (isSelectionMode || selectedIds.isNotEmpty)) {
        slideSelectIds = _songs.ids;
        pruneSelection(slideSelectIds.toSet());
      }
    }
    final shownItems = _songs.shown;
    final filtering = folderRows != null;
    final songsShown = filtering
        ? shownItems.isNotEmpty
        : folder.tracks.isNotEmpty;
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (folder.key.isNotEmpty)
          Text(
            folder.path,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        Text(
          _summary(folder),
          style: textTheme.bodyMedium?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
    // Desktop names the folders and the songs when a folder holds both.
    final sectionTitles = desktop && folders.isNotEmpty && songsShown;
    Widget sectionTitle(String text, {bool first = false}) =>
        SliverToBoxAdapter(
          child: Padding(
            // Mornye on a computer sets Home's 15 pt section titles.
            padding: fileList
                ? EdgeInsetsDirectional.fromSTEB(
                    gutter,
                    first ? 0 : 26,
                    gutter,
                    4,
                  )
                : EdgeInsetsDirectional.fromSTEB(
                    gutter,
                    tokens.gapLg,
                    gutter,
                    tokens.gapMd,
                  ),
            child: fileList
                ? Semantics(
                    header: true,
                    child: Text(
                      text,
                      style: textTheme.titleMedium?.copyWith(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: colorScheme.onSurface,
                      ),
                    ),
                  )
                : Text(
                    text,
                    style: textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
          ),
        );
    return [
      if (summary)
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsetsDirectional.fromSTEB(
              gutter,
              widget.showHeader ? 0 : tokens.gapMd,
              gutter,
              tokens.gapMd,
            ),
            // Desktop keeps the actions beside the path, as a toolbar.
            child: desktop
                ? Row(
                    children: [
                      Expanded(child: details),
                      SizedBox(width: tokens.gapLg),
                      _playActions(folder),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      details,
                      SizedBox(height: tokens.gapMd),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 480),
                          child: _playActions(folder),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      if (sectionTitles) sectionTitle(context.l10n.libraryFolders, first: true),
      if (folders.isNotEmpty && fileList)
        _folderList(folder, folders, gutter)
      else if (folders.isNotEmpty && desktop)
        _folderGrid(folders, gutter)
      else if (folders.isNotEmpty)
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: inset),
          sliver: SliverList.builder(
            itemCount: folders.length,
            itemBuilder: (context, index) => TrackCardSegment.at(
              key: ValueKey('folder:${folders[index].key}'),
              index: index,
              count: folders.length,
              child: _folderRow(folder, folders[index]),
            ),
          ),
        ),
      if (sectionTitles)
        sectionTitle(context.l10n.searchSongs)
      else if (folders.isNotEmpty && songsShown)
        SliverToBoxAdapter(child: SizedBox(height: tokens.gapMd)),
      // Songs still loading may yet match, so the line waits for them.
      if (filtering &&
          folders.isEmpty &&
          shownItems.isEmpty &&
          (songsValue == null || songsValue.hasValue))
        const CollectionFindNoMatch(),
      ...fadeLoadedState(
        context,
        loading:
            songsValue != null && !songsValue.hasValue && !songsValue.hasError,
        key: const ValueKey('library-folder-songs-state'),
        [
          if (songsValue == null)
            const SliverToBoxAdapter(child: SizedBox.shrink())
          else if (!songsValue.hasValue && songsValue.hasError && fileList)
            SliverToBoxAdapter(
              child: _QuietNote(
                title: context.l10n.libraryFolderSongsLoadFailed,
                actionLabel: context.l10n.dialogRetry,
                onAction: () =>
                    ref.invalidate(libraryDirectoryTracksProvider(folder.key)),
              ),
            )
          else if (!songsValue.hasValue && songsValue.hasError)
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: gutter),
                child: materialPhoneLayout(context)
                    ? ErrorCard(
                        inline: true,
                        error: context.l10n.libraryFolderSongsLoadFailed,
                        colorScheme: colorScheme,
                        onRetry: () => ref.invalidate(
                          libraryDirectoryTracksProvider(folder.key),
                        ),
                      )
                    : Column(
                        children: [
                          Text(
                            context.l10n.libraryFolderSongsLoadFailed,
                            textAlign: TextAlign.center,
                            style: textTheme.bodyMedium?.copyWith(
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                          SizedBox(height: tokens.gapSm),
                          ExpressiveButton(
                            text: true,
                            icon: const Icon(Icons.refresh),
                            onPressed: () => ref.invalidate(
                              libraryDirectoryTracksProvider(folder.key),
                            ),
                            child: Text(context.l10n.dialogRetry),
                          ),
                        ],
                      ),
              ),
            )
          else if (!songsValue.hasValue)
            SliverToBoxAdapter(
              child: TrackListSkeleton(
                itemCount: min(folder.tracks.length, 8),
                underHeader: false,
              ),
            )
          // No song matches: the table's column header goes too.
          else if (filtering && shownItems.isEmpty)
            const SliverToBoxAdapter(child: SizedBox.shrink())
          else if (isDesktopPlatform)
            _songTable(context, items, songRows, numbered: fileList)
          else
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: inset),
              sliver: SliverList.builder(
                itemCount: shownItems.length,
                itemBuilder: (context, index) {
                  final item = shownItems[index];
                  return TrackCardSegment.at(
                    key: ValueKey(item.id),
                    index: index,
                    count: shownItems.length,
                    child: slideSelectRow(
                      item.id,
                      // A found song plays on through every song here.
                      _songRow(context, items, item, songRows?[index] ?? index),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    ];
  }

  /// Mornye on a computer lists folders as a file list: compact rows with a
  /// gray folder glyph or a small cover, the counts at the end and More.
  Widget _folderList(
    LibraryDirectory parent,
    List<LibraryDirectory> folders,
    double gutter,
  ) => SliverList.builder(
    itemCount: folders.length,
    itemBuilder: (context, index) {
      final folder = folders[index];
      return _DesktopFolderRow(
        key: ValueKey('folder:${folder.key}'),
        gutter: gutter,
        leading: _FolderArtwork(
          folder: folder,
          size: _DesktopFolderRow.cover,
          radius: 4,
          bareGlyph: true,
        ),
        title: _folderTitle(parent, folder),
        counts: _summary(folder),
        onOpen: () => _openFolder(folder),
        onMenu: (position) => _showFolderMenu(folder, position),
      );
    },
  );

  /// Desktop shows folders as a grid of covers like the album grids: Play
  /// on hover, the folder menu on right click.
  Widget _folderGrid(List<LibraryDirectory> folders, double gutter) {
    final spacing = context.isMornye ? 20.0 : 12.0;
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: gutter),
      sliver: SliverLayoutInfoBuilder(
        select: (constraints) => constraints.crossAxisExtent,
        builder: (context, crossAxisExtent) {
          // Cells of up to 180, as in the Library album grid.
          final columns = max(2, (crossAxisExtent / (180 + spacing)).ceil());
          final width = (crossAxisExtent - spacing * (columns - 1)) / columns;
          final textHeight =
              MediaQuery.textScalerOf(context).scale(16) * 3.2 + 24;
          return SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: spacing,
              mainAxisSpacing: 16,
              mainAxisExtent: width + textHeight,
            ),
            itemCount: folders.length,
            itemBuilder: (context, index) => KeyedSubtree(
              key: ValueKey('folder:${folders[index].key}'),
              child: _folderTile(folders[index], width),
            ),
          );
        },
      ),
    );
  }

  Widget _folderTile(LibraryDirectory folder, double size) {
    final mornye = context.isMornye;
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    final tile = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox.square(
          dimension: size,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _FolderArtwork(
                folder: folder,
                size: size,
                radius: mornye ? 8 : 12,
              ),
              DesktopHoverPlayButton(
                tooltip: context.l10n.tooltipPlay,
                onPlay: () => _playFolder(folder),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          folder.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: mornye
              ? const TextStyle(fontSize: 16)
              : textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
        Text(
          _summary(folder),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: mornye
              ? TextStyle(fontSize: 14, color: colorScheme.onSurfaceVariant)
              : textTheme.bodySmall?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
        ),
      ],
    );
    void open() => _openFolder(folder);
    return Semantics(
      button: true,
      child: DesktopContextMenuRegion(
        touch: true,
        onContextMenu: (position) => _showFolderMenu(folder, position),
        // The refreshed Material tile gives under a press and lights on
        // hover, as a phone's album cell does; its ink ends at the caption.
        child: materialRefreshedLayout(context)
            ? Align(
                alignment: AlignmentDirectional.topStart,
                child: PhonePressable(
                  builder: (context, onPress) => ShelfTileInk(
                    onTap: open,
                    onHighlightChanged: onPress,
                    borderRadius: BorderRadius.circular(12),
                    child: tile,
                  ),
                ),
              )
            : TvTapTarget(
                behavior: HitTestBehavior.opaque,
                onTap: open,
                child: tile,
              ),
      ),
    );
  }

  Widget _folderRow(LibraryDirectory parent, LibraryDirectory folder) {
    // A phone's boxes match the Library's songs, with the page arrow.
    final plain = materialPhoneLayout(context);
    return TrackCard(
      style: collectionTrackCardStyle(context),
      dense: plain,
      leadingRadius: plain
          ? BorderRadius.circular(materialRowCoverRadius)
          : null,
      leading: plain
          ? _FolderArtwork(
              folder: folder,
              size: materialRowCoverSize,
              radius: materialRowCoverRadius,
            )
          : _FolderArtwork(folder: folder),
      leadingArtwork: folder.cover != null,
      title: _folderTitle(parent, folder),
      subtitle: Text(
        _summary(folder),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: plain
          ? const RowChevron()
          : const AppIcon.adaptive(Icons.chevron_right),
      onTap: isSelectionMode ? null : () => _openFolder(folder),
      onContextMenu: (position) => _showFolderMenu(folder, position),
    );
  }

  Widget _songRow(
    BuildContext context,
    List<UnifiedLibraryItem> items,
    UnifiedLibraryItem item,
    int index,
  ) {
    return Consumer(
      builder: (context, ref, _) {
        final qualityMode = ref.watch(
          settingsProvider.select((s) => s.libraryQualityLabelMode),
        );
        final quality = item.qualityForMode(qualityMode);
        final playback = ref.watch(
          mediaItemPlaybackUiProvider(_playbackKey(item)),
        );
        final VoidCallback play = playback.isCurrent
            ? () => ref
                  .read(musicPlayerControllerProvider)
                  .togglePlayPause(playback.isPlaying)
            : () => _play(items, start: item);
        void openDetails() => _openDetails(item, index: index);
        final plain = materialPhoneLayout(context);
        return TrackCard(
          style: collectionTrackCardStyle(context),
          dense: plain,
          leadingRadius: plain
              ? BorderRadius.circular(materialRowCoverRadius)
              : null,
          leading: _SongArtwork(
            item: item,
            size: plain ? materialRowCoverSize : context.tokens.coverList,
          ),
          leadingArtwork: true,
          title: item.trackName,
          subtitle: Text(
            [item.artistName, ?quality].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          isCurrent: playback.isCurrent,
          isPlaying: playback.isPlaying,
          trailing: SongRowButton(
            // A phone's box ends in the tonal circle of the Library rows.
            playButton: plain
                ? AlbumTrackPlayButton(
                    isPlaying: playback.isPlaying,
                    onPlay: play,
                  )
                : AppIconButton(
                    tooltip: playback.isPlaying
                        ? context.l10n.actionPause
                        : context.l10n.tooltipPlay,
                    icon: Icon(
                      playback.isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                    ),
                    onPressed: play,
                  ),
            onOpenDetails: openDetails,
          ),
          isSelectionMode: isSelectionMode,
          isSelected: selectedIds.contains(item.id),
          onTap: isSelectionMode
              ? () => toggleSelection(item.id)
              : songRowTap(ref, openDetails: openDetails, play: play),
          onLongPress: () {
            slideSelectIds = _songs.ids;
            holdToSelect(item.id);
          },
          onContextMenu: (position) =>
              showSelectionMenu(item.id, () => _showSongMenu(item, position)),
          queueSwipe: libraryItemQueueSwipe(ref, item),
        );
      },
    );
  }

  (List<TrackTableRow>, Map<String, UnifiedLibraryItem>) _tableRows(
    List<UnifiedLibraryItem> items,
    String qualityMode,
  ) {
    final cached = _table;
    if (cached != null &&
        identical(cached.$1, items) &&
        cached.$2 == qualityMode) {
      return (cached.$3, cached.$4);
    }
    final rows = [
      for (final (index, item) in items.indexed)
        TrackTableRow(
          id: item.id,
          number: index + 1,
          title: item.trackName,
          artist: item.artistName,
          album: item.albumName,
          quality: item.qualityForMode(qualityMode),
          duration: switch (item.historyItem?.duration ??
              item.localItem?.duration) {
            final seconds? when seconds > 0 => Duration(seconds: seconds),
            _ => null,
          },
          leading: _SongArtwork(item: item, size: 32),
          playback: mediaItemPlaybackUiProvider(_playbackKey(item)),
        ),
    ];
    final byId = {for (final item in items) item.id: item};
    _table = (items, qualityMode, rows, byId);
    return (rows, byId);
  }

  /// The song table; [numbered] leads with the playlists' row numbers.
  /// [shown] are the rows Find shows, which keep their numbers.
  Widget _songTable(
    BuildContext context,
    List<UnifiedLibraryItem> items,
    List<int>? shown, {
    bool numbered = false,
  }) {
    final qualityMode = ref.watch(
      settingsProvider.select((s) => s.libraryQualityLabelMode),
    );
    final (allRows, byId) = _tableRows(items, qualityMode);
    var rows = allRows;
    if (shown != null) {
      final cached = _shownTable;
      rows =
          cached != null &&
              identical(cached.$1, allRows) &&
              identical(cached.$2, shown)
          ? cached.$3
          : collectionFindShown(allRows, shown);
      _shownTable = (allRows, shown, rows);
    }
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: wideListInset(context)),
      sliver: SliverTrackTable(
        rows: rows,
        uniformRowHeight: true,
        columns: [
          if (numbered) TrackTableColumn.number,
          TrackTableColumn.title,
          TrackTableColumn.artist,
          TrackTableColumn.album,
          TrackTableColumn.quality,
          TrackTableColumn.duration,
        ],
        selectedIds: selectedIds,
        onSelect: applyDesktopClick,
        onActivate: (id) {
          final item = byId[id];
          if (item != null) _play(items, start: item);
        },
        songDrag: (id) =>
            SongDrag.libraryRow(id, songs: byId, selectedIds: selectedIds),
        onContextMenu: (id, position) {
          final item = byId[id];
          if (item == null) return;
          showSelectionMenu(id, () => _showSongMenu(item, position));
        },
      ),
    );
  }
}

/// The desktop header's folder path. A click shows the folder in the file
/// manager when it is on this computer; a server's path is plain text.
class _FolderPath extends StatelessWidget {
  const _FolderPath({required this.path, required this.style});

  final String path;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      path,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    if (!canRevealInFileManager(path)) return text;
    return Tooltip(
      message: revealInFileManagerLabel(context.l10n),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          key: const ValueKey('folder-path-reveal'),
          behavior: HitTestBehavior.opaque,
          onTap: () => revealWithFeedback(context, path),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: text),
              const SizedBox(width: 6),
              context.isMornye
                  ? AppIcon.adaptive(
                      revealInFileManagerIcon,
                      size: (style?.fontSize ?? 12) + 1,
                      color: style?.color,
                    )
                  : AppIcon(
                      revealInFileManagerIcon,
                      size: 16,
                      color: style?.color,
                    ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The cover of the folder's first song, or a folder glyph for a folder
/// whose songs have none or that only holds folders.
class _FolderArtwork extends StatelessWidget {
  const _FolderArtwork({
    required this.folder,
    this.size,
    this.radius = 8,
    this.bareGlyph = false,
  });

  final LibraryDirectory folder;

  /// The list cover size when null.
  final double? size;
  final double radius;

  /// A gray filled folder glyph on the page, as in a file list, in place
  /// of the glyph on a tonal square.
  final bool bareGlyph;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final size = this.size ?? context.tokens.coverList;
    Widget glyph(BuildContext context) => bareGlyph
        ? Center(
            child: Icon(
              CupertinoIcons.folder_fill,
              size: size * 0.68,
              color: colorScheme.onSurfaceVariant,
            ),
          )
        : ColoredBox(
            color: colorScheme.secondaryContainer,
            child: Center(
              child: AppIcon.adaptive(
                Icons.folder_outlined,
                size: min(size * 0.45, 72),
                color: colorScheme.onSecondaryContainer,
              ),
            ),
          );
    final cover = folder.cover;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox.square(
        dimension: size,
        child: cover == null
            ? glyph(context)
            : LocalOrNetworkCoverImage(
                url: cover,
                localCacheWidth: (size * MediaQuery.devicePixelRatioOf(context))
                    .round(),
                placeholder: glyph,
                songFile: folder.coverFile,
              ),
      ),
    );
  }
}

/// A folder of the Mornye desktop file list: a 44 pt row with a 32 pt glyph
/// or cover, a 13 pt name, gray counts at the end, a hairline from the
/// name, and More dots that take the accent while the pointer is on the
/// row, as Up Next's. A click opens the folder; More or a right click
/// opens its menu.
class _DesktopFolderRow extends StatefulWidget {
  const _DesktopFolderRow({
    super.key,
    required this.gutter,
    required this.leading,
    required this.title,
    required this.counts,
    required this.onOpen,
    required this.onMenu,
  });

  // The song table's 32 pt covers and 10 pt gap, so names line up with
  // the song titles below.
  static const double height = 44;
  static const double cover = 32;
  static const double _coverGap = 10;

  static const double _endGutter = TrackTableLayout.libraryGutter;

  final double gutter;
  final Widget leading;
  final String title;
  final String counts;
  final VoidCallback onOpen;
  final ValueChanged<Offset> onMenu;

  @override
  State<_DesktopFolderRow> createState() => _DesktopFolderRowState();
}

class _DesktopFolderRowState extends State<_DesktopFolderRow> {
  final _moreKey = GlobalKey();
  bool _hovered = false;

  void _openFromMore() {
    final box = _moreKey.currentContext?.findRenderObject();
    if (box is! RenderBox) return;
    widget.onMenu(box.localToGlobal(box.size.bottomLeft(Offset.zero)));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final type = Theme.of(context).textTheme;
    final textStart =
        widget.gutter + _DesktopFolderRow.cover + _DesktopFolderRow._coverGap;
    return Semantics(
      button: true,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: DesktopContextMenuRegion(
          onContextMenu: widget.onMenu,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onOpen,
            child: SizedBox(
              height: _DesktopFolderRow.height,
              child: Stack(
                children: [
                  PositionedDirectional(
                    start: textStart,
                    end: _DesktopFolderRow._endGutter,
                    bottom: 0,
                    height: 1,
                    child: ColoredBox(
                      color: scheme.onSurface.withValues(alpha: 0.15),
                    ),
                  ),
                  Padding(
                    padding: EdgeInsetsDirectional.only(
                      start: widget.gutter,
                      end: _DesktopFolderRow._endGutter - 8,
                    ),
                    child: Row(
                      children: [
                        SizedBox.square(
                          dimension: _DesktopFolderRow.cover,
                          child: widget.leading,
                        ),
                        const SizedBox(width: _DesktopFolderRow._coverGap),
                        Expanded(
                          child: Text(
                            widget.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: type.bodyMedium?.copyWith(
                              fontSize: 13,
                              height: 16 / 13,
                              color: scheme.onSurface,
                            ),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Text(
                          widget.counts,
                          maxLines: 1,
                          style: type.bodySmall?.copyWith(
                            fontSize: 12,
                            height: 15 / 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          key: _moreKey,
                          tooltip: MaterialLocalizations.of(
                            context,
                          ).showMenuTooltip,
                          style: IconButton.styleFrom(
                            fixedSize: const Size.square(28),
                            minimumSize: const Size.square(28),
                            padding: EdgeInsets.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            foregroundColor: _hovered
                                ? scheme.primary
                                : scheme.onSurfaceVariant,
                            overlayColor: Colors.transparent,
                          ),
                          icon: const Icon(CupertinoIcons.ellipsis, size: 17),
                          onPressed: _openFromMore,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A Mornye desktop empty or error state: a short centered gray line, a
/// quieter note under it and, when given, a small accent text button.
class _QuietNote extends StatelessWidget {
  const _QuietNote({
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final type = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                textAlign: TextAlign.center,
                style: type.bodyMedium?.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              if (message case final message?) ...[
                const SizedBox(height: 4),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: type.bodySmall?.copyWith(
                    fontSize: 12,
                    height: 16 / 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
              if (actionLabel case final label?) ...[
                const SizedBox(height: 8),
                TextButton(
                  onPressed: onAction,
                  style: TextButton.styleFrom(
                    foregroundColor: scheme.primary,
                    overlayColor: Colors.transparent,
                    textStyle: const TextStyle(fontSize: 13),
                    minimumSize: const Size(0, 22),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(label),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A song's artwork: the download's cover, or the scanned file's thumbnail,
/// with its embedded artwork recovered when either cannot load.
class _SongArtwork extends StatelessWidget {
  const _SongArtwork({required this.item, required this.size});

  final UnifiedLibraryItem item;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    Widget placeholder(BuildContext context) => ColoredBox(
      color: colorScheme.surfaceContainerHighest,
      child: Center(
        child: AppIcon.adaptive(
          Icons.music_note,
          size: size * 0.45,
          color: colorScheme.onSurfaceVariant,
        ),
      ),
    );
    Widget image(String? cover, {String? songFile}) =>
        cover == null || cover.isEmpty
        ? placeholder(context)
        : LocalOrNetworkCoverImage(
            url: cover,
            localCacheWidth: (size * MediaQuery.devicePixelRatioOf(context))
                .round(),
            placeholder: placeholder,
            songFile: songFile,
          );
    final local = item.localItem;
    return ClipRRect(
      borderRadius: BorderRadius.circular(
        size == materialRowCoverSize && materialPhoneLayout(context)
            ? materialRowCoverRadius
            : size > 40
            ? 8
            : 4,
      ),
      child: SizedBox.square(
        dimension: size,
        child: TrackArtworkThumbnail(
          source: item.historyItem?.originFilePath ?? item.filePath,
          title: item.trackName,
          artist: item.artistName,
          album: item.albumName,
          size: size,
          child: local == null
              ? image(item.coverUrl, songFile: item.filePath)
              : LocalLibraryArtworkBuilder(
                  coverPath: local.coverPath,
                  filePath: local.filePath,
                  builder: (context, cover) => image(cover),
                ),
        ),
      ),
    );
  }
}
