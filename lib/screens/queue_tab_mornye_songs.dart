part of 'queue_tab.dart';

/// The sort orders the Songs menu names; the filter sheet has them all.
const _songMenuSorts = ['a-z', 'artist-asc', 'latest'];

/// Pixels a song's cover is decoded to, in its row and in the card it lifts
/// into: the card then has its picture from the first frame.
const _mornyeSongCoverWidth = 2 * 88;

/// Songs of a Mornye phone or tablet: a list with nothing but the songs,
/// whose toolbar sorts, filters and starts picking.
extension _QueueTabMornyeSongs on _QueueTabState {
  bool _mornyeSongs(BuildContext context) =>
      widget.librarySection == 'all' && context.isMornye && !isDesktopPlatform;

  /// Whether the songs have a column each for the artist and the album.
  bool _mornyeSongColumns(BuildContext context) =>
      MediaQuery.sizeOf(context).shortestSide >= 600 &&
      MediaQuery.widthOf(context) >= expandedLayoutBreakpoint;

  /// How wide the search field is in the toolbar, or null where it stands in
  /// the page: on a phone, and where a tablet's tabs leave it no room.
  double? _songsToolbarSearch(BuildContext context) {
    if (!_mornyeSongColumns(context)) return null;
    const widest = 300.0;
    const narrowest = 170.0;
    // The two buttons with their gap and margins.
    const buttons = 150.0;
    final tabs = MornyeTabletScope.maybeOf(context)?.barWidth;
    if (tabs == null) return widest;
    final room = (MediaQuery.widthOf(context) - tabs) / 2 - buttons;
    return room < narrowest ? null : math.min(widest, room);
  }

  /// Whether the page's own controls rest while songs are picked.
  Widget _restsWhilePicking(BuildContext context, Widget sliver) =>
      SliverIgnorePointer(
        ignoring: _isSelectionMode,
        sliver: SliverAnimatedOpacity(
          opacity: _isSelectionMode ? 0.3 : 1,
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : MornyeMotion.effects.duration,
          curve: MornyeMotion.effects.curve,
          sliver: sliver,
        ),
      );

  List<Widget> _mornyeSongsToolbar(
    BuildContext context, {
    required bool showSearchField,
  }) {
    final l10n = context.l10n;
    final filtered = _activeFilterCount > 0;
    final search = showSearchField ? _songsToolbarSearch(context) : null;
    return [
      if (search != null) ...[
        MornyePickFade(
          child: IgnorePointer(
            ignoring: _isSelectionMode,
            child: SizedBox(
              width: search,
              child: AppSearchField(
                key: const ValueKey('songs-toolbar-search'),
                controller: _searchController,
                focusNode: _searchFocusNode,
                compact: true,
                hintText: l10n.libraryFindIn(l10n.searchSongs),
                clearTooltip: l10n.dialogClear,
                samplesBackdrop: false,
                onChanged: _onSearchChanged,
                onClear: _clearSearch,
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
      ],
      HeaderToolbarGroup(
        children: [
          Builder(
            builder: (button) => HeaderCircleButton(
              icon: filtered
                  ? CupertinoIcons.line_horizontal_3_decrease_circle_fill
                  : CupertinoIcons.line_horizontal_3_decrease,
              tooltip: l10n.libraryFilterTitle,
              onPressed: () => _showSongsSortMenu(button),
            ),
          ),
          Builder(
            builder: (button) => HeaderCircleButton(
              icon: Icons.more_horiz,
              tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
              onPressed: () => _showSongsMoreMenu(button),
            ),
          ),
        ],
      ),
    ];
  }

  /// Runs [action] once the menu at [menu] has begun to close.
  VoidCallback _closing(BuildContext menu, VoidCallback action) => () {
    Navigator.of(menu).pop();
    action();
  };

  void _showSongsSortMenu(BuildContext button) {
    final l10n = context.l10n;
    void show({String? source, String? quality}) {
      ref.read(librarySourceProvider.notifier).choose(source);
      _setState(() {
        _filterQuality = quality;
        _filterFormat = null;
        _filterMetadata = null;
        _resetLibraryPaging();
      });
    }

    showMornyeContextMenu<void>(
      context: button,
      builder: (menu) => MornyeContextMenu(
        dense: true,
        captions: [l10n.mornyeSortBy, l10n.mornyeShowSongs, null],
        groups: [
          [
            for (final mode in _songMenuSorts)
              MornyeMenuAction(
                icon: null,
                label: switch (mode) {
                  'a-z' => l10n.editMetadataFieldTitle,
                  'artist-asc' => l10n.trackArtist,
                  _ => l10n.libraryRecentlyAdded,
                },
                checked: mode == _sortMode,
                onPressed: _closing(menu, () => _setSortMode(mode)),
              ),
          ],
          [
            for (final (label, source, quality) in [
              (l10n.mornyeAllSongs, null, null),
              (l10n.libraryFilterDownloaded, LibrarySource.downloaded, null),
              (l10n.audioInfoLossless, null, 'lossless'),
            ])
              MornyeMenuAction(
                icon: null,
                label: label,
                checked:
                    _filterSource == source &&
                    _filterQuality == quality &&
                    _filterFormat == null &&
                    _filterMetadata == null,
                onPressed: _closing(
                  menu,
                  () => show(source: source, quality: quality),
                ),
              ),
          ],
          [
            MornyeMenuAction(
              icon: CupertinoIcons.slider_horizontal_3,
              label: l10n.mornyeMoreFilters,
              onPressed: _closing(menu, () => _showFilterSheet(context)),
            ),
          ],
        ],
      ),
    );
  }

  void _showSongsMoreMenu(BuildContext button) {
    final l10n = context.l10n;
    final settings = ref.read(settingsProvider);
    showMornyeContextMenu<void>(
      context: button,
      builder: (menu) => MornyeContextMenu(
        dense: true,
        groups: [
          [
            MornyeMenuAction(
              icon: CupertinoIcons.checkmark_circle,
              label: l10n.mornyeSelectSongs,
              onPressed: _openSongs.songs.isEmpty
                  ? null
                  : _closing(menu, () => _startPicking()),
            ),
            MornyeMenuAction(
              icon: CupertinoIcons.plus,
              label: l10n.playlistPocketNew,
              onPressed: _closing(
                menu,
                () => _showCreatePlaylistDialog(context),
              ),
            ),
          ],
          [
            MornyeMenuAction(
              icon: null,
              label: l10n.mornyeShowFormat,
              checked: settings.mornyeSongFormat,
              onPressed: _closing(
                menu,
                () => ref
                    .read(settingsProvider.notifier)
                    .setMornyeSongFormat(!settings.mornyeSongFormat),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Picking begins with [first] picked, or with nothing.
  void _startPicking([UnifiedLibraryItem? first]) {
    if (first != null) return _enterSelectionMode(first.id);
    HapticFeedback.mediumImpact();
    _setState(() {
      _isPlaylistSelectionMode = false;
      _selectedPlaylistIds.clear();
      _isSelectionMode = true;
      _selectionAnchorId = null;
    });
    _hidePlaylistSelectionOverlay();
  }

  /// A finger drawn along the circles from [item] picks the songs it passes.
  void _slideFrom(UnifiedLibraryItem item, List<UnifiedLibraryItem> songs) {
    final before = {..._selectedIds};
    HapticFeedback.selectionClick();
    _slideSelect.begin(item.id);
    if (!_slideSelect.isActive) return;
    _slideSelectFilter = 'all';
    _slideSelectItemIds = _songsFor(songs).order;
    _slideSelectBase = before;
    _setState(() {
      _selectedIds.add(item.id);
      _selectionAnchorId = item.id;
    });
  }

  /// Play and Shuffle over the songs.
  Widget _mornyeSongButtons(
    BuildContext context, {
    required List<UnifiedLibraryItem> songs,
    required VoidCallback onShuffle,
  }) {
    final l10n = context.l10n;
    final edge = MornyeSongMetrics.edge + wideListInset(context);
    final columns = _mornyeSongColumns(context);
    Future<void> play() async {
      final first = songs.firstOrNull;
      if (first == null) return;
      try {
        await ref
            .read(playbackProvider.notifier)
            .playLibrarySong(
              first,
              list: _songListFor('all', _sortMode),
              fallback: songs,
            );
      } catch (e) {
        if (mounted) showCannotOpenFileSnackBar(this.context, e);
      }
    }

    final buttons = [
      HeaderFilledButton(
        icon: Icons.play_arrow,
        label: l10n.tooltipPlay,
        onPressed: songs.isEmpty ? null : play,
      ),
      HeaderFilledButton(
        icon: Icons.shuffle,
        label: l10n.actionShuffle,
        tonal: true,
        onPressed: songs.isEmpty ? null : onShuffle,
      ),
    ];
    return SliverToBoxAdapter(
      child: Padding(
        padding: EdgeInsets.fromLTRB(edge, 12, edge, 6),
        child: Row(
          children: [
            for (final (index, button) in buttons.indexed) ...[
              if (index > 0) const SizedBox(width: 12),
              if (columns)
                SizedBox(width: 160, height: 50, child: button)
              else
                Expanded(child: SizedBox(height: 50, child: button)),
            ],
          ],
        ),
      ),
    );
  }

  /// The letters over the songs, which only an order by name has.
  List<_LibrarySection> _songLetters(
    BuildContext context,
    List<UnifiedLibraryItem> songs,
  ) => _sortMode == 'a-z' || _sortMode == 'artist-asc'
      ? _trackSections(context, songs)
      : const [];

  Widget _mornyeSongList(
    BuildContext context, {
    required _LoadedSongs songs,
    required VoidCallback Function(UnifiedLibraryItem item) openAction,
  }) {
    final items = songs.items;
    final columns = _mornyeSongColumns(context);
    final letters = _songLetters(context, items);
    final layout = MornyeSectionLayout(
      starts: [for (final letter in letters) letter.start],
      rows: items.length,
      row: MornyeSongMetrics.rowExtent(context, columns: columns),
      header: MornyeSongMetrics.headerExtent(context),
    );
    _songLayout = layout;
    final format = ref.watch(
      settingsProvider.select((s) => s.mornyeSongFormat),
    );
    final l10n = context.l10n;
    final list = SliverMornyeSections(
      key: _songListKey,
      layout: layout,
      delegate: SliverChildBuilderDelegate((context, index) {
        final at = layout.at(index);
        if (at.letter case final letter?) {
          return MornyeSongHeader(
            letters[letter].label,
            key: ValueKey('letter-${letters[letter].start}'),
          );
        }
        final item = items[at.row];
        final next = at.row + 1 == items.length
            ? null
            : layout.at(index + 1).letter;
        return KeyedSubtree(
          key: ValueKey(item.id),
          child: _mornyeSongRow(
            context,
            item,
            items,
            columns: columns,
            format: format,
            divider: next == null && at.row + 1 < items.length,
            open: openAction(item),
          ),
        );
      }, childCount: layout.count),
    );
    return SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: wideListInset(context)),
      sliver: columns
          ? SliverMainAxisGroup(
              slivers: [
                SliverToBoxAdapter(
                  child: MornyeSongColumnHeader(
                    title: l10n.editMetadataFieldTitle,
                    artist: l10n.trackArtist,
                    album: l10n.trackAlbum,
                    end: _addedSorts.contains(_sortMode)
                        ? l10n.smartPlaylistFieldDateAdded
                        : _modifiedSorts.contains(_sortMode)
                        ? l10n.libraryDateModified
                        : l10n.trackTableTime,
                    picking: _isSelectionMode,
                  ),
                ),
                list,
              ],
            )
          : list,
    );
  }

  Widget _mornyeSongRow(
    BuildContext context,
    UnifiedLibraryItem item,
    List<UnifiedLibraryItem> items, {
    required bool columns,
    required bool format,
    required bool divider,
    required VoidCallback open,
  }) {
    final fileExists = _fileExistsCache.listenable(item.filePath, forRow: true);
    final playbackKey = libraryPlaybackKey(item);
    void play() => _playLibraryItem(item, items);
    final date = _dateSorts.contains(_sortMode)
        ? libraryRowDate(context, _sortDate(item), time: false)
        : null;
    final seconds = item.historyItem?.duration ?? item.localItem?.duration;
    final note = [
      if (!columns) ?date,
      if (format) ?_songFormat(context, item),
      ?offlineAvailabilityLabel(context, item),
    ].join(' · ');
    return DragSelectItem(
      controller: _slideSelect,
      id: item.id,
      child: ValueListenableBuilder<bool>(
        valueListenable: fileExists,
        builder: (context, exists, _) => Consumer(
          builder: (context, ref, _) {
            final playback = ref.watch(
              mediaItemPlaybackUiProvider(playbackKey),
            );
            return MornyeSongRow(
              cover: Hero(
                tag: 'cover_lib_${item.id}',
                transitionOnUserGestures: heroFollowsBackSwipe(context),
                child: _buildUnifiedCoverImage(
                  item,
                  Theme.of(context).colorScheme,
                  MornyeSongMetrics.cover,
                  MornyeSongMetrics.coverRadius,
                  _mornyeSongCoverWidth,
                ),
              ),
              title: item.trackName,
              artist: columns && note.isNotEmpty
                  ? '${item.artistName} · $note'
                  : item.artistName,
              note: note,
              album: item.albumName,
              end:
                  date ??
                  (seconds != null && seconds > 0
                      ? formatClock(seconds)
                      : null),
              columns: columns,
              current: playback.isCurrent,
              playing: playback.isPlaying,
              missing: !exists,
              picking: _isSelectionMode,
              picked: _selectedIds.contains(item.id),
              divider: divider,
              onTap: _isSelectionMode
                  ? () => _toggleSelection(item.id)
                  : exists
                  ? () => _LibraryPlaybackButton.run(ref, playbackKey, play)
                  : open,
              onMenu: (anchor, {onLift}) => _showMornyeSongMenu(
                anchor,
                item,
                onOpenDetails: open,
                onLift: onLift,
              ),
              onSlide: () => _slideFrom(item, items),
              queueSwipe: libraryItemQueueSwipe(ref, item),
            );
          },
        ),
      ),
    );
  }

  /// "Lossless", or the name of what the file is.
  String? _songFormat(BuildContext context, UnifiedLibraryItem item) {
    final depth = item.historyItem?.bitDepth ?? item.localItem?.bitDepth;
    if (depth != null && depth > 0) return context.l10n.audioInfoLossless;
    final format =
        (item.historyItem?.format ?? item.localItem?.format)?.trim() ?? '';
    if (format.isEmpty) return null;
    return const {'flac', 'alac', 'wav', 'aiff'}.contains(format.toLowerCase())
        ? context.l10n.audioInfoLossless
        : format.toUpperCase();
  }

  /// The menu of one song. A held row gives [onLift] and shows its card.
  void _showMornyeSongMenu(
    BuildContext anchor,
    UnifiedLibraryItem item, {
    required VoidCallback onOpenDetails,
    ValueChanged<bool>? onLift,
  }) {
    final page = context;
    final items = [item];
    void done() {}
    final actions = [
      for (final group in libraryTrackMenuGroups(
        page,
        ref,
        items: items,
        onOpenDetails: onOpenDetails,
        onDone: done,
        onReEnrich: (task) => _editSongFile(item, task),
        onConvert: () =>
            showBatchConvertSheet(page, ref, items, onExitSelectionMode: done),
        onDelete: () => deleteLibraryTracks(
          page,
          ref,
          items,
          isActive: () => mounted,
          onComplete: _onEmbeddedCoverChanged,
        ),
      ))
        ...group,
    ];
    showMornyeContextMenu<void>(
      context: anchor,
      onLift: onLift,
      preview: onLift == null
          ? null
          : MornyeMenuPreview(
              cover: _buildUnifiedCoverImage(
                item,
                Theme.of(page).colorScheme,
                MornyeMenuPreview.coverSize,
                0,
                _mornyeSongCoverWidth,
              ),
              title: item.trackName,
              subtitle: item.artistName,
              caption: item.albumName,
            ),
      builder: (_) => _MornyeSongMenu(
        item: item,
        actions: actions,
        onSelect: () => _startPicking(item),
        onTask: (task) => _editSongFile(item, task),
        onReplayGain: ({required remove}) => runBatchReplayGain(
          page,
          items,
          onExitSelectionMode: done,
          remove: remove,
        ),
        onArtist: item.artistName.trim().isEmpty
            ? null
            : () => navigateToArtistCredits(page, artistNames: item.artistName),
      ),
    );
  }

  Future<void> _editSongFile(UnifiedLibraryItem item, ReEnrichTask task) =>
      reEnrichLibraryTracks(
        context,
        ref,
        [item],
        task: task,
        isActive: () => mounted,
        onSelectionHide: () async {},
        onSelectionRestore: () {},
        onComplete: _onEmbeddedCoverChanged,
      );

  /// How many songs there are and how long they play, under the last one.
  Widget _mornyeSongsFooter(
    BuildContext context,
    List<UnifiedLibraryItem> songs,
  ) {
    final seconds = songs.fold(0, (sum, item) {
      final length = item.historyItem?.duration ?? item.localItem?.duration;
      return sum + (length ?? 0);
    });
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        MornyeSongMetrics.edge,
        18,
        MornyeSongMetrics.edge,
        8,
      ),
      child: Text(
        seconds < 60
            ? l10n.queueTrackCount(songs.length)
            : l10n.albumFooterLength(songs.length, (seconds / 60).round()),
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          fontSize: 14,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  /// [content] with the letters at its edge, which show once the page's own
  /// controls have scrolled away.
  Widget _mornyeSongsScroller(BuildContext context, Widget content) {
    if (_sortMode != 'a-z') {
      return _libraryPageScroller(
        labelAt: (fraction) {
          final songs = _openSongs.songs;
          if (songs.isEmpty) return null;
          final at = (fraction * (songs.length - 1)).round();
          return _trackSectionLabel(context, songs[at]);
        },
        child: content,
      );
    }
    final padding = MediaQuery.paddingOf(context);
    return Stack(
      children: [
        NotificationListener<ScrollUpdateNotification>(
          onNotification: (notification) {
            if (notification.depth == 0) {
              if (notification.dragDetails != null) _songLetterWanted = null;
              _syncSongIndex();
            }
            return false;
          },
          child: content,
        ),
        PositionedDirectional(
          end: 0,
          top: padding.top + kToolbarHeight + 8,
          bottom: padding.bottom + 8,
          child: ValueListenableBuilder<bool>(
            valueListenable: _songIndexShown,
            builder: (context, shown, child) {
              final visible = shown && !_isSelectionMode;
              return IgnorePointer(
                ignoring: !visible,
                child: AnimatedOpacity(
                  opacity: visible ? 1 : 0,
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : MornyeMotion.effects.duration,
                  child: child,
                ),
              );
            },
            child: MornyeLetterIndex(
              onLetter: _goToLetter,
              onCancel: () => _songLetterWanted = null,
            ),
          ),
        ),
      ],
    );
  }

  /// The songs' own sliver and the position it scrolls in.
  (RenderSliver, ScrollPosition)? get _songSliver {
    final context = _songListKey.currentContext;
    final sliver = context?.findRenderObject();
    if (context == null || sliver is! RenderSliver || !sliver.attached) {
      return null;
    }
    final position = Scrollable.maybeOf(context)?.position;
    return position == null || !position.hasContentDimensions
        ? null
        : (sliver, position);
  }

  double get _songsPinned => MediaQuery.paddingOf(context).top + kToolbarHeight;

  void _syncSongIndex() {
    final at = _songSliver;
    if (at == null) return;
    final (sliver, position) = at;
    _songIndexShown.value =
        position.pixels >=
        sliver.constraints.precedingScrollExtent - _songsPinned - 8;
  }

  /// Shows the songs under [letter], or under the next that has some. A
  /// letter past the songs read so far has them read first.
  Future<void> _goToLetter(String letter) async {
    // A finger can come back to the loaded songs before a page requested
    // further down the index has arrived.
    if (_jumpToLetter(letter, last: !_openPage.hasMore)) {
      _songLetterWanted = null;
      return;
    }
    _songLetterWanted = letter;
    if (_songLetterReading) return;
    _songLetterReading = true;
    try {
      while (mounted && _songLetterWanted != null) {
        final before = _openSongs.songs.length;
        await _loadNextPage('all', () => _pager.turnPage('all'));
        if (!mounted || _songLetterWanted == null) return;
        await WidgetsBinding.instance.endOfFrame;
        final wanted = _songLetterWanted;
        if (!mounted || wanted == null) return;
        if (_isSelectionMode || _sortMode != 'a-z') {
          _songLetterWanted = null;
          return;
        }
        // Even if the page was empty, use the latest request.
        final last = !_openPage.hasMore || _openSongs.songs.length <= before;
        if (_jumpToLetter(wanted, last: last)) {
          _songLetterWanted = null;
        }
      }
    } finally {
      _songLetterReading = false;
    }
  }

  /// False while the songs of [letter] may still be unread. [last] says
  /// that there are no more.
  bool _jumpToLetter(String letter, {required bool last}) {
    final at = _songSliver;
    final layout = _songLayout;
    if (at == null || layout == null || !mounted) return true;
    final sections = _cachedTrackSections;
    if (sections.length != layout.starts.length || sections.isEmpty) {
      return true;
    }
    bool named(String label) => MornyeLetterIndex.letters.contains(label);
    int? target;
    if (letter == '#') {
      // Digits lead the list. Other scripts follow Z.
      target = sections.first.label == '#' ? 0 : null;
      if (target == null) {
        final other = sections.lastIndexWhere((s) => named(s.label)) + 1;
        if (other == sections.length && !last) return false;
        target = other.clamp(0, sections.length - 1);
      }
    } else {
      final found = sections.indexWhere(
        (section) =>
            section.label != '#' && section.label.compareTo(letter) >= 0,
      );
      if (found < 0 && !last) return false;
      target = found < 0 ? sections.length - 1 : found;
    }
    final (sliver, position) = at;
    position.jumpTo(
      (sliver.constraints.precedingScrollExtent +
              layout.offsetOfLetter(target) -
              _songsPinned)
          .clamp(position.minScrollExtent, position.maxScrollExtent),
    );
    return true;
  }
}

/// A song's menu, whose Edit File row turns to a second page of the tools
/// that change the file.
class _MornyeSongMenu extends ConsumerStatefulWidget {
  const _MornyeSongMenu({
    required this.item,
    required this.actions,
    required this.onSelect,
    required this.onTask,
    required this.onReplayGain,
    required this.onArtist,
  });

  final UnifiedLibraryItem item;

  /// What every menu of a Library song offers, without its places.
  final List<ContextMenuAction> actions;
  final VoidCallback onSelect;
  final ValueChanged<ReEnrichTask> onTask;
  final void Function({required bool remove}) onReplayGain;
  final VoidCallback? onArtist;

  @override
  ConsumerState<_MornyeSongMenu> createState() => _MornyeSongMenuState();
}

class _MornyeSongMenuState extends ConsumerState<_MornyeSongMenu> {
  bool _file = false;

  MornyeMenuAction _row(
    IconData icon,
    String label,
    VoidCallback? run, {
    String? subtitle,
    bool selected = false,
    bool destructive = false,
  }) => MornyeMenuAction(
    icon: mornyeIconFor(icon),
    label: label,
    subtitle: subtitle,
    selected: selected,
    destructive: destructive,
    onPressed: run == null
        ? null
        : () {
            Navigator.of(context).pop();
            run();
          },
  );

  MornyeMenuAction _of(
    ContextMenuAction action, {
    String? label,
    String? subtitle,
  }) => _row(
    action.icon,
    label ?? action.label,
    action.onSelected,
    subtitle: subtitle,
    selected: action.checked,
    destructive: action.destructive,
  );

  ContextMenuAction? _kind(MenuKind kind) =>
      widget.actions.where((action) => action.kind == kind).firstOrNull;

  @override
  Widget build(BuildContext context) => _file ? _filePage() : _firstPage();

  Widget _firstPage() {
    final l10n = context.l10n;
    final song = widget.item;
    final details = widget.actions
        .where((action) => action.icon == Icons.info_outline)
        .firstOrNull;
    final (love, playlist, share, album) = (
      _kind(MenuKind.love),
      _kind(MenuKind.addToPlaylist),
      _kind(MenuKind.share),
      _kind(MenuKind.album),
    );
    return MornyeContextMenu(
      dense: true,
      resizes: true,
      quickActions: [
        if (love != null) _of(love),
        if (playlist != null) _of(playlist, label: l10n.collectionPlaylist),
        if (share != null) _of(share),
      ],
      groups: [
        [
          for (final kind in const [MenuKind.playNext, MenuKind.addToQueue])
            if (_kind(kind) case final action?) _of(action),
        ],
        [
          if (album != null && album.short != null)
            _of(album, subtitle: album.short),
          if (widget.onArtist case final open?)
            _row(
              CupertinoIcons.music_mic,
              l10n.mornyeGoToArtist,
              open,
              subtitle: song.artistName,
            ),
          if (details != null) _of(details, label: l10n.errorStateDetails),
          MornyeMenuAction(
            icon: CupertinoIcons.slider_horizontal_3,
            label: l10n.mornyeEditFile,
            disclosure: true,
            onPressed: () => setState(() => _file = true),
          ),
        ],
        [
          _row(
            CupertinoIcons.checkmark_circle,
            l10n.mornyeSelectSong,
            widget.onSelect,
          ),
        ],
        [
          for (final action in widget.actions)
            if (action.destructive) _of(action, label: l10n.dialogDelete),
        ],
      ],
    );
  }

  /// Everything the first page leaves out.
  Widget _filePage() {
    final l10n = context.l10n;
    const first = {
      MenuKind.play,
      MenuKind.playNext,
      MenuKind.addToQueue,
      MenuKind.addToPlaylist,
      MenuKind.love,
      MenuKind.share,
      MenuKind.album,
      MenuKind.artist,
    };
    final rest = [
      for (final action in widget.actions)
        if (!first.contains(action.kind) &&
            !action.destructive &&
            action.icon != Icons.info_outline)
          action,
    ];
    bool tool(ContextMenuAction action) => const {
      MenuKind.findDetails,
      MenuKind.convert,
      MenuKind.hostedTool,
    }.contains(action.kind);
    return MornyeContextMenu(
      dense: true,
      resizes: true,
      groups: [
        [
          MornyeMenuAction(
            icon: CupertinoIcons.chevron_back,
            label: l10n.mornyeEditFile,
            onPressed: () => setState(() => _file = false),
          ),
        ],
        [
          _row(
            Icons.edit_outlined,
            l10n.selectionEditDetails,
            () => widget.onTask(ReEnrichTask.editDetails),
          ),
          _row(
            Icons.lyrics_outlined,
            l10n.selectionFindLyrics,
            () => widget.onTask(ReEnrichTask.findLyrics),
          ),
          for (final action in rest)
            if (tool(action))
              _of(
                action,
                label: action.kind == MenuKind.convert
                    ? l10n.trackConvertFormat
                    : plainSelectionLabel(action.label, 1),
              ),
          _row(
            Icons.graphic_eq,
            l10n.trackReplayGain,
            () => widget.onReplayGain(remove: false),
          ),
          _row(
            Icons.volume_off_outlined,
            l10n.trackRemoveReplayGain,
            () => widget.onReplayGain(remove: true),
          ),
        ],
        [
          for (final action in rest)
            if (!tool(action)) _of(action),
        ],
      ],
    );
  }
}
