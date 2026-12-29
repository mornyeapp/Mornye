import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/rendering.dart'
    show SliverConstraints, SliverGridLayout, SliverGridRegularTileLayout;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/desktop/sliver_wheel_zoom.dart';

class AnimatedLibrarySliverGrid extends StatefulWidget {
  final double maxCrossAxisExtent;
  final double mainAxisSpacing;
  final double crossAxisSpacing;
  final double childAspectRatio;
  final SliverChildDelegate delegate;
  final ValueListenable<double>? extentListenable;
  final double extentScale;
  final double? minExtent;
  final double? maxExtent;

  /// When set, each cell is a square cover plus this much height for its
  /// caption, in place of [childAspectRatio], so captions fit at any text
  /// size without spare room under them.
  final double? captionExtent;

  /// Takes a mouse wheel turned over the grid with Ctrl or Cmd held, as its
  /// vertical travel, in place of a scroll.
  final ValueChanged<double>? onWheelZoom;

  const AnimatedLibrarySliverGrid({
    super.key,
    required this.maxCrossAxisExtent,
    required this.mainAxisSpacing,
    required this.crossAxisSpacing,
    required this.childAspectRatio,
    required this.delegate,
    this.extentListenable,
    this.extentScale = 1,
    this.minExtent,
    this.maxExtent,
    this.captionExtent,
    this.onWheelZoom,
  });

  @override
  State<AnimatedLibrarySliverGrid> createState() =>
      _AnimatedLibrarySliverGridState();
}

class _AnimatedLibrarySliverGridState extends State<AnimatedLibrarySliverGrid>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final CurvedAnimation _curve;
  final _layout = _GridLayout();
  late double _beginExtent;
  late double _endExtent;

  @override
  void initState() {
    super.initState();
    _beginExtent = widget.maxCrossAxisExtent;
    _endExtent = widget.maxCrossAxisExtent;
    _controller = AnimationController(vsync: this, value: 1);
    _curve = CurvedAnimation(parent: _controller, curve: Curves.linear);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
      _beginExtent = _endExtent = widget.maxCrossAxisExtent;
      _controller.value = 1;
    }
  }

  @override
  void didUpdateWidget(covariant AnimatedLibrarySliverGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((widget.maxCrossAxisExtent - _endExtent).abs() < 0.1) return;
    _beginExtent = _currentExtent;
    _endExtent = widget.maxCrossAxisExtent;
    if (widget.extentListenable != null ||
        MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else {
      // The extent sets the column count, so it must not overshoot and
      // flip the columns twice: Material's standard spatial spring and
      // Mornye's fast spring both stop at it. It goes on from the extent on
      // screen.
      final motion = context.isMornye
          ? MornyeMotion.fast
          : AppMotion.materialPage;
      _curve.curve = motion.curve;
      _controller
        ..duration = motion.duration
        ..forward(from: 0);
    }
  }

  double get _currentExtent =>
      _beginExtent + ((_endExtent - _beginExtent) * _curve.value);

  @override
  void dispose() {
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final onWheelZoom = widget.onWheelZoom;
    if (onWheelZoom == null) return _sized(context);
    return SliverWheelZoom(onZoom: onWheelZoom, sliver: _sized(context));
  }

  Widget _sized(BuildContext context) {
    final extentListenable = widget.extentListenable;
    if (extentListenable != null) {
      return ValueListenableBuilder<double>(
        valueListenable: extentListenable,
        builder: (context, extent, child) => _grid(
          (extent * widget.extentScale).clamp(
            widget.minExtent ?? 0,
            widget.maxExtent ?? double.infinity,
          ),
        ),
      );
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      return _grid(widget.maxCrossAxisExtent);
    }
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) => _grid(_currentExtent),
    );
  }

  Widget _grid(double extent) => SliverGrid(
    gridDelegate: _LibraryGridDelegate(
      last: _layout,
      maxCrossAxisExtent: extent,
      mainAxisSpacing: widget.mainAxisSpacing,
      crossAxisSpacing: widget.crossAxisSpacing,
      childAspectRatio: widget.childAspectRatio,
      captionExtent: widget.captionExtent,
    ),
    delegate: widget.delegate,
  );
}

/// Last layout of this sliver, shared across the steps of a pinch or spring.
class _GridLayout {
  SliverConstraints? constraints;
  int columns = 0;
}

class _LibraryGridDelegate extends SliverGridDelegateWithMaxCrossAxisExtent {
  const _LibraryGridDelegate({
    required this.last,
    required super.maxCrossAxisExtent,
    required super.mainAxisSpacing,
    required super.crossAxisSpacing,
    required super.childAspectRatio,
    required this.captionExtent,
  });

  final _GridLayout last;
  final double? captionExtent;

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) {
    final columns = super.getLayout(constraints) as SliverGridRegularTileLayout;
    last
      ..constraints = constraints
      ..columns = columns.crossAxisCount;
    final caption = captionExtent;
    if (caption == null) return columns;
    final height = columns.childCrossAxisExtent + caption;
    return SliverGridRegularTileLayout(
      crossAxisCount: columns.crossAxisCount,
      mainAxisStride: height + mainAxisSpacing,
      crossAxisStride: columns.crossAxisStride,
      childMainAxisExtent: height,
      childCrossAxisExtent: columns.childCrossAxisExtent,
      reverseCrossAxis: columns.reverseCrossAxis,
    );
  }

  @override
  bool shouldRelayout(SliverGridDelegateWithMaxCrossAxisExtent oldDelegate) {
    if (oldDelegate is! _LibraryGridDelegate ||
        oldDelegate.last != last ||
        oldDelegate.captionExtent != captionExtent ||
        oldDelegate.mainAxisSpacing != mainAxisSpacing ||
        oldDelegate.crossAxisSpacing != crossAxisSpacing ||
        oldDelegate.childAspectRatio != childAspectRatio) {
      return true;
    }
    if (oldDelegate.maxCrossAxisExtent == maxCrossAxisExtent) return false;
    // The extent only chooses how many columns fit. Ask the SDK for that
    // count before visiting the children. A resize still lays out normally.
    final room = last.constraints;
    if (room == null) return true;
    final next = super.getLayout(room) as SliverGridRegularTileLayout;
    return next.crossAxisCount != last.columns;
  }
}
