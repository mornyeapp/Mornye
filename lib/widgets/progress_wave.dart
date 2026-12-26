import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart' show mix;
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/decorative_phase.dart';
import 'package:mornye/widgets/on_screen_listener.dart';

/// The phases every view of the playing song shares, so its cover and wave
/// go on in one place where they stopped in another.
abstract final class PlayingPhase {
  static final turn = DecorativePhase(const Duration(seconds: 21));
  static final wave = DecorativePhase(const Duration(milliseconds: 770));
  static int _turns = 0;
  static int _waves = 0;

  /// A view may show just the wave or just a rotating cover.
  static void retain({bool turn = true, bool wave = true}) {
    if (turn && _turns++ == 0) PlayingPhase.turn.start();
    if (wave && _waves++ == 0) PlayingPhase.wave.start();
  }

  static void release({bool turn = true, bool wave = true}) {
    assert(!turn || _turns > 0);
    assert(!wave || _waves > 0);
    if (turn && --_turns == 0) PlayingPhase.turn.stop();
    if (wave && --_waves == 0) PlayingPhase.wave.stop();
  }
}

/// A shelf can stay in the scroll cache long after its last visible pixel.
/// Check it once for all its covers, progress lines and clocks.
class PlayingInView extends StatefulWidget {
  const PlayingInView({super.key, required this.child});

  final Widget child;

  @override
  State<PlayingInView> createState() => _PlayingInViewState();
}

class _PlayingInViewState extends State<PlayingInView> {
  bool _visible = true;

  @override
  Widget build(BuildContext context) => OnScreenListener(
    onChanged: (visible) => setState(() => _visible = visible),
    child: TickerMode(enabled: _visible, child: widget.child),
  );
}

/// How far a song is, as a line whose heard part is a wave.
class ProgressWavePainter extends CustomPainter {
  ProgressWavePainter({
    required this.progress,
    required this.phase,
    required this.swell,
    required this.color,
    required this.textDirection,
    this.stroke = 4,
    bool moving = true,
  }) : _held = moving || swell <= 0 ? null : phase.value,
       super(
         repaint: moving && swell > 0
             ? Listenable.merge([progress, phase])
             : progress,
       );

  final ValueListenable<double> progress;
  final DecorativePhase phase;
  final double? _held;

  /// 0 for a straight line, as while paused, to 1 for the whole wave.
  final double swell;
  final Color color;
  final TextDirection textDirection;
  final double stroke;

  static const _length = 20.0;
  static const _step = 1.5;
  static const _angle = _step / _length * math.pi * 2;
  static final _sinStep = math.sin(_angle);
  static final _cosStep = math.cos(_angle);

  /// Over how much of either end the wave dies down.
  static const _taper = 9.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (textDirection == TextDirection.rtl) {
      canvas
        ..translate(size.width, 0)
        ..scale(-1, 1);
    }
    final y = size.height / 2;
    final left = stroke / 2;
    final right = size.width - stroke / 2;
    if (right <= left) return;
    final end = mix(left, right, progress.value.clamp(0.0, 1.0));
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (end + stroke * 2 < right) {
      canvas.drawLine(
        Offset(end + stroke * 2, y),
        Offset(right, y),
        paint..color = color.withValues(alpha: color.a * 0.3),
      );
    }
    paint.color = color;
    final height = stroke * 0.85 * swell;
    if (height < 0.05 || end <= left) {
      canvas.drawLine(Offset(left, y), Offset(end, y), paint);
      return;
    }
    // The samples have equal spacing. Rotate a unit vector by one step
    // instead of evaluating sine for every point on every frame.
    final angle = -(_held ?? phase.value) * math.pi * 2;
    var sine = math.sin(angle);
    var cosine = math.cos(angle);
    final path = Path()..moveTo(left, y);
    for (var x = left; x < end; x += _step) {
      final near = math.min(1.0, math.min(x - left, end - x) / _taper);
      path.lineTo(x, y + sine * height * near);
      final next = sine * _cosStep + cosine * _sinStep;
      cosine = cosine * _cosStep - sine * _sinStep;
      sine = next;
    }
    canvas.drawPath(path..lineTo(end, y), paint);
  }

  @override
  bool shouldRepaint(ProgressWavePainter oldDelegate) =>
      swell != oldDelegate.swell ||
      color != oldDelegate.color ||
      stroke != oldDelegate.stroke ||
      progress != oldDelegate.progress ||
      phase != oldDelegate.phase ||
      _held != oldDelegate._held ||
      textDirection != oldDelegate.textDirection;
}

/// Where the song on air is, in minutes and seconds.
class PlayingClock extends ConsumerWidget {
  const PlayingClock({super.key, this.style});

  final TextStyle? style;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    int at(Duration position) => position.inSeconds;
    final seconds = TickerMode.valuesOf(context).enabled
        ? ref.watch(playbackPositionProvider.select(at))
        : at(ref.read(playbackPositionProvider));
    return Text(
      formatClock(seconds),
      style: style?.copyWith(
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
      maxLines: 1,
      softWrap: false,
    );
  }
}

/// The song on air as a wave, with its time after it when [timeStyle] is
/// given. It only shows; the player moves through the song.
class ProgressWave extends ConsumerStatefulWidget {
  const ProgressWave({
    super.key,
    required this.duration,
    required this.playing,
    required this.color,
    this.at,
    this.timeStyle,
    this.stroke = 4,
  });

  final Duration duration;
  final bool playing;
  final Color color;

  /// A place that stands still, as a saved session's; null follows the
  /// player.
  final Duration? at;
  final TextStyle? timeStyle;
  final double stroke;

  @override
  ConsumerState<ProgressWave> createState() => _ProgressWaveState();
}

class _ProgressWaveState extends ConsumerState<ProgressWave> {
  final _shown = ValueNotifier(0.0);
  final _seconds = ValueNotifier(0);
  bool _moves = false;

  void _show(Duration position) {
    final length = widget.duration.inMilliseconds;
    _shown.value = length > 0
        ? (position.inMilliseconds / length).clamp(0.0, 1.0)
        : 0;
    _seconds.value = position.inSeconds;
  }

  void _move(bool moves) {
    if (_moves == moves) return;
    _moves = moves;
    moves
        ? PlayingPhase.retain(turn: false)
        : PlayingPhase.release(turn: false);
  }

  @override
  void dispose() {
    _move(false);
    _shown.dispose();
    _seconds.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final at = widget.at;
    final inView = TickerMode.valuesOf(context).enabled;
    final still = MediaQuery.disableAnimationsOf(context);
    _show(at ?? ref.read(playbackPositionProvider));
    if (at == null && inView) {
      ref.listen(playbackPositionProvider, (_, next) => _show(next));
    }
    final swells =
        widget.playing &&
        MaterialMotionScope.allows(context, MaterialMotionTier.mid);
    _move(swells && inView && widget.duration > Duration.zero);
    final line = RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: swells ? 1 : 0),
        duration: still
            ? Duration.zero
            : MotionPace.duration(const Duration(milliseconds: 260)),
        curve: Curves.easeInOut,
        builder: (context, swell, _) => CustomPaint(
          size: Size(double.infinity, widget.stroke * 4),
          painter: ProgressWavePainter(
            progress: _shown,
            phase: PlayingPhase.wave,
            moving: _moves,
            swell: swell,
            color: widget.color,
            stroke: widget.stroke,
            textDirection: Directionality.of(context),
          ),
        ),
      ),
    );
    final style = widget.timeStyle;
    if (style == null) return line;
    return Row(
      children: [
        Expanded(child: line),
        const SizedBox(width: 12),
        ValueListenableBuilder(
          valueListenable: _seconds,
          builder: (context, seconds, _) =>
              Text(formatClock(seconds), style: style, maxLines: 1),
        ),
      ],
    );
  }
}
