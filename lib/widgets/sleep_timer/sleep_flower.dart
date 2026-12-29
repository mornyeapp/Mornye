import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/cover_palette.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;

/// Whether the sleep timer is the flower: the Material style. Mornye and
/// televisions keep the list.
bool sleepFlowerLayout(BuildContext context) =>
    materialRefreshedLayout(context);

/// The most the flower holds: two rows of twelve petals, five minutes each.
const int sleepFlowerMaxMinutes = 120;

const _petals = 12;

/// The longest petal, in radii of the flower.
const double _reach = 1.14;

class SleepFlowerColors {
  factory SleepFlowerColors(ColorScheme scheme, {required Color rim}) {
    final dark = scheme.brightness == Brightness.dark;
    final turned = scheme.turnsContainer;
    final primary = scheme.primary;
    // Petals mix with the container, or with the page if that is turned.
    final base = turned ? rim : scheme.primaryContainer;
    return SleepFlowerColors._(
      closed: Color.lerp(base, primary, turned ? .26 : (dark ? .16 : .1))!,
      open: dark && !turned ? scheme.onPrimaryContainer : primary,
      openOther: dark && !turned ? primary : Color.lerp(primary, base, .34)!,
      second: scheme.tertiary,
      rim: rim,
    );
  }

  const SleepFlowerColors._({
    required this.closed,
    required this.open,
    required this.openOther,
    required this.second,
    required this.rim,
  });

  /// Petals folded in, and open ones in turn.
  final Color closed;
  final Color open;
  final Color openOther;

  /// The row behind them, past an hour.
  final Color second;

  /// What the flower lies on, seen as a ring around its middle.
  final Color rim;

  static const middle = Color(0xFFFFCF5C);
  static const onMiddle = Color(0xFF2B1F4A);
}

/// The number in the middle and the word under it.
class SleepFlowerLabel {
  SleepFlowerLabel.of(
    BuildContext context, {
    required String number,
    required String unit,
  }) {
    final style =
        Theme.of(context).textTheme.headlineLarge ?? const TextStyle();
    final direction = Directionality.of(context);
    // It has a circle to fit in, so it grows a little at most.
    final unitScale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.3);
    TextPainter line(String text, double size, FontWeight weight) =>
        TextPainter(
          text: TextSpan(
            text: text,
            style: style.copyWith(
              color: SleepFlowerColors.onMiddle,
              fontSize: size,
              fontWeight: weight,
              letterSpacing: 0,
              height: 1,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          textDirection: direction,
          maxLines: 1,
        )..layout();
    _number = line(number, 54, FontWeight.w700);
    _unit = line(unit, 15 * unitScale, FontWeight.w600);
  }

  late final TextPainter _number;
  late final TextPainter _unit;

  void _paint(Canvas canvas, Offset center, double radius, double opacity) {
    if (opacity <= .01) return;
    final scale = radius / 148;
    // The word stays readable in a smaller flower.
    final wordScale = math.max(scale, .8);
    final fit = radius * .74;
    final numberScale = math.min(scale, fit / _number.width);
    final unitScale = math.min(wordScale, fit / math.max(1, _unit.width));
    final height = _number.height * numberScale * .8;
    final word = _unit.height * unitScale;
    final gap = radius * .035;
    final top = center.dy - (height + gap + word) / 2;
    final faded = opacity < 1;
    if (faded) {
      canvas.saveLayer(
        Rect.fromCircle(center: center, radius: radius * .5),
        Paint()..color = Color.fromRGBO(0, 0, 0, opacity),
      );
    }
    void draw(TextPainter text, double scale, double middle) {
      canvas
        ..save()
        ..translate(
          center.dx - text.width * scale / 2,
          middle - text.height * scale / 2,
        )
        ..scale(scale);
      text.paint(canvas, Offset.zero);
      canvas.restore();
    }

    draw(_number, numberScale, top + height / 2);
    draw(_unit, unitScale, top + height + gap + word / 2);
    if (faded) canvas.restore();
  }

  void dispose() {
    _number.dispose();
    _unit.dispose();
  }
}

/// How far each petal is open, on springs.
class SleepFlowerMotion {
  final _front = [
    for (var i = 0; i < _petals; i++)
      StageSpring(0, stiffness: 190, damping: .5),
  ];
  final _back = [
    for (var i = 0; i < _petals; i++)
      StageSpring(0, stiffness: 190, damping: .55),
  ];
  final _born = StageSpring(0, stiffness: 90, damping: .66);
  final _bump = StageSpring(0, stiffness: 420, damping: .4);
  final _turn = StageSpring(0, stiffness: 40);

  /// How far a pointer makes each petal lean out, both rows after another.
  final _lean = [
    for (var i = 0; i < _petals * 2; i++)
      StageSpring(0, stiffness: 300, damping: .9),
  ];

  late final _all = [..._front, ..._back, _born, _bump, _turn, ..._lean];

  bool get isMoving => _all.any((spring) => !spring.isResting);

  /// Leans the petals up to [minutes] out, as a look ahead; 0 for none.
  void hint(int minutes) {
    for (var i = 0; i < _lean.length; i++) {
      _lean[i].target = minutes > i * 5 ? 1 : 0;
    }
  }

  /// Aims at [minutes] left: a petal for every five. The first one stays
  /// open to the last minute and folds away in it.
  void aim(double minutes) {
    for (var i = 0; i < _petals; i++) {
      _front[i].target = i > 0
          ? (minutes / 5 - i).clamp(0.0, 1.0)
          : minutes < 1
          ? minutes * .5
          : (.375 + minutes / 8).clamp(0.0, 1.0);
      _back[i].target = (minutes / 5 - _petals - i).clamp(0.0, 1.0);
    }
    _born.target = 1;
  }

  /// A nudge for a change by hand.
  void bump(double strength) {
    _bump.velocity += strength;
    _turn.velocity += strength * .28;
  }

  void step(double seconds) {
    for (final spring in _all) {
      spring.step(seconds);
    }
  }

  void settle() {
    for (final spring in _all) {
      spring.jump(spring.target);
    }
  }
}

// Petals at rest have just three outlines. Keep them in units of one
// radius so a flight can use them even as the flower gets smaller.
const _full = 1.1;

/// A closed petal's length and width: folded in under a finger, or long
/// enough for a pointer to aim at.
enum SleepFlowerBud {
  small(.56, .24),
  long(.72, .33);

  const SleepFlowerBud(this.length, this.width);

  final double length;
  final double width;
}

final _foldedPetals = [
  for (final bud in SleepFlowerBud.values)
    _petal(.28, _full * bud.length, bud.width),
];
final _openPetal = _petal(.28, _full, .47);
final _secondPetal = _petal(.28, _full * _reach, .36);

/// Draws the flower around [center]. [words] fades the label with it.
void paintSleepFlower(
  Canvas canvas,
  Offset center,
  double radius,
  SleepFlowerMotion motion,
  SleepFlowerColors colors, {
  SleepFlowerLabel? label,
  double words = 1,
  SleepFlowerBud bud = SleepFlowerBud.small,
}) {
  final born = motion._born.value;
  final paint = Paint()..isAntiAlias = true;
  canvas
    ..save()
    ..translate(center.dx, center.dy)
    ..scale(radius);
  for (final back in const [true, false]) {
    for (var i = 0; i < _petals; i++) {
      final open = math.max(
        0.0,
        (back ? motion._back : motion._front)[i].value,
      );
      final lean =
          motion._lean[back ? _petals + i : i].value.clamp(0.0, 1.0) *
          (1 - open.clamp(0.0, 1.0));
      if (back && math.max(open, lean) < .01) continue;
      final pop = (born * 1.5 - i * .035).clamp(0.0, _full);
      final Path petal;
      if (pop == _full && open == 1) {
        petal = back ? _secondPetal : _openPetal;
      } else if (pop == _full && open == 0 && lean == 0) {
        petal = _foldedPetals[bud.index];
      } else {
        // One of the second row has to show past the first.
        final out = open + lean * (back ? .85 : .55);
        final length =
            pop * (back ? mix(.4, _reach, out) : mix(bud.length, 1, out));
        if (length < .3) continue;
        petal = _petal(.28, length, back ? .36 : mix(bud.width, .47, out));
      }
      paint.color = back
          ? colors.second.withValues(alpha: colors.second.a * (1 - lean * .6))
          : Color.lerp(
              colors.closed,
              i.isEven ? colors.open : colors.openOther,
              (open + lean * .24).clamp(0.0, 1.0),
            )!;
      canvas
        ..save()
        ..rotate(
          (i + (back ? 1 : .5)) * 2 * math.pi / _petals +
              motion._turn.value * .1,
        )
        ..drawPath(petal, paint)
        ..restore();
    }
  }
  canvas.restore();
  final middle =
      radius * .44 * born.clamp(0.0, 1.2) * (1 + motion._bump.value * .05);
  canvas
    ..drawCircle(center, middle + radius * .035, paint..color = colors.rim)
    ..drawCircle(center, middle, paint..color = SleepFlowerColors.middle);
  label?._paint(
    canvas,
    center,
    radius * (1 + motion._bump.value * .04),
    (words * (born * 2 - 1)).clamp(0.0, 1.0),
  );
}

/// One petal pointing up from the middle, [width] at its widest.
Path _petal(double foot, double tip, double width) {
  final belly = mix(foot, tip, .62);
  final shoulder = -mix(belly, tip, .45);
  final waist = -mix(foot, belly, .5);
  return Path()
    ..moveTo(-width * .2, -foot)
    ..cubicTo(
      -width * .34,
      waist,
      -width * .56,
      -belly * .9,
      -width * .5,
      shoulder,
    )
    ..cubicTo(-width * .44, -tip, width * .44, -tip, width * .5, shoulder)
    ..cubicTo(width * .56, -belly * .9, width * .34, waist, width * .2, -foot)
    ..close();
}

/// The flower of [minutes] left, moving by itself when they change. No
/// ticker runs while it is still.
class SleepFlower extends StatefulWidget {
  const SleepFlower({
    super.key,
    required this.minutes,
    required this.radius,
    required this.rim,
    this.number,
    this.unit = '',
    this.bumps = 0,
    this.unfolds = false,
    this.touchable = false,
    this.hint = 0,
    this.bud = SleepFlowerBud.small,
  });

  final double minutes;

  /// The length of an open petal.
  final double radius;

  /// See [SleepFlowerColors.rim].
  final Color rim;

  /// The middle's words; none without a number.
  final String? number;
  final String unit;

  /// Counts the changes made by hand; each gives the flower a nudge.
  final int bumps;

  /// Grows in as it first shows.
  final bool unfolds;

  /// Whether the petals take a touch, for a finger that turns the flower.
  /// Its middle never does.
  final bool touchable;

  /// The minutes under a pointer that rests on a petal; 0 for none.
  final int hint;
  final SleepFlowerBud bud;

  static double sideFor(double radius) => radius * 2 * _reach;

  static double radiusFor(double side) => side / 2 / _reach;

  /// The angle of [position] in a flower of [radius], from the top and
  /// around with the clock.
  static double angleAt(Offset position, double radius) {
    final middle = sideFor(radius) / 2;
    final from = position - Offset(middle, middle);
    return (math.atan2(from.dx, -from.dy) + 2 * math.pi) % (2 * math.pi);
  }

  /// The shorter way round between two angles.
  static double turn(double from, double to) {
    final by = to - from;
    return by > math.pi
        ? by - 2 * math.pi
        : by < -math.pi
        ? by + 2 * math.pi
        : by;
  }

  @override
  State<SleepFlower> createState() => _SleepFlowerState();
}

class _SleepFlowerState extends State<SleepFlower>
    with SingleTickerProviderStateMixin {
  final _motion = SleepFlowerMotion();
  final _frame = ValueNotifier(0);
  late final Ticker _ticker = createTicker(_tick);
  Duration _last = Duration.zero;
  SleepFlowerLabel? _label;
  bool _still = false;

  @override
  void initState() {
    super.initState();
    _motion
      ..aim(widget.minutes)
      ..hint(widget.hint);
    if (!widget.unfolds) _motion.settle();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still =
        !MaterialMotionScope.allows(context, MaterialMotionTier.mid) ||
        !TickerMode.valuesOf(context).enabled;
    _write();
    _wake();
  }

  @override
  void didUpdateWidget(SleepFlower oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.number != widget.number || oldWidget.unit != widget.unit) {
      _write();
    }
    final change = (oldWidget.minutes - widget.minutes).abs();
    if (change > 0) {
      // A second in the last minute moves the pill's petal by about .06 dp.
      // Show it on the countdown frame.
      final tiny =
          !widget.touchable && change * widget.radius < .5 && !_motion.isMoving;
      _motion.aim(widget.minutes);
      if (tiny) _motion.settle();
    }
    if (oldWidget.bumps != widget.bumps) _motion.bump(4);
    if (oldWidget.hint != widget.hint) _motion.hint(widget.hint);
    _wake();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _label?.dispose();
    _frame.dispose();
    super.dispose();
  }

  void _write() {
    _label?.dispose();
    _label = null;
    final number = widget.number;
    if (number == null) return;
    _label = SleepFlowerLabel.of(context, number: number, unit: widget.unit);
  }

  void _wake() {
    if (_still) {
      _ticker.stop();
      _motion.settle();
      return;
    }
    if (_ticker.isActive || !_motion.isMoving) return;
    _last = Duration.zero;
    unawaited(_ticker.start().orCancel.catchError((_) {}));
  }

  void _tick(Duration now) {
    final passed = (now - _last).inMicroseconds / 1e6;
    _last = now;
    _motion.step(math.min(passed, .05) / MotionPace.timeScale);
    if (!_motion.isMoving) _ticker.stop();
    _frame.value++;
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: Size.square(SleepFlower.sideFor(widget.radius)),
      painter: _SleepFlowerPainter(
        motion: _motion,
        radius: widget.radius,
        colors: SleepFlowerColors(
          Theme.of(context).colorScheme,
          rim: widget.rim,
        ),
        label: _label,
        touchable: widget.touchable,
        bud: widget.bud,
        repaint: _frame,
      ),
    ),
  );
}

class _SleepFlowerPainter extends CustomPainter {
  _SleepFlowerPainter({
    required this.motion,
    required this.radius,
    required this.colors,
    required this.label,
    required this.touchable,
    required this.bud,
    required super.repaint,
  });

  final SleepFlowerMotion motion;
  final double radius;
  final SleepFlowerColors colors;
  final SleepFlowerLabel? label;
  final bool touchable;
  final SleepFlowerBud bud;

  @override
  void paint(Canvas canvas, Size size) => paintSleepFlower(
    canvas,
    size.center(Offset.zero),
    radius,
    motion,
    colors,
    label: label,
    bud: bud,
  );

  @override
  bool hitTest(Offset position) {
    if (!touchable) return false;
    final distance = (position - Offset(radius, radius) * _reach).distance;
    return distance > radius * .36 && distance < radius * _reach;
  }

  @override
  bool shouldRepaint(_SleepFlowerPainter oldDelegate) => true;
}
