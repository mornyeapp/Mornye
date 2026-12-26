import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/page_choices.dart';
import 'package:mornye/widgets/motion/step_swap.dart';
import 'package:mornye/widgets/slider_hold.dart' show ScrubTime;

/// The song's length at the end of the Material player's line. A tap counts
/// down what is left instead, and the player keeps the choice.
class PlayerLengthClock extends StatefulWidget {
  const PlayerLengthClock({
    super.key,
    required this.seconds,
    required this.length,
    required this.format,
    required this.style,
    required this.scrubbing,
  });

  final int seconds;
  final int length;
  final String Function(num seconds) format;
  final TextStyle? style;
  final bool scrubbing;

  @override
  State<PlayerLengthClock> createState() => _PlayerLengthClockState();
}

class _PlayerLengthClockState extends State<PlayerLengthClock> {
  bool _left = PageChoices.playerTimeLeft;

  /// Kept while its text stays, as the length does all song long.
  ScrubTime? _shown;

  void _turn() {
    HapticFeedback.selectionClick();
    setState(() => _left = !_left);
    PageChoices.playerTimeLeft = _left;
  }

  ScrubTime _time(String text) {
    final shown = _shown;
    if (shown != null &&
        shown.text == text &&
        shown.style == widget.style &&
        shown.scrubbing == widget.scrubbing) {
      return shown;
    }
    return _shown = ScrubTime(
      text,
      style: widget.style,
      scrubbing: widget.scrubbing,
      alignment: Alignment.centerRight,
    );
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.format(
      (widget.length - widget.seconds).clamp(0, widget.length),
    );
    final clock = StepSwap(
      value: _left,
      step: _left ? 1 : -1,
      distance: 10,
      alignment: Alignment.centerRight,
      // U+2212, the minus that is as wide as a digit.
      child: _time(_left ? '\u2212$left' : widget.format(widget.length)),
    );
    if (isAndroidTv) return clock;
    // Keep the seek track in place when the player learns the duration.
    // Only turn the clock into a button once there is time to count down.
    final area = ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 48, minHeight: 32),
      child: Align(
        alignment: Alignment.centerRight,
        widthFactor: 1,
        heightFactor: 1,
        child: clock,
      ),
    );
    if (widget.length <= 0) return area;
    return Semantics(
      button: true,
      label: _left ? context.l10n.spokenTimeLeft(left) : null,
      excludeSemantics: _left,
      onTap: _turn,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _turn,
          excludeFromSemantics: true,
          child: area,
        ),
      ),
    );
  }
}
