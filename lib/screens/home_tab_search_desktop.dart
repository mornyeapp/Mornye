// ignore_for_file: invalid_use_of_protected_member
part of 'home_tab.dart';

/// Search on a Mornye computer: flat rows, a song table and 15 pt headings,
/// as the matched Home shelves and Library pages set them.
extension _HomeTabSearchDesktopUI on _HomeTabState {
  /// [count] flat rows from [row], filled across as many columns as fit.
  Widget _buildSearchDesktopRows(
    int count,
    Widget Function(BuildContext context, int index) row, {
    Key? key,
  }) {
    final edge = searchCoverEdge(context);
    final height = MediaQuery.textScalerOf(
      context,
    ).scale(searchDesktopRowHeight);
    return SliverPadding(
      key: key,
      padding: EdgeInsetsDirectional.fromSTEB(edge, 0, edge, 8),
      sliver: SliverLayoutInfoBuilder<double>(
        select: (constraints) => constraints.crossAxisExtent,
        builder: (context, width) => SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: searchDesktopRowColumns(width),
            crossAxisSpacing: searchDesktopRowGap,
            mainAxisExtent: height,
          ),
          itemCount: count,
          itemBuilder: row,
        ),
      ),
    );
  }

  /// [count] tiles from [tile] in one row that scrolls sideways, each as wide
  /// as a Top Results column, with arrows for a mouse.
  Widget _buildSearchDesktopTileShelf(
    int count,
    Widget Function(BuildContext context, int index) tile, {
    Key? key,
  }) {
    final edge = searchCoverEdge(context);
    final height = MediaQuery.textScalerOf(
      context,
    ).scale(searchDesktopRecentHeight);
    return SliverPadding(
      key: key,
      padding: const EdgeInsets.only(bottom: 8),
      sliver: SliverToBoxAdapter(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final content = constraints.maxWidth - 2 * edge;
            final columns = searchTopResultColumns(content);
            final width = (content - searchCoverGap * (columns - 1)) / columns;
            return SizedBox(
              height: height,
              child: DesktopScrollArrows(
                builder: (context, controller) => ListView.separated(
                  controller: controller,
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.symmetric(horizontal: edge),
                  itemCount: count,
                  separatorBuilder: (_, _) =>
                      const SizedBox(width: searchCoverGap),
                  itemBuilder: (context, index) =>
                      SizedBox(width: width, child: tile(context, index)),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// An album, playlist or artist as a flat row: a click opens it, the
  /// More button and a right click offer Open and Save Cover Art.
  Widget _searchDesktopCollectionRow(
    Track item, {
    required Key key,
    required VoidCallback onOpen,
    String? kindLabel,
  }) {
    final l10n = context.l10n;
    final hasCover = item.coverUrl?.isNotEmpty == true;
    final subtitle = _CollectionItemWidget.subtitleOf(context, item);
    return _SearchDesktopRow(
      key: key,
      artwork: _SearchDesktopArtwork(
        url: item.coverUrl,
        icon: item.isArtistItem
            ? Icons.person
            : item.isPlaylistItem
            ? Icons.playlist_play
            : Icons.album,
      ),
      round: item.isArtistItem,
      title: item.name,
      explicit: item.explicit == true,
      subtitle: kindLabel == null
          ? subtitle
          : item.artistName.isEmpty
          ? kindLabel
          : '$kindLabel · ${item.artistName}',
      onTap: onOpen,
      onMenu: (anchor) => showMornyeContextMenu<void>(
        context: context,
        anchor: anchor,
        builder: (menuContext) => MornyeContextMenu(
          dense: true,
          groups: [
            [
              MornyeMenuAction(
                icon: null,
                label: l10n.desktopMenuOpen,
                onPressed: () {
                  Navigator.pop(menuContext);
                  onOpen();
                },
              ),
              if (hasCover)
                MornyeMenuAction(
                  icon: null,
                  label: l10n.trackSaveCoverArt,
                  onPressed: () {
                    Navigator.pop(menuContext);
                    _saveSearchResultCover(item);
                  },
                ),
            ],
          ],
        ),
      ),
    );
  }

  /// The songs as the desktop song table: a click does what a tap on the
  /// phone row does, a right click opens the song's options.
  Widget _buildSearchDesktopSongTable({
    required WidgetRef resultsRef,
    required List<Track> tracks,
    required List<int> indexes,
    required bool showLocalLibraryIndicator,
  }) {
    _historySnapshot.update(tracks);
    final existing = resultsRef.watch(
      downloadHistoryVisibleBatchExistsProvider(_historySnapshot.request),
    );
    final history = _historySnapshot.lookupKeys.map(existing.contains).toList();
    // Result ids can repeat; the result index keeps each row unique.
    final ids = [
      for (var i = 0; i < tracks.length; i++) '${tracks[i].id}#${indexes[i]}',
    ];
    return SliverPadding(
      padding: EdgeInsets.symmetric(
        horizontal: searchCoverEdge(context) - wideListInset(context) - 8,
      ),
      sliver: TrackListTable(
        tracks: tracks,
        ids: ids,
        isInHistory: history,
        selectedIds: _searchSelectedIds,
        numbered: false,
        showArtwork: true,
        showAlbum: true,
        showPreview: true,
        onSelect: (id, kind, orderedIds) => setState(() {
          _searchSelectionAnchor = applyDesktopClickTo(
            _searchSelectedIds,
            target: id,
            kind: kind,
            orderedIds: orderedIds,
            anchor: _searchSelectionAnchor,
          );
        }),
        onSaveCover: (index) => _saveSearchResultCover(tracks[index]),
        onActivate: (index) {
          final track = tracks[index];
          final isQueued = ref
              .read(downloadQueueLookupProvider)
              .byTrackId
              .containsKey(track.id);
          final isInLocalLibrary =
              showLocalLibraryIndicator &&
              ref
                  .read(localLibraryProvider)
                  .existsInLibrary(
                    isrc: track.isrc,
                    trackName: track.name,
                    artistName: track.artistName,
                  );
          _TrackItemWithStatus.activate(
            context,
            ref,
            track,
            isQueued: isQueued,
            isInHistory: history[index],
            isInLocalLibrary: isInLocalLibrary,
            onDownload: ({bool forceQualityPicker = false}) => _downloadTrack(
              indexes[index],
              forceQualityPicker: forceQualityPicker,
            ),
          );
        },
      ),
    );
  }

  /// The sort orders as a compact menu under [anchorContext], in place of
  /// the phone's sheet.
  Future<void> _showSearchSortMenu(BuildContext anchorContext) async {
    final selected = await showMornyeContextMenu<HomeSearchSortOption>(
      context: anchorContext,
      builder: (menuContext) => MornyeContextMenu(
        dense: true,
        groups: [
          [
            for (final option in HomeSearchSortOption.values)
              MornyeMenuAction(
                icon: null,
                label: _sortOptionLabel(option),
                selected: _searchSortOption == option,
                onPressed: () => Navigator.pop(menuContext, option),
              ),
          ],
        ],
      ),
    );
    if (selected != null && mounted && selected != _searchSortOption) {
      setState(() => _searchSortOption = selected);
    }
  }
}

/// A result section's 15 pt heading on a Mornye computer; with [onShowAll]
/// the title and a 16 pt chevron open the section's complete results.
class _SearchDesktopHeading extends StatelessWidget {
  const _SearchDesktopHeading({
    required this.title,
    this.onShowAll,
    this.trailing,
    this.semanticsLabel,
  });

  final String title;
  final VoidCallback? onShowAll;
  final Widget? trailing;

  /// Read for the show-all action, naming its section.
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final heading = Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.titleMedium?.copyWith(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: scheme.onSurface,
      ),
    );
    final onShowAll = this.onShowAll;
    final lead = onShowAll == null
        ? Semantics(header: true, child: heading)
        : Semantics(
            button: true,
            header: true,
            label: semanticsLabel ?? title,
            onTap: onShowAll,
            excludeSemantics: true,
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onShowAll,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 1,
                  children: [
                    Flexible(child: heading),
                    // The chevron spans the cap height.
                    AppIcon.adaptive(
                      Icons.chevron_right,
                      size: 16,
                      color: scheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          );
    final edge = searchCoverEdge(context);
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(edge, 20, edge, 10),
      child: SizedBox(
        height: 28,
        child: Row(
          children: [
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: lead,
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}

/// The lines under a result cover as Home captions its shelves: a 12 pt
/// title on a 15 pt line 7 pt under the cover, and a gray second line.
class _SearchCoverCaption extends StatelessWidget {
  const _SearchCoverCaption({
    required this.title,
    required this.subtitle,
    this.explicit = false,
    this.textAlign = TextAlign.start,
  });

  final String title;
  final String? subtitle;
  final bool explicit;
  final TextAlign textAlign;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final type = Theme.of(context).textTheme;
    final subtitle = this.subtitle;
    final centered = textAlign == TextAlign.center;
    return Column(
      crossAxisAlignment: centered
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        SizedBox(height: coverCaptionGap(context)),
        ExplicitMarkedTitle(
          title: title,
          explicit: explicit && !centered,
          style: coverCaptionStyle(
            context,
            type.labelLarge?.copyWith(
              color: scheme.onSurface,
              fontSize: 13,
              fontWeight: FontWeight.w400,
            ),
          ),
        ),
        if (subtitle != null)
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: textAlign,
            style: coverCaptionStyle(
              context,
              type.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                fontSize: 13,
              ),
            ),
          ),
      ],
    );
  }
}

/// A result cover, 34 pt unless [size] says otherwise, or a gray glyph on a
/// quiet square without one.
class _SearchDesktopArtwork extends StatelessWidget {
  const _SearchDesktopArtwork({
    required this.url,
    required this.icon,
    this.size = _SearchDesktopRow.artworkSize,
  });

  final String? url;
  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final placeholder = ColoredBox(
      color: scheme.onSurface.withValues(alpha: 0.08),
      child: Center(
        child: AppIcon.adaptive(icon, size: 15, color: scheme.onSurfaceVariant),
      ),
    );
    final url = this.url;
    return SizedBox.square(
      dimension: size,
      child: url == null || url.isEmpty
          ? placeholder
          : CachedCoverImage(
              imageUrl: url,
              fit: BoxFit.cover,
              placeholder: (_, _) => placeholder,
              errorWidget: (_, _, _) => placeholder,
            ),
    );
  }
}

/// A result as an Up Next row measures it: a 34 pt cover, a 13 pt title, an
/// 11 pt gray line, a rule under the text and More dots that take the
/// accent under the pointer. A click runs [onTap]; the dots and a right
/// click run [onMenu] with the point or button to open from.
class _SearchDesktopRow extends StatefulWidget {
  const _SearchDesktopRow({
    super.key,
    required this.artwork,
    required this.title,
    required this.subtitle,
    required this.onTap,
    required this.onMenu,
    this.round = false,
    this.explicit = false,
  });

  static const artworkSize = 34.0;
  static const _textStart = artworkSize + 12;

  final Widget artwork;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final ValueChanged<Rect> onMenu;

  /// Clips the cover round, for artists.
  final bool round;
  final bool explicit;

  @override
  State<_SearchDesktopRow> createState() => _SearchDesktopRowState();
}

class _SearchDesktopRowState extends State<_SearchDesktopRow> {
  final _moreKey = GlobalKey();
  bool _hovered = false;
  bool _pressed = false;

  void _openFromMore() {
    final box = _moreKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    widget.onMenu(box.localToGlobal(Offset.zero) & box.size);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final type = theme.textTheme;
    final cover = widget.round
        ? ClipOval(child: widget.artwork)
        : ClipPath(
            clipper: const ShapeBorderClipper(shape: MornyeSquircleBorder(4)),
            child: widget.artwork,
          );
    return Semantics(
      container: true,
      button: true,
      child: DesktopContextMenuRegion(
        onContextMenu: (position) => widget.onMenu(position & Size.zero),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => setState(() => _pressed = true),
            onTapUp: (_) => setState(() => _pressed = false),
            onTapCancel: () => setState(() => _pressed = false),
            onTap: widget.onTap,
            child: Stack(
              children: [
                PositionedDirectional(
                  start: _SearchDesktopRow._textStart,
                  end: 0,
                  bottom: 0,
                  height: 1,
                  child: ColoredBox(color: _homeDesktopRule(scheme)),
                ),
                Opacity(
                  opacity: _pressed ? 0.5 : 1,
                  child: Row(
                    children: [
                      cover,
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ExplicitMarkedTitle(
                              title: widget.title,
                              explicit: widget.explicit,
                              style: type.bodyMedium?.copyWith(
                                fontSize: 13,
                                height: 16 / 13,
                                letterSpacing: 0,
                                color: scheme.onSurface,
                              ),
                            ),
                            Text(
                              widget.subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: type.bodySmall?.copyWith(
                                fontSize: 11,
                                height: 14 / 11,
                                letterSpacing: 0,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 4),
                      _SearchDesktopMore(
                        key: _moreKey,
                        accent: _hovered,
                        onPressed: _openFromMore,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A result as a filled tile, as the reference app boxes Top Results and
/// Recently Searched: a 42 pt cover, a 15 pt title over a 13 pt gray line,
/// and More dots, or a chevron for what opens a page. A click or the
/// keyboard runs [onTap]; the dots and a right click run [onMenu].
class _SearchDesktopTile extends StatefulWidget {
  const _SearchDesktopTile({
    required this.artwork,
    required this.title,
    required this.subtitle,
    required this.onTap,
    required this.onMenu,
    this.round = false,
    this.explicit = false,
    this.chevron = false,
  });

  static const artworkSize = 42.0;
  static const _radius = 12.0;

  final Widget artwork;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final ValueChanged<Rect> onMenu;

  /// Clips the cover round, for artists.
  final bool round;
  final bool explicit;

  /// Ends in a chevron instead of the More dots.
  final bool chevron;

  @override
  State<_SearchDesktopTile> createState() => _SearchDesktopTileState();
}

class _SearchDesktopTileState extends State<_SearchDesktopTile> {
  final _moreKey = GlobalKey();
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  void _openFromMore() {
    final box = _moreKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    widget.onMenu(box.localToGlobal(Offset.zero) & box.size);
  }

  /// Opens the menu from the tile's trailing end, for the screen reader.
  void _openFromTile() {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    widget.onMenu(
      box.localToGlobal(box.size.centerRight(Offset.zero)) & Size.zero,
    );
  }

  void _press(bool pressed) {
    if (_pressed != pressed) setState(() => _pressed = pressed);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final type = theme.textTheme;
    final cover = widget.round
        ? ClipOval(child: widget.artwork)
        : ClipPath(
            clipper: const ShapeBorderClipper(shape: MornyeSquircleBorder(4)),
            child: widget.artwork,
          );
    // The chevron ends 10 pt from the edge, as the reference app sets it.
    final trailing = widget.chevron
        ? SizedBox(
            width: 22,
            height: 28,
            child: Center(
              child: AppIcon.adaptive(
                Icons.chevron_right,
                size: 14,
                color: scheme.onSurfaceVariant,
              ),
            ),
          )
        : _SearchDesktopMore(
            key: _moreKey,
            accent: _hovered,
            color: scheme.onSurface,
            onPressed: _openFromMore,
          );
    return Semantics(
      container: true,
      button: true,
      customSemanticsActions: widget.chevron
          ? {
              CustomSemanticsAction(
                label: MaterialLocalizations.of(context).moreButtonTooltip,
              ): _openFromTile,
            }
          : null,
      child: DesktopContextMenuRegion(
        onContextMenu: (position) => widget.onMenu(position & Size.zero),
        child: FocusableActionDetector(
          mouseCursor: SystemMouseCursors.click,
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                widget.onTap();
                return null;
              },
            ),
          },
          onShowHoverHighlight: (hovered) {
            if (_hovered != hovered) setState(() => _hovered = hovered);
          },
          onShowFocusHighlight: (focused) {
            if (_focused != focused) setState(() => _focused = focused);
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => _press(true),
            onTapUp: (_) => _press(false),
            onTapCancel: () => _press(false),
            onTap: widget.onTap,
            child: DecoratedBox(
              // The keyboard focus ring follows the tile's corners.
              position: DecorationPosition.foreground,
              decoration: ShapeDecoration(
                shape: RoundedSuperellipseBorder(
                  borderRadius: BorderRadius.circular(
                    _SearchDesktopTile._radius,
                  ),
                  side: _focused
                      ? BorderSide(color: scheme.primary, width: 2)
                      : BorderSide.none,
                ),
              ),
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  // A few steps lighter than the page, as the tablet cards.
                  color: scheme.onSurface.withValues(alpha: 0.08),
                  shape: const MornyeSquircleBorder(_SearchDesktopTile._radius),
                ),
                child: Opacity(
                  opacity: _pressed ? 0.5 : 1,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(start: 14),
                    child: Row(
                      children: [
                        cover,
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              ExplicitMarkedTitle(
                                title: widget.title,
                                explicit: widget.explicit,
                                style: type.bodyMedium?.copyWith(
                                  fontSize: 15,
                                  height: 18 / 15,
                                  letterSpacing: 0,
                                  color: scheme.onSurface,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                widget.subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: type.bodySmall?.copyWith(
                                  fontSize: 13,
                                  height: 16 / 13,
                                  letterSpacing: 0,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 4),
                        trailing,
                        const SizedBox(width: 2),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The More dots of a flat row: gray, the accent under the pointer, 28 pt to
/// press and no tooltip.
class _SearchDesktopMore extends StatelessWidget {
  const _SearchDesktopMore({
    super.key,
    required this.accent,
    required this.onPressed,
    this.color,
  });

  final bool accent;
  final VoidCallback onPressed;

  /// The dots away from the pointer; gray unless set.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: MaterialLocalizations.of(context).moreButtonTooltip,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: SizedBox.square(
          dimension: 28,
          child: Icon(
            CupertinoIcons.ellipsis,
            size: 17,
            color: accent ? scheme.primary : color ?? scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// A short centered gray notice on a Mornye computer: a 15 pt title, an
/// optional 13 pt line and the way on as a small capsule.
class _SearchDesktopNotice extends StatelessWidget {
  const _SearchDesktopNotice({
    super.key,
    required this.title,
    this.message,
    this.actionIcon,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? message;
  final IconData? actionIcon;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final type = Theme.of(context).textTheme;
    final message = this.message;
    final actionLabel = this.actionLabel;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            title,
            textAlign: TextAlign.center,
            style: type.bodyMedium?.copyWith(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              letterSpacing: 0,
              color: scheme.onSurfaceVariant,
            ),
          ),
          if (message != null) ...[
            const SizedBox(height: 4),
            Text(
              message,
              textAlign: TextAlign.center,
              style: type.bodySmall?.copyWith(
                fontSize: 13,
                letterSpacing: 0,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
          if (actionLabel != null) ...[
            const SizedBox(height: 14),
            HeaderFilledButton(
              icon: actionIcon ?? Icons.refresh,
              label: actionLabel,
              tonal: true,
              onPressed: onAction,
            ),
          ],
        ],
      ),
    );
  }
}

/// A small accent text action, as a Mornye computer sets Clear All: no
/// fill, and a press dims it.
class _SearchDesktopTextAction extends StatelessWidget {
  const _SearchDesktopTextAction({
    required this.label,
    required this.onPressed,
    this.color,
  });

  final String label;
  final VoidCallback onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return _HomeDesktopPress(
      onTap: onPressed,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Text(
          label,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            fontSize: 13,
            letterSpacing: 0,
            color: color ?? scheme.primary,
          ),
        ),
      ),
    );
  }
}
