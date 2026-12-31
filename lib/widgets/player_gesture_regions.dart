import 'package:material_ui/material_ui.dart';
import 'package:mornye/routes/now_playing_route.dart';
import 'package:mornye/widgets/player_drag_region.dart';
import 'package:mornye/widgets/player_hold.dart';
import 'package:mornye/widgets/player_track_swipe.dart';
import 'package:mornye/widgets/up_next/up_next_stage.dart';

/// The footer opens the queue upwards and dismisses the route downwards.
/// Where the player folds into its queue, it does so under the finger.
class PlayerQueueSwipeRegion extends StatefulWidget {
  const PlayerQueueSwipeRegion({
    super.key,
    required this.onOpenQueue,
    required this.child,
  });

  final VoidCallback onOpenQueue;
  final Widget child;

  @override
  State<PlayerQueueSwipeRegion> createState() => _PlayerQueueSwipeRegionState();
}

class _PlayerQueueSwipeRegionState extends State<PlayerQueueSwipeRegion> {
  bool _forwarding = false;
  bool _pulling = false;
  double _total = 0;

  @override
  Widget build(BuildContext context) {
    final route = NowPlayingRoute.routeOf(context);
    final playerRoute = route is NowPlayingRoute ? route : null;
    final pageHeight = MediaQuery.sizeOf(context).height;
    final stage = UpNextScope.maybeOf(context);
    return PlayerDragRegion(
      axis: Axis.vertical,
      group: playerRoute?.verticalDrags,
      behavior: HitTestBehavior.translucent,
      onStart: (_) {
        _total = 0;
        _forwarding = false;
        _pulling = false;
      },
      onUpdate: (details) {
        if (_forwarding) {
          playerRoute?.updateDrag(details, pageHeight);
          return;
        }
        _total += details.primaryDelta ?? 0;
        // The recognizer has already applied the device's drag threshold.
        if (stage != null && (_pulling || _total < 0)) {
          _pulling = true;
          stage.pull(details.primaryDelta ?? 0);
        } else if (_total > 0 && playerRoute != null) {
          _forwarding = true;
          playerRoute
            ..startDrag()
            ..updateDrag(details, pageHeight);
        }
      },
      onEnd: (details) {
        if (_forwarding) {
          playerRoute?.endDrag(details, pageHeight);
        } else if (_pulling) {
          stage?.release(details.primaryVelocity ?? 0);
        } else if ((details.primaryVelocity ?? 0) < -300 || _total < -40) {
          widget.onOpenQueue();
        }
      },
      onCancel: () {
        if (_forwarding) playerRoute?.cancelDrag();
        if (_pulling && stage != null && stage.pulling) stage.close();
      },
      child: widget.child,
    );
  }
}

/// Artwork forwards vertical drags inside scroll views to the player route.
/// Upwards they fold the player into its queue, where it does that. Held, it
/// opens the player's designs.
class PlayerArtworkDragRegion extends StatelessWidget {
  const PlayerArtworkDragRegion({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final route = NowPlayingRoute.routeOf(context);
    final child = PlayerHold(child: this.child);
    if (route is! NowPlayingRoute) return PlayerTrackSwipeRegion(child: child);
    final pageHeight = MediaQuery.sizeOf(context).height;
    if (UpNextScope.maybeOf(context) != null) {
      // The footer's own region goes both ways.
      return PlayerTrackSwipeRegion(
        child: PlayerQueueSwipeRegion(onOpenQueue: () {}, child: child),
      );
    }
    return PlayerTrackSwipeRegion(
      child: PlayerDragRegion(
        axis: Axis.vertical,
        group: route.verticalDrags,
        onStart: (_) => route.startDrag(),
        onUpdate: (details) => route.updateDrag(details, pageHeight),
        onEnd: (details) => route.endDrag(details, pageHeight),
        onCancel: route.cancelDrag,
        child: child,
      ),
    );
  }
}

/// Hides the live cover while the route paints its captured dismissal cover
/// in its place ([NowPlayingRoute.pageArtworkOpacity]).
class PlayerTransitionArtwork extends StatelessWidget {
  const PlayerTransitionArtwork({
    super.key,
    required this.artworkKey,
    required this.child,
  });

  final GlobalKey artworkKey;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final route = NowPlayingRoute.routeOf(context);
    return AnimatedBuilder(
      animation: route?.animation ?? kAlwaysCompleteAnimation,
      child: child,
      builder: (_, child) => Opacity(
        key: artworkKey,
        opacity: route is NowPlayingRoute ? route.pageArtworkOpacity : 1,
        child: child,
      ),
    );
  }
}
