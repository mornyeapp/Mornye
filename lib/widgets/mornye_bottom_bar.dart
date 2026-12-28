import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassBackdropGroup;
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/mini_player.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/mornye_glass_press.dart';
import 'package:mornye/widgets/mornye_pick_motion.dart';
import 'package:mornye/widgets/mornye_selection_bar.dart';

/// Deliberate vertical drags minimize the chrome until the page returns to its
/// top. Horizontal rows, programmatic scrolling and bounce must not minimize it.
class MornyeChromeController extends ValueNotifier<bool> {
  MornyeChromeController() : super(false);

  double _distance = 0;

  void expand() {
    _distance = 0;
    value = false;
  }

  bool handleScroll(ScrollNotification notification) {
    // Library's active list sits inside a PageView and NestedScrollView. Its
    // drag notifications have a greater depth than the outer header's scroll.
    if (notification.metrics.axis != Axis.vertical) {
      return false;
    }
    if (notification is ScrollStartNotification ||
        notification is ScrollEndNotification) {
      _distance = 0;
    }
    if (notification is! ScrollUpdateNotification) return false;
    final metrics = notification.metrics;
    if (metrics.pixels <= metrics.minScrollExtent + 12) {
      if (!value) {
        _distance = 0;
        return false;
      }
      // The Library list can reach its start while its outer header is still
      // collapsed. Restore the tabs only when both scroll positions return.
      final outer = notification.context
          ?.findAncestorStateOfType<NestedScrollViewState>()
          ?.outerController;
      if (outer != null &&
          outer.positions.any((p) => p.pixels > p.minScrollExtent + 12)) {
        return false;
      }
      expand();
      return false;
    }
    if (metrics.outOfRange || notification.dragDetails == null) return false;
    final delta = notification.scrollDelta ?? 0;
    if (delta == 0) return false;
    if (_distance.sign != delta.sign) _distance = 0;
    _distance += delta;
    if (_distance >= 28) {
      value = true;
      _distance = 0;
    }
    return false;
  }
}

/// The tabs' foreground leaves early, before the glass under it narrows past
/// the outer tabs, and stays bounded while the spring overshoots.
class _TabOpacity extends Animatable<double> {
  const _TabOpacity();

  @override
  double transform(double t) => (1 - t / 0.45).clamp(0.0, 1.0);
}

/// A single mini-player survives the transition, preserving its artwork Hero,
/// playback controls and track swipe gestures as the tabs fold away.
class MornyeBottomBar extends ConsumerStatefulWidget {
  const MornyeBottomBar({
    super.key,
    required this.collapsed,
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
    required this.onHome,
    required this.onSearch,
    required this.blurEnabled,
  });

  final bool collapsed;
  final List<NavigationDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final VoidCallback onHome;
  final VoidCallback onSearch;
  final bool blurEnabled;

  @override
  ConsumerState<MornyeBottomBar> createState() => _MornyeBottomBarState();
}

class _MornyeBottomBarState extends ConsumerState<MornyeBottomBar>
    with TickerProviderStateMixin {
  /// Runs past 0 and 1 by the Liquid Glass morph spring's subtle overshoot.
  late final _controller = AnimationController.unbounded(
    vsync: this,
    value: widget.collapsed ? 1 : 0,
  );
  late double _target = widget.collapsed ? 1 : 0;

  /// The shell's picking controls, which take the tabs' place in the bar.
  MornyePickState? _pick;
  bool get _picking => _pick?.picking ?? false;
  bool get _collapsed => widget.collapsed && !_picking;
  late final _bin = MornyeBinMotion(this);
  bool _hasBin = false;

  /// Without a bin the bar keeps its whole width.
  static const _binRoom = 72.0;
  Animation<double> _tabsShown = kAlwaysCompleteAnimation;
  late Animation<double> _tabOpacity;
  static const _foldedThreshold = 0.995;
  late final _tabFold = ValueNotifier<double>(_controller.value);
  late final _tabAnimation = Animation<double>.fromValueListenable(_tabFold);
  static const double _compactSize = 52;
  // Side capsules move between backdrop batches; keep their lenses mounted.
  final _leadingSurfaceKey = GlobalKey();
  final _searchSurfaceKey = GlobalKey();
  final _frostedBackdropKey = BackdropKey();
  final _movingPlayerBackdropKey = BackdropKey();
  final _movingSearchBackdropKey = BackdropKey();
  Widget? _player;
  bool? _playerCompact;
  bool _playerGlassLifted = false;
  String? _cachedLabelText;
  TextStyle? _cachedLabelStyle;
  TextDirection? _cachedLabelDirection;
  TextScaler? _cachedLabelScaler;
  double _cachedLabelHeight = 0;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_updateTabFold);
  }

  void _updateTabFold() {
    // The side capsules take over once the tab surface is offstage. Reuse
    // its last size until it reappears, including on a reversed spring.
    final fold = _controller.value;
    _tabFold.value = fold > _foldedThreshold ? 1 : fold;
  }

  double _measureLabelHeight(
    String text,
    TextStyle style,
    TextDirection direction,
    TextScaler scaler,
  ) {
    if (_cachedLabelText == text &&
        _cachedLabelStyle == style &&
        _cachedLabelDirection == direction &&
        _cachedLabelScaler == scaler) {
      return _cachedLabelHeight;
    }
    final labelPainter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: direction,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final height = labelPainter.height;
    labelPainter.dispose();
    _cachedLabelText = text;
    _cachedLabelStyle = style;
    _cachedLabelDirection = direction;
    _cachedLabelScaler = scaler;
    _cachedLabelHeight = height;
    return height;
  }

  void _updateCollapse() {
    final target = _collapsed ? 1.0 : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      _target = target;
      _controller.value = target;
      return;
    }
    if (target == _target) return;
    _target = target;
    _controller.animateWith(
      SpringSimulation(
        MornyeMotion.glassMorphSpring,
        _controller.value,
        target,
        _controller.velocity,
        // Only the 52 pt buttons still stretch at the end of a collapse.
        // Keep the full-width bar's settling motion when expanding.
        tolerance: _collapsed
            ? Tolerance(velocity: 0.02 / MotionPace.timeScale)
            : Tolerance.defaultTolerance,
        snapToEnd: true,
      ),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final pick = MornyePickState.maybeOf(context);
    if (pick?.motion != _pick?.motion || _pick == null) {
      _pick?.motion.removeBar();
      pick?.motion.addBar();
      _tabsShown = pick?.motion.tabs ?? kAlwaysCompleteAnimation;
      _tabOpacity = AnimationMin<double>(
        _controller.drive(const _TabOpacity()),
        _tabsShown,
      );
    }
    _pick = pick;
    _updateCollapse();
    _updateBin();
  }

  void _updateBin() => _bin.show(
    _picking && _hasBin,
    still: MediaQuery.disableAnimationsOf(context),
  );

  void _setBin(bool value) {
    // Kept as the controls leave, so the bin closes with them.
    if (!mounted || !_picking || value == _hasBin) return;
    _hasBin = value;
    _updateBin();
  }

  @override
  void didUpdateWidget(MornyeBottomBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.collapsed != widget.collapsed) _updateCollapse();
  }

  @override
  void reassemble() {
    super.reassemble();
    _player = null;
  }

  @override
  void dispose() {
    _pick?.motion.removeBar();
    _bin.dispose();
    _tabFold.dispose();
    _controller.dispose();
    super.dispose();
  }

  // Once layout reaches an end the glass can still stretch and settle.
  Widget _stretchCapsule(BuildContext context, Widget? child) {
    final fold = _controller.value;
    final clamped = fold.clamp(0.0, 1.0);
    final grown = math.pow(clamped, 0.6) * (1 + (fold - clamped).abs() * 2);
    final stretch = (_controller.velocity.abs() * 0.045).clamp(0.0, 0.28);
    return Transform(
      alignment: Alignment.center,
      transform: Matrix4.diagonal3Values(
        grown * (1 + stretch),
        grown * (1 - stretch * 0.6),
        1,
      ),
      transformHitTests: false,
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final collapsed = _collapsed;
    final picking = _picking;
    final destinations = widget.destinations;
    final selectedIndex = widget.selectedIndex;
    final onSelected = widget.onSelected;
    final onHome = widget.onHome;
    final onSearch = widget.onSearch;
    final hasPlayer =
        ref.watch(playerUiEnabledProvider) &&
        ref.watch(
          currentMediaItemProvider.select((item) => item.value != null),
        );
    final shaderFiltersSupported = MornyeGlass.shaderFiltersSupported;
    final phoneGlassLevel = MornyeGlass.phoneChromeLevel;
    final glassLevel = phoneGlassLevel ?? ref.watch(mornyeGlassLevelProvider);
    final liquidGlass = glassLevel == MornyeGlassLevel.liquid;
    final fullGlass =
        phoneGlassLevel == MornyeGlassLevel.liquid &&
        ref.watch(
          themeProvider.select((settings) => settings.mornyeFullLiquidGlass),
        );
    final blurEnabled = widget.blurEnabled || fullGlass;
    // A flat phone bar keeps the same capsule, touch targets and fold.
    // MornyeMovingGlass supplies its actual material to every surface below.
    final phoneCapsule =
        blurEnabled || phoneGlassLevel == MornyeGlassLevel.liquid;
    // Animated glass tabs already reserve 8px above their visible capsule.
    final glassTabs = MornyeTabBar.usesLiquidGlass(
      context,
      blurEnabled: phoneCapsule,
      liquidGlass: liquidGlass,
      contrastBlocked: ref.watch(
        mornyeGlassContrastBlockedProvider(MediaQuery.highContrastOf(context)),
      ),
    );
    final tabGap = glassTabs ? 0.0 : 8.0;
    final shareGlassPasses =
        blurEnabled &&
        glassTabs &&
        shaderFiltersSupported &&
        MornyeTheme.glassClarityOf(context) > 0.2;
    final useAdaptiveBlur =
        blurEnabled && phoneGlassLevel == MornyeGlassLevel.liquid && !fullGlass;
    // These contents do not depend on animation progress. Retain their widget
    // instances so folding only updates geometry and foreground opacity. A
    // backdrop inside a fading layer loses access to the page behind the bar.
    Widget sideSurface(Key key) => RepaintBoundary(
      key: key,
      child: MornyeGlass.navigation(
        blurEnabled: blurEnabled,
        tintOpacity: MornyeTheme.navigationOpacity(context),
        radius: 26,
        child: const SizedBox.expand(),
      ),
    );
    final leadingSurface = sideSurface(_leadingSurfaceKey);
    final searchSurface = sideSurface(_searchSurfaceKey);
    final searchSelected = selectedIndex == destinations.length - 1;
    final leadingIndex = searchSelected ? 0 : selectedIndex;
    final scheme = Theme.of(context).colorScheme;
    final inactiveIconColor = scheme.onSurface;
    // Only the fold changes the player; a tab switch keeps it as made.
    if (_player == null || _playerCompact != collapsed) {
      _playerCompact = collapsed;
      _player = RepaintBoundary(
        child: MiniPlayer(
          compact: collapsed,
          bottomPadding: 0,
          onGlassLiftChanged: (lifted) {
            if (mounted && _playerGlassLifted != lifted) {
              setState(() => _playerGlassLifted = lifted);
            }
          },
        ),
      );
    }
    final player = _player!;
    Widget tabs({required bool hideMovingIcons}) => TickerMode(
      enabled: !collapsed,
      child: RepaintBoundary(
        child: MornyeTabBar(
          destinations: destinations,
          selectedIndex: selectedIndex,
          onSelected: (index) =>
              index == destinations.length - 1 ? onSearch() : onSelected(index),
          blurEnabled: phoneCapsule,
          liquidGlass: liquidGlass,
          contentOpacity: _tabOpacity,
          fold: _tabAnimation,
          split: _bin.animation,
          splitWidth: _binRoom,
          hiddenIconIndices: hideMovingIcons
              ? {leadingIndex, destinations.length - 1}
              : const {},
        ),
      ),
    );
    // At rest the glass bar must paint its own active icon: its selected layer
    // follows a dragged pill before the destination is committed. Hand them
    // to the moving overlays only while folding, at the same coordinates.
    final fullTabs = tabs(hideMovingIcons: false);
    final foldingTabs = tabs(hideMovingIcons: true);
    final pick = _pick;
    Widget withActions(Widget tabs) => pick == null
        ? tabs
        : Stack(
            clipBehavior: Clip.none,
            children: [
              IgnorePointer(
                ignoring: picking,
                child: ExcludeSemantics(excluding: picking, child: tabs),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  ignoring: !picking,
                  child: MornyePickSlot(
                    place: MornyePickPlace.bar,
                    motion: pick.motion,
                    binShown: _bin.animation,
                    onBin: _setBin,
                    floating: glassTabs,
                    blurEnabled: phoneCapsule,
                    child: const MornyePickBarHost(),
                  ),
                ),
              ),
            ],
          );
    final fullBar = withActions(fullTabs);
    final foldingBar = withActions(foldingTabs);
    // The compact buttons stay the same through a fold; only their place,
    // size and glass follow it, so each frame keeps the made button.
    final compactButtons = <(bool, bool), Widget>{};
    Widget compactButton({required bool leading, required bool shown}) {
      final index = leading ? leadingIndex : destinations.length - 1;
      return Material(
        color: Colors.transparent,
        child: IconButton(
          key: ValueKey(
            leading ? 'mornye-compact-leading' : 'mornye-compact-search',
          ),
          tooltip: leading
              ? destinations[leadingIndex].label
              : context.l10n.mornyeSearch,
          iconSize: 25,
          // Keep the compact colours ready for the next fold without running
          // a theme animation behind the full tabs on every Search switch.
          style: shown
              ? null
              : const ButtonStyle(animationDuration: Duration.zero),
          constraints: const BoxConstraints.tightFor(
            width: _compactSize,
            height: _compactSize,
          ),
          color: index == selectedIndex ? scheme.primary : inactiveIconColor,
          icon: FadeTransition(
            opacity: shown ? _tabsShown : kAlwaysDismissedAnimation,
            child: destinations[index].icon,
          ),
          onPressed: leading
              ? leadingIndex == 0
                    ? onHome
                    : () => onSelected(leadingIndex)
              : onSearch,
        ),
      );
    }

    // A side control changes only when its icon appears or its glass joins
    // the resting backdrop. The press gesture stays mounted across both.
    final controls = <(bool, bool, bool), Widget>{};
    Widget control({required bool leading, required double amount}) {
      final shown = amount != 0;
      final compact = amount == 1;
      final visible = leading ? compact : shown;
      final surface = leading ? leadingSurface : searchSurface;
      return controls[(leading, shown, compact)] ??= MornyeGlassPress(
        radius: _compactSize / 2,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              // The tab glass becomes the leading circle and hands over
              // only once it is one. The search capsule crosses it alone.
              child: Offstage(
                offstage: !visible,
                child: AnimatedBuilder(
                  animation: visible
                      ? _controller
                      : const AlwaysStoppedAnimation(0.0),
                  builder: _stretchCapsule,
                  child: compact || useAdaptiveBlur
                      ? BackdropGroup(
                          backdropKey: compact
                              ? _frostedBackdropKey
                              : _movingSearchBackdropKey,
                          child: surface,
                        )
                      : GlassBackdropGroup(child: surface),
                ),
              ),
            ),
            compactButtons[(leading, shown)] ??= compactButton(
              leading: leading,
              shown: shown,
            ),
          ],
        ),
      );
    }

    final chrome = LayoutBuilder(
      builder: (context, constraints) {
        // Match the tab's actual label height, including accessibility scaling.
        // Both icons stay mounted above the fading capsule for the whole trip.
        final labelStyle = Theme.of(context).textTheme.labelSmall!.copyWith(
          fontSize: glassTabs ? 11 : null,
          fontWeight: FontWeight.w600,
        );
        final labelHeight = _measureLabelHeight(
          destinations.first.label,
          labelStyle,
          Directionality.of(context),
          MediaQuery.textScalerOf(context),
        );
        final fullIconBottom = glassTabs
            ? 8 + math.max(64, 37 + labelHeight) / 2 + (labelHeight + 2) / 2
            : math.max(64.0, 49 + labelHeight) - 23.5;
        final tabInset = glassTabs ? 6.0 : 5.0;
        double fullIconStart(int index) =>
            tabInset +
            (constraints.maxWidth - tabInset * 2) /
                destinations.length *
                (index + 0.5);
        // The spring runs beyond the layout endpoints. Keep the layout until
        // either the geometry or the backdrop grouping changes.
        (double, bool)? previous;
        late Widget layout;
        return AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final fold = _controller.value;
            // Layout stops at the ends; only the capsules take the overshoot.
            // The snap keeps the wobble around 1 from reopening the tab bar.
            final clamped = fold.clamp(0.0, 1.0);
            final amount = clamped > _foldedThreshold
                ? 1.0
                : clamped < 0.005
                ? 0.0
                : clamped;
            final moving = _controller.isAnimating || fold != _target;
            if (previous == (amount, moving)) return layout;
            previous = (amount, moving);
            Widget movingIcon({required bool leading}) {
              final index = leading ? leadingIndex : destinations.length - 1;
              final origin = fullIconStart(index);
              final offset =
                  ((leading ? origin : constraints.maxWidth - origin) - 26) *
                  (1 - amount);
              const size = _compactSize;
              return PositionedDirectional(
                start: leading ? offset : null,
                end: leading ? null : offset,
                bottom: fullIconBottom * (1 - amount) + 34 * amount - 26,
                width: size,
                height: size,
                child: IgnorePointer(
                  ignoring: amount < 0.5,
                  child: ExcludeSemantics(
                    excluding: amount < 0.5,
                    child: control(leading: leading, amount: amount),
                  ),
                ),
              );
            }

            // Split the player from the tabs where they overlap. The backdrop
            // groups follow geometry so changing motion state at either end
            // keeps the same material and the same backdrop sample.
            final splitPlayerBackdrop =
                useAdaptiveBlur && amount > 0 && amount < 1;
            final settled = !moving && !(hasPlayer && _playerGlassLifted);
            // The page is painted below the bar. Keep the hoist slot through
            // folds so an overlapping capsule only leaves and rejoins its
            // group, without tearing down the shared blur layer.
            final glass = GlassBackdropGroup.hoisted(
              enabled: shareGlassPasses && !useAdaptiveBlur,
              backdrop: const SizedBox.shrink(),
              overlay: Stack(
                clipBehavior: Clip.none,
                children: [
                  BackdropGroup(
                    backdropKey: _frostedBackdropKey,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      // Laid out top to bottom, but painted bottom first: the
                      // player settles in front of the shrinking tab bar.
                      verticalDirection: VerticalDirection.up,
                      children: [
                        Offstage(
                          // Retain tab state, but drop its backdrop layers only
                          // after the last visible frame of the fold.
                          offstage: amount == 1,
                          // Unclipped: the bar's glass narrows and shortens
                          // into the leading circle as one shape.
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            heightFactor: 1 - amount,
                            child: IgnorePointer(
                              ignoring: amount > 0.5,
                              child: ExcludeSemantics(
                                excluding: amount > 0.5,
                                child: amount == 0 ? fullBar : foldingBar,
                              ),
                            ),
                          ),
                        ),
                        if (hasPlayer || amount > 0)
                          Align(
                            alignment: Alignment.bottomCenter,
                            // With no track, introducing the row at full height would
                            // make the bar jump taller on the first animation frame.
                            heightFactor: hasPlayer ? 1 : amount,
                            child: Padding(
                              padding: EdgeInsets.only(
                                bottom: hasPlayer
                                    ? tabGap + (8 - tabGap) * amount
                                    : 8,
                              ),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 60 * amount,
                                    height: hasPlayer ? 48 + 4 * amount : 52,
                                  ),
                                  Expanded(
                                    child: BackdropGroup(
                                      backdropKey: splitPlayerBackdrop
                                          ? _movingPlayerBackdropKey
                                          : _frostedBackdropKey,
                                      child: GlassBackdropGroup(
                                        // The player passes in front of the
                                        // folding bar and must sample it.
                                        joinEnclosing: settled,
                                        child: player,
                                      ),
                                    ),
                                  ),
                                  SizedBox(
                                    width: 60 * amount,
                                    height: hasPlayer ? 48 + 4 * amount : 52,
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  movingIcon(leading: true),
                  movingIcon(leading: false),
                ],
              ),
            );
            layout = phoneGlassLevel != null
                ? MornyeMovingGlass(
                    moving: useAdaptiveBlur && moving,
                    alwaysAdaptiveBlur: useAdaptiveBlur,
                    glassLevel: blurEnabled
                        ? glassLevel
                        : MornyeGlassLevel.flat,
                    child: glass,
                  )
                : glass;
            return layout;
          },
        );
      },
    );
    // Keep the hoist slot in local paint coordinates as the shell moves the
    // bar. Only the enclosing layer changes offset when the bar resizes.
    return RepaintBoundary(child: chrome);
  }
}
