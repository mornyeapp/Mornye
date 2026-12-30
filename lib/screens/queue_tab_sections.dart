part of 'queue_tab.dart';

/// A run of consecutive rows sharing one section label.
class _LibrarySection {
  const _LibrarySection(this.label, this.start, this.end);

  final String label;
  final int start;

  /// Exclusive.
  final int end;

  int get length => end - start;
}

final _letterPattern = RegExp(r'[\p{L}]', unicode: true);

final _monthYearFormats = <String, DateFormat>{};

DateFormat _monthYearFormat(BuildContext context) {
  final locale = Localizations.localeOf(context).toLanguageTag();
  return _monthYearFormats.putIfAbsent(locale, () => DateFormat.yMMMM(locale));
}

final _arrivalLabels = <int, String>{};
(String, DateTime)? _arrivalLabelsOf;

/// [arrivalDay], made once for each day of the last week and each month.
String _arrivalLabel(BuildContext context, DateTime at) {
  final locale = Localizations.localeOf(context).toLanguageTag();
  final now = DateTime.now();
  final today = DateTime.utc(now.year, now.month, now.day);
  if (_arrivalLabelsOf != (locale, today)) {
    _arrivalLabelsOf = (locale, today);
    _arrivalLabels.clear();
  }
  final day = at.toLocal();
  final days = today
      .difference(DateTime.utc(day.year, day.month, day.day))
      .inDays;
  // The last week's days count below zero, clear of any month.
  final key = days < 7 ? -1 - days.clamp(0, 6) : day.year * 12 + day.month;
  return _arrivalLabels.putIfAbsent(
    key,
    () => arrivalDay(context, day, now: now),
  );
}

/// First letter of [text] for an alphabetical index; digits and symbols
/// share `#`.
String _sectionInitial(String text) {
  final trimmed = text.trimLeft();
  for (final character in trimmed.characters) {
    final upper = character.toUpperCase();
    if (upper != character.toLowerCase()) return upper;
    if (_letterPattern.hasMatch(character)) return upper;
    return '#';
  }
  return '#';
}

const _alphabeticalSorts = {'a-z', 'z-a'};
const _artistSorts = {'artist-asc', 'artist-desc'};
const _albumSorts = {'album-asc', 'album-desc'};
const _addedSorts = {'latest', 'oldest'};
const _modifiedSorts = {'modified-newest', 'modified-oldest'};
const _dateSorts = {..._addedSorts, ..._modifiedSorts};
const _releaseSorts = {'release-newest', 'release-oldest'};

/// Orders by a file's size or date or a release year, which playlists lack.
bool _songOnlySort(String mode) =>
    mode.startsWith('size-') ||
    mode.startsWith('year-') ||
    _modifiedSorts.contains(mode);

extension _QueueTabSections on _QueueTabState {
  Iterable<String> get _availableLibrarySortModes {
    final mode =
        widget.librarySection ?? ref.read(settingsProvider).historyFilterMode;
    if (isDesktopPlatform && (mode == 'all' || mode == 'singles')) {
      return [...librarySortModes, ...librarySongColumnSortModes];
    }
    return mode == 'playlists'
        ? librarySortModes.where((sort) => !_songOnlySort(sort))
        : librarySortModes;
  }

  String _sortLabel(BuildContext context, String mode) {
    final l10n = context.l10n;
    if (librarySongColumnSortModes.contains(mode)) {
      final sort = _songTableSorts[mode]!;
      final label = trackTableColumnLabel(context, sort.column);
      return sort.ascending
          ? l10n.desktopTableSortedAscending(label)
          : l10n.desktopTableSortedDescending(label);
    }
    return switch (mode) {
      'oldest' => l10n.librarySortAddedOldest,
      'modified-newest' => l10n.librarySortModifiedNewest,
      'modified-oldest' => l10n.librarySortModifiedOldest,
      'size-desc' => l10n.libraryFilterSortSizeLargest,
      'size-asc' => l10n.libraryFilterSortSizeSmallest,
      'a-z' => l10n.searchSortTitleAZ,
      'z-a' => l10n.searchSortTitleZA,
      'artist-asc' => l10n.searchSortArtistAZ,
      'artist-desc' => l10n.searchSortArtistZA,
      'album-asc' => l10n.libraryFilterSortAlbumAsc,
      'album-desc' => l10n.libraryFilterSortAlbumDesc,
      'year-asc' => l10n.libraryFilterSortYearAsc,
      'year-desc' => l10n.libraryFilterSortYearDesc,
      'release-newest' => l10n.searchSortDateNewest,
      'release-oldest' => l10n.searchSortDateOldest,
      'genre-asc' => l10n.libraryFilterSortGenreAsc,
      'genre-desc' => l10n.libraryFilterSortGenreDesc,
      _ => l10n.librarySortAddedNewest,
    };
  }

  /// The name of the order [mode] and the way it runs: "Title" and "A-Z".
  ({String name, String way}) _sortParts(BuildContext context, String mode) {
    final l10n = context.l10n;
    if (librarySongColumnSortModes.contains(mode)) {
      return (
        name: trackTableColumnLabel(context, _songTableSorts[mode]!.column),
        way: librarySortAscends(mode)
            ? l10n.librarySortAscending
            : l10n.librarySortDescending,
      );
    }
    final label = _sortLabel(context, mode);
    final (:name, :way) = splitLibrarySortLabel(label);
    return (name: name, way: way ?? label);
  }

  /// A shorter name of an order by date, for a header without room.
  String? _shortSortLabel(BuildContext context, String mode) => switch (mode) {
    'latest' => context.l10n.libraryFilterSortLatest,
    'oldest' => context.l10n.libraryFilterSortOldest,
    'modified-newest' || 'modified-oldest' => context.l10n.libraryDateModified,
    _ => null,
  };

  /// The date of [item] that the current order goes by.
  DateTime _sortDate(UnifiedLibraryItem item, [String? sort]) =>
      _modifiedSorts.contains(sort ?? _sortMode)
      ? item.modifiedAt ?? item.addedAt
      : item.addedAt;

  /// Section label of [item] under the current sort, or null when the sort
  /// has no readable sections (genre and release dates are not loaded).
  String? _trackSectionLabel(
    BuildContext context,
    UnifiedLibraryItem item, [
    String? sort,
  ]) {
    final mode = sort ?? _sortMode;
    if (_alphabeticalSorts.contains(mode)) {
      return _sectionInitial(item.trackName);
    }
    if (_artistSorts.contains(mode)) {
      return _sectionInitial(item.artistName);
    }
    if (_albumSorts.contains(mode)) {
      return _sectionInitial(item.albumName);
    }
    if (_dateSorts.contains(mode)) {
      return _arrivalLabel(context, _sortDate(item, mode));
    }
    if (_releaseSorts.contains(mode)) {
      return _releaseSectionLabel(context, item);
    }
    return null;
  }

  /// Release month and year, or just the year when the release date names
  /// no month, for the release date sort's section headers. Undated items
  /// have no header and fall to the end of the list.
  String? _releaseSectionLabel(BuildContext context, UnifiedLibraryItem item) {
    final date =
        (item.historyItem?.releaseDate ?? item.localItem?.releaseDate)
            ?.trim() ??
        '';
    if (date.length < 4) return null;
    final year = date.substring(0, 4);
    if (int.tryParse(year) == null) return null;
    if (date.length >= 7 && date[4] == '-') {
      final month = int.tryParse(date.substring(5, 7));
      if (month != null && month >= 1 && month <= 12) {
        return _monthYearFormat(
          context,
        ).format(DateTime(int.parse(year), month));
      }
    }
    return year;
  }

  String? _albumSectionLabel(
    BuildContext context, {
    required String album,
    required String artist,
    required DateTime added,
  }) {
    if (_alphabeticalSorts.contains(_sortMode) ||
        _albumSorts.contains(_sortMode)) {
      return _sectionInitial(album);
    }
    if (_artistSorts.contains(_sortMode)) return _sectionInitial(artist);
    if (_dateSorts.contains(_sortMode)) {
      return _arrivalLabel(context, added);
    }
    return null;
  }

  List<_LibrarySection> _trackSections(
    BuildContext context,
    List<UnifiedLibraryItem> items,
  ) {
    final locale = Localizations.localeOf(context).toLanguageTag();
    // Today's songs are yesterday's after midnight.
    final day = DateUtils.dateOnly(DateTime.now());
    final sort = _sortMode;
    final previous = _sectionItems;
    final sameOrder =
        sort == _sectionSort && locale == _sectionLocale && day == _sectionDay;
    if (sameOrder && identical(items, previous)) return _cachedTrackSections;
    // The pager appends the next page to the existing item objects.
    // Verify the entire prefix so a refresh or a tag edit starts over.
    var offset = 0;
    if (sameOrder && previous != null && previous.length <= items.length) {
      while (offset < previous.length &&
          identical(previous[offset], items[offset])) {
        offset++;
      }
      if (offset != previous.length) offset = 0;
    }
    final sections = <_LibrarySection>[];
    String? label;
    var start = 0;
    if (offset > 0) {
      sections.addAll(_cachedTrackSections);
      final tail = sections.removeLast();
      start = tail.start;
      label = tail.label;
    }
    for (var i = offset; i < items.length; i++) {
      final next = _trackSectionLabel(context, items[i], sort) ?? '';
      if (i == 0) {
        label = next;
      } else if (next != label) {
        sections.add(_LibrarySection(label!, start, i));
        label = next;
        start = i;
      }
    }
    if (items.isNotEmpty) {
      sections.add(_LibrarySection(label!, start, items.length));
    }
    _sectionItems = items;
    _sectionSort = sort;
    _sectionLocale = locale;
    _sectionDay = day;
    return _cachedTrackSections = sections;
  }

  /// Track rows grouped under pinned section headers. Each section is its own
  /// connected run of rows.
  Widget _buildSectionedTrackSlivers({
    required BuildContext context,
    required List<UnifiedLibraryItem> items,
    required PinnedRowLayout? rowLayout,
    required IndexedWidgetBuilder rowBuilder,
    required int leadCount,
    required Widget Function(int index) leadBuilder,
  }) {
    final sections = _trackSections(context, items);
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: wideListInset(context)),
      sliver: _LibrarySectionList(
        sections: sections,
        rowLayout: rowLayout,
        leadCount: leadCount,
        leadBuilder: leadBuilder,
        rowBuilder: (context, index, section) => TrackCardSegment.at(
          key: ValueKey(items[index].id),
          index: index - section.start,
          count: section.length,
          child: rowBuilder(context, index),
        ),
      ),
    );
  }

  /// Quick sort control beside a page's count.
  Widget _buildSortButton(BuildContext context) => Builder(
    builder: (context) => ExpressiveButton(
      text: true,
      onPressed: () => _showSortSheet(context),
      icon: const AppIcon(Icons.sort, size: 18),
      style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
      child: Text(_sortLabel(context, _sortMode)),
    ),
  );

  /// Every order once: the current one as it runs, the others as they start.
  List<String> get _sortChoices =>
      librarySortChoices(_availableLibrarySortModes, _sortMode);

  /// What choosing [mode] sorts by: the current order runs the other way.
  String _sortAfter(String mode) {
    if (mode != _sortMode) return mode;
    final (start, turned) = librarySortWays(mode);
    return mode == start ? turned : start;
  }

  void _setSortMode(String mode) {
    if (mode == _sortMode || !mounted) return;
    _restackCovers(expectsChange: true, () {
      ref.read(settingsProvider.notifier).setHistorySortMode(mode);
      _setState(() {
        _resetLibraryPaging();
      });
    });
  }

  /// The orders as a checked menu below the sort button, on desktop; the
  /// checked one turns round. [anchor] is the button when [context] is not.
  bool _showSortMenu(BuildContext context, {BuildContext? anchor}) {
    final position = isDesktopPlatform
        ? contextMenuPositionBelow(anchor ?? context)
        : null;
    if (position == null) return false;
    showContextMenu(
      context,
      position: position,
      groups: [
        [
          for (final mode in _sortChoices)
            ContextMenuAction(
              icon: switch (mode) {
                'a-z' || 'z-a' => Icons.sort_by_alpha,
                'artist-asc' || 'artist-desc' => Icons.person_outline,
                'album-asc' || 'album-desc' => Icons.album_outlined,
                'year-asc' ||
                'year-desc' ||
                'release-newest' ||
                'release-oldest' => Icons.event_outlined,
                'genre-asc' || 'genre-desc' => Icons.category_outlined,
                'quality-asc' || 'quality-desc' => Icons.high_quality_outlined,
                'favorite-asc' || 'favorite-desc' => Icons.star_border,
                'size-desc' || 'size-asc' => Icons.storage_outlined,
                'modified-newest' ||
                'modified-oldest' => Icons.edit_calendar_outlined,
                _ => Icons.schedule,
              },
              // Mornye checks at the row's start and names the way itself.
              label: mode == _sortMode && context.isMornye
                  ? _sortLabel(context, mode)
                  : _sortParts(context, mode).name,
              checked: mode == _sortMode,
              way: mode == _sortMode
                  ? (
                      name: _sortParts(context, mode).way,
                      ascending: librarySortAscends(mode),
                    )
                  : null,
              onSelected: () => _setSortMode(_sortAfter(mode)),
            ),
        ],
      ],
    );
    return true;
  }

  /// Sort, filter and, given a [viewMode], the list/grid switch of a Library
  /// page, led by Shuffle where [onShuffle] is given. Material 3 Expressive
  /// joins them in one connected button group with the labels and tooltips
  /// of the separate buttons, which Mornye and reduced motion keep.
  List<Widget> _buildLibraryTools(
    BuildContext context, {
    String? viewMode,
    VoidCallback? onShuffle,
  }) {
    if (!materialExpressiveEnabled(context)) {
      return [
        if (onShuffle != null)
          _buildLibraryShuffleButton(context, onPressed: onShuffle),
        _buildSortButton(context),
        _buildFilterButton(context),
        if (viewMode != null) _buildViewModeButton(context, viewMode),
      ];
    }
    final l10n = context.l10n;
    final filterCount = _activeFilterCount;
    return [
      ToolButtonGroup(
        tools: [
          if (onShuffle != null)
            ToolButton(
              icon: const AppIcon(Icons.shuffle),
              tooltip: l10n.actionShuffle,
              onPressed: (_) => onShuffle(),
            ),
          ToolButton(
            icon: const AppIcon(Icons.sort),
            label: _sortLabel(context, _sortMode),
            // The menu anchors below the button but opens from the page, so
            // it does not inherit the button's text and icon styles.
            onPressed: (button) => _showSortSheet(context, anchor: button),
          ),
          ToolButton(
            icon: AnimatedBadge(
              count: filterCount,
              child: Badge(
                isLabelVisible: filterCount > 0,
                label: RollingCountText('$filterCount'),
                child: const AppIcon(Icons.filter_list),
              ),
            ),
            label: l10n.libraryFilterTitle,
            onPressed: (_) => _showFilterSheet(context),
            onLongPress: filterCount > 0 ? _resetFilters : null,
          ),
          if (viewMode != null) _viewTool(context, viewMode),
        ],
      ),
    ];
  }

  /// The list or grid switch of the Songs page, named for the layout a tap
  /// gives.
  ToolButton _viewTool(BuildContext context, String viewMode) {
    final grid = viewMode == 'grid';
    return ToolButton(
      icon: AppIcon(grid ? Icons.view_list : Icons.grid_view),
      tooltip: grid
          ? context.l10n.appearanceHistoryViewList
          : context.l10n.appearanceHistoryViewGrid,
      onPressed: (_) => _restackCovers(
        () => ref
            .read(settingsProvider.notifier)
            .setHistoryViewMode(grid ? 'list' : 'grid'),
      ),
    );
  }

  /// A phone's Library tools as one quiet connected set ending on the edge
  /// of the list's boxes. Reduced motion keeps separate icon buttons.
  Widget _phoneTools(BuildContext context, List<ToolButton> tools) {
    if (materialExpressiveEnabled(context)) {
      return ToolButtonGroup(tools: tools);
    }
    return Row(mainAxisSize: MainAxisSize.min, children: _plainTools(tools));
  }

  /// [tools] as separate icon buttons.
  List<Widget> _plainTools(List<ToolButton> tools) => [
    for (final tool in tools)
      Builder(
        builder: (button) => GestureDetector(
          onLongPress: tool.onLongPress,
          child: AppIconButton(
            tooltip: tool.tooltip,
            onPressed: () => tool.onPressed(button),
            icon: tool.icon,
          ),
        ),
      ),
  ];

  /// The playlists' own sort and, in the custom order, the page that edits it.
  List<ToolButton> _playlistOrderTools(BuildContext context) {
    final order = _playlistOrder(context);
    if (order == null) return const [];
    return [
      ToolButton(
        icon: Semantics(
          value: order.label,
          child: const AppIcon.adaptive(Icons.sort),
        ),
        tooltip: context.l10n.playlistsSort,
        onPressed: order.open,
      ),
      ?order.edit,
    ];
  }

  /// The name of the playlists' order, its choices below a given button and
  /// the custom order's own tool. Null while there is nothing to order.
  ({
    String label,
    Future<void> Function(BuildContext button) open,
    ToolButton? edit,
  })?
  _playlistOrder(BuildContext context) {
    final l10n = context.l10n;
    final playlists = ref.watch(
      libraryCollectionsProvider.select((state) => state.playlists),
    );
    if (playlists.length < 2) return null;
    final current = ref.watch(playlistSortProvider);
    String label(PlaylistSort sort) => switch (sort) {
      PlaylistSort.custom => l10n.albumSortCustom,
      PlaylistSort.latest => l10n.libraryFilterSortLatest,
      PlaylistSort.oldest => l10n.libraryFilterSortOldest,
      PlaylistSort.nameAsc => l10n.searchSortTitleAZ,
      PlaylistSort.nameDesc => l10n.searchSortTitleZA,
    };
    void editOrder() =>
        pushPage<void>(this.context, (_) => const PlaylistOrderPage());
    Future<void> choose(PlaylistSort sort) async {
      final order = ref.read(playlistOrderProvider);
      await ref
          .read(playlistOrderProvider.notifier)
          .setSort(
            sort,
            shown: [
              for (final playlist in sortPlaylists(playlists, current, order))
                playlist.id,
            ],
          );
      // The first custom order has nothing to show yet, so it opens to edit.
      if (mounted && sort == PlaylistSort.custom && order.ids.isEmpty) {
        editOrder();
      }
    }

    ContextMenuAction action(PlaylistSort sort, IconData icon) =>
        ContextMenuAction(
          icon: icon,
          label: label(sort),
          checked: sort == current,
          onSelected: () => choose(sort),
        );
    return (
      label: label(current),
      open: (button) => showHeaderMenu(
        button,
        choiceTitle: l10n.playlistsSort,
        groups: [
          [action(PlaylistSort.custom, Icons.swap_vert)],
          [
            action(PlaylistSort.latest, Icons.schedule),
            action(PlaylistSort.oldest, Icons.schedule),
            action(PlaylistSort.nameAsc, Icons.sort_by_alpha),
            action(PlaylistSort.nameDesc, Icons.sort_by_alpha),
          ],
        ],
      ),
      edit: current != PlaylistSort.custom
          ? null
          : ToolButton(
              icon: const AppIcon.adaptive(Icons.swap_vert),
              tooltip: l10n.playlistEditOrder,
              onPressed: (_) => editOrder(),
            ),
    );
  }

  /// Shuffle on the Songs page. Material shows it as one of the page's
  /// tools: the first segment of their group ([_buildLibraryTools]), or
  /// this plain icon button where the tools are separate buttons. Mornye
  /// uses the gray Shuffle capsule of its collection headers, across the
  /// page on phones.
  Widget _buildLibraryShuffleButton(
    BuildContext context, {
    required VoidCallback onPressed,
  }) {
    final l10n = context.l10n;
    if (context.isMornye) {
      final button = HeaderFilledButton(
        icon: Icons.shuffle,
        label: l10n.actionShuffle,
        tonal: true,
        onPressed: onPressed,
      );
      final edge = touchPageMargin(context) + wideListInset(context);
      return Padding(
        padding: EdgeInsets.fromLTRB(edge, 8, edge, 0),
        child: isDesktopPlatform
            ? Align(alignment: AlignmentDirectional.centerStart, child: button)
            : SizedBox(width: double.infinity, child: button),
      );
    }
    return AppIconButton(
      tooltip: l10n.actionShuffle,
      onPressed: onPressed,
      icon: const AppIcon(Icons.shuffle),
    );
  }

  Widget _buildViewModeButton(BuildContext context, String viewMode) {
    final grid = viewMode == 'grid';
    return AppIconButton(
      tooltip: grid
          ? context.l10n.appearanceHistoryViewList
          : context.l10n.appearanceHistoryViewGrid,
      icon: AppIcon(grid ? Icons.view_list : Icons.grid_view),
      onPressed: () => ref
          .read(settingsProvider.notifier)
          .setHistoryViewMode(grid ? 'list' : 'grid'),
    );
  }

  Future<T?> _showLibraryOptionsSheet<T>(
    BuildContext context, {
    required ScrollableWidgetBuilder builder,
  }) => showAppModalBottomSheet<T>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (context) => AppScrollableSheet(builder: builder),
  );

  /// The sort choices: a menu below [anchor] on a computer, else a sheet.
  Future<void> _showSortSheet(
    BuildContext context, {
    BuildContext? anchor,
  }) async {
    if (_showSortMenu(context, anchor: anchor)) return;
    final selected = await _showLibraryOptionsSheet<String>(
      context,
      builder: (sheetContext, scrollController) => AppBottomSheet(
        title: sheetContext.l10n.libraryFilterSort,
        child: SingleChildScrollView(
          controller: scrollController,
          padding: EdgeInsets.only(bottom: sheetContext.tokens.gapLg),
          child: _sortSheetChoices(sheetContext),
        ),
      ),
    );
    if (selected != null) _setSortMode(selected);
  }

  Widget _sortSheetChoices(BuildContext sheetContext) => SettingsGroup(
    children: [
      for (final mode in _sortChoices)
        if (sheetContext.isMornye)
          SettingsItem(
            title: _sortParts(sheetContext, mode).name,
            selected: mode == _sortMode,
            trailing: mode == _sortMode
                ? _sortWay(sheetContext, mode)
                : const SizedBox.shrink(),
            showDivider: mode != _sortChoices.last,
            onTap: () => Navigator.pop(sheetContext, _sortAfter(mode)),
          )
        else
          ListTile(
            dense: true,
            minTileHeight: sheetContext.tokens.minTouchTarget,
            contentPadding: EdgeInsets.symmetric(
              horizontal: sheetContext.tokens.rowPaddingH,
            ),
            titleTextStyle: Theme.of(sheetContext).textTheme.bodyLarge,
            title: Text(_sortParts(sheetContext, mode).name),
            selected: mode == _sortMode,
            trailing: mode == _sortMode ? _sortWay(sheetContext, mode) : null,
            onTap: () => Navigator.pop(sheetContext, _sortAfter(mode)),
          ),
    ],
  );

  /// The way the current order runs, at the end of its row.
  Widget _sortWay(BuildContext context, String mode) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.primary;
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: MediaQuery.widthOf(context) * 0.45),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: context.tokens.gapSm,
        children: [
          Flexible(
            child: Text(
              _sortParts(context, mode).way,
              textAlign: TextAlign.end,
              style: theme.textTheme.bodyMedium?.copyWith(color: color),
            ),
          ),
          AppIcon(
            librarySortAscends(mode)
                ? Icons.arrow_upward
                : Icons.arrow_downward,
            size: 20,
            color: color,
          ),
        ],
      ),
    );
  }

  /// Albums | Singles switch at the top of the Albums page.
  Widget _buildAlbumsModeToggle(BuildContext context) {
    final inset = touchPageMargin(context) + wideListInset(context);
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(inset, 8, inset, 0),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: LibraryViewToggle(
          labels: [
            context.l10n.historyFilterAlbums,
            context.l10n.historyFilterSingles,
          ],
          selected: _albumsShowSingles ? 1 : 0,
          onChanged: (index) => _setAlbumsShowSingles(index == 1),
        ),
      ),
    );
  }

  /// Artists across downloaded and scanned music, alphabetically under
  /// pinned letter headers. Tapping one opens that artist's albums.
  Widget _buildArtistsPage(BuildContext context, ColorScheme colorScheme) {
    return Consumer(
      builder: (context, ref, _) {
        final request = _artistsRequest(ref);
        final state = ref.watch(libraryBrowseProvider(request));
        return NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            if (notification.depth == 0 &&
                notification.metrics.extentAfter < 800 &&
                (state.value?.hasMore ?? false)) {
              ref.read(libraryBrowseProvider(request).notifier).loadMore();
            }
            return false;
          },
          child: _alphabeticalPage(
            context,
            colorScheme,
            artists: true,
            entries: state.value?.entries ?? const [],
            state: state,
            loadingMore: state.value?.isLoadingMore ?? false,
            onRetry: () => ref.invalidate(libraryBrowseProvider(request)),
          ),
        );
      },
    );
  }

  /// Genres across downloaded and scanned music, by name under pinned
  /// letter headers. Tapping one opens its songs.
  Widget _buildGenresPage(BuildContext context, ColorScheme colorScheme) {
    return Consumer(
      builder: (context, ref, _) {
        final state = ref.watch(libraryGenresProvider);
        return _alphabeticalPage(
          context,
          colorScheme,
          artists: false,
          entries: state.value ?? const [],
          state: state,
          onRetry: () => ref.invalidate(libraryGenresProvider),
        );
      },
    );
  }

  /// Artists load in pages from the chosen source. Genres arrive all at once
  /// and can drop sparse letter headings when laid out in columns.
  Widget _alphabeticalPage(
    BuildContext context,
    ColorScheme colorScheme, {
    required bool artists,
    required List<LibraryBrowseEntry> entries,
    required AsyncValue<Object> state,
    required VoidCallback onRetry,
    bool loadingMore = false,
  }) {
    final cached = artists ? _artistSectionsCache : _genreSectionsCache;
    final List<_LibrarySection> sections;
    if (cached != null && identical(cached.$1, entries)) {
      sections = cached.$2;
    } else {
      sections = _initialSections(entries);
      if (artists) {
        _artistSectionsCache = (entries, sections);
      } else {
        _genreSectionsCache = (entries, sections);
      }
    }
    final l10n = context.l10n;
    final inset = wideListInset(context);
    final loading = state.isLoading && entries.isEmpty;
    Widget empty() {
      if (loading) return const Center(child: AppLoadingIndicator());
      if (state.hasError) {
        return _browseLoadFailed(
          context,
          title: artists
              ? l10n.libraryArtistsLoadFailed
              : l10n.libraryGenresLoadFailed,
          onRetry: onRetry,
        );
      }
      final message = artists
          ? l10n.libraryArtistsEmpty
          : l10n.libraryGenresEmpty;
      if (materialPhoneLayout(context)) {
        return EmptyState(
          icon: artists ? Icons.person_outline : Icons.sell_outlined,
          title: artists
              ? l10n.libraryArtistsEmptyTitle
              : l10n.libraryGenresEmptyTitle,
          message: message,
        );
      }
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            message,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      );
    }

    final covers = _coverLibrary(context);
    Widget rows() {
      if (covers && !artists) return _genreCards(context, entries);
      final list = covers
          ? _artistCovers(context, entries)
          : _LibrarySectionList(
              sections: sections,
              rowBuilder: (_, index, section) {
                final entry = entries[index];
                return _BrowseRow(
                  key: ValueKey(
                    artists ? 'artist_${entry.key}' : 'genre_${entry.key}',
                  ),
                  entry: entry,
                  artist: artists,
                  first: index == section.start,
                  last: index == section.end - 1,
                  onTap: () => pushPage<void>(
                    context,
                    (_) => artists
                        ? LibraryArtistScreen(artist: entry.artist)
                        : LibraryMixScreen.genre(genre: entry),
                  ),
                );
              },
            );
      if (!artists) return list;
      return SliverMainAxisGroup(
        slivers: [
          list,
          if (loadingMore)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: AppLoadingIndicator(size: 22)),
              ),
            ),
        ],
      );
    }

    final page = _libraryPageScroller(
      // The thumb spans the loaded rows, even when the total is unknown.
      labelAt: (fraction) {
        if (entries.isEmpty) return null;
        final entry = entries[(fraction * (entries.length - 1)).round()];
        return _sectionInitial(artists ? entry.artist : entry.name);
      },
      child: CustomScrollView(
        slivers: [
          if (artists)
            SliverToBoxAdapter(
              child: LibrarySourceNote(
                padding: EdgeInsets.fromLTRB(inset + 16, 4, inset + 8, 0),
              ),
            ),
          ...fadeLoadedState(
            context,
            loading: loading,
            key: ValueKey(
              artists ? 'library-artists-state' : 'library-genres-state',
            ),
            delayLoading: true,
            [
              if (entries.isEmpty)
                SliverFillRemaining(hasScrollBody: false, child: empty())
              else
                SliverPadding(
                  padding: covers
                      ? EdgeInsets.zero
                      : EdgeInsets.fromLTRB(inset, 8, inset, 0),
                  sliver: rows(),
                ),
            ],
          ),
          const NavBarSliverSpacer(),
        ],
      ),
    );
    // Around an empty list too, which would lose its fade with the wrapper.
    return covers && artists
        ? _pinchCovers('artists', enabled: entries.isNotEmpty, child: page)
        : page;
  }

  /// A browse page that could not load, as the Folders page shows it.
  Widget _browseLoadFailed(
    BuildContext context, {
    required String title,
    required VoidCallback onRetry,
  }) {
    if (materialPhoneLayout(context)) {
      return ErrorCard(
        error: title,
        colorScheme: Theme.of(context).colorScheme,
        onRetry: onRetry,
      );
    }
    return EmptyState(
      icon: Icons.error_outline,
      title: title,
      action: ExpressiveButton(
        text: true,
        icon: const Icon(Icons.refresh),
        onPressed: onRetry,
        child: Text(context.l10n.dialogRetry),
      ),
    );
  }
}

/// Letter sections over [entries], which come sorted by name.
List<_LibrarySection> _initialSections(List<LibraryBrowseEntry> entries) {
  final sections = <_LibrarySection>[];
  for (var i = 0; i < entries.length; i++) {
    final label = _sectionInitial(entries[i].name);
    if (sections.isEmpty || sections.last.label != label) {
      if (sections.isNotEmpty) {
        final last = sections.removeLast();
        sections.add(_LibrarySection(last.label, last.start, i));
      }
      sections.add(_LibrarySection(label, i, entries.length));
    }
  }
  return sections;
}

class _LibrarySectionList extends StatelessWidget {
  const _LibrarySectionList({
    required this.sections,
    required this.rowBuilder,
    this.rowLayout,
    this.leadCount = 0,
    this.leadBuilder,
  });

  final List<_LibrarySection> sections;
  final PinnedRowLayout? rowLayout;
  final Widget Function(
    BuildContext context,
    int index,
    _LibrarySection section,
  )
  rowBuilder;
  final int leadCount;
  final Widget Function(int index)? leadBuilder;

  @override
  Widget build(BuildContext context) {
    final starts = <int>[];
    final headers = <int>[];
    var count = leadCount;
    for (final section in sections) {
      starts.add(count);
      if (section.label.isNotEmpty) headers.add(count++);
      count += section.length;
    }
    return PinnedSectionSliverList(
      headerIndexes: headers,
      rowLayout: rowLayout,
      delegate: SliverChildBuilderDelegate((context, index) {
        if (index < leadCount) return leadBuilder!(index);
        var low = 0;
        var high = starts.length;
        while (low < high) {
          final middle = (low + high) ~/ 2;
          if (starts[middle] <= index) {
            low = middle + 1;
          } else {
            high = middle;
          }
        }
        final section = sections[low - 1];
        final hasHeader = section.label.isNotEmpty;
        final offset = index - starts[low - 1];
        if (hasHeader && offset == 0) {
          return _LibrarySectionHeader(label: section.label);
        }
        final row = offset - (hasHeader ? 1 : 0);
        return rowBuilder(context, section.start + row, section);
      }, childCount: count),
    );
  }
}

/// Pinned label above a section of library rows, aligned with their start.
class _LibrarySectionHeader extends StatelessWidget {
  const _LibrarySectionHeader({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // A phone's or tablet's letters and months sit in line with the content
    // of the boxed run under them, with air above.
    final plain = _touchLibrary(context);
    final tokens = context.tokens;
    // Opaque, so the pinned header covers the rows scrolling under it.
    return ColoredBox(
      color: theme.scaffoldBackgroundColor,
      child: Padding(
        padding: plain
            ? EdgeInsets.fromLTRB(
                tokens.gapLg + tokens.gapMd,
                20,
                tokens.gapLg + tokens.gapMd,
                tokens.gapXs,
              )
            : const EdgeInsets.fromLTRB(20, 12, 20, 6),
        child: Semantics(
          header: true,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: theme.colorScheme.primary,
            ),
          ),
        ),
      ),
    );
  }
}

/// The menu of an artist or a genre, for a long press or a right click, and
/// the early start of its page.
class _BrowseMenu extends ConsumerWidget {
  const _BrowseMenu({
    super.key,
    required this.entry,
    required this.artist,
    required this.onOpen,
    required this.child,
  });

  final LibraryBrowseEntry entry;
  final bool artist;
  final VoidCallback onOpen;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) => DesktopContextMenuRegion(
    touch: true,
    onContextMenu: (position) => showContextMenu(
      context,
      position: position,
      subject: MenuSubject(
        title: entry.name,
        subtitle: context.l10n.tracksCount(entry.trackCount),
        art: entry.cover,
        arts: artist ? const [] : entry.covers,
        songFile: entry.samplePath,
        picture: artist ? _picture() : null,
        icon: Icons.category_outlined,
        round: artist,
      ),
      groups: [
        [
          ContextMenuAction(
            icon: Icons.open_in_new,
            label: context.l10n.desktopMenuOpen,
            onSelected: onOpen,
          ),
          homePinMenuAction(
            context,
            ref,
            homePinOfBrowseEntry(
              entry,
              artist ? HomePinKind.artist : HomePinKind.genre,
            ),
          ),
        ],
        if (artist) artistPictureMenuActions(context, ref, entry.artist),
      ],
    ),
    child: artist
        ? CollectionPress.artist(entry.artist, child: child)
        : CollectionPress.genre(entry.key, child: child),
  );

  /// The artist's own picture, else a cover of theirs, as on the page.
  Widget _picture() => SizedBox.square(
    dimension: 120,
    child: LibraryArtistPicture(
      artist: entry.artist,
      cacheWidth: 240,
      fallback: (context) {
        final colors = Theme.of(context).colorScheme;
        return (entry.cover ?? '').isEmpty && entry.samplePath.isEmpty
            ? ColoredBox(
                color: colors.surfaceContainerHighest,
                child: AppIcon(
                  Icons.person,
                  size: 44,
                  color: colors.onSurfaceVariant,
                ),
              )
            : PlayerArtwork(
                artUri: entry.cover,
                colorScheme: colors,
                cacheWidth: 240,
                songFile: entry.samplePath,
              );
      },
    ),
  );
}

/// A row of the Artists or Genres page: the artist's shaped avatar or the
/// genre's square cover, its name and its song count.
class _BrowseRow extends StatelessWidget {
  const _BrowseRow({
    super.key,
    required this.entry,
    required this.first,
    required this.last,
    required this.onTap,
    required this.artist,
  });

  final LibraryBrowseEntry entry;

  /// Whether the row starts or ends its letter's run.
  final bool first;
  final bool last;
  final VoidCallback onTap;
  final bool artist;

  @override
  Widget build(BuildContext context) {
    final artwork = SizedBox.square(
      dimension: 52,
      child: _entryCover(
        context,
        entry,
        entry.cover,
        artist: artist,
        cacheWidth: (52 * MediaQuery.devicePixelRatioOf(context)).ceil(),
      ),
    );
    return _BrowseMenu(
      entry: entry,
      artist: artist,
      onOpen: onTap,
      child: _filledRow(context, artwork),
    );
  }

  Widget _filledRow(BuildContext context, Widget artwork) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, first ? 0 : 1, 16, last ? 4 : 1),
      child: Material(
        color: settingsGroupColor(context),
        borderRadius: connectedRowRadius(context, first: first, last: last),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                if (artist)
                  AppShapeClip(kind: AppShapes.artist, child: artwork)
                else
                  ClipRRect(
                    borderRadius: BorderRadius.circular(
                      context.tokens.radiusThumb,
                    ),
                    child: artwork,
                  ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        context.l10n.tracksCount(entry.trackCount),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                AppIcon(Icons.chevron_right, color: colors.onSurfaceVariant),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
