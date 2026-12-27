part of 'queue_tab.dart';

class _QueueItemSliverRow extends ConsumerStatefulWidget {
  final String itemId;
  final ColorScheme colorScheme;
  final Widget Function(BuildContext, DownloadItem, ColorScheme) itemBuilder;

  const _QueueItemSliverRow({
    super.key,
    required this.itemId,
    required this.colorScheme,
    required this.itemBuilder,
  });

  @override
  ConsumerState<_QueueItemSliverRow> createState() =>
      _QueueItemSliverRowState();
}

class _QueueItemSliverRowState extends ConsumerState<_QueueItemSliverRow> {
  /// What the row last showed, which a Material row removed from the queue
  /// keeps while it closes up.
  DownloadItem? _shown;
  (_QueueItemSliverRow, Object, bool)? _transfer;
  late Widget _row;
  bool _confirming = false;

  static const _dismissKeys = [
    SingleActivator(LogicalKeyboardKey.delete, includeRepeats: false),
    SingleActivator(LogicalKeyboardKey.backspace, includeRepeats: false),
  ];

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (!_dismissKeys.any(
      (key) => key.accepts(event, HardwareKeyboard.instance),
    )) {
      return KeyEventResult.ignored;
    }
    if (!_confirming) unawaited(_dismiss());
    return KeyEventResult.handled;
  }

  Future<void> _dismiss() async {
    final id = widget.itemId;
    final item = ref.read(downloadQueueLookupProvider).byItemId[id];
    if (item == null) return;
    if (_downloadNeedsConfirmation(item)) {
      _confirming = true;
      try {
        if (await _confirmCancelDownload(context, item) != true) return;
      } finally {
        _confirming = false;
      }
      // The download may finish or be replaced while its dialog is open.
      if (!mounted || widget.itemId != id) return;
      final current = ref.read(downloadQueueLookupProvider).byItemId[id];
      if (current == null ||
          current.createdAt != item.createdAt ||
          current.operationSeed != item.operationSeed ||
          !_downloadNeedsConfirmation(current)) {
        return;
      }
    }
    ref.read(downloadQueueProvider.notifier).dismissItem(id);
  }

  @override
  Widget build(BuildContext context) {
    final itemId = widget.itemId;
    final live = ref.watch(
      downloadQueueLookupProvider.select((lookup) => lookup.byItemId[itemId]),
    );
    final item =
        live ??
        (materialRefreshedLayout(context) && _shown?.id == itemId
            ? _shown
            : null);
    _shown = item;
    if (item == null) {
      return const SizedBox.shrink();
    }

    final checking =
        live != null &&
        item.status == DownloadStatus.downloading &&
        ref.watch(
          downloadQueueProvider.select(
            (queue) => queue.isCheckingSession(item),
          ),
        );
    // The title, cover, menu and stop button stay put through progress ticks.
    // Keep the builder below the scope so theme and locale changes still
    // reach it, and renew it when the ring switches to a known percentage.
    final transfer = item.status == DownloadStatus.downloading
        ? (widget, item.track, item.progress > 0)
        : null;
    if (transfer == null || _transfer != transfer) {
      _transfer = transfer;
      _row = Builder(
        builder: (context) =>
            widget.itemBuilder(context, item, widget.colorScheme),
      );
      if (isDesktopPlatform) {
        _row = Focus(
          key: ValueKey(itemId),
          onKeyEvent: _handleKey,
          child: _row,
        );
      }
    }
    final child = SmoothedProgressScope(
      value: item.progress,
      animate: _shouldAnimateDownloadProgress(context, item),
      child: _DownloadStatusData(item: item, child: _row),
    );
    if (!checking) return RepaintBoundary(child: child);
    return RepaintBoundary(
      child: Stack(
        children: [
          child,
          Positioned(
            left: 16,
            right: 16,
            bottom: 0,
            child: IgnorePointer(
              child: AppProgressIndicator.linear(
                semanticsLabel: context.l10n.queueCheckingDownloadSession,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Speed and preparation can change without moving the progress ring.
class _DownloadStatusData extends InheritedWidget {
  const _DownloadStatusData({required this.item, required super.child});

  final DownloadItem item;

  @override
  bool updateShouldNotify(_DownloadStatusData oldWidget) {
    final old = oldWidget.item;
    return old.speedMBps != item.speedMBps ||
        old.bytesTotal != item.bytesTotal ||
        (item.bytesTotal <= 0 && old.bytesReceived != item.bytesReceived) ||
        old.preparationStage != item.preparationStage ||
        old.error != item.error;
  }
}

enum _CollectionEntryType { wishlist, loved, favoriteArtists, playlist }

class _CollectionEntry {
  final _CollectionEntryType type;
  final int playlistIndex;

  const _CollectionEntry._(this.type, [this.playlistIndex = -1]);

  static const wishlist = _CollectionEntry._(_CollectionEntryType.wishlist);
  static const loved = _CollectionEntry._(_CollectionEntryType.loved);
  static const favoriteArtists = _CollectionEntry._(
    _CollectionEntryType.favoriteArtists,
  );
  static _CollectionEntry playlist(int index) =>
      _CollectionEntry._(_CollectionEntryType.playlist, index);
}

/// Library page switcher on Material: primary tabs, since the pages are
/// views of one collection rather than filters. Counts trail each label.
/// A phone shows a scrolling row of pills instead ([pills]), bound to the
/// same [TabController], which follows [pager] while it is swiped.
class _LibraryPageTabs extends StatefulWidget {
  const _LibraryPageTabs({
    required this.tabs,
    required this.selectedIndex,
    required this.onSelected,
    this.pills = false,
    this.pager,
    this.pillInset = 0,
  });

  /// Label and item count per page; a null count is hidden. Pills show no
  /// counts: the open page's number stands beside the Library's title.
  final List<(String, int?)> tabs;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final bool pills;

  /// The pages' pager, which the pills follow during a swipe.
  final PageController? pager;

  /// Start and end padding of the pill row, which itself reaches the
  /// screen edges.
  final double pillInset;

  @override
  State<_LibraryPageTabs> createState() => _LibraryPageTabsState();
}

class _LibraryPageTabsState extends State<_LibraryPageTabs>
    with SingleTickerProviderStateMixin {
  late final TabController _controller = TabController(
    length: widget.tabs.length,
    initialIndex: widget.selectedIndex,
    vsync: this,
  );
  late List<GlobalKey> _pillKeys = _newPillKeys();
  final _pillScroll = ScrollController();
  late int _shownIndex;

  List<GlobalKey> _newPillKeys() => [
    for (var i = 0; i < widget.tabs.length; i++) GlobalKey(),
  ];

  @override
  void initState() {
    super.initState();
    // The strip opens at this one.
    _shownIndex = widget.pills ? widget.selectedIndex : -1;
    _controller.addListener(_revealSelectedPill);
    if (widget.pills) widget.pager?.addListener(_followPager);
  }

  @override
  void didUpdateWidget(covariant _LibraryPageTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pager != widget.pager || oldWidget.pills != widget.pills) {
      if (oldWidget.pills) oldWidget.pager?.removeListener(_followPager);
      if (widget.pills) widget.pager?.addListener(_followPager);
    }
    if (oldWidget.tabs.length != widget.tabs.length) {
      _pillKeys = _newPillKeys();
    }
    if (widget.selectedIndex != _controller.index) {
      final page = _pagerPage();
      if (widget.pills &&
          !_controller.indexIsChanging &&
          page != null &&
          (page - widget.selectedIndex).abs() < 1) {
        // A swipe crossed into the page: the pills keep following it.
        _controller.index = widget.selectedIndex;
        _controller.offset = (page - widget.selectedIndex).clamp(-1.0, 1.0);
        return;
      }
      if (widget.pills) {
        // A picked page fades in past no other, so the two pills crossfade
        // (LibraryPill eases the jump) and the pills between stay as they are.
        _controller.index = widget.selectedIndex;
        return;
      }
      final motion = AppMotion.spatial(
        context,
        const AppMotionSpec(Duration.zero, Curves.linear),
        mornye: MornyeMotion.standard,
      );
      _controller.animateTo(
        widget.selectedIndex,
        duration: motion.duration,
        curve: motion.curve,
      );
    }
  }

  @override
  void dispose() {
    if (widget.pills) widget.pager?.removeListener(_followPager);
    _controller.dispose();
    _pillScroll.dispose();
    super.dispose();
  }

  /// The pager's fractional page, or null while it has no single position.
  double? _pagerPage() {
    final pager = widget.pager;
    if (pager == null || !pager.hasClients || pager.positions.length != 1) {
      return null;
    }
    final position = pager.position;
    if (!position.hasContentDimensions || !position.hasPixels) return null;
    return pager.page;
  }

  /// Moves the selection between two pills as the pages slide, as a
  /// [TabBarView] drives its tabs.
  void _followPager() {
    if (_controller.indexIsChanging) return;
    final page = _pagerPage();
    if (page == null) return;
    final offset = page - _controller.index;
    if (offset.abs() > 1) return;
    _controller.offset = offset;
  }

  /// Scrolls the selected pill toward the middle of the row once the
  /// selection changes, after the frame that lays it out.
  void _revealSelectedPill() {
    if (!widget.pills || _controller.index == _shownIndex) return;
    _shownIndex = _controller.index;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !_pillScroll.hasClients ||
          _shownIndex >= _pillKeys.length) {
        return;
      }
      final pill = _pillKeys[_shownIndex].currentContext?.findRenderObject();
      if (pill == null || !pill.attached) return;
      final viewport = RenderAbstractViewport.maybeOf(pill);
      if (viewport == null) return;
      // Only the pill row scrolls, never the page around it.
      final position = _pillScroll.position;
      final target = viewport
          .getOffsetToReveal(pill, 0.5)
          .offset
          .clamp(position.minScrollExtent, position.maxScrollExtent);
      final motion = AppMotion.spatial(
        context,
        const AppMotionSpec(Duration.zero, Curves.linear),
      );
      if (motion.duration == Duration.zero) {
        position.jumpTo(target);
      } else {
        position.animateTo(
          target,
          duration: motion.duration,
          curve: motion.curve,
        );
      }
    });
  }

  Widget _buildPills(BuildContext context) {
    final animation = _controller.animation!;
    Widget pill(int index, double selection) {
      final child = KeyedSubtree(
        key: _pillKeys[index],
        child: LibraryPill(
          key: ValueKey('library-page-pill-$index'),
          label: widget.tabs[index].$1,
          selection: selection,
          selected: _controller.index == index,
          onTap: () => widget.onSelected(index),
        ),
      );
      // A wrapped pill takes its label's width, as in the scrolling row.
      return isDesktopPlatform ? UnconstrainedBox(child: child) : child;
    }

    // A swipe only changes the two pills it crosses. Reuse the others
    // until the parent rebuilds, e.g. with new labels.
    final idle = List<Widget?>.filled(widget.tabs.length, null);
    Widget pillAt(int index, double page) {
      final selection = (1 - (page - index).abs()).clamp(0.0, 1.0);
      if (selection == 0 && _controller.index != index) {
        return idle[index] ??= pill(index, 0);
      }
      return pill(index, selection);
    }

    final pills = AppChoiceChipGroup(
      child: AnimatedBuilder(
        animation: animation,
        builder: (context, _) {
          final page = animation.value;
          final children = [
            for (var i = 0; i < idle.length; i++) pillAt(i, page),
          ];
          return isDesktopPlatform
              ? Wrap(children: children)
              : Row(children: children);
        },
      ),
    );
    // Pills carry 4dp of their gap on each side.
    final padding = EdgeInsets.symmetric(horizontal: widget.pillInset - 4);
    // A mouse cannot swipe a clipped row, so a computer wraps the pages
    // onto view, as Search's filters do.
    if (isDesktopPlatform) {
      return Padding(
        key: const ValueKey('library-page-pills'),
        padding: padding,
        child: pills,
      );
    }
    return OpensAt(
      controller: _pillScroll,
      item: () =>
          _pillKeys[_controller.index].currentContext?.findRenderObject(),
      child: SingleChildScrollView(
        key: const ValueKey('library-page-pills'),
        controller: _pillScroll,
        scrollDirection: Axis.horizontal,
        padding: padding,
        child: pills,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.pills) return _buildPills(context);
    // Inherits the tab's label color, so the count follows the selection.
    const countStyle = TextStyle(fontWeight: FontWeight.w400);
    return TabBar(
      controller: _controller,
      isScrollable: true,
      tabAlignment: TabAlignment.start,
      onTap: widget.onSelected,
      tabs: [
        for (final (label, count) in widget.tabs)
          Tab(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(label),
                if (count != null) ...[
                  const SizedBox(width: 6),
                  Text('$count', style: countStyle),
                ],
              ],
            ),
          ),
      ],
    );
  }
}
