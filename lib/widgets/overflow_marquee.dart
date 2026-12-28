import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/scroll_edge_fade.dart';

/// Reveals overflowing content without making the mini player's text draggable.
class OverflowMarquee extends StatefulWidget {
  const OverflowMarquee({
    super.key,
    required this.resetKey,
    required this.child,
    this.maxCycles,
    this.playing = true,
    this.revealOverflowOnly = false,
    this.softEnds = false,
  });

  final Object resetKey;
  final Widget child;

  /// Stops at the start after this many passes; null scrolls indefinitely.
  /// A new [resetKey], width or lifecycle resume starts a fresh count.
  final int? maxCycles;

  /// False finishes the pass in flight and rests at the start until playback
  /// resumes, which waits the usual pause and keeps the pass count.
  final bool playing;

  /// Scrolls just far enough to show the end, holds it, then resets. This
  /// avoids animating a full copy of the line over a live glass backdrop.
  final bool revealOverflowOnly;

  /// Dissolves the line where it runs past either end.
  final bool softEnds;

  @override
  State<OverflowMarquee> createState() => _OverflowMarqueeState();
}

class _OverflowMarqueeState extends State<OverflowMarquee>
    with WidgetsBindingObserver {
  static const _gap = 32.0;

  final _scroll = ScrollController();
  final _contentKey = GlobalKey();
  Timer? _pause;
  int _generation = 0;
  int _cycles = 0;
  bool _restartQueued = false;
  bool _animationsDisabled = false;
  bool _motionEnabled = false;
  bool _appActive = true;
  bool _looping = false;
  bool _passInFlight = false;
  double _travel = 0;
  double? _viewport;
  double? _extent;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _appActive = lifecycle == null || lifecycle == AppLifecycleState.resumed;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disabled = MediaQuery.disableAnimationsOf(context);
    final enabled = !disabled && TickerMode.valuesOf(context).enabled;
    final changed =
        disabled != _animationsDisabled || enabled != _motionEnabled;
    _animationsDisabled = disabled;
    _motionEnabled = enabled;
    if (changed || _viewport == null) {
      _queueRestart(resetCycles: !enabled);
    }
  }

  @override
  void didUpdateWidget(OverflowMarquee oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.resetKey != oldWidget.resetKey) {
      // The next line starts at its beginning and alone; the measuring after
      // this frame says whether it needs its second copy.
      if (!widget.revealOverflowOnly) _looping = false;
      if (_scroll.hasClients && _scroll.offset != 0) _scroll.jumpTo(0);
    }
    if (widget.resetKey != oldWidget.resetKey ||
        widget.maxCycles != oldWidget.maxCycles ||
        widget.revealOverflowOnly != oldWidget.revealOverflowOnly) {
      _queueRestart();
    } else if (widget.playing != oldWidget.playing && !_passInFlight) {
      _pause?.cancel();
      if (_looping && !_restartQueued && _canScroll(_generation)) {
        _scheduleCycle(_generation);
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _appActive = state == AppLifecycleState.resumed;
    _queueRestart();
  }

  bool get _restingAtStart =>
      _scroll.offset == 0 && !_scroll.position.isScrollingNotifier.value;

  void _queueRestart({bool resetCycles = true, bool resized = false}) {
    _pause?.cancel();
    _generation++;
    if (resetCycles) _cycles = 0;
    _passInFlight = false;
    if (_restartQueued) return;
    // A single line already knows its travel when the viewport reports a
    // resize. Let the folding bar drive the frames while the line is idle.
    if (resized &&
        widget.revealOverflowOnly &&
        _scroll.hasClients &&
        _restingAtStart) {
      _prepareReveal();
      return;
    }
    _restartQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _restartQueued = false;
      if (!mounted || !_scroll.hasClients) return;
      if (widget.revealOverflowOnly) {
        if (!_restingAtStart) _scroll.jumpTo(0);
        _prepareReveal();
        return;
      }
      // Also cancels an in-flight animation after a track/width change.
      _scroll.jumpTo(0);
      final content = _contentKey.currentContext?.findRenderObject();
      if (content is! RenderBox || !content.hasSize) return;
      final overflowing =
          content.size.width > _scroll.position.viewportDimension + 0.5;
      _travel = content.size.width + _gap;
      if (_looping != overflowing) {
        setState(() => _looping = overflowing);
        _queueRestart(resetCycles: false);
        return;
      }
      if (_motionEnabled && _appActive && _looping) {
        _scheduleCycle(_generation);
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  // A reveal never inserts a second copy, so changing overflow does not
  // change the widget tree or require another layout pass.
  void _prepareReveal() {
    final position = _scroll.position;
    _viewport = position.viewportDimension;
    _travel = position.maxScrollExtent;
    _extent = _travel;
    _looping = _travel > 0.5;
    if (_looping && _motionEnabled && _appActive) _scheduleCycle(_generation);
  }

  bool _canScroll(int generation) =>
      mounted &&
      generation == _generation &&
      _motionEnabled &&
      _appActive &&
      _scroll.hasClients;

  void _scheduleCycle(int generation) {
    final maxCycles = widget.maxCycles;
    if (!widget.playing || (maxCycles != null && _cycles >= maxCycles)) return;
    _pause = Timer(const Duration(seconds: 3), () => _scrollCycle(generation));
  }

  Future<void> _scrollCycle(int generation) async {
    if (!_canScroll(generation)) return;
    _passInFlight = true;
    await _scroll.animateTo(
      _travel,
      duration: Duration(milliseconds: (_travel / 28 * 1000).round()),
      curve: Curves.linear,
    );
    // A restart has already reset the offset and the flag.
    if (!_canScroll(generation)) return;
    if (widget.revealOverflowOnly) {
      _pause = Timer(
        const Duration(seconds: 2),
        () => _finishCycle(generation),
      );
    } else {
      _finishCycle(generation);
    }
  }

  void _finishCycle(int generation) {
    if (!_canScroll(generation)) return;
    _passInFlight = false;
    // In the loop the next copy is where the first started. A short reveal
    // has already held the end long enough to read before resetting.
    _scroll.jumpTo(0);
    _cycles++;
    _scheduleCycle(generation);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pause?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_animationsDisabled) return widget.child;

    final line = SingleChildScrollView(
      controller: _scroll,
      scrollDirection: Axis.horizontal,
      physics: const NeverScrollableScrollPhysics(),
      // The viewport repaints as it scrolls; retain the unchanged content.
      child: RepaintBoundary(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            KeyedSubtree(key: _contentKey, child: widget.child),
            if (_looping && !widget.revealOverflowOnly) ...[
              const SizedBox(width: _gap),
              ExcludeSemantics(child: IgnorePointer(child: widget.child)),
            ],
          ],
        ),
      ),
    );
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (notification) {
        final metrics = notification.metrics;
        if (_viewport != metrics.viewportDimension ||
            _extent != metrics.maxScrollExtent) {
          _viewport = metrics.viewportDimension;
          _extent = metrics.maxScrollExtent;
          // A new width starts a fresh count, as [maxCycles] says.
          _queueRestart(resized: true);
        }
        return true;
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (_) => true,
        child: widget.softEnds
            ? ScrollEdgeFade(
                axis: Axis.horizontal,
                size: 20,
                fadeContent: true,
                leading: true,
                child: line,
              )
            : line,
      ),
    );
  }
}
