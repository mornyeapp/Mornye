import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/track_history_snapshot.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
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
    this.isInHistory,
    this.historyForRow,
    this.historyIndexes,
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
    this.numbers,
    this.showQuality,
  }) : assert((isInHistory == null) != (historyForRow == null));

  /// The number of each row with artwork where it is not its place in
  /// [tracks], such as a found song's place in the whole list.
  final List<int>? numbers;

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

  /// Whether each track, by index, is downloaded. For long lists, pass
  /// [historyForRow] instead to look up only the pages in view.
  final List<bool>? isInHistory;
  final TrackHistoryForRow? historyForRow;

  /// Positions in the full list when Find shows only matching rows.
  final List<int>? historyIndexes;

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

class _TrackListTableState extends ConsumerState<TrackListTable> {
  // Rows depend only on the tracks, ids, history flags and artwork, so a
  // selection change keeps the same list and the table keeps its order.
  late List<TrackTableRow> _rows = _buildRows();
  late Map<String, int> _indexById;
  late bool _hasQuality;
  final _albumMark = ValueNotifier<String?>(null);

  @override
  void initState() {
    super.initState();
    _albumMark.addListener(_markChanged);
  }

  void _markChanged() => setState(() {});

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
        !listEquals(widget.numbers, oldWidget.numbers) ||
        !listEquals(widget.covers, oldWidget.covers) ||
        !listEquals(widget.artworkSources, oldWidget.artworkSources) ||
        !listEquals(widget.tracks, oldWidget.tracks) ||
        !listEquals(widget.ids, oldWidget.ids) ||
        widget.historyForRow != oldWidget.historyForRow ||
        !listEquals(widget.historyIndexes, oldWidget.historyIndexes) ||
        !listEquals(widget.isInHistory, oldWidget.isInHistory)) {
      _rows = _buildRows();
    }
  }

  List<TrackTableRow> _buildRows() {
    final TrackListTable(
      :tracks,
      :ids,
      :isInHistory,
      :showArtwork,
      :covers,
      :showPreview,
      :onSaveCover,
    ) = widget;
    // Sorting moves the rows without changing their source indexes. Resolve
    // badges and menus only when mounted and keep the table's order intact.
    final history = widget.historyForRow;
    Widget status(int i, {bool menu = false}) => history == null
        ? _historyCell(tracks[i], isInHistory![i], menu: menu)
        : _PagedHistoryCell(
            tracks[i],
            history,
            widget.historyIndexes?[i] ?? i,
            menu: menu,
          );

    Widget artwork(int i) {
      final track = tracks[i];
      final cover = _Artwork(
        url: covers != null ? covers[i] : track.coverUrl,
        songFile: widget.artworkSources?[i],
        title: track.name,
        onSave: onSaveCover == null ? null : () => widget.onSaveCover?.call(i),
      );
      final sources = widget.artworkSources;
      if (sources == null) return cover;
      return TrackArtworkThumbnail(
        source: sources[i] ?? '',
        title: track.name,
        artist: track.artistName,
        album: track.albumName,
        size: 32,
        radius: 4,
        child: cover,
      );
    }

    final rows = [
      for (var i = 0; i < tracks.length; i++)
        TrackTableRow(
          id: ids[i],
          number: !widget.numbered
              ? null
              : showArtwork
              ? (widget.numbers?[i] ?? i + 1)
              : tracks[i].trackNumber,
          disc: tracks[i].discNumber,
          title: tracks[i].name,
          artist: tracks[i].artistName,
          album: tracks[i].albumName,
          quality: tracks[i].audioQuality,
          duration: tracks[i].duration > 0
              ? Duration(seconds: tracks[i].duration)
              : null,
          leading: showArtwork ? artwork(i) : null,
          titleTrailing: status(i),
          // At the column's end, so the buttons line up whatever the title.
          titleEnd: showPreview
              ? PreviewButton(track: tracks[i], size: 20, dense: true)
              : null,
          // Reads the current callback, as the rows outlive it.
          pinned: widget.rowActionPinned ? widget.rowAction?.call(i) : null,
          trailing: !widget.showRowMenu && widget.rowActionPinned
              ? null
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!widget.rowActionPinned) ?widget.rowAction?.call(i),
                    if (widget.showRowMenu) status(i, menu: true),
                  ],
                ),
          playback: catalogTrackPlaybackUiProvider(catalogTrackKey(tracks[i])),
        ),
    ];
    _indexById = {for (var i = 0; i < rows.length; i++) rows[i].id: i};
    _hasQuality = rows.any((row) => row.quality?.isNotEmpty ?? false);
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows;
    // Keep the keyboard target's page subscribed when it leaves the
    // viewport. Enter must still see its last database answer and updates.
    final anchor = widget.albumLayout && widget.selectedIds.isEmpty
        ? _albumMark.value
        : widget.historyAnchorId;
    final index = _indexById[anchor];
    final history = widget.historyForRow;
    if (index != null && history != null) {
      ref.listen(history(widget.historyIndexes?[index] ?? index), (_, _) {});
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
          if (widget.showQuality ?? _hasQuality) TrackTableColumn.quality,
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
                widget.isInHistory?[index] ??
                ref.read(
                  widget.historyForRow!(widget.historyIndexes?[index] ?? index),
                ),
          );
        },
      ),
    );
  }
}

Widget _historyCell(Track track, bool downloaded, {required bool menu}) => menu
    ? TrackCollectionQuickActions(
        track: track,
        hasLocalPlaybackCandidate: downloaded,
        dense: true,
      )
    : TrackListTileBadges(track: track, isInHistory: downloaded);

class _PagedHistoryCell extends ConsumerWidget {
  const _PagedHistoryCell(
    this.track,
    this.history,
    this.index, {
    required this.menu,
  });

  final Track track;
  final TrackHistoryForRow history;
  final int index;
  final bool menu;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      _historyCell(track, ref.watch(history(index)), menu: menu);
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
