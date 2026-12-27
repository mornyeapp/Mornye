import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/onboarding/onboarding_stage.dart';
import 'package:mornye/screens/onboarding/onboarding_words.dart';
import 'package:mornye/theme/material_motion.dart';

/// One page of a flow on the stage: its colours, its words, its picture and
/// how it comes in over the page before.
abstract class StageStep {
  StageStep(this.stage);

  final OnboardingStage stage;

  Color get background;
  Color get ink;

  /// Two bands of colour that run ahead of the step as it comes in.
  (Color, Color) get echo;

  String get title;
  String get message;

  /// Seconds since the words began to come in.
  double get wordsTime => time - .04;

  late final words = StageWords(
    stage,
    messageLines: messageLines,
    sizes: wordSizes,
  );
  WordSizes get wordSizes => WordSizes.phone;
  double get wordsTop => stage.wordsTop;
  double get wordsWidth => stage.wordsWidth;
  SceneFrame frame = const SceneFrame(206, 230, 1);

  /// The most lines of the message.
  int get messageLines => 4;

  /// Seconds since the step came on screen. Restoring an already settled
  /// step can place its start before the stage's own zero.
  double get time {
    final start = _start;
    return start == null ? 0 : stage.now - start;
  }

  double? _start;

  /// Sideways move of the picture while the next step comes in.
  double push = 0;

  /// How far the next step has come in over this one, 0 to 1.
  double leaving = 0;

  bool get isOpen => _start != null;

  /// Delayed states (including the last controls to appear) still need time
  /// when the springs themselves settle immediately.
  bool get waitingWhileStill => time < 1.6;

  void open() {
    _start = stage.now;
    enter();
  }

  /// Lays the words out and gives the picture the room below them.
  void layOut() {
    words.set(title, message, ink, stage.wordsWidth);
    frame = stage.frameBelow(
      stage.wordsTop + math.max(_usualWords, wordsHeight),
    );
  }

  /// A headline of two lines and a message of one.
  static const _usualWords = 129.0;

  double get wordsHeight => words.height;

  void close() => _start = null;

  /// The flow is gone.
  @mustCallSuper
  void dispose() => words.dispose();

  /// Puts the clock of this step at [seconds].
  void rewind(double seconds) => _start = stage.now - seconds;

  /// Resets what the last visit left.
  void enter() {}

  /// Moves everything on by one frame.
  void update() {}

  void paintBackground(Canvas canvas) =>
      canvas.drawRect(Offset.zero & stage.size, Paint()..color = background);

  /// The shapes around the picture, in screen units.
  void paintShapes(ShapeBrush brush) {}

  /// The picture itself, in units of the scene.
  void paintScene(ShapeBrush brush) {}

  /// The controls. They are placed on the picture with [StagePoses].
  Widget build(BuildContext context) => const SizedBox.shrink();

  /// The area this step covers when it has come in by [f].
  Path entrance(double f);

  /// How much larger than a phone the screen is, for entrances.
  double get reach =>
      math.sqrt(math.pow(stage.width, 2) + math.pow(stage.height, 2)) / 1003.5;

  /// [radius], or more where a [shape] growing at [x], [y] would leave the
  /// far corner of a wide screen open between its points.
  double covering(SoftShape shape, double x, double y, double radius) {
    final far = Offset(
      math.max(x.abs(), (stage.width - x).abs()),
      math.max(y.abs(), (stage.height - y).abs()),
    );
    return math.max(radius, far.distance * 1.02 / shape.radii.reduce(math.min));
  }

  static double rush(double f) => f * f * (1.6 - .6 * f);

  /// Adds a shape to an entrance.
  static void grow(
    Path path,
    SoftOutline shape,
    double x,
    double y,
    double radius, [
    double turn = 0,
  ]) {
    if (radius <= .3) return;
    addPlacedPath(path, shape.path, x, y, radius, turn);
  }
}

/// Two bands of colour just ahead of the step that comes in.
class StageEchoPainter extends CustomPainter {
  StageEchoPainter(OnboardingStage stage, this.arriving)
    : super(repaint: stage);

  /// The step that comes in and how far it has come, null while none does.
  final (StageStep, double)? Function() arriving;

  @override
  void paint(Canvas canvas, Size size) {
    final arriving = this.arriving();
    if (arriving == null || arriving.$2 >= .97) return;
    final (step, f) = arriving;
    final tier = step.stage.tier;
    if (tier == MaterialMotionTier.low || step.stage.still) return;
    final lead = math.sin(f * math.pi);
    final (first, second) = step.echo;
    if (tier.atLeast(MaterialMotionTier.high)) {
      canvas.drawPath(
        step.entrance(math.min(1, f + .15 * lead)),
        Paint()..color = first,
      );
    }
    canvas.drawPath(
      step.entrance(math.min(1, f + .075 * lead)),
      Paint()..color = second,
    );
  }

  @override
  bool shouldRepaint(StageEchoPainter oldDelegate) => true;
}

/// Shows only what the step that comes in covers by now.
class StageEntranceClipper extends CustomClipper<Path> {
  StageEntranceClipper(OnboardingStage stage, this.arriving)
    : super(reclip: stage);

  /// As in [StageEchoPainter].
  final (StageStep, double)? Function() arriving;

  @override
  Path getClip(Size size) => switch (arriving()) {
    (final step, final f) => step.entrance(f),
    null => Path()..addRect(Offset.zero & size),
  };

  @override
  bool shouldReclip(StageEntranceClipper oldClipper) => true;
}
