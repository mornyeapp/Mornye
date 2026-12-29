import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_look.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/onboarding/onboarding_stage.dart';
import 'package:mornye/screens/onboarding/onboarding_step.dart';

/// A colour floods the screen from where it was touched, and every control
/// follows. It is the real setting of the app.
class LookStep extends OnboardingStep {
  LookStep(super.host);

  static const shapes = [
    SoftShape.cookie9,
    SoftShape.clover,
    SoftShape.heart,
    SoftShape.sun,
    SoftShape.flower,
    SoftShape.cookie4,
  ];
  static const _swatchY = 386.0;
  static const _modeY = 466.0;
  static const _card = Size(364, 296);

  static double _swatchX(int i) => 44 + i * 64.8;

  OnboardingLook get _look => host.look;

  final _jolt = StageSpring(0, stiffness: 260, damping: .32);
  late final _picked = [
    for (var i = 0; i < _look.colors.length; i++)
      StageSpring(i == _look.index ? 1 : 0, stiffness: 420, damping: .45),
  ];
  final _edges = [
    (x: 366.0, y: -178.0, radius: 82.0, tone: 0),
    (x: 8.0, y: 0.0, radius: 62.0, tone: 1),
    (x: 402.0, y: 330.0, radius: 60.0, tone: 2),
    (x: 28.0, y: 548.0, radius: 66.0, tone: 1),
  ];
  late final _edgeShape = ShapeMorph(_shape, stiffness: 110, damping: .6);

  SoftShape get _shape => shapes[math.max(0, _look.index)];

  // For the same step on a computer.
  static const modes = [ThemeMode.system, ThemeMode.light, ThemeMode.dark];
  @protected
  double get jolt => _jolt.value;
  @protected
  ShapeMorph get shape => _edgeShape;

  @protected
  Widget buildSwatch(int i) => CustomPaint(painter: _SwatchPainter(this, i));

  @protected
  String swatchLabel(LookColor color) => color.seed == null
      ? l10n.appearanceDynamicColorSubtitle
      : l10n.appearanceSelectAccentColor(
          color.swatch.toARGB32().toRadixString(16).substring(2).toUpperCase(),
        );

  @override
  OnboardingPage get page => OnboardingPage.look;
  @override
  Color get background =>
      _look.isFlooding ? _look.former.page : _look.scheme.page;
  @override
  Color get ink => _look.mixed.onPage;
  @override
  (Color, Color) get echo => (const Color(0xFFFFB02E), const Color(0xFFFF6F8F));
  @override
  String get title => l10n.onboardingLookTitle;
  @override
  String get message => l10n.onboardingLookMessage;

  @override
  void update() {
    _jolt.step(stage.frame);
    for (final (i, picked) in _picked.indexed) {
      picked
        ..target = i == _look.index ? 1 : 0
        ..step(stage.frame);
    }
    _edgeShape
      ..to(_shape)
      ..step(stage.frame);
  }

  @protected
  void choose(Offset from, {int? color, ThemeMode? mode}) {
    HapticFeedback.selectionClick();
    if (_look.choose(color: color, mode: mode, from: from)) _jolt.velocity = 3;
    host.refresh();
  }

  @override
  HeroPose get hero => const HeroPose(112, 112, 132, 28);

  @override
  void paintShapes(ShapeBrush brush) {
    final flooding = _look.isFlooding;
    _paintEdges(brush, flooding ? _look.former : _look.scheme);
    if (!flooding) return;
    brush.canvas
      ..save()
      ..clipPath(_flood())
      ..drawRect(
        Rect.fromLTWH(-90, 0, stage.width + 180, stage.height),
        Paint()..color = _look.scheme.page,
      );
    _paintEdges(brush, _look.scheme);
    brush.canvas.restore();
  }

  void _paintEdges(ShapeBrush brush, ColorScheme scheme) {
    final scale = stage.sideBySide ? frame.scale : 1.0;
    for (final (i, edge) in _edges.indexed) {
      final right = edge.x > 206;
      brush.fill(
        [scheme.quietShape, scheme.pageShape, scheme.accentShape][edge.tone],
        _edgeShape,
        stage.sideBySide
            ? frame.x(edge.x)
            : right
            ? stage.width - (412 - edge.x)
            : edge.x,
        frame.y(edge.y),
        edge.radius *
            scale *
            stage.rise(time, after: .04 + i * .06, stiffness: 130),
        _shape == SoftShape.heart
            ? (i.isOdd ? .25 : -.25)
            : (stage.still ? 0.0 : stage.now * (i.isOdd ? .08 : -.08)) + i,
      );
    }
  }

  /// The new colour in the shape of its swatch, with five small ones around.
  Path _flood() {
    final u = _look.change;
    final along = math.pow(u, 1.25).toDouble();
    final x = frame.x(_look.from.dx);
    final y = frame.y(_look.from.dy);
    final heart = _shape == SoftShape.heart;
    final path = Path();
    OnboardingStep.grow(
      path,
      _shape,
      x,
      y,
      (heart ? 2300 : 1300) * reach * along,
      u * 1.2,
    );
    for (var i = 0; i < 5; i++) {
      final angle = i / 5 * math.pi * 2 + u * 2;
      OnboardingStep.grow(
        path,
        _shape,
        x + math.sin(angle) * 760 * along,
        y - math.cos(angle) * 760 * along,
        170 * math.sqrt(u) * (1 - u * .3),
        heart ? angle : u * 5,
      );
    }
    return path;
  }

  @override
  void paintScene(ShapeBrush brush) {
    final come = stage.rise(time, after: .02, stiffness: 130, damping: .6);
    final opacity = (come * 3).clamp(0.0, 1.0);
    if (opacity <= .01) return;
    final scheme = _look.mixed;
    final jolt = _jolt.value;
    final quiet = scheme.surfaceContainerHighest;
    final canvas = brush.canvas
      ..save()
      ..translate(206, 172 + (1 - come) * 240)
      ..rotate((jolt * .5 + (1 - come) * 7) * math.pi / 180)
      ..scale(mix(.85, 1, come) * (1 + jolt * .012))
      ..translate(-_card.width / 2, -_card.height / 2);
    brush
      ..box(Offset.zero & _card, 36, scheme.surface.withValues(alpha: opacity))
      ..text(
        SampleMusic.title(0),
        const Offset(178, 32),
        size: 23,
        color: scheme.onSurface,
        weight: FontWeight.w700,
        tracking: -.025,
        height: 1.15,
        maxWidth: 150,
        maxLines: 2,
      )
      ..text(
        SampleMusic.artist(0),
        const Offset(178, 90),
        size: 16,
        color: scheme.onSurfaceVariant,
        weight: FontWeight.w500,
      )
      ..box(const Rect.fromLTWH(178, 126, 100, 32), 16, quiet)
      ..text(
        'FLAC 24-bit',
        const Offset(228, 142),
        size: 13,
        color: scheme.onSurface,
        anchor: .5,
        anchorY: .5,
      )
      ..wave(
        const Rect.fromLTWH(22, 176, 320, 26),
        .34 + (stage.still ? 0 : time * .012 % .5),
        4,
        scheme.primary,
        quiet,
        stroke: 5,
        length: 26,
      );
    const buttons = [
      (22.0, 83.2, 20.0, Icons.skip_previous),
      (111.2, 141.4, 22.0, Icons.pause),
      (258.6, 83.4, 20.0, Icons.skip_next),
    ];
    for (final (i, (left, width, radius, icon)) in buttons.indexed) {
      final rect = Rect.fromLTWH(left, 214, width, 62);
      brush
        ..box(rect, radius, i == 1 ? scheme.primary : quiet)
        ..icon(
          icon,
          rect.center,
          i == 1 ? 34 : 30,
          i == 1 ? scheme.onPrimary : scheme.onSurface,
        );
    }
    canvas.restore();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = _look.mixed;
    return StagePoses(
      step: this,
      sizes: [
        for (final _ in _look.colors) const Size(58, 58),
        const Size(356, 58),
      ],
      place: (put) {
        for (var i = 0; i < _look.colors.length; i++) {
          final come = stage.rise(
            time,
            after: .22 + i * .045,
            stiffness: 220,
            damping: .55,
          );
          put(
            i,
            _swatchX(i),
            _swatchY + (1 - come) * 90,
            scale: math.max(0, come),
            opacity: (come * 2).clamp(0.0, 1.0),
          );
        }
        final come = stage.rise(time, after: .42, stiffness: 170, damping: .65);
        put(
          _look.colors.length,
          206,
          _modeY + (1 - come) * 90,
          opacity: (come * 2).clamp(0.0, 1.0),
        );
      },
      children: [
        for (final (i, color) in _look.colors.indexed)
          StagePress(
            label: swatchLabel(color),
            selected: i == _look.index,
            onPressed: () => choose(Offset(_swatchX(i), _swatchY), color: i),
            child: buildSwatch(i),
          ),
        StageGroup(
          labels: [
            l10n.appearanceThemeSystem,
            l10n.appearanceThemeLight,
            l10n.appearanceThemeDark,
          ],
          icons: const [
            Icons.brightness_auto,
            Icons.light_mode,
            Icons.dark_mode,
          ],
          selected: modes.indexOf(_look.mode),
          onPicked: (i) => choose(Offset(88 + i * 118, _modeY), mode: modes[i]),
          color: scheme.onPage,
          ink: scheme.page,
          restColor: scheme.pageShape,
          restInk: scheme.onPage,
          fontSize: 15,
        ),
      ],
    );
  }

  @override
  Path entrance(double f) {
    final path = Path();
    for (final (i, shape) in shapes.indexed) {
      final delay = 5 - i;
      final (x, y) = (frame.x(_swatchX(i)), frame.y(_swatchY));
      final full = const [760, 620, 900, 780, 700, 900][i] * reach;
      OnboardingStep.grow(
        path,
        shape,
        x,
        y,
        (delay == 0 ? covering(shape, x, y, full) : full) *
            OnboardingStep.rush(segment(f, delay * .055, .76 + delay * .045)),
        shape == SoftShape.heart ? f * .5 : f * (i.isOdd ? 1.5 : -1.5),
      );
    }
    return path;
  }
}

class _SwatchPainter extends CustomPainter {
  _SwatchPainter(this.step, this.index) : super(repaint: step.stage);

  final LookStep step;
  final int index;

  @override
  void paint(Canvas canvas, Size size) {
    final picked = step._picked[index].value;
    final shape = LookStep.shapes[index];
    final color = step._look.colors[index];
    final now = step.stage.now;
    // Drawn 58 wide.
    canvas
      ..save()
      ..scale(size.width / 58);
    const middle = Offset(29, 29);
    final spins = index == step._look.index && !step.stage.still;
    final brush = ShapeBrush(canvas, step.stage, loose: false)
      ..fill(
        color.swatch,
        shape,
        middle.dx,
        middle.dy,
        mix(22, 28.5, picked),
        shape == SoftShape.heart
            ? picked * .25
            : picked * 1.2 + (spins ? now * .35 : 0),
      );
    // The wallpaper's own colours carry a picture until they are picked.
    final rest = (1 - picked * 1.6).clamp(0.0, 1.0);
    if (color.seed == null && rest > .02) {
      brush.icon(
        Icons.wallpaper,
        middle,
        20,
        Colors.white.withValues(alpha: rest),
      );
    }
    final check = (picked * 1.5 - .4).clamp(0.0, 1.0);
    if (check > .02) _paintCheck(canvas, middle, picked, check);
    canvas.restore();
  }

  void _paintCheck(Canvas canvas, Offset middle, double picked, double check) {
    canvas.drawPath(
      Path()
        ..moveTo(middle.dx - 9 * picked, middle.dy)
        ..relativeLineTo(6.5 * picked, 6.5 * picked)
        ..relativeLineTo(11.5 * picked, -12 * picked),
      Paint()
        ..color = Colors.white.withValues(alpha: check)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_SwatchPainter oldDelegate) => true;
}
