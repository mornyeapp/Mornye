part of 'queue_tab.dart';

/// How far two fingers move before the covers change size once.
const _pinchStep = 1.28;

/// How far a wheel turns with Ctrl held before they do.
const _wheelStep = 60.0;

/// From this width the pages and their tools share one row. A computer adds
/// the size slider; on a tablet that lies on its side the pages can scroll.
double get _oneRowWidth => isDesktopPlatform ? 960 : 840;

/// Below this width a long name of the order would push the pages into a
/// second row.
const _fullOrderWidth = 1240.0;

/// The tab-root Library in the Material style. Its pages show one pile of
/// covers, restacked by song, album, artist or genre: under fingers on a
/// phone or a tablet, under a pointer on a computer.
extension _QueueTabCovers on _QueueTabState {
  bool _coverLibrary(BuildContext context) =>
      widget.librarySection == null && materialRefreshedLayout(context);

  /// Makes [change] with the covers on screen travelling to where it shows
  /// them. See [CoverRestackState.run].
  void _restackCovers(
    VoidCallback change, {
    bool leave = true,
    bool expectsChange = false,
    VoidCallback? laidOut,
  }) {
    final restack = _restack.currentState;
    if (restack == null || !_coverLibrary(context)) {
      change();
      return;
    }
    restack.run(
      change,
      leave: leave,
      expectsChange: expectsChange,
      patience: Duration(milliseconds: expectsChange ? 400 : 260),
      laidOut: laidOut,
    );
  }

  // ---------------------------------------------------------------- Columns

  /// Singles are songs, so they share the Songs page's size.
  static String _columnsPage(String mode) => switch (mode) {
    'albums' || 'artists' => mode,
    _ => 'songs',
  };

  /// The size step of a page's covers, one of [coverColumnSteps].
  int _columnsOf(String mode) {
    final page = _columnsPage(mode);
    return _coverColumns[page] ??
        coverColumnStep(
          PageChoices.libraryColumns(page) ??
              (page == 'albums' && !materialWideLayout(context) ? 2 : 3),
        );
  }

  /// Playlists are few, so their covers keep the larger size.
  int _playlistColumns(BuildContext context) =>
      materialWideLayout(context) ? 3 : 2;

  CoverColumnsLook _coverLook(BuildContext context, int columns) =>
      coverColumnsLook(columns, wide: materialWideLayout(context));

  /// The width a cover is decoded at.
  int _coverCacheWidth(BuildContext context, int columns) =>
      switch (_coverLook(context, columns).side) {
        final side? => (side * 2 / 100).ceil() * 100,
        null when columns <= 2 => 400,
        null when columns == 3 => 300,
        null => 200,
      };

  /// How the song cells look, null outside the Material Library.
  CoverColumnsLook? _songCellLook(BuildContext context) =>
      _coverLibrary(context) ? _coverLook(context, _columnsOf('songs')) : null;

  int _songCoverCacheWidth(BuildContext context) => _coverLibrary(context)
      ? _coverCacheWidth(context, _columnsOf('songs'))
      : 200;

  int _albumCoverCacheWidth(BuildContext context) => _coverLibrary(context)
      ? _coverCacheWidth(context, _columnsOf('albums'))
      : 300;

  CoverColumnsDelegate _coverColumnsDelegate(
    BuildContext context,
    int columns, {
    double headroom = 0,
  }) {
    final look = _coverLook(context, columns);
    final text = Theme.of(context).textTheme;
    final gap = _CoverCell.captionGap(look);
    final double? rowGap = !look.named
        ? null
        : look.large
        ? 16
        : 14;
    final caption = !look.named
        ? 0.0
        // The button beside the name can be taller than its two lines.
        : math.max(
            gap + _LibraryPlaybackButton.captionSize.height,
            (look.large
                    ? _gridCaption(
                        context,
                        gap,
                        text.bodyMedium,
                        text.bodySmall,
                      )
                    : _gridCaption(
                        context,
                        gap,
                        text.bodySmall,
                        text.labelSmall,
                      ))
                .ceilToDouble(),
          );
    return switch (look.side) {
      final side? => CoverColumnsDelegate.sized(
        side: side,
        gap: look.gap,
        rowGap: rowGap,
        caption: caption,
        headroom: headroom,
      ),
      null => CoverColumnsDelegate(
        columns: columns,
        across: MediaQuery.sizeOf(context).shortestSide - look.margin * 2,
        gap: look.gap,
        rowGap: rowGap,
        caption: caption,
        headroom: headroom,
      ),
    };
  }

  /// The room beside the covers at each size.
  double _coverMargin(BuildContext context, int columns) =>
      _coverLook(context, columns).margin + wideListInset(context);

  /// A grid of [mode]'s covers at [columns]; a computer sizes them with the
  /// wheel too, where [mode] is given.
  Widget _coverGrid(
    BuildContext context, {
    String? mode,
    required int columns,
    double headroom = 0,
    required SliverChildDelegate delegate,
  }) {
    final margin = _coverMargin(context, columns);
    final grid = SliverPadding(
      padding: EdgeInsets.fromLTRB(margin, 8, margin, 0),
      sliver: SliverGrid(
        gridDelegate: _coverColumnsDelegate(
          context,
          columns,
          headroom: headroom,
        ),
        delegate: delegate,
      ),
    );
    return mode == null || !isDesktopPlatform
        ? grid
        : SliverWheelZoom(onZoom: (dy) => _wheelTo(mode, dy), sliver: grid);
  }

  Widget _pinchCovers(
    String mode, {
    required bool enabled,
    required Widget child,
  }) => TwoFingerPinchListener(
    enabled: enabled,
    onStart: () => _pinchBase = 1,
    onStartAt: (point) => _pinchAt = point,
    onUpdate: (scale) => _pinchTo(mode, scale),
    onEnd: () => _pinchAt = null,
    child: child,
  );

  void _pinchTo(String mode, double scale) {
    final at = _pinchAt;
    final ratio = scale / _pinchBase;
    if (at == null || ratio < _pinchStep && ratio > 1 / _pinchStep) return;
    _pinchBase = scale;
    _stepColumns(mode, ratio > 1 ? -1 : 1, at);
  }

  /// A wheel turned up makes the covers larger, as a pinch apart does.
  void _wheelTo(String mode, double dy) {
    if (_wheelTravel * dy < 0) _wheelTravel = 0;
    _wheelTravel += dy;
    if (_wheelTravel.abs() < _wheelStep) return;
    _stepColumns(mode, _wheelTravel < 0 ? -1 : 1, null);
    _wheelTravel = 0;
  }

  void _stepColumns(String mode, int steps, Offset? at) {
    final to = coverColumnSteps.indexOf(_columnsOf(mode)) + steps;
    if (to < 0 || to >= coverColumnSteps.length) return;
    _setColumns(mode, coverColumnSteps[to], at);
  }

  /// Sets the covers to the size of [columns], with the one nearest to [at]
  /// on the screen, or to the page's middle, staying at its height. Without
  /// [at] a page whose tools still show stays where it is, slider and all.
  void _setColumns(String mode, int columns, Offset? at) {
    final page = _columnsPage(mode);
    final from = _columnsOf(mode);
    if (columns == from) return;
    final pages = _restack.currentContext?.findRenderObject();
    final width = pages is RenderBox && pages.hasSize ? pages.size.width : 0.0;
    final index = width == 0
        ? null
        : _restack.currentState?.nearestIndex(
            at ??
                (pages! as RenderBox).localToGlobal(
                  (pages as RenderBox).size.center(Offset.zero),
                ),
          );
    final scrolled = _coverScroll();
    double middle(int columns) {
      final grid = _coverColumnsDelegate(context, columns);
      final cells = grid.measure(width - _coverMargin(context, columns) * 2);
      return index! ~/ cells.count * cells.stride + cells.side / 2;
    }

    final stays =
        at == null &&
        scrolled != null &&
        _libraryScrollController.position.extentAfter > 0;
    final shift = index == null || stays ? 0.0 : middle(columns) - middle(from);
    HapticFeedback.selectionClick();
    PageChoices.setLibraryColumns(page, columns);
    _restackCovers(
      () => _setState(() => _coverColumns[page] = columns),
      leave: false,
      laidOut: scrolled == null
          ? null
          : () => _scrollCoversTo(scrolled + shift),
    );
  }

  ScrollPosition? get _innerPosition {
    final positions = _libraryScrollKey.currentState?.innerController.positions;
    // Two pages are laid out during a swipe; neither is the page then.
    return positions?.length == 1 ? positions!.first : null;
  }

  /// How far header and page are scrolled together.
  double? _coverScroll() {
    final inner = _innerPosition;
    if (inner == null || !_libraryScrollController.hasClients) return null;
    return _libraryScrollController.offset + inner.pixels;
  }

  void _scrollCoversTo(double offset) {
    final inner = _innerPosition;
    if (inner == null || !_libraryScrollController.hasClients) return;
    final outer = _libraryScrollController.position;
    final header = outer.maxScrollExtent;
    final to = offset.clamp(0.0, header + inner.maxScrollExtent);
    if (to <= header) {
      outer.jumpTo(to);
    } else {
      inner.jumpTo(to - header);
    }
  }

  // ----------------------------------------------------------------- Header

  /// How much the page holds, beside the tab's title. A count that is not
  /// known yet, or belongs to another page, fades in its place.
  Widget _pageCountNote({
    required String mode,
    required bool searching,
    required QueueLibraryCounts counts,
    required LibraryCollectionsState collections,
    required bool localLibraryEnabled,
  }) => Consumer(
    builder: (context, ref, _) {
      final l10n = context.l10n;
      String? some(int? count, String Function(int count) text) =>
          count == null || count == 0 ? null : text(count);
      String? playlists() {
        final special = _specialCollectionEntries(collections).length;
        final files = localLibraryEnabled
            ? ref.watch(
                folderPlaylistsProvider.select(
                  (files) => files.value?.length ?? 0,
                ),
              )
            : 0;
        return some(
          special + collections.playlistCount + files,
          special == 0 ? l10n.queuePlaylistCount : l10n.itemCount,
        );
      }

      final text = switch (mode) {
        _ when searching => null,
        'albums' => some(counts.albumCount, l10n.queueAlbumCount),
        'singles' => some(counts.singleTrackCount, l10n.queueTrackCount),
        // Artists load in pages: their number is known with the last.
        'artists' => some(
          ref.watch(
            libraryBrowseProvider(_artistsRequest(ref)).select((state) {
              final loaded = state.value;
              return loaded == null || loaded.hasMore
                  ? null
                  : loaded.entries.length;
            }),
          ),
          l10n.collectionArtistCount,
        ),
        'genres' => some(
          ref.watch(
            libraryGenresProvider.select((state) => state.value?.length),
          ),
          l10n.libraryGenreCount,
        ),
        'playlists' => playlists(),
        'folders' => null,
        _ => some(counts.allTrackCount, l10n.queueTrackCount),
      };
      final theme = Theme.of(context);
      return StepSwap(
        value: text == null ? null : mode,
        step: 0,
        // An empty text keeps the baseline the title's row lines up on.
        child: RollingCountText(
          text ?? '',
          maxLines: 1,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w500,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    },
  );

  /// The page's order at the start, its tools at the end, and the search
  /// field that opens over both. [pages], where there is room, lead the row.
  /// A computer has its search field in the bar and a slider for the size.
  Widget _coverToolsSliver(
    BuildContext context, {
    required String mode,
    required bool hasSongs,
    required String viewMode,
    required bool shuffles,
    Widget? pages,
  }) {
    final l10n = context.l10n;
    final edge = context.tokens.gapLg + wideListInset(context);
    final tracks = mode == 'all' || mode == 'singles';
    final sortable = hasSongs && (tracks || mode == 'albums');
    final playlists = mode == 'playlists' ? _playlistOrder(context) : null;
    final sized =
        isDesktopPlatform &&
        hasSongs &&
        (mode == 'albums' || mode == 'artists' || tracks && viewMode == 'grid');
    // The covers under it keep their place while songs are picked.
    Widget resting(Widget child) => FoldAway(
      keepRoom: true,
      shown:
          !_isPlaylistSelectionMode && (!_isSelectionMode || _foldWaitsForDrag),
      child: child,
    );
    final shortOrder = _shortSortLabel(context, _sortMode);
    final roomy =
        pages == null || MediaQuery.widthOf(context) >= _fullOrderWidth;
    final order = sortable
        ? _SortName(
            label: roomy || shortOrder == null
                ? _sortLabel(context, _sortMode)
                : shortOrder,
            shortLabel: shortOrder,
            tooltip: l10n.libraryFilterSort,
            onOpen: (button) => _showSortSheet(context, anchor: button),
          )
        : playlists == null
        ? null
        : _SortName(
            label: playlists.label,
            tooltip: l10n.playlistsSort,
            onOpen: playlists.open,
          );
    final tools = [
      if (!isDesktopPlatform)
        ToolButton(
          icon: const AppIcon(Icons.search),
          tooltip: l10n.mornyeSearch,
          onPressed: (_) => _openSearch(),
        ),
      if (shuffles)
        ToolButton(
          icon: const AppIcon(Icons.shuffle),
          tooltip: l10n.actionShuffle,
          // The songs loaded by then, as the tools do not wait for them.
          onPressed: (_) {
            final (:songs, :total) = _openSongs;
            _shuffleLibrarySongs(
              songs,
              complete: total > 0 && songs.length >= total,
            );
          },
        ),
      if (sortable) _filterTool(context, singles: mode == 'singles'),
      if (sortable && tracks) _viewTool(context, viewMode),
      if (mode == 'playlists') ...[
        ?playlists?.edit,
        ToolButton(
          icon: const AppIcon(Icons.add),
          tooltip: l10n.collectionCreatePlaylist,
          onPressed: (_) => _showCreatePlaylistDialog(context),
        ),
      ],
    ];
    final orderLabel = sortable
        ? _sortLabel(context, _sortMode)
        : playlists?.label;
    BuildContext? searchTool;
    // Another page's tools fade in their place, with the page under them.
    final group = resting(
      StepSwap(
        // Which tools there are, not what each is set to.
        value: (
          sized,
          shuffles,
          sortable,
          tracks,
          mode == 'playlists',
          playlists?.edit != null,
          pages == null ? null : orderLabel,
        ),
        step: 0,
        alignment: AlignmentDirectional.centerEnd,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Beside the pages the order changes as one with the tools.
            if (pages != null && order != null) ...[
              const SizedBox(width: 20),
              order,
            ],
            if (sized) _coverSizeSlider(context, mode),
            if (sized && tools.isNotEmpty) const SizedBox(width: 16),
            if (tools.isNotEmpty)
              Builder(
                builder: (context) {
                  searchTool = context;
                  return _phoneTools(context, tools);
                },
              ),
          ],
        ),
      ),
    );
    // Without a tool the row would only be a gap over the page.
    if (pages == null && order == null && tools.isEmpty && !sized) {
      return const SliverToBoxAdapter(child: SizedBox(height: 8));
    }
    return SliverToBoxAdapter(
      key: _searchFieldKey,
      child: Padding(
        // Pills carry 4dp of their gap at the start.
        padding: EdgeInsetsDirectional.fromSTEB(
          pages == null ? edge : edge - 4,
          4,
          edge,
          4,
        ),
        // A computer's search results take the tools' place.
        child: FoldAway(
          shown: !isDesktopPlatform || _searchQuery.isEmpty,
          child: SearchToolsRow(
            searching: _searchOpen,
            start:
                pages ??
                resting(
                  StepSwap(
                    value: orderLabel,
                    step: 0,
                    alignment: AlignmentDirectional.centerStart,
                    child: order ?? const SizedBox.shrink(),
                  ),
                ),
            tools: group,
            searchTool: () => searchTool,
            field: (context) => AppSearchField(
              controller: _searchController,
              focusNode: _searchFocusNode,
              hintText: l10n.librarySearchHint,
              clearTooltip: l10n.dialogClear,
              samplesBackdrop: false,
              onChanged: _onSearchChanged,
              onClear: _closeSearch,
              suffixIcon: AppIconButton(
                key: const ValueKey('library-search-close'),
                icon: const AppIcon(Icons.close),
                tooltip: l10n.dialogClear,
                onPressed: _closeSearch,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// How large a computer shows the covers, which a finger pinches.
  Widget _coverSizeSlider(BuildContext context, String mode) {
    final last = coverColumnSteps.length - 1;
    final label = context.l10n.playerCoverSize;
    Widget end(IconData icon) => ExcludeSemantics(
      child: AppIcon(
        icon,
        size: 18,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
    return Tooltip(
      message: label,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          end(Icons.apps),
          SizedBox(
            width: 112,
            child: AppSlider(
              value: (last - coverColumnSteps.indexOf(_columnsOf(mode)))
                  .toDouble(),
              max: last.toDouble(),
              divisions: last,
              trackThickness: 6,
              thumbLength: 22,
              semanticLabel: label,
              onChanged: (value) => _setColumns(
                mode,
                coverColumnSteps[last - value.round()],
                null,
              ),
            ),
          ),
          end(Icons.grid_view),
        ],
      ),
    );
  }

  void _openSearch() {
    if (!_searchOpen) _setState(() => _searchOpen = true);
    // The field is only there while it is open.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _searchOpen) _searchFocusNode.requestFocus();
    });
  }

  void _closeSearch() {
    _searchController.clear();
    _clearSearch();
    if (_searchOpen) _setState(() => _searchOpen = false);
  }

  /// An empty field that loses the keyboard gives the tools back.
  void _onSearchFocusChanged() {
    if (_searchFocusNode.hasFocus ||
        !_searchOpen ||
        _searchController.text.trim().isNotEmpty) {
      return;
    }
    _closeSearch();
  }

  // ----------------------------------------------------------------- Covers

  static List<String> _artistNames(String? albumArtist, String? artist) => [
    for (final key in libraryArtistCredits(albumArtist, artist).keys)
      'artist:$key',
  ];

  static List<String> _pictureNames(Iterable<String?> covers) => [
    for (final cover in covers)
      if (cover != null && cover.isNotEmpty) 'picture:$cover',
  ];

  static String _albumCoverName(String album) =>
      'album:${album.trim().toLowerCase()}';

  List<String> _songCoverNames(UnifiedLibraryItem item) {
    final history = item.historyItem;
    final local = item.localItem;
    return [
      'song:${item.id}',
      if (item.albumName.trim().isNotEmpty) _albumCoverName(item.albumName),
      ..._pictureNames([item.localCoverPath, item.coverUrl]),
      ..._artistNames(
        history?.albumArtist ?? local?.albumArtist,
        item.artistName,
      ),
      for (final genre in splitGenreTag(history?.genre ?? local?.genre))
        'genre:${LibraryDatabase.normalizeLookupText(genre)}',
    ];
  }

  /// A song among the covers. Its button sits beside the name for a finger;
  /// a pointer finds [pointerAction] over the cover.
  Widget _songCoverCell(
    BuildContext context,
    UnifiedLibraryItem item,
    ColorScheme colors, {
    required int? index,
    required bool isSelected,
    required VoidCallback onTap,
    required ValueChanged<Offset> onContextMenu,
    required VoidCallback? onLongPress,
    required VoidCallback onPlay,
    required VoidCallback onOpenDetails,
    required ValueListenable<bool>? fileExists,
    required Widget? pointerAction,
  }) {
    final columns = _columnsOf('songs');
    final look = _coverLook(context, columns);
    final artwork = Hero(
      tag: 'cover_lib_${item.id}',
      transitionOnUserGestures: heroFollowsBackSwipe(context),
      child: _buildUnifiedCoverImage(
        item,
        colors,
        null,
        8,
        _songCoverCacheWidth(context),
      ),
    );
    Widget missing(double size) => Tooltip(
      message: context.l10n.queueDownloadedFileMissing,
      child: AppIcon(Icons.error_outline, color: colors.error, size: size),
    );
    // Neither button nor sign shows while songs are picked. Their room stays,
    // so the names do not move.
    Widget resting(Widget child) =>
        FoldAway(keepRoom: true, shown: !_isSelectionMode, child: child);
    // Beside the name, or over a cover too small to have one.
    final button = fileExists == null || !look.named
        ? null
        : resting(
            ValueListenableBuilder<bool>(
              valueListenable: fileExists,
              builder: (context, exists, _) => exists
                  ? SongRowButton(
                      playButton: _LibraryPlaybackButton(
                        playbackKey: libraryPlaybackKey(item),
                        playTooltip: context.l10n.a11yPlayTrackByArtist(
                          item.trackName,
                          item.artistName,
                        ),
                        onPlay: onPlay,
                        caption: true,
                      ),
                      onOpenDetails: onOpenDetails,
                      size: SongRowButtonSize.dense,
                    )
                  : SizedBox.fromSize(
                      size: _LibraryPlaybackButton.captionSize,
                      child: Center(child: missing(18)),
                    ),
            ),
          );
    final sign = fileExists == null || look.named
        ? null
        : PositionedDirectional(
            end: 4,
            bottom: 4,
            child: resting(
              ValueListenableBuilder<bool>(
                valueListenable: fileExists,
                builder: (context, exists, child) =>
                    exists ? const SizedBox.shrink() : child!,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.errorContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: missing(12),
                  ),
                ),
              ),
            ),
          );
    return DesktopContextMenuRegion(
      onContextMenu: onContextMenu,
      child: Consumer(
        builder: (context, ref, child) {
          final playing = ref.watch(
            mediaItemPlaybackUiProvider(
              libraryPlaybackKey(item),
            ).select((playback) => playback.isCurrent),
          );
          return _CoverCell(
            columns: columns,
            semanticLabel: context.l10n.a11yTrackByArtist(
              item.trackName,
              item.artistName,
            ),
            selected: _isSelectionMode && isSelected,
            onTap: onTap,
            onLongPress: onLongPress,
            title: item.trackName,
            highlighted: playing,
            subtitle: (style) => ClickableArtistName(
              artistName: item.artistName,
              coverUrl: item.coverUrl,
              style: style,
            ),
            trailing: button,
            cover: _restackedCover(
              names: () => _songCoverNames(item),
              radius: look.radius,
              index: index,
              artist: item.artistName,
              playing: playing,
              child: child!,
            ),
            overlays: [
              ?sign,
              if (pointerAction != null)
                PositionedDirectional(end: 6, bottom: 6, child: pointerAction),
              ..._coverCheck(
                context,
                colors,
                selecting: _isSelectionMode,
                selected: isSelected,
                radius: look.radius,
              ),
            ],
          );
        },
        child: artwork,
      ),
    );
  }

  /// A square cover of the pile, in its artist's shape while it plays.
  Widget _restackedCover({
    required List<String> Function() names,
    required double radius,
    required String artist,
    required bool playing,
    int? index,
    required Widget child,
  }) {
    final shape = songShapeOf(artist);
    return RestackCover(
      names: names,
      radius: radius,
      outline: playing ? shape : null,
      index: index,
      child: SoftCover(
        radius: radius,
        outline: shape,
        shaped: playing,
        child: _HoverShade(child: child),
      ),
    );
  }

  /// The tint and the check of a cover that can be picked.
  List<Widget> _coverCheck(
    BuildContext context,
    ColorScheme colors, {
    required bool selecting,
    required bool selected,
    required double radius,
  }) => [
    if (selecting && selected)
      DecoratedBox(
        decoration: BoxDecoration(
          color: colors.primary.withValues(alpha: 0.3),
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: colors.primary, width: 2),
        ),
      ),
    PositionedDirectional(
      end: 6,
      top: 6,
      child: IgnorePointer(
        child: SelectionCheckSwap(
          shown: selecting,
          size: 22,
          check: AnimatedSelectionCheckbox(
            selected: selected,
            colorScheme: colors,
            size: 22,
            unselectedColor: colors.surface,
          ),
        ),
      ),
    ),
  ];

  /// An album among the covers; [cover] is its picture or its placeholder.
  Widget _albumCoverCell(
    BuildContext context, {
    required int index,
    required String albumName,
    required String artistName,
    required List<String?> pictures,
    required String? embeddedFile,
    required String? coverUrl,
    required AlbumCompleteness? completeness,
    required Widget cover,
    required VoidCallback onTap,
    required VoidCallback? onPlay,
  }) {
    final columns = _columnsOf('albums');
    final look = _coverLook(context, columns);
    return Consumer(
      builder: (context, ref, child) {
        final playing = ref.watch(
          currentMediaItemProvider.select(
            (state) => _albumPlays(state.value, albumName, artistName),
          ),
        );
        return _CoverCell(
          columns: columns,
          onTap: onTap,
          opensFromCover: true,
          title: libraryAlbumTitle(context, albumName),
          highlighted: playing,
          subtitle: (style) => Row(
            children: [
              Flexible(
                child: ClickableArtistName(
                  artistName: artistName,
                  coverUrl: coverUrl,
                  style: style,
                ),
              ),
              if (completeness != null)
                Text(' · ${completeness.badge}', style: style),
            ],
          ),
          cover: _restackedCover(
            names: () => [
              _albumCoverName(albumName),
              ..._pictureNames(pictures),
              ..._artistNames(null, artistName),
            ],
            radius: look.radius,
            index: index,
            artist: artistName,
            playing: playing,
            child: child!,
          ),
          overlays: [
            if (onPlay != null && isDesktopPlatform)
              PositionedDirectional(
                end: 6,
                bottom: 6,
                child: RowActionReveal(
                  child: TrackGridPlayButton(
                    tooltip: context.l10n.tooltipPlay,
                    onPressed: onPlay,
                  ),
                ),
              ),
          ],
        );
      },
      // The tile is there at once; its cover fades in over it.
      child: AlbumCoverPress(
        source: pictures.firstOrNull,
        embeddedFile: embeddedFile,
        child: ColoredBox(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          child: SizedBox.expand(child: cover),
        ),
      ),
    );
  }

  /// Whether the song playing now is on [album] by [artist].
  static bool _albumPlays(MediaItem? song, String album, String artist) {
    if (song == null || album.trim().isEmpty) return false;
    if (song.album?.trim().toLowerCase() != album.trim().toLowerCase()) {
      return false;
    }
    final names = libraryArtistCredits(null, artist).keys.toSet();
    return libraryArtistCredits(null, song.artist).keys.any(names.contains);
  }

  // ------------------------------------------------------- Artists, genres

  LibraryBrowseRequest _artistsRequest(WidgetRef ref) => (
    artists: true,
    artist: null,
    search: '',
    sort: 'a-z',
    limit: 80,
    completeness: null,
    source: ref.watch(librarySourceProvider),
  );

  Widget _artistCovers(BuildContext context, List<LibraryBrowseEntry> entries) {
    final columns = _columnsOf('artists');
    return _coverGrid(
      context,
      mode: 'artists',
      columns: columns,
      delegate: SliverChildBuilderDelegate((context, index) {
        final entry = entries[index];
        void open() => pushPage<void>(
          context,
          (_) => LibraryArtistScreen(artist: entry.artist),
        );
        return _BrowseMenu(
          key: ValueKey('artist_${entry.key}'),
          entry: entry,
          artist: true,
          onOpen: open,
          child: _CoverCell(
            columns: columns,
            centered: true,
            onTap: open,
            semanticLabel: context.l10n.a11yOpenTitleDetails(
              entry.name,
              context.l10n.tracksCount(entry.trackCount),
            ),
            title: entry.name,
            subtitle: (style) => Text(
              context.l10n.tracksCount(entry.trackCount),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style,
            ),
            cover: RestackCover(
              names: () => [
                ..._artistNames(null, entry.artist),
                ..._pictureNames([entry.cover]),
              ],
              outline: SoftShape.cookie9,
              index: index,
              child: SoftCover(
                radius: 0,
                outline: SoftShape.cookie9,
                shaped: true,
                child: _HoverShade(
                  child: _browseCover(
                    context,
                    entry,
                    entry.cover,
                    artist: true,
                    cacheWidth: _coverCacheWidth(context, columns),
                  ),
                ),
              ),
            ),
          ),
        );
      }, childCount: entries.length),
    );
  }

  Widget _genreCards(BuildContext context, List<LibraryBrowseEntry> entries) {
    const gap = 12.0;
    final margin = _coverMargin(context, 2);
    final height = GenreCard.heightOf(context);
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(margin, 8, margin, 0),
      sliver: SliverGrid(
        gridDelegate: materialWideLayout(context)
            ? CoverColumnsDelegate.sized(side: 240, gap: gap, height: height)
            : CoverColumnsDelegate(
                columns: 2,
                across: MediaQuery.sizeOf(context).shortestSide - margin * 2,
                gap: gap,
                height: height,
              ),
        delegate: SliverChildBuilderDelegate((context, index) {
          final entry = entries[index];
          void open() => pushPage<void>(
            context,
            (_) => LibraryMixScreen.genre(genre: entry),
          );
          return _BrowseMenu(
            key: ValueKey('genre_${entry.key}'),
            entry: entry,
            artist: false,
            onOpen: open,
            child: MornyeZoomSource(
              radius: GenreCard.radius,
              child: GenreCovers(
                entry: entry,
                builder: (context, covers) => GenreCard(
                  name: entry.name,
                  songs: context.l10n.tracksCount(entry.trackCount),
                  colorSource: covers.firstOrNull,
                  onTap: open,
                  covers: [
                    for (final cover in covers.isEmpty ? [null] : covers)
                      RestackCover(
                        names: () => [
                          ..._pictureNames([cover]),
                          'genre:${entry.key}',
                        ],
                        radius: GenreCard.coverRadius,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(
                            GenreCard.coverRadius,
                          ),
                          child: _browseCover(
                            context,
                            entry,
                            cover,
                            artist: false,
                            cacheWidth: 200,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        }, childCount: entries.length),
      ),
    );
  }

  Widget _browseCover(
    BuildContext context,
    LibraryBrowseEntry entry,
    String? cover, {
    required bool artist,
    required int cacheWidth,
  }) => SizedBox.expand(
    child: _entryCover(
      context,
      entry,
      cover,
      artist: artist,
      cacheWidth: cacheWidth,
    ),
  );
}

/// An artist's own picture over one of their covers, or a genre's cover.
Widget _entryCover(
  BuildContext context,
  LibraryBrowseEntry entry,
  String? cover, {
  required bool artist,
  required int cacheWidth,
}) {
  final colors = Theme.of(context).colorScheme;
  Widget ground([IconData? icon]) => ColoredBox(
    color: colors.surfaceContainerHighest,
    child: icon == null
        ? null
        : AppIcon(icon, size: 24, color: colors.onSurfaceVariant),
  );
  Widget own(BuildContext context) =>
      (cover == null || cover.isEmpty) && entry.samplePath.isEmpty
      ? ground(artist ? Icons.person : Icons.category_outlined)
      : LocalOrNetworkCoverImage(
          url: cover ?? '',
          localCacheWidth: cacheWidth,
          networkCacheWidth: cacheWidth,
          songFile: entry.samplePath,
          placeholder: (_) => ground(),
          unavailable: (_) => ground(Icons.music_note),
        );
  return artist
      ? LibraryArtistPicture(
          artist: entry.artist,
          cacheWidth: cacheWidth,
          fallback: own,
        )
      : own(context);
}

/// Shades a cover while a computer's pointer is over its [RowActionHost],
/// inside the cover's own shape.
class _HoverShade extends StatelessWidget {
  const _HoverShade({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final hovered = RowActionScope.maybeOf(context)?.hovered;
    if (hovered == null) return child;
    final fade = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration(milliseconds: 100), Curves.easeOut),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        IgnorePointer(
          child: ValueListenableBuilder(
            valueListenable: hovered,
            builder: (context, hovered, shade) => AnimatedOpacity(
              opacity: hovered ? 1 : 0,
              duration: fade.duration,
              curve: fade.curve,
              child: shade,
            ),
            child: ColoredBox(
              color: Theme.of(
                context,
              ).colorScheme.onSurface.withValues(alpha: 0.08),
            ),
          ),
        ),
      ],
    );
  }
}

/// A cover of the Library, named under it while the covers are large enough
/// to read a name.
class _CoverCell extends StatelessWidget {
  const _CoverCell({
    required this.columns,
    required this.cover,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.onLongPress,
    this.trailing,
    this.overlays = const [],
    this.centered = false,
    this.highlighted = false,
    this.selected = false,
    this.opensFromCover = false,
    this.semanticLabel,
  });

  final int columns;
  final Widget cover;
  final String title;
  final Widget Function(TextStyle? style) subtitle;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// At the end of the two lines.
  final Widget? trailing;
  final List<Widget> overlays;
  final bool centered;

  /// Whether the name says that it plays.
  final bool highlighted;
  final bool selected;

  /// Whether its page grows out of the cover.
  final bool opensFromCover;
  final String? semanticLabel;

  /// Between the cover and its name.
  static double captionGap(CoverColumnsLook look) => look.large ? 8 : 6;

  @override
  Widget build(BuildContext context) {
    final look = coverColumnsLook(columns, wide: materialWideLayout(context));
    final large = look.large;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final text = theme.textTheme;
    final lines = Column(
      crossAxisAlignment: centered
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: (large ? text.bodyMedium : text.bodySmall)?.copyWith(
            fontWeight: FontWeight.w600,
            color: highlighted ? colors.primary : colors.onSurface,
          ),
        ),
        subtitle(
          (large ? text.bodySmall : text.labelSmall)?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      ],
    );
    Widget cell = ExpressivePressable.builder(
      // Once the page grows out of the cover, do not press it in again.
      tapBounce: !opensFromCover || theme.platform != TargetPlatform.android,
      builder: (context, pressed) => ShelfTileInk(
        onTap: onTap,
        onLongPress: onLongPress,
        onHighlightChanged: pressed,
        borderRadius: BorderRadius.circular(look.radius),
        // The cover itself shows the pointer: see [_HoverShade].
        hoverColor: isDesktopPlatform ? Colors.transparent : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: Stack(
                fit: StackFit.expand,
                children: [cover, ...overlays],
              ),
            ),
            if (look.named) ...[
              SizedBox(height: captionGap(look)),
              if (trailing case final trailing?)
                Row(
                  children: [
                    Expanded(child: lines),
                    trailing,
                  ],
                )
              else
                lines,
            ],
          ],
        ),
      ),
    );
    if (opensFromCover) {
      cell = MornyeZoomSource(radius: look.radius, child: cell);
    }
    cell = RowActionHost(pinned: selected, child: cell);
    // A cover too small for its name says it to a pointer or a screen reader.
    final label = semanticLabel ?? (look.named ? null : title);
    if (label == null) return cell;
    if (!look.named && isDesktopPlatform) {
      cell = Tooltip(message: label, excludeFromSemantics: true, child: cell);
    }
    return Semantics(
      label: label,
      button: true,
      selected: selected,
      child: cell,
    );
  }
}

/// The page's order as a word that opens its choices.
class _SortName extends StatefulWidget {
  const _SortName({
    required this.label,
    this.shortLabel,
    required this.tooltip,
    required this.onOpen,
  });

  final String label;

  /// Stands where [label] has no room, as on a narrow phone.
  final String? shortLabel;
  final String tooltip;

  /// Shows the choices below the given button and ends with them.
  final Future<void> Function(BuildContext button) onOpen;

  @override
  State<_SortName> createState() => _SortNameState();
}

class _SortNameState extends State<_SortName> {
  static const _inset = 10.0;

  bool _open = false;

  /// The full label where it fits in [room], else the short one.
  String _labelFor(BuildContext context, double room, TextStyle? style) {
    final short = widget.shortLabel;
    if (short == null || room.isInfinite) return widget.label;
    final text = TextPainter(
      text: TextSpan(
        text: widget.label,
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
      maxLines: 1,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: room);
    final fits = !text.didExceedMaxLines;
    text.dispose();
    return fits ? widget.label : short;
  }

  Future<void> _choose() async {
    setState(() => _open = true);
    try {
      await widget.onOpen(context);
    } finally {
      if (mounted) setState(() => _open = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final turn = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    final start = Directionality.of(context) == TextDirection.rtl ? 1.0 : -1.0;
    final name = theme.textTheme.titleMedium?.copyWith(
      fontWeight: FontWeight.w600,
      color: colors.onSurface,
    );
    return Transform.translate(
      // The word itself starts on the covers' edge.
      offset: Offset(_inset * start, 0),
      child: Tooltip(
        message: widget.tooltip,
        child: ExpressivePressable(
          onTap: _choose,
          shape: const StadiumBorder(),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: context.tokens.minTouchTarget,
            ),
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: _inset, end: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: LayoutBuilder(
                      builder: (context, constraints) => Text(
                        _labelFor(context, constraints.maxWidth, name),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: name,
                      ),
                    ),
                  ),
                  const SizedBox(width: 2),
                  AnimatedRotation(
                    turns: _open ? 0.5 : 0,
                    duration: turn.duration,
                    curve: turn.curve,
                    child: AppIcon(
                      Icons.arrow_drop_down,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
