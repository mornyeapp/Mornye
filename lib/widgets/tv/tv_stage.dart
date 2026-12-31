import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/tv/tv_item.dart';
import 'package:mornye/widgets/tv/tv_page_route.dart';
import 'package:mornye/widgets/tv/tv_room.dart';
import 'package:mornye/widgets/tv_navigation.dart';

/// Where a cover is, how large, and how much of it shows.
typedef _Pose = ({double x, double y, double size, double opacity});

/// Home on a television. The focus stays in one place, on one large cover,
/// and the arrows bring the music to it: left and right along a shelf, up
/// and down between the shelves.
class TvStage extends ConsumerStatefulWidget {
  const TvStage({super.key, required this.shelves, this.focusNode});

  final List<TvShelf> shelves;
  final FocusNode? focusNode;

  @override
  ConsumerState<TvStage> createState() => _TvStageState();
}

class _TvStageState extends ConsumerState<TvStage>
    with SingleTickerProviderStateMixin {
  static const _top = 78.0;
  static const _gap = 32.0;

  /// The covers beside the large one, and those of the next shelf.
  static const _beside = 112.0;
  static const _besideStep = 128.0;
  static const _next = 92.0;
  static const _nextStep = 106.0;

  late final _move = AnimationController(vsync: this, value: 1);
  Curve _curve = Curves.linear;
  final _heroKey = GlobalKey();

  String? _shelf;
  final _items = <String, String>{};
  final _places = <String, int>{};
  bool _focused = false;

  /// The covers in sight, and where they come from and go to.
  Map<String, _Pose> _from = const {};
  Map<String, _Pose> _to = const {};
  Size? _size;

  /// The cover a page has taken over until it closes.
  bool _lent = false;

  /// Which way the text of the last step came from.
  Offset _step = Offset.zero;

  List<TvShelf> get _shelves => widget.shelves;

  int get _row {
    final at = _shelves.indexWhere((shelf) => shelf.id == _shelf);
    return math.max(at, 0);
  }

  /// The place in [shelf], kept at its item when the shelf changes.
  int _columnOf(TvShelf shelf) {
    final kept = _items[shelf.id];
    if (kept != null) {
      final at = shelf.items.indexWhere((item) => item.id == kept);
      if (at >= 0) return at;
    }
    return (_places[shelf.id] ?? 0).clamp(0, shelf.items.length - 1);
  }

  TvItem get _item {
    final shelf = _shelves[_row];
    return shelf.items[_columnOf(shelf)];
  }

  void _pick(TvShelf shelf, int column) {
    _shelf = shelf.id;
    _places[shelf.id] = column;
    _items[shelf.id] = shelf.items[column].id;
  }

  double _heroSize(Size size) =>
      (size.height - 260).clamp(150.0, 280.0).toDouble();

  static String _key(TvShelf shelf, TvItem item) => '${shelf.id}/${item.id}';

  /// Where the item [across] places after the one in focus stands, on the
  /// shelf [down] places under it.
  _Pose _poseOf(Size size, int down, int across) {
    final hero = _heroSize(size);
    if (down < 0) {
      return (
        x: tvContentStart + across * _besideStep,
        y: -hero - 40,
        size: across == 0 ? hero : _beside,
        opacity: 0,
      );
    }
    if (down == 0) {
      final y = _top + hero - _beside;
      if (across == 0) {
        return (x: tvContentStart, y: _top, size: hero, opacity: 1);
      }
      if (across < 0) {
        return (
          x: tvContentStart + across * 150,
          y: y,
          size: _beside,
          opacity: 0,
        );
      }
      final x = tvContentStart + hero + _gap + (across - 1) * _besideStep;
      return (x: x, y: y, size: _beside, opacity: x < size.width ? 1 : 0);
    }
    final x = tvContentStart + across * _nextStep;
    return (
      x: x,
      y: _top + hero + 68 + (down - 1) * 190,
      size: _next,
      opacity: down > 1 || across < 0 || x >= size.width ? 0 : 1,
    );
  }

  Map<String, _Pose> _posesAt(Size size, Iterable<String>? also) {
    final row = _row;
    return {
      for (final (at, shelf) in _shelves.indexed)
        if ((at - row).abs() <= 2)
          for (
            var column = 0, own = _columnOf(shelf);
            column < shelf.items.length;
            column++
          )
            if (_poseOf(size, at - row, column - own) case final pose
                when pose.opacity > 0 ||
                    (also?.contains(_key(shelf, shelf.items[column])) ?? false))
              _key(shelf, shelf.items[column]): pose,
    };
  }

  _Pose _poseNow(String key) {
    final to = _to[key]!;
    final from = _from[key];
    final t = _move.value;
    if (from == null || t >= 1) return to;
    final way = _curve.transform(t);
    double at(double a, double b) => a + (b - a) * way;
    return (
      x: at(from.x, to.x),
      y: at(from.y, to.y),
      size: at(from.size, to.size),
      opacity: at(from.opacity, to.opacity).clamp(0, 1),
    );
  }

  /// Lets [change] choose another cover, and sends every cover from where it
  /// is now to its new place.
  void _travel(VoidCallback change, Offset step) {
    final size = _size;
    if (size == null) return setState(change);
    final shown = {for (final key in _to.keys) key: _poseNow(key)};
    final before = _posesAt(size, null);
    setState(() {
      change();
      _step = step;
      final after = _posesAt(size, shown.keys);
      // One that comes into sight starts where it stood out of it.
      final arriving = after.keys.where((key) => !shown.containsKey(key));
      final row = _row;
      for (final key in arriving) {
        final (down, across) = _offsets(key, row);
        shown[key] =
            before[key] ??
            _poseOf(size, down + step.dy.toInt(), across + step.dx.toInt());
      }
      _from = shown;
      _to = after;
    });
    final motion = tvMove(context);
    _curve = motion.curve;
    _move
      ..duration = motion.duration
      ..forward(from: motion.duration == Duration.zero ? 1 : 0);
  }

  (int, int) _offsets(String key, int row) {
    for (final (at, shelf) in _shelves.indexed) {
      for (final (column, item) in shelf.items.indexed) {
        if (_key(shelf, item) == key) {
          return (at - row, column - _columnOf(shelf));
        }
      }
    }
    return (1, 0);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent || _shelves.isEmpty) return KeyEventResult.ignored;
    final row = _row;
    final shelf = _shelves[row];
    final column = _columnOf(shelf);
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowRight:
        if (column < shelf.items.length - 1) {
          _travel(() => _pick(shelf, column + 1), const Offset(1, 0));
        }
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowLeft:
        // A held arrow stops at the first cover; the next press opens the
        // rail.
        if (column == 0) {
          return event is KeyRepeatEvent
              ? KeyEventResult.handled
              : KeyEventResult.ignored;
        }
        _travel(() => _pick(shelf, column - 1), const Offset(-1, 0));
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowDown:
        if (row < _shelves.length - 1) {
          final next = _shelves[row + 1];
          _travel(() => _pick(next, _columnOf(next)), const Offset(0, 1));
        }
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowUp:
        if (row == 0) return KeyEventResult.ignored;
        final previous = _shelves[row - 1];
        _travel(
          () => _pick(previous, _columnOf(previous)),
          const Offset(0, -1),
        );
        return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Back from further down returns to the first cover.
  bool get _away =>
      _shelves.isNotEmpty && (_row > 0 || _columnOf(_shelves.first) > 0);

  void _toStart() =>
      _travel(() => _pick(_shelves.first, 0), const Offset(0, -1));

  Rect? _heroRect() {
    final hero = _heroKey.currentContext;
    return hero == null ? null : tvWindowRect(hero);
  }

  void _open() {
    final page = _item.onOpen(context, _heroRect);
    if (page == null) return;
    // The page took the cover along, which comes back when it has closed.
    setState(() => _lent = true);
    page.completed.whenComplete(() {
      if (mounted) setState(() => _lent = false);
    });
  }

  void _openMenu() {
    final item = _item;
    final hero = _heroKey.currentContext;
    final rect = _heroRect();
    if (hero == null || rect == null) return;
    item.onMenu?.call(hero, rect.center);
  }

  @override
  void didUpdateWidget(TvStage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final size = _size;
    if (size == null || identical(widget.shelves, oldWidget.shelves)) return;
    _to = _posesAt(size, null);
    _from = const {};
  }

  @override
  void dispose() {
    _move.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_shelves.isEmpty) return const SizedBox.shrink();
    final item = _item;
    return PopScope(
      canPop: !_away,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _toStart();
      },
      child: TvRoomTint(
        cover: item.cover,
        child: Semantics(
          container: true,
          button: true,
          label: '${_shelves[_row].title}. ${item.label}',
          child: TvFocusable(
            focusNode: widget.focusNode,
            autofocus: true,
            drawsFocus: true,
            onKeyEvent: _onKey,
            onFocusChange: (focused) => setState(() => _focused = focused),
            onPressed: _open,
            onMenu: item.onMenu == null ? null : _openMenu,
            child: ExcludeSemantics(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final size = constraints.biggest;
                  if (size != _size) {
                    _size = size;
                    _to = _posesAt(size, null);
                    _from = const {};
                  }
                  return _stage(context, size);
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _stage(BuildContext context, Size size) {
    final hero = _heroSize(size);
    final row = _row;
    final shelf = _shelves[row];
    final item = _item;
    final covers = <(String, TvItem)>[
      for (final shelf in _shelves)
        for (final item in shelf.items)
          if (_to.containsKey(_key(shelf, item))) (_key(shelf, item), item),
    ];
    // The large cover goes over the ones it passes.
    final own = _key(shelf, item);
    covers.sort((a, b) => a.$1 == own ? 1 : (b.$1 == own ? -1 : 0));
    final textStart = tvContentStart + hero + _gap;
    final fade = tvFade(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        Flow(
          delegate: _CoversDelegate(
            motion: _move,
            hero: hero,
            keys: [for (final (key, _) in covers) key],
            poseOf: _poseNow,
            hidden: _lent ? own : null,
          ),
          children: [
            for (final (key, item) in covers)
              TvPicture(
                key: ValueKey(key),
                size: hero,
                round: item.round,
                child: item.art(context, hero),
              ),
          ],
        ),
        Positioned(
          left: tvContentStart,
          top: _top,
          child: SizedBox.square(key: _heroKey, dimension: hero),
        ),
        Positioned(
          left: tvContentStart - TvCoverRing.gapFor(hero),
          top: _top - TvCoverRing.gapFor(hero),
          child: TvCoverRing(
            size: hero,
            shown: _focused && !_lent,
            round: item.round,
          ),
        ),
        Positioned(
          left: tvContentStart,
          top: _top,
          width: hero,
          height: hero,
          child: AnimatedOpacity(
            opacity: _focused && !_lent ? 1 : 0,
            duration: fade.duration,
            curve: fade.curve,
            child: _HeroSigns(key: ValueKey(own), item: item),
          ),
        ),
        Positioned(
          left: textStart,
          right: 48,
          top: _top + 2,
          height: hero - _beside - 6,
          child: _StageText(
            id: own,
            step: _step,
            section: shelf.title,
            title: item.title,
            subtitle: item.subtitle,
          ),
        ),
        if (row + 1 < _shelves.length)
          Positioned(
            left: tvContentStart,
            right: 48,
            top: _top + hero + 30,
            child: AnimatedSwitcher(
              duration: fade.duration,
              switchInCurve: fade.curve,
              layoutBuilder: _startLayout,
              child: Text(
                _shelves[row + 1].title,
                key: ValueKey(_shelves[row + 1].id),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tvText(context, 20, height: 26, weight: FontWeight.w600),
              ),
            ),
          ),
      ],
    );
  }
}

Widget _startLayout(Widget? current, List<Widget> previous) =>
    Stack(alignment: Alignment.topLeft, children: [...previous, ?current]);

/// Draws each cover at its place without laying out or building any.
class _CoversDelegate extends FlowDelegate {
  _CoversDelegate({
    required Animation<double> motion,
    required this.hero,
    required this.keys,
    required this.poseOf,
    required this.hidden,
  }) : super(repaint: motion);

  final double hero;
  final List<String> keys;
  final _Pose Function(String key) poseOf;
  final String? hidden;

  @override
  BoxConstraints getConstraintsForChild(int i, BoxConstraints constraints) =>
      BoxConstraints.tight(Size.square(hero));

  @override
  void paintChildren(FlowPaintingContext context) {
    for (final (index, key) in keys.indexed) {
      if (key == hidden) continue;
      final pose = poseOf(key);
      if (pose.opacity <= 0.01 ||
          pose.x > context.size.width ||
          pose.x + pose.size < 0) {
        continue;
      }
      final scale = pose.size / hero;
      context.paintChild(
        index,
        opacity: pose.opacity,
        transform: Matrix4.translationValues(pose.x, pose.y, 0)
          ..scaleByDouble(scale, scale, 1, 1),
      );
    }
  }

  @override
  bool shouldRelayout(_CoversDelegate oldDelegate) => hero != oldDelegate.hero;

  @override
  bool shouldRepaint(_CoversDelegate oldDelegate) => true;
}

/// How far the large cover was heard, and the sign that OK plays it.
class _HeroSigns extends ConsumerWidget {
  const _HeroSigns({super.key, required this.item});

  final TvItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ink = TvInk.of(context);
    final progress = item.progress;
    final playing = switch (item.playback) {
      null => false,
      final playback => ref.watch(playback.select((p) => p.isPlaying)),
    };
    return Stack(
      children: [
        if (progress != null)
          Positioned(
            left: 16,
            right: 84,
            bottom: 22,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3.5),
              child: SizedBox(
                height: 7,
                child: ColoredBox(
                  color: Colors.black.withValues(alpha: 0.4),
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: progress.clamp(0.0, 1.0),
                    child: const DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.all(Radius.circular(3.5)),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (item.plays)
          Positioned(
            right: 14,
            bottom: 14,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                color: ink.focus,
                shape: const CircleBorder(),
              ),
              child: SizedBox.square(
                dimension: 56,
                child: AppIcon(
                  playing ? Icons.graphic_eq_rounded : Icons.play_arrow_rounded,
                  size: 32,
                  color: ink.onFocus,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The name of the shelf and of the cover in focus, which follow the way
/// the covers went.
class _StageText extends StatelessWidget {
  const _StageText({
    required this.id,
    required this.step,
    required this.section,
    required this.title,
    required this.subtitle,
  });

  final String id;
  final Offset step;
  final String section;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final fade = tvFade(context);
    final shift = Offset(step.dx * 34, step.dy * 26);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AnimatedSwitcher(
          duration: fade.duration,
          switchInCurve: fade.curve,
          layoutBuilder: _startLayout,
          child: TvAccentText(
            section,
            key: ValueKey(section),
            style: tvText(context, 20, height: 26, weight: FontWeight.w600),
          ),
        ),
        const SizedBox(height: 4),
        Expanded(
          child: TweenAnimationBuilder<double>(
            key: ValueKey(id),
            tween: Tween(begin: 0, end: 1),
            duration: tvMove(context).duration,
            curve: tvMove(context).curve,
            builder: (context, t, child) => Transform.translate(
              offset: shift * (1 - t),
              child: Opacity(opacity: t.clamp(0, 1), child: child),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) =>
                  _names(context, constraints.biggest),
            ),
          ),
        ),
      ],
    );
  }

  /// A long name takes a smaller size instead of losing its end.
  Widget _names(BuildContext context, Size room) {
    final ink = TvInk.of(context);
    final note = tvText(context, 19, height: 25, color: ink.quiet);
    final left = room.height - (subtitle.isEmpty ? 0 : 31);
    var style = tvText(context, 42, height: 46, weight: FontWeight.w700);
    var lines = 1;
    for (final (size, height) in const [
      (42.0, 46.0),
      (33.0, 37.0),
      (26.0, 30.0),
    ]) {
      style = tvText(context, size, height: height, weight: FontWeight.w700);
      lines = math.max(1, (left / height).floor()).clamp(1, 3);
      final painter = TextPainter(
        text: TextSpan(text: title, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: lines,
      )..layout(maxWidth: room.width);
      final fits = !painter.didExceedMaxLines;
      painter.dispose();
      if (fits) break;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Flexible(
          child: Text(
            title,
            maxLines: lines,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        ),
        if (subtitle.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: note,
          ),
        ],
      ],
    );
  }
}
