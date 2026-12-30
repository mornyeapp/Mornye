import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';

/// The ink of a tile in a shelf of covers. The reference app's desktop
/// shelves change nothing under a hover or a held press and open on
/// release, so a Mornye computer draws no fill and skips [onLongPress];
/// its tiles keep their menus on a right click. On a touch screen a Mornye
/// tile dims under the finger, cover and all, instead of taking a box.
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
    final mornye = context.isMornye;
    final mouse = mornye && isDesktopPlatform;
    if (mornye && !mouse && !bare) {
      return _DimmingTile(
        onTap: onTap,
        onLongPress: onLongPress,
        onHighlightChanged: onHighlightChanged,
        borderRadius: borderRadius,
        hoverColor: hoverColor,
        child: child,
      );
    }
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

class _DimmingTile extends StatefulWidget {
  const _DimmingTile({
    required this.onTap,
    required this.onLongPress,
    required this.onHighlightChanged,
    required this.borderRadius,
    required this.hoverColor,
    required this.child,
  });

  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final ValueChanged<bool>? onHighlightChanged;
  final BorderRadius borderRadius;
  final Color? hoverColor;
  final Widget child;

  @override
  State<_DimmingTile> createState() => _DimmingTileState();
}

class _DimmingTileState extends State<_DimmingTile>
    with SingleTickerProviderStateMixin {
  static const _pressed = 0.55;
  static const _lifted = Duration(milliseconds: 420);
  static const _takenBack = Duration(milliseconds: 120);

  /// 1 at rest. A touch dims the tile at once, so a quick tap shows too.
  late final _shown = AnimationController(vsync: this, value: 1);
  late final Animation<double> _opacity = _shown.drive(
    Tween(begin: _pressed, end: 1),
  );

  void _leave(Duration duration) => _shown.animateTo(
    1,
    duration: MotionPace.duration(duration),
    curve: Curves.easeOut,
  );

  @override
  void dispose() {
    _shown.dispose();
    super.dispose();
  }

  bool get _answers => widget.onTap != null || widget.onLongPress != null;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: widget.onTap == null
        ? null
        : () {
            _leave(_lifted);
            widget.onTap!();
          },
    // Alone they would make a tile answer that leads nowhere, and stay dim.
    onTapDown: _answers ? (_) => _shown.value = 0 : null,
    onTapCancel: _answers ? () => _leave(_takenBack) : null,
    onLongPress: widget.onLongPress == null
        ? null
        : () {
            _leave(_takenBack);
            widget.onLongPress!();
          },
    onHighlightChanged: widget.onHighlightChanged,
    borderRadius: widget.borderRadius,
    hoverColor: widget.hoverColor,
    highlightColor: Colors.transparent,
    splashFactory: NoSplash.splashFactory,
    child: FadeTransition(opacity: _opacity, child: widget.child),
  );
}
