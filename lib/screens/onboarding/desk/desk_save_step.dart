import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/desk/desk_step.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/onboarding/onboarding_stage.dart';
import 'package:mornye/screens/onboarding/onboarding_step.dart';
import 'package:mornye/screens/onboarding/steps/save_step.dart';

/// The cover fills with colour while the song comes in, inside a ring of
/// fifteen dots that open into shapes.
class DeskSaveStep extends SaveStep with DeskStep {
  DeskSaveStep(super.host);

  static const _ink = Color(0xFF1F1149);
  static const _light = Color(0xFFE4DCFF);
  static const _rest = Color(0xFFB4A3F2);
  static const _shapes = [
    SoftShape.flower,
    SoftShape.heart,
    SoftShape.sun,
    SoftShape.clover,
    SoftShape.cookie4,
    SoftShape.heart,
    SoftShape.cookie9,
    SoftShape.puff,
    SoftShape.flower,
    SoftShape.clover,
    SoftShape.heart,
    SoftShape.sun,
    SoftShape.cookie9,
    SoftShape.clover,
    SoftShape.heart,
  ];

  final _ring = [
    for (final _ in _shapes)
      (
        shape: ShapeMorph(SoftShape.circle, stiffness: 170, damping: .55),
        grown: StageSpring(0, stiffness: 190, damping: .42),
      ),
  ];

  @override
  double get controlsHeight => 166;

  @override
  void update() {
    super.update();
    for (final (i, dot) in _ring.indexed) {
      final open = saved > (i + .5) / _ring.length;
      dot
        ..shape.to(open ? _shapes[i] : SoftShape.circle)
        ..shape.step(stage.frame)
        ..grown.target = open ? 1 : 0
        ..grown.step(stage.frame);
    }
  }

  @override
  bool move(int x, int y) {
    if (x != 0) pickQuality((quality + x).clamp(0, 2));
    return true;
  }

  @override
  HeroPose get hero => HeroPose(
    320,
    232,
    284 * (1 + jolt * .012),
    48,
    turn: jolt * .8 * math.pi / 180,
    saved: saved,
  );

  @override
  void paintShapes(ShapeBrush brush) {
    final done = doneAt;
    for (final (i, dot) in _ring.indexed) {
      final angle = (i - 7) * 20.6 * math.pi / 180;
      final come = stage.rise(time, after: .1 + i * .025, stiffness: 170);
      final cheer = done == null || stage.still
          ? 0.0
          : math.sin(
              segment(stage.now - done, i * .03, .45 + i * .03) * math.pi,
            );
      final distance = (216 + cheer * 13) * frame.scale;
      brush.fill(
        dot.grown.target > 0
            ? const Color(0xFF6B52D6)
            : const Color(0xFFB3A2F3),
        dot.shape,
        frame.x(320) + math.sin(angle) * distance,
        frame.y(232) - math.cos(angle) * distance,
        mix(10, 27, dot.grown.value) * come * frame.scale,
        _shapes[i] == SoftShape.heart ? 0 : angle * .5,
      );
    }
  }

  @override
  void paintScene(ShapeBrush brush) {
    final come = stage.rise(time, after: .2, stiffness: 170, damping: .65);
    final opacity = (come * 2).clamp(0.0, 1.0);
    brush
      ..text(
        SampleMusic.title(0),
        Offset(320, 492 + (1 - come) * 50),
        size: 32,
        color: _ink,
        weight: FontWeight.w700,
        tracking: -.028,
        anchor: .5,
        anchorY: .5,
        opacity: opacity,
      )
      ..text(
        SampleMusic.artist(0),
        Offset(320, 526 + (1 - come) * 50),
        size: 18,
        color: _ink,
        weight: FontWeight.w500,
        anchor: .5,
        anchorY: .5,
        opacity: opacity * .75,
      );
  }

  @override
  void paintOver(ShapeBrush brush) {
    final done = doneAt;
    if (done == null) return;
    final come = stage.rise(
      stage.now - done,
      after: .15,
      stiffness: 210,
      damping: .6,
    );
    if (come <= .02) return;
    final label = stage.text(
      l10n.onboardingPlaysOffline,
      size: 16.5,
      color: _light,
      maxWidth: 380,
    );
    final width = label.width + 66;
    final canvas = brush.canvas
      ..save()
      ..translate(320, 574 + (1 - come) * 26)
      ..scale(mix(.7, 1, come));
    if (come < .5) {
      canvas.saveLayer(
        Rect.fromCenter(center: Offset.zero, width: width, height: 42),
        Paint()..color = Colors.black.withValues(alpha: come * 2),
      );
    }
    brush
      ..box(
        Rect.fromCenter(center: Offset.zero, width: width, height: 42),
        21,
        _ink,
      )
      ..icon(Icons.airplanemode_active, Offset(31 - width / 2, 0), 21, _light);
    label.paint(canvas, Offset(48 - width / 2, -label.height / 2));
    if (come < .5) canvas.restore();
    canvas.restore();
  }

  @override
  Widget build(BuildContext context) => DeskControls(
    step: this,
    places: [
      Rect.fromLTWH(0, 0, stage.columnWidth, 74),
      Rect.fromLTWH(0, 88, stage.columnWidth, 78),
    ],
    scaleOf: (i) => i == 1 ? 1 + jolt * .006 : 1,
    children: [
      DeskGroup(
        labels: [
          l10n.profileQualityHiRes,
          l10n.profileQualityLossless,
          l10n.onboardingQualitySmall,
        ],
        notes: [
          l10n.onboardingQualityHiResNote,
          l10n.onboardingQualityLosslessNote,
          l10n.onboardingQualitySmallNote,
        ],
        selected: quality,
        onPicked: pickQuality,
        color: _ink,
        ink: _light,
        restColor: _rest,
        restInk: _ink,
      ),
      buildButton(),
    ],
  );

  @override
  Path entrance(double f) {
    final path = Path();
    final count = math.max(5, (stage.width / 142).round());
    final width = stage.width / count;
    for (var i = 0; i < count; i++) {
      final delay = i * 4 % count;
      final height =
          (stage.height + 180) *
          smooth(segment(f, delay * .036, .66 + delay * .037));
      if (height <= 1) continue;
      path.addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(i * width - .5, -90, width + 1, height),
          Radius.circular(width / 2 - .5),
        ),
      );
    }
    return path;
  }
}
