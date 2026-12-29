import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// Bars of a chart, from one to another.
typedef BarSpan = ({int from, int to});

/// What is chosen in the chart: kept by a click, a drag or the keys, shown
/// while the pointer is on it, or held while its menu is open. The figure,
/// the chart and the lists all follow it.
class DeskChoice extends ChangeNotifier {
  int _last = 0;
  BarSpan? _kept;
  BarSpan? _held;
  int? _pointed;
  int _anchor = 0;
  int _end = 0;
  bool _dragging = false;
  bool _comparing = false;
  bool _keepsComparing = false;

  /// The last bar that can be chosen: none after today can.
  int get last => _last;

  BarSpan? get kept => _kept;

  /// The bar under the pointer.
  int? get pointed => _pointed;

  bool get dragging => _dragging;

  /// Whether the period before is laid over the bars.
  bool get comparing => _comparing || _keepsComparing;

  bool get keepsComparing => _keepsComparing;

  /// What the page speaks about, or null for the whole window.
  BarSpan? get shown =>
      _held ??
      _kept ??
      (_pointed == null ? null : (from: _pointed!, to: _pointed!));

  /// The one bar that is kept, or null.
  int? get single => switch (_kept) {
    (:final from, :final to) when from == to => from,
    _ => null,
  };

  void _set(VoidCallback change) {
    final before = (
      _kept,
      _held,
      _pointed,
      _dragging,
      _comparing,
      _keepsComparing,
    );
    change();
    final after = (
      _kept,
      _held,
      _pointed,
      _dragging,
      _comparing,
      _keepsComparing,
    );
    if (before != after) notifyListeners();
  }

  /// Starts over in a window whose last bar with days in the past is [last].
  void reset(int last) => _set(() {
    _last = math.max(0, last);
    _kept = _held = _pointed = null;
    _dragging = _comparing = _keepsComparing = false;
  });

  void point(int? bar) =>
      _set(() => _pointed = bar == null || bar > _last ? null : bar);

  /// Keeps the bars from [anchor], where the span started, to [end].
  void keep(int anchor, [int? end]) => _set(() {
    _anchor = anchor.clamp(0, _last);
    _end = (end ?? anchor).clamp(0, _last);
    _kept = (from: math.min(_anchor, _end), to: math.max(_anchor, _end));
  });

  void restore(BarSpan? kept) => _set(() => _kept = kept);

  void letGo() => _set(() => _kept = null);

  void drag(bool dragging) => _set(() => _dragging = dragging);

  void hold(BarSpan? span) => _set(() => _held = span);

  /// An arrow key: moves on by [by], or widens the span to there.
  void step(int by, {bool widen = false}) {
    if (_kept == null) {
      final from = _pointed;
      keep(from == null ? (by > 0 ? 0 : _last) : from + by);
    } else if (widen) {
      keep(_anchor, _end + by);
    } else {
      keep(_end + by);
    }
  }

  void compare(bool comparing) => _set(() => _comparing = comparing);

  void keepComparing(bool keeps) => _set(() {
    _keepsComparing = keeps;
    if (!keeps) _comparing = false;
  });
}
