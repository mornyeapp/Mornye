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
    this.hoverColor,
    this.bare = false,
  });

  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// For a press response around the tile, such as `ExpressivePressable`.
  final ValueChanged<bool>? onHighlightChanged;

  /// Under a pointer, where it is not the theme's.
  final Color? hoverColor;

  /// For a tile with a shape of its own, which a filled box would not fit:
  /// it answers a press by giving way alone.
  final bool bare;
  final BorderRadius borderRadius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final mouse = context.isMornye && isDesktopPlatform;
    final quiet = mouse || bare;
    return InkWell(
      onTap: onTap,
      onLongPress: mouse ? null : onLongPress,
      onHighlightChanged: onHighlightChanged,
      borderRadius: borderRadius,
      hoverColor: quiet ? Colors.transparent : hoverColor,
      highlightColor: quiet ? Colors.transparent : null,
      splashFactory: quiet ? NoSplash.splashFactory : null,
      child: child,
    );
  }
}
