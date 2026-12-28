import 'dart:async';
import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/radio_provider.dart';
import 'package:mornye/screens/radio/radio_browse_screen.dart';
import 'package:mornye/screens/radio/radio_station_list_screen.dart';
import 'package:mornye/services/radio/radio_genres.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart' show touchPageMargin;
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_refresh_indicator.dart';
import 'package:mornye/widgets/app_search_field.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/browse_widgets.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/header_toolbar_actions.dart';
import 'package:mornye/widgets/loaded_sliver_fade_in.dart' show fadeLoadedState;
import 'package:mornye/widgets/motion/fold_away.dart';
import 'package:mornye/widgets/radio/radio_actions.dart';
import 'package:mornye/widgets/radio/radio_add_station_sheet.dart';
import 'package:mornye/widgets/radio/radio_common.dart';
import 'package:mornye/widgets/radio/radio_country.dart';
import 'package:mornye/widgets/radio/radio_paged_stations.dart';
import 'package:mornye/widgets/radio/radio_services.dart';
import 'package:mornye/widgets/radio/radio_station_cards.dart';
import 'package:mornye/widgets/radio/radio_station_tile.dart';
import 'package:mornye/widgets/radio/radio_tab_toolbar.dart';
import 'package:mornye/widgets/radio/radio_tuner.dart';
import 'package:mornye/widgets/radio/radio_wall.dart';
import 'package:mornye/widgets/reorder_lift.dart' show DragHandleArea;
import 'package:mornye/widgets/scaled_drag_proxy.dart';
import 'package:mornye/widgets/sliver_layout_info_builder.dart';
import 'package:mornye/widgets/track_card.dart';

/// Live radio. Phones and tablets lead with a tuner: one large station
/// logo over a dial, then the listener's stations, the ones played lately
/// and what is popular. A computer sets the stations as a wall of logos
/// beside a column of choices ([RadioWall]). A television keeps plain
/// sections.
///
/// While the search field holds text its results replace the page.
class RadioView extends ConsumerStatefulWidget {
  const RadioView({super.key, this.showHeader = true});

  /// False inside the Material Library pager, which has its own header.
  final bool showHeader;

  @override
  ConsumerState<RadioView> createState() => _RadioViewState();
}

class _RadioViewState extends ConsumerState<RadioView> {
  final _search = TextEditingController();
  Timer? _debounce;
  String _query = '';

  /// The favorites in their order while Edit order is on, moved at once
  /// on a drop while the store catches up.
  List<RadioStation>? _order;

  /// The genre chip chosen for the popular list, or empty for all.
  String _tag = '';

  // The station lists and country name arrive separately. Neither should
  // rebuild every genre chip while the choices and selection stay the same.
  late final _country = Consumer(builder: _countryButton);
  Widget? _genreFilters;

  /// A Material phone's search field, opened by the header's button.
  bool _searchOpen = false;

  static const _searchDelay = Duration(milliseconds: 400);
  static const _recentCount = 12;
  static const _popularCount = 5;

  static const _shelfCount = 20;

  /// The most stations the tuner turns through.
  static const _dialCount = 60;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _onSearchChanged(String text) {
    _debounce?.cancel();
    _debounce = Timer(_searchDelay, () {
      if (mounted) setState(() => _query = text.trim());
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

  void _startEditing() {
    _clearSearch();
    setState(() {
      _searchOpen = false;
      _order = [...ref.read(radioProvider).favorites];
    });
  }

  void _stopEditing() => setState(() => _order = null);

  void _move(int oldIndex, int newIndex) {
    final order = _order;
    if (order == null || oldIndex == newIndex) return;
    setState(() => order.insert(newIndex, order.removeAt(oldIndex)));
    unawaited(
      ref.read(radioProvider.notifier).reorderFavorites(oldIndex, newIndex),
    );
  }

  /// The rows of the More menu. [withAdd] leads with Add a station, where
  /// no header button holds it.
  List<ContextMenuAction> _moreActions(
    BuildContext context, {
    bool withAdd = false,
  }) {
    final l10n = context.l10n;
    final RadioState(:favorites, :recents) = ref.read(radioProvider);
    return [
      if (withAdd)
        ContextMenuAction(
          icon: Icons.add,
          label: l10n.radioAddStation,
          kind: MenuKind.hostedTool,
          onSelected: () => showAddRadioStationSheet(context),
        ),
      ContextMenuAction(
        icon: Icons.file_open_outlined,
        label: l10n.radioImport,
        onSelected: () => importRadioStations(context, ref),
      ),
      ContextMenuAction(
        icon: Icons.ios_share,
        label: l10n.radioExport,
        onSelected: favorites.isEmpty
            ? null
            : () => exportRadioStations(context, ref),
      ),
      if (favorites.length > 1)
        ContextMenuAction(
          icon: Icons.reorder,
          label: l10n.radioEditOrder,
          onSelected: _startEditing,
        ),
      // The other layouts have it beside the list.
      if (isDesktopPlatform && recents.isNotEmpty)
        ContextMenuAction(
          icon: Icons.clear_all,
          label: l10n.radioClearRecents,
          destructive: true,
          onSelected: () => ref.read(radioProvider.notifier).clearRecents(),
        ),
    ];
  }

  Future<void> _refresh() async {
    ref.invalidate(radioTopStationsProvider);
    // Names the country chosen; offline it shows as its code.
    ref.invalidate(radioCountriesProvider);
    ref.invalidate(radioSearchProvider);
    try {
      await ref.read(radioProvider.notifier).refreshFavorites();
    } catch (_) {
      // Saved stations keep what they had; the sections say when offline.
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final editing = _order != null;
    final searching = _query.isNotEmpty && !editing;
    final wall = isDesktopPlatform && !editing;
    final tuner = !isDesktopPlatform && !isAndroidTv;
    // A Material phone's tools: the search opens its field in the page.
    final phoneTools = !tuner || context.isMornye || editing
        ? null
        : [
            RadioTabSearchButton(
              open: _searchOpen,
              label: l10n.radioSearchHint,
              onPressed: _toggleSearch,
            ),
            HeaderMoreButton(
              subject: MenuSubject(title: l10n.radioTitle, icon: Icons.radio),
              groups: () => [_moreActions(context, withAdd: true)],
            ),
          ];
    // Editing the order leaves the toolbar to the switcher.
    final tabHeader = radioTabHeader(
      context,
      buttons: editing
          ? const []
          : phoneTools ??
                (context.isMornye
                    ? [
                        IconButton(
                          tooltip: l10n.radioAddStation,
                          icon: const AppIcon.adaptive(Icons.add),
                          onPressed: () => showAddRadioStationSheet(context),
                        ),
                        RadioToolbarMoreButton(
                          groups: (_) => [_moreActions(context)],
                        ),
                      ]
                    : [
                        HeaderCircleButton(
                          icon: Icons.add,
                          tooltip: l10n.radioAddStation,
                          onPressed: () => showAddRadioStationSheet(context),
                        ),
                        HeaderMoreButton(groups: () => [_moreActions(context)]),
                      ]),
      search: editing ? null : _searchInput(context, compact: true),
    );
    final fieldShown = phoneTools == null
        ? tabHeader.isEmpty && !editing
        : _searchOpen;
    final header = [
      ...tabHeader,
      if (widget.showHeader)
        AppSliverHeader.page(
          title: l10n.radioTitle,
          actions: [
            HeaderToolbarGroup(
              children:
                  phoneTools ??
                  [
                    HeaderCircleButton(
                      icon: Icons.add,
                      tooltip: l10n.radioAddStation,
                      onPressed: () => showAddRadioStationSheet(context),
                    ),
                    HeaderMoreButton(groups: () => [_moreActions(context)]),
                  ],
            ),
          ],
        ),
      AppRefreshIndicator.sliver(),
      if (fieldShown) _searchField(context, alone: phoneTools != null),
    ];
    final Widget scrollView = wall
        ? RadioWall(header: header, search: _query, onLeaveSearch: _clearSearch)
        : CustomScrollView(
            key: const PageStorageKey('radio-view'),
            keyboardDismissBehavior: searchedListKeyboard,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              ...header,
              if (searching) ...[
                SliverToBoxAdapter(
                  child: SizedBox(height: context.tokens.gapMd),
                ),
                RadioPagedStations(
                  key: ValueKey('radio-search:$_query'),
                  query: RadioStationQuery(name: _query),
                  emptyTitle: l10n.radioNoResults,
                  emptyMessage: l10n.radioNoResultsMessage,
                ),
              ] else if (editing)
                ..._orderSlivers(context, _order!)
              else
                // What the listener saved and played comes in with the rest,
                // instead of pushing it down.
                ...fadeLoadedState(
                  context,
                  [
                    if (tuner)
                      ..._tunerSlivers(context)
                    else ...[
                      ..._favoriteSlivers(context),
                      ..._recentSlivers(context),
                    ],
                    ..._popularSlivers(context, wall: tuner),
                    ..._worldwideSlivers(context),
                    ..._browseSlivers(context, withGenres: !tuner),
                  ],
                  loading: !ref.watch(radioProvider.select((s) => s.isLoaded)),
                  key: const ValueKey('radio-home-state'),
                  delayLoading: true,
                ),
              const NavBarSliverSpacer(),
            ],
          );
    final closesSearch = phoneTools != null && _searchOpen;
    return PopScope(
      canPop: !editing && !closesSearch,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (editing) {
          _stopEditing();
        } else if (closesSearch) {
          _toggleSearch();
        }
      },
      child: AppRefreshIndicator(onRefresh: _refresh, child: scrollView),
    );
  }

  /// The directory search, [compact] on a computer.
  Widget _searchInput(BuildContext context, {required bool compact}) =>
      AppSearchField(
        controller: _search,
        hintText: context.l10n.radioSearchHint,
        clearTooltip: context.l10n.dialogClear,
        samplesBackdrop: false,
        compact: compact,
        // Level with the Add and More buttons after it.
        besideToolbar: !widget.showHeader && !_searchOpen,
        autofocus: _searchOpen,
        onChanged: _onSearchChanged,
        onSubmitted: (text) {
          _debounce?.cancel();
          setState(() => _query = text.trim());
        },
        onClear: _clearSearch,
      );

  /// The search field. Without the page header, Add and More sit after it,
  /// unless it is [alone].
  Widget _searchField(BuildContext context, {required bool alone}) {
    final l10n = context.l10n;
    final tokens = context.tokens;
    // A computer keeps the search a short field at the start of the row.
    final desktop = context.isMornye && isDesktopPlatform;
    final field = _searchInput(context, compact: desktop);
    final Widget shown = desktop
        ? Align(
            alignment: AlignmentDirectional.centerStart,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: field,
            ),
          )
        : field;
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: radioPageInset(context)),
      sliver: SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            touchPageMargin(context),
            widget.showHeader ? 0 : tokens.gapMd,
            touchPageMargin(context),
            0,
          ),
          child: mediaSearchRowWidth(
            context,
            widget.showHeader || alone
                ? shown
                : Row(
                    children: [
                      Expanded(child: shown),
                      SizedBox(width: tokens.gapSm),
                      HeaderToolbarGroup(
                        children: [
                          HeaderCircleButton(
                            icon: Icons.add,
                            tooltip: l10n.radioAddStation,
                            onPressed: () => showAddRadioStationSheet(context),
                          ),
                          HeaderMoreButton(
                            groups: () => [_moreActions(context)],
                          ),
                        ],
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  /// The tuner, then the listener's stations and the ones played lately as
  /// rows of small logos.
  List<Widget> _tunerSlivers(BuildContext context) {
    final l10n = context.l10n;
    final (isLoaded, favorites, recents) = ref.watch(
      radioProvider.select(
        (state) => (state.isLoaded, state.favorites, state.recents),
      ),
    );
    final top = ref.watch(
      radioSearchProvider(
        radioPopularQuery(ref.watch(radioPopularCountryCodeProvider)),
      ),
    );
    final popular = top.value;
    final loading =
        !isLoaded ||
        (popular == null &&
            !(top.hasError && !top.isLoading) &&
            favorites.isEmpty &&
            recents.isEmpty);
    final dial = [...favorites, ...?popular];
    final saved = {for (final station in favorites) station.id};
    final lately = List<RadioStation>.unmodifiable(
      recents
          .where((station) => !saved.contains(station.id))
          .take(_recentCount),
    );
    final inset = radioShelfInset(context);
    // A first or last station opens and closes its row's room.
    Widget row({required bool shown, required List<Widget> children}) =>
        SliverToBoxAdapter(
          child: FoldAway(
            shown: shown,
            child: !shown
                ? const SizedBox.shrink()
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: children,
                  ),
          ),
        );
    return [
      if (loading || dial.isNotEmpty || recents.isNotEmpty)
        ...fadeLoadedState(
          context,
          [
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.only(top: _searchOpen ? 24 : 20),
                child: loading
                    ? const RadioTunerSkeleton()
                    // Turning the dial repaints the tuner, not the page.
                    : RepaintBoundary(
                        child: RadioTuner(
                          stations: dial.take(_dialCount).toList(),
                        ),
                      ),
              ),
            ),
          ],
          loading: loading,
          key: const ValueKey('radio-tuner-state'),
        ),
      row(
        shown: favorites.isNotEmpty,
        children: [
          MediaSectionHeading(title: l10n.radioYourStations),
          RadioLogoRow(
            storageId: 'favorites',
            stations: favorites,
            inset: inset,
          ),
        ],
      ),
      row(
        shown: lately.isNotEmpty,
        children: [
          MediaSectionHeading(
            title: l10n.radioRecentlyPlayed,
            trailing: _clearRecentsButton(context),
          ),
          RadioLogoRow(
            storageId: 'recents',
            stations: lately,
            inset: inset,
            inRecents: true,
          ),
        ],
      ),
    ];
  }

  /// Your stations as preset buttons, or a line about how to save one.
  List<Widget> _favoriteSlivers(BuildContext context) {
    final l10n = context.l10n;
    final (isLoaded, favorites) = ref.watch(
      radioProvider.select((state) => (state.isLoaded, state.favorites)),
    );
    final heading = SliverToBoxAdapter(
      child: MediaSectionHeading(title: l10n.radioYourStations),
    );
    if (isLoaded && favorites.isEmpty) {
      return [
        heading,
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsetsDirectional.symmetric(
              horizontal: radioHeadingInset(context),
            ),
            child: Text(
              l10n.radioYourStationsEmptyMessage,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ];
    }
    return [
      heading,
      RadioPresetGrid(
        stations: isLoaded ? favorites : null,
        inset: browseTileInset(context) + radioPageInset(context),
      ),
    ];
  }

  /// Your stations being put in [order].
  List<Widget> _orderSlivers(BuildContext context, List<RadioStation> order) {
    final l10n = context.l10n;
    return [
      SliverToBoxAdapter(
        child: MediaSectionHeading(
          title: l10n.radioYourStations,
          // No search row parts it from the large title.
          first: inRadioTabToolbar(context),
          trailing: ExpressiveButton(
            text: true,
            onPressed: _stopEditing,
            child: Text(l10n.dialogDone),
          ),
        ),
      ),
      SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            radioHeadingInset(context),
            0,
            radioHeadingInset(context),
            context.tokens.gapSm,
          ),
          child: Text(
            l10n.radioEditOrderHint,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
      _reorderSliver(context, order),
    ];
  }

  Widget _stationSliver(List<RadioStation> stations) => MediaRowColumns(
    inset: radioPageInset(context),
    count: stations.length,
    itemKey: (index) => ValueKey(stations[index].id),
    itemBuilder: (context, index) =>
        RadioStationTile(station: stations[index], among: stations),
  );

  Widget _reorderSliver(BuildContext context, List<RadioStation> order) {
    final l10n = context.l10n;
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: radioPageInset(context)),
      sliver: SliverReorderableList(
        proxyDecorator: ScaledDragProxy.plain,
        itemCount: order.length,
        onReorderStart: (_) => HapticFeedback.selectionClick(),
        onReorderItem: _move,
        itemBuilder: (context, index) {
          final station = order[index];
          return ReorderableDelayedDragStartListener(
            key: ValueKey('order:${station.id}'),
            index: index,
            child: Semantics(
              customSemanticsActions: {
                if (index > 0)
                  CustomSemanticsAction(label: l10n.queueMoveUp): () =>
                      _move(index, index - 1),
                if (index < order.length - 1)
                  CustomSemanticsAction(label: l10n.queueMoveDown): () =>
                      _move(index, index + 1),
              },
              child: TrackCardSegment.at(
                index: index,
                count: order.length,
                child: RadioStationTile(
                  station: station,
                  among: order,
                  trailing: DragHandleArea(
                    index: index,
                    child: SizedBox.square(
                      dimension: context.tokens.minTouchTarget,
                      child: AppIcon.adaptive(
                        Icons.drag_handle,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// Recently played, hidden while empty.
  List<Widget> _recentSlivers(BuildContext context) {
    final l10n = context.l10n;
    final recents = ref.watch(radioProvider.select((state) => state.recents));
    if (recents.isEmpty) return const [];
    final shown = List<RadioStation>.unmodifiable(recents.take(_recentCount));
    final shelfInset = radioShelfInset(context);
    return [
      SliverToBoxAdapter(
        child: MediaSectionHeading(
          title: l10n.radioRecentlyPlayed,
          trailing: _clearRecentsButton(context),
        ),
      ),
      SliverToBoxAdapter(
        child: RadioStationShelf(
          storageId: 'recents',
          stations: shown,
          inset: shelfInset,
          inRecents: true,
        ),
      ),
    ];
  }

  Widget _clearRecentsButton(BuildContext context) => Builder(
    builder: (button) => AppIconButton(
      tooltip: MaterialLocalizations.of(context).showMenuTooltip,
      icon: const AppIcon.adaptive(Icons.more_vert),
      onPressed: () => showHeaderMenu(
        button,
        groups: [
          [
            ContextMenuAction(
              icon: Icons.clear_all,
              label: context.l10n.radioClearRecents,
              destructive: true,
              onSelected: () => ref.read(radioProvider.notifier).clearRecents(),
            ),
          ],
        ],
      ),
    ),
  );

  /// The most played stations of the chosen country, with the country
  /// button and Show all: a [wall] of logos, or rows.
  List<Widget> _popularSlivers(BuildContext context, {required bool wall}) {
    final l10n = context.l10n;
    final tokens = context.tokens;
    final code = ref.watch(radioPopularCountryCodeProvider);
    final title = radioPopularTitle(context, ref);
    // A genre chip narrows the list in place.
    final tag = _tag;
    final query = !wall
        ? RadioStationQuery(countryCode: code, tag: tag, limit: _popularCount)
        : tag.isEmpty
        ? radioPopularQuery(code)
        : RadioStationQuery(countryCode: code, tag: tag);
    final top = ref.watch(radioSearchProvider(query));
    final stations = top.value;
    final mornye = context.isMornye;
    final Widget body;
    if (stations != null && stations.isNotEmpty) {
      final list = List<RadioStation>.unmodifiable(stations);
      body = wall ? _logoSliver(list) : _stationSliver(list);
    } else if (stations != null) {
      body = SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsetsDirectional.symmetric(
            horizontal: radioHeadingInset(context),
          ),
          child: Text(
            l10n.radioNoStationsHere,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    } else if (top.hasError && !top.isLoading) {
      body = SliverToBoxAdapter(
        child: RadioDirectoryErrorView(
          error: top.error,
          compact: true,
          onRetry: () => ref.invalidate(radioSearchProvider(query)),
        ),
      );
    } else {
      body = wall
          ? _logoSliver(null)
          : radioStationSkeletonSliver(context, count: _popularCount);
    }
    return [
      SliverToBoxAdapter(
        child: MediaSectionHeading(
          title: title,
          // Mornye ends the heading's line with the country, as a pull-down;
          // Material leads the chip row with it.
          trailing: mornye ? _country : null,
          // The arrow stands there while the list loads, too.
          onShowAll: stations?.isEmpty ?? top.hasError && !top.isLoading
              ? null
              : () => pushPage<void>(
                  context,
                  (_) => RadioStationListScreen(
                    title: tag.isEmpty ? title : radioTagLabel(tag),
                    query: RadioStationQuery(countryCode: code, tag: tag),
                  ),
                ),
        ),
      ),
      SliverToBoxAdapter(
        key: const ValueKey('radio-genre-filters'),
        child: Padding(
          padding: EdgeInsets.only(bottom: wall ? tokens.gapMd : tokens.gapSm),
          child: _genreFilters ??= Consumer(
            builder: (context, ref, _) {
              // The country's own genres; the chosen one stays while they change.
              final own = wall
                  ? ref.watch(radioPopularGenresProvider)
                  : radioGenreTags;
              final genres = [
                if (tag.isNotEmpty && !own.contains(tag)) tag,
                ...own,
              ];
              return RadioGenreSwitcher(
                genres: own,
                child: ChoiceChipRow(
                  inset: browseTileInset(context) + radioPageInset(context),
                  leading: context.isMornye ? null : _country,
                  labels: [
                    context.l10n.historyFilterAll,
                    for (final genre in genres) radioTagLabel(genre),
                  ],
                  selected: genres.indexOf(tag) + 1,
                  onSelected: (index) => setState(() {
                    _tag = index == 0 ? '' : genres[index - 1];
                    _genreFilters = null;
                  }),
                ),
              );
            },
          ),
        ),
      ),
      ...fadeLoadedState(
        context,
        [body],
        loading: stations == null && !(top.hasError && !top.isLoading),
        key: const ValueKey('radio-popular-state'),
      ),
    ];
  }

  Widget _countryButton(BuildContext context, WidgetRef ref, Widget? child) {
    final l10n = context.l10n;
    final mornye = context.isMornye;
    final countryLabel = radioCountryLabel(context, ref);
    void choose() => unawaited(chooseRadioCountry(context, ref));
    return Semantics(
      hint: l10n.radioChangeCountry,
      // Material sets it as a quiet pill before the genre pills.
      child: materialRefreshedLayout(context)
          ? RadioCountryPill(label: countryLabel, onPressed: choose)
          : ExpressiveButton(
              text: true,
              // Mornye's sits after the heading, where a glyph would crowd
              // it.
              icon: mornye ? null : const Icon(Icons.public),
              onPressed: choose,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ConstrainedBox(
                    // The heading's line has a little more room than the
                    // chip row.
                    constraints: BoxConstraints(maxWidth: mornye ? 136 : 112),
                    child: Text(
                      countryLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 4),
                  if (mornye)
                    const Icon(CupertinoIcons.chevron_up_chevron_down, size: 14)
                  else
                    const AppIcon.adaptive(Icons.expand_more, size: 18),
                ],
              ),
            ),
    );
  }

  /// The first rows of [stations] as named logos, three across on a phone.
  /// Null draws them loading.
  Widget _logoSliver(List<RadioStation>? stations) {
    const gap = 12.0;
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: radioShelfInset(context)),
      sliver: SliverLayoutInfoBuilder<double>(
        select: (constraints) => constraints.crossAxisExtent,
        builder: (context, width) {
          final columns = math.max(3, ((width + gap) / (128 + gap)).floor());
          final size = (width - gap * (columns - 1)) / columns;
          final count = columns * (columns == 3 ? 4 : 3);
          return SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: gap,
              mainAxisSpacing: 14,
              mainAxisExtent: RadioLogoTile.heightOf(context, size),
            ),
            itemCount: stations == null
                ? count
                : math.min(count, stations.length),
            itemBuilder: (context, index) => stations == null
                ? ShimmerLoading(
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: SkeletonBox(
                        width: size,
                        height: size,
                        borderRadius: radioLogoRadius(context, size).topLeft.x,
                      ),
                    ),
                  )
                : RadioLogoTile(
                    key: ValueKey(stations[index].id),
                    station: stations[index],
                    among: stations,
                    size: size,
                    named: true,
                  ),
          );
        },
      ),
    );
  }

  /// The most played stations of the world as a shelf, under a country's.
  List<Widget> _worldwideSlivers(BuildContext context) {
    final l10n = context.l10n;
    if (ref.watch(radioPopularCountryCodeProvider).isEmpty) return const [];
    const request = RadioTopRequest(limit: _shelfCount);
    final top = ref.watch(radioTopStationsProvider(request));
    final stations = top.value;
    // A shelf shows from real data or while it loads, never an error: the
    // list above already reports the directory.
    if (stations == null ? top.hasError : stations.isEmpty) return const [];
    return [
      SliverToBoxAdapter(
        child: MediaSectionHeading(
          title: l10n.radioPopularWorldwide,
          onShowAll: () => pushPage<void>(
            context,
            (_) => RadioStationListScreen(
              title: l10n.radioPopularWorldwide,
              query: const RadioStationQuery(),
            ),
          ),
        ),
      ),
      SliverToBoxAdapter(
        child: RadioStationShelf(
          storageId: 'worldwide',
          stations: stations == null ? null : List.unmodifiable(stations),
          inset: radioShelfInset(context),
        ),
      ),
    ];
  }

  /// Browse by genre and by country, [withGenres] with the common genres as
  /// tiles before the two lists.
  List<Widget> _browseSlivers(
    BuildContext context, {
    required bool withGenres,
  }) {
    final l10n = context.l10n;
    final entries = [
      (
        icon: Icons.sell_outlined,
        label: l10n.radioBrowseGenres,
        open: () => pushPage<void>(context, (_) => const RadioGenresScreen()),
      ),
      (
        icon: Icons.public,
        label: l10n.radioBrowseCountries,
        open: () =>
            pushPage<void>(context, (_) => const RadioCountriesScreen()),
      ),
    ];
    final tokens = context.tokens;
    final colors = Theme.of(context).colorScheme;
    return [
      SliverToBoxAdapter(child: MediaSectionHeading(title: l10n.radioBrowse)),
      if (withGenres) ...[
        BrowseTileGrid(
          inset: browseTileInset(context) + radioPageInset(context),
          minTileWidth: 104,
          labels: [for (final genre in radioGenreTags) radioTagLabel(genre)],
          onOpen: (index) => pushPage<void>(
            context,
            (_) => RadioStationListScreen(
              title: radioTagLabel(radioGenreTags[index]),
              query: RadioStationQuery(tag: radioGenreTags[index]),
            ),
          ),
        ),
        SliverToBoxAdapter(child: SizedBox(height: tokens.gapSm)),
      ],
      MediaRowColumns(
        inset: radioPageInset(context),
        count: entries.length,
        itemBuilder: (context, index) {
          final entry = entries[index];
          final refreshed = materialRefreshedLayout(context);
          return TrackCard(
            style: mediaRowStyle(context),
            dense: refreshed,
            // Mornye shows the bare glyph in the accent, as its
            // Library rows do; Material sets it on a filled square,
            // neutral as a station's placeholder.
            leading: refreshed
                ? ClipRRect(
                    borderRadius: mediaRowCoverRadius(context),
                    child: SizedBox.square(
                      dimension: mediaRowCoverSize(context),
                      child: ColoredBox(
                        color: colors.surfaceContainerHighest,
                        child: Center(
                          child: AppIcon.adaptive(
                            entry.icon,
                            size: 24,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  )
                : context.isMornye
                ? SizedBox.square(
                    dimension: tokens.coverCompact,
                    child: Center(
                      child: AppIcon.adaptive(
                        entry.icon,
                        size: 24,
                        color: colors.primary,
                      ),
                    ),
                  )
                : ClipRRect(
                    borderRadius: tokens.borderRadiusThumb,
                    child: SizedBox.square(
                      dimension: tokens.coverCompact,
                      child: ColoredBox(
                        color: colors.secondaryContainer,
                        child: Center(
                          child: AppIcon.adaptive(
                            entry.icon,
                            size: 22,
                            color: colors.onSecondaryContainer,
                          ),
                        ),
                      ),
                    ),
                  ),
            leadingWidth: refreshed
                ? mediaRowCoverSize(context)
                : tokens.coverCompact,
            title: entry.label,
            trailing: context.isMornye
                ? AppIcon.adaptive(
                    Icons.chevron_right,
                    size: 14,
                    color: colors.onSurfaceVariant,
                  )
                : const AppIcon.adaptive(Icons.chevron_right),
            onTap: entry.open,
          );
        },
      ),
    ];
  }
}
