import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/widgets/home_feed/feed_host.dart';
import 'package:mornye/widgets/home_feed/feed_songs.dart';

/// The first three of a chart, or of songs chosen for someone, over the rows
/// of the others: the first one large, the second and the third beside each
/// other, all in one line where there is room.
class FeedPodium extends StatelessWidget {
  const FeedPodium({
    super.key,
    required this.host,
    required this.section,
    required this.songs,
    required this.width,
    this.ranked = true,
  });

  static const places = 3;

  final FeedHost host;
  final ExploreSection section;
  final List<ExploreItem> songs;
  final double width;

  /// Whether they say their places.
  final bool ranked;

  @override
  Widget build(BuildContext context) {
    const gap = 2.0;
    final wide = width >= 640;
    // Larger text needs more room under the numbers.
    final more = math.max(
      0.0,
      (MediaQuery.textScalerOf(context).scale(40) - 40) * 1.8,
    );
    const outer = Radius.circular(20), inner = Radius.circular(4);
    Widget place(int index, {required BorderRadiusDirectional corners}) =>
        FeedLeadSong(
          host: host,
          section: section,
          song: songs[index],
          among: songs,
          place: ranked ? index + 1 : null,
          flat: index == 0,
          corners: corners.resolve(Directionality.of(context)),
        );
    if (wide) {
      final lead = (width - gap * 2) / 2;
      return SizedBox(
        height: math.min(264, lead / 2) + more,
        child: Row(
          spacing: gap,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: lead,
              child: place(
                0,
                corners: const BorderRadiusDirectional.only(
                  topStart: outer,
                  topEnd: inner,
                  bottomStart: inner,
                  bottomEnd: inner,
                ),
              ),
            ),
            Expanded(
              child: place(
                1,
                corners: const BorderRadiusDirectional.all(inner),
              ),
            ),
            Expanded(
              child: place(
                2,
                corners: const BorderRadiusDirectional.only(
                  topStart: inner,
                  topEnd: outer,
                  bottomStart: inner,
                  bottomEnd: inner,
                ),
              ),
            ),
          ],
        ),
      );
    }
    return Column(
      spacing: gap,
      children: [
        SizedBox(
          height: math.min(190, width / 2) + more,
          child: place(
            0,
            corners: const BorderRadiusDirectional.only(
              topStart: outer,
              topEnd: outer,
              bottomStart: inner,
              bottomEnd: inner,
            ),
          ),
        ),
        SizedBox(
          height: (width / 2).clamp(150, 172) + more,
          child: Row(
            spacing: gap,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final index in const [1, 2])
                Expanded(
                  child: place(
                    index,
                    corners: const BorderRadiusDirectional.all(inner),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
