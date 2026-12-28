import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/material_symbols.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/motion/glyph_swap.dart';

/// [widget] as an adaptive [AppIcon] when it is a plain [Icon], so shared
/// components draw Material Symbols in Material and Cupertino glyphs in Mornye.
Widget symbolIconWidget(Widget widget) {
  // A swapping glyph keeps the symbol its glyph alone would get.
  if (widget is GlyphSwap && widget.child is Icon) {
    return GlyphSwap(
      key: widget.key,
      value: widget.value,
      kind: widget.kind,
      child: symbolIconWidget(widget.child),
    );
  }
  if (widget case Icon(:final icon?)) {
    return AppIcon.adaptive(
      icon,
      key: widget.key,
      size: widget.size,
      color: widget.color,
      fill: widget.fill,
      semanticLabel: widget.semanticLabel,
      shadows: widget.shadows,
      textDirection: widget.textDirection,
    );
  }
  return widget;
}

/// [Icon] that draws the Material theme with rounded Material Symbols.
///
/// Mornye draws the Cupertino counterpart ([mornyeIconFor]), so the two
/// icon families never mix. Icons without a symbol fall back to [icon].
class AppIcon extends StatelessWidget {
  const AppIcon(
    this.icon, {
    super.key,
    this.size,
    this.color,
    this.fill,
    this.semanticLabel,
    this.shadows,
    this.textDirection,
  });

  /// The same as [AppIcon.new].
  const AppIcon.adaptive(
    IconData? icon, {
    Key? key,
    double? size,
    Color? color,
    double? fill,
    String? semanticLabel,
    List<Shadow>? shadows,
    TextDirection? textDirection,
  }) : this(
         icon,
         key: key,
         size: size,
         color: color,
         fill: fill,
         semanticLabel: semanticLabel,
         shadows: shadows,
         textDirection: textDirection,
       );

  final IconData? icon;
  final double? size;
  final Color? color;

  /// Overrides the symbol fill; null keeps the legacy glyph's filled state.
  final double? fill;
  final String? semanticLabel;
  final List<Shadow>? shadows;
  final TextDirection? textDirection;

  @override
  Widget build(BuildContext context) {
    final icon = this.icon;
    if (context.isMornye) {
      return Icon(
        icon == null ? null : mornyeIconFor(icon),
        size: size,
        color: color,
        semanticLabel: semanticLabel,
        shadows: shadows,
        textDirection: textDirection,
      );
    }
    final symbol = materialSymbolFor(icon);
    if (symbol == null) {
      return Icon(
        icon,
        size: size,
        color: color,
        semanticLabel: semanticLabel,
        shadows: shadows,
        textDirection: textDirection,
      );
    }
    final resolvedSize = size ?? IconTheme.of(context).size ?? 24;
    return Icon(
      symbol.icon,
      size: size,
      color: color,
      fill: fill ?? (symbol.filled ? 1 : 0),
      // Material Symbols adjust stroke detail for the drawn size.
      opticalSize: resolvedSize.clamp(20, 48).toDouble(),
      semanticLabel: semanticLabel,
      shadows: shadows,
      textDirection: textDirection,
    );
  }
}
