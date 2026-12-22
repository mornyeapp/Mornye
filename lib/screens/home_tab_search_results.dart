// ignore_for_file: invalid_use_of_protected_member
part of 'home_tab.dart';

extension _HomeTabSearchResultsUI on _HomeTabState {
  Future<void> _saveSearchResultCover(Track item) async {
    final coverUrl = item.coverUrl?.trim() ?? '';
    if (coverUrl.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.l10n.trackCoverNoSource)));
      return;
    }
    if (!_activeCoverDownloads.add(coverUrl)) return;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(context.l10n.updateDownloading)));

    final baseName = item.isCollection || item.artistName.trim().isEmpty
        ? item.name
        : '${item.artistName} - ${item.name}';
    try {
      final saved = await CoverDownloadService.saveRemoteCover(
        coverUrl: coverUrl,
        baseName: baseName,
        settings: ref.read(settingsProvider),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(context.l10n.trackCoverSaved(saved.fileName))),
        );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              context.l10n.trackSaveFailed(context.friendlyError(error)),
            ),
          ),
        );
    } finally {
      _activeCoverDownloads.remove(coverUrl);
    }
  }

  Widget _buildErrorWidget(String error, ColorScheme colorScheme) {
    final l10n = context.l10n;
    final isRateLimit = isRateLimitMessage(error);
    final isUrlNotRecognized = error == 'url_not_recognized';
    // Re-runs the current query. Skipped for an unrecognized URL, where the
    // outcome is deterministic and retrying would just fail again.
    final retry = _urlController.text.trim().isEmpty
        ? null
        : () => _performSearch(_urlController.text.trim());

    // A computer says it in a short gray line, with Retry as a capsule.
    if (searchMornyeDesktop(context)) {
      final (title, message) = isRateLimit
          ? (l10n.errorRateLimited, l10n.errorRateLimitedMessage)
          : isUrlNotRecognized
          ? (l10n.errorUrlNotRecognized, l10n.errorUrlNotRecognizedMessage)
          : (
              looksLikeUrlOrSpotifyUri(_urlController.text.trim())
                  ? l10n.errorUrlFetchFailed
                  : l10n.searchFailed,
              null,
            );
      return Center(
        child: _SearchDesktopNotice(
          key: const ValueKey('search-desktop-error'),
          title: title,
          message: message,
          actionLabel: isUrlNotRecognized || retry == null
              ? null
              : l10n.dialogRetry,
          onAction: retry,
        ),
      );
    }

    if (isRateLimit) {
      return ErrorCard(error: error, colorScheme: colorScheme, onRetry: retry);
    }

    if (isUrlNotRecognized && materialPhoneLayout(context)) {
      return ErrorCard(
        icon: Icons.link_off,
        title: l10n.errorUrlNotRecognized,
        error: l10n.errorUrlNotRecognizedMessage,
        colorScheme: colorScheme,
      );
    }
    if (isUrlNotRecognized) {
      return AppContentCard(
        elevation: 0,
        mornyeSurface: false,
        // Matches ErrorCard: a solid container with its paired on-color.
        color: colorScheme.errorContainer,
        shape: RoundedRectangleBorder(
          borderRadius: context.tokens.borderRadiusCard,
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(Icons.link_off, color: colorScheme.onErrorContainer),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.errorUrlNotRecognized,
                      style: TextStyle(
                        color: colorScheme.onErrorContainer,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      l10n.errorUrlNotRecognizedMessage,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colorScheme.onErrorContainer,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ErrorCard(
      error: looksLikeUrlOrSpotifyUri(_urlController.text.trim())
          ? l10n.errorUrlFetchFailed
          : l10n.searchFailed,
      colorScheme: colorScheme,
      onRetry: retry,
    );
  }

  Widget _buildEmptySearchResultWidget(ColorScheme colorScheme) {
    final settings = ref.read(settingsProvider);
    final extensions = ref.read(extensionProvider).extensions;
    // Nothing could have searched: the cause is a missing extension, not
    // the keyword.
    final canSearch =
        HomeSearchProviderPolicy.hasProvider(
          settings.searchProvider,
          extensions,
        ) ||
        (settings.useExtensionProviders &&
            extensions.any((e) => e.enabled && e.hasMetadataProvider));
    if (!canSearch) return _buildNoSearchProviderMessage(colorScheme);
    final filter = HomeSearchProviderPolicy.canonicalFilterId(
      HomeSearchProviderPolicy.displayFilterSelection(
        ref.read(trackProvider).selectedSearchFilter,
        settings.defaultSearchTab,
        settings.searchProvider,
        extensions,
      ),
    );
    final emptyTitle = filter == 'track'
        ? context.l10n.errorNoTracksFound
        : context.l10n.searchNoResults;
    if (searchMornyeDesktop(context)) {
      return _SearchDesktopNotice(
        key: const ValueKey('search-desktop-empty'),
        title: emptyTitle,
        message: context.l10n.searchEmptyResultSubtitle,
      );
    }
    if (materialPhoneLayout(context)) {
      return EmptyState(
        icon: Icons.manage_search,
        title: emptyTitle,
        message: context.l10n.searchEmptyResultSubtitle,
      );
    }
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 340),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppShapeBadge(
            kind: AppShapes.badge,
            size: 86,
            color: colorScheme.surfaceContainerHighest,
            child: Icon(
              Icons.manage_search,
              size: 46,
              color: colorScheme.primary,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            emptyTitle,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: colorScheme.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            context.l10n.searchEmptyResultSubtitle,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
            ),
          ),
        ],
      ),
    );
  }

  IconData _sortOptionIcon(HomeSearchSortOption option) => switch (option) {
    HomeSearchSortOption.defaultOrder => Icons.sort,
    HomeSearchSortOption.titleAsc ||
    HomeSearchSortOption.titleDesc => Icons.sort_by_alpha,
    HomeSearchSortOption.artistAsc ||
    HomeSearchSortOption.artistDesc => Icons.person_outline,
    HomeSearchSortOption.durationAsc ||
    HomeSearchSortOption.durationDesc => Icons.timer_outlined,
    HomeSearchSortOption.dateAsc ||
    HomeSearchSortOption.dateDesc => Icons.event_outlined,
  };

  String _sortOptionLabel(HomeSearchSortOption option) {
    switch (option) {
      case HomeSearchSortOption.defaultOrder:
        return context.l10n.searchSortDefault;
      case HomeSearchSortOption.titleAsc:
        return context.l10n.searchSortTitleAZ;
      case HomeSearchSortOption.titleDesc:
        return context.l10n.searchSortTitleZA;
      case HomeSearchSortOption.artistAsc:
        return context.l10n.searchSortArtistAZ;
      case HomeSearchSortOption.artistDesc:
        return context.l10n.searchSortArtistZA;
      case HomeSearchSortOption.durationAsc:
        return context.l10n.searchSortDurationShort;
      case HomeSearchSortOption.durationDesc:
        return context.l10n.searchSortDurationLong;
      case HomeSearchSortOption.dateAsc:
        return context.l10n.searchSortDateOldest;
      case HomeSearchSortOption.dateDesc:
        return context.l10n.searchSortDateNewest;
    }
  }

  void _showSortOptions(ColorScheme colorScheme) {
    if (materialRefreshedLayout(context)) {
      // The shared choice sheet checks the pick before it closes.
      showAppChoiceSheet<HomeSearchSortOption>(
        context: context,
        title: context.l10n.searchSortTitle,
        selected: _searchSortOption,
        choices: [
          for (final option in HomeSearchSortOption.values)
            AppChoice(
              option,
              _sortOptionIcon(option),
              _sortOptionLabel(option),
            ),
        ],
        onSelected: (option) {
          if (mounted && _searchSortOption != option) {
            setState(() => _searchSortOption = option);
          }
        },
      );
      return;
    }
    showAppBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      title: context.l10n.searchSortTitle,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: SettingsGroup(
          children: [
            for (final option in HomeSearchSortOption.values)
              SettingsItem(
                title: _sortOptionLabel(option),
                selected: _searchSortOption == option,
                showDivider: option != HomeSearchSortOption.values.last,
                onTap: () {
                  Navigator.pop(ctx);
                  if (_searchSortOption != option) {
                    setState(() => _searchSortOption = option);
                  }
                },
              ),
          ],
        ),
      ),
    );
  }

  ({List<Track> tracks, List<int> indexes}) _sortTrackResults(
    List<Track> tracks,
    List<int> indexes,
  ) {
    if (tracks.isEmpty ||
        _searchSortOption == HomeSearchSortOption.defaultOrder) {
      return (tracks: tracks, indexes: indexes);
    }
    if (identical(tracks, _sortedTracksSource) &&
        identical(indexes, _sortedTrackIndexesSource) &&
        _sortedTracksMode == _searchSortOption &&
        _sortedTracksCache != null &&
        _sortedTrackIndexesCache != null) {
      return (tracks: _sortedTracksCache!, indexes: _sortedTrackIndexesCache!);
    }
    final paired = List.generate(
      tracks.length,
      (i) => (tracks[i], indexes[i]),
      growable: false,
    );
    final sortedPairs = sortHomeSearchItems<(Track, int)>(
      items: paired,
      option: _searchSortOption,
      nameOf: (p) => p.$1.name,
      artistOf: (p) => p.$1.artistName,
      durationOf: (p) => p.$1.duration,
      dateOf: (p) => p.$1.releaseDate,
      albumOf: (p) => p.$1.albumName,
      discOf: (p) => p.$1.discNumber,
      trackOf: (p) => p.$1.trackNumber,
    );
    final sortedTracks = sortedPairs.map((p) => p.$1).toList(growable: false);
    final sortedIndexes = sortedPairs.map((p) => p.$2).toList(growable: false);
    _sortedTracksSource = tracks;
    _sortedTrackIndexesSource = indexes;
    _sortedTracksMode = _searchSortOption;
    _sortedTracksCache = sortedTracks;
    _sortedTrackIndexesCache = sortedIndexes;
    return (tracks: sortedTracks, indexes: sortedIndexes);
  }

  List<Widget> _buildSearchResults({
    required List<Track> tracks,
    required bool isLoading,
    required String? error,
    required ColorScheme colorScheme,
    required bool hasResults,
    required bool showEmptySearchResult,
    required String? searchExtensionId,
    required bool showLocalLibraryIndicator,
    required Map<String, (double, double)> thumbnailSizesByExtensionId,
    bool toolsBesideFilters = false,
  }) {
    final hasActualData = tracks.isNotEmpty;
    // Material fades new results in over the skeleton's place, as the cover
    // layout and collection pages do; a search that refines keeps them.
    final reveal = _plainSearchRows(context);
    Widget revealed({required bool loading, required Widget sliver}) =>
        LoadedSliverFadeIn(
          key: const ValueKey('phone-search-results'),
          loading: loading,
          sliver: sliver,
        );

    if (!hasActualData && isLoading) {
      const skeleton = SliverToBoxAdapter(child: HomeSearchSkeleton());
      return [reveal ? revealed(loading: true, sliver: skeleton) : skeleton];
    }
    if (!hasResults) {
      return [const SliverToBoxAdapter(child: SizedBox.shrink())];
    }

    final buckets = _getSearchResultBuckets(tracks);
    final realTracks = buckets.realTracks;
    final realTrackIndexes = buckets.realTrackIndexes;
    final albumItems = buckets.albumItems;
    final playlistItems = buckets.playlistItems;
    final artistItems = buckets.artistItems;

    final sortedTrackResults = _sortTrackResults(realTracks, realTrackIndexes);
    final sortedTracks = sortedTrackResults.tracks;
    final sortedTrackIndexes = sortedTrackResults.indexes;

    final slivers = _searchStatusSlivers(
      error: error,
      isLoading: isLoading,
      showEmptyResult: showEmptySearchResult && !hasActualData,
      colorScheme: colorScheme,
    );

    // A computer sets collections as flat rows under 15 pt headings and the
    // songs as the song table.
    if (searchMornyeDesktop(context)) {
      for (final (items, kind, title, open) in [
        (
          artistItems,
          'artist',
          context.l10n.searchArtists,
          _navigateToExtensionArtist,
        ),
        (
          albumItems,
          'album',
          context.l10n.searchAlbums,
          _navigateToExtensionAlbum,
        ),
        (
          playlistItems,
          'playlist',
          context.l10n.searchPlaylists,
          _navigateToExtensionPlaylist,
        ),
      ]) {
        if (items.isEmpty) continue;
        final sorted = _sortCollectionResults(items);
        slivers
          ..add(SliverToBoxAdapter(child: _SearchDesktopHeading(title: title)))
          ..add(
            _buildSearchDesktopRows(
              sorted.length,
              (context, index) => _searchDesktopCollectionRow(
                sorted[index],
                key: ValueKey('$kind-${sorted[index].id}'),
                onOpen: () => open(sorted[index]),
              ),
            ),
          );
      }
      if (sortedTracks.isNotEmpty) {
        slivers
          ..add(
            SliverToBoxAdapter(
              child: _SearchDesktopHeading(title: context.l10n.searchSongs),
            ),
          )
          ..add(
            Consumer(
              builder: (context, ref, _) => _buildSearchDesktopSongTable(
                resultsRef: ref,
                tracks: sortedTracks,
                indexes: sortedTrackIndexes,
                showLocalLibraryIndicator: showLocalLibraryIndicator,
              ),
            ),
          );
      }
      slivers.add(const SliverToBoxAdapter(child: SizedBox(height: 16)));
      return slivers;
    }

    // Phone results sort from the first section.
    bool sortButtonShown = toolsBesideFilters;
    // A wide pane sets the collections beside the songs, or one kind of
    // result across its whole width: songs with columns, the rest as tiles.
    final wide = toolsBesideFilters && _plainSearchRows(context);
    final collectionKinds = [
      artistItems,
      albumItems,
      playlistItems,
    ].where((items) => items.isNotEmpty).length;
    final kinds = collectionKinds + (sortedTracks.isNotEmpty ? 1 : 0);
    final split = wide && kinds > 1;
    final alone = wide && kinds == 1;
    final sections = <List<Widget>>[];
    // Each column's first heading sits close under the filters.
    bool leadsColumn() =>
        sections.isEmpty ||
        (split && sortedTracks.isEmpty && sections.length == 1);

    for (final (items, kind, title, open) in [
      (
        _sortCollectionResults(artistItems),
        'artist',
        context.l10n.searchArtists,
        _navigateToExtensionArtist,
      ),
      (
        _sortCollectionResults(albumItems),
        'album',
        context.l10n.searchAlbums,
        _navigateToExtensionAlbum,
      ),
      (
        _sortCollectionResults(playlistItems),
        'playlist',
        context.l10n.searchPlaylists,
        _navigateToExtensionPlaylist,
      ),
    ]) {
      if (items.isEmpty) continue;
      sections.add(
        _buildVirtualizedResultSection(
          title: title,
          itemCount: items.length,
          colorScheme: colorScheme,
          showSortButton: !sortButtonShown,
          first: leadsColumn(),
          inColumn: split,
          tiles: alone,
          itemBuilder: (index, showDivider) => _CollectionItemWidget(
            key: ValueKey('$kind-${items[index].id}'),
            item: items[index],
            showDivider: showDivider,
            onTap: () => open(items[index]),
            onSaveCover: () => _saveSearchResultCover(items[index]),
          ),
        ),
      );
      sortButtonShown = true;
    }

    if (sortedTracks.isNotEmpty) {
      sections.add(
        _buildSearchSongRows(
          tracks: sortedTracks,
          indexes: sortedTrackIndexes,
          colorScheme: colorScheme,
          showSortButton: !sortButtonShown,
          first: sections.isEmpty || split,
          inColumn: split,
          columns: alone,
          searchExtensionId: searchExtensionId,
          showLocalLibraryIndicator: showLocalLibraryIndicator,
          thumbnailSizesByExtensionId: thumbnailSizesByExtensionId,
        ),
      );
    }

    if (split) {
      // The songs beside the collections, or the first kind beside the
      // rest; each section keeps its own order.
      final songs = sortedTracks.isNotEmpty;
      final start = songs
          ? sections.sublist(0, sections.length - 1)
          : [sections.first];
      final end = songs ? [sections.last] : sections.sublist(1);
      slivers.add(
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: homeContentInset(context)),
          sliver: SliverCrossAxisGroup(
            slivers: [
              SliverMainAxisGroup(slivers: [for (final s in start) ...s]),
              SliverMainAxisGroup(slivers: [for (final s in end) ...s]),
            ],
          ),
        ),
      );
    } else {
      for (final section in sections) {
        slivers.addAll(section);
      }
    }

    slivers.add(const SliverToBoxAdapter(child: SizedBox(height: 16)));
    if (!reveal) return slivers;
    return [
      revealed(loading: false, sliver: SliverMainAxisGroup(slivers: slivers)),
    ];
  }

  /// The error, the progress bar of a refresh, and the empty result, above
  /// the result sections.
  List<Widget> _searchStatusSlivers({
    required String? error,
    required bool isLoading,
    required bool showEmptyResult,
    required ColorScheme colorScheme,
  }) {
    return <Widget>[
      if (error != null)
        SliverToBoxAdapter(
          child: Padding(
            padding: searchMornyeDesktop(context)
                ? const EdgeInsets.only(top: 72, bottom: 24)
                : const EdgeInsets.symmetric(horizontal: 16),
            child: _buildErrorWidget(error, colorScheme),
          ),
        ),
      if (isLoading)
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: AppProgressIndicator.linear(),
          ),
        ),
      if (showEmptyResult)
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 96),
              child: _buildEmptySearchResultWidget(colorScheme),
            ),
          ),
        ),
    ];
  }

  /// The Songs section as phone rows, limited to the first [itemCount] of
  /// [tracks] when given.
  List<Widget> _buildSearchSongRows({
    required List<Track> tracks,
    required List<int> indexes,
    required ColorScheme colorScheme,
    required bool showSortButton,
    required String? searchExtensionId,
    required bool showLocalLibraryIndicator,
    required Map<String, (double, double)> thumbnailSizesByExtensionId,
    int? itemCount,
    bool first = false,
    bool inColumn = false,
    bool columns = false,
  }) {
    final history = _historySnapshot.historyFor(tracks);
    return _buildVirtualizedResultSection(
      title: context.l10n.searchSongs,
      itemCount: itemCount ?? tracks.length,
      colorScheme: colorScheme,
      showSortButton: showSortButton,
      first: first,
      inColumn: inColumn,
      itemBuilder: (index, showDivider) => _TrackItemWithStatus(
        key: ValueKey(tracks[index].id),
        track: tracks[index],
        showDivider: showDivider,
        columns: columns,
        onDownload: ({bool forceQualityPicker = false}) => _downloadTrack(
          indexes[index],
          forceQualityPicker: forceQualityPicker,
        ),
        searchExtensionId: searchExtensionId,
        showLocalLibraryIndicator: showLocalLibraryIndicator,
        thumbnailSizesByExtensionId: thumbnailSizesByExtensionId,
        history: history(index),
        onSaveCover: () => _saveSearchResultCover(tracks[index]),
      ),
    );
  }

  List<Widget> _buildVirtualizedResultSection({
    required String title,
    required int itemCount,
    required ColorScheme colorScheme,
    required Widget Function(int index, bool showDivider) itemBuilder,
    bool showSortButton = false,
    bool first = false,
    bool inColumn = false,
    bool tiles = false,
  }) {
    // Material result groups are grouped rows, on the settings group tier.
    final sectionColor = colorScheme.surfaceContainer;
    final mornye = context.isMornye;
    final plain = _plainSearchRows(context);
    // A column's sides are inset once, around both columns.
    final inset = inColumn ? 0.0 : homeContentInset(context);
    final header = _buildResultSectionHeader(
      title: title,
      colorScheme: colorScheme,
      showSortButton: showSortButton,
      first: first,
      inset: inset,
    );

    if (plain && tiles) {
      final scaler = MediaQuery.textScalerOf(context);
      // A boxed row's padding around its cover, or its two lines of text.
      final extent = math.max(68.0, scaler.scale(40) + 16);
      return [
        header,
        SliverPadding(
          padding: EdgeInsets.fromLTRB(16 + inset, 4, 16 + inset, 0),
          sliver: SliverGrid(
            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 400,
              mainAxisExtent: extent,
              crossAxisSpacing: context.tokens.gapSm,
              mainAxisSpacing: context.tokens.gapSm,
            ),
            delegate: SliverChildBuilderDelegate(
              (context, index) => StaggeredListItem(
                index: index,
                child: Material(
                  color: settingsGroupColor(context),
                  clipBehavior: Clip.antiAlias,
                  shape: RoundedRectangleBorder(
                    borderRadius: connectedRowRadius(
                      context,
                      first: true,
                      last: true,
                    ),
                  ),
                  child: itemBuilder(index, false),
                ),
              ),
              childCount: itemCount,
            ),
          ),
        ),
      ];
    }

    return [
      header,
      SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: inset),
        sliver: SliverList(
          delegate: SliverChildBuilderDelegate((context, index) {
            final isFirst = index == 0;
            final isLast = index == itemCount - 1;
            // Material phones box each row in the section's connected run.
            if (plain) {
              return StaggeredListItem(
                index: index,
                child: ConnectedGroupRow(
                  index: index,
                  count: itemCount,
                  pressable: true,
                  child: itemBuilder(index, false),
                ),
              );
            }
            if (mornye) {
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Material(
                  color: colorScheme.surfaceContainer,
                  borderRadius: BorderRadius.vertical(
                    top: isFirst
                        ? Radius.circular(context.tokens.radiusCard)
                        : Radius.zero,
                    bottom: isLast
                        ? Radius.circular(context.tokens.radiusCard)
                        : Radius.zero,
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: itemBuilder(index, !isLast),
                ),
              );
            }
            // Connected list: each result is its own surface, separated by a
            // 2dp gap with tight inner corners instead of row dividers.
            const inner = Radius.circular(4);
            return StaggeredListItem(
              index: index,
              child: Container(
                margin: EdgeInsets.fromLTRB(16, 0, 16, isLast ? 0 : 2),
                decoration: BoxDecoration(
                  color: sectionColor,
                  borderRadius: BorderRadius.vertical(
                    top: isFirst ? const Radius.circular(20) : inner,
                    bottom: isLast ? const Radius.circular(20) : inner,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: Material(
                  color: Colors.transparent,
                  child: itemBuilder(index, false),
                ),
              ),
            );
          }, childCount: itemCount),
        ),
      ),
    ];
  }

  /// Sort, then the [viewToggle] when given. Material groups them as Library
  /// pages do; Mornye keeps a text Sort and an icon button.
  List<Widget> _buildSearchResultTools(
    ColorScheme colorScheme, {
    required bool showSortButton,
    ToolButton? viewToggle,
  }) {
    final mornye = context.isMornye;
    final sorted = _searchSortOption != HomeSearchSortOption.defaultOrder;
    final sortLabel = sorted
        ? _sortOptionLabel(_searchSortOption)
        : context.l10n.libraryFilterSort;
    // A computer sets Sort as small gray text that opens a compact menu, and
    // the view switch as a gray glyph, neither with a tooltip.
    if (searchMornyeDesktop(context)) {
      return [
        if (showSortButton)
          Builder(
            builder: (anchorContext) => _SearchDesktopTextAction(
              label: sortLabel,
              color: sorted
                  ? colorScheme.primary
                  : colorScheme.onSurfaceVariant,
              onPressed: () => _showSearchSortMenu(anchorContext),
            ),
          ),
        if (viewToggle != null) ...[
          const SizedBox(width: 6),
          _HomeDesktopGlyphButton(
            icon: viewToggle.tooltip == context.l10n.appearanceHistoryViewList
                ? Icons.view_list
                : Icons.grid_view,
            label: viewToggle.tooltip ?? '',
            onPressed: () => viewToggle.onPressed(context),
          ),
        ],
      ];
    }
    return [
      if (!mornye && (showSortButton || viewToggle != null))
        ToolButtonGroup(
          tools: [
            if (showSortButton)
              ToolButton(
                icon: const AppIcon(Icons.sort),
                label: sortLabel,
                onPressed: (_) => _showSortOptions(colorScheme),
              ),
            ?viewToggle,
          ],
        ),
      // Keeps ExpressiveButton's 48dp minimum touch target.
      if (mornye && showSortButton)
        ExpressiveButton(
          text: true,
          onPressed: () => _showSortOptions(colorScheme),
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 8),
          ),
          child: Text(
            sortLabel,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: sorted
                  ? colorScheme.primary
                  : colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      if (mornye && viewToggle != null)
        AppIconButton(
          tooltip: viewToggle.tooltip,
          icon: IconTheme(
            data: IconThemeData(size: 20, color: colorScheme.onSurfaceVariant),
            child: viewToggle.icon,
          ),
          onPressed: () => viewToggle.onPressed(context),
        ),
    ];
  }

  /// A result section's title, with Sort on the first section of phone
  /// results and, on wide screens, the [onShowAll] that switches to the
  /// section's own filter.
  Widget _buildResultSectionHeader({
    required String title,
    required ColorScheme colorScheme,
    required bool showSortButton,
    VoidCallback? onShowAll,
    bool first = false,
    double? inset,
  }) {
    final mornye = context.isMornye;
    if (searchMornyeDesktop(context)) {
      return SliverToBoxAdapter(
        child: _SearchDesktopHeading(
          title: title,
          onShowAll: onShowAll,
          semanticsLabel: context.l10n.searchShowAllCategory(title),
          trailing: showSortButton
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: _buildSearchResultTools(
                    colorScheme,
                    showSortButton: true,
                  ),
                )
              : null,
        ),
      );
    }
    // The title and chevron both open the section's complete results.
    if (mornye && onShowAll != null) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(
            20,
            22,
            12,
            12,
          ).add(EdgeInsets.symmetric(horizontal: homeContentInset(context))),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Semantics(
              button: true,
              label: context.l10n.searchShowAllCategory(title),
              onTap: onShowAll,
              excludeSemantics: true,
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: onShowAll,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 6,
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: colorScheme.onSurface,
                              ),
                        ),
                      ),
                      AppIcon.adaptive(
                        Icons.chevron_right,
                        size: 14,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    // Material: the section heading style, with Sort as quiet text on a
    // phone's first section, or the cover layout's Show all. The run below
    // starts 4 of the 12 dp down.
    if (_plainSearchRows(context)) {
      final sorted = _searchSortOption != HomeSearchSortOption.defaultOrder;
      final side = inset ?? homeContentInset(context);
      return SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            16 + _plainHeadingInset + side,
            showSortButton || first ? 8 : _plainSectionGap,
            4 + side,
            _plainHeadingGap - 4,
          ),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(title, style: _plainHeadingStyle(context)),
                ),
              ),
              if (showSortButton)
                ExpressiveButton(
                  text: true,
                  onPressed: () => _showSortOptions(colorScheme),
                  icon: const Icon(Icons.sort, size: 18),
                  style: TextButton.styleFrom(
                    foregroundColor: sorted
                        ? colorScheme.primary
                        : colorScheme.onSurfaceVariant,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                  ),
                  child: Text(
                    sorted
                        ? _sortOptionLabel(_searchSortOption)
                        : context.l10n.libraryFilterSort,
                  ),
                ),
              if (onShowAll != null) _buildShowAllButton(title, onShowAll),
            ],
          ),
        ),
      );
    }
    return SliverToBoxAdapter(
      child: Padding(
        // Aligned with the clamped result list below on wide screens.
        padding:
            (mornye
                    ? const EdgeInsetsDirectional.fromSTEB(20, 16, 12, 10)
                    : const EdgeInsetsDirectional.fromSTEB(16, 8, 8, 8))
                .add(
                  EdgeInsets.symmetric(horizontal: homeContentInset(context)),
                ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: mornye
                    ? Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: colorScheme.onSurface,
                      )
                    : Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
              ),
            ),
            if (onShowAll != null) _buildShowAllButton(title, onShowAll),
            ..._buildSearchResultTools(
              colorScheme,
              showSortButton: showSortButton,
            ),
          ],
        ),
      ),
    );
  }

  /// Switches wide results between the phone rows and the cover layout, as
  /// the Library's view button does. [grid] is the layout on screen.
  ToolButton _buildSearchViewToggle({required bool grid}) {
    return ToolButton(
      tooltip: grid
          ? context.l10n.appearanceHistoryViewList
          : context.l10n.appearanceHistoryViewGrid,
      icon: AppIcon(grid ? Icons.view_list : Icons.grid_view),
      onPressed: (_) => ref
          .read(settingsProvider.notifier)
          .setSearchViewMode(grid ? 'list' : 'grid'),
    );
  }

  /// Show all, read out with the section it belongs to.
  Widget _buildShowAllButton(String title, VoidCallback onPressed) {
    return ExpressiveButton(
      text: true,
      onPressed: onPressed,
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 8),
      ),
      child: Text(
        context.l10n.searchShowAll,
        semanticsLabel: context.l10n.searchShowAllCategory(title),
      ),
    );
  }

  String? _extensionSourceOrWarn(Track item) {
    final extensionId = item.source;
    if (extensionId == null || extensionId.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.l10n.errorMissingExtensionSource(item.name)),
        ),
      );
      return null;
    }

    ref.read(settingsProvider.notifier).setHasSearchedBefore();
    return extensionId;
  }

  void _navigateToExtensionAlbum(Track albumItem) async {
    final extensionId = _extensionSourceOrWarn(albumItem);
    if (extensionId == null) return;

    ref
        .read(recentAccessProvider.notifier)
        .recordAlbumAccess(
          id: albumItem.id,
          name: albumItem.name,
          artistName: albumItem.artistName,
          imageUrl: albumItem.coverUrl,
          providerId: extensionId,
        );

    pushCardPage<void>(
      context,
      (context) => ExtensionAlbumScreen(
        extensionId: extensionId,
        albumId: albumItem.id,
        albumName: albumItem.name,
        coverUrl: albumItem.coverUrl,
        initialAlbumType: albumItem.albumType,
        initialTotalTracks: albumItem.totalTracks,
      ),
    );
  }

  void _navigateToExtensionPlaylist(Track playlistItem) async {
    final extensionId = _extensionSourceOrWarn(playlistItem);
    if (extensionId == null) return;

    ref
        .read(recentAccessProvider.notifier)
        .recordPlaylistAccess(
          id: playlistItem.id,
          name: playlistItem.name,
          ownerName: playlistItem.artistName,
          imageUrl: playlistItem.coverUrl,
          providerId: extensionId,
        );

    pushCardPage<void>(
      context,
      (context) => ExtensionPlaylistScreen(
        extensionId: extensionId,
        playlistId: playlistItem.id,
        playlistName: playlistItem.name,
        coverUrl: playlistItem.coverUrl,
      ),
    );
  }

  void _navigateToExtensionArtist(Track artistItem) {
    final extensionId = _extensionSourceOrWarn(artistItem);
    if (extensionId == null) return;

    ref
        .read(recentAccessProvider.notifier)
        .recordArtistAccess(
          id: artistItem.id,
          name: artistItem.name,
          imageUrl: artistItem.coverUrl,
          providerId: extensionId,
        );

    pushPage<void>(
      context,
      (context) => ExtensionArtistScreen(
        extensionId: extensionId,
        artistId: artistItem.id,
        artistName: artistItem.name,
        coverUrl: artistItem.coverUrl,
      ),
    );
  }

  String _getSearchHint() {
    final settings = ref.read(settingsProvider);
    final extState = ref.read(extensionProvider);
    final searchProvider = HomeSearchProviderPolicy.resolveProvider(
      settings.searchProvider,
      extState.extensions,
    );

    if (!extState.isInitialized) {
      return context.l10n.homeSearchHintDefault;
    }

    if (searchProvider != null && searchProvider.isNotEmpty) {
      final ext = extState.extensions
          .where((e) => e.id == searchProvider)
          .firstOrNull;
      if (ext != null && ext.enabled) {
        if (ext.searchBehavior?.placeholder != null) {
          return ext.searchBehavior!.placeholder!;
        }
        return context.l10n.homeSearchHintProvider(ext.displayName);
      }
    }
    return context.l10n.homeSearchHintDefault;
  }

  /// The common categories in the app's language, whatever language the
  /// extension names them in; any other name as the extension gives it.
  String _searchFilterLabel(SearchFilter filter) {
    final name = filter.label ?? filter.id;
    final l10n = context.l10n;
    return switch (canonicalExtensionSearchFilterId(name)) {
      'track' when name.toLowerCase().startsWith('track') => l10n.searchTracks,
      'track' => l10n.searchSongs,
      'artist' => l10n.searchArtists,
      'album' => l10n.searchAlbums,
      'playlist' => l10n.searchPlaylists,
      _ => name,
    };
  }

  /// The filter chips, with [tools] at the end of the row. Without

  /// [filters] only the tools show.
  Widget _buildSearchFilterBar(
    List<SearchFilter> filters,
    String? selectedFilter,
    ColorScheme colorScheme, {
    Widget? tools,
  }) {
    // Material phones set the filters as label-only pills.
    final plain = _plainSearchRows(context);
    Widget filterChip(String id, String label, {IconData? icon}) {
      void select() => _selectSearchFilter(id);

      return context.isMornye
          ? MornyeFilterChip(
              label: label,
              selected: selectedFilter == id,
              icon: icon == null ? null : mornyeIconFor(icon),
              onTap: select,
            )
          : AppChoiceChip(
              label: Text(label),
              selected: selectedFilter == id,
              onSelected: (_) => select(),
              singleChoice: true,
              icon: icon == null || plain ? null : Icon(icon, size: 18),
            );
    }

    final chips = [
      if (filters.isNotEmpty) filterChip('all', context.l10n.historyFilterAll),
      for (final filter in filters)
        filterChip(
          filter.id,
          _searchFilterLabel(filter),
          icon: filter.icon == null ? null : _getFilterIcon(filter.icon!),
        ),
    ];
    // The chips never overlap, so their glass shares one backdrop read.
    final chipRow = GlassBackdropGroup(
      // A mouse cannot swipe a clipped row, so desktop windows wrap every
      // filter onto view.
      child: isDesktopPlatform
          ? Wrap(spacing: 8, runSpacing: 8, children: chips)
          : SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(spacing: 8, children: chips),
            ),
    );
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal:
            (context.isMornye && !isDesktopPlatform ? mornyePageMargin() : 16) +
            homeContentInset(context),
      ),
      child: tools == null
          ? chipRow
          : Row(
              spacing: 8,
              children: [
                Expanded(child: chipRow),
                tools,
              ],
            ),
    );
  }

  /// Compact desktop navigation with a back action and the provider's full
  /// filter list. Section headings alone cannot expose filters with no results.
  Widget _buildSearchBackBar(
    ColorScheme colorScheme, {
    required bool showBack,
    required List<SearchFilter> filters,
    required String? selectedFilter,
    Widget? tools,
  }) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: searchCoverEdge(context)),
      child: Row(
        children: [
          if (showBack)
            CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(0, 28),
              onPressed: () => _selectSearchFilter('all'),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 4,
                children: [
                  Icon(
                    CupertinoIcons.back,
                    size: 14,
                    color: colorScheme.primary,
                  ),
                  Text(
                    context.l10n.historyFilterAll,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: colorScheme.primary,
                    ),
                  ),
                ],
              ),
            ),
          const Spacer(),
          if (filters.isNotEmpty)
            Builder(
              // A gray glyph without a tooltip, as the desktop toolbars set.
              builder: (buttonContext) => _HomeDesktopGlyphButton(
                label: context.l10n.libraryFilterTitle,
                icon: CupertinoIcons.line_horizontal_3_decrease,
                onPressed: () async {
                  final selected = await showMornyeContextMenu<String>(
                    context: buttonContext,
                    builder: (menuContext) => MornyeContextMenu(
                      dense: true,
                      groups: [
                        [
                          MornyeMenuAction(
                            icon: null,
                            label: context.l10n.historyFilterAll,
                            selected: selectedFilter == 'all',
                            onPressed: () => Navigator.pop(menuContext, 'all'),
                          ),
                          for (final filter in filters.where(
                            (filter) =>
                                canonicalExtensionSearchFilterId(filter.id) !=
                                'all',
                          ))
                            MornyeMenuAction(
                              icon: filter.icon == null
                                  ? null
                                  : mornyeIconFor(_getFilterIcon(filter.icon!)),
                              label: _searchFilterLabel(filter),
                              selected: selectedFilter == filter.id,
                              onPressed: () =>
                                  Navigator.pop(menuContext, filter.id),
                            ),
                        ],
                      ],
                    ),
                  );
                  if (selected != null && mounted) {
                    _selectSearchFilter(selected);
                  }
                },
              ),
            ),
          if (tools != null) ...[const SizedBox(width: 6), tools],
        ],
      ),
    );
  }

  IconData _getFilterIcon(String iconName) {
    switch (iconName.toLowerCase()) {
      case 'music':
      case 'track':
      case 'song':
        return Icons.music_note;
      case 'album':
        return Icons.album;
      case 'artist':
        return Icons.person;
      case 'playlist':
        return Icons.playlist_play;
      case 'video':
        return Icons.video_library;
      case 'podcast':
        return Icons.podcasts;
      default:
        return Icons.search;
    }
  }

  void _selectSearchFilter(String id) {
    ref.read(trackProvider.notifier).setSearchFilter(id);
    _triggerSearchWithFilter(id);
  }

  void _triggerSearchWithFilter(String? filter) {
    final text = _urlController.text.trim();
    // As short as Enter accepts, so a filter applies to every result shown.
    if (text.length < _HomeTabState._minSubmitSearchChars) return;
    if (looksLikeUrlOrSpotifyUri(text)) return;

    _lastSearchQuery = null;
    _performSearch(text, filterOverride: filter);
  }

  Widget _buildSearchBar() {
    final hasText = _urlController.text.isNotEmpty;
    // Material keeps the resting field clean; import and paste appear once
    // it is focused.
    final showInputActions = context.isMornye || _searchFocusNode.hasFocus;

    final searchingLibrary = _searchingLibrary;
    final compact = _compactSearchField;
    return AppSearchField(
      controller: _urlController,
      compact: compact,
      samplesBackdrop: false,
      focusNode: _searchFocusNode,
      hintText: searchingLibrary
          ? context.l10n.librarySearchHint
          : _getSearchHint(),
      clearTooltip: context.l10n.dialogClear,
      onClear: _clearAndRefresh,
      // Filtering the library needs neither the provider picker nor the
      // import actions.
      prefixIcon: searchingLibrary
          ? null
          : _SearchProviderDropdown(
              onProviderChanged: () {
                _lastSearchQuery = null;
                ref.read(trackProvider.notifier).setSearchFilter(null);
                setState(() {});
                final text = _urlController.text.trim();
                if (text.isNotEmpty &&
                    text.length >= _HomeTabState._minLiveSearchChars) {
                  _performSearch(text);
                }
              },
            ),
      suffixIcon: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (hasText)
            compact
                ? IconButton(
                    icon: const Icon(CupertinoIcons.clear_circled_solid),
                    iconSize: 17,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 30,
                      height: 30,
                    ),
                    onPressed: _clearAndRefresh,
                    tooltip: context.l10n.dialogClear,
                  )
                : AppIconButton(
                    icon: const Icon(Icons.clear),
                    onPressed: _clearAndRefresh,
                    tooltip: context.l10n.dialogClear,
                  )
          else if (showInputActions && !searchingLibrary) ...[
            AppIconButton(
              icon: const Icon(Icons.file_upload_outlined),
              onPressed: _isCsvImporting
                  ? null
                  : () => _importCsv(context, ref),
              tooltip: context.l10n.homeImportCsvTooltip,
            ),
            AppIconButton(
              icon: const Icon(Icons.paste),
              onPressed: _pasteFromClipboard,
              tooltip: context.l10n.actionPaste,
            ),
          ],
          if (!hasText)
            AppIconButton(
              icon: const AppIcon.adaptive(Icons.mic),
              onPressed: _openMusicRecognition,
              tooltip: context.l10n.recognizeSearchTooltip,
            ),
        ],
      ),
      onSubmitted: (_) => _onSearchSubmitted(),
    );
  }

  /// Identifies a song nearby; searches for it when it is not in Mornye.
  Future<void> _openMusicRecognition() async {
    _searchFocusNode.unfocus();
    final query = await pushPage<String>(
      context,
      (_) => const MusicRecognitionScreen(),
    );
    if (!mounted || query == null || query.trim().isEmpty) return;
    _urlController.text = query;
    // The song is not in the library, so the search goes online.
    if (_searchesLibrary) {
      _setSearchScope(library: false);
    } else {
      _onSearchSubmitted();
    }
  }

  void _onSearchSubmitted() {
    _liveSearchDebounce?.cancel();
    _searchGeneration++;

    final text = _urlController.text.trim();
    if (text.isEmpty) return;

    if (_searchingLibrary) {
      _libraryQueryDebounce?.cancel();
      setState(() => _libraryQuery = text);
      _searchFocusNode.unfocus();
      return;
    }

    if (looksLikeUrlOrSpotifyUri(text)) {
      _fetchMetadata();
      _searchFocusNode.unfocus();
      return;
    }

    if (text.length >= _HomeTabState._minSubmitSearchChars) {
      _performSearch(text);
    }
    _searchFocusNode.unfocus();
  }
}
