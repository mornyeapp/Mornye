import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoButton, CupertinoColors;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';

/// Under this, a Mornye computer draws the app's shared buttons as push
/// buttons, for a phone-built action shown in a desktop block.
class DesktopPushButtonScope extends InheritedWidget {
  const DesktopPushButtonScope({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<DesktopPushButtonScope>() != null;

  @override
  bool updateShouldNotify(DesktopPushButtonScope oldWidget) => false;
}

/// One choice of a Mornye computer's scope row (the filters above search
/// results): a 24 pt gray capsule with 12 pt text, darker when chosen.
class DesktopScopeCapsule extends StatelessWidget {
  const DesktopScopeCapsule({
    super.key,
    required this.selected,
    required this.onPressed,
    required this.child,
  });

  static const double height = 24;

  final bool selected;
  final VoidCallback? onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final foreground = colors.onSurface.withValues(
      alpha: onPressed == null ? 0.35 : 1,
    );
    return CupertinoButton(
      onPressed: onPressed,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      minimumSize: Size(0, MediaQuery.textScalerOf(context).scale(height)),
      borderRadius: BorderRadius.circular(height / 2),
      color: colors.onSurface.withValues(
        alpha: selected ? (dark ? 0.24 : 0.16) : (dark ? 0.10 : 0.06),
      ),
      disabledColor: colors.onSurface.withValues(alpha: dark ? 0.06 : 0.04),
      pressedOpacity: 0.6,
      child: DefaultTextStyle(
        style: (theme.textTheme.bodyMedium ?? const TextStyle()).copyWith(
          fontSize: 12,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          color: foreground,
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        child: IconTheme(
          data: IconThemeData(color: foreground, size: 13),
          child: child,
        ),
      ),
    );
  }
}

/// A Mornye computer push button: a small gray capsule, or the accent one
/// for a panel's default action. A press dims it.
class DesktopPushButton extends StatelessWidget {
  const DesktopPushButton({
    super.key,
    this.label,
    this.child,
    required this.onPressed,
    this.accent = false,
    this.destructive = false,
    this.busy = false,
  }) : assert((label == null) != (child == null), 'Pass label or child.');

  /// The capsule's height before text scaling.
  static const double height = 28;

  final String? label;

  /// Any content in place of [label], drawn in the label's text style.
  final Widget? child;
  final VoidCallback? onPressed;
  final bool accent;

  /// Draws the label in system red on the gray capsule.
  final bool destructive;

  /// Shows a small spinner before the label while the action runs.
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    final enabled = onPressed != null;
    // White on the accent in both themes, as a default push button.
    final foreground = accent
        ? Colors.white
        : destructive
        ? (dark
                  ? CupertinoColors.systemRed.darkColor
                  : CupertinoColors.systemRed.highContrastColor)
              .withValues(alpha: enabled ? 1 : 0.35)
        : colors.onSurface.withValues(alpha: enabled ? 1 : 0.35);
    final style = theme.textTheme.bodyMedium?.copyWith(
      fontSize: 13,
      fontWeight: accent ? FontWeight.w600 : FontWeight.w400,
      color: foreground,
    );
    return CupertinoButton(
      onPressed: onPressed,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      minimumSize: Size(72, MediaQuery.textScalerOf(context).scale(height)),
      borderRadius: BorderRadius.circular(height / 2),
      color: accent
          ? colors.primary
          : colors.onSurface.withValues(alpha: dark ? 0.10 : 0.06),
      disabledColor: accent
          ? colors.primary.withValues(alpha: 0.4)
          : colors.onSurface.withValues(alpha: dark ? 0.06 : 0.04),
      pressedOpacity: 0.6,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (busy) ...[
            AppLoadingIndicator(size: 13, strokeWidth: 2, color: foreground),
            const SizedBox(width: 6),
          ],
          Flexible(
            child: label != null
                ? Text(
                    label!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style,
                  )
                : DefaultTextStyle(
                    style: style ?? TextStyle(color: foreground),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    child: IconTheme(
                      data: IconThemeData(color: foreground, size: 15),
                      child: child!,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
