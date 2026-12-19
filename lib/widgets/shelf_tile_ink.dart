import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';

/// The ink of a tile in a shelf of covers. The reference app's desktop
/// shelves change nothing under a hover or a held press and open on
/// release, so a Mornye computer draws no fill and skips [onLongPress];
/// its tiles keep their menus on a right click.
class ShelfTileInk extends StatelessWidget {
  const ShelfTileInk({
    super.key,
    required this.onTap,
    required this.borderRadius,
    required this.child,
    this.onLongPress,
    this.onHighlightChanged,
  });

  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// For a press response around the tile, such as `ExpressivePressable`.
  final ValueChanged<bool>? onHighlightChanged;
  final BorderRadius borderRadius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final quiet = context.isMornye && isDesktopPlatform;
    return InkWell(
      onTap: onTap,
      onLongPress: quiet ? null : onLongPress,
      onHighlightChanged: onHighlightChanged,
      borderRadius: borderRadius,
      hoverColor: quiet ? Colors.transparent : null,
      highlightColor: quiet ? Colors.transparent : null,
      splashFactory: quiet ? NoSplash.splashFactory : null,
      child: child,
    );
  }
}
