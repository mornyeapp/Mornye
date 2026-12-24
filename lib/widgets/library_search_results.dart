import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/controllers/local_track_batch_actions.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/library_search_provider.dart';
import 'package:mornye/providers/library_lyrics_search_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/library_hit_page.dart';
import 'package:mornye/screens/track_metadata_screen.dart';
import 'package:mornye/services/batch_track_actions.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/library_search.dart';
import 'package:mornye/services/local_track_redownload_service.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/album_track_tile.dart' show AlbumTrackPlayButton;
import 'package:mornye/widgets/app_choice_chip.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_album_grid.dart';
import 'package:mornye/widgets/desktop/desktop_media_row.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/desktop/hover_play_button.dart';
import 'package:mornye/widgets/desktop/library_track_menu.dart';
import 'package:mornye/widgets/desktop/song_drag.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/library_source_note.dart';
import 'package:mornye/widgets/library_track_selection_bar.dart';
import 'package:mornye/widgets/library_view_toggle.dart' show LibraryPill;
import 'package:mornye/widgets/library_selection_playback_actions.dart';
import 'package:mornye/widgets/queue_swipe.dart';
import 'package:mornye/widgets/selection_bottom_bar.dart';
import 'package:mornye/widgets/sliver_layout_info_builder.dart';
import 'package:mornye/widgets/song_row_tap.dart';
import 'package:mornye/widgets/track_card.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/expressive_button.dart';

/// Slivers shared by Material's Library and Mornye's Library/Songs screens.
/// Only the current query's provider families are watched; late results from
/// an earlier query cannot replace what the user is currently searching for.
class LibrarySearchResults extends ConsumerStatefulWidget {
  const LibrarySearchResults({
    super.key,
    required this.query,
    required this.onOpenArtist,
    this.shelves = false,
    this.songList,
    this.source,
  });

  final String query;
  final ValueChanged<String> onOpenArtist;

  /// The part of the Library searched, a `LibrarySource` value: the
  /// Library's own search follows the source its lists show.
  final String? source;

  /// The Library list a played song continues into, from the song on, as a
  /// tap in that list plays. Without it a song plays on its own.
  final LibrarySongListRequest? songList;

  /// Groups the overview into artists, albums and
  /// playlists in rows of artwork that scroll sideways, songs as rows, and
  /// no filter chips until a section header opens one kind.
  final bool shelves;

  @override
  ConsumerState<LibrarySearchResults> createState() =>
      _LibrarySearchResultsState();
}

class _LibrarySearchResultsState extends ConsumerState<LibrarySearchResults> {
  /// The largest overview page: a shelf in the cover layout.
  static const _overviewPageLimit = 20;

  LibrarySearchKind? _kind;
  int _pages = 1;
  int _playRequest = 0;
  int _detailsRequest = 0;

  // Long-pressed songs, keyed by UnifiedLibraryItem.id in selection order.
  // Only resolved records are kept, so every bar action sees real files.
  final Map<String, UnifiedLibraryItem> _selected = {};
  final SelectionOverlayController _selectionOverlay =
      SelectionOverlayController();
  // Hidden while a sheet or dialog opened from the bar is on screen.
  bool _suppressSelectionBar = false;
  // Hidden while a right-click selection exists only for its open menu.
  bool _menuSelection = false;
  List<LibrarySearchHit> _visibleSongs = const [];
  Widget? _chips;
  LibrarySearchKind? _chipsFor;

  bool get _selecting => _selected.isNotEmpty;

  @override
  void didUpdateWidget(covariant LibrarySearchResults oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query != widget.query || oldWidget.source != widget.source) {
      _detailsRequest++;
      _pages = 1;
      // A selection belongs to the results it was made in.
      _selected.clear();
      _suppressSelectionBar = false;
      _selectionOverlay.hide();
    }
  }

  @override
  void reassemble() {
    super.reassemble();
    _chips = null;
  }

  @override
  void dispose() {
    _selectionOverlay.dispose();
    super.dispose();
  }

  static String _itemId(LibrarySearchHit hit) =>
      hit.source == 'local' ? 'local_${hit.id}' : 'dl_${hit.id}';

  Future<UnifiedLibraryItem?> _resolve(LibrarySearchHit hit) => ref.read(
    librarySearchTrackProvider((source: hit.source, id: hit.id)).future,
  );

  /// Lets the mouse drag a song, or the selection it belongs to.
  Widget _dragSource(LibrarySearchHit hit, Widget child, {Key? key}) =>
      SongDragSource(
        key: key,
        drag: SongDrag<Object>(
          title: hit.title,
          songs: () => _selected.containsKey(_itemId(hit))
              ? [..._selected.values]
              : [hit],
          track: (song) async => switch (song) {
            UnifiedLibraryItem() => song,
            LibrarySearchHit() => await _resolve(song),
            _ => null,
          }?.toTrack(),
        ),
        child: child,
      );

  Future<void> _toggleSelection(LibrarySearchHit hit) async {
    final id = _itemId(hit);
    if (_selected.containsKey(id)) {
      setState(() => _selected.remove(id));
      return;
    }
    final item = await _resolve(hit);
    if (!mounted || item == null) return;
    if (_selected.isEmpty) {
      FocusScope.of(context).unfocus();
      HapticFeedback.mediumImpact();
    }
    setState(() => _selected[item.id] = item);
  }

  Future<void> _selectAllVisible() async {
    final items = await Future.wait(
      _visibleSongs
          .where((hit) => !_selected.containsKey(_itemId(hit)))
          .map(_resolve),
    );
    if (!mounted) return;
    setState(() {
      for (final item in items.whereType<UnifiedLibraryItem>()) {
        _selected[item.id] = item;
      }
    });
  }

  void _exitSelection() {
    if (!mounted) return;
    setState(() {
      _selected.clear();
      _suppressSelectionBar = false;
    });
    _selectionOverlay.hide();
  }

  void _finishSelectionAction() {
    _exitSelection();
    ref.invalidate(librarySearchProvider);
    ref.invalidate(libraryTypoSearchProvider);
    ref.invalidate(libraryLyricsSearchProvider);
  }

  void _hideSelectionBar() {
    _suppressSelectionBar = true;
    _selectionOverlay.hide();
  }

  Future<void> _restoreSelectionBar({Duration delay = Duration.zero}) async {
    // Wait out the sheet/dialog exit so the bar does not cover it.
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    _suppressSelectionBar = false;
    if (mounted) setState(() {});
  }

  void _syncSelectionBar() {
    if (!mounted) return;
    if (!_selecting || _suppressSelectionBar || _menuSelection) {
      _selectionOverlay.hide();
      return;
    }
    _selectionOverlay.show(context, _buildSelectionBar);
  }

  Widget _buildSelectionBar(BuildContext _) {
    final items = _selected.values.toList(growable: false);
    final visibleIds = _visibleSongs.map(_itemId).toSet();
    final allSelected =
        visibleIds.isNotEmpty && visibleIds.every(_selected.containsKey);
    final flacEligible = items.every((item) => item.localItem != null)
        ? items
              .map((item) => item.localItem!)
              .where(LocalTrackRedownloadService.isFlacUpgradeEligible)
              .toList(growable: false)
        : const <LocalLibraryItem>[];
    return LibraryTrackSelectionBar(
      playbackActions: LibrarySelectionPlaybackActions(
        items: items,
        onClose: _exitSelection,
      ),
      selectedCount: items.length,
      allSelected: allSelected,
      onClose: _exitSelection,
      onToggleSelectAll: allSelected ? _exitSelection : _selectAllVisible,
      bottomPadding: MediaQuery.paddingOf(context).bottom,
      flacEligibleCount: flacEligible.length,
      onQueueFlac: () => queueLocalTracksAsFlac(
        context,
        ref,
        flacEligible,
        isActive: () => mounted,
        onComplete: _exitSelection,
      ),
      onReEnrich: (task) => reEnrichLibraryTracks(
        context,
        ref,
        items,
        task: task,
        isActive: () => mounted,
        onSelectionHide: () async => _hideSelectionBar(),
        onSelectionRestore: _restoreSelectionBar,
        onComplete: _finishSelectionAction,
      ),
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
        onExitSelectionMode: _exitSelection,
        onConfirmOpen: _hideSelectionBar,
        onConfirmClosed: (confirmed) => _restoreSelectionBar(
          delay: confirmed ? Duration.zero : const Duration(milliseconds: 220),
        ),
      ),
      onDelete: () => deleteLibraryTracks(
        context,
        ref,
        items,
        isActive: () => mounted,
        onComplete: _finishSelectionAction,
      ),
    );
  }

  /// The desktop menu of a result. A song outside the selection becomes the
  /// selection for this menu only, so the menu acts on the song clicked: the
  /// selection bar stays hidden under the menu, and the selection ends if
  /// the menu closes without a choice.
  Future<void> _showHitMenu(LibrarySearchHit hit, Offset position) async {
    final l10n = context.l10n;
    if (hit.kind != LibrarySearchKind.songs) {
      await showContextMenu(
        context,
        position: position,
        groups: [
          [
            ContextMenuAction(
              icon: Icons.open_in_new,
              label: l10n.desktopMenuOpen,
              onSelected: () => _open(hit),
            ),
          ],
        ],
      );
      return;
    }
    final forMenu = !_selected.containsKey(_itemId(hit));
    if (forMenu) {
      final item = await _resolve(hit);
      if (!mounted || item == null) return;
      setState(() {
        _menuSelection = true;
        _selected
          ..clear()
          ..[item.id] = item;
      });
    }
    if (!mounted) return;
    final items = _selected.values.toList(growable: false);
    final chosen = await showContextMenu(
      context,
      position: position,
      groups: libraryTrackMenuGroups(
        context,
        ref,
        items: items,
        onPlay: () => _open(hit, play: true),
        onOpenDetails: () => _open(hit),
        onDone: _exitSelection,
        onReEnrich: (task) => reEnrichLibraryTracks(
          context,
          ref,
          items,
          task: task,
          isActive: () => mounted,
          onSelectionHide: () async => _hideSelectionBar(),
          onSelectionRestore: _restoreSelectionBar,
          onComplete: _finishSelectionAction,
        ),
        onConvert: () => showBatchConvertSheet(
          context,
          ref,
          items,
          onExitSelectionMode: _finishSelectionAction,
        ),
        onDelete: () => deleteLibraryTracks(
          context,
          ref,
          items,
          isActive: () => mounted,
          onComplete: _finishSelectionAction,
        ),
      ),
    );
    if (!forMenu || !mounted) return;
    // An action that kept the selection shows the bar again.
    setState(() => _menuSelection = false);
    if (!chosen) _exitSelection();
  }

  String _label(LibrarySearchKind kind) => _kindLabel(context, kind);

  /// The filter chips, made again only when the chosen filter changes: each
  /// kind's results arrive on their own and rebuild the slivers around them.
  Widget _kindChips() {
    if (_chips == null || _kind != _chipsFor) {
      _chipsFor = _kind;
      _chips = _LibrarySearchChips(kind: _kind, onSelect: _select);
    }
    return _chips!;
  }

  void _select(LibrarySearchKind? kind) => setState(() {
    _detailsRequest++;
    _kind = kind;
    _pages = 1;
  });

  Future<void> _open(LibrarySearchHit hit, {bool play = false}) async {
    FocusScope.of(context, createDependency: false).unfocus();
    // A later action or a new query supersedes the pending page, even
    // if the first file or cover is still loading. Playback is independent.
    final details = ++_detailsRequest;
    bool stillRequested() =>
        details == _detailsRequest &&
        TickerMode.getValuesNotifier(context).value.enabled;
    try {
      switch (hit.kind) {
        case LibrarySearchKind.songs:
          final request = play ? ++_playRequest : null;
          final item = await _resolve(hit);
          if (!mounted || item == null) return;
          if (play && request != _playRequest) return;
          if (!play) {
            if (!stillRequested()) return;
            await prepareTrackDetailsCover(
              context,
              item.filePath,
              fallback: item.localCoverPath ?? item.coverUrl,
            );
            if (!mounted || !stillRequested()) return;
            await pushPage<void>(
              context,
              (_) => TrackMetadataScreen(
                item: item.historyItem,
                localItem: item.localItem,
              ),
            );
            return;
          }
          await ref
              .read(playbackProvider.notifier)
              .playLibrarySong(item, list: widget.songList);
        case LibrarySearchKind.artists:
          widget.onOpenArtist(hit.title);
        case LibrarySearchKind.playlists || LibrarySearchKind.albums:
          await pushPage<void>(context, (_) => libraryHitPage(hit));
      }
    } catch (error) {
      if (!mounted || (!play && !stillRequested())) return;
      showCannotOpenFileSnackBar(context, error);
    }
  }

  /// The picture of [hit]. A playlist shows the cover its Library tile has,
  /// also when its first song stores none.
  Widget _cover(LibrarySearchHit hit, WidgetBuilder placeholder) {
    Widget image(String? cover) => LocalOrNetworkCoverImage(
      url: cover ?? '',
      placeholder: placeholder,
      songFile: hit.samplePath,
    );
    if (hit.kind != LibrarySearchKind.playlists) return image(hit.cover);
    return Consumer(
      builder: (context, ref, _) {
        final playlist = ref.watch(
          libraryCollectionsProvider.select((s) => s.playlistById(hit.id)),
        );
        return image(
          playlist == null ? hit.cover : watchPlaylistCover(ref, playlist),
        );
      },
    );
  }

  Widget _row(LibrarySearchHit hit) {
    final icon = switch (hit.kind) {
      LibrarySearchKind.songs => Icons.music_note_outlined,
      LibrarySearchKind.albums => Icons.album_outlined,
      LibrarySearchKind.artists => Icons.person_outline,
      LibrarySearchKind.playlists => Icons.queue_music,
    };
    final subtitle = hit.kind == LibrarySearchKind.songs
        ? hit.artist
        : [
            if (hit.kind == LibrarySearchKind.albums && hit.artist.isNotEmpty)
              hit.artist,
            context.l10n.queueTrackCount(hit.trackCount),
          ].join(' · ');
    Widget fallback(BuildContext context) => ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Center(child: Icon(icon)),
    );
    final song = hit.kind == LibrarySearchKind.songs;
    final key = ValueKey('${hit.kind.name}:${hit.source}:${hit.id}');
    VoidCallback play(MediaPlaybackUi? playback) => playback?.isCurrent ?? false
        ? () => ref
              .read(musicPlayerControllerProvider)
              .togglePlayPause(playback!.isPlaying)
        : () => _open(hit, play: true);
    if (context.isMornye && isDesktopPlatform) {
      // A computer's list row: a 34 pt cover, 13 pt title, 11 pt gray line.
      final gray = Theme.of(context).colorScheme.onSurfaceVariant;
      Widget emptyCover(BuildContext context) => ColoredBox(
        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.08),
        child: Center(child: Icon(icon, size: 16, color: gray)),
      );
      final art = _cover(hit, emptyCover);
      Widget row({MediaPlaybackUi? playback}) => Builder(
        key: playback == null ? key : null,
        builder: (context) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: DesktopMediaRow(
            title: hit.title,
            mark: playback?.isCurrent ?? false
                ? DesktopMediaSpeaker(playing: playback!.isPlaying)
                : null,
            cover: hit.kind == LibrarySearchKind.artists
                ? ClipOval(child: art)
                : art,
            subtitle: subtitle.isEmpty ? null : Text(subtitle),
            selected: song && _selected.containsKey(_itemId(hit)),
            rule:
                !(context
                        .dependOnInheritedWidgetOfExactType<TrackCardSegment>()
                        ?.last ??
                    false),
            actions: song
                ? null
                : (_) => [
                    AppIcon.adaptive(
                      Icons.chevron_right,
                      size: 13,
                      color: gray,
                    ),
                  ],
            onTap: !_selecting
                ? song
                      ? songRowTap(
                          ref,
                          openDetails: () => _open(hit),
                          play: play(playback),
                        )
                      : () => _open(hit)
                : song
                ? () => _toggleSelection(hit)
                : null,
            onLongPress: song ? () => _toggleSelection(hit) : null,
            onMenu: (position) => _showHitMenu(hit, position),
          ),
        ),
      );
      if (!song) return row();
      return _dragSource(
        hit,
        key: key,
        Consumer(
          builder: (context, ref, _) => row(
            playback: ref.watch(
              mediaItemPlaybackUiProvider((id: hit.id, path: hit.samplePath)),
            ),
          ),
        ),
      );
    }
    // A phone's boxes match the Library's: one line under the title, the
    // tonal play circle, and the page arrow on rows that open a page.
    final plain = materialPhoneLayout(context);
    Widget card({MediaPlaybackUi? playback, QueueSwipeActions? swipe}) =>
        TrackCard(
          key: playback == null ? key : null,
          style: collectionTrackCardStyle(context),
          dense: plain,
          leadingRadius: plain && hit.kind != LibrarySearchKind.artists
              ? BorderRadius.circular(materialRowCoverRadius)
              : null,
          leading: ClipRRect(
            borderRadius: BorderRadius.circular(
              hit.kind == LibrarySearchKind.artists
                  ? 28
                  : plain
                  ? materialRowCoverRadius
                  : 8,
            ),
            child: SizedBox.square(dimension: 52, child: _cover(hit, fallback)),
          ),
          title: hit.title,
          subtitle: Text(
            subtitle,
            maxLines: plain ? 1 : 2,
            overflow: TextOverflow.ellipsis,
          ),
          isCurrent: playback?.isCurrent ?? false,
          isPlaying: playback?.isPlaying ?? false,
          leadingArtwork: song,
          leadingWidth: 52,
          trailing: song
              ? SongRowButton(
                  playButton: plain
                      ? AlbumTrackPlayButton(
                          isPlaying: playback?.isPlaying ?? false,
                          onPlay: play(playback),
                        )
                      : AppIconButton(
                          tooltip: playback?.isPlaying ?? false
                              ? context.l10n.actionPause
                              : context.l10n.tooltipPlay,
                          icon: Icon(
                            playback?.isPlaying ?? false
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                          ),
                          onPressed: play(playback),
                        ),
                  onOpenDetails: () => _open(hit),
                )
              : plain
              ? const RowChevron()
              : const Icon(Icons.chevron_right),
          // Long-press selects songs for the Library batch actions; while
          // selecting, song taps toggle and other results stay inert.
          isSelectionMode: song && _selecting,
          isSelected: song && _selected.containsKey(_itemId(hit)),
          onTap: !_selecting
              ? song
                    ? songRowTap(
                        ref,
                        openDetails: () => _open(hit),
                        play: play(playback),
                      )
                    : () => _open(hit)
              : song
              ? () => _toggleSelection(hit)
              : null,
          onLongPress: song ? () => _toggleSelection(hit) : null,
          onContextMenu: (position) => _showHitMenu(hit, position),
          queueSwipe: swipe,
        );
    if (!song) return card();
    // Song rows follow the file they play, so a track change rebuilds only
    // the rows involved.
    return _dragSource(
      hit,
      key: key,
      Consumer(
        builder: (context, ref, _) => card(
          playback: ref.watch(
            mediaItemPlaybackUiProvider((id: hit.id, path: hit.samplePath)),
          ),
          swipe: resolvedLibraryItemQueueSwipe(ref, () => _resolve(hit)),
        ),
      ),
    );
  }

  /// A kind's heading on a Material phone: plain text on the page margin.
  /// The pills above open each kind alone.
  Widget _phoneHeading(LibrarySearchKind kind, Widget? viewToggle) {
    final tokens = context.tokens;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        tokens.gapLg,
        tokens.gapLg,
        tokens.gapLg,
        tokens.gapXs,
      ),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                _label(kind),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
          ),
          ?viewToggle,
        ],
      ),
    );
  }

  /// A kind's heading above its rows on a Mornye computer: 15 pt semibold,
  /// with a small gray chevron while it opens that kind alone.
  Widget _desktopHeading(LibrarySearchKind kind, Widget? viewToggle) {
    final theme = Theme.of(context);
    final gray = theme.colorScheme.onSurfaceVariant;
    final open = _kind == null;
    final label = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            _label(kind),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: theme.colorScheme.onSurface,
            ),
          ),
        ),
        if (open) ...[
          const SizedBox(width: 3),
          AppIcon.adaptive(Icons.chevron_right, size: 13, color: gray),
        ],
      ],
    );
    // Every heading is as tall as the one that carries the view toggle.
    return Container(
      constraints: const BoxConstraints(minHeight: 40),
      padding: const EdgeInsetsDirectional.fromSTEB(20, 6, 12, 0),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Semantics(
                header: true,
                button: open,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: open ? () => _select(kind) : null,
                  child: label,
                ),
              ),
            ),
          ),
          ?viewToggle,
        ],
      ),
    );
  }

  /// Switches wide results between rows and covers, as the extension
  /// search's view button does; both searches share the choice. [cover] is
  /// the layout on screen.
  Widget _viewToggle({required bool cover}) {
    return AppIconButton(
      tooltip: cover
          ? context.l10n.appearanceHistoryViewList
          : context.l10n.appearanceHistoryViewGrid,
      icon: AppIcon(
        cover ? Icons.view_list : Icons.grid_view,
        size: 20,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      onPressed: () => ref
          .read(settingsProvider.notifier)
          .setSearchViewMode(cover ? 'list' : 'grid'),
    );
  }

  Widget _shelfHeader(LibrarySearchKind kind, {Widget? trailing}) {
    if (context.isMornye && isDesktopPlatform) {
      return _desktopHeading(kind, trailing);
    }
    final header = Align(
      alignment: AlignmentDirectional.centerStart,
      child: Semantics(
        header: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => _select(kind),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _label(kind),
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
                Icon(
                  Icons.chevron_right,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        14,
        20,
        trailing == null ? 20 : 8,
        8,
      ),
      child: Row(
        children: [
          Expanded(child: header),
          ?trailing,
        ],
      ),
    );
  }

  /// The title and subtitle under a cover, grown with the text size.
  double _tileTextHeight({required bool artist}) {
    final textTheme = Theme.of(context).textTheme;
    final scaler = MediaQuery.textScalerOf(context);
    double line(TextStyle? style, double fontSize) =>
        scaler.scale(style?.fontSize ?? fontSize) * (style?.height ?? 1.3);
    // A Mornye computer sets the Library album grid's two 13 pt lines.
    if (context.isMornye && isDesktopPlatform) {
      return scaler.scale(13) * 16 / 13 * (artist ? 1 : 2);
    }
    return line(textTheme.bodyLarge, 17) +
        (artist ? 0 : line(textTheme.bodyMedium, 15));
  }

  /// A result as its cover over the title and subtitle, for the shelves and
  /// the cover grid. Songs keep their row actions: a click opens the
  /// details, the hover button plays, and a long press selects.
  Widget _tile(LibrarySearchHit hit, double size) {
    final artist = hit.kind == LibrarySearchKind.artists;
    final song = hit.kind == LibrarySearchKind.songs;
    final selected = song && _selected.containsKey(_itemId(hit));
    final textTheme = Theme.of(context).textTheme;
    final colorScheme = Theme.of(context).colorScheme;
    final icon = switch (hit.kind) {
      LibrarySearchKind.songs => Icons.music_note_outlined,
      LibrarySearchKind.artists => Icons.person_outline,
      LibrarySearchKind.playlists => Icons.queue_music,
      LibrarySearchKind.albums => Icons.album_outlined,
    };
    Widget fallback(BuildContext context) => ColoredBox(
      color: colorScheme.surfaceContainerHighest,
      child: Center(
        child: Icon(
          icon,
          size: size * 0.3,
          color: colorScheme.onSurfaceVariant,
        ),
      ),
    );
    final radius = BorderRadius.circular(artist ? size / 2 : 8);
    final key = ValueKey('${hit.kind.name}:${hit.source}:${hit.id}');
    final tile = SizedBox(
      key: song ? null : key,
      width: size,
      // On a computer the shared region opens the menu (on the press in
      // Mornye) and takes the menu key.
      child: DesktopContextMenuRegion(
        onContextMenu: (position) => _showHitMenu(hit, position),
        child: GestureDetector(
          onSecondaryTapUp: isDesktopPlatform || isAndroidTv
              ? null
              : (details) => _showHitMenu(hit, details.globalPosition),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            // While selecting, song taps toggle and other results stay inert.
            onTap: !_selecting
                ? () => _open(hit)
                : song
                ? () => _toggleSelection(hit)
                : null,
            onLongPress: song ? () => _toggleSelection(hit) : null,
            child: Column(
              crossAxisAlignment: artist
                  ? CrossAxisAlignment.center
                  : CrossAxisAlignment.start,
              children: [
                SizedBox.square(
                  dimension: size,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ClipRRect(
                        borderRadius: radius,
                        child: _cover(hit, fallback),
                      ),
                      if (selected) ...[
                        ClipRRect(
                          borderRadius: radius,
                          child: ColoredBox(
                            color: colorScheme.primary.withValues(alpha: 0.35),
                          ),
                        ),
                        PositionedDirectional(
                          top: 8,
                          end: 8,
                          child: Container(
                            decoration: BoxDecoration(
                              color: colorScheme.primary,
                              shape: BoxShape.circle,
                            ),
                            padding: const EdgeInsets.all(2),
                            child: Icon(
                              Icons.check,
                              size: 18,
                              color: colorScheme.onPrimary,
                            ),
                          ),
                        ),
                      ],
                      if (song && !_selecting)
                        DesktopHoverPlayButton(
                          tooltip: context.l10n.tooltipPlay,
                          onPlay: () => _open(hit, play: true),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  hit.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: artist ? TextAlign.center : TextAlign.start,
                  style: context.isMornye && isDesktopPlatform
                      ? textTheme.bodyMedium?.copyWith(
                          fontSize: 13,
                          height: 16 / 13,
                          fontWeight: FontWeight.w500,
                          color: colorScheme.onSurface,
                        )
                      : textTheme.bodyLarge,
                ),
                if (!artist)
                  Text(
                    hit.kind == LibrarySearchKind.playlists
                        ? context.l10n.queueTrackCount(hit.trackCount)
                        : hit.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.isMornye && isDesktopPlatform
                        ? textTheme.bodyMedium?.copyWith(
                            fontSize: 13,
                            height: 16 / 13,
                            color: colorScheme.onSurfaceVariant,
                          )
                        : textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    return song ? _dragSource(hit, tile, key: key) : tile;
  }

  Widget _shelf(LibrarySearchKind kind, List<LibrarySearchHit> hits) {
    final artist = kind == LibrarySearchKind.artists;
    // A Mornye computer takes the online search's shelf covers (Home's).
    final size = context.isMornye && isDesktopPlatform
        ? searchShelfExtentFor(context, 0, round: artist)
        : (artist ? 160.0 : 180.0);
    return SizedBox(
      height: size + 8 + _tileTextHeight(artist: artist) + 16,
      // Shelves have no paging arrows, so they keep the desktop scrollbar
      // the app hides on other sideways rows.
      child: ScrollConfiguration(
        behavior: const MaterialScrollBehavior().copyWith(
          physics: ScrollConfiguration.of(context).getScrollPhysics(context),
        ),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          itemCount: hits.length,
          separatorBuilder: (_, _) => const SizedBox(width: 20),
          itemBuilder: (context, index) => _tile(hits[index], size),
        ),
      ),
    );
  }

  /// One kind, filtered, as covers in as many columns as the pane fits, as
  /// the extension search's grid does.
  Widget _grid(LibrarySearchKind kind, List<LibrarySearchHit> hits) {
    final artist = kind == LibrarySearchKind.artists;
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      // Rebuilds when the pane is resized, not while it scrolls.
      sliver: SliverLayoutInfoBuilder<double>(
        select: (constraints) => constraints.crossAxisExtent,
        builder: (context, width) {
          // A Mornye computer takes the Library album grid's columns.
          final desktop = context.isMornye && isDesktopPlatform;
          final columns = desktop
              ? DesktopAlbumGrid.columns(width)
              : searchCoverGridColumns(width);
          final gap = desktop ? DesktopAlbumGrid.spacing : searchCoverGap;
          final extent = (width - gap * (columns - 1)) / columns;
          return SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisSpacing: gap,
              crossAxisSpacing: gap,
              mainAxisExtent: extent + 8 + _tileTextHeight(artist: artist) + 4,
            ),
            itemCount: hits.length,
            itemBuilder: (context, index) => _tile(hits[index], extent),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Phones keep their rows in landscape too, as the extension search does.
    final coverAllowed =
        isDesktopPlatform || MediaQuery.sizeOf(context).shortestSide >= 600;
    final inset = wideListInset(context);
    return PopScope(
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _selecting) _exitSelection();
      },
      // Search hits open without flying covers. Skip the whole result list
      // when the route looks for Heroes on push and pop.
      child: HeroMode(
        enabled: false,
        // Rebuild only when the pane crosses the breakpoint.
        child: SliverLayoutInfoBuilder<bool>(
          select: (constraints) =>
              coverAllowed &&
              constraints.crossAxisExtent - 2 * inset >=
                  searchCoverLayoutMinWidth,
          builder: (context, wide) => Consumer(
            builder: (context, ref, _) =>
                SliverMainAxisGroup(slivers: _buildSlivers(ref, wide: wide)),
          ),
        ),
      ),
    );
  }

  /// The results. [wide] panes offer the cover layout, which the user's
  /// search view (shared with the extension search) picks: shelves for the
  /// overview and a grid for one kind, songs included.
  List<Widget> _buildSlivers(WidgetRef ref, {required bool wide}) {
    final cover =
        wide &&
        ref.watch(settingsProvider.select((s) => s.searchViewMode)) == 'grid';
    final shelves = (widget.shelves || cover) && _kind == null;
    // The first section header carries the view button.
    Widget? toggle = wide ? _viewToggle(cover: cover) : null;
    Widget? takeToggle() {
      final taken = toggle;
      toggle = null;
      return taken;
    }

    final slivers = <Widget>[
      if (!widget.shelves || _kind != null)
        SliverToBoxAdapter(child: _kindChips()),
      // A search inside one source says so; playlists are searched whole.
      if (widget.source != null)
        const SliverToBoxAdapter(
          child: LibrarySourceNote(
            padding: EdgeInsets.symmetric(horizontal: 20),
          ),
        ),
    ];
    var hasResults = false;
    var loading = false;
    var failed = false;
    var searchedLyrics = false;
    final visibleSongs = <LibrarySearchHit>[];
    final kinds = _kind != null
        ? [_kind!]
        : shelves
        ? const [
            LibrarySearchKind.artists,
            LibrarySearchKind.albums,
            LibrarySearchKind.songs,
            LibrarySearchKind.playlists,
          ]
        : LibrarySearchKind.values;
    // An exact hit in any visible section wins. Use page zero to keep that
    // decision stable when the user asks for more songs or artists.
    final useTypos =
        kinds.any((kind) => kind.supportsTypos) &&
        LibrarySearchQuery(widget.query).allowsTypos &&
        kinds.every((kind) {
          final first = ref.watch(
            librarySearchProvider((
              query: widget.query,
              kind: kind,
              limit: (_kind == null ? _overviewPageLimit : 40) + 1,
              offset: 0,
              source: widget.source,
            )),
          );
          return !first.isLoading &&
              !first.hasError &&
              first.value?.isEmpty == true;
        });
    for (final kind in kinds) {
      final metadataProvider = useTypos && kind.supportsTypos
          ? libraryTypoSearchProvider
          : librarySearchProvider;
      // In the cover layout songs take a shelf too, as every other kind.
      final shelf = shelves && (cover || kind != LibrarySearchKind.songs);
      // A filtered kind's pages fill one grid, so rows run on across pages.
      final grid = cover && _kind != null;
      final gridHits = <LibrarySearchHit>[];
      var more = false;
      final combinedSongs = kind == LibrarySearchKind.songs
          ? _songMatches(ref, typos: useTypos)
          : null;
      if (combinedSongs != null) {
        loading |= combinedSongs.loading;
        failed |= combinedSongs.failed;
        searchedLyrics = combinedSongs.searchedLyrics;
      }
      for (var page = 0; page < (_kind == null ? 1 : _pages); page++) {
        final pageSize = _kind != null
            ? 40
            : !shelves
            ? 5
            : shelf
            ? 20
            : 8;
        // The overview asks for its largest page in every layout, so a pane
        // crossing the cover breakpoint (a resize, the lyrics panel) shows
        // the hits it has instead of searching again behind a spinner.
        final request = (
          query: widget.query,
          kind: kind,
          limit: (_kind != null ? pageSize : _overviewPageLimit) + 1,
          offset: page * pageSize,
          source: widget.source,
        );
        final result = combinedSongs == null
            ? ref.watch(metadataProvider(request))
            : null;
        loading |= result?.isLoading ?? false;
        failed |= result?.hasError ?? false;
        final hits = combinedSongs == null
            ? result?.value ?? const <LibrarySearchHit>[]
            : combinedSongs.hits
                  .skip(page * pageSize)
                  .take(pageSize + 1)
                  .toList();
        if (kind == LibrarySearchKind.songs) {
          visibleSongs.addAll(hits.take(pageSize));
        }
        if (hits.isNotEmpty) {
          hasResults = true;
          if (page == 0 && shelves) {
            slivers.add(
              SliverToBoxAdapter(
                child: _shelfHeader(kind, trailing: takeToggle()),
              ),
            );
          } else if (page == 0) {
            final viewToggle = takeToggle();
            slivers.add(
              SliverToBoxAdapter(
                child: context.isMornye && isDesktopPlatform
                    ? _desktopHeading(kind, viewToggle)
                    : materialPhoneLayout(context)
                    ? _phoneHeading(kind, viewToggle)
                    : ListTile(
                        contentPadding: context.isMornye
                            ? null
                            : const EdgeInsetsDirectional.only(
                                start: connectedRunTitleInset,
                                end: connectedRunTrailingInset,
                              ),
                        title: Text(
                          _label(kind),
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        trailing: viewToggle == null && _kind != null
                            ? null
                            : Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  ?viewToggle,
                                  if (_kind == null) const RowChevron(size: 24),
                                ],
                              ),
                        onTap: _kind == null ? () => _select(kind) : null,
                      ),
              ),
            );
          }
          if (grid) {
            gridHits.addAll(hits.take(pageSize));
          } else {
            slivers.add(
              shelf
                  ? SliverToBoxAdapter(
                      child: _shelf(kind, hits.take(pageSize).toList()),
                    )
                  : SliverList.builder(
                      itemCount: hits.length.clamp(0, pageSize),
                      // Material joins a kind's filled rows into one
                      // connected list, which runs on across pages and ends
                      // at the last row shown.
                      itemBuilder: (context, index) => TrackCardSegment(
                        first: page == 0 && index == 0,
                        last:
                            index == hits.length.clamp(0, pageSize) - 1 &&
                            (_kind == null ||
                                page == _pages - 1 ||
                                hits.length <= pageSize),
                        child: _row(hits[index]),
                      ),
                    ),
            );
          }
          more = _kind != null && page == _pages - 1 && hits.length > pageSize;
        }
        if ((result?.hasError ?? false) ||
            (page == 0 && (combinedSongs?.failed ?? false))) {
          slivers.add(
            SliverToBoxAdapter(
              child: Center(
                // A Mornye computer draws it as a small push button.
                child: DesktopPushButtonScope(
                  child: ExpressiveButton(
                    text: true,
                    icon: const Icon(Icons.refresh),
                    onPressed: () {
                      if (combinedSongs != null) {
                        ref.invalidate(libraryLyricsIndexProvider);
                        ref.invalidate(libraryLyricsSearchProvider);
                        ref.invalidate(metadataProvider);
                      } else {
                        ref.invalidate(metadataProvider(request));
                      }
                    },
                    child: Text(
                      '${_label(kind)} · ${context.l10n.dialogRetry}',
                    ),
                  ),
                ),
              ),
            ),
          );
        }
      }
      if (gridHits.isNotEmpty) slivers.add(_grid(kind, gridHits));
      if (more) {
        slivers.add(
          SliverToBoxAdapter(
            child: Center(
              child: AppIconButton(
                tooltip: context.l10n.librarySearchShowMore,
                icon: const Icon(Icons.expand_more),
                onPressed: () => setState(() => _pages++),
              ),
            ),
          ),
        );
      }
    }
    if (searchedLyrics) {
      final (indexing, incomplete) = ref.watch(
        libraryLyricsIndexProvider.select(
          (state) => (
            !state.hasError && state.value?.complete != true,
            state.hasError || (state.value?.failed ?? 0) > 0,
          ),
        ),
      );
      if (indexing) {
        slivers.add(
          SliverToBoxAdapter(
            child: Center(
              child: Consumer(
                builder: (context, ref, _) => Text(
                  context.l10n.libraryLyricsIndexing(
                    ref.watch(
                      libraryLyricsIndexProvider.select(
                        (p) => p.value?.checked ?? 0,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      } else if (incomplete || (!hasResults && !loading)) {
        slivers.add(
          SliverToBoxAdapter(
            child: Column(
              children: [
                if (incomplete)
                  Text(context.l10n.libraryLyricsSearchIncomplete),
                ExpressiveButton(
                  text: true,
                  icon: const Icon(Icons.refresh),
                  onPressed: () async {
                    try {
                      final store = await ref.read(
                        libraryLyricsSearchStoreProvider.future,
                      );
                      await store.clear();
                      if (mounted) ref.invalidate(libraryLyricsIndexProvider);
                    } catch (_) {
                      if (mounted) {
                        ref.invalidate(libraryLyricsSearchStoreProvider);
                      }
                    }
                  },
                  child: Text(context.l10n.libraryLyricsRefresh),
                ),
              ],
            ),
          ),
        );
      }
      loading |= indexing && !hasResults;
    }
    if (loading) {
      slivers.add(
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: AppLoadingIndicator()),
          ),
        ),
      );
    } else if (!hasResults && !failed) {
      // Titled like the online search's empty result.
      slivers.add(
        SliverToBoxAdapter(
          child: EmptyState(
            icon: Icons.manage_search,
            title: context.l10n.searchNoResults,
            message: context.l10n.searchEmptyResultSubtitle,
          ),
        ),
      );
    }
    if (_selecting) {
      // Same reserve as the Library list, so the last rows can scroll clear
      // of the selection bar.
      slivers.add(const SliverToBoxAdapter(child: SizedBox(height: 100)));
    }
    _visibleSongs = visibleSongs;
    if (_selecting || _selectionOverlay.isVisible) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncSelectionBar());
    }
    return slivers;
  }

  /// Fill the visible song pages in order, reading another page only when
  /// needed. Both lookups use the same source and record identity.
  ({
    List<LibrarySearchHit> hits,
    bool loading,
    bool failed,
    bool searchedLyrics,
  })
  _songMatches(WidgetRef ref, {required bool typos}) {
    final pageSize = _kind == null ? _overviewPageLimit : 40;
    var loadingMetadata = false;
    var loadingLyrics = false;
    var failed = false;
    var searchedLyrics = false;
    Iterable<LibrarySearchHit> pages({required bool lyrics}) sync* {
      if (lyrics) {
        if (LibrarySearchQuery(widget.query).terms.isEmpty) return;
        searchedLyrics = true;
      }
      for (var offset = 0; ; offset += pageSize + 1) {
        final request = (
          query: widget.query,
          kind: LibrarySearchKind.songs,
          limit: pageSize + 1,
          offset: offset,
          source: widget.source,
        );
        final result = ref.watch(
          lyrics
              ? libraryLyricsSearchProvider(request)
              : (typos ? libraryTypoSearchProvider : librarySearchProvider)(
                  request,
                ),
        );
        if (lyrics) {
          loadingLyrics |= result.isLoading;
        } else {
          loadingMetadata |= result.isLoading;
        }
        failed |= result.hasError;
        final hits = result.value ?? const <LibrarySearchHit>[];
        yield* hits;
        if (hits.length < request.limit) return;
      }
    }

    // Literal metadata leads, then saved lyrics. If metadata only matched
    // through typo correction, literal lyrics take precedence.
    final seen = <(String, String)>{};
    final hits = pages(lyrics: typos)
        .followedBy(pages(lyrics: !typos))
        .where((hit) => seen.add((hit.source, hit.id)))
        .take(pageSize * _pages + 1)
        .toList();
    return (
      hits: hits,
      loading: loadingMetadata || (hits.isEmpty && loadingLyrics),
      failed: failed,
      searchedLyrics: searchedLyrics,
    );
  }
}

String _kindLabel(BuildContext context, LibrarySearchKind kind) =>
    switch (kind) {
      LibrarySearchKind.songs => context.l10n.searchSongs,
      LibrarySearchKind.albums => context.l10n.searchAlbums,
      LibrarySearchKind.artists => context.l10n.searchArtists,
      LibrarySearchKind.playlists => context.l10n.searchPlaylists,
    };

class _LibrarySearchChips extends StatelessWidget {
  const _LibrarySearchChips({required this.kind, required this.onSelect});

  final LibrarySearchKind? kind;
  final ValueChanged<LibrarySearchKind?> onSelect;

  @override
  Widget build(BuildContext context) {
    String label(LibrarySearchKind? kind) => kind == null
        ? context.l10n.historyFilterAll
        : _kindLabel(context, kind);
    if (materialPhoneLayout(context)) {
      // The Library's own pills, each carrying 4dp of the gap on each side.
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
        child: Row(
          children: [
            for (final kind in [null, ...LibrarySearchKind.values])
              LibraryPill(
                label: label(kind),
                selection: this.kind == kind ? 1 : 0,
                selected: this.kind == kind,
                onTap: () => onSelect(kind),
              ),
          ],
        ),
      );
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Row(
        spacing: 8,
        children: [
          for (final kind in [null, ...LibrarySearchKind.values])
            AppChoiceChip(
              label: Text(label(kind)),
              selected: this.kind == kind,
              singleChoice: true,
              onSelected: (_) => onSelect(kind),
            ),
        ],
      ),
    );
  }
}
