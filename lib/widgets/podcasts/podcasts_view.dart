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
import 'package:mornye/utils/adaptive_layout.dart'
    show touchPageMargin, wideListInset;
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/app_refresh_indicator.dart';
import 'package:mornye/widgets/app_search_field.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/browse_widgets.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_row_grid.dart';
import 'package:mornye/widgets/header_toolbar_actions.dart'
    show HeaderToolbarGroup;
import 'package:mornye/widgets/loaded_sliver_fade_in.dart' show fadeLoadedState;
import 'package:mornye/widgets/podcasts/podcast_common.dart';
import 'package:mornye/widgets/podcasts/podcast_episode_row.dart'
    show PodcastEpisodeGridCell;
import 'package:mornye/widgets/podcasts/podcast_shelves.dart';
import 'package:mornye/widgets/podcasts/podcast_show_tiles.dart';
import 'package:mornye/widgets/podcasts/podcast_wall.dart';
import 'package:mornye/widgets/radio/radio_common.dart'
    show
        mediaRowCoverSize,
        mediaRowStyle,
        mediaSearchRowWidth,
        radioDesktopShift;
import 'package:mornye/widgets/radio/radio_tab_toolbar.dart';
import 'package:mornye/widgets/sheet_pages.dart';
import 'package:mornye/widgets/text_prompt_page.dart';
import 'package:mornye/widgets/track_card.dart';

/// Rows the main view shows of Continue listening and of New episodes; a
/// refreshed wide pane fills its two columns evenly.
const _continueLimit = 3;
const _latestLimit = 5;
const _continueWideLimit = 4;
const _latestWideLimit = 6;
const _continueGridLimit = 6;
const _latestGridLimit = 15;

/// Followed shows past which the shelf links to the whole grid.
const _showsShelfMin = 3;

/// Categories that get a shelf of their own; the grid lists every one.
const _featuredCategories = 5;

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

  /// Whether a Material phone shows the search field.
  bool _searchOpen = false;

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

  void _toggleSearch() {
    _clearSearch();
    setState(() => _searchOpen = !_searchOpen);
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
          kind: MenuKind.hostedTool,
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
    final link =
        await (SheetPagesController.takeOver<String>(
              (page) => TextPromptPage(
                title: page.l10n.podcastAddByLink,
                subtitle: page.l10n.podcastFeedLink,
                hint: 'https://',
                keyboardType: TextInputType.url,
                autocorrect: false,
                confirmLabel: page.l10n.podcastOpen,
              ),
            ) ??
            showAppDialog<String>(
              context: context,
              builder: (context) => const _AddByLinkDialog(),
            ));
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
    final more = HeaderMoreButton(
      groups: _menu,
      subject: MenuSubject(title: l10n.podcastTitle, icon: Icons.podcasts),
    );
    final searching = _query.isNotEmpty;
    // The search row stands over the rows, in a wide pane's column too.
    final searchInset =
        touchPageMargin(context) +
        radioDesktopShift(context) +
        (materialRefreshedLayout(context) ? wideListInset(context) : 0);
    // A Material phone's tools: the search opens its field in the page.
    final phoneTools = isDesktopPlatform || !materialRefreshedLayout(context)
        ? null
        : [
            RadioTabSearchButton(
              open: _searchOpen,
              label: l10n.podcastSearchHint,
              onPressed: _toggleSearch,
            ),
            more,
          ];
    final tabHeader = radioTabHeader(
      context,
      buttons:
          phoneTools ??
          [
            if (context.isMornye)
              RadioToolbarMoreButton(groups: (_) => _menu())
            else
              more,
          ],
      search: AppSearchField(
        controller: _search,
        // The whole hint does not fit the toolbar's field.
        hintText: l10n.podcastToolbarSearchHint,
        clearTooltip: l10n.podcastSearchClear,
        onChanged: _onSearchChanged,
        onSubmitted: _onSearchChanged,
        onClear: _clearSearch,
        samplesBackdrop: false,
        compact: true,
      ),
    );
    final header = [
      ...tabHeader,
      if (widget.showHeader)
        AppSliverHeader.page(
          title: l10n.podcastTitle,
          actions: phoneTools == null
              ? [more]
              : [HeaderToolbarGroup(children: phoneTools)],
        ),
      AppRefreshIndicator.sliver(enabled: !searching),
      if (phoneTools == null ? tabHeader.isEmpty : _searchOpen)
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsetsDirectional.fromSTEB(
              searchInset,
              widget.showHeader ? 0 : tokens.gapMd,
              searchInset,
              0,
            ),
            child: mediaSearchRowWidth(
              context,
              Row(
                children: [
                  Expanded(
                    // A computer keeps the search a short field at the
                    // start.
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: context.isMornye && isDesktopPlatform
                              ? 320
                              : double.infinity,
                        ),
                        child: AppSearchField(
                          controller: _search,
                          hintText: l10n.podcastSearchHint,
                          clearTooltip: l10n.podcastSearchClear,
                          onChanged: _onSearchChanged,
                          onSubmitted: _onSearchChanged,
                          onClear: _clearSearch,
                          samplesBackdrop: false,
                          compact: context.isMornye && isDesktopPlatform,
                          autofocus: phoneTools != null,
                          // Level with the More button after it.
                          besideToolbar:
                              !widget.showHeader && phoneTools == null,
                        ),
                      ),
                    ),
                  ),
                  if (!widget.showHeader && phoneTools == null) ...[
                    SizedBox(width: tokens.gapSm),
                    more,
                  ],
                ],
              ),
            ),
          ),
        ),
      // A quiet line while feeds are checked, also from the menu. A computer
      // draws it over the wall.
      if (!isDesktopPlatform)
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
    ];
    final results = searching ? _searchSlivers(context) : null;
    final loading = _loading();
    final scrollView = isDesktopPlatform
        ? PodcastWall(
            loading: loading,
            header: header,
            results: results,
            refreshing: refreshing,
            own: _ownSlivers(context, inset, loading: loading),
            onLeaveSearch: _clearSearch,
          )
        : CustomScrollView(
            key: const PageStorageKey('podcasts'),
            keyboardDismissBehavior: searchedListKeyboard,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              ...header,
              ...results ??
                  fadeLoadedState(
                    context,
                    _homeSlivers(context, inset, loading: loading),
                    loading: loading,
                    key: const ValueKey('podcasts-home-state'),
                    delayLoading: true,
                  ),
              const NavBarSliverSpacer(),
            ],
          );
    final closesSearch = phoneTools != null && _searchOpen;
    return PopScope(
      canPop: !closesSearch,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && closesSearch) _toggleSearch();
      },
      child: AppRefreshIndicator(
        onRefresh: searching ? () async {} : _refresh,
        child: scrollView,
      ),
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
              style: mediaRowStyle(context),
              leading: SizedBox.square(
                dimension: mediaRowCoverSize(context),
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
    // Material fades the results in over their skeleton, as Search does.
    List<Widget> fade(Widget sliver) => fadeLoadedState(
      context,
      [sliver],
      loading: found == null && !results.hasError,
      key: const ValueKey('podcast-search-state'),
    );
    if (found == null) {
      if (results.hasError) {
        return fade(
          SliverToBoxAdapter(
            child: PodcastDirectoryErrorState(
              error: results.error,
              onRetry: () => ref.invalidate(podcastSearchProvider(_query)),
            ),
          ),
        );
      }
      return fade(podcastListSkeletonSliver(context, count: 6));
    }
    if (found.isEmpty) {
      return fade(
        SliverToBoxAdapter(
          child: PodcastEmptyNote(
            icon: Icons.search_off,
            title: l10n.podcastSearchNoResults(_query),
          ),
        ),
      );
    }
    return fade(PodcastShowSliver(results: found));
  }

  /// Whether the page still reads what the listener follows and started.
  /// The three come in together, so none pushes the others down.
  bool _loading() {
    bool reads(FutureProvider<Object?> provider) =>
        ref.watch(provider.select((s) => !s.hasValue && !s.hasError));
    final (isLoaded, hasShows) = ref.watch(
      podcastsProvider.select(
        (state) => (state.isLoaded, state.shows.isNotEmpty),
      ),
    );
    final started = reads(podcastInProgressProvider);
    final latest = hasShows && reads(podcastLatestProvider);
    return !isLoaded || started || latest;
  }

  /// The started and the new episodes; [shows] stand between them.
  List<Widget> _ownSlivers(
    BuildContext context,
    double inset, {
    required bool loading,
    List<Widget> shows = const [],
  }) {
    if (loading) return shows;
    final l10n = context.l10n;
    final started = ref.watch(podcastInProgressProvider).value ?? const [];
    final hasShows = ref.watch(
      podcastsProvider.select((state) => state.shows.isNotEmpty),
    );
    final latest = hasShows
        ? ref.watch(podcastLatestProvider).value ?? const []
        : const <PodcastEpisodeView>[];
    // A Mornye computer sets episodes in the station grid's three rows.
    final grid = context.isMornye && isDesktopPlatform;
    // No search row parts the first heading from the large title.
    final underTitle = inRadioTabToolbar(context);
    final wide = materialWideLayout(context);
    final continuing = started
        .take(
          grid
              ? _continueGridLimit
              : wide
              ? _continueWideLimit
              : _continueLimit,
        )
        .toList(growable: false);
    final newest = latest
        .take(
          grid
              ? _latestGridLimit
              : wide
              ? _latestWideLimit
              : _latestLimit,
        )
        .toList(growable: false);
    Widget episodes(String id, List<PodcastEpisodeView> views) => grid
        ? SliverToBoxAdapter(
            child: DesktopRowGrid(
              storageId: 'podcast:$id',
              inset: inset,
              itemCount: views.length,
              itemBuilder: (context, index) => PodcastEpisodeGridCell(
                key: ValueKey(views[index].id),
                view: views[index],
                queue: views,
                index: index,
              ),
            ),
          )
        : PodcastEpisodeSliver(views: views, showShowTitle: true);
    return [
      if (continuing.isNotEmpty) ...[
        SliverToBoxAdapter(
          child: PodcastSectionTitle(
            title: l10n.podcastContinueListening,
            inset: inset,
            first: underTitle,
          ),
        ),
        episodes('continue', continuing),
      ],
      ...shows,
      if (newest.isNotEmpty) ...[
        SliverToBoxAdapter(
          child: PodcastSectionTitle(
            title: l10n.podcastNewEpisodes,
            inset: inset,
            first: underTitle && continuing.isEmpty && shows.isEmpty,
            onShowAll: latest.length > newest.length
                ? () => pushPage<void>(
                    context,
                    (_) => const PodcastLatestScreen(),
                  )
                : null,
          ),
        ),
        episodes('latest', newest),
      ],
    ];
  }

  List<Widget> _homeSlivers(
    BuildContext context,
    double inset, {
    required bool loading,
  }) {
    final l10n = context.l10n;
    final shows = ref.watch(podcastsProvider.select((state) => state.shows));
    final shelfInset = podcastShelfInset(context);
    return [
      ..._ownSlivers(
        context,
        inset,
        loading: loading,
        // Until a show is followed the page starts with the popular ones.
        shows: !loading && shows.isEmpty
            ? const []
            : [
                SliverToBoxAdapter(
                  child: PodcastSectionTitle(
                    title: l10n.podcastYourShows,
                    inset: inset,
                    onShowAll: shows.length > _showsShelfMin
                        ? () => pushPage<void>(
                            context,
                            (_) => const PodcastShowsScreen(),
                          )
                        : null,
                  ),
                ),
                SliverToBoxAdapter(
                  child: PodcastTileShelf(
                    storageId: 'shows',
                    inset: shelfInset,
                    itemCount: shows.length,
                    itemBuilder: loading
                        ? null
                        : (context, index, width) => podcastFollowedShowTile(
                            context,
                            shows[index],
                            width: width,
                          ),
                  ),
                ),
              ],
      ),
      SliverToBoxAdapter(
        child: PodcastChartShelf(title: l10n.podcastPopular, inset: shelfInset),
      ),
      // Built as they scroll into view, so each chart is asked for then.
      SliverList.builder(
        itemCount: _featuredCategories,
        itemBuilder: (context, index) {
          final category = PodcastCategory.values[index];
          return PodcastChartShelf(
            key: ValueKey(category),
            title: category.label(l10n),
            genreId: category.genreId,
            inset: shelfInset,
            quiet: true,
          );
        },
      ),
      SliverToBoxAdapter(
        child: PodcastSectionTitle(
          title: l10n.podcastBrowseCategories,
          inset: inset,
        ),
      ),
      BrowseTileGrid(
        inset: browseTileInset(context) + radioDesktopShift(context),
        labels: [
          for (final category in PodcastCategory.values) category.label(l10n),
        ],
        onOpen: (index) {
          final category = PodcastCategory.values[index];
          pushPage<void>(
            context,
            (_) => PodcastChartScreen(
              genreId: category.genreId,
              title: category.label(l10n),
            ),
          );
        },
      ),
    ];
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
