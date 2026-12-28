import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/seasonal_decoration.dart';
import 'package:mornye/widgets/decorative_phase.dart';

/// A light snowfall behind the pages in the winter holiday season, on
/// Material phones and tablets. It settles once the screen is left alone.
class HolidaySnow extends ConsumerWidget {
  const HolidaySnow({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final falling =
        ref.watch(holidayDecorationProvider) &&
        !context.isMornye &&
        !isDesktopPlatform &&
        !isAndroidTv &&
        !MediaQuery.disableAnimationsOf(context);
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    return Snowfall(
      falling: falling,
      // White would vanish on a light page: there the flakes fall grey and
      // the snow that lies is white inside a thin line.
      color: dark ? scheme.onSurface : scheme.outline,
      bank: dark ? scheme.onSurface : scheme.surfaceContainerLowest,
      rim: dark ? null : scheme.outline,
      child: child,
    );
  }
}

/// [child] in falling snow while [falling]: a [SnowBackdrop] under it shows
/// the flakes behind a page and a [SnowLedge] collects them. The tree under
/// it keeps its place either way, so switching never rebuilds the pages.
class Snowfall extends StatefulWidget {
  const Snowfall({
    super.key,
    required this.falling,
    required this.color,
    Color? bank,
    this.rim,
    required this.child,
  }) : bank = bank ?? color;

  final bool falling;

  /// The falling flakes.
  final Color color;

  /// The snow that lies on a ledge, and its outline where it needs one.
  final Color bank;
  final Color? rim;
  final Widget child;

  /// Untouched for this long, the snow thins out and the frames stop.
  static const Duration settleAfter = Duration(seconds: 20);

  /// The same on the low tier, whose whole run then takes about 5 seconds.
  static const Duration settleAfterLow = Duration(milliseconds: 2500);

  /// The pending frame callbacks of the flakes that merely fall: work that
  /// waits for the app to rest does not wait for them.
  static int frameCallbacksOf(BuildContext context) {
    final snow = context.getInheritedWidgetOfExactType<_SnowScope>()?.snow;
    return snow != null && snow._ticker.isTicking && snow._swept.isEmpty
        ? 1
        : 0;
  }

  @override
  State<Snowfall> createState() => _SnowfallState();
}

class _SnowfallState extends State<Snowfall>
    with SingleTickerProviderStateMixin {
  static const double _fadeSeconds = 2.5;

  late final Ticker _ticker = createTicker(_tick);
  late final _drifting = DecorativeFrameTicker(_tick);
  final _clock = ValueNotifier<double>(0);
  final _swept = _Swept();
  final _ledges = <_SnowLedgeState>{};
  final _random = math.Random();
  Duration? _last;
  double _untouched = 0;
  double _level = 0;
  bool _visible = false;
  MaterialMotionTier _tier = MaterialMotionTier.flagship;

  bool get _moving => _ticker.isActive || _drifting.isActive;

  int get _flakeLimit => switch (_tier) {
    MaterialMotionTier.low => 16,
    MaterialMotionTier.mid => 32,
    MaterialMotionTier.high => 72,
    MaterialMotionTier.flagship => 120,
  };

  bool get _settling =>
      _untouched >=
      (_tier == MaterialMotionTier.low
                  ? Snowfall.settleAfterLow
                  : Snowfall.settleAfter)
              .inMicroseconds /
          1e6;

  /// The clock when a page last drew its flakes: behind the present moment
  /// while a page without snow covers them.
  double _seenAt = 0;

  /// The box the flakes fall through: the whole app.
  RenderBox? get _field {
    final box = context.findRenderObject();
    return box is RenderBox && box.attached && box.hasSize ? box : null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = TickerMode.valuesOf(context).enabled;
    _tier = MaterialMotionScope.of(context, MotionArea.pictures);
    if (!_visible) {
      _stop();
    } else if (widget.falling && (_moving || _untouched == 0)) {
      _run();
    }
  }

  @override
  void didUpdateWidget(Snowfall old) {
    super.didUpdateWidget(old);
    if (widget.falling && !old.falling) {
      _wake();
    } else if (!widget.falling && old.falling) {
      _stop();
      _level = 0;
      _swept.clear();
    }
  }

  @override
  void dispose() {
    _drifting.dispose();
    _ticker.dispose();
    _clock.dispose();
    _swept.dispose();
    super.dispose();
  }

  void _wake() {
    _untouched = 0;
    _run();
  }

  void _run() {
    if (!_visible || !widget.falling) return;
    // The snow swept off under a finger still follows the display. Between
    // touches, slow falling flakes can share the other decorations' clock.
    if (_tier == MaterialMotionTier.flagship || !_swept.isEmpty) {
      if (_ticker.isActive) return;
      _drifting.stop();
      _last = null;
      _ticker.start();
    } else {
      if (_drifting.isActive) return;
      _ticker.stop();
      _last = null;
      _drifting.start();
    }
  }

  void _stop() {
    _drifting.stop();
    _ticker.stop();
    _last = null;
  }

  void _tick(Duration elapsed) {
    // A frame after the app was away must not jump the flakes.
    final step = math.min(
      (elapsed - (_last ?? elapsed)).inMicroseconds / 1e6,
      0.1,
    );
    _last = elapsed;
    _untouched += step;
    final settling = _settling;
    _level = (_level + (settling ? -step : step) / _fadeSeconds).clamp(0, 1);
    final before = _clock.value;
    final snowing = _seenAt == before;
    _clock.value += step;
    var melting = false;
    if (!snowing) {
      // On a page without snow what lies on the ledges melts away. Under the
      // player nobody sees it: there it waits.
      for (final ledge in _ledges) {
        if (!ledge._covered) melting = ledge.melt(step) || melting;
      }
    } else if (_level > 0) {
      _land(before, _clock.value);
    }
    _swept.advance(step);
    final idle = snowing ? settling && _level == 0 : !melting;
    if (idle && _swept.isEmpty) {
      _stop();
    } else if (_swept.isEmpty &&
        _ticker.isActive &&
        _tier != MaterialMotionTier.flagship) {
      _run();
    }
  }

  /// A page drew its flakes: they fall again if a page without snow had
  /// stopped them.
  void _seen() {
    _seenAt = _clock.value;
    if (_moving || !widget.falling) return;
    if (_settling) return;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.falling) _run();
    });
  }

  /// Hands every flake that reached a ledge since [before] to that ledge.
  void _land(double before, double now) {
    final field = _field;
    if (field == null || _ledges.isEmpty) return;
    final edges = <(_SnowLedgeState, Rect)>[
      for (final ledge in _ledges)
        if (ledge.edgeIn(field) case final edge?) (ledge, edge),
    ]..sort((a, b) => a.$2.top.compareTo(b.$2.top));
    // A shape under another one is out of the snow and drops what it held.
    for (var i = 1; i < edges.length; i++) {
      final edge = edges[i].$2;
      final sheltered = edges
          .take(i)
          .any(
            (above) => above.$2.left < edge.right && above.$2.right > edge.left,
          );
      if (sheltered) edges[i].$1.drop();
    }
    if (edges.isEmpty) return;
    final Size(:width, :height) = field.size;
    final count = SnowPainter._countIn(field.size, _flakeLimit);
    for (var i = 0; i < count; i++) {
      final flake = SnowPainter._flakes[i];
      final x = flake.xAt(now, width);
      for (final (ledge, edge) in edges) {
        if (x < edge.left || x > edge.right) continue;
        if (flake.yAt(now, height) >= edge.top &&
            flake.yAt(before, height) < edge.top) {
          // Fade the whole deposit with its flake, including the base depth.
          ledge.land(x - edge.left, (0.9 + flake.depth * 1.1) * _level);
        }
        // The highest shape in a flake's way is the one it lands on.
        break;
      }
    }
  }

  /// Lets snow at [clumps], in [from]'s own space, fall in front of the app.
  void _drop(RenderBox from, List<Offset> clumps, double push) {
    final field = _field;
    if (field == null || !widget.falling) return;
    for (final clump in clumps) {
      _swept.add(from.localToGlobal(clump, ancestor: field), push, _random);
    }
    _run();
  }

  @override
  Widget build(BuildContext context) => _SnowScope(
    snow: this,
    falling: widget.falling,
    flakeLimit: _flakeLimit,
    color: widget.color,
    bank: widget.bank,
    rim: widget.rim,
    child: Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: widget.falling ? (_) => _wake() : null,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          widget.child,
          if (widget.falling)
            Positioned.fill(
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      key: const ValueKey('snow-clumps'),
                      painter: _SweptPainter(_swept, widget.bank, widget.rim),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

/// Hands the snowfall to the backdrops and ledges under it.
class _SnowScope extends InheritedWidget {
  const _SnowScope({
    required this.snow,
    required this.falling,
    required this.flakeLimit,
    required this.color,
    required this.bank,
    required this.rim,
    required super.child,
  });

  final _SnowfallState snow;
  final bool falling;
  final int flakeLimit;
  final Color color;
  final Color bank;
  final Color? rim;

  static _SnowScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_SnowScope>();

  @override
  bool updateShouldNotify(_SnowScope old) =>
      falling != old.falling ||
      flakeLimit != old.flakeLimit ||
      color != old.color ||
      bank != old.bank ||
      rim != old.rim;
}

/// Marks a page the snow falls behind: a tab's own page with what it shows
/// in place, such as search results. A page opened over it has none.
class SnowPage extends InheritedWidget {
  const SnowPage({super.key, required super.child});

  static bool holds(BuildContext context) =>
      context.getInheritedWidgetOfExactType<SnowPage>() != null;

  @override
  bool updateShouldNotify(SnowPage old) => false;
}

/// [child] with the falling snow behind it on a [SnowPage]: what the page
/// scrolls stays in front of the flakes. Outside the season it draws nothing.
class SnowBackdrop extends StatelessWidget {
  const SnowBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.passthrough,
    clipBehavior: Clip.none,
    children: [
      const Positioned.fill(child: _SnowLayer()),
      child,
    ],
  );
}

class _SnowLayer extends StatefulWidget {
  const _SnowLayer();

  @override
  State<_SnowLayer> createState() => _SnowLayerState();
}

class _SnowLayerState extends State<_SnowLayer> {
  _SnowfallState? _snow;

  /// Where this layer's corner sits in the snowfall, and the snowfall's
  /// size, so every page looks out on the same flakes.
  (Offset, Size)? _place() {
    final box = context.findRenderObject();
    final field = _snow?._field;
    if (box is! RenderBox || !box.attached || field == null) return null;
    return (_cornerIn(field, box), field.size);
  }

  @override
  Widget build(BuildContext context) {
    final scope = _SnowScope.maybeOf(context);
    _snow = scope?.snow;
    if (scope == null || !scope.falling) return const SizedBox.shrink();
    // A tab's own page only: a page opened over it, a sheet, a menu and the
    // player keep their own look.
    if (!SnowPage.holds(context)) return const SizedBox.shrink();
    if (!TickerMode.valuesOf(context).enabled ||
        ModalRoute.isCurrentOf(context) == false) {
      return const SizedBox.shrink();
    }
    if (context.findAncestorWidgetOfExactType<EditableText>() != null) {
      return const SizedBox.shrink();
    }
    final snow = scope.snow;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: CustomPaint(
            painter: SnowPainter(
              clock: snow._clock,
              flakeLimit: scope.flakeLimit,
              level: () => snow._level,
              color: scope.color,
              place: _place,
              seen: snow._seen,
            ),
          ),
        ),
      ),
    );
  }
}

final _toField = Matrix4.identity();

/// [box]'s corner in [field], which holds it. The snow asks on every frame:
/// [RenderBox.localToGlobal] would leave a list and a matrix behind each time.
Offset _cornerIn(RenderBox field, RenderBox box) {
  void descend(RenderObject child) {
    if (identical(child, field)) return;
    final parent = child.parent!;
    descend(parent);
    parent.applyPaintTransform(child, _toField);
  }

  _toField.setIdentity();
  descend(box);
  return MatrixUtils.transformPoint(_toField, Offset.zero);
}

/// One flake's path: where it starts, how fast it falls and how it sways.
class _Flake {
  _Flake(math.Random random)
    : x = random.nextDouble(),
      start = random.nextDouble(),
      depth = random.nextDouble(),
      sway = 6 + random.nextDouble() * 12,
      rate = 0.35 + random.nextDouble() * 0.55,
      phase = random.nextDouble() * math.pi * 2;

  // A flake enters and leaves just outside the field.
  static const double _margin = 8;

  final double x;
  final double start;

  /// 0 is far (small, slow, faint), 1 is near.
  final double depth;
  final double sway;
  final double rate;
  final double phase;

  double get radius => 1 + depth * 1.8;
  double get alpha => 0.32 + depth * 0.4;

  /// Where the flake is at [time] in a field of [width] and [height].
  double xAt(double time, double width) =>
      x * width + sway * math.sin(rate * time + phase);

  double yAt(double time, double height) {
    final fall = height + _margin * 2;
    return (start * fall + (34 + depth * 46) * time) % fall - _margin;
  }

  Color? _color;
  double _shown = 0;
  late Color _ink;

  /// [color] as this flake shows it, kept until the snow fades or changes.
  Color ink(Color color, double shown) {
    if (shown != _shown || !identical(color, _color)) {
      _color = color;
      _shown = shown;
      _ink = color.withValues(alpha: alpha * shown);
    }
    return _ink;
  }
}

/// Paints the flakes for the moment on [clock], faded by [level].
class SnowPainter extends CustomPainter {
  SnowPainter({
    required this.clock,
    required this.level,
    required this.color,
    this.flakeLimit = 120,
    this.place,
    this.seen,
  }) : super(repaint: clock);

  final ValueListenable<double> clock;
  final double Function() level;
  final Color color;
  final int flakeLimit;

  /// The painted box's corner in the snowfall and the snowfall's size.
  /// Without it the box is the whole snowfall.
  final (Offset, Size)? Function()? place;

  /// Called each time a page's worth of flakes is on screen.
  final VoidCallback? seen;

  /// One flake to this much of the page, so a phone shows about forty.
  static const double areaPerFlake = 9500;

  static final List<_Flake> _flakes = () {
    final random = math.Random(1225);
    return List.generate(120, (_) => _Flake(random), growable: false);
  }();

  /// How many of [_flakes] fall in [field].
  static int _countIn(Size field, int limit) =>
      (field.width * field.height / areaPerFlake).round().clamp(
        12,
        limit.clamp(12, _flakes.length),
      );

  final _paint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final (corner, field) = place?.call() ?? (Offset.zero, size);
    // A short list is not a page.
    if (size.height < field.height / 2) return;
    seen?.call();
    final shown = level();
    if (shown <= 0) return;
    final time = clock.value;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    final count = _countIn(field, flakeLimit);
    for (var i = 0; i < count; i++) {
      final flake = _flakes[i];
      final x = flake.xAt(time, field.width) - corner.dx;
      if (x < -4 || x > size.width + 4) continue;
      final y = flake.yAt(time, field.height) - corner.dy;
      if (y < -4 || y > size.height + 4) continue;
      _paint.color = flake.ink(color, shown);
      canvas.drawCircle(Offset(x, y), flake.radius, _paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(SnowPainter old) =>
      old.color != color || old.flakeLimit != flakeLimit || old.clock != clock;
}

/// A floating shape whose top edge the falling snow settles on. A finger
/// moved along the shape sweeps the snow off under it.
class SnowLedge extends StatefulWidget {
  const SnowLedge({
    super.key,
    required this.radius,
    this.open = true,
    required this.child,
  });

  /// The corner radius of the shape: no snow lies where it falls away.
  final double radius;

  /// False while the shape is out of sight: it drops what it holds.
  final bool open;

  final Widget child;

  @override
  State<SnowLedge> createState() => _SnowLedgeState();
}

class _SnowLedgeState extends State<SnowLedge> {
  /// A finger that moved less than this tapped: the snow stays.
  static const double _slop = 10;

  /// How far from the finger the snow comes off.
  static const double _reach = 34;

  /// How long the deepest snow takes to melt on a page without snow.
  static const double _meltSeconds = 8;

  final _drift = _Drift();
  _SnowfallState? _snow;
  bool _current = true;
  bool _covered = false;
  Offset? _from;

  RenderBox? get _box {
    final box = context.findRenderObject();
    return box is RenderBox && box.attached && box.hasSize ? box : null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = _SnowScope.maybeOf(context);
    final snow = scope != null && scope.falling ? scope.snow : null;
    if (snow != _snow) {
      _snow?._ledges.remove(this);
      _snow = snow?.._ledges.add(this);
      if (snow == null) _drift.clear();
    }
    // Under a sheet or another page the shape is out of the snow.
    _current = ModalRoute.isCurrentOf(context) ?? true;
    final covered = !TickerMode.valuesOf(context).enabled;
    if (covered == _covered) return;
    _covered = covered;
    // Back on a page without snow the rest melts.
    if (!covered && !_drift.isEmpty) _snow?._run();
  }

  @override
  void didUpdateWidget(SnowLedge old) {
    super.didUpdateWidget(old);
    if (!widget.open && old.open) drop();
  }

  @override
  void dispose() {
    _snow?._ledges.remove(this);
    _drift.dispose();
    super.dispose();
  }

  /// The shape's place in [field] while it catches snow.
  Rect? edgeIn(RenderBox field) {
    final box = _box;
    if (box == null || !widget.open || !_current) return null;
    return _cornerIn(field, box) & box.size;
  }

  /// A flake adding [amount] came down [x] from the shape's left edge.
  void land(double x, double amount) {
    final box = _box;
    if (box == null) return;
    _drift.land(x, amount, box.size.width, widget.radius);
  }

  /// Lets everything the shape holds fall.
  void drop() => _fall(_drift.sweep(), 0);

  /// Melts the snow for [seconds]. False once none is left.
  bool melt(double seconds) {
    _drift.melt(seconds * _Drift.deepest / _meltSeconds);
    return !_drift.isEmpty;
  }

  void _fall(List<Offset> clumps, double push) {
    final box = _box;
    if (clumps.isEmpty || box == null) return;
    _snow?._drop(box, clumps, push);
  }

  void _sweep(PointerMoveEvent event) {
    final from = _from;
    if (from == null || _drift.isEmpty) return;
    final moved = event.localPosition - from;
    if (moved.distance < _slop) return;
    // Pulled up, the shape leaves for the player and all of it falls. A
    // smaller budget is for the player alone.
    if (moved.dy.abs() > moved.dx.abs() * 1.5) {
      final falls = _snow?._tier.atLeast(MaterialMotionTier.high) ?? false;
      return falls ? drop() : _drift.clear();
    }
    _fall(
      _drift.sweep(at: event.localPosition.dx, reach: _reach),
      event.delta.dx.sign * 70,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scope = _SnowScope.maybeOf(context);
    final falling = scope != null && scope.falling;
    return Listener(
      onPointerDown: falling ? (event) => _from = event.localPosition : null,
      onPointerMove: falling ? _sweep : null,
      child: Stack(
        fit: StackFit.passthrough,
        clipBehavior: Clip.none,
        children: [
          widget.child,
          if (falling)
            Positioned(
              left: 0,
              right: 0,
              top: -_Drift.deepest,
              height: _Drift.deepest + widget.radius,
              child: IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(
                    key: const ValueKey('snow-bank'),
                    painter: _DriftPainter(_drift, scope.bank, scope.rim),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The snow lying on a ledge: how deep it is along the top edge.
class _Drift extends ChangeNotifier {
  /// The width one depth reading covers.
  static const double step = 3;

  /// The deepest the snow lies.
  static const double deepest = 7;

  /// A bank has to be this deep before it shows.
  static const double thin = 0.35;

  /// How far a landed flake spreads to each side.
  static const double _spread = 9;

  Float32List _depths = Float32List(0);
  double _width = 0;
  double _radius = 0;
  bool _any = false;

  bool get isEmpty => !_any;
  int get length => _depths.length;
  double depthAt(int index) => _depths[index];
  double xAt(int index) => (index + 0.5) * step;

  /// How far the rounded corner has fallen below the top line at [x].
  double fallAt(double x) {
    final edge = math.min(x, _width - x);
    if (edge >= _radius) return 0;
    final across = _radius - edge;
    return _radius -
        math.sqrt(math.max(0, _radius * _radius - across * across));
  }

  /// How deep the snow can lie at [x]: an uneven bank even when full, and
  /// none where the corner falls away.
  double _room(double x) {
    final edge = math.min(x, _width - x);
    final t = ((edge - _radius * 0.35) / (_radius * 1.1)).clamp(0.0, 1.0);
    final lumps =
        0.62 +
        0.2 * math.sin(x / 23 + 1.3) +
        0.12 * math.sin(x / 9.5 + 4.1) +
        0.06 * math.sin(x / 41 + 0.4);
    return deepest * lumps * t * t * (3 - 2 * t);
  }

  void land(double x, double amount, double width, double radius) {
    // A faint first flake has nothing to paint or sweep off the ledge.
    if (!_any && amount <= thin) return;
    final count = math.max(0, (width / step).floor());
    if (count != _depths.length || radius != _radius) {
      _depths = Float32List(count);
      _any = false;
    }
    _width = width;
    _radius = radius;
    final first = ((x - _spread * 3) / step).floor().clamp(0, count);
    final last = ((x + _spread * 3) / step).ceil().clamp(0, count);
    var grew = false;
    for (var i = first; i < last; i++) {
      final at = xAt(i);
      final away = (at - x) / _spread;
      final depth = math.min(
        _room(at),
        _depths[i] + amount * math.exp(-away * away / 2),
      );
      if (depth > _depths[i]) {
        _depths[i] = depth;
        grew = true;
      }
    }
    if (!grew) return;
    _any = true;
    notifyListeners();
  }

  /// Takes the snow within [reach] of [at], or all of it, and returns where
  /// its clumps lay, from the shape's top left corner.
  List<Offset> sweep({double? at, double reach = 0}) {
    final clumps = <Offset>[];
    if (!_any) return clumps;
    var left = false;
    for (var i = 0; i < _depths.length; i++) {
      final depth = _depths[i];
      if (depth <= 0) continue;
      final x = xAt(i);
      // The finger clears its middle and feathers the rim.
      final away = at == null ? 0.0 : (x - at).abs() / reach;
      final keep = ((away - 0.7) / 0.3).clamp(0.0, 1.0);
      final taken = depth * (1 - keep);
      _depths[i] = depth - taken;
      left = left || _depths[i] > 0.05;
      for (var lump = 0; lump < (taken / 4.5).ceil(); lump++) {
        clumps.add(Offset(x, fallAt(x) - taken * (lump + 0.5) / 2));
      }
    }
    _any = left;
    notifyListeners();
    return clumps;
  }

  /// Thins the snow by [amount] all along: the shallow stretches go first.
  void melt(double amount) {
    if (!_any || amount <= 0) return;
    var left = false;
    for (var i = 0; i < _depths.length; i++) {
      final depth = _depths[i];
      if (depth <= 0) continue;
      _depths[i] = math.max(0, depth - amount);
      left = left || _depths[i] > 0;
    }
    _any = left;
    notifyListeners();
  }

  void clear() {
    if (!_any) return;
    _depths.fillRange(0, _depths.length, 0);
    _any = false;
    notifyListeners();
  }
}

/// Paints a [_Drift] as one soft bank on the shape's top edge, which runs
/// [_Drift.deepest] under the top of the painted box.
class _DriftPainter extends CustomPainter {
  _DriftPainter(this.drift, this.color, this.rim) : super(repaint: drift);

  final _Drift drift;
  final Color color;
  final Color? rim;

  @override
  void paint(Canvas canvas, Size size) {
    if (drift.isEmpty) return;
    final fill = Paint()..color = color.withValues(alpha: 0.9);
    final rim = this.rim;
    final line = rim == null ? null : _rimPaint(rim);
    // Each stretch of lying snow is a bank of its own: bare edge stays bare.
    var from = -1;
    for (var i = 0; i <= drift.length; i++) {
      final lying = i < drift.length && drift.depthAt(i) > _Drift.thin;
      if (lying && from < 0) from = i;
      if (lying || from < 0) continue;
      final bank = _bank(from, i);
      canvas.drawPath(bank, fill);
      if (line != null) canvas.drawPath(bank, line);
      from = -1;
    }
  }

  /// The bank over the readings from [from] up to [to], resting a little
  /// into the edge and ending on it at both sides.
  Path _bank(int from, int to) {
    double edge(int i) => _Drift.deepest + drift.fallAt(drift.xAt(i));
    var last = Offset(drift.xAt(from) - _Drift.step / 2, edge(from));
    final bank = Path()..moveTo(last.dx, last.dy);
    for (var i = from; i < to; i++) {
      final next = Offset(drift.xAt(i), edge(i) - drift.depthAt(i));
      final middle = (last + next) / 2;
      bank.quadraticBezierTo(last.dx, last.dy, middle.dx, middle.dy);
      last = next;
    }
    final end = Offset(drift.xAt(to - 1) + _Drift.step / 2, edge(to - 1));
    bank.quadraticBezierTo(last.dx, last.dy, end.dx, end.dy);
    for (var i = to - 1; i >= from; i--) {
      final rest = math.min(drift.depthAt(i) * 0.4, 1.2);
      bank.lineTo(drift.xAt(i), edge(i) + rest);
    }
    return bank..close();
  }

  @override
  bool shouldRepaint(_DriftPainter old) =>
      old.drift != drift || old.color != color || old.rim != rim;
}

/// One clump of swept snow on its way down.
class _Clump {
  _Clump(this.at, this.speed, this.radius, this.age);

  Offset at;
  Offset speed;
  final double radius;

  /// Seconds since it came off: negative while it still waits.
  double age;
}

/// The snow swept off the ledges, falling in front of the app.
class _Swept extends ChangeNotifier {
  static const double _gravity = 620;
  static const double _life = 0.85;
  static const int _most = 140;

  final _clumps = <_Clump>[];

  bool get isEmpty => _clumps.isEmpty;

  void add(Offset at, double push, math.Random random) {
    if (_clumps.length >= _most) return;
    _clumps.add(
      _Clump(
        at,
        Offset(
          push * (0.3 + random.nextDouble() * 0.7) +
              (random.nextDouble() - 0.5) * 36,
          -random.nextDouble() * 46,
        ),
        0.9 + random.nextDouble() * 1.4,
        -random.nextDouble() * 0.1,
      ),
    );
  }

  void advance(double step) {
    if (_clumps.isEmpty) return;
    for (final clump in _clumps) {
      clump.age += step;
      if (clump.age < 0) continue;
      clump.speed += Offset(0, _gravity * step);
      clump.at += clump.speed * step;
    }
    _clumps.removeWhere((clump) => clump.age >= _life);
    notifyListeners();
  }

  void clear() {
    if (_clumps.isEmpty) return;
    _clumps.clear();
    notifyListeners();
  }
}

/// The thin line that sets white snow off a light page.
Paint _rimPaint(Color rim, [double shown = 1]) => Paint()
  ..style = PaintingStyle.stroke
  ..strokeWidth = 0.8
  ..color = rim.withValues(alpha: 0.7 * shown);

class _SweptPainter extends CustomPainter {
  _SweptPainter(this.swept, this.color, this.rim) : super(repaint: swept);

  final _Swept swept;
  final Color color;
  final Color? rim;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    for (final clump in swept._clumps) {
      // Whole for the first half of the fall, then it thins out.
      final gone = ((clump.age / _Swept._life - 0.5) / 0.5).clamp(0.0, 1.0);
      paint.color = color.withValues(alpha: 0.9 * (1 - gone));
      canvas.drawCircle(clump.at, clump.radius, paint);
      if (rim case final rim?) {
        canvas.drawCircle(clump.at, clump.radius, _rimPaint(rim, 1 - gone));
      }
    }
  }

  @override
  bool shouldRepaint(_SweptPainter old) =>
      old.swept != swept || old.color != color || old.rim != rim;
}
