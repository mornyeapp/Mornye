import 'package:flutter/rendering.dart' show PipelineOwner, RenderTransform;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/routes/now_playing_route.dart';
import 'package:mornye/widgets/transition_snapshot.dart';

/// The page under the full player and animated modal overlays. While a route
/// moves over it, the page is drawn as one picture, so its glass and lists are
/// not painted again on every frame of the move. A touch on the page or an
/// active video banner ends the picture early so live content stays live.
class PlayerUnderlay extends StatefulWidget {
  const PlayerUnderlay({super.key, this.enabled = true, required this.child});

  /// False always paints the page live.
  final bool enabled;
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
  Widget buildModalBarrier() {
    final barrier = super.buildModalBarrier();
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
        painter: _BarrierTint(barrier.color, barrierTintBounds(context)),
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
    if (widget.enabled != oldWidget.enabled) _follow();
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
    final moving = NowPlayingRoute.moving.value || PlayerUnderlay.overlayMoving;
    _picture.active = widget.enabled && moving;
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
  Widget build(BuildContext context) => _Recede(
    fill: Theme.of(context).colorScheme.surface,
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

/// The page shrinking about its centre as a phone player grows over it,
/// on its own colour. Only painted: nothing under it builds again.
class _Recede extends SingleChildRenderObjectWidget {
  const _Recede({required this.fill, super.child});

  final Color fill;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderRecede(fill);

  @override
  void updateRenderObject(BuildContext context, _RenderRecede renderObject) {
    renderObject.fill = fill;
  }
}

class _RenderRecede extends RenderTransform {
  _RenderRecede(this._fill)
    : super(transform: Matrix4.identity(), alignment: Alignment.center);

  /// How much smaller the page is under a fully open player.
  static const _depth = 0.06;

  Color _fill;
  set fill(Color value) {
    if (_fill == value) return;
    _fill = value;
    if (NowPlayingRoute.growth.value > 0) markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    NowPlayingRoute.growth.addListener(_follow);
    _follow();
  }

  @override
  void detach() {
    NowPlayingRoute.growth.removeListener(_follow);
    super.detach();
  }

  void _follow() {
    final scale = 1 - _depth * NowPlayingRoute.growth.value;
    transform = Matrix4.diagonal3Values(scale, scale, 1);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (NowPlayingRoute.growth.value > 0) {
      context.canvas.drawRect(offset & size, Paint()..color = _fill);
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
