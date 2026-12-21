import 'package:flutter/rendering.dart'
    show
        RenderSliver,
        RenderSliverGrid,
        SliverGridRegularTileLayout,
        SliverMultiBoxAdaptorParentData;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/clear_of_bars.dart';
import 'package:mornye/widgets/desktop/desktop_selection.dart';
import 'package:mornye/widgets/desktop/list_tab_stop.dart';

/// Moves a cover grid's selection with the keys on a computer: Left and
/// Right by a cell, running on across rows, Up and Down by a row of cells,
/// Home and End to the ends, Shift to grow it. The cells are one Tab stop.
/// Each cell that selects wraps itself in a [DesktopGridCell].
class DesktopGridKeys extends StatefulWidget {
  const DesktopGridKeys({
    super.key,
    required this.orderedIds,
    required this.selectedIds,
    required this.onSelect,
    required this.sliver,
    this.isCurrent,
  });

  /// The cells that select, in the order shown; read when a key is pressed.
  final List<String> Function() orderedIds;
  final Set<String> selectedIds;
  final void Function(String id, DesktopClick kind, List<String> orderedIds)
  onSelect;

  /// Whether [id] is the playing song, which Up and Down start from when
  /// nothing is selected and it shows.
  final bool Function(String id)? isCurrent;

  /// The grid, as a sliver.
  final Widget sliver;

  /// Whether a Material computer gives the grid its keys.
  static bool activeFor(BuildContext context) =>
      isDesktopPlatform && !context.isMornye;

  @override
  State<DesktopGridKeys> createState() => _DesktopGridKeysState();
}

class _DesktopGridKeysState extends State<DesktopGridKeys> {
  final _cells = <String, BuildContext>{};
  VoidCallback? _release;
  String? _cursorId;
  String? _revealId;

  void _claim(bool active) {
    if (active == (_release != null)) return;
    _release?.call();
    _release = active
        ? DesktopListScope.markArrows(context, _move) ?? () {}
        : null;
  }

  @override
  void dispose() {
    _release?.call();
    super.dispose();
  }

  RenderBox? _boxOf(BuildContext cell) {
    final box = cell.mounted ? cell.findRenderObject() : null;
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box;
  }

  /// The grid holding [box], its child that holds [box], and that child's
  /// index in the grid.
  (RenderSliverGrid, RenderBox, int)? _gridOf(RenderBox box) {
    RenderObject child = box;
    for (var parent = child.parent; parent != null; parent = parent.parent) {
      if (parent is RenderSliverGrid) {
        final data = child.parentData;
        if (child is! RenderBox ||
            data is! SliverMultiBoxAdaptorParentData ||
            data.index == null) {
          return null;
        }
        return (parent, child, data.index!);
      }
      child = parent;
    }
    return null;
  }

  bool _move(DesktopArrow arrow, {required bool extend, BuildContext? from}) {
    if (!mounted || !DesktopGridKeys.activeFor(context)) return false;
    if (from != null &&
        from.findAncestorStateOfType<_DesktopGridKeysState>() != this) {
      return false;
    }
    final ids = widget.orderedIds();
    if (ids.isEmpty) return false;
    final fromCell = from?.findAncestorWidgetOfExactType<DesktopGridCell>();
    var at = _cursorId == null ? -1 : ids.indexOf(_cursorId!);
    if (at < 0) at = ids.indexWhere(widget.selectedIds.contains);
    final home = arrow == DesktopArrow.home;
    final end = arrow == DesktopArrow.end;
    if (!home && !end && (at < 0 || !ids.any(widget.selectedIds.contains))) {
      final start = _startCell(ids, focused: fromCell?.id);
      if (start == null) return false;
      widget.onSelect(start, DesktopClick.replace, ids);
      _cursorId = start;
      _reveal(start);
      return true;
    }
    final last = ids.length - 1;
    final int to;
    if (home) {
      to = 0;
    } else if (end) {
      to = last;
    } else {
      final layout = _layout(ids);
      if (layout == null) return false;
      final (columns, first) = layout;
      final rtl = Directionality.of(context) == TextDirection.rtl;
      final g = first + at;
      to = switch (arrow) {
        DesktopArrow.left => (rtl ? at + 1 : at - 1).clamp(0, last),
        DesktopArrow.right => (rtl ? at - 1 : at + 1).clamp(0, last),
        // No cell of the grid's own above or below: it stays.
        DesktopArrow.up => g - columns < first ? at : at - columns,
        DesktopArrow.down =>
          g ~/ columns == (first + last) ~/ columns
              ? at
              : (at + columns).clamp(0, last),
        DesktopArrow.home || DesktopArrow.end => at,
      };
    }
    if (extend && at >= 0 && widget.selectedIds.isEmpty) {
      widget.onSelect(ids[at], DesktopClick.replace, ids);
    }
    final id = ids[to];
    widget.onSelect(
      id,
      extend && at >= 0 ? DesktopClick.extend : DesktopClick.replace,
      ids,
    );
    _cursorId = id;
    if (to == 0 && home) scrollListsToStart(context);
    _reveal(id);
    return true;
  }

  /// The grid's columns at its width and the grid index of the first cell
  /// that selects, read from a built cell.
  (int, int)? _layout(List<String> ids) {
    for (final MapEntry(key: id, value: cell) in _cells.entries) {
      final box = _boxOf(cell);
      final index = ids.indexOf(id);
      if (box == null || index < 0) continue;
      final found = _gridOf(box);
      if (found == null) continue;
      final (grid, _, gridIndex) = found;
      final layout = grid.gridDelegate.getLayout(grid.constraints);
      final columns = layout is SliverGridRegularTileLayout
          ? layout.crossAxisCount
          : 1;
      return (columns < 1 ? 1 : columns, gridIndex - index);
    }
    return null;
  }

  /// Where Up and Down start with nothing selected: the [focused] cell, else
  /// the cell clicked or reached last, the playing cell, or the first cell,
  /// each only where it shows.
  String? _startCell(List<String> ids, {String? focused, bool playing = true}) {
    if (focused != null && ids.contains(focused)) return focused;
    String? cursor;
    String? current;
    String? first;
    var firstIndex = ids.length;
    for (final MapEntry(key: id, value: cell) in _cells.entries) {
      final box = _boxOf(cell);
      final index = ids.indexOf(id);
      if (box == null || index < 0) continue;
      final center = box.localToGlobal(box.size.center(Offset.zero));
      if (!clickReaches(cell, box, center)) continue;
      if (id == _cursorId) cursor = id;
      if (playing && (widget.isCurrent?.call(id) ?? false)) current = id;
      if (index < firstIndex) {
        firstIndex = index;
        first = id;
      }
    }
    return cursor ?? current ?? first;
  }

  /// The cell Tab enters the grid on: the first selected one that is built,
  /// else the one reached last or the first one, where it shows.
  BuildContext? _tabEntry() {
    final ids = widget.orderedIds();
    for (final id in ids) {
      if (!widget.selectedIds.contains(id)) continue;
      final cell = _cells[id];
      if (cell != null && _boxOf(cell) != null) return cell;
    }
    return _cells[_startCell(ids, playing: false)];
  }

  BuildContext? _cellOf(BuildContext control) {
    final cell = control.findAncestorStateOfType<_DesktopGridCellState>();
    return cell?._grid == this ? cell!.context : null;
  }

  void _reveal(String id) {
    final pending = _revealId != null;
    _revealId = id;
    if (!pending) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _revealNow(0));
    }
  }

  // Measured from the grid's own layout, from the cell itself or from one
  // that is built; again next frame until the cell is built and shows.
  void _revealNow(int pass) {
    final id = _revealId;
    final ids = widget.orderedIds();
    final to = ids.indexOf(id ?? '');
    final target = _cells[id];
    final measured = [
      if (target != null) MapEntry(id!, target),
      ..._cells.entries,
    ];
    for (final MapEntry(key: builtId, value: cell) in measured) {
      if (!mounted || to < 0) break;
      final box = _boxOf(cell);
      final at = ids.indexOf(builtId);
      if (box == null || at < 0) continue;
      final found = _gridOf(box);
      final viewport = verticalViewportOf(box);
      if (found == null || viewport == null) break;
      final (grid, child, gridIndex) = found;
      final layout = grid.gridDelegate.getLayout(grid.constraints);
      final here = layout.getGeometryForChildIndex(gridIndex);
      final there = layout.getGeometryForChildIndex(gridIndex - at + to);
      // The viewport's own child holding the grid.
      RenderObject? sliver = grid;
      while (sliver != null && sliver.parent != viewport) {
        sliver = sliver.parent;
      }
      if (sliver is! RenderSliver) break;
      final inset = box.localToGlobal(Offset.zero, ancestor: child).dy;
      final shown = scrollClearOfBars(
        cell,
        offset: there.scrollOffset - here.scrollOffset - inset,
        height: there.mainAxisExtent,
        topRoom: sliver.constraints.overlap,
      );
      if ((builtId != id || !shown) && pass < 4) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _revealNow(pass + 1),
        );
        return;
      }
      break;
    }
    _revealId = null;
  }

  @override
  Widget build(BuildContext context) {
    final active = DesktopGridKeys.activeFor(context);
    _claim(active);
    if (!active) return widget.sliver;
    return _GridKeysScope(
      state: this,
      child: ListTabStop(
        itemOf: _cellOf,
        entry: _tabEntry,
        child: widget.sliver,
      ),
    );
  }
}

class _GridKeysScope extends InheritedWidget {
  const _GridKeysScope({required this.state, required super.child});

  final _DesktopGridKeysState state;

  @override
  bool updateShouldNotify(_GridKeysScope oldWidget) => state != oldWidget.state;
}

/// A cell of a [DesktopGridKeys] grid, which the keys can select and scroll
/// to. Outside one it adds nothing.
class DesktopGridCell extends StatefulWidget {
  const DesktopGridCell({super.key, required this.id, required this.child});

  final String id;
  final Widget child;

  @override
  State<DesktopGridCell> createState() => _DesktopGridCellState();
}

class _DesktopGridCellState extends State<DesktopGridCell> {
  _DesktopGridKeysState? _grid;
  String? _id;

  void _forget() {
    final grid = _grid;
    if (grid != null && identical(grid._cells[_id], context)) {
      grid._cells.remove(_id);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _register(
      context.dependOnInheritedWidgetOfExactType<_GridKeysScope>()?.state,
    );
  }

  @override
  void didUpdateWidget(covariant DesktopGridCell oldWidget) {
    super.didUpdateWidget(oldWidget);
    _register(_grid);
  }

  void _register(_DesktopGridKeysState? grid) {
    if (grid == _grid && widget.id == _id) return;
    _forget();
    _grid = grid;
    _id = widget.id;
    grid?._cells[widget.id] = context;
  }

  @override
  void dispose() {
    _forget();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final grid = _grid;
    if (grid == null) return widget.child;
    // A click starts the keys from this cell.
    return Listener(
      onPointerDown: (_) => grid._cursorId = widget.id,
      child: widget.child,
    );
  }
}
