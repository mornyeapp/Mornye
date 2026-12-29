import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/theme/app_motion.dart' show MotionPace;

/// What moves in the song table beside a cover: the row that plays is taller
/// than the others and its fill slides on to the next song, as the highlight
/// does under the pointer.
class TrackTableStage extends ChangeNotifier {
  TrackTableStage(TickerProvider vsync) {
    _ticker = vsync.createTicker(_tick);
  }

  late final Ticker _ticker;
  Duration _last = Duration.zero;

  /// Whether movements jump to their end.
  bool still = false;

  /// Repaints the fills without laying the rows out again.
  Listenable get paints => _paints;
  final _paints = _Repaint();

  /// The row that shows the player.
  final holder = ValueNotifier<String?>(null);

  double _row = 46;
  double _tall = 70;
  Map<String, int> _positions = const {};

  /// Rows on screen whose song is the current one. The same song can stand
  /// in a list twice; only one of them shows the player.
  final _current = <String, Color>{};
  final _mounted = <String>{};

  final _growth = <String, StageSpring>{};
  final _fills = <_Fill>[];
  _Fill? _pointed;

  /// Counts the changes to where the rows stand.
  int get version => _version;
  int _version = 0;

  /// How far apart two rows can be for the fill to slide between them.
  static const _near = 8;

  void resize({required double row, required double tall}) {
    if (row == _row && tall == _tall) return;
    _row = row;
    _tall = tall;
    _version++;
  }

  /// The rows stand in another order, or others came or went. What moves is
  /// where it belongs at once.
  void reorder(Map<String, int> positions) {
    if (identical(positions, _positions)) return;
    _positions = positions;
    if (holder.value case final id? when !positions.containsKey(id)) {
      _forget = true;
    }
    _growth.removeWhere(
      (id, spring) => id != holder.value || !positions.containsKey(id),
    );
    for (final spring in _growth.values) {
      spring.jump(spring.target);
    }
    _fills.removeWhere((fill) => fill.id != holder.value);
    for (final fill in _fills) {
      fill.settle();
    }
    if (_pointed case final fill? when !positions.containsKey(fill.id)) {
      _pointed = null;
    }
    _version++;
    if (_forget) _run();
  }

  /// The holder left the list, which the next frame tells the rows.
  bool _forget = false;

  double _grown(String id) =>
      (_tall - _row) * math.max(0, _growth[id]?.value ?? 0);

  double extentOf(int index) {
    for (final id in _growth.keys) {
      if (_positions[id] == index) return _row + _grown(id);
    }
    return _row;
  }

  double offsetOf(int index) {
    var offset = index * _row;
    for (final id in _growth.keys) {
      if ((_positions[id] ?? index) < index) offset += _grown(id);
    }
    return offset;
  }

  /// The row at [offset] from the first one, counting on past the last.
  int indexAt(double offset) {
    var extra = 0.0;
    final grown = [
      for (final id in _growth.keys)
        if (_positions[id] case final index?) (index, _grown(id)),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    for (final (index, more) in grown) {
      final start = index * _row + extra;
      if (offset < start) break;
      if (offset < start + _row + more) return index;
      extra += more;
    }
    return math.max(0, ((offset - extra) / _row).floor());
  }

  /// A row came on screen, in a layout. Returns whether it shows the player.
  void enter(String id, Color? current) {
    _mounted.add(id);
    if (current == null) return;
    _current[id] = current;
    if (holder.value == id) return _tint(id, current);
    if (holder.value != null || _growth.isNotEmpty) return _run();
    // Nothing on screen moves for a row that is only now built.
    _claimed = id;
    _growth[id] = StageSpring(1, stiffness: 300, damping: 1);
    _fills.add(_Fill(id, current)..alpha.jump(1));
    _version++;
    _run();
  }

  String? _claimed;

  bool holds(String id) => holder.value == id || _claimed == id;

  void report(String id, Color? current) {
    final before = _current[id];
    if (before == current) return;
    if (current == null) {
      _current.remove(id);
    } else {
      _current[id] = current;
      if (holds(id)) _tint(id, current);
    }
    _run();
  }

  void leave(String id) {
    _mounted.remove(id);
    _current.remove(id);
    if (_pointed?.id == id) _pointed = null;
  }

  /// Another song plays. A holder out of sight gives the player away here,
  /// as it has no row to tell.
  void songChanged() {
    final id = holder.value;
    if (id == null || _mounted.contains(id)) return;
    _forget = true;
    _run();
  }

  void point(String id, {required bool on}) {
    final pointed = _pointed;
    if (!on) {
      if (pointed?.id != id) return;
      pointed!.alpha.target = 0;
    } else if (pointed == null || pointed.alpha.value < 0.05) {
      _pointed = _Fill(id, null)..alpha.target = 1;
    } else {
      _slide(pointed, id);
      pointed.alpha.target = 1;
    }
    // The player's own fill is mark enough.
    if (on && holds(id)) _pointed!.alpha.target = 0;
    _run();
  }

  void _tint(String id, Color color) {
    for (final fill in _fills) {
      if (fill.id == id) fill.tint(color);
    }
    _run();
  }

  void _slide(_Fill fill, String to) {
    final (top, bottom) = _edges(fill);
    final index = _positions[to] ?? 0;
    final start = offsetOf(index);
    fill
      ..id = to
      ..slide(top - start, bottom - start - extentOf(index));
  }

  (double, double) _edges(_Fill fill) {
    final index = _positions[fill.id] ?? 0;
    final start = offsetOf(index);
    return (start + fill.top, start + extentOf(index) + fill.bottom);
  }

  void _settleHolder() {
    final before = holder.value;
    if (_claimed case final claimed?) {
      _claimed = null;
      holder.value = claimed;
      return;
    }
    if (before != null && _current.containsKey(before)) return;
    final next = _current.keys.firstOrNull;
    if (next == null && before != null && !_forget) {
      // A holder scrolled out of the list keeps its place.
      if (!_mounted.contains(before)) return;
    }
    _forget = false;
    if (next == before) return;
    if (_growth[before] case final growth?) growth.target = 0;
    final fill = _fills.where((fill) => fill.id == before).firstOrNull;
    if (next == null) {
      fill?.alpha.target = 0;
    } else {
      (_growth[next] ??= StageSpring(0, stiffness: 300, damping: 1)).target = 1;
      final from = _positions[before];
      final to = _positions[next];
      final color = _current[next]!;
      if (fill != null &&
          from != null &&
          to != null &&
          (from - to).abs() <= _near) {
        _slide(fill, next);
        fill
          ..alpha.target = 1
          ..tint(color);
      } else {
        fill?.alpha.target = 0;
        _fills.add(_Fill(next, color)..alpha.target = 1);
      }
    }
    holder.value = next;
  }

  void _run() {
    if (_ticker.isActive) return;
    _last = Duration.zero;
    _ticker.start();
  }

  void _tick(Duration elapsed) {
    final passed = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    _settleHolder();
    final seconds = still
        ? double.infinity
        : math.min(passed, 0.05) / MotionPace.timeScale;
    var moved = false;
    for (final spring in _growth.values) {
      if (spring.isResting) continue;
      spring.step(seconds);
      moved = true;
    }
    _growth.removeWhere((_, spring) => spring.isResting && spring.value == 0);
    var resting = true;
    for (final fill in [..._fills, ?_pointed]) {
      fill.step(seconds);
      resting = resting && fill.isResting;
    }
    _fills.removeWhere((fill) => fill.isGone);
    if (_pointed?.isGone ?? false) _pointed = null;
    if (moved) {
      _version++;
      notifyListeners();
    }
    _paints.notify();
    if (resting && _growth.values.every((spring) => spring.isResting)) {
      _ticker.stop();
    }
  }

  /// Paints the fills under the rows, whose first starts at [origin].
  void paint(Canvas canvas, Offset origin, double width, StageLook look) {
    void draw(_Fill fill, Color color, double inset, double radius) {
      final (top, bottom) = _edges(fill);
      final alpha = fill.alpha.value.clamp(0.0, 1.0);
      if (alpha == 0 || bottom <= top) return;
      canvas.drawRRect(
        RRect.fromLTRBR(
          origin.dx + inset,
          origin.dy + top + (inset > 0 ? 1 : 0),
          origin.dx + width - inset,
          origin.dy + bottom - (inset > 0 ? 1 : 0),
          Radius.circular(radius),
        ),
        Paint()..color = color.withValues(alpha: color.a * alpha),
      );
    }

    for (final fill in _fills) {
      draw(fill, fill.color!, 0, look.radius);
    }
    if (_pointed case final fill?) {
      draw(fill, look.pointed, look.inset, look.radius - look.inset);
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _paints.dispose();
    holder.dispose();
    super.dispose();
  }
}

class _Repaint extends ChangeNotifier {
  void notify() => notifyListeners();
}

/// How the fills look: the corner of the box around the rows, how far the
/// highlight stays inside it, and the highlight's color.
typedef StageLook = ({double radius, double inset, Color pointed});

/// A fill that stands under row [id] once its edges have arrived. The edge
/// ahead runs before the other, so it stretches over the rows it passes.
class _Fill {
  _Fill(this.id, this._to);

  String id;
  final alpha = StageSpring(0, stiffness: 420, damping: 1);

  Color? _from;
  Color? _to;
  final _tone = StageSpring(1, stiffness: 200, damping: 1);

  final _ahead = StageSpring(0, stiffness: 330, damping: 0.9);
  final _behind = StageSpring(0, stiffness: 150, damping: 1);
  bool _down = false;

  double get top => (_down ? _behind : _ahead).value;
  double get bottom => (_down ? _ahead : _behind).value;

  Color? get color =>
      _from == null ? _to : Color.lerp(_from, _to, _tone.value.clamp(0, 1));

  void tint(Color color) {
    if (color == _to) return;
    _from = this.color;
    _to = color;
    _tone
      ..jump(0)
      ..target = 1;
  }

  void slide(double top, double bottom) {
    _down = top < 0;
    _ahead
      ..jump(_down ? bottom : top)
      ..target = 0;
    _behind
      ..jump(_down ? top : bottom)
      ..target = 0;
  }

  void settle() {
    _ahead.jump(0);
    _behind.jump(0);
  }

  void step(double seconds) {
    for (final spring in [alpha, _tone, _ahead, _behind]) {
      spring.step(seconds);
    }
  }

  bool get isResting =>
      alpha.isResting &&
      _tone.isResting &&
      _ahead.isResting &&
      _behind.isResting;

  bool get isGone => alpha.isResting && alpha.value == 0;
}

/// The rows of a table with a [TrackTableStage], as tall as it says.
class SliverStagedRows extends SliverMultiBoxAdaptorWidget {
  const SliverStagedRows({
    super.key,
    required super.delegate,
    required this.stage,
    required this.look,
  });

  final TrackTableStage stage;
  final StageLook look;

  @override
  RenderStagedRows createRenderObject(BuildContext context) => RenderStagedRows(
    childManager: context as SliverMultiBoxAdaptorElement,
    stage: stage,
    look: look,
  );

  @override
  void updateRenderObject(BuildContext context, RenderStagedRows renderObject) {
    renderObject
      ..stage = stage
      ..look = look
      ..laidOutAgain();
  }
}

class RenderStagedRows extends RenderSliverFixedExtentBoxAdaptor {
  RenderStagedRows({
    required super.childManager,
    required TrackTableStage stage,
    required StageLook look,
  }) : _stage = stage,
       _look = look;

  TrackTableStage get stage => _stage;
  TrackTableStage _stage;
  set stage(TrackTableStage value) {
    if (value == _stage) return;
    if (attached) _unfollow();
    _stage = value;
    if (attached) _follow();
    markNeedsLayout();
  }

  StageLook get look => _look;
  StageLook _look;
  set look(StageLook value) {
    if (value == _look) return;
    _look = value;
    markNeedsPaint();
  }

  /// The stage as the rows were last laid out, and the first row that was
  /// mostly in view, whose place on screen a change above it leaves alone.
  int _version = -1;
  (int, double)? _anchor;

  void laidOutAgain() {
    if (_version != stage.version) markNeedsLayout();
  }

  void _follow() {
    stage.addListener(markNeedsLayout);
    stage.paints.addListener(markNeedsPaint);
  }

  void _unfollow() {
    stage.removeListener(markNeedsLayout);
    stage.paints.removeListener(markNeedsPaint);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _follow();
  }

  @override
  void detach() {
    _unfollow();
    super.detach();
  }

  @override
  double? get itemExtent => null;

  @override
  ItemExtentBuilder get itemExtentBuilder =>
      (index, _) =>
          index < childManager.childCount ? stage.extentOf(index) : null;

  @override
  double indexToLayoutOffset(double itemExtent, int index) =>
      stage.offsetOf(index);

  @override
  int getMinChildIndexForScrollOffset(double scrollOffset, double itemExtent) =>
      _indexAt(scrollOffset + precisionErrorTolerance);

  int _indexAt(double offset) =>
      math.max(0, math.min(stage.indexAt(offset), childManager.childCount - 1));

  @override
  int getMaxChildIndexForScrollOffset(double scrollOffset, double itemExtent) =>
      _indexAt(math.max(0, scrollOffset - precisionErrorTolerance));

  @override
  double computeMaxScrollOffset(
    SliverConstraints constraints,
    double itemExtent,
  ) => stage.offsetOf(childManager.childCount);

  @override
  double estimateMaxScrollOffset(
    SliverConstraints constraints, {
    int? firstIndex,
    int? lastIndex,
    double? leadingScrollOffset,
    double? trailingScrollOffset,
  }) => stage.offsetOf(childManager.childCount);

  /// How far the rows in view moved as one above them grew or shrank.
  double _shift() {
    if (_version == stage.version) return 0;
    final (index, offset) = _anchor ?? (0, 0.0);
    return index < childManager.childCount ? stage.offsetOf(index) - offset : 0;
  }

  bool _keepView() {
    final shift = _shift();
    _version = stage.version;
    if (shift.abs() < precisionErrorTolerance) return false;
    _anchor = (_anchor!.$1, _anchor!.$2 + shift);
    geometry = SliverGeometry(scrollOffsetCorrection: shift);
    return true;
  }

  @override
  void performLayout() {
    if (_keepView()) return;
    super.performLayout();
    if (geometry!.scrollOffsetCorrection != null) return;
    // A row built just now can be the one that plays.
    if (_version != stage.version) {
      if (_keepView()) return;
      super.performLayout();
    }
    final top = constraints.scrollOffset + constraints.overlap;
    var index = stage.indexAt(top);
    if (stage.offsetOf(index) + stage.extentOf(index) / 2 < top) index++;
    _anchor = (index, stage.offsetOf(index));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (firstChild != null && geometry!.visible) {
      stage.paint(
        context.canvas,
        offset.translate(0, -constraints.scrollOffset),
        constraints.crossAxisExtent,
        look,
      );
    }
    super.paint(context, offset);
  }
}
