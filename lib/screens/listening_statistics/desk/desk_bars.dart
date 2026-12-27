import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/listening_statistics/desk/desk_bar_labels.dart';
import 'package:mornye/screens/listening_statistics/desk/desk_bars_painter.dart';
import 'package:mornye/screens/listening_statistics/desk/desk_bars_scene.dart';
import 'package:mornye/screens/listening_statistics/desk/desk_choice.dart';
import 'package:mornye/screens/listening_statistics/listening_words.dart';
import 'package:mornye/screens/listening_statistics/riding_cover.dart';
import 'package:mornye/services/listening_spans.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';

/// The wide chart of the listening statistics on a computer. The pointer
/// previews a bar, a click keeps it, a drag joins bars to a span whose ends
/// can be pulled, and a right click asks for the menu.
class DeskBars extends StatefulWidget {
  const DeskBars({
    super.key,
    required this.spans,
    required this.choice,
    required this.words,
    required this.outlines,
    required this.plotHeight,
    required this.edge,
    required this.onOpenMonth,
    required this.onMenu,
    this.focusNode,
  });

  final ListeningSpans spans;
  final DeskChoice choice;
  final ListeningWords words;
  final ArtistOutlines outlines;

  /// The height of the longest bar.
  final double plotHeight;

  /// The room left and right of the bars, which moving ones cross.
  final double edge;

  final ValueChanged<int> onOpenMonth;

  /// Asked for with what the menu is about and a place on the screen.
  final void Function(BarSpan span, Offset position) onMenu;

  final FocusNode? focusNode;

  /// The height of the chart with the names under it.
  static double heightOf(BuildContext context, double plotHeight) =>
      DeskBarsScene.headroom +
      plotHeight +
      20 +
      DeskBarLabels.scalerOf(context).scale(16);

  @override
  State<DeskBars> createState() => DeskBarsState();
}

class DeskBarsState extends State<DeskBars>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  final _frame = PaintFrame();
  final _shapeFrame = PaintFrame();
  final _riding = ValueNotifier(false);
  final _cover = ValueNotifier<String?>(null);
  final _cursor = ValueNotifier<MouseCursor>(MouseCursor.defer);
  final _hits = GlobalKey();
  Duration _last = Duration.zero;
  DeskBarsScene? _scene;
  DeskBarLabels? _labels;
  bool _still = false;
  bool _morph = true;
  bool _ring = false;

  /// The bar clicked a moment ago, for a double click.
  int? _clicked;
  Timer? _click;

  /// Where the span being dragged started.
  int? _anchor;

  @override
  void initState() {
    super.initState();
    widget.choice.addListener(_follow);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    _morph = MaterialMotionScope.allows(context, MaterialMotionTier.mid);
    _write();
    _warm();
    if (_scene != null) _run();
  }

  void _warm() => RidingCover.warm(
    context,
    widget.spans.chart.mostPlayed.values.map((song) => song.artwork),
    DeskBarsScene.coverRadius,
  );

  @override
  void didUpdateWidget(DeskBars oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.choice != widget.choice) {
      oldWidget.choice.removeListener(_follow);
      widget.choice.addListener(_follow);
    }
    final scene = _scene;
    if (scene == null) return;
    if (!identical(oldWidget.spans, widget.spans)) {
      scene.show(widget.spans);
      _warm();
      _write();
      _follow();
    } else if (oldWidget.words.today != widget.words.today) {
      _write();
    }
  }

  @override
  void dispose() {
    widget.choice.removeListener(_follow);
    _click?.cancel();
    _ticker.dispose();
    _frame.dispose();
    _shapeFrame.dispose();
    _riding.dispose();
    _cover.dispose();
    _cursor.dispose();
    _labels?.dispose();
    super.dispose();
  }

  void _write() {
    final scene = _scene;
    if (scene == null || scene.isEmpty) return;
    _labels?.dispose();
    _labels = DeskBarLabels(
      context: context,
      words: widget.words,
      slots: scene.stage.slots,
    );
  }

  /// Aims at what is chosen now.
  void _follow() {
    final scene = _scene;
    if (scene == null) return;
    final span = widget.choice.shown;
    ListeningTrack? song;
    if (span != null && span.to < widget.spans.cells.length) {
      song = widget.spans.of(span.from, span.to).tracks.firstOrNull?.track;
    }
    if (song != null) _cover.value = song.artwork;
    scene.aim(
      widget.choice,
      outline: song == null
          ? null
          : widget.outlines.of(widget.words.artist(song)),
    );
    _run();
  }

  void _run() {
    final scene = _scene!;
    if (_still) {
      _ticker.stop();
      scene.finish();
      _shapeFrame.next();
      _paint();
      return;
    }
    if (!_morph && !scene.outline.isResting) {
      scene.outline.step(double.infinity);
      _shapeFrame.next();
    }
    if (scene.isResting) {
      _paint();
    } else if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  void _paint() {
    _riding.value = _scene!.ride.value >= .02;
    _frame.next();
  }

  void _tick(Duration elapsed) {
    final scene = _scene!;
    final seconds =
        math.min((elapsed - _last).inMicroseconds / 1e6, .05) /
        MotionPace.timeScale;
    _last = elapsed;
    scene.step(seconds);
    if (!scene.outline.isResting) {
      scene.outline.step(seconds);
      _shapeFrame.next();
    }
    _paint();
    if (scene.isResting) _ticker.stop();
  }

  void _measure(double width) {
    final old = _scene?.stage;
    if (old != null &&
        old.width == width &&
        old.edge == widget.edge &&
        old.plot == widget.plotHeight) {
      return;
    }
    final scene = _scene = DeskBarsScene(
      width: width,
      edge: widget.edge,
      plot: widget.plotHeight,
    )..show(widget.spans);
    if (old != null || _still) scene.stage.finish();
    _write();
    // The painter reads the new scene in this very frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _follow();
    });
  }

  /// The bar at [x] in the hit area, or null for a day still to come.
  int? _barAt(double x) {
    final bar = _scene!.stage.slots.at(x + widget.edge - _reach);
    return bar > widget.choice.last ? null : bar;
  }

  /// How far the hit area reaches past the bars.
  static const double _reach = 4;

  int _gripAt(double x) =>
      _scene!.gripAt(x + widget.edge - _reach, widget.choice.kept);

  void _hover(PointerHoverEvent event) {
    final x = event.localPosition.dx;
    _touchGrip(_gripAt(x));
    widget.choice.point(_barAt(x));
  }

  void _touchGrip(int side) {
    final scene = _scene!;
    if (scene.gripSide == side) return;
    scene.gripSide = side;
    _cursor.value = side == 0
        ? MouseCursor.defer
        : SystemMouseCursors.resizeLeftRight;
    _follow();
  }

  void _leave(PointerExitEvent event) {
    if (widget.choice.dragging) return;
    _touchGrip(0);
    widget.choice.point(null);
  }

  void _tap(TapUpDetails details) {
    final x = details.localPosition.dx;
    final bar = _barAt(x);
    if (bar == null || _gripAt(x) != 0) return;
    final choice = widget.choice;
    final twice = _clicked == bar;
    _click?.cancel();
    _clicked = bar;
    _click = Timer(const Duration(milliseconds: 400), () => _clicked = null);
    if (twice && widget.spans.chart.window.byMonth) {
      _clicked = null;
      widget.onOpenMonth(bar);
    } else if (!twice && choice.single == bar) {
      choice.letGo();
      if (details.kind == PointerDeviceKind.touch) choice.point(null);
    } else {
      choice.keep(bar);
    }
  }

  void _dragStart(DragStartDetails details) {
    final x = details.localPosition.dx;
    final kept = widget.choice.kept;
    final side = _gripAt(x);
    _anchor = side == 0
        ? _barAt(x)
        : side < 0
        ? kept!.to
        : kept!.from;
    if (_anchor == null) return;
    _touchGrip(side);
    widget.choice.drag(true);
    _pull(x);
  }

  void _pull(double x) {
    final anchor = _anchor;
    if (anchor == null) return;
    widget.choice.keep(anchor, _barAt(x) ?? widget.choice.last);
  }

  void _dragEnd(DragEndDetails details) {
    if (_anchor == null) return;
    _anchor = null;
    widget.choice.drag(false);
    _touchGrip(0);
  }

  void _menu(TapUpDetails details) {
    final bar = _barAt(details.localPosition.dx);
    if (bar == null) return;
    final kept = widget.choice.kept;
    widget.onMenu(
      kept != null && bar >= kept.from && bar <= kept.to
          ? kept
          : (from: bar, to: bar),
      details.globalPosition,
    );
  }

  /// Where a menu about [span] opens when a key asks for it.
  Offset placeOf(BarSpan span) {
    final scene = _scene!;
    final box = _hits.currentContext!.findRenderObject()! as RenderBox;
    final slots = scene.stage.slots;
    return box.localToGlobal(
      Offset(
        (slots.middle(span.from) + slots.middle(span.to)) / 2 -
            widget.edge +
            _reach,
        scene.ground - 24,
      ),
    );
  }

  String _spoken(BarSpan? span) {
    final chart = widget.spans.chart;
    final words = widget.words;
    if (span == null) {
      return '${words.window(chart.window)}, '
          '${words.time(chart.summary.milliseconds)}';
    }
    final total = widget.spans.of(span.from, span.to).milliseconds;
    return '${words.span(chart.window, span.from, span.to)}, '
        '${words.time(total)}';
  }

  Widget _speak(BuildContext context, Widget child) {
    final choice = widget.choice;
    final single = choice.single;
    final window = widget.spans.chart.window;
    BarSpan next(int by) {
      final kept = choice.kept;
      final bar = kept == null
          ? (by > 0 ? 0 : choice.last)
          : ((by > 0 ? kept.to : kept.from) + by).clamp(0, choice.last);
      return (from: bar, to: bar);
    }

    return Semantics(
      container: true,
      slider: true,
      label: context.l10n.listeningStatsChart,
      value: _spoken(choice.kept),
      increasedValue: _spoken(next(1)),
      decreasedValue: _spoken(next(-1)),
      onIncrease: () => choice.step(1),
      onDecrease: () => choice.step(-1),
      customSemanticsActions: {
        if (single != null &&
            window.byMonth &&
            widget.spans.chart.bars[single] > 0)
          CustomSemanticsAction(
            label: context.l10n.listeningStatsSeeMonth(
              widget.words.bar(window, single),
            ),
          ): () =>
              widget.onOpenMonth(single),
        if (choice.kept != null)
          CustomSemanticsAction(label: context.l10n.listeningStatsWholePeriod):
              choice.letGo,
      },
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final surface = theme.scaffoldBackgroundColor;
    final colors = DeskBarColors(theme.colorScheme, surface);
    return SizedBox(
      height: DeskBars.heightOf(context, widget.plotHeight),
      child: LayoutBuilder(
        builder: (context, constraints) {
          _measure(constraints.maxWidth);
          final scene = _scene!;
          return Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: RepaintBoundary(
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned.fill(
                        child: CustomPaint(
                          painter: DeskBarsPainter(
                            scene: scene,
                            labels: _labels!,
                            colors: colors,
                            today: widget.words.today,
                            still: _still,
                            focused: _ring,
                            repaint: _frame,
                          ),
                        ),
                      ),
                      ValueListenableBuilder(
                        valueListenable: _cover,
                        builder: (context, cover, _) => RidingCover(
                          artwork: cover,
                          radius: DeskBarsScene.coverRadius,
                          surface: surface,
                          outline: scene.outline,
                          outlineFrame: _shapeFrame,
                          riding: _riding,
                          placed: DeskCoverFlow(
                            scene,
                            RidingCover.boxOf(DeskBarsScene.coverRadius),
                            frame: _frame,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                left: widget.edge - _reach,
                right: widget.edge - _reach,
                top: 0,
                bottom: 0,
                child: _pointers(context),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Everything the pointer, the keys and a screen reader can do here.
  Widget _pointers(BuildContext context) => Focus(
    focusNode: widget.focusNode,
    onFocusChange: (focused) {
      final ring =
          focused && HardwareKeyboard.instance.logicalKeysPressed.isNotEmpty;
      if (ring != _ring) setState(() => _ring = ring);
    },
    child: Builder(
      builder: (context) => Listener(
        onPointerDown: (_) {
          Focus.of(context).requestFocus();
          if (_ring) setState(() => _ring = false);
        },
        child: ListenableBuilder(
          listenable: widget.choice,
          builder: (context, child) => _speak(context, child!),
          child: ValueListenableBuilder(
            valueListenable: _cursor,
            builder: (context, cursor, child) => MouseRegion(
              cursor: cursor,
              onHover: _hover,
              onExit: _leave,
              child: child,
            ),
            child: RawGestureDetector(
              key: _hits,
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              gestures: {
                TapGestureRecognizer:
                    GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                      TapGestureRecognizer.new,
                      (tap) => tap
                        ..onTapUp = _tap
                        ..onSecondaryTapUp = _menu,
                    ),
                _SpanDragRecognizer:
                    GestureRecognizerFactoryWithHandlers<_SpanDragRecognizer>(
                      _SpanDragRecognizer.new,
                      (drag) => drag
                        ..dragStartBehavior = DragStartBehavior.down
                        ..onStart = _dragStart
                        ..onUpdate = ((details) =>
                            _pull(details.localPosition.dx))
                        ..onEnd = _dragEnd,
                    ),
              },
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    ),
  );
}

/// A drag along the bars. A mouse has to move a little first, so a click that
/// slips stays a click.
class _SpanDragRecognizer extends HorizontalDragGestureRecognizer {
  static const double _slip = 5;

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) => pointerDeviceKind == PointerDeviceKind.mouse
      ? globalDistanceMoved.abs() > _slip
      : super.hasSufficientGlobalDistanceToAccept(
          pointerDeviceKind,
          deviceTouchSlop,
        );
}
