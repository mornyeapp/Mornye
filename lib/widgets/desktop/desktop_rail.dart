part of 'desktop_navigation.dart';

/// The expanded Material rail's width.
const double desktopSidebarWidth = 236;

/// The collapsed Material rail's width.
const double desktopCollapsedRailWidth = 96;

/// The rail's panel stays this far from the window's edges and the page.
const double _panelMargin = 12;

/// Every row's fill is a stadium this high, [_rowInset] from the panel's
/// sides, so it runs parallel to the panel's round corners.
const double _rowHeight = 56;
const double _rowInset = 8;
const double _panelRadius = _rowHeight / 2 + _rowInset;

/// A row with the space around it, the distance between two rows.
const double _rowExtent = _rowHeight + 2;

/// The covers and the profile picture end further in than the glyphs.
const double _glyphLabelStart = 56;
const double _pictureLabelStart = 64;

/// The room of a label that starts at [start], in the expanded rail.
double _labelWidth(double start) =>
    desktopSidebarWidth - (_panelMargin + _rowInset) * 2 - start - 16;

/// What the rail's width asks of its rows: [labelled] rows carry their
/// label, which [labels] fades while the rail widens and narrows.
typedef _RailState = ({bool extended, bool labelled, Animation<double> labels});

/// The Material computer's navigation: one round panel that floats beside
/// the page as the player floats over it. It holds the app's icon and name,
/// the destinations, the user's playlists as covers when [onOpenLibraryLink]
/// opens them, and the Store and Settings at the bottom.
///
/// Collapsed it shows icons and covers alone, named by tooltips; expanded to
/// [desktopSidebarWidth] when [extended], their labels too. The rows keep
/// their place and shape and only grow longer, so the width is all that
/// moves. The app's icon toggles it when [onToggleExtended] is set.
class DesktopNavigationRail extends ConsumerStatefulWidget {
  const DesktopNavigationRail({
    super.key,
    required this.destinations,
    required this.selected,
    required this.onSelected,
    required this.extended,
    this.onToggleExtended,
    this.onOpenLibraryLink,
  });

  final List<DesktopDestination> destinations;
  final ShellTab? selected;
  final ValueChanged<ShellTab> onSelected;
  final bool extended;

  /// Collapses or expands the rail; null hides the app's icon that does it,
  /// as in windows too narrow for the expanded rail.
  final VoidCallback? onToggleExtended;

  /// Opens a playlist ([DesktopSidebarLink.playlistId]), the loved songs
  /// ([DesktopSidebarLink.lovedId]) or the list of playlists
  /// ([DesktopSidebarLink.allPlaylistsId]) in the Library tab.
  final ValueChanged<String>? onOpenLibraryLink;

  @override
  ConsumerState<DesktopNavigationRail> createState() =>
      _DesktopNavigationRailState();
}

class _DesktopNavigationRailState extends ConsumerState<DesktopNavigationRail>
    with SingleTickerProviderStateMixin {
  /// The app's icon: its mark comes out as large as the glyphs below it.
  static const double _appIconSize = 40;
  static const double _menuHeight = _appIconSize + 32;

  /// The Store is set up once, so it waits at the bottom over Settings.
  static const _pinned = [ShellTab.repository, ShellTab.settings];

  // Bounded, so a spring's overshoot never narrows the page beside it.
  late final AnimationController _expansion = AnimationController(
    vsync: this,
    value: widget.extended ? 1 : 0,
  )..addStatusListener(_onExpansion);
  late final CurvedAnimation _labels = CurvedAnimation(
    parent: _expansion,
    curve: const Interval(0.4, 1),
  );

  void _onExpansion(AnimationStatus status) {
    // The labels leave the rail once it has narrowed.
    if (status.isDismissed) setState(() {});
  }

  @override
  void didUpdateWidget(DesktopNavigationRail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.extended == oldWidget.extended) return;
    final motion = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    if (widget.extended) {
      _expansion.animateTo(1, duration: motion.duration, curve: motion.curve);
    } else {
      _expansion.animateBack(0, duration: motion.duration, curve: motion.curve);
    }
  }

  @override
  void dispose() {
    _labels.dispose();
    _expansion.dispose();
    super.dispose();
  }

  /// Library leaves an open playlist for the Library root, as the root link
  /// does in the Mornye sidebar; switching tabs alone would show the
  /// playlist again.
  void _select(ShellTab tab) {
    final openLink = widget.onOpenLibraryLink;
    if (tab == ShellTab.library &&
        openLink != null &&
        desktopSidebarLink.value != null) {
      openLink(DesktopSidebarLink.libraryRootId);
    } else {
      widget.onSelected(tab);
    }
  }

  Widget _menu(BuildContext context) => SizedBox.square(
    dimension: _menuHeight,
    child: Center(
      child: AppIconButton(
        key: const ValueKey('desktop-rail-menu'),
        tooltip: desktopTooltip(
          context,
          context.l10n.desktopShortcutToggleSidebar,
          DesktopCommand.toggleSidebar,
        ),
        // A computer always wears the brand icon; hover frames it.
        style: IconButton.styleFrom(
          padding: const EdgeInsets.all(4),
          minimumSize: const Size.square(_appIconSize + 8),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(
              AppIconMark.cornerRadius(_appIconSize) + 4,
            ),
          ),
        ),
        icon: const OpeningSpot(
          place: OpeningPlace.icon,
          child: AppIconMark(icon: AppIconVariant.brand, size: _appIconSize),
        ),
        onPressed: widget.onToggleExtended,
      ),
    ),
  );

  /// The app's icon, and its name over the rows' labels while they show.
  Widget _header(BuildContext context, _RailState rail) => SizedBox(
    height: _menuHeight,
    child: Stack(
      children: [
        PositionedDirectional(start: 0, child: _menu(context)),
        if (rail.labelled)
          PositionedDirectional(
            start: _rowInset + _pictureLabelStart,
            top: 0,
            bottom: 0,
            // Laid out once for the expanded rail, as the labels are.
            width: _labelWidth(_pictureLabelStart),
            child: FadeTransition(
              opacity: rail.labels,
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  AppInfo.appName,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.fade,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _destination(
    DesktopDestination destination,
    _RailState rail, {
    required bool selected,
    required String name,
  }) {
    // Settings holds the profile; without a name it keeps its own.
    final named = destination._wearsProfile && name.isNotEmpty;
    final label = named ? name : destination.label;
    return _RailRow(
      key: ValueKey('desktop-rail:${destination.tab.name}'),
      rail: rail,
      label: label,
      labelStart: destination._wearsProfile
          ? _pictureLabelStart
          : _glyphLabelStart,
      tooltip: destination.tab == ShellTab.search
          ? desktopTooltip(context, label, DesktopCommand.search)
          : desktopDestinationTooltip(
              context,
              label,
              widget.destinations.indexOf(destination) + 1,
            ),
      // A name alone would not tell a screen reader where it leads.
      semanticLabel: named ? '$label, ${destination.label}' : label,
      selected: selected,
      onTap: () => _select(destination.tab),
      leading: destination._railIcon(selected: selected),
    );
  }

  @override
  Widget build(BuildContext context) {
    final destinations = widget.destinations;
    final name = destinations.any((d) => d._wearsProfile)
        ? ref.watch(
                desktopSidebarProfileProvider.select((p) => p?.name.trim()),
              ) ??
              ''
        : '';
    final primary = [
      for (final destination in destinations)
        if (!_pinned.contains(destination.tab)) destination,
    ];
    final bottom = [
      for (final tab in _pinned)
        ...destinations.where((destination) => destination.tab == tab),
    ];
    final _RailState rail = (
      extended: widget.extended,
      labelled: widget.extended || !_expansion.isDismissed,
      labels: _labels,
    );
    final openLink = widget.onOpenLibraryLink;
    return ValueListenableBuilder<String?>(
      valueListenable: desktopSidebarLink,
      builder: (context, openId, _) {
        // An open playlist takes the selection from Library, as a link
        // does in the Mornye sidebar.
        final linkId = openLink != null && widget.selected == ShellTab.library
            ? openId
            : null;
        // One fill per group travels between its destinations.
        Widget group(List<DesktopDestination> items) {
          final index = linkId != null
              ? -1
              : items.indexWhere((d) => d.tab == widget.selected);
          return _RailSelection(
            selected: index < 0 ? null : index,
            round: !widget.extended,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (i, destination) in items.indexed)
                  _destination(
                    destination,
                    rail,
                    selected: i == index,
                    name: name,
                  ),
              ],
            ),
          );
        }

        final playlists = openLink == null
            ? null
            : _RailPlaylists(rail: rail, openId: linkId, onOpen: openLink);
        return LayoutBuilder(
          builder: (context, room) {
            // Every row is built here once; only the width moves.
            final contents = _contents(
              room.maxHeight - _panelMargin * 2,
              header: _header(context, rail),
              primary: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  group(primary),
                  if (playlists != null) const _RailDivider(),
                ],
              ),
              primaryHeight: primary.length * _rowExtent,
              newPlaylist: playlists == null
                  ? null
                  : _RailNewPlaylist(rail: rail),
              playlists: playlists,
              bottom: group(bottom),
              bottomHeight: bottom.length * _rowExtent,
            );
            return AnimatedBuilder(
              animation: _expansion,
              builder: (context, child) => SizedBox(
                width: lerpDouble(
                  desktopCollapsedRailWidth,
                  desktopSidebarWidth,
                  _expansion.value,
                ),
                child: child,
              ),
              child: _panel(context, contents),
            );
          },
        );
      },
    );
  }

  Widget _panel(BuildContext context, Widget child) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        _panelMargin,
        // The window's buttons already keep it off the top.
        desktopTitleBarInContentFor(context) || _underWindowButtons(context)
            ? 0
            : _panelMargin,
        _panelMargin,
        _panelMargin,
      ),
      child: Material(
        key: const ValueKey('desktop-rail-panel'),
        color: scheme.surfaceContainer,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(_panelRadius),
          side: BorderSide(color: scheme.onSurface.withValues(alpha: 0.06)),
        ),
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    );
  }

  /// The panel's rows from top to bottom. The playlists scroll between the
  /// destinations; where too few of them would show, the destinations
  /// scroll with them.
  Widget _contents(
    double height, {
    required Widget header,
    required Widget primary,
    required double primaryHeight,
    required Widget? newPlaylist,
    required Widget? playlists,
    required Widget bottom,
    required double bottomHeight,
  }) {
    const end = _rowInset - (_rowExtent - _rowHeight) / 2;
    final top = widget.onToggleExtended == null ? end : _menuHeight;
    final fixed = playlists == null ? 0 : _RailDivider.height * 2;
    final least = playlists == null ? 0 : _rowExtent * 2;
    final fits =
        height >= top + primaryHeight + fixed + least + bottomHeight + end;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _RailHeaderRoom(
          shown: widget.onToggleExtended != null,
          least: end,
          child: header,
        ),
        if (fits) primary,
        ?newPlaylist,
        Expanded(
          child: fits && playlists == null
              ? const SizedBox.shrink()
              : ScrollEdgeFade(
                  fadeContent: true,
                  leading: true,
                  size: 24,
                  child: NoScrollbars(
                    child: CustomScrollView(
                      slivers: [
                        if (!fits) SliverToBoxAdapter(child: primary),
                        ?playlists,
                      ],
                    ),
                  ),
                ),
        ),
        if (playlists != null) const _RailDivider(),
        bottom,
        const SizedBox(height: end),
      ],
    );
  }
}

/// The room of the app's icon over the rows. A window that gets too narrow
/// for the expanded rail lets it go, and the rows move up with it.
class _RailHeaderRoom extends StatefulWidget {
  const _RailHeaderRoom({
    required this.shown,
    required this.least,
    required this.child,
  });

  final bool shown;

  /// The space over the rows without the header.
  final double least;
  final Widget child;

  @override
  State<_RailHeaderRoom> createState() => _RailHeaderRoomState();
}

class _RailHeaderRoomState extends State<_RailHeaderRoom> {
  late bool _present = widget.shown;

  @override
  Widget build(BuildContext context) {
    _present |= widget.shown;
    final motion = AppMotion.surface(context);
    return TweenAnimationBuilder<double>(
      duration: motion.duration,
      curve: motion.curve,
      tween: Tween(end: widget.shown ? 1 : 0),
      onEnd: () {
        if (!widget.shown && _present) setState(() => _present = false);
      },
      builder: (context, open, child) => SizedBox(
        height: lerpDouble(
          widget.least,
          _DesktopNavigationRailState._menuHeight,
          open.clamp(0.0, 1.0),
        ),
        child: child == null
            ? null
            : ClipRect(
                child: OverflowBox(
                  alignment: Alignment.bottomCenter,
                  minHeight: _DesktopNavigationRailState._menuHeight,
                  maxHeight: _DesktopNavigationRailState._menuHeight,
                  child: Opacity(opacity: open.clamp(0.0, 1.0), child: child),
                ),
              ),
      ),
      child: _present
          ? IgnorePointer(ignoring: !widget.shown, child: widget.child)
          : null,
    );
  }
}

/// The line between the destinations and the playlists.
class _RailDivider extends StatelessWidget {
  const _RailDivider();

  static const double height = 17;

  @override
  Widget build(BuildContext context) => Divider(
    height: height,
    thickness: 1,
    indent: 22,
    endIndent: 22,
    color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.5),
  );
}

/// The loved songs, the user's playlists as covers, then All Playlists.
class _RailPlaylists extends ConsumerWidget {
  const _RailPlaylists({
    required this.rail,
    required this.openId,
    required this.onOpen,
  });

  final _RailState rail;

  /// The open link, which shows as selected.
  final String? openId;
  final ValueChanged<String> onOpen;

  static Key _rowKey(String id) => ValueKey('desktop-rail-link:$id');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playlists = ref.watch(desktopSidebarPlaylistsProvider);
    final playing = ref.watch(playingPlaylistProvider);
    // Resolve only as far as the selection and existing rows need. Their
    // keys keep keyboard focus on the same playlist after an insertion.
    final indices = {
      _rowKey(DesktopSidebarLink.lovedId): 0,
      _rowKey(DesktopSidebarLink.allPlaylistsId): playlists.length + 1,
    };
    var next = 0;
    int? indexOf(Key key) {
      final known = indices[key];
      if (known != null) return known;
      while (next < playlists.length) {
        final id = DesktopSidebarLink.playlistId(playlists[next].id);
        final current = _rowKey(id);
        indices[current] = ++next;
        if (current == key) return next;
      }
      return null;
    }

    final count = playlists.length + 2;
    return SliverMainAxisGroup(
      slivers: [
        _RailRowsOverSelection(
          child: SliverFixedExtentList.builder(
            itemExtent: _rowExtent,
            itemCount: count,
            findChildIndexCallback: indexOf,
            addRepaintBoundaries: false,
            itemBuilder: (context, index) {
              final playlist = index == 0 || index > playlists.length
                  ? null
                  : playlists[index - 1];
              final id = playlist != null
                  ? DesktopSidebarLink.playlistId(playlist.id)
                  : index == 0
                  ? DesktopSidebarLink.lovedId
                  : DesktopSidebarLink.allPlaylistsId;
              return _RailPlaylistRow(
                key: _rowKey(id),
                rail: rail,
                playlist: playlist,
                loved: index == 0,
                playing: playlist != null && playlist.id == playing,
                selected: id == openId,
                onTap: () => onOpen(id),
                onContextMenu: playlist == null
                    ? null
                    : (position) => showSidebarPlaylistMenu(
                        context,
                        ref,
                        playlist,
                        position,
                        onOpen: () => onOpen(id),
                        onDeleted: () {
                          if (desktopSidebarLink.value == id) {
                            onOpen(DesktopSidebarLink.allPlaylistsId);
                          }
                        },
                      ),
              );
            },
          ),
        ),
        SliverToBoxAdapter(
          child: _RailSelection(
            selected: openId == null ? null : indexOf(_rowKey(openId!)),
            round: !rail.extended,
            child: SizedBox(height: count * _rowExtent),
          ),
        ),
      ],
    );
  }
}

/// The rows and the travelling fill occupy the same space. The sliver
/// group paints its first child on top, so the list keeps its normal paint
/// and hit testing while only the fill's box contributes scroll extent.
class _RailRowsOverSelection extends SingleChildRenderObjectWidget {
  const _RailRowsOverSelection({required super.child});

  @override
  RenderProxySliver createRenderObject(BuildContext context) =>
      _RenderRailRowsOverSelection();
}

class _RenderRailRowsOverSelection extends RenderProxySliver {
  @override
  void performLayout() {
    super.performLayout();
    final rows = geometry!;
    if (rows.scrollOffsetCorrection != null) return;
    geometry = rows.copyWith(scrollExtent: 0, layoutExtent: 0, cacheExtent: 0);
  }
}

/// The Material rail's selection fill, a stadium in the
/// [navigationPillColors] fill behind one group of rows in [child].
///
/// Within the group it travels as the phone bar's pill does: the edge in
/// front leads on the surface spring and the one behind trails on the
/// spatial spring. Entering the group it grows from its centre, half to full
/// size, on the fast spatial spring while it fades in on the fast effects
/// spring; leaving, it fades out on the effects spring at the size it had.
/// Nothing animates while it rests.
class _RailSelection extends StatefulWidget {
  const _RailSelection({
    required this.selected,
    required this.round,
    required this.child,
  });

  /// The selected row's index in the group, or null.
  final int? selected;

  /// Whether the fill is the collapsed rail's circle, which grows both ways.
  final bool round;
  final Widget child;

  @override
  State<_RailSelection> createState() => _RailSelectionState();
}

class _RailSelectionState extends State<_RailSelection>
    with TickerProviderStateMixin {
  static const _still = AppMotionSpec(Duration.zero, Curves.linear);
  static const _rowsKey = ValueKey('rows');

  // Linear progress; the specs shape it when read, so a stopped grow keeps
  // the size it reached.
  late final AnimationController _travel = AnimationController(
    vsync: this,
    value: 1,
  );
  late final AnimationController _grow = AnimationController(
    vsync: this,
    value: 1,
  );
  late final AnimationController _fade = AnimationController(
    vsync: this,
    value: widget.selected == null ? 0 : 1,
  );
  late final Listenable _motion = Listenable.merge([_travel, _grow, _fade]);

  /// The fill's top and bottom edges as row indices, where the move started
  /// and where it ends.
  late (double, double) _from = _row(widget.selected ?? 0);
  late (double, double) _to = _from;
  bool _movesDown = true;
  Curve _leadCurve = Curves.linear;
  Curve _trailCurve = Curves.linear;

  static (double, double) _row(int index) =>
      (index.toDouble(), index.toDouble());

  AppMotionSpec get _growSpec => AppMotion.spatialFast(context, _still);

  AppMotionSpec get _fadeSpec => AppMotion.effectsFast(context, _still);

  /// The fill's edges now.
  (double, double) get _edges {
    final lead = _leadCurve.transform(_travel.value);
    final trail = _trailCurve.transform(_travel.value);
    return (
      lerpDouble(_from.$1, _to.$1, _movesDown ? trail : lead)!,
      lerpDouble(_from.$2, _to.$2, _movesDown ? lead : trail)!,
    );
  }

  void _settleAt((double, double) edges) {
    _from = _to = edges;
    _travel.value = 1;
  }

  @override
  void didUpdateWidget(_RailSelection oldWidget) {
    super.didUpdateWidget(oldWidget);
    final selected = widget.selected;
    if (selected == oldWidget.selected) return;
    _fade.duration = _fadeSpec.duration;
    if (selected == null) {
      // Leaving the group, it fades where it is at the size it has.
      _grow.stop();
      _settleAt(_edges);
      _fade.reverse();
      return;
    }
    final now = _edges;
    if (_fade.value == 0) {
      _settleAt(_row(selected));
      _grow.value = 0;
    } else if (now == _row(selected)) {
      // Back where it was while fading out: it only fades in again.
      _settleAt(now);
    } else {
      _from = now;
      _to = _row(selected);
      _movesDown = selected > (now.$1 + now.$2) / 2;
      final lead = AppMotion.surface(context);
      final trail = AppMotion.spatial(context, _still);
      final total = lead.duration > trail.duration
          ? lead.duration
          : trail.duration;
      if (total == Duration.zero) {
        _settleAt(_to);
      } else {
        double part(Duration duration) =>
            duration.inMicroseconds / total.inMicroseconds;
        _leadCurve = Interval(0, part(lead.duration), curve: lead.curve);
        _trailCurve = Interval(0, part(trail.duration), curve: trail.curve);
        _travel
          ..duration = total
          ..forward(from: 0);
      }
    }
    _grow
      ..duration = _growSpec.duration
      ..forward();
    _fade.forward();
  }

  @override
  void dispose() {
    _travel.dispose();
    _grow.dispose();
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = navigationPillColors(Theme.of(context).colorScheme).fill;
    final growCurve = _growSpec.curve;
    final fadeCurve = _fadeSpec.curve;
    return AnimatedBuilder(
      animation: _motion,
      child: KeyedSubtree(key: _rowsKey, child: widget.child),
      builder: (context, rows) {
        final shown = fadeCurve.transform(_fade.value).clamp(0.0, 1.0);
        final grow = 0.5 + growCurve.transform(_grow.value) / 2;
        final (top, bottom) = _edges;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            if (shown > 0)
              Positioned(
                left: _rowInset,
                right: _rowInset,
                top: top * _rowExtent + (_rowExtent - _rowHeight) / 2,
                height: (bottom - top) * _rowExtent + _rowHeight,
                child: Center(
                  child: FractionallySizedBox(
                    widthFactor: grow,
                    heightFactor: widget.round ? grow : 1,
                    child: DecoratedBox(
                      key: const ValueKey('desktop-rail-indicator'),
                      decoration: ShapeDecoration(
                        color: color.withValues(alpha: color.a * shown),
                        shape: const StadiumBorder(),
                      ),
                    ),
                  ),
                ),
              ),
            rows!,
          ],
        );
      },
    );
  }
}

/// One row of the Material rail: [leading] in a square at its start, its
/// label and [detail] beside it while the rail is wide enough. It spans the
/// panel with the group's [_RailSelection] as its fill, and shows hover and
/// press in the same stadium.
class _RailRow extends StatelessWidget {
  const _RailRow({
    super.key,
    required this.rail,
    required this.leading,
    required this.label,
    this.detail,
    this.labelStart = _pictureLabelStart,
    required this.tooltip,
    required this.semanticLabel,
    required this.selected,
    required this.onTap,
    this.onHover,
  });

  final _RailState rail;
  final Widget leading;
  final String label;
  final String? detail;
  final double labelStart;
  final String tooltip;
  final String semanticLabel;
  final bool selected;
  final VoidCallback onTap;
  final ValueChanged<bool>? onHover;

  /// Beside the panel, so the name of one cover does not hide the next.
  static Offset Function(TooltipPositionContext) _beside(bool rtl) => (tip) {
    final reach = tip.targetSize.width / 2 + _rowInset * 2;
    return Offset(
      rtl
          ? tip.target.dx - reach - tip.tooltipSize.width
          : tip.target.dx + reach,
      tip.target.dy - tip.tooltipSize.height / 2,
    );
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final foreground = selected
        ? navigationPillColors(scheme).content
        : scheme.onSurfaceVariant;
    final press = desktopRowInk(context, content: foreground);
    final detail = this.detail;
    return Semantics(
      container: true,
      button: true,
      selected: selected,
      label: semanticLabel,
      onTap: onTap,
      // The icon gives with the row; the group's fill stays in place.
      child: PhonePressable(
        pressedGive: ExpressivePressable.defaultPressedGive,
        builder: (context, onPress) => Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: _rowInset,
            vertical: (_rowExtent - _rowHeight) / 2,
          ),
          child: Tooltip(
            message: tooltip,
            // Beside a label it only adds the shortcut or the whole name.
            waitDuration: rail.extended
                ? const Duration(milliseconds: 800)
                : null,
            positionDelegate: _beside(
              Directionality.of(context) == TextDirection.rtl,
            ),
            excludeFromSemantics: true,
            // The square around a circle takes clicks too.
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTap: onTap,
              child: Material(
                type: MaterialType.transparency,
                shape: const StadiumBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: onTap,
                  onHover: onHover,
                  onHighlightChanged: onPress,
                  excludeFromSemantics: true,
                  hoverColor: foreground.withValues(alpha: 0.08),
                  splashFactory: press.splashFactory,
                  highlightColor: press.highlightColor,
                  child: SizedBox(
                    height: _rowHeight,
                    child: Stack(
                      children: [
                        PositionedDirectional(
                          start: 0,
                          width: _rowHeight,
                          height: _rowHeight,
                          child: IconTheme.merge(
                            data: IconThemeData(color: foreground, size: 24),
                            child: Center(child: leading),
                          ),
                        ),
                        if (rail.labelled)
                          PositionedDirectional(
                            start: labelStart,
                            top: 0,
                            bottom: 0,
                            // Laid out once for the expanded rail, which
                            // uncovers it.
                            width: _labelWidth(labelStart),
                            child: ExcludeSemantics(
                              child: FadeTransition(
                                opacity: rail.labels,
                                child: _label(theme, foreground, detail),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _label(ThemeData theme, Color foreground, String? detail) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.fade,
        style: theme.textTheme.labelLarge?.copyWith(
          color: foreground,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
      if (detail != null)
        Text(
          detail,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.fade,
          style: theme.textTheme.bodySmall?.copyWith(
            color: foreground.withValues(alpha: 0.75),
          ),
        ),
    ],
  );
}

/// A playlist's row, or All Playlists without a [playlist]. It stays
/// reachable by Tab after its focus scrolled out of view.
class _RailPlaylistRow extends StatefulWidget {
  const _RailPlaylistRow({
    super.key,
    required this.rail,
    required this.playlist,
    required this.loved,
    required this.playing,
    required this.selected,
    required this.onTap,
    required this.onContextMenu,
  });

  final _RailState rail;

  /// Null for the page of the [loved] songs and for All Playlists.
  final UserPlaylistCollection? playlist;
  final bool loved;

  /// Whether the player takes its songs from the playlist.
  final bool playing;
  final bool selected;
  final VoidCallback onTap;
  final ValueChanged<Offset>? onContextMenu;

  @override
  State<_RailPlaylistRow> createState() => _RailPlaylistRowState();
}

class _RailPlaylistRowState extends State<_RailPlaylistRow>
    with AutomaticKeepAliveClientMixin {
  bool _focused = false;
  bool _hovered = false;

  @override
  bool get wantKeepAlive => _focused;

  // A wheel scroll can leave the focused row outside the sliver's cache.
  // Bring it back before Tab looks for its neighbours in the focus tree.
  KeyEventResult _tabAfterScroll(FocusNode node, KeyEvent event) {
    if (event.logicalKey != LogicalKeyboardKey.tab) {
      return KeyEventResult.ignored;
    }
    final keyboard = HardwareKeyboard.instance;
    final reverse = keyboard.isShiftPressed;
    final tab = SingleActivator(LogicalKeyboardKey.tab, shift: reverse);
    if (!tab.accepts(event, keyboard)) return KeyEventResult.ignored;
    final row = context.findRenderObject()!;
    final position = Scrollable.of(context).position;
    final viewport = RenderAbstractViewport.of(row);
    final top = viewport.getOffsetToReveal(row, 0).offset - position.pixels;
    if (top < position.viewportDimension && top + _rowExtent > 0) {
      return KeyEventResult.ignored;
    }
    position.ensureVisible(row, alignment: 0.5);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !node.hasFocus) return;
      if (reverse) {
        node.previousFocus();
      } else {
        node.nextFocus();
      }
    });
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final l10n = context.l10n;
    final playlist = widget.playlist;
    final label =
        playlist?.name ??
        (widget.loved ? l10n.collectionLoved : l10n.desktopAllPlaylists);
    final count = playlist == null
        ? null
        : l10n.tracksCount(playlist.trackCount);
    final row = _RailRow(
      rail: widget.rail,
      label: label,
      detail: count,
      tooltip: label,
      semanticLabel: count == null ? label : '$label, $count',
      selected: widget.selected,
      onTap: widget.onTap,
      onHover: (hovered) => setState(() => _hovered = hovered),
      leading: playlist == null
          // A page like the destinations, not one more playlist without a
          // cover.
          ? ExcludeSemantics(
              child: AppIcon(
                widget.loved ? Icons.favorite_border : Icons.grid_view,
              ),
            )
          // Its pocket lies over the row, which would cut it as it grows.
          : const SizedBox.shrink(),
    );
    return Focus(
      canRequestFocus: false,
      includeSemantics: false,
      onFocusChange: (focused) {
        _focused = focused;
        updateKeepAlive();
      },
      onKeyEvent: _tabAfterScroll,
      child: DesktopContextMenuRegion(
        onContextMenu: widget.onContextMenu,
        child: playlist == null
            ? row
            : PlaylistDropTarget.builder(
                playlist: playlist,
                builder: (context, over) => _RailPocket(
                  over: over,
                  playing: widget.playing,
                  row: row,
                  child: Consumer(
                    builder: (context, ref, _) => LibraryPocket(
                      songs: watchPocketSongs(ref, playlist.id),
                      over: over,
                      near: _hovered,
                      front: PlaylistCover(
                        playlist: playlist,
                        size: _RailPocket._side,
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

/// The pocket at the start of a playlist's [row], which grows under songs
/// held [over] it.
class _RailPocket extends StatelessWidget {
  const _RailPocket({
    required this.over,
    this.playing = false,
    required this.row,
    required this.child,
  });

  final bool over;
  final bool playing;
  final Widget row;
  final Widget child;

  static const double _side = 40;

  @override
  Widget build(BuildContext context) {
    const still = AppMotionSpec(Duration.zero, Curves.linear);
    final fade = AppMotion.effectsFast(context, still);
    final scheme = Theme.of(context).colorScheme;
    return Stack(
      fit: StackFit.passthrough,
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          left: _rowInset,
          right: _rowInset,
          child: AnimatedOpacity(
            opacity: over ? 1 : 0,
            duration: fade.duration,
            curve: fade.curve,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                shape: const StadiumBorder(),
                color: scheme.primary.withValues(alpha: 0.12),
              ),
            ),
          ),
        ),
        row,
        PositionedDirectional(
          start: _rowInset + (_rowHeight - _side) / 2,
          bottom: (_rowExtent - _side * (1 + pocketHeadroom)) / 2,
          width: _side,
          height: _side,
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: NavigationPocket(
                over: over,
                playing: playing,
                child: child,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// A new playlist for songs under the pointer, over the user's own while
/// they are on their way.
class _RailNewPlaylist extends ConsumerStatefulWidget {
  const _RailNewPlaylist({required this.rail});

  final _RailState rail;

  @override
  ConsumerState<_RailNewPlaylist> createState() => _RailNewPlaylistState();
}

class _RailNewPlaylistState extends ConsumerState<_RailNewPlaylist> {
  final _songs = SongDragSource.dragging;
  late bool _shown = _songs.value;

  /// Whether the row is still there while the list closes over it.
  late bool _present = _shown;
  Timer? _leave;

  @override
  void initState() {
    super.initState();
    _songs.addListener(_follow);
  }

  @override
  void dispose() {
    _songs.removeListener(_follow);
    _leave?.cancel();
    super.dispose();
  }

  void _follow() {
    _leave?.cancel();
    if (_songs.value) {
      setState(() => _shown = _present = true);
      return;
    }
    // The rows stay under the pointer while a pocket takes the songs in.
    _leave = Timer(
      const Duration(milliseconds: 900),
      () => setState(() => _shown = false),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rail = widget.rail;
    final motion = AppMotion.surface(context);
    final label = context.l10n.playlistPocketNew;
    Widget row() => DragTarget<SongDrag<Object?>>(
      key: const ValueKey('desktop-rail-new-playlist'),
      onAcceptWithDetails: (details) =>
          dropSongsOnNewPlaylist(context, ref, details.data),
      builder: (context, over, _) => SizedBox(
        height: _rowExtent,
        child: _RailPocket(
          over: over.isNotEmpty,
          row: _RailRow(
            rail: rail,
            label: label,
            tooltip: label,
            semanticLabel: label,
            selected: false,
            onTap: () {},
            leading: const SizedBox.shrink(),
          ),
          child: LibraryPocket(
            songs: const [],
            over: over.isNotEmpty,
            front: const NewPocketFront(side: _RailPocket._side),
          ),
        ),
      ),
    );
    return TweenAnimationBuilder<double>(
      duration: motion.duration,
      curve: motion.curve,
      tween: Tween(end: _shown ? 1 : 0),
      onEnd: () {
        if (!_shown && _present) setState(() => _present = false);
      },
      builder: (context, open, child) => ClipRect(
        child: Align(
          alignment: Alignment.bottomCenter,
          heightFactor: math.max(0, open),
          child: child,
        ),
      ),
      child: _present ? row() : const SizedBox(width: double.infinity),
    );
  }
}
