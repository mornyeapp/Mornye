import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable, mapEquals;
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/audiobooks/audiobook_widgets.dart';
import 'package:mornye/widgets/audiobooks/book_timeline.dart';

/// A whole book on one line: a block for each chapter as long as it lasts,
/// filled up to the place in the book. A finger drags that place, with the
/// chapter and the time over it; the bookmarks stand above the line.
class BookLine extends StatefulWidget {
  const BookLine({
    super.key,
    required this.timeline,
    required this.place,
    required this.bookmarks,
    required this.titleOf,
    required this.onJump,
    required this.pointed,
    this.height = 36,
    this.opens = true,
  });

  final BookTimeline timeline;
  final ValueListenable<Duration> place;

  /// Where the bookmarks are, by their ids.
  final Map<String, Duration> bookmarks;
  final String Function(int row) titleOf;
  final ValueChanged<Duration> onJump;

  /// The chapter under the pointer, on the line or in the list under it.
  final ValueNotifier<int?> pointed;

  /// How tall the blocks are.
  final double height;

  /// Whether the blocks pop in one after the other as the line comes up.
  final bool opens;

  /// The room over the blocks for the bookmarks, and under them for the
  /// handle.
  static const over = 20.0;
  static const under = 8.0;

  @override
  State<BookLine> createState() => _BookLineState();
}

class _BookLineState extends State<BookLine>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  final _frame = _Frame();
  final _link = LayerLink();
  final _bubble = OverlayPortalController();
  Duration _last = Duration.zero;

  /// Seconds since the line came up, while its blocks still pop in.
  late double _age = widget.opens ? 0 : double.infinity;
  bool _still = false;

  late final _at = StageSpring(_share, stiffness: 240, damping: 1);
  final _grip = StageSpring(0, stiffness: 420, damping: .82);
  final _over = StageSpring(0, stiffness: 460, damping: .86);
  final _grown = <int, StageSpring>{};
  final _marks = <String, StageSpring>{};

  /// Where a finger or the pressed mouse is, and where a free pointer is, as
  /// shares of the line.
  double? _touch;
  double? _hover;

  /// What the bubble said last, kept while it fades.
  double _said = 0;
  bool _saidClock = true;

  double get _share => widget.timeline.shareOf(widget.place.value);

  @override
  void initState() {
    super.initState();
    widget.place.addListener(_follow);
    widget.pointed.addListener(_point);
    for (final id in widget.bookmarks.keys) {
      _marks[id] = StageSpring(1, stiffness: 300, damping: .55);
    }
    _run();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
  }

  @override
  void didUpdateWidget(BookLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.place != widget.place) {
      oldWidget.place.removeListener(_follow);
      widget.place.addListener(_follow);
    }
    if (oldWidget.pointed != widget.pointed) {
      oldWidget.pointed.removeListener(_point);
      widget.pointed.addListener(_point);
    }
    if (!identical(oldWidget.timeline, widget.timeline)) {
      _grown.clear();
      _at.jump(_share);
    }
    if (!mapEquals(oldWidget.bookmarks, widget.bookmarks)) {
      _marks.removeWhere((id, _) => !widget.bookmarks.containsKey(id));
      for (final id in widget.bookmarks.keys) {
        _marks.putIfAbsent(
          id,
          () => StageSpring(0, stiffness: 300, damping: .55)..target = 1,
        );
      }
      _run();
    }
  }

  @override
  void dispose() {
    widget.place.removeListener(_follow);
    widget.pointed.removeListener(_point);
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  void _run() {
    if (_ticker.isActive) return;
    _last = Duration.zero;
    _ticker.start();
  }

  void _tick(Duration elapsed) {
    final passed = (elapsed - _last).inMicroseconds / 1e6;
    _last = elapsed;
    final seconds = _still
        ? double.infinity
        : math.min(passed, 0.05) / MotionPace.timeScale;
    // Slow frames may not stretch the opening, only the first one is cut.
    _age = _still
        ? double.infinity
        : _age + math.min(passed, 0.2) / MotionPace.timeScale;
    final springs = [_at, _grip, _over, ..._grown.values, ..._marks.values];
    for (final spring in springs) {
      spring.step(seconds);
    }
    _grown.removeWhere((_, spring) => spring.isResting && spring.value == 0);
    if (_over.isResting && _over.value == 0 && _bubble.isShowing) {
      _bubble.hide();
    }
    _frame.next();
    if (_age > _LinePainter.popped &&
        springs.every((spring) => spring.isResting)) {
      _ticker.stop();
    }
  }

  void _follow() {
    final to = _share;
    // The page may move it while it builds, when no size can be asked for.
    final width = _link.leaderSize?.width ?? 0;
    // Playback moves it by less than a dot a second.
    if ((to - _at.value).abs() * width < 1.5 && _at.isResting) {
      _at.jump(to);
      _frame.next();
      return;
    }
    _at.target = to;
    _run();
  }

  void _point() {
    final row = widget.pointed.value;
    for (final entry in _grown.entries) {
      entry.value.target = entry.key == row ? 1 : 0;
    }
    if (row != null) {
      (_grown[row] ??= StageSpring(0, stiffness: 420, damping: .6)).target = 1;
    }
    _run();
  }

  void _aim(double x) {
    final width = context.size?.width ?? 0;
    if (width <= 0) return;
    final along = Directionality.of(context) == TextDirection.rtl
        ? 1 - x / width
        : x / width;
    final share = along.clamp(0.0, 1.0);
    _touch = share;
    _say(share, clock: true);
    _grip.target = 1;
    widget.pointed.value = _rowAt(share);
    _run();
  }

  int _rowAt(double share) =>
      widget.timeline.rowAt(widget.timeline.placeAt(share));

  void _say(double share, {required bool clock}) {
    _said = share;
    _saidClock = clock;
    _over.target = 1;
    if (!_bubble.isShowing) _bubble.show();
  }

  void _release({required bool jumps}) {
    final to = _touch;
    _touch = null;
    _grip.target = 0;
    _over.target = 0;
    widget.pointed.value = null;
    if (jumps && to != null) {
      // The handle stays where the finger left it.
      _at
        ..jump(to)
        ..target = to;
      // The very end would finish the book.
      final last = widget.timeline.total - const Duration(seconds: 5);
      final place = widget.timeline.placeAt(to);
      widget.onJump(place > last ? last : place);
    }
    _run();
  }

  void _hoverAt(double? x) {
    if (_touch != null) return;
    final width = context.size?.width ?? 0;
    if (x == null || width <= 0) {
      if (_hover == null) return;
      _hover = null;
      _over.target = 0;
      widget.pointed.value = null;
      _run();
      return;
    }
    final along = Directionality.of(context) == TextDirection.rtl
        ? 1 - x / width
        : x / width;
    final share = _hover = along.clamp(0.0, 1.0);
    _say(share, clock: false);
    widget.pointed.value = _rowAt(share);
    _run();
  }

  /// The start of the chapter after [place], or of the one before.
  Duration? _stepFrom(Duration place, int by) {
    final row = widget.timeline.rowAt(place) + by;
    return row < 0 || row >= widget.timeline.rows.length
        ? null
        : widget.timeline.startOf(row);
  }

  String _tell(Duration place) =>
      '${widget.titleOf(widget.timeline.rowAt(place))}, '
      '${audiobookClock(place)}';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final line = CustomPaint(
      size: Size(
        double.infinity,
        BookLine.over + widget.height + BookLine.under,
      ),
      painter: _LinePainter(
        state: this,
        timeline: widget.timeline,
        bookmarks: widget.bookmarks,
        height: widget.height,
        heard: scheme.primary,
        rest: scheme.surfaceContainerHighest,
        handle: scheme.onSurface,
        textDirection: Directionality.of(context),
      ),
    );
    return OverlayPortal(
      controller: _bubble,
      overlayChildBuilder: _buildBubble,
      child: CompositedTransformTarget(
        link: _link,
        child: ValueListenableBuilder(
          valueListenable: widget.place,
          builder: (context, place, line) {
            final next = _stepFrom(place, 1);
            final last = _stepFrom(place, -1);
            return Semantics(
              container: true,
              slider: true,
              value: _tell(place),
              increasedValue: next == null ? null : _tell(next),
              decreasedValue: last == null ? null : _tell(last),
              onIncrease: next == null ? null : () => widget.onJump(next),
              onDecrease: last == null ? null : () => widget.onJump(last),
              child: line,
            );
          },
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            onHover: (event) => _hoverAt(event.localPosition.dx),
            onExit: (_) => _hoverAt(null),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTapDown: (details) => _aim(details.localPosition.dx),
              onTapUp: (_) => _release(jumps: true),
              onTapCancel: () => _release(jumps: false),
              onHorizontalDragStart: (details) =>
                  _aim(details.localPosition.dx),
              onHorizontalDragUpdate: (details) =>
                  _aim(details.localPosition.dx),
              onHorizontalDragEnd: (_) => _release(jumps: true),
              child: RepaintBoundary(child: line),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBubble(BuildContext context) {
    final width = _link.leaderSize?.width ?? 0;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Positioned(
      left: 0,
      top: 0,
      width: width,
      height: _BubbleLayout.room,
      child: CompositedTransformFollower(
        link: _link,
        showWhenUnlinked: false,
        offset: const Offset(0, BookLine.over - 14 - _BubbleLayout.room),
        child: IgnorePointer(
          child: ExcludeSemantics(
            child: CustomSingleChildLayout(
              delegate: _BubbleLayout(this, Directionality.of(context)),
              child: ListenableBuilder(
                listenable: _frame,
                builder: (context, _) {
                  final row = _rowAt(_said);
                  final shown = _over.value.clamp(0.0, 1.2);
                  return Opacity(
                    opacity: shown.clamp(0.0, 1.0),
                    child: Transform.scale(
                      scale: mix(.7, 1, shown),
                      alignment: Alignment.bottomCenter,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: scheme.onSurface,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                widget.titleOf(row),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelLarge?.copyWith(
                                  color: scheme.surface,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                _saidClock
                                    ? audiobookClock(
                                        widget.timeline.placeAt(_said),
                                      )
                                    : _facts(context, row),
                                maxLines: 1,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.surface.withValues(alpha: .8),
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// "Chapter 6 · 42 min", or the length alone under a title that is that.
  String _facts(BuildContext context, int row) {
    final number = context.l10n.audiobookChapterNumber(
      widget.timeline.rows[row].number,
    );
    return [
      if (widget.titleOf(row) != number) number,
      audiobookLength(context, widget.timeline.lengthOf(row)),
    ].join(' · ');
  }
}

class _Frame extends ChangeNotifier {
  void next() => notifyListeners();
}

/// Sets the bubble over the finger, inside the page's edges.
class _BubbleLayout extends SingleChildLayoutDelegate {
  _BubbleLayout(this.state, this.textDirection) : super(relayout: state._frame);

  static const room = 72.0;

  final _BookLineState state;
  final TextDirection textDirection;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints(
        minWidth: math.min(128, constraints.maxWidth),
        maxWidth: math.min(300, constraints.maxWidth),
        maxHeight: constraints.maxHeight,
      );

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final share = textDirection == TextDirection.rtl
        ? 1 - state._said
        : state._said;
    return Offset(
      (share * size.width - childSize.width / 2).clamp(
        0.0,
        math.max(0.0, size.width - childSize.width),
      ),
      size.height - childSize.height,
    );
  }

  @override
  bool shouldRelayout(_BubbleLayout oldDelegate) =>
      state != oldDelegate.state || textDirection != oldDelegate.textDirection;
}

class _LinePainter extends CustomPainter {
  _LinePainter({
    required this.state,
    required this.timeline,
    required this.bookmarks,
    required this.height,
    required this.heard,
    required this.rest,
    required this.handle,
    required this.textDirection,
  }) : super(repaint: state._frame);

  final _BookLineState state;
  final BookTimeline timeline;
  final Map<String, Duration> bookmarks;
  final double height;
  final Color heard;
  final Color rest;
  final Color handle;
  final TextDirection textDirection;

  /// When the first block pops in, how long all of them take to start, and
  /// when the last has settled.
  static const _wait = .16;
  static const _spread = .5;
  static const popped = _wait + _spread + 1.1;

  /// The room on either side of the handle.
  static const _clear = 4.0;

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width;
    final count = timeline.rows.length;
    if (width <= 0 || count == 0) return;
    if (textDirection == TextDirection.rtl) {
      canvas
        ..translate(width, 0)
        ..scale(-1, 1);
    }
    final gap = math.min(4.0, .14 * width / count);
    final middle = BookLine.over + height / 2;
    final step = math.min(.022, _spread / count);

    final blocks = Path();
    for (var row = 0; row < count; row++) {
      final left = timeline.shareOf(timeline.startOf(row)) * width;
      final end = timeline.shareOf(timeline.endOf(row)) * width;
      final right = row == count - 1 ? end : end - gap;
      if (right <= left) continue;
      final pop = state._age >= popped
          ? 1.0
          : springAt(state._age - _wait - row * step);
      final grown = state._grown[row]?.value ?? 0;
      final tall = height * pop * (1 + .3 * grown);
      if (tall <= 0) continue;
      blocks.addRRect(
        RRect.fromLTRBR(
          left,
          middle - tall / 2,
          right,
          middle + tall / 2,
          Radius.circular(
            math.min(math.min(9, tall / 2), (right - left) / 2.2),
          ),
        ),
      );
    }

    final place = state._at.value.clamp(0.0, 1.0) * width;
    final touch = state._touch;
    final at = touch == null ? place : touch * width;
    final low = math.min(at, place);
    final high = math.max(at, place);
    final grip = state._grip.value;
    // Neither a book not begun nor one heard to the end has a handle.
    final held = touch != null || grip > .01 || at > 1 && at < width - 1;
    final half = held ? mix(5, 4, grip.clamp(0.0, 1.0)) / 2 : 0.0;
    final clear = held ? half + _clear : 0.0;

    void fill(double from, double to, Color color) {
      if (to <= from) return;
      canvas
        ..save()
        ..clipRect(Rect.fromLTRB(from, 0, to, size.height))
        ..drawPath(blocks, Paint()..color = color)
        ..restore();
    }

    void between(double from, double to, Color color) {
      fill(from, math.min(to, at - clear), color);
      fill(math.max(from, at + clear), to, color);
    }

    between(0, low, heard);
    between(low, high, heard.withValues(alpha: heard.a * .38));
    between(high, width, rest);

    if (held) {
      final reach = height / 2 + mix(6, 13, grip).clamp(0.0, 14.0);
      canvas.drawRRect(
        RRect.fromLTRBR(
          at - half,
          math.max(0, middle - reach),
          at + half,
          math.min(size.height, middle + reach),
          Radius.circular(half),
        ),
        Paint()..color = handle,
      );
    }

    for (final MapEntry(key: id, value: mark) in bookmarks.entries) {
      final shown = state._marks[id]?.value ?? 1;
      if (shown <= 0) continue;
      canvas
        ..save()
        ..translate(timeline.shareOf(mark) * width, BookLine.over - 7)
        ..scale(shown);
      canvas
        ..drawPath(_ribbon, Paint()..color = heard)
        ..restore();
    }
  }

  /// A bookmark that stands on the origin.
  static final _ribbon = Path()
    ..moveTo(-4.5, -11)
    ..quadraticBezierTo(-4.5, -13, -2.5, -13)
    ..lineTo(2.5, -13)
    ..quadraticBezierTo(4.5, -13, 4.5, -11)
    ..lineTo(4.5, 0)
    ..lineTo(0, -3)
    ..lineTo(-4.5, 0)
    ..close();

  @override
  bool shouldRepaint(_LinePainter oldDelegate) =>
      timeline != oldDelegate.timeline ||
      bookmarks != oldDelegate.bookmarks ||
      height != oldDelegate.height ||
      heard != oldDelegate.heard ||
      rest != oldDelegate.rest ||
      handle != oldDelegate.handle ||
      textDirection != oldDelegate.textDirection;
}
