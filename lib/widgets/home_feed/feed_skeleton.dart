import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/home_feed/feed_opening.dart';
import 'package:mornye/widgets/home_feed/feed_sections.dart';
import 'package:mornye/widgets/home_feed/feed_shelves.dart';
import 'package:mornye/widgets/home_feed/feed_songs.dart';
import 'package:mornye/widgets/home_stage/stage_layout.dart';

/// Stands where the page of a home extension will: its opening, a run of
/// songs and a row of people, or the shelves of a page behind it.
class FeedSkeleton extends StatelessWidget {
  const FeedSkeleton({super.key, required this.edge, this.opens = true});

  final double edge;

  /// Whether the page starts with its opening. A page behind it has covers in
  /// its head, and shelves of playlists below them.
  final bool opens;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final page = constraints.maxWidth;
      final width = page - edge * 2;
      final form = FeedOpening.formOf(context)(
        width,
        textScale: MediaQuery.textScalerOf(context).scale(16) / 16,
      );
      final row = feedSongHeight(context);
      final rows = page >= 640 ? 4 : 5;
      final person = FeedArtists.sideFor(page);
      Widget heading() => Padding(
        padding: EdgeInsetsDirectional.only(
          start: edge + feedHeadingInset,
          top: feedSectionGap + 2,
          bottom: feedHeadingGap + 10,
        ),
        child: const SkeletonBox(width: 150, height: 20, borderRadius: 6),
      );
      Widget shelf(
        double itemWidth,
        double height, {
        required double gap,
        required double radius,
      }) => SizedBox(
        height: height,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.symmetric(horizontal: edge),
          itemCount: (page / itemWidth).ceil(),
          separatorBuilder: (_, _) => SizedBox(width: gap),
          itemBuilder: (_, _) => SkeletonBox(
            width: itemWidth,
            height: height,
            borderRadius: radius,
          ),
        ),
      );
      final cover = FeedCovers.sideFor(page);
      return ExcludeSemantics(
        child: ShimmerLoading(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: opens
                ? [
                    Padding(
                      padding: EdgeInsets.fromLTRB(edge, 12, edge, 0),
                      child: Row(
                        spacing: StageForm.gap,
                        children: [
                          SkeletonBox(
                            width: form.frontWidth(
                              width,
                              form.strips.length + 1,
                            ),
                            height: form.height,
                            borderRadius: StageForm.corner,
                          ),
                          for (final strip in form.strips)
                            SkeletonBox(
                              width: strip,
                              height: form.height,
                              borderRadius: math.min(
                                strip / 2,
                                StageForm.corner,
                              ),
                            ),
                        ],
                      ),
                    ),
                    SizedBox(height: form.playRadius * 0.24),
                    heading(),
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: edge),
                      child: Column(
                        spacing: 2,
                        children: [
                          for (var i = 0; i < rows; i++)
                            SkeletonBox(
                              width: width,
                              height: row,
                              borderRadius: i == 0 || i == rows - 1 ? 20 : 4,
                            ),
                        ],
                      ),
                    ),
                    heading(),
                    shelf(person, person, gap: 18, radius: person / 2),
                  ]
                : [
                    heading(),
                    shelf(
                      FeedPoster.widthFor(page),
                      FeedPoster.heightOf(context, wide: page >= 640),
                      gap: 8,
                      radius: 28,
                    ),
                    for (var i = 0; i < 2; i++) ...[
                      heading(),
                      shelf(cover, cover, gap: 12, radius: 20),
                      SizedBox(height: FeedCaption.heightOf(context)),
                    ],
                  ],
          ),
        ),
      );
    },
  );
}
