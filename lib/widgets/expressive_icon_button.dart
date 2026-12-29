import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/expressive_button_group.dart';

/// Compact expressive transport/header actions with the same accessible target
/// and tooltip as the standard Material fallback.
class ExpressiveIconButton extends StatelessWidget {
  const ExpressiveIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.selected,
    this.size = 48,
    this.width,
    this.iconSize = 24,
    this.foregroundColor,
    this.backgroundColor,
    this.disabledForegroundColor,
    this.disabledBackgroundColor,
  });

  final Widget icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool? selected;
  final double size;

  /// Wider than [size] tall for a pill, as a button group's segments are;
  /// square by default.
  final double? width;
  final double iconSize;
  final Color? foregroundColor;
  final Color? backgroundColor;

  /// The usual faded colors by default. A filled button that eases on and
  /// off gives its own.
  final Color? disabledForegroundColor;
  final Color? disabledBackgroundColor;

  @override
  Widget build(BuildContext context) {
    final icon = symbolIconWidget(this.icon);
    final fill = expressiveFill(
      Theme.of(context).colorScheme,
      foregroundColor,
      backgroundColor,
      disabledForeground: disabledForegroundColor,
      disabledBackground: disabledBackgroundColor,
    );
    final expressive = materialExpressiveEnabled(context);
    final slot = expressive ? ExpressiveButtonGroupSlot.widthOf(context) : null;
    final style = fill.copyWith(
      fixedSize: WidgetStatePropertyAll(Size(slot ?? width ?? size, size)),
      minimumSize: const WidgetStatePropertyAll(Size.zero),
      padding: const WidgetStatePropertyAll(EdgeInsets.zero),
    );
    final create = backgroundColor == null ? IconButton.new : IconButton.filled;
    return withIconButtonVariant(
      context,
      create(
        icon: icon,
        iconSize: iconSize,
        tooltip: tooltip,
        onPressed: onPressed,
        isSelected: selected,
        style: style,
      ),
      expressive: expressive,
    );
  }
}

/// Icon button colors that fade like Material's when disabled. Without a
/// [background] the button stays transparent.
ButtonStyle expressiveFill(
  ColorScheme scheme,
  Color? foreground,
  Color? background, {
  Color? disabledForeground,
  Color? disabledBackground,
}) => ButtonStyle(
  foregroundColor: WidgetStateProperty.resolveWith(
    (states) => states.contains(WidgetState.disabled)
        ? disabledForeground ?? scheme.onSurface.withValues(alpha: 0.38)
        : foreground,
  ),
  backgroundColor: WidgetStateProperty.resolveWith(
    (states) => background == null
        ? Colors.transparent
        : states.contains(WidgetState.disabled)
        ? disabledBackground ?? scheme.onSurface.withValues(alpha: 0.12)
        : background,
  ),
);
