import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/expressive_navigation_bar.dart';

/// What the floating player and the bar beside it tell each other.
class PlayerBesideBar {
  /// How far the player has come in with its song, 0 to 1.
  final ValueNotifier<double> open = ValueNotifier(0);

  /// How far the player still stands from its place, to the right.
  double offset = 0;

  void dispose() => open.dispose();
}

/// An upright tablet's bottom chrome: the bar and the player on one row.
/// The bar alone stands in the middle. A player comes out from behind its
/// trailing end as the bar moves aside for it, and goes back the same way.
class FloatingChromeRow extends StatefulWidget {
  const FloatingChromeRow({
    super.key,
    required this.barWidth,
    required this.away,
    required this.docked,
    required this.bar,
    required this.player,
  });

  /// The row's side margins: wider than a phone's, as its window is.
  static const double margin = 16;

  /// A player narrower than this has no room for its two lines.
  static const double leastPlayer = 240;

  /// A player narrower than this shows no Next.
  static const double leastPair = 296;

  final double barWidth;

  /// How far a song's row on the page holds the player instead, 0 to 1: the
  /// bar stands in the middle meanwhile.
  final ValueListenable<double> away;

  /// How much of the player shows here, 0 to 1: none while a song's row
  /// holds it or it flies there and back.
  final ValueListenable<double> docked;
  final Widget bar;
  final Widget Function(PlayerBesideBar beside) player;

  /// How a window of [width] shares the row: the bar's width, and whether
  /// the player beside it has room for Next. Null where the two stack as on
  /// a phone.
  static ({double bar, bool next})? fit(
    BuildContext context,
    List<NavigationDestination> destinations, {
    required double width,
  }) {
    final room = width - 2 * margin - FloatingChrome.gap;
    double widthAt(double slot) =>
        FloatingNavigationBar.widthFor(context, destinations, slot: slot);
    // Larger text asks for a wider player: its title has about 100 of it.
    final text = 100 * (MediaQuery.textScalerOf(context).scale(14) / 14 - 1);
    final least = widthAt(48);
    if (room - least < leastPlayer + text) return null;
    final pair = leastPair + text;
    final bar = math.max(least, math.min(widthAt(56), room - pair));
    return (bar: bar, next: room - bar >= pair);
  }

  @override
  State<FloatingChromeRow> createState() => _FloatingChromeRowState();
}

class _FloatingChromeRowState extends State<FloatingChromeRow> {
  final _beside = PlayerBesideBar();

  @override
  void dispose() {
    _beside.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _ChromeRow(
    barWidth: widget.barWidth,
    beside: _beside,
    away: widget.away,
    docked: widget.docked,
    direction: Directionality.of(context),
    bar: widget.bar,
    player: widget.player(_beside),
  );
}

enum _Shape { player, bar }

class _ChromeRow
    extends SlottedMultiChildRenderObjectWidget<_Shape, RenderBox> {
  const _ChromeRow({
    required this.barWidth,
    required this.beside,
    required this.away,
    required this.docked,
    required this.direction,
    required this.bar,
    required this.player,
  });

  final double barWidth;
  final PlayerBesideBar beside;
  final ValueListenable<double> away;
  final ValueListenable<double> docked;
  final TextDirection direction;
  final Widget bar;
  final Widget player;

  @override
  Iterable<_Shape> get slots => _Shape.values;

  @override
  Widget childForSlot(_Shape slot) => slot == _Shape.bar ? bar : player;

  @override
  _RenderChromeRow createRenderObject(BuildContext context) =>
      _RenderChromeRow(barWidth, beside, away, docked, direction);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderChromeRow renderObject,
  ) => renderObject
    ..barWidth = barWidth
    ..away = away
    ..docked = docked
    ..direction = direction;
}

class _RenderChromeRow extends RenderBox
    with SlottedContainerRenderObjectMixin<_Shape, RenderBox> {
  _RenderChromeRow(
    this._barWidth,
    this._beside,
    this._away,
    this._docked,
    this._direction,
  );

  final PlayerBesideBar _beside;

  double _barWidth;
  set barWidth(double value) {
    if (value == _barWidth) return;
    _barWidth = value;
    markNeedsLayout();
  }

  ValueListenable<double> _away;
  set away(ValueListenable<double> value) {
    if (value == _away) return;
    if (attached) {
      _away.removeListener(_move);
      value.addListener(_move);
    }
    _away = value;
    markNeedsLayout();
  }

  ValueListenable<double> _docked;
  set docked(ValueListenable<double> value) {
    if (value == _docked) return;
    if (attached) {
      _docked.removeListener(_move);
      value.addListener(_move);
    }
    _docked = value;
    markNeedsLayout();
  }

  TextDirection _direction;
  set direction(TextDirection value) {
    if (value == _direction) return;
    _direction = value;
    markNeedsLayout();
  }

  RenderBox get _bar => childForSlot(_Shape.bar)!;
  RenderBox get _player => childForSlot(_Shape.player)!;

  /// The bar over the player, which comes out from behind it.
  @override
  Iterable<RenderBox> get children => [
    ?childForSlot(_Shape.player),
    ?childForSlot(_Shape.bar),
  ];

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _beside.open.addListener(_move);
    _away.addListener(_move);
    _docked.addListener(_move);
  }

  @override
  void detach() {
    _beside.open.removeListener(_move);
    _away.removeListener(_move);
    _docked.removeListener(_move);
    super.detach();
  }

  @override
  void performLayout() {
    const margin = FloatingChromeRow.margin;
    final width = constraints.maxWidth;
    final room = math.max(
      0.0,
      width - 2 * margin - _barWidth - FloatingChrome.gap,
    );
    _bar.layout(
      BoxConstraints(minWidth: _barWidth, maxWidth: _barWidth),
      parentUsesSize: true,
    );
    _player.layout(
      BoxConstraints(minWidth: room, maxWidth: room),
      parentUsesSize: true,
    );
    size = constraints.constrain(
      Size(width, math.max(_bar.size.height, _player.size.height)),
    );
    _place();
  }

  void _place() {
    const margin = FloatingChromeRow.margin;
    final open = _beside.open.value.clamp(0.0, 1.0);
    final beside = open * (1 - _away.value.clamp(0.0, 1.0));
    final middle = (size.width - _barWidth) / 2;
    final bar = lerpDouble(middle, margin, beside)!;
    final shown = open * _docked.value.clamp(0.0, 1.0);
    // The player leaves the bar's end a little ahead of the bar itself.
    final out = (shown * 1.4).clamp(0.0, 1.0);
    final behind = FloatingNavigationBar.height + FloatingChrome.gap;
    final late = (middle - margin) * (1 - shown) - behind * (1 - out);
    final player = margin + _barWidth + FloatingChrome.gap + late;
    final rtl = _direction == TextDirection.rtl;
    _beside.offset = rtl ? -late : late;
    void put(RenderBox child, double start) {
      (child.parentData! as BoxParentData).offset = Offset(
        rtl ? size.width - start - child.size.width : start,
        size.height - child.size.height,
      );
    }

    put(_bar, bar);
    put(_player, player);
  }

  /// Only the two offsets change as the bar and the player move.
  void _move() {
    // A new child has no size before the layout that places it.
    if (!hasSize || !_bar.hasSize || !_player.hasSize) return;
    _place();
    markNeedsPaint();
    markNeedsSemanticsUpdate();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final child in children) {
      context.paintChild(
        child,
        offset + (child.parentData! as BoxParentData).offset,
      );
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (final child in [_bar, _player]) {
      final offset = (child.parentData! as BoxParentData).offset;
      final hit = result.addWithPaintOffset(
        offset: offset,
        position: position,
        hitTest: (result, at) => child.hitTest(result, position: at),
      );
      if (hit) return true;
    }
    return false;
  }
}
