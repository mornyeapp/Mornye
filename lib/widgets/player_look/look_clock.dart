import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/look_clock.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/look_colors.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/player_look/look_clock_painters.dart';
import 'package:mornye/widgets/player_look/look_playback.dart';
import 'package:mornye/widgets/progress_wave.dart';

/// The time of day, which a test or a picture can hold.
abstract final class LookNow {
  static DateTime Function() read = DateTime.now;
}

/// Rebuilds when the minute changes while it is on screen.
class LookMinute extends StatefulWidget {
  const LookMinute({super.key, required this.builder});

  final Widget Function(BuildContext context, DateTime now) builder;

  @override
  State<LookMinute> createState() => _LookMinuteState();
}

class _LookMinuteState extends State<LookMinute> {
  Timer? _next;

  @override
  void dispose() {
    _next?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = LookNow.read();
    _next?.cancel();
    if (TickerMode.valuesOf(context).enabled) {
      _next = Timer(
        Duration(milliseconds: 60020 - now.second * 1000 - now.millisecond),
        () => setState(() {}),
      );
    }
    return widget.builder(context, now);
  }
}

/// The clock of a lock screen in the size of its box.
class LookClockView extends StatelessWidget {
  const LookClockView({
    super.key,
    required this.clock,
    required this.size,
    required this.dye,
    required this.cover,
    this.scale = 1,
    this.align = 0,
    this.on = (cover: false, past: true),
  });

  final LookClock clock;
  final Size size;

  /// The cover's color, and the cover itself for digits that show it.
  final LookDye dye;
  final Widget Function(double side) cover;

  /// Pixels of the screen for one of [size].
  final double scale;

  /// The side three digits keep to: 0 left, 1 right.
  final double align;
  final LookDialOn on;

  @override
  Widget build(BuildContext context) => LookMinute(
    builder: (context, now) => Semantics(
      label:
          (MediaQuery.alwaysUse24HourFormatOf(context)
                  ? DateFormat.Hm(context.l10n.localeName)
                  : DateFormat.jm(context.l10n.localeName))
              .format(now),
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: clock.face == LookFace.hands
              ? _Hands(dial: clock.dial, size: size, on: on)
              : _Digits(view: this, digits: _digitsOf(context, now)),
        ),
      ),
    ),
  );

  List<String> _digitsOf(BuildContext context, DateTime now) {
    final whole = MediaQuery.alwaysUse24HourFormatOf(context);
    final hour = whole ? now.hour : (now.hour + 11) % 12 + 1;
    final minute = now.minute;
    // Tubes always stand four, and digits over each other line up.
    final padded =
        whole ||
        clock.face == LookFace.tubes ||
        clock.face != LookFace.flip && clock.face.flowIn(size) != LookFlow.row;
    return [
      hour < 10 && !padded ? '' : '${hour ~/ 10}',
      '${hour % 10}',
      '${minute ~/ 10}',
      '${minute % 10}',
    ];
  }
}

/// Digits, which roll, turn over or light up as the minute changes.
class _Digits extends ConsumerStatefulWidget {
  const _Digits({required this.view, required this.digits});

  final LookClockView view;
  final List<String> digits;

  @override
  ConsumerState<_Digits> createState() => _DigitsState();
}

class _DigitsState extends ConsumerState<_Digits>
    with TickerProviderStateMixin {
  late final _change = AnimationController(
    vsync: SteadyStartTicks(this, smoothGaps: true),
    duration: const Duration(milliseconds: 750),
    value: 1,
  );
  late final _swell = AnimationController(vsync: this);
  final _glyphs = LookGlyphs();
  late var _digits = [for (final digit in widget.digits) LookDigit(digit)];
  var _wave = LookPhase(PlayingPhase.wave);
  bool _waving = false;
  bool? _raised;

  LookClock get _clock => widget.view.clock;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _follow();
  }

  @override
  void didUpdateWidget(_Digits old) {
    super.didUpdateWidget(old);
    _follow();
    final now = widget.digits;
    if ([
      for (final (i, digit) in _digits.indexed) digit.now != now[i],
    ].contains(true)) {
      final same = old.view.clock.face == _clock.face;
      _digits = [
        for (final (i, digit) in _digits.indexed)
          LookDigit(now[i], same ? digit.now : null),
      ];
      if (same && LookStill.moves(context) && !_still) {
        _change.forward(from: 0);
      } else {
        _change.value = 1;
      }
    }
  }

  bool get _still => MaterialMotionScope.reduced(context);

  /// The wave in digits the song fills, as the timeline has it.
  void _follow() {
    final live = LookStill.moves(context);
    final still = !live || _still;
    if (still && _change.isAnimating) _change.value = 1;
    final fills = _clock.face.fills && _clock.fill == LookFill.song;
    final raised = fills && LookPlayback.of(context).playing;
    final moves =
        raised &&
        live &&
        MaterialMotionScope.allows(
          context,
          MaterialMotionTier.mid,
          MotionArea.player,
        ) &&
        !ref.read(calmAnimationsProvider(MotionArea.player));
    _wave = _wave.moving(moves);
    if (moves != _waving) {
      _waving = moves;
      moves
          ? PlayingPhase.retain(turn: false)
          : PlayingPhase.release(turn: false);
    }
    final swell = raised ? 1.0 : 0.0;
    if (_raised == null || still || !fills) {
      if (_swell.isAnimating || _swell.value != swell) _swell.value = swell;
    } else if (raised != _raised) {
      _swell.animateTo(
        swell,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
      );
    }
    _raised = raised;
  }

  @override
  void dispose() {
    if (_waving) PlayingPhase.release(turn: false);
    _change.dispose();
    _swell.dispose();
    _glyphs.clear();
    super.dispose();
  }

  CustomPainter _painter(BuildContext context, {bool masked = false}) {
    final view = widget.view;
    final scheme = Theme.of(context).colorScheme;
    final place = _clock.fill == LookFill.song && _clock.face.fills
        ? LookPlayback.of(context).place
        : null;
    return switch (_clock.face) {
      LookFace.flip => LookFlipPainter(
        card: _clock.card,
        digits: _digits,
        change: _change,
        glyphs: _glyphs,
        dye: view.dye,
      ),
      LookFace.tubes => LookTubesPainter(
        glow: _clock.glow,
        digits: _digits,
        change: _change,
        dye: view.dye,
      ),
      _ => LookDigitsPainter(
        clock: _clock,
        digits: _digits,
        change: _change,
        glyphs: _glyphs,
        strong: scheme.primary,
        ink: scheme.onSurface,
        quiet: Color.lerp(scheme.surface, scheme.primary, .3)!,
        align: view.align,
        place: place == null || LookStill.moves(context)
            ? place
            : AlwaysStoppedAnimation(place.value),
        phase: _wave,
        swell: _swell,
        masked: masked,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.view.size;
    final covered = _clock.face.fills && _clock.fill == LookFill.cover;
    if (!covered) return CustomPaint(size: size, painter: _painter(context));
    final digits = _painter(context, masked: true) as LookDigitsPainter;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (_clock.face == LookFace.dots)
          CustomPaint(painter: _OffDots(digits)),
        _Through(
          painter: digits,
          change: _change,
          size: size,
          scale: widget.view.scale,
          child: widget.view.cover(
            size.longestSide + _Through.beyond(size) * 2,
          ),
        ),
      ],
    );
  }
}

/// The dots that are off, under digits that show the cover.
class _OffDots extends CustomPainter {
  _OffDots(this.digits) : super(repaint: digits.change);

  final LookDigitsPainter digits;

  @override
  void paint(Canvas canvas, Size size) => digits.paintOff(canvas, size);

  @override
  bool shouldRepaint(_OffDots old) =>
      old.digits.ink != digits.ink || digits.shouldRepaint(old.digits);
}

/// A cover seen through the shape that [painter] draws. Its dark parts get
/// lighter on a dark page, and its bright ones darker on a light one, so the
/// time is readable on any cover.
class _Through extends StatefulWidget {
  const _Through({
    required this.painter,
    required this.change,
    required this.size,
    required this.scale,
    required this.child,
  });

  final CustomPainter painter;
  final Animation<double> change;
  final Size size;
  final double scale;
  final Widget child;

  /// Round digits reach a little out of their box.
  static double beyond(Size size) => size.shortestSide * .03;

  @override
  State<_Through> createState() => _ThroughState();
}

class _ThroughState extends State<_Through> {
  ui.Image? _shape;
  Object? _made;

  /// Room around the shape. A pixel the mask covers only in part would show
  /// the cover as a thin line.
  static const _edge = 1.0;

  double get _around => _Through.beyond(widget.size) + _edge;

  void _draw() {
    final key = (widget.size, widget.scale, widget.change.value);
    if (key == _made) return;
    _made = key;
    final scale = widget.scale.clamp(.5, 4.0);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..scale(scale)
      ..translate(_around, _around);
    widget.painter.paint(canvas, widget.size);
    final picture = recorder.endRecording();
    final old = _shape;
    _shape = picture.toImageSync(
      ((widget.size.width + _around * 2) * scale).ceil(),
      ((widget.size.height + _around * 2) * scale).ceil(),
    );
    picture.dispose();
    if (old == null) return;
    // The frame on the screen still shows the old one.
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  @override
  void didUpdateWidget(_Through old) {
    super.didUpdateWidget(old);
    if (widget.painter.shouldRepaint(old.painter)) _made = null;
  }

  @override
  void dispose() {
    _shape?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final dye = LookDye.of(scheme.primary);
    final side = widget.size.longestSide + _Through.beyond(widget.size) * 2;
    return OverflowBox(
      maxWidth: widget.size.width + _around * 2,
      maxHeight: widget.size.height + _around * 2,
      child: AnimatedBuilder(
        animation: widget.change,
        builder: (context, child) {
          _draw();
          final scale = widget.scale.clamp(.5, 4.0);
          return ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (_) => ui.ImageShader(
              _shape!,
              TileMode.clamp,
              TileMode.clamp,
              Matrix4.diagonal3Values(1 / scale, 1 / scale, 1).storage,
              filterQuality: FilterQuality.medium,
            ),
            child: Padding(padding: const EdgeInsets.all(_edge), child: child),
          );
        },
        // Over the cover in the mask's own layer, not in one more.
        child: ClipRect(
          child: CustomPaint(
            foregroundPainter: _Dyed(
              dark ? dye(.56, .07) : dye(.6, .09),
              dark ? BlendMode.lighten : BlendMode.darken,
            ),
            child: OverflowBox(
              maxWidth: side,
              maxHeight: side,
              child: SizedBox.square(dimension: side, child: widget.child),
            ),
          ),
        ),
      ),
    );
  }
}

class _Dyed extends CustomPainter {
  const _Dyed(this.color, this.blend);

  final Color color;
  final BlendMode blend;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRect(
    Offset.zero & size,
    Paint()
      ..color = color
      ..blendMode = blend,
  );

  @override
  bool shouldRepaint(_Dyed old) => old.color != color || old.blend != blend;
}

/// Hands that go around: the second hand once a second.
class _Hands extends ConsumerStatefulWidget {
  const _Hands({required this.dial, required this.size, required this.on});

  final LookDial dial;
  final Size size;
  final LookDialOn on;

  @override
  ConsumerState<_Hands> createState() => _HandsState();
}

class _HandsState extends ConsumerState<_Hands>
    with SingleTickerProviderStateMixin {
  /// Draws while the second hand swings out.
  late final _swing = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
    value: 1,
  );
  final _glyphs = LookGlyphs();
  Timer? _second;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _wait();
  }

  void _wait() {
    _second?.cancel();
    if (!LookStill.moves(context)) return;
    final now = LookNow.read();
    _second = Timer(Duration(milliseconds: 1002 - now.millisecond), () {
      if (_swings) {
        _swing.forward(from: 0);
      } else {
        setState(() {});
      }
      _wait();
    });
  }

  bool get _swings =>
      LookStill.moves(context) &&
      !MaterialMotionScope.reduced(context) &&
      !ref.read(calmAnimationsProvider(MotionArea.player));

  @override
  void dispose() {
    _second?.cancel();
    _swing.dispose();
    _glyphs.clear();
    super.dispose();
  }

  /// A picture of a clock has its second hand where it hides nothing.
  static DateTime _held() {
    final now = LookNow.read();
    return DateTime(now.year, now.month, now.day, now.hour, now.minute, 36);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CustomPaint(
      size: widget.size,
      painter: LookHandsPainter(
        dial: widget.dial,
        time: LookStill.moves(context) ? LookNow.read : _held,
        glyphs: _glyphs,
        strong: scheme.primary,
        ink: scheme.onSurface,
        page: scheme.surface,
        on: widget.on,
        swings: _swings,
        repaint: _swing,
      ),
    );
  }
}

/// The day in words of [size], in short where the long ones are too wide, or
/// as the sheet of a calendar.
class LookDateView extends StatefulWidget {
  const LookDateView({
    super.key,
    required this.date,
    required this.width,
    required this.size,
    double? room,
    required this.align,
    required this.dye,
  }) : room = room ?? size;

  final LookDate date;
  final double width;
  final double size;
  final double align;

  /// The size at which its words have to fit into [width].
  final double room;
  final LookDye dye;

  /// The day in letters of [style], in short where it would not fit [width].
  static String wordsOf(
    LookDate date,
    String locale,
    DateTime now,
    TextStyle style,
    double width,
  ) {
    final short = '${DateFormat.E(locale).format(now)} ${now.day}';
    if (date == LookDate.short) return short;
    for (final words in [
      DateFormat.MMMMEEEEd(locale).format(now),
      DateFormat.MMMEd(locale).format(now),
    ]) {
      final painter = TextPainter(
        text: TextSpan(text: words, style: style),
        textDirection: TextDirection.ltr,
      )..layout();
      final fits = painter.width <= width;
      painter.dispose();
      if (fits) return words;
    }
    return short;
  }

  /// The day as the sheet of a calendar.
  static LookSheetPainter sheetOf(
    String locale,
    DateTime now,
    LookGlyphs glyphs,
    LookDye dye,
  ) => LookSheetPainter(
    month: DateFormat.MMM(locale).format(now).replaceAll('.', '').toUpperCase(),
    day: '${now.day}',
    name: DateFormat.EEEE(locale).format(now),
    glyphs: glyphs,
    dye: dye,
  );

  static TextStyle style(BuildContext context, double size) =>
      Theme.of(context).textTheme.titleMedium!.copyWith(
        fontSize: size,
        // Text that is taller than its box fades out at its foot.
        height: 1.2,
        letterSpacing: 0,
        fontWeight: FontWeight.w600,
        color: Theme.of(context).colorScheme.primary,
      );

  @override
  State<LookDateView> createState() => _LookDateViewState();
}

class _LookDateViewState extends State<LookDateView> {
  final _glyphs = LookGlyphs();

  @override
  void dispose() {
    _glyphs.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final locale = context.l10n.localeName;
    final align = Alignment(widget.align * 2 - 1, -1);
    return LookMinute(
      builder: (context, now) {
        if (widget.date == LookDate.sheet) {
          final wide = widget.size * LookClock.sheetWide;
          return Semantics(
            label: DateFormat.MMMMEEEEd(locale).format(now),
            child: OverflowBox(
              alignment: align,
              minWidth: 0,
              minHeight: 0,
              maxWidth: double.infinity,
              maxHeight: double.infinity,
              child: RepaintBoundary(
                child: CustomPaint(
                  size: Size(wide, wide * LookClock.sheetTall),
                  painter: LookDateView.sheetOf(
                    locale,
                    now,
                    _glyphs,
                    widget.dye,
                  ),
                ),
              ),
            ),
          );
        }
        final style = LookDateView.style(context, widget.size);
        return Align(
          alignment: align,
          child: Text(
            LookDateView.wordsOf(
              widget.date,
              locale,
              now,
              LookDateView.style(context, widget.room),
              widget.width,
            ),
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.fade,
            textScaler: TextScaler.noScaling,
            style: style,
          ),
        );
      },
    );
  }
}
