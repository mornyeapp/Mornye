part of 'home_tab.dart';

/// Shelves of what is no song. A Home that has one keeps it, and says under
/// it that there is no music yet.
const _homeSpokenShelves = {
  HomeSection.spokenContinue,
  HomeSection.newEpisodes,
  HomeSection.stations,
};

/// The shelf slots of the first Home's places: the first six covers of Quick
/// play, then the first three of Recently added.
const _homeFirstQuickSlots = 6;
const _homeFirstAddedSlots = 3;

int? _homeFirstQuickSlot(int index) =>
    index < _homeFirstQuickSlots ? index : null;

int? _homeFirstAddedSlot(int index) =>
    index < _homeFirstAddedSlots ? _homeFirstQuickSlots + index : null;

/// A computer's slots: five pictures of the stage, two songs of Quick play
/// and two covers of Recently added. The others stand in for one that the
/// page does not have.
int _homeFirstDeskQuickSlot(int index) =>
    index < 2 ? HomeFirstStageReveal.slots + index : 100 + index;

int _homeFirstDeskAddedSlot(int index) =>
    index < 2 ? HomeFirstStageReveal.slots + 2 + index : 200 + index;

/// The stored cover of [item]: its own file's, else the one it was saved
/// with.
String? _homeCoverSource(UnifiedLibraryItem item) {
  final history = item.historyItem;
  if (history == null) return item.localCoverPath;
  return DownloadedEmbeddedCoverResolver.resolve(
        history.filePath,
        width: listCoverSize,
      ) ??
      history.coverUrl;
}

HomeFirstItem _homeFirstSong(
  BuildContext context,
  UnifiedLibraryItem song, {
  VoidCallback? onTap,
}) => HomeFirstItem(
  id: song.id,
  title: song.trackName,
  artist: song.artistName,
  look: song.albumName.trim().isEmpty
      ? song.filePath
      : '${song.artistName}/${song.albumName}'.toLowerCase(),
  image: coverImageProvider(
    _homeCoverSource(song),
    cacheWidth: _homeCacheWidth(context, _homePhoneShelfCoverSize),
  ),
  onTap: onTap,
);

IconData _homeFirstGlyph(IconData icon) =>
    materialSymbolFor(icon)?.icon ?? icon;

/// A shelf cover that a place of the first Home turns into.
Widget _homeFirstCover(
  BuildContext context, {
  required int? slot,
  required UnifiedLibraryItem song,
  required BorderRadius radius,
  required Widget child,
}) => HomeFirstCover(
  slot: slot,
  radius: radius,
  art: () => _homeFirstSong(context, song).art(context, _homeFirstGlyph),
  child: child,
);

/// Shows the first Home over the page while there is nothing else to show,
/// and once right after the first run.
class _HomeFirst extends ConsumerStatefulWidget {
  const _HomeFirst({required this.controller, this.desk = false});

  final HomeFirstController controller;

  /// A computer's lies over the whole page; the others are a sliver.
  final bool desk;

  @override
  ConsumerState<_HomeFirst> createState() => _HomeFirstState();
}

class _HomeFirstState extends ConsumerState<_HomeFirst> {
  /// The folder being read, or the last one that was.
  String _folder = '';

  /// Whether a folder's songs are what fills the places: one was read, or
  /// the first run ended with songs.
  bool _folderCame = false;

  /// Whether the person added the folder here, so an empty one is said.
  bool _asked = false;

  /// The longest the page waits for its shelves before it shows without them.
  late final _patience = Timer(
    const Duration(milliseconds: 500),
    widget.controller.showAnyway,
  );

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_decide);
    _patience;
    WidgetsBinding.instance.addPostFrameCallback((_) => _decide());
  }

  @override
  void dispose() {
    _patience.cancel();
    widget.controller
      ..removeListener(_decide)
      ..leave();
    super.dispose();
  }

  void _decide() {
    if (!mounted) return;
    final controller = widget.controller;
    final firstRun = ref.read(homeFirstRunProvider) != HomeFirstRun.none;
    switch (controller.stage) {
      case HomeFirstStage.off:
      case HomeFirstStage.waiting:
        if (controller.bare ?? false) {
          controller.stage = HomeFirstStage.places;
        } else if (!firstRun) {
          controller.stage = HomeFirstStage.off;
        } else if (controller.bare == null) {
          controller.stage = HomeFirstStage.waiting;
        } else {
          final added = ref.read(homeRecentlyAddedProvider).value;
          final hasSongs = (added?.trackCount ?? 0) > 0;
          controller.stage = hasSongs
              ? HomeFirstStage.places
              : HomeFirstStage.off;
        }
      case HomeFirstStage.places:
      case HomeFirstStage.settling:
        break;
    }
  }

  Future<void> _addFolder() async {
    final settings = ref.read(settingsProvider);
    if (!settings.localLibraryEnabled) {
      ref.read(settingsProvider.notifier).setLocalLibraryEnabled(true);
    }
    _asked = true;
    await addLibraryFolder(context, ref);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.controller,
    builder: (context, _) => switch (widget.controller.stage) {
      HomeFirstStage.off || HomeFirstStage.waiting =>
        widget.desk ? const SizedBox.shrink() : const SliverToBoxAdapter(),
      HomeFirstStage.places ||
      HomeFirstStage.settling => Consumer(builder: _view),
    },
  );

  Widget _view(BuildContext context, WidgetRef ref, Widget? _) {
    final l10n = context.l10n;
    final run = ref.watch(homeFirstRunProvider);
    if (run == HomeFirstRun.open) {
      // Once is enough: the next Home is an ordinary one.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) this.ref.read(homeFirstRunProvider.notifier).clear();
      });
    }

    final quick =
        ref.watch(homeQuickSongsProvider.select((s) => s.value)) ??
        const <UnifiedLibraryItem>[];
    final added = ref.watch(homeRecentlyAddedProvider.select((s) => s.value));
    final addedSongs = added?.items ?? const <UnifiedLibraryItem>[];
    HomeFirstItem song(List<UnifiedLibraryItem> songs, int index) =>
        _homeFirstSong(
          context,
          songs[index],
          onTap: () => _homePlayLibraryItems(context, ref, songs, index),
        );

    final library = ref.watch(
      localLibraryProvider.select(
        (s) => (
          reading: s.isScanning,
          read: s.scannedFiles,
          files: s.scanTotalFiles,
          progress: s.scanProgress,
          stored: s.totalCount,
          source: s.scanningSourceId,
          sources: s.sources,
        ),
      ),
    );
    final source =
        library.sources
            .where((source) => source.id == library.source)
            .firstOrNull ??
        (_folder.isEmpty ? library.sources.firstOrNull : null);
    if (source != null) _folder = _homeFolderName(source.displayName);
    final stored = added?.trackCount ?? 0;
    // A scan at the start of a session may find nothing new to say.
    final expected = _asked || run != HomeFirstRun.none;
    if (library.reading && (library.read > 0 || expected) ||
        // A few songs may be read before the page hears of it.
        (run != HomeFirstRun.none || widget.desk && _asked) && stored > 0) {
      _folderCame = true;
    }
    final none = !library.reading && library.stored == 0 && stored == 0;
    if (none) _folderCame = false;
    final playing = ref.watch(
      currentMediaItemProvider.select((s) => s.value != null),
    );
    final player = ref.watch(playerUiEnabledProvider);
    final folder = !_folderCame
        ? null
        : HomeFirstFolder(
            name: _folder,
            songs: library.reading
                ? math.max(library.read, stored)
                : math.max(library.stored, stored),
            reading: library.reading,
            progress: library.files > 0
                ? (library.progress / 100).clamp(0.0, 1.0)
                : null,
          );

    final radio =
        player && ref.watch(settingsProvider.select((s) => s.showsRadioTab));
    final searches = ref.watch(_searchExtensionProvider) != null;
    final desk = widget.desk;
    final addFolder = ExpressiveAction(
      icon: desk ? Icons.folder : Icons.create_new_folder,
      label: l10n.homeFirstAddFolder,
      onTap: _addFolder,
    );
    final playRadio = ExpressiveAction(
      icon: Icons.radio,
      label: l10n.homeFirstPlayRadio,
      onTap: () => ShellNavigationService.requestTab(ShellTab.radio),
    );
    void open(Widget page) => pushPage<void>(context, (_) => page);
    final phone = _homeMaterialPhone(context);
    final (:folderWay, :radioWay, :podcasts, :audiobooks, :finding, :server) = (
      folderWay: ExpressiveAction(
        icon: phone ? Icons.phone_android : Icons.folder,
        label: desk
            ? l10n.homeFirstWayThisComputer
            : phone
            ? l10n.homeFirstWayPhone
            : l10n.homeFirstWayTablet,
        onTap: _addFolder,
      ),
      radioWay: ExpressiveAction(
        icon: Icons.radio,
        label: l10n.radioTitle,
        onTap: playRadio.onTap,
      ),
      podcasts: ExpressiveAction(
        icon: Icons.podcasts,
        label: l10n.podcastTitle,
        onTap: () => open(const PodcastsScreen()),
      ),
      audiobooks: ExpressiveAction(
        icon: Icons.menu_book,
        label: l10n.audiobookTitle,
        onTap: () => open(const AudiobooksScreen()),
      ),
      finding: searches
          ? ExpressiveAction(
              icon: Icons.search,
              label: l10n.homeFirstWaySearch,
              onTap: () => ShellNavigationService.requestTab(ShellTab.search),
            )
          : ExpressiveAction(
              icon: Icons.extension,
              label: l10n.homeFirstWayExtensions,
              onTap: () => _openExtensions(context),
            ),
      server: ExpressiveAction(
        icon: Icons.storage,
        label: l10n.homeFirstWayServer,
        onTap: () => desk
            ? openSettingsPart(
                context,
                SettingsPart.network,
                page: (_) => const NetworkStorageScreen(),
              )
            : open(const NetworkStorageScreen()),
      ),
    );
    final devices = ExpressiveAction(
      icon: desk ? Icons.devices : Icons.computer,
      label: desk ? l10n.homeFirstWayDevices : l10n.homeFirstWayComputer,
      onTap: () => _openDevices(context),
    );
    final content = HomeFirstContent(
      glyphOf: _homeFirstGlyph,
      covered: run == HomeFirstRun.covered,
      yields: widget.controller.hasCards,
      ways: desk
          // One for each place, from the top left to the bottom right.
          ? [
              ExpressiveAction(
                icon: Icons.history,
                label: l10n.setupRestoreBackup,
                onTap: _restoreBackup,
              ),
              if (radio) ...[radioWay, podcasts],
              ExpressiveAction(
                icon: Icons.playlist_add,
                label: l10n.homeFirstWayPlaylist,
                onTap: () => unawaited(importPlaylistFile(context, this.ref)),
              ),
              folderWay,
              finding,
              if (radio) audiobooks,
              server,
              devices,
            ]
          : [
              folderWay,
              if (radio) ...[radioWay, podcasts],
              finding,
              devices,
              server,
              if (radio) audiobooks,
            ],
      hint: player
          ? l10n.homeNothingYetMessage
          : l10n.homeNothingYetMessageNoPlayer,
      lead: searches
          ? ExpressiveAction(
              icon: Icons.search,
              label: l10n.homeFirstFindSong,
              onTap: () => ShellNavigationService.requestTab(ShellTab.search),
            )
          : addFolder,
      others: [
        if (searches) addFolder,
        if (radio) playRadio,
        if (!searches)
          ExpressiveAction(
            icon: Icons.extension,
            label: l10n.searchGetExtensions,
            onTap: () => _openExtensions(context),
          ),
      ],
      shelves: desk
          ? [
              // The stage chooses its pictures once the songs are there.
              for (var slot = 0; slot < HomeFirstStageReveal.slots; slot++)
                null,
              for (var i = 0; i < 2; i++)
                i < quick.length ? song(quick, i) : null,
              for (var i = 0; i < 2; i++)
                i < addedSongs.length ? song(addedSongs, i) : null,
            ]
          : [
              for (var slot = 0; slot < _homeFirstQuickSlots; slot++)
                slot < quick.length ? song(quick, slot) : null,
              for (var slot = 0; slot < _homeFirstAddedSlots; slot++)
                slot < addedSongs.length ? song(addedSongs, slot) : null,
            ],
      spare: [
        for (var i = desk ? 2 : _homeFirstQuickSlots; i < quick.length; i++)
          song(quick, i),
        for (
          var i = desk ? 2 : _homeFirstAddedSlots;
          i < addedSongs.length;
          i++
        )
          song(addedSongs, i),
      ],
      heard: _heard(context, ref),
      folder: folder,
      emptyFolder: _asked && none ? _folder : null,
      unreadable:
          desk &&
          library.sources.any(
            (source) => !source.available || source.lastScanError != null,
          ),
      asked: _asked,
      onDrop: () => _asked = true,
      onListen: player && !playing && stored > 0
          ? () => unawaited(
              ref.read(musicPlayerControllerProvider).shuffleLibrary(),
            )
          : null,
    );
    return desk
        ? HomeFirstDesk(controller: widget.controller, content: content)
        : HomeFirstSliver(
            child: HomeFirstView(
              controller: widget.controller,
              content: content,
            ),
          );
  }

  bool _restoring = false;

  Future<void> _restoreBackup() async {
    if (_restoring) return;
    await pickAndRestoreBackup(
      context,
      ref,
      onBusy: (busy) => _restoring = busy,
    );
  }

  /// What was played here, oldest first: the stations of earlier sessions,
  /// then this session's.
  List<HomeFirstItem> _heard(BuildContext context, WidgetRef ref) {
    final cacheWidth = _homeCacheWidth(context, _homePhoneShelfCoverSize);
    final stations = ref.watch(radioProvider.select((s) => s.recents));
    final plays = ref.watch(homeFirstPlaysProvider);
    final played = {
      for (final play in plays)
        if (mediaKindOf(play).isLive) mediaCollectionOf(play),
    };
    HomeFirstItem station(RadioStation station) => HomeFirstItem(
      id: 'station ${station.id}',
      title: station.name,
      kind: HomeFirstKind.station,
      image: isHttpCoverUrl(station.artUrl)
          ? coverImageProvider(station.artUrl, cacheWidth: cacheWidth)
          : null,
      onTap: () => unawaited(playStation(ref, station)),
    );
    return [
      for (final recent in stations.reversed)
        if (!played.contains(recent.id)) station(recent),
      for (final play in plays)
        if (mediaKindOf(play).isLive)
          ?switch (stations
              .where((station) => station.id == mediaCollectionOf(play))
              .firstOrNull) {
            final recent? => station(recent),
            null => null,
          }
        else
          HomeFirstItem(
            id: play.id,
            title: play.title,
            artist: play.artist ?? '',
            look: play.artUri?.toString(),
            image: coverImageProvider(
              play.artUri?.toString(),
              cacheWidth: cacheWidth,
            ),
            kind: switch (mediaKindOf(play)) {
              MediaKind.episode => HomeFirstKind.episode,
              MediaKind.book => HomeFirstKind.book,
              _ => HomeFirstKind.song,
            },
          ),
    ];
  }
}

/// The last part of a folder's path, which is what people call it.
String _homeFolderName(String name) {
  final parts = name.split(RegExp(r'[/\\:]')).where((part) => part.isNotEmpty);
  return parts.isEmpty ? name : parts.last;
}

/// How the first folder goes on being read once the shelves are there: one
/// pill before the shortcuts, which leaves when the folder is done.
class _HomeFirstReading extends ConsumerStatefulWidget {
  const _HomeFirstReading({this.gap = 0, this.under = 0});

  /// Space after the pill, and under it.
  final double gap;
  final double under;

  static TextStyle? _style(BuildContext context) => Theme.of(
    context,
  ).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600);

  /// The pill's width with a large Library.
  static double widthOf(BuildContext context) =>
      _homeTextWidth(
        context,
        context.l10n.homeFirstAdding(99999),
        _style(context),
      ) +
      2 * context.tokens.gapLg;

  @override
  ConsumerState<_HomeFirstReading> createState() => _HomeFirstReadingState();
}

class _HomeFirstReadingState extends ConsumerState<_HomeFirstReading> {
  Timer? _leave;

  @override
  void dispose() {
    _leave?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = HomeFirstScope.maybeOf(context);
    if (controller == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => _HomeTabState._resizeSection(
        AppMotion.surface(context),
        controller.reading ? _pill(context, controller) : const SizedBox(),
      ),
    );
  }

  Widget _pill(BuildContext context, HomeFirstController controller) {
    final colorScheme = Theme.of(context).colorScheme;
    final (:reading, :read, :stored) = ref.watch(
      localLibraryProvider.select(
        (s) =>
            (reading: s.isScanning, read: s.scannedFiles, stored: s.totalCount),
      ),
    );
    if (reading) {
      _leave?.cancel();
      _leave = null;
    } else {
      _leave ??= Timer(
        const Duration(milliseconds: 2200),
        () => controller.reading = false,
      );
    }
    return Padding(
      padding: EdgeInsetsDirectional.only(
        end: widget.gap,
        bottom: widget.under,
      ),
      child: Semantics(
        button: true,
        child: ExpressivePressable(
          color: colorScheme.primaryContainer,
          shape: const StadiumBorder(),
          onTap: () => openSettingsPart(
            context,
            SettingsPart.folders,
            page: (_) => const LibrarySettingsPage(),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: isDesktopPlatform
                  ? _HomeHeaderChip._height
                  : context.tokens.minTouchTarget,
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: context.tokens.gapLg),
              child: Center(
                widthFactor: 1,
                child: RollingCountText(
                  reading
                      ? context.l10n.homeFirstAdding(read)
                      : context.l10n.homeFirstAdded(stored),
                  style: _HomeFirstReading._style(
                    context,
                  )?.copyWith(color: colorScheme.onPrimaryContainer),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
