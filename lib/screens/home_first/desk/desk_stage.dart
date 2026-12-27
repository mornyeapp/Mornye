import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:mornye/screens/home_first/home_first_scope.dart';
import 'package:mornye/screens/home_first/home_places.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart'
    show SoftShape;
import 'package:mornye/widgets/home_stage/home_stage.dart';
import 'package:mornye/widgets/home_stage/stage_layout.dart';

/// Home's stage while the first Home turns into it: a place becomes the
/// large picture, which widens out of its cover, and four become the strips.
class HomeFirstStageReveal extends StatefulWidget {
  const HomeFirstStageReveal({
    super.key,
    required this.picks,
    required this.art,
    required this.child,
  });

  final List<StagePick> picks;

  /// The cover a picture is known by.
  final HomePlaceArt Function(StagePick pick) art;
  final Widget child;

  /// The places that become a picture.
  static const slots = 5;

  @override
  State<HomeFirstStageReveal> createState() => _HomeFirstStageRevealState();
}

class _HomeFirstStageRevealState extends State<HomeFirstStageReveal> {
  HomeFirstController? _controller;
  late final _slots = [
    for (var index = 0; index < HomeFirstStageReveal.slots; index++)
      _StageSlot(this, index),
  ];

  /// When the page had come in as far as each picture landed.
  final _landed = <int, double>{};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final controller = HomeFirstScope.maybeOf(context);
    if (controller == _controller) return;
    _leave();
    _controller = controller;
    for (final slot in _slots) {
      controller?.enter(slot.index, slot);
    }
  }

  @override
  void didUpdateWidget(HomeFirstStageReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    for (final slot in _slots) {
      slot.refresh();
    }
  }

  void _leave() {
    for (final slot in _slots) {
      _controller?.exit(slot.index, slot);
    }
  }

  @override
  void dispose() {
    _leave();
    for (final slot in _slots) {
      slot.dispose();
    }
    super.dispose();
  }

  StageForm _formOf(double width) => StageForm.of(
    width,
    textScale: MediaQuery.textScalerOf(context).scale(16) / 16,
  );

  /// Every picture seen in a stage [width] wide, in its own coordinates.
  List<Rect> _pictures(double width) {
    if (widget.picks.isEmpty) return const [];
    final form = _formOf(width);
    final mirrored = Directionality.of(context) == TextDirection.rtl;
    return [
      for (final place in form.places(0, widget.picks.length, width))
        if (place.width > 0)
          Rect.fromLTWH(
            mirrored ? width - place.start - place.width : place.start,
            0,
            place.width,
            form.height,
          ),
    ];
  }

  /// The cover inside picture [index], and its outline where that is no box.
  (Rect, SoftShape?) _cover(int index, Rect picture, double width) {
    final form = _formOf(width);
    final pick = widget.picks[index];
    if (index > 0 || form.over && pick.whole) return (picture, null);
    final mirrored = Directionality.of(context) == TextDirection.rtl;
    Rect placed(Rect rect) => mirrored
        ? Rect.fromLTRB(
            picture.right - rect.right,
            rect.top,
            picture.right - rect.left,
            rect.bottom,
          )
        : rect.shift(picture.topLeft);
    final height = form.height;
    if (pick.whole) {
      final side = math.min(height, picture.width);
      return (placed(Rect.fromLTWH(0, 0, side, height)), null);
    }
    final main = stagePieces.first;
    final reach = form.over
        ? math.min(math.max(picture.width, height), height * 1.2)
        : height;
    final across = form.over ? math.max(picture.width, reach) : reach;
    return (
      placed(
        Rect.fromCircle(
          center: Offset(
            main.x * across,
            (height - reach) / 2 + main.y * reach,
          ),
          radius: main.radius * reach * (form.over ? 1 : 1.12),
        ),
      ),
      pick.heart ? SoftShape.heart : main.shape,
    );
  }

  /// How far picture [index] has opened since its place landed.
  double _opened(int index) {
    final controller = _controller!;
    final now = controller.entering;
    if (now == null) return 1;
    if (index >= HomeFirstStageReveal.slots) return controller.along(.7);
    // The last few pixels of a flight are too slow to wait for.
    if (controller.flown(index) < .985 || !_slots[index].arrived) return 0;
    final since = _landed.putIfAbsent(index, () => now);
    return springAt(now - since + .02, stiffness: 90, damping: .9);
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) return widget.child;
    return ListenableBuilder(
      listenable: controller.shelves,
      child: widget.child,
      builder: (context, child) {
        final open =
            controller.stage == HomeFirstStage.off &&
            controller.entering == null;
        if (open) _landed.clear();
        return ClipPath(
          clipBehavior: open ? Clip.none : Clip.antiAlias,
          clipper: open ? null : _Reveal(this),
          child: child,
        );
      },
    );
  }
}

/// Shows of the stage only the pictures that have landed.
class _Reveal extends CustomClipper<Path> {
  _Reveal(this.state);

  final _HomeFirstStageRevealState state;

  @override
  Path getClip(Size size) {
    final path = Path();
    final form = state._formOf(size.width);
    final mirrored = Directionality.of(state.context) == TextDirection.rtl;
    for (final (index, picture) in state._pictures(size.width).indexed) {
      final opened = state._opened(index).clamp(0.0, 1.0);
      if (opened == 0) continue;
      final whole = RRect.fromRectAndRadius(
        picture,
        Radius.circular(math.min(StageForm.corner, picture.width / 2)),
      );
      if (index > 0) {
        path.addRRect(
          index < HomeFirstStageReveal.slots
              ? whole
              : whole.deflate(picture.width / 2 * (1 - opened)),
        );
        continue;
      }
      final (cover, shape) = state._cover(index, picture, size.width);
      final start = RRect.fromRectAndRadius(
        cover,
        Radius.circular(
          shape == null ? StageForm.corner : cover.shortestSide / 2,
        ),
      );
      path.addRRect(RRect.lerp(start, whole, opened)!);
      // Play hangs out of the picture, and grows in its notch last.
      final edge = form.frontEnd(0, state.widget.picks.length, size.width);
      final across = edge - form.playInset;
      final grown = smooth(segment(opened, .55, 1));
      if (grown > 0) {
        path.addOval(
          Rect.fromCircle(
            center: Offset(
              mirrored ? size.width - across : across,
              form.playTop,
            ),
            radius: (form.playRadius + 6) * grown,
          ),
        );
      }
    }
    return path;
  }

  @override
  bool shouldReclip(_Reveal oldClipper) => true;
}

/// A picture of the stage as a place to fly to.
class _StageSlot implements HomePlaceSlot {
  _StageSlot(this.state, this.index);

  final _HomeFirstStageRevealState state;
  final int index;
  HomePlaceArt? _art;

  (Rect, SoftShape?)? get _cover {
    final box = state.mounted ? state.context.findRenderObject() : null;
    if (box is! RenderBox || !box.hasSize || !box.attached) return null;
    final width = box.size.width;
    final pictures = state._pictures(width);
    if (index >= pictures.length) return null;
    final (rect, shape) = state._cover(index, pictures[index], width);
    return (MatrixUtils.transformRect(box.getTransformTo(null), rect), shape);
  }

  @override
  Rect? get rect => _cover?.$1;

  @override
  SoftShape? get shape => _cover?.$2;

  @override
  BorderRadius get radius {
    const corner = Radius.circular(StageForm.corner);
    final pick = state.widget.picks.elementAtOrNull(index);
    final box = state.context.findRenderObject();
    final beside =
        index == 0 &&
        (pick?.whole ?? false) &&
        box is RenderBox &&
        !state._formOf(box.size.width).over;
    if (!beside) return const BorderRadius.all(corner);
    // The large picture goes on beside its cover.
    return Directionality.of(state.context) == TextDirection.rtl
        ? const BorderRadius.horizontal(right: corner)
        : const BorderRadius.horizontal(left: corner);
  }

  @override
  bool get arrived =>
      !state.mounted || HomeFirstEntrance.arrivedAround(state.context);

  /// Several covers and words may lie where the one cover lands.
  @override
  bool get dissolves => true;

  void refresh() {
    final pick = state.widget.picks.elementAtOrNull(index);
    if (_art != null && _art!.id != pick?.id) dispose();
  }

  @override
  HomePlaceArt? get art {
    final pick = state.widget.picks.elementAtOrNull(index);
    if (pick == null || !state.mounted) return null;
    return _art ??= state.widget.art(pick)
      ..load(
        createLocalImageConfiguration(state.context),
        () => scheduleMicrotask(() {
          if (state.mounted) state._controller?.frame.value++;
        }),
      );
  }

  void dispose() {
    _art?.dispose();
    _art = null;
  }
}
