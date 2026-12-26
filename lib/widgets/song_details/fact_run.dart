import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mornye/theme/app_motion.dart';

/// One tile of a [FactRun].
class FactCell {
  const FactCell(
    this.id,
    this.child, {
    this.wide = false,
    this.resizesItself = false,
  });

  /// Names the tile, so it is the same one when the facts around it change.
  final Object id;
  final Widget child;

  /// Takes the whole width.
  final bool wide;

  /// Moves its own size over time; the tiles below just follow it.
  final bool resizesItself;
}

/// The facts of one section as a connected run of tiles, [columns] across.
/// A tile with nothing beside it takes the rest of its line. When the facts
/// change, the tiles that stay glide to their places and new ones grow in.
class FactRun extends StatefulWidget {
  const FactRun({super.key, required this.cells, this.columns = 2});

  static const gap = 3.0;
  static const outerRadius = 26.0;
  static const innerRadius = 6.0;

  /// Lands a little past its place, as the page's words do.
  static const Curve curve = Cubic(0.3, 1.35, 0.45, 1);

  final List<FactCell> cells;
  final int columns;

  @override
  State<FactRun> createState() => _FactRunState();
}

class _FactRunState extends State<FactRun> with TickerProviderStateMixin {
  static const _length = Duration(milliseconds: 640);

  late final _move = AnimationController(vsync: this, value: 1);

  /// Fades the tiles of [_leaving] out where they stood.
  late final _leave = AnimationController(vsync: this)
    ..addStatusListener((status) {
      if (status.isCompleted) setState(() => _leaving = const []);
    });
  List<FactCell> _leaving = const [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _move.duration = MotionPace.duration(_length);
    _leave.duration = MotionPace.duration(const Duration(milliseconds: 160));
  }

  @override
  void didUpdateWidget(FactRun oldWidget) {
    super.didUpdateWidget(oldWidget);
    final ids = {for (final cell in widget.cells) cell.id};
    final gone = [
      for (final cell in oldWidget.cells)
        if (!ids.contains(cell.id)) cell,
    ];
    if (gone.isNotEmpty && !MediaQuery.disableAnimationsOf(context)) {
      _leaving = gone;
      _leave.forward(from: 0);
    } else if (_leaving.any((cell) => ids.contains(cell.id))) {
      _leaving = [
        for (final cell in _leaving)
          if (!ids.contains(cell.id)) cell,
      ];
    }
  }

  @override
  void dispose() {
    _move.dispose();
    _leave.dispose();
    super.dispose();
  }

  void _start() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _move.forward(from: 0);
    });
  }

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(FactRun.outerRadius),
    child: _FactGrid(
      columns: widget.columns,
      move: _move,
      leave: _leave,
      onMoved: MediaQuery.disableAnimationsOf(context) ? null : _start,
      textDirection: Directionality.of(context),
      children: [
        for (final cell in widget.cells) _slot(cell),
        for (final cell in _leaving) _slot(cell, leaving: true),
      ],
    ),
  );

  Widget _slot(FactCell cell, {bool leaving = false}) => _FactSlot(
    key: ValueKey(cell.id),
    wide: cell.wide,
    resizesItself: cell.resizesItself,
    leaving: leaving,
    child: cell.child,
  );
}

class _FactSlot extends ParentDataWidget<_FactData> {
  const _FactSlot({
    required super.key,
    required this.wide,
    required this.resizesItself,
    required this.leaving,
    required super.child,
  });

  final bool wide;
  final bool resizesItself;
  final bool leaving;

  @override
  void applyParentData(RenderObject renderObject) {
    final data = renderObject.parentData! as _FactData;
    if (data.wide == wide &&
        data.resizesItself == resizesItself &&
        data.leaving == leaving) {
      return;
    }
    data
      ..wide = wide
      ..resizesItself = resizesItself
      ..leaving = leaving;
    renderObject.parent
      ?..markNeedsLayout()
      ..markNeedsSemanticsUpdate();
  }

  @override
  Type get debugTypicalAncestorWidgetClass => _FactGrid;
}

class _FactData extends ContainerBoxParentData<RenderBox> {
  bool wide = false;
  bool resizesItself = false;

  /// No longer one of the facts: it only fades out where it stood.
  bool leaving = false;

  /// The tile's place, null until it is first laid out.
  Rect? place;

  /// Where it was painted when the last move began.
  Offset from = Offset.zero;

  /// Its turn among the tiles that came with the last change.
  int? arrival;
}

class _FactGrid extends MultiChildRenderObjectWidget {
  const _FactGrid({
    required this.columns,
    required this.move,
    required this.leave,
    required this.onMoved,
    required this.textDirection,
    required super.children,
  });

  final int columns;
  final Animation<double> move;
  final Animation<double> leave;
  final VoidCallback? onMoved;
  final TextDirection textDirection;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderFactGrid(columns, move, leave, onMoved, textDirection);

  @override
  void updateRenderObject(BuildContext context, _RenderFactGrid renderObject) {
    renderObject
      ..columns = columns
      ..onMoved = onMoved
      ..textDirection = textDirection;
  }
}

class _RenderFactGrid extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _FactData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _FactData> {
  _RenderFactGrid(
    this._columns,
    this.clock,
    this.leave,
    this.onMoved,
    this._textDirection,
  );

  final Animation<double> clock;
  final Animation<double> leave;

  /// Starts the clock of a move; null puts every tile in its place at once.
  VoidCallback? onMoved;

  int _columns;
  set columns(int value) {
    if (value == _columns) return;
    _columns = value;
    markNeedsLayout();
  }

  TextDirection _textDirection;
  set textDirection(TextDirection value) {
    if (value == _textDirection) return;
    _textDirection = value;
    markNeedsLayout();
  }

  double? _width;
  double _height = 0;
  double _fromHeight = 0;
  int _count = 0;

  /// A move was found, and its clock starts with the next frame.
  bool _waiting = false;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _FactData) child.parentData = _FactData();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    clock.addListener(_tick);
    leave.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    clock.removeListener(_tick);
    leave.removeListener(markNeedsPaint);
    super.detach();
  }

  void _tick() {
    _waiting = false;
    markNeedsLayout();
  }

  double get _elapsed =>
      _waiting ? 0 : clock.value * _FactRunState._length.inMilliseconds;

  double get _along =>
      FactRun.curve.transform((_elapsed / 460).clamp(0.0, 1.0));

  double _arrived(int turn) => FactRun.curve.transform(
    ((_elapsed - 60 - 26 * math.min(turn, 4)) / 460).clamp(0.0, 1.0),
  );

  /// The tiles of each line, and how many columns the last one takes.
  List<({List<RenderBox> tiles, int lastSpan})> _lines() {
    final lines = <({List<RenderBox> tiles, int lastSpan})>[];
    var line = <RenderBox>[];
    void close() {
      if (line.isEmpty) return;
      lines.add((tiles: line, lastSpan: _columns - line.length + 1));
      line = [];
    }

    for (var child = firstChild; child != null; child = childAfter(child)) {
      final data = child.parentData! as _FactData;
      if (data.leaving) continue;
      if (data.wide) {
        close();
        lines.add((tiles: [child], lastSpan: _columns));
        continue;
      }
      line.add(child);
      if (line.length == _columns) close();
    }
    close();
    return lines;
  }

  List<double> _widths(int tiles, int lastSpan, double width) {
    final column = (width - FactRun.gap * (_columns - 1)) / _columns;
    return [
      for (var i = 0; i < tiles; i++)
        if (i < tiles - 1)
          column
        else
          column * lastSpan + FactRun.gap * (lastSpan - 1),
    ];
  }

  double _tallest(List<RenderBox> tiles, List<double> widths) {
    var tallest = 0.0;
    for (final (index, tile) in tiles.indexed) {
      tallest = math.max(tallest, tile.getMaxIntrinsicHeight(widths[index]));
    }
    return tallest;
  }

  @override
  double computeMinIntrinsicWidth(double height) => 0;

  @override
  double computeMaxIntrinsicWidth(double height) => 0;

  @override
  double computeMinIntrinsicHeight(double width) =>
      computeMaxIntrinsicHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) {
    var height = 0.0;
    for (final (:tiles, :lastSpan) in _lines()) {
      if (height > 0) height += FactRun.gap;
      height += _tallest(tiles, _widths(tiles.length, lastSpan, width));
    }
    return height;
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final stays = _width == null || _width != width || onMoved == null;
    final painted = _heightAt(_along);
    final newcomers = <_FactData>[];
    var count = 0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final data = child.parentData! as _FactData;
      if (data.leaving) {
        child.layout(BoxConstraints.tight(data.place?.size ?? Size.zero));
      } else {
        count++;
      }
    }
    var changed = count != _count;
    var top = 0.0;
    // How far a tile that sizes itself has carried the ones below it.
    var carried = 0.0;
    for (final (:tiles, :lastSpan) in _lines()) {
      if (top > 0) top += FactRun.gap;
      final widths = _widths(tiles.length, lastSpan, width);
      final double tallest;
      if (tiles.length == 1) {
        tiles.single.layout(
          BoxConstraints.tightFor(width: widths.single),
          parentUsesSize: true,
        );
        tallest = tiles.single.size.height;
      } else {
        tallest = _tallest(tiles, widths);
        for (final (index, tile) in tiles.indexed) {
          tile.layout(
            BoxConstraints.tight(Size(widths[index], tallest)),
            parentUsesSize: true,
          );
        }
      }
      var left = 0.0;
      var grown = 0.0;
      for (final (index, tile) in tiles.indexed) {
        final wide = widths[index];
        final data = tile.parentData! as _FactData;
        final x = _textDirection == TextDirection.ltr
            ? left
            : width - left - wide;
        final place = Rect.fromLTWH(x, top, wide, tallest);
        final before = data.place;
        if (before == null) {
          newcomers.add(data);
        } else {
          if (data.resizesItself) grown = tallest - before.height;
          changed |=
              (place.left - before.left).abs() > 0.5 ||
              (place.width - before.width).abs() > 0.5 ||
              (place.top - before.top - carried).abs() > 0.5 ||
              (tallest - before.height - grown).abs() > 0.5;
        }
        data.place = place;
        left += wide + FactRun.gap;
      }
      carried += grown;
      top += tallest;
    }
    _width = width;
    _height = top;
    _count = count;
    if (stays) {
      _fromHeight = top;
      _eachTile((data) {
        data
          ..from = data.place!.topLeft
          ..arrival = null;
      });
    } else if (changed || newcomers.isNotEmpty) {
      _eachTile((data) {
        data
          ..from = data.offset
          ..arrival = null;
      });
      for (final (turn, data) in newcomers.indexed) {
        data.arrival = turn;
      }
      _fromHeight = painted;
      _waiting = true;
      onMoved!();
    }
    final along = _along;
    _eachTile((data) {
      data.offset = data.arrival != null
          ? data.place!.topLeft
          : Offset.lerp(data.from, data.place!.topLeft, along)!;
    });
    size = constraints.constrain(Size(width, _heightAt(along)));
  }

  void _eachTile(void Function(_FactData data) visit) {
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final data = child.parentData! as _FactData;
      if (!data.leaving) visit(data);
    }
  }

  double _heightAt(double along) =>
      math.max(0, _fromHeight + (_height - _fromHeight) * along);

  @override
  void paint(PaintingContext context, Offset offset) {
    // The tiles that leave lie under the ones that take their place.
    final left = ((1 - leave.value) * 255).round();
    for (var child = lastChild; child != null; child = childBefore(child)) {
      final tile = child;
      final data = tile.parentData! as _FactData;
      if (!data.leaving) break;
      if (left == 0) continue;
      context.pushOpacity(
        offset + data.offset,
        left,
        (context, offset) => context.paintChild(tile, offset),
      );
    }
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final tile = child;
      final data = tile.parentData! as _FactData;
      if (data.leaving) break;
      final turn = data.arrival;
      final along = turn == null ? 1.0 : _arrived(turn);
      if (along == 1) {
        context.paintChild(tile, offset + data.offset);
        continue;
      }
      final alpha = (along * 255).round().clamp(0, 255);
      if (alpha == 0) continue;
      final middle = data.offset + tile.size.center(Offset.zero);
      final scale = 0.86 + 0.14 * along;
      context.pushOpacity(offset, alpha, (context, offset) {
        context.pushTransform(
          needsCompositing,
          offset,
          Matrix4.translationValues(middle.dx, middle.dy, 0)
            ..scaleByDouble(scale, scale, 1, 1)
            ..translateByDouble(-middle.dx, -middle.dy, 0, 1),
          (context, offset) => context.paintChild(tile, offset + data.offset),
        );
      });
    }
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    visitChildren((child) {
      if (!(child.parentData! as _FactData).leaving) visitor(child);
    });
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (var child = lastChild; child != null; child = childBefore(child)) {
      final tile = child;
      final data = tile.parentData! as _FactData;
      if (data.leaving) continue;
      final hit = result.addWithPaintOffset(
        offset: data.offset,
        position: position,
        hitTest: (result, position) => tile.hitTest(result, position: position),
      );
      if (hit) return true;
    }
    return false;
  }
}
