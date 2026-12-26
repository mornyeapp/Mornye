import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mornye/screens/home_first/home_places.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';

/// What the first Home does with the page below it.
enum HomeFirstStage {
  /// The page is an ordinary Home.
  off,

  /// The page is kept back until it is known what to show.
  waiting,

  /// The nine places stand in for the page's sections.
  places,

  /// The places fly to the shelves and the page comes in around them.
  settling,
}

/// Shared by the page and the places above it: the page keeps its sections
/// back while the places show, and says where its covers are.
class HomeFirstController extends ChangeNotifier {
  /// With [hadMusic] the page had shelves last time, and shows at once.
  HomeFirstController({bool hadMusic = false}) : _asked = hadMusic {
    frame.addListener(_onFrame);
  }

  HomeFirstStage _stage = HomeFirstStage.off;
  HomeFirstStage get stage => _stage;
  set stage(HomeFirstStage stage) {
    if (_stage == stage) return;
    _stage = stage;
    notifyListeners();
  }

  /// Whether the page's own sections are kept back.
  bool get holds =>
      stage == HomeFirstStage.waiting || stage == HomeFirstStage.places;

  /// What the page found: true for nothing to show, null until it knows.
  bool? get bare => _bare;
  bool? _bare;
  set bare(bool? bare) {
    if (_bare == bare) return;
    _bare = bare;
    notifyListeners();
  }

  /// Whether the page has something of its own that must stay in reach, as a
  /// pin or the attached computer.
  bool get hasCards => _hasCards;
  bool _hasCards = false;
  set hasCards(bool hasCards) {
    if (_hasCards == hasCards) return;
    _hasCards = hasCards;
    notifyListeners();
  }

  /// Whether it is still open which Home this will be. The page waits for a
  /// moment, so its shortcuts do not show and go again.
  bool get unsure => _stage == HomeFirstStage.off && _bare == null && !_asked;
  bool _asked;

  /// The page has waited long enough for an answer.
  void showAnyway() {
    if (!unsure) return;
    _asked = true;
    notifyListeners();
  }

  /// Whether the shelves came while a folder was still being read; the page
  /// then says how that goes on.
  bool get reading => _reading;
  bool _reading = false;
  set reading(bool reading) {
    if (_reading == reading) return;
    _reading = reading;
    notifyListeners();
  }

  /// The places are gone without a flight, as with another style.
  void leave() {
    _stage = HomeFirstStage.off;
    _bare = null;
    _hasCards = false;
    _reading = false;
    places = null;
  }

  /// Ticks while something moves.
  final frame = ValueNotifier(0);

  // Until the places leave, only the painter can change. Keep the hidden
  // shelves listening for a stage change, not for every offer or ripple.
  final _flight = ValueNotifier(0);
  late final _shelves = Listenable.merge([this, _flight]);

  void _onFrame() {
    if (_stage == HomeFirstStage.settling) _flight.value++;
  }

  /// The places while they show or leave.
  HomePlaces? places;

  final _slots = <int, _HomeFirstCoverState>{};

  HomePlaceSlot? slot(int index) => _slots[index];

  /// How far the cover of shelf slot [index] has flown; 1 outside a flight.
  double flown(int index) => switch (stage) {
    HomeFirstStage.off => 1,
    HomeFirstStage.waiting || HomeFirstStage.places => 0,
    HomeFirstStage.settling =>
      places?.places[HomePlaces.slotOf.indexOf(index)].fly.value ?? 1,
  };

  /// Whether the shelf shows the cover of slot [index] itself.
  bool landed(int index) =>
      stage == HomeFirstStage.off ||
      stage == HomeFirstStage.settling &&
          (places?.places[HomePlaces.slotOf.indexOf(index)].landed ?? true) &&
          (_slots[index]?.arrived ?? true);

  /// Seconds since the page began to come in, null when it is all there.
  double? get entering => switch (stage) {
    HomeFirstStage.off => unsure ? 0 : null,
    // Reduced motion shows the page at once.
    HomeFirstStage.settling =>
      places?.still ?? true ? null : places?.sinceSettled,
    HomeFirstStage.waiting || HomeFirstStage.places => 0,
  };

  /// How far a section that waits for [delay] seconds has come in.
  double along(double delay) => switch (entering) {
    null => 1,
    final time => springAt(time - delay, stiffness: 110, damping: .84),
  };

  @override
  void dispose() {
    frame.dispose();
    _flight.dispose();
    super.dispose();
  }
}

/// Finds the [HomeFirstController] of the page around a widget.
class HomeFirstScope extends InheritedWidget {
  const HomeFirstScope({
    super.key,
    required this.controller,
    required super.child,
  });

  final HomeFirstController controller;

  static HomeFirstController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HomeFirstScope>()?.controller;

  @override
  bool updateShouldNotify(HomeFirstScope oldWidget) =>
      oldWidget.controller != controller;
}

/// A section of the page, which comes in once the places leave: the first
/// one from the side, the rest from below, one after another.
class HomeFirstEntrance extends StatelessWidget {
  const HomeFirstEntrance({
    super.key,
    required this.delay,
    this.sideways = false,
    required this.child,
  });

  /// How far a section has come in once nothing shows through it.
  static const opaqueFrom = .8;

  /// Seconds after the places leave.
  final double delay;
  final bool sideways;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final controller = HomeFirstScope.maybeOf(context);
    if (controller == null) return child;
    return ListenableBuilder(
      listenable: controller._shelves,
      child: child,
      builder: (context, child) {
        final along = controller.along(delay);
        final away = 1 - along;
        return ExcludeSemantics(
          excluding: controller.holds,
          child: TickerMode(
            enabled: !controller.holds,
            child: Opacity(
              opacity: (along / opaqueFrom).clamp(0.0, 1.0),
              child: Transform.translate(
                offset: sideways ? Offset(away * 130, 0) : Offset(0, away * 22),
                child: child,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A tile of a shelf that opens out of its cover when that lands.
class HomeFirstTile extends StatelessWidget {
  const HomeFirstTile({
    super.key,
    required this.slot,
    this.opens = true,
    required this.child,
  });

  /// Null for a tile no place turns into.
  final int? slot;

  /// Whether the tile widens from its start, where its cover is.
  final bool opens;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final controller = HomeFirstScope.maybeOf(context);
    final slot = this.slot;
    if (controller == null || slot == null) return child;
    return ListenableBuilder(
      listenable: controller._shelves,
      child: child,
      builder: (context, child) {
        final along = segment(controller.flown(slot), .8, .99);
        return ClipRect(
          clipBehavior: along == 1 || !opens ? Clip.none : Clip.hardEdge,
          clipper: _FromStart(along, Directionality.of(context)),
          child: Opacity(opacity: along, child: child),
        );
      },
    );
  }
}

class _FromStart extends CustomClipper<Rect> {
  const _FromStart(this.along, this.direction);

  final double along;
  final TextDirection direction;

  @override
  Rect getClip(Size size) {
    final width = size.width * mix(.4, 1, smooth(along));
    return Rect.fromLTWH(
      direction == TextDirection.ltr ? 0 : size.width - width,
      0,
      width,
      size.height,
    );
  }

  @override
  bool shouldReclip(_FromStart oldClipper) =>
      oldClipper.along != along || oldClipper.direction != direction;
}

/// The cover of a shelf slot. It stays out of sight until the place that
/// turns into it has landed.
class HomeFirstCover extends StatefulWidget {
  const HomeFirstCover({
    super.key,
    required this.slot,
    required this.radius,
    required this.art,
    required this.child,
  });

  /// Null for a cover no place turns into.
  final int? slot;
  final BorderRadius radius;

  /// What the cover shows, read when the places leave.
  final HomePlaceArt Function() art;
  final Widget child;

  @override
  State<HomeFirstCover> createState() => _HomeFirstCoverState();
}

class _HomeFirstCoverState extends State<HomeFirstCover>
    implements HomePlaceSlot {
  HomeFirstController? _controller;
  HomePlaceArt? _art;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final controller = HomeFirstScope.maybeOf(context);
    if (controller == _controller) return;
    _leave(widget.slot);
    _controller = controller;
    _enter();
  }

  @override
  void didUpdateWidget(HomeFirstCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.slot != widget.slot) {
      _leave(oldWidget.slot);
      _enter();
    }
    // Another song may take the slot before its cover is asked for.
    if (_art != null && widget.art().id != _art!.id) {
      _art!.dispose();
      _art = null;
    }
  }

  void _enter() {
    if (widget.slot case final slot?) _controller?._slots[slot] = this;
  }

  void _leave(int? slot) {
    if (slot != null && _controller?._slots[slot] == this) {
      _controller?._slots.remove(slot);
    }
  }

  @override
  void dispose() {
    _leave(widget.slot);
    _art?.dispose();
    super.dispose();
  }

  @override
  Rect? get rect {
    final box = mounted ? context.findRenderObject() : null;
    if (box is! RenderBox || !box.hasSize || !box.attached) return null;
    return MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
  }

  @override
  BorderRadius get radius => widget.radius;

  @override
  bool get arrived {
    if (!mounted) return true;
    final section = context.findAncestorWidgetOfExactType<HomeFirstEntrance>();
    final along = section == null ? 1 : _controller?.along(section.delay) ?? 1;
    return along >= HomeFirstEntrance.opaqueFrom;
  }

  @override
  HomePlaceArt get art => _art ??= widget.art()
    // A cached cover answers at once, maybe while the places are painted.
    ..load(
      createLocalImageConfiguration(context),
      () => scheduleMicrotask(() {
        if (mounted) _controller?.frame.value++;
      }),
    );

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final slot = widget.slot;
    if (controller == null || slot == null) return widget.child;
    return ListenableBuilder(
      listenable: controller._shelves,
      child: widget.child,
      builder: (context, child) =>
          Opacity(opacity: controller.landed(slot) ? 1 : 0, child: child),
    );
  }
}

/// Lays the places over the page's sections, from here to the bottom of the
/// screen, without taking any of the page's own room.
class HomeFirstSliver extends SingleChildRenderObjectWidget {
  const HomeFirstSliver({super.key, super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderHomeFirstSliver();
}

class _RenderHomeFirstSliver extends RenderSliverSingleBoxAdapter {
  @override
  void performLayout() {
    final child = this.child;
    if (child == null) {
      geometry = SliverGeometry.zero;
      return;
    }
    final room = constraints.remainingPaintExtent;
    child.layout(
      BoxConstraints.tightFor(width: constraints.crossAxisExtent, height: room),
    );
    geometry = SliverGeometry(
      paintExtent: room,
      layoutExtent: 0,
      maxPaintExtent: room,
      hitTestExtent: room,
    );
    (child.parentData! as SliverPhysicalParentData).paintOffset = Offset.zero;
  }

  @override
  double childMainAxisPosition(RenderBox child) => 0;
}

/// [area]'s box in the coordinates of [of].
Rect homeFirstRect(GlobalKey area, GlobalKey of) {
  final box = area.currentContext?.findRenderObject();
  final parent = of.currentContext?.findRenderObject();
  if (box is! RenderBox || parent is! RenderBox || !box.hasSize) {
    return Rect.zero;
  }
  return box.localToGlobal(Offset.zero) - parent.localToGlobal(Offset.zero) &
      box.size;
}
