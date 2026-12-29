import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/home_pin.dart';
import 'package:mornye/models/library_artist_grouping.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/artist_picture_provider.dart';
import 'package:mornye/providers/library_artist_provider.dart';
import 'package:mornye/providers/library_artist_songs_provider.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/routes/mornye_artist_route.dart';
import 'package:mornye/screens/library_mix_screen.dart';
import 'package:mornye/screens/mornye_library_screen.dart'
    show LibraryBrowseArtwork;
import 'package:mornye/services/listening_statistics.dart' show ArtistPlays;
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/cover_palette.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/theme/status_icons.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/file_access.dart';
import 'package:mornye/utils/library_artist_name.dart';
import 'package:mornye/utils/library_artist_view.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/album_related_shelves.dart'
    show openLibraryAlbum;
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/desktop/artist_album_sections.dart';
import 'package:mornye/widgets/desktop/compact_menu.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_top_row.dart';
import 'package:mornye/widgets/desktop/library_track_menu.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/header_toolbar_actions.dart';
import 'package:mornye/widgets/home_pin_action.dart';
import 'package:mornye/widgets/library_artist_picture.dart';
import 'package:mornye/widgets/library_selection_playback_actions.dart';
import 'package:mornye/widgets/mornye_artist_header.dart';
import 'package:mornye/widgets/mornye_artist_page_parts.dart';
import 'package:mornye/widgets/mornye_tablet_scope.dart';
import 'package:mornye/widgets/playlist_picker_sheet.dart';
import 'package:mornye/widgets/settled_blur.dart';
import 'package:mornye/widgets/top_bar_frost.dart';

/// The pane an artist's page shares with the Library's list of artists.
@immutable
class ArtistPane {
  const ArtistPane({
    required this.progress,
    required this.full,
    required this.size,
    required this.besideWidth,
    required this.searchRoom,
    required this.onOpen,
    required this.onBack,
  });

  /// From 0, beside the list, to 1, alone; [full] is where it is going.
  final Animation<double> progress;
  final bool full;

  /// The whole pane, and the page's width beside the list.
  final Size size;
  final double besideWidth;

  /// What the list's search field takes at the end of the page's toolbar.
  final double searchRoom;

  /// Give the page the whole pane, and bring the list back.
  final VoidCallback onOpen;
  final VoidCallback onBack;
}

/// One artist of the Library in the Mornye style: their picture, the newest
/// album, the songs played most, every album, and albums of others they
/// appear on. On a phone it grows out of the artist's round picture
/// ([MornyeArtistRoute]); a tablet and a computer hold it in an [ArtistPane].
class MornyeLibraryArtistPage extends ConsumerStatefulWidget {
  const MornyeLibraryArtistPage({
    super.key,
    required this.artist,
    this.entry,
    this.pane,
  });

  final String artist;

  /// The artist as the list has them, which fills the page while it reads.
  final LibraryBrowseEntry? entry;
  final ArtistPane? pane;

  @override
  ConsumerState<MornyeLibraryArtistPage> createState() =>
      _MornyeLibraryArtistPageState();
}

class _MornyeLibraryArtistPageState
    extends ConsumerState<MornyeLibraryArtistPage>
    with TickerProviderStateMixin {
  // The name comes up with the page, the rest once the songs are read.
  late final _nameClock = _clock();
  late final _clockOfRest = _clock();
  late final _albumsFade = _clockOfRest.drive(ArtistArrival.fade(5));
  final _offset = ValueNotifier<double>(0);

  /// Whether the name has scrolled under the bar.
  final _passed = ValueNotifier(false);
  late final _rows = PlaybackRowIndex<UnifiedLibraryItem>(_rowKey);
  bool _entered = false;

  /// The page's way in while it has yet to set out, and what waits for it.
  Animation<double>? _flight;
  final _waiting = <AnimationController>[];

  (List<UnifiedLibraryItem>, LibraryArtistGrouping, ArtistPlays)? _viewFrom;
  LibraryArtistView? _view;
  Map<String, int> _yearOf = const {};
  (LibraryArtistView, String)? _albumsFrom;
  List<ArtistAlbumSection> _albums = const [];

  bool _wide = false;
  Size _size = Size.zero;
  late ArtistMeasures _beside;
  late ArtistMeasures _alone;
  double _barBottom = 0;

  /// The soft copy of the picture, which stays one widget so that its blur
  /// is drawn once.
  (String?, LibraryBrowseEntry?, double, double)? _softFrom;
  Widget? _soft;

  AnimationController _clock() => AnimationController(
    vsync: this,
    duration: Duration(milliseconds: (ArtistArrival.seconds * 1000).round()),
  );

  static PlaybackRowKey _rowKey(UnifiedLibraryItem item) => (
    id: item.localItem?.id ?? item.historyItem?.id ?? item.id,
    path: item.filePath,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_entered) return;
    _entered = true;
    // A page held back for its colours sets out later than it is built.
    final flight = ArtistFlight.maybeOf(context)?.progress;
    if (flight != null && flight.value <= 0) {
      _flight = flight..addListener(_setOut);
    }
    _start(_nameClock);
    final Object? route = ModalRoute.of(context);
    if (widget.pane == null && route is SteadyStartRoute) {
      route.holdStart(_readColours());
    }
  }

  void _start(AnimationController clock) {
    if (MediaQuery.disableAnimationsOf(context)) {
      clock.value = 1;
    } else if (_flight != null) {
      _waiting.add(clock);
    } else {
      unawaited(clock.forward());
    }
  }

  void _setOut() {
    if (_flight!.value <= 0) return;
    _flight!.removeListener(_setOut);
    _flight = null;
    for (final clock in _waiting) {
      unawaited(clock.forward());
    }
    _waiting.clear();
  }

  /// The page's colours come from the picture, so it does not set out gray.
  Future<void> _readColours() async {
    final picture = await ref.read(
      libraryArtistPictureProvider(widget.artist).future,
    );
    final source = picture?.uri ?? widget.entry?.cover;
    // Only a picture in a file is sure to be read in time.
    if (source == null || isHttpCoverUrl(source)) return;
    await CoverPalette.resolve(source, Brightness.dark);
  }

  @override
  void dispose() {
    _flight?.removeListener(_setOut);
    _nameClock.dispose();
    _clockOfRest.dispose();
    _offset.dispose();
    _passed.dispose();
    super.dispose();
  }

  void _updateView() {
    final songs = ref.watch(libraryArtistSongsProvider(widget.artist));
    final plays = ref.watch(libraryArtistPlaysProvider(widget.artist));
    final grouping = ref.watch(
      settingsProvider.select((s) => s.libraryArtistGrouping),
    );
    final sort = ref.watch(
      settingsProvider.select((s) => s.libraryArtistAlbumSort),
    );
    final items = songs.value;
    // The songs' order needs their plays: the page waits for both.
    if (items != null && (plays.hasValue || plays.hasError)) {
      final counts = plays.value ?? const {};
      final from = _viewFrom;
      if (from == null ||
          !identical(from.$1, items) ||
          from.$2 != grouping ||
          !identical(from.$3, counts)) {
        _viewFrom = (items, grouping, counts);
        final first = _view == null;
        final view = _view = LibraryArtistView.of(
          items,
          artist: widget.artist,
          grouping: grouping,
          plays: counts,
        );
        _yearOf = {
          for (final section in [...view.albums, ...view.appearsOn])
            if (section.year case final year?)
              for (final item in section.items) item.id: year,
        };
        if (first) _start(_clockOfRest);
      }
    }
    final view = _view;
    if (view == null) return;
    final from = _albumsFrom;
    if (from == null || !identical(from.$1, view) || from.$2 != sort) {
      _albumsFrom = (view, sort);
      _albums = sortedArtistAlbums(view.albums, sort);
    }
  }

  /// A single album is listed in its own order, and so it plays.
  List<UnifiedLibraryItem> get _queue => switch (_view) {
    null => const [],
    final view when view.albums.length <= 1 && !view.ranked => view.byAlbum,
    final view => view.songs,
  };

  /// Every song shows with its album, so the page needs no list of them.
  bool _onlyAlbums(LibraryArtistView view) =>
      view.byAlbum.length ==
      [
        ...view.albums,
        ...view.appearsOn,
      ].fold(0, (sum, album) => sum + album.items.length);

  // Playing

  Future<void> _play(
    List<UnifiedLibraryItem> items, {
    int from = 0,
    bool shuffle = false,
  }) async {
    final present = await Future.wait([
      for (final item in items) fileExists(item.filePath),
    ]);
    if (!mounted) return;
    var start = -1;
    final songs = [
      for (final (index, item) in items.indexed)
        if (present[index])
          if (item.localItem case final local?)
            (index, playableFromLocal(local))
          else if (item.historyItem case final history?)
            (index, playableFromHistory(history)),
    ];
    start = songs.indexWhere((song) => song.$1 >= from);
    if (start < 0) {
      showAppSnackBar(
        context,
        content: Text(
          songs.isEmpty
              ? context.l10n.collectionNothingPlayable
              : context.l10n.snackbarFileNotFound,
        ),
      );
      return;
    }
    final controller = ref.read(musicPlayerControllerProvider);
    final queue = [for (final song in songs) song.$2];
    if (shuffle) {
      await controller.playAll(
        queue,
        initialIndex: math.Random().nextInt(queue.length),
      );
      await controller.setShuffle(true);
    } else {
      await controller.setShuffle(false);
      await controller.playAll(queue, initialIndex: start);
    }
  }

  void _playSong(UnifiedLibraryItem song) {
    final queue = _queue;
    _play(queue, from: math.max(0, queue.indexOf(song)));
  }

  // Going elsewhere

  void _openSongs({bool searching = false, bool selecting = false}) {
    final view = _view;
    if (view == null) return;
    final songs = _queue;
    pushPage<void>(
      context,
      (_) => LibraryMixScreen.artistSongs(
        artist: widget.artist,
        artistSongs: ArtistSongsPart(
          title: view.ranked
              ? context.l10n.albumSortMostPlayed
              : context.l10n.searchSongs,
          songs: songs,
          picture: ref
              .read(libraryArtistPictureProvider(widget.artist))
              .value
              ?.uri,
          searching: searching,
          selecting: selecting,
        ),
      ),
    );
  }

  Future<void> _toggleStar() async {
    final artist = widget.artist;
    final picture = ref.read(libraryArtistPictureProvider(artist)).value?.uri;
    final added = await toggleFavoriteLibraryArtist(
      ref,
      artist,
      imageUrl: isHttpCoverUrl(picture) ? picture : null,
    );
    if (!mounted) return;
    showAppSnackBar(
      context,
      content: Text(
        added
            ? context.l10n.collectionAddedToFavoriteArtists(artist)
            : context.l10n.collectionRemovedFromFavoriteArtists(artist),
      ),
    );
  }

  void _openMenu(BuildContext button) {
    final l10n = context.l10n;
    final artist = widget.artist;
    final songs = _queue;
    final root = Navigator.of(context, rootNavigator: true).context;
    final entry = widget.entry;
    ContextMenuAction enqueue({required bool next}) => ContextMenuAction(
      icon: next ? Icons.playlist_play : Icons.queue_music,
      label: next ? l10n.trackPlayNext : l10n.trackAddToQueue,
      onSelected: () => enqueueLibraryItemsWithFeedback(
        root,
        ref.read(musicPlayerControllerProvider),
        songs,
        playNext: next,
      ),
    );
    showHeaderMenu(
      button,
      quickActions: [
        if (songs.isNotEmpty) ...[
          if (ref.read(playerUiEnabledProvider)) ...[
            enqueue(next: true),
            enqueue(next: false),
          ],
          ContextMenuAction(
            icon: Icons.playlist_add,
            label: l10n.collectionAddToPlaylist,
            onSelected: () => showAddTracksToPlaylistSheet(root, ref, [
              for (final item in songs) item.toTrack(),
            ], playlistNamePrefill: artist),
          ),
        ],
      ],
      groups: [
        [
          if (_albums.length > 1)
            ContextMenuAction(
              icon: Icons.sort,
              label: l10n.libraryArtistSortAlbums,
              onSelected: () => _chooseSort(button),
            ),
          if (songs.isNotEmpty)
            ContextMenuAction(
              icon: Icons.checklist,
              label: l10n.libraryArtistSelectSongs,
              onSelected: () => _openSongs(selecting: true),
            ),
          ContextMenuAction(
            icon: Icons.person_outline,
            label: l10n.libraryArtistPage,
            // This page is the offline fallback: it never opens itself.
            onSelected: () => navigateToArtist(
              context,
              artistName: artist,
              libraryFallback: false,
            ),
          ),
        ],
        [
          homePinMenuAction(
            context,
            ref,
            entry != null
                ? homePinOfBrowseEntry(entry, HomePinKind.artist)
                : HomePin.artist(name: artist, cover: _face?.cover),
          ),
          ...artistPictureMenuActions(context, ref, artist),
        ],
      ],
    );
  }

  void _chooseSort(BuildContext button) {
    if (!button.mounted) return;
    final l10n = context.l10n;
    final current = ref.read(settingsProvider).libraryArtistAlbumSort;
    showHeaderMenu(
      button,
      choiceTitle: l10n.libraryArtistSortAlbums,
      groups: [
        [
          for (final (sort, label, icon) in [
            ('year-desc', l10n.libraryFilterSortYearDesc, Icons.arrow_downward),
            ('year-asc', l10n.libraryFilterSortYearAsc, Icons.arrow_upward),
            ('a-z', l10n.searchSortTitleAZ, Icons.sort_by_alpha),
          ])
            ContextMenuAction(
              icon: icon,
              label: label,
              checked: sort == current,
              onSelected: () => ref
                  .read(settingsProvider.notifier)
                  .setLibraryArtistAlbumSort(sort),
            ),
        ],
      ],
    );
  }

  // Layout

  /// How far the page has taken the whole pane.
  double get _full => (widget.pane?.progress.value ?? 1).clamp(0.0, 1.0);

  /// [build] with the page's measures and width, again as they change.
  Widget _measured(
    Widget Function(BuildContext context, ArtistMeasures m, double width) build,
  ) => AnimatedBuilder(
    animation: widget.pane?.progress ?? kAlwaysCompleteAnimation,
    builder: (context, _) {
      final t = _full;
      return build(
        context,
        ArtistMeasures.lerp(_beside, _alone, t),
        lerpDouble(widget.pane?.besideWidth ?? _size.width, _size.width, t)!,
      );
    },
  );

  bool _onScroll(ScrollNotification notification) {
    if (notification.depth != 0 || notification.metrics.axis != Axis.vertical) {
      return false;
    }
    final offset = _offset.value = notification.metrics.pixels;
    final m = ArtistMeasures.lerp(_beside, _alone, _full);
    final nameEnd = _wide ? m.hero - 48 : m.hero * 0.644 + 42;
    _passed.value = offset > nameEnd - _barBottom;
    return false;
  }

  /// The cover that stands in for a picture.
  LibraryBrowseEntry? get _face =>
      widget.entry ??
      _view?.albums.firstOrNull?.album ??
      _view?.appearsOn.firstOrNull?.album;

  @override
  Widget build(BuildContext context) {
    _updateView();
    final picture = ref.watch(libraryArtistPictureProvider(widget.artist));
    final source =
        picture.value?.uri ??
        (picture.isLoading && !picture.hasValue ? null : _face?.cover);
    final base = Theme.of(context).colorScheme.surface;
    return MornyeArtistSurface(
      imageSource: source,
      // The page starts after a computer's sidebar, or a tablet's with the list
      // between them, and leaves it as it is.
      tintsShell:
          !isDesktopPlatform &&
          ((widget.pane?.full ?? true) ||
              !MornyeTabletScope.besideSidebarOf(context)),
      child: widget.pane == null
          ? LayoutBuilder(
              builder: (context, constraints) =>
                  _buildPage(context, constraints.biggest, source, base),
            )
          : Builder(
              builder: (context) =>
                  _buildPage(context, widget.pane!.size, source, base),
            ),
    );
  }

  Widget _buildPage(
    BuildContext context,
    Size size,
    String? source,
    Color base,
  ) {
    final pane = widget.pane;
    _size = size;
    _wide =
        isDesktopPlatform ||
        pane != null ||
        (size.width >= expandedLayoutBreakpoint &&
            MediaQuery.sizeOf(context).shortestSide >= 600);
    if (_wide) {
      _beside = ArtistMeasures.wide(
        pane?.besideWidth ?? size.width,
        size.height,
        full: false,
      );
      _alone = ArtistMeasures.wide(size.width, size.height, full: true);
    } else {
      _beside = _alone = ArtistMeasures.phone(size);
    }
    final top = MediaQuery.paddingOf(context).top;
    _barBottom = isDesktopPlatform ? 52 : top + kToolbarHeight;
    final flight = ArtistFlight.maybeOf(context);
    final surface = Theme.of(context).colorScheme.surface;
    // Beside the list the clock stands over the list.
    final besideList = !isDesktopPlatform && pane != null && !pane.full;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: statusIconsOver(besideList ? base : surface),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        resizeToAvoidBottomInset: false,
        body: Stack(
          fit: StackFit.expand,
          children: [
            if (flight == null)
              ColoredBox(color: surface)
            else
              AnimatedBuilder(
                animation: flight.progress,
                builder: (context, _) => ColoredBox(
                  color: surface.withValues(
                    alpha: (flight.t / 0.55).clamp(0.0, 1.0),
                  ),
                ),
              ),
            _wide
                ? _buildWidePicture(context, source)
                : _buildPhonePicture(context, flight),
            NotificationListener<ScrollNotification>(
              onNotification: _onScroll,
              child: _leavingFirst(flight, _buildContents(context)),
            ),
            _buildEdge(surface),
            if (isDesktopPlatform) DesktopWindowButtonShade(color: surface),
            _wide ? _buildWideBar(context) : _buildPhoneBar(context, flight),
          ],
        ),
      ),
    );
  }

  /// The contents of a page on its way back are gone before the picture lands.
  Widget _leavingFirst(ArtistFlight? flight, Widget contents) => flight == null
      ? contents
      : AnimatedBuilder(
          animation: flight.progress,
          child: contents,
          builder: (context, child) =>
              Opacity(opacity: flight.contents, child: child),
        );

  // The picture

  Widget _portrait(int cacheWidth) => LibraryArtistPicture(
    artist: widget.artist,
    cacheWidth: cacheWidth,
    fallback: (context) => switch (_face) {
      final face? => LibraryBrowseArtwork(entry: face, cacheWidth: cacheWidth),
      null => ColoredBox(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
      ),
    },
  );

  static int _pixels(BuildContext context, double width) =>
      (width * MediaQuery.devicePixelRatioOf(context)).round();

  /// The page's tint over the picture, [gone] of it as the page scrolls on.
  static Widget _shade(
    Color surface, {
    required List<double> alphas,
    required List<double> stops,
    double strength = 1,
    double gone = 0,
  }) => IgnorePointer(
    child: Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.black.withValues(alpha: 0.3 * strength),
                Colors.black.withValues(alpha: 0),
              ],
              stops: const [0, 0.17],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                for (final alpha in alphas)
                  surface.withValues(alpha: alpha * strength),
              ],
              stops: stops,
            ),
          ),
        ),
        if (gone > 0) ColoredBox(color: surface.withValues(alpha: gone)),
      ],
    ),
  );

  /// [picture] with its ends on whole pixels: between two, it would show as a
  /// line under its shade.
  static Rect _onPixels(BuildContext context, Rect picture) {
    final ratio = MediaQuery.devicePixelRatioOf(context);
    double snap(double value) => (value * ratio).round() / ratio;
    return Rect.fromLTRB(
      picture.left,
      snap(picture.top),
      picture.right,
      snap(picture.bottom),
    );
  }

  Widget _buildPhonePicture(BuildContext context, ArtistFlight? flight) {
    final surface = Theme.of(context).colorScheme.surface;
    final m = _alone;
    final whole = Rect.fromLTWH(
      (_size.width - m.picture) / 2,
      0,
      m.picture,
      m.hero,
    );
    final portrait = _portrait(_pixels(context, m.picture));
    return AnimatedBuilder(
      animation: Listenable.merge([_offset, flight?.progress]),
      child: portrait,
      builder: (context, portrait) {
        final t = flight?.t ?? 1;
        final from = t < 1 ? flight!.pictureIn(_size) : null;
        final place = from == null ? whole : Rect.lerp(from, whole, t)!;
        final scrolled = math.max(0.0, _offset.value);
        final pulled = math.max(0.0, -_offset.value);
        return Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            Positioned.fromRect(
              rect: _onPixels(
                context,
                place.shift(Offset(0, -0.5 * scrolled * t)),
              ),
              child: Opacity(
                // Without a round picture to come out of, it comes up.
                opacity: from == null ? t : 1,
                child: Transform.scale(
                  alignment: Alignment.topCenter,
                  scale: 1 + pulled / m.hero,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(
                      place.shortestSide / 2 * (1 - t),
                    ),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        portrait!,
                        _shade(
                          surface,
                          alphas: const [0, 0.34, 0.80, 1],
                          stops: const [0.32, 0.48, 0.64, 0.86],
                          strength: ((t - 0.3) / 0.5).clamp(0.0, 1.0),
                          gone: (scrolled / (0.84 * m.hero)).clamp(0.0, 1.0),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildWidePicture(BuildContext context, String? source) {
    final surface = Theme.of(context).colorScheme.surface;
    final portrait = ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (bounds) => LinearGradient(
        begin: AlignmentDirectional.centerStart,
        end: AlignmentDirectional.centerEnd,
        colors: [
          Colors.white.withValues(alpha: 0),
          Colors.white.withValues(alpha: 0.2),
          Colors.white.withValues(alpha: 0.67),
          Colors.white,
        ],
        stops: const [0, 0.12, 0.30, 0.52],
      ).createShader(bounds, textDirection: Directionality.of(context)),
      child: _portrait(_pixels(context, _alone.picture)),
    );
    final soft = _softPicture(source);
    return AnimatedBuilder(
      animation: Listenable.merge([_offset, widget.pane?.progress]),
      child: portrait,
      builder: (context, portrait) {
        final m = ArtistMeasures.lerp(_beside, _alone, _full);
        final scrolled = math.max(0.0, _offset.value);
        final pulled = math.max(0.0, -_offset.value);
        final place = _onPixels(
          context,
          Rect.fromLTWH(0, -0.5 * scrolled, 0, m.hero),
        );
        return Stack(
          clipBehavior: Clip.hardEdge,
          children: [
            Positioned(
              left: 0,
              right: 0,
              top: place.top,
              height: place.height,
              child: Transform.scale(
                alignment: Alignment.topCenter,
                scale: 1 + pulled / m.hero,
                child: ClipRect(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      soft,
                      ColoredBox(color: surface.withValues(alpha: 0.1)),
                      PositionedDirectional(
                        end: 0,
                        top: 0,
                        width: m.picture,
                        height: m.picture,
                        child: portrait!,
                      ),
                      _shade(
                        surface,
                        alphas: const [0, 0.30, 0.74, 1],
                        stops: const [0.40, 0.58, 0.78, 0.97],
                        gone: (scrolled / m.hero).clamp(0.0, 1.0),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  /// The picture's own light behind it: its start, enlarged and blurred, as
  /// wide as the page will be alone.
  Widget _softPicture(String? source) {
    final from = (source, _face, _size.width, _alone.hero);
    if (_softFrom == from) return _soft!;
    _softFrom = from;
    const past = 70.0;
    final width = _size.width + 2 * past;
    final side = 2.9 * width;
    return _soft = PositionedDirectional(
      end: -past,
      top: -past,
      width: width,
      height: _alone.hero + 2 * past,
      child: SettledBlur(
        sigma: 44,
        child: ClipRect(
          child: Stack(
            children: [
              PositionedDirectional(
                start: 0,
                top: -0.035 * side,
                width: side,
                height: side,
                child: _portrait(192),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // The bar

  /// The page's tint under the bar once its contents pass there.
  Widget _buildEdge(Color surface) {
    final fade = MornyeMotion.effects;
    final tint = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            surface,
            surface.withValues(alpha: 0.82),
            surface.withValues(alpha: 0),
          ],
          stops: const [0.56, 0.72, 1],
        ),
      ),
    );
    return Positioned(
      left: 0,
      right: 0,
      top: 0,
      child: IgnorePointer(
        child: BarBlurBuilder(
          builder: (context, blur) => SizedBox(
            // The frost thins out below its own edge.
            height: _barBottom + (blur ? 0 : (isDesktopPlatform ? 18 : 26)),
            child: ValueListenableBuilder<bool>(
              valueListenable: _passed,
              builder: (context, passed, _) => TweenAnimationBuilder<double>(
                tween: Tween(end: passed ? 1 : 0),
                duration: fade.duration,
                curve: fade.curve,
                builder: (context, amount, _) => blur
                    ? TopBarFrost(color: surface, amount: amount)
                    : Opacity(opacity: amount.clamp(0.0, 1.0), child: tint),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _barTitle(BuildContext context, double size) {
    final motion = MornyeMotion.standard;
    return ValueListenableBuilder<bool>(
      valueListenable: _passed,
      child: Text(
        widget.artist,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: size,
          fontWeight: FontWeight.w600,
          color: Theme.of(context).colorScheme.onSurface,
        ),
      ),
      builder: (context, passed, child) => ExcludeSemantics(
        excluding: !passed,
        child: AnimatedSlide(
          offset: Offset(0, passed ? 0 : 0.3),
          duration: motion.duration,
          curve: motion.curve,
          child: AnimatedOpacity(
            opacity: passed ? 1 : 0,
            duration: MornyeMotion.effects.duration,
            curve: Curves.easeOut,
            child: child,
          ),
        ),
      ),
    );
  }

  Widget _backButton(BuildContext context, VoidCallback onPressed) =>
      HeaderCircleButton(
        icon: Icons.arrow_back,
        tooltip: MaterialLocalizations.of(context).backButtonTooltip,
        buttonSize: isDesktopPlatform ? 36 : null,
        iconSize: isDesktopPlatform ? 17 : 22,
        onPressed: onPressed,
      );

  Widget _barActions(BuildContext context, {required bool search}) {
    final size = isDesktopPlatform ? 36.0 : null;
    final iconSize = isDesktopPlatform ? 18.0 : 22.0;
    return HeaderToolbarGroup(
      children: [
        if (search)
          HeaderCircleButton(
            icon: Icons.search,
            tooltip: context.l10n.libraryFindIn(widget.artist),
            buttonSize: size,
            iconSize: iconSize,
            onPressed: _queue.isEmpty
                ? null
                : () => _openSongs(searching: true),
          ),
        Builder(
          builder: (button) => CompactMenuPress(
            onOpen: () => _openMenu(button),
            builder: (context, onPressed) => HeaderCircleButton(
              icon: CupertinoIcons.ellipsis,
              tooltip: MaterialLocalizations.of(context).showMenuTooltip,
              buttonSize: size,
              iconSize: iconSize,
              onPressed: onPressed,
            ),
          ),
        ),
      ],
    );
  }

  /// A button [here] of the way in, silent and out of reach until it shows.
  Widget _grown(double here, Widget? child) => Visibility(
    visible: here > 0,
    maintainState: true,
    maintainAnimation: true,
    maintainSize: true,
    child: Transform.scale(scale: here, child: child),
  );

  Widget _buildPhoneBar(BuildContext context, ArtistFlight? flight) {
    final top = MediaQuery.paddingOf(context).top;
    // Glass cannot fade, so its buttons grow in with the page.
    Widget grown(Widget child) => flight == null
        ? child
        : AnimatedBuilder(
            animation: flight.progress,
            child: child,
            builder: (context, child) {
              final here = math.min(
                ((flight.t - 0.35) / 0.5).clamp(0.0, 1.0),
                flight.contents,
              );
              return _grown(here, child);
            },
          );
    return Positioned(
      left: 0,
      right: 0,
      top: top,
      height: kToolbarHeight,
      child: NavigationToolbar(
        centerMiddle: true,
        middleSpacing: 12,
        leading: Padding(
          padding: const EdgeInsetsDirectional.only(start: 12),
          child: grown(_backButton(context, () => Navigator.maybePop(context))),
        ),
        middle: _barTitle(context, 17),
        trailing: Padding(
          padding: const EdgeInsetsDirectional.only(end: 12),
          child: grown(_barActions(context, search: true)),
        ),
      ),
    );
  }

  Widget _buildWideBar(BuildContext context) {
    final pane = widget.pane;
    final desktop = isDesktopPlatform;
    final edge = desktop ? 8.0 : 12.0;
    final searchRoom = pane?.searchRoom ?? 0;
    final leading = Row(
      children: [
        AnimatedBuilder(
          animation: pane?.progress ?? kAlwaysCompleteAnimation,
          child: _backButton(
            context,
            pane?.onBack ?? () => Navigator.maybePop(context),
          ),
          builder: (context, child) {
            final here = ((_full - 0.2) / 0.6).clamp(0.0, 1.0);
            return _grown(here, child);
          },
        ),
        const SizedBox(width: 12),
        if (pane?.full ?? true)
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: MornyeTabletScope.besideTabs(
                context,
                _barTitle(context, desktop ? 14 : 17),
              ),
            ),
          )
        else
          const Spacer(),
      ],
    );
    return Positioned(
      left: 0,
      right: 0,
      top: desktop ? 0 : MediaQuery.paddingOf(context).top,
      height: desktop ? 52 : kToolbarHeight,
      child: Padding(
        padding: EdgeInsetsDirectional.only(
          start: edge + DesktopWindowButtonRoom.leadingOf(context),
          end:
              edge +
              DesktopWindowButtonRoom.trailingOf(context) +
              (searchRoom > 0 ? searchRoom + 9 : 0),
        ),
        child: Row(
          children: [
            Expanded(child: leading),
            const SizedBox(width: 12),
            _barActions(context, search: !desktop || searchRoom == 0),
          ],
        ),
      ),
    );
  }

  // The contents

  Widget _rest(int turn, Widget child) =>
      ArtistArrival(clock: _clockOfRest, turn: turn, child: child);

  Widget _named(int turn, Widget child) =>
      ArtistArrival(clock: _nameClock, turn: turn, child: child);

  String? _counts(AppLocalizations l10n) {
    if (_view case final view?) {
      return view.albums.isEmpty
          ? l10n.queueTrackCount(view.songCount)
          : l10n.libraryArtistAlbumsAndSongs(
              view.albums.length,
              view.songCount,
            );
    }
    final entry = widget.entry;
    if (entry == null) return null;
    return switch (entry.albumCount) {
      final albums? when albums > 0 => l10n.libraryArtistAlbumsAndSongs(
        albums,
        entry.trackCount,
      ),
      _ => l10n.queueTrackCount(entry.trackCount),
    };
  }

  Widget _countsText(BuildContext context, double size) => Text(
    _counts(context.l10n) ?? '',
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      fontSize: size,
      height: 1.3,
      color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.72),
    ),
  );

  Widget _playButton(BuildContext context, double size, double iconSize) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final queue = _queue;
    return Consumer(
      builder: (context, ref, _) {
        final current = ref.watch(
          currentMediaItemProvider.select(
            (state) => _rows.contains(queue, state.value),
          ),
        );
        final playing = current && ref.watch(playbackPlayingProvider);
        return ArtistDisc(
          size: size,
          iconSize: iconSize,
          icon: playing ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill,
          tooltip: playing ? l10n.actionPause : l10n.tooltipPlay,
          fill: colors.primary,
          color: colors.onPrimary,
          onPressed: queue.isEmpty
              ? null
              : current
              ? () => ref
                    .read(musicPlayerControllerProvider)
                    .togglePlayPause(playing)
              : () => _play(queue),
        );
      },
    );
  }

  Widget? _shuffleButton(BuildContext context, double size) =>
      ref.watch(playerUiEnabledProvider)
      ? ArtistDisc(
          size: size,
          icon: mornyeIconFor(Icons.shuffle),
          tooltip: context.l10n.actionShuffle,
          onPressed: _queue.isEmpty ? null : () => _play(_queue, shuffle: true),
        )
      : null;

  Widget _starButton(BuildContext context, double size) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final key = libraryArtistKey(widget.artist);
    final starred = ref.watch(
      favoriteArtistNamesProvider.select((names) => names.contains(key)),
    );
    return ArtistDisc(
      size: size,
      icon: starred ? CupertinoIcons.star_fill : CupertinoIcons.star,
      tooltip: starred
          ? l10n.artistOptionRemoveFromFavorites
          : l10n.artistOptionAddToFavorites,
      fill: starred ? colors.primary.withValues(alpha: 0.4) : null,
      color: starred ? colors.primary : null,
      onPressed: _toggleStar,
    );
  }

  Widget _buildContents(BuildContext context) {
    final hero = SliverToBoxAdapter(
      child: _wide ? _wideHero(context) : _phoneHero(context),
    );
    final view = _view;
    if (isDesktopPlatform) {
      final empty = view != null && view.byAlbum.isEmpty;
      return LibraryMixScreen.artistAlbums(
        artist: widget.artist,
        artistAlbums: ArtistAlbumsPart(
          sections: _albums,
          lead: [
            hero,
            if (view == null || empty)
              ?_missing(context)
            else
              ..._wideLead(context, view),
          ],
          foot: [
            if (view != null && !empty) ...[
              if (view.appearsOn.isNotEmpty) _appearsOn(context, view, 6),
              _foot(context, view),
            ],
          ],
          album:
              (
                context,
                section, {
                required songs,
                required onPlay,
                required onMenu,
              }) => SliverFadeTransition(
                opacity: _albumsFade,
                sliver: _measured(
                  (context, m, _) => ArtistAlbumBlock(
                    section: section,
                    margin: m.margin,
                    cover: m.albumCover,
                    songs: songs,
                    onOpen: () => openLibraryAlbum(context, section.album),
                    onPlay: onPlay,
                    onMenu: onMenu,
                  ),
                ),
              ),
        ),
      );
    }
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        hero,
        if (view == null || view.byAlbum.isEmpty)
          ?_missing(context)
        else ...[
          if (_wide)
            ..._wideLead(context, view)
          else
            ..._phoneLead(context, view),
          if (view.albums.length > 1) ..._albumGrid(context, view),
          if (view.appearsOn.isNotEmpty) _appearsOn(context, view, 6),
          _foot(context, view),
        ],
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
        const NavBarSliverSpacer(),
      ],
    );
  }

  /// What stands in for songs that could not be read or are not there.
  Widget? _missing(BuildContext context) {
    final songs = ref.watch(libraryArtistSongsProvider(widget.artist));
    if (songs.hasError && !songs.hasValue) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: EmptyState(
            icon: Icons.music_note_outlined,
            title: context.l10n.libraryArtistsLoadFailed,
            action: ExpressiveButton(
              text: true,
              onPressed: () =>
                  ref.invalidate(libraryArtistSongsProvider(widget.artist)),
              icon: const AppIcon.adaptive(Icons.refresh),
              child: Text(context.l10n.dialogRetry),
            ),
          ),
        ),
      );
    }
    if (_view == null) return null;
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: EmptyState(
          icon: Icons.music_note_outlined,
          title: context.l10n.libraryMixEmpty,
        ),
      ),
    );
  }

  double _phoneMargin(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    return _alone.margin + math.max(padding.left, padding.right);
  }

  Widget _phoneHero(BuildContext context) {
    final m = _alone;
    final margin = _phoneMargin(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(margin, m.hero * 0.644, margin, 26),
      child: Column(
        children: [
          _named(
            0,
            _ArtistName(
              widget.artist,
              size: m.name,
              width: _size.width - 2 * margin,
              centered: true,
            ),
          ),
          const SizedBox(height: 4),
          _named(1, _countsText(context, 14)),
          const SizedBox(height: 18),
          _named(
            2,
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: m.buttonGap,
              children: [
                ?_shuffleButton(context, m.button),
                _playButton(context, m.play, 34),
                _starButton(context, m.button),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _wideHero(BuildContext context) {
    final desktop = isDesktopPlatform;
    final pane = widget.pane;
    final opens = pane != null && !pane.full;
    final hero = _measured((context, m, width) {
      final buttons = [
        ?_shuffleButton(context, m.button),
        _starButton(context, m.button),
      ];
      final gap = desktop ? 16.0 : 20.0;
      final room =
          width -
          2 * m.margin -
          m.play -
          2 * gap -
          buttons.length * m.button -
          (buttons.length - 1) * m.buttonGap;
      return SizedBox(
        height: m.hero - 18,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: m.margin),
          child: _named(
            1,
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                _playButton(context, m.play, desktop ? 25 : 28),
                SizedBox(width: gap),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _ArtistName(
                        widget.artist,
                        size: m.name,
                        width: math.max(0, room),
                      ),
                      const SizedBox(height: 2),
                      _countsText(context, desktop ? 13 : 14),
                    ],
                  ),
                ),
                SizedBox(width: gap),
                Row(spacing: m.buttonGap, children: buttons),
              ],
            ),
          ),
        ),
      );
    });
    // A click on the picture gives the page the whole pane.
    return MouseRegion(
      cursor: opens ? SystemMouseCursors.click : MouseCursor.defer,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: opens ? pane.onOpen : null,
        child: hero,
      ),
    );
  }

  Widget _songRow(
    UnifiedLibraryItem song,
    ArtistMeasures m, {
    required bool last,
    required double bleed,
  }) => ArtistSongRow(
    song: song,
    year: _yearOf[song.id],
    measures: m,
    last: last,
    bleed: bleed,
    onPlay: () => _playSong(song),
    onMenu: (row, position) => showLibrarySongMenu(
      row,
      ref,
      song,
      position,
      onPlay: () => _playSong(song),
    ),
  );

  Widget _newestCard(
    BuildContext context,
    ArtistAlbumSection newest, {
    String? label,
  }) => NewestAlbumCard(
    section: newest,
    wide: _wide,
    label: label,
    onOpen: () => openLibraryAlbum(context, newest.album),
    onPlay: () => _play(newest.items),
    onMenu: (position) => _showAlbumMenu(context, newest, position),
  );

  void _showAlbumMenu(
    BuildContext context,
    ArtistAlbumSection section,
    Offset position,
  ) => showArtistAlbumMenu(
    context,
    ref,
    section,
    position,
    onPlay: () => _play(section.items),
  );

  String _songsTitle(AppLocalizations l10n, LibraryArtistView view) =>
      view.ranked ? l10n.albumSortMostPlayed : l10n.searchSongs;

  String _newestTitle(AppLocalizations l10n, LibraryArtistView view) =>
      view.albums.length > 1 ? l10n.libraryArtistNewestAlbum : l10n.trackAlbum;

  List<Widget> _phoneLead(BuildContext context, LibraryArtistView view) {
    final l10n = context.l10n;
    final m = _alone;
    final margin = _phoneMargin(context);
    final side = EdgeInsets.symmetric(horizontal: margin);
    // Without albums to show under them, the page lists every song itself.
    final all = view.albums.length <= 1;
    final songs = all ? _queue : view.top(4);
    final extent = ArtistSongRow.heightOf(context, m);
    return [
      if (view.newest case final newest?)
        SliverPadding(
          padding: side,
          sliver: SliverToBoxAdapter(
            child: _rest(
              2,
              _newestCard(context, newest, label: _newestTitle(l10n, view)),
            ),
          ),
        ),
      SliverPadding(
        padding: EdgeInsets.fromLTRB(
          margin,
          view.newest == null ? 0 : 26,
          margin,
          6,
        ),
        sliver: SliverToBoxAdapter(
          child: _rest(
            3,
            ArtistHeading(
              _songsTitle(l10n, view),
              size: m.heading,
              onOpen: all ? null : _openSongs,
            ),
          ),
        ),
      ),
      SliverPadding(
        padding: side,
        sliver: SliverFixedExtentList.builder(
          itemCount: songs.length,
          itemExtent: extent,
          itemBuilder: (context, index) => _rest(
            math.min(4 + index, 12),
            _songRow(
              songs[index],
              m,
              last: index == songs.length - 1,
              bleed: margin,
            ),
          ),
        ),
      ),
    ];
  }

  /// The newest album beside the first songs, in as many columns as fit.
  List<Widget> _wideLead(BuildContext context, LibraryArtistView view) {
    final l10n = context.l10n;
    final desktop = isDesktopPlatform;
    // A computer lists an only album with its songs right below.
    final alone = desktop && view.albums.length == 1 && _onlyAlbums(view);
    final newest = alone ? null : view.newest;
    final below = desktop ? 10.0 : 12.0;
    Widget gap(double height) =>
        SliverToBoxAdapter(child: SizedBox(height: height));
    return [
      gap(desktop ? 20 : 22),
      if (!alone)
        SliverToBoxAdapter(
          child: _measured((context, m, width) {
            // Beside the card in the pane's narrowest form too, or under it.
            bool stacks(double width) =>
                newest != null && width - 2 * m.margin < 540;
            double roomIn(double width, ArtistMeasures m) =>
                width -
                2 * m.margin -
                (newest == null || stacks(width) ? 0 : m.cardWidth + m.cardGap);
            int columnsIn(double room, ArtistMeasures m) =>
                ArtistMeasures.columnsIn(
                  room,
                  m.songWidth,
                  m.columnGap,
                ).clamp(1, 3);
            final besideWidth = widget.pane?.besideWidth ?? _size.width;
            final besideRoom = roomIn(besideWidth, _beside);
            final aloneRoom = roomIn(_size.width, _alone);
            final before = columnsIn(besideRoom, _beside);
            final after = columnsIn(aloneRoom, _alone);
            double columnOf(double room, int columns, ArtistMeasures m) =>
                (room - m.columnGap * (columns - 1)) / columns;
            final t = _full;
            final column = lerpDouble(
              columnOf(besideRoom, before, _beside),
              columnOf(aloneRoom, after, _alone),
              t,
            )!;
            final columns = t <= 0
                ? before
                : t >= 1
                ? after
                : math.max(before, after);
            final rows = math.max(before, after) > 1 ? 3 : 4;
            final songs = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ArtistHeading(
                  _songsTitle(l10n, view),
                  size: m.heading,
                  onOpen: _openSongs,
                ),
                SizedBox(height: below - 4),
                ArtistSongColumns(
                  songs: view.top(rows * 3),
                  rows: rows,
                  columns: columns,
                  width: math.max(0, column),
                  gap: m.columnGap,
                  rowHeight: ArtistSongRow.heightOf(context, m),
                  clips: t > 0 && t < 1,
                  row: (song, {required last}) =>
                      _songRow(song, m, last: last, bleed: 8),
                ),
              ],
            );
            final card = newest == null
                ? null
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ArtistHeading(_newestTitle(l10n, view), size: m.heading),
                      SizedBox(height: below),
                      _newestCard(context, newest),
                    ],
                  );
            return Padding(
              padding: EdgeInsets.symmetric(horizontal: m.margin),
              child: card == null
                  ? _rest(2, songs)
                  : stacks(width)
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _rest(2, card),
                        const SizedBox(height: 24),
                        _rest(3, songs),
                      ],
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(width: m.cardWidth, child: _rest(2, card)),
                        SizedBox(width: m.cardGap),
                        Expanded(child: _rest(3, songs)),
                      ],
                    ),
            );
          }),
        ),
      if (desktop && _albums.isNotEmpty) ...[
        gap(alone ? 0 : 26),
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: _alone.margin),
            child: _rest(
              4,
              ArtistHeading(l10n.searchAlbums, size: _alone.heading),
            ),
          ),
        ),
        gap(12),
      ],
    ];
  }

  Widget _albumTile(
    BuildContext context,
    ArtistAlbumSection section,
    double side, {
    required String? detail,
  }) => ArtistAlbumTile(
    album: section.album,
    detail: detail,
    side: side,
    onOpen: () => openLibraryAlbum(context, section.album),
    onMenu: (position) => _showAlbumMenu(context, section, position),
  );

  List<Widget> _albumGrid(BuildContext context, LibraryArtistView view) {
    final wide = _wide;
    final heading = SliverToBoxAdapter(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          wide ? _alone.margin : _phoneMargin(context),
          26,
          wide ? _alone.margin : _phoneMargin(context),
          wide ? 12 : 14,
        ),
        child: _rest(
          5,
          ArtistHeading(context.l10n.searchAlbums, size: _alone.heading),
        ),
      ),
    );
    int columnsOf(double width, ArtistMeasures m) =>
        ArtistMeasures.columnsIn(width, m.albumWidth, m.albumGap);
    // The covers move once, to where the page will have them.
    final int columns;
    if (wide) {
      final pane = widget.pane;
      columns = pane == null || pane.full
          ? columnsOf(_size.width - 2 * _alone.margin, _alone)
          : columnsOf(pane.besideWidth - 2 * _beside.margin, _beside);
    } else {
      columns = math.max(
        2,
        columnsOf(_size.width - 2 * _phoneMargin(context), _alone),
      );
    }
    Widget tile(ArtistAlbumSection section, double side) =>
        _albumTile(context, section, side, detail: section.year?.toString());
    final margin = EdgeInsets.symmetric(
      horizontal: wide ? _alone.margin : _phoneMargin(context),
    );
    if (_albums.length <= ArtistAlbumWall.most) {
      return [
        heading,
        SliverPadding(
          padding: margin,
          sliver: SliverToBoxAdapter(
            child: _rest(
              6,
              ArtistAlbumWall(
                sections: _albums,
                columns: columns,
                gap: _alone.albumGap,
                tile: tile,
              ),
            ),
          ),
        ),
      ];
    }
    final caption = ArtistAlbumTile.captionOf(context);
    return [
      heading,
      SliverPadding(
        padding: margin,
        sliver: SliverLayoutBuilder(
          builder: (context, constraints) {
            final side =
                (constraints.crossAxisExtent -
                    _alone.albumGap * (columns - 1)) /
                columns;
            return SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                crossAxisSpacing: _alone.albumGap,
                mainAxisSpacing: ArtistAlbumWall.rowGap,
                mainAxisExtent: math.max(1, side) + caption,
              ),
              itemCount: _albums.length,
              itemBuilder: (context, index) => tile(_albums[index], side),
            );
          },
        ),
      ),
    ];
  }

  Widget _appearsOn(BuildContext context, LibraryArtistView view, int turn) {
    final margin = _wide ? _alone.margin : _phoneMargin(context);
    return SliverToBoxAdapter(
      child: _rest(
        turn,
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(margin, 26, margin, 12),
              child: ArtistHeading(
                context.l10n.libraryArtistAppearsOn,
                size: _alone.heading,
              ),
            ),
            ArtistAlbumRow(
              sections: view.appearsOn,
              margin: margin,
              tile: (section, side) => _albumTile(
                context,
                section,
                side,
                detail: section.album.artist,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _foot(BuildContext context, LibraryArtistView view) {
    final l10n = context.l10n;
    final minutes = (view.duration.inSeconds / 60).round();
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 26, 20, 0),
        child: Text(
          [
            l10n.queueTrackCount(view.songCount),
            if (minutes >= 60)
              l10n.listeningStatsHoursMinutes(minutes ~/ 60, minutes % 60)
            else if (minutes > 0)
              l10n.listeningStatsMinutes(minutes),
          ].join(', '),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: isDesktopPlatform ? 13 : 15,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// An artist's name in one line of [width]: a little smaller where it is
/// long, and in two lines where that is not enough.
class _ArtistName extends StatelessWidget {
  const _ArtistName(
    this.name, {
    required this.size,
    required this.width,
    this.centered = false,
  });

  final String name;
  final double size;
  final double width;
  final bool centered;

  @override
  Widget build(BuildContext context) {
    TextStyle styleAt(double size) => TextStyle(
      fontSize: size,
      height: 1.16,
      letterSpacing: -0.024 * size,
      fontWeight: FontWeight.w700,
      color: Theme.of(context).colorScheme.onSurface,
    );
    final painter = TextPainter(
      text: TextSpan(
        text: name,
        style: DefaultTextStyle.of(context).style.merge(styleAt(size)),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final least = size * 0.7;
    final fitted = painter.width <= width
        ? size
        : math.max(least, size * width / painter.width - 0.5);
    painter.dispose();
    return Semantics(
      header: true,
      child: Text(
        name,
        maxLines: fitted <= least ? 2 : 1,
        overflow: TextOverflow.ellipsis,
        textAlign: centered ? TextAlign.center : TextAlign.start,
        style: styleAt(fitted),
      ),
    );
  }
}
