import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';

/// The change of a Mornye phone's or tablet's chrome into the controls that
/// act on picked items, and back: the page's toolbar buttons give way to
/// Select All and Done, and the tabs to the actions.
///
/// The glass follows [shape] on the Liquid Glass spring. What the bar says
/// changes one after the other, so two sets of glyphs never overlap.
class MornyePickMotion {
  MornyePickMotion(TickerProvider vsync)
    : _controller = AnimationController(vsync: vsync, value: 1);

  final AnimationController _controller;
  bool _picking = false;
  double _fromShape = 0;
  double _fromTabs = 1;
  double _fromActions = 0;
  Curve _curve = Curves.linear;
  double _swapStart = 0;
  double _swapEnd = 0;

  static const _leave = Duration(milliseconds: 100);
  static const _arrive = Duration(milliseconds: 160);

  /// 0 for the page's own chrome, 1 for the picking controls. It passes both
  /// ends a little, as the glass does.
  late final Animation<double> shape = _Part(_controller, () {
    final to = _picking ? 1.0 : 0.0;
    if (_controller.isCompleted) return to;
    return _fromShape + (to - _fromShape) * _curve.transform(_controller.value);
  });

  /// How visible the tabs are.
  late final Animation<double> tabs = _Part(
    _controller,
    () => _picking ? _out(_fromTabs) : _in(_fromTabs),
  );

  /// How visible the picking controls are.
  late final Animation<double> actions = _Part(
    _controller,
    () => _picking ? _in(_fromActions) : _out(_fromActions),
  );

  /// The tab bars on screen that can show the actions, one or none.
  ValueListenable<int> get bars => _bars;
  final _bars = ValueNotifier<int>(0);
  void addBar() => _bars.value++;
  void removeBar() => _bars.value--;

  /// Whether the frame around the page places Select All and Done itself:
  /// a tablet's, whose page may stand beside a sidebar.
  bool framesTitle = false;

  double _out(double from) => _swapStart <= 0
      ? 0
      : from * (1 - Curves.easeOut.transform(_at(0, _swapStart)));

  double _in(double from) => _swapEnd <= _swapStart
      ? 1
      : from + (1 - from) * Curves.easeOut.transform(_at(_swapStart, _swapEnd));

  double _at(double start, double end) =>
      ((_controller.value - start) / (end - start)).clamp(0.0, 1.0);

  /// Turns toward the picking controls or away from them, from wherever the
  /// last change had come to.
  void go({
    required bool picking,
    required bool still,
    VoidCallback? onSettled,
  }) {
    if (picking == _picking && !(still && _controller.isAnimating)) return;
    _fromShape = shape.value;
    _fromTabs = tabs.value;
    _fromActions = actions.value;
    _picking = picking;
    if (still) {
      _swapStart = _swapEnd = 0;
      _controller.value = 1;
      onSettled?.call();
      return;
    }
    final motion = MornyeMotion.glassMorph;
    _curve = motion.curve;
    final whole = motion.duration.inMicroseconds;
    // A reversal may have no outgoing icons at all. Let the visible row
    // respond right away, reserving the full exit for a fully visible row.
    final leaving = picking ? _fromTabs : _fromActions;
    _swapStart = leaving * MotionPace.duration(_leave).inMicroseconds / whole;
    _swapEnd = _swapStart + MotionPace.duration(_arrive).inMicroseconds / whole;
    _controller
      ..duration = motion.duration
      ..forward(from: 0).then((_) {
        if (_picking == picking) onSettled?.call();
      }, onError: (_) {});
  }

  void dispose() {
    _controller.dispose();
    _bars.dispose();
  }
}

class _Part extends Animation<double> with AnimationWithParentMixin<double> {
  _Part(this.parent, this._read);

  @override
  final Animation<double> parent;
  final ValueGetter<double> _read;

  @override
  double get value => _read();
}

/// Tells the pages and the bar under a shell that its chrome shows picking
/// controls, or is changing to or from them.
class MornyePickState extends InheritedWidget {
  const MornyePickState({
    super.key,
    required this.motion,
    required this.picking,
    required super.child,
  });

  final MornyePickMotion motion;

  /// Whether the picking controls are up, or on their way.
  final bool picking;

  static MornyePickState? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MornyePickState>();

  @override
  bool updateShouldNotify(MornyePickState oldWidget) =>
      picking != oldWidget.picking || motion != oldWidget.motion;
}

/// Hands the selection bar down to the tab bar, whose place it takes.
class MornyePickBarContent extends InheritedWidget {
  const MornyePickBarContent({
    super.key,
    required this.bar,
    this.coversTop = false,
    required super.child,
  });

  final Widget? bar;

  /// Whether Select All and Done stand over something the page keeps there.
  final bool coversTop;

  static MornyePickBarContent? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MornyePickBarContent>();

  @override
  bool updateShouldNotify(MornyePickBarContent oldWidget) =>
      bar != oldWidget.bar || coversTop != oldWidget.coversTop;
}

/// The selection bar in the tab bar's place. It alone rebuilds as the
/// selection changes.
class MornyePickBarHost extends StatelessWidget {
  const MornyePickBarHost({super.key});

  @override
  Widget build(BuildContext context) =>
      MornyePickBarContent.maybeOf(context)?.bar ?? const SizedBox.shrink();
}

/// A bar's title, which leaves for the count of picked items. [amount] is how
/// much of it stands in the bar: a large title under the bar stays.
class MornyePickFade extends StatelessWidget {
  const MornyePickFade({super.key, this.amount = 1, required this.child});

  final double amount;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final motion = context
        .getInheritedWidgetOfExactType<MornyePickState>()
        ?.motion;
    if (motion == null) return child;
    return FadeTransition(
      opacity: _Part(
        motion.shape,
        () => (1 - amount * motion.shape.value).clamp(0.0, 1.0),
      ),
      child: child,
    );
  }
}
