import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/player_look_editor.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/look_clock.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/services/look_pictures.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/player_look/look_ground.dart';
import 'package:mornye/widgets/player_look/look_names.dart';
import 'package:mornye/widgets/player_look/look_player.dart';
import 'package:mornye/widgets/player_look/look_timeline.dart';

/// Lies over a player that is put together: a tap chooses a part, a drag
/// moves it, and the round handle at its corner makes it larger and turns
/// it. Everything here is in the units of the player's page.
class LookEditLayer extends StatefulWidget {
  const LookEditLayer({
    super.key,
    required this.editor,
    required this.frame,
    required this.scale,
    required this.radius,
    required this.shown,
    required this.onPick,
    required this.onFixed,
  });

  final PlayerLookEditor editor;
  final LookFrame frame;

  /// How large the page is on the screen, which sets the handles' size.
  final double scale;

  /// Of the page's corners on the screen.
  final double radius;

  /// The part with the outline: the chosen one, or what the open choices
  /// are for.
  final String? shown;

  /// A tap or a drag chose a part, the background, or the whole player.
  final ValueChanged<String?> onPick;

  /// A part was dragged that its layout keeps in place.
  final VoidCallback onFixed;

  @override
  State<LookEditLayer> createState() => _LookEditLayerState();
}

class _LookEditLayerState extends State<LookEditLayer> {
  PlayerLookEditor get _editor => widget.editor;
  LookFrame get _frame => widget.frame;
  final _pointers = <int>{};
  Offset? _down;
  Map<String, LookItem> _caught = const {};
  bool _started = false;
  bool _pinching = false;

  Offset _at(Offset local) => local - _frame.shift;

  bool _isDisc(String? name) =>
      name == LookSlot.cover && _editor.look.art.round ||
      name == LookSlot.clock && _editor.look.clock?.face == LookFace.hands;

  _Mark? _markOf(String? name) {
    final item = _frame.items[name];
    if (name == null || item == null) return null;
    final own = Size(item.w + 10, item.h + 10);
    final (middle, size) = switch (_frame.curve) {
      _ when name != LookSlot.line => (Offset.zero, own),
      final curve? => curve.box,
      // With the times under it.
      _ when _frame.times && !item.standing && item.h <= LookTimeline.large => (
        const Offset(0, 11),
        own + const Offset(0, 22),
      ),
      _ => (Offset.zero, own),
    };
    return _Mark(
      center: Offset(item.cx, item.cy) + middle + _frame.shift,
      size: size,
      turn: item.turn,
      radius: _isDisc(name) ? size.shortestSide / 2 : 12,
    );
  }

  /// The outline of the whole player, which a part's grows out of.
  _Mark _whole(Size page) => _Mark(
    center: page.center(Offset.zero),
    size: (Offset.zero & page).deflate(1.25 / widget.scale).size,
    turn: 0,
    radius: widget.radius / widget.scale,
  );

  /// The round handle: at a corner on the page, or on the edge of a part
  /// larger than the page.
  Offset? _handle(Size page) {
    final name = _editor.selected;
    if (name == null || _editor.isFixed(name)) return null;
    if (name == LookSlot.lock) return null;
    final mark = _markOf(name);
    if (mark == null) return null;
    final disc = _isDisc(name);
    if (!_editor.turns(name)) {
      return disc
          ? mark.center + Offset.fromDirection(math.pi / 4, mark.radius)
          : mark.corner(1, 1);
    }
    final edge = 14 / widget.scale;
    final view = (Offset.zero & page).deflate(edge / 2);
    if (!disc) {
      for (final (x, y) in const [(1, 1), (1, -1), (-1, 1), (-1, -1)]) {
        final corner = mark.corner(x.toDouble(), y.toDouble());
        if (view.contains(corner)) return corner;
      }
    }
    final radius = mark.size.shortestSide / 2;
    for (var i = 0; i < 24; i++) {
      final angle =
          math.pi / 4 +
          (disc ? mark.turn : 0) +
          (i.isOdd ? 1 : -1) * ((i + 1) ~/ 2) * math.pi / 12;
      final at = mark.center + Offset.fromDirection(angle, radius);
      if (view.contains(at)) return at;
    }
    final corner = mark.corner(1, 1);
    return Offset(
      corner.dx.clamp(view.left, view.right),
      corner.dy.clamp(view.top, view.bottom),
    );
  }

  Offset? get _wide =>
      _editor.selected == LookSlot.title && !_editor.isFixed(LookSlot.title)
      ? _markOf(LookSlot.title)?.corner(1, 0)
      : null;

  // Scale reports a new start and end every time the finger count changes.
  // Keep the entire hold together, even if the last finger lifts in place.
  void _touch(PointerEvent event) {
    if (_pointers.isEmpty) {
      _down = event.localPosition;
      _caught = _frame.travelling.isEmpty
          ? const {}
          : Map.of(_frame.travelling);
      _started = false;
      _pinching = event is PointerPanZoomStartEvent;
    } else {
      _pinching = true;
    }
    _pointers.add(event.pointer);
  }

  void _release(PointerEvent event) {
    if (!_pointers.remove(event.pointer)) return;
    if (event is PointerCancelEvent) {
      _started = true;
      _editor.cancelHold();
    } else if (_pointers.isEmpty) {
      _editor.letGo();
    }
  }

  void _start(ScaleStartDetails details, Size page) {
    if (_started) {
      if (details.pointerCount > 1) _editor.restartPinch();
      return;
    }
    _started = true;
    if (_pinching && details.pointerCount == 1) return;
    // On a fast drag the focal point may already be over another part
    // when the recognizer wins the gesture.
    final at = _pinching
        ? details.localFocalPoint
        : _down ?? details.localFocalPoint;
    final near = 26 / widget.scale;
    bool on(Offset? handle) => handle != null && (at - handle).distance < near;
    final selected = _editor.selected;
    final (name, grip) = on(_handle(page))
        ? (selected!, LookGrip.size)
        : on(_wide)
        ? (selected!, LookGrip.wide)
        : (
            _editor.partAt(_at(at), travelling: _caught) ??
                (_editor.look.background == null
                    ? null
                    : PlayerLookEditor.background),
            LookGrip.move,
          );
    if (name == null) return;
    final free = _editor.begin(name, grip, _at(at), visible: _caught[name]);
    widget.onPick(name);
    if (!free) widget.onFixed();
  }

  void _update(ScaleUpdateDetails details, Size page) {
    if (_editor.held == null) return;
    if (details.pointerCount > 1) {
      _pinching = true;
      _editor.pinch(details.scale, details.rotation);
      return;
    }
    // The finger that stays after a pinch does not move the part.
    if (_pinching) return;
    _editor.pull(
      _at(details.localFocalPoint),
      near: 7 / widget.scale,
      spare: _editor.held == PlayerLookEditor.background
          ? _spare(page)
          : Size.zero,
    );
  }

  /// How far the picture behind the player reaches past the page.
  Size _spare(Size page) {
    final background = _editor.look.background;
    final picture = background == null
        ? null
        : LookPictures.instance.peek(background.picture);
    if (background == null || picture == null) return Size.zero;
    final rect = lookPictureRect(
      picture,
      background.copyWith(dx: 0, dy: 0),
      page,
    );
    return Size(rect.width - page.width, rect.height - page.height);
  }

  void _tap(Offset local) {
    final name =
        _editor.partAt(_at(local), travelling: _caught) ??
        (_editor.look.background == null ? null : PlayerLookEditor.background);
    _editor.select(name);
    widget.onPick(name);
  }

  void _wheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final name =
        _editor.partAt(
          _at(event.localPosition),
          travelling: _frame.travelling,
        ) ??
        PlayerLookEditor.background;
    GestureBinding.instance.pointerSignalResolver.register(
      event,
      (_) => _editor.zoom(name, math.exp(-event.scrollDelta.dy * .0016)),
    );
  }

  @override
  Widget build(BuildContext context) {
    // The layer follows the page it lies on.
    _editor
      ..items = _frame.items
      ..letters = _frame.letters
      ..curve = _frame.curve;
    final scheme = Theme.of(context).colorScheme;
    final held = _editor.held != null;
    final still = MaterialMotionScope.reduced(context);
    final motion = AppMotion.spatialFast(
      context,
      const AppMotionSpec(Duration(milliseconds: 220), Curves.easeOutCubic),
    );
    final selected = _editor.selected;
    return LayoutBuilder(
      builder: (context, constraints) {
        final page = constraints.biggest;
        final mark = _markOf(widget.shown) ?? _whole(page);
        return Semantics(
          label: selected != null && LookSlot.all.contains(selected)
              ? context.l10n.lookSlotName(selected)
              : null,
          child: Listener(
            onPointerDown: _touch,
            onPointerUp: _release,
            onPointerCancel: _release,
            onPointerPanZoomStart: _touch,
            onPointerPanZoomEnd: _release,
            onPointerSignal: _wheel,
            child: RawGestureDetector(
              behavior: HitTestBehavior.opaque,
              gestures: {
                TapGestureRecognizer:
                    GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                      TapGestureRecognizer.new,
                      (tap) =>
                          tap.onTapUp = (details) =>
                              _tap(details.localPosition),
                    ),
                ScaleGestureRecognizer:
                    GestureRecognizerFactoryWithHandlers<
                      ScaleGestureRecognizer
                    >(
                      () => ScaleGestureRecognizer(
                        dragStartBehavior: DragStartBehavior.down,
                      ),
                      (scale) => scale
                        ..onStart = ((details) => _start(details, page))
                        ..onUpdate = ((details) => _update(details, page)),
                    ),
              },
              child: TweenAnimationBuilder<_Mark>(
                key: ValueKey(still),
                tween: _MarkTween(end: mark),
                duration: held || still ? Duration.zero : motion.duration,
                curve: motion.curve,
                builder: (context, now, _) => CustomPaint(
                  size: Size.infinite,
                  painter: _MarkPainter(
                    mark: now,
                    handle: now.carried(_handle(page), mark),
                    wide: now.carried(_wide, mark),
                    guides: [
                      for (final (vertical, at) in _editor.guides)
                        (
                          vertical,
                          at + (vertical ? _frame.shift.dx : _frame.shift.dy),
                        ),
                    ],
                    big: held && _editor.grip == LookGrip.size,
                    color: scheme.primary,
                    ground: scheme.surface,
                    unit: 1 / widget.scale,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

@immutable
class _Mark {
  const _Mark({
    required this.center,
    required this.size,
    required this.turn,
    required this.radius,
  });

  final Offset center;
  final Size size;
  final double turn;
  final double radius;

  Offset corner(double x, double y) {
    final dx = x * size.width / 2;
    final dy = y * size.height / 2;
    final cos = math.cos(turn);
    final sin = math.sin(turn);
    return center + Offset(dx * cos - dy * sin, dx * sin + dy * cos);
  }

  /// Where [at], a place on [end], is while this one is on its way there.
  Offset? carried(Offset? at, _Mark end) {
    if (at == null || end.size.isEmpty) return at;
    final away = at - end.center;
    final cos = math.cos(end.turn);
    final sin = math.sin(end.turn);
    return corner(
      (away.dx * cos + away.dy * sin) * 2 / end.size.width,
      (away.dy * cos - away.dx * sin) * 2 / end.size.height,
    );
  }

  static _Mark lerp(_Mark a, _Mark b, double t) => _Mark(
    center: Offset.lerp(a.center, b.center, t)!,
    size: Size.lerp(a.size, b.size, t)!,
    turn: lerpDouble(a.turn, b.turn, t)!,
    radius: math.max(0, lerpDouble(a.radius, b.radius, t)!),
  );

  @override
  bool operator ==(Object other) =>
      other is _Mark &&
      other.center == center &&
      other.size == size &&
      other.turn == turn &&
      other.radius == radius;

  @override
  int get hashCode => Object.hash(center, size, turn, radius);
}

class _MarkTween extends Tween<_Mark> {
  _MarkTween({super.end});

  @override
  _Mark lerp(double t) => _Mark.lerp(begin!, end!, t);
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter({
    required this.mark,
    required this.handle,
    required this.wide,
    required this.guides,
    required this.big,
    required this.color,
    required this.ground,
    required this.unit,
  });

  final _Mark mark;
  final Offset? handle;
  final Offset? wide;
  final List<(bool, double)> guides;
  final bool big;
  final Color color;
  final Color ground;

  /// One point of the screen on the page.
  final double unit;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = color
      ..strokeWidth = 1.5 * unit;
    for (final (vertical, at) in guides) {
      canvas.drawLine(
        vertical ? Offset(at, 0) : Offset(0, at),
        vertical ? Offset(at, size.height) : Offset(size.width, at),
        line,
      );
    }
    canvas
      ..save()
      ..translate(mark.center.dx, mark.center.dy)
      ..rotate(mark.turn)
      ..drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset.zero,
            width: mark.size.width,
            height: mark.size.height,
          ),
          Radius.circular(mark.radius),
        ),
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5 * unit,
      )
      ..restore();
    final edge = Paint()
      ..color = ground
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3 * unit;
    if (handle case final at?) {
      final radius = (big ? 14 : 11) * unit;
      canvas
        ..drawCircle(at, radius, Paint()..color = color)
        ..drawCircle(at, radius, edge);
    }
    if (wide case final at?) {
      final grip = RRect.fromRectAndRadius(
        Rect.fromCenter(center: at, width: 8 * unit, height: 26 * unit),
        Radius.circular(4 * unit),
      );
      canvas
        ..drawRRect(grip, edge)
        ..drawRRect(grip, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_MarkPainter old) =>
      old.mark != mark ||
      old.handle != handle ||
      old.wide != wide ||
      old.guides != guides ||
      old.big != big ||
      old.color != color ||
      old.ground != ground ||
      old.unit != unit;
}
