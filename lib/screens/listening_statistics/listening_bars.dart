import 'dart:math' as math;

import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/listening_statistics/bar_stage.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/services/listening_chart.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/player_artwork.dart';

/// The room above the longest bar, for its time or the cover riding on it.
const double _headroom = 54;

/// The cover on the chosen bar.
const double _coverRadius = 23;

/// Repaints without a rebuild.
class _Frame extends ChangeNotifier {
  void next() => notifyListeners();
}

/// The listening time of a [ListeningChart] as upright bars. A tap or a
/// finger that slides along them chooses one, which carries the cover of the
/// song heard longest then; a second tap lets go.
class ListeningBars extends StatefulWidget {
  const ListeningBars({
    super.key,
    required this.chart,
    required this.today,
    required this.selected,
    required this.onSelected,
    required this.timeLabel,
    required this.barLabel,
    required this.coverShape,
    this.onSliding,
    this.plotHeight = 214,
    this.edge = 24,
  });

  final ListeningChart chart;
  final DateTime today;
  final int? selected;
  final ValueChanged<int?> onSelected;

  /// True from the moment a finger slides until it lifts.
  final ValueChanged<bool>? onSliding;

  final String Function(int milliseconds) timeLabel;

  /// A bar's day or month in words, for screen readers.
  final String Function(int bar) barLabel;

  /// The outline the cover on a bar takes.
  final SoftShape Function(int bar) coverShape;

  final double plotHeight;
  final double edge;

  @override
  State<ListeningBars> createState() => _ListeningBarsState();
}

class _AxisLabel {
  _AxisLabel(this.bar, this.painter, this.chosen, {required this.always});

  final int bar;
  final TextPainter painter;

  /// The same label while its bar is chosen.
  final TextPainter chosen;

  /// False for a day of the month that only shows while it is chosen.
  final bool always;

  void dispose() {
    painter.dispose();
    chosen.dispose();
  }
}

class _ListeningBarsState extends State<ListeningBars>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  final _frame = _Frame();
  final _shapeFrame = _Frame();
  final _riding = ValueNotifier(false);
  BarStage? _stage;
  Duration _last = Duration.zero;

  /// How far the other bars step back behind the chosen one.
  final _dim = StageSpring(0, stiffness: 260, damping: .9);
  final _x = StageSpring(0, stiffness: 420, damping: .78);
  final _height = StageSpring(0, stiffness: 300, damping: .7);
  final _grown = StageSpring(0, stiffness: 300, damping: .6);
  final _outline = ShapeMorph(SoftShape.circle, stiffness: 240, damping: .62);
  late final _springs = [_dim, _x, _height, _grown];

  /// The last cover shown, which stays while it shrinks away.
  String? _cover;
  List<_AxisLabel> _labels = const [];
  TextPainter? _longest;
  bool _focused = false;

  bool _still = false;
  bool _morph = true;

  bool get _settled =>
      _stage!.isResting &&
      _outline.isResting &&
      _springs.every((spring) => spring.isResting);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    _morph = MaterialMotionScope.allows(context, MaterialMotionTier.mid);
    _writeLabels();
    if (_stage != null && (_still || !_morph && !_outline.isResting)) {
      _run();
    }
  }

  @override
  void didUpdateWidget(ListeningBars old) {
    super.didUpdateWidget(old);
    final stage = _stage;
    if (stage == null) return;
    final changed = !identical(old.chart, widget.chart);
    if (changed) stage.show(widget.chart);
    if (changed || old.today != widget.today) {
      _writeLabels();
    }
    if (old.selected != widget.selected || changed) {
      _aim();
      _run();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    _shapeFrame.dispose();
    _riding.dispose();
    _clearLabels();
    super.dispose();
  }

  void _run() {
    if (!_morph) _stepOutline(double.infinity);
    if (_still) {
      _ticker.stop();
      if (!_stage!.isResting) _stage!.finish();
      for (final spring in _springs) {
        spring.step(double.infinity);
      }
      _paint();
    } else if (_settled) {
      _paint();
    } else if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  void _stepOutline(double seconds) {
    if (_outline.isResting) return;
    _outline.step(seconds);
    _shapeFrame.next();
  }

  void _paint() {
    _riding.value = _grown.value >= .02;
    _frame.next();
  }

  void _tick(Duration elapsed) {
    final seconds =
        math.min((elapsed - _last).inMicroseconds / 1e6, .05) /
        MotionPace.timeScale;
    _last = elapsed;
    _stage!.advance(seconds);
    for (final spring in _springs) {
      spring.step(seconds);
    }
    _stepOutline(seconds);
    _paint();
    if (_settled) _ticker.stop();
  }

  /// Points the springs at the chosen bar.
  void _aim() {
    final stage = _stage!;
    final bar = widget.selected;
    _dim.target = bar == null ? 0 : 1;
    if (bar == null) {
      _grown.target = 0;
      return;
    }
    final x = stage.middleOf(bar);
    final height = stage.heightOf(bar);
    if (_grown.value < .05) {
      _x.jump(x);
      _height.jump(height);
    }
    _x.target = x;
    _height.target = height;
    final song = widget.chart.mostPlayed[bar];
    _grown.target = song == null ? 0 : 1;
    if (song == null) return;
    _cover = song.artwork;
    _outline.to(widget.coverShape(bar));
  }

  void _measure(double width) {
    final stage = _stage;
    if (stage == null) {
      _stage = BarStage(
        width: width,
        edge: widget.edge,
        plot: widget.plotHeight,
      )..show(widget.chart);
      if (widget.selected != null) _aim();
    } else if (stage.width != width ||
        stage.edge != widget.edge ||
        stage.plot != widget.plotHeight) {
      _stage =
          BarStage(width: width, edge: widget.edge, plot: widget.plotHeight)
            ..show(widget.chart)
            ..finish();
      if (widget.selected != null) {
        _aim();
        _x.jump(_x.target);
        _height.jump(_height.target);
      }
    } else {
      return;
    }
    _writeLabels();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _run();
    });
  }

  void _clearLabels() {
    for (final label in _labels) {
      label.dispose();
    }
    _labels = const [];
    _longest?.dispose();
    _longest = null;
  }

  void _writeLabels() {
    _clearLabels();
    final stage = _stage;
    if (stage == null) return;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final chart = widget.chart;
    final window = chart.window;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final scaler = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4);
    final base = theme.textTheme.labelMedium!.copyWith(
      fontSize: 13,
      color: colors.onSurfaceVariant,
      fontWeight: FontWeight.w500,
    );
    final strong = base.copyWith(
      color: colors.onSurface,
      fontWeight: FontWeight.w700,
    );
    TextPainter write(String text, TextStyle style) => TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();

    final slot = stage.slotOf(window);
    String day(int bar) => '${window.bar(bar).start.day}';
    final texts = <(int, String, bool)>[];
    switch (window.span) {
      case ListeningSpan.week:
        final today = write(context.l10n.dateToday, strong);
        final fits = today.width <= slot + 4;
        today.dispose();
        final weekday = DateFormat.E(locale);
        for (var bar = 0; bar < window.bars; bar++) {
          final date = window.bar(bar).start;
          texts.add((
            bar,
            fits && calendarDay(date) == calendarDay(widget.today)
                ? context.l10n.dateToday
                : weekday.format(date),
            true,
          ));
        }
      case ListeningSpan.year:
        final month = DateFormat('LLLLL', locale);
        final names = [
          for (var bar = 0; bar < 12; bar++)
            month.format(window.bar(bar).start),
        ];
        final widest = [
          for (final name in names)
            () {
              final painter = write(name, strong);
              final width = painter.width;
              painter.dispose();
              return width;
            }(),
        ].reduce(math.max);
        for (var bar = 0; bar < 12; bar++) {
          texts.add((bar, widest > slot - 2 ? '${bar + 1}' : names[bar], true));
        }
      case ListeningSpan.thirtyDays:
        for (var bar = 0; bar < window.bars; bar++) {
          final back = window.bars - 1 - bar;
          final today =
              back == 0 &&
              calendarDay(window.bar(bar).start) == calendarDay(widget.today);
          texts.add((
            bar,
            today ? context.l10n.dateToday : day(bar),
            back % 7 == 0,
          ));
        }
      case ListeningSpan.month:
        for (var bar = 0; bar < window.bars; bar++) {
          texts.add((bar, day(bar), bar % 7 == 0));
        }
    }
    _labels = [
      for (final (bar, text, always) in texts)
        _AxisLabel(bar, write(text, base), write(text, strong), always: always),
    ];
    if (chart.longestBar > 0) {
      _longest = write(widget.timeLabel(chart.longestBar), strong);
    }
  }

  /// The bar under [x], with none after today.
  int _barAt(double x) {
    final stage = _stage!;
    final window = widget.chart.window;
    final bar = ((x - widget.edge) / stage.slotOf(window)).floor();
    return bar.clamp(0, math.min(window.bars - 1, _lastBar));
  }

  int get _lastBar => math.max(0, widget.chart.window.barOf(widget.today));

  void _slide(double x) {
    final bar = _barAt(x);
    if (bar == widget.selected) return;
    HapticFeedback.selectionClick();
    widget.onSelected(bar);
  }

  void _step(int by) {
    final last = math.min(widget.chart.window.bars - 1, _lastBar);
    final bar = widget.selected;
    widget.onSelected(bar == null ? last : (bar + by).clamp(0, last));
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowLeft:
        _step(-1);
      case LogicalKeyboardKey.arrowRight:
        _step(1);
      case LogicalKeyboardKey.escape when widget.selected != null:
        widget.onSelected(null);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  String _spoken(int? bar) {
    final chart = widget.chart;
    if (bar == null) return widget.timeLabel(chart.summary.milliseconds);
    return '${widget.barLabel(bar)}, ${widget.timeLabel(chart.bars[bar])}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final surface = Theme.of(context).scaffoldBackgroundColor;
    final scale = MediaQuery.textScalerOf(
      context,
    ).clamp(maxScaleFactor: 1.4).scale(1);
    final selected = widget.selected;
    final last = math.min(widget.chart.window.bars - 1, _lastBar);
    return LayoutBuilder(
      builder: (context, constraints) {
        _measure(constraints.maxWidth);
        return Focus(
          onKeyEvent: _onKey,
          onFocusChange: (focused) => setState(() => _focused = focused),
          child: Semantics(
            container: true,
            slider: true,
            label: context.l10n.listeningStatsChart,
            value: _spoken(selected),
            increasedValue: _spoken(
              selected == null ? last : math.min(selected + 1, last),
            ),
            decreasedValue: _spoken(
              selected == null ? last : math.max(selected - 1, 0),
            ),
            onIncrease: () => _step(1),
            onDecrease: () => _step(-1),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTapUp: (details) {
                final bar = _barAt(details.localPosition.dx);
                HapticFeedback.selectionClick();
                widget.onSelected(bar == widget.selected ? null : bar);
              },
              onHorizontalDragStart: (details) {
                widget.onSliding?.call(true);
                _slide(details.localPosition.dx);
              },
              onHorizontalDragUpdate: (details) =>
                  _slide(details.localPosition.dx),
              onHorizontalDragEnd: (_) => widget.onSliding?.call(false),
              onHorizontalDragCancel: () => widget.onSliding?.call(false),
              child: SizedBox(
                height: _headroom + widget.plotHeight + 14 + 20 * scale,
                child: RepaintBoundary(
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned.fill(
                        child: CustomPaint(
                          painter: _BarsPainter(
                            this,
                            repaint: _frame,
                            bar: colors.primary,
                            quiet: Color.lerp(surface, colors.primary, .38)!,
                            none: colors.outlineVariant,
                            focus:
                                _focused &&
                                    FocusManager.instance.highlightMode ==
                                        FocusHighlightMode.traditional
                                ? colors.secondary
                                : null,
                          ),
                        ),
                      ),
                      _RidingCover(this, surface: surface),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _BarsPainter extends CustomPainter {
  _BarsPainter(
    this.state, {
    required super.repaint,
    required this.bar,
    required this.quiet,
    required this.none,
    required this.focus,
  }) : _labels = state._labels,
       _selected = state.widget.selected;

  final _ListeningBarsState state;
  final List<_AxisLabel> _labels;
  final int? _selected;
  final Color bar;
  final Color quiet;

  /// The stub of a day without music.
  final Color none;
  final Color? focus;

  @override
  void paint(Canvas canvas, Size size) {
    final stage = state._stage!;
    final chart = stage.chart!;
    final window = chart.window;
    final ground = _headroom + stage.plot;
    final slot = stage.slotOf(window);
    final dim = state._dim.value.clamp(0.0, 1.0);
    final ink = Paint();

    double near(double x) {
      if (dim == 0) return 0;
      final distance = (x - state._x.value) / slot;
      return math.exp(-distance * distance * 3.2) * dim;
    }

    // [capMelt] and [footMelt] square off an end that meets another piece.
    void upright(BarPlace place, {double capMelt = 0, double footMelt = 0}) {
      // The edges of the page fade what comes and goes through them.
      final edge =
          ((place.x - 4) / 20).clamp(0.0, 1.0) *
          ((size.width - 4 - place.x) / 20).clamp(0.0, 1.0);
      final shown = place.shown.clamp(0.0, 1.0) * edge;
      if (shown < .01) return;
      final nearness = near(place.x);
      final width = place.width * (1 + .14 * nearness);
      final round = math.min(math.min(width / 2.6, 14.0), place.height);
      final cap = Radius.circular(round * (1 - capMelt));
      final foot = Radius.circular(math.min(round, 5) * (1 - footMelt));
      final color = dim == 0
          ? bar
          : Color.lerp(quiet, bar, math.max(1 - dim, nearness))!;
      ink.color = color.a == shown ? color : color.withValues(alpha: shown);
      canvas.drawRRect(
        RRect.fromLTRBAndCorners(
          place.x - width / 2,
          ground - place.lift - place.height,
          place.x + width / 2,
          // Overlaps the piece below, so no seam shows while they settle.
          math.min(ground, ground - place.lift + 4 * footMelt),
          topLeft: cap,
          topRight: cap,
          bottomLeft: foot,
          bottomRight: foot,
        ),
        ink,
      );
    }

    final groundShown = stage.groundShown;
    final melted = stage.melted;
    if (groundShown > .01) {
      final monthSlot = (size.width - stage.edge * 2) / 12;
      for (var month = 0; month < 12; month++) {
        final height = stage.groundOf(month);
        if (height < .5) continue;
        upright((
          x: stage.edge + (month + .5) * monthSlot,
          width: math.min(monthSlot * .7, 48),
          lift: 0,
          height: height,
          shown: groundShown,
        ), capMelt: stage.landsOn(month) ? melted : 0);
      }
    }
    for (final day in stage.days) {
      final place = day.at(stage.seconds);
      if (place.height >= .6) {
        upright(
          place,
          capMelt: stage.isTop(day.day) ? 0 : melted,
          footMelt: day.to.lift < .5 ? 0 : melted,
        );
      } else if (!stage.byMonth && place.shown > .5) {
        final width = math.min(place.width, 8.0);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(place.x - width / 2, ground - 4, width, 4),
            const Radius.circular(2),
          ),
          ink..color = none,
        );
      }
    }
    _words(canvas, size, stage, ground, dim);
    if (focus case final focus?) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(8, 8, size.width - 8, size.height),
          const Radius.circular(20),
        ),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = focus,
      );
    }
  }

  /// The days or months under the bars, and the time of the longest bar,
  /// which gives the others their scale.
  void _words(
    Canvas canvas,
    Size size,
    BarStage stage,
    double ground,
    double dim,
  ) {
    final chart = stage.chart!;
    double leftOf(TextPainter painter, int bar) =>
        (stage.middleOf(bar) - painter.width / 2).clamp(
          12.0,
          math.max(12.0, size.width - 12 - painter.width),
        );
    void faded(double shown, VoidCallback draw, {Rect? bounds}) {
      if (shown <= .01) return;
      if (shown >= .99) return draw();
      canvas.saveLayer(
        // Only the lettering fades. Leave some room for a glyph's overhang.
        bounds ??
            Rect.fromLTRB(-4, ground + 8, size.width + 4, size.height + 8),
        Paint()..color = Color.fromRGBO(0, 0, 0, shown),
      );
      draw();
      canvas.restore();
    }

    final selected = _selected;
    faded(((stage.secondsInWindow - .12) * 5).clamp(0.0, 1.0), () {
      final chosen = selected == null ? null : _labels[selected];
      final taken = chosen == null
          ? null
          : (
              leftOf(chosen.chosen, chosen.bar) - 5,
              leftOf(chosen.chosen, chosen.bar) + chosen.chosen.width + 5,
            );
      chosen?.chosen.paint(
        canvas,
        Offset(leftOf(chosen.chosen, chosen.bar), ground + 12),
      );
      for (final label in _labels) {
        if (!label.always || label.bar == selected) continue;
        final left = leftOf(label.painter, label.bar);
        if (taken case (
          final from,
          final to,
        ) when left + label.painter.width > from && left < to) {
          continue;
        }
        label.painter.paint(canvas, Offset(left, ground + 12));
      }
    });
    if (state._longest case final longest? when chart.longestBar > 0) {
      final wait = stage.byMonth ? .75 : .5;
      final shown =
          ((stage.secondsInWindow - wait) * 4).clamp(0.0, 1.0) *
          (1 - dim * 3).clamp(0.0, 1.0);
      if (shown <= .01) return;
      final bar = chart.bars.lastIndexOf(chart.longestBar);
      final at = Offset(leftOf(longest, bar), _headroom - 8 - longest.height);
      faded(
        shown,
        () => longest.paint(canvas, at),
        bounds: (at & longest.size).inflate(4),
      );
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) =>
      state != old.state ||
      _labels != old._labels ||
      _selected != old._selected ||
      bar != old.bar ||
      quiet != old.quiet ||
      none != old.none ||
      focus != old.focus;
}

/// The cover of the song heard longest, riding on the chosen bar. It leans
/// into its way from one bar to the next.
class _RidingCover extends StatelessWidget {
  const _RidingCover(this.state, {required this.surface});

  static const double _ring = 3.5;
  static const double _box = (_coverRadius + _ring) * 2 + 8;

  final _ListeningBarsState state;
  final Color surface;

  @override
  Widget build(BuildContext context) {
    final cacheWidth =
        (_coverRadius * 2.2 * MediaQuery.devicePixelRatioOf(context)).ceil();
    final cover = ClipPath(
      clipper: _OutlineClipper(state._outline, state._shapeFrame),
      child: SizedBox.square(
        dimension: _box,
        child: RepaintBoundary(
          child: PlayerArtwork(
            artUri: state._cover,
            colorScheme: Theme.of(context).colorScheme,
            cacheWidth: cacheWidth,
            iconSize: 20,
            crossfade: AppMotion.effectsFast(
              context,
              const AppMotionSpec(Duration.zero, Curves.linear),
            ),
          ),
        ),
      ),
    );
    return Positioned.fill(
      child: IgnorePointer(
        child: ExcludeSemantics(
          child: ValueListenableBuilder(
            valueListenable: state._riding,
            builder: (context, riding, child) =>
                riding ? child! : const SizedBox.shrink(),
            child: Flow(
              clipBehavior: Clip.none,
              delegate: _CoverFlow(state),
              children: [
                CustomPaint(
                  painter: _RingPainter(
                    state._outline,
                    state._shapeFrame,
                    surface,
                  ),
                  child: Center(child: cover),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Move the painted cover and ring together. A change of artist can still
/// redraw their outline independently of where the bar stands.
class _CoverFlow extends FlowDelegate {
  _CoverFlow(this.state) : super(repaint: state._frame);

  final _ListeningBarsState state;

  static const _box = _RidingCover._box;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      const BoxConstraints.tightFor(width: _box, height: _box);

  @override
  void paintChildren(FlowPaintingContext context) {
    final stage = state._stage!;
    final grown = state._grown.value;
    if (grown < .02) return;
    final x = state._x.value.clamp(30.0, stage.width - 30);
    final y = _headroom + stage.plot - state._height.value - 30;
    context.paintChild(
      0,
      transform: Matrix4.translationValues(x, y, 0)
        ..rotateZ((state._x.velocity / 900).clamp(-.5, .5))
        ..scaleByDouble(grown, grown, 1, 1)
        ..translateByDouble(-_box / 2, -_box / 2, 0, 1),
    );
  }

  @override
  bool shouldRepaint(_CoverFlow oldDelegate) => oldDelegate.state != state;
}

class _OutlineClipper extends CustomClipper<Path> {
  _OutlineClipper(this.outline, Listenable frame) : super(reclip: frame);

  final SoftOutline outline;

  @override
  Path getClip(Size size) =>
      placePath(outline.path, size.width / 2, size.height / 2, _coverRadius);

  @override
  bool shouldReclip(_OutlineClipper old) => old.outline != outline;
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.outline, Listenable frame, this.color)
    : super(repaint: frame);

  final SoftOutline outline;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
    placePath(
      outline.path,
      size.width / 2,
      size.height / 2,
      _coverRadius + _RidingCover._ring,
    ),
    Paint()..color = color,
  );

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.color != color || old.outline != outline;
}

/// The chart before there is anything to show: seven soft bars, a wave that
/// passes through them a few times and rests.
class ListeningGhostBars extends StatefulWidget {
  const ListeningGhostBars({
    super.key,
    required this.today,
    this.plotHeight = 214,
    this.edge = 24,
  });

  final DateTime today;
  final double plotHeight;
  final double edge;

  @override
  State<ListeningGhostBars> createState() => _ListeningGhostBarsState();
}

class _ListeningGhostBarsState extends State<ListeningGhostBars>
    with SingleTickerProviderStateMixin {
  late final _wave = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 8),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!MaterialMotionScope.allows(context, MaterialMotionTier.mid)) {
      _wave.value = 1;
    } else if (_wave.value == 0) {
      _wave.forward();
    }
  }

  @override
  void dispose() {
    _wave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final style = theme.textTheme.labelMedium?.copyWith(
      fontSize: 13,
      color: theme.colorScheme.onSurfaceVariant,
    );
    final window = ListeningWindow.week(widget.today);
    final weekday = DateFormat.E(locale);
    return ExcludeSemantics(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: widget.edge),
        child: Column(
          children: [
            SizedBox(
              height: widget.plotHeight * .62,
              width: double.infinity,
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _GhostPainter(
                    _wave,
                    theme.colorScheme.surfaceContainerHigh,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.4,
              child: Row(
                children: [
                  for (var bar = 0; bar < 7; bar++)
                    Expanded(
                      child: Text(
                        weekday.format(window.bar(bar).start),
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.visible,
                        textAlign: TextAlign.center,
                        style: style,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GhostPainter extends CustomPainter {
  _GhostPainter(this.wave, this.color) : super(repaint: wave);

  final Animation<double> wave;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final slot = size.width / 7;
    final width = math.min(slot * .73, 72.0);
    final seconds = wave.value * 8;
    final ink = Paint()..color = color;
    final corner = Radius.circular(math.min(width / 2.6, 14));
    // The wave dies down over its last two seconds.
    final strength = smooth((8 - seconds) / 2);
    for (var bar = 0; bar < 7; bar++) {
      final sway = math.sin(seconds * 1.6 - bar * .75);
      final part = .36 + .17 * sway * strength + (bar == 6 ? .28 : 0);
      final height = size.height * part;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            (bar + .5) * slot - width / 2,
            size.height - height,
            width,
            height,
          ),
          corner,
        ),
        ink,
      );
    }
  }

  @override
  bool shouldRepaint(_GhostPainter old) => old.color != color;
}
