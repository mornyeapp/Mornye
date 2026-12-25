import 'package:flutter/rendering.dart' show RenderSliver;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/catalog_track_selection.dart';
import 'package:mornye/widgets/desktop/clear_of_bars.dart';
import 'package:mornye/widgets/desktop/desktop_selection.dart';

/// Keyboard selection for desktop song tables and cover grids. Only mounted
/// items need contexts. The immutable display order supplies all positions.
mixin DesktopListCursor<T extends StatefulWidget> on State<T> {
  CatalogTrackOrder get cursorOrder;
  final cursorItems = <String, BuildContext>{};
  String? cursorId;
  String? _revealId;
  VoidCallback? _release;

  void claimArrows(bool active, DesktopArrowHandler move) {
    if (active == (_release != null)) return;
    _release?.call();
    _release = active
        ? DesktopListScope.markArrows(context, move) ?? () {}
        : null;
  }

  @override
  void dispose() {
    _release?.call();
    super.dispose();
  }

  RenderBox? cursorBox(BuildContext item) {
    final box = item.mounted ? item.findRenderObject() : null;
    return box is RenderBox && box.attached && box.hasSize ? box : null;
  }

  int? _firstPosition(Iterable<String> ids) {
    final positions = cursorOrder.positions;
    int? first;
    for (final id in ids) {
      final index = positions[id];
      if (index == 0) return index;
      if (index != null && (first == null || index < first)) first = index;
    }
    return first;
  }

  /// Start on the last item reached, the playing song or the first visible
  /// item. A bar can cover a mounted item even inside the viewport.
  String? _start(bool Function(int index)? playing) {
    final positions = cursorOrder.positions;
    String? current;
    String? first;
    var firstIndex = cursorOrder.length;
    for (final MapEntry(key: id, value: item) in cursorItems.entries) {
      final index = positions[id];
      final box = cursorBox(item);
      if (index == null || box == null) continue;
      final center = box.localToGlobal(box.size.center(Offset.zero));
      if (!clickReaches(item, box, center)) continue;
      if (id == cursorId) return id;
      if (playing?.call(index) ?? false) current = id;
      if (index < firstIndex) {
        firstIndex = index;
        first = id;
      }
    }
    return current ?? first;
  }

  BuildContext? cursorTabEntry(Set<String> selected) {
    final first = _firstPosition(
      cursorItems.keys.where(
        (id) => selected.contains(id) && cursorBox(cursorItems[id]!) != null,
      ),
    );
    return cursorItems[first == null ? _start(null) : cursorOrder[first]];
  }

  /// Tables advance one row. A grid supplies its step from its live layout.
  int? cursorStep(DesktopArrow arrow, int at, int last) =>
      (at + (arrow == DesktopArrow.up ? -1 : 1)).clamp(0, last);

  bool moveCursor(
    DesktopArrow arrow, {
    required bool extend,
    required String? focused,
    required Set<String> selected,
    required void Function(String, DesktopClick, List<String>) onSelect,
    required bool Function(int index)? playing,
  }) {
    final ids = cursorOrder;
    if (ids.isEmpty) return false;
    final cursor = ids.positions[cursorId];
    final first = cursor != null && selected.contains(cursorId)
        ? cursor
        : _firstPosition(selected);
    final at = cursor ?? first;
    final last = ids.length - 1;
    final String id;
    if (first == null &&
        arrow != DesktopArrow.home &&
        arrow != DesktopArrow.end) {
      final start = ids.positions.containsKey(focused)
          ? focused
          : _start(playing);
      if (start == null) return false;
      id = start;
      onSelect(id, DesktopClick.replace, ids);
    } else {
      final to = switch (arrow) {
        DesktopArrow.home => 0,
        DesktopArrow.end => last,
        _ => cursorStep(arrow, at!, last),
      };
      if (to == null) return false;
      if (extend && at != null && selected.isEmpty) {
        onSelect(ids[at], DesktopClick.replace, ids);
      }
      id = ids[to];
      onSelect(
        id,
        extend && at != null ? DesktopClick.extend : DesktopClick.replace,
        ids,
      );
    }
    cursorId = id;
    if (arrow == DesktopArrow.home) scrollListsToStart(context);
    if (_revealId == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(0));
    }
    _revealId = id;
    return true;
  }

  double get cursorHeaderHeight => 0;

  /// Offset and height of the item [to] relative to the mounted one [at].
  (double, double?)? cursorGeometry(RenderBox box, int at, int to) =>
      ((to - at) * box.size.height, null);

  void _reveal(int pass) {
    final id = _revealId;
    if (!mounted || id == null) return;
    final positions = cursorOrder.positions;
    final to = positions[id];
    _revealId = null;
    if (to == null) return;
    // Prefer the item itself, then measure from one nearby built item.
    for (final builtId in [id].followedBy(cursorItems.keys)) {
      final item = cursorItems[builtId];
      final at = positions[builtId];
      if (item == null || at == null) continue;
      final box = cursorBox(item);
      if (box == null) continue;
      final viewport = verticalViewportOf(box);
      if (viewport == null) return;
      RenderObject? sliver = box;
      while (sliver != null && sliver.parent != viewport) {
        sliver = sliver.parent;
      }
      if (sliver is! RenderSliver) return;
      final geometry = cursorGeometry(box, at, to);
      if (geometry == null) return;
      final shown = scrollClearOfBars(
        item,
        offset: geometry.$1,
        height: geometry.$2,
        topRoom: sliver.constraints.overlap + cursorHeaderHeight,
      );
      // Wait for the target to mount or the selection bar to make room.
      if ((builtId != id || !shown) && pass < 4) {
        _revealId = id;
        WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(pass + 1));
      }
      return;
    }
  }
}
