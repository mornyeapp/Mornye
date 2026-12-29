import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_look.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/onboarding/onboarding_stage.dart';
import 'package:mornye/screens/onboarding/onboarding_step.dart';

/// The song waits in the middle, and one ring of covers and shapes turns
/// slowly around it.
class ReadyStep extends OnboardingStep {
  ReadyStep(super.host);

  static const _centerY = 214.0;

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
  ];

  ColorScheme get _scheme => host.look.mixed;

  @override
  OnboardingPage get page => OnboardingPage.ready;
  @override
  Color get background => _scheme.page;
  @override
  Color get ink => _scheme.onPage;
  @override
  (Color, Color) get echo => (_scheme.accentShape, _scheme.primary);
  @override
  String get title => l10n.onboardingReadyTitle;
  @override
  String get message => l10n.onboardingReadyMessage;
  @override
  String get action => l10n.onboardingOpenApp;

  @override
  HeroPose get hero => HeroPose(
    206,
    _centerY,
    180 * (1 + (stage.still ? 0 : .008 * math.sin(stage.now * 2.6))),
    36,
  );

  @override
  void paintShapes(ShapeBrush brush) {
    final x = frame.x(206);
    final y = frame.y(_centerY);
    final scale = frame.scale;
    final now = stage.still ? 0.0 : stage.now;
    brush.fill(
      _scheme.pageShape,
      SoftShape.cookie12,
      x,
      y,
      130 * scale * stage.rise(time, stiffness: 90),
      now * .1,
    );
    for (final (i, part) in _ring.indexed) {
      final come = stage.rise(
        time,
        after: .16 + i * .05,
        stiffness: 110,
        damping: .6,
      );
      final angle = i / 8 * math.pi * 2 + now * .1 - (1 - come) * 1.2;
      final distance = 170 * come * scale;
      final at = Offset(
        x + math.sin(angle) * distance,
        y - math.cos(angle) * distance,
      );
      if (part.cover case final cover?) {
        brush.cover(cover, part.shape, at.dx, at.dy, 27 * come * scale);
      } else {
        brush.fill(
          part.accent ? _scheme.accentShape : _scheme.primary,
          part.shape,
          at.dx,
          at.dy,
          19 * come * scale,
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
        Offset(206, 468 + (1 - come) * 40),
        size: 27,
        color: ink,
        weight: FontWeight.w700,
        tracking: -.03,
        anchor: .5,
        opacity: opacity,
      )
      ..text(
        SampleMusic.artist(0),
        Offset(206, 504 + (1 - come) * 40),
        size: 17,
        color: ink,
        weight: FontWeight.w500,
        anchor: .5,
        opacity: opacity * .8,
      );
  }

  @override
  Path entrance(double f) {
    final path = Path();
    final along = OnboardingStep.rush(f);
    final x = frame.x(206);
    final y = frame.y(_centerY);
    OnboardingStep.grow(
      path,
      SoftShape.clover,
      x,
      y,
      1200 * reach * along,
      f * 1.5,
    );
    const around = [
      SoftShape.cookie9,
      SoftShape.heart,
      SoftShape.sun,
      SoftShape.cookie4,
      SoftShape.flower,
      SoftShape.circle,
    ];
    for (final (i, shape) in around.indexed) {
      final angle = i / 6 * math.pi * 2 + f * 2.2;
      final distance = 70 + 600 * reach * along;
      OnboardingStep.grow(
        path,
        shape,
        x + math.sin(angle) * distance,
        y - math.cos(angle) * distance,
        190 * easeOut(f * 1.2) * f,
        f * 4,
      );
    }
    return path;
  }
}
