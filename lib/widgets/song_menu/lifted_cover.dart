import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/mini_player_handoff.dart';
import 'package:mornye/widgets/soft_cover.dart' show RenderSoftClip;

/// The cover of the row a menu was opened on, lifted off it: the row leaves
/// its place empty while the menu shows the same picture.
class LiftedCover {
  LiftedCover._(this._source, this._box, this.image, this._corner);

  final RenderImage _source;
  final RenderBox _box;

  /// The picture as the row drew it, on hand at once.
  final ui.Image image;
  final double _corner;
  Animation<double>? _opacity;
  bool _away = false;

  /// Smaller pictures in a row are badges and icons.
  static const _smallest = 28.0;

  /// A cover of a row or a tile; a larger one belongs to a page.
  static const _largest = 240.0;

  /// The cover nearest to [context], which is the row itself or a button in
  /// it. Null when the row shows none.
  static LiftedCover? near(BuildContext context, {double largest = _largest}) {
    if (!context.mounted) return null;
    final tallest = MediaQuery.sizeOf(context).height / 2;
    LiftedCover? found;

    void look(Element element, RenderBox? clip, double corner, Element? skip) {
      if (found != null || identical(element, skip)) return;
      if (element.widget case Offstage(offstage: true)) return;
      final object = element is RenderObjectElement
          ? element.renderObject
          : null;
      if (object is RenderClipRRect && object.hasSize) {
        clip = object;
        corner = object.borderRadius.resolve(object.textDirection).topLeft.x;
      } else if (object is RenderClipOval && object.hasSize) {
        clip = object;
        corner = object.size.shortestSide / 2;
      } else if (object is RenderSoftClip && object.hasSize) {
        clip = object;
        corner = object.corner;
      } else if (object is RenderImage && object.hasSize) {
        final box = clip ?? object;
        final size = box.size;
        final picture = object.image;
        if (picture != null &&
            size.shortestSide >= _smallest &&
            size.longestSide <= largest &&
            size.longestSide < size.shortestSide * 1.15) {
          found = LiftedCover._(object, box, picture.clone(), corner);
          return;
        }
      }
      element.visitChildren((child) => look(child, clip, corner, skip));
    }

    final here = context as Element;
    if (_isRow(here, tallest)) look(here, null, 0, null);
    if (found != null) return found;
    var below = here;
    here.visitAncestorElements((ancestor) {
      if (!_isRow(ancestor, tallest)) return false;
      look(ancestor, null, 0, below);
      below = ancestor;
      return found == null;
    });
    return found;
  }

  /// A list or a page holds other rows, whose covers are not this one's.
  static bool _isRow(Element element, double tallest) {
    if (element.widget is Scaffold || element.widget is Scrollable) {
      return false;
    }
    final object = element.renderObject;
    return object is RenderBox &&
        object.hasSize &&
        object.size.height <= tallest;
  }

  /// Where the row draws it on the screen, null once the row is gone.
  Rect? get rect {
    if (!_box.attached || !_box.hasSize) return null;
    return MatrixUtils.transformRect(
      _box.getTransformTo(null),
      Offset.zero & _box.size,
    );
  }

  /// Its corner as a share of its width.
  double get corner =>
      _box.hasSize && _box.size.width > 0 ? _corner / _box.size.width : 0;

  void takeAway() {
    if (_away || !_source.attached) return;
    _away = true;
    _opacity = _source.opacity;
    // A change of the animation itself does not repaint the picture.
    _source
      ..opacity = kAlwaysDismissedAnimation
      ..markNeedsPaint();
  }

  void putBack() {
    if (!_away) return;
    _away = false;
    if (!_source.attached) return;
    _source
      ..opacity = _opacity
      ..markNeedsPaint();
  }

  void dispose() {
    putBack();
    image.dispose();
  }
}

/// Shows [child] in its place in the menu's header and, while [flight] is
/// under way, between there and where [from] is on the screen, so a cover
/// leaves its row for the header and goes back to it. It flies over the
/// sheet, whose edge would cut it.
class CoverFlight extends StatefulWidget {
  const CoverFlight({
    super.key,
    required this.flight,
    required this.from,
    required this.to,
    required this.fromCorner,
    required this.corner,
    required this.size,
    required this.child,
  });

  final Animation<double> flight;

  /// Both ends on the screen; without a [from] it stays in its place.
  final Rect? Function() from;
  final Rect? Function() to;

  /// The corners at both ends, as shares of the width.
  final double fromCorner;
  final double corner;

  /// The size [child] is laid out in while it flies.
  final double size;
  final Widget child;

  @override
  State<CoverFlight> createState() => _CoverFlightState();
}

class _CoverFlightState extends State<CoverFlight> {
  final _above = OverlayPortalController()..show();

  bool get _flies => widget.flight.value != 1 && widget.from() != null;

  @override
  Widget build(BuildContext context) => OverlayPortal(
    controller: _above,
    overlayChildBuilder: (context) => IgnorePointer(
      child: ExcludeSemantics(
        child: _FlyingCover(
          flight: widget.flight,
          from: widget.from,
          to: widget.to,
          fromCorner: widget.fromCorner,
          corner: widget.corner,
          extent: widget.size,
          child: widget.child,
        ),
      ),
    ),
    child: AnimatedBuilder(
      animation: widget.flight,
      builder: (_, child) =>
          Visibility.maintain(visible: !_flies, child: child!),
      child: LayoutBuilder(
        builder: (_, constraints) => ClipRRect(
          borderRadius: BorderRadius.circular(
            widget.corner * constraints.maxWidth,
          ),
          child: widget.child,
        ),
      ),
    ),
  );
}

class _FlyingCover extends SingleChildRenderObjectWidget {
  const _FlyingCover({
    required this.flight,
    required this.from,
    required this.to,
    required this.fromCorner,
    required this.corner,
    required this.extent,
    required Widget super.child,
  });

  final Animation<double> flight;
  final Rect? Function() from;
  final Rect? Function() to;
  final double fromCorner;
  final double corner;
  final double extent;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderFlyingCover(flight, extent)
        ..from = from
        ..to = to
        ..fromCorner = fromCorner
        ..corner = corner;

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderFlyingCover)
      ..from = from
      ..to = to
      ..fromCorner = fromCorner
      ..corner = corner;
  }
}

/// Fills the screen and draws its child where the flight is.
class _RenderFlyingCover extends RenderProxyBox {
  _RenderFlyingCover(this.flight, this.extent);

  final Animation<double> flight;
  final double extent;
  late Rect? Function() from;
  late Rect? Function() to;
  late double fromCorner;
  late double corner;

  final _clip = LayerHandle<ClipRRectLayer>();
  final _move = LayerHandle<TransformLayer>();

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    flight.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    flight.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    _clip.layer = null;
    _move.layer = null;
    super.dispose();
  }

  @override
  void performLayout() {
    size = constraints.biggest;
    child!.layout(BoxConstraints.tight(Size.square(extent)));
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) => false;

  @override
  void paint(PaintingContext context, Offset offset) {
    final t = flight.value;
    final (start, home) = t == 1 ? (null, null) : (from(), to());
    if (start == null || home == null) {
      _move.layer = null;
      _clip.layer = null;
      return;
    }
    final at = Rect.lerp(start, home, t)!;
    final place = globalToLocal(at.topLeft);
    final scale = math.max(0.01, at.width / extent);
    final round = ui.lerpDouble(fromCorner, corner, t.clamp(0.0, 1.0))!;
    final box = Offset.zero & Size.square(extent);
    _move.layer = context.pushTransform(
      needsCompositing,
      offset,
      Matrix4.translationValues(place.dx, place.dy, 0)
        ..scaleByDouble(scale, scale, 1, 1),
      (context, offset) => _clip.layer = context.pushClipRRect(
        needsCompositing,
        offset,
        box,
        RRect.fromRectAndRadius(
          box,
          Radius.circular(math.max(0, round * extent)),
        ),
        super.paint,
        oldLayer: _clip.layer,
      ),
      oldLayer: _move.layer,
    );
  }
}

/// Carries a cover from [from] on the screen into the mini player, over
/// everything, once songs were put in the queue. False where there is no
/// mini player to go to.
bool hopToMiniPlayer(
  OverlayState overlay, {
  required ui.Image image,
  required Rect from,
  required double corner,
}) {
  final slot = MiniPlayerHandoff.slotOnScreen();
  if (slot == null) return false;
  late final OverlayEntry entry;
  // The hop outlives the menu, which lets its own picture go.
  final picture = image.clone();
  entry = OverlayEntry(
    builder: (_) => _CoverHop(
      image: picture,
      from: from,
      corner: corner,
      landing: slot,
      onLanded: () => entry
        ..remove()
        ..dispose(),
    ),
  );
  overlay.insert(entry);
  return true;
}

class _CoverHop extends StatefulWidget {
  const _CoverHop({
    required this.image,
    required this.from,
    required this.corner,
    required this.landing,
    required this.onLanded,
  });

  final ui.Image image;
  final Rect from;
  final double corner;
  final ({Rect rect, double radius}) landing;
  final VoidCallback onLanded;

  @override
  State<_CoverHop> createState() => _CoverHopState();
}

class _CoverHopState extends State<_CoverHop>
    with SingleTickerProviderStateMixin {
  /// How high the cover arches over the straight way down.
  static const _arch = 44.0;

  late final _fly = AnimationController(
    vsync: this,
    duration: MotionPace.duration(const Duration(milliseconds: 520)),
  );

  @override
  void initState() {
    super.initState();
    _fly
      ..addStatusListener((status) {
        if (!status.isCompleted) return;
        SchedulerBinding.instance.addPostFrameCallback(
          (_) => widget.onLanded(),
        );
      })
      ..forward();
  }

  @override
  void dispose() {
    _fly.dispose();
    widget.image.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _fly,
        child: RawImage(image: widget.image, fit: BoxFit.cover),
        builder: (context, child) {
          final t = Curves.easeInOutCubicEmphasized.transform(_fly.value);
          final rect = Rect.lerp(
            widget.from,
            widget.landing.rect,
            t,
          )!.translate(0, -_arch * math.sin(math.pi * t));
          return Stack(
            children: [
              Positioned.fromRect(
                rect: rect,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(
                    ui.lerpDouble(
                      widget.corner * widget.from.width,
                      widget.landing.radius,
                      t,
                    )!,
                  ),
                  child: child,
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}
