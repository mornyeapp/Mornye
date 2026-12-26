import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';

/// A page's order and its tools in one row, search first among them. The
/// search field opens out of that tool across the whole row and closes back
/// into it, so nothing around the row moves.
class SearchToolsRow extends StatefulWidget {
  const SearchToolsRow({
    super.key,
    required this.searching,
    this.start,
    required this.tools,
    this.searchTool,
    required this.field,
  });

  final bool searching;
  final Widget? start;
  final Widget tools;

  /// The run of tools that search leads, where [tools] holds more before it.
  final BuildContext? Function()? searchTool;

  /// Only built while it shows.
  final WidgetBuilder field;

  /// The field's height, which the row keeps while it is closed.
  static const height = 56.0;

  @override
  State<SearchToolsRow> createState() => _SearchToolsRowState();
}

class _SearchToolsRowState extends State<SearchToolsRow>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    value: widget.searching ? 1 : 0,
  );
  CurvedAnimation? _open;
  final _tools = GlobalKey();

  /// Where the search tool is in the row.
  Rect? _origin;

  @override
  void didUpdateWidget(SearchToolsRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.searching == widget.searching) return;
    // The new tools are not built yet, the old ones still stand.
    if (widget.searching) _origin = _toolPlace(oldWidget.searchTool?.call());
    final motion = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    _open?.dispose();
    _open = CurvedAnimation(
      parent: _controller,
      curve: motion.curve,
      reverseCurve: motion.curve.flipped,
    );
    if (motion.duration == Duration.zero) {
      _controller.value = widget.searching ? 1 : 0;
      return;
    }
    _controller.duration = motion.duration;
    widget.searching ? _controller.forward() : _controller.reverse();
  }

  Rect? _toolPlace(BuildContext? run) {
    final row = context.findRenderObject();
    final tools = (run != null && run.mounted ? run : _tools.currentContext)
        ?.findRenderObject();
    if (row is! RenderBox || tools is! RenderBox || !tools.hasSize) return null;
    final place = tools.localToGlobal(Offset.zero, ancestor: row) & tools.size;
    const side = 46.0;
    return Rect.fromLTWH(
      Directionality.of(context) == TextDirection.rtl
          ? place.right - side
          : place.left,
      place.center.dy - side / 2,
      side,
      side,
    );
  }

  @override
  void dispose() {
    _open?.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final start = widget.start;
    final row = Row(
      children: [
        Expanded(
          child: start == null
              ? const SizedBox.shrink()
              : Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: start,
                ),
        ),
        KeyedSubtree(key: _tools, child: widget.tools),
      ],
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: SearchToolsRow.height),
      child: AnimatedBuilder(
        animation: _controller,
        child: row,
        builder: (context, row) {
          final open = _open?.value ?? _controller.value;
          final left = (1 - _controller.value / 0.45).clamp(0.0, 1.0);
          return Stack(
            alignment: Alignment.center,
            children: [
              IgnorePointer(
                ignoring: widget.searching,
                child: ExcludeFocus(
                  excluding: widget.searching,
                  child: ExcludeSemantics(
                    excluding: widget.searching,
                    child: Opacity(opacity: left, child: row),
                  ),
                ),
              ),
              if (widget.searching || _controller.value > 0)
                Opacity(
                  opacity: (_controller.value / 0.2).clamp(0.0, 1.0),
                  child: ClipRRect(
                    clipper: _OutOfTool(_origin, open),
                    child: widget.field(context),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// The part of the field that shows as it opens from its tool at [origin].
class _OutOfTool extends CustomClipper<RRect> {
  const _OutOfTool(this.origin, this.open);

  final Rect? origin;
  final double open;

  @override
  RRect getClip(Size size) {
    final whole = Offset.zero & size;
    final from = origin;
    final shown = from == null || open >= 1
        ? whole
        : Rect.lerp(from, whole, open.clamp(0.0, 1.0))!;
    return RRect.fromRectAndRadius(shown, Radius.circular(shown.height / 2));
  }

  @override
  bool shouldReclip(_OutOfTool oldClipper) =>
      oldClipper.open != open || oldClipper.origin != origin;
}
