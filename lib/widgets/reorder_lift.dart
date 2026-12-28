import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/settings_group.dart'
    show connectedRowRadius, materialRefreshedLayout, settingsGroupColor;

/// A reorderable list's `onReorderStart` in the refreshed Material look:
/// one tick as the row comes off the list.
void Function(int)? reorderPickUpTick(BuildContext context) =>
    materialRefreshedLayout(context)
    ? (_) => HapticFeedback.selectionClick()
    : null;

/// Drags the row at [index] from anywhere on [child]. Flutter's listeners let
/// a press on a blank part through, and the list scrolls instead.
class DragHandleArea extends StatelessWidget {
  const DragHandleArea({
    super.key,
    required this.index,
    this.enabled = true,
    required this.child,
  }) : _held = false;

  /// Drags once [child] is held, so a swipe over it still scrolls.
  const DragHandleArea.held({
    super.key,
    required this.index,
    this.enabled = true,
    required this.child,
  }) : _held = true;

  final int index;
  final bool enabled;
  final Widget child;
  final bool _held;

  @override
  Widget build(BuildContext context) {
    final area = ColoredBox(color: Colors.transparent, child: child);
    return _held
        ? ReorderableDelayedDragStartListener(
            index: index,
            enabled: enabled,
            child: area,
          )
        : ReorderableDragStartListener(
            index: index,
            enabled: enabled,
            child: area,
          );
  }
}

/// The row a reorderable list is dragging, lifted off the list in the
/// refreshed Material look: it grows 3 %, rounds every corner as a row of
/// its own, takes a pressed tone and casts a shadow, then settles back as it
/// lands on its slot. Other looks draw the row as it is.
class ReorderLift extends StatelessWidget {
  const ReorderLift({
    super.key,
    required this.animation,
    required this.child,
    this.fill,
    this.landed,
    this.lifted,
  });

  /// The animation a list hands its `proxyDecorator`: 0 to 1 as the row is
  /// picked up, back to 0 as it is dropped.
  final Animation<double> animation;
  final Widget child;

  /// The card under the row; the settings group colour when null.
  final Color? fill;

  /// The row's corners in the list and when lifted; a connected list's
  /// mid-list and single-row corners when null.
  final BorderRadius? landed;
  final BorderRadius? lifted;

  static final _spring = SpringCurve.expressiveFast;

  /// How much the row grows when lifted.
  static const double grow = 0.03;

  /// The lifted row's elevation.
  static const double elevation = 6;

  /// The pressed state layer's opacity: a dark page hides the shadow, so the
  /// tone tells the row is held.
  static const double tone = 0.1;

  @override
  Widget build(BuildContext context) {
    if (!materialRefreshedLayout(context)) return child;
    final still = MediaQuery.disableAnimationsOf(context);
    final corners =
        lifted ?? connectedRowRadius(context, first: true, last: true);
    final landed =
        this.landed ?? connectedRowRadius(context, first: false, last: false);
    final fill = this.fill ?? settingsGroupColor(context);
    final theme = Theme.of(context);
    final layer = theme.colorScheme.onSurface;
    // One tree from pick-up to drop, so the row keeps its state.
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final value = animation.value;
        final t = still ? (value > 0 ? 1.0 : 0.0) : _spring.transform(value);
        final shown = t.clamp(0.0, 1.0);
        // Squared, so a landing row leaves no line on the list.
        final card = shown * shown;
        return Transform.scale(
          scale: 1 + grow * t,
          filterQuality: t != 0 ? FilterQuality.low : null,
          child: PhysicalModel(
            elevation: elevation * card,
            // A row without a fill of its own still lifts on a card.
            color: fill.withValues(alpha: fill.a * card),
            // A low shadow is a crisp line, so it fades out as it lowers.
            shadowColor: theme.shadowColor.withValues(
              alpha: theme.shadowColor.a * card,
            ),
            borderRadius: BorderRadius.lerp(landed, corners, shown),
            clipBehavior: shown > 0 ? Clip.antiAlias : Clip.none,
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                color: layer.withValues(alpha: tone * card),
              ),
              child: child,
            ),
          ),
        );
      },
    );
  }
}
