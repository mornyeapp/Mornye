import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/music_player_provider.dart'
    show queueAddedByHand;
import 'package:mornye/widgets/animation_utils.dart' show AnimatedBadge;
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;

/// Bumps [child], the mini player's cover, once each time songs are put in
/// the queue by hand (Play next, Add to queue), as a destination's badge
/// bumps for a new download: the player says it took them as the menu
/// closes.
///
/// Only the Material style, at every size but TV; reduced motion keeps it
/// still. Paint only, and nothing ticks at rest.
class QueueAddedNudge extends StatelessWidget {
  const QueueAddedNudge({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!materialRefreshedLayout(context)) return child;
    return ValueListenableBuilder<int>(
      valueListenable: queueAddedByHand,
      builder: (context, added, child) =>
          AnimatedBadge(count: added, child: child!),
      child: child,
    );
  }
}
