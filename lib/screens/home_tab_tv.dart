part of 'home_tab.dart';

/// Home on a television in the Material style: the shelves of Home, one
/// large cover at a time.
class TvHomePage extends ConsumerStatefulWidget {
  const TvHomePage({super.key});

  @override
  ConsumerState<TvHomePage> createState() => _TvHomePageState();
}

class _TvHomePageState extends ConsumerState<TvHomePage> {
  final _focus = FocusNode(debugLabel: 'TV Home');

  /// The page waits this long for its shelves, so that they open together.
  static const _patience = Duration(milliseconds: 700);
  Timer? _gather;
  bool _shown = false;

  /// Whether everything the shelves read has answered, in this build.
  bool _answered = true;

  /// The saved session as last read, and whether it was started from here:
  /// loading it takes it out of the store.
  PlaybackResumePreview? _session;
  bool _resumed = false;

  @override
  void initState() {
    super.initState();
    _gather = Timer(_patience, () {
      _gather = null;
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _gather?.cancel();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _answered = true;
    final shelves = _shelves(context);
    if (!_shown && _gather != null && !_answered) {
      return const SizedBox.expand();
    }
    if (shelves.isNotEmpty) {
      _shown = true;
      return TvEntry(
        node: _focus,
        child: TvStage(shelves: shelves, focusNode: _focus),
      );
    }
    if (!_answered) return const SizedBox.expand();
    return TvEntry(
      node: _focus,
      child: _TvHomeStart(focusNode: _focus),
    );
  }

  List<T> _read<T>(ProviderListenable<AsyncValue<List<T>>> provider) {
    final state = ref.watch(provider);
    _answered = _answered && (state.hasValue || state.hasError);
    return state.value ?? const [];
  }

  static final _continueShelf = HomeSection.continueListening.name;

  List<TvShelf> _shelves(BuildContext context) {
    final layout = ref.watch(settingsProvider.select((s) => s.homeLayout));
    final player = ref.watch(playerUiEnabledProvider);
    final radio =
        player && ref.watch(settingsProvider.select((s) => s.showRadioTab));
    final offline = ref.watch(
      homeOfflineProvider.select((s) => s.value ?? false),
    );
    final shelves = <TvShelf>[];
    for (final section in layout.sections) {
      if (!layout.shows(section) ||
          !section.availableIn(
            mornye: false,
            player: player,
            radio: radio,
            television: true,
          )) {
        continue;
      }
      final (title, items) = _shelf(
        context,
        section,
        player: player,
        offline: offline,
      );
      if (items.isEmpty) continue;
      final continues =
          section == HomeSection.continueListening ||
          section == HomeSection.spokenContinue;
      // The last session and what is half heard are one shelf, at the place
      // of the first of the two.
      final at = continues
          ? shelves.indexWhere((shelf) => shelf.id == _continueShelf)
          : -1;
      if (at < 0) {
        shelves.add(
          TvShelf(
            id: continues ? _continueShelf : section.name,
            title: title,
            items: items,
          ),
        );
        continue;
      }
      shelves[at] = TvShelf(
        id: _continueShelf,
        title: title,
        items: [...shelves[at].items, ...items],
      );
    }
    return shelves;
  }

  (String, List<TvItem>) _shelf(
    BuildContext context,
    HomeSection section, {
    required bool player,
    required bool offline,
  }) {
    final l10n = context.l10n;
    switch (section) {
      case HomeSection.continueListening:
        return (l10n.homeContinueListening, [?_resumeItem(context)]);
      case HomeSection.spokenContinue:
        return (
          l10n.homeContinueListening,
          [
            for (final item in _read(_homeSpokenContinueProvider))
              _spokenItem(context, item),
          ],
        );
      case HomeSection.quickPlay:
        return (
          l10n.homeQuickPlay,
          _songItems(context, _read(homeQuickSongsProvider)),
        );
      case HomeSection.pins:
        return (
          l10n.homePinned,
          [
            for (final pin in ref.watch(homePinsProvider))
              _pinItem(context, pin),
          ],
        );
      case HomeSection.mixes:
        final loved = ref.watch(
          libraryCollectionsProvider.select((s) => s.lovedCount),
        );
        return (
          l10n.homeMixesForYou,
          [
            for (final view in _read(libraryMixesProvider))
              if (view.items.isNotEmpty) _mixItem(context, view),
            if (loved > 0) _lovedItem(context, loved),
          ],
        );
      case HomeSection.recentlyAdded:
        final added = ref.watch(homeRecentlyAddedProvider);
        _answered = _answered && (added.hasValue || added.hasError);
        return (
          l10n.homeRecentlyAdded,
          _songItems(context, added.value?.items ?? const []),
        );
      case HomeSection.newEpisodes:
        return (
          l10n.homeSectionNewEpisodes,
          [
            for (final view in _read(
              podcastLatestProvider,
            ).take(_homeSpokenShelfLimit))
              _playing(
                _homeEpisodeCover(ref, view),
                cover: view.episode.imageUrl ?? view.show.imageUrl,
                play: (_) => playEpisode(ref, view.episode, view.show),
              ),
          ],
        );
      case HomeSection.stations:
        final stations = ref.watch(radioProvider.select((s) => s.favorites));
        return (
          l10n.homeSectionStations,
          [
            for (final station in stations)
              _playing(
                _homeStationCover(context, ref, station, stations),
                cover: station.artUrl,
                play: (_) => ref
                    .read(radioProvider.notifier)
                    .play(station, among: stations),
              ),
          ],
        );
      case HomeSection.recommended when !offline:
        return (
          l10n.homeRecommendedForYou,
          [
            for (final track in _read(homeRecommendationsProvider))
              _trackItem(context, track),
          ],
        );
      case HomeSection.newReleases when !offline:
        return (
          l10n.weeklyReleases,
          [
            for (final release in _read(homeNewReleasesProvider))
              _releaseItem(context, release),
          ],
        );
      case HomeSection.onRepeat:
        final records =
            player &&
            ref.watch(
              settingsProvider.select((s) => s.listeningStatisticsEnabled),
            );
        if (!records) {
          return (
            l10n.homeFromYourLibrary,
            [
              for (final album in _read(homeLibraryAlbumsProvider))
                _albumItem(context, album),
            ],
          );
        }
        final tracks = _read(homeOnRepeatProvider);
        return (
          l10n.homeOnRepeat,
          [
            for (final (index, (:track, :item)) in tracks.indexed)
              _playing(
                _homeRepeatCover(context, ref, tracks, index),
                cover: item == null ? track.artwork : tvSongCover(item),
                play: (_) => _homePlayRepeatTracks(ref, tracks, index),
              ),
          ],
        );
      default:
        return ('', const []);
    }
  }

  /// [cover] on the stage. The room takes its colour from [source], and
  /// [open] is what OK does.
  TvItem _item(
    _HomeCover cover, {
    required String? source,
    required TvPageRoute<dynamic>? Function(
      BuildContext context,
      ValueGetter<Rect?> from,
    )
    open,
    bool plays = false,
  }) => TvItem(
    id: cover.id,
    title: cover.title,
    subtitle: cover.subtitle,
    label: cover.label,
    art: cover.art,
    cover: source,
    playback: cover.playback,
    progress: cover.progress,
    round: cover.round,
    plays: plays,
    onOpen: open,
    onMenu: cover.onMenu,
  );

  /// [item] that OK plays, with the player over it. A [group] has a picture
  /// of its own, not its first song's.
  TvItem _playing(
    _HomeCover item, {
    required String? cover,
    required Future<void> Function(BuildContext context) play,
    bool group = false,
  }) => _item(
    item,
    source: cover,
    plays: true,
    open: (context, from) => openTvPlayer(
      context,
      from: from,
      starting: play(context),
      intro: (
        title: item.title,
        subtitle: item.subtitle,
        cover: cover,
        art: item.art,
        own: !group,
      ),
    ),
  );

  TvItem? _resumeItem(BuildContext context) {
    if (!ref.watch(settingsProvider.select((s) => s.homeContinueListening))) {
      return null;
    }
    final saved = ref.watch(playbackResumeProvider.select((s) => s.value));
    if (saved != null) _session = saved;
    final playing = ref.watch(currentMediaItemProvider.select((s) => s.value));
    if (playing == null) {
      _resumed = false;
      if (saved == null) return null;
    } else if (!_resumed) {
      // Something else was started; the line at the top shows it.
      return null;
    }
    final session = saved ?? _session;
    if (session == null) return null;
    final item = playing ?? session.media.toMediaItem();
    final length = item.duration ?? Duration.zero;
    final left = length - session.position;
    final art =
        item.artUri?.toString() ?? item.extras?['artworkRef']?.toString();
    return _playing(
      _HomeCover(
        id: _homeResumePick,
        title: item.title,
        subtitle: [
          if (item.artist case final artist? when artist.isNotEmpty) artist,
          if (playing == null && left > Duration.zero)
            context.l10n.spokenTimeLeft(formatClock(left.inSeconds)),
        ].join(' · '),
        label: context.l10n.a11yOpenTrackByArtist(
          item.title,
          item.artist ?? '',
        ),
        art: (_, size) => TvArt(art, size: size),
        progress: playing != null || length <= Duration.zero
            ? null
            : (session.position.inMilliseconds / length.inMilliseconds).clamp(
                0,
                1,
              ),
        onTap: () {},
      ),
      cover: art,
      play: (context) async {
        if (ref.read(currentMediaItemProvider).value != null) return;
        _resumed = true;
        _resumed = await _homeResumeSession(context, ref);
      },
    );
  }

  List<TvItem> _songItems(
    BuildContext context,
    List<UnifiedLibraryItem> songs,
  ) => [
    for (final (index, song) in songs.indexed)
      _playing(
        _homeSongCover(context, ref, songs, index),
        cover: tvSongCover(song),
        play: (context) => _homePlayLibraryItems(context, ref, songs, index),
      ),
  ];

  TvItem _spokenItem(BuildContext context, _HomeSpokenItem item) {
    final episode = item.episode;
    final book = item.book?.book;
    return _playing(
      _homeSpokenItemCover(context, ref, item),
      cover: episode != null
          ? episode.episode.imageUrl ?? episode.show.imageUrl
          : book!.coverPath,
      play: (_) => episode != null
          ? playEpisode(ref, episode.episode, episode.show)
          : playBook(ref, book!),
    );
  }

  TvItem _mixItem(BuildContext context, LibraryMixView view) => _playing(
    _homeMixCover(context, ref, view),
    cover: tvSongCover(view.items.first),
    play: (context) => _homePlayMix(context, ref, view),
    group: true,
  );

  TvItem _lovedItem(BuildContext context, int count) {
    const loved = TvPlaylistCollection.loved();
    return _item(
      _homeLovedCover(context, ref, count),
      source: loved.head(context, ref).cover,
      open: (context, from) => openTvCollection(context, loved, from),
    );
  }

  TvItem _albumItem(BuildContext context, LibraryBrowseEntry album) => _item(
    _homeAlbumCover(context, ref, album),
    source: tvEntryCover(album),
    open: (context, from) =>
        openTvCollection(context, TvAlbumCollection(album), from),
  );

  TvItem _pinItem(BuildContext context, HomePin pin) {
    final shown = _homePinShown(context, ref, pin);
    final collection = _tvPinCollection(pin);
    return _item(
      _homePinCover(context, ref, pin),
      source: collection?.head(context, ref).cover ?? shown.cover,
      open: (context, from) {
        if (collection != null) {
          return openTvCollection(context, collection, from);
        }
        _openHomePin(context, pin);
        return null;
      },
    );
  }

  TvItem _trackItem(BuildContext context, Track track) {
    void menu(BuildContext context, Offset? position) =>
        TrackCollectionQuickActions.showTrackOptionsSheet(
          context,
          ref,
          track,
          position: position,
        );
    return _item(
      _HomeCover(
        id: track.id,
        title: track.name,
        subtitle: track.artistName,
        label: context.l10n.a11yOpenTrackByArtist(track.name, track.artistName),
        art: (_, size) => TvArt(track.coverUrl, size: size),
        playback: catalogTrackPlaybackUiProvider(catalogTrackKey(track)),
        onTap: () {},
        onMenu: (context, position) async => menu(context, position),
      ),
      source: track.coverUrl,
      // It is online: what can be done with it is in its menu.
      open: (context, from) {
        menu(context, from()?.center);
        return null;
      },
    );
  }

  TvItem _releaseItem(BuildContext context, WeeklyRelease release) => _item(
    _HomeCover(
      id: '${release.providerId}:${release.id}',
      title: release.name,
      subtitle: release.artist,
      label: context.l10n.a11yOpenAlbum(release.name),
      art: (_, size) =>
          TvArt(release.coverUrl, size: size, icon: Icons.album_outlined),
      onTap: () {},
    ),
    source: release.coverUrl,
    open: (context, from) {
      navigateToAlbum(
        context,
        albumName: release.name,
        albumId: release.id,
        artistName: release.artist,
        coverUrl: release.coverUrl,
        extensionId: release.providerId,
      );
      return null;
    },
  );
}

/// The television's page of [pin], or null for a genre and a folder, which
/// keep theirs.
TvCollection? _tvPinCollection(HomePin pin) {
  LibraryBrowseEntry entry() => LibraryBrowseEntry(
    source: pin.source ?? '',
    key: pin.id,
    name: pin.title,
    artist: pin.kind == HomePinKind.artist ? pin.title : pin.subtitle,
    cover: pin.cover,
    samplePath: pin.coverFile ?? '',
    trackCount: 0,
  );
  return switch (pin.kind) {
    HomePinKind.album => TvAlbumCollection(entry()),
    HomePinKind.artist => TvArtistCollection(entry()),
    HomePinKind.playlist => TvPlaylistCollection(pin.id),
    HomePinKind.loved => const TvPlaylistCollection.loved(),
    HomePinKind.genre || HomePinKind.folder => null,
  };
}

/// A Home without music yet, and the ways to some.
class _TvHomeStart extends ConsumerWidget {
  const _TvHomeStart({required this.focusNode});

  final FocusNode focusNode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return TvRoomTint(
      cover: null,
      child: TvEmpty(
        icon: Icons.library_music_outlined,
        title: l10n.homeFirstTitle,
        message: l10n.libraryEmptySongsMessage,
        focusNode: focusNode,
        actions: [
          (
            icon: Icons.create_new_folder_outlined,
            label: l10n.homeFirstAddFolder,
            onPressed: () => addLibraryFolder(context, ref),
          ),
          (
            icon: Icons.search,
            label: l10n.homeFirstFindSong,
            onPressed: () => ShellNavigationService.requestTab(ShellTab.search),
          ),
          if (ref.watch(settingsProvider.select((s) => s.showsRadioTab)))
            (
              icon: Icons.radio,
              label: l10n.homeFirstPlayRadio,
              onPressed: () =>
                  ShellNavigationService.requestTab(ShellTab.radio),
            ),
        ],
      ),
    );
  }
}
