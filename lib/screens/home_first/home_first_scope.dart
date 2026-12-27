import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:mornye/screens/home_first/home_places.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart'
    show SoftShape;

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
  late final shelves = Listenable.merge([this, _flight]);

  void _onFrame() {
    if (_stage == HomeFirstStage.settling) _flight.value++;
  }

  /// The places while they show or leave.
  HomePlaces? places;

  final _slots = <int, HomePlaceSlot>{};

  HomePlaceSlot? slot(int index) => _slots[index];

  /// The slots there are, in their order.
  List<int> get slots => _slots.keys.toList()..sort();

  void enter(int index, HomePlaceSlot slot) => _slots[index] = slot;

  void exit(int index, HomePlaceSlot slot) {
    if (_slots[index] == slot) _slots.remove(index);
  }

  /// The place that becomes slot [index], null for a cover that none does.
  HomePlace? _placeOf(int index) {
    final at = places?.slotOf.indexOf(index) ?? -1;
    return at < 0 ? null : places!.places[at];
  }

  /// How far the cover of shelf slot [index] has flown; 1 outside a flight.
  double flown(int index) => switch (stage) {
    HomeFirstStage.off => 1,
    HomeFirstStage.waiting || HomeFirstStage.places => 0,
    HomeFirstStage.settling => _placeOf(index)?.fly.value ?? 1,
  };

  /// Whether the shelf shows the cover of slot [index] itself.
  bool landed(int index) =>
      stage == HomeFirstStage.off ||
      stage == HomeFirstStage.settling &&
          (_placeOf(index)?.landed ?? true) &&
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

/// How far what waits for [delay] seconds has come in with the page.
class HomeFirstArrival extends Animation<double> {
  HomeFirstArrival(this.controller, this.delay);

  final HomeFirstController controller;
  final double delay;

  @override
  double get value => controller.along(delay);

  @override
  AnimationStatus get status => controller.entering == null
      ? AnimationStatus.completed
      : AnimationStatus.forward;

  @override
  void addListener(VoidCallback listener) =>
      controller.shelves.addListener(listener);

  @override
  void removeListener(VoidCallback listener) =>
      controller.shelves.removeListener(listener);

  // The value alone is drawn; nobody waits for its end.
  @override
  void addStatusListener(AnimationStatusListener listener) {}

  @override
  void removeStatusListener(AnimationStatusListener listener) {}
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
    this.opensItself = false,
    required this.child,
  });

  /// How far a section has come in once nothing shows through it.
  static const opaqueFrom = .8;

  /// Seconds after the places leave.
  final double delay;
  final bool sideways;

  /// Whether [child] shows itself part by part, as a computer's stage does.
  final bool opensItself;
  final Widget child;

  /// Whether the section around [context] has come in.
  static bool arrivedAround(BuildContext context) {
    final section = context.findAncestorWidgetOfExactType<HomeFirstEntrance>();
    final scope = context.getInheritedWidgetOfExactType<HomeFirstScope>();
    if (section == null || section.opensItself || scope == null) return true;
    return scope.controller.along(section.delay) >= opaqueFrom;
  }

  @override
  Widget build(BuildContext context) {
    final controller = HomeFirstScope.maybeOf(context);
    if (controller == null) return child;
    return ListenableBuilder(
      listenable: controller.shelves,
      child: child,
      builder: (context, child) {
        final along = opensItself ? 1.0 : controller.along(delay);
        final away = 1 - along;
        final held = controller.holds;
        return ExcludeSemantics(
          excluding: held,
          child: ExcludeFocus(
            excluding: held,
            child: IgnorePointer(
              ignoring: held,
              child: TickerMode(
                enabled: !held,
                child: Opacity(
                  opacity: (along / opaqueFrom).clamp(0.0, 1.0),
                  child: Transform.translate(
                    offset: sideways
                        ? Offset(away * 130, 0)
                        : Offset(0, away * 22),
                    child: child,
                  ),
                ),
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
      listenable: controller.shelves,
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
    if (widget.slot case final slot?) _controller?.enter(slot, this);
  }

  void _leave(int? slot) {
    if (slot != null) _controller?.exit(slot, this);
  }

  @override
  void dispose() {
    _leave(widget.slot);
    _art?.dispose();
    super.dispose();
  }

  @override
  Rect? get rect => mounted ? homeFirstScreenRect(context) : null;

  @override
  BorderRadius get radius => widget.radius;

  @override
  SoftShape? get shape => null;

  @override
  bool get dissolves => false;

  @override
  bool get arrived => !mounted || HomeFirstEntrance.arrivedAround(context);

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
      listenable: controller.shelves,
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

/// Where the widget of [context] is on the screen, null before its layout.
Rect? homeFirstScreenRect(BuildContext context) {
  final box = context.findRenderObject();
  if (box is! RenderBox || !box.hasSize || !box.attached) return null;
  return MatrixUtils.transformRect(
    box.getTransformTo(null),
    Offset.zero & box.size,
  );
}

/// [rect] of the screen in the coordinates of [of]: the interface may be
/// scaled, so its size has to follow too.
Rect homeFirstLocal(Rect rect, GlobalKey of) {
  final box = of.currentContext?.findRenderObject();
  return box is RenderBox && box.attached
      ? Rect.fromPoints(
          box.globalToLocal(rect.topLeft),
          box.globalToLocal(rect.bottomRight),
        )
      : rect;
}

/// [area]'s box in the coordinates of [of].
Rect homeFirstRect(GlobalKey area, GlobalKey of) {
  final box = area.currentContext?.findRenderObject();
  final parent = of.currentContext?.findRenderObject();
  if (box is! RenderBox || parent is! RenderBox || !box.hasSize) {
    return Rect.zero;
  }
  return parent.globalToLocal(box.localToGlobal(Offset.zero)) & box.size;
}
