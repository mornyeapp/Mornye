import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/utils/look_layout.dart';

/// The player in use going over into its card. A card is always laid out on
/// its form's own page, so in a window of another shape, or under a tall
/// status bar, every part would jump as the card takes the player's place.
class LookArrival extends InheritedWidget {
  const LookArrival({
    super.key,
    required this.entrance,
    required this.window,
    required this.top,
    required this.bottom,
    required super.child,
  });

  /// From the player filling the [window], at 0, to its card.
  final Animation<double> entrance;
  final Size window;

  /// What the player's header takes of the window, and its lower inset.
  final double top;
  final double bottom;

  /// Moves what stands on the page of [form] to where the player has it, for
  /// a page that covers the window.
  Matrix4 at(double entrance, LookForm form, {required bool lock}) {
    final away = 1 - entrance.clamp(0.0, 1.0);
    if (away == 0) return Matrix4.identity();
    final page = Size(form.width, form.height);
    final stage = LookStage.fit(
      form,
      window,
      top: top,
      bottom: bottom,
      lock: lock,
    );
    final cover = applyBoxFit(BoxFit.cover, page, window);
    final scale = window.width / cover.source.width;
    final cut =
        Offset(window.width, window.height) / 2 -
        page.center(Offset.zero) * scale;
    final start = (stage.pointOf(Offset.zero) - cut) / scale;
    final end = (stage.pointOf(page.bottomRight(Offset.zero)) - cut) / scale;
    return Matrix4.identity()
      ..translateByDouble(start.dx * away, start.dy * away, 0, 1)
      ..scaleByDouble(
        1 + ((end.dx - start.dx) / page.width - 1) * away,
        1 + ((end.dy - start.dy) / page.height - 1) * away,
        1,
        1,
      );
  }

  @override
  bool updateShouldNotify(LookArrival old) =>
      old.entrance != entrance ||
      old.window != window ||
      old.top != top ||
      old.bottom != bottom;
}

/// The parts of a player, which a [LookArrival] around it moves.
class LookArriving extends StatelessWidget {
  const LookArriving({
    super.key,
    required this.form,
    this.lock = false,
    required this.child,
  });

  final LookForm form;
  final bool lock;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final arrival = context.dependOnInheritedWidgetOfExactType<LookArrival>();
    return MatrixTransition(
      animation: arrival?.entrance ?? kAlwaysCompleteAnimation,
      alignment: Alignment.topLeft,
      onTransform: (entrance) =>
          arrival?.at(entrance, form, lock: lock) ?? Matrix4.identity(),
      child: child,
    );
  }
}
