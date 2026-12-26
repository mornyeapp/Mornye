import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/expressive_pressable.dart';

/// A tappable row that eases between its rest look and its selected look:
/// the shape on the spatial spring, the fill on the effects spring.
///
/// A move cut short goes on from the look on screen; a row that never
/// changes has no ticker, and nothing ticks at rest. Reduced motion swaps.
class SelectedRowMorph extends StatefulWidget {
  const SelectedRowMorph({
    super.key,
    required this.selected,
    required this.restShape,
    required this.selectedShape,
    required this.restColor,
    required this.selectedColor,
    required this.onTap,
    required this.builder,
    this.pressable = true,
  });

  final bool selected;
  final ShapeBorder restShape;
  final ShapeBorder selectedShape;
  final Color restColor;
  final Color selectedColor;
  final VoidCallback? onTap;

  /// The row's content for a selection from 0 at rest to 1 selected.
  final Widget Function(BuildContext context, double selection) builder;

  /// Whether the row gives under a press. A row holding a text field keeps
  /// still, so a touch on the field never shrinks it.
  final bool pressable;

  @override
  State<SelectedRowMorph> createState() => _SelectedRowMorphState();
}

class _SelectedRowMorphState extends State<SelectedRowMorph>
    with SingleTickerProviderStateMixin {
  static const _still = AppMotionSpec(Duration.zero, Curves.linear);

  /// Made on the first change, so a row that never changes has no ticker.
  AnimationController? _move;
  late double _to = widget.selected ? 1 : 0;
  late double _shapeFrom = _to;
  late double _fillFrom = _to;
  Curve _shapeCurve = Curves.linear;
  Curve _fillCurve = Curves.linear;

  double get _progress => _move?.value ?? 1;

  double get _shape => lerpDouble(
    _shapeFrom,
    _to,
    _shapeCurve.transform(_progress),
  )!.clamp(0, 1);
  double get _fill =>
      lerpDouble(_fillFrom, _to, _fillCurve.transform(_progress))!.clamp(0, 1);

  bool get _moves =>
      TickerMode.valuesOf(context).enabled &&
      MaterialMotionScope.allows(context, MaterialMotionTier.mid);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_move?.isAnimating == true && !_moves) _move!.value = 1;
  }

  @override
  void didUpdateWidget(SelectedRowMorph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected == widget.selected) return;
    final target = widget.selected ? 1.0 : 0.0;
    final moves = _moves;
    final shape = moves ? AppMotion.spatial(context, _still) : _still;
    final fill = moves ? AppMotion.effects(context, _still) : _still;
    final total = shape.duration > fill.duration
        ? shape.duration
        : fill.duration;
    // The colour can finish well before the corners. A second tap must
    // start each spring from its own position.
    _shapeFrom = _shape;
    _fillFrom = _fill;
    _to = target;
    if (total == Duration.zero) {
      _move?.value = 1;
      return;
    }
    double part(Duration duration) =>
        duration.inMicroseconds / total.inMicroseconds;
    _shapeCurve = Interval(0, part(shape.duration), curve: shape.curve);
    _fillCurve = Interval(0, part(fill.duration), curve: fill.curve);
    (_move ??= AnimationController(vsync: this))
      ..duration = total
      ..forward(from: 0);
  }

  @override
  void dispose() {
    _move?.dispose();
    super.dispose();
  }

  Widget _row(BuildContext context, ValueChanged<bool>? onHighlightChanged) =>
      AnimatedBuilder(
        animation: _move ?? kAlwaysCompleteAnimation,
        builder: (context, _) {
          final shape = _shape;
          final fill = _fill;
          return Material(
            color: Color.lerp(widget.restColor, widget.selectedColor, fill),
            shape: switch (shape) {
              0.0 => widget.restShape,
              1.0 => widget.selectedShape,
              _ => ShapeBorder.lerp(
                widget.restShape,
                widget.selectedShape,
                shape,
              ),
            },
            clipBehavior: Clip.antiAlias,
            animationDuration: Duration.zero,
            child: InkWell(
              onTap: widget.onTap,
              onHighlightChanged: onHighlightChanged,
              child: widget.builder(context, fill),
            ),
          );
        },
      );

  @override
  Widget build(BuildContext context) => widget.pressable
      ? ExpressivePressable.builder(builder: _row)
      : _row(context, null);
}
