import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/motion/arriving_row.dart'
    show moveListRows, rowRoomMotion;
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;

/// A part a mode puts away and gives back, as the Library's banner and
/// tools while songs are picked: in the Material style it closes its room
/// as a leaving row does, fading out in the first half, and opens it again
/// fading in over the second half, so what is below slides instead of
/// jumping. While put away it keeps what it last showed, takes no touches
/// and is not read out.
///
/// Reduced motion puts it away and back at once. Elsewhere [child] is as
/// it is and the caller leaves it out itself. Nothing ticks at rest; the
/// tree keeps its shape, so [child] keeps its state.
class FoldAway extends StatefulWidget {
  const FoldAway({
    super.key,
    required this.shown,
    required this.child,
    this.keepRoom = false,
  });

  final bool shown;
  final Widget child;

  /// Keeps the room while put away and only fades, so nothing below moves,
  /// as on a computer, where a click starts the mode under the pointer.
  final bool keepRoom;

  @override
  State<FoldAway> createState() => _FoldAwayState();
}

class _FoldAwayState extends State<FoldAway>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    value: widget.shown ? 1 : 0,
  );
  CurvedAnimation? _room;
  // Gone in the first half of a close, back in the second half of an open.
  late final _fade = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.5, 1, curve: Curves.easeOut),
    reverseCurve: const Interval(0.5, 1, curve: Curves.easeIn),
  );
  late Widget _shown = widget.child;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller.isAnimating && !moveListRows(context)) {
      _controller.value = widget.shown ? 1 : 0;
    }
  }

  @override
  void didUpdateWidget(FoldAway oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.shown) _shown = widget.child;
    if (oldWidget.shown == widget.shown) return;
    final room = rowRoomMotion(context);
    if (room.duration == Duration.zero) {
      _controller.value = widget.shown ? 1 : 0;
      return;
    }
    // Keep a single status listener and the active curve across a reversal.
    _room ??= CurvedAnimation(
      parent: _controller,
      curve: room.curve,
      reverseCurve: room.curve.flipped,
    );
    _controller.duration = room.duration;
    if (widget.shown) {
      _controller.forward();
    } else {
      _controller.reverse();
    }
  }

  @override
  void dispose() {
    _room?.dispose();
    _fade.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!materialRefreshedLayout(context)) return widget.child;
    final room = widget.keepRoom
        ? kAlwaysCompleteAnimation
        : _room ?? _controller;
    return IgnorePointer(
      ignoring: !widget.shown,
      child: ExcludeSemantics(
        excluding: !widget.shown,
        child: ExcludeFocus(
          excluding: !widget.shown,
          child: AnimatedBuilder(
            animation: room,
            builder: (context, child) =>
                _Room(open: room.value.clamp(0.0, 1.0), child: child),
            child: FadeTransition(
              opacity: _fade,
              child: TickerMode(enabled: widget.shown, child: _shown),
            ),
          ),
        ),
      ),
    );
  }
}

/// A part of a column that a state brings and takes: folded in and out in
/// the Material style, there or not elsewhere.
List<Widget> foldedPart(
  BuildContext context, {
  required bool shown,
  required Widget Function() part,
}) => [
  if (materialRefreshedLayout(context))
    FoldAway(
      shown: shown,
      // Put away it keeps what it last showed.
      child: shown ? part() : const SizedBox.shrink(),
    )
  else if (shown)
    part(),
];

/// Shows the top [open] part of its child's height, clipped while partly
/// open. Fully open, it lays the child out as if it were not there.
class _Room extends SingleChildRenderObjectWidget {
  const _Room({required this.open, super.child});

  final double open;

  @override
  _RenderRoom createRenderObject(BuildContext context) => _RenderRoom(open);

  @override
  void updateRenderObject(BuildContext context, _RenderRoom renderObject) {
    renderObject.open = open;
  }
}

class _RenderRoom extends RenderProxyBox {
  _RenderRoom(this._open);

  double _open;
  set open(double value) {
    if (value == _open) return;
    _open = value;
    markNeedsLayout();
  }

  final _clip = LayerHandle<ClipRectLayer>();

  BoxConstraints _childConstraints(BoxConstraints constraints) =>
      _open >= 1 ? constraints : constraints.copyWith(minHeight: 0);

  Size _sizeFor(BoxConstraints constraints, Size child) => _open >= 1
      ? child
      : constraints.constrain(Size(child.width, child.height * _open));

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final child = this.child;
    if (child == null) return constraints.smallest;
    return _sizeFor(
      constraints,
      child.getDryLayout(_childConstraints(constraints)),
    );
  }

  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      size = constraints.smallest;
      return;
    }
    child.layout(_childConstraints(constraints), parentUsesSize: true);
    size = _sizeFor(constraints, child.size);
  }

  @override
  double computeMinIntrinsicHeight(double width) =>
      super.computeMinIntrinsicHeight(width) * _open;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      super.computeMaxIntrinsicHeight(width) * _open;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_open <= 0) {
      _clip.layer = null;
      return;
    }
    if (_open >= 1) {
      _clip.layer = null;
      super.paint(context, offset);
      return;
    }
    _clip.layer = context.pushClipRect(
      needsCompositing,
      offset,
      Offset.zero & size,
      super.paint,
      oldLayer: _clip.layer,
    );
  }

  @override
  void dispose() {
    _clip.layer = null;
    super.dispose();
  }
}
