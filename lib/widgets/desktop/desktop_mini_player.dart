part of 'desktop_player_bar.dart';

/// Whether the window shows the mini player ([DesktopMiniPlayer]) in place
/// of the shell.
final desktopMiniPlayerOpen = ValueNotifier<bool>(false);

/// Whether the mini player shows the current lyric lines under the track.
final desktopMiniPlayerLyrics = ValueNotifier<bool>(false);

/// Whether the mini player fills its window, whatever size that is. A tiling
/// desktop picks the size itself, so once the runner has answered and the
/// window had time to follow, the panel stops waiting for its own.
ValueListenable<bool> get desktopMiniPlayerSettled => _miniPlayerSettled;
final _miniPlayerSettled = ValueNotifier<bool>(false);
Timer? _miniPlayerSettling;

/// Longer than a window takes to follow a runner that answers at once.
const _miniPlayerSettleTime = Duration(milliseconds: 300);

void _settleMiniPlayer() {
  _miniPlayerSettling?.cancel();
  _miniPlayerSettling = Timer(_miniPlayerSettleTime, () {
    _miniPlayerSettled.value = desktopMiniPlayerOpen.value;
  });
}

void _unsettleMiniPlayer() {
  _miniPlayerSettling?.cancel();
  _miniPlayerSettled.value = false;
}

const double _miniPlayerWidth = 360;
const double _miniPlayerHeight = 140;
const double _miniPlayerLyricsHeight = 108;

Size _miniPlayerSize({required bool lyrics}) => Size(
  _miniPlayerWidth,
  _miniPlayerHeight + (lyrics ? _miniPlayerLyricsHeight : 0),
);

/// The mini player's size in the app's logical pixels.
Size get desktopMiniPlayerSize =>
    _miniPlayerSize(lyrics: desktopMiniPlayerLyrics.value);

/// The scale of the app's logical pixels on the window, which the window's
/// size carries: at a larger Interface size the panel is larger too.
double _miniPlayerScale = 1;

/// Keeps the mini player's window as large as its content at [scale].
void followDesktopMiniPlayerScale(double scale) {
  if (scale == _miniPlayerScale) return;
  _miniPlayerScale = scale;
  if (desktopMiniPlayerOpen.value && !_miniPlayerBusy) {
    unawaited(_openMiniPlayerWindow(lyrics: desktopMiniPlayerLyrics.value));
  }
}

Future<bool> _openMiniPlayerWindow({required bool lyrics}) =>
    openDesktopMiniPlayerWindow(
      _miniPlayerSize(lyrics: lyrics) * _miniPlayerScale,
    );

bool _miniPlayerBusy = false;

/// Turns the window into the mini player, or back into the full window.
Future<void> toggleDesktopMiniPlayer() =>
    setDesktopMiniPlayer(open: !desktopMiniPlayerOpen.value);

/// Shrinks the window into a small panel that floats above other windows,
/// or returns it to its full size and place.
Future<void> setDesktopMiniPlayer({required bool open}) async {
  if (!desktopMiniPlayerSupported ||
      _miniPlayerBusy ||
      open == desktopMiniPlayerOpen.value) {
    return;
  }
  _miniPlayerBusy = true;
  try {
    if (open) {
      _unsettleMiniPlayer();
      desktopPlayerDismissed.value = false;
      desktopMiniPlayerOpen.value = true;
      final opened = await _openMiniPlayerWindow(
        lyrics: desktopMiniPlayerLyrics.value,
      );
      if (opened) {
        _settleMiniPlayer();
      } else {
        desktopMiniPlayerOpen.value = false;
      }
    } else {
      _unsettleMiniPlayer();
      // The shell fades back with the window's actual size. Keep both
      // surfaces mounted until AppKit finishes restoring the frame.
      await closeDesktopMiniPlayerWindow();
      desktopMiniPlayerOpen.value = false;
    }
  } finally {
    _miniPlayerBusy = false;
  }
}

/// Shows or hides the lyric lines, growing or shrinking the panel from its
/// top edge.
Future<void> _toggleMiniPlayerLyrics({required bool resize}) async {
  if (_miniPlayerBusy) return;
  if (!resize) {
    PageChoices.miniPlayerLyrics = desktopMiniPlayerLyrics.value =
        !desktopMiniPlayerLyrics.value;
    return;
  }
  _miniPlayerBusy = true;
  try {
    final show = !desktopMiniPlayerLyrics.value;
    if (show) desktopMiniPlayerLyrics.value = true;
    final resized = await _openMiniPlayerWindow(lyrics: show);
    desktopMiniPlayerLyrics.value = resized ? show : !show;
    if (resized) PageChoices.miniPlayerLyrics = show;
  } finally {
    _miniPlayerBusy = false;
  }
}

/// The mini player: the track, the transport and a thin progress bar, with
/// the current and next lyric lines below when they are on. The window
/// floats above other apps while it shows; dragging anywhere but a control
/// moves it.
///
/// Material takes the track's artwork scheme on `surfaceContainer`; Mornye
/// uses the dark Now Playing background.
class DesktopMiniPlayer extends ConsumerStatefulWidget {
  const DesktopMiniPlayer({
    super.key,
    this.metadataControllerFactory,
    this.fills = false,
    this.windowed = false,
  });

  final PlayerMetadataController Function()? metadataControllerFactory;

  /// Lays the parts out in the room there is. Otherwise they keep the
  /// panel's own size, so nothing in them moves while the window shrinks
  /// around them.
  final bool fills;

  /// Stands in for the shell in a window too low for a page, which keeps
  /// its frame: the window buttons stay free and nothing resizes the window.
  final bool windowed;

  /// The lowest room that holds the lyric lines under the track.
  static const double _lyricsMinHeight = 200;

  /// Room beyond this enlarges the parts rather than the space between them.
  static const Size _roomy = Size(520, 240);

  @override
  ConsumerState<DesktopMiniPlayer> createState() => _DesktopMiniPlayerState();
}

class _DesktopMiniPlayerState extends ConsumerState<DesktopMiniPlayer> {
  late final _metadata =
      widget.metadataControllerFactory?.call() ?? PlayerMetadataController();
  ProviderSubscription<AsyncValue<MediaItem?>>? _mediaItemSub;

  @override
  void initState() {
    super.initState();
    _mediaItemSub = ref.listenManual<AsyncValue<MediaItem?>>(
      currentMediaItemProvider,
      (previous, next) {
        if (previous?.value?.id == next.value?.id && previous != null) return;
        // A station or talk has no lyrics to read.
        final item = next.value;
        unawaited(
          _metadata.load(
            mediaKindOf(item).isSong ? item : null,
            inspectUnresolvedContentUri: true,
          ),
        );
      },
      fireImmediately: true,
    );
  }

  @override
  void dispose() {
    _mediaItemSub?.close();
    _metadata.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mediaItem = ref.watch(currentMediaItemProvider).value;
    if (context.isMornye) {
      final panel = _buildPanel(context, mediaItem);
      if (!widget.windowed || !desktopTitleBarColorFollowed) return panel;
      // The window buttons over the panel read on its own dark ground.
      return CoverSourceColorBuilder(
        imageSource: mediaItem?.artUri?.toString(),
        builder: (context, sourceColor) => DesktopTitleBarColor(
          layer: 2,
          color: mornyePlayerGradient(
            sourceColor,
            fullBleed: false,
          ).colors.first,
          child: panel,
        ),
      );
    }
    // Only the fill fades; moving the whole scheme rebuilt the panel on
    // every frame of a song change.
    return PlayerArtworkTheme(
      artUri: mediaItem?.artUri?.toString(),
      fadesSurfaceOnly: true,
      background: _barFill,
      child: Builder(
        builder: (context) {
          final panel = _buildPanel(context, mediaItem);
          return widget.windowed
              ? DesktopTitleBarColor(
                  layer: 2,
                  color: _barFill(Theme.of(context).colorScheme),
                  child: panel,
                )
              : panel;
        },
      ),
    );
  }

  Widget _buildPanel(BuildContext context, MediaItem? mediaItem) {
    final mornye = context.isMornye;
    final theme = mornye
        ? MornyeTheme.fromContext(context, brightness: Brightness.dark)
        : Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Theme(
      data: theme,
      child: Material(
        type: MaterialType.transparency,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (mornye)
              MornyePlayerBackground(artUri: mediaItem?.artUri)
            else
              PlayerArtworkSurface(surface: colorScheme.surfaceContainer),
            // Behind the content, so empty space and text drag the window
            // while the controls keep their clicks.
            Positioned.fill(
              child: DesktopWindowDragArea(
                frameless: !widget.windowed,
                zoomOnDoubleClick: widget.windowed,
              ),
            ),
            ValueListenableBuilder<bool>(
              valueListenable: desktopMiniPlayerLyrics,
              builder: (context, lyrics, _) => widget.fills
                  ? _fitted(context, mediaItem, lyrics: lyrics)
                  : ClipRect(
                      child: OverflowBox(
                        alignment: AlignmentDirectional.topStart,
                        minWidth: _miniPlayerWidth,
                        maxWidth: _miniPlayerWidth,
                        minHeight: _miniPlayerSize(lyrics: lyrics).height,
                        maxHeight: _miniPlayerSize(lyrics: lyrics).height,
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: _content(context, mediaItem, lyrics: lyrics),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  /// The panel's parts in the room there is: a row in a low window, a
  /// larger cover beside or above the controls in a higher one. Below the
  /// panel's own size everything shrinks together, so nothing is cut off.
  Widget _fitted(
    BuildContext context,
    MediaItem? mediaItem, {
    required bool lyrics,
  }) {
    final titleBar =
        widget.windowed &&
            (desktopOwnTitleBarFor(context) ||
                desktopTitleBarInContentFor(context))
        ? desktopTitleBarHeightFor(context)
        : 0.0;
    // Buttons at the right leave the cover its place in the corner; the
    // traffic lights sit over it, so there everything starts below them.
    final coverClear =
        desktopOwnTitleBarFor(context) &&
        Directionality.of(context) == TextDirection.ltr;
    return LayoutBuilder(
      builder: (context, constraints) {
        final room = constraints.biggest;
        if (room.isEmpty) return const SizedBox.shrink();
        var inset = math.max(0.0, titleBar - 12);
        var scale = math.min(
          1.0,
          math.min(
            room.width / _miniPlayerWidth,
            room.height / (_miniPlayerHeight + inset),
          ),
        );
        // A large window enlarges the text and buttons with the cover.
        if (scale == 1) {
          scale = math
              .min(
                room.width / DesktopMiniPlayer._roomy.width,
                room.height / DesktopMiniPlayer._roomy.height,
              )
              .clamp(1.0, 1.6);
          inset = math.max(0.0, titleBar / scale - 12);
        }
        final top = coverClear ? 0.0 : inset;
        final size = room / scale;
        return FittedBox(
          child: SizedBox.fromSize(
            size: size,
            child: Padding(
              padding: EdgeInsets.fromLTRB(12, 12 + top, 12, 12),
              child: _content(
                context,
                mediaItem,
                lyrics: lyrics,
                room: Size(size.width - 24, size.height - top - 24),
                inset: inset - top,
              ),
            ),
          ),
        );
      },
    );
  }

  /// The parts at the panel's own size, or arranged for [room], whose top
  /// [inset] only the cover may use.
  Widget _content(
    BuildContext context,
    MediaItem? mediaItem, {
    required bool lyrics,
    Size? room,
    double inset = 0,
  }) {
    final mornye = context.isMornye;
    final colorScheme = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    final song = mediaKindOf(mediaItem).isSong;
    final buttonStyle = IconButton.styleFrom(
      minimumSize: const Size.square(36),
      padding: const EdgeInsets.all(6),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    // The seek row and the space over it, under the cover and the controls.
    const seekHeight = 24.0;
    const rowHeight = 88.0;
    final linesFit =
        room == null ||
        room.height - inset >= DesktopMiniPlayer._lyricsMinHeight - 24;
    final showsLyrics = lyrics && song && linesFit;
    final width = room?.width ?? _miniPlayerWidth - 24;
    var row = rowHeight + inset;
    if (room != null && !showsLyrics) {
      row = math.max(row, room.height - seekHeight);
    }
    // An upright window puts the cover on top, a wide one beside the rest.
    final upright =
        room != null &&
        !showsLyrics &&
        row >= rowHeight + inset + 120 &&
        width < room.height * 1.1;
    // Beside the cover the transport and the two buttons keep their width.
    final cover = upright
        ? math.min(width, row - rowHeight - inset - 12)
        : math.min(
            row - 16,
            math.max(72.0, math.min(width * 0.4, width - 252)),
          );
    if (upright) row = rowHeight;
    final artwork = _Artwork(
      mediaItem: mediaItem,
      size: cover,
      radius: cover > 120 ? (mornye ? 10 : 20) : (mornye ? 8 : 12),
    );
    final title = mediaItem == null
        ? Text(
            l10n.desktopPlayerIdle,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          )
        : _TitleAndArtist(mediaItem: mediaItem);
    final expand = widget.windowed
        ? null
        : AppIconButton(
            key: const ValueKey('desktop-mini-player-expand'),
            tooltip: desktopTooltip(
              context,
              l10n.desktopMiniPlayerExpand,
              DesktopCommand.miniPlayer,
            ),
            iconSize: 20,
            style: buttonStyle,
            color: colorScheme.onSurfaceVariant,
            icon: AppIcon(
              mornye
                  ? CupertinoIcons.arrow_up_left_arrow_down_right
                  : Icons.open_in_full,
            ),
            onPressed: () => setDesktopMiniPlayer(open: false),
          );
    // A window too low for the lines has no switch for them, unless the
    // switch itself makes the window higher.
    final lyricsToggle = song && (linesFit || !widget.windowed)
        ? AppIconButton(
            key: const ValueKey('desktop-mini-player-lyrics'),
            tooltip: l10n.nowPlayingTabLyrics,
            iconSize: 20,
            style: buttonStyle,
            isSelected: lyrics,
            color: lyrics ? colorScheme.primary : colorScheme.onSurfaceVariant,
            icon: AppIcon(
              mornye ? CupertinoIcons.quote_bubble : Icons.lyrics_outlined,
            ),
            onPressed: () => _toggleMiniPlayerLyrics(resize: !widget.windowed),
          )
        : null;
    final controls = Row(
      children: [
        Expanded(
          child: SizedBox(
            height: rowHeight,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                title,
                _Transport(enabled: mediaItem != null),
              ],
            ),
          ),
        ),
        SizedBox(
          height: rowHeight,
          child: Column(
            mainAxisAlignment: expand == null
                ? MainAxisAlignment.end
                : MainAxisAlignment.spaceBetween,
            children: [?expand, ?lyricsToggle],
          ),
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (upright) ...[
          SizedBox(height: inset),
          Expanded(child: Center(child: artwork)),
          const SizedBox(height: 12),
        ],
        SizedBox(
          height: row,
          child: Row(
            children: [
              if (!upright) ...[artwork, const SizedBox(width: 12)],
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(top: upright ? 0 : inset),
                  child: controls,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        // The Material slider keeps its full height for dragging, centered
        // on a thin row.
        SizedBox(
          height: 16,
          child: OverflowBox(
            minHeight: 0,
            maxHeight: mornye ? 10 : 48,
            child: _SeekRow(mediaItem: mediaItem),
          ),
        ),
        if (showsLyrics)
          Expanded(
            // Says nothing plays, as the inspector does, not "No lyrics".
            child: mediaItem == null
                ? Center(
                    child: Text(
                      l10n.nowPlayingNothingPlaying,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  )
                : _MiniPlayerLyrics(metadata: _metadata),
          ),
      ],
    );
  }
}

/// The lyric line being sung and the one after it. Plain lyrics scroll;
/// without lyrics it says so.
class _MiniPlayerLyrics extends ConsumerStatefulWidget {
  const _MiniPlayerLyrics({required this.metadata});

  final PlayerMetadataController metadata;

  @override
  ConsumerState<_MiniPlayerLyrics> createState() => _MiniPlayerLyricsState();
}

class _MiniPlayerLyricsState extends ConsumerState<_MiniPlayerLyrics>
    with WidgetsBindingObserver {
  Timer? _nextLine;
  final _seekPreview = ValueNotifier<Duration?>(null);
  bool _tickerEnabled = true;

  bool get _visible =>
      _tickerEnabled &&
      switch (WidgetsBinding.instance.lifecycleState) {
        null || AppLifecycleState.resumed || AppLifecycleState.inactive => true,
        _ => false,
      };

  PlayerMetadataController get metadata => widget.metadata;

  List<LyricLine>? _sourceLines;
  int _offsetMs = 0;
  List<LyricLine> _leadLines = const [];

  /// The panel shows the current and next lead. Keep their timing together
  /// so a seek can find both without scanning the song from the beginning.
  List<LyricLine> _leadLinesFor(List<LyricLine> lines, int offsetMs) {
    if (!identical(lines, _sourceLines) || offsetMs != _offsetMs) {
      _sourceLines = lines;
      _offsetMs = offsetMs;
      _leadLines = lyricsShiftedBy([
        for (final line in lines)
          if (!line.isBackground && line.text.trim().isNotEmpty) line,
      ], Duration(milliseconds: offsetMs));
    }
    return _leadLines;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    if (!_visible) _nextLine?.cancel();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_visible) _nextLine?.cancel();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _nextLine?.cancel();
    _seekPreview.dispose();
    super.dispose();
  }

  /// The lead line playing now. Playback reports its position only when its
  /// state changes, so a timer rebuilds the view when the next line starts.
  int _followPlayback(WidgetRef ref, List<LyricLine> lines) {
    _nextLine?.cancel();
    if (_visible) {
      ref.listen<AsyncValue<PlaybackState>>(playbackStateProvider, (
        previous,
        next,
      ) {
        if (shouldRefreshLyricPreview(previous?.value, next.value) && mounted) {
          setState(() {});
        }
      });
    }
    final state = ref.read(playbackStateProvider).value;
    final position = state?.position ?? Duration.zero;
    final current = LyricsParser.activeIndex(lines, position);
    final next = current + 1;
    if (_visible &&
        state != null &&
        state.playing &&
        state.processingState == AudioProcessingState.ready &&
        state.speed.isFinite &&
        state.speed > 0 &&
        next < lines.length) {
      final wait = lines[next].time - position;
      _nextLine = Timer(
        Duration(microseconds: (wait.inMicroseconds / state.speed).ceil()),
        () {
          if (mounted) setState(() {});
        },
      );
    }
    return current;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: metadata,
    builder: (context, _) {
      final colorScheme = Theme.of(context).colorScheme;
      final textTheme = Theme.of(context).textTheme;
      if (metadata.loading || metadata.searchingOnline) {
        return const Center(child: AppLoadingIndicator(size: 20));
      }
      final lyrics = metadata.lyrics;
      if (lyrics.isEmpty) {
        return Center(
          child: Text(
            context.l10n.nowPlayingNoLyrics,
            style: textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        );
      }
      if (!lyrics.synced) {
        return SingleChildScrollView(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            lyrics.plainText,
            style: textTheme.bodyLarge?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        );
      }
      return Consumer(
        builder: (context, ref, _) {
          final lines = _leadLinesFor(
            lyrics.lines,
            ref.watch(
              lyricsOffsetMsForSongProvider(
                songLyricsOffsetKeyOf(metadata.item),
              ),
            ),
          );
          final current = _followPlayback(ref, lines);
          final next = current + 1;
          final lineFade = AppMotion.effects(
            context,
            const AppMotionSpec(Duration.zero, Curves.linear),
            mornye: MornyeMotion.effects,
          );
          return Padding(
            padding: const EdgeInsets.only(top: 10),
            child: SingleChildScrollView(
              // The lines cross-fade on the effects spring of the style.
              child: AnimatedSwitcher(
                duration: lineFade.duration,
                switchInCurve: lineFade.curve,
                switchOutCurve: lineFade.leaving,
                layoutBuilder: (current, previous) => Stack(
                  alignment: AlignmentDirectional.topStart,
                  children: [...previous, ?current],
                ),
                child: Column(
                  key: ValueKey(current),
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (current >= 0)
                      if (lines[current].hasWordTiming)
                        WordTimedLyricLine(
                          line: lines[current],
                          initialPosition:
                              ref.read(playbackStateProvider).value?.position ??
                              Duration.zero,
                          seekPreview: _seekPreview,
                          style: textTheme.titleLarge!.copyWith(
                            fontWeight: FontWeight.w700,
                            fontFeatures: lyricFontFeatures,
                          ),
                          maxLines: 2,
                        )
                      else
                        Text(
                          lines[current].text,
                          // Each line reads, and aligns, in its own
                          // direction.
                          textDirection: strongTextDirection(
                            lines[current].text,
                          ),
                          style: textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: colorScheme.onSurface,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                    if (next < lines.length)
                      Text(
                        lines[next].text,
                        textDirection: strongTextDirection(lines[next].text),
                        style: textTheme.bodyLarge?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    },
  );
}
