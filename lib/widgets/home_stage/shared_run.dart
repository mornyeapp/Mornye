import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';

/// Equal tiles in a row or a column. The one at [grown] takes [extra] of
/// room, which the others give in equal parts, so the run keeps its length.
class SharedRun extends StatefulWidget {
  const SharedRun({
    super.key,
    required this.axis,
    required this.height,
    required this.grown,
    required this.extra,
    this.gap = 0,
    required this.children,
  });

  final Axis axis;

  /// The whole run's height; it is as wide as it may be.
  final double height;

  /// The index of the child that has the room, or null while they are equal.
  final int? grown;

  /// The room it takes, from the length of an equal tile.
  final double Function(double length) extra;
  final double gap;

  /// One for each place; an empty box leaves its place to the others.
  final List<Widget> children;

  @override
  State<SharedRun> createState() => _SharedRunState();
}

class _SharedRunState extends State<SharedRun>
    with SingleTickerProviderStateMixin {
  late final _move = AnimationController(
    vsync: SteadyStartTicks(this),
    value: 1,
  );
  Curve _curve = Curves.linear;
  late List<double> _from = _goal();
  late List<double> _to = _from;

  bool get _still =>
      MaterialMotionScope.reduced(context) ||
      !TickerMode.valuesOf(context).enabled;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_still && _move.isAnimating) _move.value = 1;
  }

  /// Each child's part of the extra room. They always add up to nothing.
  List<double> _goal() {
    final count = widget.children.length;
    final grown = widget.grown;
    return [
      for (var i = 0; i < count; i++)
        grown == null || count < 2
            ? 0
            : i == grown
            ? 1
            : -1 / (count - 1),
    ];
  }

  // Only a second tap during the move needs a snapshot of all the shares.
  List<double> get _now {
    if (_move.isCompleted) return _to;
    final along = _curve.transform(_move.value);
    return [
      for (var i = 0; i < _to.length; i++) lerpDouble(_from[i], _to[i], along)!,
    ];
  }

  @override
  void didUpdateWidget(SharedRun oldWidget) {
    super.didUpdateWidget(oldWidget);
    final resized = widget.children.length != oldWidget.children.length;
    if (!resized && widget.grown == oldWidget.grown) return;
    if (resized || _still) {
      _from = _to = _goal();
      _move.value = 1;
      return;
    }
    _from = _now;
    _to = _goal();
    final motion = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    if (motion.duration == Duration.zero) {
      _move.value = 1;
      return;
    }
    _curve = motion.curve;
    _move
      ..duration = motion.duration
      ..forward(from: 0);
  }

  @override
  void dispose() {
    _move.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    height: widget.height,
    child: CustomMultiChildLayout(
      delegate: _RunLayout(
        run: widget,
        move: _move,
        curve: _curve,
        from: _from,
        to: _to,
        direction: Directionality.of(context),
      ),
      children: [
        for (final (i, child) in widget.children.indexed)
          LayoutId(id: i, child: child),
      ],
    ),
  );
}

class _RunLayout extends MultiChildLayoutDelegate {
  _RunLayout({
    required this.run,
    required this.move,
    required this.curve,
    required this.from,
    required this.to,
    required this.direction,
  }) : super(relayout: move);

  final SharedRun run;
  final Animation<double> move;
  final Curve curve;
  final List<double> from;
  final List<double> to;
  final TextDirection direction;

  @override
  void performLayout(Size size) {
    final row = run.axis == Axis.horizontal;
    final count = to.length;
    if (count == 0) return;
    final along = curve.transform(move.value);
    final whole = row ? size.width : size.height;
    final equal = (whole - run.gap * (count - 1)) / count;
    final extra = run.extra(equal);
    var at = 0.0;
    for (var i = 0; i < count; i++) {
      final part = lerpDouble(from[i], to[i], along)!;
      final length = (equal + extra * part).clamp(0.0, whole);
      layoutChild(
        i,
        BoxConstraints.tight(
          row ? Size(length, size.height) : Size(size.width, length),
        ),
      );
      positionChild(
        i,
        row
            ? Offset(
                direction == TextDirection.ltr ? at : whole - at - length,
                0,
              )
            : Offset(0, at),
      );
      at += length + run.gap;
    }
  }

  @override
  bool shouldRelayout(_RunLayout oldDelegate) =>
      run.axis != oldDelegate.run.axis ||
      run.grown != oldDelegate.run.grown ||
      run.gap != oldDelegate.run.gap ||
      run.children.length != oldDelegate.run.children.length ||
      direction != oldDelegate.direction;
}
