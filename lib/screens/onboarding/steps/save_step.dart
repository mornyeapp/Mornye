import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/onboarding/onboarding_stage.dart';
import 'package:mornye/screens/onboarding/onboarding_step.dart';

/// The cover fills with colour while the song comes in, and a ring of dots
/// around it opens into shapes one by one.
class SaveStep extends OnboardingStep {
  SaveStep(super.host);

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
    SoftShape.flower,
    SoftShape.clover,
    SoftShape.heart,
    SoftShape.sun,
  ];

  final _jolt = StageSpring(0, stiffness: 260, damping: .3);
  final _dots = [
    for (final _ in _shapes)
      (
        shape: ShapeMorph(SoftShape.circle, stiffness: 170, damping: .55),
        grown: StageSpring(0, stiffness: 190, damping: .42),
      ),
  ];

  int _quality = 1;
  bool _touched = false;
  double? _startedAt;
  double? _doneAt;
  double _saved = 0;

  @override
  OnboardingPage get page => OnboardingPage.save;
  @override
  Color get background => const Color(0xFFCFC3FB);
  @override
  Color get ink => _ink;
  @override
  (Color, Color) get echo => (const Color(0xFFFFCB2F), const Color(0xFF6B52D6));
  @override
  String get title => l10n.onboardingSaveTitle;
  @override
  String get message => l10n.onboardingSaveMessage;

  @override
  bool get waitingWhileStill =>
      super.waitingWhileStill ||
      (_doneAt == null && (!stage.isRead || _startedAt != null));

  @override
  void enter() {
    // A song that was saved stays saved.
    if (_doneAt != null) return;
    _startedAt = null;
    _saved = 0;
  }

  @override
  void update() {
    if (!stage.isRead && _startedAt == null && time > (_touched ? 9 : 2.1)) {
      _startedAt = stage.now;
      host.refresh();
    }
    final started = _startedAt;
    if (started != null && _doneAt == null) {
      final since = stage.now - started;
      _saved = stage.still
          ? 1
          : smooth(segment(since, .1, 1.6)) * .62 +
                smooth(segment(since, 1.5, 2.9)) * .38;
      if (_saved >= 1) {
        _doneAt = stage.now;
        _jolt.velocity = 9;
        HapticFeedback.mediumImpact();
        host.refresh();
      }
    }
    _jolt.step(stage.frame);
    for (final (i, dot) in _dots.indexed) {
      final open = _saved > (i + .5) / _dots.length;
      dot
        ..shape.to(open ? _shapes[i] : SoftShape.circle)
        ..shape.step(stage.frame)
        ..grown.target = open ? 1 : 0
        ..grown.step(stage.frame);
    }
  }

  void _start() {
    if (_startedAt != null) return;
    HapticFeedback.selectionClick();
    _startedAt = stage.now;
    host.refresh();
  }

  // For the same step on a computer.
  @protected
  double get saved => _saved;
  @protected
  double? get doneAt => _doneAt;
  @protected
  double get jolt => _jolt.value;
  @protected
  int get quality => _quality;

  @protected
  void pickQuality(int i) {
    _touched = true;
    _quality = i;
    HapticFeedback.selectionClick();
    host.refresh();
  }

  @protected
  Widget buildButton() => StageButton(
    color: _startedAt == null ? _ink : _rest,
    ink: _light,
    radius: BorderRadius.circular(39),
    label: _spoken,
    onPressed: _startedAt == null ? _start : null,
    child: CustomPaint(painter: _SavePainter(this, onButton: true)),
  );

  String get _spoken => _doneAt != null
      ? '${l10n.linkTransfersSongSaved}. ${l10n.onboardingPlaysOffline}'
      : l10n.dialogSave;

  @override
  HeroPose get hero => HeroPose(
    206,
    150,
    176 * (1 + _jolt.value * .012),
    34,
    turn: _jolt.value * .8 * math.pi / 180,
    saved: _saved,
  );

  @override
  void paintShapes(ShapeBrush brush) {
    final done = _doneAt;
    for (final (i, dot) in _dots.indexed) {
      final angle = (i - 5) * 26.4 * math.pi / 180;
      final come = stage.rise(time, after: .1 + i * .03, stiffness: 170);
      final cheer = done == null || stage.still
          ? 0.0
          : math.sin(
              segment(stage.now - done, i * .035, .45 + i * .035) * math.pi,
            );
      final distance = (137 + cheer * 9) * frame.scale;
      brush.fill(
        dot.grown.target > 0
            ? const Color(0xFF6B52D6)
            : const Color(0xFFB3A2F3),
        dot.shape,
        frame.x(206) + math.sin(angle) * distance,
        frame.y(150) - math.cos(angle) * distance,
        mix(8, 19, dot.grown.value) * come * frame.scale,
        _shapes[i] == SoftShape.heart ? 0 : angle * .5,
      );
    }
  }

  @override
  void paintScene(ShapeBrush brush) {
    final come = stage.rise(time, after: .18, stiffness: 170, damping: .65);
    final opacity = (come * 2).clamp(0.0, 1.0);
    brush
      ..text(
        SampleMusic.title(0),
        Offset(206, 317 + (1 - come) * 40),
        size: 24,
        color: _ink,
        weight: FontWeight.w700,
        tracking: -.025,
        anchor: .5,
        opacity: opacity,
      )
      ..text(
        SampleMusic.artist(0),
        Offset(206, 349 + (1 - come) * 40),
        size: 16,
        color: _ink,
        weight: FontWeight.w500,
        anchor: .5,
        opacity: opacity * .75,
      );
  }

  /// Drawn above the cover, whose lower edge it covers.
  @override
  void paintOver(ShapeBrush brush) {
    final done = _doneAt;
    if (done == null) return;
    final come = stage.rise(
      stage.now - done,
      after: .12,
      stiffness: 240,
      damping: .5,
    );
    if (come <= .02) return;
    final label = stage.text(
      l10n.onboardingPlaysOffline,
      size: 14,
      color: _ink,
      maxWidth: 220,
    );
    final width = label.width + 50;
    final canvas = brush.canvas
      ..save()
      ..translate(206, 275)
      ..rotate((1 - come) * -20 * math.pi / 180)
      ..scale(come);
    brush
      ..box(
        Rect.fromCenter(center: Offset.zero, width: width, height: 34),
        17,
        const Color(0xFFEFE9FF),
      )
      ..icon(Icons.airplanemode_active, Offset(22 - width / 2, 0), 17, _ink);
    label.paint(canvas, Offset(36 - width / 2, -label.height / 2));
    canvas.restore();
  }

  String get _label => _doneAt != null
      ? l10n.linkTransfersSongSaved
      : _startedAt != null
      ? '${(_saved * 100).round()}%'
      : l10n.dialogSave;

  @override
  Widget build(BuildContext context) => StagePoses(
    step: this,
    sizes: const [Size(356, 56), Size(356, 72)],
    place: (put) {
      final group = stage.rise(time, after: .26, stiffness: 170, damping: .65);
      final button = stage.rise(time, after: .34, stiffness: 170, damping: .65);
      put(0, 206, 414 + (1 - group) * 70, opacity: (group * 2).clamp(0.0, 1.0));
      put(
        1,
        206,
        492 + (1 - button) * 90,
        scale: 1 + _jolt.value * .008,
        opacity: (button * 2).clamp(0.0, 1.0),
      );
    },
    children: [
      StageGroup(
        labels: [
          l10n.profileQualityHiRes,
          l10n.profileQualityLossless,
          l10n.onboardingQualitySmall,
        ],
        selected: _quality,
        onPicked: pickQuality,
        color: _ink,
        ink: _light,
        restColor: _rest,
        restInk: _ink,
      ),
      StagePress(
        label: _spoken,
        onPressed: _startedAt == null ? _start : null,
        child: CustomPaint(painter: _SavePainter(this)),
      ),
    ],
  );

  @override
  Path entrance(double f) {
    final path = Path();
    final count = math.max(5, (stage.width / 82).round());
    final width = stage.width / count;
    for (var i = 0; i < count; i++) {
      final delay = const [2, 0, 3, 1, 4][i % 5];
      final height =
          (stage.height + 150) *
          smooth(segment(f, delay * .075, .66 + delay * .08));
      if (height <= 1) continue;
      path.addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(i * width - .5, -70, width + 1, height),
          Radius.circular(width / 2 - .5),
        ),
      );
    }
    return path;
  }
}

/// The button fills from the left while the song comes in.
class _SavePainter extends CustomPainter {
  _SavePainter(this.step, {this.onButton = false}) : super(repaint: step.stage);

  final SaveStep step;

  /// The button behind it paints its own colour, so the mouse shows on it.
  final bool onButton;

  @override
  void paint(Canvas canvas, Size size) {
    final brush = ShapeBrush(canvas, step.stage, loose: false);
    canvas
      ..save()
      ..clipRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          Radius.circular(size.height / 2),
        ),
      );
    if (step._startedAt == null) {
      if (!onButton) {
        canvas.drawRect(Offset.zero & size, Paint()..color = SaveStep._ink);
      }
      _paintLabel(brush, size, SaveStep._light, Icons.download);
    } else {
      canvas.drawRect(Offset.zero & size, Paint()..color = SaveStep._rest);
      final icon = step._doneAt == null ? null : Icons.check;
      _paintLabel(brush, size, SaveStep._ink, icon);
      canvas
        ..save()
        ..clipPath(_filled(size))
        ..drawRect(Offset.zero & size, Paint()..color = SaveStep._ink);
      _paintLabel(brush, size, SaveStep._light, icon);
      canvas.restore();
    }
    canvas.restore();
  }

  Path _filled(Size size) {
    final saved = step._saved;
    if (saved >= 1) return Path()..addRect(Offset.zero & size);
    final now = step.stage.now;
    final swell = 6 * math.sqrt(math.sin(saved * math.pi).abs());
    final path = Path()..moveTo(0, 0);
    for (var y = 0.0; y <= size.height; y += 4) {
      path.lineTo(size.width * saved + math.sin(y * .14 + now * 5) * swell, y);
    }
    return path
      ..lineTo(0, size.height)
      ..close();
  }

  void _paintLabel(ShapeBrush brush, Size size, Color color, IconData? icon) {
    final label = step.stage.text(
      step._label,
      size: 22,
      color: color,
      weight: FontWeight.w700,
      tracking: -.01,
      maxWidth: size.width - 90,
    );
    final middle = size.center(Offset(icon == null ? 0 : 15, 0));
    label.paint(
      brush.canvas,
      middle - Offset(label.width / 2, label.height / 2),
    );
    if (icon == null) return;
    final done = step._doneAt;
    final grown = done == null
        ? 1.0
        : step.stage.rise(step.stage.now - done, stiffness: 300, damping: .5);
    brush.canvas
      ..save()
      ..translate(middle.dx - label.width / 2 - 21, middle.dy)
      ..scale(grown.clamp(0.0, 1.4));
    brush.icon(icon, Offset.zero, 25, color);
    brush.canvas.restore();
  }

  @override
  bool shouldRepaint(_SavePainter oldDelegate) => true;
}
