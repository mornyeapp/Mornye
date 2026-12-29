import 'package:material_ui/material_ui.dart';

/// New words rise into the place of the old ones once those are gone.
class RecognitionWordSwap extends StatelessWidget {
  const RecognitionWordSwap({
    super.key,
    this.alignment = Alignment.topCenter,
    required this.child,
  });

  final AlignmentGeometry alignment;
  final Widget child;

  @override
  Widget build(BuildContext context) => MediaQuery.disableAnimationsOf(context)
      ? child
      : AnimatedSwitcher(
          duration: const Duration(milliseconds: 400),
          reverseDuration: const Duration(milliseconds: 120),
          switchInCurve: const Interval(.3, 1, curve: Curves.easeOutCubic),
          switchOutCurve: Curves.easeIn,
          layoutBuilder: (current, previous) =>
              Stack(alignment: alignment, children: [...previous, ?current]),
          transitionBuilder: (child, animation) {
            final arrives = child.key == this.child.key;
            return ExcludeSemantics(
              excluding: !arrives,
              child: AnimatedBuilder(
                animation: animation,
                child: child,
                builder: (context, child) => Opacity(
                  opacity: animation.value,
                  // Read out at once, not when it can be seen.
                  alwaysIncludeSemantics: true,
                  child: Transform.translate(
                    offset: Offset(
                      0,
                      (1 - animation.value) * (arrives ? 22 : -12),
                    ),
                    child: child,
                  ),
                ),
              ),
            );
          },
          child: child,
        );
}

/// The old page fades at once; what is on the new one comes in by itself.
class RecognitionPageSwap extends StatelessWidget {
  const RecognitionPageSwap({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => MediaQuery.disableAnimationsOf(context)
      ? child
      : AnimatedSwitcher(
          duration: const Duration(milliseconds: 1),
          reverseDuration: const Duration(milliseconds: 140),
          layoutBuilder: (current, previous) =>
              Stack(fit: StackFit.expand, children: [...previous, ?current]),
          transitionBuilder: (child, animation) {
            final arrives = child.key == this.child.key;
            return IgnorePointer(
              ignoring: !arrives,
              child: ExcludeSemantics(
                excluding: !arrives,
                child: FadeTransition(
                  opacity: arrives ? kAlwaysCompleteAnimation : animation,
                  child: child,
                ),
              ),
            );
          },
          child: child,
        );
}

/// The list of songs, which comes back where it was left.
class RecognitionWallScroll extends StatefulWidget {
  const RecognitionWallScroll({
    super.key,
    required this.offset,
    required this.onMoved,
    required this.slivers,
  });

  final double offset;
  final ValueChanged<double> onMoved;
  final List<Widget> slivers;

  @override
  State<RecognitionWallScroll> createState() => _RecognitionWallScrollState();
}

class _RecognitionWallScrollState extends State<RecognitionWallScroll> {
  late final _controller = ScrollController(initialScrollOffset: widget.offset);

  @override
  void initState() {
    super.initState();
    _controller.addListener(() => widget.onMoved(_controller.offset));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      CustomScrollView(controller: _controller, slivers: widget.slivers);
}
