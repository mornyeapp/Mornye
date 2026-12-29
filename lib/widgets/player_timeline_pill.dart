import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/mornye_theme.dart';

/// The line the times and the pills between them stand on under the Mornye
/// player's timeline: the height of the audio format plate at the default
/// text size.
const double mornyeTimelineLineHeight = 23;

/// How far that line is drawn up into the timeline's touch band, so it sits
/// close under the track.
const double mornyeTimelineLineLift = 12;

/// A line of text on the Mornye timeline line, such as a time. It is drawn
/// down by the plate's own padding, so both texts share a line, and keeps
/// its height: a row of times alone is as tall as it was.
class MornyeTimelineText extends StatelessWidget {
  const MornyeTimelineText({super.key, required this.child});

  /// The audio format plate's padding above its text.
  static const double inset = 3;

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Transform.translate(offset: const Offset(0, inset), child: child);
}

/// Centers [child] on the Mornye timeline line.
class MornyeTimelineLine extends StatelessWidget {
  const MornyeTimelineLine({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: mornyeTimelineLineHeight),
    child: Center(widthFactor: 1, heightFactor: 1, child: child),
  );
}

/// The touch target of a pill under the player's timeline. Material centers
/// the pill in it. Mornye sets the pill at its top, on the timeline line:
/// the target then reaches down from the pill and never up over the track.
class PlayerTimelinePillBox extends StatelessWidget {
  const PlayerTimelinePillBox({super.key, required this.child});

  final Widget child;

  /// The height it keeps clear for a finger.
  static double heightOf(BuildContext context) => context.isMornye ? 44 : 48;

  @override
  Widget build(BuildContext context) {
    final mornye = context.isMornye;
    final target = heightOf(context);
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: target, minWidth: target),
      child: mornye
          ? Align(
              alignment: Alignment.topCenter,
              widthFactor: 1,
              child: MornyeTimelineLine(child: child),
            )
          : Center(widthFactor: 1, child: child),
    );
  }
}
