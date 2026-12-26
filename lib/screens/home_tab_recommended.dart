part of 'home_tab.dart';

/// A recommended song on a page of the feed's pieces, with its place on the
/// day's shelf; null where learning does not follow it.
typedef _RecommendedSong = ({Track track, int? rank});

/// Lets songs the app recommends stand where Search shows those of a home
/// extension: a press lets them be heard, their button downloads them.
class _RecommendedHost implements FeedHost {
  _RecommendedHost(this._ref, {this.onTaken});

  final WidgetRef _ref;

  /// A song's download was asked for from here.
  final ValueChanged<Track>? onTaken;

  /// The song behind each entry, for every host: a page goes on with the
  /// entries of Home.
  static final _songs = Expando<_RecommendedSong>();

  final _batches = Expando<_FeedSongBatch>();
  final _shown = <Track>{};

  /// [tracks] as a section named [title]. With [learns] learning is told of
  /// them, in this order.
  static FeedBlock blockOf(
    List<Track> tracks, {
    required String title,
    bool learns = false,
  }) {
    final ids = <String>{};
    final items = <ExploreItem>[];
    for (final (index, track) in tracks.indexed) {
      final item = ExploreItem(
        id: ids.add(track.id) ? track.id : '${track.id}#$index',
        uri: '',
        type: 'track',
        name: track.name,
        artists: track.artistName,
        coverUrl: track.coverUrl,
        explicit: track.isExplicit,
        providerId: track.source,
        albumName: track.albumName,
        durationMs: track.duration * 1000,
      );
      _songs[item] = (track: track, rank: learns ? index : null);
      items.add(item);
    }
    return FeedBlock(
      ExploreSection(uri: title, title: title, items: items),
      FeedForm.picks,
    );
  }

  static List<Track> tracksOf(FeedBlock block) => [
    for (final item in block.items) _songs[item]!.track,
  ];

  SuggestionOutcomes get _outcomes =>
      _ref.read(musicPlayerRuntimeProvider).suggestionOutcomes;

  void _acted(_RecommendedSong song, SuggestionAction action) {
    if (action == SuggestionAction.downloaded) onTaken?.call(song.track);
    if (song.rank == null) return;
    _outcomes.recommendationActed(
      artist: song.track.artistName,
      title: song.track.name,
      action: action,
    );
  }

  @override
  void open(BuildContext context, ExploreItem item, {double? coverSide}) =>
      menu(context, item);

  @override
  void openMood(BuildContext context, ExploreItem mood, {Color? color}) {}

  @override
  void menu(BuildContext context, ExploreItem item, {Offset? position}) {
    if (!_ref.context.mounted) return;
    final song = _songs[item]!;
    TrackCollectionQuickActions.showTrackOptionsSheet(
      context,
      _ref,
      song.track,
      position: position,
      onAction: (action) => _acted(song, action),
    );
  }

  @override
  void openAll(BuildContext context, ExploreSection section) => pushPage<void>(
    context,
    (_) => FeedPage(
      title: section.title,
      host: this,
      section: section,
      form: FeedForm.picks,
    ),
  );

  @override
  void takeAll(
    BuildContext context,
    WidgetRef ref,
    List<ExploreItem> songs, {
    required String title,
  }) => _confirmTakeAll(context, ref, [
    for (final song in songs) _songs[song]!.track,
  ], title: title);

  @override
  FeedSong watchSong(
    BuildContext context,
    WidgetRef ref,
    ExploreItem item,
    List<ExploreItem> among,
  ) {
    final batch = _batches[among] ??= _FeedSongBatch(
      among,
      (item) => _songs[item]!.track,
    );
    final song = _songs[item]!;
    final track = song.track;
    if (song.rank case final rank? when _shown.add(track)) {
      _outcomes.recommendationShown(
        artist: track.artistName,
        title: track.name,
        rank: rank,
      );
    }
    final state = _watchFeedSong(context, ref, batch, item);
    final preview = state.owned
        ? null
        : PreviewButton.follow(
            context,
            ref,
            track,
            onPreview: () => _acted(song, SuggestionAction.previewed),
          );
    return FeedSong(
      action: state.action,
      owned: state.owned,
      current: state.current,
      playing: state.playing,
      press: state.action == SleeveAction.get
          ? () {
              _acted(song, SuggestionAction.downloaded);
              state.press();
            }
          : state.press,
      preview: preview,
    );
  }

  @override
  double watchProgress(WidgetRef ref, ExploreItem song) =>
      _watchDownloadProgress(ref, _songs[song]!.track.id);
}

/// Recommended for you on the refreshed Material Home: the day's songs as
/// rows, since Top Picks is the page's large picture. The heading opens them.
class _HomeRecommendedSection extends ConsumerStatefulWidget {
  const _HomeRecommendedSection({required this.tracks, required this.inset});

  final List<Track> tracks;
  final double inset;

  @override
  ConsumerState<_HomeRecommendedSection> createState() =>
      _HomeRecommendedSectionState();
}

class _HomeRecommendedSectionState
    extends ConsumerState<_HomeRecommendedSection> {
  late final _host = _RecommendedHost(ref, onTaken: _taken.add);
  final _taken = <Track>{};
  List<Track> _tracks = const [];
  FeedBlock? _block;

  /// A song that has come in leaves the day's songs. One downloaded from
  /// here stays, ready to play, until Home is out of sight: nothing moves
  /// under the finger.
  void _follow() {
    final next = widget.tracks;
    if (_block != null && listEquals(_tracks, next)) return;
    if (_block != null && _taken.isNotEmpty) {
      final left = {for (final track in next) homeRecommendationKey(track)};
      final stays = _tracks.every(
        (track) =>
            left.contains(homeRecommendationKey(track)) ||
            _taken.contains(track),
      );
      if (stays) return;
    }
    _tracks = next;
    _block = _RecommendedHost.blockOf(
      next,
      title: context.l10n.homeRecommendedForYou,
      learns: true,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!TickerMode.valuesOf(context).enabled) _taken.clear();
    _follow();
  }

  @override
  void didUpdateWidget(_HomeRecommendedSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    _follow();
  }

  @override
  Widget build(BuildContext context) {
    final title = context.l10n.homeRecommendedForYou;
    final block = _block!;
    void showAll() =>
        pushPage<void>(context, (_) => _HomeRecommendedFeed(block: block));
    if (_homeDesktop(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _HomeCoversHeading(title: title, onShowAll: showAll),
          _HomeCoverRow._oneTabStop(
            FeedPicks(
              block: block,
              host: _host,
              padding: _homeCoversPadding,
              large: false,
            ),
          ),
        ],
      );
    }
    return _HomeSection(
      title: title,
      inset: widget.inset,
      shelf: true,
      onShowAll: showAll,
      child: FeedPicks(
        block: block,
        host: _host,
        padding: EdgeInsetsDirectional.symmetric(horizontal: widget.inset),
        large: false,
      ),
    );
  }
}

/// The page behind Recommended for you: all of the day's songs under a wall
/// of their covers, then songs in each of the Library's main genres.
class _HomeRecommendedFeed extends ConsumerStatefulWidget {
  const _HomeRecommendedFeed({required this.block});

  /// The day's songs as Home shows them.
  final FeedBlock block;

  @override
  ConsumerState<_HomeRecommendedFeed> createState() =>
      _HomeRecommendedFeedState();
}

class _HomeRecommendedFeedState extends ConsumerState<_HomeRecommendedFeed> {
  late final _host = _RecommendedHost(ref);
  late final _daily = _RecommendedHost.tracksOf(widget.block);

  /// The first answer for each genre. Its songs stay while the page is open,
  /// also those that come in meanwhile.
  final _answers = <String, List<Track>>{};
  final _genres = <String, FeedBlock>{};

  FeedBlock _genre(LibraryMix mix, List<Track> tracks) {
    final before = _genres[mix.key];
    if (before != null &&
        listEquals(_RecommendedHost.tracksOf(before), tracks)) {
      return before;
    }
    return _genres[mix.key] = _RecommendedHost.blockOf(
      tracks,
      title: mix.label,
    );
  }

  @override
  Widget build(BuildContext context) {
    final genres = _watchRecommendedGenres(ref);
    final waits = <String>{};
    for (final mix in genres) {
      final answer = ref.watch(homeGenreRecommendationsProvider(mix.key));
      if (_answers.containsKey(mix.key)) continue;
      if (answer.value case final tracks? when tracks.isNotEmpty) {
        _answers[mix.key] = tracks;
      } else if (answer.isLoading) {
        waits.add(mix.key);
      }
    }
    final songs = {
      for (final (key, tracks) in homeRecommendationShelvesApart([
        for (final mix in genres)
          if (_answers[mix.key] case final tracks?) (mix.key, tracks),
      ], shown: _daily))
        key: tracks,
    };
    final edge = searchSectionEdge(context);
    return FeedPage(
      title: context.l10n.homeRecommendedForYou,
      note: context.l10n.homeRecommendedFromLibrary,
      host: _host,
      section: widget.block.section,
      form: FeedForm.picks,
      below: [
        for (final mix in genres)
          if (songs[mix.key] case final tracks?)
            _below(
              FeedSection(block: _genre(mix, tracks), host: _host, edge: edge),
              mix,
            )
          else if (waits.contains(mix.key))
            _below(
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FeedHeading(title: mix.label, edge: edge),
                  const SizedBox(height: feedHeadingGap),
                  FeedPicksSkeleton(
                    padding: EdgeInsetsDirectional.symmetric(horizontal: edge),
                  ),
                ],
              ),
              mix,
            ),
      ],
    );
  }

  Widget _below(Widget section, LibraryMix mix) => SliverToBoxAdapter(
    key: ValueKey(('recommended', mix.key)),
    child: Padding(
      padding: const EdgeInsets.only(top: feedSectionGap),
      child: section,
    ),
  );
}

/// The genres the Library holds most, as its mixes name them. Like the
/// mixes, they need the built-in player.
List<LibraryMix> _watchRecommendedGenres(WidgetRef ref) => [
  if (ref.watch(playerUiEnabledProvider))
    for (final view
        in ref.watch(libraryMixesProvider.select((s) => s.value)) ??
            const <LibraryMixView>[])
      if (view.mix.kind == LibraryMixKind.genre) view.mix,
];
