import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';

/// Expressive shapes used across the Material theme.
enum AppShapes {
  /// Artist portraits, from list thumbnails to profile headers.
  artist,

  /// Decorative badges behind empty-state and branding glyphs.
  badge,
  brand,
  lyrics;

  // Only four templates. A scrolling list never retains paths by pixel size.
  static final _templates = <AppShapes, Path>{};

  MaterialShapeBorder get border => MaterialShapeBorder(
    squash: 1,
    shape: switch (this) {
      artist => MaterialShapes.cookie9Sided,
      badge => MaterialShapes.softBurst,
      brand => MaterialShapes.cookie12Sided,
      lyrics => MaterialShapes.cookie4Sided,
    },
  );

  Path _template() {
    final path = border.getOuterPath(const Rect.fromLTWH(0, 0, 1, 1));
    final bounds = path.getBounds();
    final normalize = Matrix4.identity()
      ..scaleByDouble(1 / bounds.width, 1 / bounds.height, 1, 1)
      ..translateByDouble(-bounds.left, -bounds.top, 0, 1);
    return path.transform(normalize.storage);
  }

  Path pathFor(Rect rect) {
    if (rect.isEmpty) return Path();
    final path = _templates.putIfAbsent(this, _template);
    final fit = Matrix4.identity()
      ..translateByDouble(rect.left, rect.top, 0, 1)
      ..scaleByDouble(rect.width, rect.height, 1, 1);
    return path.transform(fit.storage);
  }
}

class _ShapeClipper extends CustomClipper<Path> {
  const _ShapeClipper(this.kind);

  final AppShapes kind;

  @override
  Path getClip(Size size) => kind.pathFor(Offset.zero & size);

  @override
  bool shouldReclip(_ShapeClipper oldClipper) => kind != oldClipper.kind;
}

/// Clips [child] to an expressive [kind] on the Material theme.
///
/// Mornye keeps its own geometry: [fallbackRadius], or an oval when null.
class AppShapeClip extends StatelessWidget {
  const AppShapeClip({
    super.key,
    required this.kind,
    required this.child,
    this.fallbackRadius,
  });

  final AppShapes kind;
  final BorderRadius? fallbackRadius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!context.isMornye) {
      return ClipPath(clipper: _ShapeClipper(kind), child: child);
    }
    final fallbackRadius = this.fallbackRadius;
    return fallbackRadius == null
        ? ClipOval(child: child)
        : ClipRRect(borderRadius: fallbackRadius, child: child);
  }
}

/// A filled expressive [kind] behind a centered icon or logo.
///
/// Mornye draws the same fill as a circle.
class AppShapeBadge extends StatelessWidget {
  const AppShapeBadge({
    super.key,
    required this.kind,
    required this.size,
    required this.color,
    required this.child,
  });

  final AppShapes kind;
  final double size;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final face = SizedBox.square(
      dimension: size,
      child: ColoredBox(
        color: color,
        child: Center(child: child),
      ),
    );
    if (context.isMornye) return ClipOval(child: face);
    if (MediaQuery.disableAnimationsOf(context)) {
      return ClipPath(clipper: _ShapeClipper(kind), child: face);
    }
    // Only decorative badges morph. Scrolling portraits use a static clip.
    final motion = AppMotion.spatialFast(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    return TweenAnimationBuilder<ShapeBorder?>(
      tween: ShapeBorderTween(end: kind.border),
      duration: motion.duration,
      curve: motion.curve,
      builder: (context, shape, child) =>
          ClipPath.shape(shape: shape!, child: child),
      child: face,
    );
  }
}
