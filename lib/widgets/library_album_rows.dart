import 'dart:math';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/catalog_track_selection.dart';
import 'package:mornye/controllers/collapsing_header_scroll_mixin.dart';
import 'package:mornye/controllers/selection_mode_mixin.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/album_track_time.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/album_track_sort_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/player_motion_artwork_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/album_gap_fill.dart';
import 'package:mornye/services/batch_metadata_re_enrich.dart';
import 'package:mornye/services/batch_track_actions.dart';
import 'package:mornye/services/cover_cache_manager.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/album_quality.dart';
import 'package:mornye/utils/cover_art_utils.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/image_cache_utils.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/album_gap_fill_sheet.dart';
import 'package:mornye/widgets/album_related_shelves.dart';
import 'package:mornye/widgets/album_track_sort_button.dart';
import 'package:mornye/widgets/album_track_tile.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/collection_hero/collection_hero.dart';
import 'package:mornye/widgets/collection_hero/hero_artist_portrait.dart';
import 'package:mornye/widgets/collection_scaffold.dart';
import 'package:mornye/widgets/collection_suggestions_section.dart';
import 'package:mornye/widgets/cover_viewer.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_selection.dart';
import 'package:mornye/widgets/desktop/library_track_menu.dart';
import 'package:mornye/widgets/desktop/song_drag.dart';
import 'package:mornye/widgets/desktop/track_table.dart';
import 'package:mornye/widgets/device_transfer_sheet.dart';
import 'package:mornye/widgets/header_toolbar_actions.dart';
import 'package:mornye/widgets/kept_builder.dart';
import 'package:mornye/widgets/late_part.dart';
import 'package:mornye/widgets/library_selection_playback_actions.dart';
import 'package:mornye/widgets/library_track_selection_bar.dart';
import 'package:mornye/widgets/link/link_actions.dart';
import 'package:mornye/widgets/motion_header_banner.dart';
import 'package:mornye/widgets/network_offline_actions.dart';
import 'package:mornye/widgets/network_upload_actions.dart';
import 'package:mornye/widgets/playlist_picker_sheet.dart';
import 'package:mornye/widgets/queue_swipe.dart';
import 'package:mornye/widgets/song_share_sheet.dart';
import 'package:mornye/widgets/track_detail_actions.dart';

/// Album-wide actions follow one immutable track order. Phones only keep a
/// list of converted items once a menu or the end of the album needs it.
class LibraryAlbumActions {
  LibraryAlbumActions(this.key, this._source);

  final AlbumTrackSortKey key;
  final Iterable<UnifiedLibraryItem> _source;
  final _details = AlbumDetailsCache();
  List<UnifiedLibraryItem>? _items;
  List<UnifiedLibraryItem> get items => _items ??= _source.toList();
  late final List<Track> tracks = [for (final item in items) item.toTrack()];
  late final playlistName = albumPlaylistName(
    album: key.album,
    artist: key.artist,
  );
  Iterable<String> get _titles => items.map((item) => item.trackName);

  // Desktop needs every item for its table, so reuse those conversions.
  AlbumHeaderDetails details(String mode) =>
      _details.read(isDesktopPlatform ? items : _source, mode);

  // Suggestions use catalog IDs when available, unlike the playlist tracks.
  late final _seeds = [
    for (final item in items)
      Track(
        id: item.historyItem?.spotifyId ?? libraryRecordId(item),
        name: item.trackName,
        artistName: item.artistName,
        albumName: item.albumName,
        duration: item.historyItem?.duration ?? item.localItem?.duration ?? 0,
        isrc: item.historyItem?.isrc ?? item.localItem?.isrc,
      ),
  ];
  late final _related = LibraryAlbumRelatedShelves(
    albumName: key.album,
    artistName: key.artist,
    tracks: tracks,
    genres: [
      for (final item in items)
        item.historyItem?.genre ?? item.localItem?.genre,
    ],
  );

  CollectionEndSliver footer(
    LibraryItemSource source,
    AlbumGap? gap, {
    required bool showRelated,
  }) => CollectionEndSliver(
    key: ValueKey((key.album, key.artist)),
    builder: (context) => [
      LateSliver(
        sliver: showRelated ? AlbumMissingSongsSliver(gap: gap) : null,
      ),
      if (context.isMornye)
        buildTrackListFooter(
          context,
          Theme.of(context).colorScheme,
          tracks,
          albumLayout: true,
        ),
      // A selection closes them, and its end opens them again.
      LateSliver(
        sliver: showRelated
            ? SliverMainAxisGroup(
                slivers: [
                  CollectionSuggestionsSliver(
                    albumLayout: true,
                    collectionKey:
                        '${source.name}-album:${key.artist}:${key.album}',
                    tracks: _seeds,
                  ),
                  _related,
                ],
              )
            : null,
      ),
    ],
  );

  // Re-evaluate transfer availability on provider changes, not row selections.
  late final _desktop = HeaderToolbarActions(
    sort: AlbumTrackSortButton(albumKey: key, songs: _titles),
    actions: (context, ref) => [
      ?networkOfflineItemsAction(context, ref, items),
      ?networkUploadAction(context, ref, items),
      ?deviceTransferAction(context, items, album: playlistName),
      ...linkTransferActions(context, ref, () => items),
    ],
  );

  Widget toolbar(
    BuildContext context,
    List<List<ContextMenuAction>> Function(List<ContextMenuAction>) phoneMenu,
  ) {
    if (isDesktopPlatform) return _desktop;
    return Consumer(
      builder: (toolbar, ref, _) {
        final transfers = linkTransferActions(toolbar, ref, () => items);
        return HeaderShareMore(
          onShare: () => showSongShare(
            context,
            title: key.album,
            artist: key.artist,
            album: true,
          ),
          onMore: (button) => showHeaderMenu(
            button,
            subject: libraryTrackMenuSubject(
              context,
              items,
              title: libraryAlbumTitle(context, key.album),
              subtitle: key.artist,
            ),
            groups: [
              [
                albumTrackSortAction(
                  button,
                  ref,
                  albumKey: key,
                  songs: _titles,
                ),
              ],
              ...phoneMenu(transfers),
            ],
          ),
        );
      },
    );
  }
}

/// The square cover and its lower resolution backdrop use the same source.
Widget _albumImage(
  ColorScheme colors,
  String? path,
  String? url,
  int width, {
  double? size,
}) {
  Widget placeholder() => Container(
    color: colors.surfaceContainerHighest,
    child: Builder(
      builder: (context) => Icon(
        context.adaptiveIcon(Icons.album),
        size: size == null ? 80 : 48,
        color: colors.onSurfaceVariant,
      ),
    ),
  );
  Widget loading() =>
      size == null ? Container(color: colors.surface) : placeholder();
  if (path != null) {
    return LocalOrNetworkCoverImage(
      url: path,
      width: size,
      height: size,
      localCacheWidth: width,
      placeholder: (_) => loading(),
    );
  }
  if (url == null || url.isEmpty) return placeholder();
  final source = highResCoverUrl(url) ?? url;
  return CachedNetworkImage(
    imageUrl: source,
    cacheKey: coverCacheKey(source, width: width),
    fit: BoxFit.cover,
    width: size,
    height: size,
    memCacheWidth: width,
    cacheManager: CoverCacheManager.instance,
    placeholder: (_, _) => loading(),
    errorWidget: (_, _, _) => loading(),
  );
}

typedef _AlbumColumns = ({String mode, bool showFormat, AlbumTrackTime time});

int? _discNumber(UnifiedLibraryItem item) =>
    item.historyItem?.discNumber ?? item.localItem?.discNumber;

class _AlbumSongRow extends LibraryTrackTableRow {
  _AlbumSongRow(
    UnifiedLibraryItem item,
    _AlbumColumns columns,
    this.ref,
    this.play,
    this.index,
  ) : super(
        item,
        columns.mode,
        id: libraryRecordId(item),
        albumTime: columns.time,
        showFormat: columns.showFormat,
        number: item.historyItem?.trackNumber ?? item.localItem?.trackNumber,
        disc: _discNumber(item),
        explicit: item.historyItem?.explicit ?? item.localItem!.explicit,
      );

  final WidgetRef ref;
  final ValueChanged<int> play;
  final int index;
  late final _favorite = libraryCollectionsProvider.select(
    (state) => state.containsLovedKey(item.collectionKey),
  );
  late final _button = Consumer(
    builder: (context, ref, _) {
      final state = ref.watch(playback);
      return AlbumTrackPlayButton(
        isPlaying: state.isPlaying,
        onPlay: state.isCurrent
            ? () => ref
                  .read(musicPlayerControllerProvider)
                  .togglePlayPause(state.isPlaying)
            : () => play(index),
        dense: true,
      );
    },
  );

  @override
  Widget get trailing => _button;
  @override
  bool get trailingPlays => true;
  @override
  ProviderListenable<bool> get favorite => _favorite;
  @override
  VoidCallback get onToggleFavorite =>
      () => ref
          .read(libraryCollectionsProvider.notifier)
          .toggleLoved(item.toTrack());
}

/// A Library album keeps its source's rows and their original IDs for
/// selection and playback. Phone rows only need a unified item on demand.
mixin LibraryAlbumRows<W extends ConsumerStatefulWidget, T extends Object>
    on ConsumerState<W>, SelectionModeMixin<W>, CollapsingHeaderScrollMixin<W> {
  PlaybackRowKey albumRowKey(T track);
  UnifiedLibraryItem albumItem(T track);
  Future<void> playAlbumRow(List<T> tracks, int index);
  Future<void> openAlbumRow(List<T> tracks, int index);
  Future<void> deleteAlbumSelection(List<T> tracks);
  Future<void> reEnrichAlbumSelection(List<T> tracks, ReEnrichTask task);

  late final _rows = CatalogTrackSelection<T>(
    (track, _) => albumRowKey(track).id,
  );

  List<T>? _source;
  late LibraryAlbumActions albumActions;
  final _backdrop = CollectionBackdrop();
  bool _centeredCover = false;

  @override
  double get titleRevealOffset => _centeredCover
      ? mornyeCenteredTitleOffset(context)
      : super.titleRevealOffset;

  void updateAlbumRows(List<T> tracks, AlbumTrackSortKey key) {
    if (!identical(_source, tracks) || albumActions.key != key) {
      _source = tracks;
      albumActions = LibraryAlbumActions(key, tracks.map(albumItem));
      // An empty album or a load error never builds a replacement table.
      _tableInputs = null;
      _tableRows = const [];
    }
    _rows.update(tracks);
    slideSelectIds = _rows.ids;
    if (isSelectionMode || selectedIds.isNotEmpty) {
      pruneSelectionBy(_rows.positionsFor(tracks).containsKey);
    }
  }

  _AlbumColumns? _tableInputs;
  List<TrackTableRow> _tableRows = const [];

  Widget albumShortcuts(List<T> tracks, {required Widget child}) =>
      DesktopListScope(
        onSelectAll: tracks.isEmpty ? null : () => selectAll(slideSelectIds),
        onClearSelection: isSelectionMode ? exitSelectionMode : null,
        onDelete: isSelectionMode ? () => deleteAlbumSelection(tracks) : null,
        onActivate: () {
          final id = selectionAnchorId;
          if (id == null) return;
          final index = _rows.ids.indexOf(id);
          if (index >= 0) playAlbumRow(tracks, index);
        },
        child: child,
      );

  Future<void> playAlbum(List<T> tracks, {bool shuffle = false}) async {
    if (tracks.isEmpty) return;
    await ref.read(musicPlayerControllerProvider).setShuffle(shuffle);
    await playAlbumRow(tracks, shuffle ? Random().nextInt(tracks.length) : 0);
  }

  /// A phone's toolbar supplies the transfer actions. The desktop menu
  /// instead offers Play and leaves transfers in the toolbar.
  Widget buildAlbumHeader(
    BuildContext context,
    List<T> tracks, {
    required String qualityLabelMode,
    required String countLabel,
    required String? songFile,
    required String? songArtist,
    required String? coverPath,
    String? coverUrl,
    PlaybackRowIndex<T>? playback,
    VoidCallback? onShuffle,
    required List<List<ContextMenuAction>> Function(
      bool hasMotion,
      List<ContextMenuAction>? transfers,
    )
    menuGroups,
  }) {
    final key = albumActions.key;
    final colors = Theme.of(context).colorScheme;
    final allowMotion =
        context.isMornye && !MediaQuery.disableAnimationsOf(context);
    // The songs name the file it is saved with.
    final motion = allowMotion && tracks.isNotEmpty
        ? ref.watch(
            songMotionArtworkProvider((
              album: key.album,
              artist: songArtist ?? key.artist,
              source: songFile ?? '',
            )).select((lookup) => lookup.value?.source),
          )
        : null;
    final cover = coverPath ?? coverUrl;
    final width = detailHeaderCoverCacheWidth(context);
    final backdropWidth = context.isMornye
        ? width
        : metadataBackdropCacheExtent(context);
    final background = _backdrop.resolve(context, (
      coverPath,
      cover,
      backdropWidth,
      colors,
    ), () => _albumImage(colors, coverPath, coverUrl, backdropWidth));
    _centeredCover = context.isMornye && motion == null && !isDesktopPlatform;
    final hasMotion = !allowMotion || motion != null;
    return AlbumDetailHeader(
      title: libraryAlbumTitle(context, key.album),
      immersive: motion != null,
      squareArtwork: motion == null,
      expandedHeight: calculateExpandedHeight(context),
      showTitleInAppBar: false,
      showTitleListenable: showTitleNotifier,
      background: motion == null
          ? background
          : MotionHeaderBanner(videoUrl: motion, fallback: background),
      paletteSource: cover,
      blurAndScrimBackground: cover != null,
      columnNames: isDesktopPlatform,
      hero: HeroPictureKind.cover,
      heroPortrait: HeroArtistPortrait(artist: key.artist),
      coverBuilder: (_, size) => KeptBuilder(
        inputs: (key, songFile, coverPath, cover, size, width, colors),
        builder: () => CoverViewerTap(
          cover: cover,
          songFile: songFile,
          title: key.album,
          artist: key.artist,
          enabled: cover != null,
          child: _albumImage(colors, coverPath, coverUrl, width, size: size),
        ),
      ),
      subtitle: libraryAlbumSubtitle(context, key.artist),
      meta: libraryAlbumDetailsMeta(
        context,
        albumActions.details(qualityLabelMode),
        countLabel: countLabel,
      ),
      appBarActions: [
        albumActions.toolbar(
          context,
          (transfers) => menuGroups(hasMotion, transfers),
        ),
      ],
      actions: Consumer(
        builder: (context, ref, _) {
          final current =
              playback != null &&
              ref.watch(
                currentMediaItemProvider.select(
                  (state) => playback.contains(tracks, state.value),
                ),
              );
          final playing = current && ref.watch(playbackPlayingProvider);
          return AlbumPlayActions(
            isPlaying: playing,
            playLabel: playing
                ? context.l10n.actionPause
                : context.l10n.tooltipPlay,
            shuffleTooltip: context.l10n.actionShuffle,
            onPlay: current
                ? () => ref
                      .read(musicPlayerControllerProvider)
                      .togglePlayPause(playing)
                : () => playAlbum(tracks),
            onShuffle: onShuffle ?? () => playAlbum(tracks, shuffle: true),
            showShuffle: ref.watch(playerUiEnabledProvider),
            onAddToPlaylist: () => showAddTracksToPlaylistSheet(
              Navigator.of(context, rootNavigator: true).context,
              ref,
              albumActions.tracks,
              playlistNamePrefill: albumActions.playlistName,
            ),
          );
        },
      ),
      moreMenu: () => menuGroups(hasMotion, null),
    );
  }

  /// Selection is separate from the row data. Keeping the same list lets
  /// the table reuse the current sort order and disc headers.
  Widget buildAlbumTable(BuildContext context, List<T> tracks) {
    final inputs = ref.watch(
      settingsProvider.select(
        (s) => (
          mode: s.libraryQualityLabelMode,
          showFormat: s.showAlbumTrackFormat,
          time: s.albumTrackTime,
        ),
      ),
    );
    final indexById = _rows.positionsFor(tracks);
    final items = albumActions.items;
    if (_tableInputs != inputs) {
      void play(int index) => playAlbumRow(tracks, index);
      final owner = ref;
      _tableRows = TrackTableRows(
        _rows.ids,
        (index) => _AlbumSongRow(items[index], inputs, owner, play, index),
        discAt: (index) => _discNumber(items[index]),
        hasTrailing: true,
      );
      _tableInputs = inputs;
    }
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: collectionListInset(context)),
      sliver: SliverTrackTable(
        rows: _tableRows,
        columns: [
          TrackTableColumn.number,
          TrackTableColumn.title,
          TrackTableColumn.artist,
          if (inputs.mode != AppSettings.libraryQualityLabelFileFormat)
            TrackTableColumn.quality,
          if (inputs.time != AlbumTrackTime.hidden) TrackTableColumn.duration,
        ],
        selectedIds: selectedIds,
        albumLayout: context.isMornye,
        albumArtist: albumActions.key.artist,
        onSelect: applyDesktopClick,
        onActivate: (id) {
          final index = indexById[id];
          if (index != null) playAlbumRow(tracks, index);
        },
        songDrag: (id) => SongDrag.row<int>(
          id,
          songs: indexById,
          selectedIds: selectedIds,
          title: (index) => items[index].trackName,
          track: (index) => items[index].toTrack(),
        ),
        onContextMenu: (id, position) {
          final index = indexById[id];
          if (index == null) return;
          showSelectionMenu(id, () {
            final items = selectedAlbumItems(tracks);
            return showContextMenu(
              context,
              position: position,
              subject: libraryTrackMenuSubject(context, items),
              groups: libraryTrackMenuGroups(
                context,
                ref,
                items: items,
                onPlay: () => playAlbumRow(tracks, index),
                onOpenDetails: () => openAlbumRow(tracks, index),
                onDone: exitSelectionMode,
                onReEnrich: (task) => reEnrichAlbumSelection(tracks, task),
                onConvert: () => showBatchConvertSheet(
                  this.context,
                  ref,
                  items,
                  onExitSelectionMode: exitSelectionMode,
                ),
                onDelete: () => deleteAlbumSelection(tracks),
              ),
            );
          });
        },
      ),
    );
  }

  Widget buildAlbumTile(
    List<T> tracks,
    int index, {
    required String title,
    required String artist,
    required int? number,
    required String? format,
    required int? duration,
    String? fileName,
  }) {
    final track = tracks[index];
    final key = albumRowKey(track);
    return slideSelectRow(
      key.id,
      Consumer(
        builder: (context, ref, _) {
          final current = ref.watch(
            currentMediaItemProvider.select(
              (state) => mediaItemPlaysRow(state.value, key),
            ),
          );
          final playing = current && ref.watch(playbackPlayingProvider);
          void play() {
            if (current) {
              ref.read(musicPlayerControllerProvider).togglePlayPause(playing);
            } else {
              playAlbumRow(tracks, index);
            }
          }

          return AlbumTrackTile(
            albumArtist: albumActions.key.artist,
            onMore: (button) =>
                _showRowMenu(button, tracks, index, playing, play),
            trackNumber: number,
            trackName: title,
            artist: artist,
            filePath: key.path,
            fileName: fileName,
            format: format,
            quality: (mode) => albumItem(track).qualityForMode(mode),
            durationSeconds: duration,
            isSelectionMode: isSelectionMode,
            isSelected: selectedIds.contains(key.id),
            isCurrent: current,
            isPlaying: playing,
            onToggleSelection: () => toggleSelection(key.id),
            onOpen: () => openAlbumRow(tracks, index),
            onEnterSelectionMode: () => holdToSelect(key.id),
            onPlay: play,
            queueSwipe: resolvedLibraryItemQueueSwipe(
              ref,
              () async => albumItem(track),
            ),
          );
        },
      ),
    );
  }

  /// A phone's More menu runs selection actions on this song alone.
  void _showRowMenu(
    BuildContext button,
    List<T> tracks,
    int index,
    bool isPlaying,
    VoidCallback onPlay,
  ) {
    final track = tracks[index];
    final items = [albumItem(track)];
    Future<void> actOnSong(Future<void> Function() action) async {
      selectedIds
        ..clear()
        ..add(albumRowKey(track).id);
      try {
        await action();
      } finally {
        if (!isSelectionMode) selectedIds.clear();
      }
    }

    showAlbumRowMenu(
      button,
      subject: libraryTrackMenuSubject(context, items),
      isPlaying: isPlaying,
      onPlay: onPlay,
      groups: libraryTrackMenuGroups(
        context,
        ref,
        items: items,
        onOpenDetails: () => openAlbumRow(tracks, index),
        onDone: () {},
        onReEnrich: (task) =>
            actOnSong(() => reEnrichAlbumSelection(tracks, task)),
        onConvert: () => showBatchConvertSheet(
          context,
          ref,
          items,
          onExitSelectionMode: () {},
        ),
        onDelete: () => actOnSong(() => deleteAlbumSelection(tracks)),
      ),
    );
  }

  Iterable<int> _selectedPositions(List<T> tracks) sync* {
    final positions = _rows.positionsFor(tracks);
    for (final id in selectedIds) {
      if (positions[id] case final index?) yield index;
    }
  }

  Iterable<T> selectedAlbumTracks(List<T> tracks) =>
      _selectedPositions(tracks).map((index) => tracks[index]);

  List<UnifiedLibraryItem> selectedAlbumItems(List<T> tracks) {
    // A menu can outlive its album order. A phone may have no table yet.
    final cached = identical(_source, tracks) ? albumActions._items : null;
    return [
      for (final i in _selectedPositions(tracks))
        cached?[i] ?? albumItem(tracks[i]),
    ];
  }

  CollectionSelectionBarBuilder albumSelectionBar(
    List<T> tracks, {
    int flacEligibleCount = 0,
    VoidCallback? onQueueFlac,
  }) {
    final allSelected =
        selectedIds.length == tracks.length && tracks.isNotEmpty;
    final items = selectedAlbumItems(tracks);
    return (bottomPadding) => LibraryTrackSelectionBar(
      selectedCount: selectedIds.length,
      allSelected: allSelected,
      onClose: exitSelectionMode,
      onToggleSelectAll: allSelected
          ? exitSelectionMode
          : () => selectAll(slideSelectIds),
      bottomPadding: bottomPadding,
      albumDelete: true,
      covers: menuCoversOf(items),
      playbackActions: LibrarySelectionPlaybackActions(
        items: items,
        onClose: exitSelectionMode,
      ),
      flacEligibleCount: flacEligibleCount,
      onQueueFlac: onQueueFlac,
      onReEnrich: (task) => reEnrichAlbumSelection(tracks, task),
      onConvert: () => showBatchConvertSheet(
        context,
        ref,
        items,
        onExitSelectionMode: exitSelectionMode,
      ),
      onReplayGain: ({required remove}) => runBatchReplayGain(
        context,
        items,
        onExitSelectionMode: exitSelectionMode,
        remove: remove,
      ),
      onDelete: () => deleteAlbumSelection(tracks),
    );
  }
}
