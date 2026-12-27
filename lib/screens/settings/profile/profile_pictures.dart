import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// Lay out the whole part, including its labels and controls. Start its
/// pictures when it enters the viewport cache and keep them on the way back.
class ProfilePictures extends AbstractLayoutBuilder<bool> {
  const ProfilePictures({
    super.key,
    required this.child,
    this.awaitingOverview = false,
  });

  final Widget child;

  /// More parts may still appear above this one. Until then only load it
  /// when it actually paints.
  final bool awaitingOverview;

  static bool readyOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Pictures>()?.ready ?? true;

  @override
  Widget Function(BuildContext, bool) get builder =>
      (_, ready) => SliverToBoxAdapter(
        child: _Pictures(ready: ready, child: child),
      );

  @override
  RenderAbstractLayoutBuilderMixin<bool, RenderSliver> createRenderObject(
    BuildContext context,
  ) => _RenderProfilePictures(awaitingOverview);

  @override
  void updateRenderObject(
    BuildContext context,
    RenderAbstractLayoutBuilderMixin<bool, RenderSliver> renderObject,
  ) => (renderObject as _RenderProfilePictures).awaitingOverview =
      awaitingOverview;
}

class _RenderProfilePictures extends RenderProxySliver
    with
        RenderObjectWithLayoutCallbackMixin,
        RenderAbstractLayoutBuilderMixin<bool, RenderSliver> {
  _RenderProfilePictures(this.awaitingOverview);

  bool awaitingOverview;
  bool _ready = false;

  @override
  bool get layoutInfo => _ready;

  @override
  void performLayout() {
    // When the leading edge reaches the cache, load in the first pass.
    if (!_ready) {
      _ready = awaitingOverview
          ? constraints.remainingPaintExtent > 0 &&
                constraints.scrollOffset == 0
          : constraints.remainingCacheExtent > 0 &&
                constraints.scrollOffset + constraints.cacheOrigin <= 0;
    }
    runLayoutCallback();
    super.performLayout();
    if (_ready) return;
    // A jump can skip a whole part. If only its trailing edge is in range,
    // use the measured extent and start the pictures in this same frame.
    final extent = awaitingOverview
        ? geometry!.paintExtent
        : geometry!.cacheExtent;
    if (extent <= 0) return;
    _ready = true;
    runLayoutCallback();
    super.performLayout();
  }
}

class _Pictures extends InheritedWidget {
  const _Pictures({required this.ready, required super.child});

  final bool ready;

  @override
  bool updateShouldNotify(_Pictures oldWidget) => ready != oldWidget.ready;
}

/// Only the image responds to the cache boundary. Its label and controls
/// keep their layout and state while the picture starts loading.
class ProfileThumbnail extends StatelessWidget {
  const ProfileThumbnail({
    super.key,
    required this.dimension,
    required this.child,
  });

  final double dimension;
  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: dimension,
    child: ProfilePictures.readyOf(context) ? child : null,
  );
}
