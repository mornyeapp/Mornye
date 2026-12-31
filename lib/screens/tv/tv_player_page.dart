import 'dart:async';
import 'dart:math' as math;

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/clickable_metadata.dart' show pushPage;
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/controllers/player_track_navigation.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/transcript_provider.dart';
import 'package:mornye/screens/equalizer_screen.dart';
import 'package:mornye/utils/playback_seek_preview.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/queue_entry_menu.dart';
import 'package:mornye/widgets/lyrics_finder/lyrics_finder.dart';
import 'package:mornye/widgets/lyrics_screen_awake.dart';
import 'package:mornye/widgets/playback_gain_sheet.dart';
import 'package:mornye/widgets/playback_tempo_sheet.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/player_collection_actions.dart';
import 'package:mornye/widgets/player_details_sheet.dart';
import 'package:mornye/widgets/player_kinds/player_chapters_sheet.dart';
import 'package:mornye/widgets/player_kinds/player_kind_actions.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/player_kinds/player_kind_widgets.dart';
import 'package:mornye/widgets/player_kinds/player_sleep_timer.dart';
import 'package:mornye/widgets/player_kinds/player_transcript.dart';
import 'package:mornye/widgets/player_kinds/player_transcript_options.dart'
    show transcriptItemOf;
import 'package:mornye/widgets/player_lyrics_section.dart';
import 'package:mornye/widgets/player_playback_controls.dart';
import 'package:mornye/widgets/radio/radio_station_logo.dart';
import 'package:mornye/widgets/tv/tv_cells.dart';
import 'package:mornye/widgets/tv/tv_controls.dart';
import 'package:mornye/widgets/tv/tv_item.dart';
import 'package:mornye/widgets/tv/tv_page_route.dart';
import 'package:mornye/widgets/tv/tv_room.dart';
import 'package:mornye/widgets/tv_navigation.dart';

/// What the player shows of a song that is only starting.
typedef TvPlayerIntro = ({
  String title,
  String subtitle,
  String? cover,
  Widget Function(BuildContext context, double size) art,

  /// Whether [art] is the song's own cover, not its playlist's or artist's.
  bool own,
});

/// Opens the player over everything. [from] is where the cover is now, and
/// [starting] is the playback just asked for, which [intro] stands in for.
/// Null when another app is the player.
TvPageRoute<void>? openTvPlayer(
  BuildContext context, {
  ValueGetter<Rect?>? from,
  Future<void>? starting,
  TvPlayerIntro? intro,
}) {
  final container = ProviderScope.containerOf(context, listen: false);
  if (!container.read(playerUiEnabledProvider)) return null;
  final tone = TvRoom.maybeToneOf(context)?.value;
  return pushTvPage<void>(
    context,
    (_) => TvRoom(
      initial: tone,
      child: TvPlayerPage(starting: starting, intro: intro),
    ),
    from: from,
    root: true,
    wall: false,
  );
}

/// The player: the cover, and beside it the lyrics or what comes next. The
/// controls come with the first key and leave again by themselves.
class TvPlayerPage extends ConsumerStatefulWidget {
  const TvPlayerPage({super.key, this.starting, this.intro});

  final Future<void>? starting;
  final TvPlayerIntro? intro;

  @override
  ConsumerState<TvPlayerPage> createState() => _TvPlayerPageState();
}

class _TvPlayerPageState extends ConsumerState<TvPlayerPage>
    with SingleTickerProviderStateMixin {
  static const _coverSize = 320.0;

  /// How long the controls stay after the last key.
  static const _stay = Duration(seconds: 5);

  final _metadata = PlayerMetadataController();
  final _seekPreview = PlaybackSeekPreview();
  final _plainScroll = ScrollController();
  final _listKey = GlobalKey<TvCellsState>();

  /// Holds the remote while the controls are away.
  final _rest = FocusNode(debugLabel: 'TV player');
  final _play = FocusNode(debugLabel: 'TV player play');
  final _bar = FocusNode(debugLabel: 'TV player timeline');
  final _list = FocusNode(debugLabel: 'TV player list');
  FocusNode? _lastControl;

  late final _wake = AnimationController(vsync: this);
  late Animation<double> _awakeness = _wake;
  bool _awake = false;
  Timer? _sleep;

  /// Whether the list shows although there are lyrics.
  bool _wantsList = false;
  bool _starting = false;

  /// The cover the intro stands for, once its song plays.
  String? _introArt;
  bool _introDone = false;

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_sawKey);
    _metadata.addListener(_metadataChanged);
    ref.listenManual<MediaItem?>(
      currentMediaItemProvider.select((state) => state.value),
      _itemChanged,
      fireImmediately: true,
    );
    ref.listenManual(playbackPlayingProvider, (_, playing) => _keepAwake());
    if (widget.starting case final starting?) {
      _starting = true;
      starting.whenComplete(() async {
        // The player reports the song a moment after it was handed over.
        await Future<void>.delayed(const Duration(milliseconds: 1200));
        if (!mounted) return;
        setState(() => _starting = false);
        _closeWhenEmpty();
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final move = tvMove(context);
    _wake.duration = move.duration;
    _awakeness = CurvedAnimation(
      parent: _wake,
      curve: move.curve,
      reverseCurve: move.curve.flipped,
    );
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_sawKey);
    _sleep?.cancel();
    _wake.dispose();
    _metadata.dispose();
    _seekPreview.dispose();
    _plainScroll.dispose();
    for (final node in [_rest, _play, _bar, _list]) {
      node.dispose();
    }
    super.dispose();
  }

  void _metadataChanged() {
    if (mounted) setState(() {});
  }

  void _itemChanged(MediaItem? was, MediaItem? item) {
    if (was?.id != item?.id) {
      unawaited(
        _metadata.load(
          mediaKindOf(item).isSong ? item : null,
          inspectUnresolvedContentUri: true,
        ),
      );
      _seekPreview.reset();
      if (was != null) {
        _listKey.currentState?.moveTo(0, animate: false);
        // The intro's own song may only now be the one that plays.
        if (_introArt case final art? when art != item?.artUri?.toString()) {
          _introDone = true;
        }
      }
    }
    if (item == null) {
      WidgetsBinding.instance
        ..ensureVisualUpdate()
        ..addPostFrameCallback((_) => _closeWhenEmpty());
    }
  }

  /// Leaves once nothing plays any more.
  void _closeWhenEmpty() {
    if (!mounted || _starting) return;
    if (ref.read(currentMediaItemProvider).value != null) return;
    if (ModalRoute.of(context) case final route? when route.isActive) {
      final navigator = Navigator.of(context);
      route.isCurrent ? navigator.pop() : navigator.removeRoute(route);
    }
  }

  bool get _inSight => ModalRoute.of(context)?.isCurrent ?? true;

  /// Every key keeps the controls, whatever takes it.
  bool _sawKey(KeyEvent event) {
    if (mounted && _awake && _inSight) _keepAwake();
    return false;
  }

  void _keepAwake() {
    if (!_awake) return;
    _sleep?.cancel();
    _sleep = Timer(_stay, _fallAsleep);
  }

  void _fallAsleep() {
    if (!mounted || !_awake) return;
    // They stay while paused, in the list, and under a menu.
    if (!ref.read(playbackPlayingProvider) || _list.hasFocus) return;
    if (!_inSight) return _keepAwake();
    setState(() => _awake = false);
    _wake.reverse();
    // It may take the focus only once the controls have let go of it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_awake) _rest.requestFocus();
    });
  }

  void _wakeUp({FocusNode? focus}) {
    if (!_awake) {
      setState(() => _awake = true);
      _wake.forward();
    }
    _keepAwake();
    WidgetsBinding.instance
      ..ensureVisualUpdate()
      ..addPostFrameCallback((_) {
        if (mounted) (focus ?? _play).requestFocus();
      });
  }

  void _togglePlay() => unawaited(
    ref
        .read(musicPlayerControllerProvider)
        .togglePlayPause(ref.read(playbackPlayingProvider)),
  );

  KeyEventResult _onRestKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final step = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowDown => 1,
      LogicalKeyboardKey.arrowUp => -1,
      LogicalKeyboardKey.arrowLeft || LogicalKeyboardKey.arrowRight => 0,
      _ => null,
    };
    if (step == null) return KeyEventResult.ignored;
    // Lyrics without timing are turned by hand.
    if (step != 0 && _plainScroll.hasClients) {
      final position = _plainScroll.position;
      final to = (position.pixels + step * 140).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      if (to != position.pixels) {
        _plainScroll.animateTo(
          to,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
        return KeyEventResult.handled;
      }
    }
    _wakeUp();
    return KeyEventResult.handled;
  }

  /// From the buttons up to the list and down to the timeline.
  KeyEventResult _onControlKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowUp:
        _lastControl = node;
        if (_list.context != null) _list.requestFocus();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowDown:
        _lastControl = node;
        if (_bar.context != null) _bar.requestFocus();
        return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _toControls() {
    final last = _lastControl;
    (last?.context != null ? last! : _play).requestFocus();
  }

  KeyEventResult _onListKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    return switch (event.logicalKey) {
      LogicalKeyboardKey.arrowLeft || LogicalKeyboardKey.arrowDown => () {
        _toControls();
        _keepAwake();
        return KeyEventResult.handled;
      }(),
      _ => KeyEventResult.ignored,
    };
  }

  void _showMore(BuildContext button, MediaItem item) {
    final l10n = context.l10n;
    final kind = mediaKindOf(item);
    final controller = ref.read(musicPlayerControllerProvider);
    final scheme = Theme.of(context).colorScheme;
    final album = (item.album ?? '').trim();
    final artist = (item.artist ?? '').trim();
    final favorite = playerStationFavoriteProvider(
      mediaCollectionOf(item) ?? item.id,
    );
    showContextMenu(
      button,
      position: tvWindowRect(button)?.center ?? Offset.zero,
      subject: MenuSubject(
        title: item.title,
        subtitle: playerSubtitle(context, ref, item, listen: false),
        art: item.artUri?.toString(),
        icon: kind.isLive ? Icons.radio : Icons.music_note,
      ),
      groups: [
        if (kind.isSong) ...[
          [
            ContextMenuAction(
              icon: Icons.playlist_add,
              label: l10n.collectionAddToPlaylist,
              kind: MenuKind.addToPlaylist,
              onSelected: () => addPlayerItemToPlaylist(context, ref, item),
            ),
          ],
          [
            if (album.isNotEmpty)
              ContextMenuAction(
                icon: Icons.album_outlined,
                label: l10n.homeGoToAlbum,
                onSelected: () => openPlayingAlbum(
                  context,
                  ref,
                  mediaItem: item,
                  source: item.extras?['source']?.toString() ?? '',
                ),
              ),
            if (artist.isNotEmpty)
              ContextMenuAction(
                icon: Icons.person_outline,
                label: l10n.mornyeGoToArtist,
                onSelected: () => openPlayingArtist(context, ref, item),
              ),
          ],
        ],
        if (kind.isLive)
          [
            ContextMenuAction(
              icon: ref.read(favorite) ? Icons.favorite : Icons.favorite_border,
              label: ref.read(favorite)
                  ? l10n.playerStationRemove
                  : l10n.playerStationAdd,
              onSelected: () => togglePlayerStationFavorite(context, ref, item),
            ),
          ],
        if (kind == MediaKind.episode)
          [
            ContextMenuAction(
              icon: Icons.check_circle_outline,
              label: l10n.playerMarkPlayed,
              onSelected: () => markPlayerEpisodePlayed(context, ref, item),
            ),
            ContextMenuAction(
              icon: Icons.podcasts,
              label: l10n.playerGoToShow,
              onSelected: () => openPlayerShow(context, ref, item),
            ),
          ],
        if (kind == MediaKind.book)
          [
            ContextMenuAction(
              icon: Icons.bookmark_outline,
              label: l10n.playerAddBookmark,
              onSelected: () => addPlayerBookmark(context, ref, item),
            ),
            ContextMenuAction(
              icon: Icons.menu_book,
              label: l10n.playerGoToBook,
              onSelected: () => openPlayerBook(context, ref, item),
            ),
          ],
        [
          if (ref.read(sleepTimerAvailableProvider))
            ContextMenuAction(
              icon: Icons.bedtime_outlined,
              label: l10n.nowPlayingSleepTimer,
              onSelected: () => showPlayerSleepTimerSheet(
                context,
                controller,
                scheme,
                kind: kind,
                chapters: ref.read(playerChaptersProvider).isNotEmpty,
              ),
            ),
          if (!kind.isLive)
            ContextMenuAction(
              icon: Icons.speed,
              label: kind.isSpoken
                  ? l10n.playbackTempoSpeed
                  : l10n.playbackTempoTitle,
              onSelected: () => showPlaybackTempoSheet(context),
            ),
          ContextMenuAction(
            icon: Icons.equalizer,
            label: l10n.equalizerTitle,
            onSelected: () =>
                pushPage<void>(context, (_) => const EqualizerScreen()),
          ),
          if (!kind.isLive)
            ContextMenuAction(
              icon: Icons.trending_up,
              label: l10n.playbackGainTitle,
              onSelected: () => showPlaybackGainSheet(context),
            ),
        ],
        if (kind.isSong)
          [
            if (_metadata.canSearchOnline && !_metadata.instrumental)
              ContextMenuAction(
                icon: Icons.manage_search,
                label: l10n.selectionFindLyrics,
                onSelected: () => choosePlayerLyrics(context, _metadata),
              ),
            ContextMenuAction(
              icon: Icons.info_outline,
              label: l10n.nowPlayingDetails,
              onSelected: () => showPlayerDetailsSheet(
                context,
                scheme,
                metadata: _metadata,
                mediaItem: item,
              ),
            ),
          ],
      ],
    );
  }

  /// Whether there are words to show beside the cover of [item].
  bool _hasWords(MediaItem? item) {
    final kind = mediaKindOf(item);
    if (item == null || kind.isLive) return false;
    if (kind.isSpoken) {
      final words = ref.watch(transcriptProvider(transcriptItemOf(item)));
      return words.value?.isEmpty == false;
    }
    return !_metadata.lyrics.isEmpty;
  }

  Widget _art(BuildContext context, MediaItem? item) {
    final intro = widget.intro;
    final source = item?.artUri?.toString();
    if (intro != null && !_introDone) {
      if (!_starting && intro.own) _introArt ??= source;
      if (_starting || item == null || intro.own && source == _introArt) {
        return KeyedSubtree(
          key: const ValueKey('intro'),
          child: intro.art(context, _coverSize),
        );
      }
    }
    if (item != null && mediaKindOf(item).isLive) {
      return RadioStationArtwork(
        key: ValueKey(item.id),
        station: playerStationOf(ref, item),
        size: _coverSize,
        borderRadius: BorderRadius.zero,
      );
    }
    return PlayerArtwork(
      key: ValueKey(source),
      artUri: source,
      colorScheme: Theme.of(context).colorScheme,
      cacheWidth: PlayerArtwork.transitionCacheWidth(context),
      iconSize: 96,
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = ref.watch(
      currentMediaItemProvider.select((state) => state.value),
    );
    final intro = widget.intro;
    // The song before still plays while the one asked for is starting.
    final stands =
        intro != null &&
        _starting &&
        (item == null || item.title != intro.title);
    final kind = stands ? MediaKind.song : mediaKindOf(item);
    final words = !stands && _hasWords(item);
    final chapters = kind.isSpoken
        ? ref.watch(playerChaptersProvider)
        : const <MediaChapter>[];
    final queue = stands || item == null
        ? const <MediaItem>[]
        : ref.watch(playQueueProvider).value ?? const <MediaItem>[];
    final index = ref.watch(currentQueueIndexProvider);
    final next = kind.isLive || index < 0 || index + 1 >= queue.length
        ? const <MediaItem>[]
        : queue.sublist(index + 1);
    final showsWords = words && !_wantsList;
    final hasList = !showsWords && (chapters.isNotEmpty || next.isNotEmpty);
    final timeline = !stands && !kind.isLive;
    final route = ModalRoute.of(context);
    final wall = route is TvPageRoute
        ? FadeTransition(
            opacity: route.animation!.drive(
              CurveTween(curve: const Interval(0, 0.35)),
            ),
            child: const TvRoomWall(),
          )
        : const TvRoomWall();
    final fade = tvFade(context);
    return PopScope(
      canPop: !hasList || !_awake,
      onPopInvokedWithResult: (popped, _) {
        if (popped) return;
        // Back in the list returns to the buttons first.
        _list.hasFocus ? _toControls() : Navigator.of(context).pop();
      },
      child: TvRoomTint(
        cover: stands ? intro.cover : item?.artUri?.toString() ?? intro?.cover,
        deep: true,
        child: LyricsScreenAwake(
          visible: showsWords,
          child: Stack(
            fit: StackFit.expand,
            children: [
              wall,
              // Holds the remote while no control shows.
              ExcludeFocus(
                excluding: _awake,
                child: TvFocusable(
                  focusNode: _rest,
                  autofocus: true,
                  drawsFocus: true,
                  onKeyEvent: _onRestKey,
                  onPressed: () {
                    _wakeUp();
                    _togglePlay();
                  },
                  onMenu: _wakeUp,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _wakeUp,
                  ),
                ),
              ),
              Positioned(
                left: 480,
                top: 0,
                right: 48,
                bottom: 0,
                child: TvArrive(
                  shift: const Offset(0, 40),
                  child: AnimatedSwitcher(
                    duration: fade.duration,
                    switchInCurve: fade.curve,
                    layoutBuilder: (current, previous) => Stack(
                      fit: StackFit.expand,
                      children: [...previous, ?current],
                    ),
                    child: showsWords
                        ? _Words(
                            key: const ValueKey('words'),
                            spoken: kind.isSpoken,
                            metadata: _metadata,
                            seekPreview: _seekPreview,
                            scroll: _plainScroll,
                            awakeness: _awakeness,
                          )
                        : hasList
                        ? _NextList(
                            key: ValueKey(chapters.isNotEmpty),
                            listKey: _listKey,
                            focusNode: _list,
                            active: _awake,
                            onKeyEvent: _onListKey,
                            chapters: chapters,
                            queue: next,
                            first: index + 1,
                          )
                        : const SizedBox.shrink(key: ValueKey('none')),
                  ),
                ),
              ),
              Positioned(
                left: 96,
                top: 58,
                child: _Moves(
                  animation: _awakeness,
                  scale: 244 / _coverSize,
                  child: TvTravelCover(
                    child: TvPicture(
                      size: _coverSize,
                      child: AnimatedSwitcher(
                        duration: fade.duration,
                        layoutBuilder: (current, previous) => Stack(
                          fit: StackFit.expand,
                          children: [...previous, ?current],
                        ),
                        child: _art(context, item),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 96,
                top: 396,
                width: 364,
                child: _Moves(
                  animation: _awakeness,
                  shift: const Offset(0, -80),
                  child: TvArrive(
                    shift: const Offset(0, 24),
                    child: _Titles(
                      title: stands ? intro.title : item?.title ?? '',
                      subtitle: stands
                          ? intro.subtitle
                          : item == null
                          ? ''
                          : playerSubtitle(context, ref, item),
                      live: kind.isLive,
                    ),
                  ),
                ),
              ),
              if (timeline)
                Positioned(
                  left: 96,
                  right: 96,
                  top: 484,
                  child: _Moves(
                    animation: _awakeness,
                    shift: const Offset(0, -16),
                    from: 0.55,
                    child: TvArrive(
                      shift: Offset.zero,
                      child: _Timeline(
                        focusNode: _bar,
                        active: _awake,
                        awakeness: _awakeness,
                        length: item?.duration ?? Duration.zero,
                        preview: _seekPreview,
                        onUp: _toControls,
                        onPressed: _togglePlay,
                      ),
                    ),
                  ),
                ),
              Positioned(
                left: 96,
                top: 406,
                child: _Moves(
                  animation: _awakeness,
                  shift: const Offset(0, -4),
                  start: const Offset(0, 24),
                  from: 0,
                  child: ExcludeFocus(
                    excluding: !_awake,
                    child: IgnorePointer(
                      ignoring: !_awake,
                      child: ExcludeSemantics(
                        excluding: !_awake,
                        child: item == null || stands
                            ? const SizedBox.shrink()
                            : _Controls(
                                item: item,
                                kind: kind,
                                chapters: chapters.isNotEmpty,
                                play: _play,
                                onKeyEvent: _onControlKey,
                                showsWords: words ? showsWords : null,
                                onView: () =>
                                    setState(() => _wantsList = !_wantsList),
                                onMore: _showMore,
                              ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Moves [child] as the controls come: by [shift] or to [scale] from its top
/// left corner, and from the opacity [from] to whole.
class _Moves extends StatelessWidget {
  const _Moves({
    required this.animation,
    this.shift = Offset.zero,
    this.start = Offset.zero,
    this.scale = 1,
    this.from = 1,
    required this.child,
  });

  final Animation<double> animation;
  final Offset start;
  final Offset shift;
  final double scale;
  final double from;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final moved = AnimatedBuilder(
      animation: animation,
      child: RepaintBoundary(child: child),
      builder: (context, child) {
        final t = animation.value;
        final place = Offset.lerp(start, shift, t)!;
        final size = 1 + (scale - 1) * t;
        return Transform(
          transform: Matrix4.translationValues(place.dx, place.dy, 0)
            ..scaleByDouble(size, size, 1, 1),
          child: child,
        );
      },
    );
    if (from == 1) return moved;
    return FadeTransition(
      opacity: animation.drive(Tween(begin: from, end: 1.0)),
      child: moved,
    );
  }
}

class _Titles extends StatelessWidget {
  const _Titles({
    required this.title,
    required this.subtitle,
    required this.live,
  });

  final String title;
  final String subtitle;
  final bool live;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final large = tvText(context, 32, height: 39, weight: FontWeight.w700);
      final painter = TextPainter(
        text: TextSpan(text: title, style: large),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      final fits = painter.width <= constraints.maxWidth;
      painter.dispose();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            maxLines: fits ? 1 : 2,
            overflow: TextOverflow.ellipsis,
            // A long name takes two smaller lines in the same place.
            style: fits
                ? large
                : tvText(context, 24, height: 28, weight: FontWeight.w700),
          ),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: tvText(
              context,
              fits ? 20 : 18,
              height: fits ? 27 : 24,
              color: TvInk.of(context).quiet,
            ),
          ),
        ],
      );
    },
  );
}

/// The lyrics or the transcript, which end under the controls while those
/// are there.
class _Words extends StatelessWidget {
  const _Words({
    super.key,
    required this.spoken,
    required this.metadata,
    required this.seekPreview,
    required this.scroll,
    required this.awakeness,
  });

  final bool spoken;
  final PlayerMetadataController metadata;
  final PlaybackSeekPreview seekPreview;
  final ScrollController scroll;
  final Animation<double> awakeness;

  @override
  Widget build(BuildContext context) {
    final ink = TvInk.of(context);
    final scheme = Theme.of(
      context,
    ).colorScheme.copyWith(onSurface: ink.on, onSurfaceVariant: ink.quiet);
    return Stack(
      fit: StackFit.expand,
      children: [
        // The remote moves the song, not the lines.
        ExcludeFocus(
          child: PrimaryScrollController(
            controller: scroll,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 27),
              child: spoken
                  ? PlayerTranscript(
                      seekPreview: seekPreview,
                      colorScheme: scheme,
                    )
                  : PlayerLyricsSection(
                      metadata: metadata,
                      seekPreview: seekPreview,
                      colorScheme: scheme,
                      isActive: true,
                    ),
            ),
          ),
        ),
        const Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: 96,
          child: _Shade(down: false),
        ),
        // The lines end above the time bar.
        const Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: 148,
          child: _Shade(down: true, solid: 0.42),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: 232,
          child: FadeTransition(
            opacity: awakeness,
            child: const _Shade(down: true, solid: 0.62),
          ),
        ),
      ],
    );
  }
}

/// The wall's own colour over the end of the lyrics.
class _Shade extends StatelessWidget {
  const _Shade({required this.down, this.solid = 0.3});

  final bool down;

  /// The part at the edge where nothing shows through.
  final double solid;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ValueListenableBuilder(
      valueListenable: TvRoom.toneOf(context),
      builder: (context, tone, _) => DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: down ? Alignment.bottomCenter : Alignment.topCenter,
            end: down ? Alignment.topCenter : Alignment.bottomCenter,
            stops: [0, solid, 1],
            colors: [
              tone.background,
              tone.background,
              tone.background.withValues(alpha: 0),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The chapters of what is spoken, or the songs that play next.
class _NextList extends ConsumerWidget {
  const _NextList({
    super.key,
    required this.listKey,
    required this.focusNode,
    required this.active,
    required this.onKeyEvent,
    required this.chapters,
    required this.queue,
    required this.first,
  });

  final GlobalKey<TvCellsState> listKey;
  final FocusNode focusNode;
  final bool active;
  final FocusOnKeyEventCallback onKeyEvent;
  final List<MediaChapter> chapters;
  final List<MediaItem> queue;

  /// The place of [queue]'s first song in the whole queue.
  final int first;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final ink = TvInk.of(context);
    final controller = ref.read(musicPlayerControllerProvider);
    final spoken = chapters.isNotEmpty;
    final playing = spoken ? ref.watch(playerChapterIndexProvider) : -1;
    return Stack(
      children: [
        Positioned(
          left: 14,
          top: 60,
          right: 0,
          child: Text(
            spoken ? l10n.playerChapters : l10n.nowPlayingUpNext,
            style: tvText(
              context,
              18,
              weight: FontWeight.w600,
              color: ink.quiet,
            ),
          ),
        ),
        Positioned(
          left: 0,
          top: 96,
          right: 0,
          height: 300,
          child: ExcludeFocus(
            excluding: !active,
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (rect) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0xFF000000),
                  Color(0xFF000000),
                  Color(0x00000000),
                ],
                stops: [0, 0.9, 1],
              ).createShader(rect),
              child: ClipRect(
                child: Focus(
                  canRequestFocus: false,
                  skipTraversal: true,
                  onKeyEvent: onKeyEvent,
                  child: TvCells(
                    key: listKey,
                    focusNode: focusNode,
                    count: spoken ? chapters.length : queue.length,
                    extent: 60,
                    padding: const EdgeInsets.only(bottom: 30),
                    labelOf: (index) => spoken
                        ? playerChapterTitle(l10n, chapters[index], index)
                        : '${queue[index].title}, ${queue[index].artist ?? ''}',
                    onOpen: (_, index) => unawaited(
                      spoken
                          ? controller.skipToChapter(index)
                          : controller.jumpTo(first + index),
                    ),
                    onMenu: spoken
                        ? null
                        : (cell, index) => showQueueEntryMenu(
                            cell,
                            ref,
                            item: queue[index],
                            index: first + index,
                            current: first - 1,
                            fixed:
                                !(ref.read(queueEditableProvider).value ??
                                    true),
                            position: tvWindowRect(cell)?.center ?? Offset.zero,
                          ),
                    builder: (context, index, focused) => spoken
                        ? TvRowCell(
                            focused: focused,
                            accent: index == playing,
                            title: playerChapterTitle(
                              l10n,
                              chapters[index],
                              index,
                            ),
                            trailing: formatPlayerClock(
                              chapters[index].start.inSeconds,
                            ),
                          )
                        : TvRowCell(
                            focused: focused,
                            title: queue[index].title,
                            subtitle: playerQueueSubtitle(
                              l10n,
                              ref,
                              queue[index],
                            ),
                            trailing: switch (queue[index].duration) {
                              final length? when length > Duration.zero =>
                                formatPlayerClock(length.inSeconds),
                              _ => '',
                            },
                            leading: TvPicture(
                              size: 44,
                              radius: 8,
                              child: PlayerArtwork(
                                artUri: queue[index].artUri?.toString(),
                                colorScheme: Theme.of(context).colorScheme,
                                cacheWidth: PlayerArtwork.miniCacheWidth,
                                iconSize: 20,
                              ),
                            ),
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The buttons of the song, episode or station that plays.
class _Controls extends ConsumerWidget {
  const _Controls({
    required this.item,
    required this.kind,
    required this.chapters,
    required this.play,
    required this.onKeyEvent,
    required this.showsWords,
    required this.onView,
    required this.onMore,
  });

  final MediaItem item;
  final MediaKind kind;
  final bool chapters;
  final FocusNode play;
  final FocusOnKeyEventCallback onKeyEvent;

  /// Whether the lyrics show, null without any.
  final bool? showsWords;
  final VoidCallback onView;
  final void Function(BuildContext button, MediaItem item) onMore;

  static const _speeds = [0.75, 1.0, 1.25, 1.5, 1.75, 2.0];
  static const _side = Size(60, 56);
  static const _small = Size(52, 52);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final controller = ref.read(musicPlayerControllerProvider);
    final playing = ref.watch(playbackPlayingProvider);
    final playButton = TvButton(
      focusNode: play,
      onKeyEvent: onKeyEvent,
      icon: playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
      tooltip: playing ? l10n.actionPause : l10n.tooltipPlay,
      size: const Size(84, 56),
      iconSize: 34,
      onPressed: () => unawaited(controller.togglePlayPause(playing)),
    );
    final more = Builder(
      builder: (button) => TvButton(
        onKeyEvent: onKeyEvent,
        filled: false,
        size: _small,
        icon: Icons.more_horiz,
        tooltip: l10n.updateMore,
        onPressed: () => onMore(button, item),
      ),
    );
    Widget button(
      IconData icon,
      String tooltip,
      VoidCallback onPressed, {
      bool on = false,
      bool side = false,
      Widget Function(Color color)? glyph,
    }) => TvButton(
      onKeyEvent: onKeyEvent,
      icon: icon,
      tooltip: tooltip,
      onPressed: onPressed,
      on: on,
      filled: side,
      size: side ? _side : _small,
      iconSize: side ? 30 : 25,
      glyph: glyph,
    );
    Widget mode(PlayerPlaybackMode mode) => Consumer(
      builder: (context, ref, _) {
        final state = watchPlaybackMode(context, ref, mode);
        return button(
          state.icon,
          state.tooltip,
          state.onPressed,
          on: state.selected,
        );
      },
    );
    final previous = button(
      Icons.skip_previous_rounded,
      playerPreviousTooltip(l10n, kind, chapters: chapters),
      () => unawaited(controller.previous()),
      side: true,
    );
    final next = button(
      Icons.skip_next_rounded,
      playerNextTooltip(l10n, kind, chapters: chapters),
      () => unawaited(controller.next()),
      side: true,
    );
    final view = switch (showsWords) {
      null => null,
      final shown => button(
        shown ? Icons.queue_music : Icons.lyrics_outlined,
        shown
            ? (kind.isSpoken && chapters
                  ? l10n.playerChapters
                  : l10n.nowPlayingUpNext)
            : kind.isSpoken
            ? l10n.nowPlayingTranscript
            : l10n.trackLyrics,
        onView,
      ),
    };
    final List<Widget> row;
    if (kind.isLive) {
      final id = mediaCollectionOf(item) ?? item.id;
      final favorite = ref.watch(playerStationFavoriteProvider(id));
      row = [
        playButton,
        const SizedBox(width: 22),
        button(
          favorite ? Icons.favorite : Icons.favorite_border,
          favorite ? l10n.playerStationRemove : l10n.playerStationAdd,
          () => togglePlayerStationFavorite(context, ref, item),
          on: favorite,
        ),
        const SizedBox(width: 8),
        more,
      ];
    } else if (kind.isSpoken) {
      final skip = watchSkipSeconds(ref);
      final speed = ref.watch(playerSpokenSpeedProvider);
      row = [
        button(
          Icons.replay,
          l10n.playerSkipBack(skip.back),
          () => unawaited(controller.skipBack()),
          side: true,
          glyph: (color) => SkipSecondsIcon(
            seconds: skip.back,
            forward: false,
            size: 32,
            color: color,
          ),
        ),
        const SizedBox(width: 8),
        playButton,
        const SizedBox(width: 8),
        button(
          Icons.replay,
          l10n.playerSkipForward(skip.forward),
          () => unawaited(controller.skipForward()),
          side: true,
          glyph: (color) => SkipSecondsIcon(
            seconds: skip.forward,
            forward: true,
            size: 32,
            color: color,
          ),
        ),
        const SizedBox(width: 22),
        button(
          Icons.speed,
          '${l10n.playbackTempoSpeed}, $speed',
          () => unawaited(
            controller.setCollectionSpeed(
              _speeds.firstWhere(
                (step) => step > speed + 0.01,
                orElse: () => _speeds.first,
              ),
            ),
          ),
          glyph: (color) => Text(
            '${speed.toStringAsFixed(speed * 10 % 1 == 0 ? 1 : 2)}×',
            style: tvText(
              context,
              16,
              weight: FontWeight.w700,
              color: color,
              figures: true,
            ),
          ),
        ),
        if (view != null) ...[const SizedBox(width: 8), view],
        const SizedBox(width: 8),
        more,
      ];
    } else {
      row = [
        previous,
        const SizedBox(width: 8),
        playButton,
        const SizedBox(width: 8),
        next,
        const SizedBox(width: 22),
        mode(PlayerPlaybackMode.shuffle),
        const SizedBox(width: 8),
        mode(PlayerPlaybackMode.repeat),
        const SizedBox(width: 8),
        PlayerItemLoved(
          item: item,
          builder: (context, loved) => button(
            loved ? Icons.favorite : Icons.favorite_border,
            loved ? l10n.songMenuLoved : l10n.songMenuLove,
            () => togglePlayerItemLoved(context, ref, item),
            on: loved,
          ),
        ),
        if (view != null) ...[const SizedBox(width: 8), view],
        const SizedBox(width: 8),
        more,
      ];
    }
    return SizedBox(
      height: 60,
      child: Row(mainAxisSize: MainAxisSize.min, children: row),
    );
  }
}

/// Where the song is. With the remote on it, left and right move through
/// the song, faster while held.
class _Timeline extends ConsumerStatefulWidget {
  const _Timeline({
    required this.focusNode,
    required this.active,
    required this.awakeness,
    required this.length,
    required this.preview,
    required this.onUp,
    required this.onPressed,
  });

  final FocusNode focusNode;
  final bool active;
  final Animation<double> awakeness;
  final Duration length;
  final PlaybackSeekPreview preview;
  final VoidCallback onUp;
  final VoidCallback onPressed;

  @override
  ConsumerState<_Timeline> createState() => _TimelineState();
}

class _TimelineState extends ConsumerState<_Timeline> {
  /// How long after the last step the player goes there.
  static const _settle = Duration(milliseconds: 350);

  bool _focused = false;
  int _held = 0;
  Object? _session;
  Timer? _commit;

  @override
  void dispose() {
    _commit?.cancel();
    super.dispose();
  }

  void _step(int way) {
    final length = widget.length;
    if (length <= Duration.zero) return;
    final preview = widget.preview;
    final Duration from = preview.value ?? ref.read(playbackPositionProvider);
    // A long episode takes longer steps the longer the key is held.
    final most = math.max(10, length.inSeconds ~/ 40);
    final step = _held < 6 ? 5 : math.min(most, 5 + (_held - 5) * 2);
    final to = Duration(
      milliseconds: (from.inMilliseconds + way * step * 1000).clamp(
        0,
        math.max(0, length.inMilliseconds - 1000),
      ),
    );
    final session = _session;
    if (session == null || preview.positionFor(session) == null) {
      _session = preview.begin(to);
    } else {
      preview.update(session, to);
    }
    _commit?.cancel();
    _commit = Timer(_settle, _go);
  }

  Future<void> _go() async {
    _commit?.cancel();
    _commit = null;
    final session = _session;
    if (session == null) return;
    _session = null;
    final to = widget.preview.positionFor(session);
    final preview = widget.preview;
    if (to != null) await ref.read(musicPlayerControllerProvider).seek(to);
    preview.end(session);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) {
      _held = 0;
      return KeyEventResult.ignored;
    }
    _held = event is KeyRepeatEvent ? _held + 1 : 0;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowLeft:
        _step(-1);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowRight:
        _step(1);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowUp:
        widget.onUp();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowDown:
        return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final ink = TvInk.of(context);
    final fade = tvFade(context);
    final clock = ref.watch(playbackPositionProvider);
    return ExcludeFocus(
      excluding: !widget.active,
      child: TvFocusable(
        focusNode: widget.focusNode,
        drawsFocus: true,
        onKeyEvent: _onKey,
        onFocusChange: (focused) {
          setState(() => _focused = focused);
          if (!focused) unawaited(_go());
        },
        onPressed: widget.onPressed,
        child: ValueListenableBuilder(
          valueListenable: widget.preview,
          builder: (context, moving, _) {
            final Duration position = moving ?? clock;
            final length = widget.length;
            final part = length <= Duration.zero
                ? 0.0
                : (position.inMilliseconds / length.inMilliseconds).clamp(
                    0.0,
                    1.0,
                  );
            final left = length - position;
            final times = tvText(
              context,
              15,
              height: 20,
              weight: FontWeight.w600,
              color: _focused ? ink.on : ink.quiet,
              figures: true,
            );
            return Semantics(
              container: true,
              slider: true,
              label: context.l10n.playbackSeekBar,
              value: formatPlayerClock(position.inSeconds),
              child: ExcludeSemantics(
                child: Column(
                  children: [
                    SizedBox(
                      height: 14,
                      child: Center(
                        child: AnimatedContainer(
                          duration: fade.duration,
                          curve: fade.curve,
                          height: _focused ? 10 : 6,
                          child: CustomPaint(
                            size: Size.infinite,
                            painter: _TimelinePainter(
                              part: part,
                              color: ink.on,
                              track: ink.on.withValues(alpha: 0.22),
                              direction: Directionality.of(context),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    FadeTransition(
                      opacity: widget.awakeness,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            formatPlayerClock(position.inSeconds),
                            style: times,
                          ),
                          if (length > Duration.zero)
                            Text(
                              '-${formatPlayerClock(math.max(0, left.inSeconds))}',
                              style: times,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _TimelinePainter extends CustomPainter {
  const _TimelinePainter({
    required this.part,
    required this.color,
    required this.track,
    required this.direction,
  });

  final double part;
  final Color color;
  final Color track;
  final TextDirection direction;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = Radius.circular(size.height / 2);
    final whole = RRect.fromRectAndRadius(Offset.zero & size, radius);
    canvas.drawRRect(whole, Paint()..color = track);
    final width = size.width * part;
    if (width <= 0) return;
    final rect = direction == TextDirection.rtl
        ? Rect.fromLTWH(size.width - width, 0, width, size.height)
        : Rect.fromLTWH(0, 0, width, size.height);
    canvas
      ..save()
      ..clipRRect(whole)
      ..drawRRect(RRect.fromRectAndRadius(rect, radius), Paint()..color = color)
      ..restore();
  }

  @override
  bool shouldRepaint(_TimelinePainter oldDelegate) =>
      part != oldDelegate.part ||
      color != oldDelegate.color ||
      track != oldDelegate.track ||
      direction != oldDelegate.direction;
}
