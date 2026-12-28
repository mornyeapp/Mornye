import 'package:flutter/rendering.dart' show PipelineOwner, RenderTransform;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/routes/now_playing_route.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/transition_snapshot.dart';

/// The page under the full player and animated modal overlays. A shell with
/// [enabled] takes a picture during the move, one with [picturesPlayer] only
/// while the player moves. A touch or active video ends it early. Other
/// shells keep painting their live contents.
class PlayerUnderlay extends StatefulWidget {
  const PlayerUnderlay({
    super.key,
    this.enabled = true,
    this.picturesPlayer = false,
    this.motionFilterQuality,
    required this.child,
  });

  /// Whether every move over the page shows it as a picture.
  final bool enabled;

  /// Whether the player's own moves do, where [enabled] is false. Not for a
  /// player whose cover is a Hero out of this page.
  final bool picturesPlayer;

  /// Keep text at its native size as the player or a sheet moves the page.
  /// A null quality draws directly, without an intermediate layer.
  final FilterQuality? motionFilterQuality;

  final Widget child;

  static final ValueNotifier<int> _overlayMotions = ValueNotifier<int>(0);

  /// True while any [OverlayUnderlayRoute] or registered overlay transition is
  /// animating or being dragged over the underlay.
  static bool get overlayMoving => _overlayMotions.value > 0;

  /// Marks an overlay transition as active and returns an idempotent release
  /// callback. Call the returned callback when the transition settles or the
  /// route disposes.
  static VoidCallback beginOverlayMotion() {
    var active = true;
    _overlayMotions.value++;
    return () {
      if (!active) return;
      active = false;
      if (_overlayMotions.value > 0) _overlayMotions.value--;
    };
  }

  /// Whether [context] is drawn by an underlay, inside its picture. The full
  /// player and other routes above the shell are not.
  static bool holds(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_UnderlayScope>() != null;

  @override
  State<PlayerUnderlay> createState() => _PlayerUnderlayState();
}

/// Holds a [PlayerUnderlay] snapshot while this route animates or follows an
/// interactive gesture, collapsing underlying glass layers into a single pass.
mixin OverlayUnderlayRoute<T> on ModalRoute<T> {
  VoidCallback? _releaseOverlayMotion;
  bool _forcedOverlayMotion = false;

  /// Limit dimming to the exposed part of a page under an opaque sheet.
  /// The barrier itself always covers the full route for taps and semantics.
  Rect Function(Size)? barrierTintBounds(BuildContext context) => null;

  @override
  Widget buildModalBarrier() =>
      paintBarrier(super.buildModalBarrier(), tintBounds: barrierTintBounds);

  /// A sheet with a live page beneath it can use the same painted tint
  /// without taking an underlay snapshot.
  static Widget paintBarrier(
    Widget barrier, {
    Rect Function(Size)? Function(BuildContext)? tintBounds,
  }) {
    if (barrier is! AnimatedModalBarrier) return barrier;
    // Follow the route's own colour animation in paint. The dismissal
    // gestures and accessibility actions stay in place between ticks.
    final dismissal = ModalBarrier(
      dismissible: barrier.dismissible,
      onDismiss: barrier.onDismiss,
      semanticsLabel: barrier.semanticsLabel,
      barrierSemanticsDismissible: barrier.barrierSemanticsDismissible,
      clipDetailsNotifier: barrier.clipDetailsNotifier,
      semanticsOnTapHint: barrier.semanticsOnTapHint,
    );
    return Builder(
      builder: (context) => CustomPaint(
        painter: _BarrierTint(barrier.color, tintBounds?.call(context)),
        child: dismissal,
      ),
    );
  }

  /// Forces the underlay snapshot on during an interactive drag or predictive
  /// back preview even while the animation controller is stationary.
  void setOverlayMotion(bool active) {
    if (_forcedOverlayMotion == active) return;
    _forcedOverlayMotion = active;
    _syncOverlayMotion();
  }

  void _syncOverlayMotion() {
    final moving =
        _forcedOverlayMotion || (controller?.status.isAnimating ?? false);
    if (moving && _releaseOverlayMotion == null) {
      _releaseOverlayMotion = PlayerUnderlay.beginOverlayMotion();
    } else if (!moving && _releaseOverlayMotion != null) {
      _releaseOverlayMotion!();
      _releaseOverlayMotion = null;
    }
  }

  void _onOverlayMotionStatus(AnimationStatus status) => _syncOverlayMotion();

  @override
  void install() {
    super.install();
    controller!.addStatusListener(_onOverlayMotionStatus);
    _syncOverlayMotion();
  }

  @override
  void dispose() {
    controller?.removeStatusListener(_onOverlayMotionStatus);
    _releaseOverlayMotion?.call();
    _releaseOverlayMotion = null;
    _forcedOverlayMotion = false;
    super.dispose();
  }
}

class _BarrierTint extends CustomPainter {
  _BarrierTint(this.color, this.bounds) : super(repaint: color);

  final Animation<Color?> color;
  final Rect Function(Size)? bounds;
  final _paint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final value = color.value;
    if (value == null || value.a == 0) return;
    canvas.drawRect(
      bounds?.call(size) ?? Offset.zero & size,
      _paint..color = value,
    );
  }

  @override
  bool shouldRepaint(_BarrierTint oldDelegate) =>
      color != oldDelegate.color || bounds != oldDelegate.bounds;
}

class _PlayerUnderlayState extends State<PlayerUnderlay> {
  final _picture = TransitionSnapshotController();
  final _painter = NativeSnapshotPainter();

  @override
  void initState() {
    super.initState();
    NowPlayingRoute.moving.addListener(_follow);
    NowPlayingRoute.coverLanding.addListener(_retake);
    NowPlayingRoute.landingDip.addListener(_dip);
    PlayerUnderlay._overlayMotions.addListener(_follow);
    _follow();
  }

  @override
  void didUpdateWidget(PlayerUnderlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.enabled != oldWidget.enabled ||
        widget.picturesPlayer != oldWidget.picturesPlayer) {
      _follow();
    }
  }

  @override
  void dispose() {
    NowPlayingRoute.moving.removeListener(_follow);
    NowPlayingRoute.coverLanding.removeListener(_retake);
    NowPlayingRoute.landingDip.removeListener(_dip);
    PlayerUnderlay._overlayMotions.removeListener(_follow);
    _picture.dispose();
    _painter.dispose();
    super.dispose();
  }

  void _follow() {
    final player = NowPlayingRoute.moving.value;
    // The receding Material page draws its picture slightly smaller.
    _painter.filterQuality = widget.enabled
        ? FilterQuality.none
        : FilterQuality.low;
    _picture.active = widget.enabled
        ? player || PlayerUnderlay.overlayMoving
        : widget.picturesPlayer && player;
  }

  // The mini player hides or shows its cover under the picture.
  void _retake() => _picture.clear();

  // A landing player moves the mini player, which a picture would hold still.
  void _dip() {
    if (NowPlayingRoute.landingDip.value != 0) _picture.release();
  }

  // A closing player lets touches through to this page. A scrolled list
  // under a still picture would look stuck until the player is gone.
  void _touch(PointerDownEvent event) {
    _picture.release();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _picture,
    builder: (context, child) => _Recede(
      fill: Theme.of(context).colorScheme.surface,
      // Keep the list at its native size on smaller budgets. The player
      // itself still follows the finger, including its landing in the bar.
      followsPlayer: MaterialMotionScope.allows(
        context,
        MaterialMotionTier.high,
        MotionArea.player,
      ),
      // A picture scales as it is, without a layer of its own.
      motionFilterQuality: _picture.allowSnapshotting
          ? null
          : widget.motionFilterQuality,
      child: child!,
    ),
    child: Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _touch,
      child: SnapshotWidget(
        controller: _picture,
        painter: _painter,
        mode: SnapshotMode.permissive,
        autoresize: true,
        child: _UnderlayScope(child: widget.child),
      ),
    ),
  );
}

/// A page that recedes, as the shell does under the phone player, when a
/// refreshed phone sheet opens over the route it is in ([SheetRecede]).
/// [fill] paints what the shrinking page uncovers; without one the page
/// recedes over what is already below it.
class PageRecede extends StatelessWidget {
  const PageRecede({super.key, this.fill, required this.child});

  final Color? fill;
  final Widget child;

  @override
  Widget build(BuildContext context) => _Recede(fill: fill, child: child);
}

/// Which page recedes under a refreshed phone sheet, and how far. A sheet
/// route picks the page with [find] and moves it with [drive] as it moves.
abstract final class SheetRecede {
  static final _pages = <Element, _RenderRecede>{};
  static final _drives = <Object, (_RenderRecede, double, bool)>{};

  /// The outermost receding page drawn by [route], or null.
  static Object? find(ModalRoute<dynamic> route) {
    final root = route.subtreeContext;
    if (root == null) return null;
    _RenderRecede? found;
    var depth = 0;
    for (final MapEntry(key: element, value: page) in _pages.entries) {
      if (!element.mounted || (found != null && element.depth >= depth)) {
        continue;
      }
      var inside = false;
      element.visitAncestorElements((ancestor) {
        inside = identical(ancestor, root);
        return !inside;
      });
      if (inside) {
        found = page;
        depth = element.depth;
      }
    }
    return found;
  }

  /// Recedes [page] by [depth] of its size for [sheet]; a page under two
  /// sheets takes the deeper. A depth of 0 lets the sheet go.
  static void drive(
    Object sheet,
    Object? page,
    double depth, {
    bool moving = false,
  }) {
    final before = _drives[sheet]?.$1;
    if (page is _RenderRecede && depth > 0) {
      _drives[sheet] = (page, depth, moving);
    } else {
      _drives.remove(sheet);
    }
    if (before != null && !identical(before, page)) _settle(before);
    if (page is _RenderRecede) _settle(page);
  }

  static void _settle(_RenderRecede page) {
    if (!_pages.containsValue(page)) return;
    var depth = 0.0;
    var moving = false;
    for (final (target, value, active) in _drives.values) {
      if (identical(target, page) && value > depth) {
        depth = value;
        moving = active;
      }
    }
    page.followSheet(depth, moving);
  }
}

/// The page shrinking about its centre as a phone player grows or a sheet
/// opens over it, on its own colour. Only painted: nothing builds again.
class _Recede extends SingleChildRenderObjectWidget {
  const _Recede({
    required this.fill,
    this.followsPlayer = false,
    this.motionFilterQuality,
    super.child,
  });

  final Color? fill;
  final FilterQuality? motionFilterQuality;

  /// Only the shell follows the phone player.
  final bool followsPlayer;

  @override
  RenderObject createRenderObject(BuildContext context) {
    final page = _RenderRecede(fill, followsPlayer: followsPlayer)
      ..motionFilterQuality = motionFilterQuality;
    SheetRecede._pages[context as Element] = page;
    return page;
  }

  @override
  void updateRenderObject(BuildContext context, _RenderRecede renderObject) {
    renderObject
      ..fill = fill
      ..followsPlayer = followsPlayer
      ..motionFilterQuality = motionFilterQuality;
  }
}

class _RenderRecede extends RenderTransform {
  _RenderRecede(this._fill, {required bool followsPlayer})
    : _followsPlayer = followsPlayer,
      super(transform: Matrix4.identity(), alignment: Alignment.center);

  /// How much smaller the page is under a fully open player.
  static const _depth = 0.06;

  bool _followsPlayer;
  set followsPlayer(bool value) {
    if (_followsPlayer == value) return;
    _followsPlayer = value;
    if (!attached) return;
    if (value) {
      NowPlayingRoute.growth.addListener(_follow);
    } else {
      NowPlayingRoute.growth.removeListener(_follow);
    }
    _follow();
  }

  FilterQuality? _motionFilterQuality;
  set motionFilterQuality(FilterQuality? value) {
    if (_motionFilterQuality == value) return;
    _motionFilterQuality = value;
    if (attached) _follow();
  }

  Color? _fill;
  set fill(Color? value) {
    if (_fill == value) return;
    _fill = value;
    if (_receded) markNeedsPaint();
  }

  /// How much smaller a sheet over this page makes it.
  double _sheetDepth = 0;
  bool _sheetMoving = false;
  void followSheet(double depth, bool moving) {
    if (_sheetDepth == depth && _sheetMoving == moving) return;
    _sheetDepth = depth;
    _sheetMoving = moving;
    _follow();
  }

  bool get _receded =>
      _sheetDepth > 0 || (_followsPlayer && NowPlayingRoute.growth.value > 0);

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    if (_followsPlayer) NowPlayingRoute.growth.addListener(_follow);
    _follow();
  }

  @override
  void detach() {
    if (_followsPlayer) NowPlayingRoute.growth.removeListener(_follow);
    super.detach();
  }

  @override
  void dispose() {
    SheetRecede._pages.removeWhere((_, page) => identical(page, this));
    super.dispose();
  }

  void _follow() {
    final player = _followsPlayer ? NowPlayingRoute.growth.value : 0.0;
    final scale = 1 - _depth * player - _sheetDepth;
    // Avoid rasterizing the Library's glyphs at a new size every frame.
    // A settled sheet still holds the page back but needs no extra layer.
    filterQuality = player > 0 || _sheetMoving ? _motionFilterQuality : null;
    transform = Matrix4.diagonal3Values(scale, scale, 1);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final fill = _fill;
    if (fill != null && _receded) {
      context.canvas.drawRect(offset & size, Paint()..color = fill);
    }
    super.paint(context, offset);
  }
}

/// Marks what an underlay draws, and so what its picture would freeze.
class _UnderlayScope extends InheritedWidget {
  const _UnderlayScope({required super.child});

  @override
  bool updateShouldNotify(_UnderlayScope oldWidget) => false;
}
