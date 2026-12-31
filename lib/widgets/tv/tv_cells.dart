import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/tv/tv_item.dart';
import 'package:mornye/widgets/tv/tv_page_route.dart';
import 'package:mornye/widgets/tv/tv_room.dart';
import 'package:mornye/widgets/tv_navigation.dart';

/// Cuts what scrolls off at the top of a list, and nothing at its sides or
/// under it, where a cover in focus and the picture's edge need the room.
class TvBelowEdge extends StatelessWidget {
  const TvBelowEdge({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      ClipRect(clipper: const _TopEdge(), child: child);
}

class _TopEdge extends CustomClipper<Rect> {
  const _TopEdge();

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(-200, 0, size.width + 200, size.height + 200);

  @override
  bool shouldReclip(_TopEdge oldClipper) => false;
}

/// A list or a grid that is one stop for the remote. The arrows move inside
/// it, and at its edges on to what stands beside it.
class TvCells extends StatefulWidget {
  const TvCells({
    super.key,
    required this.count,
    this.columns = 1,
    required this.extent,
    required this.builder,
    required this.labelOf,
    required this.onOpen,
    this.onMenu,
    this.focusNode,
    this.autofocus = false,
    this.initial = 0,
    this.onAt,
    this.onNearEnd,
    this.letterOf,
    this.padding = EdgeInsets.zero,
    this.gap = 0,
    this.highlight = true,
    this.radius = 16,
  });

  final int count;
  final int columns;

  /// The height of a row, with the space under it.
  final double extent;
  final Widget Function(BuildContext context, int index, bool focused) builder;

  /// What a screen reader says for an item.
  final String Function(int index) labelOf;
  final void Function(BuildContext cell, int index) onOpen;
  final void Function(BuildContext cell, int index)? onMenu;
  final FocusNode? focusNode;
  final bool autofocus;

  /// The item it starts on.
  final int initial;

  /// The item the remote is on now, or null when it left.
  final ValueChanged<int?>? onAt;

  /// Asked for more items a few rows before the last.
  final VoidCallback? onNearEnd;

  /// The letter an item is filed under, shown while an arrow is held down.
  final String Function(int index)? letterOf;
  final EdgeInsets padding;

  /// The space between two columns.
  final double gap;

  /// Whether a filled bar marks the item, as in a list. A grid's covers
  /// draw their own ring.
  final bool highlight;
  final double radius;

  @override
  State<TvCells> createState() => TvCellsState();
}

class TvCellsState extends State<TvCells> with SingleTickerProviderStateMixin {
  final _scroll = ScrollController();
  late final _slide = AnimationController(vsync: this, value: 1);
  Curve _slideCurve = Curves.linear;
  double _slideFrom = 0;

  /// The item in focus, for the two cells a step changes.
  late final _at = ValueNotifier<int>(widget.initial);
  final _focused = ValueNotifier(false);
  final _cells = <int, BuildContext>{};

  /// How long the arrow was held, in steps.
  int _held = 0;
  Timer? _letterEnd;
  final _letter = ValueNotifier<String?>(null);

  int get at => _at.value.clamp(0, math.max(0, widget.count - 1));

  int get _rows => (widget.count / widget.columns).ceil();

  @override
  void didUpdateWidget(TvCells oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.count != oldWidget.count && _at.value != at) {
      _at.value = at;
      if (_focused.value) widget.onAt?.call(widget.count == 0 ? null : at);
    }
  }

  @override
  void dispose() {
    _letterEnd?.cancel();
    _scroll.dispose();
    _slide.dispose();
    _at.dispose();
    _focused.dispose();
    _letter.dispose();
    super.dispose();
  }

  /// Puts the remote's place on [index], with the scroll it needs.
  void moveTo(int index, {bool animate = true}) {
    if (widget.count == 0) return;
    final next = index.clamp(0, widget.count - 1);
    final fromRow = _highlightRow;
    if (next != _at.value) {
      _at.value = next;
      _slideFrom = fromRow;
      final motion = tvMoveFast(context);
      if (animate && motion.duration > Duration.zero) {
        _slideCurve = motion.curve;
        _slide
          ..duration = motion.duration
          ..forward(from: 0);
      } else {
        _slide.value = 1;
      }
      if (_focused.value) widget.onAt?.call(next);
    }
    _reveal(next ~/ widget.columns, animate: animate);
    if (next ~/ widget.columns >= _rows - 4) widget.onNearEnd?.call();
  }

  double get _highlightRow {
    final row = (at ~/ widget.columns).toDouble();
    final t = _slide.value;
    return t >= 1
        ? row
        : _slideFrom + (row - _slideFrom) * _slideCurve.transform(t);
  }

  /// Scrolls no further than it takes to show the row and a part of the
  /// next one.
  void _reveal(int row, {bool animate = true}) {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    final view = position.viewportDimension;
    final room = widget.columns > 1
        ? 0.0
        : math.min(widget.extent * 1.4, (view - widget.extent) / 2);
    final start = widget.padding.top + row * widget.extent;
    // A scroll already under way is judged by where it goes.
    final now = _target ?? position.pixels;
    var to = now;
    if (start - room < now) to = start - room;
    if (start + widget.extent + room > now + view) {
      to = start + widget.extent + room - view;
    }
    if (widget.columns > 1 && row == 0) to = 0;
    to = to.clamp(position.minScrollExtent, position.maxScrollExtent);
    if ((to - now).abs() < 0.5) return;
    final motion = AppScroll.of(context);
    if (!animate || motion.duration == Duration.zero) {
      _target = null;
      _scroll.jumpTo(to);
      return;
    }
    _target = to;
    final run = ++_run;
    _scroll
        .animateTo(to, duration: motion.duration, curve: motion.curve)
        .whenComplete(() {
          if (run == _run) _target = null;
        });
  }

  double? _target;
  int _run = 0;

  /// How many rows one repeat of a held arrow passes.
  int get _pace => switch (_held) {
    < 14 => 1,
    < 30 => 2,
    < 60 => 5,
    _ => 12,
  };

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) {
      _held = 0;
      return KeyEventResult.ignored;
    }
    if (widget.count == 0) return KeyEventResult.ignored;
    final repeat = event is KeyRepeatEvent;
    _held = repeat ? _held + 1 : 0;
    final columns = widget.columns;
    final index = at;
    final row = index ~/ columns;
    final column = index % columns;
    // An arrow held down stops at the edge instead of leaving the list.
    final edge = repeat ? KeyEventResult.handled : KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowDown:
        if (row >= _rows - 1) return edge;
        moveTo(index + columns * math.min(_pace, _rows - 1 - row));
        _showLetter();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowUp:
        if (row == 0) return edge;
        moveTo(index - columns * math.min(_pace, row));
        _showLetter();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowRight:
        if (column == columns - 1 || index == widget.count - 1) return edge;
        moveTo(index + 1);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowLeft:
        if (column == 0) return edge;
        moveTo(index - 1);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.pageDown || LogicalKeyboardKey.channelDown:
        moveTo(index + _page * columns);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.pageUp || LogicalKeyboardKey.channelUp:
        moveTo(math.max(index - _page * columns, column));
        return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  int get _page => !_scroll.hasClients
      ? 1
      : math.max(1, _scroll.position.viewportDimension ~/ widget.extent - 1);

  void _showLetter() {
    final letterOf = widget.letterOf;
    if (letterOf == null || _held < 6) return;
    _letter.value = letterOf(at);
    _letterEnd?.cancel();
    _letterEnd = Timer(const Duration(milliseconds: 700), () {
      _letter.value = null;
    });
  }

  void _open([int? index]) {
    final cell = _cells[index ?? at];
    if (cell != null && widget.count > 0) widget.onOpen(cell, index ?? at);
  }

  void _menu([int? index]) {
    final cell = _cells[index ?? at];
    if (cell != null && widget.count > 0) {
      widget.onMenu!(cell, index ?? at);
    }
  }

  Widget _row(BuildContext context, int row) {
    final columns = widget.columns;
    if (columns == 1) return _cell(row);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var column = 0; column < columns; column++) ...[
          if (column > 0) SizedBox(width: widget.gap),
          Expanded(
            child: row * columns + column < widget.count
                ? _cell(row * columns + column)
                : const SizedBox.shrink(),
          ),
        ],
      ],
    );
  }

  Widget _cell(int index) => _Cell(
    key: ValueKey(index),
    index: index,
    at: _at,
    focused: _focused,
    cells: _cells,
    onTap: () {
      moveTo(index);
      _open(index);
    },
    onLongPress: widget.onMenu == null ? null : () => _menu(index),
    builder: widget.builder,
  );

  @override
  Widget build(BuildContext context) {
    final ink = TvInk.of(context);
    final fade = tvFade(context);
    final list = ListView.builder(
      controller: _scroll,
      padding: widget.padding,
      clipBehavior: Clip.none,
      itemExtent: widget.extent,
      itemCount: _rows,
      itemBuilder: _row,
    );
    return ValueListenableBuilder(
      valueListenable: _at,
      builder: (context, _, child) => Semantics(
        container: true,
        button: true,
        liveRegion: _focused.value,
        label: widget.count == 0 ? null : widget.labelOf(at),
        child: child,
      ),
      child: TvFocusable(
        focusNode: widget.focusNode,
        autofocus: widget.autofocus,
        drawsFocus: true,
        onKeyEvent: _onKey,
        onFocusChange: (focused) {
          _focused.value = focused;
          _held = 0;
          widget.onAt?.call(focused && widget.count > 0 ? at : null);
          if (focused) moveTo(at);
        },
        onPressed: _open,
        onMenu: widget.onMenu == null ? null : _menu,
        child: ExcludeSemantics(
          child: Stack(
            fit: StackFit.expand,
            clipBehavior: Clip.none,
            children: [
              if (widget.highlight && widget.count > 0)
                ValueListenableBuilder(
                  valueListenable: _focused,
                  builder: (context, focused, child) => AnimatedOpacity(
                    opacity: focused ? 1 : 0,
                    duration: fade.duration,
                    curve: fade.curve,
                    child: child,
                  ),
                  child: CustomPaint(
                    painter: _HighlightPainter(
                      repaint: Listenable.merge([_slide, _scroll, _at]),
                      rowOf: () => _highlightRow,
                      scrollOf: () =>
                          _scroll.hasClients ? _scroll.position.pixels : 0,
                      extent: widget.extent,
                      padding: widget.padding,
                      radius: widget.radius,
                      color: ink.focus,
                    ),
                  ),
                ),
              list,
              if (widget.letterOf != null)
                Align(
                  alignment: const Alignment(0.92, 0.1),
                  child: _LetterBox(letter: _letter),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The scroll of a list that follows the remote.
abstract final class AppScroll {
  static ({Duration duration, Curve curve}) of(BuildContext context) {
    final motion = tvFade(context);
    return motion.duration == Duration.zero
        ? (duration: Duration.zero, curve: Curves.linear)
        : (
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
          );
  }
}

class _Cell extends StatefulWidget {
  const _Cell({
    super.key,
    required this.index,
    required this.at,
    required this.focused,
    required this.cells,
    required this.onTap,
    required this.onLongPress,
    required this.builder,
  });

  final int index;
  final ValueNotifier<int> at;
  final ValueNotifier<bool> focused;
  final Map<int, BuildContext> cells;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final Widget Function(BuildContext context, int index, bool focused) builder;

  @override
  State<_Cell> createState() => _CellState();
}

class _CellState extends State<_Cell> {
  late bool _focused = _now;

  bool get _now => widget.focused.value && widget.at.value == widget.index;

  @override
  void initState() {
    super.initState();
    widget.cells[widget.index] = context;
    widget.at.addListener(_follow);
    widget.focused.addListener(_follow);
  }

  void _follow() {
    if (_now != _focused) setState(() => _focused = _now);
  }

  @override
  void dispose() {
    if (widget.cells[widget.index] == context) {
      widget.cells.remove(widget.index);
    }
    widget.at.removeListener(_follow);
    widget.focused.removeListener(_follow);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: widget.onTap,
    onLongPress: widget.onLongPress,
    child: widget.builder(context, widget.index, _focused),
  );
}

class _HighlightPainter extends CustomPainter {
  _HighlightPainter({
    required Listenable repaint,
    required this.rowOf,
    required this.scrollOf,
    required this.extent,
    required this.padding,
    required this.radius,
    required this.color,
  }) : super(repaint: repaint);

  final double Function() rowOf;
  final double Function() scrollOf;
  final double extent;
  final EdgeInsets padding;
  final double radius;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final top = padding.top + rowOf() * extent - scrollOf();
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, top, size.width, extent),
        Radius.circular(radius),
      ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_HighlightPainter oldDelegate) => true;
}

/// The letter a long list has reached while an arrow is held down.
class _LetterBox extends StatelessWidget {
  const _LetterBox({required this.letter});

  final ValueNotifier<String?> letter;

  @override
  Widget build(BuildContext context) {
    final ink = TvInk.of(context);
    final fade = tvFade(context);
    return IgnorePointer(
      child: ValueListenableBuilder(
        valueListenable: letter,
        builder: (context, letter, _) => AnimatedOpacity(
          opacity: letter == null ? 0 : 1,
          duration: fade.duration,
          curve: fade.curve,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: ink.focus,
              borderRadius: BorderRadius.circular(32),
            ),
            child: SizedBox.square(
              dimension: 120,
              child: Center(
                child: Text(
                  letter ?? '',
                  style: tvText(
                    context,
                    64,
                    height: 72,
                    weight: FontWeight.w700,
                    color: ink.onFocus,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Where the picture inside [cell] stands on the window.
Rect? tvPictureRect(BuildContext cell) {
  Rect? rect;
  void visit(Element element) {
    if (rect != null) return;
    if (element.widget is TvPicture) {
      rect = tvWindowRect(element);
      return;
    }
    element.visitChildElements(visit);
  }

  if (!cell.mounted) return null;
  (cell as Element).visitChildElements(visit);
  return rect;
}

/// A cover of a grid with its name under it. The one in focus grows a
/// little and takes the ring.
class TvCoverCell extends StatelessWidget {
  const TvCoverCell({
    super.key,
    required this.size,
    required this.title,
    required this.subtitle,
    required this.focused,
    required this.art,
    this.round = false,
  });

  final double size;
  final String title;
  final String subtitle;
  final bool focused;
  final bool round;
  final Widget art;

  @override
  Widget build(BuildContext context) {
    final ink = TvInk.of(context);
    final move = tvMoveFast(context);
    return Column(
      crossAxisAlignment: round
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        AnimatedScale(
          scale: focused ? 1.055 : 1,
          duration: move.duration,
          curve: move.curve,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              TvPicture(size: size, round: round, radius: 14, child: art),
              Positioned(
                left: -TvCoverRing.gapFor(size),
                top: -TvCoverRing.gapFor(size),
                child: TvCoverRing(size: size, shown: focused, round: round),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        AnimatedSlide(
          offset: Offset(0, focused ? 0.12 : 0),
          duration: move.duration,
          curve: move.curve,
          child: Column(
            crossAxisAlignment: round
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tvText(context, 16, height: 20, weight: FontWeight.w600),
              ),
              if (subtitle.isNotEmpty)
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tvText(context, 14, height: 18, color: ink.quiet),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A row of a list: a picture or a number, two lines, and what stands at
/// its end.
class TvRowCell extends StatelessWidget {
  const TvRowCell({
    super.key,
    required this.focused,
    this.leading,
    required this.title,
    this.subtitle = '',
    this.trailing = '',
    this.end,
    this.accent = false,
    this.color,
    this.titleSize = 18,
    this.padding = const EdgeInsets.symmetric(horizontal: 14),
  });

  final bool focused;
  final Widget? leading;
  final String title;
  final String subtitle;
  final String trailing;

  /// In front of [trailing], such as how far an episode was heard.
  final Widget? end;

  /// The one that is playing.
  final bool accent;

  /// Of the title, where the usual ink does not do, as for a removal.
  final Color? color;
  final double titleSize;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final ink = TvInk.of(context);
    final quiet = focused ? ink.onFocusQuiet : ink.quiet;
    final style = tvText(
      context,
      titleSize,
      height: titleSize * 1.3,
      weight: FontWeight.w600,
      color: color ?? (focused ? ink.onFocus : ink.on),
    );
    return Padding(
      padding: padding,
      child: Row(
        children: [
          if (leading case final leading?) ...[
            leading,
            const SizedBox(width: 14),
          ],
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (accent && !focused)
                  TvAccentText(title, style: style)
                else
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style,
                  ),
                if (subtitle.isNotEmpty)
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tvText(context, 14, height: 18, color: quiet),
                  ),
              ],
            ),
          ),
          if (end case final end?) ...[const SizedBox(width: 16), end],
          if (trailing.isNotEmpty) ...[
            const SizedBox(width: 16),
            Text(
              trailing,
              style: tvText(
                context,
                16,
                weight: FontWeight.w600,
                color: quiet,
                figures: true,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
