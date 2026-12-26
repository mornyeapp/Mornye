import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/collection_hero/hero_scope.dart'
    show collectionListMargin;
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/queue_swipe.dart';
import 'package:mornye/widgets/row_player.dart';
import 'package:mornye/widgets/settings_group.dart' show settingsGroupColor;
import 'package:mornye/widgets/track_card.dart' show CurrentTrackArtworkTheme;

/// The rows of a book or a show. A finger gets a card for each, joined at
/// their inner corners; a computer has them on one box, with a highlight that
/// slides after the pointer.
class SpokenRows extends StatefulWidget {
  const SpokenRows({
    super.key,
    required this.count,
    required this.itemBuilder,
    this.findIndex,
  });

  final int count;
  final NullableIndexedWidgetBuilder itemBuilder;
  final ChildIndexGetter? findIndex;

  static _RowPointer? _pointerOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_PointerScope>()?.pointer;

  @override
  State<SpokenRows> createState() => _SpokenRowsState();
}

class _SpokenRowsState extends State<SpokenRows>
    with SingleTickerProviderStateMixin {
  _RowPointer? _pointer;

  @override
  void dispose() {
    _pointer?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget rows = SliverList.builder(
      itemCount: widget.count,
      itemBuilder: widget.itemBuilder,
      findChildIndexCallback: widget.findIndex,
    );
    if (isDesktopPlatform) {
      final pointer = _pointer ??= _RowPointer(this);
      pointer.still =
          !MaterialMotionScope.allows(context, MaterialMotionTier.mid) ||
          !TickerMode.valuesOf(context).enabled;
      final scheme = Theme.of(context).colorScheme;
      rows = _PointerScope(
        pointer: pointer,
        child: _RowsHighlight(
          pointer: pointer,
          // The M3 hover state layer.
          color: scheme.onSurface.withValues(alpha: .08),
          child: rows,
        ),
      );
    }
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: collectionListMargin),
      sliver: rows,
    );
  }
}

/// Where a row stands in its run, for its corners.
typedef SpokenRowPlace = ({bool first, bool last});

/// One row of [SpokenRows].
class SpokenRow extends StatefulWidget {
  const SpokenRow({
    super.key,
    required this.place,
    required this.height,
    required this.builder,
    this.open = false,
    this.current = false,
    this.selected = false,
    this.player,
    this.onTap,
    this.onLongPress,
    this.onMenu,
    this.onPointed,
    this.queueSwipe,
    this.swipes = true,
  });

  final SpokenRowPlace place;

  /// The least it takes.
  final double height;

  /// Builds what it shows. The pointer rests on it while [hovered].
  final Widget Function(BuildContext context, ValueListenable<bool> hovered)
  builder;

  /// Stands out from the rows around it, as with its notes under it.
  final bool open;

  /// The player plays it, which the row then is wherever it can be.
  final bool current;
  final bool selected;

  /// The row of a computer while it plays.
  final Widget Function(BuildContext context, ValueListenable<bool> hovered)?
  player;

  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final ValueChanged<Offset>? onMenu;
  final ValueChanged<bool>? onPointed;
  final QueueSwipeActions? queueSwipe;
  final bool swipes;

  static const gap = 3.0;
  static const _outer = 26.0;
  static const _inner = 7.0;
  static const _opened = 20.0;

  /// How tall the row of a computer is while it plays.
  static const playerHeight = 78.0;

  @override
  State<SpokenRow> createState() => _SpokenRowState();
}

class _SpokenRowState extends State<SpokenRow> {
  final _hovered = ValueNotifier(false);
  _RowPointer? _pointer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _pointer = SpokenRows._pointerOf(context);
  }

  @override
  void dispose() {
    _hovered.dispose();
    super.dispose();
  }

  void _hover(bool on) {
    if (_hovered.value == on) return;
    _hovered.value = on;
    widget.onPointed?.call(on);
    final box = context.findRenderObject();
    if (box is RenderBox) _pointer?.point(box, on: on);
  }

  @override
  Widget build(BuildContext context) => CurrentTrackArtworkTheme(
    current: widget.current,
    child: Builder(builder: isDesktopPlatform ? _onBox : _card),
  );

  Widget _onBox(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final player = widget.current ? widget.player : null;
    final size = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    final tone = AppMotion.effects(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    final fill = player != null || widget.current && !widget.selected
        ? scheme.primaryContainer
        : widget.selected
        ? scheme.secondaryContainer
        : widget.open
        ? scheme.surfaceContainerHigh
        : scheme.primaryContainer.withValues(alpha: 0);
    return DesktopContextMenuRegion(
      onContextMenu: widget.onMenu,
      child: MouseRegion(
        onEnter: (_) => _hover(true),
        onExit: (_) => _hover(false),
        child: CustomPaint(
          painter: _BoxPainter(widget.place, settingsGroupColor(context)),
          child: AnimatedContainer(
            duration: tone.duration,
            curve: tone.curve,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(_BoxPainter.radius),
            ),
            child: AnimatedSize(
              duration: size.duration,
              curve: size.curve,
              alignment: Alignment.topCenter,
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: widget.onTap,
                  onLongPress: widget.onLongPress,
                  hoverColor: Colors.transparent,
                  child: player != null
                      ? SizedBox(
                          height: SpokenRow.playerHeight,
                          child: player(context, _hovered),
                        )
                      : _least(context),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _least(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(minHeight: widget.height),
    child: widget.builder(context, _hovered),
  );

  Widget _card(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final spatial = AppMotion.spatialFast(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    Radius corner(bool outer) => Radius.circular(
      widget.open
          ? SpokenRow._opened
          : outer
          ? SpokenRow._outer
          : SpokenRow._inner,
    );
    final radius = BorderRadius.vertical(
      top: corner(widget.place.first),
      bottom: corner(widget.place.last),
    );
    final margin = EdgeInsets.only(
      bottom: widget.place.last ? 0 : SpokenRow.gap,
    );
    final rest = settingsGroupColor(context);
    final holds = RowPlayerScope.maybeOf(context) ?? false;
    final color = widget.selected
        ? scheme.secondaryContainer
        : widget.current
        ? scheme.primaryContainer
        : rest;
    final card = Padding(
      padding: margin,
      child: ExpressivePressable.builder(
        tapBounce: false,
        builder: (context, onHighlightChanged) => Material(
          color: color,
          shape: RoundedRectangleBorder(borderRadius: radius),
          animationDuration: spatial.duration,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.onTap,
            onLongPress: widget.onLongPress,
            onHighlightChanged: onHighlightChanged,
            child: _least(context),
          ),
        ),
      ),
    );
    return RowPlayerSlot(
      active: widget.current && holds,
      spoken: true,
      margin: margin,
      restColor: rest,
      restRadius: radius,
      onLongPress: widget.onLongPress,
      child: widget.queueSwipe == null
          ? card
          : QueueSwipe(
              actions: widget.queueSwipe,
              enabled: widget.swipes,
              margin: margin,
              borderRadius: radius,
              child: card,
            ),
    );
  }
}

class _PointerScope extends InheritedWidget {
  const _PointerScope({required this.pointer, required super.child});

  final _RowPointer pointer;

  @override
  bool updateShouldNotify(_PointerScope oldWidget) =>
      pointer != oldWidget.pointer;
}

/// The row under the pointer, and the way of the highlight to it. The edge
/// ahead runs before the other.
class _RowPointer extends ChangeNotifier {
  _RowPointer(TickerProvider vsync) {
    _ticker = vsync.createTicker(_tick);
  }

  late final Ticker _ticker;
  Duration _last = Duration.zero;
  bool _still = false;

  set still(bool value) {
    if (_still == value) return;
    _still = value;
    if (_still && _ticker.isActive) _tick(Duration.zero);
  }

  _RenderRowsHighlight? _ground;
  RenderBox? _box;
  final _alpha = StageSpring(0, stiffness: 420, damping: 1);
  final _ahead = StageSpring(0, stiffness: 330, damping: .9);
  final _behind = StageSpring(0, stiffness: 150, damping: 1);
  late final _springs = [_alpha, _ahead, _behind];
  bool _down = false;

  double get alpha => _alpha.value.clamp(0.0, 1.0);

  void point(RenderBox box, {required bool on}) {
    if (!on) {
      if (_box != box) return;
      _alpha.target = 0;
      _run();
      return;
    }
    final before = _still ? null : edges;
    _box = box;
    final now = before == null ? null : _edgesOf(box);
    if (before != null && now != null && alpha > .05) {
      final top = before.$1 - now.$1;
      final bottom = before.$2 - now.$2;
      _down = top < 0;
      _ahead
        ..jump(_down ? bottom : top)
        ..target = 0;
      _behind
        ..jump(_down ? top : bottom)
        ..target = 0;
    } else {
      _ahead.jump(0);
      _behind.jump(0);
    }
    _alpha.target = 1;
    _run();
  }

  /// The highlight from the top of the first row.
  (double, double)? get edges {
    final box = _box;
    final at = box == null ? null : _edgesOf(box);
    if (at == null) return null;
    return (
      at.$1 + (_down ? _behind : _ahead).value,
      at.$2 + (_down ? _ahead : _behind).value,
    );
  }

  (double, double)? _edgesOf(RenderBox box) {
    final ground = _ground;
    if (ground == null || !box.attached || !box.hasSize) return null;
    final top =
        MatrixUtils.transformPoint(box.getTransformTo(ground), Offset.zero).dy +
        ground.constraints.scrollOffset;
    return (top, top + box.size.height);
  }

  void _run() {
    if (_still) return _tick(Duration.zero);
    if (_ticker.isActive) return;
    _last = Duration.zero;
    _ticker.start();
  }

  void _tick(Duration elapsed) {
    final passed = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    final seconds = _still
        ? double.infinity
        : math.min(passed, 0.05) / MotionPace.timeScale;
    for (final spring in _springs) {
      spring.step(seconds);
    }
    if (_alpha.isResting && _alpha.value == 0) _box = null;
    notifyListeners();
    if (_springs.every((spring) => spring.isResting)) _ticker.stop();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}

/// Paints the share a row of a computer has of the box it stands on.
class _BoxPainter extends CustomPainter {
  _BoxPainter(this.place, this.color);

  static const radius = 22.0;

  final SpokenRowPlace place;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    Radius corner(bool outer) =>
        outer ? const Radius.circular(radius) : Radius.zero;
    canvas.drawRRect(
      RRect.fromLTRBAndCorners(
        0,
        0,
        size.width,
        // Under the next row, which leaves no seam between them.
        size.height + (place.last ? 0 : 1),
        topLeft: corner(place.first),
        topRight: corner(place.first),
        bottomLeft: corner(place.last),
        bottomRight: corner(place.last),
      ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_BoxPainter oldDelegate) =>
      place != oldDelegate.place || color != oldDelegate.color;
}

/// Paints the highlight of the row under the pointer over the rows.
class _RowsHighlight extends SingleChildRenderObjectWidget {
  const _RowsHighlight({
    required this.pointer,
    required this.color,
    required super.child,
  });

  final _RowPointer pointer;
  final Color color;

  @override
  _RenderRowsHighlight createRenderObject(BuildContext context) =>
      _RenderRowsHighlight(pointer, color);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderRowsHighlight renderObject,
  ) => renderObject.color = color;
}

class _RenderRowsHighlight extends RenderProxySliver {
  _RenderRowsHighlight(this.pointer, this._color);

  final _RowPointer pointer;

  // The moving highlight leaves the cover and headers above the list alone.
  @override
  bool get isRepaintBoundary => true;

  Color _color;
  set color(Color value) {
    if (value == _color) return;
    _color = value;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    pointer
      .._ground = this
      ..addListener(markNeedsPaint);
  }

  @override
  void detach() {
    pointer.removeListener(markNeedsPaint);
    if (pointer._ground == this) pointer._ground = null;
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    if (!geometry!.visible) return;
    final alpha = pointer.alpha;
    final edges = alpha == 0 ? null : pointer.edges;
    if (edges == null || edges.$2 <= edges.$1) return;
    final top = offset.dy - constraints.scrollOffset;
    const inset = 4.0;
    context.canvas.drawRRect(
      RRect.fromLTRBR(
        offset.dx + inset,
        top + edges.$1 + 1,
        offset.dx + constraints.crossAxisExtent - inset,
        top + edges.$2 - 1,
        const Radius.circular(_BoxPainter.radius - inset),
      ),
      Paint()..color = _color.withValues(alpha: _color.a * alpha),
    );
  }
}
