import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoButton;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';

/// A Mornye computer push button: a small gray capsule, or the accent one
/// for a panel's default action. A press dims it.
class DesktopPushButton extends StatelessWidget {
  const DesktopPushButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.accent = false,
    this.busy = false,
  });

  /// The capsule's height before text scaling.
  static const double height = 28;

  final String label;
  final VoidCallback? onPressed;
  final bool accent;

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
        : colors.onSurface.withValues(alpha: enabled ? 1 : 0.35);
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
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontSize: 13,
                fontWeight: accent ? FontWeight.w600 : FontWeight.w400,
                color: foreground,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
