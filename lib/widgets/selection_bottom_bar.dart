import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart'
    show DesktopGlyphButton, DesktopTextAction;
import 'package:mornye/widgets/desktop/desktop_selection_line.dart';
import 'package:mornye/widgets/desktop/mornye_selection_line.dart';
import 'package:mornye/widgets/desktop/detail_header.dart'
    show desktopDetailBottomInset;
import 'package:mornye/widgets/mornye_pick_motion.dart';
import 'package:mornye/widgets/mornye_selection_bar.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_snack_bar.dart' show messageLift;
import 'package:mornye/widgets/destructive_selection_button.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/expressive_button_group.dart';
import 'package:mornye/widgets/expressive_icon_button.dart';
import 'package:mornye/widgets/expressive_navigation_bar.dart'
    show FloatingChrome, FloatingChromeFrame, FloatingChromeSurface;
import 'package:mornye/widgets/motion/rolling_count_text.dart';
import 'package:mornye/widgets/repainting_slide_transition.dart';
import 'package:mornye/widgets/selection_action_button.dart';
import 'package:mornye/widgets/selection_quick_actions.dart'
    show splitSelectionActions;
import 'package:mornye/widgets/sheet_drag.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialPhoneLayout, materialRefreshedLayout;
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/widgets/selection_menu.dart';

/// Hosts selection bars above the shell navigation while keeping modal routes
/// above the bar. A raw entry in the root [Overlay] stays above routes pushed
/// later, which made download pickers appear behind the selection toolbar.
class SelectionOverlayHost extends StatefulWidget {
  const SelectionOverlayHost({
    super.key,
    required this.child,
    this.bottomBarKey,
  });

  final Widget child;

  /// The shell's bottom bar, which messages float above and a selection bar
  /// covers.
  final GlobalKey? bottomBarKey;

  /// Whether a host above [context] holds its selection bars.
  static bool holds(BuildContext context) => _maybeOf(context) != null;

  static _SelectionOverlayHostState? _maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<_SelectionOverlayHostState>();

  /// How much higher a message must float to stay clear of a visible
  /// selection bar. Zero without one, and where no bottom bar is known.
  static double messageLiftOf(BuildContext context) =>
      _maybeOf(context)?._messageLift() ?? 0;

  /// Height of the shell's bottom chrome (mini player and navigation bar)
  /// a selection bar covers. Zero where no bottom bar is known.
  static double chromeHeightOf(BuildContext context) {
    final below = _maybeOf(
      context,
    )?.widget.bottomBarKey?.currentContext?.findRenderObject();
    if (below is! RenderBox || !below.hasSize) return 0;
    return below.size.height;
  }

  /// Where the shell's floating chrome sits, read under its bottom bar.
  static FloatingChromeFrame? chromeFrameOf(BuildContext context) => _maybeOf(
    context,
  )?.widget.bottomBarKey?.currentContext?.getInheritedWidgetOfExactType();

  /// The global top of a shown selection bar's box. Null without one, and
  /// for an [over] that is part of the bar.
  static double? barTopOf(BuildContext context, {RenderObject? over}) {
    final host = _maybeOf(context);
    if (host == null || host._owner == null) return null;
    final bar = host._barKey.currentContext?.findRenderObject();
    if (bar is! RenderBox || !bar.attached || !bar.hasSize) return null;
    for (var inside = over; inside != null; inside = inside.parent) {
      if (inside == bar) return null;
    }
    return bar.localToGlobal(Offset.zero).dy;
  }

  /// Keeps the bar around [context] in view until its own [menu] closes.
  static Future<void> keepFor(BuildContext context, Future<void> menu) =>
      _maybeOf(context)?._keepFor(menu) ?? menu;

  @override
  State<SelectionOverlayHost> createState() => _SelectionOverlayHostState();
}

class _SelectionOverlayHostState extends State<SelectionOverlayHost>
    with TickerProviderStateMixin {
  SelectionOverlayController? _owner;
  WidgetBuilder? _builder;
  final _barKey = GlobalKey();

  /// Turns Mornye's toolbar and tab bar into the selection's controls.
  late final _pick = MornyePickMotion(this)..bars.addListener(_barsChanged);
  bool _coversTop = false;

  /// A tab bar counts itself in while the shell is first built; only a bar in
  /// view or on its way out has to move.
  void _barsChanged() {
    if (_builder != null || _leavingBar != null) _update(() {});
  }

  /// Read ahead: a page may take its bar away while the tree comes down.
  bool _mornyeTouch = false;

  bool get _picksInChrome => _mornyeTouch && _pick.bars.value > 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _mornyeTouch = mornyePicksInChrome(context);
    // A switch to reduced motion or a hidden route can interrupt the swap.
    if (_builder != null || _leavingBar != null) _syncPick();
  }

  void _syncPick() {
    if (!mounted) return;
    _pick.go(
      picking: _builder != null && _picksInChrome,
      still:
          MediaQuery.disableAnimationsOf(context) ||
          !TickerMode.valuesOf(context).enabled,
      onSettled: _left,
    );
  }

  @override
  void dispose() {
    _pick.dispose();
    super.dispose();
  }

  /// A Material phone bar playing its exit, and the bar it last built, which
  /// is not built again: its page may no longer hold a selection.
  SelectionOverlayController? _leavingOwner;
  Widget? _leavingBar;
  Widget? _lastBar;
  bool _exits = false;
  bool _inView = true;

  /// The bar's own open menu.
  Future<void>? _menu;

  Future<void> _keepFor(Future<void> menu) async {
    setState(() {
      _menu = menu;
    });
    try {
      await menu;
    } finally {
      if (mounted && identical(_menu, menu)) setState(() => _menu = null);
    }
  }

  double _messageLift() {
    // The owner is cleared at once; the bar's box lives one frame longer.
    if (_owner == null || _builder == null) return 0;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return 0;
    final bar = _barKey.currentContext?.findRenderObject();
    if (bar is! RenderBox || !bar.hasSize) return 0;
    if (widget.bottomBarKey == null &&
        (isDesktopPlatform || materialRefreshedLayout(context))) {
      // A computer's toolbar stands above the player, as messages do.
      return math.max(0, bar.size.height - messageLift.value);
    }
    final below = widget.bottomBarKey?.currentContext?.findRenderObject();
    if (below is! RenderBox || !below.hasSize) return 0;
    return math.max(0, bar.size.height - below.size.height);
  }

  bool owns(SelectionOverlayController owner) =>
      _owner == owner && _builder != null;

  void show(
    SelectionOverlayController owner,
    WidgetBuilder builder, {
    bool coversTop = false,
  }) {
    _update(() {
      _owner = owner;
      _builder = builder;
      _coversTop = coversTop;
      _leavingOwner = null;
      _leavingBar = null;
    });
  }

  /// A Material phone bar plays its exit unless [animate] is off, as when
  /// its page goes away.
  void hide(SelectionOverlayController owner, {bool animate = true}) {
    if (_owner != owner) {
      if (_leavingOwner == owner && !animate) _left();
      return;
    }
    // Mornye's bar turns back into the tabs, which outlive the page.
    final leave =
        _lastBar != null && (_picksInChrome || animate && _exits && _inView);
    _update(() {
      _leavingOwner = leave ? owner : null;
      _leavingBar = leave ? _lastBar : null;
      _owner = null;
      _builder = null;
    });
  }

  void _left() {
    if (_leavingOwner == null && _leavingBar == null) return;
    _update(() {
      _leavingOwner = null;
      _leavingBar = null;
    });
  }

  /// A screen can remove its bar from dispose while Flutter has locked the
  /// tree. Clear ownership immediately, then rebuild after that frame so the
  /// bar cannot outlive the screen or retain its disposed callbacks.
  void _update(VoidCallback change) {
    if (!mounted) return;
    if (SchedulerBinding.instance.schedulerPhase !=
        SchedulerPhase.persistentCallbacks) {
      setState(change);
      _syncPick();
      return;
    }
    change();
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {});
      _syncPick();
    });
  }

  @override
  Widget build(BuildContext context) {
    final owner = _owner;
    final builder = _builder;
    // A root modal makes the shell route non-current. Removing the toolbar
    // while that route is covered both prevents visual overlap and avoids the
    // hidden toolbar intercepting taps during the modal transition. The stored
    // builder is kept so the selection returns if the modal is dismissed.
    // A phone's sheet rises over the bar and a question's card leaves it in
    // view: there it stays under both, as the marked songs do.
    final routeIsCurrent =
        (ModalRoute.of(context)?.isCurrent ?? true) ||
        _menu != null ||
        materialPhoneLayout(context);
    // A wide Material bar stays mounted, hidden, under its own More card, so
    // the action picked there still runs with a live context.
    final keepCovered = materialRefreshedLayout(context);
    _exits = keepCovered && !MediaQuery.disableAnimationsOf(context);
    // Under a whole page its exit could not play.
    _inView = routeIsCurrent && TickerMode.valuesOf(context).enabled;
    final inChrome = _picksInChrome;
    if (!_inView && !inChrome) {
      // A bar covered while it leaves has left; it does not come back.
      _leavingOwner = null;
      _leavingBar = null;
    }
    final shown = owner != null && builder != null;
    final barOwner = shown ? owner : _leavingOwner;
    final bar = shown
        ? _lastBar = _BarMaterial(child: Builder(builder: builder))
        : routeIsCurrent || inChrome
        ? _leavingBar
        : null;
    final chromeBar = inChrome && barOwner != null && bar != null
        ? KeyedSubtree(key: ObjectKey(barOwner), child: bar)
        : null;
    return Stack(
      fit: StackFit.expand,
      children: [
        _ChromeCover(
          covered: shown && routeIsCurrent && !inChrome,
          child: MornyePickState(
            motion: _pick,
            picking: shown && inChrome,
            child: MornyePickBarContent(
              bar: chromeBar,
              coversTop: _coversTop,
              child: widget.child,
            ),
          ),
        ),
        if (chromeBar != null && !_pick.framesTitle)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: MornyePickTitleBar(
              motion: _pick,
              picking: shown,
              covers: _coversTop,
              child: chromeBar,
            ),
          ),
        if (!inChrome &&
            (routeIsCurrent || keepCovered) &&
            barOwner != null &&
            bar != null)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: KeyedSubtree(
              key: _barKey,
              child: Offstage(
                offstage: !routeIsCurrent,
                child: TickerMode(
                  enabled: routeIsCurrent,
                  child: KeyedSubtree(
                    key: ObjectKey(barOwner),
                    child: AnimatedSelectionBottomBar(
                      leaving: !shown,
                      onLeft: _left,
                      child: bar,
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

/// Whether a selection bar covers the shell's bottom chrome.
class _ChromeCover extends InheritedWidget {
  const _ChromeCover({required this.covered, required super.child});

  final bool covered;

  @override
  bool updateShouldNotify(_ChromeCover oldWidget) =>
      covered != oldWidget.covered;
}

/// The shell's bottom chrome on a Material phone. It fades out under a
/// selection bar as the bar fades in, and back as the bar leaves, so the
/// two rows of controls are not read through each other.
class SelectionCoveredChrome extends StatefulWidget {
  const SelectionCoveredChrome({super.key, required this.child});

  final Widget child;

  @override
  State<SelectionCoveredChrome> createState() => _SelectionCoveredChromeState();
}

class _SelectionCoveredChromeState extends State<SelectionCoveredChrome>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this, value: 1);
  late final _sink = _controller.drive(
    Tween<Offset>(
      begin: const Offset(0, AnimatedSelectionBottomBar.rise),
      end: Offset.zero,
    ),
  );
  CurvedAnimation? _curve;
  bool? _covered;

  static const _fallback = AppMotionSpec(
    Duration(milliseconds: 150),
    Curves.easeOut,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final covered =
        context.dependOnInheritedWidgetOfExactType<_ChromeCover>()?.covered ??
        false;
    if (covered == _covered) return;
    final first = _covered == null;
    _covered = covered;
    if (first || MediaQuery.disableAnimationsOf(context)) {
      _controller.value = covered ? 0 : 1;
      return;
    }
    if (materialRefreshedLayout(context)) {
      // On the bar's own clock and curve, the other way: the chrome fades
      // and sinks as the bar fades in and rises, so they read as one move.
      final motion = covered
          ? AnimatedSelectionBottomBar.fadeIn(context)
          : AnimatedSelectionBottomBar.fadeOut(context);
      _curve?.dispose();
      _curve = null;
      _controller.animateTo(
        covered ? 0 : 1,
        duration: motion.duration,
        curve: motion.curve,
      );
      return;
    }
    // Out fastest first under the arriving bar, back on the effects spring
    // as it leaves.
    final motion = covered
        ? AppMotion.effectsFast(context, _fallback)
        : AppMotion.effects(context, _fallback);
    _curve?.dispose();
    _curve = CurvedAnimation(
      parent: _controller,
      curve: motion.curve,
      reverseCurve: motion.leaving,
    );
    _controller
      ..duration = motion.duration
      ..reverseDuration = motion.duration;
    covered ? _controller.reverse() : _controller.forward();
  }

  @override
  void dispose() {
    _curve?.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _curve ?? _controller,
    child: materialRefreshedLayout(context)
        ? SlideTransition(position: _sink, child: widget.child)
        : widget.child,
  );
}

/// Mounts a selection bar in [SelectionOverlayHost]. Screens rendered outside
/// the main shell (including isolated widget tests) retain a root-overlay
/// fallback.
class SelectionOverlayController {
  OverlayEntry? _entry;
  _SelectionOverlayHostState? _host;
  WidgetBuilder? _builder;

  bool get isVisible => _entry != null || (_host?.owns(this) ?? false);

  /// Shows the bar, or rebuilds it in place when already visible so the
  /// entrance animation does not replay on every selection change.
  /// [coversTop] is for a page that keeps something in the toolbar's place,
  /// which Mornye's Select All and Done then cover.
  void show(
    BuildContext context,
    WidgetBuilder builder, {
    bool coversTop = false,
  }) {
    if (!TickerMode.valuesOf(context).enabled) {
      hide();
      return;
    }

    _builder = builder;
    final host = SelectionOverlayHost._maybeOf(context);
    if (host != null) {
      _entry?.remove();
      _entry = null;
      if (_host != null && _host != host) {
        _host!.hide(this);
      }
      _host = host;
      host.show(this, builder, coversTop: coversTop);
      return;
    }

    _host?.hide(this);
    _host = null;
    if (_entry != null) {
      _entry!.markNeedsBuild();
      return;
    }
    _entry = OverlayEntry(
      builder: (overlayContext) => Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        child: AnimatedSelectionBottomBar(
          child: _BarMaterial(child: _builder!(overlayContext)),
        ),
      ),
    );
    Overlay.of(context, rootOverlay: true).insert(_entry!);
  }

  void hide({bool animate = true}) {
    _host?.hide(this, animate: animate);
    _host = null;
    _entry?.remove();
    _entry = null;
    _builder = null;
  }

  /// Call from the host `State.dispose`; an entry left in the root overlay
  /// outlives the screen that created it. The bar goes at once.
  void dispose() => hide(animate: false);
}

/// The transparent Material under a selection bar. Under the refreshed
/// Material bar it lets taps through where the bar draws nothing, as while
/// it hides under its own More sheet.
class _BarMaterial extends StatelessWidget {
  const _BarMaterial({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => materialRefreshedLayout(context)
      ? Material(type: MaterialType.transparency, child: child)
      : Material(color: Colors.transparent, child: child);
}

/// Entrance animation shared by selection bars mounted in the root overlay.
/// A bar that is [leaving] plays the entrance's way back, fastest first, and
/// then calls [onLeft]; it takes no taps meanwhile.
class AnimatedSelectionBottomBar extends StatefulWidget {
  const AnimatedSelectionBottomBar({
    super.key,
    required this.child,
    this.leaving = false,
    this.onLeft,
  });

  final Widget child;
  final bool leaving;
  final VoidCallback? onLeft;

  /// How far below its place, in its own heights, the bar rises from.
  static const rise = 0.08;

  /// The bar's fade in, on the effects spring.
  static AppMotionSpec fadeIn(BuildContext context) => AppMotion.effects(
    context,
    const AppMotionSpec(Duration(milliseconds: 240), Curves.easeOutCubic),
  );

  /// The bar's fade out, fastest first.
  static AppMotionSpec fadeOut(BuildContext context) => AppMotion.effectsFast(
    context,
    const AppMotionSpec(Duration(milliseconds: 150), Curves.easeOut),
  );

  @override
  State<AnimatedSelectionBottomBar> createState() =>
      _AnimatedSelectionBottomBarState();
}

class _AnimatedSelectionBottomBarState extends State<AnimatedSelectionBottomBar>
    with TickerProviderStateMixin {
  late final AnimationController _controller;
  late final AnimationController _leave = AnimationController(vsync: this)
    ..addStatusListener((status) {
      if (status.isCompleted) widget.onLeft?.call();
    });
  late final _leaveCurve = CurvedAnimation(
    parent: _leave,
    curve: Curves.linear,
  );
  late final Animation<Offset> _slideAnimation;
  late final Animation<double> _fadeAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this);
  }

  @override
  void didUpdateWidget(AnimatedSelectionBottomBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.leaving == oldWidget.leaving) return;
    if (!widget.leaving) {
      _leave.reverse();
      return;
    }
    // Out on the effects spring, fastest first, back the way it rose.
    final motion = AnimatedSelectionBottomBar.fadeOut(context);
    _leaveCurve.curve = motion.curve;
    _leave
      ..duration = motion.duration
      ..forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller.duration != null) return;
    // The bar rises into place on the spatial spring while it fades in on
    // the effects spring, each over its own length. Reduced motion keeps
    // the fade alone.
    final slide = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
      mornye: MornyeMotion.standard,
    );
    final fade = AnimatedSelectionBottomBar.fadeIn(context);
    final length = slide.duration > fade.duration
        ? slide.duration
        : fade.duration;
    Curve within(AppMotionSpec motion) => motion.duration == Duration.zero
        ? const Threshold(0)
        : Interval(
            0,
            motion.duration.inMicroseconds / length.inMicroseconds,
            curve: motion.curve,
          );
    _controller.duration = length;
    final rise = slide.duration == Duration.zero
        ? Offset.zero
        : const Offset(0, AnimatedSelectionBottomBar.rise);
    _slideAnimation = _Leaving<Offset>(
      first: Tween<Offset>(
        begin: rise,
        end: Offset.zero,
      ).animate(CurvedAnimation(parent: _controller, curve: within(slide))),
      next: Tween<Offset>(begin: Offset.zero, end: rise).animate(_leaveCurve),
      combine: (entered, left) => entered + left,
    );
    _fadeAnimation = _Leaving<double>(
      first: Tween<double>(
        begin: 0,
        end: 1,
      ).animate(CurvedAnimation(parent: _controller, curve: within(fade))),
      next: _leaveCurve,
      combine: (entered, left) => entered * (1 - left),
    );
    _controller.forward();
  }

  @override
  void dispose() {
    _leaveCurve.dispose();
    _leave.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final slide = SlideTransition(
      position: _slideAnimation,
      child: IgnorePointer(ignoring: widget.leaving, child: widget.child),
    );
    // An opacity layer isolates Mornye's glass BackdropFilter during entrance.
    if (context.isMornye) return slide;
    return FadeTransition(opacity: _fadeAnimation, child: slide);
  }
}

/// The entrance, with the exit played over it.
class _Leaving<T> extends CompoundAnimation<T> {
  _Leaving({required super.first, required super.next, required this.combine});

  final T Function(T entered, T left) combine;

  @override
  T get value => combine(first.value, next.value);
}

/// Shared chrome for the multi-select bottom bar: rounded surface, drag
/// handle, close button, "N selected" header and select-all toggle.
/// The screen-specific action buttons go in [children].
class SelectionBottomBar extends StatelessWidget {
  const SelectionBottomBar({
    super.key,
    required this.selectedCount,
    required this.allSelected,
    required this.onClose,
    required this.onToggleSelectAll,
    required this.bottomPadding,
    required this.children,
    this.allSelectedLabel,
    this.tapToSelectLabel,
    this.covers = const [],
    this.summary,
    this.quietForOne = false,
  });

  final int selectedCount;
  final bool allSelected;
  final VoidCallback onClose;
  final VoidCallback onToggleSelectAll;
  final double bottomPadding;
  final List<Widget> children;

  /// Overrides the default "All tracks selected" subtitle.
  final String? allSelectedLabel;

  /// Overrides the default "Tap tracks to select" subtitle.
  final String? tapToSelectLabel;

  /// Covers of the selected songs, for the header of More's menu.
  final List<String> covers;

  /// What is selected in words, such as "4 songs, 13 minutes", for a Mornye
  /// computer.
  final String? summary;

  /// Whether a Mornye computer waits for a second item: the row's own menu
  /// has everything for one.
  final bool quietForOne;

  @override
  Widget build(BuildContext context) {
    if (context.isMornye) {
      final entries = _phoneBarEntries(context, children);
      if (entries != null && entries.isNotEmpty) {
        if (!isDesktopPlatform) {
          return MornyeSelectionBar(
            selectedCount: selectedCount,
            allSelected: allSelected,
            onClose: onClose,
            onToggleSelectAll: onToggleSelectAll,
            entries: entries,
            emptyLabel: tapToSelectLabel,
          );
        }
        if (quietForOne && selectedCount < 2) return const SizedBox.shrink();
        return MornyeSelectionLine(
          selectedCount: selectedCount,
          allSelected: allSelected,
          onClose: onClose,
          onToggleSelectAll: onToggleSelectAll,
          entries: entries,
          summary: summary,
        );
      }
    }
    if (materialRefreshedLayout(context)) {
      final entries = _phoneBarEntries(context, children);
      if (entries != null && entries.isNotEmpty && isDesktopPlatform) {
        return DesktopSelectionLine(
          selectedCount: selectedCount,
          allSelected: allSelected,
          onClose: onClose,
          onToggleSelectAll: onToggleSelectAll,
          entries: entries,
          covers: covers,
        );
      }
      if (entries != null && entries.isNotEmpty) {
        return _MaterialPhoneSelectionBar(
          selectedCount: selectedCount,
          allSelected: allSelected,
          onClose: onClose,
          onToggleSelectAll: onToggleSelectAll,
          entries: entries,
          covers: covers,
        );
      }
    }
    final tokens = context.tokens;
    final colorScheme = Theme.of(context).colorScheme;

    final desktopMornye = context.isMornye && isDesktopPlatform;
    final Widget header = desktopMornye
        // A computer's toolbar head: a small close glyph, the count in
        // 13 pt and Select All as a text action.
        ? Row(
            children: [
              Tooltip(
                message: MaterialLocalizations.of(context).closeButtonTooltip,
                child: DesktopGlyphButton(
                  icon: CupertinoIcons.xmark,
                  label: MaterialLocalizations.of(context).closeButtonTooltip,
                  onPressed: onClose,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  context.l10n.selectionSelected(selectedCount),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: colorScheme.onSurface,
                  ),
                ),
              ),
              DesktopTextAction(
                label: allSelected
                    ? context.l10n.actionDeselect
                    : context.l10n.actionSelectAll,
                onPressed: onToggleSelectAll,
              ),
            ],
          )
        : LayoutBuilder(
            builder: (context, constraints) => Row(
              children: [
                if (context.isMornye)
                  Tooltip(
                    message: MaterialLocalizations.of(
                      context,
                    ).closeButtonTooltip,
                    child: CupertinoButton(
                      color: MornyeTheme.controlFill(context),
                      borderRadius: BorderRadius.circular(28),
                      padding: const EdgeInsets.all(12),
                      onPressed: onClose,
                      child: Icon(
                        CupertinoIcons.xmark,
                        color: colorScheme.onSurface,
                        size: 24,
                      ),
                    ),
                  )
                else
                  ExpressiveIconButton(
                    onPressed: onClose,
                    tooltip: MaterialLocalizations.of(
                      context,
                    ).closeButtonTooltip,
                    icon: const Icon(Icons.close),
                    foregroundColor: colorScheme.onSecondaryContainer,
                    backgroundColor: colorScheme.surfaceContainerHighest,
                  ),
                const SizedBox(width: 12),

                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.l10n.selectionSelected(selectedCount),
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      // The tap hint describes touch selection; desktop rows select
                      // with the pointer and modifiers, and the toolbar stays short.
                      if (!isDesktopPlatform)
                        Text(
                          allSelected
                              ? allSelectedLabel ??
                                    context.l10n.selectionAllSelected
                              : tapToSelectLabel ??
                                    context.l10n.downloadedAlbumTapToSelect,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(color: colorScheme.onSurfaceVariant),
                        ),
                    ],
                  ),
                ),

                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth * 0.4,
                  ),
                  child: context.isMornye
                      ? CupertinoButton(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          onPressed: onToggleSelectAll,
                          child: Text(
                            allSelected
                                ? context.l10n.actionDeselect
                                : context.l10n.actionSelectAll,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(color: colorScheme.primary),
                          ),
                        )
                      : ExpressiveButton(
                          text: true,
                          onPressed: onToggleSelectAll,
                          icon: Icon(
                            allSelected ? Icons.deselect : Icons.select_all,
                            size: 20,
                          ),
                          style: TextButton.styleFrom(
                            foregroundColor: colorScheme.primary,
                          ),
                          child: Text(
                            allSelected
                                ? context.l10n.actionDeselect
                                : context.l10n.actionSelectAll,
                          ),
                        ),
                ),
              ],
            ),
          );
    const floatingMargin = 12.0;
    Widget surface(Widget content) {
      if (context.isMornye) {
        final glass = MornyeGlassPanel.overlay(
          child: MediaQuery.removePadding(
            context: context,
            removeBottom: !isDesktopPlatform,
            child: content,
          ),
        );
        if (isDesktopPlatform) return glass;
        return Padding(
          padding: EdgeInsets.fromLTRB(
            floatingMargin,
            0,
            floatingMargin,
            // Level with the tab bar underneath, which sits this far up:
            // higher, and its lower edge showed below the panel.
            math.max(MediaQuery.viewPaddingOf(context).bottom, 8),
          ),
          child: glass,
        );
      }
      final toolbar = Material(
        color: colorScheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        shadowColor: colorScheme.shadow,
        elevation: 3,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.radiusSheet),
        ),
        clipBehavior: Clip.antiAlias,
        child: MediaQuery.removePadding(
          context: context,
          removeBottom: true,
          child: content,
        ),
      );
      if (isDesktopPlatform) {
        // The toolbar floats on its own without the backdrop, above the
        // player, whose room the page's padding tells.
        return Padding(
          padding: EdgeInsets.fromLTRB(
            floatingMargin,
            floatingMargin,
            floatingMargin,
            math.max(floatingMargin, MediaQuery.viewPaddingOf(context).bottom),
          ),
          child: toolbar,
        );
      }
      // Expressive floating toolbar: detached from the screen edges and
      // fully rounded. The faded backdrop hides and blocks the navigation
      // bar underneath, so a tap beside the toolbar cannot switch tabs.
      final backdrop = colorScheme.surface;
      return Listener(
        behavior: HitTestBehavior.opaque,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [backdrop.withValues(alpha: 0), backdrop],
              stops: const [0, 0.4],
            ),
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              floatingMargin,
              0,
              floatingMargin,
              floatingMargin + MediaQuery.viewPaddingOf(context).bottom,
            ),
            child: toolbar,
          ),
        ),
      );
    }

    if (!isDesktopPlatform) {
      return _SelectionPanelDrag(
        onClose: onClose,
        header: header,
        bottomPadding: bottomPadding,
        floatingMargin: floatingMargin,
        surfaceBuilder: surface,
        children: children,
      );
    }
    // Desktop: a bounded toolbar over the page, clear of Mornye's floating
    // player, rather than a sheet across the whole pane. There is no drag
    // handle, since pointer input has no gesture to tuck the actions away;
    // the close button ends the selection.
    return Align(
      alignment: Alignment.bottomCenter,
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: Padding(
          padding: EdgeInsets.only(
            bottom: context.isMornye ? desktopDetailBottomInset : 0,
          ),
          child: surface(
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.6,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    header,
                    Flexible(
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [const SizedBox(height: 12), ...children],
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
    );
  }
}

/// The actions in [children] for the Material phone bar: each a
/// [SelectionActionButton] or a [SelectionActionSource]. Null when a child
/// is not one the bar can lay out, so the screen keeps the panel.
List<Object>? _phoneBarEntries(BuildContext context, List<Widget> children) {
  final entries = <Object>[];
  bool walk(Widget? widget) => switch (widget) {
    null || Text() => true,
    SelectionActionButton() || SelectionActionSource() => () {
      entries.add(widget);
      return true;
    }(),
    DestructiveSelectionButton(
      :final count,
      :final colorScheme,
      :final onPressed,
      :final label,
    ) =>
      () {
        entries.add(
          SelectionActionButton(
            icon: Icons.delete_outline,
            label:
                label ??
                (count > 0
                    ? context.l10n.downloadedAlbumDeleteCount(count)
                    : context.l10n.downloadedAlbumSelectToDelete),
            onPressed: count > 0 ? onPressed : null,
            colorScheme: colorScheme,
            destructive: true,
            id: SelectionActionId.delete,
          ),
        );
        return true;
      }(),
    SelectionActionGrid(:final children) ||
    Flex(:final children) ||
    Wrap(:final children) => children.every(walk),
    SingleChildRenderObjectWidget(:final child) => walk(child),
    ProxyWidget(:final child) => walk(child),
    _ => false,
  };
  return children.every(walk) ? entries : null;
}

/// The Material phone's selection bar: one floating shape over the shell's
/// chrome with close, the count and Select all, then the most used actions
/// as a button group. Other actions open from More, grouped in a sheet.
class _MaterialPhoneSelectionBar extends StatefulWidget {
  const _MaterialPhoneSelectionBar({
    required this.selectedCount,
    required this.allSelected,
    required this.onClose,
    required this.onToggleSelectAll,
    required this.entries,
    required this.covers,
  });

  final int selectedCount;
  final bool allSelected;
  final VoidCallback onClose;
  final VoidCallback onToggleSelectAll;
  final List<Object> entries;
  final List<String> covers;

  @override
  State<_MaterialPhoneSelectionBar> createState() =>
      _MaterialPhoneSelectionBarState();
}

class _MaterialPhoneSelectionBarState
    extends State<_MaterialPhoneSelectionBar> {
  /// The faded band above the bar's solid backdrop.
  static const _fade = 24.0;

  /// The widest the bar grows with no shell chrome to match, as the
  /// download sheet on a computer.
  static const _wideMaxWidth = 640.0;

  final _bar = GlobalKey();
  bool _sheetOpen = false;

  /// Drops a "(n)" that repeats the selection count, which the title shows.
  String _plain(String label) {
    final suffix = ' (${widget.selectedCount})';
    return label.endsWith(suffix)
        ? label.substring(0, label.length - suffix.length)
        : label;
  }

  @override
  Widget build(BuildContext context) => Consumer(
    builder: (context, ref, _) => _build(
      context,
      [
        for (final entry in widget.entries)
          if (entry is SelectionActionSource)
            ...entry.selectionActions(context, ref)
          else
            entry as SelectionActionButton,
      ],
      // The person's choice of buttons in view.
      ref.watch(settingsProvider.select((s) => s.selectionBarOrder)),
    ),
  );

  Widget _build(
    BuildContext context,
    List<SelectionActionButton> actions,
    List<String> order,
  ) {
    final (:inBar, more: groups) = splitSelectionActions(actions, order: order);

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = context.tokens;
    final l10n = context.l10n;
    final header = LayoutBuilder(
      builder: (context, constraints) => Row(
        children: [
          ExpressiveIconButton(
            onPressed: widget.onClose,
            tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
            icon: const Icon(Icons.close),
          ),
          SizedBox(width: tokens.gapXs),
          Expanded(
            child: Semantics(
              liveRegion: true,
              // The changed digits roll as songs are picked.
              child: RollingCountText(
                l10n.selectionSelected(widget.selectedCount),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: constraints.maxWidth * 0.45),
            child: ExpressiveButton(
              text: true,
              onPressed: widget.onToggleSelectAll,
              child: Text(
                widget.allSelected ? l10n.actionDeselect : l10n.actionSelectAll,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
      ),
    );
    final slots = [
      for (final action in inBar)
        (
          icon: action.icon,
          label: _plain(action.label),
          onPressed: action.onPressed,
          destructive: action.destructive,
        ),
      if (groups.isNotEmpty)
        (
          icon: Icons.more_horiz,
          label: MaterialLocalizations.of(context).moreButtonTooltip,
          onPressed: () => _openMore(groups, actions),
          destructive: false,
        ),
    ];
    final actionRow = LayoutBuilder(
      builder: (context, constraints) {
        final spacing = tokens.gapSm;
        // A lone action or a pair stays a button's width, centred.
        final width = math.min(
          112.0,
          // With room for the spring of a released button.
          (constraints.maxWidth - spacing * (slots.length - 1)) /
              (slots.length + 0.02),
        );
        // Every label gets the tallest one's box so the pills line up, as
        // measured at the width a pressed neighbour squeezes it to.
        final labelStyle = DefaultTextStyle.of(
          context,
        ).style.merge(theme.textTheme.labelMedium);
        var labelHeight = 0.0;
        for (final slot in slots) {
          final painter = TextPainter(
            text: TextSpan(text: slot.label, style: labelStyle),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
            textAlign: TextAlign.center,
            maxLines: 2,
            ellipsis: '\u2026',
          )..layout(maxWidth: width * 0.85);
          labelHeight = math.max(labelHeight, painter.height.ceilToDouble());
          painter.dispose();
        }
        // A new set of slots starts at its widths rather than animating
        // there, which would overflow the row on the way.
        return ExpressiveButtonGroup(
          key: ValueKey((slots.length, width)),
          spacing: spacing,
          slotWidth: width,
          children: [
            for (final slot in slots)
              _PhoneBarAction(
                icon: slot.icon,
                label: slot.label,
                onPressed: slot.onPressed,
                destructive: slot.destructive,
                width: width,
                labelHeight: labelHeight,
              ),
          ],
        );
      },
    );

    final bar = FloatingChromeSurface(
      key: _bar,
      borderRadius: BorderRadius.circular(tokens.radiusSheet),
      blur: false,
      child: MediaQuery.removePadding(
        context: context,
        removeBottom: true,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            tokens.gapXs,
            tokens.gapXs,
            tokens.gapXs,
            tokens.gapMd,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              header,
              SizedBox(height: tokens.gapXs),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: tokens.gapSm),
                child: actionRow,
              ),
            ],
          ),
        ),
      ),
    );
    // The solid backdrop covers the shell's mini player and navigation bar,
    // so one floating shape shows, and blocks taps on them. Where the bar
    // sits in the root overlay, above every route, it hides under its own
    // More sheet.
    // On a tablet the bar takes the chrome's place: past the rail, as wide.
    final frame = SelectionOverlayHost.chromeFrameOf(context);
    final maxWidth = frame == null
        ? _wideMaxWidth
        : (frame.maxWidth ?? double.infinity) - 2 * FloatingChrome.sideMargin;
    final hidden =
        _sheetOpen &&
        !(materialPhoneLayout(context) &&
            SelectionOverlayHost._maybeOf(context) != null);
    return IgnorePointer(
      ignoring: hidden,
      child: Opacity(
        opacity: hidden ? 0 : 1,
        child: Padding(
          padding: EdgeInsetsDirectional.only(start: frame?.start ?? 0),
          child: Listener(
            behavior: HitTestBehavior.opaque,
            child: CustomPaint(
              painter: _BackdropPainter(color: scheme.surface, fade: _fade),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight:
                      SelectionOverlayHost.chromeHeightOf(context) + _fade,
                ),
                child: Align(
                  alignment: Alignment.bottomCenter,
                  heightFactor: 1,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      FloatingChrome.sideMargin,
                      _fade,
                      FloatingChrome.sideMargin,
                      FloatingChrome.bottomMargin +
                          MediaQuery.viewPaddingOf(context).bottom,
                    ),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: maxWidth),
                      child: bar,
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

  Future<void> _openMore(
    List<List<SelectionActionButton>> groups,
    List<SelectionActionButton> actions,
  ) async {
    final bar = _bar.currentContext?.findRenderObject();
    setState(() => _sheetOpen = true);
    // A tablet's card stands where the bar was, which hides for it.
    await showSelectionMoreMenu(
      context,
      at: bar is! RenderBox || !bar.hasSize
          ? null
          : bar.localToGlobal(
              Directionality.of(context) == TextDirection.rtl
                  ? bar.size.bottomLeft(Offset.zero)
                  : bar.size.bottomRight(Offset.zero),
            ),
      count: widget.selectedCount,
      covers: widget.covers,
      groups: groups,
      offered: actions,
    );
    if (mounted) setState(() => _sheetOpen = false);
  }
}

/// One action of the phone bar: a tonal pill with the icon over a short
/// label, which takes taps too. A pressed pill widens in its group.
class _PhoneBarAction extends StatelessWidget {
  const _PhoneBarAction({
    required this.icon,
    required this.label,
    required this.onPressed,
    required this.destructive,
    required this.width,
    required this.labelHeight,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool destructive;
  final double width;
  final double labelHeight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final slot = ExpressiveButtonGroupSlot.widthOf(context) ?? width;
    final enabled = onPressed != null;
    return SizedBox(
      width: slot,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ExpressiveIconButton(
            icon: Icon(icon),
            tooltip: label,
            onPressed: onPressed,
            width: slot,
            foregroundColor: destructive
                ? scheme.onErrorContainer
                : scheme.onSecondaryContainer,
            backgroundColor: destructive
                ? scheme.errorContainer
                : scheme.secondaryContainer,
          ),
          SizedBox(height: context.tokens.gapXs),
          // The button already carries the label for screen readers.
          ExcludeSemantics(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onPressed,
              child: SizedBox(
                width: slot,
                height: labelHeight,
                child: RollingCountText(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: !enabled
                        ? scheme.onSurface.withValues(alpha: 0.38)
                        : destructive
                        ? scheme.error
                        : scheme.onSurface,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Fades the page into [color] over the top [fade] pixels, solid below.
class _BackdropPainter extends CustomPainter {
  const _BackdropPainter({required this.color, required this.fade});

  final Color color;
  final double fade;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0), color],
          stops: [0, (fade / size.height).clamp(0.0, 1.0)],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_BackdropPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.fade != fade;
}

/// Keeps selection alive when the actions are tucked away. One downward
/// gesture collapses the actions; only a new gesture on the compact header
/// dismisses selection. Action scrolling never hides the header.
class _SelectionPanelDrag extends StatefulWidget {
  const _SelectionPanelDrag({
    required this.onClose,
    required this.header,
    required this.bottomPadding,
    required this.children,
    required this.surfaceBuilder,
    this.floatingMargin = 0,
  });

  final VoidCallback onClose;
  final Widget header;
  final double bottomPadding;

  /// Bottom margin the surface already places below a floating panel. The
  /// content gives up the same space so the panel keeps its docked height.
  final double floatingMargin;
  final List<Widget> children;
  final Widget Function(Widget) surfaceBuilder;

  @override
  State<_SelectionPanelDrag> createState() => _SelectionPanelDragState();
}

class _SelectionPanelDragState extends State<_SelectionPanelDrag>
    with TickerProviderStateMixin {
  // Bounded below: a panel returning with the finger's velocity stops at
  // its place instead of rising past it.
  late final AnimationController _offset = AnimationController(
    vsync: this,
    upperBound: double.infinity,
    animationBehavior: AnimationBehavior.preserve,
  );
  late final _SelectionPanelScrollController _scroll =
      _SelectionPanelScrollController(_drag, _settle);
  late final AnimationController _expansion = AnimationController(
    vsync: this,
    value: 1,
    duration: const Duration(milliseconds: 220),
  );
  final _actionsKey = GlobalKey();
  bool _expanded = true;
  bool? _dragFromExpanded;
  bool _cancelled = false;
  double _pull = 0;
  double _actionHeight = 1;
  bool _closing = false;

  double _drag(double delta) {
    if (_closing) return 0;
    if (_dragFromExpanded == null) {
      if (_expanded && _expansion.value == 1 && delta <= 0) return delta;
      _dragFromExpanded = _expanded;
      _actionHeight = (_actionsKey.currentContext?.size?.height ?? 1).clamp(
        1.0,
        double.infinity,
      );
      _pull = _expanded
          ? (1 - _expansion.value) * _actionHeight
          : _offset.value - _expansion.value * _actionHeight;
    }
    _offset.stop();
    _expansion.stop();
    if (_dragFromExpanded!) {
      final previous = _pull;
      _pull = (_pull + delta).clamp(0.0, _actionHeight);
      _expansion.value = 1 - _pull / _actionHeight;
      _reportPull(_pull, armed: _pull >= _foldThreshold);
      // A single pull can reach the compact state, but cannot cancel it.
      return delta < 0 ? delta - (_pull - previous) : 0;
    }
    _pull = (_pull + delta).clamp(-_actionHeight, double.infinity);
    _expansion.value = (-_pull / _actionHeight).clamp(0.0, 1.0);
    _offset.value = _pull.clamp(0.0, double.infinity);
    _reportPull(
      _pull,
      armed: _pull < 0
          ? -_pull >= _foldThreshold
          : _offset.value >= _closeThreshold,
    );
    return 0;
  }

  /// How far a still release must have pulled to fold or open the actions.
  double get _foldThreshold => (_actionHeight * 0.25).clamp(64.0, 120.0);

  /// How far down a still release must have pulled the compact panel to
  /// end the selection.
  double get _closeThreshold =>
      ((context.size?.height ?? 0) * 0.25).clamp(64, 120).toDouble();

  // The handle's bend: the refreshed Material style only.
  final _sheetDrag = SheetDrag();
  void _reportPull(double pull, {required bool armed}) {
    if (!materialRefreshedLayout(context)) return;
    _sheetDrag.move(pull, armed: armed);
  }

  bool _settle(double velocity) {
    if (_cancelled && _dragFromExpanded != null) {
      _cancelDrag();
      return true;
    }
    _sheetDrag.release();
    if (_closing) return true;
    final fromExpanded = _dragFromExpanded;
    if (fromExpanded == null) return false;
    _dragFromExpanded = null;
    final threshold = _foldThreshold;
    if (fromExpanded) {
      final collapse =
          velocity > 700 || (velocity >= -700 && _pull >= threshold);
      _setExpanded(!collapse, velocity: velocity);
      return true;
    }
    if (_pull < 0) {
      final expand =
          velocity < -700 || (velocity <= 700 && -_pull >= threshold);
      _setExpanded(expand, velocity: velocity);
      return true;
    }
    final height = context.size?.height ?? 0;
    _closing =
        velocity > 700 ||
        (velocity >= -700 && _offset.value >= _closeThreshold);
    _animateToRest(_closing ? height : 0, velocity: velocity);
    return true;
  }

  /// The style's slow spatial spring, paced like the rest of the panel.
  SpringDescription get _spring => context.isMornye
      ? MornyeMotion.slowSpring
      : MotionPace.spring(Springs.expressiveSlowSpatial);

  /// Tucks the actions away or brings them back. A drag hands over its
  /// [velocity] in pixels a second, downward positive; otherwise the
  /// expansion goes on from its own velocity.
  void _setExpanded(bool expanded, {double? velocity}) {
    setState(() => _expanded = expanded);
    if (!expanded && _scroll.hasClients) _scroll.jumpTo(0);
    final target = expanded ? 1.0 : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      _expansion.value = target;
    } else {
      _expansion.animateWith(
        SpringSimulation(
          _spring,
          _expansion.value,
          target,
          // A downward drag closes the actions by its share of their height.
          velocity == null ? _expansion.velocity : -velocity / _actionHeight,
          snapToEnd: true,
        ),
      );
    }
    _animateToRest(0);
  }

  void _toggleExpanded() {
    if (_closing) return;
    _dragFromExpanded = null;
    _setExpanded(!_expanded);
  }

  void _cancelDrag() {
    _sheetDrag.release();
    final fromExpanded = _dragFromExpanded;
    _dragFromExpanded = null;
    if (fromExpanded != null) _setExpanded(fromExpanded);
  }

  /// Moves the panel back to its place on the slow spring, from the drag's
  /// [velocity] when one hands over, or off the screen when closing: Apple's
  /// fast spring in Mornye (preserving velocity), or M3's standard accelerate
  /// exit in Material.
  Future<void> _animateToRest(double target, {double? velocity}) async {
    try {
      if (MediaQuery.disableAnimationsOf(context)) {
        _offset.value = target;
      } else if (_closing) {
        if (context.isMornye) {
          await _offset
              .animateWith(
                SpringSimulation(
                  MornyeMotion.fastSpring,
                  _offset.value,
                  target,
                  velocity ?? _offset.velocity,
                  snapToEnd: true,
                ),
              )
              .orCancel;
        } else {
          await _offset
              .animateTo(
                target,
                duration: MotionPace.duration(
                  const Duration(milliseconds: 180),
                ),
                curve: Easing.standardAccelerate,
              )
              .orCancel;
        }
      } else {
        await _offset
            .animateWith(
              SpringSimulation(
                _spring,
                _offset.value,
                target,
                velocity ?? _offset.velocity,
                snapToEnd: true,
              ),
            )
            .orCancel;
      }
      if (mounted && _closing) widget.onClose();
    } on TickerCanceled {
      // Another drag or route disposal can interrupt the settling animation.
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _offset.dispose();
    _expansion.dispose();
    _sheetDrag.dispose();
    super.dispose();
  }

  // Both the handle and the scrolling actions can end an accepted drag
  // on a system cancel. Use the pointer that actually ends the drag.
  Widget _follow(Widget child) => Listener(
    onPointerDown: (_) => _cancelled = false,
    onPointerUp: (_) => _cancelled = false,
    onPointerPanZoomEnd: (_) => _cancelled = false,
    onPointerCancel: (_) => _cancelled = true,
    child: SheetDragScope(
      drag: _sheetDrag,
      child: RepaintingTranslation(distance: _offset, child: child),
    ),
  );

  @override
  Widget build(BuildContext context) => _follow(
    widget.surfaceBuilder(
      ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.72,
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              // The glass panel shows its edge: the same gap as the sides.
              context.isMornye
                  ? 16
                  : math.max(
                      0,
                      (widget.bottomPadding > 0 ? 8 : 16) -
                          widget.floatingMargin,
                    ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  dragStartBehavior: DragStartBehavior.down,
                  onVerticalDragUpdate: (details) => _drag(details.delta.dy),
                  onVerticalDragEnd: (details) =>
                      _settle(details.primaryVelocity ?? 0),
                  onVerticalDragCancel: _cancelDrag,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Semantics(
                        container: true,
                        button: true,
                        expanded: _expanded,
                        label: _expanded
                            ? MaterialLocalizations.of(
                                context,
                              ).expandedIconTapHint
                            : MaterialLocalizations.of(
                                context,
                              ).collapsedIconTapHint,
                        onTap: _toggleExpanded,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          excludeFromSemantics: true,
                          onTap: _toggleExpanded,
                          child: const SizedBox(
                            height: 32,
                            child: AppSheetHandle(margin: EdgeInsets.zero),
                          ),
                        ),
                      ),
                      widget.header,
                    ],
                  ),
                ),
                Flexible(
                  child: ExcludeSemantics(
                    excluding: !_expanded,
                    child: IgnorePointer(
                      ignoring: !_expanded,
                      child: SizeTransition(
                        sizeFactor: _expansion,
                        alignment: Alignment.topCenter,
                        child: SingleChildScrollView(
                          key: _actionsKey,
                          controller: _scroll,
                          physics: const AlwaysScrollableScrollPhysics(
                            parent: ClampingScrollPhysics(),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const SizedBox(height: 12),
                              ...widget.children,
                            ],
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
      ),
    ),
  );
}

class _SelectionPanelScrollController extends ScrollController {
  _SelectionPanelScrollController(this.dragPanel, this.settlePanel);

  final double Function(double) dragPanel;
  final bool Function(double) settlePanel;

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _SelectionPanelScrollPosition(
    physics: physics,
    context: context,
    oldPosition: oldPosition,
    dragPanel: dragPanel,
    settlePanel: settlePanel,
  );
}

class _SelectionPanelScrollPosition extends ScrollPositionWithSingleContext {
  _SelectionPanelScrollPosition({
    required super.physics,
    required super.context,
    super.oldPosition,
    required this.dragPanel,
    required this.settlePanel,
  });

  final double Function(double) dragPanel;
  final bool Function(double) settlePanel;

  @override
  void applyUserOffset(double delta) {
    // Scroll back to the top before handing any remaining drag to the panel.
    if (delta > 0 && pixels > minScrollExtent) {
      final scrollDelta = delta.clamp(0.0, pixels - minScrollExtent);
      super.applyUserOffset(scrollDelta);
      delta -= scrollDelta;
    }
    final remaining = dragPanel(delta);
    if (remaining != 0) super.applyUserOffset(remaining);
  }

  @override
  void goBallistic(double velocity) {
    final movingPanel = settlePanel(-velocity);
    super.goBallistic(movingPanel ? 0 : velocity);
  }
}
