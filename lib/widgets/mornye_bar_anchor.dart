import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/routes/mornye_zoom_route.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/mornye_pick_motion.dart';

/// Holds a Mornye phone page's glass toolbar button where it rests while the
/// page slides in or out, as the platform's bar does: the page moves under
/// it, and the buttons of the page leaving and of the page arriving
/// cross-fade in place. While items are picked it gives way to Select All
/// and Done.
class MornyeBarAnchor extends StatelessWidget {
  const MornyeBarAnchor({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final route = context.isMornye && !isDesktopPlatform
        ? ModalRoute.of(context)
        : null;
    if (route is! PageRoute) return child;
    final pick = MornyePickState.maybeOf(context);
    return _BarAnchor(
      route: route,
      picking: pick?.motion.shape,
      // Select All and Done stand here then, for a screen reader too.
      child: ExcludeSemantics(excluding: pick?.picking ?? false, child: child),
    );
  }
}

class _BarAnchor extends SingleChildRenderObjectWidget {
  const _BarAnchor({required this.route, required this.picking, super.child});

  final ModalRoute<dynamic> route;

  /// 1 while the picking controls stand in the toolbar.
  final Animation<double>? picking;

  @override
  _RenderBarAnchor createRenderObject(BuildContext context) =>
      _RenderBarAnchor(route, picking);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderBarAnchor renderObject,
  ) => renderObject
    ..picking = picking
    ..route = route;
}

class _RenderBarAnchor extends RenderProxyBox {
  _RenderBarAnchor(this._route, this._picking);

  Animation<double>? _picking;
  set picking(Animation<double>? value) {
    if (identical(value, _picking)) return;
    if (attached) _unlisten();
    _picking = value;
    if (attached) _listen();
    markNeedsPaint();
  }

  ModalRoute<dynamic> _route;
  set route(ModalRoute<dynamic> value) {
    if (identical(value, _route)) return;
    if (attached) _unlisten();
    _route = value;
    if (attached) _listen();
    markNeedsPaint();
  }

  /// The arriving page's buttons grow in over the second half of its push,
  /// and the leaving page's shrink away within the first part.
  static const _arrive = Interval(0.5, 1, curve: Curves.easeOutCubic);
  static const _leave = Interval(0, 0.4, curve: Curves.easeInCubic);

  Listenable? _ticks;

  /// How far the page's own transition has moved it sideways.
  double _shift = 0;

  /// How much of the button shows, as its scale: glass in a faded layer
  /// would read that layer's empty backdrop instead of the page behind.
  double _presence = 1;
  final _layer = LayerHandle<TransformLayer>();

  void _listen() {
    final primary = _route.animation;
    final secondary = _route.secondaryAnimation;
    if (primary == null || secondary == null) return;
    _ticks = Listenable.merge([primary, secondary, _picking])
      ..addListener(markNeedsPaint);
  }

  void _unlisten() {
    _ticks?.removeListener(markNeedsPaint);
    _ticks = null;
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _listen();
  }

  @override
  void detach() {
    _unlisten();
    super.detach();
  }

  @override
  void dispose() {
    _layer.layer = null;
    super.dispose();
  }

  // Repainted alone on every frame of a transition, not with its page.
  @override
  bool get isRepaintBoundary => true;

  /// The page's sideways offset from where it rests, read from what its
  /// route's transition does to it; a page zooming as a picture has none.
  double _pageShift(ModalRoute<dynamic> route) {
    final page = route.subtreeContext?.findRenderObject();
    final overlay = route.navigator?.overlay?.context.findRenderObject();
    if (page is! RenderBox ||
        overlay is! RenderBox ||
        !page.attached ||
        !overlay.attached) {
      return 0;
    }
    final transform = page.getTransformTo(overlay);
    if ((transform.getMaxScaleOnAxis() - 1).abs() > 0.001) return 0;
    return transform.getTranslation().x;
  }

  double _presenceIn(ModalRoute<dynamic> route) {
    final primary = route.animation?.value ?? 1;
    final secondary = route.secondaryAnimation?.value ?? 0;
    // A card's zoom brings its buttons with the page.
    final arriving = route is MornyeZoomPageRoute
        ? 1.0
        : _arrive.transform(primary.clamp(0.0, 1.0));
    return arriving * (1 - _leave.transform(secondary.clamp(0.0, 1.0)));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final child = this.child;
    if (child == null) return;
    _shift = _pageShift(_route);
    _presence =
        _presenceIn(_route) * (1 - (_picking?.value ?? 0).clamp(0.0, 1.0));
    if (_presence <= 0) {
      _layer.layer = null;
      return;
    }
    if (_presence >= 1 && _shift == 0) {
      _layer.layer = null;
      context.paintChild(child, offset);
      return;
    }
    _layer.layer = context.pushTransform(
      needsCompositing,
      offset,
      _transform,
      (context, offset) => context.paintChild(child, offset),
      oldLayer: _layer.layer,
    );
  }

  /// Back to where the button rests, scaled about its middle.
  Matrix4 get _transform {
    final middle = size.center(Offset.zero);
    return Matrix4.translationValues(middle.dx - _shift, middle.dy, 0)
      ..scaleByDouble(_presence, _presence, 1, 1)
      ..translateByDouble(-middle.dx, -middle.dy, 0, 1);
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    // A button on its way in or out takes no touches.
    if (_presence < 1) return false;
    return result.addWithPaintOffset(
      offset: Offset(-_shift, 0),
      position: position,
      hitTest: (result, position) => super.hitTest(result, position: position),
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) =>
      transform.multiply(
        _presence > 0 ? _transform : Matrix4.translationValues(-_shift, 0, 0),
      );
}
