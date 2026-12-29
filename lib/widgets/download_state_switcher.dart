import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_expressive.dart';

/// Switches a download row's trailing control when its state changes.
///
/// Material fades on the fast effects spring with a small scale on the fast
/// spatial spring; Mornye plainly fades. The row's width follows the new
/// control instead of jumping. Reduced motion switches in place.
class DownloadStateSwitcher extends StatelessWidget {
  const DownloadStateSwitcher({
    super.key,
    required this.state,
    required this.child,
  }) : _header = false;

  /// The queue heading grows vertically and fades on the default springs.
  const DownloadStateSwitcher.header({
    super.key,
    required this.state,
    required this.child,
  }) : _header = true;

  final bool _header;

  /// Identifies the control shown; a new value switches to [child].
  final Object state;
  final Widget child;

  static const _fallback = AppMotionSpec(
    Duration(milliseconds: 200),
    Curves.easeInOut,
  );

  /// The fade a control comes and goes on, for what changes beside it.
  static AppMotionSpec fadeOf(BuildContext context) =>
      AppMotion.effectsFast(context, _fallback);

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final fade = _header
        ? AppMotion.effects(context, _fallback)
        : fadeOf(context);
    final motion = _header
        ? AppMotion.spatial(context, _fallback)
        : AppMotion.spatialFast(context, _fallback);
    final duration = fade.duration > motion.duration
        ? fade.duration
        : motion.duration;
    // One switcher clock drives both springs, each over its own length.
    Curve over(AppMotionSpec spec) => Interval(
      0,
      spec.duration.inMicroseconds / duration.inMicroseconds,
      curve: spec.curve,
    );
    final switcher = AnimatedSwitcher(
      duration: duration,
      // The outgoing item leaves on the fade alone, without overshoot.
      reverseDuration: fade.duration,
      layoutBuilder: _header
          ? AnimatedSwitcher.defaultLayoutBuilder
          : _layoutBuilder,
      transitionBuilder: _transitionBuilder,
      child: _DownloadStateItem(
        key: ValueKey(state),
        fadeCurve: over(fade),
        motionCurve: over(motion),
        exitCurve: fade.leaving,
        reveal: _header
            ? _Reveal.height
            : materialExpressiveEnabled(context)
            ? _Reveal.scale
            : _Reveal.none,
        child: child,
      ),
    );
    if (_header) return switcher;
    final size = AppMotion.spatial(context, _fallback);
    return AnimatedSize(
      duration: size.duration,
      curve: size.curve,
      alignment: AlignmentDirectional.centerEnd,
      clipBehavior: Clip.none,
      child: switcher,
    );
  }

  static Widget _layoutBuilder(Widget? current, List<Widget> previous) => Stack(
    alignment: AlignmentDirectional.centerEnd,
    children: [...previous, ?current],
  );

  static Widget _transitionBuilder(Widget child, Animation<double> animation) {
    final item = child as _DownloadStateItem;
    return _DownloadStateTransition(
      key: ValueKey(item.key),
      animation: animation,
      item: item,
    );
  }
}

enum _Reveal { none, scale, height }

class _DownloadStateItem extends StatelessWidget {
  const _DownloadStateItem({
    super.key,
    required this.fadeCurve,
    required this.motionCurve,
    required this.exitCurve,
    required this.reveal,
    required this.child,
  });

  final Curve fadeCurve;
  final Curve motionCurve;
  final Curve exitCurve;
  final _Reveal reveal;
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

class _DownloadStateTransition extends StatefulWidget {
  const _DownloadStateTransition({
    super.key,
    required this.animation,
    required this.item,
  });

  final Animation<double> animation;
  final _DownloadStateItem item;

  @override
  State<_DownloadStateTransition> createState() =>
      _DownloadStateTransitionState();
}

class _DownloadStateTransitionState extends State<_DownloadStateTransition> {
  static final _scaleTween = Tween<double>(begin: 0.8, end: 1);

  late CurvedAnimation _fade;
  CurvedAnimation? _motion;
  Animation<double>? _scale;
  late AnimationStatus _status;

  @override
  void initState() {
    super.initState();
    _initAnimations();
    _status = widget.animation.status;
    widget.animation.addStatusListener(_onStatus);
  }

  // A curve keeps the direction it started in, so an exit that cuts the
  // entrance short starts new curves to leave on the exit curve.
  void _onStatus(AnimationStatus status) {
    final cutShort =
        _status == AnimationStatus.forward && status == AnimationStatus.reverse;
    _status = status;
    if (!cutShort) return;
    setState(() {
      _disposeAnimations();
      _initAnimations();
    });
  }

  void _initAnimations() {
    final item = widget.item;
    _fade = CurvedAnimation(
      parent: widget.animation,
      curve: item.fadeCurve,
      reverseCurve: item.exitCurve,
    );
    if (item.reveal != _Reveal.none) {
      final curve = CurvedAnimation(
        parent: widget.animation,
        curve: item.motionCurve,
        reverseCurve: item.exitCurve,
      );
      _motion = curve;
      if (item.reveal == _Reveal.scale) _scale = _scaleTween.animate(curve);
    }
  }

  void _disposeAnimations() {
    _fade.dispose();
    _motion?.dispose();
    _motion = null;
    _scale = null;
  }

  @override
  void didUpdateWidget(_DownloadStateTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animation != widget.animation ||
        oldWidget.item.reveal != widget.item.reveal) {
      oldWidget.animation.removeStatusListener(_onStatus);
      _disposeAnimations();
      _initAnimations();
      _status = widget.animation.status;
      widget.animation.addStatusListener(_onStatus);
      return;
    }
    // Every build makes new but equal curves; set them in place.
    _fade
      ..curve = widget.item.fadeCurve
      ..reverseCurve = widget.item.exitCurve;
    _motion
      ?..curve = widget.item.motionCurve
      ..reverseCurve = widget.item.exitCurve;
  }

  @override
  void dispose() {
    widget.animation.removeStatusListener(_onStatus);
    _disposeAnimations();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final opacity = FadeTransition(opacity: _fade, child: widget.item);
    return switch (widget.item.reveal) {
      _Reveal.none => opacity,
      _Reveal.scale => ScaleTransition(scale: _scale!, child: opacity),
      _Reveal.height => SizeTransition(
        sizeFactor: _motion!,
        alignment: Alignment.topCenter,
        child: opacity,
      ),
    };
  }
}
