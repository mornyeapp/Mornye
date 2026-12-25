import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Marks the pages below as parts of a place of Settings: they give their
/// rows to its list and leave their header, drawings and page rows out.
class SettingsPartScope extends InheritedWidget {
  const SettingsPartScope({
    super.key,
    this.entrance,
    this.only,
    this.named,
    this.found,
    this.onRow,
    required super.child,
  });

  /// The seconds since the part came in, for rows that follow each other.
  final Animation<double>? entrance;

  /// The labels of the only rows to show, as a search does.
  final Set<String>? only;

  /// The name the page has above the part, which no label below repeats.
  final String? named;

  /// Hears which rows of [only] the page has.
  final SettingsFoundRows? found;

  /// Leads from a found row to its place.
  final ValueChanged<String>? onRow;

  static SettingsPartScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SettingsPartScope>();

  @override
  bool updateShouldNotify(SettingsPartScope oldWidget) =>
      oldWidget.entrance != entrance ||
      !setEquals(oldWidget.only, only) ||
      oldWidget.named != named ||
      oldWidget.found != found ||
      (oldWidget.onRow == null) != (onRow == null);
}

/// The rows a search asked for that a page has, told by its groups as they
/// are built.
class SettingsFoundRows extends ChangeNotifier {
  final _labels = <String>{};
  bool _telling = false;
  bool _disposed = false;

  bool contains(String label) => _labels.contains(label);

  void add(Iterable<String> labels) {
    var more = false;
    for (final label in labels) {
      if (_labels.add(label)) more = true;
    }
    if (!more || _telling) return;
    _telling = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _telling = false;
      if (!_disposed) notifyListeners();
    });
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Lets a row come in a moment after the one above it.
class SettingsRowEntrance extends SingleChildRenderObjectWidget {
  const SettingsRowEntrance({
    super.key,
    required this.entrance,
    required Widget super.child,
  });

  /// [child] with the entrance of the place it is in, if it has one.
  static Widget of(BuildContext context, Widget child) {
    final entrance = SettingsPartScope.maybeOf(context)?.entrance;
    return entrance == null
        ? child
        : SettingsRowEntrance(entrance: entrance, child: child);
  }

  /// The seconds in which every row on the screen has come in.
  static const double seconds = .9;

  final Animation<double> entrance;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderRowEntrance(entrance);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderObject renderObject,
  ) => (renderObject as _RenderRowEntrance).entrance = entrance;
}

class _RenderRowEntrance extends RenderProxyBox {
  _RenderRowEntrance(this._entrance);

  /// How far below its place a row starts, and how long after the one above.
  static const double _travel = 26;
  static const double _stagger = .028;
  static const double _rowHeight = 64;
  static const int _lastRow = 13;

  Animation<double> _entrance;
  set entrance(Animation<double> value) {
    if (value == _entrance) return;
    if (attached) {
      _entrance.removeListener(markNeedsPaint);
      value.addListener(markNeedsPaint);
    }
    _entrance = value;
    markNeedsPaint();
  }

  final _layer = LayerHandle<OpacityLayer>();

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _entrance.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _entrance.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    _layer.layer = null;
    super.dispose();
  }

  /// A spring let go at 0 toward 1, [t] seconds on.
  static double _spring(double t) {
    if (t <= 0) return 0;
    const rate = 16.1;
    const ratio = .84;
    final wave = rate * math.sqrt(1 - ratio * ratio);
    return 1 -
        math.exp(-ratio * rate * t) *
            (math.cos(wave * t) + ratio * rate / wave * math.sin(wave * t));
  }

  double get _shown {
    if (_entrance.value >= SettingsRowEntrance.seconds) return 1;
    final top = localToGlobal(Offset.zero).dy;
    final row = (top / _rowHeight - 4).clamp(0, _lastRow);
    return _spring(_entrance.value - row * _stagger);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final shown = _shown;
    final opacity = (shown * 1.3).clamp(0.0, 1.0);
    if (opacity == 0) return;
    final moved = offset + Offset(0, (1 - shown) * _travel);
    if (opacity == 1) {
      _layer.layer = null;
      super.paint(context, shown == 1 ? offset : moved);
      return;
    }
    _layer.layer = context.pushOpacity(
      moved,
      (opacity * 255).round(),
      super.paint,
      oldLayer: _layer.layer,
    );
  }
}
