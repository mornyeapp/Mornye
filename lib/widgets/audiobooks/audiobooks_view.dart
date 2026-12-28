import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/audiobook_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/screens/audiobooks/audiobook_folders_screen.dart';
import 'package:mornye/screens/audiobooks/audiobook_screen.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/app_refresh_indicator.dart';
import 'package:mornye/widgets/app_search_field.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/audiobooks/audiobook_add_folder.dart';
import 'package:mornye/widgets/audiobooks/audiobook_view_data.dart';
import 'package:mornye/widgets/audiobooks/audiobook_wall.dart';
import 'package:mornye/widgets/audiobooks/audiobook_widgets.dart';
import 'package:mornye/widgets/cover_caption.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/network_desktop_list.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/loaded_sliver_fade_in.dart' show fadeLoadedState;
import 'package:mornye/widgets/motion/fold_away.dart';
import 'package:mornye/widgets/radio/radio_common.dart'
    show
        MediaRowColumns,
        mediaRowCoverRadius,
        mediaRowCoverSize,
        mediaRowStyle,
        mediaSearchRowWidth,
        radioHeadingInset,
        radioPageInset;
import 'package:mornye/widgets/radio/radio_tab_toolbar.dart';
import 'package:mornye/widgets/header_toolbar_actions.dart';
import 'package:mornye/widgets/shelf_tile_ink.dart';
import 'package:mornye/widgets/sliver_layout_info_builder.dart';
import 'package:mornye/widgets/spoken/spoken_press.dart';
import 'package:mornye/widgets/track_card.dart';
import 'package:mornye/widgets/tv_navigation.dart';

/// Audiobooks: the books found in the listener's audiobook folders.
///
/// Without a folder it explains what one is and offers to add it. With
/// books it shows the ones started (Continue) above a grid of every book,
/// with a search field once there are more than a screenful.
class AudiobooksView extends ConsumerStatefulWidget {
  const AudiobooksView({super.key, this.showHeader = true});

  /// False inside the Material Library pager, which has its own header.
  final bool showHeader;

  @override
  ConsumerState<AudiobooksView> createState() => _AudiobooksViewState();
}

/// More books than this get the search field.
const _searchFrom = 12;

/// Started books shown under Continue; the rest stay in the grid.
const _continueLimit = 5;

class _AudiobooksViewState extends ConsumerState<AudiobooksView> {
  final _search = TextEditingController();
  String _query = '';

  /// Whether a Material phone shows a long shelf's filter.
  bool _searchOpen = false;

  /// Whether the filter shows over [count] books: on a long shelf, and while
  /// it still narrows one that got shorter.
  bool _searchShown(int count) => count > _searchFrom || _query.isNotEmpty;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _clearSearch() {
    _search.clear();
    setState(() => _query = '');
  }

  void _toggleSearch() {
    _clearSearch();
    setState(() => _searchOpen = !_searchOpen);
  }

  void _rescan() => unawaited(ref.read(audiobooksProvider.notifier).rescan());

  void _openFolders() =>
      pushPage<void>(context, (_) => const AudiobookFoldersScreen());

  void _add() => unawaited(addAudiobookFolder(context, ref));

  Future<void> _showSort(BuildContext button) {
    final current = ref.read(audiobookSortProvider);
    final sorts = ref.read(audiobookSortProvider.notifier);
    final l10n = button.l10n;
    ContextMenuAction choice(AudiobookSort sort, IconData icon, String label) =>
        ContextMenuAction(
          icon: icon,
          label: label,
          checked: sort == current,
          onSelected: () => sorts.select(sort),
        );
    return showHeaderMenu(
      button,
      choiceTitle: l10n.audiobookSort,
      groups: [
        [
          choice(
            AudiobookSort.recent,
            Icons.schedule,
            l10n.audiobookSortRecent,
          ),
          choice(
            AudiobookSort.title,
            Icons.sort_by_alpha,
            l10n.audiobookSortTitle,
          ),
          choice(
            AudiobookSort.author,
            Icons.person_outline,
            l10n.audiobookSortAuthor,
          ),
        ],
      ],
    );
  }

  /// The rows of the page's More menu. [withAdd] puts Add a folder in it,
  /// where no header button holds it.
  List<ContextMenuAction> _moreActions(
    BuildContext button, {
    required bool withAdd,
  }) {
    final l10n = button.l10n;
    final scanning = ref.read(audiobooksProvider).isScanning;
    return [
      ContextMenuAction(
        icon: Icons.sort,
        label: l10n.audiobookSort,
        kind: MenuKind.hostedValue,
        value: switch (ref.read(audiobookSortProvider)) {
          AudiobookSort.recent => l10n.audiobookSortRecent,
          AudiobookSort.title => l10n.audiobookSortTitle,
          AudiobookSort.author => l10n.audiobookSortAuthor,
        },
        onSelected: () => _showSort(button),
      ),
      if (withAdd)
        ContextMenuAction(
          icon: Icons.add,
          label: l10n.audiobookAddFolder,
          kind: MenuKind.hostedTool,
          onSelected: () => addAudiobookFolder(context, ref),
        ),
      ContextMenuAction(
        icon: Icons.refresh,
        label: l10n.audiobookRescan,
        onSelected: scanning ? null : _rescan,
      ),
      ContextMenuAction(
        icon: Icons.folder_outlined,
        label: l10n.audiobookFolders,
        onSelected: _openFolders,
      ),
    ];
  }

  Widget _moreButton({required bool withAdd}) => Builder(
    builder: (button) => HeaderCircleButton(
      icon: context.isMornye ? CupertinoIcons.ellipsis : Icons.more_horiz,
      tooltip: MaterialLocalizations.of(context).showMenuTooltip,
      onPressed: () => showHeaderMenu(
        button,
        subject: MenuSubject(
          title: context.l10n.audiobookTitle,
          icon: Icons.menu_book_outlined,
        ),
        groups: [_moreActions(button, withAdd: withAdd)],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final loaded = ref.watch(audiobooksProvider.select((s) => s.isLoaded));
    final hasFolders = ref.watch(
      audiobooksProvider.select((s) => s.folders.isNotEmpty),
    );
    final count = ref.watch(audiobooksProvider.select((s) => s.books.length));
    final scanning = ref.watch(audiobooksProvider.select((s) => s.isScanning));
    final inset = radioPageInset(context);
    final gutter = (context.isMornye ? 20.0 : context.tokens.gapLg) + inset;
    final desktop = context.isMornye && isDesktopPlatform;
    // The started books stand over the others, so both come in together.
    final started = count == 0
        ? null
        : ref.watch(
            audiobooksInProgressProvider.select(
              (s) => s.hasValue || s.hasError,
            ),
          );
    final loading = !loaded || started == false;
    final wall = isDesktopPlatform && (loading || (hasFolders && count > 0));

    final List<Widget> body;
    if (loading) {
      body = [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.only(top: context.tokens.gapMd),
            child: AudiobookGridSkeleton(gutter: gutter),
          ),
        ),
      ];
    } else if (!hasFolders) {
      body = [
        SliverFillRemaining(
          hasScrollBody: false,
          child: desktop
              ? NetworkDesktopNote(
                  message: context.l10n.audiobookEmptyTitle,
                  detail: context.l10n.audiobookEmptyMessage,
                  action: NetworkDesktopCapsule(
                    label: context.l10n.audiobookAddFolder,
                    prominent: true,
                    onPressed: _add,
                  ),
                )
              : EmptyState(
                  icon: audiobookIcon(mornye: context.isMornye),
                  title: context.l10n.audiobookEmptyTitle,
                  message: context.l10n.audiobookEmptyMessage,
                  action: ExpressiveButton(
                    onPressed: _add,
                    icon: const AppIcon.adaptive(Icons.add),
                    child: Text(context.l10n.audiobookAddFolder),
                  ),
                ),
        ),
      ];
    } else if (count == 0) {
      body = [
        if (scanning)
          SliverToBoxAdapter(child: AudiobookGridSkeleton(gutter: gutter))
        else
          SliverFillRemaining(
            hasScrollBody: false,
            child: desktop
                ? NetworkDesktopNote(
                    message: context.l10n.audiobookNoBooksTitle,
                    detail: context.l10n.audiobookNoBooksMessage,
                    action: NetworkDesktopCapsule(
                      label: context.l10n.audiobookRescan,
                      onPressed: _rescan,
                    ),
                  )
                : EmptyState(
                    icon: audiobookIcon(mornye: context.isMornye),
                    title: context.l10n.audiobookNoBooksTitle,
                    message: context.l10n.audiobookNoBooksMessage,
                    action: ExpressiveButton(
                      tonal: true,
                      onPressed: _rescan,
                      icon: const AppIcon.adaptive(Icons.refresh),
                      child: Text(context.l10n.audiobookRescan),
                    ),
                  ),
          ),
      ];
    } else {
      body = _bookSlivers(context, inset: inset, gutter: gutter, count: count);
    }

    // A computer's toolbar takes Add, More and a long shelf's filter. A
    // Material phone's title line holds More and a button for the filter.
    final phone = _onPhone(context);
    final tabHeader = radioTabHeader(
      context,
      buttons: !hasFolders
          ? const []
          : phone
          ? [
              if (loaded && _searchShown(count))
                RadioTabSearchButton(
                  open: _searchOpen,
                  label: context.l10n.audiobookSearchHint,
                  onPressed: _toggleSearch,
                ),
              _moreButton(withAdd: true),
            ]
          : context.isMornye
          ? [
              IconButton(
                tooltip: context.l10n.audiobookAddFolder,
                icon: const AppIcon.adaptive(Icons.add),
                onPressed: _add,
              ),
              RadioToolbarMoreButton(
                groups: (button) => [_moreActions(button, withAdd: false)],
              ),
            ]
          : [
              HeaderCircleButton(
                icon: Icons.add,
                tooltip: context.l10n.audiobookAddFolder,
                onPressed: _add,
              ),
              _moreButton(withAdd: false),
            ],
      search: loaded && _searchShown(count) ? _searchInput(context) : null,
    );
    final header = <Widget>[
      ...tabHeader,
      if (widget.showHeader)
        AppSliverHeader.page(
          title: context.l10n.audiobookTitle,
          actions: [
            if (hasFolders)
              HeaderToolbarGroup(
                children: [
                  HeaderCircleButton(
                    icon: Icons.add,
                    tooltip: context.l10n.audiobookAddFolder,
                    onPressed: _add,
                  ),
                  _moreButton(withAdd: false),
                ],
              ),
          ],
        ),
      AppRefreshIndicator.sliver(enabled: hasFolders),
    ];
    if (wall) {
      return AudiobookWall(
        loading: loading,
        header: [
          ...header,
          if (loaded && _searchShown(count) && !inRadioTabToolbar(context))
            _searchSliver(context, gutter),
        ],
        status: _StatusLine(inset: radioHeadingInset(context)),
        found: _query.trim().isEmpty
            ? null
            : filterAudiobooks(
                ref.watch(
                  audiobooksSortedProvider(ref.watch(audiobookSortProvider)),
                ),
                _query,
              ),
        onLeaveSearch: _clearSearch,
      );
    }
    final scrollView = CustomScrollView(
      key: const PageStorageKey('audiobooks'),
      keyboardDismissBehavior: searchedListKeyboard,
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        ...header,
        if (!widget.showHeader && hasFolders)
          SliverToBoxAdapter(
            child: materialRefreshedLayout(context)
                // The count under the title's 24; More ends on the page
                // margin, as the search row's buttons on the other pages.
                ? _PagerToolbar(
                    inset: radioHeadingInset(context),
                    endInset: gutter,
                    count: count,
                    more: tabHeader.isEmpty ? _moreButton(withAdd: true) : null,
                  )
                : _PagerToolbar(
                    inset: gutter,
                    // Mornye's More is a disc: its edge is the margin.
                    endInset: context.isMornye && !isDesktopPlatform
                        ? gutter
                        : null,
                    count: count,
                    more: tabHeader.isEmpty ? _moreButton(withAdd: true) : null,
                  ),
          ),
        if (loaded && hasFolders)
          SliverToBoxAdapter(child: _StatusLine(inset: gutter)),
        ...fadeLoadedState(
          context,
          body,
          loading: loading || (count == 0 && scanning),
          key: const ValueKey('audiobooks-state'),
          delayLoading: loading,
        ),
        const NavBarSliverSpacer(),
      ],
    );
    final closesSearch = phone && _searchOpen;
    return PopScope(
      canPop: !closesSearch,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && closesSearch) _toggleSearch();
      },
      child: AppRefreshIndicator(
        notificationPredicate: (notification) =>
            hasFolders && defaultScrollNotificationPredicate(notification),
        // The scan line shows the progress; the pull only starts it.
        onRefresh: () async => _rescan(),
        child: scrollView,
      ),
    );
  }

  /// Whether the page's tools stand on a Material phone's title line.
  bool _onPhone(BuildContext context) =>
      !widget.showHeader &&
      !isDesktopPlatform &&
      materialRefreshedLayout(context);

  /// The filter of a long shelf, short on a computer.
  Widget _searchInput(BuildContext context) => AppSearchField(
    controller: _search,
    hintText: context.l10n.audiobookSearchHint,
    clearTooltip: context.l10n.dialogClear,
    samplesBackdrop: false,
    compact:
        (context.isMornye && isDesktopPlatform) || inRadioTabToolbar(context),
    autofocus: _onPhone(context),
    onChanged: (value) => setState(() => _query = value),
    onClear: _clearSearch,
  );

  Widget _searchSliver(BuildContext context, double gutter) =>
      SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: gutter,
            vertical: context.tokens.gapSm,
          ),
          // A Mornye computer keeps the filter a short field at the start.
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: context.isMornye && isDesktopPlatform
                    ? 320
                    : double.infinity,
              ),
              child: mediaSearchRowWidth(context, _searchInput(context)),
            ),
          ),
        ),
      );

  /// The page of a phone, a tablet or a TV.
  List<Widget> _bookSlivers(
    BuildContext context, {
    required double inset,
    required double gutter,
    required int count,
  }) {
    final sort = ref.watch(audiobookSortProvider);
    final sorted = ref.watch(audiobooksSortedProvider(sort));
    final books = filterAudiobooks(sorted, _query);
    final started = _query.isEmpty
        ? (ref.watch(audiobooksInProgressProvider).value ?? const [])
        : const <({Audiobook book, AudiobookProgress progress})>[];
    final shown = started.take(_continueLimit).toList(growable: false);
    final tokens = context.tokens;
    return [
      if (_onPhone(context)
          ? _searchOpen
          : _searchShown(count) && !inRadioTabToolbar(context))
        _searchSliver(context, gutter),
      if (shown.isNotEmpty) ...[
        SliverToBoxAdapter(
          child: AudiobookSectionTitle(
            title: context.l10n.audiobookContinueShelf,
            inset: inset,
          ),
        ),
        // Two columns from a wide pane, as the Radio tab's other runs.
        MediaRowColumns(
          inset: inset,
          count: shown.length,
          itemKey: (index) =>
              ValueKey('audiobook-continue:${shown[index].book.id}'),
          itemBuilder: (context, index) => _ContinueRow(
            book: shown[index].book,
            progress: shown[index].progress,
          ),
        ),
        SliverToBoxAdapter(
          child: AudiobookSectionTitle(
            title: context.l10n.audiobookAllBooks,
            inset: inset,
          ),
        ),
      ] else
        SliverToBoxAdapter(child: SizedBox(height: tokens.gapMd)),
      if (books.isEmpty && materialRefreshedLayout(context))
        // As the podcast search, where the books would have been.
        SliverToBoxAdapter(
          child: EmptyState(
            icon: Icons.search_off,
            title: context.l10n.audiobookSearchEmpty,
          ),
        )
      else if (books.isEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.all(tokens.gapXl),
            child: Text(
              context.l10n.audiobookSearchEmpty,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        )
      else
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: gutter),
          sliver: SliverLayoutInfoBuilder(
            select: (constraints) => constraints.crossAxisExtent,
            builder: (context, width) {
              final grid = audiobookGridGeometry(context, width);
              return SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: grid.columns,
                  crossAxisSpacing: grid.spacing,
                  mainAxisSpacing: 16,
                  mainAxisExtent:
                      grid.extent + audiobookGridTextHeight(context),
                ),
                itemCount: books.length,
                itemBuilder: (context, index) => _BookTile(
                  key: ValueKey('audiobook:${books[index].id}'),
                  book: books[index],
                  size: grid.extent,
                ),
              );
            },
          ),
        ),
    ];
  }
}

/// Opens [book]'s page.
void _openBook(BuildContext context, Audiobook book) =>
    pushPage<void>(context, (_) => AudiobookScreen(bookId: book.id));

/// The menu of a book in the grid, under Continue or on Home.
Future<void> showAudiobookMenu(
  BuildContext context,
  WidgetRef ref,
  Audiobook book,
  Offset position,
) async {
  final progress = ref.read(audiobookProgressProvider(book.id)).value;
  final l10n = context.l10n;
  final actions = ref.read(audiobookActionsProvider);
  final finished = progress?.finished ?? false;
  await showContextMenu(
    context,
    position: position,
    title: book.title,
    subtitle: book.author,
    subject: MenuSubject(
      title: book.title,
      subtitle: book.author,
      art: book.coverPath,
      picture: book.coverPath == null
          ? AudiobookCover(book: book, size: 84, radius: 0)
          : null,
      icon: Icons.menu_book_outlined,
    ),
    groups: [
      [
        ContextMenuAction(
          icon: Icons.play_arrow,
          kind: MenuKind.play,
          label: progress?.inProgress == true
              ? l10n.audiobookResume
              : finished
              ? l10n.audiobookListenAgain
              : l10n.audiobookStart,
          onSelected: () => unawaited(actions.play(book)),
        ),
        ContextMenuAction(
          icon: Icons.chevron_right,
          label: l10n.audiobookOpenBook,
          onSelected: () => _openBook(context, book),
        ),
      ],
      [
        ContextMenuAction(
          icon: finished ? Icons.cancel_outlined : Icons.check_circle_outline,
          kind: MenuKind.markPlayed,
          label: finished
              ? l10n.audiobookMarkNotFinished
              : l10n.audiobookMarkFinished,
          onSelected: () => unawaited(actions.markFinished(book, !finished)),
        ),
      ],
    ],
  );
}

/// The quiet line under the header: the scan's progress, or the folders
/// that could not be read, which opens the folders page.
/// In Material it opens and closes its room, so the books slide.
class _StatusLine extends ConsumerWidget {
  const _StatusLine({required this.inset});

  final double inset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final problems = ref.watch(
      audiobooksProvider.select((s) => s.failures.length),
    );
    final scan = ref.watch(audiobooksProvider.select((s) => s.scan));
    return FoldAway(
      shown: scan.running || problems > 0,
      child: _line(context, scan, problems),
    );
  }

  Widget _line(BuildContext context, AudiobookScanProgress scan, int problems) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    final style = theme.textTheme.bodyMedium?.copyWith(color: color);
    final tokens = context.tokens;
    // The refreshed look keeps it under the book count, at the title's 24.
    final material = materialRefreshedLayout(context);
    final inset = material ? radioHeadingInset(context) : this.inset;
    if (scan.running) {
      final reading = scan.total > 0;
      final bar = AppProgressIndicator.linear(
        value: reading ? scan.read / scan.total : 0,
        wavy: false,
        minHeight: 3,
        borderRadius: BorderRadius.circular(2),
      );
      return Padding(
        padding: EdgeInsets.fromLTRB(inset, tokens.gapSm, inset, tokens.gapSm),
        child: Semantics(
          liveRegion: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                reading
                    ? context.l10n.audiobookScanReading(scan.read, scan.total)
                    : context.l10n.audiobookScanLooking,
                style: style,
              ),
              if (reading || material)
                FoldAway(
                  shown: reading,
                  child: Padding(
                    padding: EdgeInsets.only(top: tokens.gapSm),
                    child: bar,
                  ),
                ),
            ],
          ),
        ),
      );
    }
    if (problems == 0) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: inset - tokens.gapSm),
      child: InkWell(
        borderRadius: BorderRadius.circular(tokens.radiusControl),
        onTap: () =>
            pushPage<void>(context, (_) => const AudiobookFoldersScreen()),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: tokens.minTouchTarget),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: tokens.gapSm),
            child: Row(
              children: [
                AppIcon.adaptive(
                  Icons.warning_amber_outlined,
                  size: 18,
                  color: theme.colorScheme.error,
                ),
                SizedBox(width: tokens.gapSm),
                Expanded(
                  child: Text(
                    context.l10n.audiobookFolderProblem(problems),
                    style: style,
                  ),
                ),
                AppIcon.adaptive(Icons.chevron_right, size: 20, color: color),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The book count and the More menu, over the page inside the Material
/// Library pager, whose own header holds no page actions.
class _PagerToolbar extends StatelessWidget {
  const _PagerToolbar({
    required this.inset,
    required this.count,
    required this.more,
    this.endInset,
  });

  final double inset;
  final int count;

  /// Null where the toolbar holds the More button.
  final Widget? more;

  /// The end padding, when not a gap inside [inset].
  final double? endInset;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final more = this.more;
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        inset,
        context.tokens.gapSm,
        endInset ?? inset - context.tokens.gapSm,
        0,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              context.l10n.audiobookBookCount(count),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          ?more,
        ],
      ),
    );
  }
}

/// A started book under Continue: a tap goes on where listening stopped.
class _ContinueRow extends ConsumerWidget {
  const _ContinueRow({required this.book, required this.progress});

  final Audiobook book;
  final AudiobookProgress progress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(
      currentMediaItemProvider.select(
        (item) => mediaCollectionOf(item.value) == book.id,
      ),
    );
    final playing = current && ref.watch(playbackPlayingProvider);
    final left = context.l10n.audiobookTimeLeft(
      audiobookLength(context, progress.remaining),
    );
    void menu(Offset position) =>
        unawaited(showAudiobookMenu(context, ref, book, position));
    Future<void> tap() => current
        ? ref.read(musicPlayerControllerProvider).togglePlayPause(playing)
        : playBook(ref, book);
    return TrackCard(
      style: mediaRowStyle(context),
      leading: AudiobookCover(
        book: book,
        size: mediaRowCoverSize(context),
        radius: mediaRowCoverRadius(context).topLeft.x,
      ),
      leadingArtwork: true,
      leadingRadius: mediaRowCoverRadius(context),
      title: book.title,
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            [if (book.author.isNotEmpty) book.author, left].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 6),
          AudiobookProgressLine(fraction: progress.fraction),
        ],
      ),
      isCurrent: current,
      isPlaying: playing,
      trailing: Builder(
        builder: (button) => AppIconButton(
          tooltip: MaterialLocalizations.of(context).showMenuTooltip,
          icon: const AppIcon.adaptive(Icons.more_horiz),
          onPressed: () => menu(
            contextMenuPositionBelow(button) ??
                contextMenuOriginOf(button) ??
                Offset.zero,
          ),
        ),
      ),
      onTap: tap,
      onContextMenu: menu,
    );
  }
}

/// A book in the grid: its cover, title, author and how far it is heard.
class _BookTile extends ConsumerWidget {
  const _BookTile({super.key, required this.book, required this.size});

  final Audiobook book;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(audiobookProgressProvider(book.id)).value;
    final mornye = context.isMornye;
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final muted = theme.colorScheme.onSurfaceVariant;
    final finished = progress?.finished ?? false;
    final started = progress?.inProgress ?? false;
    void open() => _openBook(context, book);
    final tile = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AudiobookCover(
          book: book,
          size: size,
          radius: audiobookGridRadius(context),
        ),
        SizedBox(height: coverCaptionGap(context)),
        Text(
          book.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: coverCaptionStyle(
            context,
            mornye
                ? textTheme.bodyLarge?.copyWith(fontSize: 16)
                : textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
        if (book.author.isNotEmpty)
          Text(
            book.author,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: coverCaptionStyle(
              context,
              (mornye ? textTheme.bodyMedium : textTheme.bodySmall)?.copyWith(
                color: muted,
              ),
            ),
          ),
        const SizedBox(height: 6),
        if (finished)
          const AudiobookFinishedMark()
        else if (started)
          AudiobookProgressLine(fraction: progress!.fraction),
      ],
    );
    return Semantics(
      button: true,
      child: DesktopContextMenuRegion(
        touch: true,
        onContextMenu: (position) =>
            unawaited(showAudiobookMenu(context, ref, book, position)),
        // The tile gives under a press with ink, as the shelf tiles.
        child: SpokenPress(
          cover: book.coverPath,
          reads: () => audiobookPageReads(book.id),
          child: materialRefreshedLayout(context)
              ? PhonePressable(
                  builder: (_, pressed) => ShelfTileInk(
                    onHighlightChanged: pressed,
                    borderRadius: BorderRadius.circular(
                      audiobookGridRadius(context),
                    ),
                    onTap: open,
                    child: tile,
                  ),
                )
              : TvTapTarget(
                  behavior: HitTestBehavior.opaque,
                  onTap: open,
                  child: tile,
                ),
        ),
      ),
    );
  }
}
