import 'package:material_ui/material_ui.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/desktop/desktop_commands.dart';

/// The fill of a Material bar's controls, its back button and its actions,
/// from [scheme]; a disabled control fades as Material's do.
ButtonStyle barControlStyle(ColorScheme scheme) => ButtonStyle(
  backgroundColor: WidgetStateProperty.resolveWith(
    (states) => states.contains(WidgetState.disabled)
        ? scheme.onSurface.withValues(alpha: 0.1)
        : scheme.surfaceContainerHighest,
  ),
  foregroundColor: WidgetStateProperty.resolveWith(
    (states) => states.contains(WidgetState.disabled)
        ? scheme.onSurface.withValues(alpha: 0.38)
        : scheme.onSurface,
  ),
);

/// A bar's [actions] in its back button's tonal circle, so an enabled action
/// never reads as a disabled grey glyph. Plain [AppIconButton]s, [IconButton]s
/// and header circle buttons take it; [scheme] defaults to the theme's.
/// Each has its own layer, as a bar repaints on every scrolled frame.
List<Widget>? barActions(
  BuildContext context,
  List<Widget>? actions, {
  ColorScheme? scheme,
}) {
  if (actions == null || actions.isEmpty) return actions;
  final style = barControlStyle(scheme ?? Theme.of(context).colorScheme);
  final data = IconButtonThemeData(style: style);
  return [
    for (final action in actions)
      RepaintBoundary(
        child: AppIconButtonTone(
          style: style,
          child: IconButtonTheme(data: data, child: action),
        ),
      ),
  ];
}

/// Keeps a bar's leading [control] at its own size, at the start of its slot:
/// an app bar hands the slot out tight, which would stretch the circle until
/// it touches the title.
Widget barLeadingCircle(Widget control) => Align(
  alignment: AlignmentDirectional.centerStart,
  widthFactor: 1,
  heightFactor: 1,
  child: control,
);

/// The back button of every refreshed Material bar: a 40 dp tonal circle on
/// a 48 dp target, at the header edge inset of a 56 dp row. Give the bar a
/// `leadingWidth` of [slotWidth].
class BarBackButton extends StatelessWidget {
  const BarBackButton({
    super.key,
    this.onPressed,
    this.scheme,
    this.leavesPage = false,
  });

  /// Pops the route when null.
  final VoidCallback? onPressed;

  /// The bar's colours, as a cover's header palette; the theme's when null.
  final ColorScheme? scheme;

  /// Whether [onPressed] only leaves the page, as the Back shortcut does;
  /// the tooltip then names the shortcut, as it does without [onPressed].
  final bool leavesPage;

  /// The leading slot that sets the circle at the header edge inset.
  static double slotWidth(BuildContext context) =>
      kToolbarHeight + detailHeaderEdgeInset(context);

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsetsDirectional.only(start: detailHeaderEdgeInset(context)),
    child: barLeadingCircle(
      // Its own layer, as the bar's actions have.
      RepaintBoundary(
        child: AppIconButton.filledTonal(
          tooltip: _tooltip(context),
          icon: const AppIcon(Icons.arrow_back),
          style: barControlStyle(scheme ?? Theme.of(context).colorScheme),
          onPressed: onPressed ?? () => Navigator.maybePop(context),
        ),
      ),
    ),
  );

  /// Back, and on a computer the Back shortcut when the button does what
  /// the shortcut does.
  String _tooltip(BuildContext context) {
    final label = MaterialLocalizations.of(context).backButtonTooltip;
    if (onPressed != null && !leavesPage) return label;
    return desktopTooltip(context, label, DesktopCommand.back);
  }
}
