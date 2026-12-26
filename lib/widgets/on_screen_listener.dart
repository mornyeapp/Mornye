import 'dart:collection';

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:mornye/utils/adaptive_layout.dart';

/// Tells whether [child] is on the screen as the page around it scrolls, for
/// decoration that should stand still while nobody can see it.
///
/// A box in a page that is not built lazily stays alive when it is scrolled
/// away, and an animation on it would go on asking for frames.
class OnScreenListener extends StatefulWidget {
  const OnScreenListener({
    super.key,
    required this.onChanged,
    required this.child,
  });

  /// Called when [child] leaves the screen and when it is back. It counts as
  /// on screen until the first call.
  final ValueChanged<bool> onChanged;
  final Widget child;

  @override
  State<OnScreenListener> createState() => _OnScreenListenerState();
}

class _OnScreenListenerState extends State<OnScreenListener> {
  late final _across = _AxisWatch(this);
  late final _down = _AxisWatch(this);
  Size _view = Size.zero;
  Size? _paintedSize;
  bool _active = true;
  bool _findLists = true;
  bool _onScreen = true;
  bool _checkScheduled = false;

  // A retained row just beyond the edge can slide back without a paint.
  // Keep a screen of neighbors even if the cache is many screens long.
  bool get _nearby => _across.near(_view.width) && _down.near(_view.height);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // localToGlobal starts at the window. A pane can narrow MediaQuery
    // to exclude a rail while still using that same global origin.
    final pane = MediaQuery.sizeOf(context);
    final view = View.maybeOf(context);
    _view = view == null
        ? pane
        : view.physicalSize /
              (view.devicePixelRatio * AdaptiveUiScale.of(context));
    // A song on a horizontal shelf can also leave with the whole shelf.
    _active = TickerMode.valuesOf(context).enabled;
    _across.follow(
      _active
          ? Scrollable.maybeOf(context, axis: Axis.horizontal)?.position
          : null,
    );
    _down.follow(
      _active
          ? Scrollable.maybeOf(context, axis: Axis.vertical)?.position
          : null,
    );
    _findLists = _active;
    _schedule();
  }

  void _watchLists(RenderBox box) {
    _findLists = false;
    RenderObject child = box;
    while (_across.needsList || _down.needsList) {
      final parent = child.parent;
      if (parent == null) break;
      if (parent is RenderSliverMultiBoxAdaptor && parent.geometry != null) {
        final watch = parent.constraints.axis == Axis.vertical
            ? _down
            : _across;
        if (watch.needsList) {
          watch._slot = child.parentData! as SliverMultiBoxAdaptorParentData;
          watch._list = _SliverRows.add(parent, watch);
        }
      }
      child = parent;
    }
    if (_across.needsList) _across._page!.watchViewport(_across);
    if (_down.needsList) _down._page!.watchViewport(_down);
  }

  void _check({required bool afterLayout}) {
    if (!mounted || !_active) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return;
    if (afterLayout && _findLists) _watchLists(box);
    final at = AdaptiveUiScale.fromWindow(
      context,
      box.localToGlobal(Offset.zero),
    );
    final rect = at & box.size;
    final drawable = rect.isFinite && !rect.isEmpty && !_view.isEmpty;
    final screen = Offset.zero & _view;
    final across = drawable ? _across.clip(screen) : screen;
    final down = drawable ? _down.clip(screen) : screen;
    final visible = across.intersect(down);
    // A kept-alive sliver child temporarily loses its transform. Keep the
    // last edges so the scroll back to its position can wake it up.
    if (afterLayout && rect.isFinite) {
      if (drawable) {
        // The shelf travels with the page. Its vertical bounds cannot tell
        // when the row will cross the stationary edge of the page itself.
        _across.measure(rect.left - across.right, rect.right - across.left);
        _down.measure(rect.top - down.bottom, rect.bottom - down.top);
      } else {
        _across._forget();
        _down._forget();
      }
    }
    final onScreen =
        drawable &&
        visible.isFinite &&
        !visible.isEmpty &&
        rect.overlaps(visible);
    if (afterLayout && (_across._list != null || _down._list != null)) {
      final nearby = drawable && _nearby;
      _across.record(nearby);
      _down.record(nearby);
    }
    if (onScreen == _onScreen) return;
    _onScreen = onScreen;
    widget.onChanged(onScreen);
  }

  void _crossed() {
    if (_checkScheduled) return;
    // A single-child viewport translates immediately. A sliver still has
    // the old constraints until layout, even after a jump to a new offset.
    _schedule();
    if (SchedulerBinding.instance.schedulerPhase !=
        SchedulerPhase.persistentCallbacks) {
      _check(afterLayout: false);
    }
  }

  void _schedule() {
    if (_checkScheduled || !_active) return;
    _checkScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _check(afterLayout: true);
      _checkScheduled = false;
    });
  }

  /// A section above can grow or shrink without a scroll.
  void _painted(Offset at, Size size) {
    // A repaint inside a retained list row can have the same local origin
    // after its whole layer slid into place.
    final retained =
        (_across._list != null || _down._list != null) &&
        at.dx == _across._painted &&
        at.dy == _down._painted;
    final x = _across.moved(at.dx);
    final y = _down.moved(at.dy);
    if (retained || x || y || size != _paintedSize) _schedule();
    _paintedSize = size;
  }

  @override
  void deactivate() {
    _across.follow(null);
    _down.follow(null);
    super.deactivate();
  }

  @override
  Widget build(BuildContext context) => _MoveReporter(
    onAttached: _schedule,
    onPainted: _painted,
    child: widget.child,
  );
}

/// The scroll offsets at which a box enters or leaves the screen on one axis.
class _AxisWatch {
  _AxisWatch(this.row);

  final _OnScreenListenerState row;
  _ScrollEdges? _page;
  _SliverRows? _list;
  SliverMultiBoxAdaptorParentData? _slot;
  double? _layoutOffset;
  (double, double)? _edges;
  double _painted = 0;
  double _offset = 0;

  bool get needsList => _page != null && _list == null;

  bool get shifted => _slot?.layoutOffset != _layoutOffset;

  bool near(double distance) {
    final edges = _edges;
    final page = _page;
    if (edges == null || page == null) return true;
    final pixels = page.position.pixels;
    return edges.$1 < pixels + distance && edges.$2 > pixels - distance;
  }

  void record(bool nearby) {
    final list = _list;
    if (list == null) return;
    _layoutOffset = _slot!.layoutOffset;
    if (nearby) {
      list._nearby.add(this);
    } else {
      list._nearby.remove(this);
    }
  }

  void follow(ScrollPosition? position) {
    if (identical(position, _page?.position)) return;
    _page?.unwatch(this);
    _list?.remove(this);
    _list = null;
    _slot = null;
    // TickerMode can resume while a kept row still has no transform.
    // Unsubscribe while muted, but retain its last known crossing offsets.
    final previous = _edges;
    _forget();
    _page = position == null ? null : _ScrollEdges.of(position);
    _page?.watch(this);
    if (previous != null && (position == null || position.hasPixels)) {
      _edges = previous;
      _page?.add(previous, this);
    }
  }

  void _forget() {
    if (_edges case (final first, final last)) {
      _page
        ?..remove(first, this)
        ..remove(last, this);
      _edges = null;
    }
  }

  Rect clip(Rect screen) {
    final viewport = _page?.position.context.notificationContext
        ?.findRenderObject();
    if (viewport is! RenderBox || !viewport.attached || !viewport.hasSize) {
      return screen;
    }
    final at = AdaptiveUiScale.fromWindow(
      row.context,
      viewport.localToGlobal(Offset.zero),
    );
    return screen.intersect(at & viewport.size);
  }

  void measure(double leading, double trailing) {
    final page = _page;
    if (page == null || !page.position.hasPixels || !(leading < trailing)) {
      return;
    }
    // Keep edges in the scroll position's own coordinates. A cached row
    // can be mirrored without another paint when the locale changes.
    final offset = page.position.pixels;
    // A new result set can reset the position during layout without
    // notifying its listeners. Account for that before the next scroll.
    if (page._last != offset && page._edges.isNotEmpty) page._scroll();
    final edges = page.reversed
        ? (offset - trailing, offset - leading)
        : (offset + leading, offset + trailing);
    if (_edges == edges) return;
    _forget();
    _edges = edges;
    page.add(edges, this);
  }

  void crossed(double from, double to) {
    final (first, last) = _edges!;
    // A long jump can pass a whole row without ever showing it.
    if ((from > first && from < last) != (to > first && to < last)) {
      row._crossed();
    }
  }

  // A scrolling column can paint all its children again, including the ones
  // far away. Ignore the translation already covered by the scroll listener.
  bool moved(double at) {
    final offset = _page?.translation ?? 0;
    final delta = at - _painted;
    final moved = delta != 0 && (delta - offset + _offset).abs() > .0001;
    _painted = at;
    _offset = offset;
    return moved;
  }
}

/// A sliver can reposition cached rows without repainting them or changing
/// its total length. Look for a new layout once per sliver on frames that
/// already run. Scrolling itself, including a changing estimate of the list
/// length, is covered by the position listener.
class _SliverRows {
  _SliverRows(this._sliver, this._pixels)
    : _geometry = _sliver.geometry,
      _constraints = _sliver.constraints;

  static final _all = <RenderSliverMultiBoxAdaptor, _SliverRows>{};
  static bool _pending = false;
  final RenderSliverMultiBoxAdaptor _sliver;
  final _rows = <_AxisWatch>{};
  final _nearby = <_AxisWatch>{};
  SliverGeometry? _geometry;
  SliverConstraints _constraints;
  double _pixels;

  static _SliverRows add(RenderSliverMultiBoxAdaptor sliver, _AxisWatch watch) {
    if (!_pending) {
      _pending = true;
      WidgetsBinding.instance.addPostFrameCallback(_look);
    }
    final rows = _all[sliver] ??= _SliverRows(
      sliver,
      watch._page!.position.pixels,
    );
    rows._rows.add(watch);
    return rows;
  }

  void remove(_AxisWatch watch) {
    _rows.remove(watch);
    _nearby.remove(watch);
    if (_rows.isEmpty) _all.remove(_sliver);
  }

  static void _look(Duration _) {
    _pending = _all.isNotEmpty;
    if (!_pending) return;
    WidgetsBinding.instance.addPostFrameCallback(_look);
    for (final list in _all.values) {
      list._checkLayout();
    }
  }

  void _checkLayout() {
    final geometry = _sliver.geometry;
    final first = _rows.first;
    final pixels = first._page!.position.pixels;
    // A section can resize in the same frame as a scroll. Compare the
    // nearby slots and keep one reference even when all rows are hidden.
    final laidOut = !identical(geometry, _geometry);
    final scrolled = pixels != _pixels;
    _geometry = geometry;
    _pixels = pixels;
    if (!laidOut) return;
    // A header before this sliver or a smaller viewport can hide a row
    // without changing its layout offset inside this sliver.
    final before = _constraints;
    _constraints = _sliver.constraints;
    if (scrolled &&
        _constraints.precedingScrollExtent == before.precedingScrollExtent &&
        _constraints.viewportMainAxisExtent == before.viewportMainAxisExtent &&
        _constraints.crossAxisExtent == before.crossAxisExtent &&
        !first.shifted &&
        !_nearby.any((watch) => watch.shifted)) {
      _nearby.removeWhere((watch) => !watch.row._nearby);
      return;
    }
    for (final watch in _rows) {
      if (!watch.row._checkScheduled) watch.row._check(afterLayout: true);
    }
  }
}

/// One listener per scroll position. Visit only the screen edges crossed
/// since the last notification, even when the page keeps every row alive.
class _ScrollEdges {
  _ScrollEdges(this.position);

  static final _pages = Expando<_ScrollEdges>();
  static _ScrollEdges of(ScrollPosition position) =>
      _pages[position] ??= _ScrollEdges(position);

  final ScrollPosition position;
  final _edges = SplayTreeMap<double, Set<_AxisWatch>>();
  final _columns = <_AxisWatch>{};
  (double, double, double)? _viewport;
  double _last = 0;
  double _longest = 0;

  bool get reversed => axisDirectionIsReversed(position.axisDirection);

  double get translation {
    if (!position.hasPixels) return 0;
    return reversed ? position.pixels : -position.pixels;
  }

  // A sheet can bring the entire viewport on screen without scrolling,
  // resizing or repainting its rows. Check their final positions once,
  // sharing one status listener for the duration of the entrance.
  int _watchers = 0;
  Animation<double>? _entrance;
  Set<_AxisWatch>? _arriving;

  void watch(_AxisWatch watch) {
    if (_watchers++ == 0) {
      final animation = ModalRoute.of(watch.row.context)?.animation;
      if (animation != null && animation.status.isAnimating) {
        _entrance = animation..addStatusListener(_onEntrance);
        _arriving = {};
      }
    }
    _arriving?.add(watch);
  }

  void unwatch(_AxisWatch watch) {
    _columns.remove(watch);
    _arriving?.remove(watch);
    if (--_watchers == 0) _stopWatchingEntrance();
  }

  void _onEntrance(AnimationStatus status) {
    if (status.isAnimating) return;
    if (status.isCompleted) {
      for (final watch in _arriving!) {
        watch.row._schedule();
      }
    }
    _stopWatchingEntrance();
  }

  void _stopWatchingEntrance() {
    _entrance?.removeStatusListener(_onEntrance);
    _entrance = null;
    _arriving = null;
  }

  // A resize or taller header can move an entire retained layer without
  // painting its rows. Check the bounds once per position on frames that
  // already run, as for lazy lists.
  (double, double, double) get _bounds => (
    position.hasViewportDimension ? position.viewportDimension : 0,
    position.hasContentDimensions ? position.minScrollExtent : 0,
    position.hasContentDimensions ? position.maxScrollExtent : 0,
  );

  void watchViewport(_AxisWatch watch) {
    _columns.add(watch);
    if (_viewport != null) return;
    _viewport = _bounds;
    WidgetsBinding.instance.addPostFrameCallback(_checkViewport);
  }

  void _checkViewport(Duration _) {
    if (_columns.isEmpty) {
      _viewport = null;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback(_checkViewport);
    final next = _bounds;
    if (_viewport == next) return;
    _viewport = next;
    for (final watch in _columns) {
      if (!watch.row._checkScheduled) watch.row._check(afterLayout: true);
    }
  }

  void add((double, double) edges, _AxisWatch watch) {
    if (_edges.isEmpty) {
      _last = position.pixels;
      _longest = 0;
      position.addListener(_scroll);
    }
    final (first, last) = edges;
    if (last - first > _longest) _longest = last - first;
    (_edges[first] ??= {}).add(watch);
    (_edges[last] ??= {}).add(watch);
  }

  void remove(double edge, _AxisWatch watch) {
    final group = _edges[edge]!..remove(watch);
    if (group.isEmpty) _edges.remove(edge);
    if (_edges.isEmpty) position.removeListener(_scroll);
  }

  void _scroll() {
    final from = _last;
    final to = _last = position.pixels;
    if (from == to) return;
    // Include both endpoints. A box touching the edge has no visible area.
    double? edge = from < to ? from : to;
    final end = from < to ? to : from;
    // On a long jump, skip the entire stretch where even the longest
    // interval cannot reach either the old or the new screen.
    final left = edge + _longest;
    final right = end - _longest;
    while (edge != null && edge <= end) {
      if (edge > left && edge < right) edge = right;
      final group = _edges[edge];
      if (group != null) {
        for (final watch in group) {
          watch.crossed(from, to);
        }
      }
      edge = _edges.firstKeyAfter(edge);
    }
  }
}

class _MoveReporter extends SingleChildRenderObjectWidget {
  const _MoveReporter({
    required this.onAttached,
    required this.onPainted,
    super.child,
  });

  final VoidCallback onAttached;
  final void Function(Offset, Size) onPainted;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderMoveReporter(onAttached, onPainted);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderMoveReporter renderObject,
  ) {
    renderObject
      ..onAttached = onAttached
      ..onPainted = onPainted;
  }
}

class _RenderMoveReporter extends RenderProxyBox {
  _RenderMoveReporter(this.onAttached, this.onPainted);

  VoidCallback onAttached;
  void Function(Offset, Size) onPainted;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    // A kept tab can return with the previous layer and no new paint.
    onAttached();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    onPainted(offset, size);
  }
}
