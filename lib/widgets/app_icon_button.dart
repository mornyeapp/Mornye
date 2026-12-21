import 'package:material_ui/material_ui.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/connected_icon_buttons.dart';
import 'package:mornye/widgets/expressive_pressable.dart' show PhonePressGive;
import 'package:mornye/widgets/motion/glyph_swap.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;

export 'package:mornye/widgets/motion/glyph_swap.dart' show GlyphSwapKind;

enum _AppIconButtonVariant { standard, filled, tonal }

/// Drop-in [IconButton] with the Material 3 Expressive shape and press motion.
///
/// Mornye, reduced motion and dense buttons ([padding], [constraints],
/// [visualDensity] or a sizing [style]) keep the exact [IconButton] layout.
class AppIconButton extends StatelessWidget {
  const AppIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.color,
    this.iconSize,
    this.isSelected,
    this.selectedIcon,
    this.style,
    this.padding,
    this.constraints,
    this.visualDensity,
    this.selectedSwap = GlyphSwapKind.pop,
  }) : _variant = _AppIconButtonVariant.standard;

  const AppIconButton.filled({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.color,
    this.iconSize,
    this.isSelected,
    this.selectedIcon,
    this.style,
    this.padding,
    this.constraints,
    this.visualDensity,
    this.selectedSwap = GlyphSwapKind.pop,
  }) : _variant = _AppIconButtonVariant.filled;

  const AppIconButton.filledTonal({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.color,
    this.iconSize,
    this.isSelected,
    this.selectedIcon,
    this.style,
    this.padding,
    this.constraints,
    this.visualDensity,
    this.selectedSwap = GlyphSwapKind.pop,
  }) : _variant = _AppIconButtonVariant.tonal;

  final Widget icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final Color? color;
  final double? iconSize;
  final bool? isSelected;
  final Widget? selectedIcon;
  final ButtonStyle? style;
  final EdgeInsetsGeometry? padding;
  final BoxConstraints? constraints;
  final VisualDensity? visualDensity;

  /// How [selectedIcon] comes in when the button becomes selected on a
  /// Material phone: [GlyphSwapKind.love] for a heart, which then settles
  /// back out. Either way the glyphs swap with a spring, not in one frame.
  final GlyphSwapKind selectedSwap;
  final _AppIconButtonVariant _variant;

  bool get _keepsMaterialLayout {
    final style = this.style;
    return padding != null ||
        constraints != null ||
        visualDensity != null ||
        style != null &&
            (style.padding != null ||
                style.minimumSize != null ||
                style.fixedSize != null ||
                style.maximumSize != null ||
                style.visualDensity != null ||
                style.tapTargetSize != null ||
                style.shape != null ||
                style.iconSize != null);
  }

  @override
  Widget build(BuildContext context) {
    // A plain button in a toned row takes the row's container.
    final tone =
        _variant == _AppIconButtonVariant.standard &&
            this.style == null &&
            color == null
        ? AppIconButtonTone.maybeOf(context)
        : null;
    final style = this.style ?? tone;
    final variant = tone == null ? _variant : _AppIconButtonVariant.tonal;
    var icon = symbolIconWidget(this.icon);
    var selectedIcon = this.selectedIcon == null
        ? null
        : symbolIconWidget(this.selectedIcon!);
    final selected = isSelected;
    if (selectedIcon != null &&
        selected != null &&
        materialRefreshedLayout(context)) {
      // One glyph in both slots, so a change of selection swaps it on a
      // spring in place of in one frame.
      icon = selectedIcon = GlyphSwap(
        value: selected,
        kind: selected
            ? selectedSwap
            : selectedSwap == GlyphSwapKind.love
            ? GlyphSwapKind.settle
            : GlyphSwapKind.pop,
        child: selected ? selectedIcon : icon,
      );
    }
    final segment = ConnectedIconSegment.maybeOf(context);
    if (segment != null) {
      return ConnectedSegmentButton(
        segment: segment,
        icon: icon,
        selectedIcon: selectedIcon,
        onPressed: onPressed,
        tooltip: tooltip,
        color: color,
        iconSize: iconSize,
        isSelected: isSelected,
      );
    }
    if (!materialExpressiveEnabled(context) || _keepsMaterialLayout) {
      final plain = switch (variant) {
        _AppIconButtonVariant.standard => IconButton(
          icon: icon,
          selectedIcon: selectedIcon,
          onPressed: onPressed,
          tooltip: tooltip,
          color: color,
          iconSize: iconSize,
          isSelected: isSelected,
          style: style,
          padding: padding,
          constraints: constraints,
          visualDensity: visualDensity,
        ),
        _AppIconButtonVariant.filled => IconButton.filled(
          icon: icon,
          selectedIcon: selectedIcon,
          onPressed: onPressed,
          tooltip: tooltip,
          color: color,
          iconSize: iconSize,
          isSelected: isSelected,
          style: style,
          padding: padding,
          constraints: constraints,
          visualDensity: visualDensity,
        ),
        _AppIconButtonVariant.tonal => IconButton.filledTonal(
          icon: icon,
          selectedIcon: selectedIcon,
          onPressed: onPressed,
          tooltip: tooltip,
          color: color,
          iconSize: iconSize,
          isSelected: isSelected,
          style: style,
          padding: padding,
          constraints: constraints,
          visualDensity: visualDensity,
        ),
      };
      // A dense button keeps its layout but still gives under the finger,
      // as the bar's destinations do.
      return PhonePressGive(enabled: onPressed != null, child: plain);
    }
    final enabledColor = color;
    final foreground =
        style?.foregroundColor ??
        (enabledColor == null
            ? null
            : WidgetStateProperty.resolveWith<Color?>(
                (states) =>
                    states.contains(WidgetState.disabled) ? null : enabledColor,
              ));
    Widget sized(Widget icon) => iconSize == null
        ? icon
        : IconTheme.merge(
            data: IconThemeData(size: iconSize),
            child: icon,
          );
    // M3EIconButton labels an outer node and leaves its inner tap target
    // unnamed; merge them so screen readers find one labeled button.
    final button = MergeSemantics(
      child: MaterialExpressiveScope(
        child: M3EIconButton(
          icon: sized(icon),
          selectedIcon: selectedIcon == null ? null : sized(selectedIcon),
          semanticLabel: tooltip,
          onPressed: onPressed,
          isSelected: isSelected,
          variant: switch (variant) {
            _AppIconButtonVariant.standard => M3EIconButtonVariant.standard,
            _AppIconButtonVariant.filled => M3EIconButtonVariant.filled,
            _AppIconButtonVariant.tonal => M3EIconButtonVariant.tonal,
          },
          decoration: M3EIconButtonDecoration(
            foregroundColor: foreground,
            backgroundColor: style?.backgroundColor,
            overlayColor: style?.overlayColor,
            side: style?.side,
          ),
        ),
      ),
    );
    final message = tooltip;
    return message == null
        ? button
        : Tooltip(message: message, excludeFromSemantics: true, child: button);
  }
}

/// Gives the plain [AppIconButton]s under it [style] and a tonal container,
/// as a bar does so its actions match its back button.
class AppIconButtonTone extends InheritedWidget {
  const AppIconButtonTone({
    super.key,
    required ButtonStyle this.style,
    required super.child,
  });

  /// Keeps the buttons under it plain inside a toned row, such as a search
  /// field's own clear button.
  const AppIconButtonTone.plain({super.key, required super.child})
    : style = null;

  final ButtonStyle? style;

  static ButtonStyle? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppIconButtonTone>()?.style;

  @override
  bool updateShouldNotify(AppIconButtonTone oldWidget) =>
      style != oldWidget.style;
}
