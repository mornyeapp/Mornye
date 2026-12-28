part of 'home_tab.dart';

/// Where a song found online stands, and what its one button does next.
typedef _OnlineSong = ({
  SleeveAction action,
  bool owned,
  bool current,
  bool playing,
  bool isInLocalLibrary,
  VoidCallback press,
});

/// Follows [track] through its download into the library. [onDownload] starts
/// that; everything else its button needs is here.
_OnlineSong _watchOnlineSong(
  BuildContext context,
  WidgetRef ref,
  Track track, {
  required ProviderListenable<bool> history,
  required bool showLocalLibraryIndicator,
  required void Function({bool forceQualityPicker}) onDownload,
}) {
  final (:isInHistory, isQueued: _, :isInLocalLibrary) = _watchSearchSong(
    ref,
    track,
    history,
    showLocalLibraryIndicator,
  );
  final queued = ref.watch(
    downloadQueueLookupProvider.select((lookup) {
      final item = lookup.byTrackId[track.id];
      return item == null
          ? null
          : (id: item.id, status: item.status, starts: item.progress <= 0);
    }),
  );
  final owned = isInHistory || isInLocalLibrary;
  final current =
      owned &&
      ref.watch(
        currentMediaItemProvider.select(
          (item) => PreviewButton.plays(item.value, track),
        ),
      );
  final playing = current && ref.watch(playbackPlayingProvider);
  final action = switch (queued?.status) {
    DownloadStatus.queued => SleeveAction.waiting,
    DownloadStatus.downloading || DownloadStatus.finalizing =>
      queued!.starts ? SleeveAction.waiting : SleeveAction.loading,
    DownloadStatus.failed => SleeveAction.retry,
    DownloadStatus.completed =>
      playing ? SleeveAction.pause : SleeveAction.play,
    _ =>
      playing
          ? SleeveAction.pause
          : owned
          ? SleeveAction.play
          : SleeveAction.get,
  };

  Future<void> play() async {
    if (await playLocalIfAvailable(context, ref, track)) return;
    if (!context.mounted) return;
    await _TrackItemWithStatus.activate(
      context,
      ref,
      track,
      isQueued: false,
      isInHistory: isInHistory,
      isInLocalLibrary: isInLocalLibrary,
      onDownload: onDownload,
    );
  }

  void press() {
    final queue = ref.read(downloadQueueProvider.notifier);
    switch (action) {
      case SleeveAction.waiting || SleeveAction.loading:
        queue.dismissItem(queued!.id);
      case SleeveAction.retry:
        unawaited(queue.retryItem(queued!.id));
      case SleeveAction.play when current:
      case SleeveAction.pause:
        unawaited(
          ref.read(musicPlayerControllerProvider).togglePlayPause(playing),
        );
      case SleeveAction.play:
        unawaited(play());
      case SleeveAction.get || SleeveAction.open:
        if (queued?.status == DownloadStatus.skipped) {
          unawaited(queue.retryItem(queued!.id));
        } else {
          unawaited(
            _TrackItemWithStatus.activate(
              context,
              ref,
              track,
              isQueued: false,
              isInHistory: false,
              isInLocalLibrary: false,
              onDownload: onDownload,
            ),
          );
        }
    }
  }

  return (
    action: action,
    // One that has just come in is here before the library knows.
    owned: owned || queued?.status == DownloadStatus.completed,
    current: current,
    playing: playing,
    isInLocalLibrary: isInLocalLibrary,
    press: press,
  );
}

/// How far the download of the song [trackId] is, in whole hundredths.
double _watchDownloadProgress(WidgetRef ref, String trackId) => ref.watch(
  downloadQueueLookupProvider.select(
    (lookup) =>
        ((lookup.byTrackId[trackId]?.progress ?? 0) * 100).round() / 100,
  ),
);

/// The songs of one list of a home extension, looked up together.
class _FeedSongBatch {
  _FeedSongBatch(List<ExploreItem> songs, Track Function(ExploreItem) trackOf)
    : tracks = [for (final song in songs) trackOf(song)],
      _places = Map.identity()
        ..addAll({for (final (index, song) in songs.indexed) song: index});

  final List<Track> tracks;
  final Map<ExploreItem, int> _places;
  late final history = TrackHistorySnapshot().pagedHistoryFor(tracks);

  int placeOf(ExploreItem song) => _places[song] ?? 0;
}

/// Follows [song] for its row, which shows how the download goes, so that no
/// message has to.
_OnlineSong _watchFeedSong(
  BuildContext context,
  WidgetRef ref,
  _FeedSongBatch batch,
  ExploreItem song,
) {
  final place = batch.placeOf(song);
  final track = batch.tracks[place];
  return _watchOnlineSong(
    context,
    ref,
    track,
    history: batch.history(place),
    showLocalLibraryIndicator: ref.watch(
      settingsProvider.select(
        (s) => s.localLibraryEnabled && s.localLibraryShowDuplicates,
      ),
    ),
    onDownload: ({bool forceQualityPicker = false}) => downloadSingleTrack(
      context,
      ref,
      track,
      forceQualityPicker: forceQualityPicker,
      announce: false,
    ),
  );
}

/// Downloads those of [tracks] that are not here yet.
void _confirmTakeAll(
  BuildContext context,
  WidgetRef ref,
  List<Track> tracks, {
  required String title,
}) => confirmDownloadAll(
  context,
  ref,
  tracks.length,
  () => queueTracksSkippingDownloaded(
    context,
    ref,
    tracks,
    artistNameForPicker: title,
  ),
);

/// Answers the page of a home extension with what Search can do.
class _ExploreHost implements FeedHost {
  _ExploreHost(this._home);

  final _HomeTabState _home;
  final _batches = Expando<_FeedSongBatch>();

  @override
  void open(BuildContext context, ExploreItem item, {double? coverSide}) {
    if (!_home.mounted) return;
    if (item.type == 'category') {
      openMood(context, item);
      return;
    }
    _home._navigateToExploreItem(
      item,
      context,
      previewCacheWidth: coverSide == null
          ? null
          : feedDecodeOf(context, coverSide),
    );
  }

  @override
  void menu(BuildContext context, ExploreItem item, {Offset? position}) {
    if (!_home.mounted) return;
    _home._showExploreItemMenu(
      item,
      context,
      position ??
          contextMenuOriginOf(context) ??
          MediaQuery.sizeOf(context).center(Offset.zero),
      baseName: item.artists.isEmpty
          ? item.name
          : '${item.artists} - ${item.name}',
    );
  }

  @override
  void openAll(BuildContext context, ExploreSection section) {
    final provider = _providerOf(section);
    final more = section.more;
    pushPage<void>(
      context,
      (context) => FeedPage(
        title: section.title,
        host: this,
        section: section,
        page: more == null || provider == null
            ? null
            : (extensionId: provider, section: more),
      ),
    );
  }

  @override
  void openMood(BuildContext context, ExploreItem mood, {Color? color}) {
    final provider = _home._providerIdForExploreItem(mood);
    if (provider == null) return;
    pushPage<void>(
      context,
      (context) => FeedPage(
        title: mood.name,
        host: this,
        mood: color ?? feedMoodColor(mood, 0),
        page: (extensionId: provider, section: mood.id),
      ),
    );
  }

  @override
  void takeAll(
    BuildContext context,
    WidgetRef ref,
    List<ExploreItem> songs, {
    required String title,
  }) => _confirmTakeAll(context, ref, [
    for (final song in songs) _home._trackOfExploreItem(song),
  ], title: title);

  String? _providerOf(ExploreSection section) => section.items.isEmpty
      ? null
      : _home._providerIdForExploreItem(section.items.first);

  @override
  FeedSong watchSong(
    BuildContext context,
    WidgetRef ref,
    ExploreItem song,
    List<ExploreItem> among,
  ) {
    final batch = _batches[among] ??= _FeedSongBatch(
      among,
      _home._trackOfExploreItem,
    );
    final state = _watchFeedSong(context, ref, batch, song);
    return FeedSong(
      action: state.action,
      owned: state.owned,
      current: state.current,
      playing: state.playing,
      press: state.press,
    );
  }

  @override
  double watchProgress(WidgetRef ref, ExploreItem song) =>
      _watchDownloadProgress(ref, song.id);
}

/// Changes which extension fills the page, at the end of the resting search
/// field. Its flower turns while the page is read.
class _FeedSourceButton extends ConsumerWidget {
  const _FeedSourceButton({required this.onChanged});

  /// The page is about to be another extension's.
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sources = ref
        .watch(extensionProvider.select((s) => s.extensions))
        .where((extension) => extension.enabled && extension.hasHomeFeed)
        .toList();
    final current = ref.watch(homeFeedExtensionProvider);
    if (sources.length < 2 || current == null) return const SizedBox.shrink();
    final busy = ref.watch(
      exploreProvider.select((s) => s.isLoading && !s.hasContent),
    );
    final colors = Theme.of(context).colorScheme;
    Widget iconOf(Extension extension, {required Color color}) {
      final fallback = Icon(
        context.adaptiveIcon(Icons.explore_outlined),
        size: 20,
        color: color,
      );
      final path = extension.iconPath;
      if (path == null || path.isEmpty) return fallback;
      return ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: Image(
          image: ExtensionIconImage(
            FileImage(File(path)),
            extent: (20 * MediaQuery.devicePixelRatioOf(context)).ceil(),
          ),
          width: 20,
          height: 20,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => fallback,
        ),
      );
    }

    return AppMenuButton<String>(
      fieldPicker: true,
      tooltip: context.l10n.extensionsHomeFeedProvider,
      icon: _TurningBadge(
        turning: busy,
        color: colors.tertiaryContainer,
        child: GlyphSwap(
          value: current.id,
          child: iconOf(current, color: colors.onTertiaryContainer),
        ),
      ),
      onSelected: (id) {
        if (id == current.id) return;
        unawaited(HapticFeedback.selectionClick());
        ref.read(settingsProvider.notifier).setHomeFeedProvider(id);
        onChanged();
        final feed = ref.read(exploreProvider.notifier);
        feed.clear();
        unawaited(feed.refresh());
      },
      items: [
        for (final source in sources)
          AppMenuItem(
            value: source.id,
            label: source.displayName,
            selected: source.id == current.id,
            leading: iconOf(source, color: colors.onSurfaceVariant),
          ),
      ],
    );
  }
}
