import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/collection_suggestions_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/routes/card_entrance.dart';
import 'package:mornye/services/collection_suggestions.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/desktop/track_list_table.dart';
import 'package:mornye/widgets/desktop/track_table.dart';
import 'package:mornye/widgets/late_part.dart';
import 'package:mornye/widgets/playlist_picker_sheet.dart';
import 'package:mornye/widgets/preview_button.dart';
import 'package:mornye/widgets/sliver_layout_info_builder.dart';
import 'package:mornye/widgets/song_menu/lifted_cover.dart';
import 'package:mornye/widgets/track_card.dart';
import 'package:mornye/widgets/track_collection_quick_actions.dart';
import 'package:mornye/widgets/track_detail_actions.dart';
import 'package:mornye/widgets/track_list_tile.dart';

/// Wait until the end of the track list reaches the viewport's cache before
/// preparing the footer, suggestion seeds or related shelves. Keep them
/// mounted when scrolling back so a loaded shelf keeps its size and state.
class CollectionEndSliver extends StatefulWidget {
  const CollectionEndSliver({super.key, required this.builder});

  final List<Widget> Function(BuildContext context) builder;

  @override
  State<CollectionEndSliver> createState() => _CollectionEndSliverState();
}

class _CollectionEndSliverState extends State<CollectionEndSliver> {
  bool _reached = false;

  @override
  Widget build(BuildContext context) => SliverLayoutInfoBuilder<bool>(
    // A restored scroll position can start inside the section.
    select: (constraints) =>
        _reached ||
        constraints.remainingCacheExtent > 0 ||
        constraints.scrollOffset > 0,
    builder: (context, reached) {
      if (!reached) return const SliverToBoxAdapter();
      _reached = true;
      final slivers = widget.builder(context);
      if (slivers.isEmpty) return const SliverToBoxAdapter();
      if (slivers.length == 1) return slivers.single;
      return SliverMainAxisGroup(slivers: slivers);
    },
  );
}

/// Songs like an album's, single's or playlist's under it, each with a
/// preview, an add button and a tap that downloads it. Phones list them as
/// rows, desktop in the song table the page uses. Shows nothing while
/// loading, without a source extension, or when nothing new was found: the
/// section is a bonus below the collection, not part of it.
class CollectionSuggestionsSliver extends ConsumerStatefulWidget {
  const CollectionSuggestionsSliver({
    super.key,
    required this.collectionKey,
    required this.tracks,
    this.playlistId,
    this.albumLayout = false,
  });

  /// The page lists its songs in the computer's album layout, whose insets
  /// the section then follows in Mornye.
  final bool albumLayout;

  /// Identifies the collection across rebuilds, such as `album:<id>`.
  final String collectionKey;

  /// The collection's songs, most important first.
  final List<Track> tracks;

  /// The user playlist the add button adds to; elsewhere it opens the
  /// playlist picker.
  final String? playlistId;

  @override
  ConsumerState<CollectionSuggestionsSliver> createState() =>
      _CollectionSuggestionsSliverState();
}

class _CollectionSuggestionsSliverState
    extends ConsumerState<CollectionSuggestionsSliver> {
  // With More's 32 pt this fills the table's usual room for row actions,
  // so the columns stay under those of the table above.
  static const double _plainAddWidth = 20;

  // The album rows' 13 pt text, for suggestions under them.
  static ThemeData _albumRowsTheme(ThemeData theme) => theme.copyWith(
    textTheme: theme.textTheme.copyWith(
      bodyMedium: theme.textTheme.bodyMedium?.copyWith(fontSize: 13),
    ),
  );

  static const _dim = AppMotionSpec(
    Duration(milliseconds: 150),
    Curves.easeOut,
  );

  var _round = 0;
  CollectionSuggestions? _shown;
  var _selectedIds = const <String>{};
  final _filter = CollectionSuggestionFilter();
  List<Track> _entryTracks = const [];

  @override
  void didUpdateWidget(CollectionSuggestionsSliver oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.collectionKey != oldWidget.collectionKey) _shown = null;
  }

  List<Track> _tracksForEntries(List<CollectionTrackEntry> entries) {
    if (entries.length == _entryTracks.length) {
      var unchanged = true;
      for (var i = 0; i < entries.length; i++) {
        if (!identical(entries[i].track, _entryTracks[i])) {
          unchanged = false;
          break;
        }
      }
      if (unchanged) return _entryTracks;
    }
    return _entryTracks = [for (final entry in entries) entry.track];
  }

  Future<void> _add(Track track) async {
    final playlistId = widget.playlistId;
    if (playlistId == null) {
      await showAddTracksToPlaylistSheet(context, ref, [track]);
      return;
    }
    final notifier = ref.read(libraryCollectionsProvider.notifier);
    final added = await notifier.addTrackToPlaylist(playlistId, track);
    if (!mounted) return;
    final name =
        ref.read(libraryCollectionsProvider).playlistById(playlistId)?.name ??
        '';
    final l10n = context.l10n;
    showAppSnackBar(
      context,
      content: Text(
        added
            ? l10n.collectionAddedToPlaylist(name)
            : l10n.collectionAlreadyInPlaylist(name),
      ),
    );
  }

  void _download(Track track, {bool forceQualityPicker = false}) =>
      downloadSingleTrack(
        context,
        ref,
        track,
        forceQualityPicker: forceQualityPicker,
      );

  @override
  Widget build(BuildContext context) {
    final source = collectionSuggestionsProvider(
      CollectionSuggestionsRequest(
        key: widget.collectionKey,
        round: _round,
        tracks: widget.tracks,
      ),
    );
    // A short collection can show this section on its very first frame.
    // Only a fresh extension lookup needs to wait for the zoom to finish.
    if (CardEntrance.openingOf(context) && !ref.read(source.exists)) {
      return const LateSliver(sliver: null);
    }
    final answer = ref.watch(source);
    // The last round stays, dimmed, while another one is looked up.
    final suggestions = _shown = answer.value ?? _shown;
    final playlistId = widget.playlistId;
    // Songs added from here leave the list as they join the playlist.
    final entries = playlistId == null
        ? null
        : ref.watch(
            libraryCollectionsProvider.select(
              (state) => state.playlistById(playlistId)?.tracks,
            ),
          );
    final collection = entries == null
        ? widget.tracks
        : _tracksForEntries(entries);
    final tracks = suggestions == null
        ? const <Track>[]
        : _filter(suggestions.tracks, collection);
    if (suggestions == null || tracks.isEmpty) {
      return const LateSliver(sliver: null);
    }
    return LateSliver(
      sliver: SliverAnimatedOpacity(
        opacity: answer.isLoading && !answer.hasValue ? 0.38 : 1,
        duration: AppMotion.effectsFast(context, _dim).duration,
        sliver: _section(context, suggestions, tracks, collection),
      ),
    );
  }

  Widget _section(
    BuildContext context,
    CollectionSuggestions suggestions,
    List<Track> tracks,
    List<Track> collection,
  ) {
    final playlistId = widget.playlistId;
    final header = _SuggestionsHeader(
      related: suggestions.related,
      onRefresh: () => setState(() {
        _round++;
        _selectedIds = const {};
      }),
    );
    final inset = wideListInset(context);
    String addTooltip(BuildContext context) => playlistId != null
        ? context.l10n.collectionSuggestionsAddHere
        : context.l10n.collectionAddToPlaylist;
    if (isDesktopPlatform) {
      final ids = [
        for (final (i, track) in tracks.indexed)
          'suggestion:$i:${track.source}:${track.id}',
      ];
      // A Mornye computer continues the song table above: no second column
      // header, no numbers, and an add button on every row.
      final plain = context.isMornye;
      final edge = context.tokens.gapXs * 2;
      // Under an album's list the heading and covers start with its disc
      // headings and footer, the text takes its rows' size, and the add
      // buttons sit under its More buttons.
      final albumRows = plain && widget.albumLayout;
      final titleStart = albumRows
          ? edge
          : TrackTableLayout.titleStartFor(context);
      final shift = albumRows
          ? EdgeInsetsDirectional.only(
              start: TrackTableLayout.albumNoteStart - titleStart,
              end:
                  TrackTableLayout.albumListInset +
                  TrackTableLayout.albumMoreEnd +
                  TrackTableLayout.albumMore / 2 -
                  (edge + _plainAddWidth / 2),
            )
          : EdgeInsetsDirectional.zero;
      final table = TrackListTable(
        tracks: tracks,
        ids: ids,
        selectedIds: _selectedIds,
        onSelect: (id, _, _) => setState(() => _selectedIds = {id}),
        onActivate: (index) => TrackListTile.activate(
          context,
          ref,
          tracks[index],
          isInHistory: false,
          onDownload: ({bool forceQualityPicker = false}) =>
              _download(tracks[index], forceQualityPicker: forceQualityPicker),
        ),
        showArtwork: true,
        showAlbum: true,
        showPreview: true,
        showHeader: !plain,
        numbered: !plain,
        numberColumn: !albumRows,
        // The columns of the song table these rows continue.
        showQuality: plain && !widget.albumLayout
            ? collection.any((track) => track.audioQuality?.isNotEmpty ?? false)
            : null,
        rowActionPinned: plain,
        rowActionWidth: plain ? _plainAddWidth : 32,
        // Under an album's list the times line up with its times: they end
        // as far before the add button's center as those before More's.
        showRowMenu: !albumRows,
        trailingWidth: albumRows
            ? TrackTableLayout.albumDurationGap +
                  TrackTableLayout.albumMore / 2 -
                  TrackTableLayout.gap +
                  _plainAddWidth / 2
            : null,
        // The table keeps its rows, so each button reads the theme and
        // the language itself.
        rowAction: (index) => Builder(
          builder: (context) => AppIconButton(
            icon: AppIcon.adaptive(
              Icons.add_circle_outline,
              size: plain ? 17 : 20,
              color: plain
                  ? Theme.of(context).colorScheme.onSurfaceVariant
                  : null,
            ),
            tooltip: addTooltip(context),
            onPressed: () => _add(tracks[index]),
            padding: EdgeInsets.zero,
            constraints: BoxConstraints(
              minWidth: plain ? _plainAddWidth : 32,
              minHeight: 32,
            ),
            style: IconButton.styleFrom(
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
        ),
      );
      return SliverPadding(
        padding: shift,
        sliver: SliverMainAxisGroup(
          slivers: [
            SliverPadding(
              padding: plain
                  ? EdgeInsetsDirectional.fromSTEB(
                      inset + titleStart,
                      34,
                      inset + edge,
                      6,
                    )
                  : EdgeInsets.fromLTRB(inset, 32, inset, 8),
              sliver: SliverToBoxAdapter(child: header),
            ),
            if (albumRows)
              Theme(data: _albumRowsTheme(Theme.of(context)), child: table)
            else
              table,
          ],
        ),
      );
    }
    return SliverPadding(
      // A Material phone leaves 32 dp between sections.
      padding: EdgeInsets.fromLTRB(
        inset,
        !context.isMornye && !isDesktopPlatform ? 32 : 24,
        inset,
        0,
      ),
      sliver: SliverList.list(
        children: [
          header,
          for (final (index, track) in tracks.indexed)
            TrackCardSegment.at(
              key: ValueKey('suggestion:${track.source}:${track.id}'),
              index: index,
              count: tracks.length,
              child: _SuggestionRow(
                track: track,
                addTooltip: addTooltip(context),
                onAdd: () => _add(track),
                onDownload: () => _download(track),
              ),
            ),
        ],
      ),
    );
  }
}

class _SuggestionsHeader extends StatelessWidget {
  const _SuggestionsHeader({required this.related, required this.onRefresh});

  final bool related;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final textTheme = Theme.of(context).textTheme;
    final colors = Theme.of(context).colorScheme;
    final note = related
        ? l10n.collectionSuggestionsRelated
        : l10n.collectionSuggestionsByArtists;
    if (context.isMornye && isDesktopPlatform) {
      // A section title as on the app's other computer pages, with a small
      // glyph button for another round.
      return Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    l10n.collectionSuggestionsTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.titleMedium?.copyWith(
                      color: colors.onSurface,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  note,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          AppIconButton(
            icon: AppIcon.adaptive(
              Icons.refresh,
              size: 15,
              color: colors.onSurfaceVariant,
            ),
            tooltip: l10n.collectionSuggestionsRefresh,
            onPressed: onRefresh,
            padding: EdgeInsets.zero,
            // As wide as the rows' add buttons below it.
            constraints: const BoxConstraints(minWidth: 20, minHeight: 28),
            style: IconButton.styleFrom(
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
        ],
      );
    }
    return Padding(
      // Lines up with the covers of flat rows; a step inside a filled run.
      padding: EdgeInsetsDirectional.fromSTEB(
        connectedRunTitleInset,
        0,
        context.isMornye ? 4 : connectedRunTrailingInset,
        8,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l10n.collectionSuggestionsTitle,
                  style: textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  note,
                  style: textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          AppIconButton(
            icon: const AppIcon.adaptive(Icons.refresh),
            tooltip: l10n.collectionSuggestionsRefresh,
            onPressed: onRefresh,
          ),
        ],
      ),
    );
  }
}

class _SuggestionRow extends ConsumerWidget {
  const _SuggestionRow({
    required this.track,
    required this.addTooltip,
    required this.onAdd,
    required this.onDownload,
  });

  final Track track;
  final String addTooltip;
  final VoidCallback onAdd;
  final VoidCallback onDownload;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final size = context.tokens.coverCompact;
    final cover = track.coverUrl?.trim() ?? '';
    return TrackCard(
      style: collectionTrackCardStyle(context),
      leadingArtwork: true,
      leadingWidth: size,
      leading: ClipRRect(
        borderRadius: context.tokens.borderRadiusThumb,
        child: cover.isEmpty
            ? TrackCoverPlaceholder(size: size)
            : LocalOrNetworkCoverImage(
                url: cover,
                width: size,
                height: size,
                networkCacheWidth: (size * 2).toInt(),
                placeholder: (_) => TrackCoverPlaceholder(size: size),
              ),
      ),
      title: track.name,
      subtitle: Text(
        track.artistName,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          PreviewButton(track: track),
          AppIconButton(
            icon: const AppIcon.adaptive(Icons.add_circle_outline),
            tooltip: addTooltip,
            onPressed: onAdd,
          ),
        ],
      ),
      onTap: () => LiftedCover.opening(context, onDownload),
      onLongPress: () => TrackCollectionQuickActions.showTrackOptionsSheet(
        context,
        ref,
        track,
        held: true,
      ),
    );
  }
}
