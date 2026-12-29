import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:mornye/screens/listening_statistics/desk/desk_bar_stage.dart';
import 'package:mornye/screens/listening_statistics/desk/desk_choice.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/services/listening_spans.dart';

/// Everything that moves in the wide chart, stepped by one clock and read by
/// its painter: the bars, the band around a span, the cover and the lines of
/// the period before.
class DeskBarsScene {
  DeskBarsScene({
    required double width,
    required double edge,
    required double plot,
  }) : stage = DeskBarStage(width: width, edge: edge, plot: plot);

  /// The room above the longest bar, for its time or the cover riding on it.
  static const double headroom = 54;
  static const double coverRadius = 21;

  /// How far the band reaches over its tallest bar.
  static const double bandRise = 28;

  final DeskBarStage stage;
  ListeningSpans? _spans;

  final dim = StageSpring(0, stiffness: 260, damping: .95);
  final left = StageSpring(0, stiffness: 420, damping: .84);
  final right = StageSpring(0, stiffness: 420, damping: .84);
  final top = StageSpring(0, stiffness: 300, damping: .72);
  final ride = StageSpring(0, stiffness: 300, damping: .62);
  final band = StageSpring(0, stiffness: 260, damping: .95);
  final compare = StageSpring(0, stiffness: 170, damping: .9);
  final grip = StageSpring(0, stiffness: 420, damping: .7);
  final kept = StageSpring(0, stiffness: 380, damping: .8);
  final outline = ShapeMorph(SoftShape.circle, stiffness: 240, damping: .62);
  late final _springs = [
    dim,
    left,
    right,
    top,
    ride,
    band,
    compare,
    grip,
    kept,
  ];

  /// How far the pointer is on a bar while another one is kept.
  final passed = <int, StageSpring>{};

  /// What the page shows, or null for the whole window.
  BarSpan? shown;

  /// The one bar whose name is set off as kept. It stays while that leaves.
  int? keptBar;

  /// The end of the band under the pointer, below or above 0.
  int gripSide = 0;

  /// Whether both ends are being pulled along, as in a drag over the bars.
  bool pullsBoth = false;

  ListeningSpans get spans => _spans!;

  double get ground => headroom + stage.plot;

  bool get isEmpty => _spans == null;

  bool get _rests =>
      _springs.every((spring) => spring.isResting) &&
      passed.values.every((spring) => spring.isResting);

  bool get isResting => stage.isResting && outline.isResting && _rests;

  void show(ListeningSpans next) {
    _spans = next;
    passed.clear();
    stage.show(next.chart);
  }

  /// Points everything at what is chosen now.
  void aim(DeskChoice choice, {required SoftShape? outline}) {
    final span = shown = choice.shown;
    final kept = choice.kept;
    final single = choice.single;
    dim.target = span == null ? 0 : 1;
    compare.target = span == null && choice.comparing ? 1 : 0;
    band.target = span != null && span.to > span.from ? 1 : 0;
    this.kept.target = single == null ? 0 : 1;
    if (single != null) keptBar = single;
    pullsBoth = choice.dragging;
    if (span != null) {
      final slots = stage.slots;
      var tallest = 0.0;
      for (var bar = span.from; bar <= span.to; bar++) {
        tallest = math.max(tallest, stage.heightOf(bar));
      }
      final from = slots.middle(span.from);
      final to = slots.middle(span.to);
      if (dim.value < .02) {
        left.jump(from);
        right.jump(to);
        top.jump(tallest);
        ride.jump(0);
      }
      left.target = from;
      right.target = to;
      top.target = tallest;
    }
    ride.target = outline == null ? 0 : 1;
    if (outline != null) this.outline.to(outline);
    final pointed = kept == null || choice.dragging || gripSide != 0
        ? null
        : choice.pointed;
    if (pointed != null) {
      passed[pointed] ??= StageSpring(0, stiffness: 420, damping: 1);
    }
    for (final MapEntry(:key, :value) in passed.entries) {
      value.target = key == pointed ? 1 : 0;
    }
    grip.target = gripSide == 0 ? 0 : 1;
  }

  void step(double seconds) {
    stage.advance(seconds);
    for (final spring in _springs) {
      spring.step(seconds);
    }
    if (passed.isNotEmpty) {
      for (final spring in passed.values) {
        spring.step(seconds);
      }
      passed.removeWhere((_, spring) => spring.isResting && spring.value == 0);
    }
  }

  /// Puts everything at its end, as reduced motion does.
  void finish() {
    stage.finish();
    step(double.infinity);
    outline.step(double.infinity);
  }

  /// How far the time of the period before is taller than this one's, as the
  /// scale the whole chart shrinks by.
  double get scale {
    final along = compare.value.clamp(0.0, 1.0);
    final longest = spans.chart.longestBar;
    if (along == 0 || longest == 0) return 1;
    final tallest = math.max(longest, spans.longestBefore);
    return longest / lerpDouble(longest, tallest, along)!;
  }

  double heightOfBefore(int bar) {
    final longest = spans.chart.longestBar;
    final before = spans.before;
    return before == null || longest == 0
        ? 0
        : before[bar] / longest * stage.plot;
  }

  /// The middle of the cover, its size against 1, and how it leans.
  ({double x, double y, double grown, double lean}) get cover {
    final clear = stage.edge + coverRadius + 3;
    final middle = (left.value + right.value) / 2;
    return (
      x: middle.clamp(clear, math.max(clear, stage.width - clear)),
      y: ground - top.value - bandRise,
      grown: math.max(0, ride.value),
      lean: ((left.velocity + right.velocity) / 2600).clamp(-.4, .4),
    );
  }

  /// The end of the band at [x], below or above 0, or 0.
  int gripAt(double x, BarSpan? kept) {
    if (kept == null || kept.from == kept.to) return 0;
    final slots = stage.slots;
    final reach = slots.bar / 2 + slots.bandPad;
    if ((x - slots.middle(kept.from) + reach).abs() < 10) return -1;
    if ((x - slots.middle(kept.to) - reach).abs() < 10) return 1;
    return 0;
  }
}
