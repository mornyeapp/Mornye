part of 'home_tab.dart';

/// Songs in Quick play: three rows of three.
const _homeQuickSongCount = 9;

/// Songs a Material phone shows: three rows of two.
const _homePhoneQuickSongCount = 6;

/// A Material phone tile's cover, flush with its start edge.
const _homePhoneQuickCoverSize = 56.0;

/// The least room a phone tile's title keeps beside its cover, at the
/// default text size, before the grid drops to one column.
const _homePhoneQuickTextMinWidth = 64.0;

/// Songs one stretch of the Library gives the day's picks.
const _homeQuickSongStretch = 30;

/// The page width from which Quick play is a shelf rather than a grid.
const _homeQuickGridMaxWidth = 600.0;

/// Space between Quick play boxes, across and down.
const _homeQuickGap = 4.0;

/// The narrowest compact tile on a tablet before the grid drops a column.
const _homeWideQuickTileMinWidth = 220.0;

/// The stretches of a Library of [trackCount] songs the day's picks are
/// read from: all of a small one, else three places that move daily.
@visibleForTesting
List<({int offset, int limit})> homeQuickSongStretches(
  int trackCount,
  String day,
) {
  const whole = 3 * _homeQuickSongStretch;
  if (trackCount <= whole) return const [(offset: 0, limit: whole)];
  final starts = trackCount - _homeQuickSongStretch + 1;
  return [
    for (var stretch = 0; stretch < 3; stretch++)
      (
        offset: stableTextHash('$day|$stretch') % starts,
        limit: _homeQuickSongStretch,
      ),
  ];
}

/// Up to [limit] songs for Quick play: [played] first, then [shown], the
/// day's earlier picks, then [pool] in the day's order, one song per album
/// while albums are left. So a Library change swaps a tile, not the grid.
@visibleForTesting
List<UnifiedLibraryItem> homeQuickSongPicks({
  required List<UnifiedLibraryItem> played,
  required List<UnifiedLibraryItem> pool,
  required String day,
  List<UnifiedLibraryItem> shown = const [],
  int limit = _homeQuickSongCount,
}) {
  String album(UnifiedLibraryItem song) => song.albumName.trim().isEmpty
      ? song.filePath
      : '${song.artistName}/${song.albumName}'.toLowerCase();
  final picks = <String, UnifiedLibraryItem>{};
  for (final song in played) {
    if (picks.length == limit) break;
    picks.putIfAbsent(song.filePath, () => song);
  }
  final order = {
    for (final song in pool)
      if (!picks.containsKey(song.filePath))
        song.filePath: stableTextHash('$day|${song.id}'),
  };
  final rest =
      [
        for (final song in pool)
          if (order.containsKey(song.filePath)) song,
      ]..sort((a, b) {
        final byOrder = order[a.filePath]!.compareTo(order[b.filePath]!);
        return byOrder != 0 ? byOrder : a.id.compareTo(b.id);
      });
  final albums = {for (final song in picks.values) album(song)};
  final repeats = <UnifiedLibraryItem>[];
  for (final song in shown.followedBy(rest)) {
    if (picks.length == limit) break;
    if (picks.containsKey(song.filePath)) continue;
    if (albums.add(album(song))) {
      picks[song.filePath] = song;
    } else {
      repeats.add(song);
    }
  }
  for (final song in repeats) {
    if (picks.length == limit) break;
    picks.putIfAbsent(song.filePath, () => song);
  }
  return picks.values.toList();
}

/// The Library entries [songs] have now, without those removed since.
Future<List<UnifiedLibraryItem>> _homeSongsAsStored(
  List<UnifiedLibraryItem> songs, {
  required bool includeLocal,
}) async {
  if (songs.isEmpty) return const [];
  final (downloads, scanned) = await (
    HistoryDatabase.instance.getByIds([
      for (final song in songs) ?song.historyItem?.id,
    ]),
    LibraryDatabase.instance.getByIds([
      if (includeLocal)
        for (final song in songs) ?song.localItem?.id,
    ]),
  ).wait;
  final stored = [
    for (final row in downloads.values)
      UnifiedLibraryItem.fromDownloadHistory(DownloadHistoryItem.fromJson(row)),
    for (final row in scanned)
      UnifiedLibraryItem.fromLocalLibrary(LocalLibraryItem.fromJson(row)),
  ];
  final byId = {for (final song in stored) song.id: song};
  return [for (final song in songs) ?byId[song.id]];
}

/// The songs of Quick play: the Library's most played of the last four
/// weeks, then the day's picks from the Library. Read once per Library
/// state, so a song that earns a play does not move the tiles under a
/// finger.
final homeQuickSongsProvider =
    FutureProvider.autoDispose<List<UnifiedLibraryItem>>((ref) async {
      final includeLocal = ref.watch(
        settingsProvider.select((s) => s.localLibraryEnabled),
      );
      final day = listeningDay(ref.watch(homeTodayProvider));
      final memo = ref.read(_homeShelfMemoProvider);
      final count = _homeCoversIn(ref)
          ? _homeComputerQuickSongCount
          : _homeQuickSongCount;
      // Songs played from outside the Library come back without an entry.
      final played = [
        for (final (track: _, :item) in await _homeReplayableTracks(
          ref,
          limit: 2 * count,
          followPlays: false,
        ))
          ?item,
      ];
      var pool = const <UnifiedLibraryItem>[];
      if (played.length < count) {
        final counts = await ref.watch(
          libraryCountsProvider(
            LibraryCountsRequest.all(localLibraryEnabled: includeLocal),
          ).future,
        );
        final pages = await Future.wait([
          for (final (:offset, :limit) in homeQuickSongStretches(
            counts.allTrackCount,
            day,
          ))
            LibraryDatabase.instance.getQueueTrackPage(
              QueueLibraryDbQuery(
                includeLocal: includeLocal,
                limit: limit,
                offset: offset,
              ),
            ),
        ]);
        pool = [for (final rows in pages) ..._homeLibraryItemsOf(rows)];
      }
      final songs = homeQuickSongPicks(
        played: played,
        shown: memo.quickDay == day && played.length < count
            ? await _homeSongsAsStored(
                memo.quickSongs ?? const [],
                includeLocal: includeLocal,
              )
            : const [],
        pool: pool,
        day: day,
        limit: count,
      );
      memo.quickDay = day;
      final last = memo.quickSongs;
      if (last != null && _sameLibraryItems(last, songs)) return last;
      return memo.quickSongs = songs;
    });

bool _sameLibraryItems(
  List<UnifiedLibraryItem> first,
  List<UnifiedLibraryItem> second,
) {
  if (first.length != second.length) return false;
  for (var index = 0; index < first.length; index++) {
    if (!_sameLibraryItem(first[index], second[index])) return false;
  }
  return true;
}

/// Library songs one tap from playing: compact tiles two across on a
/// Material phone and three or four on a tablet, a shelf where another
/// style's page is wide. A tap plays the song with the others after it. A
/// Material computer has [_HomeQuickBoxes].
class _HomeQuickPlay extends ConsumerWidget {
  const _HomeQuickPlay({required this.inset});

  final double inset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songs = ref.watch(homeQuickSongsProvider.select((s) => s.value));
    if (songs == null) return const SizedBox.shrink();
    final colorScheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        if (_homeMaterialWide(context)) {
          return _wideGrid(context, ref, songs, constraints.maxWidth);
        }
        if (constraints.maxWidth >= _homeQuickGridMaxWidth) {
          return _HomeShelfSize(
            inset: inset,
            builder: (context, coverSize) => _HomeShelf(
              inset: inset,
              coverSize: coverSize,
              itemCount: songs.length,
              itemBuilder: (context, index) {
                final song = songs[index];
                return _HomeShelfTile(
                  size: coverSize,
                  title: song.trackName,
                  subtitle: song.artistName,
                  semanticLabel: context.l10n.a11yOpenTrackByArtist(
                    song.trackName,
                    song.artistName,
                  ),
                  cover: _homeLibraryCover(
                    song,
                    colorScheme,
                    coverSize,
                    (coverSize * MediaQuery.devicePixelRatioOf(context))
                        .round(),
                  ),
                  onTap: () =>
                      _homePlayLibraryItems(context, ref, songs, index),
                );
              },
            ),
          );
        }
        if (_homeMaterialPhone(context)) {
          return _phoneGrid(
            context,
            ref,
            songs.take(_homePhoneQuickSongCount).toList(),
            constraints.maxWidth,
          );
        }
        final size =
            ((constraints.maxWidth - 2 * inset - 2 * _homeQuickGap) / 3)
                .floorToDouble();
        return Padding(
          key: const ValueKey('home-quick-play-grid'),
          padding: EdgeInsets.symmetric(horizontal: inset),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var row = 0; row < songs.length; row += 3) ...[
                if (row > 0) const SizedBox(height: _homeQuickGap),
                Row(
                  children: [
                    for (
                      var index = row;
                      index < row + 3 && index < songs.length;
                      index++
                    ) ...[
                      if (index > row) const SizedBox(width: _homeQuickGap),
                      _HomeQuickTile(
                        key: ValueKey('home-quick-play-${songs[index].id}'),
                        song: songs[index],
                        size: size,
                        onTap: () =>
                            _homePlayLibraryItems(context, ref, songs, index),
                      ),
                    ],
                  ],
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  /// A Material phone's grid: two columns of compact tiles, [shown] in
  /// rows, all as tall as two lines of a title. A page too narrow to leave
  /// a title its room beside two covers takes one column, title over artist.
  Widget _phoneGrid(
    BuildContext context,
    WidgetRef ref,
    List<UnifiedLibraryItem> shown,
    double width,
  ) {
    final tokens = context.tokens;
    final extent = _tileExtent(context);
    final tileWidth = (width - 2 * inset - tokens.gapSm) / 2;
    final textRoom = tileWidth - extent - 2 * tokens.gapMd;
    final single =
        textRoom <
        MediaQuery.textScalerOf(context).scale(_homePhoneQuickTextMinWidth);
    Widget tile(int index) => _HomeQuickRowTile(
      key: ValueKey('home-quick-play-${shown[index].id}'),
      slot: _homeFirstQuickSlot(index),
      song: shown[index],
      extent: extent,
      showArtist: single,
      onTap: () => _homePlayLibraryItems(context, ref, shown, index),
    );
    if (single) {
      return Padding(
        key: const ValueKey('home-quick-play-grid'),
        padding: EdgeInsets.symmetric(horizontal: inset),
        child: Column(
          children: [
            for (var index = 0; index < shown.length; index++) ...[
              if (index > 0) SizedBox(height: tokens.gapSm),
              tile(index),
            ],
          ],
        ),
      );
    }
    return Padding(
      key: const ValueKey('home-quick-play-grid'),
      padding: EdgeInsets.symmetric(horizontal: inset),
      child: Column(
        children: [
          for (var row = 0; row < shown.length; row += 2) ...[
            if (row > 0) SizedBox(height: tokens.gapSm),
            Row(
              children: [
                Expanded(child: tile(row)),
                SizedBox(width: tokens.gapSm),
                Expanded(
                  child: row + 1 < shown.length
                      ? tile(row + 1)
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// A tablet's grid: as many columns of compact tiles as fit the [width],
  /// up to four, in rows that hold up to nine songs.
  Widget _wideGrid(
    BuildContext context,
    WidgetRef ref,
    List<UnifiedLibraryItem> songs,
    double width,
  ) {
    final gap = context.tokens.gapSm;
    final columns =
        ((width - 2 * inset + gap) / (_homeWideQuickTileMinWidth + gap))
            .floor()
            .clamp(2, 4);
    final rows = math.min(3, _homeQuickSongCount ~/ columns);
    final shown = songs.take(rows * columns).toList();
    final extent = _tileExtent(context);
    return Padding(
      key: const ValueKey('home-quick-play-grid'),
      padding: EdgeInsets.symmetric(horizontal: inset),
      child: Column(
        children: [
          for (var row = 0; row < shown.length; row += columns) ...[
            if (row > 0) SizedBox(height: gap),
            Row(
              children: [
                for (var column = 0; column < columns; column++) ...[
                  if (column > 0) SizedBox(width: gap),
                  Expanded(
                    child: row + column < shown.length
                        ? _HomeQuickRowTile(
                            key: ValueKey(
                              'home-quick-play-${shown[row + column].id}',
                            ),
                            slot: _homeFirstQuickSlot(row + column),
                            song: shown[row + column],
                            extent: extent,
                            showArtist: true,
                            onTap: () => _homePlayLibraryItems(
                              context,
                              ref,
                              shown,
                              row + column,
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// A compact tile's height and cover side: two lines of a title.
  double _tileExtent(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium;
    final line = MediaQuery.textScalerOf(
      context,
    ).scale((style?.fontSize ?? 14) * (style?.height ?? 1.43));
    return math.max(_homePhoneQuickCoverSize, 2 * line + context.tokens.gapMd);
  }
}

/// A refreshed Quick play tile: the cover flush with the start edge of a
/// quiet fill, and the song's title beside it.
class _HomeQuickRowTile extends StatelessWidget {
  const _HomeQuickRowTile({
    super.key,
    required this.slot,
    required this.song,
    required this.extent,
    required this.onTap,
    this.showArtist = false,
  });

  /// The first Home's slot this tile is, null for none.
  final int? slot;
  final UnifiedLibraryItem song;

  /// The tile's height and the cover's side.
  final double extent;
  final VoidCallback onTap;

  /// Sets the title on one line over the artist, for a wider tile.
  final bool showArtist;

  Widget title(BuildContext context, int lines) => Text(
    song.trackName,
    maxLines: lines,
    overflow: TextOverflow.ellipsis,
    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
      color: Theme.of(context).colorScheme.onSurface,
      fontWeight: FontWeight.w600,
    ),
  );

  Widget artist(BuildContext context) => Text(
    song.artistName,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: Theme.of(context).textTheme.bodySmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = context.tokens;
    final tile = Semantics(
      button: true,
      label: context.l10n.a11yOpenTrackByArtist(
        song.trackName,
        song.artistName,
      ),
      excludeSemantics: true,
      child: ExpressivePressable(
        color: colorScheme.surfaceContainerLow,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(_homePhoneTileRadius)),
        ),
        onTap: onTap,
        child: SizedBox(
          height: extent,
          child: Row(
            children: [
              SizedBox.square(
                dimension: extent,
                child: _homeFirstCover(
                  context,
                  slot: slot,
                  song: song,
                  radius: const BorderRadiusDirectional.horizontal(
                    start: Radius.circular(_homePhoneTileRadius),
                  ).resolve(Directionality.of(context)),
                  child: _homeLibraryCover(
                    song,
                    colorScheme,
                    extent,
                    (extent * MediaQuery.devicePixelRatioOf(context)).round(),
                  ),
                ),
              ),
              SizedBox(width: tokens.gapMd),
              Expanded(
                child: showArtist
                    ? Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [title(context, 1), artist(context)],
                      )
                    : title(context, 2),
              ),
              SizedBox(width: tokens.gapMd),
            ],
          ),
        ),
      ),
    );
    return HomeFirstTile(slot: slot, child: tile);
  }
}

/// One square of the Quick play grid: the cover with the song's title
/// inside it, over a darkened lower edge.
class _HomeQuickTile extends StatelessWidget {
  const _HomeQuickTile({
    super.key,
    required this.song,
    required this.size,
    required this.onTap,
  });

  final UnifiedLibraryItem song;
  final double size;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final mornye = context.isMornye;
    final radius = BorderRadius.circular(mornye ? 10 : 12);
    return Semantics(
      button: true,
      label: context.l10n.a11yOpenTrackByArtist(
        song.trackName,
        song.artistName,
      ),
      excludeSemantics: true,
      child: ClipRRect(
        borderRadius: radius,
        child: SizedBox.square(
          dimension: size,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _homeLibraryCover(
                song,
                colorScheme,
                size,
                (size * MediaQuery.devicePixelRatioOf(context)).round(),
              ),
              // The title sits on artwork; dim its lower edge.
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color(0x00000000), Color(0x99000000)],
                    stops: [0.45, 1],
                  ),
                ),
              ),
              PositionedDirectional(
                start: 8,
                end: 8,
                bottom: 7,
                child: Text(
                  song.trackName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: Colors.white,
                    fontSize: 13,
                    height: 1.2,
                    fontWeight: mornye ? FontWeight.w600 : null,
                  ),
                ),
              ),
              Material(
                type: MaterialType.transparency,
                child: InkWell(onTap: onTap, borderRadius: radius),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
