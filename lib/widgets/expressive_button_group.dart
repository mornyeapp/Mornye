import 'dart:math' as math;

import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/theme/material_motion.dart';

/// A row of header actions laid out as a Material 3 Expressive button group.
///
/// [flexible] actions share the free width; the others keep a [slotWidth]
/// box. Pressing an action widens it while its neighbours give way. Without
/// expressive motion the row keeps the centred, content-sized layout with
/// [Flexible] actions that it replaces.
class ExpressiveButtonGroup extends StatefulWidget {
  const ExpressiveButtonGroup({
    super.key,
    required this.children,
    this.flexible = const {},
    this.spacing = 12,
    this.slotWidth = 48,
  });

  final List<Widget> children;

  /// Indices of [children] that fill the remaining width.
  final Set<int> flexible;
  final double spacing;
  final double slotWidth;

  @override
  State<ExpressiveButtonGroup> createState() => _ExpressiveButtonGroupState();
}

/// Width an [ExpressiveButtonGroup] gives a fixed action, so an icon button
/// can stretch its container along with the squish.
class ExpressiveButtonGroupSlot extends InheritedWidget {
  const ExpressiveButtonGroupSlot({
    super.key,
    required this.width,
    required super.child,
  });

  final double width;

  static double? widthOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<ExpressiveButtonGroupSlot>()
      ?.width;

  @override
  bool updateShouldNotify(ExpressiveButtonGroupSlot oldWidget) =>
      width != oldWidget.width;
}

/// Tracks which slot of an expressive group is pressed, so it can widen by
/// [squishRatio] on [pressMotion] while its neighbours give way.
mixin ExpressivePressSquish<T extends StatefulWidget> on State<T> {
  static const _still = AppMotionSpec(Duration.zero, Curves.linear);

  double get squishRatio => 0.15;

  /// M3 Expressive fast spatial spring, paced by [MotionPace].
  AppMotionSpec get pressMotion => MaterialMotionScope.reduced(context)
      ? _still
      : AppMotion.spatialFast(context, _still);

  int? pressedIndex;
  int? _pointer;
  Duration? _firstFrame;

  bool slotEnabled(int index) => true;

  // A slot can disappear or become unavailable while its finger is down.
  // These changes already schedule a build, including the return to rest.
  void _forgetPress() {
    _pointer = null;
    pressedIndex = null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!TickerMode.valuesOf(context).enabled ||
        MaterialMotionScope.reduced(context)) {
      _forgetPress();
    }
  }

  @override
  void didUpdateWidget(T oldWidget) {
    super.didUpdateWidget(oldWidget);
    final index = pressedIndex;
    if (index != null && !slotEnabled(index)) _forgetPress();
  }

  Widget pressSlot(int index, Widget child) => Listener(
    onPointerDown: (event) {
      if (!slotEnabled(index) ||
          event.buttons != kPrimaryButton ||
          pressMotion.duration == Duration.zero) {
        return;
      }
      final pointer = _pointer = event.pointer;
      _firstFrame = null;
      _press(index);
      WidgetsBinding.instance.addPostFrameCallback((time) {
        if (_pointer == pointer) _firstFrame = time;
      });
    },
    onPointerUp: (event) => _release(event.pointer),
    onPointerCancel: (event) => _clear(event.pointer),
    child: child,
  );

  // A down and up between frames otherwise cancel out before the width
  // tween even starts. Only the visual release waits, never the action.
  void _release(int pointer) {
    if (_pointer != pointer) return;
    final hold = MotionPace.duration(const Duration(milliseconds: 32));
    void lift(Duration time) {
      if (!mounted || _pointer != pointer) return;
      final first = _firstFrame ??= time;
      if (time - first < hold) {
        WidgetsBinding.instance.scheduleFrameCallback(lift);
      } else {
        _clear(pointer);
      }
    }

    WidgetsBinding.instance.scheduleFrameCallback(lift);
  }

  void _clear(int pointer) {
    if (!mounted || pointer != _pointer) return;
    _pointer = null;
    _press(null);
  }

  void _press(int? index) {
    if (pressedIndex != index) setState(() => pressedIndex = index);
  }
}

class _ExpressiveButtonGroupState extends State<ExpressiveButtonGroup>
    with ExpressivePressSquish {
  @override
  bool slotEnabled(int index) => index < widget.children.length;

  @override
  Widget build(BuildContext context) {
    final children = widget.children;
    final expressive = materialExpressiveEnabled(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) SizedBox(width: widget.spacing),
          if (!expressive)
            widget.flexible.contains(i)
                ? Flexible(child: children[i])
                : children[i]
          else
            _slot(i),
        ],
      ],
    );
  }

  Widget _slot(int index) {
    final pressed = pressedIndex;
    final neighbour = pressed != null && (index - pressed).abs() == 1;
    final child = pressSlot(index, widget.children[index]);
    final motion = pressMotion;
    if (widget.flexible.contains(index)) {
      // A flexible action grows into whatever its fixed neighbours yield; it
      // only trades weight with another flexible action.
      final weight = pressed == index
          ? 1 + squishRatio
          : neighbour && widget.flexible.contains(pressed)
          ? 1 - squishRatio
          : 1.0;
      return TweenAnimationBuilder<double>(
        tween: Tween(end: weight),
        duration: motion.duration,
        curve: motion.curve,
        builder: (context, weight, child) =>
            Expanded(flex: math.max(1, (weight * 1000).round()), child: child!),
        child: child,
      );
    }
    final width =
        widget.slotWidth *
        (pressed == index
            ? 1 + squishRatio
            : neighbour
            ? 1 - squishRatio
            : 1.0);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: width),
      duration: motion.duration,
      curve: motion.curve,
      builder: (context, width, child) {
        final slot = math.max(0.0, width);
        return SizedBox(
          width: slot,
          child: ExpressiveButtonGroupSlot(width: slot, child: child!),
        );
      },
      child: child,
    );
  }
}
