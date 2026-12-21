import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';

/// A draggable scroll thumb for long library lists, with a bubble naming the
/// section under the thumb (a letter or a month).
///
/// The thumb tracks the scroll position like a scrollbar. Dragging moves the
/// list by the finger's travel rather than jumping to where it touched, so
/// grabbing the thumb never moves the list by itself. Slow drags scrub with
/// finer control in large libraries; quick drags still cover the full range.
/// The thumb shows while scrolling and only for lists several screens long.
class LibraryFastScroller extends StatefulWidget {
  const LibraryFastScroller({
    super.key,
    required this.child,
    required this.labelAt,
    this.topPadding = 0,
    this.bottomPadding = 0,
  });

  /// A scroll view. The scroller drives the [Scrollable] that reports scroll
  /// notifications from it.
  final Widget child;

  /// Label for the row at [fraction] of the scrollable content, or null.
  final String? Function(double fraction) labelAt;

  /// Height of the pinned header. While an outer scroll view is expanded,
  /// only its overlap with this viewport is reserved.
  final double topPadding;
  final double bottomPadding;

  /// Whether the user is dragging this viewport's thumb.
  static bool draggingOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_ThumbDrag>()?.dragging ??
      false;

  @override
  State<LibraryFastScroller> createState() => _LibraryFastScrollerState();
}

class _LibraryFastScrollerState extends State<LibraryFastScroller> {
  static const _thumbHeight = 52.0;
  static const _hitWidth = 32.0;
  static const _minScreens = 4;

  ScrollPosition? _position;
  final _fraction = ValueNotifier<double>(0);
  bool _long = false;
  bool _visible = false;
  bool _dragging = false;
  double _lastDragDy = 0;
  Duration? _lastDragTime;
  double _dragTravel = 0;
  double _dragDirection = 0;
  double? _dragTarget;
  int? _dragFrame;
  Timer? _hideTimer;
  // A Material computer's pointer near the list's end edge, or on the thumb.
  bool _pointerNear = false;
  bool _pointerOnThumb = false;

  @override
  void dispose() {
    _clearDragTarget();
    _hideTimer?.cancel();
    _position?.removeListener(_onPositionChanged);
    _fraction.dispose();
    super.dispose();
  }

  void _attachPosition(BuildContext? context) {
    if (context == null) return;
    final position = Scrollable.maybeOf(context, axis: Axis.vertical)?.position;
    if (position == null || position == _position) return;
    _clearDragTarget();
    _position?.removeListener(_onPositionChanged);
    _position = position;
    position.addListener(_onPositionChanged);
  }

  void _onPositionChanged() {
    final position = _position;
    if (!mounted || position == null || !position.hasContentDimensions) return;
    _readMetrics(position, show: true);
  }

  void _readMetrics(ScrollMetrics metrics, {bool show = false}) {
    final wasLong = _long;
    final wasVisible = _visible;
    final extent = metrics.maxScrollExtent;
    _long = extent > metrics.viewportDimension * _minScreens;
    if (_long) {
      _fraction.value = (metrics.pixels / extent).clamp(0.0, 1.0);
      if (show) _show();
    } else {
      _visible = false;
      _pointerNear = false;
      _pointerOnThumb = false;
      _hideTimer?.cancel();
    }
    if (wasLong != _long || wasVisible != _visible) {
      // A list laid out mid-frame reports here; rebuild after that frame.
      if (SchedulerBinding.instance.schedulerPhase ==
          SchedulerPhase.persistentCallbacks) {
        SchedulerBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() {});
        });
      } else {
        setState(() {});
      }
    }
  }

  bool _onMetricsNotification(ScrollMetricsNotification notification) {
    if (notification.depth != 0 || notification.metrics.axis != Axis.vertical) {
      return false;
    }
    _attachPosition(notification.context);
    _readMetrics(notification.metrics);
    return false;
  }

  bool _onNotification(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    final metrics = notification.metrics;
    if (metrics.axis != Axis.vertical) return false;
    _attachPosition(notification.context);
    _readMetrics(metrics, show: notification is ScrollUpdateNotification);
    if (notification is ScrollStartNotification) _hideTimer?.cancel();
    if (notification is ScrollEndNotification) _scheduleHide();
    return false;
  }

  void _show() {
    _visible = true;
    _hideTimer?.cancel();
  }

  void _scheduleHide() {
    if (!_long || !_visible || _dragging || _pointerNear) return;
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(milliseconds: 1500), () {
      if (mounted && !_dragging) setState(() => _visible = false);
    });
  }

  // The thumb moves under the finger, so its own local position would not
  // do; the window's is turned into the track's units.
  double _fingerY(Offset window) =>
      AdaptiveUiScale.fromWindow(context, window).dy;

  void _startDrag(DragStartDetails details) {
    HapticFeedback.selectionClick();
    _lastDragDy = _fingerY(details.globalPosition);
    _lastDragTime = details.sourceTimeStamp;
    _dragTravel = 0;
    _dragDirection = 0;
    setState(() {
      _dragging = true;
      _show();
    });
  }

  void _updateDrag(DragUpdateDetails details, double trackHeight) {
    final position = _position;
    if (position == null || !position.hasContentDimensions) return;
    final travel = math.max(1.0, trackHeight - _thumbHeight);
    final fingerY = _fingerY(details.globalPosition);
    final dy = fingerY - _lastDragDy;
    final timestamp = details.sourceTimeStamp;
    final elapsed = timestamp != null && _lastDragTime != null
        ? (timestamp - _lastDragTime!).inMicroseconds / 1e6
        : 0.0;
    _lastDragDy = fingerY;
    _lastDragTime = timestamp;
    if (dy != 0 && dy.sign != _dragDirection) {
      _dragTravel = 0;
      _dragDirection = dy.sign;
    }
    _dragTravel += dy.abs();
    final speed = dy.abs() / (elapsed > 0 ? elapsed : 1 / 60);
    final coarse = position.maxScrollExtent / travel;
    // Tiny movements must not skip hundreds of rows in a large library.
    // Accelerate to scrollbar speed only for a deliberate, quick sweep.
    final fine = math.min(coarse, 16.0);
    final acceleration =
        Curves.easeIn.transform(((speed - 240) / 720).clamp(0.0, 1.0)) *
        ((_dragTravel - 24) / 96).clamp(0.0, 1.0);
    final scale = fine + (coarse - fine) * acceleration;
    // Several moves can arrive between frames. Apply speed and bounds to
    // each one so a reversal at either edge still moves the thumb back.
    _dragTarget = ((_dragTarget ?? position.pixels) + dy * scale).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    _dragFrame ??= WidgetsBinding.instance.scheduleFrameCallback((_) {
      _dragFrame = null;
      _flushDrag();
    });
  }

  void _clearDragTarget() {
    final frame = _dragFrame;
    if (frame != null) WidgetsBinding.instance.cancelFrameCallbackWithId(frame);
    _dragFrame = null;
    _dragTarget = null;
  }

  void _flushDrag() {
    final target = _dragTarget;
    final position = _position;
    _clearDragTarget();
    if (target == null || position == null || !position.hasContentDimensions) {
      return;
    }
    final pixels = target.clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (pixels != position.pixels) position.jumpTo(pixels);
  }

  void _endDrag() {
    if (!_dragging) return;
    _flushDrag();
    setState(() {
      _dragging = false;
      _show();
    });
    _scheduleHide();
  }

  void _setPointerNear(bool near) {
    if (_pointerNear == near) return;
    setState(() {
      _pointerNear = near;
      if (near) _show();
    });
    if (!near) _scheduleHide();
  }

  void _setPointerOnThumb(bool on) {
    if (_pointerOnThumb != on) setState(() => _pointerOnThumb = on);
  }

  Widget _buildOverlay(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final mornye = context.isMornye;
    // A Material computer shows the thumb when the pointer comes to the edge
    // and sizes it from the scrollbar theme, wider under the pointer.
    final pointer = isDesktopPlatform && !mornye;
    final scrollbar = ScrollbarTheme.of(context);
    final active = _dragging || (pointer && _pointerOnThumb);
    final thickness = pointer
        ? scrollbar.thickness?.resolve({
                if (_dragging) WidgetState.dragged,
                if (_pointerOnThumb) WidgetState.hovered,
              }) ??
              (active ? 10.0 : 6.0)
        : (active ? 10.0 : 6.0);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final motion = AppMotion.spatialFast(
      context,
      AppMotionSpec(
        reduced ? Duration.zero : const Duration(milliseconds: 180),
        Curves.easeOutCubic,
      ),
    );
    // The thumb shows and hides on the fast effects spring; reduced motion
    // keeps the short dissolve.
    final fade = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration(milliseconds: 200), Curves.linear),
    );
    final outer = widget.topPadding > 0
        ? Scrollable.maybeOf(context, axis: Axis.vertical)?.position
        : null;
    // NestedScrollView's body slides behind its pinned header. Reserve only
    // the part currently overlapping, independently of the list's position.
    Widget inset(BuildContext context, Widget? child) {
      final remaining = outer?.hasContentDimensions == true
          ? outer!.extentAfter
          : 0.0;
      return Padding(
        padding: EdgeInsets.only(
          top: (widget.topPadding - remaining).clamp(0.0, widget.topPadding),
          bottom: widget.bottomPadding,
        ),
        child: child,
      );
    }

    // The label can stay the same for hundreds of songs. Its position is
    // independent of its text, so reuse it until the section changes.
    _Bubble? bubble;
    Widget sectionLabel(BuildContext context, double fraction, Widget? child) {
      final label = widget.labelAt(fraction);
      if (label == null) return const SizedBox.shrink();
      final current = bubble;
      if (current != null && current.label == label) return current;
      final next = _Bubble(
        key: const ValueKey('library-scroll-bubble'),
        label: label,
        mornye: mornye,
        motion: motion,
      );
      bubble = next;
      return next;
    }

    final thumbLayer = Align(
      alignment: AlignmentDirectional.centerEnd,
      child: SizedBox(
        width: 240,
        height: double.infinity,
        // The header resizes the track as it scrolls. Read its height only
        // during a drag so layout can move the thumb without rebuilding it.
        child: Builder(
          builder: (context) {
            return CustomMultiChildLayout(
              delegate: _ScrollerLayout(
                fraction: _fraction,
                thumb: const Size(_hitWidth, _thumbHeight),
                rtl: Directionality.of(context) == TextDirection.rtl,
              ),
              children: [
                LayoutId(
                  id: _ScrollerPart.thumb,
                  child: Semantics(
                    // Screen readers scroll the list itself.
                    excludeSemantics: true,
                    child: IgnorePointer(
                      // A hidden thumb must not catch edge swipes.
                      ignoring: !_visible && !_dragging,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onVerticalDragStart: _startDrag,
                        onVerticalDragUpdate: (details) =>
                            _updateDrag(details, context.size!.height),
                        onVerticalDragEnd: (_) => _endDrag(),
                        onVerticalDragCancel: _endDrag,
                        child: _thumbHover(
                          pointer,
                          AnimatedOpacity(
                            opacity: _visible || _dragging ? 1 : 0,
                            duration: fade.duration,
                            curve: fade.curve,
                            child: Align(
                              alignment: AlignmentDirectional.centerEnd,
                              child: AnimatedContainer(
                                duration: motion.duration,
                                curve: motion.curve,
                                margin: const EdgeInsetsDirectional.only(
                                  end: 4,
                                ),
                                width: thickness,
                                height: _thumbHeight,
                                decoration: ShapeDecoration(
                                  color: _dragging
                                      ? colors.primary
                                      : colors.onSurfaceVariant.withValues(
                                          alpha: mornye ? 0.45 : 0.6,
                                        ),
                                  shape: const StadiumBorder(),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (_dragging)
                  LayoutId(
                    id: _ScrollerPart.bubble,
                    child: IgnorePointer(
                      child: ValueListenableBuilder<double>(
                        valueListenable: _fraction,
                        builder: sectionLabel,
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
    final overlay = pointer
        ? Stack(
            children: [
              Positioned.fill(child: thumbLayer),
              // Hover only: clicks and the rows' own hover pass through.
              PositionedDirectional(
                top: 0,
                bottom: 0,
                end: 0,
                width: _hitWidth,
                child: MouseRegion(
                  opaque: false,
                  hitTestBehavior: HitTestBehavior.translucent,
                  onEnter: (_) => _setPointerNear(true),
                  onExit: (_) => _setPointerNear(false),
                ),
              ),
            ],
          )
        : thumbLayer;
    return outer == null
        ? inset(context, overlay)
        : ListenableBuilder(listenable: outer, builder: inset, child: overlay);
  }

  Widget _thumbHover(bool pointer, Widget thumb) => pointer
      ? MouseRegion(
          onEnter: (_) => _setPointerOnThumb(true),
          onExit: (_) => _setPointerOnThumb(false),
          child: thumb,
        )
      : thumb;

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: _onMetricsNotification,
      child: NotificationListener<ScrollNotification>(
        onNotification: _onNotification,
        child: Stack(
          children: [
            ScrollConfiguration(
              behavior: ScrollConfiguration.of(
                context,
              ).copyWith(scrollbars: _long ? false : null),
              child: _ThumbDrag(dragging: _dragging, child: widget.child),
            ),
            if (_long)
              Positioned.fill(
                child: RepaintBoundary(child: _buildOverlay(context)),
              ),
          ],
        ),
      ),
    );
  }
}

class _ThumbDrag extends InheritedWidget {
  const _ThumbDrag({required this.dragging, required super.child});

  final bool dragging;

  @override
  bool updateShouldNotify(_ThumbDrag oldWidget) =>
      dragging != oldWidget.dragging;
}

enum _ScrollerPart { thumb, bubble }

/// Move the thumb and its hit target in layout. Scrolling between two rows
/// leaves the gesture recognizers and fade animation in place.
class _ScrollerLayout extends MultiChildLayoutDelegate {
  _ScrollerLayout({
    required this.fraction,
    required this.thumb,
    required this.rtl,
  }) : super(relayout: fraction);

  final ValueNotifier<double> fraction;
  final Size thumb;
  final bool rtl;
  static const _inset = 8.0;

  @override
  void performLayout(Size size) {
    final handle = layoutChild(
      _ScrollerPart.thumb,
      BoxConstraints.tight(thumb).enforce(BoxConstraints.loose(size)),
    );
    final top = fraction.value * (size.height - handle.height);
    positionChild(
      _ScrollerPart.thumb,
      Offset(rtl ? 0 : size.width - handle.width, top),
    );
    if (!hasChild(_ScrollerPart.bubble)) return;
    final gap = handle.width + _inset;
    final bubble = layoutChild(
      _ScrollerPart.bubble,
      BoxConstraints(
        maxWidth: math.max(0, size.width - gap - _inset),
        maxHeight: math.max(0, size.height - _inset * 2),
      ),
    );
    final x = math.min(gap, size.width - bubble.width);
    final y = (top + (handle.height - bubble.height) / 2)
        .clamp(_inset, math.max(_inset, size.height - bubble.height - _inset))
        .toDouble();
    positionChild(
      _ScrollerPart.bubble,
      Offset(rtl ? x : size.width - bubble.width - x, y),
    );
  }

  @override
  bool shouldRelayout(_ScrollerLayout oldDelegate) =>
      fraction != oldDelegate.fraction ||
      thumb != oldDelegate.thumb ||
      rtl != oldDelegate.rtl;
}

/// The section bubble beside the thumb. Material uses a container-colored
/// shape pointing at the thumb; Mornye a plain rounded tile.
class _Bubble extends StatelessWidget {
  const _Bubble({
    super.key,
    required this.label,
    required this.mornye,
    required this.motion,
  });

  final String label;
  final bool mornye;
  final AppMotionSpec motion;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final short = label.characters.length <= 2;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.6, end: 1),
      duration: motion.duration,
      curve: motion.curve,
      builder: (context, scale, child) => Transform.scale(
        scale: scale,
        alignment: AlignmentDirectional.centerEnd,
        child: child,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 72, minHeight: 72),
        child: DecoratedBox(
          decoration: ShapeDecoration(
            color: mornye
                ? colors.surfaceContainerHighest
                : colors.primaryContainer,
            shadows: kElevationToShadow[2],
            shape: RoundedRectangleBorder(
              borderRadius: mornye
                  ? BorderRadius.circular(18)
                  // The sharp corner points at the thumb.
                  : const BorderRadiusDirectional.only(
                      topStart: Radius.circular(36),
                      topEnd: Radius.circular(36),
                      bottomStart: Radius.circular(36),
                      bottomEnd: Radius.circular(6),
                    ),
            ),
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: short ? 0 : 18),
            child: Center(
              widthFactor: short ? null : 1,
              heightFactor: 1,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  label,
                  style:
                      (short
                              ? Theme.of(context).textTheme.headlineMedium
                              : Theme.of(context).textTheme.titleMedium)
                          ?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: mornye
                                ? colors.onSurface
                                : colors.onPrimaryContainer,
                          ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
