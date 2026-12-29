import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';

/// Asks to turn the volume down before songs first go to a USB DAC. True
/// once the person says it is down.
Future<bool> showOutputVolumeQuestion(BuildContext context) async =>
    await showAppDialog<bool>(
      context: context,
      builder: (context) {
        final l10n = context.l10n;
        return AppAlertDialog(
          title: Center(
            heightFactor: 1,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const ExcludeSemantics(child: _FallingKnob()),
                const SizedBox(height: 16),
                Text(l10n.outputVolumeTitle, textAlign: TextAlign.center),
              ],
            ),
          ),
          content: Text(l10n.outputVolumeMessage, textAlign: TextAlign.center),
          actions: [
            AppDialogAction(
              onPressed: () => Navigator.pop(context, false),
              child: Text(l10n.outputNotNow),
            ),
            AppDialogAction(
              filled: true,
              onPressed: () => Navigator.pop(context, true),
              child: Text(l10n.outputVolumeDown),
            ),
          ],
        );
      },
    ) ??
    false;

/// A volume knob that turns itself down once.
class _FallingKnob extends StatelessWidget {
  const _FallingKnob();

  static const _loud = .82, _quiet = .14;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final still = MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: still ? _quiet : _loud, end: _quiet),
      duration: still
          ? Duration.zero
          : MotionPace.duration(const Duration(milliseconds: 1500)),
      // The card arrives first, then the knob turns.
      curve: const Interval(.28, 1, curve: Easing.emphasizedDecelerate),
      builder: (context, level, _) => CustomPaint(
        size: const Size.square(88),
        painter: _KnobPainter(level: level, scheme: scheme),
      ),
    );
  }
}

class _KnobPainter extends CustomPainter {
  const _KnobPainter({required this.level, required this.scheme});

  final double level;
  final ColorScheme scheme;

  @override
  void paint(Canvas canvas, Size size) {
    const start = math.pi * .75, sweep = math.pi * 1.5, stroke = 7.0;
    final centre = size.center(Offset.zero);
    final track = Rect.fromCircle(
      center: centre,
      radius: size.width / 2 - stroke / 2,
    );
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      track,
      start,
      sweep,
      false,
      line..color = scheme.surfaceContainerHighest,
    );
    canvas.drawArc(
      track,
      start,
      sweep * level,
      false,
      line..color = scheme.primary,
    );
    final knob = size.width / 2 - stroke * 2.1;
    canvas.drawCircle(centre, knob, Paint()..color = scheme.primaryContainer);
    final angle = start + sweep * level;
    final direction = Offset(math.cos(angle), math.sin(angle));
    canvas.drawLine(
      centre + direction * knob * .42,
      centre + direction * knob * .76,
      Paint()
        ..color = scheme.onPrimaryContainer
        ..strokeWidth = 5
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_KnobPainter old) =>
      old.level != level || old.scheme != scheme;
}
