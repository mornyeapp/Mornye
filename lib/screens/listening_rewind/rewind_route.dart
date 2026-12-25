import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show MaterialLocalizations;
import 'package:mornye/screens/listening_rewind/opening_pages.dart';
import 'package:mornye/screens/listening_rewind/rewind_number.dart';
import 'package:mornye/screens/listening_rewind/rewind_story.dart';
import 'package:mornye/services/listening_rewind.dart';
import 'package:mornye/theme/app_motion.dart';

/// The card a story opens out of and closes back into.
class RewindOrigin {
  const RewindOrigin({
    required this.card,
    required this.corners,
    required this.digits,
    required this.number,
  });

  /// In the coordinates of the navigator the story opens on.
  final Rect card;
  final BorderRadius corners;
  final List<DigitPlace> digits;

  /// The card's own number, which the story goes on with.
  final RewindNumber number;
}

/// Plays the Rewind of [period] above the shell chrome, out of [origin] when
/// a card opens it.
Future<void> openListeningRewind(
  BuildContext context,
  ListeningRewindPeriod period, {
  RewindOrigin? origin,
}) {
  final route = RewindRoute(period: period, origin: origin);
  Navigator.of(context, rootNavigator: true).push(route);
  // The card is on its own again only once the story is gone.
  return route.completed;
}

class RewindRoute extends PageRoute<void> with SteadyStartRoute<void> {
  // A full screen dialog leaves the page below where it is.
  RewindRoute({required this.period, this.origin})
    : super(fullscreenDialog: true);

  final ListeningRewindPeriod period;
  final RewindOrigin? origin;

  bool get _still => MediaQuery.disableAnimationsOf(navigator!.context);

  @override
  Color? get barrierColor => null;
  @override
  String? get barrierLabel => null;
  @override
  bool get maintainState => true;
  @override
  Duration get transitionDuration =>
      _still ? Duration.zero : const Duration(milliseconds: 700);

  @override
  Simulation? createSimulation({required bool forward}) {
    if (_still) return null;
    return SpringSimulation(
      SpringDescription.withDampingRatio(
        mass: 1,
        stiffness: forward ? 96 : 130,
        ratio: .95,
      ),
      controller!.value,
      forward ? 1 : 0,
      0,
      tolerance: const Tolerance(distance: .002, velocity: .02),
    );
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => Semantics(
    scopesRoute: true,
    explicitChildNodes: true,
    label: MaterialLocalizations.of(context).dialogLabel,
    child: ListeningRewindScreen(period: period, origin: origin),
  );

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final origin = this.origin;
    if (origin == null) {
      return FadeTransition(
        opacity: animation.drive(CurveTween(curve: Curves.easeOut)),
        child: child,
      );
    }
    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) {
        // Lands on the card rather than vanishing over it.
        final gone = animation.status == AnimationStatus.reverse
            ? (animation.value / .22).clamp(0.0, 1.0)
            : 1.0;
        return Opacity(
          opacity: gone,
          child: ClipRRect(
            clipper: animation.isCompleted
                ? null
                : _Opening(origin, animation.value),
            clipBehavior: animation.isCompleted ? Clip.none : Clip.antiAlias,
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

/// The part of the window the story fills, from its card to all of it.
class _Opening extends CustomClipper<RRect> {
  const _Opening(this.origin, this.opened);

  final RewindOrigin origin;
  final double opened;

  @override
  RRect getClip(Size size) => RRect.fromRectAndCorners(
    Rect.lerp(origin.card, Offset.zero & size, opened)!,
    topLeft: origin.corners.topLeft * math.max(0, 1 - opened),
    topRight: origin.corners.topRight * math.max(0, 1 - opened),
    bottomLeft: origin.corners.bottomLeft * math.max(0, 1 - opened),
    bottomRight: origin.corners.bottomRight * math.max(0, 1 - opened),
  );

  @override
  bool shouldReclip(_Opening oldClipper) =>
      oldClipper.opened != opened || oldClipper.origin != origin;
}
