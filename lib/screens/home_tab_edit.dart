part of 'home_tab.dart';

/// How long a heading or a row is held before it comes loose.
const _homeFoldHold = Duration(milliseconds: 340);

/// How long the list stays once a section taken from the page is let go.
const _homeFoldRest = Duration(milliseconds: 420);

/// How far a finger goes before it moves the section rather than holds it.
const _homeFoldSlop = 12.0;

/// Arranges Home: the page folds into its own list, or where it cannot (the
/// Mornye style and TV) another page has the list.
void _editHome(BuildContext context) {
  final fold = _HomeFoldScope.maybeOf(context);
  if (fold == null) {
    pushPage<void>(context, (_) => const HomeLayoutPage());
  } else {
    fold.open();
  }
}

/// The style of a section's name on the page.
TextStyle? _homeHeadingStyle(BuildContext context) {
  final theme = Theme.of(context);
  return theme.textTheme.titleLarge?.copyWith(
    color: theme.colorScheme.onSurface,
    fontSize: _homeDesktop(context) ? 18 : null,
    height: _homeDesktop(context) ? 24 / 18 : null,
    fontWeight: _homeDesktop(context) ? const FontWeight(650) : null,
  );
}

class _HomeFoldScope extends InheritedWidget {
  const _HomeFoldScope({required this.fold, required super.child});

  final _HomeFoldHostState fold;

  static _HomeFoldHostState? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_HomeFoldScope>()?.fold;

  @override
  bool updateShouldNotify(_HomeFoldScope oldWidget) => fold != oldWidget.fold;
}

/// The page in [child], which folds into the list that arranges it: from its
/// Edit Home button, or by a section's heading that is held and dragged.
class _HomeFoldHost extends ConsumerStatefulWidget {
  const _HomeFoldHost({required this.scroll, required this.child});

  /// The page's own scrolling.
  final ScrollController scroll;
  final Widget child;

  @override
  ConsumerState<_HomeFoldHost> createState() => _HomeFoldHostState();
}

class _HomeFoldHostState extends ConsumerState<_HomeFoldHost>
    with TickerProviderStateMixin {
  final _page = GlobalKey();
  final _list = GlobalKey();
  final _listScroll = ScrollController();
  FoldMotion? _motion;

  /// Back and Escape close the list through the route's own history.
  LocalHistoryEntry? _back;
  bool _opening = false;
  bool _visible = true;
  Timer? _rest;

  /// Where the finger is, and how far under its row's top it took it.
  Offset? _finger;
  double _grip = 0;

  /// Where it took the section, and the place that had in the list.
  Offset _taken = Offset.zero;
  int _place = 0;

  /// The finger took a section from the page, and has moved it since.
  bool _fromPage = false;
  bool _dragged = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.disableAnimationsOf(context);
    _visible = TickerMode.valuesOf(context).enabled;
    // A tab can leave under a finger. Undo that drag and finish the fold
    // so a muted ticker does not keep a picture of the page alive.
    if (!_visible) _release(cancelled: true);
    _motion?.still = !_visible || still;
  }

  @override
  void dispose() {
    _rest?.cancel();
    _motion?.dispose();
    _motion = null;
    final back = _back;
    _back = null;
    back?.remove();
    _listScroll.dispose();
    super.dispose();
  }

  HomeArrangement _arrangement(bool radio) => HomeArrangement(
    mornye: false,
    stage: true,
    player: ref.read(playerUiEnabledProvider),
    radio: radio,
  );

  List<HomeSection> get _listed {
    final settings = ref.read(settingsProvider);
    return _arrangement(settings.showRadioTab).listed(settings.homeLayout);
  }

  static EdgeInsetsDirectional _marginOf(BuildContext context) {
    if (_homeDesktop(context)) {
      return const EdgeInsetsDirectional.only(
        start: _homeCoversStart,
        end: _homeCoversEnd,
        top: _homeCoversTop,
      );
    }
    final side = 16 + homeContentInset(context);
    return EdgeInsetsDirectional.only(
      start: side,
      end: side,
      top: _homeStageTop,
    );
  }

  static FoldForm _formOf(BuildContext context, double width) => FoldForm.of(
    width,
    textScale: MediaQuery.textScalerOf(context).scale(16) / 16,
    outer: context.tokens.radiusCard,
  );

  FoldedPage? _picture() => FoldedPage.of(
    _page,
    nameOf: (section) => homeSectionName(context.l10n, section, stage: true),
  );

  void open([HomeSection? taken]) {
    if (_motion != null || _opening) return;
    _opening = true;
    // After a frame nothing on the page waits to be painted.
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => _fold(taken))
      ..ensureVisualUpdate();
  }

  void _fold(HomeSection? taken) {
    _opening = false;
    if (!mounted || !_visible) return;
    final box = _page.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final page = _picture();
    final margin = _marginOf(context);
    final motion = _motion = FoldMotion(
      this,
      form: _formOf(
        context,
        math.min(box.size.width - margin.horizontal, FoldForm.maxWidth),
      ),
      order: _listed,
      still: MediaQuery.disableAnimationsOf(context),
      onClosed: _closed,
      onFrame: _scrollAlong,
    );
    final back = _back = LocalHistoryEntry(onRemove: _unfold);
    ModalRoute.of(context)?.addLocalHistoryEntry(back);
    setState(() => motion.fold(page));
    if (taken == null) {
      _pageToTop();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_motion == motion && _finger != null) {
          _grip = _formOf(context, FoldForm.maxWidth).height / 2;
          _place = motion.order.indexOf(taken);
          motion.hold(taken, _top);
        }
      });
    }
  }

  void close() => _back?.remove();

  /// The page opens again from its top. It goes there while the list covers
  /// it, but not under a finger: a heading that scrolls away loses its drag.
  void _pageToTop() {
    if (widget.scroll.hasClients) widget.scroll.jumpTo(0);
  }

  void _unfold() {
    _back = null;
    final motion = _motion;
    if (!mounted || motion == null || motion.closes) return;
    _rest?.cancel();
    _finger = null;
    motion.drop();
    _commit(motion);
    _pageToTop();
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted && _motion == motion) motion.unfold(_picture());
      })
      ..ensureVisualUpdate();
  }

  void _closed() {
    final motion = _motion;
    setState(() => _motion = null);
    WidgetsBinding.instance.addPostFrameCallback((_) => motion?.dispose());
  }

  void _commit(FoldMotion motion) {
    final settings = ref.read(settingsProvider);
    final home = _arrangement(settings.showRadioTab);
    final layout = settings.homeLayout;
    final order = motion.order;
    if (listEquals(home.listed(layout), order)) return;
    ref
        .read(settingsProvider.notifier)
        .setHomeLayout(home.arranged(layout, order));
  }

  /// The place in the list the finger holds its row at.
  double get _top => _inList(_finger!) - _grip;

  double _inList(Offset finger) {
    final list = _list.currentContext?.findRenderObject();
    return list is RenderBox ? list.globalToLocal(finger).dy : 0;
  }

  Offset _origin() {
    final list = _list.currentContext?.findRenderObject();
    return list is RenderBox
        ? list.localToGlobal(Offset.zero, ancestor: context.findRenderObject())
        : Offset.zero;
  }

  /// Takes [section] off the page by its heading, or off the list.
  void _grab(HomeSection section, Offset finger, {required bool fromPage}) {
    final motion = _motion;
    if (!_visible || fromPage != (motion == null)) return;
    _rest?.cancel();
    _finger = _taken = finger;
    _fromPage = fromPage;
    _dragged = false;
    if (!isDesktopPlatform) HapticFeedback.mediumImpact();
    if (motion == null) {
      open(section);
    } else {
      _grip = _inList(finger) - motion.topOf(section);
      _place = motion.order.indexOf(section);
      motion.hold(section, _top);
    }
  }

  void _drag(Offset finger) {
    if (_finger == null) return;
    _dragged |= (finger - _taken).distance > _homeFoldSlop;
    _finger = finger;
    _follow();
  }

  void _follow() {
    if ((_motion?.move(_top) ?? false) && !isDesktopPlatform) {
      HapticFeedback.selectionClick();
    }
  }

  void _release({bool cancelled = false}) {
    if (_finger == null) return;
    _finger = null;
    final motion = _motion;
    if (motion != null) {
      // Held only, it goes back to where it was.
      final held = motion.held;
      if (held != null && !_dragged && !cancelled) motion.place(held, _place);
      motion.drop();
      if (cancelled) {
        motion.arrange(_listed);
      } else {
        _commit(motion);
      }
      _pageToTop();
    }
    // Moved, the section is where it should be. Held only, the list is what
    // was asked for.
    if (!cancelled && _fromPage && _dragged) {
      _rest = Timer(_homeFoldRest, close);
    }
  }

  void _nudge(HomeSection section, int by) {
    final motion = _motion;
    if (motion == null) return;
    motion.place(section, motion.order.indexOf(section) + by);
    _commit(motion);
  }

  /// Scrolls a list longer than the page while a row is held at its edge.
  bool _scrollAlong(double seconds) {
    final finger = _finger;
    final box = context.findRenderObject();
    if (finger == null || box is! RenderBox || !_listScroll.hasClients) {
      return false;
    }
    const edge = 72.0;
    final at = box.globalToLocal(finger).dy;
    final top = MediaQuery.paddingOf(context).top + kToolbarHeight + edge;
    final bottom = box.size.height - context.navBarBottomInset - edge;
    final pull = at > bottom
        ? math.min(1.0, (at - bottom) / edge)
        : at < top
        ? math.max(-1.0, (at - top) / edge)
        : 0.0;
    if (pull == 0) return false;
    if (seconds == 0) return true;
    final scroll = _listScroll.position;
    final to = (scroll.pixels + pull * 900 * seconds).clamp(
      scroll.minScrollExtent,
      scroll.maxScrollExtent,
    );
    if (to == scroll.pixels) return false;
    _listScroll.jumpTo(to);
    _follow();
    return true;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      settingsProvider.select((s) => (s.homeLayout, s.showRadioTab)),
      (_, _) => _motion?.arrange(_listed),
    );
    final motion = _motion;
    final edits = motion != null;
    return _HomeFoldScope(
      fold: this,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ExcludeFocus(
            excluding: edits,
            child: ExcludeSemantics(
              excluding: edits,
              child: IgnorePointer(
                ignoring: edits,
                child: RepaintBoundary(
                  key: _page,
                  child: TickerMode(enabled: !edits, child: widget.child),
                ),
              ),
            ),
          ),
          if (motion != null) _HomeFoldLayer(fold: this, motion: motion),
        ],
      ),
    );
  }
}

/// A drag of [child] that starts where a finger rests on it, or as a mouse
/// pulls it.
class _HomeFoldDrag extends StatelessWidget {
  const _HomeFoldDrag({
    super.key,
    required this.fold,
    required this.onGrab,
    this.atOnce = false,
    required this.child,
  });

  final _HomeFoldHostState fold;
  final ValueChanged<Offset> onGrab;

  /// A finger needs no rest on it, as on a handle.
  final bool atOnce;
  final Widget child;

  static const _fingers = {
    PointerDeviceKind.touch,
    PointerDeviceKind.stylus,
    PointerDeviceKind.invertedStylus,
    PointerDeviceKind.unknown,
  };

  @override
  Widget build(BuildContext context) {
    // Taken as soon as the list around it would scroll.
    final settings = MediaQuery.maybeGestureSettingsOf(context);
    void drags(DragGestureRecognizer drag) => drag
      ..gestureSettings = settings
      ..onStart = ((details) => onGrab(details.globalPosition))
      ..onUpdate = ((details) => fold._drag(details.globalPosition))
      ..onEnd = ((_) => fold._release())
      ..onCancel = (() => fold._release(cancelled: true));
    return Listener(
      onPointerCancel: (_) => fold._release(cancelled: true),
      child: RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        gestures: {
          PanGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<PanGestureRecognizer>(
                () => PanGestureRecognizer(
                  supportedDevices: const {PointerDeviceKind.mouse},
                ),
                drags,
              ),
          if (atOnce)
            VerticalDragGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<
                  VerticalDragGestureRecognizer
                >(
                  () =>
                      VerticalDragGestureRecognizer(supportedDevices: _fingers),
                  drags,
                )
          else
            LongPressGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<
                  LongPressGestureRecognizer
                >(
                  () => LongPressGestureRecognizer(
                    duration: _homeFoldHold,
                    supportedDevices: _fingers,
                  ),
                  (press) => press
                    ..onLongPressStart = ((details) =>
                        onGrab(details.globalPosition))
                    ..onLongPressMoveUpdate = ((details) =>
                        fold._drag(details.globalPosition))
                    ..onLongPressEnd = ((_) => fold._release()),
                ),
        },
        child: child,
      ),
    );
  }
}

/// A section's heading, by which it can be taken to another place.
class _HomeFoldHeading extends StatelessWidget {
  const _HomeFoldHeading({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final fold = _HomeFoldScope.maybeOf(context);
    final section = FoldSection.maybeOf(context);
    if (fold == null || section == null) return child;
    return _HomeFoldDrag(
      fold: fold,
      onGrab: (finger) => fold._grab(section, finger, fromPage: true),
      child: child,
    );
  }
}

/// Shows [child] between two points of the fold.
class _HomeFoldFade extends StatelessWidget {
  const _HomeFoldFade({
    required this.motion,
    required this.from,
    required this.to,
    this.grows = false,
    required this.child,
  });

  final FoldMotion motion;
  final double from;
  final double to;
  final bool grows;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: motion.transition,
    child: child,
    builder: (context, child) {
      final shown = segment(motion.open, from, to);
      return Opacity(
        opacity: shown,
        child: Transform.scale(
          scale: grows ? mix(0.8, 1, shown) : 1,
          child: child,
        ),
      );
    },
  );
}

/// The list over the page, from the first frame of its fold to the last.
class _HomeFoldLayer extends ConsumerWidget {
  const _HomeFoldLayer({required this.fold, required this.motion});

  final _HomeFoldHostState fold;
  final FoldMotion motion;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final computer = _homeDesktop(context);
    final (layout, radio) = ref.watch(
      settingsProvider.select((s) => (s.homeLayout, s.showRadioTab)),
    );
    final home = fold._arrangement(radio);
    final sections = home.listed(layout)
      ..sort((a, b) => a.index.compareTo(b.index));
    final heading = _homeHeadingStyle(context);
    final covered = [
      for (final section in sections)
        if (ref.watch(settingsProvider.select((s) => s.homeShows(section)))
            case final shown)
          (
            section,
            shown,
            _HomeFoldThumbs.of(context, ref, section, shown: shown),
          ),
    ];

    final done = _HomeFoldFade(
      motion: motion,
      from: 0.4,
      to: 0.9,
      grows: true,
      child: SizedBox(
        height: computer ? 40 : null,
        child: ExpressiveButton(
          key: const ValueKey('home-edit-done'),
          onPressed: fold.close,
          // Leaves larger text its height on a computer's lower button.
          style: const ButtonStyle(
            padding: WidgetStatePropertyAll(
              EdgeInsets.symmetric(horizontal: 24),
            ),
          ),
          child: Text(l10n.dialogDone, maxLines: 1),
        ),
      ),
    );
    final header = AppSliverHeader.tabRoot(
      alignToContent: true,
      contentInset: computer
          ? _homeCoversStart - _homeCoversEnd
          : homeContentInset(context),
      title: l10n.homeEdit,
      markTitle: l10n.homeEdit,
      titleTrailing: computer ? null : done,
      titleTrailingWidth: computer
          ? null
          : _homeTextWidth(
                  context,
                  l10n.dialogDone,
                  theme.textTheme.titleSmall,
                ) +
                72,
      headingEnd: computer ? done : null,
    );

    final quiet = theme.textTheme.bodyMedium?.copyWith(
      color: colorScheme.onSurfaceVariant,
    );
    final end = _HomeFoldFade(
      motion: motion,
      from: 0.6,
      to: 1,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (home.keepsShortcuts) ...[
            const SizedBox(height: 16),
            const _HomeFoldKeptRow(section: HomeSection.shortcuts),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 20, 8, 8),
            child: Text(l10n.homeEditHint, style: quiet),
          ),
          if (!layout.isDefault)
            ExpressiveButton(
              key: const ValueKey('home-reset'),
              text: true,
              style: TextButton.styleFrom(
                foregroundColor: colorScheme.onSurfaceVariant,
              ),
              onPressed: () => confirmHomeReset(context, ref),
              icon: const Icon(Icons.restart_alt),
              child: Text(l10n.homeReset),
            ),
          const SizedBox(height: 24),
        ],
      ),
    );

    final list = SliverPadding(
      padding: _HomeFoldHostState._marginOf(context),
      sliver: SliverToBoxAdapter(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = math.min(constraints.maxWidth, FoldForm.maxWidth);
            final form = _HomeFoldHostState._formOf(context, width);
            motion.resize(form);
            return Align(
              alignment: AlignmentDirectional.topStart,
              child: SizedBox(
                width: width,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    KeyedSubtree(
                      key: fold._list,
                      child: FoldList(
                        motion: motion,
                        form: form,
                        headingSize: heading?.fontSize ?? 22,
                        ground: settingsGroupColor(context),
                        lifted: colorScheme.surfaceContainerHighest,
                        originOf: fold._origin,
                        rows: [
                          for (final (section, shown, covers) in covered)
                            (
                              section: section,
                              covers: math.min(covers.length, form.thumbs),
                              marks: covers.isNotEmpty
                                  ? math.min(covers.length, form.thumbs)
                                  : section == HomeSection.shortcuts
                                  ? form.thumbs
                                  : 1,
                              name: _HomeFoldName(
                                section: section,
                                style: heading,
                              ),
                              thumbs: _HomeFoldThumbs(
                                section: section,
                                form: form,
                                covers: covers.take(form.thumbs).toList(),
                                shown: shown,
                              ),
                              controls: _HomeFoldControls(
                                fold: fold,
                                section: section,
                              ),
                            ),
                        ],
                      ),
                    ),
                    end,
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );

    return ListenableBuilder(
      listenable: motion.transition,
      builder: (context, child) => Opacity(
        opacity: motion.cover,
        child: IgnorePointer(ignoring: !motion.takesTouch, child: child),
      ),
      child: PlayerArtworkSurface(
        surface: colorScheme.surface,
        child: Material(
          type: MaterialType.transparency,
          child: Stack(
            fit: StackFit.expand,
            children: [
              FoldRest(motion: motion),
              CustomScrollView(
                key: const ValueKey('home-edit-list'),
                controller: fold._listScroll,
                slivers: [
                  ListenableBuilder(
                    listenable: motion.transition,
                    builder: (context, header) => SliverOpacity(
                      opacity: segment(motion.open, FoldForm.titleTurn, 0.5),
                      sliver: header,
                    ),
                    child: header,
                  ),
                  list,
                  const NavBarSliverSpacer(),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HomeFoldName extends ConsumerWidget {
  const _HomeFoldName({required this.section, required this.style});

  final HomeSection section;
  final TextStyle? style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shown = ref.watch(
      settingsProvider.select((s) => s.homeShows(section)),
    );
    // A hidden section reads as set aside.
    return ExcludeSemantics(
      child: Text(
        homeSectionName(context.l10n, section, stage: true),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: style?.copyWith(
          color: shown ? null : Theme.of(context).colorScheme.onSurfaceVariant,
          fontSize: FoldForm.nameSize,
          height: 1.25,
        ),
      ),
    );
  }
}

/// The handle and the switch of a row, which can be dragged by all of it.
class _HomeFoldControls extends ConsumerWidget {
  const _HomeFoldControls({required this.fold, required this.section});

  final _HomeFoldHostState fold;
  final HomeSection section;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shown = ref.watch(
      settingsProvider.select((s) => s.homeShows(section)),
    );
    void show(bool visible) => ref
        .read(settingsProvider.notifier)
        .setHomeSectionVisible(section, visible);
    void grab(Offset finger) => fold._grab(section, finger, fromPage: false);
    final words = WidgetsLocalizations.of(context);
    final name = homeSectionName(context.l10n, section, stage: true);
    return Semantics(
      container: true,
      label: name,
      toggled: shown,
      onTap: () => show(!shown),
      customSemanticsActions: {
        CustomSemanticsAction(label: words.reorderItemUp): () =>
            fold._nudge(section, -1),
        CustomSemanticsAction(label: words.reorderItemDown): () =>
            fold._nudge(section, 1),
      },
      excludeSemantics: true,
      child: Stack(
        fit: StackFit.expand,
        children: [
          MouseRegion(
            cursor: SystemMouseCursors.grab,
            child: _HomeFoldDrag(
              fold: fold,
              onGrab: grab,
              child: const SizedBox.expand(),
            ),
          ),
          PositionedDirectional(
            start: 0,
            top: 0,
            bottom: 0,
            width: FoldForm.nameStart,
            child: MouseRegion(
              cursor: SystemMouseCursors.grab,
              child: _HomeFoldDrag(
                key: ValueKey('home-edit-grip-${section.name}'),
                fold: fold,
                atOnce: true,
                onGrab: grab,
                child: Icon(
                  Icons.drag_handle,
                  size: 22,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
          PositionedDirectional(
            end: FoldForm.switchEnd,
            top: 0,
            bottom: 0,
            child: Center(
              child: AppSwitch(value: shown, onChanged: show),
            ),
          ),
        ],
      ),
    );
  }
}

/// A section with a place of its own on the page, which is only shown or
/// hidden.
class _HomeFoldKeptRow extends ConsumerWidget {
  const _HomeFoldKeptRow({required this.section});

  final HomeSection section;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shown = ref.watch(
      settingsProvider.select((s) => s.homeShows(section)),
    );
    void show(bool visible) => ref
        .read(settingsProvider.notifier)
        .setHomeSectionVisible(section, visible);
    return MergeSemantics(
      child: Container(
        constraints: const BoxConstraints(minHeight: 68),
        padding: const EdgeInsetsDirectional.only(end: FoldForm.switchEnd),
        decoration: BoxDecoration(
          color: settingsGroupColor(context),
          borderRadius: context.tokens.borderRadiusCard,
        ),
        child: Row(
          children: [
            SizedBox(
              width: FoldForm.nameStart,
              child: Icon(
                homeSectionIcon(section, stage: true),
                size: 22,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            Expanded(
              child: Text(
                homeSectionName(context.l10n, section, stage: true),
                style: _homeHeadingStyle(
                  context,
                )?.copyWith(fontSize: FoldForm.nameSize, height: 1.25),
              ),
            ),
            AppSwitch(value: shown, onChanged: show),
          ],
        ),
      ),
    );
  }
}

/// The first covers of a section, small, or its icon.
class _HomeFoldThumbs extends ConsumerWidget {
  const _HomeFoldThumbs({
    required this.section,
    required this.form,
    required this.covers,
    required this.shown,
  });

  final HomeSection section;
  final FoldForm form;
  final List<StageCover> covers;
  final bool shown;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final icons = covers.isNotEmpty
        ? const <IconData>[]
        : section == HomeSection.shortcuts
        ? const _HomeShortcuts().icons(context, ref).take(form.thumbs).toList()
        : [homeSectionIcon(section, stage: true)];
    final motion = AppMotion.effects(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    Widget at(int index, int count, Widget child) => PositionedDirectional(
      end: form.thumbAt(index, count) - FoldForm.thumb / 2,
      top: (form.height - FoldForm.thumb) / 2,
      width: FoldForm.thumb,
      height: FoldForm.thumb,
      child: AnimatedScale(
        scale: shown ? 1 : 0.8,
        duration: motion.duration,
        curve: motion.curve,
        child: child,
      ),
    );
    return ExcludeSemantics(
      child: IgnorePointer(
        child: AnimatedOpacity(
          opacity: shown ? 1 : 0.38,
          duration: motion.duration,
          curve: motion.curve,
          child: Stack(
            children: [
              for (final (index, cover) in covers.indexed)
                at(
                  index,
                  covers.length,
                  ClipPath(
                    clipper: const _HomeFoldThumbShape(),
                    child: cover(context, FoldForm.thumb),
                  ),
                ),
              for (final (index, icon) in icons.indexed)
                at(
                  index,
                  icons.length,
                  Padding(
                    padding: const EdgeInsets.all(2),
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        color: colorScheme.surfaceContainerHighest,
                        shape: const CircleBorder(),
                      ),
                      child: Icon(
                        context.adaptiveIcon(icon),
                        size: 15,
                        color: colorScheme.onSurfaceVariant,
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

  /// What [section] shows first. One that asks the network is only read while
  /// Home shows it.
  static List<StageCover> of(
    BuildContext context,
    WidgetRef ref,
    HomeSection section, {
    required bool shown,
  }) {
    T? read<T>(ProviderListenable<AsyncValue<T>> provider) =>
        ref.watch(provider.select((s) => s.value));
    List<StageCover> songs(Iterable<UnifiedLibraryItem>? items) => [
      for (final item
          in items?.take(FoldedPage.flights) ?? const <UnifiedLibraryItem>[])
        (context, side) =>
            LibraryItemArtwork(item: item, size: side, iconSize: side / 2),
    ];
    List<StageCover> albums(Iterable<LibraryBrowseEntry> entries) => [
      for (final entry in entries.take(FoldedPage.flights))
        _homeAlbumCover(context, ref, entry).art,
    ];
    StageCover online(String? url) =>
        (context, side) => PlayerArtwork(
          artUri: url,
          colorScheme: Theme.of(context).colorScheme,
          cacheWidth: _homeCacheWidth(context, side),
          iconSize: side / 2,
        );

    switch (section) {
      case HomeSection.mixes:
        final saved = _HomeStageSection.resumes(ref)
            ? ref.watch(playbackResumeProvider.select((s) => s.value))?.media
            : null;
        final mixes = read(libraryMixesProvider) ?? const <LibraryMixView>[];
        final loved = ref.watch(
          libraryCollectionsProvider.select((s) => s.loved.firstOrNull?.track),
        );
        return [
          if (saved != null) online(saved.toMediaItem().artUri?.toString()),
          for (final mix in mixes.where((mix) => mix.items.isNotEmpty).take(1))
            ...songs(mix.items.take(1)),
          if (loved != null)
            (context, side) => CollageTrackCover(
              track: loved,
              size: side,
              placeholder: (context) => _HomeLovedArt(size: side),
            ),
          ...albums(read(homeLibraryAlbumsProvider) ?? const []),
        ];
      case HomeSection.quickPlay:
        return songs(read(homeQuickSongsProvider));
      case HomeSection.recentlyAdded:
        return songs(read(homeRecentlyAddedProvider)?.items);
      case HomeSection.pins:
        return [
          for (final pin in ref.watch(homePinsProvider).take(3))
            _homePinCover(context, ref, pin).art,
        ];
      case HomeSection.continueListening:
        final saved = ref
            .watch(playbackResumeProvider.select((s) => s.value))
            ?.media;
        return [
          if (saved != null) online(saved.toMediaItem().artUri?.toString()),
        ];
      case HomeSection.stations:
        final stations = ref.watch(radioProvider.select((s) => s.favorites));
        return [
          for (final station in stations.take(3))
            _homeStationCover(context, ref, station, stations).art,
        ];
      case HomeSection.spokenContinue:
        return [
          for (final item
              in read(_homeSpokenContinueProvider)?.take(3) ??
                  const <_HomeSpokenItem>[])
            _homeSpokenItemCover(context, ref, item).art,
        ];
      case HomeSection.onRepeat:
        final songs = read(homeOnRepeatProvider) ?? const <HomeRepeatTrack>[];
        if (songs.isEmpty) {
          return albums(
            (read(homeLibraryAlbumsProvider) ?? const []).skip(
              _homeTopPickLibraryAlbums,
            ),
          );
        }
        return [
          for (var i = 0; i < math.min(3, songs.length); i++)
            _homeRepeatCover(context, ref, songs, i).art,
        ];
      case HomeSection.newEpisodes when shown:
        return [
          for (final view
              in read(podcastLatestProvider)?.take(3) ??
                  const <PodcastEpisodeView>[])
            _homeEpisodeCover(ref, view).art,
        ];
      case HomeSection.recommended when shown:
        return [
          for (final track
              in read(homeRecommendationsProvider)?.take(3) ?? const <Track>[])
            online(track.coverUrl),
        ];
      case HomeSection.newReleases when shown:
        return [
          for (final release
              in read(homeNewReleasesProvider)?.take(3) ??
                  const <WeeklyRelease>[])
            online(release.coverUrl),
        ];
      default:
        return const [];
    }
  }
}

class _HomeFoldThumbShape extends CustomClipper<Path> {
  const _HomeFoldThumbShape();

  @override
  Path getClip(Size size) => placePath(
    SoftShape.cookie9.path,
    size.width / 2,
    size.height / 2,
    size.shortestSide / 2,
  );

  @override
  bool shouldReclip(_HomeFoldThumbShape oldClipper) => false;
}
