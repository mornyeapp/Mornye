import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/catalog_track_selection.dart';
import 'package:mornye/controllers/selection_mode_mixin.dart';
import 'package:mornye/models/album_track_time.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/album_track_sort_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/batch_metadata_re_enrich.dart';
import 'package:mornye/services/batch_track_actions.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/album_quality.dart';
import 'package:mornye/utils/audio_quality_badge_policy.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/album_track_sort_button.dart';
import 'package:mornye/widgets/album_track_tile.dart';
import 'package:mornye/widgets/collection_scaffold.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/library_track_menu.dart';
import 'package:mornye/widgets/desktop/song_drag.dart';
import 'package:mornye/widgets/desktop/track_table.dart';
import 'package:mornye/widgets/device_transfer_sheet.dart';
import 'package:mornye/widgets/header_toolbar_actions.dart';
import 'package:mornye/widgets/library_selection_playback_actions.dart';
import 'package:mornye/widgets/library_track_selection_bar.dart';
import 'package:mornye/widgets/link/link_actions.dart';
import 'package:mornye/widgets/network_offline_actions.dart';
import 'package:mornye/widgets/network_upload_actions.dart';
import 'package:mornye/widgets/playlist_picker_sheet.dart';
import 'package:mornye/widgets/queue_swipe.dart';
import 'package:mornye/widgets/song_share_sheet.dart';

/// Album-wide actions follow one immutable track order. Phones only keep a
/// list of converted items once a menu or the end of the album needs it.
class LibraryAlbumActions {
  LibraryAlbumActions(this.key, this._source);

  final AlbumTrackSortKey key;
  final Iterable<UnifiedLibraryItem> _source;
  final _details = AlbumDetailsCache();
  late final items = _source.toList();
  late final List<Track> tracks = [for (final item in items) item.toTrack()];
  late final playlistName = albumPlaylistName(
    album: key.album,
    artist: key.artist,
  );
  Iterable<String> get _titles => items.map((item) => item.trackName);

  // Desktop needs every item for its table, so reuse those conversions.
  AlbumHeaderDetails details(String mode) =>
      _details.read(isDesktopPlatform ? items : _source, mode);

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

/// A Library album keeps its source's rows and their original IDs for
/// selection and playback. Phone rows only need a unified item on demand.
mixin LibraryAlbumRows<W extends ConsumerStatefulWidget, T extends Object>
    on ConsumerState<W>, SelectionModeMixin<W> {
  String get albumArtist;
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

  (List<T>, String, bool, AlbumTrackTime)? _tableInputs;
  List<TrackTableRow> _tableRows = const [];

  /// Selection is separate from the row data. Keeping the same list lets
  /// the table reuse the current sort order and disc headers.
  List<TrackTableRow> _desktopRows(
    List<T> tracks,
    String mode,
    bool showFormat,
    AlbumTrackTime time,
  ) {
    final inputs = (tracks, mode, showFormat, time);
    if (_tableInputs == inputs) return _tableRows;
    final rows = List<TrackTableRow>.generate(tracks.length, (index) {
      final track = tracks[index];
      final key = albumRowKey(track);
      final item = albumActions.items[index];
      final history = item.historyItem;
      final local = item.localItem;
      final format = history?.format ?? local?.format;
      final fileFormat = libraryTrackFileFormat(
        format,
        item.filePath,
        fileName: history?.safFileName,
      );
      final seconds = history?.duration ?? local?.duration;
      final duration = time.label(seconds);
      final playback = mediaItemPlaybackUiProvider(key);
      return TrackTableRow(
        id: key.id,
        favorite: libraryCollectionsProvider.select(
          (state) => state.containsLovedKey(item.collectionKey),
        ),
        onToggleFavorite: () => ref
            .read(libraryCollectionsProvider.notifier)
            .toggleLoved(item.toTrack()),
        number: history?.trackNumber ?? local?.trackNumber,
        disc: history?.discNumber ?? local?.discNumber,
        title: item.trackName,
        artist: item.artistName,
        explicit: history?.explicit ?? local!.explicit,
        fileFormat: showFormat ? fileFormat : null,
        album: item.albumName,
        quality: albumTrackQuality(
          buildLibraryAudioQualityLabel(
            mode: mode,
            format: format,
            filePath: item.filePath,
            fileName: history?.safFileName,
            bitrateKbps: history?.bitrate ?? local?.bitrate,
            bitDepth: history?.bitDepth ?? local?.bitDepth,
            sampleRate: history?.sampleRate ?? local?.sampleRate,
            storedQuality: history?.quality,
          ),
          fileFormat,
        ),
        duration: duration == null ? null : Duration(seconds: seconds!),
        durationText: duration,
        playback: playback,
        trailing: Consumer(
          builder: (context, ref, _) {
            final state = ref.watch(playback);
            return AlbumTrackPlayButton(
              isPlaying: state.isPlaying,
              onPlay: state.isCurrent
                  ? () => ref
                        .read(musicPlayerControllerProvider)
                        .togglePlayPause(state.isPlaying)
                  : () => playAlbumRow(tracks, index),
              dense: true,
            );
          },
        ),
      );
    }, growable: false);
    _tableInputs = inputs;
    return _tableRows = rows;
  }

  Widget buildAlbumTable(BuildContext context, List<T> tracks) {
    final (mode, showFormat, time) = ref.watch(
      settingsProvider.select(
        (s) => (
          s.libraryQualityLabelMode,
          s.showAlbumTrackFormat,
          s.albumTrackTime,
        ),
      ),
    );
    final indexById = _rows.positionsFor(tracks);
    final rows = _desktopRows(tracks, mode, showFormat, time);
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: wideListInset(context)),
      sliver: SliverTrackTable(
        rows: rows,
        columns: [
          TrackTableColumn.number,
          TrackTableColumn.title,
          TrackTableColumn.artist,
          if (mode != AppSettings.libraryQualityLabelFileFormat)
            TrackTableColumn.quality,
          if (time != AlbumTrackTime.hidden) TrackTableColumn.duration,
        ],
        selectedIds: selectedIds,
        albumLayout: context.isMornye,
        albumArtist: albumArtist,
        onSelect: applyDesktopClick,
        onActivate: (id) {
          final index = indexById[id];
          if (index != null) playAlbumRow(tracks, index);
        },
        songDrag: (id) => SongDrag.row<int>(
          id,
          songs: indexById,
          selectedIds: selectedIds,
          title: (index) => rows[index].title,
          track: (index) => albumItem(tracks[index]).toTrack(),
        ),
        onContextMenu: (id, position) {
          final index = indexById[id];
          if (index == null) return;
          showSelectionMenu(id, () {
            final items = selectedAlbumItems(tracks);
            return showContextMenu(
              context,
              position: position,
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
            albumArtist: albumArtist,
            onMore: (button) =>
                _showRowMenu(button, tracks, index, playing, play),
            trackNumber: number,
            trackName: title,
            artist: artist,
            filePath: key.path,
            fileName: fileName,
            format: format,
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

  Iterable<T> selectedAlbumTracks(List<T> tracks) sync* {
    final positions = _rows.positionsFor(tracks);
    for (final id in selectedIds) {
      if (positions[id] case final index?) yield tracks[index];
    }
  }

  List<UnifiedLibraryItem> selectedAlbumItems(List<T> tracks) =>
      selectedAlbumTracks(tracks).map(albumItem).toList();

  CollectionSelectionBarBuilder albumSelectionBar(
    List<T> tracks, {
    int Function()? flacEligibleCount,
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
      playbackActions: LibrarySelectionPlaybackActions(
        items: items,
        onClose: exitSelectionMode,
      ),
      flacEligibleCount: flacEligibleCount?.call() ?? 0,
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
