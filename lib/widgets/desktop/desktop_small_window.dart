part of 'desktop_navigation.dart';

/// Lays the sidebar's rows out at a width that fits them while the panel
/// folds or unfolds around them: the icons stay in place and no row is
/// squeezed on the way. The names fade rather than go in one frame.
class _SidebarContent extends StatelessWidget {
  const _SidebarContent({
    required this.icons,
    this.fills = true,
    required this.child,
  });

  final bool icons;

  /// Whether it takes the height it is given, or its rows' own.
  final bool fills;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final fold = _SidebarBackdrop.crossFade(context);
    final rows = AnimatedSwitcher(
      duration: fold.duration,
      switchInCurve: fold.curve,
      switchOutCurve: fold.leaving,
      layoutBuilder: (current, previous) => Stack(
        children: [
          for (final old in previous)
            Positioned.fill(
              key: old.key,
              top: fills ? 0 : null,
              child: IgnorePointer(child: old),
            ),
          ?current,
        ],
      ),
      child: KeyedSubtree(key: ValueKey(icons), child: _rows(icons)),
    );
    if (fills || fold.duration == Duration.zero) return rows;
    return AnimatedSize(
      duration: fold.duration,
      curve: fold.curve,
      alignment: Alignment.bottomCenter,
      child: rows,
    );
  }

  Widget _rows(bool icons) => LayoutBuilder(
    builder: (context, constraints) {
      final width = icons
          ? DesktopSidebar.iconsWidth(context)
          : math.max(constraints.maxWidth, DesktopSidebar.narrowestWidth);
      return ClipRect(
        child: OverflowBox(
          alignment: AlignmentDirectional.centerStart,
          minWidth: width,
          maxWidth: width,
          fit: fills ? OverflowBoxFit.max : OverflowBoxFit.deferToChild,
          child: child,
        ),
      );
    },
  );
}

/// Windows lower than this show the player alone while there is one: a page
/// between a title bar and the player would have no room left.
const double desktopLowWindowHeight = 360;

/// The smallest page area the shell lays out. A smaller window shows a part
/// of it instead of breaking the page.
const Size _smallestShell = Size(320, 300);

/// The Mornye sidebar beside the page: its width follows the window, the
/// edge it is dragged by and the icons-alone choice, so a resize frame lays
/// the sidebar out again without building it.
class _SidebarRoom extends StatefulWidget {
  const _SidebarRoom({required this.builder});

  final Widget Function({required bool icons}) builder;

  @override
  State<_SidebarRoom> createState() => _SidebarRoomState();
}

class _SidebarRoomState extends State<_SidebarRoom>
    with SingleTickerProviderStateMixin {
  /// 0 for the whole list, 1 for the icons alone.
  late final AnimationController _fold = AnimationController(
    vsync: this,
    value: desktopSidebarIcons.value ? 1 : 0,
  );

  /// The width the drag would give, before the limits.
  double _dragged = 0;

  @override
  void initState() {
    super.initState();
    desktopSidebarIcons.addListener(_follow);
  }

  void _follow() {
    final icons = desktopSidebarIcons.value;
    final motion = MediaQuery.disableAnimationsOf(context)
        ? const AppMotionSpec(Duration.zero, Curves.linear)
        : MornyeMotion.effects;
    setState(() {});
    if (motion.duration == Duration.zero) {
      _fold.value = icons ? 1 : 0;
    } else {
      _fold.animateTo(
        icons ? 1 : 0,
        duration: motion.duration,
        curve: motion.curve,
      );
    }
  }

  @override
  void dispose() {
    desktopSidebarIcons.removeListener(_follow);
    _fold.dispose();
    super.dispose();
  }

  /// The whole list's width and the icons' in the last frame. Only the
  /// frame's own builder reads the window, which leaves the sidebar alone.
  double _full = DesktopSidebar.width;
  double _icons = 0;

  void _startDrag(DragStartDetails _) =>
      _dragged = desktopSidebarIcons.value ? _icons : _full;

  void _drag(DragUpdateDetails details) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    _dragged += rtl ? -details.delta.dx : details.delta.dx;
    // Halfway between the icons and the narrowest list it falls to the
    // nearer of the two.
    final icons = _dragged < (_icons + DesktopSidebar.narrowestWidth) / 2;
    if (!icons) {
      desktopSidebarWidthChoice.value = _dragged.clamp(
        DesktopSidebar.narrowestWidth,
        DesktopSidebar.widestWidth,
      );
    }
    setDesktopSidebarIcons(icons);
  }

  @override
  Widget build(BuildContext context) {
    final sidebar = widget.builder(icons: desktopSidebarIcons.value);
    final handle = MouseRegion(
      cursor: SystemMouseCursors.resizeLeftRight,
      child: GestureDetector(
        key: const ValueKey('desktop-sidebar-edge'),
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onHorizontalDragStart: _startDrag,
        onHorizontalDragUpdate: _drag,
        onHorizontalDragEnd: (_) => saveDesktopSidebarWidth(),
        onDoubleTap: () => setDesktopSidebarIcons(!desktopSidebarIcons.value),
      ),
    );
    return ListenableBuilder(
      listenable: Listenable.merge([_fold, desktopSidebarWidthChoice]),
      builder: (context, content) {
        _full = DesktopSidebar.widthFor(
          MediaQuery.sizeOf(context).width,
          chosen: desktopSidebarWidthChoice.value,
        );
        _icons = DesktopSidebar.iconsWidth(context);
        return SizedBox(
          width: lerpDouble(_full, _icons, _fold.value.clamp(0.0, 1.0)),
          child: content,
        );
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          sidebar,
          PositionedDirectional(
            top: 0,
            bottom: 0,
            end: 0,
            width: 6,
            child: handle,
          ),
        ],
      ),
    );
  }
}

/// The Mornye sidebar over the page of a narrow window, opened from the bar
/// at the bottom and closed by a click beside it, Escape or a choice in it.
class _SidebarDrawer extends StatefulWidget {
  const _SidebarDrawer({required this.child});

  final Widget child;

  @override
  State<_SidebarDrawer> createState() => _SidebarDrawerState();
}

class _SidebarDrawerState extends State<_SidebarDrawer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _slide =
      AnimationController(
        vsync: this,
        value: desktopSidebarDrawerOpen.value ? 1 : 0,
      )..addStatusListener((status) {
        if (status.isDismissed || status.isForwardOrCompleted) setState(() {});
      });

  @override
  void initState() {
    super.initState();
    desktopSidebarDrawerOpen.addListener(_follow);
  }

  void _follow() {
    final open = desktopSidebarDrawerOpen.value ? 1.0 : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      _slide.value = open;
    } else {
      final motion = MornyeMotion.effects;
      _slide.animateTo(open, duration: motion.duration, curve: motion.curve);
    }
    setState(() {});
  }

  @override
  void dispose() {
    desktopSidebarDrawerOpen.removeListener(_follow);
    _slide.dispose();
    // A window made wide again shows the sidebar beside the page.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => desktopSidebarDrawerOpen.value = false,
    );
    super.dispose();
  }

  static void _close() => desktopSidebarDrawerOpen.value = false;

  @override
  Widget build(BuildContext context) {
    final open = desktopSidebarDrawerOpen.value;
    if (!open && _slide.isDismissed) return const SizedBox.shrink();
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final width = math.min(260.0, MediaQuery.sizeOf(context).width - 56);
    return IgnorePointer(
      ignoring: !open,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Semantics(
            label: MaterialLocalizations.of(context).modalBarrierDismissLabel,
            onTap: _close,
            child: GestureDetector(
              key: const ValueKey('desktop-sidebar-scrim'),
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTap: _close,
              child: FadeTransition(
                opacity: _slide,
                child: const ColoredBox(color: Color(0x59000000)),
              ),
            ),
          ),
          PositionedDirectional(
            top: 0,
            bottom: 0,
            start: 0,
            width: width,
            child: AnimatedBuilder(
              animation: _slide,
              builder: (context, child) => FractionalTranslation(
                translation: Offset((_slide.value - 1) * (rtl ? -1 : 1), 0),
                child: child,
              ),
              child: FocusScope(autofocus: true, child: widget.child),
            ),
          ),
        ],
      ),
    );
  }
}

/// The navigation at the bottom of a window too narrow for one at the side.
/// Material has the phone's floating bar with every destination. Mornye has
/// the main ones on glass and a button that opens the whole sidebar.
class _NarrowNavigation extends StatelessWidget {
  const _NarrowNavigation({
    required this.destinations,
    required this.selected,
    required this.onSelected,
  });

  final List<DesktopDestination> destinations;
  final ShellTab? selected;
  final ValueChanged<ShellTab> onSelected;

  static const double _margin = 12;
  static const double _mornyeHeight = 52;

  /// The room the bar takes at the bottom of the page, under the player.
  static double insetOf(BuildContext context) =>
      _margin +
      (context.isMornye ? _mornyeHeight : FloatingNavigationBar.height);

  @override
  Widget build(BuildContext context) =>
      context.isMornye ? _mornye(context) : _material(context);

  Widget _material(BuildContext context) {
    final bar = [
      for (final destination in destinations)
        NavigationDestination(
          icon: destination._barIcon(selected: false),
          selectedIcon: destination._barIcon(selected: true),
          label: destination.label,
        ),
    ];
    return Center(
      child: LayoutBuilder(
        builder: (context, constraints) => SizedBox(
          width: math.min(
            constraints.maxWidth,
            FloatingNavigationBar.widthFor(context, bar, slot: 56),
          ),
          child: FloatingNavigationBar(
            destinations: bar,
            selectedIndex: math.max(
              0,
              destinations.indexWhere((item) => item.tab == selected),
            ),
            onDestinationSelected: (index) =>
                onSelected(destinations[index].tab),
            blur: !desktopSoftwareRenderingFor(context),
          ),
        ),
      ),
    );
  }

  Widget _mornye(BuildContext context) {
    // The sidebar's order; Settings and the Store wait in the sidebar.
    final shown = [
      for (final tab in [
        ShellTab.home,
        ShellTab.radio,
        ShellTab.library,
        ShellTab.search,
      ])
        ...destinations.where((destination) => destination.tab == tab),
    ];
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: MornyeGlassPanel(
          radius: _mornyeHeight / 2,
          highlightBorder: true,
          highlightIntensity: 0.5,
          child: Material(
            type: MaterialType.transparency,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                children: [
                  AppIconButton(
                    key: const ValueKey('desktop-sidebar-open'),
                    tooltip: desktopTooltip(
                      context,
                      context.l10n.desktopShortcutToggleSidebar,
                      DesktopCommand.toggleSidebar,
                    ),
                    iconSize: 20,
                    color: Theme.of(context).colorScheme.onSurface,
                    icon: const AppIcon(CupertinoIcons.sidebar_left),
                    onPressed: () => desktopSidebarDrawerOpen.value = true,
                  ),
                  for (final destination in shown)
                    Expanded(child: _mornyeItem(context, destination)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _mornyeItem(BuildContext context, DesktopDestination destination) {
    final theme = Theme.of(context);
    final current = destination.tab == selected;
    final color = current
        ? theme.colorScheme.primary
        : theme.colorScheme.onSurface;
    return Semantics(
      button: true,
      selected: current,
      label: destination.label,
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('desktop-bar-${destination.tab.name}'),
        borderRadius: BorderRadius.circular(18),
        hoverColor: _SidebarRow.selectionFill(context, active: false),
        highlightColor: Colors.transparent,
        // Search focuses its field, as the sidebar's row does.
        onTap: destination.tab == ShellTab.search
            ? ShellNavigationService.requestSearch
            : () => onSelected(destination.tab),
        child: SizedBox(
          height: _mornyeHeight - 8,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AppIcon(
                current ? destination.selectedIcon : destination.icon,
                size: 20,
                color: color,
              ),
              const SizedBox(height: 2),
              Text(
                destination.label,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: color,
                  fontSize: 10,
                  height: 1.2,
                  fontWeight: FontWeight.w500,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
