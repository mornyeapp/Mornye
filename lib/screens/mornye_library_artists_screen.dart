import 'dart:async';
import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/home_pin.dart';
import 'package:mornye/providers/library_artist_provider.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/library_source_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/routes/mornye_artist_route.dart';
import 'package:mornye/screens/library_mix_screen.dart';
import 'package:mornye/screens/mornye_library_artist_page.dart';
import 'package:mornye/screens/mornye_library_screen.dart'
    show LibraryBrowseArtwork;
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/mornye_touch_ink.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/library_artist_name.dart';
import 'package:mornye/utils/library_artist_view.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_refresh_indicator.dart';
import 'package:mornye/widgets/app_search_field.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_top_row.dart';
import 'package:mornye/widgets/desktop/track_table.dart'
    show albumRowSelectionColor;
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/header_toolbar_actions.dart';
import 'package:mornye/widgets/home_pin_action.dart';
import 'package:mornye/widgets/library_artist_picture.dart';
import 'package:mornye/widgets/library_source_note.dart';
import 'package:mornye/widgets/loaded_sliver_fade_in.dart';
import 'package:mornye/widgets/mornye_letter_index.dart';
import 'package:mornye/widgets/mornye_tablet_scope.dart';
import 'package:mornye/widgets/shelf_tile_ink.dart';
import 'package:mornye/widgets/track_card.dart' show RowChevron;

/// The Library's artists in the Mornye style: faces from A to Z with the
/// favorites first. A phone opens an artist out of their picture; a tablet
/// and a computer show the artist beside the list, and a click gives the
/// artist the whole pane until Back.
class MornyeLibraryArtistsScreen extends ConsumerStatefulWidget {
  const MornyeLibraryArtistsScreen({super.key});

  /// The list beside an artist's page, and the least that page needs.
  static const double listWidth = 300;
  static const double pageMinWidth = 460;

  @override
  ConsumerState<MornyeLibraryArtistsScreen> createState() =>
      _MornyeLibraryArtistsScreenState();
}

/// How the list and an artist's page share the pane.
enum _Form {
  /// The page opens as a page of its own.
  pushed,

  /// The page lies beside the list.
  beside,

  /// A computer pane too narrow for both: the page comes in over the list.
  over,
}

/// The row a click chose: an artist, or every artist for null.
typedef _Shown = ({String? artist, bool favorite});

class _MornyeLibraryArtistsScreenState
    extends ConsumerState<MornyeLibraryArtistsScreen>
    with SingleTickerProviderStateMixin {
  /// The list's search field in the toolbar of the page beside it.
  static const double _pageSearchWidth = 200;

  final _scroll = ScrollController();
  final _search = TextEditingController();
  final _faces = _Faces();
  final _listKey = GlobalKey();
  final _rowsKey = GlobalKey();
  final _pageKey = GlobalKey();
  final _shownRowKey = GlobalKey();
  final _listFocus = FocusNode(debugLabel: 'artist list');
  final _pageFocus = FocusNode(debugLabel: 'artist page');

  /// From 0, the page beside the list, to 1, the page alone.
  late final AnimationController _full = AnimationController(vsync: this);
  bool _isFull = false;
  _Shown? _shown;
  _Form _form = _Form.pushed;

  /// The page that has grown out of a picture here.
  Animation<double>? _flight;

  final _indexShown = ValueNotifier(false);
  late final AppLifecycleListener _lifecycle;

  // The rows for the artists, search and order they were made from.
  (List<LibraryBrowseEntry>, String, String, Set<String>, _Form)? _rowsFrom;
  List<_ListRow> _rows = const [];
  List<LibraryBrowseEntry> _favorites = const [];
  int _found = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    // Repaints the shown row when the window goes to the back.
    _lifecycle = AppLifecycleListener(
      onStateChange: (_) {
        if (_listFocus.hasFocus) setState(() {});
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _indexShown.dispose();
    _full.dispose();
    _scroll.dispose();
    _search.dispose();
    _listFocus.dispose();
    _pageFocus.dispose();
    _faces.dispose();
    super.dispose();
  }

  void _onScroll() => _indexShown.value = _scroll.offset > 190;

  LibraryBrowseRequest get _request => (
    artists: true,
    artist: null,
    search: '',
    sort: 'a-z',
    // The letters and the count need every name.
    limit: 1 << 20,
    completeness: null,
    source: ref.read(librarySourceProvider),
  );

  _Form _formFor(double width) {
    final holdsBoth =
        width >=
        MornyeLibraryArtistsScreen.listWidth +
            MornyeLibraryArtistsScreen.pageMinWidth;
    if (isDesktopPlatform) return holdsBoth ? _Form.beside : _Form.over;
    // A tablet's sidebar takes from the page without changing its form.
    final window = MornyeTabletScope.maybeOf(context)?.width ?? width;
    return holdsBoth &&
            window >= expandedLayoutBreakpoint &&
            MediaQuery.sizeOf(context).shortestSide >= 600
        ? _Form.beside
        : _Form.pushed;
  }

  /// Whether a tablet's tabs, in the middle of the top row, reach the list.
  bool _tabsOverList = false;

  /// The list beside a page. It gives up a little to stay clear of the tabs.
  double _listWidth = MornyeLibraryArtistsScreen.listWidth;
  static const double _tightListWidth = 272;

  /// [panes] on the row of a tablet's tabs, or under it where the tabs would
  /// lie over the list's own toolbar.
  Widget _besideTabs(BuildContext context, double width, Widget panes) {
    final tabs = MornyeTabletScope.maybeOf(context);
    if (tabs == null) return panes;
    if (tabs.barWidth case final bar?) {
      final free = (width - bar) / 2 - 8;
      _tabsOverList = free < _tightListWidth;
      _listWidth = _tabsOverList
          ? MornyeLibraryArtistsScreen.listWidth
          : math.min(free, MornyeLibraryArtistsScreen.listWidth);
    }
    final media = MediaQuery.of(context);
    final room = _tabsOverList ? tabs.rootInset : 0.0;
    return MediaQuery(
      data: media.copyWith(
        padding: media.padding.copyWith(top: media.padding.top + room),
        viewPadding: media.viewPadding.copyWith(
          top: media.viewPadding.top + room,
        ),
      ),
      child: tabs.pane(underTabs: !_tabsOverList, child: panes),
    );
  }

  void _updateRows(List<LibraryBrowseEntry> entries) {
    final sort = ref.watch(settingsProvider.select((s) => s.libraryArtistSort));
    final favorites = ref.watch(favoriteArtistNamesProvider);
    final query = libraryArtistKey(_search.text);
    final from = _rowsFrom;
    if (from != null &&
        identical(from.$1, entries) &&
        from.$2 == query &&
        from.$3 == sort &&
        identical(from.$4, favorites) &&
        from.$5 == _form) {
      return;
    }
    _rowsFrom = (entries, query, sort, favorites, _form);
    final found = query.isEmpty
        ? entries
        : [
            for (final entry in entries)
              if (libraryArtistKey(entry.artist).contains(query)) entry,
          ];
    _found = found.length;
    final sections = artistLetterSections(found, (entry) => entry.artist);
    final byName = [for (final (_, section) in sections) ...section];
    _favorites = query.isNotEmpty
        ? const []
        : [
            for (final entry in byName)
              if (favorites.contains(libraryArtistKey(entry.artist))) entry,
          ];
    List<_ListRow> rowsOf(
      List<LibraryBrowseEntry> section, {
      bool favorite = false,
    }) => [
      for (final (index, entry) in section.indexed)
        _ListRow.artist(
          entry,
          favorite: favorite,
          last: index == section.length - 1,
        ),
    ];
    _rows = [
      if (isDesktopPlatform && query.isEmpty && entries.isNotEmpty)
        const _ListRow.everyone(),
      // A phone has them on a shelf of larger pictures.
      if (_form != _Form.pushed && _favorites.isNotEmpty) ...[
        const _ListRow.heading(null),
        ...rowsOf(_favorites, favorite: true),
      ],
      if (sort == 'a-z')
        for (final (letter, section) in sections) ...[
          _ListRow.heading(letter),
          ...rowsOf(section),
        ]
      else ...[
        if (_form != _Form.pushed && _favorites.isNotEmpty)
          const _ListRow.heading(''),
        ...rowsOf(_ordered(byName, sort)),
      ],
    ];
  }

  /// [byName] with the most songs or the newest music first.
  static List<LibraryBrowseEntry> _ordered(
    List<LibraryBrowseEntry> byName,
    String sort,
  ) {
    final places = {for (final (index, entry) in byName.indexed) entry: index};
    int rank(LibraryBrowseEntry a, LibraryBrowseEntry b) {
      final first = sort == 'songs'
          ? b.trackCount.compareTo(a.trackCount)
          : (b.addedAt?.millisecondsSinceEpoch ?? 0).compareTo(
              a.addedAt?.millisecondsSinceEpoch ?? 0,
            );
      return first != 0 ? first : places[a]!.compareTo(places[b]!);
    }

    return [...byName]..sort(rank);
  }

  /// The chosen row while the list still has it, else the first: All Artists
  /// on a computer, the first artist on a tablet.
  _Shown get _shownRow {
    final shown = _shown;
    final artists = _rowsFrom?.$1 ?? const <LibraryBrowseEntry>[];
    if (shown != null &&
        (shown.artist == null ||
            artists.any((entry) => entry.artist == shown.artist))) {
      return shown;
    }
    if (isDesktopPlatform) return (artist: null, favorite: false);
    final first = artistLetterSections(
      artists,
      (entry) => entry.artist,
    ).firstOrNull?.$2.firstOrNull;
    return (artist: first?.artist, favorite: false);
  }

  LibraryBrowseEntry? _entryOf(String artist) =>
      _rowsFrom?.$1.where((entry) => entry.artist == artist).firstOrNull;

  /// [focus] hands the keyboard over to the side that opens.
  void _setFull(bool full, {bool focus = true}) {
    if (_isFull == full || (full && _shownRow.artist == null)) return;
    setState(() => _isFull = full);
    final target = full ? 1.0 : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      _full.value = target;
    } else {
      _full.animateWith(
        SpringSimulation(
          MornyeMotion.slowSpring,
          _full.value,
          target,
          _full.velocity,
          snapToEnd: true,
        ),
      );
    }
    if (!isDesktopPlatform || !focus) return;
    // The list can only take the keyboard once it is rebuilt.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) (_isFull ? _pageFocus : _listFocus).requestFocus();
    });
  }

  /// A click on a row: the page beside the list takes the artist and then
  /// the whole pane. All Artists stays beside it.
  void _pick(_ListRow row, _ArtistFaceState? face) {
    final entry = row.entry;
    if (_form == _Form.pushed) {
      if (entry != null) _open(entry, face);
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    if (isDesktopPlatform) _listFocus.requestFocus();
    setState(() => _shown = (artist: entry?.artist, favorite: row.favorite));
    if (entry != null) _setFull(true);
  }

  /// Opens a phone's page out of [face], and finds the way back to it.
  void _open(LibraryBrowseEntry entry, _ArtistFaceState? face) {
    FocusManager.instance.primaryFocus?.unfocus();
    final route = MornyeArtistRoute<void>(
      builder: (_) =>
          MornyeLibraryArtistPage(artist: entry.artist, entry: entry),
      picture: () => _faces.bounds(
        entry.artist,
        page: _listKey.currentContext?.findRenderObject(),
        covered: _covered,
      ),
    );
    _faces.leave(face);
    unawaited(Navigator.of(context).push(route));
    setState(() => _flight = route.progress);
    unawaited(
      route.completed.then((_) {
        if (!mounted) return;
        _faces.land();
        setState(() => _flight = null);
      }),
    );
  }

  /// What the bars cover of the list.
  EdgeInsets get _covered => EdgeInsets.only(
    top: MediaQuery.paddingOf(context).top + kToolbarHeight,
    bottom: context.navBarBottomInset,
  );

  /// Scrolls to [letter], or to the next one that has artists.
  void _toLetter(String letter) {
    const all = MornyeLetterIndex.letters;
    final wanted = all.indexOf(letter);
    final measures = _ListMeasures.of(context, _form);
    var offset = 0.0;
    double? found;
    for (final row in _rows) {
      if (row.kind == _RowKind.heading && row.label?.isNotEmpty == true) {
        found = offset;
        if (all.indexOf(row.label!) >= wanted) break;
      }
      offset += measures.extentOf(row);
    }
    final sliver = _rowsKey.currentContext?.findRenderObject();
    if (found == null || sliver is! RenderSliver || !_scroll.hasClients) {
      return;
    }
    final target = RenderAbstractViewport.of(
      sliver,
    ).getOffsetToReveal(sliver, 0, rect: Rect.fromLTWH(0, found, 1, 1)).offset;
    final position = _scroll.position;
    _scroll.jumpTo(
      target.clamp(position.minScrollExtent, position.maxScrollExtent),
    );
  }

  KeyEventResult _onListKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      if (_shownRow.artist == null) return KeyEventResult.ignored;
      _setFull(true);
      return KeyEventResult.handled;
    }
    final step = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowDown => 1,
      LogicalKeyboardKey.arrowUp => -1,
      _ => 0,
    };
    if (step == 0) return KeyEventResult.ignored;
    final rows = [
      for (final row in _rows)
        if (row.kind != _RowKind.heading) row,
    ];
    if (rows.isEmpty) return KeyEventResult.handled;
    final shown = _shownRow;
    final at = rows.indexWhere((row) => row.shows(shown));
    final next = rows[(at + step).clamp(0, rows.length - 1)];
    if (next.shows(shown)) return KeyEventResult.handled;
    setState(
      () => _shown = (artist: next.entry?.artist, favorite: next.favorite),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = _shownRowKey.currentContext;
      if (row == null || !row.mounted) return;
      Scrollable.ensureVisible(
        row,
        alignmentPolicy: step > 0
            ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
            : ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      );
    });
    return KeyEventResult.handled;
  }

  KeyEventResult _onPageKey(FocusNode node, KeyEvent event) {
    if (!_isFull ||
        event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape) {
      return KeyEventResult.ignored;
    }
    _setFull(false);
    return KeyEventResult.handled;
  }

  void _chooseSort(BuildContext button) {
    final l10n = context.l10n;
    final current = ref.read(settingsProvider).libraryArtistSort;
    showHeaderMenu(
      button,
      choiceTitle: l10n.searchSortTitle,
      groups: [
        [
          for (final (sort, label, icon) in [
            ('a-z', l10n.libraryArtistSortName, Icons.sort_by_alpha),
            ('songs', l10n.libraryArtistSortSongs, Icons.music_note_outlined),
            ('latest', l10n.libraryRecentlyAdded, Icons.schedule),
          ])
            ContextMenuAction(
              icon: icon,
              label: label,
              checked: sort == current,
              onSelected: () {
                ref.read(settingsProvider.notifier).setLibraryArtistSort(sort);
                if (_scroll.hasClients) _scroll.jumpTo(0);
              },
            ),
        ],
      ],
    );
  }

  void _showRowMenu(
    BuildContext context,
    LibraryBrowseEntry entry,
    Offset position,
    VoidCallback open,
  ) {
    final l10n = context.l10n;
    final starred = ref
        .read(favoriteArtistNamesProvider)
        .contains(libraryArtistKey(entry.artist));
    showContextMenu(
      context,
      position: position,
      title: entry.artist,
      groups: [
        [
          ContextMenuAction(
            icon: Icons.open_in_new,
            label: l10n.desktopMenuOpen,
            onSelected: open,
          ),
          ContextMenuAction(
            icon: starred ? CupertinoIcons.star_fill : CupertinoIcons.star,
            label: starred
                ? l10n.artistOptionRemoveFromFavorites
                : l10n.artistOptionAddToFavorites,
            onSelected: () => toggleFavoriteLibraryArtist(ref, entry.artist),
          ),
          homePinMenuAction(
            context,
            ref,
            homePinOfBrowseEntry(entry, HomePinKind.artist),
          ),
        ],
        artistPictureMenuActions(context, ref, entry.artist),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    void startOver() {
      _shown = null;
      if (_scroll.hasClients) _scroll.jumpTo(0);
    }

    ref.listen(
      settingsProvider.select((s) => s.libraryArtistGrouping),
      (_, _) => startOver(),
    );
    ref.listen(librarySourceProvider, (_, _) => startOver());
    ref.watch(librarySourceProvider);
    final result = ref.watch(libraryBrowseProvider(_request));
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        _form = _formFor(width);
        _updateRows(result.value?.entries ?? _rowsFrom?.$1 ?? const []);
        if (_form == _Form.pushed) return _sinking(_buildList(context, result));
        return _besideTabs(
          context,
          width,
          Builder(
            builder: (context) =>
                _buildPanes(context, constraints.biggest, result),
          ),
        );
      },
    );
  }

  /// [list] a little smaller under the page that grew out of it.
  Widget _sinking(Widget list) => AnimatedBuilder(
    animation: _flight ?? kAlwaysDismissedAnimation,
    builder: (context, child) => Transform.scale(
      scale: 1 - MornyeArtistRoute.sink * (_flight?.value ?? 0).clamp(0.0, 1.0),
      // Scaled, the bar's edge lets a line of the rows under it through.
      child: ClipRect(
        clipper: const _BelowEdge(),
        clipBehavior: (_flight?.value ?? 0) > 0 ? Clip.hardEdge : Clip.none,
        child: child,
      ),
    ),
    child: RepaintBoundary(key: _listKey, child: list),
  );

  Widget _buildPanes(
    BuildContext context,
    Size size,
    AsyncValue<LibraryBrowseState> result,
  ) {
    final width = size.width;
    final over = _form == _Form.over;
    final listWidth = over ? width : _listWidth;
    final media = MediaQuery.of(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final rows = Focus(
      focusNode: _listFocus,
      onFocusChange: (_) => setState(() {}),
      onKeyEvent: _onListKey,
      child: _buildList(context, result),
    );
    final list = DesktopWindowButtonRoom.pane(
      context,
      rightInset: rtl ? 0 : width - listWidth,
      child: MediaQuery(
        data: media.copyWith(size: Size(listWidth, media.size.height)),
        child:
            MornyeTabletScope.maybeOf(
              context,
            )?.pane(underTabs: false, child: rows) ??
            rows,
      ),
    );
    final page = RepaintBoundary(
      child: Focus(
        key: _pageKey,
        focusNode: _pageFocus,
        onKeyEvent: _onPageKey,
        child: _buildPage(context, size, over: over),
      ),
    );
    return PopScope(
      canPop: !_isFull,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _isFull) _setFull(false);
      },
      child: AnimatedBuilder(
        animation: _full,
        builder: (context, _) {
          final full = _full.value.clamp(0.0, 1.0);
          final start = listWidth * (1 - full);
          return Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              // Out of sight the list still keeps its place.
              PositionedDirectional(
                start: over ? -width * 0.3 * full : start - listWidth,
                top: 0,
                bottom: 0,
                width: listWidth,
                child: Offstage(
                  offstage: full >= 1,
                  child: TickerMode(
                    enabled: full < 1,
                    child: ExcludeFocus(excluding: _isFull, child: list),
                  ),
                ),
              ),
              if (!over || full > 0)
                PositionedDirectional(
                  start: start,
                  top: 0,
                  bottom: 0,
                  width: over ? width : width - start,
                  child: page,
                ),
              if (!over && full < 1)
                PositionedDirectional(
                  start: start - 1,
                  top: 0,
                  bottom: 0,
                  width: 1,
                  child: ColoredBox(
                    color: Theme.of(
                      context,
                    ).colorScheme.onSurface.withValues(alpha: 0.13),
                  ),
                ),
              if (isDesktopPlatform && !over)
                _buildPageSearch(context, onPicture: _shownRow.artist != null),
            ],
          );
        },
      ),
    );
  }

  /// The list's field, which ends the toolbar of the page beside it and stays
  /// there from one artist to the next.
  Widget _buildPageSearch(BuildContext context, {required bool onPicture}) {
    final field = _toolbarField(context);
    return PositionedDirectional(
      // Keeps the field, and the keyboard in it, as the line comes and goes.
      key: const ValueKey('artist-page-search'),
      top: 8,
      end: 8 + DesktopWindowButtonRoom.trailingOf(context),
      height: AppSearchField.compactHeight,
      width: _pageSearchWidth,
      child: Theme(
        data: onPicture
            ? MornyeTheme.fromContext(context, brightness: Brightness.dark)
            : Theme.of(context),
        child: field,
      ),
    );
  }

  Widget _toolbarField(BuildContext context) => AppSearchField(
    key: const ValueKey('library-toolbar-search'),
    controller: _search,
    compact: true,
    hintText: context.l10n.libraryFindIn(context.l10n.searchArtists),
    clearTooltip: context.l10n.dialogClear,
    samplesBackdrop: false,
    onChanged: (_) {
      setState(() {});
      // The names it finds are in the list; the field keeps the keyboard.
      _setFull(false, focus: false);
    },
    onClear: () => setState(_search.clear),
  );

  Widget _buildPage(BuildContext context, Size size, {required bool over}) {
    final artist = _shownRow.artist;
    final fade = AppMotion.effects(
      context,
      const AppMotionSpec(Duration(milliseconds: 280), Curves.easeOut),
    );
    final Widget page;
    if (artist != null) {
      page = MornyeLibraryArtistPage(
        key: ValueKey(artist),
        artist: artist,
        entry: _entryOf(artist),
        pane: ArtistPane(
          // Over the list the page only ever has the whole pane.
          progress: over ? kAlwaysCompleteAnimation : _full,
          full: over || _isFull,
          size: size,
          besideWidth: over ? size.width : size.width - _listWidth,
          searchRoom: isDesktopPlatform && !over ? _pageSearchWidth : 0,
          onOpen: () => _setFull(true),
          onBack: () => _setFull(false),
        ),
      );
    } else if (isDesktopPlatform && !over && _rows.isNotEmpty) {
      page = SidebarRootPage(
        child: LibraryMixScreen.allArtists(
          key: const ValueKey('library-all-artists'),
          // The field itself lies over the page.
          toolbarSearch: const SizedBox(width: _pageSearchWidth),
          onOpenArtist: (name) {
            final key = libraryArtistKey(name);
            final entry = _rowsFrom?.$1
                .where((entry) => libraryArtistKey(entry.artist) == key)
                .firstOrNull;
            if (entry == null) return;
            setState(() => _shown = (artist: entry.artist, favorite: false));
            _setFull(true);
          },
        ),
      );
    } else {
      page = const SizedBox.expand();
    }
    return AnimatedSwitcher(
      duration: fade.duration,
      switchInCurve: fade.curve,
      // The page before stays whole under the one coming in.
      switchOutCurve: const Threshold(0),
      transitionBuilder: (child, animation) =>
          FadeTransition(opacity: animation, child: child),
      layoutBuilder: (current, previous) => Stack(
        fit: StackFit.expand,
        children: [?previous.lastOrNull, ?current],
      ),
      child: page,
    );
  }

  Widget _buildList(
    BuildContext context,
    AsyncValue<LibraryBrowseState> result,
  ) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final measures = _ListMeasures.of(context, _form);
    final pushed = _form == _Form.pushed;
    final inset = pushed ? wideListInset(context) : 0.0;
    final searching = _search.text.trim().isNotEmpty;
    final loading = result.isLoading && !result.hasValue;
    final byName = ref.watch(
      settingsProvider.select((s) => s.libraryArtistSort == 'a-z'),
    );
    final foot = !isDesktopPlatform && !searching && _found > 0;
    final sort = Builder(
      builder: (button) => IconButton(
        tooltip: l10n.searchSortTitle,
        icon: const Icon(Icons.sort),
        onPressed: () => _chooseSort(button),
      ),
    );
    final shown = pushed ? null : _shownRow;
    final list = AppRefreshIndicator(
      onRefresh: () async {
        ref.invalidate(libraryBrowseProvider(_request));
        await ref.read(libraryBrowseProvider(_request).future);
      },
      child: CustomScrollView(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          AppSliverHeader.page(
            title: l10n.searchArtists,
            alignToContent: pushed,
            actions: [
              sort,
              if (_form == _Form.over)
                SizedBox(
                  width: DesktopWindowButtonRoom.searchWidth(
                    context,
                    buttons: 2,
                  ),
                  child: _toolbarField(context),
                ),
            ],
          ),
          AppRefreshIndicator.sliver(),
          if (!isDesktopPlatform)
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  16 + inset,
                  pushed ? 4 : 0,
                  // Beside a page the letters stand close to the edge.
                  (pushed ? 16 : 24) + inset,
                  10,
                ),
                child: AppSearchField(
                  key: const ValueKey('artist-list-search'),
                  controller: _search,
                  hintText: l10n.libraryFindIn(l10n.searchArtists),
                  clearTooltip: l10n.dialogClear,
                  samplesBackdrop: false,
                  onChanged: (_) => setState(() {}),
                  onClear: () => setState(_search.clear),
                ),
              ),
            ),
          SliverToBoxAdapter(
            child: LibrarySourceNote(
              padding: EdgeInsets.fromLTRB(
                measures.start + inset,
                0,
                measures.end + inset - 8,
                4,
              ),
            ),
          ),
          if (loading)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: AppLoadingIndicator()),
              ),
            )
          else if (_rows.isEmpty || (searching && _found == 0))
            SliverFillRemaining(
              hasScrollBody: false,
              child: _buildEmpty(result, searching: searching),
            )
          else ...[
            if (pushed && _favorites.isNotEmpty)
              SliverToBoxAdapter(child: _buildFavorites(colors, inset)),
            LoadedSliverFadeIn(
              key: const ValueKey('artist-rows'),
              loading: false,
              form: byName,
              sliver: SliverVariedExtentList.builder(
                key: _rowsKey,
                itemCount: _rows.length,
                itemExtentBuilder: (index, _) => index < _rows.length
                    ? measures.extentOf(_rows[index])
                    : null,
                itemBuilder: (context, index) => _buildRow(
                  context,
                  _rows[index],
                  measures,
                  inset: inset,
                  shown: shown,
                ),
              ),
            ),
            if (foot)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 22, 20, 8),
                  child: Text(
                    l10n.collectionArtistCount(_found),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 15,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
          ],
          const NavBarSliverSpacer(),
        ],
      ),
    );
    if (isDesktopPlatform) return list;
    final letters = byName && !searching && _found > 0;
    return Stack(
      children: [
        list,
        if (letters)
          PositionedDirectional(
            end: pushed ? 1 + inset : 0,
            top: MediaQuery.paddingOf(context).top + kToolbarHeight + 12,
            bottom: context.navBarBottomInset + 8,
            child: ValueListenableBuilder<bool>(
              valueListenable: _indexShown,
              builder: (context, scrolled, child) {
                final visible = scrolled || !pushed;
                return IgnorePointer(
                  ignoring: !visible,
                  child: AnimatedOpacity(
                    opacity: visible ? 1 : 0,
                    duration: MornyeMotion.effects.duration,
                    curve: Curves.easeOut,
                    child: child,
                  ),
                );
              },
              child: MornyeLetterIndex(onLetter: _toLetter),
            ),
          ),
      ],
    );
  }

  Widget _buildEmpty(
    AsyncValue<LibraryBrowseState> result, {
    required bool searching,
  }) {
    final l10n = context.l10n;
    if (searching) {
      return EmptyState(
        icon: Icons.search,
        title: l10n.libraryBrowseNoMatches,
        message: l10n.searchEmptyResultSubtitle,
      );
    }
    if (result.hasError) {
      return EmptyState(
        icon: Icons.mic_none,
        title: l10n.libraryArtistsLoadFailed,
        action: ExpressiveButton(
          text: true,
          onPressed: () => ref.invalidate(libraryBrowseProvider(_request)),
          icon: const AppIcon.adaptive(Icons.refresh),
          child: Text(l10n.dialogRetry),
        ),
      );
    }
    if (ref.read(librarySourceProvider) != null) {
      return EmptyState(
        icon: Icons.mic_none,
        title: l10n.libraryBrowseNoMatches,
      );
    }
    if (ref.watch(localLibraryProvider.select((s) => s.isScanning))) {
      return EmptyState(icon: Icons.mic_none, title: l10n.libraryScanning);
    }
    return EmptyState(
      icon: Icons.mic_none,
      title: l10n.libraryArtistsEmptyTitle,
      message: l10n.libraryArtistsEmpty,
    );
  }

  /// A phone's favorites: larger pictures on a shelf over the letters.
  Widget _buildFavorites(ColorScheme colors, double inset) {
    const side = 84.0;
    final scaler = MediaQuery.textScalerOf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(20 + inset, 10, 20 + inset, 10),
          child: Semantics(
            header: true,
            child: Text(
              context.l10n.libraryArtistFavorites,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: colors.onSurface,
              ),
            ),
          ),
        ),
        SizedBox(
          height: side + 8 + scaler.scale(13) * 1.3 + 4,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: 20 + inset),
            itemCount: _favorites.length,
            separatorBuilder: (_, _) => const SizedBox(width: 16),
            itemBuilder: (context, index) {
              final entry = _favorites[index];
              final face = _faces.keyOf('shelf', entry.artist);
              void open() => _open(entry, face.currentState);
              return DesktopContextMenuRegion(
                touch: true,
                onContextMenu: (position) =>
                    _showRowMenu(context, entry, position, open),
                child: SizedBox(
                  width: side,
                  child: ShelfTileInk(
                    bare: true,
                    borderRadius: BorderRadius.circular(side / 2),
                    onTap: open,
                    child: Column(
                      children: [
                        _ArtistFace(
                          key: face,
                          faces: _faces,
                          entry: entry,
                          size: side,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          entry.artist,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.3,
                            fontWeight: FontWeight.w500,
                            color: colors.onSurface,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildRow(
    BuildContext context,
    _ListRow row,
    _ListMeasures measures, {
    required double inset,
    required _Shown? shown,
  }) {
    final colors = Theme.of(context).colorScheme;
    final l10n = context.l10n;
    if (row.kind == _RowKind.heading) {
      final label = row.label;
      if (label != null && label.isEmpty) return const SizedBox.shrink();
      return Align(
        alignment: AlignmentDirectional.bottomStart,
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(
            measures.start + inset,
            0,
            measures.end + inset,
            measures.headingBottom,
          ),
          child: Semantics(
            header: true,
            child: Text(
              label ?? l10n.libraryArtistFavorites,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: measures.headingSize,
                height: 1.25,
                fontWeight: FontWeight.w600,
                color: isDesktopPlatform
                    ? colors.onSurfaceVariant
                    : colors.onSurface,
              ),
            ),
          ),
        ),
      );
    }
    final selected = shown != null && row.shows(shown);
    final focused =
        isDesktopPlatform &&
        _listFocus.hasFocus &&
        switch (WidgetsBinding.instance.lifecycleState) {
          null || AppLifecycleState.resumed => true,
          _ => false,
        };
    final entry = row.entry;
    final (title, detail) = entry == null
        ? (
            l10n.libraryAllArtists,
            l10n.collectionArtistCount(_rowsFrom?.$1.length ?? 0),
          )
        : (entry.artist, _countsOf(l10n, entry));
    final face = entry == null
        ? null
        : _faces.keyOf(row.favorite ? 'favorite' : 'row', entry.artist);
    final titleColor = selected && focused ? Colors.white : colors.onSurface;
    void open() => _pick(row, face?.currentState);
    final content = Row(
      children: [
        SizedBox(width: measures.start + inset),
        if (entry != null)
          _ArtistFace(
            key: face,
            faces: _faces,
            entry: entry,
            size: measures.picture,
          )
        else
          SizedBox.square(
            dimension: measures.picture,
            child: Icon(
              CupertinoIcons.music_mic,
              size: 24,
              color: titleColor.withValues(alpha: 0.6),
            ),
          ),
        SizedBox(width: measures.gap),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: measures.titleSize,
                  height: 1.25,
                  fontWeight: isDesktopPlatform
                      ? FontWeight.w500
                      : FontWeight.w400,
                  color: titleColor,
                ),
              ),
              Text(
                detail,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: measures.detailSize,
                  height: 1.3,
                  color: selected && focused
                      ? Colors.white.withValues(alpha: 0.8)
                      : colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        if (shown == null) const RowChevron(size: 18),
        SizedBox(width: measures.end + inset),
      ],
    );
    final radius = BorderRadius.circular(measures.radius);
    final fillInset = EdgeInsetsDirectional.only(
      start: measures.radius == 0 ? 0 : 8,
      end: measures.radius == 0
          ? 0
          : isDesktopPlatform
          ? 8
          : MornyeLetterIndex.width,
    );
    Widget result = Material(
      type: MaterialType.transparency,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (selected)
            Padding(
              padding: fillInset,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: focused
                      ? albumRowSelectionColor(colors)
                      : colors.onSurface.withValues(alpha: 0.12),
                  borderRadius: radius,
                ),
              ),
            ),
          if (!row.last && !isDesktopPlatform && !selected)
            PositionedDirectional(
              start: measures.start + measures.picture + measures.gap + inset,
              end: measures.end + inset,
              bottom: 0,
              height: 1 / MediaQuery.devicePixelRatioOf(context),
              child: ColoredBox(
                color: colors.onSurface.withValues(alpha: 0.16),
              ),
            ),
          Padding(
            padding: fillInset,
            child: InkWell(
              borderRadius: measures.radius == 0 ? null : radius,
              splashColor: rowSplash(context, Colors.transparent),
              highlightColor: rowHighlight(context, Colors.transparent),
              hoverColor: Colors.transparent,
              splashFactory: isDesktopPlatform ? NoSplash.splashFactory : null,
              onTap: open,
              child: const SizedBox.expand(),
            ),
          ),
          IgnorePointer(child: content),
        ],
      ),
    );
    if (entry != null) {
      result = DesktopContextMenuRegion(
        touch: true,
        onContextMenu: (position) =>
            _showRowMenu(context, entry, position, open),
        child: result,
      );
    }
    return Semantics(
      key: selected ? _shownRowKey : null,
      button: true,
      selected: shown == null ? null : selected,
      child: result,
    );
  }

  static String _countsOf(AppLocalizations l10n, LibraryBrowseEntry entry) =>
      switch (entry.albumCount) {
        final albums? when albums > 0 => l10n.libraryArtistAlbumsAndSongs(
          albums,
          entry.trackCount,
        ),
        _ => l10n.queueTrackCount(entry.trackCount),
      };
}

/// All but the first line of pixels at the top.
class _BelowEdge extends CustomClipper<Rect> {
  const _BelowEdge();

  @override
  Rect getClip(Size size) => Rect.fromLTRB(0, 1, size.width, size.height);

  @override
  bool shouldReclip(_BelowEdge oldClipper) => false;
}

enum _RowKind { heading, everyone, artist }

@immutable
class _ListRow {
  /// A letter, the favorites for null, or only room for an empty label.
  const _ListRow.heading(this.label)
    : kind = _RowKind.heading,
      entry = null,
      favorite = false,
      last = true;

  const _ListRow.everyone()
    : kind = _RowKind.everyone,
      label = null,
      entry = null,
      favorite = false,
      last = true;

  const _ListRow.artist(
    LibraryBrowseEntry this.entry, {
    this.favorite = false,
    required this.last,
  }) : kind = _RowKind.artist,
       label = null;

  final _RowKind kind;
  final String? label;
  final LibraryBrowseEntry? entry;

  /// In the favorites over the letters, which name the artist once more.
  final bool favorite;

  /// Ends its section, so no line follows it.
  final bool last;

  bool shows(_Shown shown) =>
      kind != _RowKind.heading &&
      entry?.artist == shown.artist &&
      favorite == shown.favorite;
}

@immutable
class _ListMeasures {
  const _ListMeasures({
    required this.row,
    required this.picture,
    required this.gap,
    required this.start,
    required this.end,
    required this.radius,
    required this.titleSize,
    required this.detailSize,
    required this.headingSize,
    required this.headingTop,
    required this.headingBottom,
    required this.scaler,
  });

  factory _ListMeasures.of(BuildContext context, _Form form) {
    final scaler = MediaQuery.textScalerOf(context);
    if (isDesktopPlatform) {
      return _ListMeasures(
        row: 48,
        picture: 36,
        gap: 10,
        start: 18,
        end: 18,
        radius: 9,
        titleSize: 14,
        detailSize: 12,
        headingSize: 12,
        headingTop: 12,
        headingBottom: 4,
        scaler: scaler,
      );
    }
    return form == _Form.pushed
        ? _ListMeasures(
            row: 64,
            picture: 48,
            gap: 14,
            start: 20,
            end: 26,
            radius: 0,
            titleSize: 17,
            detailSize: 15,
            headingSize: 17,
            headingTop: 16,
            headingBottom: 5,
            scaler: scaler,
          )
        : _ListMeasures(
            row: 56,
            picture: 40,
            gap: 12,
            start: 18,
            end: 28,
            radius: 12,
            titleSize: 16,
            detailSize: 13,
            headingSize: 15,
            headingTop: 14,
            headingBottom: 5,
            scaler: scaler,
          );
  }

  final double row;
  final double picture;
  final double gap;
  final double start;
  final double end;

  /// The corners of the shown row's fill; none on a phone, which shows none.
  final double radius;
  final double titleSize;
  final double detailSize;
  final double headingSize;
  final double headingTop;
  final double headingBottom;
  final TextScaler scaler;

  double extentOf(_ListRow row) {
    if (row.kind != _RowKind.heading) {
      return math.max(
        this.row,
        (scaler.scale(titleSize) * 1.25 + scaler.scale(detailSize) * 1.3 + 14)
            .ceilToDouble(),
      );
    }
    if (row.label?.isEmpty ?? false) return headingTop;
    return (headingTop + headingBottom + scaler.scale(headingSize) * 1.25)
        .ceilToDouble();
  }
}

/// The round pictures on screen. A page grows out of one, which stays empty
/// while its picture is away.
class _Faces {
  final _keys = <(String, String), GlobalKey<_ArtistFaceState>>{};
  final _shown = <_ArtistFaceState>{};
  final away = ValueNotifier<_ArtistFaceState?>(null);
  _ArtistFaceState? _tapped;

  void dispose() => away.dispose();

  /// The key of [artist]'s picture in one [part] of the list.
  GlobalKey<_ArtistFaceState> keyOf(String part, String artist) =>
      _keys.putIfAbsent((part, artist), GlobalKey.new);

  /// A page opens out of [face], which empties once the page has drawn it.
  void leave(_ArtistFaceState? face) => _tapped = face;

  void land() {
    _tapped = null;
    away.value = null;
  }

  /// Where [artist]'s picture sits in [page] with [covered] taken off its
  /// ends: the tapped one, or another of theirs once that is out of sight.
  Rect? bounds(
    String artist, {
    required RenderObject? page,
    required EdgeInsets covered,
  }) {
    if (page is! RenderBox || !page.hasSize) return null;
    final sight = covered.deflateRect(Offset.zero & page.size);
    Rect? of(_ArtistFaceState? face) {
      if (face == null || !face.mounted || face.widget.entry.artist != artist) {
        return null;
      }
      final box = face.context.findRenderObject();
      if (box is! RenderBox || !box.attached || !box.hasSize) return null;
      final rect = MatrixUtils.transformRect(
        box.getTransformTo(page),
        Offset.zero & box.size,
      );
      return sight.contains(rect.center) ? rect : null;
    }

    for (final face in [_tapped, ..._shown]) {
      final rect = of(face);
      if (rect == null) continue;
      if (away.value != face) {
        // Asked for while the page is built.
        scheduleMicrotask(() => away.value = face);
      }
      return rect;
    }
    return null;
  }
}

/// An artist's round picture in the list.
class _ArtistFace extends StatefulWidget {
  const _ArtistFace({
    super.key,
    required this.faces,
    required this.entry,
    required this.size,
  });

  final _Faces faces;
  final LibraryBrowseEntry entry;
  final double size;

  @override
  State<_ArtistFace> createState() => _ArtistFaceState();
}

class _ArtistFaceState extends State<_ArtistFace> {
  @override
  void initState() {
    super.initState();
    widget.faces._shown.add(this);
  }

  @override
  void dispose() {
    widget.faces._shown.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cacheWidth = (widget.size * MediaQuery.devicePixelRatioOf(context))
        .round();
    return SizedBox.square(
      dimension: widget.size,
      child: ValueListenableBuilder<_ArtistFaceState?>(
        valueListenable: widget.faces.away,
        builder: (context, away, child) =>
            Opacity(opacity: identical(away, this) ? 0 : 1, child: child),
        child: ClipOval(
          child: LibraryArtistPicture(
            artist: widget.entry.artist,
            cacheWidth: cacheWidth,
            fallback: (_) => LibraryBrowseArtwork(
              entry: widget.entry,
              cacheWidth: cacheWidth,
              localCacheExtent: cacheWidth,
            ),
          ),
        ),
      ),
    );
  }
}
