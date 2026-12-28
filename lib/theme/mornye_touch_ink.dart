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
  Curve _fadeCurve = Curves.linear;

  /// How far a page over this one has come in.
  Animation<double>? _page;

  /// Whether that page is on its way or lies over the row.
  bool _covered = false;

  /// Whether it has arrived, after which the row follows its way back.
  bool _pageLanded = false;

  double get _strength {
    if (_covered) return _pageLanded ? _page!.value.clamp(0.0, 1.0) : 1;
    final fade = _fade;
    return fade == null ? 1 : 1 - _fadeCurve.transform(fade.value);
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
    _page = ModalRoute.of(context)?.secondaryAnimation
      ?..addStatusListener(_pageChanged)
      ..addListener(controller.markNeedsPaint);
  }

  @override
  void cancel() => _leave(_takenBack, Curves.linear);

  void _leave(Duration duration, Curve curve) {
    if (_fade != null) return;
    _fadeCurve = curve;
    _fade =
        AnimationController(
            vsync: controller.vsync,
            duration: MotionPace.duration(duration),
          )
          ..addListener(controller.markNeedsPaint)
          ..addStatusListener((status) {
            if (status.isCompleted) dispose();
          })
          ..forward();
  }

  void _pageChanged(AnimationStatus status) {
    switch (status) {
      case AnimationStatus.forward:
        if (_covered) return;
        _covered = true;
        _fade?.stop();
        controller.markNeedsPaint();
      case AnimationStatus.completed || AnimationStatus.reverse:
        _pageLanded = true;
      case AnimationStatus.dismissed:
        if (_covered) dispose();
    }
  }

  @override
  void dispose() {
    _page
      ?..removeStatusListener(_pageChanged)
      ..removeListener(controller.markNeedsPaint);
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
