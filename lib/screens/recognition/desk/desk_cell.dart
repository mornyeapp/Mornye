import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/recognized_song.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/recognition/recognition_parts.dart';
import 'package:mornye/screens/recognition/recognition_stage.dart';
import 'package:mornye/widgets/desktop/control_cursor.dart';
import 'package:mornye/widgets/desktop/desktop_selection.dart'
    show isContextMenuKey;

/// A colour of the page that follows what lies under it.
class DeskInk extends StatelessWidget {
  const DeskInk({super.key, required this.color, required this.builder});

  final Color color;
  final Widget Function(BuildContext context, Color color) builder;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<Color?>(
    tween: ColorTween(end: color),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 110),
    builder: (context, color, _) => builder(context, color ?? this.color),
  );
}

/// The songs that the keys can reach now, by their place on the page.
class DeskSongKeys {
  final _nodes = <Object, FocusNode>{};

  /// The song that has the focus.
  Object? get focused {
    for (final MapEntry(:key, value: node) in _nodes.entries) {
      if (node.hasPrimaryFocus) return key;
    }
    return null;
  }

  bool focus(Object seat) {
    final node = _nodes[seat];
    if (node == null || !node.canRequestFocus) return false;
    node.requestFocus();
    return true;
  }

  void _add(Object seat, FocusNode node) => _nodes[seat] = node;

  void _remove(Object seat, FocusNode node) {
    if (_nodes[seat] == node) _nodes.remove(seat);
  }
}

/// What a song in the row or in the list can do.
typedef DeskSongActions = ({
  ValueChanged<RecognizedSong> onOpen,
  void Function(RecognizedSong song, Offset at, BuildContext from) onMenu,
});

/// A cover to point at, in the shape its song drew.
class DeskSongCell extends StatefulWidget {
  const DeskSongCell({
    super.key,
    required this.stage,
    required this.song,
    required this.seat,
    required this.radius,
    required this.keys,
    required this.actions,
    required this.edge,
    this.dim = kAlwaysCompleteAnimation,
    this.ghost,
    this.delay,
    this.shown = true,
    this.onOver,
  });

  final RecognitionStage stage;
  final RecognizedSong song;
  final Object seat;
  final double radius;
  final DeskSongKeys keys;
  final DeskSongActions actions;
  final Color edge;
  final Animation<double> dim;

  /// The tone of the empty place while the song is open, null for none.
  final Color? ghost;

  /// When it grows into its place, null for one that is simply there.
  final double? delay;

  /// False for one that has no room any more.
  final bool shown;

  /// The pointer or the focus came, or left.
  final ValueChanged<bool>? onOver;

  @override
  State<DeskSongCell> createState() => _DeskSongCellState();

  /// The cell a control belongs to.
  static BuildContext? of(BuildContext control) =>
      control.findAncestorStateOfType<_DeskSongCellState>()?.context;
}

class _DeskSongCellState extends State<DeskSongCell>
    with SingleTickerProviderStateMixin {
  late final _over = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 160),
  );
  late final _node = FocusNode(onKeyEvent: _onKey);
  late final _delay = widget.delay;
  bool _pointed = false;
  bool _focused = false;
  late Color _tone = widget.edge;

  @override
  void initState() {
    super.initState();
    widget.keys._add(widget.seat, _node);
  }

  @override
  void didUpdateWidget(DeskSongCell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.seat == widget.seat) return;
    oldWidget.keys._remove(oldWidget.seat, _node);
    widget.keys._add(widget.seat, _node);
  }

  @override
  void dispose() {
    widget.keys._remove(widget.seat, _node);
    _node.dispose();
    _over.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (!isContextMenuKey(event)) return KeyEventResult.ignored;
    final box = context.findRenderObject()! as RenderBox;
    _menu(box.localToGlobal(box.size.center(Offset.zero)));
    return KeyEventResult.handled;
  }

  void _menu(Offset at) => widget.actions.onMenu(widget.song, at, context);

  void _tell({bool? pointed, bool? focused}) {
    final before = _pointed || _focused;
    _pointed = pointed ?? _pointed;
    _focused = focused ?? _focused;
    final over = _pointed || _focused;
    if (over == before) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _over.value = over ? 1 : 0;
    } else {
      _over.animateTo(over ? 1 : 0, curve: Curves.easeOutCubic);
    }
    widget.onOver?.call(over);
  }

  @override
  Widget build(BuildContext context) {
    final song = widget.song;
    final still = MediaQuery.disableAnimationsOf(context);
    final ghost = widget.ghost;
    // The empty place keeps its tone while it fades.
    _tone = ghost ?? _tone;
    final cover = RepaintBoundary(
      child: SongShapeCover(
        stage: widget.stage,
        song: song,
        look: (dim: widget.dim, over: _over, edge: widget.edge),
      ),
    );
    final button = Semantics(
      button: true,
      label: context.l10n.homeFirstTitleByArtist(song.title, song.artist),
      child: InkWell(
        focusNode: _node,
        customBorder: const CircleBorder(),
        mouseCursor: controlCursor(context),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        splashFactory: NoSplash.splashFactory,
        onTap: () {
          _node.unfocus();
          widget.actions.onOpen(song);
        },
        onSecondaryTapUp: (details) => _menu(details.globalPosition),
        onHover: (over) => _tell(pointed: over),
        onFocusChange: (focused) => _tell(focused: focused),
        child: RecognitionSeat(
          stage: widget.stage,
          id: widget.shown ? widget.seat : (#away, widget.seat),
          child: _delay == null
              ? cover
              : RecognitionRise(delay: _delay, grows: true, child: cover),
        ),
      ),
    );
    return SizedBox.square(
      dimension: widget.radius * 2,
      child: Stack(
        fit: StackFit.expand,
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween(
              begin: _delay == null ? null : 0,
              end: ghost == null ? 0 : 1,
            ),
            // The colour of the song is there first.
            duration: still
                ? Duration.zero
                : Duration(milliseconds: ghost == null ? 160 : 860),
            curve: ghost == null
                ? Curves.easeOut
                : const Interval(.65, 1, curve: Curves.easeOut),
            builder: (context, shown, _) => shown <= 0
                ? const SizedBox.shrink()
                : CustomPaint(
                    painter: _GhostPainter(
                      song,
                      _tone.withValues(alpha: .2 * shown),
                      .7 + .3 * shown,
                    ),
                  ),
          ),
          ValueListenableBuilder(
            valueListenable: widget.stage.flying,
            // The stage draws a song that is on its way here.
            builder: (context, flying, child) {
              final here = widget.shown && !flying.contains(song.historyKey);
              return IgnorePointer(
                ignoring: !here,
                child: ExcludeFocus(
                  excluding: !here,
                  child: ExcludeSemantics(
                    excluding: !here,
                    child: Visibility.maintain(
                      visible: !flying.contains(song.historyKey),
                      child: child!,
                    ),
                  ),
                ),
              );
            },
            child: AnimatedScale(
              scale: widget.shown ? 1 : 0,
              duration: still
                  ? Duration.zero
                  : const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              child: button,
            ),
          ),
        ],
      ),
    );
  }
}

class _GhostPainter extends CustomPainter {
  _GhostPainter(this.song, this.color, this.scale);

  final RecognizedSong song;
  final Color color;
  final double scale;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
    placePath(
      softPath(song.outline.radii),
      size.width / 2,
      size.height / 2,
      size.shortestSide / 2 * scale,
      0,
    ),
    Paint()..color = color,
  );

  @override
  bool shouldRepaint(_GhostPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.scale != scale ||
      oldDelegate.song != song;
}
