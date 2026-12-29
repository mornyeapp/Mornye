import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/decorative_phase.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart'
    show desktopSoftwareRenderingFor;
import 'package:mornye/widgets/on_screen_listener.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;

/// Three equalizer bars that mark the current track in a list.
///
/// The bars move while [playing] and freeze where they are once playback
/// pauses. Reduced motion and Linux software rendering keep them still.
/// A disabled [TickerMode], such as on a covered route, or an inactive
/// window also stops the motion.
///
/// The glyph is decorative: the row it sits in carries the label, so it
/// adds nothing to the semantics tree.
class NowPlayingIndicator extends StatefulWidget {
  const NowPlayingIndicator({
    super.key,
    required this.playing,
    this.color,
    this.size = 16,
  });

  /// Whether playback is running. False holds the bars in place.
  final bool playing;

  /// Bar color. Defaults to [ColorScheme.onPrimaryContainer], the content
  /// color of the current row.
  final Color? color;

  /// Width and height of the square glyph.
  final double size;

  @override
  State<NowPlayingIndicator> createState() => _NowPlayingIndicatorState();
}

class _NowPlayingIndicatorState extends State<NowPlayingIndicator>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  static const _settleSpring = Springs.standardDefaultSpatial;
  final _phase = DecorativePhase(const Duration(milliseconds: 2400));
  bool _motionEnabled = false;
  bool _appActive = true;
  bool _tracksPage = false;
  bool _onScreen = true;
  bool get _animates => _motionEnabled && _appActive && _onScreen;

  /// Material bars settle low on a pause and rise on play: 1 is
  /// the moving bars, 0 the rest. Made on the first change.
  AnimationController? _level;
  bool _settles = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _appActive = lifecycle == null || lifecycle == AppLifecycleState.resumed;
  }

  // A window in the background keeps the glyph but not its animation.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appActive = state == AppLifecycleState.resumed;
    _syncAnimation();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final refreshed = materialRefreshedLayout(context);
    _motionEnabled =
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled &&
        (!refreshed ||
            MaterialMotionScope.of(context).atLeast(MaterialMotionTier.mid)) &&
        !desktopSoftwareRenderingFor(context);
    _tracksPage =
        _motionEnabled &&
        refreshed &&
        Scrollable.maybeOf(context) != null &&
        !MediaQuery.sizeOf(context).isEmpty;
    if (!_tracksPage) _onScreen = true;
    _settles = !MediaQuery.disableAnimationsOf(context) && refreshed;
    _syncAnimation();
  }

  @override
  void didUpdateWidget(NowPlayingIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playing == widget.playing) return;
    if (_settles && _animates) {
      final target = widget.playing ? 1.0 : 0.0;
      final level = _level ??= AnimationController.unbounded(
        vsync: this,
        value: 1 - target,
      );
      level.animateWith(
        SpringSimulation(
          MotionPace.spring(_settleSpring),
          level.value,
          target,
          level.velocity,
          snapToEnd: true,
        ),
      );
    }
    _syncAnimation();
  }

  /// How far the bars are from their rest.
  Animation<double> get _levelAnimation =>
      _level ??
      (!_settles || widget.playing
          ? kAlwaysCompleteAnimation
          : kAlwaysDismissedAnimation);

  void _syncAnimation() {
    if (_animates && widget.playing) {
      _phase.start();
    } else {
      _phase.stop();
    }
    final level = _level;
    if (level == null || _animates && _settles && level.isAnimating) return;
    final target = !_settles || widget.playing ? 1.0 : 0.0;
    if (level.isAnimating || level.value != target) level.value = target;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _level?.dispose();
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color =
        widget.color ?? Theme.of(context).colorScheme.onPrimaryContainer;
    final level = _levelAnimation;
    final bars = ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.square(widget.size),
          painter: _EqualizerPainter(
            progress: _phase,
            color: color,
            level: level == kAlwaysCompleteAnimation ? null : level,
          ),
        ),
      ),
    );
    if (!_tracksPage) return bars;
    return OnScreenListener(
      onChanged: (visible) {
        _onScreen = visible;
        _syncAnimation();
      },
      child: bars,
    );
  }
}

class _EqualizerPainter extends CustomPainter {
  _EqualizerPainter({required this.progress, required this.color, this.level})
    : super(
        repaint: level == null ? progress : Listenable.merge([progress, level]),
      );

  final ValueListenable<double> progress;
  final Color color;

  /// Where the bars are between their rest (0) and their motion (1); null
  /// keeps them moving.
  final Animation<double>? level;

  /// The bars' height at rest, as a fraction of the glyph.
  static const _restFraction = 0.3;

  /// Two waves per bar, each a whole number of cycles per loop so the loop
  /// has no seam. At rest (progress 0) the bars read tall, taller, short.
  static const _waves = [
    (cycles: (3, 5), phase: (0.0, 0.25)),
    (cycles: (4, 7), phase: (0.4, 0.1)),
    (cycles: (2, 6), phase: (0.7, 0.55)),
  ];
  static const _minFraction = 0.25;

  static double _fraction(int bar, double t) {
    final wave = _waves[bar];
    final primary = math.sin(
      2 * math.pi * (wave.cycles.$1 * t + wave.phase.$1),
    );
    final secondary = math.sin(
      2 * math.pi * (wave.cycles.$2 * t + wave.phase.$2),
    );
    final mix = 0.5 + 0.5 * (0.6 * primary + 0.4 * secondary);
    return _minFraction + (1 - _minFraction) * mix;
  }

  @override
  void paint(Canvas canvas, Size size) {
    // Three bars with two equal gaps, rising from the baseline.
    final barWidth = size.width / 5;
    final paint = Paint()..color = color;
    final level = this.level?.value ?? 1;
    for (var bar = 0; bar < _waves.length; bar++) {
      final fraction = _fraction(bar, progress.value);
      final height =
          size.height *
          (level == 1
              ? fraction
              : _restFraction + (fraction - _restFraction) * level);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            bar * barWidth * 2,
            size.height - height,
            barWidth,
            height,
          ),
          Radius.circular(barWidth / 2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_EqualizerPainter oldDelegate) =>
      color != oldDelegate.color ||
      progress != oldDelegate.progress ||
      level != oldDelegate.level;
}
