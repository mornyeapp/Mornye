import 'dart:math' as math;

import 'package:flutter/gestures.dart' show HitTestResult;
import 'package:flutter/rendering.dart'
    show RenderAbstractViewport, RenderSliver, RenderViewportBase;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/selection_bottom_bar.dart';

/// Whether a click at [global], a point of [box], reaches it: no bar is
/// drawn over it there.
bool clickReaches(BuildContext context, RenderBox box, Offset global) {
  // The selection bar lets clicks through where it draws nothing, but what
  // lies under its box is covered or faded all the same.
  final barTop = SelectionOverlayHost.barTopOf(context, over: box);
  if (barTop != null && global.dy >= barTop) return false;
  // Past the edges of the list that shows [box], nothing of it shows.
  final Object? list = RenderAbstractViewport.maybeOf(box);
  if (list is RenderBox && list.hasSize) {
    if (!(Offset.zero & list.size).contains(list.globalToLocal(global))) {
      return false;
    }
  }
  final result = HitTestResult();
  WidgetsBinding.instance.hitTestInView(
    result,
    global,
    View.of(context).viewId,
  );
  // The innermost thing hit is [box], inside it, or around it where [box]
  // has nothing to hit, as between a grid's cells; else it lies on top.
  for (final entry in result.path) {
    final hit = entry.target;
    if (hit is! RenderObject) continue;
    for (RenderObject? up = hit; up != null; up = up.parent) {
      if (up == box) return true;
    }
    for (RenderObject? up = box; up != null; up = up.parent) {
      if (up == hit) return true;
    }
    return false;
  }
  return false;
}

/// The run of [viewport] around [from] (its middle by default), in its own
/// coordinates, that a click at [x] reaches: what bars drawn over a list,
/// such as a title, the selection bar or the player bar, leave of it. Null
/// when [from] itself is covered.
(double, double)? openBandOf(
  BuildContext context,
  RenderBox viewport, {
  required double x,
  double? from,
}) {
  final height = viewport.size.height;
  bool reaches(double y) =>
      clickReaches(context, viewport, viewport.localToGlobal(Offset(x, y)));

  // Out from the start in coarse steps, then to the pixel at each edge.
  double edge(double start, double toward) {
    const step = 16.0;
    var inside = start;
    var outside = toward;
    for (var y = start; (y - toward).abs() >= step;) {
      y += toward > start ? step : -step;
      if (!reaches(y)) {
        outside = y;
        break;
      }
      inside = y;
    }
    while ((outside - inside).abs() > 1) {
      final middle = (inside + outside) / 2;
      if (reaches(middle)) {
        inside = middle;
      } else {
        outside = middle;
      }
    }
    return inside;
  }

  final double last = math.max(0, height - 1);
  final start = (from ?? height / 2).clamp(0.0, last);
  if (!reaches(start)) return null;
  return (edge(start, 0), edge(start, height));
}

/// The nearest list around [box] that scrolls up and down, past any shelf
/// that scrolls sideways.
RenderViewportBase? verticalViewportOf(RenderObject box) {
  RenderObject? search = box;
  while (search != null) {
    final found = RenderAbstractViewport.maybeOf(search);
    if (found is! RenderViewportBase) return null;
    if (found.axis == Axis.vertical) return found;
    search = found.parent;
  }
  return null;
}

/// How far down [viewport] the bars pinned above [box] reach, such as a
/// collapsed title. They are part of the list, so a click does not tell.
double pinnedRoomOf(RenderObject box, RenderViewportBase viewport) {
  if (viewport.axisDirection != AxisDirection.down) return 0;
  var room = 0.0;
  // Each sliver around [box] is told how far the bars before it cover it.
  for (var up = box.parent; up != null && up != viewport; up = up.parent) {
    final sliver = up;
    if (sliver is! RenderSliver) continue;
    final overlap = sliver.constraints.overlap;
    if (overlap <= 0) continue;
    final origin = MatrixUtils.transformPoint(
      sliver.getTransformTo(viewport),
      Offset.zero,
    );
    room = math.max(room, origin.dy + overlap);
  }
  return room;
}

/// Scrolls the vertical list around [anchor] so an item shows whole between
/// the bars drawn over the list, [margin] clear of them and below [topRoom]
/// from the list's top. The item is [anchor]'s box, or one [height] tall
/// whose top lies [offset] below [anchor]'s. Returns false when the list
/// could not scroll far enough to show it whole.
bool scrollClearOfBars(
  BuildContext anchor, {
  double offset = 0,
  double? height,
  double topRoom = 0,
  double margin = 0,
}) {
  final box = anchor.mounted ? anchor.findRenderObject() : null;
  if (box is! RenderBox || !box.attached || !box.hasSize) return true;
  final viewport = verticalViewportOf(box);
  final position = Scrollable.maybeOf(anchor, axis: Axis.vertical)?.position;
  if (viewport == null || position == null || !viewport.hasSize) return true;
  final origin = box.localToGlobal(Offset.zero, ancestor: viewport);
  final top = origin.dy + offset;
  final bottom = top + (height ?? box.size.height);
  final double right = math.max(0, viewport.size.width - 1);
  final x = (origin.dx + box.size.width / 2).clamp(0.0, right);
  final (open, shut) =
      openBandOf(anchor, viewport, x: x) ?? (0.0, viewport.size.height);
  final room = math.max(topRoom, pinnedRoomOf(box, viewport));
  final shownTop = math.max(open, room) + margin;
  final shownBottom = math.max(shut - margin, shownTop + bottom - top);
  final shift = bottom > shownBottom
      ? bottom - shownBottom
      : (top < shownTop ? top - shownTop : 0.0);
  if (shift == 0) return true;
  return _scrollBy(anchor, position, shift).abs() <= 0.5;
}

/// Scrolls [position] by [shift] and returns what the lists could not take.
/// The body of a page whose title collapses first scrolls the page, as a
/// wheel does, so the item moves by [shift] and no more.
double _scrollBy(BuildContext anchor, ScrollPosition position, double shift) {
  final page = anchor.findAncestorStateOfType<NestedScrollViewState>();
  if (page != null &&
      page.outerController.hasClients &&
      page.innerController.positions.contains(position)) {
    final outer = page.outerController.position;
    // One offset for both: the page's until its title has collapsed, then
    // the body's beyond it.
    final body = position.pixels - position.minScrollExtent;
    final now = body > 0 ? outer.maxScrollExtent + body : outer.pixels;
    final wanted = now + shift;
    final reached = wanted.clamp(
      outer.minScrollExtent,
      outer.maxScrollExtent +
          position.maxScrollExtent -
          position.minScrollExtent,
    );
    if (reached >= outer.maxScrollExtent) {
      position.jumpTo(
        position.minScrollExtent + reached - outer.maxScrollExtent,
      );
    } else {
      outer.jumpTo(reached);
    }
    return wanted - reached;
  }
  final wanted = position.pixels + shift;
  final target = wanted.clamp(
    position.minScrollExtent,
    position.maxScrollExtent,
  );
  if (target != position.pixels) position.jumpTo(target);
  return wanted - target;
}

/// What bars drawn over the vertical list holding [box] leave of it: null
/// when they cover none of it, else the open run of the list around it as
/// global top and bottom, which is empty when they cover it whole.
(double, double)? openRunAround(BuildContext context, RenderBox box) {
  final size = box.size;
  final viewport = verticalViewportOf(box);
  final pinned = viewport == null ? 0.0 : pinnedRoomOf(box, viewport);
  bool reaches(double y) =>
      clickReaches(context, box, box.localToGlobal(Offset(size.width / 2, y)));
  // Two hits for a control in the clear, which is the usual case.
  final double near = math.min(1, size.height / 2);
  if (reaches(near) && reaches(size.height - near)) {
    return null;
  }
  if (viewport == null || !viewport.hasSize) return null;
  final origin = box.localToGlobal(Offset.zero, ancestor: viewport);
  final double right = math.max(0, viewport.size.width - 1);
  final x = (origin.dx + size.width / 2).clamp(0.0, right);
  for (final y in [
    origin.dy + size.height / 2,
    origin.dy + 1,
    origin.dy + size.height - 1,
  ]) {
    if (y < 0 || y >= viewport.size.height) continue;
    final band = openBandOf(context, viewport, x: x, from: y);
    if (band == null) continue;
    final (open, shut) = band;
    final double top = math.min(math.max(open, pinned), shut);
    return (
      viewport.localToGlobal(Offset(x, top)).dy,
      viewport.localToGlobal(Offset(x, shut)).dy,
    );
  }
  return (0, 0);
}

/// Scrolls every list around [context] to its start, as a wheel scrolled to
/// the top does: a page's title and tools come back into view too.
void scrollListsToStart(BuildContext context) {
  var scrollable = Scrollable.maybeOf(context, axis: Axis.vertical);
  while (scrollable != null) {
    final position = scrollable.position;
    if (position.hasContentDimensions &&
        position.pixels != position.minScrollExtent) {
      position.jumpTo(position.minScrollExtent);
    }
    scrollable = Scrollable.maybeOf(scrollable.context, axis: Axis.vertical);
  }
}
