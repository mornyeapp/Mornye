import 'dart:async';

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
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_refresh_indicator.dart';
import 'package:mornye/widgets/app_search_field.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/browse_widgets.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/header_toolbar_actions.dart';
import 'package:mornye/widgets/radio/radio_actions.dart';
import 'package:mornye/widgets/radio/radio_add_station_sheet.dart';
import 'package:mornye/widgets/radio/radio_common.dart';
import 'package:mornye/widgets/radio/radio_paged_stations.dart';
import 'package:mornye/widgets/radio/radio_services.dart';
import 'package:mornye/widgets/radio/radio_station_cards.dart';
import 'package:mornye/widgets/radio/radio_station_tile.dart';
import 'package:mornye/widgets/scaled_drag_proxy.dart';
import 'package:mornye/widgets/track_card.dart';

/// Live radio: a directory search, the listener's stations as preset
/// buttons, the ones played lately, what is popular in a country (narrowed
/// by a genre chip) and in the world, and the genres to browse.
///
/// While the search field holds text its results replace the sections.
/// Add, Import, Export and Edit order live in the header; without it (the
/// Radio tab) they sit after the search field.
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

  static const _searchDelay = Duration(milliseconds: 400);
  static const _recentCount = 12;
  static const _popularCount = 5;
  static const _shelfCount = 20;

  /// Directory tags offered as genres, the most used ones that read as one.
  static const _genreTags = [
    'pop',
    'rock',
    'news',
    'talk',
    'jazz',
    'classical',
    'dance',
    'electronic',
    'oldies',
    '80s',
    '90s',
    'country',
    'house',
    'folk',
    'alternative',
    'soul',
    'chillout',
    'metal',
    'ambient',
    'sports',
  ];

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

  void _startEditing() {
    _clearSearch();
    setState(() => _order = [...ref.read(radioProvider).favorites]);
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

  /// The rows of the More menu.
  List<ContextMenuAction> _moreActions(BuildContext context) {
    final l10n = context.l10n;
    final favorites = ref.read(radioProvider).favorites;
    return [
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
    ];
  }

  Future<void> _refresh() async {
    ref.invalidate(radioTopStationsProvider);
    if (_query.isNotEmpty || _tag.isNotEmpty) {
      ref.invalidate(radioSearchProvider);
    }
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
    final scrollView = CustomScrollView(
      key: const PageStorageKey('radio-view'),
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        if (widget.showHeader)
          AppSliverHeader.page(
            title: l10n.radioTitle,
            actions: [
              HeaderToolbarGroup(
                children: [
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
        if (!editing) _searchField(context),
        if (searching)
          RadioPagedStations(
            key: ValueKey('radio-search:$_query'),
            query: RadioStationQuery(name: _query),
            emptyTitle: l10n.radioNoResults,
            emptyMessage: l10n.radioNoResultsMessage,
          )
        else ...[
          ..._favoriteSlivers(context),
          if (!editing) ...[
            ..._recentSlivers(context),
            ..._popularSlivers(context),
            ..._worldwideSlivers(context),
            ..._browseSlivers(context),
          ],
        ],
        const NavBarSliverSpacer(),
      ],
    );
    return PopScope(
      canPop: !editing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && editing) _stopEditing();
      },
      child: AppRefreshIndicator(onRefresh: _refresh, child: scrollView),
    );
  }

  /// The search field. Without the page header, Add and More sit after it.
  Widget _searchField(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.tokens;
    final field = AppSearchField(
      controller: _search,
      hintText: l10n.radioSearchHint,
      clearTooltip: l10n.dialogClear,
      samplesBackdrop: false,
      // Level with the Add and More buttons after it.
      besideToolbar: !widget.showHeader,
      onChanged: _onSearchChanged,
      onSubmitted: (text) {
        _debounce?.cancel();
        setState(() => _query = text.trim());
      },
      onClear: _clearSearch,
    );
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: wideListInset(context)),
      sliver: SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            tokens.gapLg,
            widget.showHeader ? 0 : tokens.gapMd,
            tokens.gapLg,
            0,
          ),
          child: widget.showHeader
              ? field
              : Row(
                  children: [
                    Expanded(child: field),
                    SizedBox(width: tokens.gapSm),
                    HeaderToolbarGroup(
                      children: [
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
        ),
      ),
    );
  }

  /// Your stations: the heading, then the rows, their reorder list, the
  /// loading rows or the empty state.
  List<Widget> _favoriteSlivers(BuildContext context) {
    final l10n = context.l10n;
    final (isLoaded, favorites) = ref.watch(
      radioProvider.select((state) => (state.isLoaded, state.favorites)),
    );
    final order = _order;
    final heading = SliverToBoxAdapter(
      child: RadioSectionHeading(
        title: l10n.radioYourStations,
        trailing: order == null
            ? null
            : ExpressiveButton(
                text: true,
                onPressed: _stopEditing,
                child: Text(l10n.dialogDone),
              ),
      ),
    );
    final tileInset = browseTileInset(context) + wideListInset(context);
    if (!isLoaded) {
      return [heading, RadioPresetGrid(stations: null, inset: tileInset)];
    }
    if (favorites.isEmpty) {
      // One quiet line: the page goes on to the stations to pick from.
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
    if (order != null) {
      return [
        heading,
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
    return [heading, RadioPresetGrid(stations: favorites, inset: tileInset)];
  }

  Widget _stationSliver(List<RadioStation> stations) => SliverPadding(
    padding: EdgeInsets.symmetric(horizontal: wideListInset(context)),
    sliver: SliverList.builder(
      itemCount: stations.length,
      itemBuilder: (context, index) => TrackCardSegment.at(
        key: ValueKey(stations[index].id),
        index: index,
        count: stations.length,
        child: RadioStationTile(station: stations[index], among: stations),
      ),
    ),
  );

  Widget _reorderSliver(BuildContext context, List<RadioStation> order) {
    final l10n = context.l10n;
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: wideListInset(context)),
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
                  trailing: ReorderableDragStartListener(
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
    final shelfInset = radioHeadingInset(context);
    return [
      SliverToBoxAdapter(
        child: RadioSectionHeading(
          title: l10n.radioRecentlyPlayed,
          trailing: Builder(
            builder: (button) => AppIconButton(
              tooltip: MaterialLocalizations.of(context).showMenuTooltip,
              icon: const AppIcon.adaptive(Icons.more_vert),
              onPressed: () => showHeaderMenu(
                button,
                groups: [
                  [
                    ContextMenuAction(
                      icon: Icons.clear_all,
                      label: l10n.radioClearRecents,
                      destructive: true,
                      onSelected: () =>
                          ref.read(radioProvider.notifier).clearRecents(),
                    ),
                  ],
                ],
              ),
            ),
          ),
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

  /// The most played stations of the chosen country, with the country
  /// button and Show all.
  List<Widget> _popularSlivers(BuildContext context) {
    final l10n = context.l10n;
    final tokens = context.tokens;
    final code = ref.watch(radioPopularCountryCodeProvider);
    final listener = ref.watch(radioListenerCountryProvider);
    final name = code.isEmpty
        ? null
        : ref.watch(
            radioCountriesProvider.select((async) {
              final list = async.value;
              if (list == null) return null;
              for (final country in list) {
                if (country.code.toUpperCase() == code) return country.name;
              }
              return null;
            }),
          );
    final countryLabel = code.isEmpty ? l10n.radioWorldwide : name ?? code;
    final title = code.isEmpty
        ? l10n.radioPopularWorldwide
        : code == listener
        ? l10n.radioPopularNearYou
        : l10n.radioPopularIn(countryLabel);
    // A genre chip narrows the list in place.
    final tag = _tag;
    final request = RadioTopRequest(countryCode: code, limit: _popularCount);
    final tagged = RadioStationQuery(
      countryCode: code,
      tag: tag,
      limit: _popularCount,
    );
    final top = tag.isEmpty
        ? ref.watch(radioTopStationsProvider(request))
        : ref.watch(radioSearchProvider(tagged));
    final stations = top.value;
    final Widget body;
    if (stations != null && stations.isNotEmpty) {
      body = _stationSliver(List.unmodifiable(stations));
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
          onRetry: () => ref.invalidate(
            tag.isEmpty
                ? radioTopStationsProvider(request)
                : radioSearchProvider(tagged),
          ),
        ),
      );
    } else {
      body = radioStationSkeletonSliver(context, count: _popularCount);
    }
    final selected = _genreTags.indexOf(tag) + 1;
    final mornye = context.isMornye;
    final country = Semantics(
      hint: l10n.radioChangeCountry,
      child: ExpressiveButton(
        text: true,
        // Mornye's sits after the heading, where a glyph would crowd it.
        icon: mornye ? null : const Icon(Icons.public),
        onPressed: () => _chooseCountry(context, code),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ConstrainedBox(
              // The heading's line has a little more room than the chip row.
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
    return [
      SliverToBoxAdapter(
        child: RadioSectionHeading(
          title: title,
          // Mornye ends the heading's line with the country, as a pull-down;
          // Material leads the chip row with it.
          trailing: mornye ? country : null,
          onShowAll: stations == null || stations.isEmpty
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
        child: Padding(
          padding: EdgeInsets.only(bottom: tokens.gapSm),
          child: ChoiceChipRow(
            inset: browseTileInset(context) + wideListInset(context),
            // The country comes first, then All and the genres.
            leading: mornye ? null : country,
            labels: [
              l10n.historyFilterAll,
              for (final genre in _genreTags) radioTagLabel(genre),
            ],
            selected: selected,
            onSelected: (index) =>
                setState(() => _tag = index == 0 ? '' : _genreTags[index - 1]),
          ),
        ),
      ),
      body,
    ];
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
        child: RadioSectionHeading(
          title: l10n.radioPopularWorldwide,
          onShowAll: stations == null
              ? null
              : () => pushPage<void>(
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
          inset: radioHeadingInset(context),
        ),
      ),
    ];
  }

  Future<void> _chooseCountry(BuildContext context, String current) async {
    final chosen = await showRadioCountryPicker(context, selected: current);
    if (chosen == null || !mounted) return;
    ref.read(radioPopularCountryProvider.notifier).choose(chosen.toUpperCase());
  }

  /// Browse by genre and by country.
  List<Widget> _browseSlivers(BuildContext context) {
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
      SliverToBoxAdapter(child: RadioSectionHeading(title: l10n.radioBrowse)),
      BrowseTileGrid(
        inset: browseTileInset(context) + wideListInset(context),
        minTileWidth: 104,
        labels: [for (final genre in _genreTags) radioTagLabel(genre)],
        onOpen: (index) => pushPage<void>(
          context,
          (_) => RadioStationListScreen(
            title: radioTagLabel(_genreTags[index]),
            query: RadioStationQuery(tag: _genreTags[index]),
          ),
        ),
      ),
      SliverToBoxAdapter(child: SizedBox(height: tokens.gapSm)),
      SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: wideListInset(context)),
        sliver: SliverList.list(
          children: [
            for (final (index, entry) in entries.indexed)
              TrackCardSegment.at(
                index: index,
                count: entries.length,
                child: TrackCard(
                  style: collectionTrackCardStyle(context),
                  // Mornye shows the bare glyph in the accent, as its
                  // Library rows do; Material sets it on a filled square.
                  leading: context.isMornye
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
                  leadingWidth: tokens.coverCompact,
                  title: entry.label,
                  trailing: context.isMornye
                      ? AppIcon.adaptive(
                          Icons.chevron_right,
                          size: 14,
                          color: colors.onSurfaceVariant,
                        )
                      : const AppIcon.adaptive(Icons.chevron_right),
                  onTap: entry.open,
                ),
              ),
          ],
        ),
      ),
    ];
  }
}
