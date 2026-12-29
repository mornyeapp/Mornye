import 'package:flutter/foundation.dart' show precisionErrorTolerance;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// A [SliverToBoxAdapter] whose child may come, go or change its height while
/// it is scrolled away: what is in view stays where it is.
class SteadySliverBox extends SliverToBoxAdapter {
  const SteadySliverBox({super.key, super.child});

  @override
  RenderSliverToBoxAdapter createRenderObject(BuildContext context) =>
      _RenderSteadySliverBox();
}

class _RenderSteadySliverBox extends RenderSliverToBoxAdapter {
  double? _height;

  @override
  void performLayout() {
    super.performLayout();
    final height = child?.size.height ?? 0;
    final before = _height ?? height;
    _height = height;
    final change = height - before;
    if (change.abs() < precisionErrorTolerance) return;
    // A pinned header covers it as well as the edge does.
    final hidden = constraints.scrollOffset + constraints.overlap;
    if (hidden > 0 && hidden >= before) {
      geometry = SliverGeometry(scrollOffsetCorrection: change);
    }
  }
}
