import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/soft_cover_path.dart';

/// A cover that [CoverRestack] carries to where the next page shows it.
class RestackCover extends SingleChildRenderObjectWidget {
  const RestackCover({
    super.key,
    required this.names,
    this.radius = 0,
    this.outline,
    this.index,
    this.onArrived,
    required super.child,
  });

  /// What the cover stands for, from its own name to the widest: a song,
  /// its album, its picture, its artist. A cover goes where the first name
  /// both have in common is. Only asked for as a move begins.
  final List<String> Function() names;

  /// The corners it is cut to, or the [outline] in their place.
  final double radius;
  final SoftOutline? outline;

  /// Its place in a grid that can change size around it.
  final int? index;

  /// Runs as the cover takes over from the copy that came here.
  final VoidCallback? onArrived;

  @override
  RenderRestackCover createRenderObject(BuildContext context) =>
      RenderRestackCover(
        CoverRestack._maybeOf(context),
        namesOf: names,
        radius: radius,
        outline: outline,
        index: index,
        onArrived: onArrived,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    RenderRestackCover renderObject,
  ) => renderObject
    .._names = null
    ..namesOf = names
    ..radius = radius
    ..outline = outline
    ..index = index
    ..onArrived = onArrived;
}

class RenderRestackCover extends RenderProxyBox {
  RenderRestackCover(
    this._restack, {
    required this.namesOf,
    required this.radius,
    required this.outline,
    required this.index,
    required this.onArrived,
  });

  final CoverRestackState? _restack;
  List<String> Function() namesOf;

  // Splitting artist and genre tags once is enough while the page waits
  // for a new order. A row reused for another song drops its old names.
  List<String>? _names;
  List<String> get names => _names ??= namesOf();
  double radius;
  SoftOutline? outline;
  int? index;
  VoidCallback? onArrived;

  /// Whether a copy of the cover is on its way here, which it leaves the
  /// place to.
  bool get away => _away;
  bool _away = false;
  set away(bool value) {
    if (value == _away) return;
    _away = value;
    if (!attached) return;
    markNeedsPaint();
    if (!value) onArrived?.call();
  }

  /// The picture shown now, or null while there is none.
  ui.Image? get picture {
    ui.Image? found;
    void visit(RenderObject object) {
      if (object is RenderImage) found = object.image ?? found;
      object.visitChildren(visit);
    }

    visitChildren(visit);
    return found;
  }

  /// Where the cover is on [canvas], or null while it has no place there.
  Rect? placeOn(RenderBox canvas) {
    if (!attached || !hasSize || !canvas.attached) return null;
    final place = MatrixUtils.transformRect(
      getTransformTo(canvas),
      Offset.zero & size,
    );
    // A row kept for later is nowhere.
    return place.isFinite ? place : null;
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _restack?._covers.add(this);
  }

  @override
  void detach() {
    _names = null;
    _restack?._covers.remove(this);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!_away) super.paint(context, offset);
  }
}

/// Pages of covers that are one pile: when a control shows them another
/// way, by album, in another order or at another size, the [RestackCover]s
/// on screen travel to where they are shown next instead of being swapped.
///
/// [CoverRestackState.run] makes the change. Reduced motion makes it at
/// once.
class CoverRestack extends StatefulWidget {
  const CoverRestack({super.key, required this.child});

  final Widget child;

  static CoverRestackState? _maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_CoverRestackScope>()?.state;

  @override
  State<CoverRestack> createState() => CoverRestackState();
}

class _CoverRestackScope extends InheritedWidget {
  const _CoverRestackScope({required this.state, required super.child});

  final CoverRestackState state;

  @override
  bool updateShouldNotify(_CoverRestackScope oldWidget) => false;
}

enum _Phase { rest, leaving, waiting, flying }

typedef _Shown = (RenderRestackCover, Rect);

/// A cover as it was on screen when a change began.
class _Held {
  _Held(
    this.image,
    this.place,
    this.corner,
    this.outline,
    this.names, {
    this.below,
    this.opacity = 1,
  }) : shader = _coverShader(image);

  final ui.Image image;
  final ui.ImageShader shader;
  final Rect place;
  final double corner;
  final SoftOutline? outline;
  final List<String> names;
  final _Below? below;
  final double opacity;

  void dispose() {
    below?.dispose();
    shader.dispose();
    image.dispose();
  }
}

/// The part of the old picture still visible at an interrupted dissolve.
/// Its share reaches zero before the next picture starts coming in.
class _Below {
  _Below(this.image, this.share) : shader = _coverShader(image);

  final ui.Image image;
  final ui.ImageShader shader;
  final double share;

  _Below? copy([double remaining = 1]) =>
      remaining <= 0 ? null : _Below(image.clone(), share * remaining);

  void dispose() {
    shader.dispose();
    image.dispose();
  }
}

/// [image] filling one unit square, cut to its middle.
ui.ImageShader _coverShader(ui.Image image) {
  final w = image.width.toDouble();
  final h = image.height.toDouble();
  final scale = 1 / math.max(1, math.min(w, h));
  final fit = Matrix4.identity()
    ..translateByDouble((1 - w * scale) / 2, (1 - h * scale) / 2, 0, 1)
    ..scaleByDouble(scale, scale, 1, 1);
  return ui.ImageShader(
    image,
    TileMode.clamp,
    TileMode.clamp,
    fit.storage,
    filterQuality: FilterQuality.medium,
  );
}

enum _Part {
  /// Goes to a cover of the new page.
  main,

  /// Goes there too, under the main one.
  under,

  /// Has no place on the new page.
  gone,

  /// Was not on the old one.
  fresh,
}

class _Flight {
  _Flight(
    this.part,
    this.image, {
    this.below,
    this.fromOpacity = 1,
    required this.from,
    required this.fromCorner,
    this.fromOutline,
    this.target,
    required this.to,
    this.names = const [],
    this.delay = 0,
  }) : shader = _coverShader(image);

  final _Part part;
  final _Below? below;
  final ui.Image image;
  final ui.ImageShader shader;
  final Rect from;
  final double fromOpacity;
  final double fromCorner;
  final SoftOutline? fromOutline;
  final RenderRestackCover? target;
  final List<String> names;
  final double delay;

  /// The last place seen of the target, which may scroll meanwhile.
  Rect to;

  /// The target's own picture, which takes over on the way.
  ui.Image? arriving;
  ui.ImageShader? arrivingShader;
  double availableAt = 0;
  bool _samePicture = false;

  /// Seconds since it arrived, or null on its way.
  double? landed;

  void takeArriving(double now) {
    if (arriving != null || _samePicture || part != _Part.main) return;
    final picture = target?.picture;
    if (picture == null) return;
    // Reordering, or a pair of songs on the same album, often keeps the
    // decoded picture. No second shader or second draw for the same pixels.
    if (picture.isCloneOf(image)) {
      _samePicture = true;
      return;
    }
    arriving = picture.clone();
    arrivingShader = _coverShader(arriving!);
    availableAt = now;
  }

  void dispose() {
    below?.dispose();
    shader.dispose();
    image.dispose();
    arrivingShader?.dispose();
    arriving?.dispose();
  }
}

class CoverRestackState extends State<CoverRestack>
    with TickerProviderStateMixin {
  /// The words and controls around the covers fade out in this.
  static const _leaveSeconds = 0.09;

  /// Calm: a cover passes its place by a hair and is home in half a second.
  static final _spring = SpringSimulation(
    SpringDescription.withDampingRatio(mass: 1, stiffness: 150, ratio: 0.84),
    0,
    1,
    0,
    tolerance: const Tolerance(distance: 0.002, velocity: 0.02),
  );

  /// The last cover starts this long after the first.
  static const _spread = 0.13;

  /// A landed copy fades off the cover under it in this.
  static const _handOver = 0.1;

  /// A copy whose cover still loads waits for it this long at most.
  static const _longestStay = 1.2;

  final _covers = <RenderRestackCover>{};
  late final _page = AnimationController(vsync: this, value: 1);
  final _repaint = ValueNotifier<int>(0);
  Ticker? _ticker;
  Duration _last = Duration.zero;
  MaterialMotionTier _motion = MaterialMotionTier.low;

  _Phase _phase = _Phase.rest;
  double _time = 0;
  double _patience = 0;

  /// Whether the change has been laid out once.
  bool _changed = false;
  bool _expectsChange = false;
  List<(String?, int, int)> _before = const [];
  VoidCallback? _change;
  VoidCallback? _laidOut;
  var _held = <_Held>[];
  Offset _heldFrom = Offset.zero;
  var _flights = <_Flight>[];

  /// Whether covers are on their way.
  bool get isRunning => _phase != _Phase.rest;

  /// Runs [change], after which the page shows its covers another way, and
  /// moves them there. The words fade out first unless [leave] is false.
  ///
  /// With [expectsChange] the covers stay up until others are laid out, as
  /// after a new order the database answers later, but no longer than
  /// [patience]. [laidOut] runs once the change has its first layout, to
  /// put the page's scroll in place.
  void run(
    VoidCallback change, {
    bool leave = true,
    bool expectsChange = false,
    Duration patience = const Duration(milliseconds: 260),
    VoidCallback? laidOut,
  }) {
    // A lighter change leaves the covers in the list. Taps and the scroll
    // anchor can follow the new layout straight away.
    if (!mounted || !_motion.atLeast(MaterialMotionTier.high)) {
      if (mounted && isRunning) _finish();
      change();
      _afterLayout(laidOut);
      // A second selection during the fade should not dim the page again.
      if (mounted && _motion == MaterialMotionTier.mid && !_page.isAnimating) {
        final fade = AppMotion.effectsFast(
          context,
          const AppMotionSpec(Duration.zero, Curves.linear),
        );
        _page.value = .8;
        _page.animateTo(1, duration: fade.duration, curve: fade.curve);
      }
      return;
    }
    if (_phase != _Phase.leaving) {
      final shown = _visible();
      _before = [
        for (final (cover, place) in shown)
          (cover.names.firstOrNull, place.left.round(), place.width.round()),
      ];
      // While waiting the page is transparent. Only the held covers show,
      // even if the next grid has already been laid out underneath them.
      if (_phase != _Phase.waiting) _hold(shown);
      _phase = _Phase.leaving;
    }
    _change = change;
    _expectsChange = expectsChange;
    _laidOut = laidOut;
    _patience = patience.inMicroseconds / Duration.microsecondsPerSecond;
    if (!leave) _page.value = 0;
    final ticker = _ticker ??= createTicker(_onTick);
    if (!ticker.isActive) {
      _last = Duration.zero;
      ticker.start();
    }
    if (!leave) _makeChange();
    setState(() {});
  }

  RenderBox? get _canvas {
    final box = context.findRenderObject();
    return box is RenderBox && box.hasSize ? box : null;
  }

  Offset get _origin => _canvas?.localToGlobal(Offset.zero) ?? Offset.zero;

  /// How far the page has moved on the screen since the covers were taken,
  /// as when a header above it closes: they stay where they were seen.
  Offset get _drift => _heldFrom - _origin;

  /// The covers on screen with their places, in reading order.
  List<_Shown> _visible() {
    final canvas = _canvas;
    if (canvas == null) return const [];
    final bounds = Offset.zero & canvas.size;
    final shown = <_Shown>[];
    for (final cover in _covers) {
      final place = cover.placeOn(canvas);
      if (place != null && !place.isEmpty && place.overlaps(bounds)) {
        shown.add((cover, place));
      }
    }
    shown.sort((a, b) {
      final row = (a.$2.top - b.$2.top);
      return row.abs() > 4 ? row.sign.toInt() : a.$2.left.compareTo(b.$2.left);
    });
    return shown;
  }

  /// The place in its grid of the cover nearest to [point] on the screen.
  int? nearestIndex(Offset point) {
    final canvas = _canvas;
    if (canvas == null) return null;
    final at = canvas.globalToLocal(point);
    double far(Rect place) => (place.center - at).distanceSquared;
    ({int index, double far})? nearest;
    for (final (cover, place) in _visible()) {
      final index = cover.index;
      if (index == null || nearest != null && far(place) >= nearest.far) {
        continue;
      }
      nearest = (index: index, far: far(place));
    }
    return nearest?.index;
  }

  /// Check the actual places on each frame, even if no row has rebuilt.
  bool _layoutChanged(List<_Shown> shown) {
    if (shown.length != _before.length) return true;
    for (var i = 0; i < shown.length; ++i) {
      final (cover, place) = shown[i];
      final (name, left, width) = _before[i];
      if (left != place.left.round() ||
          width != place.width.round() ||
          name != cover.names.firstOrNull) {
        return true;
      }
    }
    return false;
  }

  /// Takes the covers on screen, those on their way at the place they are.
  void _hold(List<_Shown> shown) {
    final held = <_Held>[];
    for (final flight in _flights) {
      if (flight.landed != null) continue;
      final (place, corner, _, opacity) = _frame(flight);
      // A fading copy can still be the only visible cover. Its replacement
      // may be waiting out a stagger and have no pixels on screen yet.
      if (opacity <= 0) continue;
      final mix = _mix(flight);
      final incoming = mix > 0 ? flight.arriving : null;
      held.add(
        _Held(
          (incoming ?? flight.image).clone(),
          place,
          corner,
          flight.target?.outline ?? flight.fromOutline,
          {...?flight.target?.names, ...flight.names}.toList(),
          opacity: opacity,
          below: incoming == null
              ? flight.below?.copy(_remaining(flight))
              : mix < 1
              ? _Below(flight.image.clone(), 1 - mix)
              : null,
        ),
      );
    }
    for (final (cover, place) in shown) {
      if (cover.away) continue;
      final picture = cover.picture;
      if (picture == null) continue;
      held.add(
        _Held(picture.clone(), place, cover.radius, cover.outline, cover.names),
      );
    }
    _dropHeld();
    _dropFlights();
    _held = held;
    _heldFrom = _origin;
  }

  void _dropHeld() {
    for (final cover in _held) {
      cover.dispose();
    }
    _held = [];
  }

  void _dropFlights() {
    for (final flight in _flights) {
      flight.dispose();
    }
    _flights = [];
  }

  void _makeChange() {
    _page.value = 0;
    _phase = _Phase.waiting;
    _time = 0;
    _changed = false;
    final change = _change;
    _change = null;
    change?.call();
    WidgetsBinding.instance.addPostFrameCallback((_) => _changed = true);
  }

  void _onTick(Duration elapsed) {
    // A slow frame does not swallow the start of a move.
    final step = math.min(
      (elapsed - _last).inMicroseconds / Duration.microsecondsPerSecond,
      1 / 24,
    );
    _last = elapsed;
    final seconds = step / MotionPace.timeScale;
    switch (_phase) {
      case _Phase.rest:
        return;
      case _Phase.leaving:
        final left = _page.value - seconds / _leaveSeconds;
        if (left > 0) {
          _page.value = left;
        } else {
          _makeChange();
        }
      case _Phase.waiting:
        _time += step;
        if (!_changed) return;
        final laidOut = _laidOut;
        if (laidOut != null) {
          _laidOut = null;
          // Its scroll takes one more layout.
          laidOut();
        } else {
          final shown = _visible();
          final ready =
              shown.isNotEmpty && (!_expectsChange || _layoutChanged(shown));
          if (ready || _time >= _patience) _fly(shown);
        }
      case _Phase.flying:
        _time += seconds;
        _page.value = Curves.easeOut.transform(
          ((_time - 0.03) / 0.22).clamp(0.0, 1.0),
        );
        _land(seconds);
        if (_flights.isEmpty && _page.value == 1) _finish();
    }
    _repaint.value++;
  }

  void _releaseCovers() {
    _before = const [];
    for (final cover in _covers) {
      cover._names = null;
      cover.away = false;
    }
  }

  void _fly(List<_Shown> shown) {
    final used = <_Held>{};
    final flights = <_Flight>[];
    // Index the old page once so each destination considers only its matches.
    final byName = <String, List<_Held>>{};
    for (final held in _held) {
      for (final name in held.names) {
        final matches = byName[name] ??= [];
        if (matches.lastOrNull != held) matches.add(held);
      }
    }
    final drift = _drift;
    for (final (rank, (cover, place)) in shown.indexed) {
      final delay = rank / math.max(8, shown.length) * _spread;
      final sources = _sourcesOf(cover.names, place, byName, used);
      if (sources.isEmpty) {
        final picture = cover.picture;
        if (picture == null) continue;
        flights.add(
          _Flight(
            _Part.fresh,
            picture.clone(),
            from: place.deflate(place.width * 0.2),
            fromCorner: cover.radius,
            fromOutline: cover.outline,
            target: cover,
            to: place,
            delay: delay + 0.06,
          ),
        );
        continue;
      }
      for (final (index, source) in sources.indexed) {
        used.add(source);
        flights.add(
          _Flight(
            index == 0 ? _Part.main : _Part.under,
            source.image.clone(),
            below: source.below?.copy(),
            fromOpacity: source.opacity,
            from: source.place.shift(drift),
            fromCorner: source.corner,
            fromOutline: source.outline,
            target: cover,
            to: place,
            names: source.names,
            delay: delay,
          ),
        );
      }
    }
    for (final held in _held) {
      if (used.contains(held)) continue;
      final place = held.place.shift(drift);
      flights.add(
        _Flight(
          _Part.gone,
          held.image.clone(),
          below: held.below?.copy(),
          fromOpacity: held.opacity,
          from: place,
          fromCorner: held.corner,
          fromOutline: held.outline,
          to: place.deflate(place.width * 0.15),
        ),
      );
    }
    _dropHeld();
    _releaseCovers();
    for (final flight in flights) {
      flight.target?.away = true;
    }
    // What leaves goes under what stays, and small covers over large ones
    // would hide where those go.
    int order(_Flight flight) => switch (flight.part) {
      _Part.gone => 0,
      _Part.fresh => 1,
      _Part.under => 2,
      _Part.main => 3,
    };
    flights.sort((a, b) {
      final part = order(a) - order(b);
      return part != 0 ? part : a.from.width.compareTo(b.from.width);
    });
    setState(() {
      _flights = flights;
      _phase = _Phase.flying;
      _time = 0;
    });
  }

  /// The covers that go to [place]: the nearest with its first shared name,
  /// one not yet taken before one that is, and a second one under it where
  /// there is room to see it.
  List<_Held> _sourcesOf(
    List<String> names,
    Rect place,
    Map<String, List<_Held>> byName,
    Set<_Held> used,
  ) {
    for (final name in names) {
      final found = byName[name];
      if (found == null) continue;
      if (found.length == 1) return found;
      double far(_Held held) =>
          (held.place.center - place.center).distanceSquared;
      int compare(_Held a, _Held b) {
        final taken = (used.contains(a) ? 1 : 0) - (used.contains(b) ? 1 : 0);
        return taken != 0 ? taken : far(a).compareTo(far(b));
      }

      var first = found.first;
      _Held? second;
      for (var i = 1; i < found.length; i++) {
        final next = found[i];
        if (compare(next, first) < 0) {
          second = first;
          first = next;
        } else if (second == null || compare(next, second) < 0) {
          second = next;
        }
      }
      return [
        first,
        if (place.width > 100 && second != null && !used.contains(second))
          second,
      ];
    }
    return const [];
  }

  double _along(_Flight flight) =>
      _spring.x(math.max(0, _time - flight.delay)).clamp(0.0, 1.2);

  static const _mixStart = .35;

  double _remaining(_Flight flight) =>
      1 - (_along(flight) / _mixStart).clamp(0.0, 1.0);

  // A late picture gets a full dissolve even if the spring is nearly done.
  double _mix(_Flight flight) => flight.arriving == null
      ? 0
      : math.min(
          ((_along(flight) - _mixStart) / .4).clamp(0.0, 1.0),
          (_time - flight.availableAt) / _handOver,
        );

  void _land(double seconds) {
    final canvas = _canvas;
    final done = <_Flight>{};
    for (final flight in _flights) {
      if (canvas != null) {
        flight.to = flight.target?.placeOn(canvas) ?? flight.to;
      }
      final own = _time - flight.delay;
      switch (flight.part) {
        case _Part.gone:
          if (own >= 0.18 * flight.fromOpacity) done.add(flight);
        case _Part.under:
          if (_along(flight) > 0.9) done.add(flight);
        case _Part.main || _Part.fresh:
          flight.takeArriving(_time);
          final landed = flight.landed;
          if (landed != null) {
            flight.landed = landed + seconds;
            if (landed > _handOver) done.add(flight);
          } else if (own > 0 && _arrives(flight, own)) {
            final target = flight.target!;
            // Its picture may still load; the copy stands in until then.
            if ((target.picture != null &&
                    (flight.arriving == null || _mix(flight) == 1)) ||
                !target.attached ||
                own > _longestStay) {
              target.away = false;
              flight.landed = 0;
            }
          }
      }
    }
    if (done.isEmpty) return;
    for (final flight in done) {
      flight.dispose();
    }
    _flights.removeWhere(done.contains);
  }

  /// Whether a copy that left [own] seconds ago is where it is going. One
  /// that starts something there does not wait until it stands still.
  bool _arrives(_Flight flight, double own) => flight.target?.onArrived == null
      ? _spring.isDone(own)
      : _spring.x(own) > 0.995;

  /// Place, corners, shape and opacity of [flight] now.
  (Rect, double, double, double) _frame(_Flight flight) {
    final along = _along(flight);
    final own = math.max(0.0, _time - flight.delay);
    if (flight.part == _Part.gone) {
      final t = (own / 0.18).clamp(0.0, 1.0);
      return (
        Rect.lerp(flight.from, flight.to, t)!,
        flight.fromCorner,
        flight.fromOutline == null ? 0 : 1,
        // Retargeting never gives an outgoing cover a fresh fade.
        math.max(0, flight.fromOpacity - t),
      );
    }
    final steady = along.clamp(0.0, 1.0);
    final target = flight.target;
    final from = flight.fromOutline == null ? 0.0 : 1.0;
    final to = target?.outline == null ? 0.0 : 1.0;
    final landed = flight.landed;
    return (
      Rect.lerp(flight.from, flight.to, along)!,
      ui.lerpDouble(
        flight.fromCorner,
        target?.radius ?? flight.fromCorner,
        steady,
      )!,
      from + (to - from) * steady,
      landed != null
          ? (1 - landed / _handOver).clamp(0.0, 1.0)
          : flight.part == _Part.fresh
          ? (steady * 1.7).clamp(0.0, 1.0)
          : flight.fromOpacity + (1 - flight.fromOpacity) * steady,
    );
  }

  void _afterLayout(VoidCallback? laidOut) {
    if (laidOut == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) laidOut();
    });
  }

  /// Ends any move where it is headed, including one whose scroll position
  /// is still waiting for the new grid.
  void _finish() {
    final change = _change;
    final laidOut = _laidOut;
    _change = null;
    _laidOut = null;
    _ticker?.stop();
    _releaseCovers();
    _dropHeld();
    _dropFlights();
    _page.value = 1;
    if (_phase != _Phase.rest) {
      _phase = _Phase.rest;
      if (mounted) setState(() {});
    }
    change?.call();
    _afterLayout(laidOut);
  }

  void _paint(Canvas canvas, Size size) {
    if (_phase == _Phase.rest) return;
    final paint = Paint()..isAntiAlias = true;
    void cover(
      ui.ImageShader shader,
      Rect place,
      double corner,
      SoftOutline? outline,
      double shape,
      double opacity,
    ) {
      if (opacity <= 0 || place.width <= 0) return;
      paint
        ..shader = shader
        ..color = Color.fromRGBO(0, 0, 0, opacity);
      canvas
        ..save()
        ..translate(place.left, place.top)
        ..scale(place.width, place.height);
      if (outline == null || shape <= 0) {
        canvas.drawRRect(
          RRect.fromLTRBR(
            0,
            0,
            1,
            1,
            Radius.circular((corner / place.width).clamp(0.0, 0.5)),
          ),
          paint,
        );
      } else {
        canvas.drawPath(
          softCoverPath(1, corner / place.width, outline, shape),
          paint,
        );
      }
      canvas.restore();
    }

    final drift = _held.isEmpty ? Offset.zero : _drift;
    for (final held in _held) {
      final shape = held.outline == null ? 0.0 : 1.0;
      final place = held.place.shift(drift);
      final below = held.below;
      if (below != null) {
        cover(
          below.shader,
          place,
          held.corner,
          held.outline,
          shape,
          held.opacity,
        );
      }
      cover(
        held.shader,
        place,
        held.corner,
        held.outline,
        shape,
        held.opacity * (1 - (below?.share ?? 0)),
      );
    }
    final bounds = (Offset.zero & size).inflate(8);
    for (final flight in _flights) {
      final (place, corner, shape, opacity) = _frame(flight);
      if (!place.overlaps(bounds)) continue;
      final outline = flight.target?.outline ?? flight.fromOutline;
      final arriving = flight.arrivingShader;
      final mix = _mix(flight);
      if (arriving != null && mix == 1) {
        // Fading both copies would let the old picture show through again
        // while the overlay gives way to the live cover.
        cover(arriving, place, corner, outline, shape, opacity);
        continue;
      }
      var top = opacity;
      if (flight.below case final below?) {
        final share = below.share * _remaining(flight);
        if (share > 0) {
          cover(below.shader, place, corner, outline, shape, opacity);
          top *= 1 - share;
        }
      }
      cover(flight.shader, place, corner, outline, shape, top);
      if (arriving != null) {
        cover(arriving, place, corner, outline, shape, opacity * mix);
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final previous = _motion;
    _motion =
        TickerMode.valuesOf(context).enabled &&
            !MaterialMotionScope.reduced(context)
        ? MaterialMotionScope.of(context, MotionArea.pages)
        : MaterialMotionTier.low;
    if (previous == _motion ||
        !isRunning && !_page.isAnimating ||
        _motion.atLeast(MaterialMotionTier.high)) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_motion.atLeast(MaterialMotionTier.high)) _finish();
    });
  }

  @override
  void dispose() {
    _ticker?.dispose();
    _dropHeld();
    _dropFlights();
    _page.dispose();
    _repaint.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _CoverRestackScope(
    state: this,
    child: ClipRect(
      child: CustomPaint(
        foregroundPainter: _RestackPainter(this),
        child: IgnorePointer(
          ignoring: _phase == _Phase.leaving || _phase == _Phase.waiting,
          child: FadeTransition(opacity: _page, child: widget.child),
        ),
      ),
    ),
  );
}

class _RestackPainter extends CustomPainter {
  _RestackPainter(this.state) : super(repaint: state._repaint);

  final CoverRestackState state;

  @override
  void paint(Canvas canvas, Size size) => state._paint(canvas, size);

  @override
  bool shouldRepaint(_RestackPainter oldDelegate) => false;

  @override
  bool? hitTest(Offset position) => false;
}
