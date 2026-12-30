import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/listening_statistics/listening_words.dart';
import 'package:mornye/screens/listening_statistics/mornye/chart_callout.dart';
import 'package:mornye/screens/listening_statistics/mornye/chart_painter.dart';
import 'package:mornye/screens/listening_statistics/mornye/chart_stage.dart';
import 'package:mornye/screens/listening_statistics/mornye/listening_look.dart';
import 'package:mornye/screens/listening_statistics/mornye/listening_shares.dart';
import 'package:mornye/services/listening_chart.dart';
import 'package:mornye/theme/app_motion.dart';

/// The page's chart: one upright bar for each day or month, made of who was
/// heard in it.
///
/// A finger picks a bar with a tap, walks along them after a short hold and
/// pulls the window before or after in with a drag. A mouse points at them,
/// picks with a click and walks along them with a drag.
class ListeningChartView extends StatefulWidget {
  const ListeningChartView({
    super.key,
    required this.shares,
    required this.earlier,
    required this.later,
    required this.choice,
    required this.look,
    required this.words,
    required this.focusNode,
    required this.onPage,
  });

  final ListeningShares shares;

  /// The windows beside it, once they are read; null also at either end.
  final ListeningShares? earlier;
  final ListeningShares? later;
  final ListeningChoice choice;
  final ListeningLook look;
  final ListeningWords words;
  final FocusNode focusNode;

  /// Asks for the window before (-1) or after (1).
  final ValueChanged<int> onPage;

  /// The height of the words under the bars.
  static double wordsHeight(BuildContext context) =>
      28 * _scaler(context).scale(1);

  static TextScaler _scaler(BuildContext context) =>
      MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.4);

  /// The last bar that is not still to come.
  static int lastBar(ListeningWindow window, DateTime today) =>
      math.min(window.bars - 1, window.barOf(today));

  @override
  State<ListeningChartView> createState() => _ListeningChartViewState();
}

class _ListeningChartViewState extends State<ListeningChartView>
    with SingleTickerProviderStateMixin {
  /// Longer than a tap, and short enough to feel like picking a bar up.
  static const _hold = Duration(milliseconds: 170);

  /// A window follows the finger past an end only this far.
  static const double _rubber = .28;

  /// How far a window is pulled before it comes on its own.
  static const double _pull = 46;
  static const double _flick = 400;

  final _stage = ChartStage();
  final _frame = ChartFrame();
  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;
  bool _still = false;

  ChartWords? _words;
  double _width = 0;
  double _room = 0;

  bool _dragging = false;
  double _grabbed = 0;
  double _pulled = 0;
  int _side = 0;

  /// The speed the finger let go with, for the window that comes in.
  double _thrown = 0;
  bool _focused = false;

  bool get _rtl => Directionality.of(context) == TextDirection.rtl;

  ListeningChoice get _choice => widget.choice;

  @override
  void initState() {
    super.initState();
    _stage.show(widget.shares);
    _stage.finish();
    _listen(widget.choice);
  }

  void _listen(ListeningChoice choice) {
    for (final value in [choice.bar, choice.share, choice.pointed]) {
      value.addListener(_choose);
    }
  }

  void _unlisten(ListeningChoice choice) {
    for (final value in [choice.bar, choice.share, choice.pointed]) {
      value.removeListener(_choose);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    _words?.dispose();
    _words = null;
    if (_still) _run();
  }

  @override
  void didUpdateWidget(ListeningChartView old) {
    super.didUpdateWidget(old);
    if (old.choice != widget.choice) {
      _unlisten(old.choice);
      _listen(widget.choice);
    }
    if (old.look.form != widget.look.form ||
        old.words.today != widget.words.today) {
      _words?.dispose();
      _words = null;
    }
    if (identical(old.shares, widget.shares)) return;
    _dragging = false;
    _stage.show(widget.shares);
    _stage.view.velocity = _thrown;
    _thrown = 0;
    _run();
  }

  @override
  void dispose() {
    _unlisten(widget.choice);
    _ticker.dispose();
    _frame.dispose();
    _words?.dispose();
    super.dispose();
  }

  void _choose() {
    final bars = widget.shares.spans.chart.window.bars;
    int? valid(int? bar) => bar != null && bar < bars ? bar : null;
    _stage.choose(
      bar: valid(_choice.bar.value),
      share: _choice.share.value,
      pointed: valid(_choice.pointed.value),
    );
    if (_words case final words? when _needed(words) > _room) setState(() {});
    _run();
  }

  void _run({bool moved = false}) {
    if (_still) {
      _ticker.stop();
      // The finger still holds a window that it pulls in.
      final held = _stage.view.value;
      _stage.finish();
      if (_dragging) _stage.view.jump(held);
    } else if (!_stage.resting) {
      if (!_ticker.isActive) {
        _last = Duration.zero;
        _ticker.start();
      }
      if (!moved) return;
    }
    _frame.next();
  }

  void _tick(Duration elapsed) {
    final seconds =
        math.min((elapsed - _last).inMicroseconds / 1e6, .05) /
        MotionPace.timeScale;
    _last = elapsed;
    _stage.advance(seconds);
    _frame.next();
    if (_stage.resting) _ticker.stop();
  }

  /// The words of the chart, and the room they need beside the bars.
  ChartWords _written(BuildContext context) => _words ??= ChartWords(
    words: widget.words,
    style: Theme.of(context).textTheme.bodySmall!.copyWith(
      fontSize: widget.look.axisSize,
      height: 1.25,
      letterSpacing: 0,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
    strong: Theme.of(context).colorScheme.onSurface,
    scaler: ListeningChartView._scaler(context),
    wide: !widget.look.phone,
  );

  double _needed(ChartWords words) => math.max(
    widget.look.axisRoom,
    words.widest(_stage.step, _stage.top.target.round()) + ChartPainter.beside,
  );

  void _measure(double width, ChartWords words) {
    final room = _needed(words);
    if (width == _width && room == _room) return;
    _stage.measure(
      width - room,
      widget.look.barWidth,
      // Only the words beside the bars got longer or shorter.
      glides: width == _width && !_still,
    );
    _width = width;
    _room = room;
  }

  int _barAt(double x) {
    final along = _rtl ? _width - x : x;
    final window = _stage.page!.window;
    return (along / _stage.slotOf(window)).floor().clamp(0, window.bars - 1);
  }

  int get _lastBar =>
      ListeningChartView.lastBar(_stage.page!.window, widget.words.today);

  void _tap(double x) {
    final bar = _barAt(x);
    unawaited(HapticFeedback.selectionClick());
    _choice.bar.value = bar > _lastBar || bar == _choice.bar.value ? null : bar;
  }

  void _walk(double x) {
    final bar = math.min(_barAt(x), _lastBar);
    if (bar == _choice.bar.value) return;
    unawaited(HapticFeedback.selectionClick());
    _choice.bar.value = bar;
  }

  void _step(int by) {
    final bar = _choice.bar.value;
    _choice.bar.value = bar == null ? _lastBar : (bar + by).clamp(0, _lastBar);
  }

  void _pullStart(DragStartDetails _) {
    _dragging = true;
    _grabbed = _stage.view.value;
    _stage.view.jump(_grabbed);
    _pulled = 0;
    _side = 0;
  }

  void _pullUpdate(DragUpdateDetails details) {
    if (!_dragging) return;
    _pulled += _rtl ? -details.delta.dx : details.delta.dx;
    final to = _grabbed - _pulled / _stage.width;
    final away = to - _stage.current;
    final by = away < 0 ? -1 : 1;
    final beside = _beside(by);
    // The same two weeks keep their scale as the finger moves.
    final side = beside == null || away == 0 ? 0 : by;
    final changed = side != _side;
    if (changed) {
      _side = side;
      if (side == 0) {
        _stage.letGo();
      } else {
        _stage.bring(side, beside!);
      }
    }
    _stage.view.jump(
      _stage.current +
          (beside == null ? away * _rubber : away.clamp(-1.0, 1.0)),
    );
    if (changed) {
      _run(moved: true);
    } else {
      _frame.next();
    }
  }

  ListeningShares? _beside(int by) => by < 0 ? widget.earlier : widget.later;

  void _pullEnd(double velocity) {
    if (!_dragging) return;
    final away = _stage.view.value - _stage.current;
    final by = away < 0 ? -1 : 1;
    final speed = -(_rtl ? -velocity : velocity);
    final onward = speed * by;
    if (_beside(by) != null &&
        (onward > _flick ||
            away.abs() * _stage.width > _pull && onward > -_flick)) {
      _dragging = false;
      _thrown = speed / _stage.width;
      unawaited(HapticFeedback.selectionClick());
      widget.onPage(by);
      return;
    }
    _pullCancel();
  }

  void _pullCancel() {
    if (!_dragging) return;
    _dragging = false;
    _stage.letGo();
    _run();
  }

  String _spoken(int? bar) {
    final shares = widget.shares;
    final words = widget.words;
    final share = _choice.share.value;
    final time = words.time(shares.time(bar: bar, share: share));
    return bar == null
        ? time
        : '${words.bar(shares.spans.chart.window, bar)}, $time';
  }

  Map<Type, GestureRecognizerFactory> _gestures() {
    final desk = widget.look.desk;
    return {
      TapGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
            TapGestureRecognizer.new,
            (tap) => tap.onTapUp = (details) {
              if (desk) widget.focusNode.requestFocus();
              _tap(details.localPosition.dx);
            },
          ),
      if (!desk)
        LongPressGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
              () => LongPressGestureRecognizer(duration: _hold),
              (hold) => hold
                ..onLongPressStart = ((details) =>
                    _walk(details.localPosition.dx))
                ..onLongPressMoveUpdate = ((details) =>
                    _walk(details.localPosition.dx)),
            ),
      HorizontalDragGestureRecognizer:
          GestureRecognizerFactoryWithHandlers<HorizontalDragGestureRecognizer>(
            HorizontalDragGestureRecognizer.new,
            (drag) => desk
                ? (drag
                    ..onStart = ((details) => _walk(details.localPosition.dx))
                    ..onUpdate = ((details) => _walk(details.localPosition.dx)))
                : (drag
                    ..onStart = _pullStart
                    ..onUpdate = _pullUpdate
                    ..onEnd = ((details) =>
                        _pullEnd(details.velocity.pixelsPerSecond.dx))
                    ..onCancel = _pullCancel),
          ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final look = widget.look;
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final height = look.plot + ListeningChartView.wordsHeight(context);
    final words = _written(context);
    // From the look: a LayoutBuilder here would lay the whole page out
    // for every frame of the card.
    _measure(look.chart, words);
    final chart = RepaintBoundary(
      child: CustomPaint(
        size: Size(look.chart, height),
        painter: ChartPainter(
          stage: _stage,
          words: words,
          choice: _choice,
          repaint: _frame,
          plot: look.plot,
          room: _room,
          bleed: look.edge,
          rtl: _rtl,
          tones: ShareTones.of(context),
          surface: Theme.of(context).scaffoldBackgroundColor,
          ink: colors.onSurface,
          line: colors.onSurface.withValues(alpha: dark ? .16 : .14),
          focus: _focused ? colors.primary : null,
        ),
      ),
    );
    final touched = RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      gestures: _gestures(),
      child: chart,
    );
    return Focus(
      focusNode: widget.focusNode,
      onFocusChange: (focused) => setState(
        () => _focused =
            focused &&
            FocusManager.instance.highlightMode ==
                FocusHighlightMode.traditional,
      ),
      child: ListenableBuilder(
        listenable: _choice.both,
        builder: (context, child) {
          final bar = _choice.bar.value;
          final last = _lastBar;
          return Semantics(
            container: true,
            slider: true,
            label: context.l10n.listeningStatsChart,
            value: _spoken(bar),
            increasedValue: _spoken(
              bar == null ? last : math.min(bar + 1, last),
            ),
            decreasedValue: _spoken(bar == null ? last : math.max(bar - 1, 0)),
            onIncrease: () => _step(1),
            onDecrease: () => _step(-1),
            child: child,
          );
        },
        // Once a drag wins, the recognizer calls onEnd even on cancellation.
        // Return to the current week before that can turn another page.
        child: !look.desk
            ? Listener(onPointerCancel: (_) => _pullCancel(), child: touched)
            : MouseRegion(
                onHover: (event) {
                  if (event.kind == PointerDeviceKind.touch) return;
                  final bar = _barAt(event.localPosition.dx);
                  _choice.pointed.value = widget.shares.time(bar: bar) > 0
                      ? bar
                      : null;
                },
                onExit: (_) => _choice.pointed.value = null,
                // The card moves without the page around it.
                child: RepaintBoundary(
                  child: SizedBox(
                    width: look.chart,
                    height: height,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        touched,
                        ChartCallout(
                          shares: widget.shares,
                          pointed: _choice.pointed,
                          words: widget.words,
                          plot: look.plot,
                          below: height - look.plot,
                          width: _width - _room,
                          barWidth: look.barWidth(_stage.page!.window.span),
                          top: () => _stage.top.target,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}
