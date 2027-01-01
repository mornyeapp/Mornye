import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/mini_player_handoff.dart';
import 'package:mornye/widgets/soft_cover.dart' show RenderSoftClip;

/// Where a cover is on the screen, and its corner as a share of its width.
typedef CoverPlace = ({Rect rect, double corner});

/// The cover of the row a menu was opened on, lifted off it: the row leaves
/// its place empty while the menu shows the same picture.
class LiftedCover {
  LiftedCover._(this._source, this._box, this.image, this._corner);

  final RenderImage _source;
  final RenderBox _box;

  /// The picture as the row drew it, on hand at once.
  final ui.Image image;
  final double _corner;
  bool _away = false;

  /// A menu closes while the sheet it opened comes up, and both may have
  /// lifted the same picture. The last one to put it back shows it again.
  static final _holds = Expando<_Hold>();

  /// See [opening].
  static ({BuildContext row, CoverPlace? at, VoidCallback? letGo})? _opens;
  CoverPlace? _at;
  VoidCallback? _letGo;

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
            (!largest.isFinite ||
                size.longestSide < size.shortestSide * 1.15)) {
          found = LiftedCover._(object, box, picture.clone(), corner);
          return;
        }
      }
      element.visitChildren((child) => look(child, clip, corner, skip));
    }

    final here = context as Element;
    if (_isRow(here, tallest)) look(here, null, 0, null);
    if (found != null || !largest.isFinite) return found;
    var below = here;
    here.visitAncestorElements((ancestor) {
      if (!_isRow(ancestor, tallest)) return false;
      look(ancestor, null, 0, below);
      below = ancestor;
      return found == null;
    });
    return found;
  }

  /// Runs [open] for the row [row] is in, so that a sheet it opens finds the
  /// cover with [ofRow] although only the page is at hand there. A menu that
  /// closes passes where it shows the cover, [at], and how it lets go of it.
  static void opening(
    BuildContext row,
    VoidCallback open, {
    CoverPlace? at,
    VoidCallback? letGo,
  }) {
    _opens = (row: row, at: at, letGo: letGo);
    try {
      open();
    } finally {
      _opens = null;
    }
  }

  /// The cover nearest to [context], or that of the row it opens for.
  static LiftedCover? ofRow(BuildContext context) {
    final opens = _opens;
    final cover = near(context) ?? (opens == null ? null : near(opens.row));
    return cover
      ?.._at = opens?.at
      .._letGo = opens?.letGo;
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

  bool get attached => _box.attached && _box.hasSize;

  /// Where the row draws it on the screen, null once the row is gone. Until
  /// it has [landed] it may still be where a menu had it.
  Rect? get rect {
    if (!attached) return null;
    if (_at case final at?) return at.rect;
    return MatrixUtils.transformRect(
      _box.getTransformTo(null),
      Offset.zero & _box.size,
    );
  }

  /// Its corner as a share of its width.
  double get corner =>
      _at?.corner ??
      (_box.hasSize && _box.size.width > 0 ? _corner / _box.size.width : 0);

  void takeAway() {
    if (_away || !_source.attached) return;
    _away = true;
    (_holds[_source] ??= _Hold()).holders.add(this);
    _keepAway();
    _letGo?.call();
    _letGo = null;
  }

  /// Set by the widget that shows the cover meanwhile. Called when the row was
  /// built again, which draws its picture anew.
  VoidCallback? _onRowBuilt;

  void _keepAway() {
    final hold = _holds[_source];
    if (!_away || hold == null || identical(_source.opacity, hold.gone)) return;
    hold.opacity = _source.opacity;
    // A change of the animation itself does not repaint the picture.
    _source
      ..opacity = hold.gone
      ..markNeedsPaint();
  }

  /// From here on it goes home to its row.
  void landed() => _at = null;

  void putBack() {
    if (!_away) return;
    _away = false;
    final hold = _holds[_source];
    hold?.holders.remove(this);
    if (hold == null || hold.holders.isNotEmpty) return;
    _holds[_source] = null;
    if (!_source.attached) return;
    _source
      ..opacity = hold.opacity
      ..markNeedsPaint();
  }

  void dispose() {
    putBack();
    image.dispose();
  }
}

/// How a row draws its picture while none of [holders] has lifted it.
class _Hold {
  Animation<double>? opacity;
  final holders = <LiftedCover>{};
  late final gone = _Gone(() {
    for (final holder in holders) {
      holder._onRowBuilt?.call();
    }
  });
}

/// The opacity of a lifted picture. The picture stops listening to it when
/// its row is built again and gives it an opacity of its own.
class _Gone extends Animation<double> {
  _Gone(this.onReplaced);

  final VoidCallback onReplaced;

  @override
  double get value => 0;

  @override
  AnimationStatus get status => AnimationStatus.dismissed;

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) => onReplaced();

  @override
  void addStatusListener(AnimationStatusListener listener) {}

  @override
  void removeStatusListener(AnimationStatusListener listener) {}
}

/// Lifts the picture of [source] again whenever its row was built, in the
/// same frame: layout comes after every build and before anything is painted.
class _KeepsAway extends SingleChildRenderObjectWidget {
  const _KeepsAway({required this.source, required Widget super.child});

  final LiftedCover source;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderKeepsAway(source);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderKeepsAway).source = source;
}

class _RenderKeepsAway extends RenderProxyBox {
  _RenderKeepsAway(this._source);

  LiftedCover _source;
  set source(LiftedCover value) {
    if (identical(value, _source)) return;
    _source._onRowBuilt = null;
    _source = value;
    if (attached) value._onRowBuilt = _rowBuilt;
  }

  void _rowBuilt() {
    var allowed = true;
    // Debug builds refuse a mark from another box's layout: a frame later.
    assert(() {
      allowed = !(owner?.debugDoingLayout ?? false);
      return true;
    }());
    if (allowed) return markNeedsLayout();
    SchedulerBinding.instance.addPostFrameCallback((_) => _source._keepAway());
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _source._onRowBuilt = _rowBuilt;
  }

  @override
  void detach() {
    _source._onRowBuilt = null;
    super.detach();
  }

  @override
  void performLayout() {
    // With a fixed size it is laid out by itself, in the same frame, also when
    // the row was built while the page was laid out.
    assert(constraints.isTight);
    super.performLayout();
    _source._keepAway();
  }
}

/// Shows [child] in its place in the menu's header and, while [flight] is
/// under way, between there and where [source] is on the screen, so a cover
/// leaves its row for the header and goes back to it. It flies over the
/// sheet, whose edge would cut it.
class CoverFlight extends StatefulWidget {
  const CoverFlight({
    super.key,
    required this.flight,
    required this.source,
    required this.to,
    required this.corner,
    required this.size,
    required this.child,
  });

  final Animation<double> flight;

  /// Both ends on the screen. Without a source the picture stays in place.
  final LiftedCover? source;
  final Rect? Function() to;

  /// The corner at the destination, as a share of its width.
  final double corner;

  /// The size [child] is laid out in while it flies.
  final double size;
  final Widget child;

  @override
  State<CoverFlight> createState() => _CoverFlightState();
}

class _CoverFlightState extends State<CoverFlight> {
  final _above = OverlayPortalController();

  bool get _flies =>
      widget.flight.value != 1 && (widget.source?.attached ?? false);

  @override
  void initState() {
    super.initState();
    if (_flies) _above.show();
    widget.flight.addListener(_sync);
  }

  @override
  void didUpdateWidget(CoverFlight oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.flight != widget.flight) {
      oldWidget.flight.removeListener(_sync);
      widget.flight.addListener(_sync);
    }
    _sync();
  }

  // The render object follows the flight during paint. The header only
  // changes at takeoff and landing, when the second image is needed or freed.
  void _sync() {
    if (_above.isShowing == _flies) return;
    // Reduced motion can change while an ancestor builds.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _sync();
      });
      return;
    }
    _above.toggle();
    setState(() {});
  }

  @override
  void dispose() {
    widget.flight.removeListener(_sync);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final header = LayoutBuilder(
      builder: (_, constraints) => ClipRRect(
        borderRadius: BorderRadius.circular(
          widget.corner * constraints.maxWidth,
        ),
        child: widget.child,
      ),
    );
    final source = widget.source;
    if (source == null) return header;
    return OverlayPortal(
      controller: _above,
      overlayChildBuilder: (context) => IgnorePointer(
        child: ExcludeSemantics(
          child: _FlyingCover(
            flight: widget.flight,
            from: () => source.rect,
            to: widget.to,
            fromCorner: source.corner,
            corner: widget.corner,
            extent: widget.size,
            child: widget.child,
          ),
        ),
      ),
      child: _KeepsAway(
        source: source,
        child: Visibility.maintain(visible: !_flies, child: header),
      ),
    );
  }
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
  bool get isRepaintBoundary => true;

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
        SchedulerBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.onLanded();
        });
      })
      ..forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_fly.isCompleted &&
        (!TickerMode.valuesOf(context).enabled ||
            !MaterialMotionScope.allows(
              context,
              MaterialMotionTier.high,
              MotionArea.pages,
            ))) {
      _fly.value = 1;
    }
  }

  @override
  void dispose() {
    _fly.dispose();
    widget.image.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: CustomPaint(
        key: const ValueKey('song-menu-hop'),
        size: Size.infinite,
        painter: _HopPainter(widget, _fly),
      ),
    ),
  );
}

/// The overlay never changes size. Only the clipped picture within it moves.
class _HopPainter extends CustomPainter {
  _HopPainter(this.hop, this.fly) : super(repaint: fly);

  final _CoverHop hop;
  final Animation<double> fly;

  /// How high the cover arches over the straight way down.
  static const _arch = 44.0;

  @override
  void paint(Canvas canvas, Size size) {
    final t = Curves.easeInOutCubicEmphasized.transform(fly.value);
    final rect = Rect.lerp(
      hop.from,
      hop.landing.rect,
      t,
    )!.translate(0, -_arch * math.sin(math.pi * t));
    final corner = ui.lerpDouble(
      hop.corner * hop.from.width,
      hop.landing.radius,
      t,
    )!;
    canvas
      ..save()
      ..clipRRect(RRect.fromRectAndRadius(rect, Radius.circular(corner)));
    paintImage(canvas: canvas, rect: rect, image: hop.image, fit: BoxFit.cover);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_HopPainter oldDelegate) => hop != oldDelegate.hop;
}
