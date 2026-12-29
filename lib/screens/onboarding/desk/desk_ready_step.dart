import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/desk/desk_step.dart';
import 'package:mornye/screens/onboarding/onboarding_look.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/onboarding/onboarding_stage.dart';
import 'package:mornye/screens/onboarding/onboarding_step.dart';
import 'package:mornye/screens/onboarding/steps/ready_step.dart';

/// The song waits beside the last button, in a ring of twelve covers and
/// shapes that turns slowly.
class DeskReadyStep extends ReadyStep with DeskStep {
  DeskReadyStep(super.host);

  /// A shape in one of two tones, or a cover.
  static const _ring = [
    (shape: SoftShape.clover, cover: null, accent: false),
    (shape: SoftShape.circle, cover: 4, accent: false),
    (shape: SoftShape.sun, cover: null, accent: true),
    (shape: SoftShape.cookie4, cover: 3, accent: false),
    (shape: SoftShape.heart, cover: null, accent: false),
    (shape: SoftShape.circle, cover: 6, accent: false),
    (shape: SoftShape.flower, cover: null, accent: true),
    (shape: SoftShape.cookie4, cover: 1, accent: false),
    (shape: SoftShape.cookie9, cover: null, accent: false),
    (shape: SoftShape.circle, cover: 9, accent: false),
    (shape: SoftShape.clover, cover: null, accent: true),
    (shape: SoftShape.cookie4, cover: 13, accent: false),
  ];
  static const _around = [
    SoftShape.cookie9,
    SoftShape.heart,
    SoftShape.sun,
    SoftShape.cookie4,
    SoftShape.flower,
    SoftShape.circle,
    SoftShape.clover,
    SoftShape.heart,
  ];

  @override
  bool get isBig => true;

  // The ring curves away from the lines of the headline.
  @override
  double get pictureLeft => 44;

  @override
  HeroPose get hero => HeroPose(
    320,
    288,
    220 * (1 + (stage.still ? 0 : .008 * math.sin(stage.now * 2.6))),
    42,
  );

  @override
  void paintShapes(ShapeBrush brush) {
    final scheme = host.look.mixed;
    final x = frame.x(320);
    final y = frame.y(300);
    final scale = frame.scale;
    final now = stage.still ? 0.0 : stage.now;
    brush.fill(
      scheme.pageShape,
      SoftShape.cookie12,
      x,
      y,
      206 * scale * stage.rise(time, stiffness: 90),
      now * .1,
    );
    for (final (i, part) in _ring.indexed) {
      final come = stage.rise(
        time,
        after: .16 + i * .04,
        stiffness: 110,
        damping: .6,
      );
      final angle =
          i / _ring.length * math.pi * 2 + now * .1 - (1 - come) * 1.2;
      final distance = 254 * come * scale;
      final at = Offset(
        x + math.sin(angle) * distance,
        y - math.cos(angle) * distance,
      );
      if (part.cover case final cover?) {
        brush.cover(cover, part.shape, at.dx, at.dy, 42 * come * scale);
      } else {
        brush.fill(
          part.accent ? scheme.accentShape : scheme.primary,
          part.shape,
          at.dx,
          at.dy,
          29 * come * scale,
          part.shape == SoftShape.heart ? 0 : now * .2,
        );
      }
    }
  }

  @override
  void paintScene(ShapeBrush brush) {
    final come = stage.rise(time, after: .25, stiffness: 170, damping: .65);
    final opacity = (come * 2).clamp(0.0, 1.0);
    brush
      ..text(
        SampleMusic.title(0),
        Offset(320, 419 + (1 - come) * 40),
        size: 25,
        color: ink,
        weight: FontWeight.w700,
        tracking: -.025,
        anchor: .5,
        anchorY: .5,
        opacity: opacity,
      )
      ..text(
        SampleMusic.artist(0),
        Offset(320, 447 + (1 - come) * 40),
        size: 16,
        color: ink,
        weight: FontWeight.w500,
        anchor: .5,
        anchorY: .5,
        opacity: opacity * .8,
      );
  }

  @override
  Path entrance(double f) {
    final path = Path();
    final along = OnboardingStep.rush(f);
    final x = frame.centerX;
    final y = desk.centerY;
    OnboardingStep.grow(
      path,
      SoftShape.clover,
      x,
      y,
      covering(SoftShape.clover, x, y, stage.diagonal * 1.12) * along,
      f * 1.5,
    );
    for (final (i, shape) in _around.indexed) {
      final angle = i / _around.length * math.pi * 2 + f * 2.2;
      final distance = 90 + stage.diagonal * .58 * along;
      OnboardingStep.grow(
        path,
        shape,
        x + math.sin(angle) * distance,
        y - math.cos(angle) * distance,
        250 * math.sin(math.min(1, f * 1.6) * math.pi / 2) * f,
        f * 4,
      );
    }
    return path;
  }
}
