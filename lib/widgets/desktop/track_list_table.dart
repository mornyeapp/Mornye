import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/catalog_track_selection.dart';
import 'package:mornye/controllers/track_history_snapshot.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/collection_hero/collection_collage.dart'
    show collageTrackKey;
import 'package:mornye/widgets/desktop/desktop_selection.dart';
import 'package:mornye/widgets/desktop/song_drag.dart';
import 'package:mornye/widgets/desktop/track_table.dart';
import 'package:mornye/widgets/preview_button.dart';
import 'package:mornye/widgets/track_card.dart';
import 'package:mornye/widgets/track_collection_quick_actions.dart';
import 'package:mornye/widgets/track_list_tile.dart';
import 'package:mornye/widgets/track_artwork_thumbnail.dart';

/// The desktop song table for album, playlist and folder [Track] lists, in
/// place of
/// [TrackListTile] rows. Right-click opens the track options; a click and
/// Enter run [onActivate], which should match a tap on a mobile row (see
/// [TrackListTile.activate]).
class TrackListTable extends ConsumerStatefulWidget {
  const TrackListTable({
    super.key,
    required this.tracks,
    required this.ids,
    this.historyForRow,
    this.sourceIndexes,
    this.historyAnchorId,
    required this.selectedIds,
    required this.onSelect,
    required this.onActivate,
    this.onContextMenu,
    this.showArtwork = false,
    this.showAlbum = false,
    this.albumLayout = false,
    this.albumArtist,
    this.covers,
    this.artworkSources,
    this.showPreview = false,
    this.onSaveCover,
    this.rowAction,
    this.rowActionWidth = 32,
    this.rowActionPinned = false,
    this.showRowMenu = true,
    this.trailingWidth,
    this.showHeader = true,
    this.numbered = true,
    this.numberColumn = true,
    this.showQuality,
  });

  /// Whether the quality column shows. Null shows it when a song names a
  /// quality; a table that continues another passes that table's answer.
  final bool? showQuality;

  /// The width of [rowAction], which widens the row actions' room.
  final double rowActionWidth;

  /// Shows [rowAction] on every row rather than only under the pointer.
  final bool rowActionPinned;

  /// Whether rows show the options button under the pointer. Without it,
  /// a right click still opens the row's menu.
  final bool showRowMenu;

  /// The room after the time column; null fits the row's buttons.
  final double? trailingWidth;

  /// See [SliverTrackTable.showHeader].
  final bool showHeader;

  /// False leaves the number column empty, for songs in no set order.
  final bool numbered;

  /// False drops the number column, so the artwork starts the row.
  final bool numberColumn;

  /// See [SliverTrackTable.albumLayout] and [SliverTrackTable.albumArtist].
  final bool albumLayout;
  final String? albumArtist;

  final List<Track> tracks;

  /// Selection id of each track, by index.
  final List<String> ids;

  /// Suggestions have no downloads to look up.
  final TrackHistoryForRow? historyForRow;

  /// Find keeps each row's original position for numbering, history and
  /// the collection's full lists of covers and artwork sources.
  final List<int>? sourceIndexes;

  int _sourceIndex(int index) => sourceIndexes?[index] ?? index;

  /// The selected row Enter activates even after scrolling it out of view.
  final String? historyAnchorId;
  final Set<String> selectedIds;
  final void Function(String id, DesktopClick kind, List<String> orderedIds)
  onSelect;

  /// Runs the row at this index.
  final ValueChanged<int> onActivate;

  /// Opens the menu of the row at this index. Defaults to the track options
  /// of the row's ellipsis button.
  final void Function(int index, Offset position)? onContextMenu;

  /// Playlists show artwork and the album; albums show track numbers.
  final bool showArtwork;
  final bool showAlbum;

  /// The artwork of each row where the page looked it up, such as a
  /// playlist whose stored covers this device cannot load. Null shows each
  /// track's own cover.
  final List<String?>? covers;

  /// Original filenames for matching artwork in a Library collection.
  final List<String?>? artworkSources;

  /// Search results keep the preview button of their phone rows beside the
  /// title.
  final bool showPreview;

  /// Saves the cover of the row at this index on a long press of its
  /// artwork, as the phone search rows do.
  final ValueChanged<int>? onSaveCover;

  /// A button before the More button of the row at this index, such as the
  /// add button of playlist suggestions.
  final Widget Function(int index)? rowAction;

  @override
  ConsumerState<TrackListTable> createState() => _TrackListTableState();
}

/// Sorting only needs song metadata. Build the controls and playback lookup
/// when a row comes into view and keep them for subsequent selections.
class _TrackListRow extends TrackTableRow {
  _TrackListRow(this._table, this._index, Track track, this._source)
    : super(
        id: _source.ids[_index],
        number: !_source.numbered
            ? null
            : _source.showArtwork
            ? _source._sourceIndex(_index) + 1
            : track.trackNumber,
        disc: track.discNumber,
        title: track.name,
        artist: track.artistName,
        album: track.albumName,
        quality: track.audioQuality,
        duration: track.duration > 0 ? Duration(seconds: track.duration) : null,
        cover: _source.showArtwork ? collageTrackKey(track) : null,
      );

  final _TrackListTableState _table;
  final int _index;
  // An outgoing row may still be laid out after the table has a shorter list.
  final TrackListTable _source;
  late final _cells = _table._buildCells(_source, _index);

  @override
  Widget? get leading => _cells.leading;
  @override
  Widget get titleTrailing => _cells.status;
  @override
  Widget? get titleEnd => _cells.preview;
  @override
  Widget? get pinned => _cells.pinned;
  @override
  Widget? get trailing => _cells.actions;
  @override
  Provider<MediaPlaybackUi> get playback => _cells.playback;
}

class _TrackListTableState extends ConsumerState<TrackListTable> {
  // Selection changes keep the same rows and the table's sort order.
  late TrackTableRows _rows = _buildRows();
  Map<String, int> get _indexById => _rows.order.positions;
  bool? _hasQuality;
  late final _albumMark = ValueNotifier<String?>(null)
    ..addListener(() => setState(() {}));

  @override
  void dispose() {
    _albumMark.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(TrackListTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.showArtwork != oldWidget.showArtwork ||
        widget.showPreview != oldWidget.showPreview ||
        (widget.onSaveCover == null) != (oldWidget.onSaveCover == null) ||
        (widget.rowAction == null) != (oldWidget.rowAction == null) ||
        widget.rowActionPinned != oldWidget.rowActionPinned ||
        widget.showRowMenu != oldWidget.showRowMenu ||
        widget.numbered != oldWidget.numbered ||
        !listEquals(widget.sourceIndexes, oldWidget.sourceIndexes) ||
        !listEquals(widget.covers, oldWidget.covers) ||
        !listEquals(widget.artworkSources, oldWidget.artworkSources) ||
        !listEquals(widget.tracks, oldWidget.tracks) ||
        !listEquals(widget.ids, oldWidget.ids) ||
        widget.historyForRow != oldWidget.historyForRow) {
      _rows = _buildRows(
        identical(widget.ids, oldWidget.ids) ? _rows.order : null,
      );
    }
  }

  TrackTableRows _buildRows([CatalogTrackOrder? order]) {
    final table = widget;
    assert(table.tracks.length == table.ids.length);
    _hasQuality = null;
    return TrackTableRows(
      order ?? CatalogTrackOrder(table.ids),
      (i) => _TrackListRow(this, i, table.tracks[i], table),
      discAt: (i) => table.tracks[i].discNumber,
      hasTrailing:
          table.showRowMenu ||
          table.rowAction != null ||
          !table.rowActionPinned,
    );
  }

  bool get _showQuality =>
      widget.showQuality ??
      (_hasQuality ??= widget.tracks.any(
        (track) => track.audioQuality?.isNotEmpty ?? false,
      ));

  ({
    Widget? leading,
    Widget status,
    Widget? preview,
    Widget? pinned,
    Widget? actions,
    Provider<MediaPlaybackUi> playback,
  })
  _buildCells(TrackListTable table, int i) {
    final track = table.tracks[i];
    final source = table._sourceIndex(i);
    Widget status({bool menu = false}) =>
        _HistoryCell(track, table.historyForRow, source, menu: menu);

    Widget artwork() {
      final covers = table.covers;
      final sources = table.artworkSources;
      final cover = _Artwork(
        url: covers != null ? covers[source] : track.coverUrl,
        songFile: sources?[source],
        title: track.name,
        onSave: table.onSaveCover == null
            ? null
            : () {
                final index = _indexById[table.ids[i]];
                if (mounted && index != null) widget.onSaveCover?.call(index);
              },
      );
      if (sources == null) return cover;
      return TrackArtworkThumbnail(
        source: sources[source] ?? '',
        title: track.name,
        artist: track.artistName,
        album: track.albumName,
        size: 32,
        radius: 4,
        child: cover,
      );
    }

    final action = table.rowAction?.call(i);
    return (
      leading: table.showArtwork ? artwork() : null,
      status: status(),
      preview: table.showPreview
          ? PreviewButton(track: track, size: 20, dense: true)
          : null,
      pinned: table.rowActionPinned ? action : null,
      actions: !table.showRowMenu && table.rowActionPinned
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!table.rowActionPinned) ?action,
                if (table.showRowMenu) status(menu: true),
              ],
            ),
      playback: catalogTrackPlaybackUiProvider(catalogTrackKey(track)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    // Keep the keyboard target's page subscribed when it leaves the
    // viewport. Enter must still see its last database answer and updates.
    final anchor = widget.albumLayout && widget.selectedIds.isEmpty
        ? _albumMark.value
        : widget.historyAnchorId;
    final index = anchor == null ? null : _indexById[anchor];
    final history = widget.historyForRow;
    if (index != null && history != null) {
      ref.listen(history(widget._sourceIndex(index)), (_, _) {});
    }
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: wideListInset(context)),
      sliver: SliverTrackTable(
        rows: rows,
        uniformRowHeight: widget.rowAction == null,
        showHeader: widget.showHeader,
        // The More button's own 32 pt, as in the dense quick actions.
        trailingWidth:
            widget.trailingWidth ??
            (widget.rowAction == null
                ? TrackTableLayout.trailing
                : math.max(
                    TrackTableLayout.trailing,
                    widget.rowActionWidth + 32,
                  )),
        columns: [
          if (widget.numberColumn) TrackTableColumn.number,
          TrackTableColumn.title,
          TrackTableColumn.artist,
          if (widget.showAlbum) TrackTableColumn.album,
          // Catalog pages often list no quality before a download.
          if (!widget.albumLayout && _showQuality) TrackTableColumn.quality,
          TrackTableColumn.duration,
        ],
        selectedIds: widget.selectedIds,
        markedRow: widget.albumLayout ? _albumMark : null,
        albumLayout: widget.albumLayout,
        albumArtist: widget.albumArtist,
        onSelect: widget.onSelect,
        onActivate: (id) {
          final index = _indexById[id];
          if (index != null) widget.onActivate(index);
        },
        songDrag: (id) => SongDrag.row<int>(
          id,
          songs: _indexById,
          selectedIds: widget.selectedIds,
          title: (index) => widget.tracks[index].name,
          track: (index) => widget.tracks[index],
        ),
        onContextMenu: (id, position) {
          final index = _indexById[id];
          if (index == null) return;
          final override = widget.onContextMenu;
          if (override != null) return override(index, position);
          TrackCollectionQuickActions.showTrackOptionsSheet(
            context,
            ref,
            widget.tracks[index],
            position: position,
            hasLocalPlaybackCandidate:
                history != null &&
                ref.read(history(widget._sourceIndex(index))),
          );
        },
      ),
    );
  }
}

class _HistoryCell extends ConsumerWidget {
  const _HistoryCell(
    this.track,
    this.history,
    this.index, {
    required this.menu,
  });

  final Track track;
  final TrackHistoryForRow? history;
  final int index;
  final bool menu;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lookup = history;
    final downloaded = lookup != null && ref.watch(lookup(index));
    return menu
        ? TrackCollectionQuickActions(
            track: track,
            hasLocalPlaybackCandidate: downloaded,
            dense: true,
          )
        : TrackListTileBadges(track: track, isInHistory: downloaded);
  }
}

class _Artwork extends StatelessWidget {
  const _Artwork({
    required this.url,
    required this.title,
    this.songFile,
    this.onSave,
  });

  final String? url;
  final String? songFile;
  final String title;

  /// Saves the cover on a long press.
  final VoidCallback? onSave;

  @override
  Widget build(BuildContext context) {
    final url = this.url;
    // Collection tracks can carry a local artwork path.
    final image = LocalOrNetworkCoverImage(
      url: url ?? '',
      songFile: songFile,
      width: 32,
      height: 32,
      borderRadius: BorderRadius.circular(4),
      networkCacheWidth: 96,
      localCacheWidth: 96,
      placeholder: (_) => const TrackCoverPlaceholder(size: 32),
    );
    final onSave = this.onSave;
    if (onSave == null || url == null || url.isEmpty) return image;
    return Semantics(
      label:
          '${context.l10n.dialogDownload} '
          '${context.l10n.editMetadataFieldCover}: $title',
      button: true,
      onLongPress: onSave,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onLongPress: onSave,
        child: image,
      ),
    );
  }
}
