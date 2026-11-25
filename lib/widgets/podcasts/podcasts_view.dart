import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/screens/podcasts/podcast_downloads_screen.dart';
import 'package:mornye/screens/podcasts/podcast_list_screens.dart';
import 'package:mornye/services/podcasts/podcast_opml.dart'
    show PodcastOpmlException;
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/app_refresh_indicator.dart';
import 'package:mornye/widgets/app_search_field.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_scroll_arrows.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/podcasts/podcast_common.dart';
import 'package:mornye/widgets/podcasts/podcast_show_tiles.dart';
import 'package:mornye/widgets/track_card.dart';

/// Rows the main view shows of Continue listening and of New episodes.
const _continueLimit = 3;
const _latestLimit = 5;
const _chartShelfLimit = 20;

/// Podcasts: followed shows, new episodes and finding more.
class PodcastsView extends ConsumerStatefulWidget {
  const PodcastsView({super.key, this.showHeader = true});

  /// False inside the Material Library pager, which has its own header.
  final bool showHeader;

  @override
  ConsumerState<PodcastsView> createState() => _PodcastsViewState();
}

class _PodcastsViewState extends ConsumerState<PodcastsView> {
  final _search = TextEditingController();
  Timer? _debounce;
  String _query = '';

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    final term = value.trim();
    // A link opens at once; a search term waits for typing to pause.
    if (term.isEmpty || looksLikeFeedLink(term)) {
      setState(() => _query = term);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 400), () {
      if (mounted) setState(() => _query = term);
    });
  }

  void _clearSearch() {
    _debounce?.cancel();
    _search.clear();
    setState(() => _query = '');
  }

  Future<void> _refresh() async {
    final result = await ref.read(podcastsProvider.notifier).refreshAll();
    if (!mounted || result.failures.isEmpty) return;
    showPodcastMessage(
      context,
      context.l10n.podcastRefreshFailed(result.failures.length),
    );
  }

  List<List<ContextMenuAction>> _menu() {
    final l10n = context.l10n;
    return [
      [
        ContextMenuAction(
          icon: Icons.refresh,
          label: l10n.podcastRefresh,
          onSelected: () => ignorePodcastFuture(_refresh()),
        ),
        ContextMenuAction(
          icon: Icons.add_link,
          label: l10n.podcastAddByLink,
          onSelected: _addByLink,
        ),
      ],
      [
        ContextMenuAction(
          icon: Icons.file_download_outlined,
          label: l10n.podcastImportOpml,
          onSelected: () => ignorePodcastFuture(_importOpml()),
        ),
        ContextMenuAction(
          icon: Icons.file_upload_outlined,
          label: l10n.podcastExportOpml,
          onSelected: () => ignorePodcastFuture(_exportOpml()),
        ),
      ],
      [
        ContextMenuAction(
          icon: Icons.download_done_rounded,
          label: l10n.podcastDownloads,
          onSelected: () =>
              pushPage<void>(context, (_) => const PodcastDownloadsScreen()),
        ),
      ],
    ];
  }

  Future<void> _addByLink() async {
    final link = await showAppDialog<String>(
      context: context,
      builder: (context) => const _AddByLinkDialog(),
    );
    if (link == null || link.trim().isEmpty || !mounted) return;
    await openPodcastShow(context, link.trim());
  }

  Future<void> _importOpml() async {
    final l10n = context.l10n;
    final picked = await FilePicker.pickFiles(type: FileType.any);
    if (picked.isEmpty || !mounted) return;
    final bytes = await picked.first.readAsBytes();
    if (!mounted) return;
    showPodcastMessage(context, l10n.podcastImporting);
    try {
      final result = await ref
          .read(podcastsProvider.notifier)
          .importOpml(bytes);
      if (!mounted) return;
      final failed = result.failed.length;
      showPodcastMessage(
        context,
        [
          l10n.podcastImportResult(result.added.length),
          if (failed > 0) l10n.podcastImportFailures(failed),
        ].join('. '),
      );
    } on PodcastOpmlException {
      if (mounted) showPodcastMessage(context, l10n.podcastImportInvalid);
    }
  }

  Future<void> _exportOpml() async {
    final l10n = context.l10n;
    if (ref.read(podcastsProvider).shows.isEmpty) {
      showPodcastMessage(context, l10n.podcastExportEmpty);
      return;
    }
    final opml = await ref.read(podcastsProvider.notifier).exportOpml();
    final saved = await FilePicker.saveFile(
      fileName: 'podcasts.opml',
      bytes: utf8.encode(opml),
      mimeType: 'text/x-opml',
      dialogTitle: l10n.podcastExportOpml,
    );
    if (saved != null && mounted) {
      showPodcastMessage(context, l10n.podcastExported);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.tokens;
    final inset = podcastPageInset(context);
    final refreshing = ref.watch(
      podcastsProvider.select((state) => state.isRefreshing),
    );
    final more = HeaderMoreButton(groups: _menu);
    final searching = _query.isNotEmpty;
    final scrollView = CustomScrollView(
      key: const PageStorageKey('podcasts'),
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        if (widget.showHeader)
          AppSliverHeader.page(title: l10n.podcastTitle, actions: [more]),
        AppRefreshIndicator.sliver(enabled: !searching),
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsetsDirectional.fromSTEB(
              tokens.gapLg,
              widget.showHeader ? 0 : tokens.gapMd,
              widget.showHeader ? tokens.gapLg : tokens.gapSm,
              0,
            ),
            child: Row(
              children: [
                Expanded(
                  child: AppSearchField(
                    controller: _search,
                    hintText: l10n.podcastSearchHint,
                    clearTooltip: l10n.podcastSearchClear,
                    onChanged: _onSearchChanged,
                    onSubmitted: _onSearchChanged,
                    onClear: _clearSearch,
                    samplesBackdrop: false,
                  ),
                ),
                if (!widget.showHeader) ...[
                  SizedBox(width: tokens.gapSm),
                  more,
                ],
              ],
            ),
          ),
        ),
        // A quiet line while feeds are checked, also from the menu.
        SliverToBoxAdapter(
          child: SizedBox(
            height: tokens.gapSm,
            child: refreshing && !searching
                ? Padding(
                    padding: EdgeInsets.symmetric(horizontal: inset),
                    child: Center(
                      child: AppProgressIndicator.linear(
                        wavy: false,
                        minHeight: 2,
                        semanticsLabel: l10n.podcastRefreshing,
                      ),
                    ),
                  )
                : null,
          ),
        ),
        if (searching)
          ..._searchSlivers(context)
        else
          ..._homeSlivers(context, inset),
        if (isDesktopPlatform)
          const SliverToBoxAdapter(child: SizedBox(height: 90)),
        const NavBarSliverSpacer(),
      ],
    );
    return AppRefreshIndicator(
      onRefresh: searching ? () async {} : _refresh,
      child: scrollView,
    );
  }

  List<Widget> _searchSlivers(BuildContext context) {
    final l10n = context.l10n;
    if (looksLikeFeedLink(_query)) {
      return [
        SliverToBoxAdapter(
          child: TrackCardSegment(
            first: true,
            last: true,
            child: TrackCard(
              style: collectionTrackCardStyle(context),
              leading: SizedBox.square(
                dimension: context.tokens.coverList,
                child: Center(child: AppIcon.adaptive(Icons.rss_feed)),
              ),
              title: l10n.podcastOpenFeed,
              subtitle: Text(
                _query,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () => openPodcastShow(context, _query),
            ),
          ),
        ),
      ];
    }
    final results = ref.watch(podcastSearchProvider(_query));
    final found = results.value;
    if (found == null) {
      if (results.hasError) {
        return [
          SliverToBoxAdapter(
            child: PodcastDirectoryErrorState(
              error: results.error,
              onRetry: () => ref.invalidate(podcastSearchProvider(_query)),
            ),
          ),
        ];
      }
      return const [
        SliverToBoxAdapter(
          child: TrackListSkeleton(itemCount: 6, underHeader: false),
        ),
      ];
    }
    if (found.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: EmptyState(
            icon: Icons.search_off,
            title: l10n.podcastSearchNoResults(_query),
          ),
        ),
      ];
    }
    return [PodcastShowSliver(results: found)];
  }

  List<Widget> _homeSlivers(BuildContext context, double inset) {
    final l10n = context.l10n;
    final podcasts = ref.watch(podcastsProvider);
    final started = ref.watch(podcastInProgressProvider).value ?? const [];
    final hasShows = podcasts.shows.isNotEmpty;
    final latest = hasShows
        ? ref.watch(podcastLatestProvider).value ?? const []
        : const <PodcastEpisodeView>[];
    final continuing = started.take(_continueLimit).toList(growable: false);
    final newest = latest.take(_latestLimit).toList(growable: false);
    return [
      if (continuing.isNotEmpty) ...[
        SliverToBoxAdapter(
          child: PodcastSectionTitle(
            title: l10n.podcastContinueListening,
            inset: inset,
          ),
        ),
        PodcastEpisodeSliver(views: continuing, showShowTitle: true),
      ],
      SliverToBoxAdapter(
        child: PodcastSectionTitle(title: l10n.podcastYourShows, inset: inset),
      ),
      if (!podcasts.isLoaded)
        _ShowGrid(inset: inset, itemCount: 6, itemBuilder: null)
      else if (!hasShows)
        SliverToBoxAdapter(
          child: EmptyState(
            icon: Icons.podcasts,
            title: l10n.podcastEmptyTitle,
            message: l10n.podcastEmptyMessage,
          ),
        )
      else
        _ShowGrid(
          inset: inset,
          itemCount: podcasts.shows.length,
          itemBuilder: (context, index) {
            final summary = podcasts.shows[index];
            final show = summary.show;
            final count = summary.newEpisodes;
            return PodcastShowTile(
              key: ValueKey(show.id),
              title: show.title,
              subtitle: count > 0 ? l10n.podcastNewCount(count) : show.author,
              highlight: count > 0,
              semanticLabel: count > 0
                  ? l10n.podcastShowNewLabel(show.title, count)
                  : show.title,
              imageUrl: show.imageUrl,
              onTap: () => openPodcastShow(context, show.feedUrl),
            );
          },
        ),
      if (newest.isNotEmpty) ...[
        SliverToBoxAdapter(
          child: PodcastSectionTitle(
            title: l10n.podcastNewEpisodes,
            inset: inset,
            onShowAll: latest.length > newest.length
                ? () => pushPage<void>(
                    context,
                    (_) => const PodcastLatestScreen(),
                  )
                : null,
          ),
        ),
        PodcastEpisodeSliver(views: newest, showShowTitle: true),
      ],
      SliverToBoxAdapter(child: _PopularShelf(inset: inset)),
    ];
  }
}

/// Followed shows as a grid of covers, or its skeleton without a builder.
class _ShowGrid extends StatelessWidget {
  const _ShowGrid({
    required this.inset,
    required this.itemCount,
    required this.itemBuilder,
  });

  final double inset;
  final int itemCount;
  final IndexedWidgetBuilder? itemBuilder;

  @override
  Widget build(BuildContext context) {
    final mornye = context.isMornye;
    final spacing = mornye ? 16.0 : 12.0;
    final maxExtent = isDesktopPlatform ? 200.0 : (mornye ? 170.0 : 150.0);
    final textHeight = MediaQuery.textScalerOf(context).scale(52);
    final builder = itemBuilder;
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: inset),
      sliver: SliverLayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.crossAxisExtent;
          final columns = ((width + spacing) / (maxExtent + spacing))
              .ceil()
              .clamp(2, 12);
          final cell = (width - (columns - 1) * spacing) / columns;
          return SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              mainAxisSpacing: spacing,
              crossAxisSpacing: spacing,
              mainAxisExtent: cell + textHeight,
            ),
            itemCount: itemCount,
            itemBuilder:
                builder ??
                (context, _) =>
                    const ShimmerLoading(child: PodcastShowTileSkeleton()),
          );
        },
      ),
    );
  }
}

/// The top chart of the listener's country as a shelf of covers.
class _PopularShelf extends ConsumerWidget {
  const _PopularShelf({required this.inset});

  final double inset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final chart = ref.watch(podcastChartProvider(null));
    final results = chart.value;
    final size = isDesktopPlatform ? 168.0 : (context.isMornye ? 160.0 : 128.0);
    final gap = context.isMornye ? 16.0 : 12.0;
    final height = size + MediaQuery.textScalerOf(context).scale(52);
    final Widget body;
    if (results != null) {
      if (results.isEmpty) return const SizedBox.shrink();
      final shown = results.take(_chartShelfLimit).toList(growable: false);
      body = SizedBox(
        height: height,
        child: DesktopScrollArrows(
          builder: (context, controller) => ListView.separated(
            controller: controller,
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: inset),
            itemCount: shown.length,
            separatorBuilder: (_, _) => SizedBox(width: gap),
            itemBuilder: (context, index) {
              final result = shown[index];
              return PodcastShowTile(
                key: ValueKey(result.feedUrl),
                width: size,
                title: result.title,
                subtitle: result.author,
                imageUrl: result.imageUrl,
                onTap: () => openPodcastShow(context, result.feedUrl),
              );
            },
          ),
        ),
      );
    } else if (chart.hasError) {
      body = PodcastDirectoryErrorState(
        error: chart.error,
        onRetry: () => ref.invalidate(podcastChartProvider(null)),
      );
    } else {
      body = SizedBox(
        height: height,
        child: ListView.separated(
          physics: const NeverScrollableScrollPhysics(),
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: inset),
          itemCount: 6,
          separatorBuilder: (_, _) => SizedBox(width: gap),
          itemBuilder: (context, _) =>
              ShimmerLoading(child: PodcastShowTileSkeleton(width: size)),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PodcastSectionTitle(
          title: l10n.podcastPopular,
          inset: inset,
          onShowAll: results == null || results.isEmpty
              ? null
              : () =>
                    pushPage<void>(context, (_) => const PodcastChartScreen()),
        ),
        body,
      ],
    );
  }
}

/// Asks for a feed link and returns it.
class _AddByLinkDialog extends StatefulWidget {
  const _AddByLinkDialog();

  @override
  State<_AddByLinkDialog> createState() => _AddByLinkDialogState();
}

class _AddByLinkDialogState extends State<_AddByLinkDialog> {
  final _link = TextEditingController();

  @override
  void dispose() {
    _link.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    void submit() => Navigator.pop(context, _link.text);
    return AppAlertDialog(
      title: Text(l10n.podcastAddByLink),
      content: TextField(
        controller: _link,
        autofocus: true,
        keyboardType: TextInputType.url,
        textInputAction: TextInputAction.go,
        decoration: InputDecoration(
          labelText: l10n.podcastFeedLink,
          hintText: 'https://',
        ),
        onSubmitted: (_) => submit(),
      ),
      actions: [
        AppDialogAction(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.dialogCancel),
        ),
        AppDialogAction(
          filled: true,
          isDefault: true,
          onPressed: submit,
          child: Text(l10n.podcastOpen),
        ),
      ],
    );
  }
}
