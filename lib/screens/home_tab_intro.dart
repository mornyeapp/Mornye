part of 'home_tab.dart';

const _homeShelfLimit = 10;

/// Songs a song shelf reads: more on a Material computer, where ten would
/// not fill the widest window.
int _homeSongShelfLimit(Ref ref) =>
    _homeCoversIn(ref) ? 2 * _homeShelfLimit : _homeShelfLimit;

const _homeShelfCoverSize = 120.0;
const _homeMixCoverSize = 152.0;
const _homeDesktopShelfCoverSize = 168.0;
const _homeMornyeShelfGap = 16.0;

/// Measured on the reference app's desktop Home: 204pt covers 20pt apart.
const _homeMornyeDesktopCoverSize = 204.0;
const _homeMornyeDesktopShelfGap = 20.0;

/// The pane width from which a tablet's Home sets Continue listening and
/// Shortcuts side by side.
const _homeWideColumnsMinWidth = 720.0;

/// Space between the rows of the tablet's shortcut list, as in every
/// connected list.
const _homeShortcutListGap = 2.0;

/// Whether Home is the covers page of `home_tab_covers.dart`: the Material
/// desktop app. The Mornye style keeps its own Home.
bool _homeDesktop(BuildContext context) =>
    isDesktopPlatform && !context.isMornye;

/// The Material Home on a phone: one row of pill shortcuts, compact Quick
/// play tiles and one shelf card. Tablets, TV, desktop and Mornye keep
/// theirs.
bool _homeMaterialPhone(BuildContext context) =>
    !context.isMornye &&
    !isDesktopPlatform &&
    MediaQuery.navigationModeOf(context) != NavigationMode.directional &&
    MediaQuery.sizeOf(context).shortestSide < 600;

/// The refreshed Material Home on a tablet or computer: the phone's
/// headings, pills and quiet cards, laid out for the width.
bool _homeMaterialWide(BuildContext context) =>
    materialWideLayout(context) &&
    MediaQuery.navigationModeOf(context) != NavigationMode.directional;

/// The refreshed Material Home at any size. TV and Mornye keep theirs.
bool _homeRefreshed(BuildContext context) =>
    _homeMaterialPhone(context) || _homeMaterialWide(context);

/// Material phone measures: shelf covers, the quiet card and Quick play
/// tiles.
const _homePhoneShelfCoverSize = 148.0;
const _homePhoneCardRadius = 24.0;
const _homePhoneTileRadius = 14.0;

/// Space between Material phone sections, and from a heading to its content.
const _homePhoneSectionGap = 32.0;
const _homePhoneHeadingGap = 12.0;

double _homeShelfCoverSizeOf(BuildContext context) => _homeDesktop(context)
    ? _homeDesktopShelfCoverSize
    : _homeRefreshed(context)
    ? _homePhoneShelfCoverSize
    : _homeShelfCoverSize;

double _homeMixCoverSizeOf(BuildContext context) =>
    _homeRefreshed(context) ? _homePhoneShelfCoverSize : _homeMixCoverSize;

double _homeShelfRadiusOf(BuildContext context) => context.isMornye
    ? 10
    : _homeRefreshed(context)
    ? context.tokens.radiusControl
    : 20;

/// How far a Material phone heading's 48dp press area reaches past its line
/// of text, above and below.
double _homePhoneHeadingSlack(BuildContext context) {
  final style = Theme.of(context).textTheme.titleLarge;
  final line = MediaQuery.textScalerOf(
    context,
  ).scale((style?.fontSize ?? 20) * (style?.height ?? 1.3));
  return math.max(0, (context.tokens.minTouchTarget - line) / 2);
}

bool _homeCompactText(BuildContext context) =>
    context.isMornye && isDesktopPlatform;

bool _libraryItemExplicit(UnifiedLibraryItem? item) =>
    item?.localItem?.explicit == true || item?.historyItem?.explicit == true;

typedef HomeRecentlyAdded = ({List<UnifiedLibraryItem> items, int trackCount});

/// The newest downloaded and scanned tracks, with the Library's track count
/// for the shortcut at the end of the shelf. A reload that finds the same
/// songs keeps the same list, so Home does not rebuild for it.
final homeRecentlyAddedProvider = FutureProvider.autoDispose<HomeRecentlyAdded>(
  (ref) async {
    final includeLocal = ref.watch(
      settingsProvider.select((s) => s.localLibraryEnabled),
    );
    // Reload when a download lands or a scan rebuilds the index. Downloads
    // in a batch arrive coalesced, at most one revision a second.
    ref.watch(downloadHistoryProvider.select((s) => s.loadedIndexVersion));
    if (includeLocal) ref.watch(localLibraryIndexRevisionProvider);
    final limit = _homeSongShelfLimit(ref);
    final memo = ref.read(_homeShelfMemoProvider);
    final (rows, counts) = await (
      LibraryDatabase.instance.getQueueTrackPage(
        QueueLibraryDbQuery(includeLocal: includeLocal, limit: limit),
      ),
      // The Library tab's badges count the same Library; one count serves
      // both.
      ref.watch(
        libraryCountsProvider(
          LibraryCountsRequest.all(localLibraryEnabled: includeLocal),
        ).future,
      ),
    ).wait;
    final last = memo.recentlyAdded;
    if (last != null && _sameQueueRows(last.rows, rows)) {
      return (items: last.items, trackCount: counts.allTrackCount);
    }
    final items = _homeLibraryItemsOf(rows);
    memo.recentlyAdded = (rows: rows, items: items);
    return (items: items, trackCount: counts.allTrackCount);
  },
);

/// The Library songs a page of queue rows holds, downloads and scanned
/// files alike.
List<UnifiedLibraryItem> _homeLibraryItemsOf(List<Map<String, dynamic>> rows) =>
    [for (final row in rows) ?UnifiedLibraryItem.fromQueueRow(row)];

bool _sameQueueRows(
  List<Map<String, dynamic>> first,
  List<Map<String, dynamic>> second,
) {
  if (first.length != second.length) return false;
  for (var index = 0; index < first.length; index++) {
    final (a, b) = (first[index], second[index]);
    if (a['source'] != b['source'] ||
        !mapEquals(a['item'] as Map?, b['item'] as Map?)) {
      return false;
    }
  }
  return true;
}

typedef HomeRepeatTrack = PlayedSong;

/// Candidates read from the statistics at a time; most shelves fill from
/// the first page.
const _homeRepeatPage = 40;

/// The most played files of the last four weeks, matched to their current
/// Library entry. Statistics keep the artwork seen at play time, which may
/// since have been evicted from a cache or rescanned away.
final homeOnRepeatProvider = FutureProvider.autoDispose<List<HomeRepeatTrack>>((
  ref,
) async {
  final memo = ref.read(_homeShelfMemoProvider);
  final tracks = await _homeReplayableTracks(
    ref,
    limit: _homeSongShelfLimit(ref),
  );
  final last = memo.onRepeat;
  if (last != null && _sameRepeatTracks(last, tracks)) return last;
  return memo.onRepeat = tracks;
});

/// One song per recently played album, ordered by the latest listening day.
final homeRecentlyPlayedProvider =
    FutureProvider.autoDispose<List<HomeRepeatTrack>>((ref) async {
      final memo = ref.read(_homeShelfMemoProvider);
      final played = await _homeReplayableTracks(
        ref,
        limit: _homeShelfLimit * 3,
        latestFirst: true,
      );
      final albums = <String>{};
      final tracks = [
        for (final entry in played)
          if (albums.add(
            entry.track.album.isEmpty
                ? entry.track.key
                : '${entry.track.artist}/${entry.track.album}',
          ))
            entry,
      ].take(_homeShelfLimit).toList();
      final last = memo.recentlyPlayed;
      if (last != null && _sameRepeatTracks(last, tracks)) return last;
      return memo.recentlyPlayed = tracks;
    });

/// Albums read for the day's picks; a larger Library moves the window daily.
const _homeAlbumPool = 300;

/// Where the day's window starts among [albumCount] albums.
@visibleForTesting
int homeLibraryAlbumPoolOffset(int albumCount, String day) =>
    albumCount <= _homeAlbumPool
    ? 0
    : stableTextHash(day) % (albumCount - _homeAlbumPool + 1);

/// The day's albums from [pool]. Each album has its own place in the day's
/// order, so a Library change swaps a cover instead of the whole shelf.
@visibleForTesting
List<LibraryBrowseEntry> homeLibraryAlbumPicks(
  List<LibraryBrowseEntry> pool, {
  required String day,
  int limit = _homeShelfLimit,
}) {
  final order = {
    for (final album in pool)
      if (album.name.trim().isNotEmpty)
        album: stableTextHash('$day|${album.source}|${album.key}'),
  };
  final albums = order.keys.toList()
    ..sort((a, b) {
      final byOrder = order[a]!.compareTo(order[b]!);
      return byOrder != 0 ? byOrder : a.key.compareTo(b.key);
    });
  return albums.take(limit).toList();
}

/// Albums of the Library, picked anew each day. Home shows them in On
/// repeat's place while listening is not recorded.
final homeLibraryAlbumsProvider =
    FutureProvider.autoDispose<List<LibraryBrowseEntry>>((ref) async {
      final includeLocal = ref.watch(
        settingsProvider.select((s) => s.localLibraryEnabled),
      );
      ref.watch(downloadHistoryProvider.select((s) => s.loadedIndexVersion));
      if (includeLocal) ref.watch(localLibraryIndexRevisionProvider);
      final day = listeningDay(ref.watch(homeTodayProvider));
      final memo = ref.read(_homeShelfMemoProvider);
      final counts = await ref.watch(
        libraryCountsProvider(
          LibraryCountsRequest.all(localLibraryEnabled: includeLocal),
        ).future,
      );
      final page = await LibraryDatabase.instance.getQueueAlbumPageResult(
        QueueLibraryDbQuery(
          includeLocal: includeLocal,
          sortMode: 'a-z',
          limit: _homeAlbumPool,
          offset: homeLibraryAlbumPoolOffset(counts.albumCount, day),
        ),
      );
      final albums = homeLibraryAlbumPicks([
        for (final row in page.rows)
          LibraryBrowseEntry.fromRow(row, isArtist: false),
      ], day: day);
      final last = memo.libraryAlbums;
      if (last != null && _sameAlbums(last, albums)) return last;
      return memo.libraryAlbums = albums;
    });

bool _sameAlbums(List<LibraryBrowseEntry> a, List<LibraryBrowseEntry> b) {
  if (a.length != b.length) return false;
  for (var index = 0; index < a.length; index++) {
    final one = a[index], other = b[index];
    if (one.source != other.source ||
        one.key != other.key ||
        one.name != other.name ||
        one.artist != other.artist ||
        one.cover != other.cover ||
        one.samplePath != other.samplePath) {
      return false;
    }
  }
  return true;
}

/// Up to [limit] played songs of the last four weeks that can be played
/// again, matched to the Library. Reloads with what changes them; without
/// [followPlays] a song that ends is not one of those.
Future<List<HomeRepeatTrack>> _homeReplayableTracks(
  Ref ref, {
  required int limit,
  bool latestFirst = false,
  bool followPlays = true,
}) async {
  // Turning the record off hides what it already holds, without clearing it.
  if (!ref.watch(
    settingsProvider.select((s) => s.listeningStatisticsEnabled),
  )) {
    return const [];
  }
  // A track that ends may have just earned a play. One that starts after
  // none, such as a restored session's, follows no play.
  if (followPlays) {
    ref.listen(currentMediaItemProvider.select((s) => s.value?.id), (
      previous,
      _,
    ) {
      if (previous != null) ref.invalidateSelf();
    });
  }
  // A deleted download or a rescan can remove a track from the shelf.
  final historyVersion = ref.watch(
    downloadHistoryProvider.select((s) => s.loadedIndexVersion),
  );
  final localRevision = ref.watch(localLibraryIndexRevisionProvider);
  final includeLocal = ref.watch(
    settingsProvider.select((s) => s.localLibraryEnabled),
  );
  final history = ref.read(downloadHistoryProvider.notifier);
  final memo = ref.read(_homeShelfMemoProvider);
  // Library matches hold until the Library changes, so a new track only
  // reads the statistics again.
  final library = (historyVersion, localRevision, includeLocal);
  if (memo.repeatLibrary != library) {
    // A new map, so a load still running for the old Library keeps its own.
    memo
      ..repeatLibrary = library
      ..repeatMatches = {};
  }
  final matches = memo.repeatMatches;
  await listeningRecorder.flush();
  final now = DateTime.now();
  final start = DateTime(now.year, now.month, now.day - 27);
  final end = DateTime(now.year, now.month, now.day + 1);
  final tracks = <HomeRepeatTrack>[];
  // Most shelves fill from the first page. When one does not, few of these
  // songs can still play, as while their server is off: read and match the
  // rest in ever larger pages.
  for (
    var offset = 0, page = _homeRepeatPage;
    ;
    offset += page, page = math.min(page * 2, _homeRepeatPage * 8)
  ) {
    // Played files and network songs only: remote sources cannot be
    // replayed from their recorded key.
    final totals = await ListeningStatisticsStore.instance.loadReplayableTracks(
      start,
      end,
      limit: page,
      offset: offset,
      latestFirst: latestFirst,
    );
    // The first page is matched in rounds of the songs still missing, so no
    // more songs are looked up than one at a time would.
    var next = 0;
    while (tracks.length < limit && next < totals.length) {
      final missing = limit - tracks.length;
      final round = offset == 0
          ? totals.skip(next).take(missing).toList()
          : totals;
      next += round.length;
      final found = await matchPlayedSongs(
        round,
        history: history,
        includeLocal: includeLocal,
        matches: matches,
      );
      tracks.addAll(found.take(missing));
    }
    if (tracks.length == limit || totals.length < page) break;
  }
  return tracks;
}

bool _sameRepeatTracks(
  List<HomeRepeatTrack> first,
  List<HomeRepeatTrack> second,
) {
  if (first.length != second.length) return false;
  for (var index = 0; index < first.length; index++) {
    final (a, b) = (first[index], second[index]);
    if (a.track.key != b.track.key ||
        a.track.title != b.track.title ||
        a.track.artist != b.track.artist ||
        a.track.album != b.track.album ||
        a.track.artwork != b.track.artwork ||
        !_sameLibraryItem(a.item, b.item)) {
      return false;
    }
  }
  return true;
}

bool _sameLibraryItem(UnifiedLibraryItem? first, UnifiedLibraryItem? second) =>
    identical(first, second) ||
    first != null &&
        second != null &&
        mapEquals(first.historyItem?.toJson(), second.historyItem?.toJson()) &&
        mapEquals(first.localItem?.toJson(), second.localItem?.toJson());

/// What the Home shelves read last, kept for the app's lifetime, so a reload
/// that finds the same songs returns the same value.
class _HomeShelfMemo {
  ({List<Map<String, dynamic>> rows, List<UnifiedLibraryItem> items})?
  recentlyAdded;
  (int, int, bool)? repeatLibrary;
  Map<String, PlayedSongMatch> repeatMatches = {};
  List<HomeRepeatTrack>? onRepeat;
  List<HomeRepeatTrack>? recentlyPlayed;
  List<LibraryBrowseEntry>? libraryAlbums;
  List<UnifiedLibraryItem>? quickSongs;
}

final _homeShelfMemoProvider = Provider<_HomeShelfMemo>(
  (ref) => _HomeShelfMemo(),
);

/// Everything under the Home header. Sections without content leave no gap
/// behind.
class _HomeSections extends ConsumerStatefulWidget {
  const _HomeSections({
    required this.inset,
    this.sliverMotion,
    this.expanded = false,
  });

  /// Horizontal page margin, wider on tablets.
  final double inset;

  /// On phones and tablets each section resizes inside the lazy list.
  final AppMotionSpec? sliverMotion;

  /// A Material tablet's pane is at least [expandedLayoutBreakpoint] wide.
  final bool expanded;

  @override
  ConsumerState<_HomeSections> createState() => _HomeSectionsState();
}

class _HomeSectionsState extends ConsumerState<_HomeSections> {
  bool _hasShownContent = false;

  @override
  Widget build(BuildContext context) {
    final inset = widget.inset;
    final l10n = context.l10n;
    final showPlayer = ref.watch(playerUiEnabledProvider);
    // The music card is for songs; spoken items have their own shelf.
    final hasMediaItem =
        showPlayer &&
        ref.watch(
          currentMediaItemProvider.select(
            (s) => s.value != null && mediaKindOf(s.value).isSong,
          ),
        );
    // Only values: a reload's loading state shows the previous one.
    final hasResume =
        showPlayer &&
        ref.watch(playbackResumeProvider.select((s) => s.value != null));
    final mornye = context.isMornye;
    // Without a listening record the day's albums take On repeat's place.
    // Mornye's Top Picks offer the first of them either way.
    final recordsListening =
        showPlayer &&
        ref.watch(settingsProvider.select((s) => s.listeningStatisticsEnabled));
    final layout = ref.watch(settingsProvider.select((s) => s.homeLayout));
    // Read only while shown: the day's picks are a query of their own.
    final hasQuickSongs =
        showPlayer &&
        layout.shows(HomeSection.quickPlay) &&
        ref.watch(
          homeQuickSongsProvider.select((s) => s.value?.isNotEmpty ?? false),
        );
    // Shelves that need the internet step aside without a network.
    final offline = ref.watch(
      homeOfflineProvider.select((s) => s.value ?? false),
    );

    // The player of a Material phone or computer already shows whatever is
    // loaded, so the card only offers a saved session.
    final materialPhone = _homeMaterialPhone(context);
    final refreshed = _homeRefreshed(context);
    final covers = _homeDesktop(context);
    final playerShows = materialPhone || covers;
    final playerLoaded =
        playerShows &&
        showPlayer &&
        ref.watch(currentMediaItemProvider.select((s) => s.value != null));
    final showContinue =
        (playerShows
            ? hasResume && !playerLoaded
            : hasMediaItem || hasResume) &&
        ref.watch(settingsProvider.select((s) => s.homeContinueListening));

    // From 840dp a tablet sets the player beside the Shortcuts, its pins
    // shown apart.
    final wideTop = widget.expanded && _homeMaterialWide(context);
    // On Material phones and narrower tablets the pins sit among the
    // Shortcuts, so the section stays while either is left. A computer has
    // them in its header.
    final hasShortcuts =
        !mornye && !covers && _HomeShortcuts.hasContent(ref, pins: !wideTop);
    // The wide top holds Continue listening and Shortcuts, so it stands
    // where the person put the first of the two.
    final order = covers ? layout.computerSections : layout.sections;
    final topSection =
        showContinue &&
            order.indexOf(HomeSection.continueListening) <
                order.indexOf(HomeSection.shortcuts)
        ? HomeSection.continueListening
        : HomeSection.shortcuts;

    // A shelf's value, noted among [loads] as read.
    T? shelf<T>(
      Set<ProviderListenable<AsyncValue<Object?>>> loads,
      ProviderListenable<AsyncValue<T>> provider,
    ) {
      loads.add(provider);
      return ref.watch(provider.select((s) => s.value));
    }

    bool answered(ProviderListenable<AsyncValue<Object?>> provider) =>
        ref.watch(provider.select((s) => s.hasValue || s.hasError));

    // What each section has to show now, before the person's order and
    // their hidden sections apply. Only the sections [reads] names load
    // their shelves, which go into [loads].
    Map<HomeSection, Widget> shelves(
      bool Function(HomeSection section) reads,
      Set<ProviderListenable<AsyncValue<Object?>>> loads,
    ) {
      // A download or a batch of releases changes the layout only when
      // a shelf appears or disappears. Mounted shelves read their items.
      bool populated<T>(
        ProviderListenable<AsyncValue<T>> provider,
        bool Function(T?) hasContent,
      ) {
        loads.add(provider);
        return ref.watch(provider.select((s) => hasContent(s.value)));
      }

      final hasRecentlyAdded =
          reads(HomeSection.recentlyAdded) &&
          populated(
            homeRecentlyAddedProvider,
            (shelf) => shelf?.items.isNotEmpty ?? false,
          );
      final favoriteEntries = showPlayer && reads(HomeSection.favoriteSongs)
          ? ref.watch(
              libraryCollectionsProvider.select(
                (s) => s.isLoaded ? s.loved : const <CollectionTrackEntry>[],
              ),
            )
          : const <CollectionTrackEntry>[];
      final visibleFavorites = favoriteEntries
          .take(covers ? 2 * _homeShelfLimit : _homeShelfLimit)
          .toList(growable: false);
      // What was heard and the mixes built from it belong to the built-in
      // player; with another app playing, Home keeps to the Library.
      final onRepeat = showPlayer && reads(HomeSection.onRepeat)
          ? shelf(loads, homeOnRepeatProvider) ?? const <HomeRepeatTrack>[]
          : const <HomeRepeatTrack>[];
      // A computer's Top Picks are its mixes section.
      final picks = covers ? HomeSection.mixes : HomeSection.topPicks;
      final takesPicks = mornye || covers && showPlayer;
      final dayAlbums =
          takesPicks && reads(picks) ||
              !recordsListening && reads(HomeSection.onRepeat)
          ? shelf(loads, homeLibraryAlbumsProvider) ??
                const <LibraryBrowseEntry>[]
          : const <LibraryBrowseEntry>[];
      // Hidden Top Picks leave their albums to From your Library, and a
      // computer's take all of them while that shelf is off.
      final pickedAlbums = takesPicks && layout.shows(picks)
          ? covers && (recordsListening || !layout.shows(HomeSection.onRepeat))
                ? dayAlbums
                : dayAlbums.take(_homeTopPickLibraryAlbums).toList()
          : const <LibraryBrowseEntry>[];
      final libraryAlbums = recordsListening
          ? const <LibraryBrowseEntry>[]
          : dayAlbums.skip(pickedAlbums.length).toList();
      final mixes = showPlayer && !mornye && reads(HomeSection.mixes)
          ? shelf(loads, libraryMixesProvider)
          : null;
      final readsReleases =
          reads(HomeSection.newReleases) ||
          mornye && reads(HomeSection.topPicks);
      final hasReleases =
          readsReleases &&
          populated(
            homeNewReleasesProvider,
            (releases) => releases?.isNotEmpty ?? false,
          ) &&
          !offline;
      final recommended = reads(HomeSection.recommended)
          ? shelf(loads, homeRecommendationsProvider) ?? const <Track>[]
          : const <Track>[];

      // Shown or not, played albums keep the Continue listening card away.
      final readsRecentlyPlayed =
          mornye &&
          showPlayer &&
          (reads(HomeSection.recentlyPlayed) || showContinue);
      final recentlyPlayed = readsRecentlyPlayed
          ? shelf(loads, homeRecentlyPlayedProvider) ??
                const <HomeRepeatTrack>[]
          : const <HomeRepeatTrack>[];
      // The card only stands in once nothing was played: while the shelf
      // loads, it would show and then give way to Recently Played.
      final recentlyPlayedLoading =
          readsRecentlyPlayed && !answered(homeRecentlyPlayedProvider);
      final readsTopPicks = mornye && reads(HomeSection.topPicks);
      if (readsTopPicks) {
        // Ready before the shelf's first frame.
        warmMornyeBannerField();
        loads.addAll([
          homeTopPicksProvider,
          if (showPlayer) libraryMixesProvider,
        ]);
      }
      final hasTopPicks =
          readsTopPicks &&
          (pickedAlbums.isNotEmpty ||
              hasReleases ||
              _HomeTopPicksSection.hasPicks(ref, mixes: showPlayer));
      // The Radio tab's shelves: they go when the tab is switched off, and
      // spoken items and live radio play only in the built-in player.
      final showRadio =
          showPlayer &&
          ref.watch(settingsProvider.select((s) => s.showRadioTab));
      final spoken = showRadio && reads(HomeSection.spokenContinue)
          ? shelf(loads, _homeSpokenContinueProvider) ??
                const <_HomeSpokenItem>[]
          : const <_HomeSpokenItem>[];
      final newEpisodes = showRadio && reads(HomeSection.newEpisodes)
          ? shelf(loads, podcastLatestProvider) ?? const <PodcastEpisodeView>[]
          : const <PodcastEpisodeView>[];
      final stations = showRadio && reads(HomeSection.stations)
          ? ref.watch(radioProvider.select((s) => s.favorites))
          : const <RadioStation>[];
      final readsUnfinished = reads(HomeSection.unfinished);
      if (readsUnfinished) {
        loads.addAll([
          homeIncompleteAlbumCountProvider,
          homeRecognizedMissingProvider,
        ]);
      }
      if (covers) {
        // The first read of a shown section holds its place.
        bool holds(
          HomeSection section,
          List<ProviderListenable<AsyncValue<Object?>>> providers,
        ) => layout.shows(section) && !providers.every(answered);
        final readsAdded = reads(HomeSection.recentlyAdded);
        // Recently added already shows every song of a small Library.
        final few =
            readsAdded &&
            ref.watch(
              homeRecentlyAddedProvider.select(
                (s) => switch (s.value) {
                  final shelf? => shelf.trackCount <= _homeSmallLibrary,
                  null => false,
                },
              ),
            );
        final loved =
            showPlayer &&
                reads(picks) &&
                !layout.shows(HomeSection.favoriteSongs)
            ? ref.watch(libraryCollectionsProvider.select((s) => s.lovedCount))
            : 0;
        return {
          if (_HomeDownloadsSection.hasContent(ref))
            HomeSection.downloads: _HomeDownloadsSection(inset: inset),
          if (showContinue)
            HomeSection.continueListening: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _HomeCoversHeading(title: l10n.homeContinueListening),
                const _HomeContinueListeningCard(),
              ],
            ),
          if (spoken.isNotEmpty)
            HomeSection.spokenContinue: _HomeCoverSection(
              title: l10n.homeSectionSpokenContinue,
              covers: [
                for (final item in spoken)
                  _homeSpokenItemCover(context, ref, item),
              ],
            ),
          if (showPlayer &&
              holds(HomeSection.quickPlay, [
                homeQuickSongsProvider,
                if (readsAdded) homeRecentlyAddedProvider,
              ]))
            HomeSection.quickPlay: _HomeCoversSkeleton(
              title: l10n.homeQuickPlay,
              boxes: true,
            )
          else if (hasQuickSongs && !few)
            HomeSection.quickPlay: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _HomeCoversHeading(title: l10n.homeQuickPlay),
                const _HomeQuickBoxes(),
              ],
            ),
          if (reads(HomeSection.pins) && _HomePinsSection.hasContent(ref))
            HomeSection.pins: const _HomePinCovers(),
          if (reads(HomeSection.link) && _HomeLinkSection.hasContent(ref))
            HomeSection.link: _HomeLinkSection(inset: inset),
          if (reads(HomeSection.hiRes) && _HomeHiResSection.hasContent(ref))
            HomeSection.hiRes: _HomeHiResSection(inset: inset),
          if (showPlayer &&
              holds(picks, [libraryMixesProvider, homeLibraryAlbumsProvider]))
            picks: _HomeCoversSkeleton(title: l10n.homeTopPicks)
          else if ((mixes?.isNotEmpty ?? false) ||
              loved > 0 ||
              pickedAlbums.isNotEmpty)
            picks: _HomeCoverSection(
              title: l10n.homeTopPicks,
              covers: [
                for (final view in mixes ?? const <LibraryMixView>[])
                  _homeMixCover(context, ref, view),
                if (loved > 0) _homeLovedCover(context, ref, loved),
                for (final album in pickedAlbums)
                  _homeAlbumCover(context, ref, album),
              ],
            ),
          if (holds(HomeSection.recentlyAdded, [homeRecentlyAddedProvider]))
            HomeSection.recentlyAdded: _HomeCoversSkeleton(
              title: l10n.homeRecentlyAdded,
            )
          else if (hasRecentlyAdded)
            HomeSection.recentlyAdded: const _HomeRecentlyAddedCovers(),
          if (visibleFavorites.isNotEmpty)
            HomeSection.favoriteSongs: _HomeCoverSection(
              title: l10n.collectionLoved,
              onShowAll: () => pushPage<void>(
                context,
                (_) => const LibraryTracksFolderScreen(
                  mode: LibraryTracksFolderMode.loved,
                ),
              ),
              covers: [
                for (var index = 0; index < visibleFavorites.length; index++)
                  _homeFavoriteSongCover(context, ref, visibleFavorites, index),
              ],
            ),
          if (newEpisodes.isNotEmpty)
            HomeSection.newEpisodes: _HomeCoverSection(
              title: l10n.homeSectionNewEpisodes,
              onShowAll: () =>
                  pushPage<void>(context, (_) => const PodcastsScreen()),
              covers: [
                for (final view in newEpisodes.take(_homeSpokenShelfLimit))
                  _homeEpisodeCover(ref, view),
              ],
            ),
          if (stations.isNotEmpty)
            HomeSection.stations: _HomeCoverSection(
              title: l10n.homeSectionStations,
              onShowAll: () =>
                  pushPage<void>(context, (_) => const RadioScreen()),
              covers: [
                for (final station in stations)
                  _homeStationCover(context, ref, station, stations),
              ],
            ),
          if (readsUnfinished && _HomeUnfinishedSection.hasContent(ref))
            HomeSection.unfinished: _HomeUnfinishedSection(inset: inset),
          if (recommended.isNotEmpty && !offline)
            HomeSection.recommended: _HomeCoverSection(
              title: l10n.homeRecommendedForYou,
              onShowAll: () =>
                  pushPage<void>(context, (_) => const _HomeRecommendedPage()),
              covers: [
                for (final (rank, track) in recommended.indexed)
                  _homeRecommendationCover(context, ref, track, rank),
              ],
            ),
          if (hasReleases)
            HomeSection.newReleases: const _HomeNewReleasesCovers(),
          if (onRepeat.isNotEmpty)
            HomeSection.onRepeat: _HomeCoverSection(
              title: l10n.homeOnRepeat,
              covers: [
                for (var index = 0; index < onRepeat.length; index++)
                  _homeRepeatCover(context, ref, onRepeat, index),
              ],
            )
          else if (libraryAlbums.isNotEmpty)
            HomeSection.onRepeat: _HomeCoverSection(
              title: l10n.homeFromYourLibrary,
              covers: [
                for (final album in libraryAlbums)
                  _homeAlbumCover(context, ref, album),
              ],
            ),
        };
      }
      return <HomeSection, Widget>{
        if (_HomeDownloadsSection.hasContent(ref))
          HomeSection.downloads: _HomeDownloadsSection(inset: inset),
        if (hasTopPicks)
          HomeSection.topPicks: _HomeTopPicksSection(
            inset: inset,
            mixes: showPlayer,
            libraryAlbums: pickedAlbums,
            showReleases: hasReleases,
          ),
        // The wide top holds both; without Shortcuts the card stands alone.
        if (wideTop && hasShortcuts && layout.shows(HomeSection.shortcuts))
          topSection: _HomeWideTop(inset: inset, showContinue: showContinue)
        else ...{
          if (recentlyPlayed.isNotEmpty)
            HomeSection.recentlyPlayed: _HomeSection(
              title: l10n.homeRecentlyPlayed,
              inset: inset,
              shelf: true,
              onShowAll: () => pushPage<void>(
                context,
                (_) => const ListeningStatisticsScreen(),
              ),
              child: _HomeRecentlyPlayedShelf(
                tracks: recentlyPlayed,
                inset: inset + 8,
              ),
            )
          else if (showContinue && !recentlyPlayedLoading)
            HomeSection.continueListening: _HomeSection(
              title: l10n.homeContinueListening,
              inset: inset,
              child: const _HomeContinueListeningCard(),
            ),
          // Mornye exposes these tools in the player and Settings. The
          // refreshed Material Home sets them as one row of pills that names
          // itself.
          if (hasShortcuts)
            HomeSection.shortcuts: refreshed
                ? Semantics(
                    container: true,
                    explicitChildNodes: true,
                    label: l10n.homeShortcuts,
                    child: _HomeShortcuts(
                      layout: _HomeShortcutsLayout.pills,
                      inset: inset,
                    ),
                  )
                : _HomeSection(
                    title: l10n.homeShortcuts,
                    inset: inset,
                    child: const _HomeShortcuts(),
                  ),
        },
        if (spoken.isNotEmpty)
          HomeSection.spokenContinue: _HomeSection(
            title: l10n.homeSectionSpokenContinue,
            inset: inset,
            shelf: true,
            child: _HomeSpokenContinueShelf(
              items: spoken,
              inset: mornye ? inset + 8 : inset,
            ),
          ),
        if (hasQuickSongs)
          HomeSection.quickPlay: _HomeSection(
            title: l10n.homeQuickPlay,
            inset: inset,
            shelf: true,
            child: _HomeQuickPlay(inset: mornye ? inset + 8 : inset),
          ),
        // On Material phones and narrower tablets the pins sit among the
        // Shortcuts.
        if (reads(HomeSection.pins) &&
            (mornye || wideTop) &&
            _HomePinsSection.hasContent(ref))
          HomeSection.pins: _HomePinsSection(inset: inset),
        if (reads(HomeSection.link) && _HomeLinkSection.hasContent(ref))
          HomeSection.link: _HomeLinkSection(inset: inset),
        if (reads(HomeSection.hiRes) && _HomeHiResSection.hasContent(ref))
          HomeSection.hiRes: _HomeHiResSection(inset: inset),
        // Built after startup settles when nothing is cached: the sections'
        // size animation opens its space rather than letting it jump in.
        if (!mornye && mixes != null && mixes.isNotEmpty)
          HomeSection.mixes: _HomeSection(
            title: l10n.homeMixesForYou,
            inset: inset,
            shelf: true,
            child: _HomeMixesShelf(mixes: mixes, inset: inset),
          ),
        if (hasRecentlyAdded)
          HomeSection.recentlyAdded: _HomeSection(
            title: l10n.homeRecentlyAdded,
            inset: inset,
            shelf: true,
            child: _HomeRecentlyAddedShelf(inset: mornye ? inset + 8 : inset),
          ),
        if (visibleFavorites.isNotEmpty)
          HomeSection.favoriteSongs: _HomeSection(
            title: l10n.collectionLoved,
            inset: inset,
            shelf: true,
            onShowAll: () => pushPage<void>(
              context,
              (_) => const LibraryTracksFolderScreen(
                mode: LibraryTracksFolderMode.loved,
              ),
            ),
            child: _HomeFavoriteSongsShelf(
              entries: visibleFavorites,
              inset: mornye ? inset + 8 : inset,
            ),
          ),
        if (newEpisodes.isNotEmpty)
          HomeSection.newEpisodes: _HomeSection(
            title: l10n.homeSectionNewEpisodes,
            inset: inset,
            shelf: true,
            onShowAll: () =>
                pushPage<void>(context, (_) => const PodcastsScreen()),
            child: _HomeNewEpisodesShelf(
              episodes: newEpisodes.take(_homeSpokenShelfLimit).toList(),
              inset: mornye ? inset + 8 : inset,
            ),
          ),
        if (stations.isNotEmpty)
          HomeSection.stations: _HomeSection(
            title: l10n.homeSectionStations,
            inset: inset,
            shelf: true,
            onShowAll: () =>
                pushPage<void>(context, (_) => const RadioScreen()),
            child: _HomeStationsShelf(
              stations: stations,
              inset: mornye ? inset + 8 : inset,
            ),
          ),
        if (readsUnfinished && _HomeUnfinishedSection.hasContent(ref))
          HomeSection.unfinished: _HomeUnfinishedSection(inset: inset),
        if (recommended.isNotEmpty && !offline)
          HomeSection.recommended: _HomeSection(
            title: l10n.homeRecommendedForYou,
            inset: inset,
            shelf: true,
            onShowAll: () =>
                pushPage<void>(context, (_) => const _HomeRecommendedPage()),
            child: _HomeRecommendationsShelf(
              tracks: recommended,
              inset: mornye ? inset + 8 : inset,
            ),
          ),
        if (hasReleases)
          HomeSection.newReleases: _HomeSection(
            title: l10n.weeklyReleases,
            inset: inset,
            shelf: true,
            onShowAll: () => pushPage<void>(
              context,
              (_) => const WeeklyReleasesScreen(days: homeReleaseDays),
            ),
            child: _HomeNewReleasesShelf(inset: mornye ? inset + 8 : inset),
          ),
        if (onRepeat.isNotEmpty)
          HomeSection.onRepeat: _HomeSection(
            title: l10n.homeOnRepeat,
            inset: inset,
            shelf: true,
            child: _HomeOnRepeatShelf(
              tracks: onRepeat,
              inset: mornye ? inset + 8 : inset,
            ),
          )
        else if (libraryAlbums.isNotEmpty)
          HomeSection.onRepeat: _HomeSection(
            title: l10n.homeFromYourLibrary,
            inset: inset,
            shelf: true,
            child: _HomeLibraryAlbumsShelf(
              albums: libraryAlbums,
              inset: mornye ? inset + 8 : inset,
            ),
          ),
      };
    }

    final shownLoads = <ProviderListenable<AsyncValue<Object?>>>{};
    var built = shelves(layout.shows, shownLoads);
    // An empty Library with nothing played leaves Home without shelves (the
    // Material Home keeps its Shortcuts): say so, and lead to Search, once
    // the Library shelves have answered. Hidden sections do not count: a
    // Home the person emptied is not a Library with nothing in it.
    var bare =
        !showContinue && built.keys.every(_homeStandingSections.contains);
    var settled = false;
    if (bare && answered(homeRecentlyAddedProvider)) {
      // Hidden shelves load only now, to tell those two apart.
      final loads = <ProviderListenable<AsyncValue<Object?>>>{};
      built = shelves((_) => true, loads);
      bare = built.keys.every(_homeStandingSections.contains);
      // A shelf that only now loads answers first, or the message flashes.
      settled =
          bare &&
          loads.difference(shownLoads).every(answered) &&
          !(mornye && showPlayer && !answered(homeRecentlyPlayedProvider));
    }
    final sections = {
      for (final section in order)
        if (layout.shows(section)) section: ?built[section],
    };

    Widget? nothingYet;
    if (settled) {
      nothingYet = ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: MediaQuery.sizeOf(context).height * (mornye ? 0.5 : 0.3),
        ),
        // With another app playing, nothing played is recorded here. A
        // Mornye computer draws it as every page's gray notice.
        child: EmptyState(
          icon: Icons.music_note,
          title: l10n.homeNothingYetTitle,
          message: showPlayer
              ? l10n.homeNothingYetMessage
              : l10n.homeNothingYetMessageNoPlayer,
          action: ExpressiveButton(
            onPressed: () => ShellNavigationService.requestTab(ShellTab.search),
            icon: const Icon(Icons.search),
            child: Text(l10n.homeFindMusic),
          ),
        ),
      );
    }

    // Everything with something to show is turned off: say so rather than
    // leave a blank page, once the shown shelves have answered.
    Widget? allHidden;
    if (sections.isEmpty && !bare && shownLoads.every(answered)) {
      allHidden = ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: MediaQuery.sizeOf(context).height * (mornye ? 0.5 : 0.3),
        ),
        child: EmptyState(
          icon: Icons.visibility_off_outlined,
          title: l10n.homeAllHiddenTitle,
          message: l10n.homeAllHiddenMessage,
          action: ExpressiveButton(
            onPressed: () =>
                pushPage<void>(context, (_) => const HomeLayoutPage()),
            icon: const Icon(Icons.tune),
            child: Text(l10n.homeEdit),
          ),
        ),
      );
    }

    final notice = mornye && sections.isEmpty ? nothingYet ?? allHidden : null;
    // The refreshed way to Edit Home waits for the Library's shelves;
    // otherwise it shows under the first one and is pushed away as the rest
    // arrive.
    final footerReady =
        !refreshed || shownLoads.difference(_homeNetworkLoads).every(answered);
    final footer = [
      ?nothingYet,
      if (allHidden != null)
        allHidden
      else if (!bare && footerReady) ...[
        SizedBox(
          height: covers
              ? _homeCoversSectionGap
              : refreshed
              ? context.tokens.gapXl
              : 28,
        ),
        const _HomeEditButton(),
      ],
    ];
    // Mornye desktop keeps its tighter spacing. The refreshed Material Home
    // keeps 32 to each heading's text, past its press area.
    final desktopMornye = mornye && isDesktopPlatform;
    final slack = refreshed ? _homePhoneHeadingSlack(context) : 0.0;
    final top = desktopMornye
        ? 2.0
        : covers
        ? _homeCoversTop
        : refreshed
        ? math.max(0.0, 8 - slack)
        : 8.0;
    double gapBefore(HomeSection section) => desktopMornye
        ? 23
        : covers
        ? _homeCoversSectionGap
        : !refreshed
        ? 28
        : _homePhoneHeadless.contains(section)
        ? _homePhoneSectionGap
        : _homePhoneSectionGap - slack;

    final motion = widget.sliverMotion;
    if (motion != null) {
      // Where the player shows a loaded song, the card folds with its gap.
      // Keep its slot in the list even while the card is closed.
      const resume = HomeSection.continueListening;
      final folds = playerShows && layout.shows(resume);
      final first = sections.keys
          .where((id) => !folds || id != resume)
          .firstOrNull;
      final resumeFirst =
          folds &&
          (first == null || order.indexOf(resume) < order.indexOf(first));
      // Mount the first Mornye shelves at full height. Once anything is
      // visible, keep the slots so later arrivals move it smoothly.
      if (sections.isNotEmpty || footer.isNotEmpty) _hasShownContent = true;
      // When switching players, Downloads takes its full space immediately.
      // Its entrance must not push down against the closing card.
      final slots = playerShows
          ? order.where(
              (id) =>
                  id == resume ||
                  id.availableIn(
                    mornye: false,
                    player: showPlayer,
                    desktop: covers,
                  ),
            )
          : mornye && !_hasShownContent
          ? const <HomeSection>[]
          : order;
      // Keep each section's slot while its height animates and its horizontal
      // scroll offset in PageStorage when it leaves the viewport.
      final children = [
        for (final section in slots)
          if (folds && section == resume)
            _HomeFold(
              key: const ValueKey(resume),
              padding: EdgeInsets.only(
                top: resumeFirst ? 0 : gapBefore(resume),
                bottom: resumeFirst && first != null ? gapBefore(first) : 0,
              ),
              child: sections[resume],
            )
          else
            _HomeTabState._resizeSection(
              motion,
              key: PageStorageKey(section),
              sections[section] == null
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: EdgeInsets.only(
                        top: section == first ? 0 : gapBefore(section),
                      ),
                      child: sections[section],
                    ),
            ),
        _HomeTabState._resizeSection(
          motion,
          key: const ValueKey('home-sections-footer'),
          notice ??
              Padding(
                padding: const EdgeInsets.only(bottom: 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: footer,
                ),
              ),
        ),
      ];
      // A computer's scrollbar needs the page's real height, which a lazy
      // list only estimates.
      final list = covers
          ? SliverMainAxisGroup(
              slivers: [
                for (final child in children)
                  SliverToBoxAdapter(key: child.key, child: child),
              ],
            )
          : SliverList.list(addSemanticIndexes: false, children: children);
      return top == 0
          ? list
          : SliverPadding(
              padding: EdgeInsets.only(top: notice == null ? top : 0),
              sliver: list,
            );
    }

    return notice ??
        Padding(
          padding: EdgeInsets.only(top: top, bottom: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (index, MapEntry(key: id, value: section))
                  in sections.entries.indexed) ...[
                if (index > 0) SizedBox(height: gapBefore(id)),
                section,
              ],
              ...footer,
            ],
          ),
        );
  }
}

/// Shelves read from the network, which may take long to answer.
final _homeNetworkLoads = <ProviderListenable<AsyncValue<Object?>>>{
  homeNewReleasesProvider,
  homeRecommendationsProvider,
};

/// Sections that show without any music: with only these, Home still says
/// there is nothing yet.
const _homeStandingSections = {
  HomeSection.downloads,
  HomeSection.shortcuts,
  HomeSection.link,
  // Episodes, books and stations are no songs in the Library.
  HomeSection.spokenContinue,
  HomeSection.newEpisodes,
  HomeSection.stations,
};

/// Material phone sections that start without a heading.
const _homePhoneHeadless = {HomeSection.shortcuts, HomeSection.link};

/// A phone's or computer's Continue listening with its gap ([padding]),
/// folding away when [child] goes null and back when it returns, on Home's
/// resize spring. It fades out in the first half of the fold and in over the
/// last half.
class _HomeFold extends StatefulWidget {
  const _HomeFold({super.key, required this.padding, required this.child});

  final EdgeInsets padding;
  final Widget? child;

  @override
  State<_HomeFold> createState() => _HomeFoldState();
}

class _HomeFoldState extends State<_HomeFold>
    with SingleTickerProviderStateMixin {
  /// Time through the current move, from [_from] open to [_to], so a move
  /// turned back goes on from where it stands.
  late final _time = AnimationController(vsync: this, value: 1);
  Curve _curve = Curves.linear;
  late double _to = widget.child == null ? 0 : 1;
  late double _from = _to;

  /// The section shown, kept while it folds away.
  late Widget? _held = widget.child;

  @override
  void didUpdateWidget(_HomeFold oldWidget) {
    super.didUpdateWidget(oldWidget);
    final open = widget.child != null;
    if (open) _held = widget.child;
    if (open == (_to == 1)) return;
    _from = _open(_time.value);
    _to = open ? 1 : 0;
    final motion = AppMotion.surface(context);
    if (motion.duration == Duration.zero) {
      _from = _to;
      _time.value = 1;
      if (!open) _held = null;
      return;
    }
    _curve = motion.curve;
    _time.value = 0;
    _time.animateTo(1, duration: motion.duration).then((_) {
      if (mounted && widget.child == null) setState(() => _held = null);
    });
  }

  @override
  void dispose() {
    _time.dispose();
    super.dispose();
  }

  double _open(double time) =>
      ui.lerpDouble(_from, _to, _curve.transform(time))!.clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final held = _held;
    if (held == null) return const SizedBox.shrink();
    final open = widget.child != null;
    return IgnorePointer(
      ignoring: !open,
      child: ExcludeSemantics(
        excluding: !open,
        child: AnimatedBuilder(
          animation: _time,
          child: Padding(padding: widget.padding, child: held),
          builder: (context, child) {
            final open = _open(_time.value);
            return ClipRect(
              child: Align(
                alignment: AlignmentDirectional.topStart,
                heightFactor: open,
                child: Opacity(
                  opacity: (open * 2 - 1).clamp(0.0, 1.0),
                  child: child,
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// The way from the end of Home to the page that arranges it.
class _HomeEditButton extends StatelessWidget {
  const _HomeEditButton();

  @override
  Widget build(BuildContext context) => Center(
    child: _homeDesktop(context)
        ? _HomeHeaderChip(
            label: context.l10n.homeEdit,
            icon: Icons.tune,
            onTap: () => pushPage<void>(context, (_) => const HomeLayoutPage()),
          )
        // A neutral capsule on a computer, as beside an album's Play.
        : _homeMornyeDesktop(context)
        ? HeaderFilledButton(
            icon: Icons.tune,
            label: context.l10n.homeEdit,
            tonal: true,
            onPressed: () =>
                pushPage<void>(context, (_) => const HomeLayoutPage()),
          )
        : ExpressiveButton(
            text: true,
            // The refreshed Home ends quietly, in the supporting text's tone.
            style: _homeRefreshed(context)
                ? TextButton.styleFrom(
                    foregroundColor: Theme.of(
                      context,
                    ).colorScheme.onSurfaceVariant,
                  )
                : null,
            onPressed: () =>
                pushPage<void>(context, (_) => const HomeLayoutPage()),
            icon: const Icon(Icons.tune),
            child: Text(context.l10n.homeEdit),
          ),
  );
}

/// Continue listening and Shortcuts on a Material tablet's Home from 840dp:
/// side by side at one height once the pane is wide enough, the player in a
/// tonal card beside the shortcuts as one connected list. A narrower pane
/// sets the quiet card over the pills, and without the player the pills
/// stand alone.
class _HomeWideTop extends StatelessWidget {
  const _HomeWideTop({required this.inset, required this.showContinue});

  final double inset;
  final bool showContinue;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final pills = Semantics(
      container: true,
      explicitChildNodes: true,
      label: l10n.homeShortcuts,
      child: _HomeShortcuts(
        layout: _HomeShortcutsLayout.pills,
        inset: inset,
        pins: false,
      ),
    );
    if (!showContinue) return pills;
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth - 2 * inset < _homeWideColumnsMinWidth) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _HomeSection(
                title: l10n.homeContinueListening,
                inset: inset,
                child: const _HomeContinueListeningCard(),
              ),
              const SizedBox(height: _homePhoneSectionGap),
              pills,
            ],
          );
        }
        // Four shortcut rows of at least 56dp each set the shared height.
        final textScale = MediaQuery.textScalerOf(context).scale(1);
        final height = math.max(
          240.0,
          4 * 56 * textScale + 3 * _homeShortcutListGap,
        );
        return Padding(
          padding: EdgeInsets.symmetric(horizontal: inset),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 3,
                child: _HomeSection(
                  title: l10n.homeContinueListening,
                  inset: 0,
                  child: SizedBox(
                    height: height,
                    child: const _HomeContinueListeningCard(hero: true),
                  ),
                ),
              ),
              const SizedBox(width: 24),
              Expanded(
                flex: 2,
                child: _HomeSection(
                  title: l10n.homeShortcuts,
                  inset: 0,
                  child: SizedBox(
                    height: height,
                    child: const _HomeShortcuts(
                      layout: _HomeShortcutsLayout.list,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _HomeSection extends StatelessWidget {
  const _HomeSection({
    required this.title,
    required this.inset,
    required this.child,
    this.shelf = false,
    this.onShowAll,
  });

  final String title;
  final double inset;
  final Widget child;

  /// Shelves scroll edge to edge and pad their own items.
  final bool shelf;

  /// Makes the title a navigation action, marked with a chevron.
  final VoidCallback? onShowAll;

  @override
  Widget build(BuildContext context) {
    if (_homeRefreshed(context)) return _phone(context);
    final colorScheme = Theme.of(context).colorScheme;
    final heading = Text(
      title,
      style: Theme.of(context).textTheme.titleMedium?.copyWith(
        color: colorScheme.onSurface,
        fontSize: _homeCompactText(context) ? 15 : null,
        fontWeight: FontWeight.w600,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(inset + 8, 0, inset + 8, 12),
          child: Semantics(
            header: true,
            child: onShowAll == null
                ? heading
                : Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TvTapTarget(
                      behavior: HitTestBehavior.opaque,
                      onTap: onShowAll,
                      child: MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(child: heading),
                            // On a computer the chevron spans the cap height.
                            SizedBox(width: _homeCompactText(context) ? 1 : 4),
                            AppIcon.adaptive(
                              Icons.chevron_right,
                              size: _homeCompactText(context) ? 16 : 15,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
          ),
        ),
        if (shelf)
          child
        else
          Padding(
            padding: EdgeInsets.symmetric(
              // A Mornye phone's cards start under the heading.
              horizontal: context.isMornye && !isDesktopPlatform
                  ? inset + 8
                  : inset,
            ),
            child: child,
          ),
      ],
    );
  }

  /// A refreshed Material heading: the section title in the heading style
  /// on the page title's edge, 48dp tall. One that opens a page ends with a
  /// chevron and is pressed as a whole, its ink a pill around both that
  /// gives under a press.
  Widget _phone(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = context.tokens;
    final slack = _homePhoneHeadingSlack(context);
    // The ink reaches a gap past the text on both sides.
    final pad = tokens.gapSm;
    final text = Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(
        context,
      ).textTheme.titleLarge?.copyWith(color: colorScheme.onSurface),
    );
    final onShowAll = this.onShowAll;
    final Widget heading;
    if (onShowAll == null) {
      heading = Padding(
        padding: EdgeInsetsDirectional.only(start: pad),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: tokens.minTouchTarget),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: text,
          ),
        ),
      );
    } else {
      heading = Align(
        alignment: AlignmentDirectional.centerStart,
        child: ExpressivePressable.builder(
          builder: (context, pressed) => InkWell(
            onTap: onShowAll,
            onHighlightChanged: pressed,
            customBorder: const StadiumBorder(),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: tokens.minTouchTarget),
              child: Padding(
                padding: EdgeInsetsDirectional.only(start: pad, end: pad / 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(child: text),
                    AppIcon(
                      Icons.chevron_right,
                      size: 24,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            inset,
            0,
            inset,
            math.max(0, _homePhoneHeadingGap - slack),
          ),
          child: Semantics(header: true, child: heading),
        ),
        if (shelf)
          child
        else
          Padding(
            padding: EdgeInsets.symmetric(horizontal: inset),
            child: child,
          ),
      ],
    );
  }
}

/// The active track or the last dismissed session, with its saved progress.
class _HomeContinueListeningCard extends ConsumerStatefulWidget {
  const _HomeContinueListeningCard({this.hero = false});

  /// The tablet's card beside Shortcuts: the cover fills its height, the
  /// title sits above, and the progress and play button run along the
  /// bottom.
  final bool hero;

  @override
  ConsumerState<_HomeContinueListeningCard> createState() =>
      _HomeContinueListeningCardState();
}

class _HomeContinueListeningCardState
    extends ConsumerState<_HomeContinueListeningCard>
    with AutomaticKeepAliveClientMixin<_HomeContinueListeningCard> {
  static const _coverSize = 96.0;
  static const _phoneCoverSize = 64.0;

  /// The smallest a phone card's cover gets on a narrow page.
  static const _phoneCoverMinSize = 48.0;

  /// The room a phone card's title keeps at the default text size.
  static const _phoneTextMinWidth = 112.0;
  bool _resuming = false;

  // Scrolling the card away must not drop a pending resume's player or
  // feedback. The list can discard it again as soon as the request ends.
  @override
  bool get wantKeepAlive => _resuming;

  void _setResuming(bool resuming) {
    setState(() => _resuming = resuming);
    updateKeepAlive();
  }

  /// The phone card's cover, which Play hands down to the mini player.
  final _phoneCoverKey = GlobalKey();
  MiniPlayerHandoff? _handoff;

  /// A phone's or computer's card as last shown, and as it stays while Home
  /// folds it away.
  Widget Function({required bool carried})? _shown;
  Widget? _leaving;

  void _openPlayer() {
    if (isDesktopPlatform) {
      openDesktopNowPlaying();
    } else {
      Navigator.of(
        context,
        rootNavigator: true,
      ).push(NowPlayingRoute(child: const NowPlayingScreen()));
    }
  }

  Future<void> _resume({
    bool openPlayer = false,
    MiniPlayerHandoff? handoff,
  }) async {
    if (_resuming) return;
    _setResuming(true);
    var resumed = false;
    try {
      resumed = await ref
          .read(musicPlayerControllerProvider)
          .resumeSavedSession();
      if (!mounted) return;
      ref.invalidate(playbackResumeProvider);
      if (resumed) {
        if (openPlayer) _openPlayer();
        return;
      }
      // A paired device or a newer song also refuses; only a session whose
      // songs are all gone is cleared.
      if (ref.read(activeRemotePlaybackProvider) != null ||
          ref.read(currentMediaItemProvider).value != null ||
          ref.read(settingsProvider).playerMode != 'internal') {
        return;
      }
      final bool cleared;
      try {
        cleared = await ref.read(playbackResumeProvider.future) == null;
      } catch (_) {
        return;
      }
      if (cleared && mounted) {
        showAppSnackBar(
          context,
          content: Text(context.l10n.homeContinueListeningGone),
        );
      }
    } finally {
      handoff?.settle(started: resumed);
      if (mounted) _setResuming(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final playing = ref.watch(currentMediaItemProvider).value;
    // A phone's or computer's card offers only a saved session. Once anything
    // loads, Home folds it away showing what it showed, less a cover a
    // phone carried down.
    final covers = _homeDesktop(context);
    final phone = _homeMaterialPhone(context) && !widget.hero;
    if ((phone || covers) && playing != null) {
      return _leaving ??=
          _shown?.call(carried: _handoff?.underway ?? false) ??
          const SizedBox.shrink();
    }
    _leaving = null;
    final current = mediaKindOf(playing).isSong ? playing : null;
    final resume = ref.watch(playbackResumeProvider).value;
    final mediaItem = current ?? resume?.media.toMediaItem();
    if (mediaItem == null) return const SizedBox.shrink();

    final isPlaying = current != null && ref.watch(playbackPlayingProvider);
    final isLoading =
        _resuming || (current != null && ref.watch(playbackLoadingProvider));
    final controller = ref.read(musicPlayerControllerProvider);
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final artist = mediaItem.artist ?? '';
    final album = mediaItem.album ?? '';
    final hero = widget.hero;
    final devicePixelRatio = MediaQuery.devicePixelRatioOf(context);
    // Mornye uses a neutral surface for the resume card; the tablet's hero
    // takes the secondary tone.
    final neutral = context.isMornye;
    final container = neutral
        ? colorScheme.surfaceContainerHigh
        : hero
        ? colorScheme.secondaryContainer
        : colorScheme.primaryContainer;
    final onContainer = neutral
        ? colorScheme.onSurface
        : hero
        ? colorScheme.onSecondaryContainer
        : colorScheme.onPrimaryContainer;
    final dimmed = neutral
        ? colorScheme.onSurfaceVariant
        : onContainer.withValues(alpha: 0.8);
    final playColor = colorScheme.primary;
    final onPlayColor = colorScheme.onPrimary;

    Widget artwork(double extent) => PlayerArtwork(
      // A network cover not stored yet shows once fetched.
      artUri:
          mediaItem.artUri?.toString() ??
          mediaItem.extras?['artworkRef']?.toString(),
      colorScheme: colorScheme,
      cacheWidth: (extent * devicePixelRatio).round(),
      iconSize: 32,
    );

    final title = Text(
      mediaItem.title,
      maxLines: hero ? 2 : 1,
      overflow: TextOverflow.ellipsis,
      style: (hero ? textTheme.headlineSmall : textTheme.titleLarge)?.copyWith(
        color: onContainer,
      ),
    );
    final artistLine = Text(
      artist,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: (hero ? textTheme.titleMedium : textTheme.bodyMedium)?.copyWith(
        color: dimmed,
      ),
    );
    final progress = _HomeContinueListeningProgress(
      duration: mediaItem.duration ?? Duration.zero,
      savedPosition: current == null ? resume?.position : null,
      onContainer: hero ? onContainer : null,
    );
    final playButton = Tooltip(
      message: isPlaying ? context.l10n.actionPause : context.l10n.tooltipPlay,
      child: Semantics(
        button: true,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: isLoading
                ? null
                : current == null
                ? _resume
                : () => controller.togglePlayPause(isPlaying),
            // Round like the mini player's play button, so the same action
            // keeps the same shape across screens.
            child: Ink(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: playColor,
                shape: BoxShape.circle,
              ),
              child: Center(
                child: isLoading
                    ? AppLoadingIndicator(size: 24, color: onPlayColor)
                    // Play and pause swap as the mini player's do.
                    : GlyphSwap(
                        value: isPlaying,
                        child: Icon(
                          isPlaying ? Icons.pause : Icons.play_arrow,
                          size: 28,
                          color: onPlayColor,
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );

    if (_homeMornyeDesktop(context)) {
      // No card on a computer: the cover and text sit on the page, with the
      // album page's Play capsule as the one action.
      const coverSize = 120.0;
      final VoidCallback? open = isLoading
          ? null
          : current == null
          ? () => _resume(openPlayer: true)
          : _openPlayer;
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: Padding(
          padding: const EdgeInsetsDirectional.only(start: 8),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: _homeDesktopRowsMaxWidth,
            ),
            child: Row(
              children: [
                _HomeDesktopPress(
                  onTap: open,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox.square(
                      dimension: coverSize,
                      child: artwork(coverSize),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _HomeDesktopPress(
                        onTap: open,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              mediaItem.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.bodyMedium?.copyWith(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 0,
                                color: colorScheme.onSurface,
                              ),
                            ),
                            if (artist.isNotEmpty || album.isNotEmpty)
                              Text(
                                [
                                  artist,
                                  if (album != mediaItem.title) album,
                                ].where((part) => part.isNotEmpty).join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.bodySmall?.copyWith(
                                  fontSize: 13,
                                  letterSpacing: 0,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(width: 200, child: progress),
                      const SizedBox(height: 16),
                      HeaderFilledButton(
                        icon: isPlaying ? Icons.pause : Icons.play_arrow,
                        label: isPlaying
                            ? context.l10n.actionPause
                            : context.l10n.tooltipPlay,
                        onPressed: isLoading
                            ? null
                            : current == null
                            ? _resume
                            : () => controller.togglePlayPause(isPlaying),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (covers) {
      final length = mediaItem.duration ?? Duration.zero;
      final position = resume?.position ?? Duration.zero;
      Widget card({bool carried = false}) => _HomeResumeCard(
        title: mediaItem.title,
        artist: artist,
        artwork: artwork,
        progress: progress,
        time: length > Duration.zero
            ? '${formatClock(position.inSeconds)} / '
                  '${formatClock(length.inSeconds)}'
            : '',
        loading: isLoading,
        onPlay: isLoading ? null : _resume,
        onOpen: isLoading ? null : () => _resume(openPlayer: true),
      );
      _shown = card;
      return card();
    }

    // A tablet's quiet card keeps a loaded song, so only a phone's is held
    // to fold away.
    if (_homeRefreshed(context) && !hero) {
      Widget card({required bool carried}) => _phoneCard(
        context,
        title: mediaItem.title,
        artist: artist,
        artwork: artwork,
        carried: carried,
        progress: progress,
        isPlaying: isPlaying,
        isLoading: isLoading,
        onPlay: isLoading
            ? null
            : current == null
            // The cover follows the song down into the mini player.
            ? () => _resume(
                handoff: _handoff = MiniPlayerHandoff.begin(
                  context,
                  source: _phoneCoverKey,
                  radius: _homePhoneTileRadius,
                  cover: artwork(_phoneCoverSize),
                ),
              )
            : () => controller.togglePlayPause(isPlaying),
        onOpen: isLoading
            ? null
            : current == null
            ? () => _resume(openPlayer: true)
            : _openPlayer,
      );
      if (phone) _shown = card;
      return card(carried: false);
    }

    final Widget content;
    if (hero) {
      content = Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(_homePhoneTileRadius),
                child: LayoutBuilder(
                  builder: (context, constraints) =>
                      artwork(constraints.maxHeight),
                ),
              ),
            ),
            const SizedBox(width: 24),
            Expanded(
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(0, 8, 4, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    title,
                    if (artist.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      artistLine,
                    ],
                    if (album.isNotEmpty && album != mediaItem.title)
                      Text(
                        album,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodyMedium?.copyWith(color: dimmed),
                      ),
                    const Spacer(),
                    Row(
                      children: [
                        Expanded(child: progress),
                        const SizedBox(width: 16),
                        playButton,
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    } else {
      content = Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(12, 12, 16, 12),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: SizedBox.square(
                dimension: _coverSize,
                child: artwork(_coverSize),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  title,
                  if (artist.isNotEmpty) artistLine,
                  const SizedBox(height: 12),
                  progress,
                ],
              ),
            ),
            const SizedBox(width: 12),
            playButton,
          ],
        ),
      );
    }

    return Material(
      color: container,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(hero ? _homePhoneCardRadius : 28),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: isLoading
            ? null
            : current == null
            ? () => _resume(openPlayer: true)
            : _openPlayer,
        child: content,
      ),
    );
  }

  /// One quiet card on a Material phone: the cover, title and artist over a
  /// thin progress line, and the screen's one filled Play.
  Widget _phoneCard(
    BuildContext context, {
    required String title,
    required String artist,
    required Widget Function(double extent) artwork,
    required Widget progress,
    required bool isPlaying,
    required bool isLoading,
    required VoidCallback? onPlay,
    required VoidCallback? onOpen,
    bool carried = false,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final tokens = context.tokens;
    final playSize = tokens.minTouchTarget;
    // A narrow card shrinks the cover before the title loses its room.
    double coverSizeFor(double width) =>
        (width -
                2 * tokens.gapLg -
                playSize -
                MediaQuery.textScalerOf(context).scale(_phoneTextMinWidth))
            .clamp(_phoneCoverMinSize, _phoneCoverSize)
            .toDouble();
    final play = PhonePressGive(
      enabled: onPlay != null,
      child: Tooltip(
        message: isPlaying
            ? context.l10n.actionPause
            : context.l10n.tooltipPlay,
        child: Semantics(
          button: true,
          child: Material(
            color: colorScheme.primary,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onPlay,
              child: SizedBox.square(
                dimension: playSize,
                child: Center(
                  child: isLoading
                      ? AppLoadingIndicator(
                          size: 20,
                          color: colorScheme.onPrimary,
                        )
                      : GlyphSwap(
                          value: isPlaying,
                          child: Icon(
                            isPlaying ? Icons.pause : Icons.play_arrow,
                            size: 24,
                            color: colorScheme.onPrimary,
                          ),
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    // The card gives under the finger as Home's shelves do; its Play gives
    // on its own.
    return PhonePressable(
      builder: (context, onPress) => Material(
        color: colorScheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(_homePhoneCardRadius),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onOpen,
          onHighlightChanged: onPress,
          child: Padding(
            padding: EdgeInsets.all(tokens.gapMd),
            child: LayoutBuilder(
              builder: (context, row) {
                final coverSize = coverSizeFor(row.maxWidth);
                return Row(
                  children: [
                    // A cover carried down leaves its place empty.
                    if (carried)
                      SizedBox.square(dimension: coverSize)
                    else
                      ClipRRect(
                        key: _phoneCoverKey,
                        borderRadius: BorderRadius.circular(
                          _homePhoneTileRadius,
                        ),
                        child: SizedBox.square(
                          dimension: coverSize,
                          child: artwork(coverSize),
                        ),
                      ),
                    SizedBox(width: tokens.gapLg),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.titleMedium?.copyWith(
                              color: colorScheme.onSurface,
                            ),
                          ),
                          if (artist.isNotEmpty)
                            Text(
                              artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.bodyMedium?.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          SizedBox(height: tokens.gapSm),
                          progress,
                        ],
                      ),
                    ),
                    SizedBox(width: tokens.gapLg),
                    play,
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Follows position ticks on its own so the card above does not rebuild on
/// every one.
class _HomeContinueListeningProgress extends ConsumerWidget {
  const _HomeContinueListeningProgress({
    required this.duration,
    this.savedPosition,
    this.onContainer,
  });

  final Duration duration;
  final Duration? savedPosition;

  /// The text color of the tonal card the bar sits on, which tints its
  /// track; null for the quiet card's thin line.
  final Color? onContainer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final neutral = context.isMornye;
    final durationMs = duration.inMilliseconds;
    final visible = TickerMode.valuesOf(context).enabled;
    final Duration position =
        savedPosition ??
        (visible
            ? ref.watch(playbackPositionProvider)
            : ref.read(playbackPositionProvider));
    final positionMs = position.inMilliseconds;
    final progress = durationMs > 0
        ? (positionMs / durationMs).clamp(0.0, 1.0)
        : 0.0;
    if (_homeMornyeDesktop(context)) {
      return RepaintBoundary(
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: _HomeDesktopProgress(value: progress),
        ),
      );
    }
    final onContainer = this.onContainer;
    if (_homeRefreshed(context) && onContainer == null) {
      return RepaintBoundary(
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: AppProgressIndicator.linear(
            value: progress,
            minHeight: 3,
            wavy: false,
            borderRadius: BorderRadius.circular(1.5),
            color: colorScheme.primary,
            trackColor: colorScheme.onSurface.withValues(alpha: 0.12),
          ),
        ),
      );
    }
    // Repaints on every position tick without repainting the sections.
    return RepaintBoundary(
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: AppProgressIndicator.linear(
            value: progress,
            minHeight: 4,
            wavy: false,
            color: neutral ? colorScheme.onSurface : colorScheme.primary,
            trackColor:
                (neutral
                        ? colorScheme.onSurface
                        : onContainer ?? colorScheme.onPrimaryContainer)
                    .withValues(alpha: 0.16),
          ),
        ),
      ),
    );
  }
}

/// A horizontal row of cover tiles that scrolls past the page margin.
class _HomeShelf extends StatelessWidget {
  const _HomeShelf({
    required this.inset,
    required this.itemCount,
    required this.itemBuilder,
    this.coverSize,
    this.wrap = false,
  });

  final double inset;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  /// Null for the platform's shelf cover size.
  final double? coverSize;

  /// Sets every tile in rows on a Mornye computer, as a page that shows a
  /// shelf in full.
  final bool wrap;

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    final coverSize = this.coverSize ?? _homeShelfCoverSizeOf(context);
    if (wrap && _homeCompactText(context)) {
      return _HomeShelfRows(
        inset: inset,
        gap: _homeMornyeDesktopShelfGap,
        children: [for (var i = 0; i < itemCount; i++) itemBuilder(context, i)],
      );
    }
    return SizedBox(
      height: coverSize + 52 * textScale,
      child: DesktopScrollArrows(
        builder: (context, controller) => ListView.separated(
          controller: controller,
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: inset),
          itemCount: itemCount,
          separatorBuilder: (_, _) => SizedBox(
            width: !context.isMornye
                ? 12
                : isDesktopPlatform
                ? _homeMornyeDesktopShelfGap
                : _homeMornyeShelfGap,
          ),
          itemBuilder: itemBuilder,
        ),
      ),
    );
  }
}

/// A shelf's tiles in rows that fill the page's width, [gap] apart both
/// ways, as the reference app's grid pages set covers.
class _HomeShelfRows extends StatelessWidget {
  const _HomeShelfRows({
    required this.inset,
    required this.gap,
    required this.children,
  });

  final double inset;
  final double gap;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(horizontal: inset),
    child: Wrap(spacing: gap, runSpacing: gap, children: children),
  );
}

/// Hands [builder] the shelf cover size, fitting about six covers across a
/// Mornye desktop pane.
class _HomeShelfSize extends StatelessWidget {
  const _HomeShelfSize({required this.inset, required this.builder});

  final double inset;
  final Widget Function(BuildContext context, double coverSize) builder;

  @override
  Widget build(BuildContext context) {
    if (!context.isMornye) {
      return builder(context, _homeShelfCoverSizeOf(context));
    }
    if (!isDesktopPlatform) return builder(context, 160);
    return builder(context, _homeMornyeDesktopCoverSize);
  }
}

class _HomeShelfTile extends StatelessWidget {
  const _HomeShelfTile({
    required this.cover,
    required this.title,
    required this.subtitle,
    required this.semanticLabel,
    required this.onTap,
    this.onLongPress,
    this.coverAction,
    this.size,
    this.explicit = false,
  });

  final Widget cover;
  final String title;
  final String subtitle;
  final String semanticLabel;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// Ends the title with the explicit mark on a Mornye computer, as the
  /// reference app marks its shelves.
  final bool explicit;

  /// A button in the cover's bottom start corner, its own target beside
  /// the tile's.
  final Widget? coverAction;

  /// Null for the platform's shelf cover size.
  final double? size;

  @override
  Widget build(BuildContext context) {
    if (!_homeRefreshed(context)) return _tile(context);
    // A refreshed tile gives under a press, its cover button with it.
    return ExpressivePressable.builder(
      builder: (context, onHighlightChanged) =>
          _tile(context, onHighlightChanged: onHighlightChanged),
    );
  }

  Widget _tile(BuildContext context, {ValueChanged<bool>? onHighlightChanged}) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final size = this.size ?? _homeShelfCoverSizeOf(context);
    final radius = _homeShelfRadiusOf(context);
    // Mornye captions a cover in small regular type on every device; only
    // its desktop also sets the shelf's heading smaller. The refreshed
    // Material Home names it in the card label style.
    final compactText = context.isMornye;
    final refreshed = _homeRefreshed(context);
    final marked = explicit && _homeCompactText(context);
    final tile = MornyeZoomSource(
      radius: radius,
      child: Semantics(
        button: true,
        label: marked
            ? '$semanticLabel, ${context.l10n.metadataExplicitValue}'
            : semanticLabel,
        excludeSemantics: true,
        child: ShelfTileInk(
          onTap: onTap,
          onLongPress: onLongPress,
          onHighlightChanged: onHighlightChanged,
          borderRadius: BorderRadius.circular(radius),
          child: SizedBox(
            width: size,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(radius),
                  child: SizedBox.square(dimension: size, child: cover),
                ),
                SizedBox(height: coverCaptionGap(context)),
                ExplicitMarkedTitle(
                  title: title,
                  explicit: marked,
                  style: coverCaptionStyle(
                    context,
                    refreshed
                        ? textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurface,
                            fontWeight: FontWeight.w600,
                          )
                        : textTheme.labelLarge?.copyWith(
                            color: colorScheme.onSurface,
                            fontSize: compactText ? 13 : null,
                            fontWeight: compactText ? FontWeight.w400 : null,
                          ),
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: coverCaptionStyle(
                    context,
                    textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                      fontSize: compactText ? 13 : null,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final coverAction = this.coverAction;
    if (coverAction == null) return tile;
    return Stack(
      children: [
        tile,
        PositionedDirectional(
          start: 0,
          top: 0,
          width: size,
          height: size,
          child: Align(
            alignment: AlignmentDirectional.bottomStart,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: coverAction,
            ),
          ),
        ),
      ],
    );
  }
}

/// Songs outside the Library like the person's own.
class _HomeRecommendationsShelf extends StatelessWidget {
  const _HomeRecommendationsShelf({
    required this.tracks,
    required this.inset,
    this.learns = true,
    this.wrap = false,
  });

  final List<Track> tracks;
  final double inset;

  /// Whether learning logs the songs: only the day's shelf, in Home's order.
  final bool learns;

  /// See [_HomeShelf.wrap].
  final bool wrap;

  @override
  Widget build(BuildContext context) => _HomeShelfSize(
    inset: inset,
    builder: (context, coverSize) => _HomeShelf(
      inset: inset,
      coverSize: coverSize,
      wrap: wrap,
      itemCount: tracks.length,
      itemBuilder: (context, index) => _HomeRecommendationTile(
        track: tracks[index],
        rank: learns ? index : null,
        size: coverSize,
      ),
    ),
  );
}

/// A recommended song. A tap downloads it and a long press opens its
/// actions, as on search results; the button on the cover plays its preview.
/// Learning logs that it showed at [rank] and what the listener did with it;
/// without a rank, nothing.
class _HomeRecommendationTile extends ConsumerStatefulWidget {
  const _HomeRecommendationTile({
    required this.track,
    required this.rank,
    required this.size,
  });

  final Track track;
  final int? rank;
  final double size;

  @override
  ConsumerState<_HomeRecommendationTile> createState() =>
      _HomeRecommendationTileState();
}

class _HomeRecommendationTileState
    extends ConsumerState<_HomeRecommendationTile> {
  SuggestionOutcomes get _outcomes =>
      ref.read(musicPlayerRuntimeProvider).suggestionOutcomes;

  @override
  void initState() {
    super.initState();
    _shown();
  }

  @override
  void didUpdateWidget(_HomeRecommendationTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.track != widget.track || oldWidget.rank != widget.rank) {
      _shown();
    }
  }

  void _shown() {
    final rank = widget.rank;
    if (rank == null) return;
    _outcomes.recommendationShown(
      artist: widget.track.artistName,
      title: widget.track.name,
      rank: rank,
    );
  }

  void _acted(SuggestionAction action) {
    if (widget.rank == null) return;
    _outcomes.recommendationActed(
      artist: widget.track.artistName,
      title: widget.track.name,
      action: action,
    );
  }

  @override
  Widget build(BuildContext context) {
    final track = widget.track, size = widget.size;
    void showOptions({Offset? position, bool held = false}) =>
        TrackCollectionQuickActions.showTrackOptionsSheet(
          context,
          ref,
          track,
          position: position,
          held: held,
          onAction: _acted,
        );
    return DesktopContextMenuRegion(
      onContextMenu: (position) => showOptions(position: position),
      child: _HomeShelfTile(
        size: size,
        title: track.name,
        subtitle: track.artistName,
        explicit: track.isExplicit,
        semanticLabel:
            '${context.l10n.dialogDownload}: '
            '${track.name}, ${track.artistName}',
        cover: PlayerArtwork(
          artUri: track.coverUrl,
          colorScheme: Theme.of(context).colorScheme,
          cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round(),
          iconSize: 32,
        ),
        coverAction: PreviewButton(
          track: track,
          size: 28,
          dense: isDesktopPlatform,
          overArtwork: true,
          onPreview: () => _acted(SuggestionAction.previewed),
        ),
        onTap: () {
          _acted(SuggestionAction.downloaded);
          downloadSingleTrack(context, ref, track);
        },
        onLongPress: () => showOptions(held: true),
      ),
    );
  }
}

class _HomeFavoritePlayButton extends ConsumerWidget {
  const _HomeFavoritePlayButton({required this.entries, required this.index});

  final List<CollectionTrackEntry> entries;
  final int index;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final track = entries[index].track;
    final playback = ref.watch(
      catalogTrackPlaybackUiProvider(catalogTrackKey(track)),
    );
    return TrackGridPlayButton(
      tooltip: playback.isPlaying
          ? context.l10n.actionPause
          : context.l10n.tooltipPlay,
      icon: playback.isPlaying ? Icons.pause : Icons.play_arrow,
      compact: true,
      onPressed: playback.isCurrent
          ? () => ref
                .read(musicPlayerControllerProvider)
                .togglePlayPause(playback.isPlaying)
          : () => _homePlayFavoriteTracks(context, ref, entries, index),
    );
  }
}

class _HomeFavoriteSongsShelf extends ConsumerWidget {
  const _HomeFavoriteSongsShelf({required this.entries, required this.inset});

  final List<CollectionTrackEntry> entries;
  final double inset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _HomeShelfSize(
      inset: inset,
      builder: (context, coverSize) => _HomeShelf(
        inset: inset,
        coverSize: coverSize,
        itemCount: entries.length,
        itemBuilder: (context, index) {
          final track = entries[index].track;
          void showOptions({Offset? position, bool held = false}) =>
              TrackCollectionQuickActions.showTrackOptionsSheet(
                context,
                ref,
                track,
                position: position,
                held: held,
              );
          return DesktopContextMenuRegion(
            onContextMenu: (position) => showOptions(position: position),
            child: Stack(
              children: [
                _HomeShelfTile(
                  size: coverSize,
                  title: track.name,
                  subtitle: track.artistName,
                  explicit: track.explicit == true,
                  semanticLabel: context.l10n.a11yOpenTrackByArtist(
                    track.name,
                    track.artistName,
                  ),
                  cover: _HomeFavoriteTrackArt(track: track, size: coverSize),
                  onTap: () =>
                      _homePlayFavoriteTracks(context, ref, entries, index),
                  onLongPress: () => showOptions(held: true),
                ),
                PositionedDirectional(
                  end: 4,
                  top: 0,
                  width: coverSize,
                  height: coverSize - 4,
                  child: Align(
                    alignment: AlignmentDirectional.bottomEnd,
                    child: _HomeFavoritePlayButton(
                      entries: entries,
                      index: index,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _HomeRecentlyAddedShelf extends ConsumerWidget {
  const _HomeRecentlyAddedShelf({required this.inset});

  final double inset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shelf = ref.watch(homeRecentlyAddedProvider.select((s) => s.value));
    if (shelf == null) return const SizedBox.shrink();
    final (:items, :trackCount) = shelf;
    final colorScheme = Theme.of(context).colorScheme;
    return _HomeShelfSize(
      inset: inset,
      builder: (context, coverSize) {
        final rawCacheWidth =
            (coverSize * MediaQuery.devicePixelRatioOf(context)).round();
        final cacheWidth = ((rawCacheWidth + 63) ~/ 64) * 64;
        return _HomeShelf(
          inset: inset,
          coverSize: coverSize,
          itemCount: items.length + 1,
          itemBuilder: (context, index) {
            if (index == items.length) {
              return _HomeLibraryTile(trackCount: trackCount, size: coverSize);
            }
            final item = items[index];
            return _HomeShelfTile(
              size: coverSize,
              title: item.trackName,
              subtitle: item.artistName,
              explicit: _libraryItemExplicit(item),
              semanticLabel: context.l10n.a11yOpenTrackByArtist(
                item.trackName,
                item.artistName,
              ),
              cover: _homeLibraryCover(
                item,
                colorScheme,
                coverSize,
                cacheWidth,
              ),
              onTap: () => _homePlayLibraryItems(context, ref, items, index),
            );
          },
        );
      },
    );
  }
}

/// Plays [items] from the one at [index], or with an external player opens
/// that song's file in the other app.
Future<void> _homePlayLibraryItems(
  BuildContext context,
  WidgetRef ref,
  List<UnifiedLibraryItem> items,
  int index,
) async {
  final media = <PlayableMedia>[];
  final paths = <String>[];
  var initialIndex = 0;
  for (final (i, item) in items.indexed) {
    final playable = _homePlayableFromLibrary(item);
    if (playable == null || playable.source.trim().isEmpty) continue;
    if (i == index) initialIndex = media.length;
    media.add(playable);
    paths.add(item.filePath);
  }
  if (media.isEmpty) return;
  // A failed request can outlive the shelf that started playback.
  final page = Scaffold.of(context).context;
  try {
    await ref
        .read(playbackProvider.notifier)
        .playMediaQueue(
          media,
          startIndex: initialIndex,
          externalPath: paths[initialIndex],
        );
  } catch (e) {
    if (page.mounted) showCannotOpenFileSnackBar(page, e);
  }
}

/// The favorite artists' latest albums and singles, newest first.
class _HomeNewReleasesShelf extends ConsumerWidget {
  const _HomeNewReleasesShelf({required this.inset});

  final double inset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final releases =
        ref.watch(homeNewReleasesProvider.select((s) => s.value)) ??
        const <WeeklyRelease>[];
    final colorScheme = Theme.of(context).colorScheme;
    return _HomeShelfSize(
      inset: inset,
      builder: (context, coverSize) {
        final rawCacheWidth =
            (coverSize * MediaQuery.devicePixelRatioOf(context)).round();
        final cacheWidth = ((rawCacheWidth + 63) ~/ 64) * 64;
        return _HomeShelf(
          inset: inset,
          coverSize: coverSize,
          itemCount: releases.length,
          itemBuilder: (context, index) {
            final release = releases[index];
            return _HomeShelfTile(
              size: coverSize,
              title: release.name,
              subtitle: release.artist,
              semanticLabel: context.l10n.a11yOpenAlbum(release.name),
              cover: PlayerArtwork(
                artUri: release.coverUrl,
                colorScheme: colorScheme,
                cacheWidth: cacheWidth,
                iconSize: 32,
              ),
              onTap: () => navigateToAlbum(
                context,
                albumName: release.name,
                albumId: release.id,
                artistName: release.artist,
                coverUrl: release.coverUrl,
                previewCacheWidth: cacheWidth,
                extensionId: release.providerId,
              ),
            );
          },
        );
      },
    );
  }
}

/// A Library track's own artwork: a download's embedded cover with its
/// online cover as fallback, or a scanned file's extracted thumbnail.
Widget _homeLibraryCover(
  UnifiedLibraryItem item,
  ColorScheme colorScheme,
  double size,
  int cacheWidth,
) {
  final history = item.historyItem;
  if (history != null) {
    return _DownloadedOrRemoteCover(
      downloadedFilePath: history.filePath,
      imageUrl: history.coverUrl,
      width: size,
      height: size,
      borderRadius: BorderRadius.zero,
      fallbackIcon: Icons.music_note,
      fallbackIconSize: 32,
      colorScheme: colorScheme,
    );
  }
  return PlayerArtwork(
    artUri: item.localCoverPath,
    colorScheme: colorScheme,
    cacheWidth: cacheWidth,
    iconSize: 32,
  );
}

PlayableMedia? _homePlayableFromLibrary(UnifiedLibraryItem item) =>
    switch (item) {
      UnifiedLibraryItem(:final historyItem?) => playableFromHistory(
        historyItem,
      ),
      UnifiedLibraryItem(:final localItem?) => playableFromLocal(localItem),
      _ => null,
    };

/// Ends the Recently added shelf with a way into the whole Library.
class _HomeLibraryTile extends StatelessWidget {
  const _HomeLibraryTile({required this.trackCount, required this.size});

  final int trackCount;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    if (_homeRefreshed(context)) {
      // The shelf's own card: a quiet square with a plain glyph, then the
      // name and count under it.
      final label = context.l10n.navLibrary;
      final count = context.l10n.tracksCount(trackCount);
      return _HomeShelfTile(
        size: size,
        title: label,
        subtitle: count,
        semanticLabel: '$label, $count',
        cover: ColoredBox(
          color: colorScheme.surfaceContainerLow,
          child: Center(
            child: AppIcon(
              Icons.library_music_outlined,
              size: 40,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        onTap: () => ShellNavigationService.requestTab(ShellTab.library),
      );
    }
    return Align(
      alignment: Alignment.topCenter,
      child: SizedBox.square(
        dimension: size,
        child: Material(
          color: colorScheme.surfaceContainerHigh,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(_homeShelfRadiusOf(context)),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => ShellNavigationService.requestTab(ShellTab.library),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _HomeIconBadge(
                    icon: Icons.library_music,
                    color: colorScheme.secondaryContainer,
                    onColor: colorScheme.onSecondaryContainer,
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.l10n.navLibrary,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.labelLarge?.copyWith(
                          color: colorScheme.onSurface,
                        ),
                      ),
                      Text(
                        context.l10n.tracksCount(trackCount),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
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

class _HomeOnRepeatShelf extends ConsumerWidget {
  const _HomeOnRepeatShelf({required this.tracks, required this.inset});

  final List<HomeRepeatTrack> tracks;
  final double inset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    return _HomeShelfSize(
      inset: inset,
      builder: (context, coverSize) {
        final rawCacheWidth =
            (coverSize * MediaQuery.devicePixelRatioOf(context)).round();
        final cacheWidth = ((rawCacheWidth + 63) ~/ 64) * 64;
        return _HomeShelf(
          inset: inset,
          coverSize: coverSize,
          itemCount: tracks.length,
          itemBuilder: (context, index) {
            final (:track, :item) = tracks[index];
            return _HomeShelfTile(
              size: coverSize,
              title: track.title,
              subtitle: track.artist,
              explicit: _libraryItemExplicit(item),
              semanticLabel: context.l10n.a11yOpenTrackByArtist(
                track.title,
                track.artist,
              ),
              cover: item != null
                  ? _homeLibraryCover(item, colorScheme, coverSize, cacheWidth)
                  : PlayerArtwork(
                      artUri: track.artwork,
                      colorScheme: colorScheme,
                      cacheWidth: cacheWidth,
                      iconSize: 32,
                    ),
              onTap: () => _homePlayRepeatTracks(ref, tracks, index),
            );
          },
        );
      },
    );
  }
}

/// Recently played tracks displayed as large covers named by album.
/// Choosing one plays from that song.
class _HomeRecentlyPlayedShelf extends ConsumerWidget {
  const _HomeRecentlyPlayedShelf({required this.tracks, required this.inset});

  final List<HomeRepeatTrack> tracks;
  final double inset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    return _HomeShelfSize(
      inset: inset,
      builder: (context, coverSize) {
        final rawCacheWidth =
            (coverSize * MediaQuery.devicePixelRatioOf(context)).round();
        final cacheWidth = ((rawCacheWidth + 63) ~/ 64) * 64;
        return _HomeShelf(
          inset: inset,
          coverSize: coverSize,
          itemCount: tracks.length,
          itemBuilder: (context, index) {
            final (:track, :item) = tracks[index];
            final title = track.album.isEmpty ? track.title : track.album;
            return _HomeShelfTile(
              size: coverSize,
              title: title,
              subtitle: track.artist,
              semanticLabel: context.l10n.a11yOpenTrackByArtist(
                title,
                track.artist,
              ),
              cover: item != null
                  ? _homeLibraryCover(item, colorScheme, coverSize, cacheWidth)
                  : PlayerArtwork(
                      artUri: track.artwork,
                      colorScheme: colorScheme,
                      cacheWidth: cacheWidth,
                      iconSize: 32,
                    ),
              onTap: () => _homePlayRepeatTracks(ref, tracks, index),
            );
          },
        );
      },
    );
  }
}

/// Library albums as covers named by album. Choosing one opens the album.
class _HomeLibraryAlbumsShelf extends StatelessWidget {
  const _HomeLibraryAlbumsShelf({required this.albums, required this.inset});

  final List<LibraryBrowseEntry> albums;
  final double inset;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return _HomeShelfSize(
      inset: inset,
      builder: (context, coverSize) {
        final rawCacheWidth =
            (coverSize * MediaQuery.devicePixelRatioOf(context)).round();
        final cacheWidth = ((rawCacheWidth + 63) ~/ 64) * 64;
        return _HomeShelf(
          inset: inset,
          coverSize: coverSize,
          itemCount: albums.length,
          itemBuilder: (context, index) {
            final album = albums[index];
            return _HomeShelfTile(
              size: coverSize,
              title: album.name,
              subtitle: album.artist,
              semanticLabel: context.l10n.a11yOpenAlbum(album.name),
              cover: album.source == 'local'
                  ? LocalLibraryArtworkBuilder(
                      coverPath: album.cover,
                      filePath: album.samplePath,
                      builder: (context, cover) => PlayerArtwork(
                        artUri: cover,
                        colorScheme: colorScheme,
                        cacheWidth: cacheWidth,
                        iconSize: 32,
                      ),
                    )
                  : _DownloadedOrRemoteCover(
                      downloadedFilePath: album.samplePath,
                      imageUrl: album.cover,
                      width: coverSize,
                      height: coverSize,
                      borderRadius: BorderRadius.zero,
                      fallbackIcon: Icons.album_outlined,
                      fallbackIconSize: 32,
                      colorScheme: colorScheme,
                    ),
              onTap: () => _openHomeLibraryAlbum(context, album),
            );
          },
        );
      },
    );
  }
}

void _openHomeLibraryAlbum(BuildContext context, LibraryBrowseEntry album) {
  openLibraryAlbum(context, album);
}

/// A Library album's cover for a card that draws it itself: a scanned
/// album's stored picture, or a download's embedded cover with its online
/// cover as fallback.
class _LibraryAlbumArt extends StatelessWidget {
  const _LibraryAlbumArt({required this.album, required this.builder});

  final LibraryBrowseEntry album;
  final Widget Function(BuildContext context, String? artUri) builder;

  @override
  Widget build(BuildContext context) => album.source == 'local'
      ? LocalLibraryArtworkBuilder(
          coverPath: album.cover,
          filePath: album.samplePath,
          builder: builder,
        )
      : _DownloadedCoverSource(
          downloadedFilePath: album.samplePath,
          remoteUrl: album.cover,
          builder: (context, embedded) =>
              builder(context, embedded ?? album.cover),
        );
}

void _homePlayRepeatTracks(
  WidgetRef ref,
  List<HomeRepeatTrack> tracks,
  int index,
) => ref.read(musicPlayerControllerProvider).playAll([
  for (final (:track, :item) in tracks)
    (item == null ? null : _homePlayableFromLibrary(item)) ??
        PlayableMedia(
          id: track.key,
          source: track.key,
          title: track.title,
          artist: track.artist,
          album: track.album,
          artUri: track.artwork,
        ),
], initialIndex: index);

/// The day's mixes of the Library's own songs, larger than the other
/// shelves' covers so the four-album collages stay legible.
class _HomeMixesShelf extends StatelessWidget {
  const _HomeMixesShelf({required this.mixes, required this.inset});

  final List<LibraryMixView> mixes;
  final double inset;

  @override
  Widget build(BuildContext context) {
    // A Mornye computer's shelves are as large as the reference app's.
    final coverSize = _homeCompactText(context)
        ? _homeMornyeDesktopCoverSize
        : _homeMixCoverSizeOf(context);
    return _HomeShelf(
      inset: inset,
      coverSize: coverSize,
      itemCount: mixes.length,
      itemBuilder: (context, index) {
        final view = mixes[index];
        final title = libraryMixTitle(context.l10n, view.mix);
        final subtitle = libraryMixSubtitle(context.l10n, view.mix);
        return _HomeShelfTile(
          size: coverSize,
          title: title,
          subtitle: subtitle,
          semanticLabel: subtitle.isEmpty ? title : '$title, $subtitle',
          cover: view.mix.kind == LibraryMixKind.artistRadio
              ? LibraryRadioCover(
                  artists: view.mix.artists,
                  items: view.items,
                  size: coverSize,
                )
              : LibraryMixCover(items: view.items, size: coverSize),
          onTap: () =>
              pushCardPage<void>(context, (_) => LibraryMixScreen(view: view)),
        );
      },
    );
  }
}

/// The most Library albums and new releases Mornye's Top Picks offer.
const _homeTopPickLibraryAlbums = 3;
const _homeTopPickReleases = 2;

/// The items of [lists] by turns, one of each list a round, until all are
/// taken. A shelf built so shows every kind of card early.
@visibleForTesting
List<T> homeTakeByTurns<T>(List<List<T>> lists) {
  final longest = lists.fold(
    0,
    (length, list) => math.max(length, list.length),
  );
  return [
    for (var index = 0; index < longest; index++)
      for (final list in lists)
        if (index < list.length) list[index],
  ];
}

/// One card of Top Picks.
sealed class _TopPick {
  const _TopPick();
}

final class _MixPick extends _TopPick {
  const _MixPick(this.view);

  final LibraryMixView view;
}

final class _PlaylistPick extends _TopPick {
  const _PlaylistPick(this.item);

  final ExploreItem item;
}

/// An album of the Library, offered again.
final class _LibraryAlbumPick extends _TopPick {
  const _LibraryAlbumPick(this.album);

  final LibraryBrowseEntry album;
}

/// A new album by a favorite artist.
final class _ReleasePick extends _TopPick {
  const _ReleasePick(this.release);

  final WeeklyRelease release;
}

/// An album of the extension's feed.
final class _FeedAlbumPick extends _TopPick {
  const _FeedAlbumPick(this.item);

  final ExploreItem item;
}

/// The feed's albums and playlists in its order. A new album of [releases]
/// the feed has too is offered once, as a release.
List<_TopPick> _homeFeedPicks(
  List<ExploreItem> feed,
  List<WeeklyRelease> releases, {
  bool albums = true,
  bool playlists = true,
}) => [
  for (final item in feed)
    if (item.type != 'album') ...[
      if (playlists) _PlaylistPick(item),
    ] else if (albums &&
        !releases.any(
          (release) =>
              release.id == item.id && release.providerId == item.providerId,
        ))
      _FeedAlbumPick(item),
];

/// Home's Top Picks: a mix, then another pick, by turns, the other picks an
/// album and a playlist by turns.
List<_TopPick> _homeTopPicksOrder({
  required List<LibraryMixView> mixes,
  required List<ExploreItem> feed,
  required List<LibraryBrowseEntry> libraryAlbums,
  required List<WeeklyRelease> releases,
}) => homeTakeByTurns<_TopPick>([
  [for (final view in mixes) _MixPick(view)],
  homeTakeByTurns<_TopPick>([
    homeTakeByTurns<_TopPick>([
      [for (final release in releases) _ReleasePick(release)],
      [for (final album in libraryAlbums) _LibraryAlbumPick(album)],
      _homeFeedPicks(feed, releases, playlists: false),
    ]),
    _homeFeedPicks(feed, releases, albums: false),
  ]),
]);

/// Mornye's first shelf: tall cards, a little over three to the pane on
/// desktop and one with its neighbor peeking on phones. Mixes and playlists
/// are banners drawn here, whose color fields move; albums show their cover.
class _HomeTopPicksShelf extends StatefulWidget {
  const _HomeTopPicksShelf({
    required this.picks,
    required this.inset,
    required this.drift,
    this.wrap = false,
  });

  /// The cards in their order.
  final List<_TopPick> picks;
  final double inset;

  /// Whether the banners' color fields move.
  final bool drift;

  /// See [_HomeShelf.wrap].
  final bool wrap;

  @override
  State<_HomeTopPicksShelf> createState() => _HomeTopPicksShelfState();
}

class _HomeTopPicksShelfState extends State<_HomeTopPicksShelf> {
  static const _gap = 16.0;

  /// One loop that every banner's field flows through.
  final _drift = DecorativePhase(const Duration(seconds: 22));
  bool _motion = false;
  bool _onScreen = true;
  bool _bannerInView = false;
  double _shelfOffset = 0;

  // A tab switch or a motion setting only starts or stops the drift; the
  // shelf is made from the widget alone and keeps its cards.
  Widget? _built;
  _HomeTopPicksShelf? _builtFor;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motion =
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    _syncDrift();
  }

  @override
  void didUpdateWidget(_HomeTopPicksShelf oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.drift != widget.drift) _syncDrift();
  }

  /// The fields stand still on another tab, under reduced motion, while the
  /// page has scrolled the shelf away or only album covers are in view.
  void _syncDrift() {
    if (widget.drift && _motion && _onScreen && _bannerInView) {
      _drift.start();
    } else {
      _drift.stop();
    }
  }

  @override
  void reassemble() {
    super.reassemble();
    _builtFor = null;
  }

  @override
  void dispose() {
    _drift.dispose();
    super.dispose();
  }

  /// One card: its art under a round clip, pressed as a whole.
  Widget _card({
    required String label,
    required Widget child,
    required VoidCallback onTap,
  }) {
    return MornyeZoomSource(
      radius: 12,
      child: Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Stack(
            children: [
              child,
              Positioned.fill(
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(onTap: onTap),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Mixes and playlists share the banner, so they read as Mornye's own
  /// whichever service a playlist came from.
  Widget _banner({
    required int seed,
    required String title,
    required String eyebrow,
    required String subtitle,
    required double width,
    required VoidCallback onTap,
  }) => _card(
    label: subtitle.isEmpty ? title : '$title, $subtitle',
    onTap: onTap,
    child: MornyeMixBanner(
      seed: seed,
      title: title,
      eyebrow: eyebrow,
      subtitle: subtitle,
      width: width,
      drift: widget.drift ? _drift : null,
    ),
  );

  Widget _pick(BuildContext context, _TopPick pick, int? seed, double width) {
    final l10n = context.l10n;
    switch (pick) {
      // A station shows its artists instead of its name set large.
      case _MixPick(:final view)
          when view.mix.kind == LibraryMixKind.artistRadio:
        final title = libraryMixTitle(l10n, view.mix);
        final subtitle = libraryMixSubtitle(l10n, view.mix);
        return _card(
          label: '$title, $subtitle',
          onTap: () =>
              pushCardPage<void>(context, (_) => LibraryMixScreen(view: view)),
          child: MornyeRadioPick(
            seed: seed!,
            title: title,
            subtitle: subtitle,
            artists: view.mix.artists,
            items: view.items,
            width: width,
            drift: widget.drift ? _drift : null,
          ),
        );
      case _MixPick(:final view):
        return _banner(
          seed: seed!,
          title: libraryMixTitle(l10n, view.mix),
          eyebrow: l10n.homeMadeForYou,
          subtitle: libraryMixSubtitle(l10n, view.mix),
          width: width,
          onTap: () =>
              pushCardPage<void>(context, (_) => LibraryMixScreen(view: view)),
        );
      case _PlaylistPick(:final item):
        return _banner(
          seed: seed!,
          title: item.name,
          eyebrow: l10n.collectionPlaylist,
          subtitle: item.artists.isNotEmpty
              ? item.artists
              : item.description ?? '',
          width: width,
          onTap: () => pushCardPage<void>(
            context,
            (_) => ExtensionPlaylistScreen(
              extensionId: item.providerId ?? '',
              playlistId: item.id,
              playlistName: item.name,
              coverUrl: item.coverUrl,
            ),
          ),
        );
      case _LibraryAlbumPick(:final album):
        return _card(
          label: l10n.a11yOpenAlbum(album.name),
          onTap: () => _openHomeLibraryAlbum(context, album),
          child: _LibraryAlbumArt(
            album: album,
            builder: (context, artUri) => MornyeAlbumPick(
              artUri: artUri,
              title: album.name,
              eyebrow: l10n.homeFromYourLibrary,
              subtitle: album.artist,
              width: width,
            ),
          ),
        );
      case _ReleasePick(:final release):
        return _card(
          label: l10n.a11yOpenAlbum(release.name),
          onTap: () => navigateToAlbum(
            context,
            albumName: release.name,
            albumId: release.id,
            artistName: release.artist,
            coverUrl: release.coverUrl,
            previewCacheWidth: MornyeAlbumPick.coverCacheWidth(context, width),
            extensionId: release.providerId,
          ),
          child: MornyeAlbumPick(
            artUri: release.coverUrl,
            title: release.name,
            eyebrow: l10n.homeNewRelease,
            subtitle: release.artist,
            width: width,
          ),
        );
      case _FeedAlbumPick(:final item):
        return _card(
          label: l10n.a11yOpenAlbum(item.name),
          onTap: () {
            final previewWidth = MornyeAlbumPick.coverCacheWidth(
              context,
              width,
            );
            pushCardPage<void>(
              context,
              (_) => ExtensionAlbumScreen(
                extensionId: item.providerId ?? '',
                albumId: item.id,
                albumName: item.name,
                coverUrl: item.coverUrl,
                previewCacheWidth: previewWidth,
              ),
            );
          },
          child: MornyeAlbumPick(
            artUri: item.coverUrl,
            title: item.name,
            eyebrow: l10n.recentTypeAlbum,
            subtitle: item.artists,
            width: width,
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final built = _built;
    if (built != null && identical(_builtFor, widget)) return built;
    _builtFor = widget;
    return _built = _build();
  }

  Widget _build() {
    final order = widget.picks;
    // Banners beside each other never share a palette, with or without an
    // album between them.
    final seeds = mornyeBannerSeeds([
      for (final pick in order)
        if (pick case _MixPick(:final view))
          '${view.mix.kind.name}/${view.mix.key}'
        else if (pick case _PlaylistPick(:final item))
          'playlist/${item.providerId}/${item.id}',
    ]);
    var banners = 0;
    final seedOf = [
      for (final pick in order)
        pick is _MixPick || pick is _PlaylistPick ? seeds[banners++] : null,
    ];
    return OnScreenListener(
      onChanged: (onScreen) {
        _onScreen = onScreen;
        _syncDrift();
      },
      child: _shelf(order, seedOf),
    );
  }

  Widget _shelf(List<_TopPick> order, List<int?> seedOf) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final inset = widget.inset;
        final content = constraints.maxWidth - 2 * inset;
        final mornyeDesktop = isDesktopPlatform && context.isMornye;
        // Measured on the reference app: 260pt cards 20pt apart.
        final gap = mornyeDesktop ? 20.0 : _gap;
        final width = mornyeDesktop
            ? math.min(260.0, content)
            : isDesktopPlatform
            ? ((content + _gap) / 4.6 - _gap).clamp(180.0, 320.0)
            // A phone shows one card and a good part of the next.
            : math.min(constraints.maxWidth * 0.61, 280.0);
        if (widget.wrap && mornyeDesktop) {
          // Every card is laid out; the page's own visibility gates the clock.
          final banners = seedOf.any((seed) => seed != null);
          if (_bannerInView != banners) {
            _bannerInView = banners;
            _syncDrift();
          }
          return _HomeShelfRows(
            inset: inset,
            gap: gap,
            children: [
              for (final (index, pick) in order.indexed)
                SizedBox(
                  width: width,
                  child: _pick(context, pick, seedOf[index], width),
                ),
            ],
          );
        }
        // ListView keeps neighboring cards in its cache. Start the clock
        // only when some part of an animated card is actually visible.
        void updateBanners(double offset) {
          _shelfOffset = offset;
          final start = offset - inset;
          final stride = width + gap;
          final first = ((start + gap) / stride).floor().clamp(
            0,
            seedOf.length,
          );
          final end = ((start + constraints.maxWidth) / stride).ceil().clamp(
            first,
            seedOf.length,
          );
          final visible = seedOf
              .getRange(first, end)
              .any((seed) => seed != null);
          if (_bannerInView == visible) return;
          _bannerInView = visible;
          _syncDrift();
        }

        updateBanners(_shelfOffset);
        return SizedBox(
          height: width / MornyeMixBanner.aspectRatio,
          child: NotificationListener<Notification>(
            onNotification: (notification) {
              switch (notification) {
                case ScrollUpdateNotification(depth: 0, :final metrics):
                case ScrollMetricsNotification(depth: 0, :final metrics):
                  updateBanners(metrics.pixels);
              }
              return false;
            },
            child: DesktopScrollArrows(
              builder: (context, controller) => ListView.separated(
                controller: controller,
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(horizontal: inset),
                itemCount: order.length,
                separatorBuilder: (_, _) => SizedBox(width: gap),
                itemBuilder: (context, index) =>
                    _pick(context, order[index], seedOf[index], width),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Mornye's first section: the day's mixes, with albums and the extension's
/// playlists between them.
class _HomeTopPicksSection extends ConsumerWidget {
  const _HomeTopPicksSection({
    required this.inset,
    required this.mixes,
    required this.libraryAlbums,
    required this.showReleases,
  });

  final double inset;

  /// Whether the day's mixes lead the shelf; they need the built-in player.
  final bool mixes;

  /// The Library's albums and the favorite artists' new ones offered today.
  final List<LibraryBrowseEntry> libraryAlbums;
  final bool showReleases;

  static bool hasPicks(WidgetRef ref, {required bool mixes}) =>
      (mixes &&
          ref.watch(
            libraryMixesProvider.select((s) => s.value?.isNotEmpty ?? false),
          )) ||
      ref.watch(
        homeTopPicksProvider.select((s) => s.value?.isNotEmpty ?? false),
      );

  List<WeeklyRelease> _releases(WidgetRef ref) {
    if (!showReleases) return const [];
    final releases = ref.watch(homeNewReleasesProvider.select((s) => s.value));
    return releases?.take(_homeTopPickReleases).toList() ?? const [];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => _HomeSection(
    title: context.l10n.homeTopPicks,
    inset: inset,
    shelf: true,
    onShowAll: () => pushPage<void>(context, (_) => const _HomeTopPicksPage()),
    child: _HomeTopPicksShelf(
      picks: _homeTopPicksOrder(
        mixes: mixes
            ? ref.watch(libraryMixesProvider.select((s) => s.value)) ?? const []
            : const [],
        feed:
            ref.watch(homeTopPicksProvider.select((s) => s.value)) ?? const [],
        libraryAlbums: libraryAlbums,
        releases: _releases(ref),
      ),
      inset: inset + 8,
      // A slow device keeps its frames for scrolling.
      drift: !ref.watch(lowEndDeviceProvider),
    ),
  );
}

enum _HomeShortcutsLayout {
  /// Two columns of tall tiles, on TV.
  grid,

  /// One connected list of quiet rows that fills the height it is given,
  /// beside a tablet's Continue listening card.
  list,

  /// One sideways row of pills, pins after them, on a phone or tablet.
  pills,

  /// Chips beside a computer's greeting; pins keep their own section.
  chips,
}

/// Quick ways into tools and collections that otherwise sit a few screens
/// deep. The user picks them, down to none: a long press or right-click on
/// a tile opens its menu.
class _HomeShortcuts extends ConsumerWidget {
  const _HomeShortcuts({
    this.layout = _HomeShortcutsLayout.grid,
    this.inset,
    this.pins = true,
    this.named = true,
  });

  final _HomeShortcutsLayout layout;

  /// Whether the chips have room for their names.
  final bool named;

  /// The page margin the pills start at; the row scrolls to the screen's
  /// edges.
  final double? inset;

  /// Whether the pills carry the pins; a wide top shows them apart.
  final bool pins;

  /// Whether a shortcut is left, or with [pins] a pin that sits among them.
  static bool hasContent(WidgetRef ref, {required bool pins}) {
    final player = ref.watch(playerUiEnabledProvider);
    final some = ref.watch(
      settingsProvider.select(
        (s) => HomeShortcut.resolve(s.homeShortcuts, player: player).isNotEmpty,
      ),
    );
    return some || (pins && _HomePinsSection.hasContent(ref));
  }

  static List<HomeShortcut> _shown(WidgetRef ref, {required bool player}) =>
      HomeShortcut.resolve(
        ref.watch(settingsProvider.select((s) => s.homeShortcuts)),
        player: player,
      );

  /// The shortcuts' names in their order.
  List<String> names(BuildContext context, WidgetRef ref) => [
    for (final shortcut in _shown(
      ref,
      player: ref.watch(playerUiEnabledProvider),
    ))
      _entry(context, ref, shortcut).label,
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final player = ref.watch(playerUiEnabledProvider);
    final shortcuts = _shown(ref, player: player);

    if (layout == _HomeShortcutsLayout.pills) {
      return _pills(context, ref, shortcuts, player);
    }
    if (layout == _HomeShortcutsLayout.chips) {
      return _chips(context, ref, shortcuts, player);
    }

    // The first shortcut is the one emphasized action; the others share a
    // neutral tile so color marks importance rather than varying per tile.
    // Mornye keeps all shortcut tiles neutral, and the tablet's list sets
    // them alike on the quiet surface.
    final quiet = layout == _HomeShortcutsLayout.list;
    final emphasized = context.isMornye || quiet ? -1 : 0;
    final tiles = [
      for (final (index, shortcut) in shortcuts.indexed)
        if (_entry(context, ref, shortcut) case final entry)
          _HomeShortcutTile(
            label: entry.label,
            icon: entry.icon,
            container: quiet
                ? colorScheme.surfaceContainerLow
                : index == emphasized
                ? colorScheme.primaryContainer
                : colorScheme.surfaceContainerHigh,
            onContainer: index == emphasized
                ? colorScheme.onPrimaryContainer
                : colorScheme.onSurface,
            badge: index == emphasized
                ? colorScheme.primary
                : colorScheme.secondaryContainer,
            onBadge: index == emphasized
                ? colorScheme.onPrimary
                : colorScheme.onSecondaryContainer,
            onTap: entry.onTap,
            onMenu: (position) =>
                _showMenu(context, ref, shortcuts, index, position, player),
            layout: layout,
            position: (index: index, count: shortcuts.length),
          ),
      // Pins follow in the grid; a wide top gives them their own section.
      if (layout == _HomeShortcutsLayout.grid)
        for (final pin in ref.watch(homePinsProvider))
          _HomePinShortcutTile(
            pin: pin,
            layout: layout,
            // The way back to a shortcut once the last one was removed.
            more: () => [?_addAction(context, ref, shortcuts, player)],
          ),
    ];

    switch (layout) {
      case _HomeShortcutsLayout.list:
        // Each row keeps a quarter of the height, so fewer rows end early
        // rather than stretch.
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var slot = 0; slot < HomeShortcut.slotCount; slot++) ...[
              if (slot > 0) const SizedBox(height: _homeShortcutListGap),
              Expanded(
                child: slot < tiles.length
                    ? tiles[slot]
                    : const SizedBox.shrink(),
              ),
            ],
          ],
        );
      case _HomeShortcutsLayout.grid:
      case _HomeShortcutsLayout.pills:
      case _HomeShortcutsLayout.chips:
        break;
    }

    return Column(
      children: [
        for (var row = 0; row < tiles.length; row += 2) ...[
          if (row > 0) const SizedBox(height: 8),
          // A label that wraps keeps its neighbor the same height.
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: tiles[row]),
                const SizedBox(width: 8),
                Expanded(
                  child: row + 1 < tiles.length
                      ? tiles[row + 1]
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  /// The shortcuts as chips in a row; Shuffle acts at once, so it is tonal.
  Widget _chips(
    BuildContext context,
    WidgetRef ref,
    List<HomeShortcut> shortcuts,
    bool player,
  ) => Semantics(
    container: true,
    explicitChildNodes: true,
    label: context.l10n.homeShortcuts,
    child: Row(
      key: const ValueKey('home-shortcut-chips'),
      mainAxisSize: MainAxisSize.min,
      spacing: context.tokens.gapSm,
      children: [
        for (final (index, shortcut) in shortcuts.indexed)
          if (_entry(context, ref, shortcut) case final entry)
            _HomeHeaderChip(
              key: ValueKey(shortcut),
              label: entry.label,
              icon: entry.icon,
              named: named,
              tonal: shortcut == HomeShortcut.shuffle,
              onTap: entry.onTap,
              onMenu: (position) =>
                  _showMenu(context, ref, shortcuts, index, position, player),
            ),
      ],
    ),
  );

  /// The shortcuts, then the pins, as one row of quiet pills that scrolls
  /// sideways from the page margin to the screen's edges.
  Widget _pills(
    BuildContext context,
    WidgetRef ref,
    List<HomeShortcut> shortcuts,
    bool player,
  ) {
    final pills = [
      for (final (index, shortcut) in shortcuts.indexed)
        if (_entry(context, ref, shortcut) case final entry)
          _HomeShortcutPill(
            label: entry.label,
            icon: entry.icon,
            onTap: entry.onTap,
            onMenu: (position) =>
                _showMenu(context, ref, shortcuts, index, position, player),
          ),
      if (pins)
        for (final pin in ref.watch(homePinsProvider))
          _HomePinShortcutTile(
            pin: pin,
            layout: _HomeShortcutsLayout.pills,
            more: () => [?_addAction(context, ref, shortcuts, player)],
          ),
    ];
    final gap = context.tokens.gapSm;
    return SingleChildScrollView(
      key: const ValueKey('home-shortcut-pills'),
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.symmetric(horizontal: inset ?? 0),
      child: Row(
        children: [
          for (final (index, pill) in pills.indexed) ...[
            if (index > 0) SizedBox(width: gap),
            pill,
          ],
        ],
      ),
    );
  }

  ({String label, IconData icon, VoidCallback onTap}) _entry(
    BuildContext context,
    WidgetRef ref,
    HomeShortcut shortcut,
  ) {
    final l10n = context.l10n;
    void open(Widget screen) => pushPage<void>(context, (_) => screen);
    return switch (shortcut) {
      HomeShortcut.shuffle => (
        label: l10n.nowPlayingShuffleLibrary,
        icon: Icons.shuffle,
        onTap: () => _shuffle(context, ref),
      ),
      HomeShortcut.equalizer => (
        label: l10n.equalizerTitle,
        icon: Icons.graphic_eq,
        onTap: () => open(const EqualizerScreen()),
      ),
      HomeShortcut.listeningStats => (
        label: l10n.listeningStats,
        icon: Icons.insights,
        onTap: () => open(const ListeningStatisticsScreen()),
      ),
      HomeShortcut.networkStorage => (
        label: l10n.networkStorage,
        icon: Icons.lan_outlined,
        onTap: () => open(const NetworkStorageScreen()),
      ),
      HomeShortcut.loved => (
        label: l10n.collectionLoved,
        icon: Icons.favorite_border,
        onTap: () => open(
          const LibraryTracksFolderScreen(mode: LibraryTracksFolderMode.loved),
        ),
      ),
      HomeShortcut.wishlist => (
        label: l10n.collectionWishlist,
        icon: Icons.add_circle_outline,
        onTap: () => open(
          const LibraryTracksFolderScreen(
            mode: LibraryTracksFolderMode.wishlist,
          ),
        ),
      ),
      HomeShortcut.favoriteArtists => (
        label: l10n.collectionFavoriteArtists,
        icon: Icons.person_outline,
        onTap: () => open(const FavoriteArtistsScreen()),
      ),
      HomeShortcut.newReleases => (
        label: l10n.weeklyReleases,
        icon: Icons.new_releases_outlined,
        onTap: () => open(const WeeklyReleasesScreen(days: homeReleaseDays)),
      ),
      // Pairing opens the other side's settings: the computer from a
      // phone, the phone from a computer.
      HomeShortcut.link when isDesktopPlatform => (
        label: l10n.linkDesktopSettingsTitle,
        icon: Icons.phone_android,
        onTap: () => open(const LinkDesktopSettingsPage()),
      ),
      HomeShortcut.link => (
        label: l10n.linkSettingsTitle,
        icon: Icons.devices,
        onTap: () => open(const LinkSettingsPage()),
      ),
    };
  }

  void _showMenu(
    BuildContext context,
    WidgetRef ref,
    List<HomeShortcut> shortcuts,
    int slot,
    Offset position,
    bool player,
  ) {
    final l10n = context.l10n;
    // Read up front: the layout can rebuild this widget while the menu or
    // the sheet is open.
    final settings = ref.read(settingsProvider.notifier);
    final defaults = HomeShortcut.resolve(const [], player: player);
    final choices = [
      for (final shortcut in HomeShortcut.available(player: player))
        if (_entry(context, ref, shortcut) case final entry)
          AppChoice(shortcut, entry.icon, entry.label),
    ];
    showContextMenu(
      context,
      position: position,
      title: _entry(context, ref, shortcuts[slot]).label,
      groups: [
        [
          ContextMenuAction(
            icon: Icons.swap_horiz,
            label: l10n.homeShortcutChange,
            onSelected: () {
              if (!context.mounted) return;
              showAppChoiceSheet<HomeShortcut>(
                context: context,
                title: l10n.homeShortcutChange,
                subtitle: l10n.homeShortcutChangeSubtitle,
                selected: shortcuts[slot],
                choices: choices,
                onSelected: (picked) => settings.setHomeShortcuts(
                  HomeShortcut.place(shortcuts, slot, picked),
                ),
              );
            },
          ),
          ?_addAction(context, ref, shortcuts, player),
          ContextMenuAction(
            icon: Icons.remove_circle_outline,
            label: l10n.homeShortcutRemove,
            onSelected: () =>
                settings.setHomeShortcuts([...shortcuts]..removeAt(slot)),
          ),
        ],
        [
          ContextMenuAction(
            icon: Icons.restart_alt,
            label: l10n.homeShortcutsReset,
            onSelected: listEquals(shortcuts, defaults)
                ? null
                : () => settings.setHomeShortcuts(HomeShortcut.defaults),
          ),
        ],
      ],
    );
  }

  /// "Add shortcut", while a slot is empty and a shortcut is left to add.
  ContextMenuAction? _addAction(
    BuildContext context,
    WidgetRef ref,
    List<HomeShortcut> shortcuts,
    bool player,
  ) {
    if (shortcuts.length >= HomeShortcut.slotCount) return null;
    final l10n = context.l10n;
    final settings = ref.read(settingsProvider.notifier);
    final choices = [
      for (final shortcut in HomeShortcut.available(player: player))
        if (!shortcuts.contains(shortcut))
          if (_entry(context, ref, shortcut) case final entry)
            AppChoice<HomeShortcut?>(shortcut, entry.icon, entry.label),
    ];
    if (choices.isEmpty) return null;
    return ContextMenuAction(
      icon: Icons.add,
      label: l10n.homeShortcutAdd,
      onSelected: () {
        if (!context.mounted) return;
        showAppChoiceSheet<HomeShortcut?>(
          context: context,
          title: l10n.homeShortcutAdd,
          selected: null,
          choices: choices,
          onSelected: (picked) {
            if (picked == null) return;
            settings.setHomeShortcuts([...shortcuts, picked]);
          },
        );
      },
    );
  }

  Future<void> _shuffle(BuildContext context, WidgetRef ref) async {
    final page = Scaffold.of(context).context;
    final shuffled = await ref
        .read(musicPlayerControllerProvider)
        .shuffleLibrary();
    if (shuffled || !page.mounted) return;
    ScaffoldMessenger.of(
      page,
    ).showSnackBar(SnackBar(content: Text(page.l10n.nowPlayingLibraryEmpty)));
  }
}

class _HomeShortcutTile extends StatelessWidget {
  const _HomeShortcutTile({
    required this.label,
    required this.icon,
    required this.container,
    required this.onContainer,
    required this.badge,
    required this.onBadge,
    required this.onTap,
    required this.onMenu,
    required this.layout,
    required this.position,
    this.leading,
  });

  final String label;
  final IconData icon;

  /// Stands in for the icon badge: a pin's cover.
  final Widget? leading;
  final Color container;
  final Color onContainer;
  final Color badge;
  final Color onBadge;
  final VoidCallback onTap;

  /// Opens the tile's menu at a global position: where a right-click
  /// landed, or the tile's center for a long press or the menu key.
  final ValueChanged<Offset> onMenu;
  final _HomeShortcutsLayout layout;

  /// Where the tile sits among the shortcuts, for the list's corners.
  final ({int index, int count}) position;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final badgeWidget =
        leading ?? _HomeIconBadge(icon: icon, color: badge, onColor: onBadge);
    final text = Text(
      label,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(
        context,
      ).textTheme.titleSmall?.copyWith(color: onContainer),
    );
    final BorderRadius radius;
    final Widget content;
    switch (layout) {
      // Pills are drawn by [_HomeShortcutPill], chips by [_HomeHeaderChip].
      case _HomeShortcutsLayout.grid ||
          _HomeShortcutsLayout.pills ||
          _HomeShortcutsLayout.chips:
        radius = BorderRadius.circular(24);
        content = Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [badgeWidget, const SizedBox(height: 16), text],
          ),
        );
      case _HomeShortcutsLayout.list:
        // One connected run of quiet rows, each glyph in the accent.
        radius = connectedRowRadius(
          context,
          first: position.index == 0,
          last: position.index == position.count - 1,
        );
        content = Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 8),
          child: Row(
            children: [
              leading ?? Icon(icon, size: 24, color: colorScheme.primary),
              const SizedBox(width: 16),
              Expanded(child: text),
              const SizedBox(width: 8),
              AppIcon.adaptive(
                Icons.chevron_right,
                size: 20,
                color: colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        );
    }
    return DesktopContextMenuRegion(
      onContextMenu: onMenu,
      child: Material(
        color: container,
        shape: RoundedRectangleBorder(borderRadius: radius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: () {
            final origin = contextMenuOriginOf(context);
            if (origin != null) onMenu(origin);
          },
          child: content,
        ),
      ),
    );
  }
}

/// A shortcut or pin as a quiet stadium on a Material phone: a plain 20dp
/// glyph, or a pin's small cover, and its name. A long press or right-click
/// opens its menu.
class _HomeShortcutPill extends StatelessWidget {
  const _HomeShortcutPill({
    required this.label,
    required this.onTap,
    required this.onMenu,
    this.icon,
    this.leading,
  });

  final String label;
  final IconData? icon;

  /// Stands in for the glyph: a pin's cover.
  final Widget? leading;
  final VoidCallback onTap;

  /// Opens the menu at a global position, as [_HomeShortcutTile.onMenu].
  final ValueChanged<Offset> onMenu;

  /// A pin's cover inside the pill.
  static const thumbnailSize = 32.0;

  /// The widest a pill grows before its name ends in an ellipsis.
  static const _maxWidth = 240.0;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = context.tokens;
    final leading = this.leading;
    return DesktopContextMenuRegion(
      onContextMenu: onMenu,
      child: Semantics(
        button: true,
        child: ExpressivePressable(
          color: colorScheme.surfaceContainerLow,
          shape: const StadiumBorder(),
          onTap: onTap,
          onLongPress: () {
            final origin = contextMenuOriginOf(context);
            if (origin != null) onMenu(origin);
          },
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: tokens.minTouchTarget,
              maxWidth: _maxWidth,
            ),
            child: Padding(
              // A cover sits as far from the ends as from the top and
              // bottom; a glyph gets the pill's usual side padding.
              padding: EdgeInsetsDirectional.fromSTEB(
                leading == null ? tokens.gapLg : tokens.gapSm,
                0,
                tokens.gapLg + tokens.gapXs,
                0,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // The glyph takes the accent, as an assist chip's.
                  leading ?? Icon(icon, size: 20, color: colorScheme.primary),
                  SizedBox(width: leading == null ? tokens.gapSm : 10),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: colorScheme.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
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

/// Circular icon container shared by the Home tiles. Interactive tiles keep
/// one plain shape; abstract shapes stay on artwork and decorative moments.
class _HomeIconBadge extends StatelessWidget {
  const _HomeIconBadge({
    required this.icon,
    required this.color,
    required this.onColor,
  });

  final IconData icon;
  final Color color;
  final Color onColor;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    child: SizedBox.square(
      dimension: 40,
      child: Icon(icon, size: 20, color: onColor),
    ),
  );
}
