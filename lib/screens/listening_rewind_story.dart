part of 'listening_rewind_screen.dart';

enum _Slide {
  intro,
  minutes,
  yearNumbers,
  months,
  topArtist,
  artists,
  monthlyArtists,
  loyal,
  topTrack,
  tracks,
  album,
  firstSong,
  discoveries,
  rhythm,
  replay,
  outro,
}

/// A calendar-year Rewind adds its year-in-review slides between the regular
/// highlights.
List<_Slide> _slidesFor(ListeningRewind rewind) {
  final year = rewind.year;
  return [
    _Slide.intro,
    _Slide.minutes,
    if (year != null) _Slide.yearNumbers,
    if (year != null && rewind.monthlyMilliseconds.length >= 2) _Slide.months,
    if (rewind.topArtists.isNotEmpty) _Slide.topArtist,
    if (rewind.topArtists.length >= 3) _Slide.artists,
    if (year != null && year.monthlyTopArtists.length >= 2)
      _Slide.monthlyArtists,
    if (year != null && year.loyalArtist != null && year.loyalArtistDays > 1)
      _Slide.loyal,
    if (rewind.summary.tracks.isNotEmpty) _Slide.topTrack,
    if (rewind.summary.tracks.length >= 3) _Slide.tracks,
    if (rewind.topAlbums.isNotEmpty) _Slide.album,
    if (year?.firstPlay != null) _Slide.firstSong,
    if (rewind.newArtists.isNotEmpty) _Slide.discoveries,
    if (rewind.peakDay != null) _Slide.rhythm,
    if (rewind.replay != null) _Slide.replay,
    _Slide.outro,
  ];
}

/// Full-screen story of Rewind slides. Slides advance on their own unless the
/// system asks for reduced motion; tapping the left third goes back, the rest
/// goes forward, holding pauses, and swiping pages manually.
class _RewindStory extends ConsumerStatefulWidget {
  const _RewindStory({required this.rewind, required this.period});

  final ListeningRewind rewind;
  final ListeningRewindPeriod period;

  @override
  ConsumerState<_RewindStory> createState() => _RewindStoryState();
}

class _RewindStoryState extends ConsumerState<_RewindStory>
    with WidgetsBindingObserver {
  static const _slideDuration = Duration(seconds: 6);

  /// As many top songs as the listening statistics list.
  static const _topSongs = 20;

  late final _tracks = widget.rewind.summary.tracks.take(_topSongs).toList();
  late final List<_Slide> _slides = _slidesFor(widget.rewind);
  final _pages = PageController();
  final _progress = ValueNotifier(0.0);
  final _progressTicks = DecorativePhase(_slideDuration);
  late final _elapsed = WidgetsBinding.instance.samplingClock.stopwatch();
  Timer? _advanceTimer;
  final _captureKey = GlobalKey();
  var _index = 0;
  var _autoAdvance = false;
  var _tickersEnabled = true;
  var _sharing = false;
  var _capturing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _progressTicks.addListener(_updateProgress);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickersEnabled = TickerMode.valuesOf(context).enabled;
    final autoAdvance = !MediaQuery.disableAnimationsOf(context);
    if (autoAdvance != _autoAdvance) {
      _autoAdvance = autoAdvance;
      _restartProgress();
    } else {
      _syncProgress();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _syncProgress();

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _advanceTimer?.cancel();
    _elapsed.stop();
    _progressTicks.dispose();
    _progress.dispose();
    _pages.dispose();
    super.dispose();
  }

  void _updateProgress() => _progress.value =
      (_elapsed.elapsed.inMicroseconds / _slideDuration.inMicroseconds).clamp(
        0.0,
        1.0,
      );

  void _restartProgress() {
    _pauseProgress();
    if (!_autoAdvance) return;
    _elapsed.reset();
    _progress.value = 0;
    if (_index < _slides.length - 1) {
      _resumeProgress();
    } else {
      _progress.value = 1;
    }
  }

  void _pauseProgress() {
    _elapsed.stop();
    _advanceTimer?.cancel();
    _progressTicks.stop();
  }

  void _resumeProgress() {
    if (!_autoAdvance || _index == _slides.length - 1) return;
    _elapsed.start();
    _syncProgress();
  }

  void _syncProgress() {
    _advanceTimer?.cancel();
    if (!_elapsed.isRunning ||
        !_tickersEnabled ||
        !WidgetsBinding.instance.framesEnabled) {
      _progressTicks.stop();
      return;
    }
    _updateProgress();
    _progressTicks.start();
    // Muted tickers catch up on return, but do not navigate while hidden.
    final remaining = _slideDuration - _elapsed.elapsed;
    _advanceTimer = Timer(remaining.isNegative ? Duration.zero : remaining, () {
      _pauseProgress();
      _progress.value = 1;
      _go(_index + 1);
    });
  }

  void _go(int index) {
    if (index < 0 || index >= _slides.length) return;
    final motion = AppMotion.spatialSlow(
      context,
      AppMotionSpec(
        MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 320),
        Curves.easeOutCubic,
      ),
    );
    if (motion.duration == Duration.zero) {
      _pages.jumpToPage(index);
    } else {
      _pages.animateToPage(
        index,
        duration: motion.duration,
        curve: motion.curve,
      );
    }
  }

  /// Left and Right on a remote turn the slides, as a tap on either side.
  KeyEventResult _onRemoteKey(FocusNode node, KeyEvent event) {
    final side = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowLeft => -1,
      LogicalKeyboardKey.arrowRight => 1,
      _ => 0,
    };
    if (side == 0) return KeyEventResult.ignored;
    // The last slide's buttons sit side by side: reach them all first.
    if (_index == _slides.length - 1 &&
        event is! KeyUpEvent &&
        (FocusManager.instance.primaryFocus?.focusInDirection(
              side < 0 ? TraversalDirection.left : TraversalDirection.right,
            ) ??
            false)) {
      return KeyEventResult.handled;
    }
    if (event is KeyDownEvent) {
      _go(
        Directionality.of(context) == TextDirection.rtl
            ? _index - side
            : _index + side,
      );
    }
    return KeyEventResult.handled;
  }

  /// Offers the summary card, with the visible slide as the alternative.
  Future<void> _chooseShare() async {
    final shareSlide = await showAppModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (context) =>
          _RewindShareSheet(rewind: widget.rewind, period: widget.period),
    );
    if (shareSlide == true && mounted) await _share();
  }

  /// Shares the visible slide, without the story controls, as an image.
  Future<void> _share() async {
    if (_sharing) return;
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    setState(() => _sharing = true);
    try {
      final file = await _capture(pixelRatio);
      if (file == null) throw StateError('Slide could not be captured');
      await shareRewindImage(file, text: l10n.listeningRewindIntroTitle);
    } catch (_) {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.listeningRewindShareError)),
      );
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  /// Captures the slide with the backdrop blurred live for one frame, as its
  /// settled blur is drawn from a quarter-resolution image.
  Future<File?> _capture(double pixelRatio) async {
    setState(() => _capturing = true);
    try {
      await WidgetsBinding.instance.endOfFrame;
      return await captureBoundaryToPngFile(
        _captureKey,
        pixelRatio: pixelRatio,
        fileName: 'mornye_rewind.png',
      );
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final palettes = [
      for (var i = 0; i < _slides.length; i++)
        _RewindPalette.of(context, i, widget.rewind),
    ];
    final palette = palettes[_index];
    final lastSlide = _index == _slides.length - 1;
    final desktop = _desktopChrome(context);
    // Read from the first slide on, so the last one opens complete.
    final songs = PlayedSongsList.watch(ref, _tracks);
    void save() {
      final period = widget.period == ListeningRewindPeriod.year
          ? '${widget.rewind.range.start.year}'
          : listeningRewindPeriodLabel(context, widget.period);
      songs.save(context, '${l10n.listeningRewind} · $period');
    }

    // Beside Share, in its row: the slide keeps its room and its picture.
    Widget besideShare(Widget share, {bool wide = false}) => !songs.ready
        ? share
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _RewindSongsButton(
                icon: Icons.play_arrow,
                tooltip: l10n.tooltipPlay,
                color: palette.foreground,
                size: wide ? 56 : 48,
                onPressed: songs.playAll,
              ),
              const SizedBox(width: 12),
              if (wide) Expanded(child: share) else share,
              const SizedBox(width: 12),
              _RewindSongsButton(
                icon: Icons.playlist_add,
                tooltip: l10n.homeMixSaveAsPlaylist,
                color: palette.foreground,
                size: wide ? 56 : 48,
                onPressed: save,
              ),
            ],
          );
    final story = AnnotatedRegion<SystemUiOverlayStyle>(
      value:
          ThemeData.estimateBrightnessForColor(palette.background) ==
              Brightness.dark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      child: Semantics(
        customSemanticsActions: {
          CustomSemanticsAction(label: l10n.listeningRewindNext): () =>
              _go(_index + 1),
          CustomSemanticsAction(label: l10n.listeningRewindPrevious): () =>
              _go(_index - 1),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (details) {
            final width = context.size?.width ?? 0;
            final rtl = Directionality.of(context) == TextDirection.rtl;
            final back = rtl
                ? details.localPosition.dx > width * 2 / 3
                : details.localPosition.dx < width / 3;
            _go(back ? _index - 1 : _index + 1);
          },
          onLongPressStart: (_) => _pauseProgress(),
          onLongPressEnd: (_) => _resumeProgress(),
          child: Stack(
            children: [
              RepaintBoundary(
                key: _captureKey,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: _RewindBackdrop(
                        pages: _pages,
                        palettes: palettes,
                        artworks: [
                          for (final slide in _slides)
                            _slideArtwork(slide, widget.rewind),
                        ],
                        capturing: _capturing,
                      ),
                    ),
                    PageView.builder(
                      controller: _pages,
                      itemCount: _slides.length,
                      onPageChanged: (index) {
                        setState(() => _index = index);
                        _restartProgress();
                      },
                      itemBuilder: (context, index) => Semantics(
                        label: l10n.listeningRewindSlide(
                          index + 1,
                          _slides.length,
                        ),
                        child: _RewindSlide(
                          slide: _slides[index],
                          rewind: widget.rewind,
                          period: widget.period,
                          palette: palettes[index],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (lastSlide && materialPhoneLayout(context))
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(28, 0, 28, 20),
                      child: _Reveal(
                        order: 4,
                        // The slide's own ink as the fill, as the theme's
                        // primary can match the slide behind it.
                        child: besideShare(
                          wide: true,
                          ExpressiveButton(
                            onPressed: _sharing ? null : _chooseShare,
                            icon: const Icon(Icons.share),
                            style: ButtonStyle(
                              backgroundColor: WidgetStatePropertyAll(
                                palette.foreground,
                              ),
                              foregroundColor: WidgetStatePropertyAll(
                                palette.background,
                              ),
                              iconColor: WidgetStatePropertyAll(
                                palette.background,
                              ),
                              minimumSize: const WidgetStatePropertyAll(
                                Size.fromHeight(56),
                              ),
                              textStyle: WidgetStatePropertyAll(
                                Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                            child: Text(l10n.listeningRewindShare),
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              else if (lastSlide)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: SafeArea(
                    child: Padding(
                      padding: EdgeInsets.only(bottom: desktop ? 32 : 20),
                      child: Center(
                        child: _Reveal(
                          order: 4,
                          child: desktop
                              ? Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (songs.ready) ...[
                                      DesktopPushButton(
                                        label: l10n.tooltipPlay,
                                        onPressed: songs.playAll,
                                      ),
                                      const SizedBox(width: 10),
                                      DesktopPushButton(
                                        label: l10n.homeMixSaveAsPlaylist,
                                        onPressed: save,
                                      ),
                                      const SizedBox(width: 10),
                                    ],
                                    DesktopPushButton(
                                      accent: true,
                                      label: l10n.listeningRewindShare,
                                      onPressed: _sharing ? null : _chooseShare,
                                    ),
                                  ],
                                )
                              : besideShare(
                                  AppActionButton(
                                    onPressed: _sharing ? null : _chooseShare,
                                    icon: const Icon(Icons.share),
                                    label: Text(l10n.listeningRewindShare),
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (desktop) ...[
                // A mouse cannot see the tap zones, so the edges show them.
                for (final (back, glyph, label) in [
                  (
                    true,
                    CupertinoIcons.chevron_left,
                    l10n.listeningRewindPrevious,
                  ),
                  (
                    false,
                    CupertinoIcons.chevron_right,
                    l10n.listeningRewindNext,
                  ),
                ])
                  if (back ? _index > 0 : !lastSlide)
                    PositionedDirectional(
                      top: 0,
                      bottom: 0,
                      start: back ? 20 : null,
                      end: back ? null : 20,
                      child: Center(
                        child: _DesktopRewindButton(
                          icon: glyph,
                          label: label,
                          color: palette.foreground,
                          onPressed: () => _go(back ? _index - 1 : _index + 1),
                        ),
                      ),
                    ),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: _DesktopRewindBar(
                    color: palette.foreground,
                    progress: AnimatedBuilder(
                      animation: _progress,
                      builder: (context, _) => _StoryProgress(
                        count: _slides.length,
                        index: _index,
                        value: _autoAdvance ? _progress.value : 1,
                        color: palette.foreground,
                        thickness: 3,
                      ),
                    ),
                  ),
                ),
              ] else
                SafeArea(
                  child: Padding(
                    padding: EdgeInsetsDirectional.fromSTEB(
                      math.max(16, DesktopWindowButtonRoom.leadingOf(context)),
                      8,
                      math.max(4, DesktopWindowButtonRoom.trailingOf(context)),
                      0,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: AnimatedBuilder(
                            animation: _progress,
                            builder: (context, _) => _StoryProgress(
                              count: _slides.length,
                              index: _index,
                              value: _autoAdvance ? _progress.value : 1,
                              color: palette.foreground,
                            ),
                          ),
                        ),
                        _CloseButton(color: palette.foreground),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    return DesktopTitleBarColor(
      layer: 3,
      ownTitleBarOnly: true,
      color: palette.background,
      child: isAndroidTv
          ? Focus(
              canRequestFocus: false,
              skipTraversal: true,
              onKeyEvent: _onRemoteKey,
              child: story,
            )
          : story,
    );
  }
}

/// True where Rewind's chrome follows a Mornye computer window.
bool _desktopChrome(BuildContext context) =>
    isDesktopPlatform && context.isMornye;

/// Rewind's top row on a Mornye computer: the window's title bar row, which
/// drags the window, close after the window controls and the story bars
/// centered.
class _DesktopRewindBar extends StatelessWidget {
  const _DesktopRewindBar({required this.color, this.progress});

  final Color color;
  final Widget? progress;

  /// Widest the story bars get in a big window.
  static const double progressWidth = 480;

  @override
  Widget build(BuildContext context) {
    final controlsInset = desktopWindowControlsWidthFor(context) + 12;
    final buttonRoom = DesktopWindowButtonRoom.of(context);
    return SizedBox(
      height: desktopTitleBarHeightFor(context),
      child: Stack(
        children: [
          const Positioned.fill(
            child: DesktopWindowDragArea(zoomOnDoubleClick: true),
          ),
          if (progress case final progress?)
            Center(
              child: Padding(
                // Clear of the window controls and close on both sides.
                padding: EdgeInsets.symmetric(
                  horizontal: math.max(controlsInset + 44, buttonRoom + 8),
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: progressWidth),
                  child: progress,
                ),
              ),
            ),
          // Close follows the window controls, which hide in full screen.
          ValueListenableBuilder<bool>(
            valueListenable: desktopWindowFullScreen,
            builder: (context, fullScreen, button) => PositionedDirectional(
              top: 0,
              bottom: 0,
              start: desktopTitleBarInContentFor(context) && !fullScreen
                  ? controlsInset
                  : math.max(20, DesktopWindowButtonRoom.leadingOf(context)),
              child: Center(child: button),
            ),
            child: _DesktopRewindButton(
              icon: CupertinoIcons.xmark,
              label: MaterialLocalizations.of(context).closeButtonTooltip,
              color: color,
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ),
        ],
      ),
    );
  }
}

/// A Mornye computer glyph button over a Rewind slide: no fill, a press
/// dims it, in the slide's own foreground so every palette keeps it seen.
class _DesktopRewindButton extends StatelessWidget {
  const _DesktopRewindButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    child: CupertinoButton(
      onPressed: onPressed,
      padding: EdgeInsets.zero,
      minimumSize: const Size.square(28),
      pressedOpacity: 0.5,
      child: Icon(icon, size: 17, color: color.withValues(alpha: 0.8)),
    ),
  );
}

/// Plays or saves the Rewind's songs, a circle in the slide's own ink.
class _RewindSongsButton extends StatelessWidget {
  const _RewindSongsButton({
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.size,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final Color color;
  final double size;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => AppIconButton(
    tooltip: tooltip,
    onPressed: onPressed,
    icon: AppIcon.adaptive(icon, color: color),
    style: IconButton.styleFrom(
      foregroundColor: color,
      backgroundColor: color.withValues(alpha: 0.16),
      fixedSize: Size.square(size),
      shape: const CircleBorder(),
    ),
  );
}

class _StoryProgress extends StatelessWidget {
  const _StoryProgress({
    required this.count,
    required this.index,
    required this.value,
    required this.color,
    this.thickness = 4,
  });

  final int count;
  final int index;
  final double value;
  final Color color;
  final double thickness;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Row(
      children: [
        for (var i = 0; i < count; i++) ...[
          if (i > 0) const SizedBox(width: 4),
          Expanded(
            child: Container(
              height: thickness,
              decoration: ShapeDecoration(
                color: color.withValues(alpha: 0.28),
                shape: const StadiumBorder(),
              ),
              alignment: AlignmentDirectional.centerStart,
              child: FractionallySizedBox(
                heightFactor: 1,
                widthFactor: i < index
                    ? 1
                    : i == index
                    ? value.clamp(0.0, 1.0)
                    : 0,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: color,
                    shape: const StadiumBorder(),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    ),
  );
}
