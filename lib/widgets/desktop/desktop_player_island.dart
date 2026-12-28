part of 'desktop_player_bar.dart';

/// Whether the island is tucked in to its song and play button, while the
/// page under it scrolls down.
final desktopPlayerTucked = ValueNotifier<bool>(false);

/// Tucks the island in as [child] scrolls down, and brings it back on the
/// way up, at the top and on another [page].
class DesktopPlayerTuck extends StatefulWidget {
  const DesktopPlayerTuck({super.key, required this.page, required this.child});

  /// The page shown; the island comes back when it changes.
  final Object? page;
  final Widget child;

  /// How far a page scrolls one way before the island answers.
  static const double travel = 28;

  @override
  State<DesktopPlayerTuck> createState() => _DesktopPlayerTuckState();
}

class _DesktopPlayerTuckState extends State<DesktopPlayerTuck> {
  double _run = 0;

  @override
  void didUpdateWidget(DesktopPlayerTuck oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.page == oldWidget.page) return;
    _run = 0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) desktopPlayerTucked.value = false;
    });
  }

  bool _onScroll(ScrollUpdateNotification notification) {
    final metrics = notification.metrics;
    if (metrics.axis != Axis.vertical) return false;
    if (metrics.pixels <= metrics.minScrollExtent) {
      _run = 0;
      desktopPlayerTucked.value = false;
      return false;
    }
    final delta = notification.scrollDelta ?? 0;
    // The bounce at the end of a list is not a way back up.
    if (delta == 0 || metrics.outOfRange) return false;
    if (_run.sign != delta.sign) _run = 0;
    _run += delta;
    if (_run.abs() >= DesktopPlayerTuck.travel) {
      desktopPlayerTucked.value = _run > 0;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollUpdateNotification>(
        onNotification: _onScroll,
        child: widget.child,
      );
}

/// The island's fill: the phone's floating chrome, in the cover's scheme.
Color _islandFill(ColorScheme scheme) => scheme.surfaceContainerHigh;

/// What fits in the open island. The rest is in its More menu.
typedef _IslandFit = ({
  bool modes,
  bool lyrics,
  bool upNext,
  bool airPlay,
  bool volume,
  bool time,
});

/// The island's measures for a content pane. Every x is counted from the
/// pane's centre, in left-to-right order.
class _IslandMetrics {
  _IslandMetrics(double pane)
    : full = math.max(
        0,
        math.min(
          DesktopPlayerBar.islandWidth,
          pane - 2 * DesktopPlayerBar.islandSide,
        ),
      ) {
    // Opening adds shuffle, repeat and the panels' buttons on each side; a
    // narrow pane takes that room from the title at rest.
    rest = math.min(
      _restWidth,
      math.max(math.min(_narrowRest, full - 2 * _slot), full - 2 * _panels),
    );
  }

  static const double _restWidth = FloatingChrome.computerWidth;
  static const double _narrowRest = 380;

  /// The room beside the resting card for repeat, lyrics, Up Next and More.
  static const double _panels = gap + _slot + 3 * button;

  /// Space inside the card, and the cover's.
  static const double _pad = 10;
  static const double cover = 44;

  static const double button = 40;
  static const double gap = 4;

  /// One button with the gap before it.
  static const double _slot = button + gap;

  /// Previous, play and next.
  static const double transport = ExpressivePlaybackTransport.denseWidth;
  static const double play = ExpressivePlaybackTransport.densePlay;

  /// Tucked in: the cover, the song's name and play, so a glance still
  /// tells what plays.
  static const double tucked = 280;

  /// The least width the volume slider still reads in.
  static const double _volume = 88;

  /// The width of the open island, and at rest.
  final double full;
  late final double rest;

  /// Where previous starts. It stays there as the island opens, so a click
  /// aimed at play still finds it.
  double get transportLeft => rest / 2 - _pad - transport;

  /// Previous with the gap after it.
  static const double _previous = ExpressivePlaybackTransport.denseSide;

  /// Where previous would start with the island tucked in.
  static const double tuckedTransportLeft =
      tucked / 2 - _pad - play - _previous;

  /// The room after next in the open island.
  double get _trailing => (full - rest) / 2 - gap;

  /// What fits beside [live] buttons that show only while they matter.
  _IslandFit fit(MediaKind kind, {required int live, required bool routable}) {
    final hasLyrics = !kind.isLive;
    final hasModes = !kind.isLive;
    // More is always there.
    var room = _trailing - button - live * button;
    final lyrics = hasLyrics && room >= button;
    if (lyrics) room -= button;
    final upNext = room >= button;
    if (upNext) room -= button;
    final modes = hasModes && upNext && room >= _slot;
    if (modes) room -= _slot;
    final volume = upNext && room >= _volume;
    // Last, and in More without room: it is picked once, the rest often.
    final airPlay = routable && volume && room >= _volume + button;
    final titleRoom =
        full / 2 + transportLeft - 2 * _pad - cover - (modes ? _slot : 0);
    return (
      modes: modes,
      lyrics: lyrics,
      upNext: upNext,
      airPlay: airPlay,
      volume: volume,
      time: titleRoom >= 280,
    );
  }

  /// The width of the controls after the transport, repeat not among them.
  double trailingWidth(_IslandFit fit) =>
      math.max(0, _trailing - (fit.modes ? _slot : 0));
}

/// The Material player: a card that floats over the bottom of the page. At
/// rest it holds the cover, the song, previous, play, next and a progress
/// line. Under the pointer or the keyboard it opens to every control, and
/// while the page scrolls down it tucks in to the song and play. Appearance
/// can keep it open for good. The transport stays where it is as the card
/// opens around it.
class _PlayerIsland extends ConsumerStatefulWidget {
  const _PlayerIsland({required this.mediaItem, required this.appTheme});

  final MediaItem? mediaItem;

  /// The theme outside the island's artwork scope, for its menus.
  final ThemeData appTheme;

  @override
  ConsumerState<_PlayerIsland> createState() => _PlayerIslandState();
}

class _PlayerIslandState extends ConsumerState<_PlayerIsland>
    with TickerProviderStateMixin {
  /// A pointer that only passes over the island does not open it.
  static const _openDelay = Duration(milliseconds: 90);

  /// Slipping off its edge does not close it at once.
  static const _closeDelay = Duration(milliseconds: 260);

  /// A change of pane this large is the inspector coming or going, which
  /// the island follows; a window's resize it keeps up with.
  static const double _paneJump = 120;

  late final _open = AnimationController.unbounded(vsync: this);
  late final _tuck = AnimationController.unbounded(vsync: this);
  late final _shape = Listenable.merge([_open, _tuck]);
  late final _tucked = _TuckedAmount(open: _open, tuck: _tuck);

  // Hidden parts stay in the tree, so the keyboard and a screen reader
  // reach them; focus opens the island.
  late final _extrasOpacity = _open.drive(
    Animatable<double>.fromCallback((v) => ((v - 0.3) / 0.5).clamp(0, 1)),
  );
  late final _sidesOpacity = _tucked.drive(
    Animatable<double>.fromCallback((v) => (1 - v * 1.8).clamp(0, 1)),
  );

  final _seekPreview = PlaybackSeekPreview();
  final _airPlayMenu = DesktopAirPlayMenu();

  /// Whether the island has been open. The system's AirPlay view is made
  /// then and stays, so it fades with the controls beside it.
  bool _opened = false;

  /// The More menu's button keeps the island open while its menu shows.
  bool _menu = false;
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;
  bool _touched = false;
  bool _assistive = false;
  bool _kept = false;
  bool _expanded = false;
  double? _pane;
  Timer? _timer;

  /// Open for good: for a screen reader, which finds every control in
  /// place, or by the choice in Appearance.
  bool get _stays => _assistive || _kept;

  /// Below this pane the title would have no room beside three buttons, so
  /// the island rests tucked in, as a phone's player is.
  static const double _narrowPane = 460;

  bool get _tucks =>
      (desktopPlayerTucked.value || (_pane ?? double.infinity) < _narrowPane) &&
      widget.mediaItem != null &&
      !_stays;

  @override
  void initState() {
    super.initState();
    final kept = settingsProvider.select((s) => s.desktopPlayerExpanded);
    _kept = ref.read(kept);
    ref.listenManual(kept, (_, value) {
      _kept = value;
      _followTuck();
      _settle();
    });
    _tuck.value = _tucks ? 1 : 0;
    desktopPlayerTucked.addListener(_followTuck);
    desktopSleepCard.addListener(_followSleepCard);
  }

  /// The sleep timer's card stands at More, so the island stays open for it.
  void _followSleepCard() => _settle(
    desktopSleepCard.value == SleepCardOrigin.more
        ? Duration.zero
        : _closeDelay,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _assistive = MediaQuery.accessibleNavigationOf(context);
    if (_stays && !_expanded) {
      _expanded = true;
      _open.value = 1;
    }
  }

  @override
  void didUpdateWidget(_PlayerIsland oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((widget.mediaItem == null) != (oldWidget.mediaItem == null)) {
      _followTuck();
    }
  }

  @override
  void dispose() {
    desktopPlayerTucked.removeListener(_followTuck);
    desktopSleepCard.removeListener(_followSleepCard);
    _timer?.cancel();
    _open.dispose();
    _tuck.dispose();
    _seekPreview.dispose();
    super.dispose();
  }

  void _spring(AnimationController controller, bool on, {required bool grows}) {
    final double target = on ? 1 : 0;
    if (MediaQuery.disableAnimationsOf(context)) {
      controller.value = target;
      return;
    }
    controller.animateWith(
      SpringSimulation(
        grows ? AppMotion.growSpring : AppMotion.shrinkSpring,
        controller.value,
        target,
        controller.velocity,
        snapToEnd: true,
      ),
    );
  }

  void _followTuck() {
    if (!mounted) return;
    setState(() {});
    _spring(_tuck, _tucks, grows: !_tucks);
  }

  void _settle([Duration after = Duration.zero]) {
    _timer?.cancel();
    _timer = null;
    if (after > Duration.zero) {
      _timer = Timer(after, _settle);
      return;
    }
    final expanded =
        _hovered ||
        _pressed ||
        _focused ||
        _menu ||
        _touched ||
        _stays ||
        desktopSleepCard.value == SleepCardOrigin.more;
    if (!mounted || expanded == _expanded) return;
    setState(() => _expanded = expanded);
    _spring(_open, expanded, grows: expanded);
  }

  /// Whether the pointer is on the tucked island's play button, where a
  /// click is likelier than a wish for more controls.
  bool _overPlay(Offset position) {
    if (!_tucks || _expanded) return false;
    const play = _IslandMetrics.play + 2 * _IslandMetrics._pad;
    return Directionality.of(context) == TextDirection.rtl
        ? position.dx <= play
        : position.dx >= _IslandMetrics.tucked - play;
  }

  void _pointerAt(PointerEvent event) {
    if (_hovered || _overPlay(event.localPosition)) return;
    _hovered = true;
    _settle(_openDelay);
  }

  void _pointerLeft(PointerExitEvent event) {
    if (!_hovered) return;
    _hovered = false;
    _settle(_closeDelay);
  }

  void _pointerDown(PointerDownEvent event) {
    _pressed = _hovered;
    if (event.kind == PointerDeviceKind.touch) {
      _touched = true;
      _settle();
    }
  }

  void _pointerUp(PointerEvent event) {
    if (!_pressed) return;
    _pressed = false;
    _settle(_closeDelay);
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.mediaItem;
    final loaded = item != null;
    final kind = ref.watch(playerMediaKindProvider);
    final downloading = ref.watch(
      downloadQueueLookupProvider.select((lookup) => lookup.queuedCount > 0),
    );
    final canDismiss = loaded && _canDismissDesktopPlayer(ref);
    final link = ref.watch(linkDevicesAvailableProvider);
    final airPlay = ref.watch(desktopAirPlayPlayerProvider);
    _opened |= _expanded;

    Widget extra(Widget child) => FadeTransition(
      opacity: _extrasOpacity,
      alwaysIncludeSemantics: true,
      child: child,
    );
    Widget mode(PlayerPlaybackMode mode, {required bool next}) => extra(
      _KindStepButton(
        next: next,
        enabled: loaded,
        size: _IslandMetrics.button,
        song: PlayerPlaybackModeButton(
          key: ValueKey('desktop-player-${mode.name}'),
          mode: mode,
          colorScheme: Theme.of(context).colorScheme,
          secondary: true,
          size: _IslandMetrics.button,
          iconSize: 22,
          enabled: loaded,
        ),
      ),
    );

    // Made outside the LayoutBuilder, so a resize frame only lays them out.
    final transport = _IslandTransport(
      enabled: loaded,
      sidesClosed: _tucks && !_expanded,
      sidesOpacity: _sidesOpacity,
    );
    final shuffle = mode(PlayerPlaybackMode.shuffle, next: false);
    final repeat = mode(PlayerPlaybackMode.repeat, next: true);
    final song = _IslandSong(mediaItem: item);
    final time = extra(
      _IslandTime(mediaItem: item, live: _expanded, preview: _seekPreview),
    );
    final line = _PointerGate(
      closed: !_expanded,
      child: _IslandSeekLine(
        mediaItem: item,
        expanded: _expanded,
        preview: _seekPreview,
      ),
    );
    final trailing = <_IslandFit, Widget>{};

    return ListenableBuilder(
      listenable: CastOutput.instance,
      builder: (context, _) {
        final casting = CastOutput.instance.connected;
        final live = (downloading ? 1 : 0) + (casting ? 1 : 0);
        trailing.clear();
        Widget controls(_IslandFit fit) => trailing[fit] ??= extra(
          _IslandControls(
            fit: fit,
            kind: kind,
            enabled: loaded,
            downloading: downloading,
            casting: casting,
            airPlay: casting ? null : airPlay,
            airPlayMenu: _airPlayMenu,
            airPlayReady: _opened,
            link: link,
            canDismiss: canDismiss,
            appTheme: widget.appTheme,
            onMenu: (open) {
              if (!mounted) return;
              _menu = open;
              _settle(open ? Duration.zero : _closeDelay);
            },
          ),
        );
        return LayoutBuilder(
          builder: (context, constraints) {
            final pane = constraints.maxWidth;
            final last = _pane;
            final tucked = _tucks;
            _pane = pane;
            if (_tucks != tucked) {
              WidgetsBinding.instance.addPostFrameCallback(
                (_) => _followTuck(),
              );
            }
            final motion = last != null && (pane - last).abs() >= _paneJump
                ? AppMotion.surface(context)
                : const AppMotionSpec(Duration.zero, Curves.linear);
            List<Widget> parts(_IslandFit fit) => [
              if (fit.time) LayoutId(id: _IslandPart.time, child: time),
              if (fit.modes) LayoutId(id: _IslandPart.shuffle, child: shuffle),
              LayoutId(id: _IslandPart.transport, child: transport),
              if (fit.modes) LayoutId(id: _IslandPart.repeat, child: repeat),
              LayoutId(id: _IslandPart.controls, child: controls(fit)),
              // Over the controls that hide behind it at rest, and previous
              // when tucked in.
              LayoutId(id: _IslandPart.song, child: song),
              if (loaded && !kind.isLive)
                LayoutId(id: _IslandPart.line, child: line),
            ];
            return TweenAnimationBuilder<double>(
              tween: Tween(end: pane),
              duration: motion.duration,
              curve: motion.curve,
              builder: (context, width, _) {
                // A resize can cross several button thresholds. Only place
                // controls that fit the current frame of the animation.
                final metrics = _IslandMetrics(width);
                final fit = metrics.fit(
                  kind,
                  live: live,
                  routable: airPlay != null && !casting,
                );
                final layout = _IslandLayout(
                  metrics: metrics,
                  fit: fit,
                  open: _open,
                  tucked: _tucked,
                  rtl: Directionality.of(context) == TextDirection.rtl,
                );
                final card = CustomSingleChildLayout(
                  delegate: _IslandCardLayout(
                    layout,
                    pane: width,
                    relayout: _shape,
                  ),
                  child: _surface(
                    CustomMultiChildLayout(
                      delegate: _IslandPartsLayout(layout, relayout: _shape),
                      children: parts(fit),
                    ),
                  ),
                );
                return _IslandWithSleepTimer(
                  artUri: item?.artUri?.toString(),
                  middle: width / 2,
                  open: metrics.full,
                  rest: _stays
                      ? metrics.full
                      : pane < _narrowPane
                      ? math.min(_IslandMetrics.tucked, metrics.full)
                      : metrics.rest,
                  child: card,
                );
              },
            );
          },
        );
      },
    );
  }

  /// What opens the island, around its panel.
  Widget _surface(Widget child) => TapRegion(
    onTapOutside: (_) {
      if (!_touched) return;
      _touched = false;
      _settle();
    },
    child: MouseRegion(
      key: const ValueKey('desktop-player-island'),
      onEnter: _pointerAt,
      onHover: _pointerAt,
      onExit: _pointerLeft,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: _pointerDown,
        onPointerUp: _pointerUp,
        onPointerCancel: _pointerUp,
        child: Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onFocusChange: (focused) {
            _focused = focused;
            _settle();
          },
          // Larger text has no more room than this in the card's one height.
          child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.2,
            child: _IslandPanel(child: child),
          ),
        ),
      ),
    ),
  );
}

/// The island with the running sleep timer's pill over its end. The pill
/// keeps to the resting island, so it stays put as that opens or tucks in.
class _IslandWithSleepTimer extends StatelessWidget {
  const _IslandWithSleepTimer({
    required this.artUri,
    required this.middle,
    required this.open,
    required this.rest,
    required this.child,
  });

  final String? artUri;

  /// The island's middle, from the start of the pane.
  final double middle;

  /// Its width, open and at rest.
  final double open;
  final double rest;
  final Widget child;

  static const double _gap = 8;
  static const double _pill = 36;

  SleepCardPlace _place(Size host, SleepCardOrigin origin) {
    final top = host.height - DesktopPlayerBar.islandHeight;
    final from = origin == SleepCardOrigin.pill
        ? Offset(middle + rest / 2 - 60, top - _gap - _pill / 2)
        : Offset(
            middle + open / 2 - _IslandMetrics._pad - _IslandMetrics.button / 2,
            top + DesktopPlayerBar.islandHeight / 2,
          );
    return (from: from, middle: from.dx, end: middle + open / 2, top: top);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => SleepTimerHost(
      origins: const {SleepCardOrigin.more, SleepCardOrigin.pill},
      place: _place,
      artUri: artUri,
      child: Stack(
        clipBehavior: Clip.none,
        fit: StackFit.passthrough,
        children: [
          Align(
            alignment: Alignment.bottomCenter,
            heightFactor: 1,
            child: child,
          ),
          PositionedDirectional(
            end: box.maxWidth - middle - rest / 2,
            bottom: DesktopPlayerBar.islandHeight + _gap,
            height: _pill,
            width: rest,
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: _SleepPill(artUri: artUri),
            ),
          ),
        ],
      ),
    ),
  );
}

/// The pill in the colours of the cover, which move to the next song's as
/// the island's own do.
class _SleepPill extends StatelessWidget {
  const _SleepPill({required this.artUri});

  final String? artUri;

  @override
  Widget build(BuildContext context) => PlayerArtworkTheme(
    artUri: artUri,
    child: Builder(
      builder: (context) => SleepTimerPill(
        colorScheme: Theme.of(context).colorScheme,
        look: SleepPillLook.overBar,
        covered: desktopSleepCard.value != null,
        onOpen: () => desktopSleepCard.value = SleepCardOrigin.pill,
        onRuns: (runs) => desktopSleepPillUp.value = runs,
      ),
    ),
  );
}

/// How far the island is tucked in, from 0 to 1. Opening it undoes it.
class _TuckedAmount extends CompoundAnimation<double> {
  _TuckedAmount({
    required Animation<double> open,
    required Animation<double> tuck,
  }) : super(first: open, next: tuck);

  @override
  double get value => next.value * (1 - first.value);
}

enum _IslandPart { song, time, shuffle, transport, repeat, controls, line }

/// Where the island and its parts are now.
class _IslandLayout {
  const _IslandLayout({
    required this.metrics,
    required this.fit,
    required this.open,
    required this.tucked,
    required this.rtl,
  });

  final _IslandMetrics metrics;
  final _IslandFit fit;
  final Animation<double> open;
  final Animation<double> tucked;
  final bool rtl;

  double get width =>
      metrics.rest +
      (metrics.full - metrics.rest) * open.value +
      (_IslandMetrics.tucked - metrics.rest) * tucked.value;

  double get transportLeft =>
      metrics.transportLeft +
      (_IslandMetrics.tuckedTransportLeft - metrics.transportLeft) *
          tucked.value;

  bool same(_IslandLayout other) =>
      metrics.full == other.metrics.full &&
      metrics.rest == other.metrics.rest &&
      fit == other.fit &&
      open == other.open &&
      tucked == other.tucked &&
      rtl == other.rtl;
}

/// The card, centred in the pane.
class _IslandCardLayout extends SingleChildLayoutDelegate {
  _IslandCardLayout(this.layout, {required this.pane, super.relayout});

  final _IslandLayout layout;
  final double pane;

  @override
  Size getSize(BoxConstraints constraints) =>
      Size(constraints.maxWidth, DesktopPlayerBar.islandHeight);

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.tight(
        Size(math.max(0, layout.width), DesktopPlayerBar.islandHeight),
      );

  // While the pane changes at once, the card is still on its way there.
  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final left = (pane - childSize.width) / 2;
    return Offset(layout.rtl ? size.width - pane + left : left, 0);
  }

  @override
  bool shouldRelayout(_IslandCardLayout oldDelegate) =>
      pane != oldDelegate.pane || !layout.same(oldDelegate.layout);
}

/// The parts inside the card, placed from the pane's centre so the ones that
/// stay put do so while the card grows around them.
class _IslandPartsLayout extends MultiChildLayoutDelegate {
  _IslandPartsLayout(this.layout, {super.relayout});

  final _IslandLayout layout;

  @override
  void performLayout(Size size) {
    final centre = size.width / 2;
    final middle = size.height / 2;
    final metrics = layout.metrics;
    final fit = layout.fit;
    final open = layout.open.value;
    final tucked = layout.tucked.value;
    const button = _IslandMetrics.button;
    const slot = _IslandMetrics._slot;
    const transport = _IslandMetrics.transport;

    /// Puts [part], [width] wide from [left], in the card.
    void place(_IslandPart part, double left, double width, Size child) {
      final start = layout.rtl ? -(left + width) : left;
      positionChild(
        part,
        Offset(
          centre + start + (width - child.width) / 2,
          middle - child.height / 2,
        ),
      );
    }

    void fixed(_IslandPart part, double left, double width) {
      if (!hasChild(part)) return;
      final child = layoutChild(part, BoxConstraints.loose(Size(width, 48)));
      place(part, left, width, child);
    }

    final left = layout.transportLeft;
    fixed(_IslandPart.transport, left, transport);
    // The media controls keep their order in right-to-left layouts.
    double control(double offset, double width) =>
        layout.rtl ? left + transport - offset - width : left + offset;
    fixed(_IslandPart.shuffle, control(-slot, button), button);
    fixed(
      _IslandPart.repeat,
      control(transport + _IslandMetrics.gap, button),
      button,
    );

    final after =
        left + transport + _IslandMetrics.gap + (fit.modes ? slot : 0);
    final controls = metrics.trailingWidth(fit);
    layoutChild(
      _IslandPart.controls,
      BoxConstraints.tightFor(width: controls, height: button),
    );
    place(_IslandPart.controls, after, controls, Size(controls, button));

    // The song ends at the first control: the transport at rest, the time
    // or shuffle once open, play when tucked in.
    var openEnd = left - (fit.modes ? slot : 0) - 2 * _IslandMetrics.gap;
    if (hasChild(_IslandPart.time)) {
      final time = layoutChild(
        _IslandPart.time,
        BoxConstraints.loose(const Size(180, 24)),
      );
      place(_IslandPart.time, openEnd - time.width, time.width, time);
      openEnd -= time.width + 3 * _IslandMetrics.gap;
    }
    final restEnd = left - _IslandMetrics.gap;
    final tuckedEnd = left + _IslandMetrics._previous - _IslandMetrics.gap;
    final end =
        restEnd + (openEnd - restEnd) * open + (tuckedEnd - restEnd) * tucked;
    final start = 6 - centre;
    final song = Size(
      math.max(_IslandMetrics.cover + 8, end - start),
      _IslandMetrics.cover + 8,
    );
    layoutChild(_IslandPart.song, BoxConstraints.tight(song));
    place(_IslandPart.song, start, song.width, song);

    if (hasChild(_IslandPart.line)) {
      final line = Size(size.width, _IslandSeekLine.reach);
      layoutChild(_IslandPart.line, BoxConstraints.tight(line));
      positionChild(_IslandPart.line, Offset(0, size.height - line.height));
    }
  }

  @override
  bool shouldRelayout(_IslandPartsLayout oldDelegate) =>
      !layout.same(oldDelegate.layout);
}

/// Lets no pointer through while [closed]. What it holds keeps its focus
/// and its actions for a screen reader, which [IgnorePointer] would block.
class _PointerGate extends SingleChildRenderObjectWidget {
  const _PointerGate({required this.closed, required super.child});

  final bool closed;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPointerGate(closed);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderPointerGate renderObject,
  ) => renderObject.closed = closed;
}

class _RenderPointerGate extends RenderProxyBox {
  _RenderPointerGate(this.closed);

  bool closed;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      !closed && super.hitTest(result, position: position);
}

/// The card itself: the page frosted under the cover's tone, with a soft
/// shadow and a hairline that keep its edge on any page.
class _IslandPanel extends ConsumerWidget {
  const _IslandPanel({required this.child});

  final Widget child;

  static const double _blurSigma = 26;

  /// How much of the fill covers the blurred page, so text keeps its
  /// contrast over a bright cover.
  static const double _frostedOpacity = 0.78;

  static final _filter = ui.ImageFilter.blur(
    sigmaX: _blurSigma,
    sigmaY: _blurSigma,
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final blur = ref.watch(backdropBlurEnabledProvider);
    // The cover's corner and the space around it.
    final radius = BorderRadius.circular(
      _IslandSong.coverRadius + _IslandMetrics._pad,
    );
    final content = PlayerArtworkSurface(
      surface: _islandFill(scheme),
      opacity: blur ? _frostedOpacity : 1,
      child: Material(type: MaterialType.transparency, child: child),
    );
    return CustomPaint(
      painter: _IslandShadowPainter(radius: radius, color: scheme.shadow),
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(color: scheme.onSurface.withValues(alpha: 0.08)),
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: SleepTimerDim.bar(
            child: blur
                ? BackdropFilter(filter: _filter, child: content)
                : content,
          ),
        ),
      ),
    );
  }
}

/// A shadow around the card only: under the translucent fill it would
/// darken the frost.
class _IslandShadowPainter extends CustomPainter {
  const _IslandShadowPainter({required this.radius, required this.color});

  final BorderRadius radius;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final card = radius.toRRect(Offset.zero & size);
    canvas
      ..save()
      ..clipPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect((Offset.zero & size).inflate(64))
          ..addRRect(card),
      )
      ..drawRRect(
        card.shift(const Offset(0, 8)),
        Paint()
          ..color = color.withValues(alpha: 0.32)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_IslandShadowPainter oldDelegate) =>
      radius != oldDelegate.radius || color != oldDelegate.color;
}

/// The cover, title and artist. The whole of it opens Now Playing, as a tap
/// on the phone's mini player does.
class _IslandSong extends StatefulWidget {
  const _IslandSong({required this.mediaItem});

  final MediaItem? mediaItem;

  static const double coverRadius = 12;

  @override
  State<_IslandSong> createState() => _IslandSongState();
}

class _IslandSongState extends State<_IslandSong> {
  static const coverRadius = _IslandSong.coverRadius;

  final _cover = GlobalKey();

  @override
  void initState() {
    super.initState();
    MiniPlayerHandoff.attachSlot(this, (
      bounds: _bounds,
      radius: coverRadius,
    ), stays: true);
  }

  @override
  void dispose() {
    MiniPlayerHandoff.detachSlot(this);
    super.dispose();
  }

  Rect? _bounds() {
    final box = _cover.currentContext?.findRenderObject();
    return box is RenderBox && box.attached && box.hasSize
        ? box.localToGlobal(Offset.zero) & box.size
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.mediaItem;
    final content = Padding(
      padding: const EdgeInsets.all(4),
      child: Row(
        children: [
          // A page can hand the cover of a song it plays down here; two of
          // them would show.
          ValueListenableBuilder(
            key: _cover,
            valueListenable: MiniPlayerHandoff.coverAway,
            builder: (context, away, cover) =>
                Opacity(opacity: away ? 0 : 1, child: cover),
            child: _Artwork(
              mediaItem: item,
              size: _IslandMetrics.cover,
              radius: coverRadius,
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: 12, end: 4),
              child: _TitleAndArtist(mediaItem: item, twoLines: true),
            ),
          ),
        ],
      ),
    );
    final press = desktopRowInk(context);
    // Kept around the idle line too, so the first song fades in over it.
    return PhonePressable(
      pressedGive: ExpressivePressable.defaultPressedGive,
      builder: (context, onPress) => InkWell(
        borderRadius: BorderRadius.circular(coverRadius + 4),
        onTap: item == null ? null : _toggleNowPlaying,
        onHighlightChanged: onPress,
        splashFactory: press.splashFactory,
        highlightColor: press.highlightColor,
        child: content,
      ),
    );
  }
}

/// Elapsed time and duration, or a station's live mark. It follows the
/// playback position only while the island shows it. A click turns the
/// duration into what is left, as in the full player.
class _IslandTime extends ConsumerStatefulWidget {
  const _IslandTime({
    required this.mediaItem,
    required this.live,
    required this.preview,
  });

  final MediaItem? mediaItem;

  /// Whether the island is open.
  final bool live;

  /// The position under a seek.
  final PlaybackSeekPreview preview;

  @override
  ConsumerState<_IslandTime> createState() => _IslandTimeState();
}

class _IslandTimeState extends ConsumerState<_IslandTime> {
  bool _left = PageChoices.playerTimeLeft;

  void _turn() {
    setState(() => _left = !_left);
    PageChoices.playerTimeLeft = _left;
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.mediaItem;
    if (item == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final kind = mediaKindOf(item);
    if (kind.isLive) return PlayerLiveMark(color: scheme.onSurfaceVariant);
    final clock = kind.isSpoken ? formatPlayerClock : formatClock;
    final duration = item.duration?.inSeconds ?? 0;
    final position = widget.live
        ? ref.watch(playbackPositionProvider.select((p) => p.inSeconds))
        : ref.read(playbackPositionProvider).inSeconds;
    final time = ValueListenableBuilder<Duration?>(
      valueListenable: widget.preview,
      builder: (context, held, _) {
        final elapsed = (held?.inSeconds ?? position).clamp(0, duration);
        final left = clock(duration - elapsed);
        return Text(
          '${clock(elapsed)} / ${_left ? '\u2212$left' : clock(duration)}',
          semanticsLabel: _left
              ? '${clock(elapsed)}, ${context.l10n.spokenTimeLeft(left)}'
              : null,
          // Time runs left to right in right-to-left layouts too.
          textDirection: TextDirection.ltr,
          maxLines: 1,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: scheme.onSurfaceVariant,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        );
      },
    );
    if (duration <= 0) return time;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _turn,
        child: SizedBox(height: 24, child: Center(widthFactor: 1, child: time)),
      ),
    );
  }
}

/// The progress along the card's bottom edge. It grows as the island opens,
/// and then takes a click or a drag.
class _IslandSeekLine extends StatelessWidget {
  const _IslandSeekLine({
    required this.mediaItem,
    required this.expanded,
    required this.preview,
  });

  final MediaItem? mediaItem;
  final bool expanded;
  final PlaybackSeekPreview preview;

  /// How far up from the edge the line can be caught.
  static const double reach = 12;

  static const double _rest = 3;
  static const double _grown = 6;

  @override
  Widget build(BuildContext context) {
    final item = mediaItem;
    final scheme = Theme.of(context).colorScheme;
    final motion = AppMotion.effects(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    return RepaintBoundary(
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: expanded ? _grown : _rest),
          duration: motion.duration,
          curve: motion.curve,
          builder: (context, thickness, child) => SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: thickness,
              activeTrackColor: scheme.primary,
              inactiveTrackColor: scheme.onSurface.withValues(alpha: 0.1),
              trackShape: const _EdgeTrackShape(),
              thumbShape: SliderComponentShape.noThumb,
              // Marks the spot under the pointer and the keyboard.
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 9),
            ),
            child: child!,
          ),
          child: playerSeekSlider(
            mediaId: item?.id,
            duration: item?.duration ?? Duration.zero,
            preview: preview,
            bare: true,
          ),
        ),
      ),
    );
  }
}

/// A flat track along the bottom of its slider, from edge to edge.
class _EdgeTrackShape extends SliderTrackShape {
  const _EdgeTrackShape();

  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) {
    final height = sliderTheme.trackHeight ?? 0;
    return Rect.fromLTWH(
      offset.dx,
      offset.dy + parentBox.size.height - height,
      parentBox.size.width,
      height,
    );
  }

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isEnabled = false,
    bool isDiscrete = false,
    required TextDirection textDirection,
  }) {
    final track = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
    );
    final played = thumbCenter.dx.clamp(track.left, track.right);
    context.canvas
      ..drawRect(
        Rect.fromLTRB(played, track.top, track.right, track.bottom),
        Paint()..color = sliderTheme.inactiveTrackColor!,
      )
      ..drawRect(
        Rect.fromLTRB(track.left, track.top, played, track.bottom),
        Paint()..color = sliderTheme.activeTrackColor!,
      );
  }
}

/// Previous, play and next as the phone's mini player draws them: filled
/// boxes that trade width under a press.
class _IslandTransport extends ConsumerWidget {
  const _IslandTransport({
    required this.enabled,
    required this.sidesClosed,
    required this.sidesOpacity,
  });

  final bool enabled;

  /// Previous and next are out of reach while the island is tucked in, and
  /// fade as it goes there.
  final bool sidesClosed;
  final Animation<double> sidesOpacity;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final transport = _watchTransport(context, ref, enabled: enabled);
    return SizedBox(
      width: _IslandMetrics.transport,
      child: ExpressivePlaybackTransport(
        colorScheme: Theme.of(context).colorScheme,
        playing: transport.playing,
        loading: transport.loading,
        dense: true,
        playTooltip: transport.playTooltip,
        previousTooltip: transport.previousTooltip,
        nextTooltip: transport.nextTooltip,
        previousIcon: transport.previousIcon,
        nextIcon: transport.nextIcon,
        onPlayPause: transport.onPlayPause,
        onPrevious: transport.onPrevious,
        onNext: transport.onNext,
        wrapButton: (slot, button) => slot == 1
            ? button
            : _PointerGate(
                closed: sidesClosed,
                child: FadeTransition(
                  opacity: sidesOpacity,
                  alwaysIncludeSemantics: true,
                  child: button,
                ),
              ),
      ),
    );
  }
}

/// What the open island holds after the transport: lyrics, Up Next, AirPlay
/// on a Mac, a download or Cast session while one runs, the volume and More.
class _IslandControls extends StatelessWidget {
  const _IslandControls({
    required this.fit,
    required this.kind,
    required this.enabled,
    required this.downloading,
    required this.casting,
    required this.airPlay,
    required this.airPlayMenu,
    required this.airPlayReady,
    required this.link,
    required this.canDismiss,
    required this.appTheme,
    required this.onMenu,
  });

  final _IslandFit fit;
  final MediaKind kind;
  final bool enabled;
  final bool downloading;
  final bool casting;

  /// The player AirPlay can send, null where it cannot.
  final String? airPlay;
  final DesktopAirPlayMenu airPlayMenu;
  final bool airPlayReady;
  final bool link;
  final bool canDismiss;
  final ThemeData appTheme;
  final ValueChanged<bool> onMenu;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final airPlay = this.airPlay;
    final airPlayInMore = airPlay != null && !fit.airPlay;
    final more = [
      if (!fit.modes && !kind.isLive)
        ...kind.isSong
            ? const [_BarExtra.shuffle, _BarExtra.repeat]
            : const [_BarExtra.stepPrevious, _BarExtra.stepNext],
      if (!fit.lyrics && !kind.isLive) _BarExtra.lyrics,
      if (!fit.upNext) _BarExtra.upNext,
      if (enabled) _BarExtra.sleep,
      if (desktopMiniPlayerSupported) _BarExtra.miniPlayer,
      if (enabled && kind.isSong) _BarExtra.design,
      if (link) _BarExtra.link,
      if (!downloading) _BarExtra.downloads,
      if (airPlayInMore) _BarExtra.airPlay,
      if (!casting) _BarExtra.cast,
      if (canDismiss) _BarExtra.dismiss,
    ];
    Widget slot(Widget button) =>
        SizedBox(width: _IslandMetrics.button, child: button);
    // The menus and sheets a button opens keep the app scheme.
    Widget app(Widget button) => slot(Theme(data: appTheme, child: button));
    // A button that comes and goes takes its room from the volume, as gently
    // as it comes. Without the volume none can give way.
    final motion = AppMotion.surface(context);
    Widget live(bool shown, Widget button, {Key? key}) => AnimatedSwitcher(
      key: key,
      duration: fit.volume ? motion.duration : Duration.zero,
      switchInCurve: motion.curve,
      switchOutCurve: motion.leaving,
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: SizeTransition(
          axis: Axis.horizontal,
          alignment: AlignmentDirectional.centerEnd,
          sizeFactor: animation,
          child: child,
        ),
      ),
      child: shown ? button : const SizedBox.shrink(key: ValueKey(0)),
    );
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        ValueListenableBuilder<DesktopInspectorPanel?>(
          valueListenable: desktopInspectorPanel,
          builder: (context, panel, _) => Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ..._inspectorToggles(
                context,
                panel,
                kind: kind,
                enabled: enabled,
                lyrics: fit.lyrics,
                upNext: fit.upNext,
              ).map(slot),
            ],
          ),
        ),
        live(
          // On its way out it must go with the volume that gave it room.
          key: ValueKey(('airplay', fit.volume)),
          airPlay != null && fit.airPlay,
          slot(
            DesktopAirPlayIconButton(
              playerId: airPlay ?? '',
              menu: airPlayMenu,
              ready: airPlayReady,
              onMenu: onMenu,
            ),
          ),
        ),
        live(downloading, app(const DesktopDownloadsButton())),
        live(casting, app(const DesktopCastButton())),
        if (fit.volume)
          Expanded(
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: 8),
              child: PlayerVolumeControl(
                foreground: scheme.onSurface,
                compact: true,
              ),
            ),
          ),
        app(
          Stack(
            alignment: Alignment.center,
            children: [
              _BarMoreButton(
                extras: more,
                enabled: enabled,
                color: scheme.onSurfaceVariant,
                airPlay: airPlayMenu,
                onMenu: onMenu,
              ),
              if (airPlayInMore && airPlayReady)
                Positioned.fill(
                  child: DesktopAirPlayAnchor(
                    playerId: airPlay,
                    menu: airPlayMenu,
                    onMenu: onMenu,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
