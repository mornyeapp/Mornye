import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/motion/arriving_row.dart' show rowRoomMotion;
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;

/// Keeps the rows that just left a list on screen while they close up, so
/// the rows after them slide into the room instead of jumping: the leaving
/// half of [ArrivingRow].
///
/// The list's State holds one, lays out [slots] instead of its own keys,
/// builds each live row through [LeavingRow] and the gone ones from
/// [leavingRow]. Only rows on screen when they leave are kept; a list
/// sorted anew, or with an [identity] changed, takes its keys at once.
class LeavingRows<K> {
  List<K> _slots = const [];
  Object? _identity;
  final _built = <K, LeavingRow<K>>{};
  final _mounted = <K>{};
  final _leaving = <K>{};
  final _gaps = <int>[];
  final _moved = <K, int>{};

  /// The keys to lay out: [keys], with the rows that just left kept where
  /// they stood. Without [animate] it is [keys] as it is.
  /// Set [immutable] for snapshots replaced on every content or order change.
  List<K> slots(
    List<K> keys, {
    required bool animate,
    Object? identity,
    bool immutable = false,
  }) {
    final previous = _slots;
    final sameList = identity == _identity;
    _identity = identity;
    _moved.clear();
    _gaps.clear();
    // Selection and layout rebuilds keep the same live rows. While a
    // removal is in progress, the slots also hold the departing rows.
    if (_built.isEmpty ||
        (immutable && identical(previous, keys) && _leaving.isEmpty)) {
      return _slots = keys;
    }
    // Only built rows can leave on screen. Stop once all are accounted for.
    final missing = _built.keys.toSet();
    for (final key in keys) {
      missing.remove(key);
      if (missing.isEmpty) break;
    }
    for (final key in missing) {
      if (!animate ||
          !sameList ||
          (!_mounted.contains(key) && !_leaving.contains(key))) {
        _built.remove(key);
      }
    }
    _leaving
      ..clear()
      ..addAll(missing.where(_built.containsKey));
    if (_leaving.isEmpty) return _slots = keys;

    // A removal preserves the order of every surviving row. Merge in one
    // pass, dropping offscreen gaps and keeping the closing rows in place.
    final result = <K>[];
    var next = 0;
    for (final key in previous) {
      if (next < keys.length && key == keys[next]) {
        result.add(keys[next++]);
      } else if (_leaving.contains(key)) {
        _gaps.add(result.length);
        result.add(key);
      }
    }
    if (next == keys.length && result.length == next + _leaving.length) {
      return _slots = result;
    }
    // An insertion or reorder takes the new list immediately.
    for (final key in _leaving) {
      _built.remove(key);
    }
    _leaving.clear();
    _gaps.clear();
    return _slots = keys;
  }

  bool isLeaving(K key) => _leaving.contains(key);

  /// Translate a displayed slot into its current song, skipping just the
  /// visible rows still closing instead of indexing the entire playlist.
  int? liveIndex(int slot) {
    var index = slot;
    for (final gap in _gaps) {
      if (gap == slot) return null;
      if (gap > slot) break;
      index--;
    }
    return index;
  }

  /// Where the row keyed [key] stands in [slots], for a sliver list's
  /// `findChildIndexCallback`: rows are found by key, so those after a row
  /// that leaves keep their state.
  int? slotOf(List<K> slots, Key key) {
    if (key is! ValueKey<K>) return null;
    // Slivers ask again for every mounted row even on a selection change.
    // Check the slot it just occupied before searching a reordered list.
    final row = _built[key.value];
    if (row == null) return null;
    final last = row.slot;
    if (last != null && last < slots.length && slots[last] == key.value) {
      return last;
    }
    // A sliver asks about all its children together after reordering.
    // Index only mounted keys, and only when the first one actually moved.
    if (_moved.isEmpty) {
      for (var i = 0; i < slots.length && _moved.length < _built.length; i++) {
        final id = slots[i];
        if (_built.containsKey(id)) _moved[id] = i;
      }
    }
    return _moved[key.value];
  }

  /// The row [key] was last built as, shown while it closes up.
  Widget? leavingRow(K key) => _built[key]?.child;

  void _unmount(LeavingRow<K> row) {
    // A replacement may already have mounted under the same song key.
    final current = _built[row.rowKey];
    if (current != null && !identical(current, row)) return;
    _mounted.remove(row.rowKey);
    if (!_leaving.contains(row.rowKey)) _built.remove(row.rowKey);
  }

  /// Drop all finished rows together on the next build. Call in `setState`.
  void gone(K key) {
    _leaving.remove(key);
    _built.remove(key);
  }
}

/// A row of a [LeavingRows] list. Live, it is [child] as it is and notes
/// that it is on screen; [leaving], it fades out while its room closes and
/// then calls [onGone].
///
/// Only the Material style, at every size but TV, and not under reduced
/// motion; the list then lays out no leaving rows. Nothing ticks at rest.
class LeavingRow<K> extends StatefulWidget {
  const LeavingRow({
    super.key,
    required this.rows,
    required this.rowKey,
    required this.child,
    this.slot,
    this.leaving = false,
    this.onGone,
  });

  final LeavingRows<K> rows;
  final K rowKey;
  final int? slot;
  final bool leaving;
  final VoidCallback? onGone;
  final Widget child;

  /// Builds [rowKey]'s live row through [rows], keeping it to show if it
  /// leaves.
  static Widget live<K>(
    LeavingRows<K> rows,
    K rowKey,
    Widget child, {
    int? slot,
  }) {
    return rows._built[rowKey] = LeavingRow<K>(
      key: ValueKey(rowKey),
      rows: rows,
      rowKey: rowKey,
      slot: slot,
      child: child,
    );
  }

  /// The row [rowKey] closing up, or nothing when it was never built.
  static Widget gone<K>(
    LeavingRows<K> rows,
    K rowKey, {
    required VoidCallback onGone,
  }) => LeavingRow<K>(
    key: ValueKey(rowKey),
    rows: rows,
    rowKey: rowKey,
    leaving: true,
    onGone: onGone,
    child: rows.leavingRow(rowKey) ?? const SizedBox.shrink(),
  );

  @override
  State<LeavingRow<K>> createState() => _LeavingRowState<K>();
}

class _LeavingRowState<K> extends State<LeavingRow<K>>
    with SingleTickerProviderStateMixin {
  static const _still = AppMotionSpec(Duration.zero, Curves.linear);

  AnimationController? _controller;
  Animation<double>? _room;
  Animation<double>? _fade;

  @override
  void initState() {
    super.initState();
    if (!widget.leaving) widget.rows._mounted.add(widget.rowKey);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.leaving) _leave();
  }

  @override
  void didUpdateWidget(LeavingRow<K> oldWidget) {
    super.didUpdateWidget(oldWidget);
    final replaced =
        oldWidget.rowKey != widget.rowKey || oldWidget.rows != widget.rows;
    if (replaced) oldWidget.rows._unmount(oldWidget);
    if (replaced || (oldWidget.leaving && !widget.leaving)) {
      _controller?.stop();
      _room = _fade = null;
      if (!widget.leaving) widget.rows._mounted.add(widget.rowKey);
    }
    if (widget.leaving && (!oldWidget.leaving || replaced)) {
      widget.rows._mounted.remove(widget.rowKey);
      _leave();
    }
  }

  void _leave() {
    if (_room != null) return;
    final room = materialRefreshedLayout(context)
        ? rowRoomMotion(context)
        : _still;
    if (room.duration == Duration.zero) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _gone());
      return;
    }
    // The row fades over the first half, so it is seen going as it closes.
    final fade = AppMotionSpec(room.duration * 0.5, Curves.easeOut);
    final length = room.duration;
    double part(Duration duration) =>
        duration.inMicroseconds / length.inMicroseconds;
    final controller = _controller ??= AnimationController(vsync: this)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) _gone();
      });
    _room = controller.drive(
      _Closing(Interval(0, part(room.duration), curve: room.curve)),
    );
    _fade = controller.drive(
      _Closing(Interval(0, part(fade.duration), curve: fade.curve)),
    );
    controller
      ..duration = length
      ..forward(from: 0);
  }

  void _gone() {
    if (mounted && widget.leaving) widget.onGone?.call();
  }

  @override
  void dispose() {
    if (!widget.leaving) widget.rows._unmount(widget);
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // One shape live and leaving, so the row keeps its state as it goes; at
    // rest it adds no layer. A gone row takes no touch while it closes.
    final room = _room ?? kAlwaysCompleteAnimation;
    return IgnorePointer(
      ignoring: widget.leaving,
      child: FadeTransition(
        opacity: _fade ?? kAlwaysCompleteAnimation,
        child: AnimatedBuilder(
          animation: room,
          builder: (context, child) => ClipRect(
            clipBehavior: room.value < 1 ? Clip.hardEdge : Clip.none,
            child: Align(
              alignment: AlignmentDirectional.topStart,
              widthFactor: 1,
              heightFactor: room.value,
              child: child,
            ),
          ),
          child: widget.child,
        ),
      ),
    );
  }
}

/// From 1 to 0 along [curve], held inside that range where a spring would
/// pass it.
class _Closing extends Animatable<double> {
  _Closing(this.curve);

  final Curve curve;

  @override
  double transform(double t) => (1 - curve.transform(t)).clamp(0.0, 1.0);
}
