import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Marks a Settings page that a television shows while the remote passes its
/// name. Until the remote goes into it, it may not bring up a question of
/// the system.
class SettingsPreviewScope extends InheritedWidget {
  const SettingsPreviewScope({
    super.key,
    required this.entered,
    required super.child,
  });

  final ValueListenable<bool> entered;

  @override
  bool updateShouldNotify(SettingsPreviewScope oldWidget) =>
      entered != oldWidget.entered;
}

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
    this.groups,
    required super.child,
  });

  /// How many groups the page has laid out so far while its place still
  /// grows and shows none of them. Null there or here means all.
  final ValueListenable<int?>? groups;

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
      oldWidget.groups != groups ||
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
        : SettingsRowEntrance(
            entrance: entrance,
            child: RepaintBoundary(child: child),
          );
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

  double? _delay;
  double _last = 0;
  double _shift = 0;
  bool _visible = false;

  Animation<double> _entrance;
  set entrance(Animation<double> value) {
    if (value == _entrance) return;
    if (attached) {
      _entrance.removeListener(_tick);
      value.addListener(_tick);
    }
    _delay = null;
    _entrance = value;
    _tick();
  }

  void _tick() {
    final now = _entrance.value;
    if (now < _last) _delay = null;
    _last = now;
    // The viewport can keep a row in its accessibility cache without
    // painting it at either end of the entrance.
    if (now >= SettingsRowEntrance.seconds) {
      _setPose(true, 0);
    } else if (now <= (_delay ?? 0)) {
      if (!_visible) return;
      _setPose(false, 0);
    }
    markNeedsPaint();
  }

  void _setPose(bool visible, double shift) {
    if (_visible == visible && (!visible || _shift == shift)) return;
    _visible = visible;
    _shift = shift;
    markNeedsSemanticsUpdate();
  }

  final _layer = LayerHandle<OpacityLayer>();

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _entrance.addListener(_tick);
    _tick();
  }

  @override
  void detach() {
    _entrance.removeListener(_tick);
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

  // Pick the row's beat only once per entrance. The header can expand and
  // the list can scroll underneath it while the row is still coming in.
  double _start() {
    final top = localToGlobal(Offset.zero).dy;
    final row = (top / _rowHeight - 4).clamp(0, _lastRow);
    return row * _stagger;
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    if (_visible) super.visitChildrenForSemantics(visitor);
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!_visible) return false;
    if (_shift == 0) return super.hitTest(result, position: position);
    return result.addWithPaintOffset(
      offset: Offset(0, _shift),
      position: position,
      hitTest: (result, transformed) =>
          super.hitTest(result, position: transformed),
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    if (_shift != 0) transform.translateByDouble(0, _shift, 0, 1);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final time = _entrance.value;
    final shown = time >= SettingsRowEntrance.seconds
        ? 1.0
        : _spring(time - (_delay ??= _start()));
    final alpha = ((shown * 1.3).clamp(0.0, 1.0) * 255).round();
    _setPose(alpha > 0, (1 - shown) * _travel);
    if (!_visible) {
      _layer.layer = null;
      return;
    }
    final moved = _shift == 0 ? offset : offset + Offset(0, _shift);
    if (alpha == 255) {
      _layer.layer = null;
      super.paint(context, moved);
      return;
    }
    _layer.layer = context.pushOpacity(
      moved,
      alpha,
      super.paint,
      oldLayer: _layer.layer,
    );
  }
}
