import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;
import 'package:mornye/widgets/transition_tap_guard.dart';

/// Swaps [child] for the next one when [value] changes, as a step along
/// [axis]: the old child moves toward the start and fades while the new one
/// comes in from the end and settles. A [step] of -1 runs the other way, as
/// for the song before; 0 fades the new child in on the same spot as the
/// old one is nearly gone.
///
/// Only visible Material surfaces on mid and up move it. TV, a low
/// budget and reduced motion show the new child at once. Paint only:
/// the box takes the new child's size at once, and the
/// leaving child is left out of hit testing and semantics, so a screen
/// reader hears the new text once.
/// Nothing ticks at rest, where the child paints as it is.
class StepSwap extends StatefulWidget {
  const StepSwap({
    super.key,
    required this.value,
    required this.child,
    this.step = 1,
    this.axis = Axis.vertical,
    this.alignment = AlignmentDirectional.topStart,
    this.distance,
    this.clip = false,
  }) : _pass = null;

  /// A player's change of song or lyric. Each part keeps its own curve
  /// and fades in proportion to its distance from the middle, even in
  /// the Cupertino player.
  const StepSwap.passing({
    super.key,
    required this.value,
    required this.child,
    required this.step,
    required double this.distance,
    required AppMotionSpec motion,
    required double fade,
    required bool moving,
    this.alignment = Alignment.center,
    this.axis = Axis.horizontal,
  }) : assert(fade >= 1),
       clip = false,
       _pass = (motion: motion, fade: fade, moving: moving);

  final ({AppMotionSpec motion, double fade, bool moving})? _pass;

  /// Names what [child] shows; a new value swaps.
  final Object? value;
  final Widget child;

  /// Where the new child comes from: 1 the end (below, or the reading end
  /// of a line), -1 the start, 0 nowhere. Read when [value] changes.
  final int step;

  final Axis axis;

  /// Where a child of another size sits in the box.
  final AlignmentGeometry alignment;

  /// How far a child travels: [lineDistance] along a line and
  /// [columnDistance] down a column unless set.
  final double? distance;

  /// Cuts a step at the box's edges across [axis], for a box with
  /// something beside it to keep clear of.
  final bool clip;

  static const double lineDistance = 32;
  static const double columnDistance = 16;

  /// The alpha and shift of each child [renderObject] paints now, the new
  /// one last; null at rest.
  @visibleForTesting
  static List<({double along, double alpha})>? debugMotionOf(
    RenderObject renderObject,
  ) {
    if (renderObject is! _RenderStepSwap) return null;
    final motions = renderObject._motions;
    final progress = renderObject._progress;
    if (motions == null || progress == null) return null;
    return [for (final motion in motions) motion(progress.value)];
  }

  @override
  State<StepSwap> createState() => _StepSwapState();
}

typedef _Motion = ({double along, double alpha}) Function(double t);

/// A child and the id that keeps its element while it leaves.
class _Slot {
  const _Slot(this.id, this.value, this.child);

  final int id;
  final Object? value;
  final Widget child;

  Widget build({required bool leaving}) {
    final key = ValueKey(id);
    // Plain labels have no actions, focus or held pointers to retire.
    if (child case Text(textSpan: null)) {
      return KeyedSubtree(key: key, child: child);
    }
    return ExcludeFocus(
      key: key,
      excluding: leaving,
      child: TransitionTapGuard(ignoring: leaving, child: child),
    );
  }
}

/// A child on its way out, from where it stood when its swap began.
class _Leaving {
  const _Leaving(this.slot, this.along, this.alpha);

  final _Slot slot;
  final double along;
  final double alpha;
}

/// One swap's timing, read from its controller's value.
abstract interface class _Run {
  int get step;
  Duration get duration;
  ({double along, double alpha}) arriving(double t);
  _Motion leaving(_Leaving from);
}

class _Passing implements _Run {
  _Passing({
    required this.motion,
    required this.fade,
    required this.step,
    required double distance,
    required _Leaving? from,
    required double strongest,
  }) : _travel = step * distance,
       _start = from?.along ?? step * distance,
       // Repeated skips may have already faded most of the outgoing
       // picture. Delay the new one only in proportion to what is left.
       _fadeIn = from != null ? 1 - from.alpha : 1 + (fade - 1) * strongest;

  final AppMotionSpec motion;
  final double fade;
  @override
  final int step;
  final double _travel;
  final double _start;
  final double _fadeIn;

  @override
  Duration get duration => motion.duration;

  @override
  ({double along, double alpha}) arriving(double t) {
    final left = 1 - motion.curve.transform(t);
    return (along: _start * left, alpha: (1 - left * _fadeIn).clamp(0.0, 1.0));
  }

  @override
  _Motion leaving(_Leaving from) => (t) {
    final moved = motion.curve.transform(t);
    return (
      along: from.along - _travel * moved,
      alpha: from.alpha * (1 - moved * fade).clamp(0.0, 1.0),
    );
  };
}

class _Step implements _Run {
  _Step({
    required this.step,
    required this.distance,
    required _Leaving? returning,
    required double strongest,
  }) : _start = returning?.along ?? step * distance,
       _alpha = returning?.alpha ?? 0 {
    // The new child starts once the old one is a quarter gone, so the two
    // barely overlap and no frame between them is empty. In place, it waits
    // until the old one is nearly gone, so two never read on one spot.
    // After an interruption the labels can already be faint. The new
    // one need only wait for the opacity that is still on screen.
    final delay = returning != null
        ? Duration.zero
        : (step == 0 ? _inPlaceDelay : _stepDelay) * strongest;
    length = [
      if (step != 0 || _start != 0) _move.duration,
      _fadeOut.duration,
      delay + _fade.duration,
    ].reduce((a, b) => a > b ? a : b);
    double part(Duration duration) =>
        duration.inMicroseconds / length.inMicroseconds;
    _moveEnd = part(_move.duration);
    _fadeOutEnd = part(_fadeOut.duration);
    _fadeInStart = part(delay);
    _fadeInEnd = part(_fade.duration);
  }

  // The move barely passes its place; the old child is gone well before
  // it ends and the new one is whole early.
  static final _move = SpringCurve.standardDefault;
  static final _fadeOut = SpringCurve.effectsFast;
  static final _fade = SpringCurve.effectsDefault;
  static final _inPlaceDelay = _fadeOut.duration * curveTimeFor(_fadeOut, 0.75);
  static final _stepDelay = _fadeOut.duration * curveTimeFor(_fadeOut, 0.25);

  @override
  final int step;
  final double distance;
  final double _start;
  final double _alpha;
  late final Duration length;
  @override
  Duration get duration => MotionPace.duration(length);
  late final double _moveEnd;
  late final double _fadeOutEnd;
  late final double _fadeInStart;
  late final double _fadeInEnd;

  static double _over(Curve curve, double t, double end) =>
      curve.transform((t / end).clamp(0.0, 1.0));

  double _moved(double t) => _over(_move, t, _moveEnd);

  // The old child is gone at nine tenths of its fade: the spring's tail
  // would linger as a ghost.
  double _out(double t) =>
      (_over(_fadeOut, t, _fadeOutEnd) / 0.9).clamp(0.0, 1.0);

  double _in(double t) =>
      _over(_fade, (t - _fadeInStart).clamp(0.0, 1.0), _fadeInEnd);

  @override
  ({double along, double alpha}) arriving(double t) =>
      (along: _start * (1 - _moved(t)), alpha: _alpha + (1 - _alpha) * _in(t));

  @override
  _Motion leaving(_Leaving from) =>
      (t) => (
        along: from.along - step * distance * _moved(t),
        alpha: from.alpha * (1 - _out(t)),
      );
}

class _StepSwapState extends State<StepSwap>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  int _ids = 0;
  late _Slot _current = _slot();
  List<_Leaving> _leaving = const [];
  _Run? _run;

  _Slot _slot([int? id]) => _Slot(id ?? _ids++, widget.value, widget.child);

  bool get _moves {
    if (!TickerMode.valuesOf(context).enabled) return false;
    if (widget._pass case final pass?) {
      return pass.moving &&
          pass.motion.duration > Duration.zero &&
          !MaterialMotionScope.reduced(context);
    }
    return MaterialMotionScope.allows(context, MaterialMotionTier.mid) &&
        materialRefreshedLayout(context);
  }

  void _finish() {
    _controller?.stop();
    _leaving = const [];
    _run = null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_run != null && !_moves) _finish();
  }

  @override
  void didUpdateWidget(StepSwap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value == widget.value) {
      if (_run != null && !_moves) _finish();
      _current = _slot(_current.id);
      return;
    }
    if (!_moves) {
      _finish();
      _current = _slot();
      return;
    }
    // What shows now leaves from where it stands; the faintest go at once.
    final run = _run;
    final t = _controller?.value ?? 1;
    // A waiting label can change while the same line fades out. Keep the
    // clock running so a burst of updates cannot restart the delay forever.
    if (run != null &&
        run.step == widget.step.sign &&
        (run.step == 0 || run is _Passing) &&
        run.arriving(t).alpha == 0 &&
        !_leaving.any((line) => line.slot.value == widget.value)) {
      _current = _slot();
      return;
    }
    final shown = [
      if (run != null)
        for (final leaving in _leaving)
          () {
            final now = run.leaving(leaving)(t);
            return _Leaving(leaving.slot, now.along, now.alpha);
          }(),
      if (run == null)
        _Leaving(_current, 0, 1)
      else
        () {
          final now = run.arriving(t);
          return _Leaving(_current, now.along, now.alpha);
        }(),
    ].where((leaving) => leaving.alpha >= 0.02).toList();
    // Reversing before a line has left brings that same element back,
    // at the opacity and offset the listener just saw.
    final found = shown.indexWhere((line) => line.slot.value == widget.value);
    final returning = found < 0 ? null : shown.removeAt(found);
    _current = _slot(returning?.slot.id);
    if (shown.isEmpty && returning?.alpha == 1 && returning?.along == 0) {
      _finish();
      return;
    }
    if (shown.length > 2) {
      final faintest = shown.reduce((a, b) => a.alpha <= b.alpha ? a : b);
      shown.remove(faintest);
    }
    _leaving = shown;
    final strongest = shown.fold<double>(
      0,
      (peak, line) => line.alpha > peak ? line.alpha : peak,
    );
    final pass = widget._pass;
    final next = _run = pass != null
        ? _Passing(
            motion: pass.motion,
            fade: pass.fade,
            step: widget.step.sign,
            distance: widget.distance!,
            from: returning,
            strongest: strongest,
          )
        : _Step(
            step: widget.step.sign,
            returning: returning,
            strongest: strongest,
            distance:
                widget.distance ??
                (widget.axis == Axis.horizontal
                    ? StepSwap.lineDistance
                    : StepSwap.columnDistance),
          );
    final controller = _controller ??= AnimationController(
      vsync: SteadyStartTicks(this, smoothGaps: true),
    )..addStatusListener(_onStatus);
    controller
      ..duration = next.duration
      ..forward(from: 0);
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && mounted) {
      setState(() {
        _leaving = const [];
        _run = null;
      });
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final run = _run;
    return _StepSwapBox(
      axis: widget.axis,
      alignment: widget.alignment,
      clip: widget.clip,
      // Only a horizontal song change follows physical queue order.
      textDirection:
          widget._pass != null &&
              widget.axis == Axis.horizontal &&
              widget.step != 0
          ? TextDirection.ltr
          : Directionality.maybeOf(context),
      progress: run == null ? null : _controller,
      motions: run == null
          ? null
          : [
              for (final leaving in _leaving) run.leaving(leaving),
              run.arriving,
            ],
      children: [
        for (final leaving in _leaving) leaving.slot.build(leaving: true),
        _current.build(leaving: false),
      ],
    );
  }
}

class _StepSwapBox extends MultiChildRenderObjectWidget {
  const _StepSwapBox({
    required this.axis,
    required this.alignment,
    required this.clip,
    required this.textDirection,
    required this.progress,
    required this.motions,
    required super.children,
  });

  final Axis axis;
  final AlignmentGeometry alignment;
  final bool clip;
  final TextDirection? textDirection;
  final Animation<double>? progress;
  final List<_Motion>? motions;

  @override
  _RenderStepSwap createRenderObject(BuildContext context) => _RenderStepSwap(
    axis: axis,
    alignment: alignment,
    clip: clip,
    textDirection: textDirection,
  )..update(progress, motions);

  @override
  void updateRenderObject(BuildContext context, _RenderStepSwap renderObject) {
    renderObject
      ..axis = axis
      ..alignment = alignment
      ..clip = clip
      ..textDirection = textDirection
      ..update(progress, motions);
  }
}

class _StepSwapParentData extends ContainerBoxParentData<RenderBox> {
  // The layer follows its child through interrupted steps.
  final opacity = LayerHandle<OpacityLayer>();

  @override
  void detach() {
    opacity.layer = null;
    super.detach();
  }
}

/// Sizes to its last child, the one shown, and paints the others under it
/// while they leave.
class _RenderStepSwap extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _StepSwapParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _StepSwapParentData> {
  _RenderStepSwap({
    required Axis axis,
    required AlignmentGeometry alignment,
    required bool clip,
    required TextDirection? textDirection,
  }) : _axis = axis,
       _alignment = alignment,
       _clipped = clip,
       _textDirection = textDirection;

  Axis _axis;
  set axis(Axis value) {
    if (value == _axis) return;
    _axis = value;
    markNeedsPaint();
  }

  bool _clipped;
  set clip(bool value) {
    if (value == _clipped) return;
    _clipped = value;
    markNeedsPaint();
  }

  AlignmentGeometry _alignment;
  set alignment(AlignmentGeometry value) {
    if (value == _alignment) return;
    _alignment = value;
    markNeedsLayout();
  }

  TextDirection? _textDirection;
  set textDirection(TextDirection? value) {
    if (value == _textDirection) return;
    _textDirection = value;
    markNeedsLayout();
  }

  Animation<double>? _progress;
  List<_Motion>? _motions;
  final _clip = LayerHandle<ClipRectLayer>();

  void update(Animation<double>? progress, List<_Motion>? motions) {
    // A rebuild at rest leaves the paint alone.
    if (motions == null && _motions == null && identical(progress, _progress)) {
      return;
    }
    _motions = motions;
    if (!identical(progress, _progress)) {
      if (attached) {
        _progress?.removeListener(markNeedsPaint);
        progress?.addListener(markNeedsPaint);
      }
      if ((progress == null) != (_progress == null)) {
        markNeedsCompositingBitsUpdate();
      }
      _progress = progress;
    }
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _progress?.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _progress?.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    _clearLayers();
    super.dispose();
  }

  void _clearLayers() {
    for (var child = firstChild; child != null; child = childAfter(child)) {
      (child.parentData! as _StepSwapParentData).opacity.layer = null;
    }
    _clip.layer = null;
  }

  // Leaving and arriving children fade on layers of their own.
  @override
  bool get alwaysNeedsCompositing => _progress != null;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _StepSwapParentData) {
      child.parentData = _StepSwapParentData();
    }
  }

  @override
  double computeMinIntrinsicWidth(double height) =>
      lastChild?.getMinIntrinsicWidth(height) ?? 0;

  @override
  double computeMaxIntrinsicWidth(double height) =>
      lastChild?.getMaxIntrinsicWidth(height) ?? 0;

  @override
  double computeMinIntrinsicHeight(double width) =>
      lastChild?.getMinIntrinsicHeight(width) ?? 0;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      lastChild?.getMaxIntrinsicHeight(width) ?? 0;

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      constraints.constrain(lastChild?.getDryLayout(constraints) ?? Size.zero);

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) {
    final shown = lastChild;
    if (shown == null) return null;
    final distance = shown.getDistanceToActualBaseline(baseline);
    if (distance == null) return null;
    return distance + (shown.parentData! as _StepSwapParentData).offset.dy;
  }

  @override
  void performLayout() {
    final shown = lastChild;
    var child = firstChild;
    while (child != null) {
      child.layout(constraints, parentUsesSize: true);
      child = childAfter(child);
    }
    size = constraints.constrain(shown?.size ?? Size.zero);
    final alignment = _alignment.resolve(_textDirection);
    child = firstChild;
    while (child != null) {
      (child.parentData! as _StepSwapParentData).offset = alignment.alongOffset(
        size - child.size as Offset,
      );
      child = childAfter(child);
    }
  }

  Offset _shift(double along) => _axis == Axis.horizontal
      ? Offset(_textDirection == TextDirection.rtl ? -along : along, 0)
      : Offset(0, along);

  ({double along, double alpha})? _motionOf(RenderBox child) {
    final motions = _motions;
    final progress = _progress;
    if (motions == null || progress == null) return null;
    var index = 0;
    for (var each = firstChild; each != null; each = childAfter(each)) {
      if (identical(each, child)) {
        return index < motions.length ? motions[index](progress.value) : null;
      }
      index++;
    }
    return null;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final motions = _motions;
    final progress = _progress;
    if (motions == null || progress == null || motions.length != childCount) {
      _clearLayers();
      defaultPaint(context, offset);
      return;
    }
    if (!_clipped) {
      _clip.layer = null;
      _paintMoving(context, offset, motions, progress.value);
      return;
    }
    _clip.layer = context.pushClipRect(
      needsCompositing,
      offset,
      _travelClip(),
      (context, offset) =>
          _paintMoving(context, offset, motions, progress.value),
      oldLayer: _clip.layer,
    );
  }

  // Cut across the travel only: a larger leaving child may still hang out
  // the other way.
  Rect _travelClip() {
    var reach = Offset.zero & size;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final at = (child.parentData! as _StepSwapParentData).offset;
      reach = reach.expandToInclude(at & child.size);
    }
    return _axis == Axis.horizontal
        ? Rect.fromLTRB(0, reach.top, size.width, reach.bottom)
        : Rect.fromLTRB(reach.left, 0, reach.right, size.height);
  }

  void _paintMoving(
    PaintingContext context,
    Offset offset,
    List<_Motion> motions,
    double t,
  ) {
    var index = 0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final motion = motions[index++](t);
      final data = child.parentData! as _StepSwapParentData;
      if (motion.alpha <= 0 || motion.alpha >= 1) data.opacity.layer = null;
      if (motion.alpha <= 0) continue;
      final at = offset + data.offset + _shift(motion.along);
      if (motion.alpha >= 1) {
        context.paintChild(child, at);
        continue;
      }
      final painted = child;
      data.opacity.layer = context.pushOpacity(
        at,
        (motion.alpha * 255).round(),
        (context, offset) => context.paintChild(painted, offset),
        oldLayer: data.opacity.layer,
      );
    }
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final shift = _shift(_motionOf(child)?.along ?? 0);
    final offset = (child.parentData! as _StepSwapParentData).offset + shift;
    transform.translateByDouble(offset.dx, offset.dy, 0, 1);
  }

  // Only the child shown takes touches and is read out.
  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final shown = lastChild;
    if (shown == null) return false;
    final motion = _motionOf(shown);
    if (motion != null && (motion.alpha * 255).round() == 0) return false;
    final offset =
        (shown.parentData! as _StepSwapParentData).offset +
        _shift(motion?.along ?? 0);
    return result.addWithPaintOffset(
      offset: offset,
      position: position,
      hitTest: (result, transformed) =>
          shown.hitTest(result, position: transformed),
    );
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    final shown = lastChild;
    if (shown != null) visitor(shown);
  }
}
