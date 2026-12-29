import 'dart:async' show scheduleMicrotask;
import 'dart:collection';
import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart'
    show ValueListenable, listEquals, setEquals, visibleForTesting;
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:mornye/controllers/catalog_track_selection.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/album_track_time.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/audio_quality_badge_policy.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/collection_hero/collection_link.dart';
import 'package:mornye/widgets/collection_hero/pane_head_frost.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_list_cursor.dart';
import 'package:mornye/widgets/desktop/desktop_row_ink.dart';
import 'package:mornye/widgets/desktop/desktop_selection.dart';
import 'package:mornye/widgets/desktop/desktop_table_columns.dart';
import 'package:mornye/widgets/desktop/list_tab_stop.dart';
import 'package:mornye/widgets/desktop/row_action_reveal.dart';
import 'package:mornye/widgets/desktop/song_drag.dart';
import 'package:mornye/widgets/desktop/track_table_stage.dart';
import 'package:mornye/widgets/kept_builder.dart';
import 'package:mornye/widgets/now_playing_indicator.dart';
import 'package:mornye/widgets/row_player_face.dart' show TableRowPlayer;
import 'package:mornye/widgets/settings_group.dart'
    show connectedRowRadius, settingsGroupColor;
import 'package:mornye/widgets/sliver_layout_info_builder.dart';
import 'package:mornye/widgets/track_card.dart' show CurrentTrackArtworkTheme;

part 'track_table_widths.dart';

/// A column of a [SliverTrackTable], in display order. Genre and favorite
/// belong to the library layout.
enum TrackTableColumn {
  number,
  title,
  artist,
  album,
  genre,
  favorite,
  quality,
  duration,
}

/// How a Material table's rows sit on the page: on one group box behind
/// the whole run, or each on its own box in a connected run, as phone
/// lists are. [TrackTableLayout.materialRowSurface] picks one.
enum TrackTableRowSurface { group, boxed }

/// The column a [SliverTrackTable] is sorted by, and its direction.
typedef TrackTableSort = ({TrackTableColumn column, bool ascending});

/// [column]'s name, as its header or a screen reader gives it.
String trackTableColumnLabel(BuildContext context, TrackTableColumn column) =>
    _TrackTableHeader._label(context, column);

/// One song in a [SliverTrackTable]. Plain values drive sorting; the widgets
/// only decorate the row.
class TrackTableRow {
  const TrackTableRow({
    required this.id,
    required this.title,
    int? number,
    this.artist,
    this.fileFormat,
    this.album,
    this.quality,
    this.duration,
    this.durationText,
    this.leading,
    this.titleTrailing,
    this.titleEnd,
    this.trailing,
    this.pinned,
    this.playback,
    this.disc,
    this.genre,
    this.favorite,
    this.onToggleFavorite,
    this.explicit = false,
    this.cover,
  }) : number = number != null && number > 0 ? number : null;

  /// Selection id, unique within the table.
  final String id;
  final String title;

  /// The track number; 0 or below, how a missing one is saved, reads as none.
  final int? number;

  /// The disc number, for the album layout's disc headings.
  final int? disc;
  final String? artist;
  final String? fileFormat;
  String? get displayArtist =>
      fileFormat == null ? artist : albumTrackCredit(artist ?? '', fileFormat);
  final String? album;

  /// Format or quality label, such as "FLAC 24-bit/96kHz".
  final String? quality;
  final Duration? duration;
  final String? durationText;
  String? get displayDuration =>
      durationText ?? (duration == null ? null : _formatDuration(duration!));

  /// Artwork at the start of the title cell.
  final Widget? leading;

  /// Badges after the title, such as Explicit or In Library.
  final Widget? titleTrailing;

  /// A button at the end of the title column, such as a preview, so it
  /// lines up from row to row whatever the title's length.
  final Widget? titleEnd;

  /// Row actions at the end of the row, such as the options button. They show
  /// on hover, selection, keyboard focus or while the row is current.
  final Widget? trailing;

  /// Whether [trailing] only plays the song, which beside a page's cover
  /// the row's number does.
  bool get trailingPlays => false;

  /// A button after [trailing] that every row shows, such as the add
  /// button of suggested songs.
  final Widget? pinned;

  /// How this song follows the player, such as
  /// [mediaItemPlaybackUiProvider] for a Library file or
  /// [catalogTrackPlaybackUiProvider] for a catalog track. With one, a
  /// Material row marks itself while it is the current track.
  final ProviderListenable<MediaPlaybackUi>? playback;

  final String? genre;

  /// Whether the song is a favorite, for the library layout's star.
  final ProviderListenable<bool>? favorite;

  /// Adds the song to the favorites or takes it out, from the star.
  final VoidCallback? onToggleFavorite;

  /// Marks the song explicit with a small square before the library
  /// layout's More button.
  final bool explicit;

  /// The cover at the head of its page this song belongs to, as
  /// [CollectionLink] ties them.
  final Object? cover;
}

/// The source already knows its row IDs and whether it has actions.
/// Materialize a row only on display or when a sort needs its metadata.
class TrackTableRows extends UnmodifiableListView<TrackTableRow> {
  factory TrackTableRows(
    CatalogTrackOrder order,
    TrackTableRow Function(int) build, {
    required bool hasTrailing,
    int? Function(int)? discAt,
  }) {
    final cache = List<TrackTableRow?>.filled(order.length, null);
    return TrackTableRows._(
      order,
      hasTrailing,
      discAt,
      cache,
      Iterable.generate(cache.length, (i) => cache[i] ??= build(i)),
    );
  }

  TrackTableRows._(
    this.order,
    this.hasTrailing,
    this.discAt,
    this._cache,
    super.source,
  );
  final CatalogTrackOrder order;
  final bool hasTrailing;
  final int? Function(int)? discAt;
  final List<TrackTableRow?> _cache;

  @visibleForTesting
  int get materializedCount => _cache.nonNulls.length;
}

/// Album rows and playback use the record's original, unqualified ID.
String libraryRecordId(UnifiedLibraryItem item) =>
    item.historyItem?.id ?? item.localItem?.id ?? item.id;

PlaybackRowKey libraryPlaybackKey(UnifiedLibraryItem item) =>
    (id: libraryRecordId(item), path: item.filePath);

/// Library songs, albums and folders sort and select by their original metadata.
/// Format only the cells the table shows or uses as a sort key.
class LibraryTrackTableRow extends TrackTableRow {
  LibraryTrackTableRow(
    this.item,
    this.mode, {
    required super.id,
    super.number,
    super.disc,
    super.explicit,
    super.genre,
    super.leading,
    super.titleTrailing,
    super.favorite,
    super.onToggleFavorite,
    this.albumTime,
    this.showFormat = false,
  }) : super(
         title: item.trackName,
         artist: item.artistName,
         album: item.albumName,
       );

  final UnifiedLibraryItem item;
  final String mode;

  /// Folders keep the table's standard duration and quality labels.
  final AlbumTrackTime? albumTime;
  final bool showFormat;
  late final _format = libraryTrackFileFormat(
    item.historyItem?.format ?? item.localItem?.format,
    item.filePath,
    fileName: item.historyItem?.safFileName,
  );
  late final _quality = albumTime == null
      ? item.qualityForMode(mode)
      : albumTrackQuality(item.qualityForMode(mode), _format);
  late final _duration = switch (item.historyItem?.duration ??
      item.localItem?.duration) {
    final seconds? when seconds > 0 && albumTime != AlbumTrackTime.hidden =>
      Duration(seconds: seconds),
    _ => null,
  };
  late final _durationText = albumTime?.label(duration?.inSeconds);
  late final _playback = mediaItemPlaybackUiProvider(libraryPlaybackKey(item));

  @override
  String? get fileFormat => showFormat ? _format : null;
  @override
  String? get quality => _quality;
  @override
  Duration? get duration => _duration;
  @override
  String? get durationText => _durationText;
  @override
  Provider<MediaPlaybackUi> get playback => _playback;
}

/// Desktop song list: a header of sortable columns over one row per song.
///
/// Clicking a header sorts by that column, again reverses the order, and a
/// third click restores the original order. Rows follow the desktop list
/// gestures: a click runs [onActivate], Cmd/Ctrl-click toggles, Shift-click
/// selects a range in the shown order, and a right-click runs
/// [onContextMenu]. Wrap the screen in a [DesktopListScope]
/// for the keyboard.
///
/// Lists sorted by their source, such as the paged Library, pass [onSort]:
/// the table then shows [sort] and leaves [rows] in the given order, and only
/// [sortableColumns] take header clicks.
class SliverTrackTable extends StatefulWidget {
  const SliverTrackTable({
    super.key,
    required this.rows,
    required this.columns,
    required this.selectedIds,
    required this.onSelect,
    required this.onActivate,
    this.onContextMenu,
    this.songDrag,
    this.onHeaderContextMenu,
    this.columnWidths,
    this.sort,
    this.onSort,
    this.sortableColumns,
    this.albumLayout = false,
    this.albumArtist,
    this.albumCompact = false,
    this.albumStriped = false,
    this.markedRow,
    this.uniformRowHeight = false,
    this.libraryLayout = false,
    this.showHeader = true,
    this.trailingWidth = TrackTableLayout.trailing,
    this.materialMargin = TrackTableLayout.materialMargin,
  });

  /// False leaves out the column header, for a list under its own heading
  /// that continues the columns of a table above it.
  final bool showHeader;

  /// The room of the row actions at the end of each row.
  final double trailingWidth;

  /// A Material table's side margin in its pane, the page's own edge: the
  /// detail header's 20 dp by default.
  final double materialMargin;

  /// The compact album layout: no column headers, the number,
  /// title and duration with a "More" button, the artist under the title only
  /// when it differs from [albumArtist], separators from the title column,
  /// and a play glyph in place of the number under the pointer. A click
  /// marks one row and a double click plays it; Cmd/Ctrl and Shift still
  /// select. Disc headings appear when the rows hold more than one disc.
  /// [columns], sorting and the rows' trailing widgets do not apply.
  final bool albumLayout;

  /// The album's artist, which album rows leave out.
  final String? albumArtist;

  /// [albumLayout] rows of an album beside its cover on an artist page:
  /// 54pt rows whose fill starts 25pt before the number, ruled from the
  /// number to the end, with no side margin.
  final bool albumCompact;

  /// [albumCompact] rows on one line each, every other one filled in place
  /// of the lines, with the More button under the pointer only.
  final bool albumStriped;

  /// The marked row when several tables share one mark, as an artist
  /// page's albums do; each table keeps its own mark otherwise.
  final ValueNotifier<String?>? markedRow;

  /// A striped song list with dividers between [columns]. Rows are marked
  /// and played as in [albumLayout].
  final bool libraryLayout;

  /// Uses the first column row as the extent for every row. Callers opt in
  /// only when artwork, badges and actions have uniform height. Album rows
  /// and text scaled above 200% retain variable layout.
  final bool uniformRowHeight;

  final List<TrackTableRow> rows;
  final List<TrackTableColumn> columns;
  final Set<String> selectedIds;

  /// A click of `kind` on the row `id`; `orderedIds` lists the rows in the
  /// order shown.
  final void Function(String id, DesktopClick kind, List<String> orderedIds)
  onSelect;

  /// Plays or opens the row with this id.
  final ValueChanged<String> onActivate;

  /// Opens the row's menu at a global position.
  final void Function(String id, Offset position)? onContextMenu;

  /// The songs the mouse drags from the row with this id to a playlist.
  final SongDrag<Object?>? Function(String id)? songDrag;

  /// Opts this table into draggable dividers and double-click sizing.
  final DesktopTableWidths? columnWidths;

  final void Function(Offset position, VoidCallback fitAll, VoidCallback reset)?
  onHeaderContextMenu;

  /// The sort shown when [onSort] is set; null is the source's own order.
  final TrackTableSort? sort;

  /// Asks the source to sort by the next state of a clicked header, null
  /// when a third click restores the source's own order.
  final ValueChanged<TrackTableSort?>? onSort;

  /// Columns whose headers sort; all of them when null.
  final Set<TrackTableColumn>? sortableColumns;

  @override
  State<SliverTrackTable> createState() => _SliverTrackTableState();
}

class _SliverTrackTableState extends State<SliverTrackTable>
    with DesktopListCursor<SliverTrackTable>, TickerProviderStateMixin {
  TrackTableSort? _localSort;

  /// Beside the cover of a Material page the row that plays holds the
  /// player, and songs and covers light each other.
  TrackTableStage? _stage;
  ValueNotifier<PointedCover?>? _link;
  ProviderSubscription<String?>? _song;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _link = CollectionLink.maybeOf(context);
    final onStage = _link != null && _keyboardRows;
    if (onStage == (_stage != null)) return;
    if (!onStage) return _leaveStage();
    final stage = _stage = TrackTableStage(this);
    _song = ProviderScope.containerOf(context, listen: false).listen(
      currentMediaItemProvider.select((item) => item.value?.id),
      (_, _) => stage.songChanged(),
    );
  }

  void _leaveStage() {
    _song?.close();
    _song = null;
    _stage?.dispose();
    _stage = null;
  }

  @override
  (double, double?)? cursorGeometry(RenderBox box, int at, int to) =>
      switch (_stage) {
        null => super.cursorGeometry(box, at, to),
        final stage => (
          stage.offsetOf(to) - stage.offsetOf(at),
          stage.extentOf(to),
        ),
      };

  void _activate(String id) {
    if (!(_stage?.holds(id) ?? false)) return widget.onActivate(id);
    final container = ProviderScope.containerOf(context, listen: false);
    container
        .read(musicPlayerControllerProvider)
        .togglePlayPause(container.read(playbackPlayingProvider));
  }

  // The shown rows, kept while the rows and the applied sort stay the same,
  // so a selection change does not sort again.
  List<TrackTableRow>? _source;
  TrackTableSort? _sortedBy;
  List<TrackTableRow> _rows = const [];
  late CatalogTrackOrder _order;
  bool _hasTrailing = false;

  // Album layout: row indexes, with a disc heading (disc set) before each
  // disc's run when the rows hold several discs in disc order.
  List<({int row, int? disc})>? _albumEntries;

  // The album or library row a plain click marked while nothing is selected.
  String? _ownMark;
  String? get _markedId => widget.markedRow?.value ?? _ownMark;

  @override
  CatalogTrackOrder get cursorOrder => _order;

  @override
  double get cursorHeaderHeight =>
      widget.showHeader ? TrackTableLayout.headerHeightFor(context) : 0;

  bool get _keyboardRows =>
      isDesktopPlatform &&
      !context.isMornye &&
      !widget.albumLayout &&
      !widget.libraryLayout;

  void _clickRow(String id, List<String> orderedIds) {
    final keyboardRows = _keyboardRows;
    handleDesktopRowClick(
      id,
      select: (kind) {
        // A Shift range with nothing selected starts at the row clicked last.
        final cursor = cursorId;
        if (keyboardRows &&
            kind == DesktopClick.extend &&
            widget.selectedIds.isEmpty &&
            cursor != null &&
            cursor != id &&
            _order.positions.containsKey(cursor)) {
          widget.onSelect(cursor, DesktopClick.replace, orderedIds);
        }
        widget.onSelect(id, kind, orderedIds);
      },
      activate: () => _activate(id),
    );
    if (keyboardRows) cursorId = id;
  }

  /// Moves the selection a row up or down from the last row reached, or to
  /// the first or last row, or grows it there with [extend], and scrolls the
  /// row into view. With nothing selected, Up and Down select the row to
  /// start from. Keys pressed on a control outside the rows, [from], are not
  /// the table's.
  bool _moveCursor(
    DesktopArrow arrow, {
    required bool extend,
    BuildContext? from,
  }) {
    if (!mounted ||
        !_keyboardRows ||
        arrow == DesktopArrow.left ||
        arrow == DesktopArrow.right) {
      return false;
    }
    final fromRow = from?.findAncestorWidgetOfExactType<_RowAnchor>();
    if (from != null && !identical(fromRow?.rows, cursorItems)) return false;
    late final container = ProviderScope.containerOf(context, listen: false);
    return moveCursor(
      arrow,
      extend: extend,
      focused: fromRow?.id,
      selected: widget.selectedIds,
      onSelect: widget.onSelect,
      playing: (index) {
        final playback = _rows[index].playback;
        return playback != null && container.read(playback).isCurrent;
      },
    );
  }

  BuildContext? _rowOf(BuildContext control) {
    final row = control.findAncestorStateOfType<_RowAnchorState>();
    return identical(row?.widget.rows, cursorItems) ? row!.context : null;
  }

  TrackTableSort? get _sort => widget.onSort == null ? _localSort : widget.sort;

  @override
  void initState() {
    super.initState();
    widget.markedRow?.addListener(_sharedMarkChanged);
  }

  @override
  void didUpdateWidget(covariant SliverTrackTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.markedRow != widget.markedRow) {
      oldWidget.markedRow?.removeListener(_sharedMarkChanged);
      widget.markedRow?.addListener(_sharedMarkChanged);
    }
  }

  @override
  void dispose() {
    widget.markedRow?.removeListener(_sharedMarkChanged);
    _leaveStage();
    super.dispose();
  }

  void _sharedMarkChanged() {
    if (mounted) setState(() {});
  }

  void _sortBy(TrackTableColumn column) {
    final current = _sort;
    final TrackTableSort? next;
    if (current?.column != column) {
      next = (column: column, ascending: true);
    } else if (current!.ascending) {
      next = (column: column, ascending: false);
    } else {
      next = null;
    }
    final onSort = widget.onSort;
    if (onSort != null) {
      onSort(next);
    } else {
      setState(() => _localSort = next);
    }
  }

  void _updateRows() {
    final rows = widget.rows;
    final sort = widget.onSort == null ? _localSort : null;
    if (identical(rows, _source) && sort == _sortedBy) return;
    _source = rows;
    _sortedBy = sort;
    _rows = sort == null
        ? rows
        : [for (final i in _sortOrder(rows, sort)) rows[i]];
    _order = switch (_rows) {
      TrackTableRows(:final order) => order,
      _ => CatalogTrackOrder([for (final row in _rows) row.id]),
    };
    _hasTrailing = rows is TrackTableRows
        ? rows.hasTrailing
        : rows.any((row) => row.trailing != null || row.pinned != null);
    _albumEntries = null;
    _oneArtist = null;
  }

  bool? _oneArtist;

  static List<({int row, int? disc})> _discEntries(List<TrackTableRow> rows) {
    final discAt = rows is TrackTableRows ? rows.discAt : null;
    final headings = <int, int>{};
    var last = 0;
    for (var i = 0; i < rows.length; i++) {
      final number = discAt == null ? rows[i].disc : discAt(i);
      final disc = math.max(number ?? 1, 1);
      if (disc < last) return const [];
      if (disc != last) headings[i] = disc;
      last = disc;
    }
    // A single disc uses the row indexes directly.
    if (headings.length < 2) return const [];
    return [
      for (var i = 0; i < rows.length; i++) ...[
        if (headings[i] case final disc?) (row: i, disc: disc),
        (row: i, disc: null),
      ],
    ];
  }

  bool _albumRowSelected(String id) => widget.selectedIds.isEmpty
      ? id == _markedId
      : widget.selectedIds.contains(id);

  void _markAlbumRow(String id) {
    if (_markedId == id) return;
    // A shared mark rebuilds every table that holds it.
    if (widget.markedRow case final shared?) {
      shared.value = id;
    } else {
      setState(() => _ownMark = id);
    }
    DesktopListScope.markActivation(context, _activateMarkedRow);
  }

  /// Enter plays the marked row while nothing is selected.
  bool _activateMarkedRow() {
    final id = _markedId;
    if (!mounted || id == null || widget.selectedIds.isNotEmpty) return false;
    if (!_order.positions.containsKey(id)) return false;
    widget.onActivate(id);
    return true;
  }

  void _clickAlbumRow(String id) {
    final orderedIds = _order;
    handleDesktopRowMarkClick(
      id,
      select: (kind) {
        // A modifier click grows the selection from the marked row.
        final marked = _markedId;
        if (marked != null && widget.selectedIds.isEmpty) {
          widget.onSelect(marked, DesktopClick.replace, orderedIds);
        }
        widget.onSelect(id, kind, orderedIds);
      },
      mark: () {
        if (widget.selectedIds.isNotEmpty) {
          widget.onSelect(id, DesktopClick.replace, orderedIds);
        } else {
          _markAlbumRow(id);
        }
      },
      activate: () => widget.onActivate(id),
    );
  }

  Widget _buildAlbumList() {
    final rows = _rows;
    final entries = _albumEntries ??= _discEntries(rows);
    final count = entries.isEmpty ? rows.length : entries.length;
    final albumArtist = widget.albumArtist?.trim().toLowerCase();
    final onContextMenu = widget.onContextMenu;
    final focus = DesktopListScope.focusOf(context);
    final compact = widget.albumCompact;
    // Album rows keep a star gutter before their fill, inside the inset.
    const gutter = TrackTableLayout.albumStarGutter;
    return SliverPadding(
      padding: compact
          ? EdgeInsets.zero
          : const EdgeInsetsDirectional.only(
              start: TrackTableLayout.albumListInset - gutter,
              end: TrackTableLayout.albumListInset,
            ),
      sliver: SliverList.builder(
        itemCount: count,
        itemBuilder: (context, index) {
          final entry = entries.isEmpty ? null : entries[index];
          if (entry?.disc case final disc?) {
            final key = ValueKey('disc-$disc');
            return compact
                ? _AlbumDiscHeading(key: key, disc: disc)
                : Padding(
                    key: key,
                    padding: const EdgeInsetsDirectional.only(start: gutter),
                    child: _AlbumDiscHeading(disc: disc),
                  );
          }
          final row = rows[entry?.row ?? index];
          final artist = row.displayArtist?.trim();
          return SongDragSource(
            key: ValueKey(row.id),
            drag: widget.songDrag?.call(row.id),
            child: _AlbumRowView(
              row: row,
              artist:
                  artist == null ||
                      artist.isEmpty ||
                      artist.toLowerCase() == albumArtist
                  ? null
                  : artist,
              last:
                  index == count - 1 ||
                  (entry != null && entries[index + 1].disc != null),
              compact: compact,
              stripe: widget.albumStriped ? (entry?.row ?? index).isOdd : null,
              selected: _albumRowSelected(row.id),
              focus: focus,
              onTap: () => _clickAlbumRow(row.id),
              onPlay: () => widget.onActivate(row.id),
              onContextMenu: onContextMenu == null
                  ? null
                  : (position) {
                      _markAlbumRow(row.id);
                      onContextMenu(row.id, position);
                    },
            ),
          );
        },
      ),
    );
  }

  Widget _header(Widget child, _TableWidths? widths) {
    final preferences = widget.columnWidths;
    if (preferences == null || widths == null) return child;
    return _AdjustableHeader(
      preferences: preferences,
      widths: widths,
      rows: () => _rows,
      onContextMenu: (position, fitAll, reset) =>
          widget.onHeaderContextMenu?.call(position, fitAll, reset),
      child: child,
    );
  }

  Widget _buildLibraryTable(Map<String, double> preferred) {
    final rows = _rows;
    final sort = _sort;
    final columns = widget.columns;
    final onContextMenu = widget.onContextMenu;
    final focus = DesktopListScope.focusOf(context);
    final rowHeight = TrackTableLayout.libraryRowHeightFor(context);
    return SliverLayoutInfoBuilder<double>(
      select: (constraints) => constraints.crossAxisExtent,
      builder: (context, extent) {
        final layout = _TableWidths.library(columns, extent, preferred);
        final widths = layout.widths;
        return SliverMainAxisGroup(
          slivers: [
            // The list slides under the page's toolbar as a whole, so names
            // that stayed would stay behind it.
            SliverPersistentHeader(
              delegate: _HeaderDelegate(
                height: TrackTableLayout.libraryHeaderHeightFor(context),
                columns: columns,
                sortColumn: sort?.column,
                ascending: sort?.ascending ?? true,
                sortableColumns: widget.sortableColumns,
                hasTrailing: false,
                crossAxisExtent: extent,
                widths: widths,
                child: _header(
                  _LibraryHeader(
                    columns: columns,
                    widths: widths,
                    extent: extent,
                    sortColumn: sort?.column,
                    ascending: sort?.ascending ?? true,
                    sortableColumns: widget.sortableColumns,
                    onSort: _sortBy,
                  ),
                  layout,
                ),
              ),
            ),
            SliverFixedExtentList.builder(
              itemExtent: rowHeight,
              itemCount: rows.length,
              itemBuilder: (context, index) {
                final row = rows[index];
                return SongDragSource(
                  key: ValueKey(row.id),
                  drag: widget.songDrag?.call(row.id),
                  child: _LibraryRowView(
                    row: row,
                    index: index,
                    columns: columns,
                    widths: widths,
                    extent: extent,
                    selected: _albumRowSelected(row.id),
                    focus: focus,
                    onTap: () => _clickAlbumRow(row.id),
                    onContextMenu: onContextMenu == null
                        ? null
                        : (position) {
                            _markAlbumRow(row.id);
                            onContextMenu(row.id, position);
                          },
                  ),
                );
              },
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    _updateRows();
    claimArrows(_keyboardRows, _moveCursor);
    if (widget.albumLayout) return _buildAlbumList();
    final table = _buildTable();
    if (widget.libraryLayout || context.isMornye) return table;
    // The Material group box starts at the page's edge.
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: widget.materialMargin),
      sliver: table,
    );
  }

  Widget _buildTable() {
    // Only the pane width affects the columns. Replacing a list delegate
    // on every scroll frame would rebuild all its mounted rows.
    final preferences = widget.columnWidths;
    final trailing = _hasTrailing ? widget.trailingWidth : TrackTableLayout.gap;
    if (preferences == null) {
      if (widget.libraryLayout) return _buildLibraryTable(const {});
      return SliverLayoutInfoBuilder<double>(
        select: (constraints) => constraints.crossAxisExtent,
        builder: (context, extent) =>
            _buildPlainTable(_shownColumns(context, extent, trailing)),
      );
    }
    return ValueListenableBuilder<Map<String, double>>(
      valueListenable: preferences,
      builder: (context, preferred, _) {
        if (widget.libraryLayout) return _buildLibraryTable(preferred);
        return SliverLayoutInfoBuilder<double>(
          select: (constraints) => constraints.crossAxisExtent,
          builder: (context, extent) {
            final columns = _shownColumns(context, extent, trailing);
            return _buildPlainTable(
              columns,
              _TableWidths.plain(
                context,
                columns,
                extent,
                preferred,
                trailing: trailing,
                titleMinimum: context.isMornye ? 112 : _titleMinimum(context),
              ),
            );
          },
        );
      },
    );
  }

  /// A Material title's narrowest cell: its artwork and play button beside
  /// room for about 120dp of text.
  double _titleMinimum(BuildContext context) {
    final row = _rows.firstOrNull;
    return (_stage == null ? 120 : 96) +
        (row?.leading == null ? 0 : 32 + 10) +
        (row?.titleTrailing == null ? 0 : context.tokens.minTouchTarget + 6);
  }

  /// Whether every song is by the album's artist, whom the page beside the
  /// table names already.
  bool _namesOneArtist() {
    final artist = widget.albumArtist?.trim().toLowerCase();
    return _stage != null &&
        artist != null &&
        artist.isNotEmpty &&
        !widget.columns.contains(TrackTableColumn.album) &&
        _rows.every((row) {
          final credit = row.displayArtist?.trim().toLowerCase() ?? '';
          return credit.isEmpty || credit == artist;
        });
  }

  /// A Mornye table keeps every column, but in a pane narrower than this
  /// they would leave the title no room.
  static const double _mornyeNarrowExtent = 520;

  /// The columns a table of [extent] shows: it drops Genre, Quality,
  /// Album and then Artist until each text column's share reaches its
  /// narrowest width, so the title is never the one cut short.
  List<TrackTableColumn> _shownColumns(
    BuildContext context,
    double extent,
    double trailing,
  ) {
    final mornye = context.isMornye;
    if (mornye && extent >= _mornyeNarrowExtent) return widget.columns;
    final titleMinimum = mornye ? 160.0 : _titleMinimum(context);
    final columns = [...widget.columns];
    if (!mornye && (_oneArtist ??= _namesOneArtist())) {
      columns.remove(TrackTableColumn.artist);
    }
    bool fits() {
      var flexible =
          extent -
          context.tokens.gapXs * 4 -
          trailing -
          columns.length * TrackTableLayout.gap;
      var totalFlex = 0;
      for (final column in columns) {
        flexible -= TrackTableLayout.width(column) ?? 0;
        totalFlex += TrackTableLayout.flex(column);
      }
      return columns.every((column) {
        final flex = TrackTableLayout.flex(column);
        final narrowest = column == TrackTableColumn.title ? titleMinimum : 96;
        return flex == 0 || flexible * flex / totalFlex >= narrowest;
      });
    }

    for (final column in const [
      TrackTableColumn.genre,
      TrackTableColumn.quality,
      TrackTableColumn.album,
      TrackTableColumn.artist,
    ]) {
      if (fits()) break;
      columns.remove(column);
    }
    return columns;
  }

  /// The columns of the plain table's last build, kept as one list while
  /// they stay, as a page may pass an equal new one each time.
  List<TrackTableColumn> _plainColumns = const [];

  Widget _buildPlainTable(
    List<TrackTableColumn> columns, [
    _TableWidths? layout,
  ]) {
    if (listEquals(columns, _plainColumns)) {
      columns = _plainColumns;
    } else {
      _plainColumns = columns;
    }
    final rows = _rows;
    final sort = _sort;
    final hasTrailing = _hasTrailing;
    final keyboardRows = _keyboardRows;
    final stage = _stage;
    final link = _link;
    Widget rowList(IndexedWidgetBuilder builder) {
      if (stage != null) {
        final tokens = context.tokens;
        stage
          ..still = MediaQuery.disableAnimationsOf(context)
          ..resize(
            row: TrackTableLayout.stagedRowHeightFor(context) + 2,
            tall: TableRowPlayer.heightFor(context) + 2,
          )
          ..reorder(_order.positions);
        return SliverStagedRows(
          stage: stage,
          look: (
            radius: tokens.radiusCard,
            inset: tokens.gapXs,
            // The M3 hover state layer.
            pointed: Theme.of(
              context,
            ).colorScheme.onSurface.withValues(alpha: 0.08),
          ),
          delegate: SliverChildBuilderDelegate(
            builder,
            childCount: rows.length,
          ),
        );
      }
      if (widget.uniformRowHeight &&
          rows.isNotEmpty &&
          MediaQuery.textScalerOf(context).scale(14) <= 28) {
        return SliverPrototypeExtentList.builder(
          prototypeItem: TickerMode(
            enabled: false,
            child: ExcludeFocus(
              child: ExcludeSemantics(
                child: _TrackTableRowView(
                  row: rows.first,
                  columns: columns,
                  widths: layout?.widths,
                  hasTrailing: hasTrailing,
                  trailingWidth: widget.trailingWidth,
                  selected: false,
                  current: false,
                  playing: false,
                  onTap: () {},
                  onContextMenu: null,
                ),
              ),
            ),
          ),
          itemCount: rows.length,
          itemBuilder: builder,
        );
      }
      return SliverList.builder(itemCount: rows.length, itemBuilder: builder);
    }

    return SliverMainAxisGroup(
      slivers: [
        if (widget.showHeader)
          SliverPersistentHeader(
            pinned: true,
            delegate: _HeaderDelegate(
              height: TrackTableLayout.headerHeightFor(context),
              columns: columns,
              sortColumn: sort?.column,
              ascending: sort?.ascending ?? true,
              sortableColumns: widget.sortableColumns,
              hasTrailing: hasTrailing,
              trailingWidth: widget.trailingWidth,
              crossAxisExtent: layout?.available ?? 0,
              widths: layout?.widths,
              fades: stage != null,
              child: _header(
                _TrackTableHeader(
                  clear: stage != null,
                  columns: columns,
                  widths: layout?.widths,
                  sortColumn: sort?.column,
                  ascending: sort?.ascending ?? true,
                  sortableColumns: widget.sortableColumns,
                  hasTrailing: hasTrailing,
                  trailingWidth: widget.trailingWidth,
                  onSort: _sortBy,
                ),
                layout,
              ),
            ),
          ),
        _rowTabStop(
          keyboardRows,
          _rowGroup(
            context,
            rowList((context, index) {
              final row = rows[index];
              Widget rowView({bool current = false, bool playing = false}) =>
                  _TrackTableRowView(
                    row: row,
                    first: index == 0,
                    last: index == rows.length - 1,
                    columns: columns,
                    widths: layout?.widths,
                    hasTrailing: hasTrailing,
                    trailingWidth: widget.trailingWidth,
                    selected: widget.selectedIds.contains(row.id),
                    current: current,
                    playing: playing,
                    stage: stage,
                    link: link,
                    onPlay: stage == null ? null : () => _activate(row.id),
                    onTap: () => _clickRow(row.id, _order),
                    onContextMenu: widget.onContextMenu == null
                        ? null
                        : (position) => widget.onContextMenu!(row.id, position),
                  );
              final rowPlayback = row.playback;
              final follows = rowPlayback != null && !context.isMornye;
              // A row the keyboard can reach carries its key on its anchor.
              final key = keyboardRows ? null : ValueKey(row.id);
              // The page builds the table again at each pixel of a resize;
              // a row that draws the same stays as it is.
              final content = KeptBuilder(
                inputs: (
                  row: row,
                  first: index == 0,
                  last: index == rows.length - 1,
                  columns: columns,
                  widths: layout?.widths,
                  hasTrailing: hasTrailing,
                  trailingWidth: widget.trailingWidth,
                  selected: widget.selectedIds.contains(row.id),
                  menu: widget.onContextMenu != null,
                  follows: follows,
                  stage: stage,
                  link: link,
                ),
                // Each row follows only its own track, so a track change
                // rebuilds the two rows involved rather than the whole table.
                builder: () => follows
                    ? Consumer(
                        builder: (context, ref, _) {
                          final playback = ref.watch(rowPlayback);
                          return rowView(
                            current: playback.isCurrent,
                            playing: playback.isPlaying,
                          );
                        },
                      )
                    : rowView(),
              );
              // The drag carries the selection, so it is never kept.
              final item = SongDragSource(
                key: key,
                drag: widget.songDrag?.call(row.id),
                child: content,
              );
              if (!keyboardRows) return item;
              return _RowAnchor(
                key: ValueKey(row.id),
                id: row.id,
                rows: cursorItems,
                child: item,
              );
            }),
          ),
        ),
      ],
    );
  }

  /// The rows a keyboard reaches are one Tab stop; the arrow keys move
  /// between them.
  Widget _rowTabStop(bool keyboardRows, Widget rows) => keyboardRows
      ? ListTabStop(
          itemOf: _rowOf,
          entry: () => cursorTabEntry(widget.selectedIds),
          child: rows,
        )
      : rows;

  /// Material rows sit on one group surface, as a settings group does;
  /// their own fills show only for hover, selection and the current track.
  Widget _rowGroup(BuildContext context, Widget rows) {
    if (context.isMornye ||
        TrackTableLayout.materialRowSurface != TrackTableRowSurface.group) {
      return rows;
    }
    return DecoratedSliver(
      decoration: BoxDecoration(
        color: settingsGroupColor(context),
        borderRadius: BorderRadius.circular(context.tokens.radiusCard),
      ),
      sliver: SliverPadding(
        padding: EdgeInsets.symmetric(vertical: context.tokens.gapXs),
        sliver: rows,
      ),
    );
  }
}

/// Orders two rows by [column], ascending, with missing values last.
int compareTrackTableRows(
  TrackTableRow a,
  TrackTableRow b,
  TrackTableColumn column,
) => _compareKeys(_sortKey(a, column), _sortKey(b, column));

/// The order of [rows] under [sort], as indexes into [rows]. Each key is
/// computed once rather than in every comparison.
List<int> _sortOrder(List<TrackTableRow> rows, TrackTableSort sort) {
  final (:column, :ascending) = sort;
  final keys = [for (final row in rows) _sortKey(row, column)];
  return List.generate(rows.length, (i) => i)..sort((a, b) {
    final order = _compareKeys(keys[a], keys[b]);
    // Equal keys keep their original order in both directions.
    if (order == 0) return a.compareTo(b);
    return ascending ? order : -order;
  });
}

/// The key [row] sorts by in [column]; null for a missing value.
Comparable<Object?>? _sortKey(TrackTableRow row, TrackTableColumn column) {
  String? text(String? value) =>
      value == null || value.isEmpty ? null : value.toLowerCase();

  return switch (column) {
    TrackTableColumn.number => row.number,
    TrackTableColumn.title => text(row.title),
    TrackTableColumn.artist => text(row.artist),
    TrackTableColumn.album => text(row.album),
    TrackTableColumn.genre => text(row.genre),
    // The favorite state lives in a provider the rows only watch.
    TrackTableColumn.favorite => null,
    TrackTableColumn.duration => row.duration?.inMilliseconds,
    TrackTableColumn.quality => switch (row.quality) {
      null || '' => null,
      final label => _QualityKey.forLabel(label),
    },
  };
}

int _compareKeys(Comparable<Object?>? a, Comparable<Object?>? b) {
  if (a == null) return b == null ? 0 : 1;
  if (b == null) return -1;
  return a.compareTo(b);
}

/// Compares quality labels by their numbers (bit depth, then sample rate or
/// bitrate), so "24-bit/96kHz" sorts above "16-bit/44.1kHz".
class _QualityKey implements Comparable<_QualityKey> {
  _QualityKey._(String label)
    : numbers = [
        for (final m in _number.allMatches(label)) double.parse(m[0]!),
      ],
      text = label.toLowerCase();

  static final _number = RegExp(r'\d+(?:\.\d+)?');
  static final Map<String, _QualityKey> _cache = {};

  static _QualityKey forLabel(String label) {
    final cached = _cache[label];
    if (cached != null) return cached;
    if (_cache.length >= 256) _cache.clear();
    return _cache[label] = _QualityKey._(label);
  }

  final List<double> numbers;
  final String text;

  @override
  int compareTo(_QualityKey other) {
    final y = other.numbers;
    for (var i = 0; i < numbers.length && i < y.length; i++) {
      final order = numbers[i].compareTo(y[i]);
      if (order != 0) return order;
    }
    final order = numbers.length.compareTo(y.length);
    return order != 0 ? order : text.compareTo(other.text);
  }
}

/// How a row's hover actions appear: quickly, on the fast effects spring of
/// the style.
AppMotionSpec _rowActionFade(BuildContext context) => AppMotion.effectsFast(
  context,
  AppMotionSpec(context.tokens.motionFast, Curves.linear),
);

String _formatDuration(Duration duration) {
  final hours = duration.inHours;
  final minutes = duration.inMinutes.remainder(60);
  final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
  return hours > 0
      ? '$hours:${minutes.toString().padLeft(2, '0')}:$seconds'
      : '$minutes:$seconds';
}

/// Shared geometry for loaded tables and their loading placeholders.
class TrackTableLayout {
  const TrackTableLayout._();

  static const double number = 44;
  static const double quality = 132;
  static const double duration = 64;
  static const double trailing = 52;
  static const double gap = 12;

  /// The side margin of a Material table's rows in its pane.
  static const double materialMargin = 20;

  /// The one switch for the Material rows' surface: the loaded rows and
  /// their loading placeholders both follow it.
  static const materialRowSurface = TrackTableRowSurface.group;
  static const double albumRowHeight = 46;
  // The number's ink ends 22 pt before the title, as measured.
  static const double albumNumber = 24;
  static const double albumTitleGap = 20;
  // The separators start this far before the title, as measured.
  static const double albumSeparatorLead = 2;

  // The album list's side margin in the pane, the More button's width and
  // its distance from the list's end, and where the separators stop.
  static const double albumListInset = 40;
  static const double albumMore = 32;
  static const double albumMoreEnd = 10;
  static const double albumSeparatorEnd = 6;

  /// The space between an album row's time and its More button.
  static const double albumDurationGap = 8;

  // Compact album rows: their height, the fill's lead before the number,
  // the number's column up to the title, the gap from the duration to More,
  // and More's distance from the list's end.
  static const double albumCompactRowHeight = 54;
  static const double albumStripedRowHeight = 30;
  static const double albumCompactGutter = 25;

  /// The star's room before an album page row's fill.
  static const double albumStarGutter = 25;
  static const double albumCompactNumber = 35;
  static const double albumCompactDurationGap = 19;
  static const double albumCompactMoreEnd = 8;

  // The library layout: the gutter for the current song's glyph, the
  // narrowest text column, text and end insets, and the More button.
  static const double libraryGutter = 25;
  static const double libraryMinTextWidth = 48;
  static const double libraryTextStart = 5;
  static const double libraryChevronEnd = 4;
  static const double libraryDurationEnd = 6;
  static const double libraryMore = 24;

  // Pointer rows: 40pt for Mornye, and the M3 compact list density for Material
  // instead of the 48dp touch row.
  static double rowMinHeightFor(BuildContext context) =>
      context.isMornye ? 40 : 44;

  /// A row beside a page's cover, which keeps its height whatever it holds.
  static double stagedRowHeightFor(BuildContext context) => math.max(
    rowMinHeightFor(context),
    MediaQuery.textScalerOf(context).scale(20) + 24,
  );

  static double headerHeightFor(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(20) + 16;

  /// Where the plain table's title column starts, from the table's edge,
  /// for headings and notes that line up with the song titles.
  static double titleStartFor(BuildContext context) =>
      context.tokens.gapXs * 2 + number + gap;

  /// Where an album page list's disc headings and footer start.
  static const double albumNoteStart = albumListInset + 14;

  /// The library layout's 22pt rows and 23pt header (a 22pt fill over its
  /// 1pt line), taller only for larger text.
  static double libraryRowHeightFor(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(13) + 9;

  static double libraryHeaderHeightFor(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(12) + 11;

  /// A library layout column's width, as in the reference app.
  static double libraryWidth(TrackTableColumn column) => switch (column) {
    TrackTableColumn.number => 30,
    TrackTableColumn.title => 200,
    TrackTableColumn.duration => 59,
    TrackTableColumn.artist || TrackTableColumn.album => 125,
    TrackTableColumn.genre => 80,
    TrackTableColumn.favorite => 27,
    TrackTableColumn.quality => 70,
  };

  /// The widths of [columns] in a pane [extent] wide. A pane too narrow
  /// for all of them narrows the title, artist and album columns first.
  static List<double> libraryWidths(
    List<TrackTableColumn> columns,
    double extent,
  ) {
    final widths = [for (final column in columns) libraryWidth(column)];
    final excess =
        libraryGutter + widths.fold(0.0, (sum, width) => sum + width) - extent;
    if (excess <= 0) return widths;
    bool narrows(TrackTableColumn column) =>
        column == TrackTableColumn.title ||
        column == TrackTableColumn.artist ||
        column == TrackTableColumn.album;
    var room = 0.0;
    for (final (index, column) in columns.indexed) {
      if (narrows(column)) room += widths[index] - libraryMinTextWidth;
    }
    if (room <= 0) return widths;
    final share = math.min(excess, room) / room;
    for (final (index, column) in columns.indexed) {
      if (!narrows(column)) continue;
      widths[index] -= (widths[index] - libraryMinTextWidth) * share;
    }
    return widths;
  }

  static int flex(TrackTableColumn column) => switch (column) {
    TrackTableColumn.title => 5,
    TrackTableColumn.artist || TrackTableColumn.album => 3,
    TrackTableColumn.genre => 2,
    _ => 0,
  };

  static double? width(TrackTableColumn column) => switch (column) {
    TrackTableColumn.number => number,
    TrackTableColumn.quality => quality,
    TrackTableColumn.duration => duration,
    TrackTableColumn.favorite => libraryWidth(column),
    _ => null,
  };

  static bool alignEnd(TrackTableColumn column) =>
      column == TrackTableColumn.number || column == TrackTableColumn.duration;

  static List<Widget> layout({
    required List<TrackTableColumn> columns,
    List<double>? widths,
    required Widget Function(TrackTableColumn column) cell,
    required bool hasTrailing,
    Widget? trailing,
    double trailingWidth = TrackTableLayout.trailing,
  }) => [
    for (final (index, column) in columns.indexed) ...[
      if (widths?[index] ?? width(column) case final width?)
        SizedBox(width: width, child: cell(column))
      else
        Expanded(flex: flex(column), child: cell(column)),
      const SizedBox(width: gap),
    ],
    if (hasTrailing)
      SizedBox(width: trailingWidth, child: trailing)
    else
      const SizedBox(width: gap),
  ];
}

class _HeaderDelegate extends SliverPersistentHeaderDelegate {
  const _HeaderDelegate({
    required this.height,
    required this.columns,
    required this.sortColumn,
    required this.ascending,
    required this.sortableColumns,
    required this.hasTrailing,
    required this.child,
    this.widths,
    this.crossAxisExtent = 0,
    this.trailingWidth = TrackTableLayout.trailing,
    this.fades = false,
  });

  /// Rows that pass under the names fade out below them.
  final bool fades;

  final double height;
  final List<TrackTableColumn> columns;
  final TrackTableColumn? sortColumn;
  final bool ascending;
  final Set<TrackTableColumn>? sortableColumns;
  final bool hasTrailing;
  final double trailingWidth;
  final Widget child;
  final List<double>? widths;

  /// The pane width used to constrain the adjustable columns.
  final double crossAxisExtent;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    if (!fades) return child;
    final motion = AppMotion.effectsFast(
      context,
      AppMotionSpec(context.tokens.motionFast, Curves.linear),
    );
    final ground = Theme.of(context).scaffoldBackgroundColor;
    return PaneHeadFrost(
      builder: (context, frost) => Stack(
        clipBehavior: Clip.none,
        fit: StackFit.expand,
        children: [
          ?frost,
          if (frost == null) ColoredBox(color: ground),
          child,
          if (frost == null)
            Positioned(
              left: 0,
              right: 0,
              top: height,
              height: 16,
              child: IgnorePointer(
                child: AnimatedOpacity(
                  opacity: overlapsContent || shrinkOffset > 0 ? 1 : 0,
                  duration: motion.duration,
                  curve: motion.curve,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [ground, ground.withValues(alpha: 0)],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  bool shouldRebuild(_HeaderDelegate oldDelegate) =>
      height != oldDelegate.height ||
      fades != oldDelegate.fades ||
      sortColumn != oldDelegate.sortColumn ||
      ascending != oldDelegate.ascending ||
      hasTrailing != oldDelegate.hasTrailing ||
      trailingWidth != oldDelegate.trailingWidth ||
      crossAxisExtent != oldDelegate.crossAxisExtent ||
      !listEquals(widths, oldDelegate.widths) ||
      !listEquals(columns, oldDelegate.columns) ||
      !setEquals(sortableColumns, oldDelegate.sortableColumns);
}

/// At the minimum column sizes a very narrow pane clips the last cells,
/// as the striped table does. Other tables still use flexible columns.
Widget _plainLine({required bool fixed, required List<Widget> children}) {
  if (!fixed) return Row(children: children);
  return ClipRect(
    child: OverflowBox(
      alignment: AlignmentDirectional.centerStart,
      fit: OverflowBoxFit.deferToChild,
      maxWidth: double.infinity,
      child: Row(mainAxisSize: MainAxisSize.min, children: children),
    ),
  );
}

class _TrackTableHeader extends StatelessWidget {
  const _TrackTableHeader({
    required this.columns,
    required this.widths,
    required this.sortColumn,
    required this.ascending,
    required this.sortableColumns,
    required this.hasTrailing,
    required this.onSort,
    this.trailingWidth = TrackTableLayout.trailing,
    this.clear = false,
  });

  /// Whether the names leave their ground to what is behind them.
  final bool clear;

  final List<TrackTableColumn> columns;
  final List<double>? widths;
  final TrackTableColumn? sortColumn;
  final bool ascending;
  final Set<TrackTableColumn>? sortableColumns;
  final bool hasTrailing;
  final double trailingWidth;
  final ValueChanged<TrackTableColumn> onSort;

  static String _label(BuildContext context, TrackTableColumn column) {
    final l10n = context.l10n;
    return switch (column) {
      TrackTableColumn.number => l10n.trackTrackNumber,
      TrackTableColumn.title => l10n.editMetadataFieldTitle,
      TrackTableColumn.artist => l10n.trackArtist,
      TrackTableColumn.album => l10n.trackAlbum,
      TrackTableColumn.genre => l10n.trackGenre,
      TrackTableColumn.favorite =>
        context.isMornye ? l10n.mornyeFavorite : l10n.collectionLoved,
      TrackTableColumn.quality => l10n.audioInfoQuality,
      // Mornye names the length column as the reference app does.
      TrackTableColumn.duration =>
        context.isMornye ? l10n.trackTableTime : l10n.trackDuration,
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final style = theme.textTheme.labelMedium?.copyWith(
      color: colorScheme.onSurfaceVariant,
      fontWeight: FontWeight.w600,
    );
    Widget cell(TrackTableColumn column) {
      final label = _label(context, column);
      final sorted = sortColumn == column;
      final end = TrackTableLayout.alignEnd(column);
      final text = Text(
        column == TrackTableColumn.number ? '#' : label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: sorted ? style?.copyWith(color: colorScheme.onSurface) : style,
      );
      final arrow = AppIcon.adaptive(
        ascending ? Icons.arrow_upward : Icons.arrow_downward,
        size: 14,
        color: colorScheme.onSurface,
      );
      final sortable = sortableColumns?.contains(column) ?? true;
      return Semantics(
        button: sortable,
        label: sorted
            ? (ascending
                  ? context.l10n.desktopTableSortedAscending(label)
                  : context.l10n.desktopTableSortedDescending(label))
            : label,
        onTap: sortable ? () => onSort(column) : null,
        excludeSemantics: true,
        child: InkWell(
          onTap: sortable ? () => onSort(column) : null,
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            height: TrackTableLayout.headerHeightFor(context),
            child: Row(
              mainAxisAlignment: end
                  ? MainAxisAlignment.end
                  : MainAxisAlignment.start,
              children: [
                if (sorted && end) ...[arrow, const SizedBox(width: 2)],
                Flexible(child: text),
                if (sorted && !end) ...[const SizedBox(width: 2), arrow],
              ],
            ),
          ),
        ),
      );
    }

    return ColoredBox(
      color: clear ? Colors.transparent : theme.scaffoldBackgroundColor,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: context.isMornye
              ? Border(
                  bottom: BorderSide(
                    color: colorScheme.outlineVariant,
                    width: 0.5,
                  ),
                )
              : null,
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: context.tokens.gapSm),
          child: _plainLine(
            fixed: widths != null,
            children: TrackTableLayout.layout(
              columns: columns,
              widths: widths,
              cell: cell,
              hasTrailing: hasTrailing,
              trailingWidth: trailingWidth,
            ),
          ),
        ),
      ),
    );
  }
}

/// Keeps a built row's context in [rows], so the keyboard can scroll to it.
class _RowAnchor extends StatefulWidget {
  const _RowAnchor({
    super.key,
    required this.id,
    required this.rows,
    required this.child,
  });

  final String id;
  final Map<String, BuildContext> rows;
  final Widget child;

  @override
  State<_RowAnchor> createState() => _RowAnchorState();
}

class _RowAnchorState extends State<_RowAnchor> {
  @override
  void initState() {
    super.initState();
    widget.rows[widget.id] = context;
  }

  @override
  void didUpdateWidget(covariant _RowAnchor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id == widget.id && identical(oldWidget.rows, widget.rows)) {
      return;
    }
    _forget(oldWidget);
    widget.rows[widget.id] = context;
  }

  @override
  void dispose() {
    _forget(widget);
    super.dispose();
  }

  void _forget(_RowAnchor anchor) {
    if (identical(anchor.rows[anchor.id], context)) {
      anchor.rows.remove(anchor.id);
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _TrackTableRowView extends StatefulWidget {
  const _TrackTableRowView({
    required this.row,
    required this.columns,
    required this.widths,
    required this.hasTrailing,
    required this.selected,
    required this.onTap,
    required this.onContextMenu,
    this.current = false,
    this.playing = false,
    this.first = false,
    this.last = false,
    this.trailingWidth = TrackTableLayout.trailing,
    this.stage,
    this.link,
    this.onPlay,
  });

  /// All set beside the cover of a page.
  final TrackTableStage? stage;
  final ValueNotifier<PointedCover?>? link;
  final VoidCallback? onPlay;

  /// The row starts or ends the table's run, for boxed Material rows.
  final bool first;
  final bool last;

  final TrackTableRow row;
  final List<TrackTableColumn> columns;
  final List<double>? widths;
  final bool hasTrailing;
  final double trailingWidth;
  final bool selected;
  final VoidCallback onTap;
  final ValueChanged<Offset>? onContextMenu;

  /// The row is the player's current track. Only Material rows pass it.
  final bool current;

  /// The current track is playing, so its equalizer glyph moves.
  final bool playing;

  @override
  State<_TrackTableRowView> createState() => _TrackTableRowViewState();
}

class _TrackTableRowViewState extends State<_TrackTableRowView> {
  // Hover only fades the row actions, so it rebuilds only them.
  final _hovered = ValueNotifier(false);
  bool _trailingFocused = false;

  /// Whether the stage knows this row, and whether it shows the player.
  bool _entered = false;
  bool _holds = false;

  /// The pointer is on this song's cover at the head of the page.
  bool _marked = false;

  @override
  void initState() {
    super.initState();
    widget.stage?.holder.addListener(_holderMoved);
    widget.link?.addListener(_linkMoved);
    _marked = _isMarked;
  }

  @override
  void didUpdateWidget(_TrackTableRowView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.stage != widget.stage) {
      oldWidget.stage
        ?..holder.removeListener(_holderMoved)
        ..leave(oldWidget.row.id);
      widget.stage?.holder.addListener(_holderMoved);
      _entered = false;
    }
    if (oldWidget.link != widget.link) {
      oldWidget.link?.removeListener(_linkMoved);
      widget.link?.addListener(_linkMoved);
    }
    _marked = _isMarked;
  }

  @override
  void dispose() {
    widget.stage
      ?..holder.removeListener(_holderMoved)
      ..leave(widget.row.id);
    if (widget.link case final link?) {
      link.removeListener(_linkMoved);
      final cover = widget.row.cover;
      // The covers cannot build again while the row leaves the tree.
      if (_hovered.value) {
        scheduleMicrotask(() => CollectionLink.point(link, cover, on: false));
      }
    }
    _hovered.dispose();
    super.dispose();
  }

  void _holderMoved() {
    if (widget.current && widget.stage!.holds(widget.row.id) != _holds) {
      setState(() {});
    }
  }

  bool get _isMarked => switch (widget.link?.value) {
    (:final cover, onCover: true) => cover == widget.row.cover,
    _ => false,
  };

  void _linkMoved() {
    if (_isMarked != _marked) setState(() => _marked = !_marked);
  }

  void _hover(bool on) {
    _hovered.value = on;
    widget.stage?.point(widget.row.id, on: on);
    CollectionLink.point(widget.link, widget.row.cover, on: on);
  }

  /// Swaps [child] for a Play button while the pointer is on the row.
  Widget _playOnHover(Widget child, {required Color? color}) =>
      ValueListenableBuilder(
        valueListenable: _hovered,
        child: child,
        builder: (context, hovered, child) => hovered
            ? GestureDetector(
                key: const ValueKey('row-number-play'),
                behavior: HitTestBehavior.opaque,
                onTap: widget.onPlay,
                child: SizedBox.expand(
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: AppIcon(
                      Icons.play_arrow_rounded,
                      size: 22,
                      color: color,
                      semanticLabel: context.l10n.tooltipPlay,
                    ),
                  ),
                ),
              )
            : Align(alignment: AlignmentDirectional.centerEnd, child: child),
      );

  /// The end of a row whose own button only plays: its number does that
  /// here, so it opens the menu instead.
  Widget _more(BuildContext context, ValueChanged<Offset> onContextMenu) =>
      Builder(
        builder: (buttonContext) => AppIconButton(
          tooltip: MaterialLocalizations.of(context).showMenuTooltip,
          padding: EdgeInsets.zero,
          style: IconButton.styleFrom(
            minimumSize: const Size.square(32),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          icon: const AppIcon(Icons.more_horiz, size: 20),
          onPressed: () => onContextMenu(
            contextMenuPositionBelow(buttonContext) ?? Offset.zero,
          ),
        ),
      );

  /// The row beside a page's cover: the player while it holds it, and its
  /// own cells otherwise, under the same actions.
  Widget _onStage(
    BuildContext context, {
    required Widget cells,
    required Widget? trailing,
    required Color color,
  }) {
    final fade = AppMotion.effects(
      context,
      const AppMotionSpec(Duration(milliseconds: 200), Curves.linear),
    );
    final edge = context.tokens.gapXs;
    return Stack(
      fit: StackFit.expand,
      children: [
        AnimatedSwitcher(
          duration: fade.duration,
          switchInCurve: fade.curve,
          switchOutCurve: fade.curve,
          layoutBuilder: (child, leaving) =>
              Stack(fit: StackFit.expand, children: [...leaving, ?child]),
          child: _holds
              ? TableRowPlayer(
                  key: const ValueKey(true),
                  title: widget.row.title,
                  artist: widget.row.displayArtist,
                  color: color,
                  hovered: _hovered,
                  isLive: () => mounted && widget.current,
                  trailing:
                      edge +
                      TrackTableLayout.gap +
                      (widget.hasTrailing
                          ? widget.trailingWidth
                          : TrackTableLayout.gap),
                )
              : KeyedSubtree(key: const ValueKey(false), child: cells),
        ),
        if (trailing != null)
          PositionedDirectional(
            end: edge,
            top: 0,
            bottom: 0,
            width: widget.trailingWidth,
            child: Center(child: trailing),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (context.isMornye) return _build(context);
    // The current row takes the playing track's cover scheme, as a phone
    // row and the player bar do; a selected row keeps the selection fill.
    return CurrentTrackArtworkTheme(
      current: widget.current && !widget.selected,
      child: Builder(builder: _build),
    );
  }

  Widget _build(BuildContext context) {
    final row = widget.row;
    final columns = widget.columns;
    final hasTrailing = widget.hasTrailing;
    final selected = widget.selected;
    final current = widget.current;
    final onTap = widget.onTap;
    final onContextMenu = widget.onContextMenu;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final tokens = context.tokens;
    final material = !context.isMornye;
    final stage = widget.stage;
    if (stage != null) {
      final fill = !current
          ? null
          : selected
          ? colorScheme.secondaryContainer
          : colorScheme.primaryContainer;
      _entered ? stage.report(row.id, fill) : stage.enter(row.id, fill);
      _entered = true;
      _holds = current && stage.holds(row.id);
    }
    // Material text takes the content color of the row's fill. A selected
    // row keeps the selection fill; being current then shows only through
    // the glyph and the title weight.
    final Color? content = !material
        ? null
        : selected
        ? colorScheme.onSecondaryContainer
        : current && stage != null && !_holds
        ? colorScheme.primary
        : current
        ? colorScheme.onPrimaryContainer
        : null;
    // Row actions appear for the row under the pointer, the selection, the
    // current track, or keyboard focus, so a long list does not repeat them
    // on every row.
    final own = stage != null && row.trailingPlays && onContextMenu != null
        ? _more(context, onContextMenu)
        : row.trailing;
    final actions = own == null
        ? null
        : Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onFocusChange: (focused) =>
                setState(() => _trailingFocused = focused),
            child: ValueListenableBuilder(
              valueListenable: _hovered,
              builder: (context, hovered, child) => AnimatedOpacity(
                opacity: hovered || selected || current || _trailingFocused
                    ? 1
                    : 0,
                duration: _rowActionFade(context).duration,
                curve: _rowActionFade(context).curve,
                child: child,
              ),
              child: own,
            ),
          );
    final pinned = row.pinned;
    final trailing = pinned == null
        ? actions
        : Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [?actions, pinned],
          );
    final secondary = theme.textTheme.bodyMedium?.copyWith(
      color: content ?? colorScheme.onSurfaceVariant,
    );
    final indicator = NowPlayingIndicator(
      playing: widget.playing,
      color: content,
    );
    // The glyph replaces the track number. Tables without a number column
    // lay it over the artwork, so no column shifts.
    final markNumber = current && columns.contains(TrackTableColumn.number);
    final markTitle = current && !markNumber;
    var leading = row.leading;
    if (markTitle && leading != null && !_holds) {
      leading = Stack(
        alignment: Alignment.center,
        children: [
          leading,
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                // A tint of the row's fill, so the glyph reads on any cover.
                color:
                    (selected
                            ? colorScheme.secondaryContainer
                            : colorScheme.primaryContainer)
                        .withValues(alpha: 0.75),
                borderRadius: tokens.borderRadiusThumb,
              ),
            ),
          ),
          indicator,
        ],
      );
    }
    Widget plain(String? value, {bool end = false}) => Text(
      value ?? '',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: end ? TextAlign.end : TextAlign.start,
      style: secondary?.copyWith(
        fontFeatures: end ? const [FontFeature.tabularFigures()] : null,
      ),
    );
    final titleWithBadges = [
      Flexible(
        child: Text(
          row.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: current ? FontWeight.w700 : FontWeight.w500,
            color: content,
          ),
        ),
      ),
      if (row.titleTrailing != null) ...[
        const SizedBox(width: 6),
        row.titleTrailing!,
      ],
    ];

    Widget cell(TrackTableColumn column) => switch (column) {
      TrackTableColumn.number =>
        markNumber
            ? Align(alignment: AlignmentDirectional.centerEnd, child: indicator)
            : stage != null
            ? _playOnHover(
                plain(row.number?.toString(), end: true),
                color: content ?? colorScheme.onSurface,
              )
            : plain(row.number?.toString(), end: true),
      TrackTableColumn.title => Row(
        children: [
          if (leading != null) ...[
            leading,
            const SizedBox(width: 10),
          ] else if (markTitle) ...[
            indicator,
            const SizedBox(width: 10),
          ],
          if (row.titleEnd case final end?) ...[
            Expanded(child: Row(children: titleWithBadges)),
            const SizedBox(width: 6),
            end,
          ] else
            ...titleWithBadges,
        ],
      ),
      TrackTableColumn.artist => plain(row.displayArtist),
      TrackTableColumn.album => plain(row.album),
      TrackTableColumn.genre => plain(row.genre),
      TrackTableColumn.favorite => const SizedBox.shrink(),
      TrackTableColumn.quality => plain(row.quality),
      TrackTableColumn.duration => plain(row.displayDuration, end: true),
    };

    final selectedFill = context.isMornye
        ? colorScheme.primary.withValues(alpha: 0.16)
        : colorScheme.secondaryContainer;
    final press = desktopRowInk(context, content: content);
    final cells = Padding(
      padding: EdgeInsets.symmetric(horizontal: tokens.gapXs),
      child: _plainLine(
        fixed: widget.widths != null,
        children: TrackTableLayout.layout(
          columns: columns,
          widths: widget.widths,
          cell: cell,
          hasTrailing: hasTrailing,
          trailing: stage == null ? trailing : null,
          trailingWidth: widget.trailingWidth,
        ),
      ),
    );
    final ink = InkWell(
      onTap: onTap,
      onHover: _hover,
      // The M3 hover state layer: 8% of the row's content color. The stage
      // slides its own from row to row.
      hoverColor: stage != null
          ? Colors.transparent
          : material
          ? (content ?? colorScheme.onSurface).withValues(alpha: 0.08)
          : null,
      splashFactory: press.splashFactory,
      highlightColor: press.highlightColor,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: TrackTableLayout.rowMinHeightFor(context),
        ),
        child: stage == null
            ? cells
            : _onStage(
                context,
                cells: cells,
                trailing: trailing,
                color: content ?? colorScheme.onSurface,
              ),
      ),
    );
    final Widget body;
    if (material) {
      // The row keeps its shape; the fill fades between roles. The resting
      // fill is the page surface at zero alpha, so a fade never passes
      // through black.
      final motion = AppMotion.effects(
        context,
        const AppMotionSpec(Duration.zero, Curves.linear),
      );
      final boxed =
          TrackTableLayout.materialRowSurface == TrackTableRowSurface.boxed;
      body = _LazyFillMaterial(
        color: selected && !_holds
            ? selectedFill
            : _marked && !_holds
            ? colorScheme.onSurface.withValues(alpha: 0.08)
            : current && stage == null
            ? colorScheme.primaryContainer
            : boxed
            ? settingsGroupColor(context)
            : colorScheme.surface.withValues(alpha: 0),
        // A boxed row takes its place in the connected run; a row on the
        // group box is concentric with it.
        borderRadius: boxed
            ? connectedRowRadius(
                context,
                first: widget.first,
                last: widget.last,
              )
            : BorderRadius.circular(tokens.radiusCard - tokens.gapXs),
        duration: motion.duration,
        curve: motion.curve,
        // A computer's quick actions in the cells show as the row's do.
        child: RowActionHost.enabled(context)
            ? RowActionScope(
                hovered: _hovered,
                pinned: selected || current,
                child: ink,
              )
            : ink,
      );
    } else {
      body = Material(
        color: selected ? selectedFill : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        child: ink,
      );
    }
    return Semantics(
      selected: selected,
      label: [row.title, ?row.artist].join(', '),
      child: DesktopContextMenuRegion(
        onContextMenu: onContextMenu,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: tokens.gapXs, vertical: 1),
          child: body,
        ),
      ),
    );
  }
}

/// Animates a rounded [Material] row fill only when [color] actually changes,
/// so idle rows scrolling through a large track table allocate no
/// [AnimationController] or [Ticker].
class _LazyFillMaterial extends StatefulWidget {
  const _LazyFillMaterial({
    required this.color,
    required this.borderRadius,
    required this.duration,
    required this.curve,
    required this.child,
  });

  final Color color;
  final BorderRadius borderRadius;
  final Duration duration;
  final Curve curve;
  final Widget child;

  @override
  State<_LazyFillMaterial> createState() => _LazyFillMaterialState();
}

class _LazyFillMaterialState extends State<_LazyFillMaterial>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  Color? _from;
  Color? _to;

  @override
  void didUpdateWidget(covariant _LazyFillMaterial oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.color == oldWidget.color) return;
    if (widget.duration == Duration.zero) {
      _controller?.stop();
      _from = null;
      _to = null;
      return;
    }
    _from = _currentColor(oldWidget.color);
    _to = widget.color;
    final controller = _controller ??= AnimationController(
      vsync: this,
      duration: widget.duration,
    );
    controller
      ..duration = widget.duration
      ..forward(from: 0);
  }

  Color _currentColor(Color fallback) {
    final controller = _controller;
    if (controller == null || _from == null || _to == null) return fallback;
    return Color.lerp(_from, _to, widget.curve.transform(controller.value)) ??
        fallback;
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  // One tree before and after the first change: a new root would remount
  // the row's ink and drop its hover.
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller ?? kAlwaysCompleteAnimation,
    child: widget.child,
    builder: (context, child) => Material(
      color: _currentColor(widget.color),
      borderRadius: widget.borderRadius,
      clipBehavior: Clip.antiAlias,
      child: child,
    ),
  );
}

/// One song of a [SliverTrackTable.albumLayout] list.
class _AlbumRowView extends StatefulWidget {
  const _AlbumRowView({
    required this.row,
    required this.artist,
    required this.last,
    required this.selected,
    required this.focus,
    required this.onTap,
    required this.onPlay,
    required this.onContextMenu,
    this.compact = false,
    this.stripe,
  });

  final TrackTableRow row;

  /// Shown under the title, or after it on a striped row; null when it is
  /// the album's artist.
  final String? artist;
  final bool last;
  final bool selected;

  /// See [SliverTrackTable.albumCompact].
  final bool compact;

  /// Whether a [SliverTrackTable.albumStriped] row is a filled one; null for
  /// a ruled row.
  final bool? stripe;

  /// Whether the list has keyboard focus; see [DesktopListScope.focusOf].
  final ValueListenable<bool>? focus;
  final VoidCallback onTap;
  final VoidCallback onPlay;
  final ValueChanged<Offset>? onContextMenu;

  @override
  State<_AlbumRowView> createState() => _AlbumRowViewState();
}

class _AlbumRowViewState extends State<_AlbumRowView> {
  final _hovered = ValueNotifier<bool>(false);

  @override
  void dispose() {
    _hovered.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _selectionFocusBuilder(
    selected: widget.selected,
    focus: widget.focus,
    builder: _buildRow,
  );

  Widget _buildRow(BuildContext context, bool focused) {
    final row = widget.row;
    final selected = widget.selected;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // A marked or selected row is filled, so its text turns white; the gray
    // fill of an unfocused list keeps the text's own colors.
    final Color? content = selected && focused ? Colors.white : null;
    final compact = widget.compact;
    final striped = widget.stripe != null;
    final rowHeight = striped
        ? TrackTableLayout.albumStripedRowHeight
        : compact
        ? TrackTableLayout.albumCompactRowHeight
        : TrackTableLayout.albumRowHeight;
    final body = theme.textTheme.bodyMedium?.copyWith(fontSize: 13);
    final secondary = body?.copyWith(
      color: content ?? scheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final l10n = MaterialLocalizations.of(context);
    final onContextMenu = widget.onContextMenu;
    // The number stays under the pointer, as in the reference app; a double
    // click plays. A marked album page row shows a play button instead.
    final number = SizedBox(
      width: compact
          ? TrackTableLayout.albumCompactNumber
          : TrackTableLayout.albumNumber,
      child: selected && !compact
          ? Align(
              alignment: AlignmentDirectional.centerEnd,
              // Its ink ends 1.5 pt past the number's end, 18 before the title.
              child: Transform.translate(
                offset: Offset(
                  Directionality.of(context) == TextDirection.rtl ? -6 : 6,
                  0,
                ),
                child: IconButton(
                  tooltip: context.l10n.tooltipPlay,
                  onPressed: widget.onPlay,
                  padding: EdgeInsets.zero,
                  style: IconButton.styleFrom(
                    minimumSize: const Size.square(
                      TrackTableLayout.albumNumber,
                    ),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    alignment: AlignmentDirectional.centerEnd,
                  ),
                  // A 12 x 14 pt glyph, as measured.
                  icon: AppIcon.adaptive(
                    Icons.play_arrow_rounded,
                    size: 19.5,
                    color: content ?? scheme.primary,
                  ),
                ),
              ),
            )
          : Text(
              row.number?.toString() ?? '',
              textAlign: compact ? TextAlign.start : TextAlign.end,
              style: secondary,
            ),
    );
    // A star in the gutter, centered 10.75 pt in: gold while loved, outlined
    // under the pointer. A compact row's gutter is inside its fill, so the
    // marked row shows it too, in the row's text color.
    final starSize = compact ? _albumStarSize : _albumPageStarSize;
    // The larger glyph's ink sits 1.5 pt left of its box's center.
    final starCenter = compact ? 10.75 : 12.25;
    Widget star(bool on) => ValueListenableBuilder<bool>(
      valueListenable: _hovered,
      builder: (context, hovered, _) {
        // An album page row hides it while marked, as its play button shows.
        final shown = compact ? hovered || selected : hovered && !selected;
        if (!on && !shown) return const SizedBox.shrink();
        final icon = Padding(
          padding: EdgeInsetsDirectional.only(start: starCenter - starSize / 2),
          child: AppIcon.adaptive(
            on ? Icons.star : Icons.star_border,
            size: starSize,
            color: (compact ? content : null) ?? _libraryStarColor,
          ),
        );
        final toggle = row.onToggleFavorite;
        if (toggle == null) return icon;
        return Tooltip(
          message: on
              ? context.l10n.trackOptionRemoveFromLoved
              : context.l10n.trackOptionAddToLoved,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: toggle,
            child: icon,
          ),
        );
      },
    );
    final favorite = row.favorite;
    final gutter = SizedBox(
      width: compact
          ? TrackTableLayout.albumCompactGutter
          : TrackTableLayout.albumStarGutter,
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: favorite == null
            ? (row.onToggleFavorite == null ? null : star(false))
            : Consumer(builder: (context, ref, _) => star(ref.watch(favorite))),
      ),
    );
    Widget more = onContextMenu == null
        ? const SizedBox(width: TrackTableLayout.albumMore)
        : Builder(
            builder: (buttonContext) => IconButton(
              tooltip: l10n.showMenuTooltip,
              padding: EdgeInsets.zero,
              style: IconButton.styleFrom(
                minimumSize: Size(
                  TrackTableLayout.albumMore,
                  compact ? rowHeight : TrackTableLayout.albumMore,
                ),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              // Dots 5.5 pt apart and gray like the time on an album page,
              // 5.25 apart and white on an artist page, as measured.
              icon: AppIcon.adaptive(
                Icons.more_horiz,
                size: compact ? 17 : 17.5,
                color:
                    content ??
                    (compact ? scheme.onSurface : scheme.onSurfaceVariant),
              ),
              onPressed: () => onContextMenu(
                contextMenuPositionBelow(buttonContext) ?? Offset.zero,
              ),
            ),
          );
    if (striped) {
      more = ValueListenableBuilder<bool>(
        valueListenable: _hovered,
        builder: (context, hovered, child) =>
            Opacity(opacity: hovered || selected ? 1 : 0, child: child),
        child: more,
      );
    }
    final artistStyle = theme.textTheme.bodySmall?.copyWith(
      color: content?.withValues(alpha: 0.8) ?? scheme.onSurfaceVariant,
    );
    Widget titleText(Color? color) => Text.rich(
      TextSpan(
        text: row.title,
        children: [
          if (striped && widget.artist != null)
            TextSpan(text: '   ${widget.artist}', style: artistStyle),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: body?.copyWith(color: color),
    );
    final playback = striped && content == null ? row.playback : null;
    final titleLine = [
      Flexible(
        child: playback == null
            ? titleText(content)
            : Consumer(
                builder: (context, ref, _) => titleText(
                  ref.watch(playback).isCurrent ? scheme.primary : null,
                ),
              ),
      ),
      // 4.5pt after the title's ink, as measured.
      if (row.explicit) ...[
        const SizedBox(width: 4),
        LibraryExplicitBadge(content: content, album: true),
      ],
      if (row.titleTrailing != null) ...[
        const SizedBox(width: 6),
        row.titleTrailing!,
      ],
    ];
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            if (row.titleEnd case final end?) ...[
              Expanded(child: Row(children: titleLine)),
              const SizedBox(width: 6),
              end,
            ] else
              ...titleLine,
          ],
        ),
        if (widget.artist != null && !striped)
          Text(
            widget.artist!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: artistStyle,
          ),
      ],
    );
    // Compact rows rule from the number to the end, outside the fill's
    // rounded clip, which would cut the line's ends.
    Widget ruled(Widget fill) =>
        compact && !striped && !widget.last && !selected
        ? Stack(
            children: [
              fill,
              PositionedDirectional(
                start: TrackTableLayout.albumCompactGutter,
                end: 0,
                bottom: 0,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(bottom: albumCompactSeparatorSide(scheme)),
                  ),
                ),
              ),
            ],
          )
        : fill;
    // An album page row's star sits before its fill, as the reference app's
    // does, so the pointer counts over both.
    Widget hoverable(Widget fill) => compact
        ? fill
        : MouseRegion(
            onEnter: (_) => _hovered.value = true,
            onExit: (_) => _hovered.value = false,
            child: Row(
              children: [
                gutter,
                Expanded(child: fill),
              ],
            ),
          );
    return Semantics(
      selected: selected,
      label: [row.title, ?widget.artist].join(', '),
      child: DesktopContextMenuRegion(
        onContextMenu: onContextMenu,
        // No hover or press fill: a click marks the row instead.
        child: hoverable(
          ruled(
            Material(
              color: selected
                  ? desktopRowSelectionColor(scheme, focused: focused)
                  : widget.stripe ?? false
                  ? scheme.onSurface.withValues(alpha: 0.05)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(compact ? 5 : 8),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: widget.onTap,
                onHover: compact ? (hovered) => _hovered.value = hovered : null,
                hoverColor: Colors.transparent,
                highlightColor: Colors.transparent,
                splashFactory: NoSplash.splashFactory,
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: rowHeight),
                  child: Row(
                    children: [
                      if (compact)
                        gutter
                      else ...[
                        number,
                        const SizedBox(
                          width:
                              TrackTableLayout.albumTitleGap -
                              TrackTableLayout.albumSeparatorLead,
                        ),
                      ],
                      // The separator starts just before the title column.
                      Expanded(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            border: widget.last || selected || compact
                                ? null
                                : Border(bottom: albumSeparatorSide(scheme)),
                          ),
                          child: ConstrainedBox(
                            constraints: BoxConstraints(minHeight: rowHeight),
                            child: Row(
                              children: [
                                if (compact)
                                  number
                                else
                                  const SizedBox(
                                    width: TrackTableLayout.albumSeparatorLead,
                                  ),
                                Expanded(child: title),
                                if (row.displayDuration case final label?) ...[
                                  const SizedBox(width: 12),
                                  Text(label, style: secondary),
                                ],
                                SizedBox(
                                  width: compact
                                      ? TrackTableLayout.albumCompactDurationGap
                                      : TrackTableLayout.albumDurationGap,
                                ),
                                more,
                                SizedBox(
                                  width: compact
                                      ? TrackTableLayout.albumCompactMoreEnd
                                      : TrackTableLayout.albumMoreEnd -
                                            TrackTableLayout.albumSeparatorEnd,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (!compact)
                        const SizedBox(
                          width: TrackTableLayout.albumSeparatorEnd,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The fill of a marked album row under white text: the accent deepened as
/// the reference app's selection is (blue 10,132,255 gives 0,90,208).
Color albumRowSelectionColor(ColorScheme scheme) {
  final accent = HSLColor.fromColor(scheme.primary);
  return accent
      .withHue((accent.hue + 4) % 360)
      .withLightness(accent.lightness * 0.785)
      .toColor();
}

/// The fill of a marked album or library row: the accent while its list
/// has keyboard focus, else a neutral gray.
Color desktopRowSelectionColor(ColorScheme scheme, {required bool focused}) =>
    focused
    ? albumRowSelectionColor(scheme)
    : Color.alphaBlend(
        scheme.onSurface.withValues(alpha: 0.18),
        scheme.surface,
      );

final ValueListenable<bool> _alwaysFocused = ValueNotifier(true);

/// Builds a row with whether its list has keyboard focus, which only a
/// [selected] row follows; the tree stays the same, so hover survives.
Widget _selectionFocusBuilder({
  required bool selected,
  required ValueListenable<bool>? focus,
  required Widget Function(BuildContext context, bool focused) builder,
}) => ValueListenableBuilder<bool>(
  valueListenable: selected ? focus ?? _alwaysFocused : _alwaysFocused,
  builder: (context, focused, _) => builder(context, focused),
);

/// The line between album rows and under a disc heading: a full point, as
/// measured in the reference (two device pixels of #4d4d4d on the page).
BorderSide albumSeparatorSide(ColorScheme scheme) =>
    BorderSide(color: scheme.onSurface.withValues(alpha: 0.115), width: 1);

/// The line between an artist page's album rows, as the one under each
/// album's title there (#515151 in the reference).
BorderSide albumCompactSeparatorSide(ColorScheme scheme) =>
    BorderSide(color: scheme.onSurface.withValues(alpha: 0.13), width: 1);

/// "Disc N" over a disc's run of album rows, with a hairline under it.
class _AlbumDiscHeading extends StatelessWidget {
  const _AlbumDiscHeading({super.key, required this.disc});

  final int disc;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 14),
      child: Container(
        constraints: const BoxConstraints(minHeight: 38),
        padding: const EdgeInsetsDirectional.only(top: 14, bottom: 6),
        alignment: AlignmentDirectional.topStart,
        decoration: BoxDecoration(
          border: Border(bottom: albumSeparatorSide(scheme)),
        ),
        child: Text(
          context.l10n.downloadedAlbumDiscHeader(disc),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelSmall?.copyWith(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

// The library layout's tones over the page: the header's fill, its lines
// and the fill of every other row.
Color _libraryHeaderColor(ColorScheme scheme) =>
    Color.alphaBlend(scheme.onSurface.withValues(alpha: 0.025), scheme.surface);

Color _libraryLineColor(ColorScheme scheme) =>
    Color.alphaBlend(scheme.onSurface.withValues(alpha: 0.12), scheme.surface);

Color _libraryStripeColor(ColorScheme scheme) =>
    scheme.onSurface.withValues(alpha: 0.05);

/// The favorite star's yellow in a desktop music library app.
const _libraryStarColor = Color(0xFFF8D848);

/// A song row's explicit mark, as measured on the reference: a 9pt square
/// with 2pt corners and a 7pt bold letter. The Songs table fills it white
/// 55% under a 66% letter (gray 223 on 161); an [album] row white 37%
/// under a white one. On a focused marked row ([content] set) it inverts,
/// unmeasured.
class LibraryExplicitBadge extends StatelessWidget {
  const LibraryExplicitBadge({
    super.key,
    required this.content,
    this.album = false,
  });

  final Color? content;
  final bool album;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final label = context.l10n.metadataExplicitValue;
    final marked = content;
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        label: label,
        child: ExcludeSemantics(
          child: Container(
            width: 9,
            height: 9,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color:
                  marked?.withValues(alpha: 0.85) ??
                  scheme.onSurface.withValues(alpha: album ? 0.37 : 0.55),
              borderRadius: BorderRadius.circular(2),
            ),
            child: Text(
              'E',
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                fontSize: 7,
                height: 1,
                fontWeight: FontWeight.w700,
                color: marked != null
                    ? albumRowSelectionColor(scheme)
                    : album
                    ? Colors.white
                    : Colors.white.withValues(alpha: 0.66),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The album row star's glyph size: its ink is 8.5 pt, as measured.
const _albumStarSize = 9.5;

/// On the album page the star's ink is 10.5 pt.
const _albumPageStarSize = 11.5;

/// Lays a library line's [cells] out from the start; a pane narrower than
/// them clips the end.
Widget _libraryLine(List<Widget> cells, {required bool clip}) {
  final line = OverflowBox(
    alignment: AlignmentDirectional.centerStart,
    minWidth: 0,
    maxWidth: double.infinity,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: cells,
    ),
  );
  return clip ? ClipRect(child: line) : line;
}

bool _libraryOverflows(List<double> widths, double extent) =>
    TrackTableLayout.libraryGutter +
        widths.fold(0.0, (sum, width) => sum + width) >
    extent;

/// The library layout's 23pt header: 12pt labels between 1pt dividers on a
/// fill a step off the page, the sorted label bold with a chevron.
class _LibraryHeader extends StatelessWidget {
  const _LibraryHeader({
    required this.columns,
    required this.widths,
    required this.extent,
    required this.sortColumn,
    required this.ascending,
    required this.sortableColumns,
    required this.onSort,
  });

  final List<TrackTableColumn> columns;
  final List<double> widths;
  final double extent;
  final TrackTableColumn? sortColumn;
  final bool ascending;
  final Set<TrackTableColumn>? sortableColumns;
  final ValueChanged<TrackTableColumn> onSort;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final line = _libraryLineColor(scheme);
    // Every label is as bright as the sorted one, as in the reference app.
    final style = theme.textTheme.bodySmall?.copyWith(
      fontSize: 12,
      fontWeight: FontWeight.w400,
      color: scheme.onSurface,
    );
    // Each column ends in a divider that stops short of the edges.
    Widget divided(double width, Widget child) => SizedBox(
      width: width,
      child: Stack(
        fit: StackFit.expand,
        children: [
          child,
          PositionedDirectional(
            end: 0,
            top: 2,
            bottom: 3,
            width: 1,
            child: ColoredBox(color: line),
          ),
        ],
      ),
    );
    Widget cell(TrackTableColumn column) {
      final label = _TrackTableHeader._label(context, column);
      final sorted = sortColumn == column;
      final sortable = sortableColumns?.contains(column) ?? true;
      final end = column == TrackTableColumn.duration;
      final chevron = AppIcon.adaptive(
        ascending ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
        size: 11,
        color: scheme.onSurfaceVariant,
      );
      final Widget content;
      if (column == TrackTableColumn.favorite) {
        content = Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AppIcon.adaptive(
              Icons.star_border,
              size: 13,
              color: scheme.onSurface,
            ),
            if (sorted) chevron,
          ],
        );
      } else {
        content = Padding(
          padding: EdgeInsetsDirectional.only(
            start: TrackTableLayout.libraryTextStart,
            end: end
                ? TrackTableLayout.libraryDurationEnd
                : TrackTableLayout.libraryChevronEnd,
          ),
          child: Row(
            children: [
              if (sorted && end) ...[chevron, const SizedBox(width: 4)],
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  textAlign: end ? TextAlign.end : TextAlign.start,
                  style: sorted
                      ? style?.copyWith(fontWeight: FontWeight.w700)
                      : style,
                ),
              ),
              if (sorted && !end) ...[const SizedBox(width: 4), chevron],
            ],
          ),
        );
      }
      return Semantics(
        button: sortable,
        label: sorted
            ? (ascending
                  ? context.l10n.desktopTableSortedAscending(label)
                  : context.l10n.desktopTableSortedDescending(label))
            : label,
        onTap: sortable ? () => onSort(column) : null,
        excludeSemantics: true,
        child: MouseRegion(
          cursor: sortable ? SystemMouseCursors.click : MouseCursor.defer,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: sortable ? () => onSort(column) : null,
            child: content,
          ),
        ),
      );
    }

    return ColoredBox(
      color: _libraryHeaderColor(scheme),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: line)),
        ),
        child: _libraryLine(clip: _libraryOverflows(widths, extent), [
          divided(TrackTableLayout.libraryGutter, const SizedBox.shrink()),
          for (final (index, column) in columns.indexed)
            divided(widths[index], cell(column)),
        ]),
      ),
    );
  }
}

/// One song of a [SliverTrackTable.libraryLayout] list: a striped 22pt row
/// with no hover fill, filled across the pane while marked.
class _LibraryRowView extends StatefulWidget {
  const _LibraryRowView({
    required this.row,
    required this.index,
    required this.columns,
    required this.widths,
    required this.extent,
    required this.selected,
    required this.focus,
    required this.onTap,
    required this.onContextMenu,
  });

  final TrackTableRow row;

  /// The row's place in the list, which sets its stripe.
  final int index;
  final List<TrackTableColumn> columns;
  final List<double> widths;
  final double extent;
  final bool selected;
  final ValueListenable<bool>? focus;
  final VoidCallback onTap;
  final ValueChanged<Offset>? onContextMenu;

  @override
  State<_LibraryRowView> createState() => _LibraryRowViewState();
}

class _LibraryRowViewState extends State<_LibraryRowView> {
  // Hover only shows the favorite star, so it rebuilds only that.
  final _hovered = ValueNotifier<bool>(false);

  @override
  void dispose() {
    _hovered.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _selectionFocusBuilder(
    selected: widget.selected,
    focus: widget.focus,
    builder: _buildRow,
  );

  Widget _buildRow(BuildContext context, bool focused) {
    final row = widget.row;
    final selected = widget.selected;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final Color? content = selected && focused ? Colors.white : null;
    final text = theme.textTheme.bodyMedium?.copyWith(
      fontSize: 13,
      fontWeight: FontWeight.w400,
      color: content ?? scheme.onSurface,
    );
    final onContextMenu = widget.onContextMenu;

    Widget plain(String? value, {bool end = false}) => Padding(
      padding: EdgeInsetsDirectional.only(
        start: end ? 0 : TrackTableLayout.libraryTextStart,
        end: end ? TrackTableLayout.libraryDurationEnd : 4,
      ),
      child: Align(
        alignment: end
            ? AlignmentDirectional.centerEnd
            : AlignmentDirectional.centerStart,
        child: Text(
          value ?? '',
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          style: end
              ? text?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                )
              : text,
        ),
      ),
    );

    final more = onContextMenu == null
        ? const SizedBox(width: TrackTableLayout.libraryMore)
        : Builder(
            builder: (buttonContext) => IconButton(
              tooltip: MaterialLocalizations.of(context).showMenuTooltip,
              padding: EdgeInsets.zero,
              style: IconButton.styleFrom(
                fixedSize: const Size(TrackTableLayout.libraryMore, 20),
                minimumSize: const Size(TrackTableLayout.libraryMore, 20),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              icon: AppIcon.adaptive(
                Icons.more_horiz,
                size: 18,
                color: content ?? scheme.primary,
              ),
              onPressed: () => onContextMenu(
                contextMenuPositionBelow(buttonContext) ?? Offset.zero,
              ),
            ),
          );

    Widget favorite() {
      final l10n = context.l10n;
      Widget star(bool on) => ValueListenableBuilder<bool>(
        valueListenable: _hovered,
        builder: (context, hovered, _) {
          if (!on && !hovered && !selected) return const SizedBox.shrink();
          final icon = Center(
            child: AppIcon.adaptive(
              on ? Icons.star : Icons.star_border,
              size: 13,
              color: content ?? _libraryStarColor,
            ),
          );
          final toggle = row.onToggleFavorite;
          if (toggle == null) return icon;
          return Tooltip(
            message: on
                ? l10n.trackOptionRemoveFromLoved
                : l10n.trackOptionAddToLoved,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: toggle,
              child: icon,
            ),
          );
        },
      );
      final favorite = row.favorite;
      if (favorite == null) return star(false);
      return Consumer(builder: (context, ref, _) => star(ref.watch(favorite)));
    }

    Widget cell(TrackTableColumn column) => switch (column) {
      TrackTableColumn.number => plain(row.number?.toString(), end: true),
      TrackTableColumn.title => Row(
        children: [
          Expanded(child: plain(row.title)),
          // Ends 6.5pt before the dots, which start 4.85pt into More.
          if (row.explicit) ...[
            LibraryExplicitBadge(content: content),
            const SizedBox(width: 1.5),
          ],
          more,
        ],
      ),
      TrackTableColumn.artist => plain(row.displayArtist),
      TrackTableColumn.album => plain(row.album),
      TrackTableColumn.genre => plain(row.genre),
      TrackTableColumn.favorite => favorite(),
      TrackTableColumn.quality => plain(row.quality),
      TrackTableColumn.duration => plain(row.displayDuration, end: true),
    };

    // The current song shows a speaker in the leading gutter, with two
    // waves while it plays, as in the reference app; it swaps at once.
    final rowPlayback = row.playback;
    final gutter = rowPlayback == null
        ? const SizedBox.shrink()
        : Consumer(
            builder: (context, ref, _) {
              final playback = ref.watch(rowPlayback);
              if (!playback.isCurrent) return const SizedBox.shrink();
              return Center(
                child: Icon(
                  playback.isPlaying
                      ? CupertinoIcons.speaker_2_fill
                      : CupertinoIcons.speaker_fill,
                  key: const ValueKey('library-row-speaker'),
                  size: 13,
                  color: content ?? scheme.onSurface,
                ),
              );
            },
          );

    return Semantics(
      selected: selected,
      label: [row.title, ?row.artist].join(', '),
      child: DesktopContextMenuRegion(
        onContextMenu: onContextMenu,
        // The row under the pointer lights up at once, on either stripe; a
        // press has no fill, a click marks the row instead.
        child: ValueListenableBuilder<bool>(
          valueListenable: _hovered,
          builder: (context, hovered, line) => ColoredBox(
            color: selected
                ? desktopRowSelectionColor(scheme, focused: focused)
                : hovered
                ? scheme.onSurface.withValues(alpha: 0.13)
                : widget.index.isOdd
                ? _libraryStripeColor(scheme)
                : Colors.transparent,
            child: line,
          ),
          child: InkWell(
            onTap: widget.onTap,
            onHover: (hovered) => _hovered.value = hovered,
            hoverColor: Colors.transparent,
            highlightColor: Colors.transparent,
            splashFactory: NoSplash.splashFactory,
            child: _libraryLine(
              clip: _libraryOverflows(widget.widths, widget.extent),
              [
                SizedBox(width: TrackTableLayout.libraryGutter, child: gutter),
                for (final (index, column) in widget.columns.indexed)
                  SizedBox(width: widget.widths[index], child: cell(column)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Continues a library layout table's stripes after [rowCount] rows to the
/// pane's end. Place it last; it is at least [minExtent] tall.
class SliverTrackTableFill extends StatelessWidget {
  const SliverTrackTableFill({
    super.key,
    required this.rowCount,
    this.minExtent = 0,
  });

  final int rowCount;
  final double minExtent;

  @override
  Widget build(BuildContext context) => SliverFillRemaining(
    hasScrollBody: false,
    child: ConstrainedBox(
      constraints: BoxConstraints(minHeight: minExtent),
      child: CustomPaint(
        painter: _StripesPainter(
          firstRow: rowCount,
          rowHeight: TrackTableLayout.libraryRowHeightFor(context),
          color: _libraryStripeColor(Theme.of(context).colorScheme),
        ),
      ),
    ),
  );
}

class _StripesPainter extends CustomPainter {
  const _StripesPainter({
    required this.firstRow,
    required this.rowHeight,
    required this.color,
  });

  final int firstRow;
  final double rowHeight;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    var top = 0.0;
    for (var row = firstRow; top < size.height; row++) {
      if (row.isOdd) {
        canvas.drawRect(Rect.fromLTWH(0, top, size.width, rowHeight), paint);
      }
      top += rowHeight;
    }
  }

  @override
  bool shouldRepaint(_StripesPainter oldDelegate) =>
      firstRow != oldDelegate.firstRow ||
      rowHeight != oldDelegate.rowHeight ||
      color != oldDelegate.color;
}
