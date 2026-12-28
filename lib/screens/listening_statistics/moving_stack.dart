import 'package:flutter/widgets.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';

/// A child of a [MovingStack], known by its [id] wherever it goes.
class MovingItem {
  const MovingItem({
    required this.id,
    required this.start,
    required this.top,
    required this.height,
    required this.child,
    this.width,
  });

  final Object id;
  final double start;
  final double top;
  final double height;

  /// Null reaches to the end of the stack.
  final double? width;
  final Widget child;
}

/// Children at places of their own. One whose place changes glides there, a
/// new one fades in, and one that is gone fades out where it was.
class MovingStack extends StatefulWidget {
  const MovingStack({
    super.key,
    required this.items,
    required this.height,
    this.width,
  });

  final List<MovingItem> items;
  final double height;
  final double? width;

  @override
  State<MovingStack> createState() => _MovingStackState();
}

class _MovingStackState extends State<MovingStack> {
  final _leaving = <Object, MovingItem>{};
  late final _first = {for (final item in widget.items) item.id};
  bool _moving = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final moving = MaterialMotionScope.allows(context, MaterialMotionTier.mid);
    if (_moving == moving) return;
    _moving = moving;
    _leaving.clear();
    if (moving) {
      _first
        ..clear()
        ..addAll(widget.items.map((item) => item.id));
    }
  }

  @override
  void didUpdateWidget(MovingStack old) {
    super.didUpdateWidget(old);
    if (!_moving) return;
    final ids = {for (final item in widget.items) item.id};
    _leaving.removeWhere((id, _) => ids.contains(id));
    for (final item in old.items) {
      if (!ids.contains(item.id)) _leaving[item.id] = item;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_moving) {
      return SizedBox(
        height: widget.height,
        width: widget.width,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            for (final item in widget.items)
              PositionedDirectional(
                key: ValueKey(item.id),
                start: item.start,
                end: item.width == null ? 0 : null,
                width: item.width,
                top: item.top,
                height: item.height,
                child: item.child,
              ),
          ],
        ),
      );
    }
    const still = AppMotionSpec(Duration.zero, Curves.linear);
    final move = AppMotion.spatial(
      context,
      still,
      mornye: MornyeMotion.standard,
    );
    final fade = AppMotion.effects(
      context,
      still,
      mornye: MornyeMotion.effects,
    );
    Widget place(MovingItem item, {required bool leaving}) =>
        AnimatedPositionedDirectional(
          key: ValueKey(item.id),
          start: item.start,
          end: item.width == null ? 0 : null,
          width: item.width,
          top: item.top,
          height: item.height,
          duration: move.duration,
          curve: move.curve,
          child: TweenAnimationBuilder<double>(
            tween: Tween(
              begin: _first.contains(item.id) ? 1 : 0,
              end: leaving ? 0 : 1,
            ),
            duration: fade.duration,
            curve: fade.curve,
            onEnd: !leaving
                ? null
                : () => setState(() {
                    _leaving.remove(item.id);
                    _first.remove(item.id);
                  }),
            builder: (context, shown, child) =>
                Opacity(opacity: shown.clamp(0, 1), child: child),
            child: IgnorePointer(
              ignoring: leaving,
              child: ExcludeSemantics(excluding: leaving, child: item.child),
            ),
          ),
        );
    return AnimatedContainer(
      duration: move.duration,
      // The room under the list must not swing past its end.
      curve: AppMotion.surface(context).curve,
      height: widget.height,
      width: widget.width,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (final item in _leaving.values) place(item, leaving: true),
          for (final item in widget.items) place(item, leaving: false),
        ],
      ),
    );
  }
}
