import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;

/// Eases a row's content aside when its selection check comes or goes, so
/// the rows make room for the check instead of jumping by its [width].
///
/// Only the Material style moves it, at every size but TV, and not under
/// reduced motion; elsewhere [child] is built as it is. Paint only: the row
/// takes its new layout at once and is drawn from where it stood, the check
/// sliding in from the start edge. Nothing ticks at rest.
class SelectionShift extends StatefulWidget {
  const SelectionShift({
    super.key,
    required this.selecting,
    required this.width,
    required this.child,
  });

  /// Whether the row shows its check.
  final bool selecting;

  /// The check and its gap: how far the content moves.
  final double width;

  final Widget child;

  @override
  State<SelectionShift> createState() => _SelectionShiftState();
}

class _SelectionShiftState extends State<SelectionShift>
    with SingleTickerProviderStateMixin {
  /// Made on the first change, so a row never toggled has no ticker.
  AnimationController? _controller;
  Curve _curve = Curves.linear;

  /// Where the content is drawn when the move starts, toward the end edge.
  double _from = 0;

  double get _shift {
    final controller = _controller;
    if (controller == null || !controller.isAnimating) return 0;
    return _from * (1 - _curve.transform(controller.value));
  }

  @override
  void didUpdateWidget(covariant SelectionShift oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selecting == widget.selecting) return;
    final motion = AppMotion.surface(context);
    if (!materialRefreshedLayout(context) || motion.duration == Duration.zero) {
      _controller?.value = 1;
      return;
    }
    // From where it is drawn now, so a quick second toggle never jumps.
    final from = _shift + (widget.selecting ? -widget.width : widget.width);
    final controller = _controller ??= AnimationController(vsync: this);
    _from = from;
    _curve = motion.curve;
    controller
      ..duration = motion.duration
      ..forward(from: 0);
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!materialRefreshedLayout(context)) return widget.child;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return AnimatedBuilder(
      animation: _controller ?? kAlwaysCompleteAnimation,
      builder: (context, child) => Transform.translate(
        offset: Offset(rtl ? -_shift : _shift, 0),
        child: child,
      ),
      child: widget.child,
    );
  }
}
