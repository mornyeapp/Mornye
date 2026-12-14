import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Smooths visual progress changes without increasing backend polling.
///
/// The first value is shown immediately so restored downloads never animate
/// from zero. Later monotonic increases are interpolated locally, while
/// resets, completion, and disabled animations snap to the authoritative
/// backend value.
class SmoothedProgressScope extends StatefulWidget {
  final double value;
  final bool animate;
  final Duration duration;
  final Curve curve;
  final Widget child;

  const SmoothedProgressScope({
    super.key,
    required this.value,
    required this.child,
    this.animate = true,
    this.duration = const Duration(milliseconds: 900),
    this.curve = Curves.linear,
  });

  static _SmoothedProgressScopeState _stateOf(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<_SmoothedProgressScopeData>();
    assert(scope != null, 'No SmoothedProgressScope found in context');
    return scope!.state;
  }

  static ValueListenable<double> of(BuildContext context) =>
      _stateOf(context)._displayedProgress;

  /// Whole percentages for labels that stay still between rounding steps.
  static ValueListenable<int> percentOf(BuildContext context) =>
      _stateOf(context)._percent;

  @override
  State<SmoothedProgressScope> createState() => _SmoothedProgressScopeState();
}

class _SmoothedProgressScopeState extends State<SmoothedProgressScope>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  late final ValueNotifier<double> _displayedProgress;
  ValueNotifier<int>? _displayedPercent;
  Animation<double>? _animation;

  ValueListenable<int> get _percent => _displayedPercent ??= ValueNotifier(
    (_displayedProgress.value * 100).round(),
  );

  void _display(double progress) {
    _displayedProgress.value = progress;
    _displayedPercent?.value = (progress * 100).round();
  }

  double _normalized(double value) => value.clamp(0.0, 1.0).toDouble();

  AnimationController _ensureController() =>
      _controller ??= AnimationController(
        vsync: this,
        duration: widget.duration,
      )..addListener(_updateDisplayedProgress);

  @override
  void initState() {
    super.initState();
    final initialValue = _normalized(widget.value);
    _displayedProgress = ValueNotifier<double>(initialValue);
  }

  @override
  void didUpdateWidget(covariant SmoothedProgressScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previous = _normalized(oldWidget.value);
    final target = _normalized(widget.value);
    // Other queue rows can rebuild this scope mid-flight. Keep the original
    // deadline until this download or its animation settings actually change.
    if (target == previous &&
        widget.animate == oldWidget.animate &&
        widget.duration == oldWidget.duration &&
        widget.curve == oldWidget.curve) {
      return;
    }

    _controller?.duration = widget.duration;
    final current = _displayedProgress.value;
    // A reset can land exactly on the current frame. Stop the old tween even
    // then, or it will carry the indicator past the new target.
    final shouldSnap =
        !widget.animate ||
        target < previous ||
        target - current < 0.0001 ||
        target <= 0 ||
        target >= 1 ||
        widget.duration == Duration.zero;
    if (shouldSnap) {
      _controller?.stop();
      _animation = null;
      _display(target);
      return;
    }

    final controller = _ensureController();
    _animation = Tween<double>(
      begin: current,
      end: target,
    ).chain(CurveTween(curve: widget.curve)).animate(controller);
    controller.forward(from: 0);
  }

  void _updateDisplayedProgress() {
    final animation = _animation;
    if (animation != null) {
      _display(animation.value);
    }
  }

  @override
  void dispose() {
    _controller
      ?..removeListener(_updateDisplayedProgress)
      ..dispose();
    _displayedProgress.dispose();
    _displayedPercent?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _SmoothedProgressScopeData(state: this, child: widget.child);
  }
}

class _SmoothedProgressScopeData extends InheritedWidget {
  final _SmoothedProgressScopeState state;

  const _SmoothedProgressScopeData({required this.state, required super.child});

  @override
  bool updateShouldNotify(_SmoothedProgressScopeData oldWidget) =>
      state != oldWidget.state;
}

/// Rebuilds only the visual fragment that consumes smoothed progress.
class SmoothedProgressBuilder extends StatelessWidget {
  final Widget? child;
  final Widget Function(BuildContext context, double progress, Widget? child)
  builder;

  const SmoothedProgressBuilder({super.key, required this.builder, this.child});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double>(
      valueListenable: SmoothedProgressScope.of(context),
      builder: builder,
      child: child,
    );
  }
}
