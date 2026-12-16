import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' show PaintingContextCallback;
import 'package:flutter/scheduler.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/utils/raster_snapshots.dart';
import 'package:mornye/widgets/motion_header_banner.dart';

/// Retains visited tabs without scrolling their pages out of the viewport.
/// Give children stable keys so adding/removing a destination preserves state.
class LazyTabView extends StatefulWidget {
  const LazyTabView({
    super.key,
    required this.index,
    required this.children,
    this.preloadKeys = const {},
    this.fade,
    this.cacheLeaving = false,
  });

  final int index;
  final List<Widget> children;
  final Set<Key> preloadKeys;

  /// Cross-fades the tab left and the tab shown when set; null swaps them
  /// in one frame.
  final AppMotionSpec? fade;

  /// On a small GPU, fade the inactive tab away as one image. The selected
  /// tab always paints live so its controls and incoming artwork stay current.
  final bool cacheLeaving;

  @override
  State<LazyTabView> createState() => _LazyTabViewState();
}

class _LazyTabViewState extends State<LazyTabView>
    with SingleTickerProviderStateMixin {
  final _mountedTabs = <Key>{};
  final _hiddenTabs = <Key, Widget>{};
  bool _preloadScheduled = false;
  late final _fade = AnimationController(vsync: this, value: 1)
    ..addStatusListener((status) {
      if (status == AnimationStatus.completed && _leaving != null) {
        setState(() => _leaving = null);
      }
    });

  late final _fadeOut = ReverseAnimation(_fade);
  // Skip the destination's paint while the old tab still covers every pixel.
  late final _visible = _fade.drive(
    CurveTween(curve: const Threshold(0.5 / 255)),
  );

  /// The other tab in a cross-fade. [_fade] is the selected tab's share.
  Key? _leaving;

  Key _tabKey(int index) => widget.children[index].key ?? ValueKey(index);

  Set<Key> get _tabKeys => {
    for (var index = 0; index < widget.children.length; index++) _tabKey(index),
  };

  @override
  void initState() {
    super.initState();
    _mountedTabs.add(_tabKey(widget.index));
    _schedulePreload();
  }

  @override
  void didUpdateWidget(covariant LazyTabView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.children, oldWidget.children)) _hiddenTabs.clear();
    final left = oldWidget.index < oldWidget.children.length
        ? oldWidget.children[oldWidget.index].key ?? ValueKey(oldWidget.index)
        : null;
    final keys = _tabKeys;
    _mountedTabs.retainAll(keys);
    final shown = _tabKey(widget.index);
    _mountedTabs.add(shown);
    final fade = widget.fade;
    if (fade == null ||
        fade.duration == Duration.zero ||
        !keys.contains(left) ||
        (_leaving != null && !keys.contains(_leaving))) {
      // Clear first so completing the controller cannot request another build.
      _leaving = null;
      if (_fade.value != 1) _fade.value = 1;
    } else if (left != shown) {
      // On a quick return the two pages trade places. Preserve the visible
      // mix by giving the selected page its share of the previous frame.
      final returning = shown == _leaving;
      final start = returning ? 1 - _fade.value : 0.0;
      // When a third tab is tapped, keep whichever page was most visible
      // underneath. A barely started intermediate tab should never flash up.
      final backdrop = !returning && _fade.value < 0.5 ? _leaving : left;
      _leaving = null;
      _fade
        ..value = start
        ..duration = fade.duration
        ..animateTo(1, curve: fade.curve);
      if (_fade.isAnimating) _leaving = backdrop;
    }
    _schedulePreload();
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  void _schedulePreload() {
    if (_preloadScheduled ||
        widget.preloadKeys
            .intersection(_tabKeys)
            .difference(_mountedTabs)
            .isEmpty) {
      return;
    }
    _preloadScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback(_preloadWhenIdle);
  }

  void _preloadWhenIdle(Duration _) {
    if (!mounted) return;
    final pending = widget.preloadKeys
        .intersection(_tabKeys)
        .difference(_mountedTabs);
    if (pending.isEmpty) {
      _preloadScheduled = false;
      return;
    }
    // Waiting for animation frames avoids the scheduler's busy idle-task loop.
    if (SchedulerBinding.instance.transientCallbackCount > 0) {
      SchedulerBinding.instance.addPostFrameCallback(_preloadWhenIdle);
      return;
    }
    _preloadScheduled = false;
    setState(() => _mountedTabs.addAll(pending));
  }

  @override
  Widget build(BuildContext context) {
    // Only the upper page needs opacity. An inactive tab can be faded as
    // one image over its live destination instead of blending two subtrees.
    final underneath = widget.cacheLeaving && _leaving != null;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (underneath) _tab(widget.index),
        for (var index = 0; index < widget.children.length; index++)
          if (index != widget.index) _backgroundTab(index),
        if (!underneath) _tab(widget.index),
      ],
    );
  }

  // Only the tab fading out needs a new visibility and focus configuration.
  // A parked page keeps the same wrappers until the shell changes its pages.
  Widget _backgroundTab(int index) {
    final key = _tabKey(index);
    if (!_mountedTabs.contains(key)) {
      return Visibility(
        key: key,
        visible: false,
        child: widget.children[index],
      );
    }
    if (key == _leaving) return _tab(index);
    return _hiddenTabs.putIfAbsent(key, () => _tab(index));
  }

  Widget _tab(int index) {
    final key = _tabKey(index);
    final shown = index == widget.index;
    final leaving = key == _leaving;
    final arriving = shown && _leaving != null;
    final fading = widget.cacheLeaving ? leaving : arriving;
    final opacity = switch ((widget.cacheLeaving, arriving, leaving)) {
      (true, _, true) => _fadeOut,
      (true, true, _) => _visible,
      (false, true, _) => _fade,
      _ => kAlwaysCompleteAnimation,
    };
    // The upper tab may rely on the shell for its background. Include the
    // same color in its fade so the lower tab never shows through a gap.
    final page = DecoratedBox(
      decoration: BoxDecoration(
        color: fading ? Theme.of(context).scaffoldBackgroundColor : null,
      ),
      child: ExcludeFocus(
        excluding: !shown,
        child: TickerMode(
          enabled: shown,
          child: HiddenTabMediaQuery(
            hidden: !shown,
            child: widget.children[index],
          ),
        ),
      ),
    );
    return Visibility(
      key: key,
      visible: shown || leaving,
      maintainState: true,
      maintainAnimation: true,
      maintainSize: true,
      child: IgnorePointer(
        ignoring: leaving,
        child: FadeTransition(
          opacity: opacity,
          child: widget.cacheLeaving
              ? _TabPicture(leaving: leaving, child: page)
              : page,
        ),
      ),
    );
  }
}

class _TabPicture extends StatefulWidget {
  const _TabPicture({required this.leaving, required this.child});

  final bool leaving;
  final Widget child;

  @override
  State<_TabPicture> createState() => _TabPictureState();
}

class _TabPictureState extends State<_TabPicture> with WidgetsBindingObserver {
  final _picture = SnapshotController();
  final _painter = _TabPainter();
  bool _released = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    RasterSnapshots.readiness.addListener(_sync);
    MotionHeaderBanner.activeVideoCount.addListener(_sync);
    _sync();
  }

  @override
  void didUpdateWidget(_TabPicture oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.leaving) _released = false;
    _sync();
  }

  @override
  void didHaveMemoryPressure() {
    if (!widget.leaving) return;
    // Release the full-size image and stay live for the rest of this fade.
    _released = true;
    _sync();
  }

  void _sync() {
    // Turning this off also disposes the image when the tab is parked,
    // becomes current again, or Android takes its surface away.
    _picture.allowSnapshotting =
        widget.leaving &&
        !_released &&
        RasterSnapshots.ready &&
        !MotionHeaderBanner.hasActiveVideo;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    RasterSnapshots.readiness.removeListener(_sync);
    MotionHeaderBanner.activeVideoCount.removeListener(_sync);
    _picture.dispose();
    _painter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SnapshotWidget(
    controller: _picture,
    painter: _painter,
    mode: SnapshotMode.permissive,
    autoresize: true,
    child: widget.child,
  );
}

/// A tab never changes scale in a dissolve. Its image is already the
/// surface's native size, so sampling lower resolutions adds work each frame.
class _TabPainter extends SnapshotPainter {
  final _paint = Paint()..filterQuality = FilterQuality.none;

  @override
  void paint(
    PaintingContext context,
    Offset offset,
    Size size,
    PaintingContextCallback painter,
  ) => painter(context, offset);

  @override
  void paintSnapshot(
    PaintingContext context,
    Offset offset,
    Size size,
    ui.Image image,
    Size sourceSize,
    double pixelRatio,
  ) {
    context.canvas.drawImageRect(
      image,
      Offset.zero & sourceSize,
      offset & size,
      _paint,
    );
  }

  @override
  bool shouldRepaint(_TabPainter old) => false;
}

/// Keeps hidden tabs at their last visible size and padding, without a
/// keyboard, so only the tab on screen rebuilds. A shown tab gets them anew.
class HiddenTabMediaQuery extends StatefulWidget {
  const HiddenTabMediaQuery({
    super.key,
    required this.hidden,
    required this.child,
  });

  final bool hidden;
  final Widget child;

  @override
  State<HiddenTabMediaQuery> createState() => _HiddenTabMediaQueryState();
}

class _HiddenTabMediaQueryState extends State<HiddenTabMediaQuery> {
  Size? _visibleSize;
  EdgeInsets? _visiblePadding;
  EdgeInsets? _visibleViewPadding;

  @override
  Widget build(BuildContext context) {
    final data = MediaQuery.of(context);
    if (!widget.hidden || _visibleSize == null) {
      _visibleSize = data.size;
      _visiblePadding = data.padding;
      _visibleViewPadding = data.viewPadding;
    }
    return MediaQuery(
      data: data
          .copyWith(
            size: _visibleSize,
            padding: _visiblePadding,
            viewPadding: _visibleViewPadding,
          )
          .removeViewInsets(removeBottom: widget.hidden),
      child: widget.child,
    );
  }
}
