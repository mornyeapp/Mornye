import 'package:flutter/rendering.dart'
    show
        RenderSliverGrid,
        SliverGridRegularTileLayout,
        SliverMultiBoxAdaptorParentData;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/catalog_track_selection.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/desktop_list_cursor.dart';
import 'package:mornye/widgets/desktop/desktop_selection.dart';
import 'package:mornye/widgets/desktop/list_tab_stop.dart';

/// Moves a cover grid's selection with the keys on a computer: Left and
/// Right by a cell, running on across rows, Up and Down by a row of cells,
/// Home and End to the ends, Shift to grow it. The cells are one Tab stop.
/// Each cell that selects wraps itself in a [DesktopGridCell].
class DesktopGridKeys extends StatefulWidget {
  const DesktopGridKeys({
    super.key,
    required this.order,
    required this.selectedIds,
    required this.onSelect,
    required this.sliver,
    this.isCurrent,
  });

  /// The cells that select, in the order shown; read when a key is pressed.
  final CatalogTrackOrder Function() order;
  final Set<String> selectedIds;
  final void Function(String id, DesktopClick kind, List<String> orderedIds)
  onSelect;

  /// Whether this index is the playing song, which Up and Down start from when
  /// nothing is selected and it shows.
  final bool Function(int index)? isCurrent;

  /// The grid, as a sliver.
  final Widget sliver;

  /// Whether a Material computer gives the grid its keys.
  static bool activeFor(BuildContext context) =>
      isDesktopPlatform && !context.isMornye;

  @override
  State<DesktopGridKeys> createState() => _DesktopGridKeysState();
}

class _DesktopGridKeysState extends State<DesktopGridKeys>
    with DesktopListCursor<DesktopGridKeys> {
  @override
  CatalogTrackOrder get cursorOrder => widget.order();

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
    return moveCursor(
      arrow,
      extend: extend,
      focused: from?.findAncestorWidgetOfExactType<DesktopGridCell>()?.id,
      selected: widget.selectedIds,
      onSelect: widget.onSelect,
      playing: widget.isCurrent,
    );
  }

  @override
  int? cursorStep(DesktopArrow arrow, int at, int last) {
    if (arrow == DesktopArrow.left || arrow == DesktopArrow.right) {
      final rtl = Directionality.of(context) == TextDirection.rtl;
      final forward = (arrow == DesktopArrow.right) != rtl;
      return (at + (forward ? 1 : -1)).clamp(0, last);
    }
    // Account for leading cells that do not select, and for the live width.
    final positions = cursorOrder.positions;
    for (final MapEntry(key: id, value: cell) in cursorItems.entries) {
      final box = cursorBox(cell);
      final index = positions[id];
      if (box == null || index == null) continue;
      final found = _gridOf(box);
      if (found == null) continue;
      final (grid, _, gridIndex) = found;
      final layout = grid.gridDelegate.getLayout(grid.constraints);
      final columns =
          layout is SliverGridRegularTileLayout && layout.crossAxisCount > 0
          ? layout.crossAxisCount
          : 1;
      if (arrow == DesktopArrow.up) return at < columns ? at : at - columns;
      final first = gridIndex - index;
      return (first + at) ~/ columns == (first + last) ~/ columns
          ? at
          : (at + columns).clamp(0, last);
    }
    return null;
  }

  BuildContext? _cellOf(BuildContext control) {
    final cell = control.findAncestorStateOfType<_DesktopGridCellState>();
    return cell?._grid == this ? cell!.context : null;
  }

  @override
  (double, double?)? cursorGeometry(RenderBox box, int at, int to) {
    final found = _gridOf(box);
    if (found == null) return null;
    final (grid, child, gridIndex) = found;
    final layout = grid.gridDelegate.getLayout(grid.constraints);
    final here = layout.getGeometryForChildIndex(gridIndex);
    final there = layout.getGeometryForChildIndex(gridIndex + to - at);
    final inset = box.localToGlobal(Offset.zero, ancestor: child).dy;
    return (
      there.scrollOffset - here.scrollOffset - inset,
      there.mainAxisExtent,
    );
  }

  @override
  Widget build(BuildContext context) {
    final active = DesktopGridKeys.activeFor(context);
    claimArrows(active, _move);
    if (!active) return widget.sliver;
    return _GridKeysScope(
      state: this,
      child: ListTabStop(
        itemOf: _cellOf,
        entry: () => cursorTabEntry(widget.selectedIds),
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
    if (grid != null && identical(grid.cursorItems[_id], context)) {
      grid.cursorItems.remove(_id);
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
    grid?.cursorItems[widget.id] = context;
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
      onPointerDown: (_) => grid.cursorId = widget.id,
      child: widget.child,
    );
  }
}
