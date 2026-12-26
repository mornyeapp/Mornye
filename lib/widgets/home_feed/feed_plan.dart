import 'package:flutter/foundation.dart';
import 'package:mornye/providers/explore_provider.dart';

/// The form a section takes on the page of a home extension.
enum FeedForm {
  /// Rows of songs, a chart with its places.
  songs,

  /// Songs chosen for one person: some of them large, none with a place. The
  /// app's own, never the form of an extension's section.
  picks,

  /// People in shapes of their own.
  artists,

  /// Records on a wall, one large and four small.
  records,

  /// Playlists as posters with their descriptions.
  lists,

  /// Tiles of moods and genres.
  moods,

  /// One row of covers.
  covers,
}

/// A large picture the page opens with.
@immutable
class FeedPicture {
  const FeedPicture(this.item, {this.heading = ''});

  final ExploreItem item;

  /// Said over its name: the service's own words, or its section.
  final String heading;
}

@immutable
class FeedBlock {
  FeedBlock(this.section, this.form) : items = uniqueItems(section.items);

  final ExploreSection section;
  final FeedForm form;

  /// The entries of [section], each once.
  final List<ExploreItem> items;

  static List<ExploreItem> uniqueItems(List<ExploreItem> items) {
    final seen = <(String, String, String)>{};
    return [
      for (final item in items)
        if (seen.add((item.type, item.id, item.uri))) item,
    ];
  }
}

/// What the page of a home extension shows, decided from its sections alone,
/// so every extension gets the same care.
@immutable
class FeedPlan {
  const FeedPlan({required this.opening, required this.blocks});

  /// With [opens] off, a head of another kind stands over the sections.
  factory FeedPlan.of(List<ExploreSection> sections, {bool opens = true}) {
    final filled = [
      for (final section in sections)
        if (section.items.isNotEmpty) section,
    ];
    final featured = filled.where((section) => section.isFeatured).firstOrNull;
    final opening = !opens
        ? const <FeedPicture>[]
        : featured == null
        ? _openingOf(filled)
        : [
            for (final item in featured.items.take(_mostFeatured))
              if (_hasPicture(item))
                FeedPicture(item, heading: item.heading?.trim() ?? ''),
          ];
    final blocks = <FeedBlock>[];
    for (final section in filled) {
      if (identical(section, featured) && opening.isNotEmpty) continue;
      blocks.add(
        FeedBlock(section, formOf(section, before: blocks.lastOrNull?.form)),
      );
    }
    return FeedPlan(opening: opening, blocks: blocks);
  }

  final List<FeedPicture> opening;
  final List<FeedBlock> blocks;

  static const _mostFeatured = 12;
  static const _mostOwn = 6;

  static bool _hasPicture(ExploreItem item) =>
      (item.coverUrl?.isNotEmpty ?? false) ||
      (item.featuredCoverUrl?.isNotEmpty ?? false);

  /// A page without large pictures of its own opens with the first of each
  /// section, under the section's name.
  static List<FeedPicture> _openingOf(List<ExploreSection> sections) {
    final taken = <(String, String)>{};
    final pictures = [
      for (final section in sections.where((section) => !section.isMoods))
        if (section.items
                .where(
                  (item) =>
                      _hasPicture(item) &&
                      !taken.contains((item.type, item.id)),
                )
                .firstOrNull
            case final item?)
          if (taken.add((item.type, item.id)))
            FeedPicture(item, heading: section.title),
    ];
    return pictures.length < 2 ? const [] : pictures.take(_mostOwn).toList();
  }

  /// The form of [section] below one in the form [before]: two walls or two
  /// runs of posters in a row would read as one, so the second is a plain row
  /// of covers.
  static FeedForm formOf(ExploreSection section, {FeedForm? before}) {
    if (section.isMoods) return FeedForm.moods;
    final types = {for (final item in section.items) item.type};
    final form = switch (types.length) {
      1 when types.first == 'track' => FeedForm.songs,
      1 when types.first == 'artist' => FeedForm.artists,
      1 when types.first == 'playlist' => FeedForm.lists,
      _
          when section.items.length > 2 &&
              types.every((type) => type == 'album' || type == 'playlist') =>
        FeedForm.records,
      _ => FeedForm.covers,
    };
    final repeats = form == FeedForm.records || form == FeedForm.lists;
    return repeats && before == form ? FeedForm.covers : form;
  }
}
