import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/player_metadata_controller.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/player_look_provider.dart';
import 'package:mornye/routes/player_morph.dart';
import 'package:mornye/screens/now_playing_screen.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/player_artwork_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/desktop_inspector.dart';
import 'package:mornye/widgets/page_ground.dart';
import 'package:mornye/widgets/player_drag_region.dart';
import 'package:mornye/widgets/player_look/look_page.dart';
import 'package:mornye/widgets/player_look/look_panel.dart';
import 'package:mornye/widgets/player_look/look_playback.dart';
import 'package:mornye/widgets/player_look/look_player.dart';
import 'package:mornye/widgets/row_player.dart';

/// The room a player docked beside the pages takes.
const double lookDockWidth = LookPanel.width + 2 * LookPanel.room;

/// Whether the docked player stands beside the pages of this window instead
/// of along their bottom.
bool lookDocksAside(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  return isDesktopPlatform ||
      size.width > size.height && size.width >= expandedLayoutBreakpoint;
}

/// The pages of a tablet with the docked player beside them. [builder] gets
/// the room it takes at their end.
class LookBeside extends ConsumerWidget {
  const LookBeside({super.key, required this.builder, required this.child});

  final Widget Function(BuildContext context, double end, Widget child) builder;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final docks =
        watchDockedLook(context, ref) != null &&
        lookDocksAside(context) &&
        ref.watch(playerUiEnabledProvider) &&
        ref.watch(
          currentMediaItemProvider.select((song) => song.value != null),
        );
    return ValueListenableBuilder(
      valueListenable: desktopInspectorPanel,
      child: child,
      builder: (context, panel, child) {
        final open = docks && panel != null;
        return builder(
          context,
          open ? lookDockWidth : 0,
          PageGroundBuilder(
            surface: Theme.of(context).colorScheme.surface,
            builder: (_, ground, row) => ColoredBox(color: ground, child: row),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: child!),
                DesktopInspectorTransition(
                  panel: open ? DesktopInspectorPanel.player : null,
                  builder: (_, _) => const LookSideDock(),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The docked player beside the pages, in the space around it.
class LookSideDock extends StatelessWidget {
  const LookSideDock({super.key, this.top = 0});

  /// What the window keeps for its own buttons.
  final double top;

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.viewPaddingOf(context);
    return SizedBox(
      width: lookDockWidth,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          LookPanel.room,
          math.max(top, insets.top) + LookPanel.room,
          LookPanel.room,
          insets.bottom + LookPanel.room,
        ),
        child: const NowPlayingScreen(docked: LookForm.computer),
      ),
    );
  }
}

/// The foot of the pages on a phone or a tablet: the app's floating [chrome],
/// or the docked player in its place. Open while [desktopInspectorPanel]
/// names a panel.
class LookDock extends ConsumerStatefulWidget {
  const LookDock({super.key, required this.chrome});

  final Widget chrome;

  static LookDockState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<LookDockState>();

  /// Opens the whole player out of the docked one around [context], on its
  /// lyrics for a [page] of 1.
  static void openPage(BuildContext context, {int page = 0}) =>
      maybeOf(context)?._openPage(page: page);

  static LookDockState? _shell;

  /// Opens the docked player where a tablet has it beside the pages. False
  /// where the player is a page of its own.
  static bool openBeside() {
    final shell = _shell;
    if (shell == null || !shell._docks || !shell._aside) return false;
    desktopInspectorPanel.value ??= DesktopInspectorPanel.player;
    return true;
  }

  /// Has the docked player ready along the bottom, under a page that leaves.
  static bool openBelow() {
    final shell = _shell;
    if (shell == null || !shell._docks || shell._aside) return false;
    desktopInspectorPanel.value ??= DesktopInspectorPanel.player;
    shell._settle(still: true);
    return true;
  }

  @override
  ConsumerState<LookDock> createState() => LookDockState();
}

class LookDockState extends ConsumerState<LookDock>
    with TickerProviderStateMixin {
  /// How far the docked player has come up, from 0 to 1.
  late final _rise = AnimationController.unbounded(vsync: this);

  /// How far the whole player has grown out of it under a finger.
  late final _grow = AnimationController.unbounded(vsync: this);
  final _panelKey = GlobalKey();

  bool _docks = false;
  bool _aside = false;
  bool _open = false;

  /// The docked player is in the tree, on its way included.
  bool _present = false;
  double _pulled = 0;

  NowPlayingRoute? _route;
  OverlayEntry? _preview;
  bool _holdsMoving = false;

  /// Whether a pull on the mini player brings the docked player up.
  bool get docks => _docks;

  /// Whether the docked player has taken the mini player's place.
  bool get isOpen => _open;

  @override
  void initState() {
    super.initState();
    LookDock._shell = this;
    _rise.addStatusListener(_settled);
    desktopInspectorPanel.addListener(_changed);
    ref
      ..listenManual(dockedPlayerLookProvider, (_, _) => _later())
      ..listenManual(playerUiEnabledProvider, (_, _) => _later())
      ..listenManual(
        currentMediaItemProvider.select((song) => song.value != null),
        (_, _) => _later(),
      );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final aside = lookDocksAside(context);
    final fits = lookFits(context);
    final moved = aside != _aside;
    _aside = aside;
    _fits = fits;
    _follow(still: moved);
  }

  bool _fits = false;

  /// A provider may tell of a change while the tree builds.
  void _later() => scheduleMicrotask(() {
    if (mounted) _changed();
  });

  void _changed() {
    final look = ref.read(dockedPlayerLookProvider);
    // The other players have no panel here.
    if (look == null && desktopInspectorPanel.value != null) {
      desktopInspectorPanel.value = null;
      return;
    }
    setState(_follow);
  }

  void _follow({bool still = false}) {
    _docks =
        _fits &&
        ref.read(dockedPlayerLookProvider) != null &&
        ref.read(playerUiEnabledProvider) &&
        ref.read(currentMediaItemProvider).value != null;
    final open = _docks && desktopInspectorPanel.value != null;
    if (open == _open) return;
    _open = open;
    RowPlayer.instance.dockArrives();
    _settle(still: still);
  }

  void _settle({double velocity = 0, bool still = false}) {
    if (_open && !_aside) _present = true;
    final to = _open ? 1.0 : 0.0;
    if (still || MaterialMotionScope.reduced(context)) {
      _rise.value = to;
      if (!_open) _present = false;
      return;
    }
    _rise.animateWith(
      SpringSimulation(
        AppMotion.returnSpring,
        _rise.value,
        to,
        velocity,
        tolerance: const Tolerance(distance: .001, velocity: .01),
        snapToEnd: true,
      ),
    );
  }

  void _settled(AnimationStatus status) {
    if (status.isAnimating || _open || _pulled != 0 || !_present) return;
    setState(() => _present = false);
  }

  double get _height {
    final box = _panelKey.currentContext?.findRenderObject();
    return box is RenderBox && box.hasSize && box.size.height > 0
        ? box.size.height
        : 380;
  }

  /// A finger on the mini player pulls the docked player up by [up].
  void pull(double up) {
    _pulled += up;
    if (_aside || MaterialMotionScope.reduced(context)) return;
    if (!_present) setState(() => _present = true);
    _rise
      ..stop()
      ..value = (_pulled / _height).clamp(0.0, 1.0);
  }

  void open() => desktopInspectorPanel.value ??= DesktopInspectorPanel.player;

  void release(double velocity) {
    final opens =
        velocity > NowPlayingRoute.flickSpeed || velocity >= 0 && _pulled > 48;
    _pulled = 0;
    if (opens) {
      open();
    } else if (_present) {
      _settle(velocity: velocity / _height);
    }
  }

  @override
  void dispose() {
    if (identical(LookDock._shell, this)) LookDock._shell = null;
    desktopInspectorPanel.removeListener(_changed);
    _dropPreview(settled: true);
    _rise.dispose();
    _grow.dispose();
    super.dispose();
  }

  // The docked player's own gestures: down closes it, up opens it whole.

  void _dragStart(DragStartDetails details) {
    _pulled = 0;
    if (_preview != null) {
      _grow.stop();
      _pulled = _grow.value.clamp(0.0, 1.0) * _range;
    }
  }

  double get _range {
    final top = _panelBounds()?.top ?? 0;
    return top > 120 ? top : 240;
  }

  void _dragBy(DragUpdateDetails details) {
    _pulled -= details.primaryDelta ?? 0;
    if (_pulled <= 0) {
      if (_preview != null) _grow.value = 0;
      _rise
        ..stop()
        ..value = (1 + _pulled / _height).clamp(0.0, 1.0);
      return;
    }
    _rise.value = 1;
    if (MaterialMotionScope.reduced(context)) return;
    _showPreview();
    if (_preview != null) {
      _grow
        ..stop()
        ..value = (_pulled / _range).clamp(
          0.0,
          NowPlayingRoute.maxHandoffProgress,
        );
    }
  }

  void _dragEnd(DragEndDetails details) {
    final velocity = -(details.primaryVelocity ?? 0);
    final pulled = _pulled;
    _pulled = 0;
    if (pulled > 0) {
      velocity > NowPlayingRoute.flickSpeed || velocity >= 0 && pulled > 48
          ? _openPage(velocity: velocity)
          : _dropBack(velocity);
      return;
    }
    if (velocity < -NowPlayingRoute.flickSpeed ||
        velocity <= 0 && pulled < -72) {
      desktopInspectorPanel.value = null;
      _settle(velocity: velocity / _height);
    } else {
      _settle(velocity: velocity / _height);
    }
  }

  void _dragCancel() {
    if (!mounted) return;
    _pulled = 0;
    if (_preview != null) return _dropBack(0);
    _settle();
  }

  Rect? _panelBounds() {
    final box = _panelKey.currentContext?.findRenderObject();
    final root = Navigator.of(
      context,
      rootNavigator: true,
    ).overlay?.context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return null;
    return MatrixUtils.transformRect(
      box.getTransformTo(root),
      Offset.zero & box.size,
    );
  }

  NowPlayingRoute _createRoute(int page) {
    final fill = Theme.of(context).colorScheme.surfaceContainerLow;
    return NowPlayingRoute(
      child: NowPlayingScreen(initialPage: page),
      miniPlayerGeometry: () {
        final bounds = mounted && _open ? _panelBounds() : null;
        // No cover flies: the page comes and goes in one piece.
        return bounds == null
            ? null
            : (
                surface: bounds,
                artwork: Rect.fromCircle(center: bounds.topCenter, radius: 1),
              );
      },
      miniPlayerHeader: (_) => const _PanelCopy(),
      miniPlayerCard: () => (radius: 28, fill: fill, coverRadius: 0),
      morph: AppMotion.spatial(
        context,
        const AppMotionSpec(Duration.zero, Curves.linear),
      ),
    );
  }

  void _showPreview() {
    if (_preview != null) return;
    final overlay = Navigator.of(context, rootNavigator: true).overlay;
    final route = _createRoute(0);
    _grow.value = 0;
    final preview = route.dragPreview(context, _grow);
    if (overlay == null || preview == null) return;
    if (!NowPlayingRoute.moving.value) {
      NowPlayingRoute.moving.value = true;
      _holdsMoving = true;
    }
    _route = route;
    _preview = OverlayEntry(builder: (_) => ExcludeSemantics(child: preview));
    overlay.insert(_preview!);
  }

  void _dropBack(double velocity) {
    if (_preview == null) return;
    _grow
        .animateWith(
          SpringSimulation(
            AppMotion.returnSpring,
            _grow.value,
            0,
            (velocity / _range).clamp(-6.0, 2.0),
            tolerance: const Tolerance(distance: .001, velocity: .01),
            snapToEnd: true,
          ),
        )
        .then((_) {
          if (mounted) _dropPreview(settled: true);
        });
  }

  void _dropPreview({required bool settled}) {
    final entry = _preview;
    if (entry == null) return;
    _preview = null;
    entry
      ..remove()
      ..dispose();
    final route = _route;
    _route = null;
    if (route?.navigator != null) {
      route!.takePageFromPreview();
    } else {
      NowPlayingRoute.growth.value = 0;
    }
    if (_holdsMoving) {
      _holdsMoving = false;
      if (settled) NowPlayingRoute.moving.value = false;
    }
  }

  void _openPage({int page = 0, double velocity = 0}) {
    if (_route?.navigator != null) return;
    final dragged = _route;
    if (dragged != null) {
      _grow.stop();
      dragged.continueFromDrag(
        progress: _grow.value.clamp(0.0, NowPlayingRoute.maxHandoffProgress),
        velocity: velocity / _range,
        onDone: () {
          if (mounted) _dropPreview(settled: false);
        },
      );
    }
    unawaited(
      Navigator.of(
        context,
        rootNavigator: true,
      ).push(dragged ?? _createRoute(page)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final away = _open || _present;
    final insets = MediaQuery.viewPaddingOf(context);
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.bottomCenter,
      children: [
        if (_open && _aside)
          SizedBox(width: double.infinity, height: insets.bottom),
        _place(
          key: const ValueKey('look-dock-chrome'),
          leads: !_open,
          child: _Chrome(
            rise: _rise,
            away: away,
            open: _open,
            child: widget.chrome,
          ),
        ),
        if (_present && !_aside)
          _place(
            key: const ValueKey('look-dock-panel'),
            leads: _open,
            child: AnimatedBuilder(
              animation: _rise,
              builder: (context, panel) => FractionalTranslation(
                translation: Offset(0, 1 - _rise.value.clamp(0.0, 1.0)),
                child: panel,
              ),
              child: Center(
                heightFactor: 1,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: PlayerDragRegion(
                    axis: Axis.vertical,
                    onStart: _dragStart,
                    onUpdate: _dragBy,
                    onEnd: _dragEnd,
                    onCancel: _dragCancel,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _openPage,
                      excludeFromSemantics: true,
                      child: KeyedSubtree(
                        key: _panelKey,
                        child: const NowPlayingScreen(docked: LookForm.phone),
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

  /// The one that [leads] sizes the foot; the other lies along its bottom.
  static Widget _place({
    required Key key,
    required bool leads,
    required Widget child,
  }) => Positioned(
    key: key,
    left: leads ? null : 0,
    right: leads ? null : 0,
    bottom: leads ? null : 0,
    child: SizedBox(width: leads ? double.infinity : null, child: child),
  );
}

/// The app's own foot, which sinks and fades as the docked player comes.
class _Chrome extends StatelessWidget {
  const _Chrome({
    required this.rise,
    required this.away,
    required this.open,
    required this.child,
  });

  final Animation<double> rise;
  final bool away;
  final bool open;
  final Widget child;

  @override
  Widget build(BuildContext context) => ExcludeFocus(
    excluding: open,
    child: ExcludeSemantics(
      excluding: open,
      child: IgnorePointer(
        ignoring: open,
        child: AnimatedBuilder(
          animation: rise,
          child: child,
          builder: (context, child) {
            final t = rise.value.clamp(0.0, 1.0);
            return Visibility(
              visible: t < 1,
              maintainState: true,
              maintainAnimation: true,
              maintainSize: true,
              child: Transform.translate(
                offset: Offset(0, 56 * t),
                child: Opacity(
                  opacity: (1 - t / .6).clamp(0.0, 1.0),
                  child: child,
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
}

/// The docked player over the whole one that grows out of it, fading.
class _PanelCopy extends ConsumerStatefulWidget {
  const _PanelCopy();

  @override
  ConsumerState<_PanelCopy> createState() => _PanelCopyState();
}

class _PanelCopyState extends ConsumerState<_PanelCopy> {
  // The docked player shows nothing that is read from the song's file.
  final _metadata = PlayerMetadataController();

  @override
  void dispose() {
    _metadata.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final look = ref.watch(dockedPlayerLookProvider);
    final artUri = ref.watch(
      currentMediaItemProvider.select((song) => song.value?.artUri?.toString()),
    );
    if (look == null) return const SizedBox.shrink();
    return Opacity(
      opacity: PlayerMorphCopy.maybeOf(context)?.lines ?? 1,
      child: PlayerArtworkTheme(
        artUri: artUri,
        child: LookThemed(
          look: look,
          app: Theme.of(context).colorScheme,
          builder: (context, cover) => LookPlaybackScope(
            metadata: _metadata,
            child: LookPanel(
              look: look,
              form: LookForm.phone,
              cover: cover,
              bottom: MediaQuery.viewPaddingOf(context).bottom,
              onMore: (_) {},
              touches: false,
            ),
          ),
        ),
      ),
    );
  }
}
