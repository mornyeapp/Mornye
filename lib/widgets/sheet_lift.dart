import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';

/// The route of a sheet that can rise off the foot of the screen and become
/// the card of a short question.
abstract interface class SheetLiftRoute {
  SheetLift get lift;
}

/// The card a sheet becomes.
class LiftedCard {
  const LiftedCard({
    required this.sheet,
    required this.color,
    required this.child,
    this.picture,
    this.pictureBox,
  });

  /// The sheet's box, which the card rises from and sinks back into.
  final RenderBox? Function() sheet;

  /// The colour of the dialog in [child], which comes out under the sheet's
  /// own as that fades.
  final Color color;

  /// The question as the dialog it is elsewhere, laid out in the whole page.
  /// Where it leaves room for [picture] it has a box with [SheetLift.slot].
  final Widget child;

  /// The sheet's cover, drawn once more on its way from [pictureBox] into
  /// the card, [SheetLift.pictureExtent] wide.
  final Widget? picture;
  final RenderBox? Function()? pictureBox;
}

/// Raises a sheet into the card of a question and lowers it again. The sheet
/// stays as it is underneath: only its surface moves.
class SheetLift extends ChangeNotifier {
  SheetLift(this._vsync);

  final TickerProvider _vsync;

  static const pictureExtent = 84.0;
  static const slotExtent = 64.0;

  /// A second tap on the row that asked must not answer.
  static const _guard = Duration(milliseconds: 250);

  final slot = GlobalKey();

  late final _clock = AnimationController.unbounded(
    vsync: SteadyStartTicks(_vsync, smoothGaps: true),
    value: 0,
  )..addListener(() => _render?.markNeedsPaint());
  bool _used = false;

  LiftedCard? _card;
  bool _up = false;

  /// False where the system asks for less motion: the card fades in then.
  bool _moves = true;
  _RenderLift? _render;

  /// Whether the question is on show, also while its card still rises.
  bool get up => _up;

  /// Whether the sheet is not all the way in its own place.
  bool get away => _card != null;

  /// Whether the card is there and nothing of the sheet shows any more.
  bool get covers => _up && !_clock.isAnimating && _clock.value == 1;

  /// Where the card shows the picture on the screen.
  Rect? get picture => _up ? _render?.pictureOnScreen : null;

  void raise(
    LiftedCard card, {
    required AppMotionSpec motion,
    required bool moves,
  }) {
    _used = true;
    _card = card;
    _up = true;
    _moves = moves;
    notifyListeners();
    _run(1, motion);
  }

  void lower({required AppMotionSpec motion, required bool moves}) {
    if (!_up) return;
    _up = false;
    _moves = moves;
    notifyListeners();
    _run(0, motion);
  }

  void _run(double to, AppMotionSpec motion) {
    if (motion.duration == Duration.zero) {
      _clock.value = to;
      return _arrived(to);
    }
    // A run that another one takes over never completes.
    _clock
        .animateTo(to, duration: motion.duration, curve: motion.curve)
        .whenComplete(() => _arrived(to));
  }

  void _arrived(double at) {
    if (_disposed || _up != (at == 1)) return;
    if (!_up) _card = null;
    notifyListeners();
  }

  void _checkMotion(BuildContext context) {
    if (_card == null || !_clock.isAnimating) return;
    if (!MediaQuery.disableAnimationsOf(context) &&
        !(_moves && MediaQuery.reduceMotionOf(context))) {
      return;
    }
    // Leave a reduced-motion fade alone. A spatial run that started before
    // the setting changed settles now, then releases the page after build.
    final to = _up ? 1.0 : 0.0;
    _clock.value = to;
    WidgetsBinding.instance.addPostFrameCallback((_) => _arrived(to));
  }

  bool get _takesTaps {
    if (!_clock.isAnimating) return true;
    return _up
        ? (_clock.lastElapsedDuration ?? Duration.zero) >= _guard
        : _clock.value < 0.1;
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    if (_used) _clock.dispose();
    super.dispose();
  }
}

/// Draws the page of a sheet's route, [child], and the card its sheet
/// becomes. [route] is the route's own animation.
class SheetLiftView extends StatelessWidget {
  const SheetLiftView({
    super.key,
    required this.lift,
    required this.route,
    required this.child,
  });

  final SheetLift lift;
  final Animation<double> route;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: lift,
    child: child,
    builder: (context, child) {
      lift._checkMotion(context);
      final card = lift._card;
      return _LiftLayers(
        lift: lift,
        route: route,
        radius: context.tokens.radiusSheet,
        sheet: RepaintBoundary(
          child: ExcludeFocus(excluding: lift.up, child: child!),
        ),
        picture: card?.picture == null
            ? null
            : RepaintBoundary(
                child: ExcludeSemantics(
                  child: IgnorePointer(child: card!.picture),
                ),
              ),
        card: card == null
            ? null
            : RepaintBoundary(
                child: SafeArea(
                  child: DisplayFeatureSubScreen(
                    child: FocusScope(autofocus: true, child: card.child),
                  ),
                ),
              ),
      );
    },
  );
}

enum _Layer { sheet, card, picture }

class _LiftLayers
    extends SlottedMultiChildRenderObjectWidget<_Layer, RenderBox> {
  const _LiftLayers({
    required this.lift,
    required this.route,
    required this.radius,
    required this.sheet,
    required this.card,
    required this.picture,
  });

  final SheetLift lift;
  final Animation<double> route;
  final double radius;
  final Widget sheet;
  final Widget? card;
  final Widget? picture;

  @override
  Iterable<_Layer> get slots => _Layer.values;

  @override
  Widget? childForSlot(_Layer slot) => switch (slot) {
    _Layer.sheet => sheet,
    _Layer.card => card,
    _Layer.picture => picture,
  };

  @override
  _RenderLift createRenderObject(BuildContext context) =>
      _RenderLift(lift, route, radius);

  @override
  void updateRenderObject(BuildContext context, _RenderLift renderObject) {
    renderObject
      ..radius = radius
      ..changed();
  }
}

class _RenderLift extends RenderBox
    with SlottedContainerRenderObjectMixin<_Layer, RenderBox> {
  _RenderLift(this.lift, this.route, this.radius);

  final SheetLift lift;
  final Animation<double> route;
  double radius;

  /// How far each layer was last drawn from where it is laid out.
  Offset _sheetMoved = Offset.zero;
  Offset _cardMoved = Offset.zero;
  Matrix4 _picturePlace = Matrix4.identity();

  final _leaving = LayerHandle<OpacityLayer>();
  final _clip = LayerHandle<ClipRRectLayer>();
  final _sheetFade = LayerHandle<OpacityLayer>();
  final _cardFade = LayerHandle<OpacityLayer>();
  final _pictureFade = LayerHandle<OpacityLayer>();
  final _pictureMove = LayerHandle<TransformLayer>();

  RenderBox get _sheet => childForSlot(_Layer.sheet)!;
  RenderBox? get _card => childForSlot(_Layer.card);
  RenderBox? get _picture => childForSlot(_Layer.picture);

  /// The question came, went or arrived.
  void changed() {
    markNeedsCompositingBitsUpdate();
    markNeedsSemanticsUpdate();
    markNeedsPaint();
  }

  void _routeMoved() {
    if (lift.away) markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    lift._render = this;
    route.addListener(_routeMoved);
  }

  @override
  void detach() {
    route.removeListener(_routeMoved);
    if (identical(lift._render, this)) lift._render = null;
    super.detach();
  }

  @override
  void dispose() {
    _forgetLayers();
    super.dispose();
  }

  void _forgetLayers() {
    _leaving.layer = null;
    _clip.layer = null;
    _sheetFade.layer = null;
    _cardFade.layer = null;
    _pictureFade.layer = null;
    _pictureMove.layer = null;
  }

  @override
  bool get alwaysNeedsCompositing => lift.away;

  @override
  void performLayout() {
    size = constraints.biggest;
    final page = BoxConstraints.tight(size);
    _sheet.layout(page);
    _card?.layout(page);
    _picture?.layout(
      const BoxConstraints.tightFor(
        width: SheetLift.pictureExtent,
        height: SheetLift.pictureExtent,
      ),
    );
  }

  /// Where [box] lies in the layer [within], which holds it.
  static Rect? _place(RenderBox? box, RenderBox within) =>
      box == null || !box.attached || !box.hasSize
      ? null
      : MatrixUtils.transformRect(
          box.getTransformTo(within),
          Offset.zero & box.size,
        );

  /// The dialog's own surface: the first one drawn in its layer.
  static RenderBox? _surfaceOf(RenderObject object) {
    if (object is RenderPhysicalShape) return object;
    if (object is RenderPhysicalModel) return object;
    RenderBox? found;
    object.visitChildren((child) => found ??= _surfaceOf(child));
    return found;
  }

  Rect? get _slot {
    final card = _card;
    final slot = lift.slot.currentContext?.findRenderObject();
    return card == null || slot is! RenderBox ? null : _place(slot, card);
  }

  Rect? get pictureOnScreen {
    final slot = _slot;
    if (!attached || _picture == null || slot == null) return null;
    return MatrixUtils.transformRect(getTransformTo(null), slot);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_card == null) {
      _sheetMoved = _cardMoved = Offset.zero;
      _forgetLayers();
      return context.paintChild(_sheet, offset);
    }
    // As the route leaves, the card goes as a dialog does.
    final shown = route.value.clamp(0.0, 1.0);
    if (shown == 1) {
      _leaving.layer = null;
      _paintLift(context, offset);
    } else {
      _leaving.layer = context.pushOpacity(
        offset,
        (shown * 255).round(),
        _paintLift,
        oldLayer: _leaving.layer,
      );
    }
  }

  void _paintLift(PaintingContext context, Offset offset) {
    final card = _card!;
    final t = math.max(0.0, lift._clock.value);
    final question = lift._card!;
    final to = _place(_surfaceOf(card), card) ?? Offset.zero & size;
    final from = _place(question.sheet(), _sheet) ?? to;

    if (lift.covers || !lift._moves) {
      _clip.layer = null;
      _sheetMoved = _cardMoved = Offset.zero;
      // One after the other, or both would be read through each other.
      final shown = ((t - 0.4) / 0.6).clamp(0.0, 1.0);
      _fade(context, offset, _sheet, 1 - t / 0.4, _sheetFade);
      _fade(context, offset, card, shown, _cardFade);
      _paintPicture(context, offset, from: null, t: 1, opacity: shown);
      return;
    }

    final rect = Rect.lerp(from, to, t)!;
    // The sheet's lines are gone before the question's are there.
    final sheetShown = 1 - t / 0.25;
    final cardShown = ((t - 0.15) / 0.35).clamp(0.0, 1.0);
    final top = Radius.circular(radius);
    final foot = Radius.circular(radius * (t / 0.4).clamp(0.0, 1.0));
    final shape = RRect.fromRectAndCorners(
      rect,
      topLeft: top,
      topRight: top,
      bottomLeft: foot,
      bottomRight: foot,
    );
    _sheetMoved = Offset(0, rect.top - from.top);
    _cardMoved = Offset(0, rect.top - to.top);
    _clip.layer = context.pushClipRRect(
      needsCompositing,
      offset,
      Offset.zero & size,
      shape,
      (context, offset) {
        context.canvas.drawRect(
          rect.shift(offset),
          Paint()..color = question.color,
        );
        _fade(context, offset + _sheetMoved, _sheet, sheetShown, _sheetFade);
        _fade(context, offset + _cardMoved, card, cardShown, _cardFade);
        _paintPicture(
          context,
          offset,
          from: question.pictureBox == null
              ? null
              : _place(question.pictureBox!(), _sheet)?.shift(_sheetMoved),
          t: t,
          // Over the sheet's own at once, and gone as that one is back.
          opacity: (t / 0.1).clamp(0.0, 1.0),
        );
      },
      oldLayer: _clip.layer,
    );
  }

  void _fade(
    PaintingContext context,
    Offset offset,
    RenderBox child,
    double opacity,
    LayerHandle<OpacityLayer> layer,
  ) {
    final alpha = (opacity.clamp(0.0, 1.0) * 255).round();
    if (alpha == 0 || alpha == 255) layer.layer = null;
    if (alpha == 0) return;
    if (alpha == 255) return context.paintChild(child, offset);
    layer.layer = context.pushOpacity(
      offset,
      alpha,
      (context, offset) => context.paintChild(child, offset),
      oldLayer: layer.layer,
    );
  }

  void _paintPicture(
    PaintingContext context,
    Offset offset, {
    required Rect? from,
    required double t,
    required double opacity,
  }) {
    final picture = _picture;
    final slot = _slot?.shift(_cardMoved);
    if (picture == null || slot == null) return;
    final rect = Rect.lerp(from ?? slot, slot, t)!;
    final scale = rect.width / SheetLift.pictureExtent;
    _picturePlace = Matrix4.translationValues(rect.left, rect.top, 0)
      ..scaleByDouble(scale, scale, 1, 1);
    void draw(PaintingContext context, Offset offset) =>
        _pictureMove.layer = context.pushTransform(
          needsCompositing,
          offset,
          _picturePlace,
          (context, offset) => context.paintChild(picture, offset),
          oldLayer: _pictureMove.layer,
        );
    final alpha = (opacity.clamp(0.0, 1.0) * 255).round();
    if (alpha == 255) {
      _pictureFade.layer = null;
      return draw(context, offset);
    }
    _pictureFade.layer = context.pushOpacity(
      offset,
      alpha,
      draw,
      oldLayer: _pictureFade.layer,
    );
  }

  @override
  bool paintsChild(RenderBox child) =>
      !identical(child, _sheet) || !lift.covers;

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    if (identical(child, _picture)) return transform.multiply(_picturePlace);
    final moved = identical(child, _card) ? _cardMoved : _sheetMoved;
    transform.translateByDouble(moved.dx, moved.dy, 0, 1);
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) =>
      visitor(lift.up ? _card ?? _sheet : _sheet);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    if (lift.away && !lift._takesTaps) return false;
    final card = lift.up ? _card : null;
    return result.addWithPaintOffset(
      offset: card == null ? _sheetMoved : _cardMoved,
      position: position,
      hitTest: (result, position) =>
          (card ?? _sheet).hitTest(result, position: position),
    );
  }

  // While it moves, a tap reaches neither the card nor what is beside it.
  @override
  bool hitTestSelf(Offset position) => lift.away && !lift._takesTaps;
}
