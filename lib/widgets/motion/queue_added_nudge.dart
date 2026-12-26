import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/music_player_provider.dart'
    show queueAddedByHand;
import 'package:mornye/theme/app_motion.dart' show MotionPace;
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/repainting_scale_transition.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;

/// Lifts [child], the mini player's whole cover with its clip and corners,
/// and settles it once each time songs are put in the queue by hand (Play
/// next, Add to queue): the player says it took them as the menu closes.
///
/// Wrap it outside every clip of the cover's resting size. At rest the
/// scale is exactly 1, so the cover's rect, and a Hero flight from it, are
/// as without it. Only the Material style, at every size but TV, following
/// Animation speed; reduced motion keeps it still. Nothing ticks at rest.
class QueueAddedNudge extends StatefulWidget {
  const QueueAddedNudge({super.key, required this.child});

  /// How high the cover rises; a 44 dp cover then grows about 3 dp a side.
  static const peak = 1.14;

  /// The rise and settle at Animation speed 1: slower than a badge's, so a
  /// cover several times its size still reads as pushed.
  static const length = Duration(milliseconds: 420);

  final Widget child;

  @override
  State<QueueAddedNudge> createState() => _QueueAddedNudgeState();
}

class _QueueAddedNudgeState extends State<QueueAddedNudge>
    with SingleTickerProviderStateMixin {
  static final _scale = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(
        begin: 1.0,
        end: QueueAddedNudge.peak,
      ).chain(CurveTween(curve: Curves.easeOutCubic)),
      weight: 35,
    ),
    // Settles just past rest and back, as a pushed thing does.
    TweenSequenceItem(
      tween: Tween(
        begin: QueueAddedNudge.peak,
        end: 1.0,
      ).chain(CurveTween(curve: Curves.easeOutBack)),
      weight: 65,
    ),
  ]);

  AnimationController? _controller;
  Animation<double>? _bump;
  bool _listening = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active =
        TickerMode.valuesOf(context).enabled &&
        MaterialMotionScope.allows(context, MaterialMotionTier.mid) &&
        materialRefreshedLayout(context);
    if (active == _listening) return;
    _listening = active;
    if (active) {
      final controller = _controller ??= AnimationController(
        vsync: this,
        value: 1,
      );
      _bump ??= _scale.animate(controller);
      queueAddedByHand.addListener(_added);
    } else {
      queueAddedByHand.removeListener(_added);
      _controller?.value = 1;
    }
  }

  void _added() {
    final length = MotionPace.duration(QueueAddedNudge.length);
    if (length == Duration.zero) return;
    _controller!
      ..duration = length
      ..forward(from: 0);
  }

  @override
  void dispose() {
    if (_listening) queueAddedByHand.removeListener(_added);
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!materialRefreshedLayout(context)) return widget.child;
    return RepaintingScaleTransition(
      scale: _bump ?? kAlwaysCompleteAnimation,
      child: widget.child,
    );
  }
}
