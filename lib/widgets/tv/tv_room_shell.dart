import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/widgets/motion/brand_mark.dart';
import 'package:mornye/widgets/now_playing_indicator.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/tv/tv_room.dart';
import 'package:mornye/widgets/tv_focus_traversal.dart';
import 'package:mornye/widgets/tv_navigation.dart';

/// A page the rail opens.
class TvDestination {
  const TvDestination({
    required this.index,
    required this.icon,
    required this.selectedIcon,
    required this.label,
  });

  /// Its place among the shell's pages.
  final int index;
  final Widget icon;
  final Widget selectedIcon;
  final String label;
}

/// The Material television: the page over the whole picture, a rail that
/// opens under the remote, and the song that is playing.
class TvRoomShell extends StatefulWidget {
  const TvRoomShell({
    super.key,
    required this.destinations,
    required this.selected,
    required this.onSelected,
    required this.onOpenPlayer,
    required this.child,
  });

  /// In the rail's order.
  final List<TvDestination> destinations;

  /// The page in sight. One the rail does not list keeps the mark on the
  /// destination it was opened from.
  final int selected;
  final ValueChanged<int> onSelected;
  final void Function(BuildContext context, ValueGetter<Rect?> from)
  onOpenPlayer;
  final Widget child;

  @override
  State<TvRoomShell> createState() => TvRoomShellState();
}

class TvRoomShellState extends State<TvRoomShell>
    with SingleTickerProviderStateMixin {
  static const _shift = 44.0;

  final _rail = FocusNode(debugLabel: 'TV rail', skipTraversal: true);
  late final _open = AnimationController(vsync: this);
  late final _opening = CurvedAnimation(parent: _open, curve: Curves.linear);
  int _at = 0;
  int _marked = 0;

  /// Where the remote was on each page.
  final _last = <int, FocusNode>{};
  final _entries = <_TvEntryState>[];

  /// The page should take the focus as soon as it has something to focus.
  bool _wants = true;
  int _tries = 0;

  bool get railFocused => _rail.hasFocus;

  @override
  void initState() {
    super.initState();
    _marked = _at = _placeOf(widget.selected) ?? 0;
    _rail.addListener(_railChanged);
    FocusManager.instance.addListener(_remember);
    WidgetsBinding.instance.addPostFrameCallback((_) => _tryEnter());
  }

  int? _placeOf(int page) {
    final at = widget.destinations.indexWhere((d) => d.index == page);
    return at < 0 ? null : at;
  }

  @override
  void didUpdateWidget(TvRoomShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    final last = widget.destinations.length - 1;
    _at = _at.clamp(0, last);
    _marked = (_placeOf(widget.selected) ?? _marked).clamp(0, last);
    if (widget.selected == oldWidget.selected) return;
    if (railFocused && !_wants) {
      _at = _marked;
    } else {
      _enter();
    }
  }

  void _railChanged() {
    final motion = tvMove(context);
    _opening.curve = motion.curve;
    _open.animateTo(
      railFocused ? 1 : 0,
      duration: railFocused ? motion.duration : motion.duration * 0.7,
    );
    setState(() {});
  }

  void _remember() {
    final focus = FocusManager.instance.primaryFocus;
    if (focus == null || focus is FocusScopeNode || focus == _rail) return;
    if (focus.context?.findAncestorWidgetOfExactType<_TvPages>() != null) {
      _last[widget.selected] = focus;
      _wants = false;
    }
  }

  /// Opens the rail at the page in sight.
  void openRail() {
    _wants = false;
    _at = _marked;
    _rail.requestFocus();
  }

  /// Back once a page has nothing left to close: the rail, then Home.
  /// False leaves the app.
  bool handleBack() {
    if (!railFocused) {
      openRail();
      return true;
    }
    final home = widget.destinations.indexWhere((d) => d.index == 0);
    if (home < 0 || widget.selected == 0) {
      // The app comes back to the page, not to its menu.
      _enter();
      return false;
    }
    setState(() => _at = home);
    widget.onSelected(0);
    return true;
  }

  static bool _usable(FocusNode? node) {
    final context = node?.context;
    return context != null &&
        context.mounted &&
        node!.canRequestFocus &&
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.of(context)?.isCurrent ?? true);
  }

  void _enter() {
    _wants = true;
    _tries = 0;
    _tryEnter();
  }

  void _tryEnter() {
    if (!mounted || !_wants) return;
    final kept = _last[widget.selected];
    if (_usable(kept)) return kept!.requestFocus();
    for (final entry in _entries.reversed) {
      if (_usable(entry.widget.node)) return entry.widget.node.requestFocus();
    }
    if (++_tries < 20) {
      SchedulerBinding.instance.addPostFrameCallback((_) => _tryEnter());
      SchedulerBinding.instance.ensureVisualUpdate();
      return;
    }
    // A page that was not made for the television, or one still loading.
    if (railFocused) _rail.focusInDirection(TraversalDirection.right);
  }

  void _offer(_TvEntryState entry) {
    if (!mounted || !entry.mounted) return;
    final focus = FocusManager.instance.primaryFocus;
    final nowhere =
        focus == null ||
        focus is FocusScopeNode ||
        focus.skipTraversal && focus != _rail;
    if ((_wants || nowhere) && _usable(entry.widget.node)) {
      entry.widget.node.requestFocus();
    }
  }

  void _select(int at) {
    final destination = widget.destinations[at];
    setState(() => _at = _marked = at);
    _last.remove(destination.index);
    widget.onSelected(destination.index);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _enter();
    });
  }

  KeyEventResult _railKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowDown:
        if (_at < widget.destinations.length - 1) setState(() => _at++);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowUp:
        if (_at > 0) setState(() => _at--);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowLeft:
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowRight:
        if (event is KeyRepeatEvent) return KeyEventResult.handled;
        if (widget.destinations[_at].index == widget.selected) {
          _enter();
        } else {
          _select(_at);
        }
        return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// The arrow to the left that no page took.
  KeyEventResult _pageKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent ||
        event.logicalKey != LogicalKeyboardKey.arrowLeft) {
      return KeyEventResult.ignored;
    }
    final focus = FocusManager.instance.primaryFocus;
    if (focus == null || tvTextFieldOf(focus) != null) {
      return KeyEventResult.ignored;
    }
    if (focus is! FocusScopeNode &&
        focus.focusInDirection(TraversalDirection.left)) {
      return KeyEventResult.handled;
    }
    if (event is KeyDownEvent) openRail();
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_remember);
    _rail.dispose();
    _opening.dispose();
    _open.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TvRoom(
    child: _TvShellScope(
      shell: this,
      child: Stack(
        fit: StackFit.expand,
        children: [
          const TvRoomWall(),
          Positioned.fill(
            left: tvRailWidth,
            child: AnimatedBuilder(
              animation: _opening,
              child: _TvPages(
                child: Focus(
                  canRequestFocus: false,
                  skipTraversal: true,
                  onKeyEvent: _pageKey,
                  child: _TvPageHost(child: widget.child),
                ),
              ),
              builder: (context, child) => Transform.translate(
                offset: Offset(_shift * _opening.value, 0),
                child: child,
              ),
            ),
          ),
          Positioned.fill(
            left: tvRailWidth,
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _opening,
                builder: (context, _) {
                  final shade = _opening.value.clamp(0.0, 1.0) * 0.72;
                  if (shade == 0) return const SizedBox.shrink();
                  return ValueListenableBuilder(
                    valueListenable: TvRoom.toneOf(context),
                    builder: (context, tone, _) => ColoredBox(
                      color: tone.background.withValues(alpha: shade),
                    ),
                  );
                },
              ),
            ),
          ),
          Positioned(
            top: 20,
            right: 40,
            height: 48,
            child: TvNowLine(onOpen: widget.onOpenPlayer),
          ),
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            child: TvFocusable(
              focusNode: _rail,
              drawsFocus: true,
              onKeyEvent: _railKey,
              onPressed: () => _select(_at),
              child: AnimatedBuilder(
                animation: _opening,
                builder: (context, _) => _TvRail(
                  destinations: widget.destinations,
                  open: _opening.value,
                  selected: _marked,
                  at: railFocused ? _at : null,
                  onSelected: _select,
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Marks what is a page, for the shell to know where the remote was.
class _TvPages extends StatelessWidget {
  const _TvPages({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// Tells the pages how much of the picture is theirs.
class _TvPageHost extends ConsumerWidget {
  const _TvPageHost({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playing = ref.watch(
      currentMediaItemProvider.select((state) => state.value != null),
    );
    final media = MediaQuery.of(context);
    return TvFrameInsets(
      insets: EdgeInsets.fromLTRB(16, playing ? 76 : 22, 40, 20),
      child: MediaQuery(
        data: media.copyWith(
          size: Size(media.size.width - tvRailWidth, media.size.height),
          padding: media.padding.copyWith(left: 0),
          viewPadding: media.viewPadding.copyWith(left: 0),
        ),
        child: child,
      ),
    );
  }
}

class _TvShellScope extends InheritedWidget {
  const _TvShellScope({required this.shell, required super.child});

  final TvRoomShellState shell;

  static TvRoomShellState? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_TvShellScope>()?.shell;

  @override
  bool updateShouldNotify(_TvShellScope oldWidget) => false;
}

/// Names what the remote lands on when its page opens.
class TvEntry extends StatefulWidget {
  const TvEntry({super.key, required this.node, required this.child});

  final FocusNode node;
  final Widget child;

  @override
  State<TvEntry> createState() => _TvEntryState();
}

class _TvEntryState extends State<TvEntry> {
  TvRoomShellState? _shell;

  @override
  void initState() {
    super.initState();
    final shell = _shell = _TvShellScope.maybeOf(context);
    if (shell == null) return;
    shell._entries.add(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => shell._offer(this));
  }

  @override
  void dispose() {
    _shell?._entries.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _TvRail extends StatelessWidget {
  const _TvRail({
    required this.destinations,
    required this.open,
    required this.selected,
    required this.at,
    required this.onSelected,
  });

  final List<TvDestination> destinations;

  /// 0 closed, 1 open. The spring may go past it.
  final double open;
  final int selected;

  /// The place the remote is on, while it is on the rail.
  final int? at;
  final ValueChanged<int> onSelected;

  static const _step = 56.0;

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    // Four or five of them start under the mark, as far down as they fit.
    final top = (height - 24 - _step * destinations.length).clamp(92.0, 150.0);
    final shown = open.clamp(0.0, 1.0);
    final width = tvRailWidth + (tvRailOpenWidth - tvRailWidth) * open;
    final ink = TvInk.of(context);
    return ValueListenableBuilder(
      valueListenable: TvRoom.toneOf(context),
      builder: (context, tone, child) => SizedBox(
        width: width,
        child: ColoredBox(
          color: tone.rail.withValues(alpha: shown),
          child: child,
        ),
      ),
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.topLeft,
          minWidth: tvRailOpenWidth,
          maxWidth: tvRailOpenWidth,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned(
                left: 40,
                top: 42,
                child: CustomPaint(
                  size: const Size(34 * BrandMark.aspectRatio, 34),
                  painter: _MarkPainter(ink.on),
                ),
              ),
              Positioned(
                left: 84,
                top: 45,
                child: Opacity(
                  opacity: shown,
                  child: Text(
                    'Mornye',
                    style: tvText(
                      context,
                      21,
                      height: 28,
                      weight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              for (final (place, destination) in destinations.indexed)
                Positioned(
                  left: 28,
                  top: top + _step * place,
                  height: 48,
                  child: _item(context, place, destination, shown),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _item(
    BuildContext context,
    int place,
    TvDestination destination,
    double shown,
  ) {
    final ink = TvInk.of(context);
    final focused = place == at;
    final chosen = place == selected;
    final color = focused ? ink.onFocus : (chosen ? ink.on : ink.quiet);
    final fade = tvFade(context);
    return Semantics(
      button: true,
      selected: chosen,
      label: destination.label,
      onTap: () => onSelected(place),
      excludeSemantics: true,
      child: GestureDetector(
        onTap: () => onSelected(place),
        child: AnimatedContainer(
          duration: fade.duration,
          curve: fade.curve,
          width: 50 + 170 * shown,
          clipBehavior: Clip.hardEdge,
          decoration: ShapeDecoration(
            shape: const StadiumBorder(),
            color: focused
                ? ink.focus
                : (chosen && at == null
                      ? ink.selected
                      : ink.selected.withValues(alpha: 0)),
          ),
          child: OverflowBox(
            alignment: Alignment.centerLeft,
            minWidth: 220,
            maxWidth: 220,
            child: Row(
              children: [
                SizedBox(
                  width: 50,
                  child: IconTheme.merge(
                    data: IconThemeData(size: 26, color: color),
                    child: Center(
                      child: chosen || focused
                          ? destination.selectedIcon
                          : destination.icon,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Opacity(
                    opacity: shown,
                    child: Text(
                      destination.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tvText(
                        context,
                        19,
                        weight: FontWeight.w600,
                        color: color,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) =>
      BrandMark.paint(canvas, Offset.zero, size.height, color);

  @override
  bool shouldRepaint(_MarkPainter oldDelegate) => color != oldDelegate.color;
}

/// The song that is playing, in the corner of every page. OK opens the
/// player.
class TvNowLine extends ConsumerStatefulWidget {
  const TvNowLine({super.key, required this.onOpen});

  final void Function(BuildContext context, ValueGetter<Rect?> from) onOpen;

  @override
  ConsumerState<TvNowLine> createState() => _TvNowLineState();
}

class _TvNowLineState extends ConsumerState<TvNowLine> {
  final _cover = GlobalKey();
  bool _focused = false;

  Rect? _coverRect() {
    final box = _cover.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = ref.watch(
      currentMediaItemProvider.select((state) => state.value),
    );
    if (item == null) return const SizedBox.shrink();
    final playing = ref.watch(playbackPlayingProvider);
    final ink = TvInk.of(context);
    final color = _focused ? ink.onFocus : ink.quiet;
    final fade = tvFade(context);
    return Semantics(
      button: true,
      label: item.title,
      excludeSemantics: true,
      child: TvFocusable(
        drawsFocus: true,
        onFocusChange: (focused) => setState(() => _focused = focused),
        onPressed: () => widget.onOpen(context, _coverRect),
        child: AnimatedContainer(
          duration: fade.duration,
          curve: fade.curve,
          padding: const EdgeInsets.fromLTRB(6, 6, 14, 6),
          decoration: ShapeDecoration(
            shape: const StadiumBorder(),
            color: _focused ? ink.focus : ink.focus.withValues(alpha: 0),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipOval(
                key: _cover,
                child: SizedBox.square(
                  dimension: 32,
                  child: PlayerArtwork(
                    artUri: item.artUri?.toString(),
                    colorScheme: Theme.of(context).colorScheme,
                    cacheWidth: 96,
                    iconSize: 18,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 190),
                child: Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tvText(
                    context,
                    16,
                    weight: FontWeight.w600,
                    color: color,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              NowPlayingIndicator(playing: playing, color: color, size: 16),
            ],
          ),
        ),
      ),
    );
  }
}
