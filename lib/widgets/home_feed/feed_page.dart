import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/app_choice_chip.dart' show AppChoiceChipGroup;
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/collection_hero/hero_buttons.dart';
import 'package:mornye/widgets/collection_scaffold.dart' show CollectionTint;
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/home_feed/feed_art.dart';
import 'package:mornye/widgets/home_feed/feed_host.dart';
import 'package:mornye/widgets/home_feed/feed_moods.dart';
import 'package:mornye/widgets/home_feed/feed_plan.dart';
import 'package:mornye/widgets/home_feed/feed_sections.dart';
import 'package:mornye/widgets/home_feed/feed_skeleton.dart';
import 'package:mornye/widgets/home_feed/feed_tone.dart';
import 'package:mornye/widgets/home_feed/feed_wall.dart';
import 'package:mornye/widgets/home_feed/feed_whole.dart';
import 'package:mornye/widgets/library_view_toggle.dart' show LibraryPill;
import 'package:mornye/widgets/loaded_sliver_fade_in.dart';

/// A page behind the page of a home extension: the whole of a section, or
/// the sections of a mood.
class FeedPage extends ConsumerStatefulWidget {
  const FeedPage({
    super.key,
    required this.title,
    required this.host,
    this.section,
    this.page,
    this.mood,
    this.form,
    this.note,
    this.below = const [],
  }) : assert(section != null || page != null);

  final String title;
  final FeedHost host;

  /// Its entries show at once, until the whole list is there.
  final ExploreSection? section;

  /// Where the extension keeps the rest. Without it [section] is all.
  final ExploreSectionPage? page;

  /// The colour of the mood whose page this is.
  final Color? mood;

  /// The form of [section], in place of the one its entries suggest.
  final FeedForm? form;

  /// Said after the count under the title.
  final String? note;

  /// Slivers that go on under the whole of [section].
  final List<Widget> below;

  @override
  ConsumerState<FeedPage> createState() => _FeedPageState();
}

class _FeedPageState extends ConsumerState<FeedPage> {
  /// The types a list of several can be narrowed to, in the order of Search.
  static const _types = ['track', 'album', 'playlist', 'artist'];

  /// A shorter list is seen whole anyway.
  static const _worthChoosing = 8;

  /// The bare shapes on the head of a mood's page.
  static const _shapes = 10;

  List<ExploreSection>? _read;
  FeedBlock? _all;

  /// The type in sight; null for all.
  String? _type;
  FeedBlock? _chosen;
  bool _arriving = false;

  Animation<double>? _entrance;

  /// Whether the page has come in. Its covers fly to their places until
  /// then, so the rest of a list waits for them to land.
  bool _stands = false;

  /// Whether the kinds to choose from come in under a head already seen.
  bool _filtersLate = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_stands || _entrance != null) return;
    // The offstage layout for Hero reports an entrance that has ended.
    final TransitionRoute<dynamic>? route = ModalRoute.of(context);
    final entrance = route is SteadyStartRoute<dynamic>
        ? route.entranceAnimation
        : route?.animation;
    if (entrance == null || entrance.isCompleted) {
      _stands = true;
    } else {
      _entrance = entrance..addStatusListener(_onEntrance);
    }
  }

  void _onEntrance(AnimationStatus status) {
    if (!status.isCompleted) return;
    _entrance?.removeStatusListener(_onEntrance);
    _entrance = null;
    setState(() => _stands = true);
  }

  @override
  void dispose() {
    _entrance?.removeStatusListener(_onEntrance);
    super.dispose();
  }

  /// One whole list. The rows look their songs up by the list they are in,
  /// so it changes only when the extension has answered.
  FeedBlock _blockOf(List<ExploreSection>? read) {
    final own = widget.section!;
    if (_all case final block? when identical(read, _read)) return block;
    _read = read;
    _chosen = null;
    final all = read == null || read.isEmpty ? own : read.first;
    final whole = all.items.length > own.items.length ? all : own;
    return _all = FeedBlock(whole, widget.form ?? FeedPlan.formOf(whole));
  }

  FeedBlock _chosenOf(FeedBlock all) {
    final type = _type;
    if (type == null) return all;
    if (_chosen case final block?) return block;
    final section = ExploreSection(
      uri: all.section.uri,
      title: all.section.title,
      items: [
        for (final item in all.items)
          if (item.type == type) item,
      ],
    );
    return _chosen = FeedBlock(section, FeedPlan.formOf(section));
  }

  void _choose(String? type) {
    if (type == _type) return;
    setState(() {
      _type = type;
      _chosen = null;
      _arriving = true;
    });
    // Only the tiles of the next frame arrive, not those of a later scroll.
    WidgetsBinding.instance.addPostFrameCallback((_) => _arriving = false);
  }

  @override
  Widget build(BuildContext context) {
    final page = widget.page;
    final answer = page == null
        ? null
        : ref.watch(exploreSectionPageProvider(page));
    final own = widget.section;
    final waits = answer != null && own != null && !_stands;
    final read = waits ? null : answer?.value;
    final loading = waits || (answer?.isLoading ?? false);
    // A service may answer with a page of sections instead of a list.
    final asSections = own == null || (read != null && read.length > 1);
    final block = asSections ? null : _blockOf(read);
    final items =
        block?.items ??
        [
          for (final section in read ?? [?own])
            if (!section.isMoods) ...section.items,
        ];
    final front = block?.form == FeedForm.moods
        ? null
        : (own?.items ?? items).map(feedCoverOf).nonNulls.firstOrNull;
    return CollectionTint(
      source: widget.mood == null ? front : null,
      color: widget.mood,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        // Under the tint, so that the head is in the page's own colours.
        body: Builder(
          builder: (context) => CustomScrollView(
            slivers: [
              ..._head(context, block, items, loading: loading),
              if (block == null)
                ..._sections(context, read, loading: loading)
              else
                ..._list(context, block, loading: loading),
              if (answer != null &&
                  answer.hasError &&
                  !loading &&
                  (block != null || read != null))
                SliverToBoxAdapter(child: _failed(context)),
              ...widget.below,
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
              const NavBarSliverSpacer(),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _sections(
    BuildContext context,
    List<ExploreSection>? read, {
    required bool loading,
  }) {
    final edge = searchSectionEdge(context);
    return [
      LoadedSliverFadeIn(
        key: const ValueKey('feed-sections'),
        loading: read == null && loading,
        sliver: read != null
            ? FeedSectionsSliver(
                sections: read,
                host: widget.host,
                edge: edge,
                opens: false,
              )
            : loading
            ? SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: FeedSkeleton(edge: edge, opens: false),
                ),
              )
            : SliverToBoxAdapter(child: _failed(context)),
      ),
    ];
  }

  List<Widget> _list(
    BuildContext context,
    FeedBlock block, {
    required bool loading,
  }) {
    final filters = _filters(context, block);
    if (filters == null) _filtersLate = true;
    return [
      if (filters != null)
        SliverToBoxAdapter(
          child: _GrowIn(late: _filtersLate, child: filters),
        ),
      const SliverToBoxAdapter(child: SizedBox(height: 16)),
      FeedWhole(
        block: _chosenOf(block),
        tags: widget.section!,
        ranked: widget.section!.isRanked && _type == null,
        host: widget.host,
        edge: searchSectionEdge(context),
        arriving: () => _arriving,
      ),
      if (loading)
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.all(28),
            child: Center(child: AppLoadingIndicator()),
          ),
        ),
    ];
  }

  Widget _failed(BuildContext context) {
    final edge = searchSectionEdge(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(edge, 16, edge, 8),
      child: ErrorCard(
        inline: true,
        error: context.l10n.searchFeedLoadFailed,
        colorScheme: Theme.of(context).colorScheme,
        onRetry: () => ref.invalidate(exploreSectionPageProvider(widget.page!)),
      ),
    );
  }

  /// The page's covers at once, or shapes where it has none of its own. A
  /// page with too few of either keeps the plain title.
  List<Widget> _head(
    BuildContext context,
    FeedBlock? block,
    List<ExploreItem> items, {
    required bool loading,
  }) {
    final pieces = _piecesOf(context, block, items);
    if (pieces.length < FeedWall.fewest) {
      final theme = Theme.of(context);
      return [
        AppSliverHeader.page(title: widget.title),
        if (widget.note case final note?)
          SliverPadding(
            padding: EdgeInsets.symmetric(
              horizontal: searchSectionEdge(context) + 8,
            ),
            sliver: SliverToBoxAdapter(
              child: Text(
                note,
                style: theme.textTheme.bodyLarge!.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
      ];
    }
    final songs = switch (block?.form) {
      FeedForm.songs || FeedForm.picks => block!.items,
      _ => null,
    };
    final wall = FeedWall(
      title: widget.title,
      pieces: pieces,
      edge: searchSectionEdge(context),
      turning: loading,
      meta: block == null || block.form == FeedForm.moods
          ? null
          : _countOf(context, block, loading: loading),
      action: songs == null || songs.length < 2
          ? null
          : HeroMainButton(
              icon: Icons.download_rounded,
              label: context.l10n.downloadAllCount(songs.length),
              onPressed: () =>
                  widget.host.takeAll(context, ref, songs, title: widget.title),
            ),
    );
    return [wall];
  }

  List<WallPiece> _piecesOf(
    BuildContext context,
    FeedBlock? block,
    List<ExploreItem> items,
  ) {
    final brightness = Theme.of(context).brightness;
    WallPiece shape(
      int index,
      Color color, {
      double lighter = 0,
      ExploreItem? item,
    }) => WallPiece(
      item: item,
      shape: feedPortraits[index % feedPortraits.length],
      color: feedMoodShade(color, brightness, lighter),
    );
    if (widget.mood case final mood?) {
      // The covers that have come in take the places of its bare shapes.
      final covers = WallPiece.of(items);
      return [
        for (var i = 0; i < math.max(_shapes, covers.length); i++)
          shape(
            i,
            mood,
            lighter: const [0.0, -9.0, 7.0][i % 3],
            item: covers.elementAtOrNull(i)?.item,
          ),
      ];
    }
    if (block?.form != FeedForm.moods) return WallPiece.of(items);
    return [
      for (final (index, item) in items.take(24).indexed)
        shape(index, feedMoodColor(item, index)),
    ];
  }

  /// "12 albums · 8 playlists". While the rest is on its way it says only
  /// what the service has promised.
  String _countOf(
    BuildContext context,
    FeedBlock block, {
    required bool loading,
  }) {
    final counts = _countsOf(block);
    final total = loading && counts.length == 1 ? widget.section?.total : null;
    if (loading && total == null) return '';
    final l10n = context.l10n;
    return [
      for (final MapEntry(key: type, value: count) in counts.entries)
        switch (type) {
          'album' => l10n.queueAlbumCount(total ?? count),
          'playlist' => l10n.queuePlaylistCount(total ?? count),
          'artist' => l10n.collectionArtistCount(total ?? count),
          _ => l10n.tracksCount(total ?? count),
        },
      ?widget.note,
    ].join(' · ');
  }

  static Map<String, int> _countsOf(FeedBlock block) => {
    for (final type in _types)
      if (block.items.where((item) => item.type == type).length case final count
          when count > 0)
        type: count,
  };

  /// One pill for each type of a long list that has several.
  Widget? _filters(BuildContext context, FeedBlock block) {
    if (block.items.length < _worthChoosing) return null;
    final types = _countsOf(block).keys;
    if (types.length < 2) return null;
    final l10n = context.l10n;
    // Pills carry 4 of their gap on each side.
    final edge = searchSectionEdge(context) - 4;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.fromLTRB(edge, 12, edge, 0),
      child: AppChoiceChipGroup(
        child: Row(
          children: [
            for (final type in [null, ...types])
              LibraryPill(
                key: ValueKey('feed-type-$type'),
                label: switch (type) {
                  null => l10n.historyFilterAll,
                  'album' => l10n.searchAlbums,
                  'playlist' => l10n.searchPlaylists,
                  'artist' => l10n.searchArtists,
                  _ => l10n.searchSongs,
                },
                selection: type == _type ? 1 : 0,
                selected: type == _type,
                onTap: () => _choose(type),
              ),
          ],
        ),
      ),
    );
  }
}

/// Makes room for [child] in place where it comes in [late], under what is
/// already in sight.
class _GrowIn extends StatelessWidget {
  const _GrowIn({required this.late, required this.child});

  final bool late;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final motion = AppMotion.surface(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: late ? 0 : 1, end: 1),
      duration: motion.duration,
      curve: motion.curve,
      child: child,
      builder: (context, value, child) {
        final shown = value.clamp(0.0, 1.0);
        return ClipRect(
          clipBehavior: shown < 1 ? Clip.hardEdge : Clip.none,
          child: Align(
            alignment: AlignmentDirectional.topStart,
            heightFactor: shown,
            child: Opacity(opacity: shown, child: child),
          ),
        );
      },
    );
  }
}
