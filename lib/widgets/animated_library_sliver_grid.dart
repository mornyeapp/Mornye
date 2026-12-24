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
    gridDelegate: switch (widget.captionExtent) {
      final caption? => _CoverCaptionGridDelegate(
        maxCrossAxisExtent: extent,
        mainAxisSpacing: widget.mainAxisSpacing,
        crossAxisSpacing: widget.crossAxisSpacing,
        captionExtent: caption,
      ),
      null => SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: extent,
        mainAxisSpacing: widget.mainAxisSpacing,
        crossAxisSpacing: widget.crossAxisSpacing,
        childAspectRatio: widget.childAspectRatio,
      ),
    },
    delegate: widget.delegate,
  );
}

/// Columns as [SliverGridDelegateWithMaxCrossAxisExtent] lays them out, each
/// cell as tall as it is wide plus [captionExtent].
class _CoverCaptionGridDelegate
    extends SliverGridDelegateWithMaxCrossAxisExtent {
  const _CoverCaptionGridDelegate({
    required super.maxCrossAxisExtent,
    required super.mainAxisSpacing,
    required super.crossAxisSpacing,
    required this.captionExtent,
  });

  final double captionExtent;

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) {
    final columns = super.getLayout(constraints) as SliverGridRegularTileLayout;
    final height = columns.childCrossAxisExtent + captionExtent;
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
  bool shouldRelayout(SliverGridDelegateWithMaxCrossAxisExtent oldDelegate) =>
      super.shouldRelayout(oldDelegate) ||
      oldDelegate is! _CoverCaptionGridDelegate ||
      oldDelegate.captionExtent != captionExtent;
}
