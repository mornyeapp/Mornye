import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';

/// The splash of a row that brings its own press colours: [other], except
/// under a finger in Mornye, where [MornyeTouchInk] lights the whole row.
Color rowSplash(BuildContext context, Color other) =>
    context.isMornye && !isDesktopPlatform
    ? MornyeTheme.controlFill(context)
    : other;

/// The highlight beside [rowSplash]: none where the splash is the highlight.
Color rowHighlight(BuildContext context, Color other) =>
    context.isMornye && !isDesktopPlatform ? Colors.transparent : other;

/// The row highlight of a touch screen: whole the moment a finger lands, so
/// a quick tap shows too, and a slow fade once it lifts. Under a page the tap
/// opened the row stays lit, and fades as that page moves away again.
class MornyeTouchInk extends InteractiveInkFeature {
  MornyeTouchInk({
    required super.controller,
    required super.referenceBox,
    required super.color,
    required this.textDirection,
    required this.contained,
    this.rectCallback,
    this.borderRadius,
    this.radius,
    super.customBorder,
    super.onRemoved,
  }) {
    controller.addInkFeature(this);
  }

  static const InteractiveInkFeatureFactory splashFactory =
      _MornyeTouchInkFactory();

  /// A tapped row stays whole for the first part of its fade.
  static const _tapped = Duration(milliseconds: 500);
  static const _tappedCurve = Interval(0.18, 1, curve: Curves.easeOut);

  /// A scroll that takes the finger clears the row sooner.
  static const _takenBack = Duration(milliseconds: 120);

  final TextDirection textDirection;

  /// Whether the highlight fills the ink's box instead of a circle.
  final bool contained;
  final RectCallback? rectCallback;
  final BorderRadius? borderRadius;
  final double? radius;

  AnimationController? _fade;
  double _strength = 1;

  /// How far a page over this one has come in.
  Animation<double>? _page;

  double? _held;
  double _furthest = 0;

  void _show(double strength) {
    if (_strength == strength) return;
    _strength = strength;
    controller.markNeedsPaint();
  }

  @override
  void confirm() {
    if (_fade != null) return;
    _leave(_tapped, _tappedCurve);
    // The page a tap opens is pushed right after this call.
    final material = controller.vsync;
    if (material is! State<StatefulWidget>) return;
    final context = (material as State<StatefulWidget>).context;
    if (!context.mounted) return;
    _page = ModalRoute.of(context)?.secondaryAnimation;
    _page?.addStatusListener(_pageChanged);
  }

  @override
  void cancel() => _leave(_takenBack, Curves.linear);

  void _leave(Duration duration, Curve curve) {
    if (_fade != null) return;
    final fade = _fade = AnimationController(
      vsync: controller.vsync,
      duration: MotionPace.duration(duration),
    );
    fade
      ..addListener(() => _show(1 - curve.transform(fade.value)))
      ..addStatusListener((status) {
        if (status.isCompleted) dispose();
      })
      ..forward();
  }

  void _pageChanged(AnimationStatus status) {
    if (status == AnimationStatus.forward && _held == null) {
      _held = _strength;
      _fade?.stop();
      _page!.addListener(_follow);
      _follow();
    } else if (status.isDismissed && _held != null) {
      dispose();
    }
  }

  // Back can start before a page has come all the way in. Fade over the
  // distance it actually covered, retracing the same path on a cancelled pop.
  void _follow() {
    final progress = _page!.value.clamp(0.0, 1.0);
    if (progress > _furthest) _furthest = progress;
    _show(progress == _furthest ? _held! : _held! * progress / _furthest);
  }

  @override
  void dispose() {
    _page?.removeStatusListener(_pageChanged);
    if (_held != null) _page?.removeListener(_follow);
    _page = null;
    _fade?.dispose();
    super.dispose();
  }

  @override
  void paintFeature(Canvas canvas, Matrix4 transform) {
    final paint = Paint()..color = color.withValues(alpha: color.a * _strength);
    final box = rectCallback?.call() ?? Offset.zero & referenceBox.size;
    final offset = MatrixUtils.getAsTranslation(transform);
    canvas.save();
    if (offset == null) {
      canvas.transform(transform.storage);
    } else {
      canvas.translate(offset.dx, offset.dy);
    }
    final border = customBorder;
    if (border != null) {
      canvas.clipPath(border.getOuterPath(box, textDirection: textDirection));
    }
    if (contained) {
      canvas.drawRRect((borderRadius ?? BorderRadius.zero).toRRect(box), paint);
    } else {
      canvas.drawCircle(
        box.center,
        radius ?? Material.defaultSplashRadius,
        paint,
      );
    }
    canvas.restore();
  }
}

class _MornyeTouchInkFactory extends InteractiveInkFeatureFactory {
  const _MornyeTouchInkFactory();

  @override
  InteractiveInkFeature create({
    required MaterialInkController controller,
    required RenderBox referenceBox,
    required Offset position,
    required Color color,
    required TextDirection textDirection,
    bool containedInkWell = false,
    RectCallback? rectCallback,
    BorderRadius? borderRadius,
    ShapeBorder? customBorder,
    double? radius,
    VoidCallback? onRemoved,
  }) => MornyeTouchInk(
    controller: controller,
    referenceBox: referenceBox,
    color: color,
    textDirection: textDirection,
    contained: containedInkWell,
    rectCallback: rectCallback,
    borderRadius: borderRadius,
    customBorder: customBorder,
    radius: radius,
    onRemoved: onRemoved,
  );
}
