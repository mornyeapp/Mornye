import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/song_sound_check.dart' show SoundMap;
import 'package:mornye/screens/onboarding/onboarding_motion.dart'
    show mix, segment, springAt;
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/decorative_phase.dart';
import 'package:mornye/widgets/on_screen_listener.dart';

/// A song's sound as dots: along a wave with one dot for every couple of kHz
/// it holds, and once it was checked, one for every tone heard in it.
class SoundPicture extends StatefulWidget {
  const SoundPicture({
    super.key,
    required this.kiloHertz,
    required this.map,
    this.lossy = false,
    this.gone = false,
    this.moves = false,
    this.working = false,
    this.watched = false,
    this.reach,
    this.reachLabel,
    this.end,
    this.cut = false,
  });

  /// The song's sample rate, for the number of dots along the wave.
  final double kiloHertz;
  final SoundMap? map;

  /// Every third dot is hollow: some of the sound was left out.
  final bool lossy;

  /// The dots are pale: there is no file to hear.
  final bool gone;

  /// The wave runs, as it does while the song plays.
  final bool moves;
  final bool working;

  /// Whether the check was watched, so its drawing takes its time.
  final bool watched;

  /// Where the sound ends, from 0 to 1 of the drawing's height, and in words.
  final double? reach;
  final String? reachLabel;

  /// Whether much of the height above [reach] is empty.
  final bool cut;

  /// The song's length, at the foot of the drawing.
  final String? end;

  static const waveHeight = 92.0;
  static const drawnHeight = 150.0;

  @override
  State<SoundPicture> createState() => _SoundPictureState();
}

class _SoundPictureState extends State<SoundPicture>
    with TickerProviderStateMixin {
  static final _grow = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 260,
    ratio: 0.8,
  );
  static final _count = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 120,
    ratio: 0.8,
  );

  bool get _drawn => widget.map != null || widget.working;
  double get _targetHeight =>
      _drawn ? SoundPicture.drawnHeight : SoundPicture.waveHeight;

  late final _height = AnimationController.unbounded(
    vsync: this,
    value: _targetHeight,
  );
  late final _dots = AnimationController.unbounded(
    vsync: this,
    value: _dotsOf(widget),
  );
  late final _sweep = AnimationController(vsync: this);
  late final _words = AnimationController(vsync: this);

  /// The drawing and what it says of its height. Both stay until the dots are
  /// back on the wave.
  late SoundMap? _map = widget.map;
  late ({double? reach, String? label, bool cut}) _said = _saidBy(widget);

  static ({double? reach, String? label, bool cut}) _saidBy(
    SoundPicture widget,
  ) => (reach: widget.reach, label: widget.reachLabel, cut: widget.cut);

  /// The wave's own slow run, and the quick one of a check at work.
  final _run = DecorativePhase(const Duration(milliseconds: 12600));
  final _rush = DecorativePhase(const Duration(milliseconds: 1700));

  bool _visible = true;
  bool get _still =>
      !_visible ||
      !MaterialMotionScope.allows(
        context,
        MaterialMotionTier.mid,
        MotionArea.pictures,
      ) ||
      !TickerMode.valuesOf(context).enabled;

  static double _dotsOf(SoundPicture widget) => widget.kiloHertz * 0.56;

  @override
  void initState() {
    super.initState();
    if (widget.map != null) _sweep.value = 1;
    if (widget.reachLabel != null) _words.value = 1;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncPhases();
  }

  void _syncPhases() {
    final shown = !_still;
    if (!shown) {
      // A check can finish while the facts are scrolled away. Return to
      // the complete result without replaying an old sweep.
      if (_height.isAnimating) _height.value = _targetHeight;
      if (_dots.isAnimating) _dots.value = _dotsOf(widget);
      if (_sweep.isAnimating) _sweep.value = widget.map == null ? 0 : 1;
      if (_words.isAnimating) _words.value = widget.reachLabel == null ? 0 : 1;
    }
    shown && (widget.moves || widget.working) && _sweep.value < 1
        ? _run.start()
        : _run.stop();
    shown && widget.working && widget.map == null
        ? _rush.start()
        : _rush.stop();
  }

  void _spring(
    AnimationController controller,
    SpringDescription spring,
    double to,
  ) {
    if (_still) {
      controller.value = to;
      return;
    }
    controller.animateWith(
      SpringSimulation(
        MotionPace.spring(spring),
        controller.value,
        to,
        controller.velocity,
        snapToEnd: true,
      ),
    );
  }

  @override
  void didUpdateWidget(SoundPicture oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_dotsOf(oldWidget) != _dotsOf(widget)) {
      _spring(_dots, _count, _dotsOf(widget));
    }
    final drawnBefore = oldWidget.map != null || oldWidget.working;
    if (drawnBefore != _drawn) {
      _spring(_height, _grow, _targetHeight);
    }
    if (oldWidget.map != widget.map) {
      if (widget.map != null) _map = widget.map;
      if (_still) {
        _sweep.value = widget.map == null ? 0 : 1;
      } else if (widget.map == null) {
        _sweep.animateBack(
          0,
          duration: MotionPace.duration(const Duration(milliseconds: 280)),
        );
      } else {
        _sweep
          ..duration = MotionPace.duration(
            Duration(milliseconds: widget.watched ? 1500 : 620),
          )
          // From where the last drawing has got to on its way back.
          ..forward(from: _sweep.value == 1 ? 0 : null).whenCompleteOrCancel(
            () {
              if (mounted) _syncPhases();
            },
          );
      }
    }
    if (widget.reachLabel != null) _said = _saidBy(widget);
    if ((oldWidget.reachLabel == null) != (widget.reachLabel == null)) {
      if (widget.reachLabel == null) {
        _still
            ? _words.value = 0
            : _words.animateBack(
                0,
                duration: MotionPace.duration(
                  const Duration(milliseconds: 160),
                ),
              );
      } else if (_still) {
        _words.value = 1;
      } else {
        _words
          ..duration = MotionPace.duration(const Duration(milliseconds: 520))
          ..forward(from: 0);
      }
    }
    _syncPhases();
  }

  @override
  void dispose() {
    _height.dispose();
    _dots.dispose();
    _sweep.dispose();
    _words.dispose();
    _run.dispose();
    _rush.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final picture = ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _height,
        builder: (context, child) => SizedBox(
          height: _height.value,
          width: double.infinity,
          child: child,
        ),
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _SoundPainter(
              dots: _dots,
              sweep: _sweep,
              words: _words,
              run: _run,
              rush: _rush,
              map: _map,
              look: (
                accent: scheme.primary,
                quiet: scheme.onSurfaceVariant,
                strong: scheme.onSurface,
                ground: scheme.surfaceContainerHigh,
                dark: scheme.brightness == Brightness.dark,
              ),
              lossy: widget.lossy,
              gone: widget.gone,
              reach: _said.reach,
              reachLabel: _said.label,
              cut: _said.cut,
              end: widget.end,
              style: (theme.textTheme.labelMedium ?? const TextStyle())
                  .copyWith(height: 1),
              scaler: MediaQuery.textScalerOf(
                context,
              ).clamp(maxScaleFactor: 1.3),
              direction: Directionality.of(context),
            ),
          ),
        ),
      ),
    );
    return OnScreenListener(
      onChanged: (visible) {
        _visible = visible;
        _syncPhases();
      },
      child: picture,
    );
  }
}

typedef _Look = ({
  Color accent,
  Color quiet,
  Color strong,
  Color ground,
  bool dark,
});

class _SoundPainter extends CustomPainter {
  _SoundPainter({
    required this.dots,
    required this.sweep,
    required this.words,
    required this.run,
    required this.rush,
    required this.map,
    required this.look,
    required this.lossy,
    required this.gone,
    required this.reach,
    required this.reachLabel,
    required this.cut,
    required this.end,
    required this.style,
    required this.scaler,
    required this.direction,
  }) : super(repaint: Listenable.merge([dots, sweep, words, run, rush]));

  /// The distance between two dots of the drawing.
  static const _step = 5.4;

  /// The room of the times under the drawing, and of the words over it.
  static const _foot = 20.0;
  static const _head = 22.0;

  /// The sizes the drawing's dots are sorted into, each with its color.
  static const _shades = 18;
  static const _wholeTurn = math.pi * 2;

  final Animation<double> dots;
  final Animation<double> sweep;
  final Animation<double> words;
  final DecorativePhase run;
  final DecorativePhase rush;
  final SoundMap? map;
  final _Look look;
  final bool lossy;
  final bool gone;
  final double? reach;
  final String? reachLabel;
  final bool cut;
  final String? end;
  final TextStyle style;
  final TextScaler scaler;
  final TextDirection direction;

  late final List<Color> _colors = [
    for (var i = 0; i < _shades; i++)
      _colorAt(math.pow((i + 0.5) / _shades, 2).toDouble()),
  ];

  /// The levels at the drawing's dots, kept while there are as many.
  Float32List _levels = Float32List(0);
  (int, int) _grid = (0, 0);

  /// Quiet tones sink into the card and loud ones stand out from it.
  Color _colorAt(double level) {
    if (level < 0.6) {
      return Color.lerp(look.ground, look.accent, 0.36 + 0.64 * level / 0.6)!;
    }
    return Color.lerp(
      look.accent,
      look.dark ? Colors.white : Colors.black,
      (level - 0.6) / 0.4 * (look.dark ? 0.62 : 0.42),
    )!;
  }

  double _waveAt(double x, double middle, double reach) {
    final quick = (run.value * 3 + rush.value) * _wholeTurn;
    final slow = run.value * _wholeTurn;
    return middle -
        math.sin(x * _wholeTurn * 1.5 + quick + 0.5) *
            reach *
            (0.55 + 0.45 * math.sin(x * _wholeTurn * 0.5 + 0.8 + slow));
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    // The time runs from left to right in every language, as in the player.
    final bottom = size.height - _foot;
    final tall = ((size.height - SoundPicture.waveHeight) / 58).clamp(0.0, 1.0);
    final middle = mix(size.height / 2, (bottom + 6) / 2 + 4, tall);
    final swing = math.min(30.0, bottom * 0.33);
    final passed = map == null ? 0.0 : sweep.value * 1.1;
    if (passed < 1.06) _paintWave(canvas, size, middle, swing, passed);
    if (map case final map?) {
      _paintTones(canvas, size, map, bottom, middle, swing, passed);
    }
    if (words.value > 0) _paintWords(canvas, size, bottom);
  }

  void _paintWave(
    Canvas canvas,
    Size size,
    double middle,
    double swing,
    double passed,
  ) {
    final count = dots.value;
    if (count <= 0) return;
    final radius = (size.width / count * 0.25).clamp(1.7, 3.4);
    final tone = gone ? look.quiet : _colorAt(0.62);
    final paint = Paint();
    for (var i = 0; i < count.ceil(); i++) {
      final x = (i + 0.5) / count;
      final left = map == null ? 0.0 : ((passed - x) / 0.06).clamp(0.0, 1.0);
      final alpha = (count - i).clamp(0.0, 1.0) * (1 - left);
      if (alpha < 0.02 || x > 1) continue;
      final at = Offset(3 + x * (size.width - 6), _waveAt(x, middle, swing));
      if (!gone && lossy && i % 3 == 1) {
        canvas.drawCircle(
          at,
          radius - 0.6,
          Paint()
            ..color = look.quiet.withValues(alpha: alpha * 0.7)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2,
        );
        continue;
      }
      paint.color = tone.withValues(alpha: gone ? alpha * 0.5 : alpha);
      canvas.drawCircle(at, radius, paint);
    }
  }

  void _paintTones(
    Canvas canvas,
    Size size,
    SoundMap map,
    double bottom,
    double middle,
    double swing,
    double passed,
  ) {
    final columns = (size.width / _step).floor();
    final rows = math.max(1, ((bottom - _head) / _step).floor());
    if (columns < 1) return;
    final inset = (size.width - columns * _step) / 2 + _step / 2;
    if (_grid != (columns, rows)) {
      _grid = (columns, rows);
      _levels = map.levelsIn(columns, rows);
    }
    final settled = List.generate(_shades, (_) => <double>[]);
    final paint = Paint();
    for (var column = 0; column < columns; column++) {
      final x = (column + 0.5) / columns;
      final along = ((passed - x) / 0.1).clamp(0.0, 1.0);
      if (along <= 0) break;
      final grown = along < 1
          ? springAt(along * 0.5, stiffness: 300, damping: 0.55)
          : 1.0;
      final from = along < 1 ? _waveAt(x, middle, swing) : 0.0;
      final settling = (along * 1.6).clamp(0.0, 1.0);
      final left = inset + column * _step;
      for (var row = 0; row < rows; row++) {
        final level = _levels[column * rows + row];
        if (level < 0.002) continue;
        final y = bottom - 3 - (row + 0.5) * _step;
        final shade = (math.sqrt(level) * _shades).floor().clamp(
          0,
          _shades - 1,
        );
        if (along == 1) {
          settled[shade]
            ..add(left)
            ..add(y);
          continue;
        }
        paint.color = _colors[shade];
        canvas.drawCircle(
          Offset(left, mix(from, y, settling)),
          math.max(0, _radiusOf(shade) * grown),
          paint,
        );
      }
    }
    final round = Paint()..strokeCap = StrokeCap.round;
    for (var shade = 0; shade < _shades; shade++) {
      if (settled[shade].isEmpty) continue;
      canvas.drawRawPoints(
        ui.PointMode.points,
        Float32List.fromList(settled[shade]),
        round
          ..color = _colors[shade]
          ..strokeWidth = _radiusOf(shade) * 2,
      );
    }
  }

  static double _radiusOf(int shade) => 0.75 + 1.7 * (shade + 0.5) / _shades;

  void _paintWords(Canvas canvas, Size size, double bottom) {
    final shown = words.value;
    TextPainter painter(
      String text,
      double fontSize,
      FontWeight weight,
      Color ink,
    ) => TextPainter(
      text: TextSpan(
        text: text,
        style: style.copyWith(
          fontSize: fontSize,
          fontWeight: weight,
          color: ink.withValues(alpha: shown),
        ),
      ),
      textDirection: direction,
      textScaler: scaler,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: size.width - 8);
    void put(
      TextPainter words, {
      double? start,
      double? end,
      required double y,
    }) {
      words.paint(canvas, Offset(start ?? end! - words.width, y));
      words.dispose();
    }

    final quiet = look.quiet;
    if (end case final end?) {
      final zero = painter('0:00', 11.5, FontWeight.w500, quiet);
      put(zero, start: 3, y: size.height - zero.height - 1);
      final last = painter(end, 11.5, FontWeight.w500, quiet);
      put(last, end: size.width - 3, y: size.height - last.height - 1);
    }
    final label = reachLabel;
    final reach = this.reach;
    if (label == null) return;
    if (!cut || reach == null) {
      final top = painter(label, 12, FontWeight.w600, quiet);
      put(top, end: size.width - 3, y: 2);
      return;
    }
    final y = bottom - 7 - (bottom - _head) * reach.clamp(0.0, 1.0);
    final line = Paint()
      ..color = quiet
      ..strokeWidth = 1.3;
    final stop = mix(3, size.width - 3, segment(shown, 0, 1));
    for (var x = 3.0; x < stop; x += 7) {
      canvas.drawLine(Offset(x, y), Offset(math.min(x + 3, stop), y), line);
    }
    final words_ = painter(label, 13, FontWeight.w600, look.strong);
    put(words_, end: size.width - 4, y: math.max(0, y - words_.height - 6));
  }

  @override
  bool shouldRepaint(_SoundPainter oldDelegate) =>
      map != oldDelegate.map ||
      look != oldDelegate.look ||
      lossy != oldDelegate.lossy ||
      gone != oldDelegate.gone ||
      reach != oldDelegate.reach ||
      reachLabel != oldDelegate.reachLabel ||
      cut != oldDelegate.cut ||
      end != oldDelegate.end ||
      style != oldDelegate.style ||
      scaler != oldDelegate.scaler;
}
