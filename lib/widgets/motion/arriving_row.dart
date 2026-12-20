import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;

/// The room a row opens or closes in a list, by Animation speed: long
/// enough for an eye to follow the rows around it move, none under reduced
/// motion.
AppMotionSpec rowRoomMotion(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context)
    ? const AppMotionSpec(Duration.zero, Curves.linear)
    : AppMotionSpec(
        MotionPace.duration(const Duration(milliseconds: 350)),
        Curves.fastOutSlowIn,
      );

/// A row that just joined an open list, as a song put in the queue: it
/// opens its room from nothing while it fades in, so the rows after it
/// slide down to make way instead of jumping.
///
/// Plays once, when [arrived] is true on the first build; a row built as
/// the list scrolls passes false. Only the Material style, at every size
/// but TV, and not under reduced motion; elsewhere [child] is as it is.
/// Nothing ticks at rest.
class ArrivingRow extends StatefulWidget {
  const ArrivingRow({super.key, required this.arrived, required this.child});

  final bool arrived;
  final Widget child;

  @override
  State<ArrivingRow> createState() => _ArrivingRowState();
}

class _ArrivingRowState extends State<ArrivingRow>
    with SingleTickerProviderStateMixin {
  static const _still = AppMotionSpec(Duration.zero, Curves.linear);

  AnimationController? _controller;
  Animation<double>? _room;
  Animation<double>? _fade;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_controller != null || !widget.arrived) return;
    if (!materialRefreshedLayout(context)) return;
    final room = rowRoomMotion(context);
    final fade = AppMotion.effects(context, _still);
    if (room.duration == Duration.zero) return;
    final length = room.duration > fade.duration
        ? room.duration
        : fade.duration;
    double part(Duration duration) =>
        duration.inMicroseconds / length.inMicroseconds;
    final controller = _controller = AnimationController(
      vsync: this,
      duration: length,
    )..addStatusListener(_onStatus);
    _room = CurvedAnimation(
      parent: controller,
      curve: Interval(0, part(room.duration), curve: room.curve),
    );
    _fade = CurvedAnimation(
      parent: controller,
      curve: Interval(0, part(fade.duration), curve: fade.curve),
    );
    controller.forward();
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && mounted) {
      setState(() {
        _room = null;
        _fade = null;
      });
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final room = _room;
    final fade = _fade;
    if (room == null || fade == null) return widget.child;
    return SizeTransition(
      sizeFactor: room,
      alignment: AlignmentDirectional.topStart,
      child: FadeTransition(opacity: fade, child: widget.child),
    );
  }
}
