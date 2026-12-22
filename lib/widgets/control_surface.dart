import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// The colour a settings box, a sheet or a dialog lays behind its content.
/// A Material control inside picks a resting fill that shows on it; without
/// one the control sits on the page.
class ControlSurface extends InheritedWidget {
  const ControlSurface({
    super.key,
    required this.color,
    this.onSheet = false,
    required super.child,
  });

  final Color color;

  /// Whether the surface belongs to a sheet or a dialog, where a control in
  /// a box sinks into it instead of rising.
  final bool onSheet;

  static ControlSurface? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ControlSurface>();

  @override
  bool updateShouldNotify(ControlSurface oldWidget) =>
      oldWidget.color != color || oldWidget.onSheet != onSheet;
}

/// The surface of a dialog. Its plain text fields, whose theme fill is the
/// dialog's own colour, take one that shows.
class DialogControlSurface extends StatelessWidget {
  const DialogControlSurface({
    super.key,
    required this.color,
    required this.child,
  });

  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) => ControlSurface(
    color: color,
    onSheet: true,
    child: Builder(
      builder: (context) {
        final theme = Theme.of(context);
        return Theme(
          data: theme.copyWith(
            inputDecorationTheme: theme.inputDecorationTheme.copyWith(
              fillColor: restingFieldFill(context),
            ),
          ),
          child: child,
        );
      },
    ),
  );
}

/// The fill of a choice button or chip that is not picked.
Color restingControlFill(BuildContext context) {
  final colors = Theme.of(context).colorScheme;
  final surface = ControlSurface.maybeOf(context);
  return _firstShown(
    surface?.onSheet ?? false
        ? [
            colors.surfaceContainerHigh,
            colors.surfaceContainerLow,
            colors.surfaceContainerHighest,
          ]
        : [
            colors.surfaceContainerHigh,
            colors.surfaceContainerHighest,
            colors.surfaceContainerLow,
          ],
    surface?.color ?? colors.surface,
  );
}

/// The fill of a text or search field. [strong] starts from the expressive
/// field's own, stronger fill.
Color restingFieldFill(BuildContext context, {bool strong = false}) {
  final colors = Theme.of(context).colorScheme;
  return _firstShown([
    if (!strong) colors.surfaceContainerHigh,
    colors.surfaceContainerHighest,
    colors.surfaceContainerLow,
  ], ControlSurface.maybeOf(context)?.color ?? colors.surface);
}

/// The first of [fills] a reader can tell from [behind], else the first.
Color _firstShown(List<Color> fills, Color behind) {
  final back = behind.computeLuminance();
  for (final fill in fills) {
    final front = fill.computeLuminance();
    final contrast =
        (math.max(front, back) + 0.05) / (math.min(front, back) + 0.05);
    if (contrast >= 1.06) return fill;
  }
  return fills.first;
}
