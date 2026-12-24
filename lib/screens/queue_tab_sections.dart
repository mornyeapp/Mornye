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
const _dateSorts = {'latest', 'oldest'};
const _releaseSorts = {'release-newest', 'release-oldest'};

extension _QueueTabSections on _QueueTabState {
  Iterable<String> get _availableLibrarySortModes {
    final mode =
        widget.librarySection ?? ref.read(settingsProvider).historyFilterMode;
    if (isDesktopPlatform && (mode == 'all' || mode == 'singles')) {
      return [...librarySortModes, ...librarySongColumnSortModes];
    }
    return mode == 'playlists'
        ? librarySortModes.where(
            (sort) => !sort.startsWith('size-') && !sort.startsWith('year-'),
          )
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
      'oldest' => l10n.libraryFilterSortOldest,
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
      _ => l10n.libraryFilterSortLatest,
    };
  }

  /// Section label of [item] under the current sort, or null when the sort
  /// has no readable sections (genre and release dates are not loaded).
  String? _trackSectionLabel(BuildContext context, UnifiedLibraryItem item) {
    if (_alphabeticalSorts.contains(_sortMode)) {
      return _sectionInitial(item.trackName);
    }
    if (_artistSorts.contains(_sortMode)) {
      return _sectionInitial(item.artistName);
    }
    if (_albumSorts.contains(_sortMode)) {
      return _sectionInitial(item.albumName);
    }
    if (_dateSorts.contains(_sortMode)) {
      return _monthYearFormat(context).format(item.addedAt);
    }
    if (_releaseSorts.contains(_sortMode)) {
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
      return _monthYearFormat(context).format(added);
    }
    return null;
  }

  List<_LibrarySection> _trackSections(
    BuildContext context,
    List<UnifiedLibraryItem> items,
  ) {
    final locale = Localizations.localeOf(context).toLanguageTag();
    if (identical(items, _sectionItems) &&
        _sortMode == _sectionSort &&
        locale == _sectionLocale) {
      return _cachedTrackSections;
    }
    final sections = <_LibrarySection>[];
    // Date labels name only the month, so each month is formatted once.
    final monthLabels = _dateSorts.contains(_sortMode) ? <int, String>{} : null;
    String? label;
    var start = 0;
    for (var i = 0; i < items.length; i++) {
      final added = items[i].addedAt;
      final next = monthLabels != null
          ? monthLabels.putIfAbsent(
              added.year * 12 + added.month,
              () => _trackSectionLabel(context, items[i]) ?? '',
            )
          : _trackSectionLabel(context, items[i]) ?? '';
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
    _sectionSort = _sortMode;
    _sectionLocale = locale;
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

  void _setSortMode(String mode) {
    if (mode == _sortMode || !mounted) return;
    ref.read(settingsProvider.notifier).setHistorySortMode(mode);
    _setState(() {
      _resetLibraryPaging();
    });
  }

  /// The sort modes as a checked menu below the sort button, on desktop.
  /// [anchor] is the button when [context] is not.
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
          for (final mode in _availableLibrarySortModes)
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
                _ => Icons.schedule,
              },
              label: _sortLabel(context, mode),
              checked: mode == _sortMode,
              onSelected: () => _setSortMode(mode),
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
    if (materialPhoneLayout(context)) {
      // Icons alone, so the four fit beside the count.
      return [
        _phoneTools(context, [
          if (onShuffle != null)
            ToolButton(
              icon: const AppIcon(Icons.shuffle),
              tooltip: context.l10n.actionShuffle,
              onPressed: (_) => onShuffle(),
            ),
          ToolButton(
            icon: Semantics(
              value: _sortLabel(context, _sortMode),
              child: const AppIcon(Icons.sort),
            ),
            tooltip: context.l10n.libraryFilterSort,
            onPressed: (_) => _showSortSheet(context),
          ),
          _filterTool(context),
          if (viewMode != null) _viewTool(context, viewMode),
        ]),
      ];
    }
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
      onPressed: (_) => ref
          .read(settingsProvider.notifier)
          .setHistoryViewMode(grid ? 'list' : 'grid'),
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
    final l10n = context.l10n;
    final playlists = ref.watch(
      libraryCollectionsProvider.select((state) => state.playlists),
    );
    if (playlists.length < 2) return const [];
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
    return [
      ToolButton(
        icon: Semantics(
          value: label(current),
          child: const AppIcon.adaptive(Icons.sort),
        ),
        tooltip: l10n.playlistsSort,
        onPressed: (button) => showHeaderMenu(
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
      ),
      if (current == PlaylistSort.custom)
        ToolButton(
          icon: const AppIcon.adaptive(Icons.swap_vert),
          tooltip: l10n.playlistEditOrder,
          onPressed: (_) => editOrder(),
        ),
    ];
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
      final edge = 16 + wideListInset(context);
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
      for (final mode in _availableLibrarySortModes)
        if (sheetContext.isMornye)
          SettingsItem(
            title: _sortLabel(sheetContext, mode),
            selected: mode == _sortMode,
            trailing: mode == _sortMode
                ? AppIcon(
                    Icons.check,
                    color: Theme.of(sheetContext).colorScheme.primary,
                  )
                : const SizedBox.shrink(),
            showDivider: mode != _availableLibrarySortModes.last,
            onTap: () => Navigator.pop(sheetContext, mode),
          )
        else
          ListTile(
            dense: true,
            minTileHeight: sheetContext.tokens.minTouchTarget,
            contentPadding: EdgeInsets.symmetric(
              horizontal: sheetContext.tokens.rowPaddingH,
            ),
            titleTextStyle: Theme.of(sheetContext).textTheme.bodyLarge,
            title: Text(_sortLabel(sheetContext, mode)),
            selected: mode == _sortMode,
            trailing: mode == _sortMode
                ? AppIcon(
                    Icons.check,
                    color: Theme.of(sheetContext).colorScheme.primary,
                  )
                : null,
            onTap: () => Navigator.pop(sheetContext, mode),
          ),
    ],
  );

  /// Albums | Singles switch at the top of the Albums page.
  Widget _buildAlbumsModeToggle(BuildContext context) {
    final inset = 16 + wideListInset(context);
    return Padding(
      // A wide page's pills carry 4dp of their gap at the start; a phone's
      // connected group spans the row.
      padding: materialWideLayout(context)
          ? EdgeInsetsDirectional.fromSTEB(inset - 4, 4, inset, 0)
          : EdgeInsetsDirectional.fromSTEB(inset, 8, inset, 0),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: _albumsModeToggle(context),
      ),
    );
  }

  Widget _albumsModeToggle(BuildContext context) => LibraryViewToggle(
    labels: [
      context.l10n.historyFilterAlbums,
      context.l10n.historyFilterSingles,
    ],
    selected: _albumsShowSingles ? 1 : 0,
    onChanged: (index) => _setAlbumsShowSingles(index == 1),
  );

  /// Artists across downloaded and scanned music, alphabetically under
  /// pinned letter headers. Tapping one opens that artist's albums.
  Widget _buildArtistsPage(BuildContext context, ColorScheme colorScheme) {
    return Consumer(
      builder: (context, ref, _) {
        final request = (
          artists: true,
          artist: null,
          search: '',
          sort: 'a-z',
          limit: 80,
          completeness: null,
          source: ref.watch(librarySourceProvider),
        );
        final state = ref.watch(libraryBrowseProvider(request));
        final entries = state.value?.entries ?? const <LibraryBrowseEntry>[];
        final cached = _artistSectionsCache;
        final List<_LibrarySection> sections;
        if (cached != null && identical(cached.$1, entries)) {
          sections = cached.$2;
        } else {
          sections = _initialSections(entries);
          _artistSectionsCache = (entries, sections);
        }
        void openArtist(String artist) =>
            pushPage<void>(context, (_) => LibraryArtistScreen(artist: artist));
        final noteInset = 16 + wideListInset(context);
        final content = CustomScrollView(
          slivers: [
            // This page has no Filters button to show a chosen source.
            SliverToBoxAdapter(
              child: LibrarySourceNote(
                padding: EdgeInsets.fromLTRB(noteInset, 4, noteInset - 8, 0),
              ),
            ),
            ...fadeLoadedState(
              context,
              loading: state.isLoading && entries.isEmpty,
              key: const ValueKey('library-artists-state'),
              delayLoading: true,
              [
                if (state.isLoading && entries.isEmpty)
                  const SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(child: AppLoadingIndicator()),
                  )
                else if (state.hasError && entries.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: _browseLoadFailed(
                      context,
                      title: context.l10n.libraryArtistsLoadFailed,
                      onRetry: () =>
                          ref.invalidate(libraryBrowseProvider(request)),
                    ),
                  )
                else if (entries.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: materialPhoneLayout(context)
                        ? EmptyState(
                            icon: Icons.person_outline,
                            title: context.l10n.libraryArtistsEmptyTitle,
                            message: context.l10n.libraryArtistsEmpty,
                          )
                        : Center(
                            child: Padding(
                              padding: const EdgeInsets.all(32),
                              child: Text(
                                context.l10n.libraryArtistsEmpty,
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.bodyLarge
                                    ?.copyWith(
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                              ),
                            ),
                          ),
                  )
                else
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      wideListInset(context),
                      8,
                      wideListInset(context),
                      0,
                    ),
                    sliver: SliverMainAxisGroup(
                      slivers: [
                        _browseColumns(
                          context,
                          builder: (context, columns) {
                            return _LibrarySectionList(
                              sections: sections,
                              columns: columns,
                              rowBuilder: (_, index, section) {
                                final entry = entries[index];
                                return _BrowseRow(
                                  key: ValueKey('artist_${entry.key}'),
                                  entry: entry,
                                  index: index,
                                  section: section,
                                  columns: columns,
                                  onTap: () => openArtist(entry.artist),
                                );
                              },
                            );
                          },
                        ),
                        if (state.value?.isLoadingMore ?? false)
                          const SliverToBoxAdapter(
                            child: Padding(
                              padding: EdgeInsets.all(16),
                              child: Center(
                                child: AppLoadingIndicator(size: 22),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
            const NavBarSliverSpacer(),
          ],
        );
        return NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            if (notification.depth == 0 &&
                notification.metrics.extentAfter < 800 &&
                (state.value?.hasMore ?? false)) {
              ref.read(libraryBrowseProvider(request).notifier).loadMore();
            }
            return false;
          },
          child: _libraryPageScroller(
            // Artist totals are unknown; the thumb spans the loaded rows.
            labelAt: (fraction) => entries.isEmpty
                ? null
                : _sectionInitial(
                    entries[(fraction * (entries.length - 1)).round()].artist,
                  ),
            child: content,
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
        final entries = state.value ?? const <LibraryBrowseEntry>[];
        final cached = _genreSectionsCache;
        final List<_LibrarySection> sections;
        if (cached != null && identical(cached.$1, entries)) {
          sections = cached.$2;
        } else {
          sections = _initialSections(entries);
          _genreSectionsCache = (entries, sections);
        }
        final content = CustomScrollView(
          slivers: [
            ...fadeLoadedState(
              context,
              loading: state.isLoading && entries.isEmpty,
              key: const ValueKey('library-genres-state'),
              delayLoading: true,
              [
                if (state.isLoading && entries.isEmpty)
                  const SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(child: AppLoadingIndicator()),
                  )
                else if (state.hasError && entries.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: _browseLoadFailed(
                      context,
                      title: context.l10n.libraryGenresLoadFailed,
                      onRetry: () => ref.invalidate(libraryGenresProvider),
                    ),
                  )
                else if (entries.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: materialPhoneLayout(context)
                        ? EmptyState(
                            icon: Icons.sell_outlined,
                            title: context.l10n.libraryGenresEmptyTitle,
                            message: context.l10n.libraryGenresEmpty,
                          )
                        : Center(
                            child: Padding(
                              padding: const EdgeInsets.all(32),
                              child: Text(
                                context.l10n.libraryGenresEmpty,
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.bodyLarge
                                    ?.copyWith(
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                              ),
                            ),
                          ),
                  )
                else
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      wideListInset(context),
                      8,
                      wideListInset(context),
                      0,
                    ),
                    sliver: _browseColumns(
                      context,
                      builder: (context, columns) {
                        return _LibrarySectionList(
                          sections: _sparseSectionsAsOneRun(
                            sections,
                            columns: columns,
                            count: entries.length,
                          ),
                          columns: columns,
                          rowBuilder: (_, index, section) {
                            final entry = entries[index];
                            return _BrowseRow(
                              key: ValueKey('genre_${entry.key}'),
                              entry: entry,
                              artist: false,
                              index: index,
                              section: section,
                              columns: columns,
                              onTap: () => pushPage<void>(
                                context,
                                (_) => LibraryMixScreen.genre(genre: entry),
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
              ],
            ),
            const NavBarSliverSpacer(),
          ],
        );
        return _libraryPageScroller(
          labelAt: (fraction) => entries.isEmpty
              ? null
              : _sectionInitial(
                  entries[(fraction * (entries.length - 1)).round()].name,
                ),
          child: content,
        );
      },
    );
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

/// Rows set side by side, when most letters hold one or two of them, as one
/// run without letters: short letter runs would leave ragged lines.
List<_LibrarySection> _sparseSectionsAsOneRun(
  List<_LibrarySection> sections, {
  required int columns,
  required int count,
}) {
  if (columns == 1 || sections.length < 2) return sections;
  final sparse = sections.where((section) => section.length <= 2).length;
  if (sparse * 2 <= sections.length) return sections;
  return [_LibrarySection('', 0, count)];
}

class _LibrarySectionList extends StatelessWidget {
  const _LibrarySectionList({
    required this.sections,
    required this.rowBuilder,
    this.rowLayout,
    this.leadCount = 0,
    this.leadBuilder,
    this.columns = 1,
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

  /// Rows side by side under each label, read across: a line of this many
  /// rows in place of each row.
  final int columns;

  @override
  Widget build(BuildContext context) {
    final starts = <int>[];
    final headers = <int>[];
    var count = leadCount;
    for (final section in sections) {
      starts.add(count);
      if (section.label.isNotEmpty) headers.add(count++);
      count += (section.length + columns - 1) ~/ columns;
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
        if (columns == 1) {
          return rowBuilder(context, section.start + row, section);
        }
        final first = section.start + row * columns;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 16,
            children: [
              for (var index = first; index < first + columns; index++)
                Expanded(
                  child: index < section.end
                      ? rowBuilder(context, index, section)
                      : const SizedBox.shrink(),
                ),
            ],
          ),
        );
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

/// A row of the Artists or Genres page: the artist's shaped avatar or the
/// genre's square cover, its name and its song count.
class _BrowseRow extends StatelessWidget {
  const _BrowseRow({
    super.key,
    required this.entry,
    required this.index,
    required this.section,
    required this.onTap,
    this.artist = true,
    this.columns = 1,
  });

  final LibraryBrowseEntry entry;
  final int index;
  final _LibrarySection section;
  final VoidCallback onTap;
  final bool artist;

  /// The rows side by side in [section], read across; see
  /// [_LibrarySectionList.columns].
  final int columns;

  int get _at => index - section.start;

  /// Whether the row starts or ends its column's run.
  bool get first => _at < columns;
  bool get last => _at + columns >= section.length;

  /// Whether the row is on its section's last line.
  bool get _lastLine => _at ~/ columns == (section.length - 1) ~/ columns;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final cover = entry.cover;
    final cacheWidth = (52 * MediaQuery.devicePixelRatioOf(context)).ceil();
    Widget ownCover(BuildContext context) => cover == null || cover.isEmpty
        ? ColoredBox(
            color: colors.surfaceContainerHighest,
            child: AppIcon(
              artist ? Icons.person : Icons.category_outlined,
              color: colors.onSurfaceVariant,
            ),
          )
        : PlayerArtwork(
            artUri: cover,
            colorScheme: colors,
            cacheWidth: cacheWidth,
            iconSize: 24,
            songFile: entry.samplePath,
          );
    final artwork = SizedBox.square(
      dimension: 52,
      // An artist's own picture, over one of their covers.
      child: artist
          ? LibraryArtistPicture(
              artist: entry.artist,
              cacheWidth: cacheWidth,
              fallback: ownCover,
            )
          : ownCover(context),
    );
    final row = _touchLibrary(context)
        ? _phoneRow(context, artwork)
        : _filledRow(context, artwork);
    return Consumer(
      builder: (context, ref, child) => DesktopContextMenuRegion(
        touch: true,
        onContextMenu: (position) => showContextMenu(
          context,
          position: position,
          title: entry.name,
          groups: [
            [
              ContextMenuAction(
                icon: Icons.open_in_new,
                label: context.l10n.desktopMenuOpen,
                onSelected: onTap,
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
        child: child!,
      ),
      child: row,
    );
  }

  /// A Material phone's row: a box of its letter's run, laid out as a
  /// Library song row, with the page arrow.
  Widget _phoneRow(BuildContext context, Widget artwork) => TrackCardSegment(
    first: first,
    last: last,
    child: TrackCard(
      dense: true,
      leading: artist
          ? AppShapeClip(kind: AppShapes.artist, child: artwork)
          : ClipRRect(
              borderRadius: BorderRadius.circular(materialRowCoverRadius),
              child: artwork,
            ),
      title: entry.name,
      subtitle: Text(
        context.l10n.tracksCount(entry.trackCount),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: const RowChevron(),
      onTap: onTap,
    ),
  );

  Widget _filledRow(BuildContext context, Widget artwork) {
    final colors = Theme.of(context).colorScheme;
    // A line of rows side by side keeps the line's margin, so it stays even.
    final side = columns == 1 ? 16.0 : 0.0;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        side,
        first ? 0 : 1,
        side,
        _lastLine ? 4 : 1,
      ),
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
