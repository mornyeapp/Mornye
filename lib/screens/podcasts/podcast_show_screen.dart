import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/catalog_track_selection.dart';
import 'package:mornye/controllers/collapsing_header_scroll_mixin.dart';
import 'package:mornye/controllers/selection_mode_mixin.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/podcast_episode_sort_provider.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/cover_palette.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/album_description.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/collection_hero/collection_hero.dart';
import 'package:mornye/widgets/collection_hero/hero_buttons.dart';
import 'package:mornye/widgets/collection_hero/hero_scope.dart'
    show collectionListMargin;
import 'package:mornye/widgets/collection_scaffold.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_selection.dart';
import 'package:mornye/widgets/desktop/desktop_media_row.dart';
import 'package:mornye/widgets/desktop/detail_header.dart';
import 'package:mornye/widgets/desktop/network_desktop_list.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/expressive_button_group.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/header_toolbar_actions.dart';
import 'package:mornye/widgets/loaded_sliver_fade_in.dart' show fadeLoadedState;
import 'package:mornye/widgets/mornye_artist_header.dart';
import 'package:mornye/widgets/motion/fold_away.dart';
import 'package:mornye/widgets/motion/glyph_swap.dart';
import 'package:mornye/widgets/podcasts/podcast_common.dart';
import 'package:mornye/widgets/podcasts/podcast_episode_row.dart';
import 'package:mornye/widgets/podcasts/podcast_selection_bar.dart';
import 'package:mornye/widgets/podcasts/show_episodes.dart';
import 'package:mornye/widgets/podcasts/show_placeholder.dart';
import 'package:mornye/widgets/spoken/spoken_now.dart';
import 'package:mornye/widgets/spoken/spoken_parts.dart';
import 'package:mornye/widgets/track_card.dart';
import 'package:share_plus/share_plus.dart' show ShareParams, SharePlus;
import 'package:url_launcher/url_launcher.dart';

/// The episodes of a show not followed, with any progress played from it.
final podcastPreviewEpisodesProvider = FutureProvider.autoDispose
    .family<List<PodcastEpisodeView>, String>((ref, feedUrl) async {
      final feed = await ref.watch(podcastPreviewProvider(feedUrl).future);
      ref.watch(podcastProgressRevisionProvider);
      final progress = await ref
          .watch(podcastProgressStoreProvider)
          .forCollection(feed.show.id);
      return List.unmodifiable([
        for (final episode in feed.episodes)
          PodcastEpisodeView(
            episode: episode,
            show: feed.show,
            progress: progress[episode.id],
          ),
      ]);
    });

/// The episode Play starts: the one in progress played last, else the first
/// not played in the order of [sort], else the first. Heard oldest first, it
/// goes on after the episode finished last. [all] is newest first.
PodcastEpisodeView? podcastPlayTarget(
  List<PodcastEpisodeView> all, {
  PodcastEpisodeSort sort = PodcastEpisodeSort.newest,
}) {
  PodcastEpisodeView? started;
  for (final view in all) {
    if (!view.isInProgress) continue;
    if (started == null ||
        view.progress!.updatedAt.isAfter(started.progress!.updatedAt)) {
      started = view;
    }
  }
  if (started != null) return started;
  if (sort == PodcastEpisodeSort.newest) {
    return all.where((view) => !view.isPlayed).firstOrNull ?? all.firstOrNull;
  }
  // Walk the original list from oldest to newest without reversing a copy.
  var last = all.length;
  for (var index = all.length - 1; index >= 0; index--) {
    final view = all[index];
    if (!view.isPlayed) continue;
    if (last == all.length ||
        view.progress!.updatedAt.isAfter(all[last].progress!.updatedAt)) {
      last = index;
    }
  }
  for (var i = last - 1; i >= 0; i--) {
    if (!all[i].isPlayed) return all[i];
  }
  return all.reversed.where((view) => !view.isPlayed).firstOrNull ??
      all.lastOrNull;
}

/// One show and its episodes, followed or not, found by its feed link.
class PodcastShowScreen extends ConsumerStatefulWidget {
  const PodcastShowScreen({super.key, required this.feedUrl, this.known});

  final String feedUrl;

  /// What the row it opened from showed, for while the feed loads.
  final PodcastSearchResult? known;

  @override
  ConsumerState<PodcastShowScreen> createState() => _PodcastShowScreenState();
}

class _PodcastShowScreenState extends ConsumerState<PodcastShowScreen>
    with
        SelectionModeMixin<PodcastShowScreen>,
        CollapsingHeaderScrollMixin<PodcastShowScreen> {
  PodcastEpisodeFilter _filter = PodcastEpisodeFilter.all;

  /// Only the episodes the page opened with as new, which the page with the
  /// large cover offers beside the filters.
  bool _onlyNew = false;
  bool _switched = false;
  final _backdrop = CollectionBackdrop();
  final _rows = CatalogTrackSelection<PodcastEpisodeView>((view, _) => view.id);
  ({
    List<PodcastEpisodeView> all,
    PodcastEpisodesQuery query,
    String? linkedId,
    bool subscribed,
    bool onlyNew,
  })?
  _inputs;
  List<PodcastEpisodeView> _visible = const [];
  PodcastEpisodeView? _target;
  int _downloaded = 0;

  /// The episodes new when the page opened or found by a refresh here, kept
  /// after it clears them.
  Set<String>? _newIds;
  bool _busy = false;

  /// How many are new: [_newIds], or what the list of shows said until the
  /// episodes are read.
  int _fresh = 0;

  /// What the page last showed, kept while Follow or Unfollow reads the
  /// episodes from another place.
  ({PodcastShow show, int count})? _last;
  List<PodcastEpisodeView>? _lastEpisodes;

  PodcastShowSummary? _followed(PodcastsState state) {
    final byId = state.byId(podcastShowId(widget.feedUrl));
    if (byId != null) return byId;
    for (final summary in state.shows) {
      if (summary.show.feedUrl == widget.feedUrl) return summary;
    }
    return null;
  }

  void _noteNew(String showId, List<PodcastEpisodeView> all) {
    final noted = _newIds;
    final found = {
      for (final view in all)
        if (view.isNew && !(noted?.contains(view.id) ?? false)) view.id,
    };
    if (noted != null && found.isEmpty) return;
    _newIds = {...?noted, ...found};
    if (found.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ignorePodcastFuture(
        ref.read(podcastsProvider.notifier).markShowSeen(showId),
      );
    });
  }

  PodcastEpisodeSort _watchSort(PodcastShow show) =>
      ref.watch(
        podcastEpisodeSortsProvider.select((sorts) => sorts[show.id]),
      ) ??
      podcastOwnSort(show);

  @override
  Widget build(BuildContext context) {
    final page = _showPage(context);
    // Material dissolves the loaded page over its placeholder, as an album
    // page does.
    return materialRefreshedLayout(context) &&
            !MediaQuery.disableAnimationsOf(context)
        ? SkeletonCrossfade(child: page)
        : page;
  }

  /// The row's words as a show, for a page that has no other shape to wait
  /// in.
  PodcastShow? get _knownShow {
    final known = widget.known;
    if (known == null || collectionHeroLayout(context)) return null;
    return PodcastShow(
      id: known.showId,
      feedUrl: known.feedUrl,
      title: known.title,
      author: known.author,
      imageUrl: known.imageUrl,
      categories: [?known.genre],
    );
  }

  Widget _showPage(BuildContext context) {
    final (isLoaded, followed) = ref.watch(
      podcastsProvider.select((state) => (state.isLoaded, _followed(state))),
    );
    if (!isLoaded) return _placeholderPage(context);
    final preview = followed == null
        ? ref.watch(podcastPreviewProvider(widget.feedUrl))
        : null;
    final resolvedId = preview?.value?.show.id;
    final summary =
        followed ??
        (resolvedId == null
            ? null
            : ref.watch(
                podcastsProvider.select((state) => state.byId(resolvedId)),
              ));
    final feed = preview?.value;
    if (summary == null && feed == null && (preview?.hasError ?? false)) {
      return _errorPage(
        context,
        preview!.error,
        () => ref.invalidate(podcastPreviewProvider(widget.feedUrl)),
      );
    }
    final show = summary?.show ?? feed?.show ?? _last?.show ?? _knownShow;
    if (show == null) {
      return _placeholderPage(context);
    }
    final query = PodcastEpisodesQuery(
      show.id,
      sort: _watchSort(show),
      filter: _filter,
    );
    final subscribed = summary != null;
    final read = subscribed
        ? ref.watch(podcastEpisodesProvider(show.id))
        : feed != null
        ? ref.watch(podcastPreviewEpisodesProvider(widget.feedUrl))
        : const AsyncLoading<List<PodcastEpisodeView>>();
    final kept = _lastEpisodes;
    // The feed is there a moment before what was heard of it.
    if (summary == null &&
        kept == null &&
        !read.hasValue &&
        !read.hasError &&
        collectionHeroLayout(context)) {
      return _placeholderPage(context);
    }
    final episodes = read.hasValue || read.hasError || kept == null
        ? read
        : AsyncData(kept);
    _lastEpisodes = episodes.value;
    final count =
        summary?.episodes ?? feed?.episodes.length ?? _last?.count ?? 0;
    if (summary != null || feed != null) _last = (show: show, count: count);
    final linkedId = feed?.linkedEpisode?.id;
    final all = episodes.value ?? const <PodcastEpisodeView>[];
    final inputs = (
      all: all,
      query: query,
      linkedId: linkedId,
      subscribed: subscribed,
      onlyNew: _onlyNew && collectionHeroLayout(context),
    );
    // Selections change much more often than the feed or its order.
    if (_inputs != inputs) {
      if (_inputs?.query.showId != show.id) _newIds = null;
      _inputs = inputs;
      if (subscribed && read.hasValue) _noteNew(show.id, all);
      _downloaded = all.where((view) => view.isDownloaded).length;
      _target = linkedId == null
          ? podcastPlayTarget(all, sort: query.sort)
          : all.where((view) => view.id == linkedId).firstOrNull;
      _visible = query.arrange(all);
      if (inputs.onlyNew) {
        final newIds = _newIds ?? const <String>{};
        _visible = [
          for (final view in _visible)
            if (newIds.contains(view.id)) view,
        ];
      } else if (linkedId != null &&
          _filter == PodcastEpisodeFilter.all &&
          query.sort == PodcastEpisodeSort.newest) {
        final index = _visible.indexWhere((view) => view.id == linkedId);
        if (index > 0) {
          _visible = [
            _visible[index],
            ..._visible.take(index),
            ..._visible.skip(index + 1),
          ];
        }
      }
      _rows.update(_visible);
      slideSelectIds = _rows.ids;
      // The menu starts an empty selection. Pruning must keep that mode.
      if (episodes.hasValue && selectedIds.isNotEmpty) {
        pruneSelectionBy(
          _rows.positionsFor(_visible).containsKey,
          exitIfEmpty: false,
        );
      }
    }
    _fresh = _newIds?.length ?? summary?.newEpisodes ?? 0;
    return _surface(
      context,
      show,
      (context) => _page(
        context,
        show: show,
        feed: feed,
        followed: subscribed,
        episodeCount: count,
        listed: episodes,
      ),
    );
  }

  Widget _surface(
    BuildContext context,
    PodcastShow show,
    WidgetBuilder builder,
  ) {
    if (!context.isMornye) return builder(context);
    return MornyeArtistSurface(
      imageSource: show.imageUrl,
      neutralActions: true,
      child: Builder(builder: builder),
    );
  }

  /// While the followed shows or the feed load: the page header and rows
  /// shaped like the episodes to come.
  Widget _placeholderPage(BuildContext context) => collectionHeroLayout(context)
      ? ShowPlaceholder(
          key: const ValueKey('show-placeholder'),
          known: widget.known,
        )
      : Scaffold(
          key: const ValueKey('show-placeholder'),
          body: CustomScrollView(
            physics: const NeverScrollableScrollPhysics(),
            slivers: [
              AppSliverHeader.page(title: ''),
              const SliverToBoxAdapter(
                child: TrackListSkeleton(itemCount: 8, showCoverHeader: true),
              ),
            ],
          ),
        );

  Widget _errorPage(
    BuildContext context,
    Object? error,
    VoidCallback onRetry,
  ) => Scaffold(
    key: const ValueKey('show-error'),
    body: CustomScrollView(
      slivers: [
        AppSliverHeader.page(title: ''),
        SliverFillRemaining(
          hasScrollBody: false,
          child: _FeedError(error: error, onRetry: onRetry),
        ),
      ],
    ),
  );

  Widget _page(
    BuildContext context, {
    required PodcastShow show,
    required bool followed,
    required int episodeCount,
    required AsyncValue<List<PodcastEpisodeView>> listed,
    PodcastFeed? feed,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final ids = _rows.ids;
    if (collectionHeroLayout(context)) {
      return DesktopListScope(
        onSelectAll: ids.isEmpty ? null : () => selectAll(ids),
        onClearSelection: isSelectionMode ? exitSelectionMode : null,
        child: _heroPage(
          context,
          show: show,
          followed: followed,
          episodeCount: episodeCount,
          listed: listed,
          feed: feed,
        ),
      );
    }
    return DesktopListScope(
      onSelectAll: ids.isEmpty ? null : () => selectAll(ids),
      onClearSelection: isSelectionMode ? exitSelectionMode : null,
      child: CollectionScaffold(
        scrollController: scrollController,
        isSelectionMode: isSelectionMode,
        onExitSelectionMode: exitSelectionMode,
        backgroundColor: colorScheme.surface,
        selectionBarBuilder: isSelectionMode
            ? _selectionBarBuilder(_visible, followed: followed)
            : null,
        appBar: _header(
          context,
          show: show,
          followed: followed,
          episodeCount: episodeCount,
          feed: feed,
          target: _target,
          visible: _visible,
        ),
        slivers: [
          // A Mornye computer shows the notes in the header.
          if (show.description.trim().isNotEmpty &&
              !(context.isMornye && isDesktopPlatform))
            SliverToBoxAdapter(
              child: AlbumDescription(
                title: show.title,
                description: show.description,
                underSheetEdge: !context.isMornye && !isDesktopPlatform,
              ),
            ),
          ...fadeLoadedState(
            context,
            _episodes(context, show, followed, listed),
            loading: !listed.hasValue && !listed.hasError,
            key: const ValueKey('podcast-episodes-state'),
          ),
          if (isDesktopPlatform)
            const SliverToBoxAdapter(
              child: SizedBox(height: desktopDetailBottomInset),
            ),
          const NavBarSliverSpacer(),
        ],
      ),
    );
  }

  /// The page in the Material style: how many episodes are new beside the
  /// cover, then the episodes under the months they came out in.
  Widget _heroPage(
    BuildContext context, {
    required PodcastShow show,
    required bool followed,
    required int episodeCount,
    required AsyncValue<List<PodcastEpisodeView>> listed,
    PodcastFeed? feed,
  }) {
    final pane = collectionFormOf(context) == CollectionForm.pane;
    final margin = EdgeInsets.symmetric(horizontal: collectionListMargin);
    final chips = _chips(context, followed: followed);
    return CollectionScaffold(
      scrollController: scrollController,
      isSelectionMode: isSelectionMode,
      onExitSelectionMode: exitSelectionMode,
      backgroundColor: Theme.of(context).colorScheme.surface,
      rowsHoldPlayer: true,
      selectionBarBuilder: isSelectionMode
          ? _selectionBarBuilder(_visible, followed: followed)
          : null,
      appBar: _heroHeader(
        context,
        show: show,
        followed: followed,
        episodeCount: episodeCount,
        feed: feed,
        pane: pane,
      ),
      slivers: [
        if (pane)
          SpokenPaneHead(
            key: const ValueKey('podcast-head'),
            child: Padding(
              padding: margin,
              child: SizedBox(
                height: SpokenChips.height,
                child: Row(
                  spacing: 16,
                  children: [
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, constraints) => _figure(
                          context,
                          episodeCount,
                          size: 32,
                          short: constraints.maxWidth < 280,
                        ),
                      ),
                    ),
                    FoldAway(
                      shown: chips != null,
                      keepRoom: true,
                      child: chips ?? const SizedBox.shrink(),
                    ),
                  ],
                ),
              ),
            ),
          )
        else
          SliverToBoxAdapter(
            key: const ValueKey('podcast-head'),
            // Follow brings the choices, Unfollow takes them away.
            child: FoldAway(
              shown: chips != null,
              child: chips == null
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: margin.copyWith(top: 6),
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: chips,
                      ),
                    ),
            ),
          ),
        ...fadeLoadedState(
          context,
          _heroEpisodes(context, show, followed, listed),
          loading: !listed.hasValue && !listed.hasError,
          key: const ValueKey('podcast-episodes-state'),
        ),
      ],
    );
  }

  void _choose(PodcastEpisodeFilter filter, {bool onlyNew = false}) =>
      setState(() {
        _filter = filter;
        _onlyNew = onlyNew;
        _switched = true;
      });

  /// All, New and Downloaded, and Not played once the menu chose it. Null
  /// where there is nothing to choose from, as for a show not followed.
  Widget? _chips(BuildContext context, {required bool followed}) {
    final l10n = context.l10n;
    final chips = <SpokenChip<(PodcastEpisodeFilter, bool)>>[
      (
        value: (PodcastEpisodeFilter.all, false),
        label: l10n.libraryFilterAll,
        count: null,
      ),
      if (followed)
        (
          value: (PodcastEpisodeFilter.all, true),
          label: l10n.podcastNew,
          count: _fresh,
        ),
      if (_filter == PodcastEpisodeFilter.unplayed)
        (
          value: (PodcastEpisodeFilter.unplayed, false),
          label: l10n.podcastFilterUnplayed,
          count: null,
        ),
      if (followed)
        (
          value: (PodcastEpisodeFilter.downloaded, false),
          label: l10n.podcastFilterDownloaded,
          count: _downloaded,
        ),
    ];
    if (chips.length < 2) return null;
    return SpokenChips(
      chips: chips,
      selected: (_filter, _onlyNew),
      onSelected: (choice) => _choose(choice.$1, onlyNew: choice.$2),
    );
  }

  /// How many episodes are new, or how many there are.
  Widget _figure(
    BuildContext context,
    int episodeCount, {
    double size = 34,
    bool short = false,
  }) {
    final l10n = context.l10n;
    final fresh = _fresh;
    final count = splitCount(
      fresh == 0
          ? l10n.podcastEpisodeCount(episodeCount)
          : short
          ? l10n.podcastNewCount(fresh)
          : l10n.podcastNewEpisodesCount(fresh),
    );
    return SpokenFigure(
      before: count.before,
      value: [count.number],
      after: count.after,
      size: size,
      phoneSize: 60,
    );
  }

  List<Widget> _heroEpisodes(
    BuildContext context,
    PodcastShow show,
    bool followed,
    AsyncValue<List<PodcastEpisodeView>> listed,
  ) {
    final l10n = context.l10n;
    final all = _filter == PodcastEpisodeFilter.all && !_onlyNew;
    if (!listed.hasValue || _visible.isEmpty && all) {
      return _episodes(context, show, followed, listed);
    }
    if (_visible.isEmpty) {
      final (icon, text) = _onlyNew
          ? (Icons.done_all, l10n.podcastNothingNew)
          : _filter == PodcastEpisodeFilter.downloaded
          ? (Icons.download_outlined, l10n.podcastDownloadsHere)
          : (Icons.done_all, l10n.podcastFilterUnplayedEmpty);
      return [
        SpokenFade(
          key: ValueKey((_filter, _onlyNew)),
          fades: _switched,
          sliver: SliverToBoxAdapter(
            child: SpokenEmpty(icon: icon, text: text),
          ),
        ),
      ];
    }
    final ids = _rows.ids;
    return [
      SpokenFade(
        key: ValueKey((_filter, _onlyNew)),
        fades: _switched,
        sliver: ShowEpisodeRows(
          views: _visible,
          newIds: followed ? _newIds ?? const {} : const {},
          canDownload: followed,
          speed: ref.watch(spokenSpeedProvider(show.id)),
          linkedId: _inputs?.linkedId,
          wrap: slideSelectRow,
          selectionOf: (id) => PodcastEpisodeSelection(
            active: isSelectionMode,
            selected: selectedIds.contains(id),
            onStart: () => enterSelectionMode(id),
            onTap: () => isDesktopPlatform
                ? _desktopSelectionClick(id, ids)
                : toggleSelection(id),
            onHold: () => holdToSelect(id),
            onModifierClick: (kind) => applyDesktopClick(id, kind, ids),
          ),
        ),
      ),
    ];
  }

  AlbumDetailHeader _heroHeader(
    BuildContext context, {
    required PodcastShow show,
    required bool followed,
    required int episodeCount,
    required bool pane,
    PodcastFeed? feed,
  }) {
    final l10n = context.l10n;
    final image = show.imageUrl;
    final hasImage = image != null && image.startsWith('http');
    final author = show.author.trim();
    final target = _target;
    // One of the show's episodes is in the player.
    final current = ref.watch(
      currentMediaItemProvider.select((item) {
        final now = item.value;
        return now != null &&
            mediaKindOf(now) == MediaKind.episode &&
            mediaCollectionOf(now) == show.id;
      }),
    );
    final playing = current && ref.watch(playbackPlayingProvider);
    final about = show.description.trim();
    final started = target?.isInProgress ?? false;
    void play() {
      if (current) {
        ignorePodcastFuture(
          ref.read(musicPlayerControllerProvider).togglePlayPause(playing),
        );
      } else if (target != null) {
        _play(target, _visible);
      }
    }

    final onFollow = _busy
        ? null
        : followed
        ? () => ignorePodcastFuture(_confirmUnfollow(show))
        : feed == null
        ? null
        : () => ignorePodcastFuture(_follow(feed));
    return AlbumDetailHeader(
      title: show.title,
      hero: HeroPictureKind.cover,
      heroFigure: _figure(context, episodeCount),
      columnNames: pane,
      expandedHeight: 0,
      showTitleInAppBar: false,
      showTitleListenable: showTitleNotifier,
      background: _background(context, image),
      paletteSource: hasImage ? image : null,
      blurAndScrimBackground: hasImage,
      coverBuilder: (context, size) => PodcastArtwork(
        key: const ValueKey('show-cover'),
        url: image,
        size: size,
        borderRadius: BorderRadius.zero,
      ),
      subtitle: author.isEmpty
          ? null
          : Builder(
              builder: (header) => Text(
                author,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: materialHeaderSubtitleStyle(header),
              ),
            ),
      meta: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (about.isNotEmpty) SpokenAbout(title: show.title, text: about),
          FoldAway(
            shown: target != null && !current,
            child: target == null
                ? const SizedBox.shrink()
                : _GoOn(
                    title: target.episode.title,
                    started: started,
                    onPressed: play,
                  ),
          ),
        ],
      ),
      actions: Builder(
        builder: (context) {
          if (HeroScope.placeOf(context) == HeroPlace.corner) {
            return HeroMainButton(
              icon: playing ? Icons.pause : Icons.play_arrow,
              label: playing
                  ? l10n.actionPause
                  : current || started
                  ? l10n.actionResume
                  : l10n.tooltipPlay,
              playing: playing,
              onPressed: current || target != null ? play : null,
            );
          }
          final scheme = Theme.of(context).colorScheme;
          final label = followed ? l10n.podcastFollowing : l10n.podcastFollow;
          return SpokenTools(
            width: 120,
            children: [
              SpokenPill(
                key: const ValueKey('podcast-follow'),
                label: label,
                selected: followed,
                fill: followed ? scheme.primaryContainer : scheme.primary,
                ink: followed ? scheme.onPrimaryContainer : scheme.onPrimary,
                onPressed: onFollow,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(
                      start: 12,
                      end: 16,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 6,
                      children: [
                        GlyphSwap(
                          value: followed,
                          child: AppIcon(
                            followed ? Icons.check : Icons.add,
                            size: 20,
                          ),
                        ),
                        Text(label),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
      appBarActions: [
        HeaderShareMore(
          onShare: () => _share(show),
          onMore: (button) => _showMenu(button, show, followed),
        ),
      ],
    );
  }

  CollectionSelectionBarBuilder _selectionBarBuilder(
    List<PodcastEpisodeView> visible, {
    required bool followed,
  }) {
    final allSelected =
        visible.isNotEmpty && selectedIds.length == visible.length;
    final selected = _rows.selectedInOrder(visible, selectedIds);
    final ids = _rows.ids;
    return (bottomPadding) => PodcastSelectionBar(
      selected: selected,
      allSelected: allSelected,
      followed: followed,
      onClose: exitSelectionMode,
      onToggleSelectAll: allSelected ? exitSelectionMode : () => selectAll(ids),
      onDownload: _downloadSelected,
      onRemoveDownloads: (views) =>
          ignorePodcastFuture(_removeSelectedDownloads(views)),
      bottomPadding: bottomPadding,
    );
  }

  /// Starts selecting from the show menu, with nothing selected yet.
  void _startSelecting() => setState(() {
    isSelectionMode = true;
    selectionAnchorId = null;
  });

  /// A click while selecting on a computer: a plain one toggles the episode,
  /// Shift selects a range.
  void _desktopSelectionClick(String id, List<String> ids) {
    final kind = desktopClickKind();
    applyDesktopClick(
      id,
      kind == DesktopClick.replace ? DesktopClick.toggle : kind,
      ids,
    );
  }

  /// Queues [views] in the order on screen and ends the selection.
  void _downloadSelected(List<PodcastEpisodeView> views) {
    final actions = ref.read(podcastActionsProvider);
    exitSelectionMode();
    showPodcastMessage(
      context,
      context.l10n.podcastSelectionDownloadStarted(views.length),
    );
    ignorePodcastFuture(() async {
      for (final view in views) {
        await actions.download(view.episode);
      }
    }());
  }

  Future<void> _removeSelectedDownloads(List<PodcastEpisodeView> views) async {
    final l10n = context.l10n;
    final actions = ref.read(podcastActionsProvider);
    final confirmed = await showAppConfirmDialog(
      context,
      title: l10n.podcastRemoveDownload,
      message: l10n.podcastSelectionRemoveDownloadMessage(views.length),
      confirmLabel: l10n.dialogRemove,
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    exitSelectionMode();
    for (final view in views) {
      await actions.removeDownload(view.episode);
    }
  }

  List<Widget> _episodes(
    BuildContext context,
    PodcastShow show,
    bool followed,
    AsyncValue<List<PodcastEpisodeView>> listed,
  ) {
    final l10n = context.l10n;
    final views = listed.hasValue ? _visible : null;
    final desktopList = context.isMornye && isDesktopPlatform;
    if (views == null) {
      if (listed.hasError) {
        return [
          SliverToBoxAdapter(
            child: _FeedError(
              error: listed.error,
              onRetry: () => followed
                  ? ref.invalidate(podcastEpisodeRecordsProvider(show.id))
                  : ref.invalidate(podcastPreviewProvider(widget.feedUrl)),
            ),
          ),
        ];
      }
      return [
        SliverToBoxAdapter(
          child: desktopList
              ? const AlbumTrackListSkeleton(itemCount: 8, showArtistLine: true)
              : const TrackListSkeleton(itemCount: 8),
        ),
      ];
    }
    if (views.isEmpty && desktopList) {
      // A short gray line, as the desktop's other empty lists.
      return [
        SliverToBoxAdapter(
          child: NetworkDesktopNote(
            message: switch (_filter) {
              PodcastEpisodeFilter.unplayed => l10n.podcastFilterUnplayedEmpty,
              PodcastEpisodeFilter.downloaded =>
                l10n.podcastDownloadsEmptyTitle,
              PodcastEpisodeFilter.all => l10n.podcastShowNoEpisodes,
            },
            detail: _filter == PodcastEpisodeFilter.downloaded
                ? l10n.podcastDownloadsEmptyMessage
                : null,
          ),
        ),
      ];
    }
    if (views.isEmpty) {
      final (icon, title, message) = switch (_filter) {
        PodcastEpisodeFilter.unplayed => (
          Icons.done_all,
          l10n.podcastFilterUnplayedEmpty,
          null,
        ),
        PodcastEpisodeFilter.downloaded => (
          Icons.download_outlined,
          l10n.podcastDownloadsEmptyTitle,
          l10n.podcastDownloadsEmptyMessage,
        ),
        PodcastEpisodeFilter.all => (
          Icons.podcasts,
          l10n.podcastShowNoEpisodes,
          null,
        ),
      };
      return [
        SliverToBoxAdapter(
          child: EmptyState(icon: icon, title: title, message: message),
        ),
      ];
    }
    final newIds = _newIds ?? const <String>{};
    final ids = _rows.ids;
    return [
      SliverPadding(
        // A computer lines the rows up with the header's artwork.
        padding: desktopList
            ? EdgeInsetsDirectional.only(
                start: desktopMediaListInset(context, detail: true),
                end: desktopMediaListInset(context, detail: true) - 8,
              )
            : EdgeInsets.symmetric(
                horizontal: wideListInset(context),
              ).copyWith(top: collectionRunTopGap(context)),
        sliver: SliverList.builder(
          itemCount: views.length,
          itemBuilder: (context, index) {
            final id = views[index].id;
            return TrackCardSegment.at(
              key: ValueKey(id),
              index: index,
              count: views.length,
              child: slideSelectRow(
                id,
                PodcastEpisodeRow(
                  view: views[index],
                  queue: views,
                  index: index,
                  canDownload: followed,
                  isNew: followed && newIds.contains(id),
                  selection: PodcastEpisodeSelection(
                    active: isSelectionMode,
                    selected: selectedIds.contains(id),
                    onStart: () => enterSelectionMode(id),
                    onTap: () => isDesktopPlatform
                        ? _desktopSelectionClick(id, ids)
                        : toggleSelection(id),
                    onHold: () => holdToSelect(id),
                    onModifierClick: (kind) => applyDesktopClick(id, kind, ids),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ];
  }

  Widget _background(BuildContext context, String? image) {
    final hasImage = image != null && image.startsWith('http');
    final width = hasImage ? metadataBackdropCacheExtent(context) : null;
    final empty = Theme.of(context).colorScheme.surfaceContainerHighest;
    return _backdrop.resolve(
      context,
      (image, width, empty),
      () => hasImage
          ? CachedCoverImage(
              imageUrl: image,
              fit: BoxFit.cover,
              memCacheWidth: width,
            )
          : ColoredBox(color: empty),
    );
  }

  Widget _header(
    BuildContext context, {
    required PodcastShow show,
    required bool followed,
    required int episodeCount,
    required PodcastEpisodeView? target,
    required List<PodcastEpisodeView> visible,
    PodcastFeed? feed,
  }) {
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;
    final image = show.imageUrl;
    final hasImage = image != null && image.startsWith('http');
    final category = show.categories.firstOrNull;
    return AlbumDetailHeader(
      title: show.title,
      immersive: context.isMornye,
      expandedHeight: calculateExpandedHeight(context),
      showTitleInAppBar: false,
      showTitleListenable: showTitleNotifier,
      backgroundColor: colorScheme.surface,
      background: _background(context, image),
      paletteSource: hasImage ? image : null,
      blurAndScrimBackground: hasImage,
      coverBuilder: (context, size) => PodcastArtwork(
        url: image,
        size: size,
        borderRadius: BorderRadius.zero,
      ),
      subtitle: show.author.trim().isEmpty
          ? null
          : Builder(
              builder: (header) => Text(
                show.author.trim(),
                textAlign: HeaderBeside.textAlignOf(header),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: isDesktopPlatform
                    ? desktopDetailSubtitleStyle(header)
                    // The album page's quiet line under the title.
                    : materialRefreshedLayout(context)
                    ? materialHeaderSubtitleStyle(header)
                    : TextStyle(
                        color: HeaderPalette.of(header).primary,
                        fontSize: context.tokens.headerSubtitleSize,
                        fontWeight: context.isMornye
                            ? FontWeight.w400
                            : FontWeight.w600,
                      ),
              ),
            ),
      meta: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 20),
        child: HeaderMetaRow(
          items: [
            if (episodeCount > 0)
              HeaderMetaItem(l10n.podcastEpisodeCount(episodeCount)),
            if (category != null && category.trim().isNotEmpty)
              HeaderMetaItem(category.trim()),
          ],
        ),
      ),
      desktopDescription: show.description.trim().isNotEmpty && context.isMornye
          ? AlbumDescription(
              title: show.title,
              description: show.description,
              inHeader: true,
            )
          : null,
      actions: PodcastShowActions(
        playLabel: target?.isInProgress ?? false
            ? l10n.actionResume
            : l10n.tooltipPlay,
        onPlay: target == null ? null : () => _play(target, visible),
        followed: followed,
        onFollow: _busy
            ? null
            : followed
            ? () => _confirmUnfollow(show)
            : feed == null
            ? null
            : () => _follow(feed),
      ),
      appBarActions: [
        HeaderShareMore(
          onShare: () => _share(show),
          onMore: (button) => _showMenu(button, show, followed),
        ),
      ],
    );
  }

  void _play(PodcastEpisodeView target, List<PodcastEpisodeView> visible) {
    final index = visible.indexWhere((view) => view.id == target.id);
    final player = ref.read(podcastEpisodePlayerProvider);
    ignorePodcastFuture(
      index < 0 ? player.play([target], 0) : player.play(visible, index),
    );
  }

  Future<void> _follow(PodcastFeed feed) async {
    setState(() => _busy = true);
    await runPodcastFeedAction(
      context,
      () => ref.read(podcastsProvider.notifier).followFeed(feed),
    );
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _confirmUnfollow(PodcastShow show) async {
    final l10n = context.l10n;
    final confirmed = await showAppConfirmDialog(
      context,
      title: l10n.podcastUnfollowTitle(show.title),
      message: l10n.podcastUnfollowMessage,
      confirmLabel: l10n.podcastUnfollow,
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    try {
      await ref.read(podcastsProvider.notifier).unfollow(show.id);
      // Without the show there are no downloads and nothing is new, and the
      // page drops both choices.
      _onlyNew = false;
      if (_filter == PodcastEpisodeFilter.downloaded) {
        _filter = PodcastEpisodeFilter.all;
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _share(PodcastShow show) => ignorePodcastFuture(
    SharePlus.instance
        .share(ShareParams(text: '${show.title}\n${show.link ?? show.feedUrl}'))
        .then((_) {}),
  );

  Future<void> _showMenu(
    BuildContext button,
    PodcastShow show,
    bool followed,
  ) async {
    final l10n = context.l10n;
    final website = show.link;
    await showHeaderMenu(
      button,
      subject: MenuSubject(
        title: show.title,
        subtitle: show.author,
        art: show.imageUrl,
        icon: Icons.podcasts,
      ),
      groups: [
        [
          ContextMenuAction(
            icon: Icons.sort,
            label: l10n.podcastSort,
            kind: MenuKind.hostedValue,
            value: switch (_sortOf(show)) {
              PodcastEpisodeSort.newest => l10n.podcastSortNewest,
              PodcastEpisodeSort.oldest => l10n.podcastSortOldest,
            },
            onSelected: () => _showSortMenu(button, show),
          ),
          ContextMenuAction(
            icon: Icons.filter_list,
            label: l10n.podcastFilter,
            kind: MenuKind.hostedValue,
            value: switch (_filter) {
              PodcastEpisodeFilter.all when _onlyNew => l10n.podcastNew,
              PodcastEpisodeFilter.all => l10n.podcastFilterAll,
              PodcastEpisodeFilter.unplayed => l10n.podcastFilterUnplayed,
              PodcastEpisodeFilter.downloaded => l10n.podcastFilterDownloaded,
            },
            onSelected: () => _showFilterMenu(button, followed),
          ),
          ContextMenuAction(
            icon: Icons.checklist,
            label: l10n.podcastSelectEpisodes,
            onSelected: _startSelecting,
          ),
        ],
        if (followed)
          [
            ContextMenuAction(
              icon: Icons.refresh,
              label: l10n.podcastRefresh,
              onSelected: () => ignorePodcastFuture(
                runPodcastFeedAction(
                  context,
                  () => ref.read(podcastsProvider.notifier).refresh(show.id),
                ),
              ),
            ),
            ContextMenuAction(
              icon: Icons.done_all,
              label: l10n.podcastMarkAllPlayed,
              kind: MenuKind.markPlayed,
              onSelected: () => ignorePodcastFuture(
                ref.read(podcastActionsProvider).markAllPlayed(show.id),
              ),
            ),
          ],
        [
          if (website != null && website.startsWith('http'))
            ContextMenuAction(
              icon: Icons.open_in_new_rounded,
              label: l10n.podcastOpenWebsite,
              kind: MenuKind.website,
              onSelected: () => ignorePodcastFuture(
                launchUrl(
                  Uri.parse(website),
                  mode: LaunchMode.externalApplication,
                ).then((_) {}),
              ),
            ),
          ContextMenuAction(
            icon: Icons.link,
            label: l10n.podcastCopyFeedLink,
            onSelected: () async {
              await Clipboard.setData(ClipboardData(text: show.feedUrl));
              if (mounted) {
                showPodcastMessage(context, l10n.podcastFeedLinkCopied);
              }
            },
          ),
          if (followed)
            ContextMenuAction(
              icon: Icons.remove_circle_outline,
              label: l10n.podcastUnfollow,
              kind: MenuKind.asks,
              destructive: true,
              onSelected: () => _confirmUnfollow(show),
            ),
        ],
      ],
    );
  }

  PodcastEpisodeSort _sortOf(PodcastShow show) =>
      ref.read(podcastEpisodeSortsProvider)[show.id] ?? podcastOwnSort(show);

  Future<void> _showSortMenu(BuildContext button, PodcastShow show) async {
    if (!button.mounted) return;
    final l10n = context.l10n;
    final sort = _sortOf(show);
    void pick(PodcastEpisodeSort sort) =>
        ref.read(podcastEpisodeSortsProvider.notifier).setSort(show, sort);
    await showHeaderMenu(
      button,
      choiceTitle: l10n.podcastSort,
      groups: [
        [
          ContextMenuAction(
            icon: Icons.arrow_downward,
            label: l10n.podcastSortNewest,
            checked: sort == PodcastEpisodeSort.newest,
            onSelected: () => pick(PodcastEpisodeSort.newest),
          ),
          ContextMenuAction(
            icon: Icons.arrow_upward,
            label: l10n.podcastSortOldest,
            checked: sort == PodcastEpisodeSort.oldest,
            onSelected: () => pick(PodcastEpisodeSort.oldest),
          ),
        ],
      ],
    );
  }

  Future<void> _showFilterMenu(BuildContext button, bool followed) async {
    if (!button.mounted) return;
    final l10n = context.l10n;
    void pick(PodcastEpisodeFilter filter) => _choose(filter);
    await showHeaderMenu(
      button,
      choiceTitle: l10n.podcastFilter,
      groups: [
        [
          ContextMenuAction(
            icon: Icons.list,
            label: l10n.podcastFilterAll,
            checked: _filter == PodcastEpisodeFilter.all && !_onlyNew,
            onSelected: () => pick(PodcastEpisodeFilter.all),
          ),
          ContextMenuAction(
            icon: Icons.radio_button_unchecked,
            label: l10n.podcastFilterUnplayed,
            checked: _filter == PodcastEpisodeFilter.unplayed,
            onSelected: () => pick(PodcastEpisodeFilter.unplayed),
          ),
          // A show not followed keeps no downloads.
          if (followed)
            ContextMenuAction(
              icon: Icons.download_done_rounded,
              label: l10n.podcastFilterDownloaded,
              checked: _filter == PodcastEpisodeFilter.downloaded,
              onSelected: () => pick(PodcastEpisodeFilter.downloaded),
            ),
        ],
      ],
    );
  }
}

/// Which episode Play goes on with, and another way to it.
class _GoOn extends StatelessWidget {
  const _GoOn({
    required this.title,
    required this.started,
    required this.onPressed,
  });

  final String title;
  final bool started;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ExpressivePressable.tracking(
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              AppIcon(
                Icons.play_arrow_rounded,
                size: 20,
                color: scheme.primary,
              ),
              Flexible(
                child: Text.rich(
                  emphasized(
                    started ? l10n.podcastGoOnWith : l10n.podcastNextEpisode,
                    title,
                    TextStyle(
                      color: scheme.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A feed that could not be read: why, in plain words, and Try again.
class _FeedError extends StatelessWidget {
  const _FeedError({required this.error, required this.onRetry});

  final Object? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final missing = error is PodcastShowWithoutFeed
        ? error as PodcastShowWithoutFeed
        : null;
    final title = missing?.title ?? context.l10n.podcastFeedErrorTitle;
    final label = missing == null
        ? context.l10n.podcastTryAgain
        : context.l10n.podcastOpenWebsite;
    final action = missing == null
        ? onRetry
        : () => ignorePodcastFuture(
            launchUrl(
              missing.page,
              mode: LaunchMode.externalApplication,
            ).then((_) {}),
          );
    return context.isMornye && isDesktopPlatform
        ? NetworkDesktopNote(
            message: title,
            detail: podcastFeedErrorText(context, error),
            action: NetworkDesktopCapsule(label: label, onPressed: action),
          )
        : EmptyState(
            icon: missing == null ? Icons.cloud_off_outlined : Icons.podcasts,
            title: title,
            message: podcastFeedErrorText(context, error),
            action: ExpressiveButton(
              tonal: true,
              onPressed: action,
              icon: AppIcon(
                missing == null ? Icons.refresh : Icons.open_in_new_rounded,
              ),
              child: Text(label),
            ),
          );
  }
}

/// Play (or Resume) and Follow under a show's title. Play is the one
/// filled button; Follow is tonal, with a check while following.
class PodcastShowActions extends StatelessWidget {
  const PodcastShowActions({
    super.key,
    required this.playLabel,
    required this.onPlay,
    required this.followed,
    required this.onFollow,
  });

  final String playLabel;
  final VoidCallback? onPlay;
  final bool followed;
  final VoidCallback? onFollow;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.tokens;
    final scheme = HeaderPalette.of(context);
    final followLabel = followed ? l10n.podcastFollowing : l10n.podcastFollow;
    final followIcon = followed ? Icons.check : Icons.add;
    if (context.isMornye) {
      final play = HeaderFilledButton(
        icon: Icons.play_arrow,
        label: playLabel,
        onPressed: onPlay,
      );
      final follow = HeaderFilledButton(
        icon: followIcon,
        label: followLabel,
        tonal: true,
        onPressed: onFollow,
      );
      if (isDesktopPlatform) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 10,
          children: [
            SizedBox(width: 160, child: play),
            SizedBox(width: 160, child: follow),
          ],
        );
      }
      return Row(
        children: [
          Expanded(child: play),
          const SizedBox(width: 12),
          Expanded(child: follow),
        ],
      );
    }
    final play = ExpressiveButton(
      onPressed: onPlay,
      icon: const AppIcon(Icons.play_arrow, size: 20),
      style: FilledButton.styleFrom(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        minimumSize: Size(0, tokens.minTouchTarget),
        shape: const StadiumBorder(),
      ),
      child: Text(playLabel, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
    final follow = ExpressiveButton(
      onPressed: onFollow,
      icon: GlyphSwap(value: followIcon, child: AppIcon(followIcon, size: 20)),
      style: FilledButton.styleFrom(
        backgroundColor: scheme.secondaryContainer,
        foregroundColor: scheme.onSecondaryContainer,
        minimumSize: Size(0, tokens.minTouchTarget),
        shape: const StadiumBorder(),
      ),
      child: Text(followLabel, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
    if (isDesktopPlatform) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [play, follow],
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final half = (constraints.maxWidth - tokens.gapMd) / 2;
        if (_fits(context, playLabel, half) &&
            _fits(context, followLabel, half)) {
          return ExpressiveButtonGroup(
            flexible: const {0, 1},
            spacing: tokens.gapMd,
            children: [play, follow],
          );
        }
        // Too narrow for both labels whole: Follow takes a round button
        // beside Play, as the album page's round actions do.
        return ExpressiveButtonGroup(
          flexible: const {0},
          spacing: tokens.gapMd,
          slotWidth: tokens.minTouchTarget,
          children: [
            play,
            HeaderCircleButton(
              icon: followIcon,
              tooltip: followLabel,
              selected: followed,
              onPressed: onFollow,
            ),
          ],
        );
      },
    );
  }

  /// Whether [label] shows whole on an icon button [width] wide: the icon,
  /// its gap and the button's padding take 76.
  static bool _fits(BuildContext context, String label, double width) {
    final painter = TextPainter(
      text: TextSpan(
        text: label,
        style: Theme.of(
          context,
        ).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final fits = painter.width + 76 <= width;
    painter.dispose();
    return fits;
  }
}
