import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/music_recognition_provider.dart';
import 'package:mornye/services/sound_bands.dart';

/// Three bars that follow the low, the middle and the high part of what the
/// microphone hears. A quiet room leaves three dots, and while the answer is
/// on its way the dots swell one after the other.
class IdentifyBars extends ConsumerStatefulWidget {
  const IdentifyBars({
    super.key,
    required this.size,
    required this.color,
    required this.phase,
  });

  final double size;
  final Color color;
  final RecognitionPhase phase;

  @override
  ConsumerState<IdentifyBars> createState() => _IdentifyBarsState();
}

class _IdentifyBarsState extends ConsumerState<IdentifyBars>
    with SingleTickerProviderStateMixin {
  /// What reduced motion shows while the microphone is on.
  static const _still = (low: .45, middle: .8, high: .35);
  static const _silence = (low: 0.0, middle: 0.0, high: 0.0);

  /// More than this waits only when the app was held up, and is left out.
  static const _mostWaiting = 12;

  late final Ticker _ticker = createTicker(_tick);
  late final AppLifecycleListener _lifecycle;
  final _levels = ValueNotifier<SoundBand>(_silence);
  final _waiting = ListQueue<SoundBand>();
  SoundBand _target = _silence;
  Duration? _last;
  double _due = 0;
  double _clock = 0;
  int _emptyHops = 0;
  bool _reduced = false;
  bool _onStage = false;

  bool get _hears => widget.phase == RecognitionPhase.listening;
  bool get _searches => widget.phase == RecognitionPhase.processing;
  bool get _moves =>
      _onStage &&
      !_reduced &&
      WidgetsBinding.instance.lifecycleState != AppLifecycleState.hidden &&
      WidgetsBinding.instance.lifecycleState != AppLifecycleState.paused;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onStateChange: (_) => _follow());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.disableAnimationsOf(context);
    _onStage = TickerMode.valuesOf(context).enabled;
    _follow();
  }

  @override
  void didUpdateWidget(IdentifyBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.phase != widget.phase) _follow();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _ticker.dispose();
    _levels.dispose();
    super.dispose();
  }

  void _follow() {
    if (!_hears || !_moves) {
      _waiting.clear();
      _target = _silence;
    }
    if (!_moves) {
      _stop();
      _levels.value = _reduced && _hears ? _still : _silence;
      return;
    }
    if (_searches || _levels.value != _silence) _wake();
  }

  void _hear(List<SoundBand> bands) {
    if (bands.isEmpty || !_hears || !_moves) return;
    final start = math.max(0, bands.length - _mostWaiting);
    if (!_ticker.isActive && bands.skip(start).every((b) => b == _silence)) {
      return;
    }
    for (var i = start; i < bands.length; i++) {
      if (_waiting.length == _mostWaiting) _waiting.removeFirst();
      _waiting.addLast(bands[i]);
    }
    // The first sample is ready now. Space the rest at the capture rate.
    if (!_ticker.isActive) _target = _waiting.removeFirst();
    _wake();
  }

  void _wake() {
    if (!_ticker.isActive) _ticker.start();
  }

  void _stop() {
    _ticker.stop();
    _last = null;
    _due = 0;
    _emptyHops = 0;
  }

  static SoundBand _ease(SoundBand from, SoundBand to, double seconds) {
    double ease(double a, double b) =>
        a == b ? a : a + (b - a) * (1 - math.exp(-seconds * (b > a ? 26 : 9)));
    return (
      low: ease(from.low, to.low),
      middle: ease(from.middle, to.middle),
      high: ease(from.high, to.high),
    );
  }

  /// Split a late frame at sample boundaries so a brief beat still shows up.
  SoundBand _advance(double seconds) {
    var levels = _levels.value;
    while (seconds >= SoundBands.hopSeconds - _due) {
      final step = SoundBands.hopSeconds - _due;
      levels = _ease(levels, _target, step);
      seconds -= step;
      _due = 0;
      if (_waiting.isNotEmpty) {
        _target = _waiting.removeFirst();
        _emptyHops = 0;
      } else if (++_emptyHops >= _mostWaiting) {
        // A stalled microphone should settle back to dots and stop ticking.
        _target = _silence;
      }
    }
    _due += seconds;
    return _ease(levels, _target, seconds);
  }

  void _tick(Duration now) {
    final seconds = math.min((now - (_last ?? now)).inMicroseconds / 1e6, .1);
    _last = now;
    _clock += seconds;
    double swell(int bar) =>
        .3 * math.max(0, math.sin((_clock * 1.1 - bar * .16) * 2 * math.pi));
    final next = _searches
        ? _ease(_levels.value, (
            low: swell(0),
            middle: swell(1),
            high: swell(2),
          ), seconds)
        : _advance(seconds);
    final rests =
        !_searches &&
        _waiting.isEmpty &&
        _target == _silence &&
        next.low + next.middle + next.high < .01;
    _levels.value = rests ? _silence : next;
    if (rests) _stop();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      musicRecognitionProvider.select((state) => state.bands),
      (_, bands) => _hear(bands),
    );
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.square(widget.size),
          painter: _BarsPainter(_levels, widget.color),
        ),
      ),
    );
  }
}

class _BarsPainter extends CustomPainter {
  _BarsPainter(this.levels, this.color) : super(repaint: levels);

  final ValueListenable<SoundBand> levels;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final width = size.width / 5;
    final (:low, :middle, :high) = levels.value;
    for (final (bar, level) in [low, middle, high].indexed) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(width * (bar * 2 + .5), size.height / 2),
            width: width,
            height: width + (size.height - width) * level,
          ),
          Radius.circular(width / 2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_BarsPainter oldDelegate) =>
      oldDelegate.levels != levels || oldDelegate.color != color;
}
