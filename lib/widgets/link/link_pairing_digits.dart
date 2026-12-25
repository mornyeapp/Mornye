import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show Theme;
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/widgets/link/link_digit_shapes.dart';

/// Six digits to type or to compare with another screen, each in the shape
/// and colour it has on every device. Screen readers read them one by one.
class LinkPairingDigits extends StatefulWidget {
  const LinkPairingDigits(this.digits, {super.key});

  final String digits;

  @override
  State<LinkPairingDigits> createState() => _LinkPairingDigitsState();
}

class _LinkPairingDigitsState extends State<LinkPairingDigits>
    with SingleTickerProviderStateMixin {
  /// The shapes come in, then step forward once, one after another.
  static const _seconds = 3.0;

  late final _clock = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3000),
  );
  LinkDigitPainter? _painter;
  String? _family;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final font = Theme.of(context).textTheme.titleLarge ?? const TextStyle();
    if (_painter == null || font.fontFamily != _family) {
      _painter?.dispose();
      _painter = LinkDigitPainter(font);
      _family = font.fontFamily;
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      _clock.value = 1;
    } else if (_clock.isDismissed) {
      _clock.forward();
    }
  }

  @override
  void didUpdateWidget(LinkPairingDigits oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.digits == widget.digits) return;
    if (!MediaQuery.disableAnimationsOf(context)) _clock.forward(from: 0);
  }

  @override
  void dispose() {
    _clock.dispose();
    _painter?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // One row leaves a low screen room for the buttons under the code.
    final low = MediaQuery.sizeOf(context).height < 480;
    final digits = [
      for (final digit in widget.digits.split('')) ?int.tryParse(digit),
    ];
    final columns = low || digits.length != 6 ? digits.length : 3;
    final cell = low ? 50.0 : 74.0;
    return Semantics(
      label: widget.digits.split('').join(' '),
      excludeSemantics: true,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: linkCodePaper,
            borderRadius: BorderRadius.circular(low ? 22 : 28),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: CustomPaint(
              size: Size(
                columns * cell,
                (digits.length / math.max(1, columns)).ceil() * cell,
              ),
              painter: _CodePainter(_clock, _painter!, digits, columns, cell),
            ),
          ),
        ),
      ),
    );
  }
}

class _CodePainter extends CustomPainter {
  _CodePainter(this.clock, this.shapes, this.digits, this.columns, this.cell)
    : super(repaint: clock);

  final Animation<double> clock;
  final LinkDigitPainter shapes;
  final List<int> digits;
  final int columns;
  final double cell;

  @override
  void paint(Canvas canvas, Size size) {
    final t = clock.value * _LinkPairingDigitsState._seconds;
    for (final (i, digit) in digits.indexed) {
      final come = clock.value == 1
          ? 1.0
          : springAt(t - .1 - i * .07, stiffness: 190, damping: .6);
      final beat = math.sin(segment(t, 1.35 + i * .2, 1.85 + i * .2) * math.pi);
      shapes.paint(
        canvas,
        digit,
        (i % columns + .5) * cell,
        (i ~/ columns + .5) * cell,
        cell * .43 * come * (1 + beat * .1),
        turn: (1 - math.min(1, come)) * -1.4,
      );
    }
  }

  @override
  bool shouldRepaint(_CodePainter oldDelegate) => true;
}
