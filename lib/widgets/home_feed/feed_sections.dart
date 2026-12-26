import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/home_feed/feed_host.dart';
import 'package:mornye/widgets/home_feed/feed_moods.dart';
import 'package:mornye/widgets/home_feed/feed_opening.dart';
import 'package:mornye/widgets/home_feed/feed_picks.dart';
import 'package:mornye/widgets/home_feed/feed_plan.dart';
import 'package:mornye/widgets/home_feed/feed_shelves.dart';
import 'package:mornye/widgets/home_feed/feed_songs.dart';

/// Space over a section's heading, and between it and its section.
const double feedSectionGap = 32;
const double feedHeadingGap = 10;

/// How far a heading starts inside its section, on the page title's edge.
const double feedHeadingInset = 8;

/// The name of a section, with the way to all of it.
class FeedHeading extends StatelessWidget {
  const FeedHeading({
    super.key,
    required this.title,
    required this.edge,
    this.onAll,
  });

  final String title;
  final double edge;
  final VoidCallback? onAll;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsetsDirectional.only(
      start: edge + feedHeadingInset,
      end: edge - 4,
    ),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 40),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ),
          ),
          if (onAll != null)
            AppIconButton(
              tooltip: '${context.l10n.searchShowAll}: $title',
              onPressed: onAll,
              icon: const AppIcon(Icons.arrow_forward_rounded),
            ),
        ],
      ),
    ),
  );
}

/// One section in its form, under its name.
class FeedSection extends StatelessWidget {
  const FeedSection({
    super.key,
    required this.block,
    required this.host,
    required this.edge,
  });

  final FeedBlock block;
  final FeedHost host;
  final double edge;

  /// From this many entries on, a section can also be seen as one whole page.
  static const _many = 8;

  @override
  Widget build(BuildContext context) {
    final section = block.section;
    final whole =
        block.form != FeedForm.moods &&
        (section.more != null || block.items.length >= _many);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (section.title.trim().isNotEmpty) ...[
          FeedHeading(
            title: section.title,
            edge: edge,
            onAll: whole ? () => host.openAll(context, section) : null,
          ),
          const SizedBox(height: feedHeadingGap),
        ],
        switch (block.form) {
          FeedForm.songs => FeedSongs(block: block, host: host, edge: edge),
          FeedForm.picks => FeedPicks(
            block: block,
            host: host,
            padding: EdgeInsetsDirectional.symmetric(horizontal: edge),
          ),
          FeedForm.artists => FeedArtists(block: block, host: host, edge: edge),
          FeedForm.records => FeedRecords(block: block, host: host, edge: edge),
          FeedForm.lists => FeedLists(block: block, host: host, edge: edge),
          FeedForm.moods => FeedMoods(block: block, host: host, edge: edge),
          FeedForm.covers => FeedCovers(block: block, host: host, edge: edge),
        },
      ],
    );
  }
}

/// The page of a home extension: its large pictures, then every section in
/// the form that suits what is in it.
class FeedSectionsSliver extends StatefulWidget {
  const FeedSectionsSliver({
    super.key,
    required this.sections,
    required this.host,
    required this.edge,
    this.opens = true,
    this.onFront,
  });

  final List<ExploreSection> sections;
  final FeedHost host;
  final double edge;

  /// Whether large pictures stand over the sections.
  final bool opens;

  /// The picture in front has changed; null without any.
  final ValueChanged<ExploreItem?>? onFront;

  @override
  State<FeedSectionsSliver> createState() => _FeedSectionsSliverState();
}

class _FeedSectionsSliverState extends State<FeedSectionsSliver> {
  late FeedPlan _plan = FeedPlan.of(widget.sections, opens: widget.opens);

  @override
  void initState() {
    super.initState();
    _tellPlain();
  }

  @override
  void didUpdateWidget(FeedSectionsSliver oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.sections, widget.sections)) {
      _plan = FeedPlan.of(widget.sections, opens: widget.opens);
      _tellPlain();
    }
  }

  void _tellPlain() {
    if (_plan.opening.isNotEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onFront?.call(null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final opens = _plan.opening.isNotEmpty;
    final lead = opens ? 1 : 0;
    return SliverList.builder(
      itemCount: _plan.blocks.length + lead + 1,
      itemBuilder: (context, index) {
        if (opens && index == 0) {
          return Padding(
            padding: EdgeInsets.fromLTRB(widget.edge, 12, widget.edge, 0),
            child: FeedOpening(
              pictures: _plan.opening,
              host: widget.host,
              onFront: widget.onFront,
            ),
          );
        }
        if (index == _plan.blocks.length + lead) {
          return const SizedBox(height: 24);
        }
        final block = _plan.blocks[index - lead];
        return Padding(
          key: ValueKey(('feed-section', block.section.uri, index)),
          padding: EdgeInsets.only(top: index == 0 ? 8 : feedSectionGap - 8),
          child: FeedSection(
            block: block,
            host: widget.host,
            edge: widget.edge,
          ),
        );
      },
    );
  }
}
