part of 'home_tab.dart';

/// The most pictures the stage turns through.
const _homeStageLimit = 12;

const _homeResumePick = 'resume';
const _homeLovedPick = 'loved';

/// Something the stage can show, given what the player does with it.
typedef _HomeStageChoice = ({
  String id,
  StagePick Function(StageNow? now) pick,
});

/// A song a picture starts with, and which of its covers is its own.
typedef _HomeStageSong = ({
  String title,
  String artist,
  int piece,
  Future<void> Function() play,
});

/// How long a press waits before its button says that the songs still load.
const _homeStagePatience = Duration(milliseconds: 260);

/// Top Picks on the Material Home: the saved session, the day's mixes, Loved
/// and a few albums as one stage, or only the saved session where the person
/// turned the others off.
class _HomeStageSection extends ConsumerStatefulWidget {
  const _HomeStageSection({
    required this.padding,
    this.albums = const [],
    this.resumeOnly = false,
    this.onFront,
  });

  final EdgeInsetsGeometry padding;
  final List<LibraryBrowseEntry> albums;
  final bool resumeOnly;

  /// The cover of the picture in front, which the page takes its colours
  /// from.
  final ValueChanged<String?>? onFront;

  /// Whether a saved session leads the stage, or what it started still
  /// plays.
  static bool resumes(WidgetRef ref) {
    if (!ref.watch(settingsProvider.select((s) => s.homeContinueListening))) {
      return false;
    }
    if (ref.watch(playingPickProvider.select((id) => id == _homeResumePick))) {
      return true;
    }
    return ref.watch(playbackResumeProvider.select((s) => s.value != null)) &&
        !ref.watch(currentMediaItemProvider.select((s) => s.value != null));
  }

  @override
  ConsumerState<_HomeStageSection> createState() => _HomeStageSectionState();
}

class _HomeStageSectionState extends ConsumerState<_HomeStageSection>
    with AutomaticKeepAliveClientMixin<_HomeStageSection> {
  /// The pick whose songs were asked for, and whether that takes long.
  String? _starting;
  bool _waits = false;
  Timer? _patience;

  /// The saved session as last read: loading it takes it out of the store.
  PlaybackResumePreview? _session;

  /// What the stage showed last, for a section that folds away with it.
  List<StagePick> _shown = const [];

  /// The mix or album that plays from here, and its place.
  (int, _HomeStageChoice)? _onAir;

  /// Stays while songs load, so that it can say when they are gone.
  @override
  bool get wantKeepAlive => _starting != null;

  @override
  void dispose() {
    _patience?.cancel();
    super.dispose();
  }

  Future<void> _start(
    String id,
    StageLift lift,
    Future<void> Function() play,
  ) async {
    if (_starting != null) return;
    final handoff = MiniPlayerHandoff.begin(
      context,
      source: lift.source,
      radius: lift.radius,
      cover: Builder(builder: (context) => lift.cover(context, 256)),
    );
    setState(() => _starting = id);
    updateKeepAlive();
    _patience = Timer(
      _homeStagePatience,
      () => setState(() => _waits = _starting != null),
    );
    var started = false;
    try {
      started = await ref.read(playingPickProvider.notifier).follow(id, play);
    } finally {
      _patience?.cancel();
      handoff?.settle(started: started);
      if (mounted) {
        setState(() {
          _starting = null;
          _waits = false;
        });
        updateKeepAlive();
      }
    }
  }

  void _toggle() => ref
      .read(musicPlayerControllerProvider)
      .togglePlayPause(ref.read(playbackPlayingProvider));

  StagePick? _resumePick(StageNow? now, MediaItem? playing) {
    final saved = ref.watch(playbackResumeProvider.select((s) => s.value));
    if (saved != null) _session = saved;
    final session = _session;
    final item = now == null ? session?.media.toMediaItem() : playing;
    if (item == null) return null;
    final artist = item.artist ?? '';
    final length = item.duration ?? Duration.zero;
    final position = session?.position ?? Duration.zero;
    final left = length - position;
    final art =
        item.artUri?.toString() ?? item.extras?['artworkRef']?.toString();
    return StagePick(
      id: _homeResumePick,
      title: item.title,
      details: [
        if (artist.isNotEmpty) artist,
        if (now == null && left > Duration.zero)
          context.l10n.spokenTimeLeft(formatClock(left.inSeconds)),
      ].join(', '),
      covers: [
        (context, side) => PlayerArtwork(
          // A network cover not stored yet shows once fetched.
          artUri: art,
          colorScheme: Theme.of(context).colorScheme,
          cacheWidth: _homeCacheWidth(context, side),
          iconSize: 48,
        ),
      ],
      tint: art,
      loading: _waits && _starting == _homeResumePick,
      now: now == null
          ? StageNow(duration: length, playing: false, at: position)
          : StageNow(duration: now.duration, playing: now.playing),
      onOpen: () => now == null
          ? _homeResumeSession(context, ref, openPlayer: true)
          : _openHomePlayer(context),
      onPlay: (lift) => now == null
          ? _start(
              _homeResumePick,
              lift,
              () => _homeResumeSession(context, ref),
            )
          : _toggle(),
    );
  }

  StagePick _coverPick(
    _HomeCover cover, {
    required List<StageCover> covers,
    required String? tint,
    required StageNow? now,
    required Future<void> Function() play,
    required List<_HomeStageSong> Function(WidgetRef reader, int most) songs,
    bool heart = false,
  }) {
    final menu = cover.onMenu;
    return StagePick(
      id: cover.id,
      title: cover.title,
      details: cover.subtitle,
      covers: covers,
      tint: tint,
      heart: heart,
      loading: _waits && _starting == cover.id,
      now: now,
      onOpen: cover.onTap,
      onPlay: (lift) => now == null ? _start(cover.id, lift, play) : _toggle(),
      songs: (reader, most) => now != null
          ? _songsOnAir(reader, most)
          : [
              for (final song in songs(reader, most))
                StageSong(
                  title: song.title,
                  artist: song.artist,
                  piece: song.piece < 0 ? null : song.piece,
                  onPlay: (lift) => _start(cover.id, lift, song.play),
                ),
            ],
      onMenu: menu == null
          ? null
          : (context, position) {
              final box = context.findRenderObject()! as RenderBox;
              menu(
                context,
                position ?? box.localToGlobal(box.size.center(Offset.zero)),
              );
            },
    );
  }

  /// The song on air and those after it. Only [reader] is rebuilt with them;
  /// it may be gone before a song it named has started.
  List<StageSong> _songsOnAir(WidgetRef reader, int most) {
    final queue = reader.watch(playQueueProvider).value ?? const <MediaItem>[];
    final at = reader.watch(currentQueueIndexProvider);
    if (at < 0) return const [];
    final from = math.max(0, math.min(at, queue.length - most));
    return [
      for (var i = from; i < math.min(from + most, queue.length); i++)
        StageSong(
          title: queue[i].title,
          artist: queue[i].artist ?? '',
          current: i == at,
          onPlay: (_) => i == at
              ? _toggle()
              : ref.read(musicPlayerControllerProvider).jumpTo(i),
        ),
    ];
  }

  StagePick _mixPick(LibraryMixView view, StageNow? now) {
    final picks = collagePicks(
      view.items,
      album: collageItemKey,
      hasCover: (item) => _homeCoverSource(item)?.isNotEmpty ?? false,
    ).take(stagePieces.length).toList();
    return _coverPick(
      _homeMixCover(context, ref, view),
      covers: [
        for (final item in picks)
          (context, side) =>
              LibraryItemArtwork(item: item, size: side, iconSize: side / 4),
      ],
      tint: _homeCoverSource(picks.first),
      now: now,
      play: () => _homePlayMix(context, ref, view),
      songs: (_, most) => [
        for (final item in view.items.take(most))
          (
            title: item.trackName,
            artist: item.artistName,
            piece: picks.indexWhere(
              (pick) => collageItemKey(pick) == collageItemKey(item),
            ),
            play: () => _homePlayMix(context, ref, view, from: item),
          ),
      ],
    );
  }

  StagePick _lovedPick(StageNow? now) {
    final loved = ref.watch(libraryCollectionsProvider.select((s) => s.loved));
    final picks = collagePicks(
      [for (final entry in loved) entry.track],
      album: collageTrackKey,
      hasCover: (track) => track.coverUrl?.isNotEmpty ?? false,
    ).take(stagePieces.length).toList();
    return _coverPick(
      _homeLovedCover(context, ref, loved.length),
      covers: [
        for (final track in picks)
          (context, side) => CollageTrackCover(
            track: track,
            size: side,
            placeholder: (context) => _HomeLovedArt(size: side),
          ),
      ],
      tint: watchTrackCover(ref, picks.first),
      heart: true,
      now: now,
      play: () => _homePlay(context, () => playSavedPlaylist(ref, null)),
      songs: (reader, most) => [
        for (final track
            in (reader.watch(lovedOpeningProvider).value ?? const <Track>[])
                .take(most))
          (
            title: track.name,
            artist: track.artistName,
            piece: picks.indexWhere(
              (pick) => collageTrackKey(pick) == collageTrackKey(track),
            ),
            play: () => _homePlay(
              context,
              () => playSavedPlaylist(ref, null, from: track),
            ),
          ),
      ],
    );
  }

  StagePick _albumPick(LibraryBrowseEntry album, StageNow? now) {
    final cover = _homeAlbumCover(context, ref, album);
    return _coverPick(
      cover,
      covers: [cover.art],
      tint: album.cover,
      now: now,
      play: () => _homePlayAlbum(
        context,
        ref,
        source: album.source,
        key: album.key,
        name: album.name,
        artist: album.artist,
      ),
      songs: (reader, most) => [
        for (final (index, song)
            in (reader.watch(libraryAlbumSongsProvider(album.key)).value ??
                    const <UnifiedLibraryItem>[])
                .take(most)
                .indexed)
          (
            title: song.trackName,
            artist: song.artistName,
            piece: -1,
            play: () => _homePlay(
              context,
              () => playMixedAlbum(ref, album.key, from: index),
            ),
          ),
      ],
    );
  }

  /// Keeps the mix or album on air among [choices] where it stood, also once
  /// the mixes of a new day have taken its place.
  void _keepOnAir(List<_HomeStageChoice> choices, String? playing) {
    if (playing == null || playing == _homeLovedPick) return;
    final at = choices.indexWhere((choice) => choice.id == playing);
    if (at >= 0) {
      _onAir = (at, choices[at]);
    } else if (_onAir case (
      final place,
      final choice,
    ) when choice.id == playing) {
      choices.insert(math.min(place, choices.length), choice);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final playingId = ref.watch(playingPickProvider);
    final item = playingId == null
        ? null
        : ref.watch(currentMediaItemProvider).value;
    final isPlaying = playingId != null && ref.watch(playbackPlayingProvider);
    StageNow? nowOf(String id) =>
        item == null || id != playingId || id == _starting
        ? null
        : StageNow(
            song: id == _homeResumePick ? null : item.title,
            artist: id == _homeResumePick ? null : item.artist,
            duration: item.duration ?? Duration.zero,
            playing: isPlaying,
          );

    final resume = _HomeStageSection.resumes(ref)
        ? _resumePick(nowOf(_homeResumePick), item)
        : null;
    final picks = [?resume];
    if (!widget.resumeOnly) {
      final mixes = <_HomeStageChoice>[
        for (final view
            in ref.watch(libraryMixesProvider.select((s) => s.value)) ??
                const <LibraryMixView>[])
          if (view.items.isNotEmpty)
            (
              id: 'mix:${view.mix.kind.name}:${view.mix.key}',
              pick: (now) => _mixPick(view, now),
            ),
      ];
      final albums = <_HomeStageChoice>[
        for (final album in widget.albums)
          (
            id: 'album:${album.source}:${album.key}',
            pick: (now) => _albumPick(album, now),
          ),
      ];
      // One of each kind first, then the rest of them.
      final choices = <_HomeStageChoice>[
        ...mixes.take(1),
        if (ref.watch(
          libraryCollectionsProvider.select((s) => s.loved.isNotEmpty),
        ))
          (id: _homeLovedPick, pick: _lovedPick),
        ...albums.take(1),
        ...mixes.skip(1),
        ...albums.skip(1),
      ].take(_homeStageLimit - picks.length).toList();
      _keepOnAir(choices, playingId);
      for (final choice in choices) {
        picks.add(choice.pick(nowOf(choice.id)));
      }
    }
    if (picks.isNotEmpty) _shown = picks;
    final stage = HomeStage(
      picks: _shown,
      onFront: (pick) => widget.onFront?.call(pick.tint),
    );
    return Padding(
      padding: widget.padding,
      child: RepaintBoundary(
        child: _homeDesktop(context)
            ? HomeFirstStageReveal(picks: _shown, art: _placeArt, child: stage)
            : stage,
      ),
    );
  }

  /// What a place of the first Home shows of [pick] as it becomes it.
  HomePlaceArt _placeArt(StagePick pick) => HomePlaceArt(
    id: pick.id,
    label: pick.title,
    image: coverImageProvider(
      pick.tint,
      cacheWidth: _homeCacheWidth(context, 360),
    ),
    icon: _homeFirstGlyph(Icons.music_note),
  );
}

void _openHomePlayer(BuildContext context) {
  if (isDesktopPlatform) {
    openDesktopNowPlaying();
  } else if (tvRoom(context)) {
    openTvPlayer(context);
  } else if (!LookDock.openBeside()) {
    Navigator.of(
      context,
      rootNavigator: true,
    ).push(NowPlayingRoute(child: const NowPlayingScreen()));
  }
}

/// Plays the saved session on, and says so when its songs are all gone.
Future<bool> _homeResumeSession(
  BuildContext context,
  WidgetRef ref, {
  bool openPlayer = false,
}) async {
  final resumed = await ref
      .read(musicPlayerControllerProvider)
      .resumeSavedSession();
  if (!context.mounted) return resumed;
  ref.invalidate(playbackResumeProvider);
  if (resumed) {
    if (openPlayer) _openHomePlayer(context);
    return true;
  }
  // A paired device or a newer song also refuses; only a session whose
  // songs are all gone is cleared.
  if (ref.read(activeRemotePlaybackProvider) != null ||
      ref.read(currentMediaItemProvider).value != null ||
      ref.read(settingsProvider).playerMode != 'internal') {
    return false;
  }
  final bool cleared;
  try {
    cleared = await ref.read(playbackResumeProvider.future) == null;
  } catch (_) {
    return false;
  }
  if (cleared && context.mounted) {
    showAppSnackBar(
      context,
      content: Text(context.l10n.homeContinueListeningGone),
    );
  }
  return false;
}

/// The stage's place while the first picks of the day are read.
class _HomeStageSkeleton extends StatelessWidget {
  const _HomeStageSkeleton({required this.padding});

  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Padding(
    padding: padding,
    child: ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final form = StageForm.of(width);
          final count = form.strips.length + 1;
          return SizedBox(
            height: HomeStage.heightFor(context, width),
            child: Align(
              alignment: Alignment.topCenter,
              child: ShimmerLoading(
                child: Row(
                  spacing: StageForm.gap,
                  children: [
                    for (final place in form.places(0, count, width))
                      SkeletonBox(
                        width: place.width,
                        height: form.height,
                        borderRadius: math.min(
                          StageForm.corner,
                          place.width / 2,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
}
