import 'dart:async';

import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/controllers/open_audio_controller.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/home_pin.dart';
import 'package:mornye/models/library_layout.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/models/library_source.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/library_genres_provider.dart';
import 'package:mornye/providers/library_source_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/routes/mornye_zoom_route.dart';
import 'package:mornye/widgets/album_detail_header.dart' show libraryAlbumTitle;
import 'package:mornye/widgets/album_gap_fill_sheet.dart';
import 'package:mornye/widgets/album_related_shelves.dart'
    show openLibraryAlbum;
import 'package:mornye/providers/library_song_reads.dart';
import 'package:mornye/screens/library_artist_screen.dart';
import 'package:mornye/screens/library_directory_screen.dart';
import 'package:mornye/screens/library_mix_screen.dart';
import 'package:mornye/screens/listening_rewind_screen.dart';
import 'package:mornye/screens/settings/library_settings_page.dart';
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/screens/settings/places/settings_place_route.dart';
import 'package:mornye/services/album_completeness.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/library_artist_name.dart';
import 'package:mornye/utils/library_source_options.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/open_audio_button.dart';
import 'package:mornye/widgets/tv_navigation.dart';
import 'package:mornye/widgets/app_refresh_indicator.dart';
import 'package:mornye/widgets/app_search_field.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_album_grid.dart';
import 'package:mornye/widgets/desktop/desktop_navigation.dart'
    show desktopSidebarLink;
import 'package:mornye/widgets/desktop/desktop_top_row.dart'
    show DesktopWindowButtonRoom;
import 'package:mornye/widgets/desktop/desktop_window.dart'
    show desktopTitleBarHeightFor;
import 'package:mornye/widgets/desktop/hover_play_button.dart';
import 'package:mornye/widgets/desktop/track_table.dart'
    show albumRowSelectionColor;
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/home_pin_action.dart';
import 'package:mornye/widgets/library_artist_picture.dart';
import 'package:mornye/widgets/loaded_sliver_fade_in.dart';
import 'package:mornye/widgets/local_library_artwork_builder.dart';
import 'package:mornye/widgets/library_search_results.dart';
import 'package:mornye/widgets/library_source_note.dart';
import 'package:mornye/widgets/library_selection_playback_actions.dart'
    show enqueueLibraryItemsWithFeedback;
import 'package:mornye/widgets/motion/room_switcher.dart';
import 'package:mornye/widgets/playlist_picker_sheet.dart';
import 'package:mornye/widgets/song_share_sheet.dart' show showSongShare;
import 'package:mornye/widgets/mornye_library_sections.dart';
import 'package:mornye/widgets/mornye_tablet_scope.dart';
import 'package:mornye/widgets/scaled_drag_proxy.dart';
import 'package:mornye/widgets/shelf_tile_ink.dart';
import 'package:mornye/widgets/sliver_layout_info_builder.dart';
import 'package:mornye/widgets/track_card.dart';

/// [recent] is the desktop's Library root: albums by when they were added,
/// in periods, as the reference app's Recently Added.
enum MornyeLibraryPage { overview, albums, artists, genres, recent }

/// One of Recently Added's periods and its albums, newest first.
typedef _AddedPeriod = ({String name, List<LibraryBrowseEntry> rows});

class MornyeLibraryScreen extends ConsumerStatefulWidget {
  const MornyeLibraryScreen({
    super.key,
    required this.onOpenSection,
    this.page = MornyeLibraryPage.overview,
    this.artist,
    this.toolbar,
    this.embedded = false,
    this.toolbarSearch,
  });

  final ValueChanged<String> onOpenSection;
  final MornyeLibraryPage page;
  final String? artist;

  /// Shown above the albums of [artist] in place of the Artist Page link.
  final Widget? toolbar;

  /// The detail pane beside the desktop artist list: its toolbar has no
  /// search field and no band.
  final bool embedded;

  /// The artist list's field, which ends an [embedded] pane's toolbar.
  final Widget? toolbarSearch;

  @override
  ConsumerState<MornyeLibraryScreen> createState() =>
      _MornyeLibraryScreenState();
}

class _MornyeLibraryScreenState extends ConsumerState<MornyeLibraryScreen>
    with TickerProviderStateMixin {
  final _scroll = ScrollController();
  final _search = TextEditingController();

  /// From 0 at rest to 1 while the overview's rows are edited.
  late final AnimationController _edit = AnimationController(vsync: this);
  late final Animation<double> _restShown = ReverseAnimation(_edit);

  /// The header's swap to Done, on the glass morph spring.
  late final AnimationController _editHeader = AnimationController.unbounded(
    vsync: this,
  );
  bool _editing = false;
  Timer? _debounce;
  bool _showSearch = false;

  String? _completeness;
  String _query = '';
  late String _sort;
  List<LibraryBrowseEntry> _rows = const [];
  bool _loading = true;
  bool _hasMore = false;

  /// The desktop album a press selected, ringed in the accent color.
  String? _selectedAlbum;

  /// Desktop shows Artists as a list beside the chosen artist's page, as
  /// the reference app does, in a pane with room for the two.
  bool get _artistSplit =>
      _artists && isDesktopPlatform && widget.artist == null && !_narrowPane;

  static const _artistListWidth = 300.0;

  /// The narrowest pane that holds the split list and a page beside it.
  static const _splitMinWidth = 520.0;
  bool _narrowPane = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _narrowPane = MediaQuery.sizeOf(context).width < _splitMinWidth;
  }

  /// The artist a click chose in the split list.
  String? _selectedArtist;

  /// Keeps the split's field, and its focus, when the detail pane changes
  /// artist under it.
  final _splitSearchKey = GlobalKey();

  /// Held by the split list after a click on a row: its shown row is then
  /// filled in the accent and the arrow keys move it, else in gray.
  final _artistListFocus = FocusNode(debugLabel: 'artist list');

  /// The split list's shown row, kept in view as the arrow keys move it.
  final _shownRowKey = GlobalKey();

  /// Mornye's split list starts with All Artists, which shows every
  /// artist's albums in turn until a click chooses one artist.
  bool _hasAllArtists(BuildContext context) => _artistSplit && context.isMornye;

  /// The artist the split's detail pane shows: the chosen one, else the
  /// first; null on All Artists.
  String? _shownArtist(BuildContext context) =>
      _selectedArtist ??
      (_hasAllArtists(context) ? null : _rows.firstOrNull?.artist);

  /// Chooses the list's row for [name], an artist as its albums credit it.
  void _showArtist(String name) {
    final key = libraryArtistKey(name);
    setState(
      () => _selectedArtist =
          _rows
              .where((row) => libraryArtistKey(row.artist) == key)
              .firstOrNull
              ?.artist ??
          name,
    );
  }

  bool get _overview => widget.page == MornyeLibraryPage.overview;
  bool get _artists => widget.page == MornyeLibraryPage.artists;
  bool get _genres => widget.page == MornyeLibraryPage.genres;
  bool get _recent => widget.page == MornyeLibraryPage.recent;

  /// Recently Added's period headings after the first, whose name the
  /// toolbar shows; [_topPeriod] is the one scrolled under the toolbar.
  final _periodKeys = <GlobalKey>[];
  final _topPeriod = ValueNotifier(0);
  bool _topPeriodQueued = false;

  /// The overview on phones and tablets, whose rows can be edited. Desktop
  /// lists its sections in the sidebar and keeps the plain overview.
  bool get _phoneOverview => _overview && !isDesktopPlatform;

  /// Whether the edit rows show, including on their way in or out.
  bool get _editShown => _editing || _edit.value > 0;

  /// Albums and Artists follow the Library's source choice. An artist's
  /// own albums, Recently Added and the overview's shelf show every source.
  bool get _followsSource =>
      widget.artist == null &&
      (_artists || widget.page == MornyeLibraryPage.albums);
  String? get _source =>
      _followsSource ? ref.read(librarySourceProvider) : null;
  LibraryBrowseRequest get _request => (
    artists: _artists,
    artist: widget.artist,
    search: _query,
    sort: _sort,
    limit: 40,
    completeness: _completeness,
    source: _source,
  );

  /// Repaints the split list's shown row when the window goes to the back.
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onStateChange: (_) {
        if (_artistSplit && _artistListFocus.hasFocus) setState(() {});
      },
    );
    _sort = _overview || _recent
        ? 'latest'
        : _artists || _genres
        ? 'a-z'
        : ref.read(settingsProvider).libraryAlbumSortMode;
    _scroll.addListener(() {
      if (_recent) _queueTopPeriod();
      // Genres arrive in one read.
      if (_hasMore &&
          _scroll.position.extentAfter < 500 &&
          !_loading &&
          !_genres &&
          !_editing &&
          !(_overview && _query.isNotEmpty)) {
        unawaited(
          ref.read(libraryBrowseProvider(_request).notifier).loadMore(),
        );
      }
    });
  }

  /// Finds the top period once the scrolled frame is laid out; until then
  /// the headings still sit where the last frame put them.
  void _queueTopPeriod() {
    if (_topPeriodQueued) return;
    _topPeriodQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _topPeriodQueued = false;
      if (mounted) _findTopPeriod();
    });
  }

  /// The last period whose heading has gone under the toolbar band.
  void _findTopPeriod() {
    final view = context.findRenderObject();
    var top = 0;
    for (var i = _periodKeys.length - 1; i > 0; i--) {
      final heading = _periodKeys[i].currentContext?.findRenderObject();
      if (view is! RenderBox || heading is! RenderBox || !heading.attached) {
        continue;
      }
      final y = heading.localToGlobal(Offset.zero, ancestor: view).dy;
      if (y < desktopTitleBarHeightFor(context)) {
        top = i;
        break;
      }
    }
    _topPeriod.value = top;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _edit.dispose();
    _editHeader.dispose();
    _topPeriod.dispose();
    _scroll.dispose();
    _search.dispose();
    _artistListFocus.dispose();
    _lifecycle.dispose();
    super.dispose();
  }

  /// Enters or leaves editing the overview's rows. Every change is saved as
  /// it is made, so leaving only hides the unchecked rows.
  void _setEditing(bool editing) {
    if (_editing == editing) return;
    if (editing) FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _editing = editing);
    final target = editing ? 1.0 : 0.0;
    final still = MediaQuery.disableAnimationsOf(context);
    for (final (controller, spring) in [
      (_edit, MornyeMotion.standardSpring),
      (_editHeader, MornyeMotion.glassMorphSpring),
    ]) {
      if (still) {
        controller.value = target;
        continue;
      }
      controller
          .animateWith(
            SpringSimulation(
              spring,
              controller.value,
              target,
              controller.velocity,
              snapToEnd: true,
            ),
          )
          .whenCompleteOrCancel(() {
            // Drops the rows that left and brings back what editing hid.
            if (mounted && identical(controller, _edit)) setState(() {});
          });
    }
    // The rows sit at the top; what editing hides lies below them.
    if (editing && _scroll.hasClients && _scroll.offset > 0) {
      final motion = AppMotion.surface(context);
      if (motion.duration == Duration.zero) {
        _scroll.jumpTo(0);
      } else {
        unawaited(
          _scroll.animateTo(0, duration: motion.duration, curve: motion.curve),
        );
      }
    }
  }

  void _toggleSection(LibrarySection section) {
    final layout = ref.read(settingsProvider).libraryLayout;
    final shown = layout.shows(section);
    // The overview keeps at least one row.
    if (shown && layout.sections.where(layout.shows).length <= 1) return;
    ref
        .read(settingsProvider.notifier)
        .setLibraryLayout(layout.withVisible(section, !shown));
  }

  void _moveSection(int from, int to) {
    final layout = ref.read(settingsProvider).libraryLayout;
    final sections = layout.sections;
    sections.insert(to, sections.removeAt(from));
    ref
        .read(settingsProvider.notifier)
        .setLibraryLayout(layout.withOrder(sections));
  }

  (IconData, String) _sectionLook(LibrarySection section) => switch (section) {
    LibrarySection.playlists => (
      Icons.queue_music,
      context.l10n.searchPlaylists,
    ),
    LibrarySection.artists => (Icons.mic_none, context.l10n.searchArtists),
    LibrarySection.albums => (Icons.album_outlined, context.l10n.searchAlbums),
    LibrarySection.songs => (
      Icons.music_note_outlined,
      context.l10n.searchSongs,
    ),
    LibrarySection.genres => (
      Icons.category_outlined,
      context.l10n.libraryGenres,
    ),
    LibrarySection.folders => (
      Icons.folder_outlined,
      context.l10n.libraryFolders,
    ),
    LibrarySection.downloads => (
      Icons.download_for_offline_outlined,
      context.l10n.libraryDownloads,
    ),
  };

  void _openSection(LibrarySection section) {
    switch (section) {
      case LibrarySection.playlists:
        widget.onOpenSection('playlists');
      case LibrarySection.artists:
        _openPage(MornyeLibraryPage.artists);
      case LibrarySection.albums:
        _openPage(MornyeLibraryPage.albums);
      case LibrarySection.songs:
        widget.onOpenSection('all');
      case LibrarySection.genres:
        _openPage(MornyeLibraryPage.genres);
      case LibrarySection.folders:
        unawaited(
          pushPage<void>(context, (_) => const LibraryDirectoryScreen()),
        );
      case LibrarySection.downloads:
        widget.onOpenSection('downloads');
    }
    // A tablet's sidebar, opened over that page, marks its place. The shell
    // clears it when the overview is back.
    if (MornyeTabletScope.maybeOf(context) != null) {
      desktopSidebarLink.value = section.name;
    }
  }

  /// The overview's rows: the person's sections, every one while editing,
  /// then Open audio, which editing sets aside.
  List<Widget> _buildSectionSlivers(double listInset) {
    final colors = Theme.of(context).colorScheme;
    final layout = ref.watch(settingsProvider.select((s) => s.libraryLayout));
    final sections = _editShown ? layout.sections : layout.shownSections;
    final padding = EdgeInsets.symmetric(
      horizontal:
          mornyePageMargin() - MornyeLibrarySectionRow.padding + listInset,
    );
    final tablet = MornyeTabletScope.maybeOf(context);
    if (tablet != null && !_editShown) {
      return [
        SliverToBoxAdapter(
          // The sidebar beside the page lists them already.
          child: MornyeSidebarFold(
            folded: tablet.besideSidebar,
            child: Padding(
              padding: padding.copyWith(bottom: 20),
              child: Column(children: _sectionPairs(sections)),
            ),
          ),
        ),
      ];
    }
    return [
      SliverPadding(
        padding: padding,
        sliver: SliverReorderableList(
          proxyDecorator: (child, index, animation) => ScaledDragProxy(
            animation: animation,
            child: Material(
              color: colors.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(12),
              child: child,
            ),
          ),
          itemCount: sections.length,
          onReorderStart: (_) => HapticFeedback.selectionClick(),
          onReorderItem: _moveSection,
          itemBuilder: (context, index) {
            final section = sections[index];
            return _sectionRow(
              section,
              index: index,
              checked: layout.shows(section),
              onMoveUp: index > 0 ? () => _moveSection(index, index - 1) : null,
              onMoveDown: index < sections.length - 1
                  ? () => _moveSection(index, index + 1)
                  : null,
            );
          },
        ),
      ),
      SliverPadding(
        padding: padding.copyWith(bottom: 20),
        sliver: SliverToBoxAdapter(child: _openAudioRow()),
      ),
    ];
  }

  /// A tablet's rows two by two, which one column would stretch over the
  /// whole page.
  List<Widget> _sectionPairs(List<LibrarySection> sections) {
    final rows = [
      for (final (index, section) in sections.indexed)
        _sectionRow(section, index: index),
      _openAudioRow(),
    ];
    return [
      for (var index = 0; index < rows.length; index += 2)
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: rows[index]),
            const SizedBox(width: 20),
            Expanded(
              child: index + 1 < rows.length
                  ? rows[index + 1]
                  : const SizedBox.shrink(),
            ),
          ],
        ),
    ];
  }

  Widget _sectionRow(
    LibrarySection section, {
    required int index,
    bool checked = true,
    VoidCallback? onMoveUp,
    VoidCallback? onMoveDown,
  }) {
    final (icon, label) = _sectionLook(section);
    Widget row({int badge = 0}) => MornyeLibrarySectionRow(
      index: index,
      icon: icon,
      label: label,
      edit: _edit,
      editing: _editing,
      checked: checked,
      badge: badge,
      onOpen: () => _openSection(section),
      onToggle: () => _toggleSection(section),
      onMoveUp: onMoveUp,
      onMoveDown: onMoveDown,
    );
    if (section != LibrarySection.downloads) {
      return KeyedSubtree(key: ValueKey(section), child: row());
    }
    return Consumer(
      key: ValueKey(section),
      builder: (context, ref, _) => row(
        badge: ref.watch(
          downloadQueueLookupProvider.select(
            (s) => s.notCompletedItemIds.length,
          ),
        ),
      ),
    );
  }

  /// Plays files without adding them to the Library; not a section.
  Widget _openAudioRow() => Consumer(
    builder: (rowContext, ref, _) => MornyeLibrarySectionRow(
      index: 0,
      icon: CupertinoIcons.waveform,
      label: context.l10n.openAudio,
      edit: _edit,
      editing: _editing,
      editable: false,
      onOpen: ref.watch(openAudioControllerProvider)
          ? null
          : () => showOpenAudioMenu(rowContext, ref),
    ),
  );

  void _searchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted || _query == value.trim()) return;
      setState(() => _query = value.trim());
    });
  }

  /// Shows or hides the search field; hiding it also ends the search.
  void _toggleSearch() {
    if (!_showSearch) {
      setState(() => _showSearch = true);
      return;
    }
    _debounce?.cancel();
    _search.clear();
    setState(() {
      _showSearch = false;
      _query = '';
    });
  }

  void _openPage(MornyeLibraryPage page) {
    pushPage<void>(
      context,
      (_) => Scaffold(
        body: MornyeLibraryScreen(
          page: page,
          onOpenSection: widget.onOpenSection,
        ),
      ),
    );
  }

  void _openArtist(String artist) =>
      pushPage<void>(context, (_) => LibraryArtistScreen(artist: artist));

  /// Shows [artist], or All Artists for null, after a click in the split
  /// list, which then takes the keyboard.
  void _pickArtist(String? artist) {
    _artistListFocus.requestFocus();
    setState(() => _selectedArtist = artist);
  }

  /// The split list's shown row in Mornye: accent and white text while the
  /// list has the keyboard in the front window, else gray (white 12% on the
  /// dark page, as measured) under the usual text.
  bool _shownRowEmphasized(BuildContext context) {
    if (!context.isMornye) return true;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    return _artistListFocus.hasFocus &&
        (lifecycle == null || lifecycle == AppLifecycleState.resumed);
  }

  Color _shownRowText(BuildContext context, ColorScheme colors) =>
      _shownRowEmphasized(context) ? Colors.white : colors.onSurface;

  /// [row] over the shown row's rounded fill.
  Widget _shownRowFill(BuildContext context, ColorScheme colors, Widget row) =>
      Stack(
        key: _shownRowKey,
        children: [
          Positioned.fill(
            left: 10,
            right: 10,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: _shownRowEmphasized(context)
                    ? albumRowSelectionColor(colors)
                    : Color.alphaBlend(
                        colors.onSurface.withValues(alpha: 0.12),
                        colors.surface,
                      ),
                borderRadius: BorderRadius.circular(7),
              ),
            ),
          ),
          row,
        ],
      );

  /// Up and down move the split list's shown row while it has the keyboard,
  /// keeping the row in view.
  KeyEventResult _onArtistListKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final step = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowDown => 1,
      LogicalKeyboardKey.arrowUp => -1,
      _ => 0,
    };
    if (step == 0) return KeyEventResult.ignored;
    final names = [
      if (_hasAllArtists(context)) null,
      for (final row in _rows) row.artist,
    ];
    final at = names.indexOf(_shownArtist(context));
    final next = (at + step).clamp(0, names.length - 1);
    if (names.isEmpty || next == at) return KeyEventResult.handled;
    setState(() => _selectedArtist = names[next]);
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

  /// The split list's first row: a microphone glyph where the artists'
  /// pictures sit, in the artist rows' 54pt.
  Widget _buildAllArtistsRow(BuildContext context, ColorScheme colors) {
    final selected = _selectedArtist == null;
    final row = Column(
      children: [
        InkWell(
          onTap: () => _pickArtist(null),
          hoverColor: Colors.transparent,
          highlightColor: Colors.transparent,
          splashFactory: NoSplash.splashFactory,
          child: SizedBox(
            height: 53,
            child: Row(
              children: [
                const SizedBox(width: 19),
                SizedBox.square(
                  dimension: 36,
                  child: Icon(
                    CupertinoIcons.music_mic,
                    size: 26,
                    color: colors.onSurface.withValues(alpha: 0.55),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    context.l10n.libraryAllArtists,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontSize: 13,
                      color: selected
                          ? _shownRowText(context, colors)
                          : colors.onSurface,
                    ),
                  ),
                ),
                const SizedBox(width: 19),
              ],
            ),
          ),
        ),
        Divider(
          height: 1,
          thickness: 1,
          color: selected || _selectedArtist == _rows.firstOrNull?.artist
              ? Colors.transparent
              : colors.onSurface.withValues(alpha: 0.13),
          indent: 64,
          endIndent: 19,
        ),
      ],
    );
    return selected ? _shownRowFill(context, colors, row) : row;
  }

  /// The Library's genres whose name holds the search text.
  LibraryBrowseState _genreRows(List<LibraryBrowseEntry> genres) {
    final query = LibraryDatabase.normalizeLookupText(_query);
    return LibraryBrowseState(
      query.isEmpty
          ? genres
          : [
              for (final genre in genres)
                if (LibraryDatabase.normalizeLookupText(
                  genre.name,
                ).contains(query))
                  genre,
            ],
      hasMore: false,
    );
  }

  Future<void> _openAlbum(LibraryBrowseEntry entry) =>
      openLibraryAlbum(context, entry);

  Future<List<LocalLibraryItem>> _loadLocalAlbum(
    LibraryBrowseEntry entry,
  ) async {
    final rows = await LibraryDatabase.instance.getQueueLocalAlbumTracksByKey(
      entry.key,
    );
    return rows.map(LocalLibraryItem.fromJson).toList(growable: false);
  }

  /// Desktop shows the choices as a checked menu below [buttonContext];
  /// returns null there and on phones, where the caller opens its sheet.
  Future<String?>? _chooseFromMenu(
    BuildContext buttonContext,
    List<(String, String, IconData)> options,
    String current,
  ) {
    final position = isDesktopPlatform
        ? contextMenuPositionBelow(buttonContext)
        : null;
    if (position == null) return null;
    final chosen = Completer<String?>();
    showContextMenu(
      buttonContext,
      position: position,
      groups: [
        [
          for (final option in options)
            ContextMenuAction(
              icon: option.$3,
              label: option.$2,
              checked: option.$1 == current,
              onSelected: () => chosen.complete(option.$1),
            ),
        ],
      ],
    ).whenComplete(() {
      if (!chosen.isCompleted) chosen.complete(null);
    });
    return chosen.future;
  }

  Future<void> _chooseSort(BuildContext buttonContext) async {
    final options = [
      ('a-z', context.l10n.searchSortTitleAZ, Icons.sort_by_alpha),
      ('latest', context.l10n.libraryRecentlyAdded, Icons.schedule),
      if (!_artists) ...[
        (
          'year-asc',
          context.l10n.libraryFilterSortYearAsc,
          Icons.event_outlined,
        ),
        (
          'year-desc',
          context.l10n.libraryFilterSortYearDesc,
          Icons.event_outlined,
        ),
        (
          'size-desc',
          context.l10n.libraryFilterSortSizeLargest,
          Icons.storage_outlined,
        ),
        (
          'size-asc',
          context.l10n.libraryFilterSortSizeSmallest,
          Icons.storage_outlined,
        ),
      ],
    ];
    final selected =
        await (_chooseFromMenu(buttonContext, options, _sort) ??
            showAppBottomSheet<String>(
              context: context,
              builder: (context) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final option in options)
                    ListTile(
                      title: Text(option.$2),
                      selected: _sort == option.$1,
                      selectedColor: Theme.of(context).colorScheme.onSurface,
                      trailing: _sort == option.$1
                          ? Icon(context.adaptiveIcon(Icons.check))
                          : null,
                      onTap: () => Navigator.pop(context, option.$1),
                    ),
                ],
              ),
            ));
    if (!mounted || selected == null || selected == _sort) return;
    if (!_artists && !_overview) {
      ref.read(settingsProvider.notifier).setLibraryAlbumSortMode(selected);
    }
    setState(() {
      _sort = selected;
      _rows = const [];
    });
    _scroll.jumpTo(0);
  }

  Future<void> _chooseCompleteness(BuildContext buttonContext) async {
    final options = [
      ('', context.l10n.libraryFilterAll, Icons.album_outlined),
      (
        incompleteAlbumFilter,
        context.l10n.libraryFilterIncompleteAlbums,
        Icons.rule,
      ),
      (
        unknownAlbumCompletenessFilter,
        context.l10n.libraryAlbumCompletenessUnknown,
        Icons.help_outline,
      ),
    ];
    final selected =
        await (_chooseFromMenu(buttonContext, options, _completeness ?? '') ??
            showAppBottomSheet<String>(
              context: context,
              builder: (context) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final option in options)
                    ListTile(
                      title: Text(option.$2),
                      selected: (_completeness ?? '') == option.$1,
                      selectedColor: Theme.of(context).colorScheme.onSurface,
                      trailing: (_completeness ?? '') == option.$1
                          ? Icon(context.adaptiveIcon(Icons.check))
                          : null,
                      onTap: () => Navigator.pop(context, option.$1),
                    ),
                ],
              ),
            ));
    if (!mounted || selected == null || selected == (_completeness ?? '')) {
      return;
    }
    setState(() {
      _completeness = selected.isEmpty ? null : selected;
      _rows = const [];
    });
    _scroll.jumpTo(0);
  }

  IconData _sourceIcon(LibrarySourceOption option) => option.folder
      ? Icons.folder_outlined
      : switch (option.value) {
          LibrarySource.onDevice => Icons.devices,
          LibrarySource.downloaded => Icons.download_outlined,
          LibrarySource.local => Icons.folder_copy_outlined,
          _ => Icons.library_music_outlined,
        };

  /// Albums' filters: the Library's source, which Songs, Artists and the
  /// search share, then the albums to show. Each applies on tap.
  Future<void> _chooseFilters(BuildContext buttonContext) async {
    final l10n = context.l10n;
    final sources = readLibrarySourceOptions(context, ref);
    final source = ref.read(librarySourceProvider);
    final completeness = _completeness ?? '';
    final albums = [
      ('', l10n.libraryFilterAll, Icons.album_outlined),
      (incompleteAlbumFilter, l10n.libraryFilterIncompleteAlbums, Icons.rule),
      (
        unknownAlbumCompletenessFilter,
        l10n.libraryAlbumCompletenessUnknown,
        Icons.help_outline,
      ),
    ];
    // (true, value) picks a source, (false, value) the albums to show.
    final (bool, String?)? selected;
    final position = isDesktopPlatform
        ? contextMenuPositionBelow(buttonContext)
        : null;
    if (position != null) {
      final chosen = Completer<(bool, String?)?>();
      showContextMenu(
        buttonContext,
        position: position,
        groups: [
          [
            for (final option in sources)
              ContextMenuAction(
                icon: _sourceIcon(option),
                label: librarySourceOptionText(l10n, option),
                checked: option.value == source,
                // A folder that is away has no songs to show.
                onSelected: option.available
                    ? () => chosen.complete((true, option.value))
                    : null,
              ),
          ],
          [
            for (final option in albums)
              ContextMenuAction(
                icon: option.$3,
                label: option.$2,
                checked: option.$1 == completeness,
                onSelected: () => chosen.complete((false, option.$1)),
              ),
          ],
        ],
      ).whenComplete(() {
        if (!chosen.isCompleted) chosen.complete(null);
      });
      selected = await chosen.future;
    } else {
      selected = await showAppScrollableBottomSheet<(bool, String?)>(
        context: context,
        title: l10n.libraryFilterTitle,
        builder: (sheetContext, controller) {
          Widget heading(String text) => Padding(
            padding: EdgeInsets.fromLTRB(
              sheetContext.tokens.gapXl,
              12,
              sheetContext.tokens.gapXl,
              4,
            ),
            child: Text(
              text,
              style: Theme.of(
                sheetContext,
              ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
            ),
          );
          return SingleChildScrollView(
            key: const ValueKey('library-album-filters'),
            controller: controller,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                heading(l10n.libraryFilterSource),
                AppSheetOptions(
                  children: [
                    for (final option in sources)
                      if (option.available)
                        AppSheetOption.choice(
                          title: Text(option.label),
                          selected: option.value == source,
                          onTap: () =>
                              Navigator.pop(sheetContext, (true, option.value)),
                        )
                      else
                        AppSheetOption(
                          title: Text(option.label),
                          subtitle: Text(l10n.librarySourceNotAvailable),
                          enabled: false,
                        ),
                  ],
                ),
                heading(l10n.historyFilterAlbums),
                AppSheetOptions(
                  children: [
                    for (final option in albums)
                      AppSheetOption.choice(
                        title: Text(option.$2),
                        selected: option.$1 == completeness,
                        onTap: () =>
                            Navigator.pop(sheetContext, (false, option.$1)),
                      ),
                  ],
                ),
              ],
            ),
          );
        },
      );
    }
    if (!mounted || selected == null) return;
    final (isSource, value) = selected;
    if (isSource) {
      // The listener in build starts the list over.
      ref.read(librarySourceProvider.notifier).choose(value);
      return;
    }
    if (value == null || value == completeness) return;
    setState(() {
      _completeness = value.isEmpty ? null : value;
      _rows = const [];
    });
    _scroll.jumpTo(0);
  }

  Widget _buildCompletenessBadge(AlbumCompleteness completeness) {
    final colors = Theme.of(context).colorScheme;
    final expected = completeness.expected;
    final label = completeness.status == 'unknown'
        ? context.l10n.libraryAlbumCompletenessUnknown
        : expected == null
        ? context.l10n.libraryFilterIncompleteAlbums
        : context.l10n.libraryAlbumMissingTracks(
            completeness.present,
            expected,
            expected - completeness.present,
          );
    return Tooltip(
      message: label,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: colors.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          completeness.badge,
          style: TextStyle(
            color: colors.onSurface,
            fontSize: 12,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }

  /// [rows] newest first, split into the periods Recently Added heads them
  /// with: the past month, three, six and twelve months, then each year.
  List<_AddedPeriod> _addedPeriods(List<LibraryBrowseEntry> rows) {
    final l10n = context.l10n;
    final now = DateTime.now();
    DateTime monthsBack(int months) =>
        DateTime(now.year, now.month - months, now.day);
    final windows = [
      (monthsBack(1), l10n.libraryAddedThisMonth),
      for (final months in const [3, 6, 12])
        (monthsBack(months), l10n.libraryAddedLastMonths(months)),
    ];
    final periods = <_AddedPeriod>[];
    for (final row in rows) {
      final added = row.addedAt;
      final name = added == null
          ? null
          : windows.where((w) => !added.isBefore(w.$1)).firstOrNull?.$2 ??
                '${added.year}';
      // An album with no known time joins the period before it.
      if (periods.isEmpty || (name != null && periods.last.name != name)) {
        periods.add((name: name ?? l10n.libraryRecentlyAdded, rows: [row]));
      } else {
        periods.last.rows.add(row);
      }
    }
    while (_periodKeys.length < periods.length) {
      _periodKeys.add(GlobalKey());
    }
    return periods;
  }

  Widget _searchField({required bool compact}) {
    final field = AppSearchField(
      key: compact ? const ValueKey('library-toolbar-search') : null,
      controller: _search,
      compact: compact,
      // The toolbar leaves Space and the other playback keys alone.
      autofocus: !compact,
      hintText: compact
          ? _toolbarSearchHint(context)
          : context.l10n.librarySearchHint,
      clearTooltip: context.l10n.dialogClear,
      samplesBackdrop: false,
      onChanged: _searchChanged,
      onClear: () {
        _search.clear();
        _searchChanged('');
      },
    );
    if (!compact) return field;
    // As wide as a Mac toolbar's, less in a narrow window.
    return SizedBox(
      key: _artistSplit ? _splitSearchKey : null,
      width: DesktopWindowButtonRoom.searchWidth(
        context,
        buttons: _overview ? 1 : 2,
      ),
      child: field,
    );
  }

  /// The toolbar field names the page it searches, as the reference's.
  String _toolbarSearchHint(BuildContext context) {
    final l10n = context.l10n;
    final section = widget.artist != null || _overview
        ? null
        : _recent
        ? l10n.libraryRecentlyAdded
        : _artists
        ? l10n.searchArtists
        : _genres
        ? l10n.libraryGenres
        : l10n.searchAlbums;
    return section == null
        ? l10n.librarySearchHint
        : l10n.libraryFindIn(section);
  }

  /// A period's name over its covers, 17pt bold as the reference's.
  /// Measured: its capitals 290.5pt under the covers above, 51pt over the
  /// next covers.
  /// [key] marks the name itself, so the toolbar takes it over once the
  /// name reaches the band.
  Widget _buildPeriodHeading(String name, double listInset, Key key) => Padding(
    padding: EdgeInsetsDirectional.fromSTEB(
      33.5 + listInset,
      19.5,
      33.5 + listInset,
      33.5,
    ),
    child: Semantics(
      header: true,
      child: Text(
        name,
        key: key,
        style: Theme.of(context).textTheme.titleLarge?.copyWith(
          fontSize: 17,
          fontWeight: FontWeight.bold,
          color: Theme.of(context).brightness == Brightness.dark
              ? Colors.white
              : null,
        ),
      ),
    ),
  );

  /// A Material phone's or tablet's artist page borrows this screen; its
  /// albums take the measures of the Library's own grid.
  bool get _materialTouch =>
      materialRefreshedLayout(context) && !isDesktopPlatform;

  double get _touchMargin => _materialTouch ? 16 : mornyePageMargin();

  double _materialCaptionHeight(BuildContext context) {
    final text = Theme.of(context).textTheme;
    // As the Library's grid: 8 above the title and 4 to spare.
    return textLineHeight(context, text.bodyMedium, 20) +
        textLineHeight(context, text.bodySmall, 16) +
        12;
  }

  /// Album covers in a grid. Desktop covers start [top] under the toolbar
  /// band or a period's name.
  Widget _buildAlbumGrid(
    List<LibraryBrowseEntry> rows,
    ColorScheme colors,
    double listInset, {
    double top = 30,
  }) => SliverPadding(
    padding: isDesktopPlatform
        ? EdgeInsets.fromLTRB(
            DesktopAlbumGrid.edge + listInset,
            top,
            DesktopAlbumGrid.edge + listInset,
            0,
          )
        : EdgeInsets.symmetric(horizontal: _touchMargin + listInset),
    sliver: SliverLayoutInfoBuilder(
      select: (constraints) => constraints.crossAxisExtent,
      builder: (context, crossAxisExtent) {
        // ~160dp covers: two on phones, more columns rather than giant
        // covers on tablets. Desktop windows take ~200pt covers 20pt apart
        // (209 at a 1400pt window, as the reference app), with two caption
        // lines for the title.
        final material = _materialTouch;
        final spacing = material ? 12.0 : mornyeTileGap;
        final columns = (crossAxisExtent / 160).floor().clamp(2, 8);
        final width = (crossAxisExtent - spacing * (columns - 1)) / columns;
        // Every phone/tablet tile has the same square cover. Resolve its
        // decode size once here instead of laying out each image to find it.
        final coverExtent = isDesktopPlatform || width <= 0
            ? null
            : (width * MediaQuery.devicePixelRatioOf(context)).ceil();
        return SliverGrid.builder(
          gridDelegate: isDesktopPlatform
              ? DesktopAlbumGrid.delegate(context, crossAxisExtent)
              : SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  crossAxisSpacing: spacing,
                  mainAxisSpacing: material ? 20 : mornyeTileGap - 4,
                  mainAxisExtent:
                      width +
                      (material
                          ? _materialCaptionHeight(context)
                          : mornyeTileCaption(context)),
                ),
          itemCount: rows.length,
          itemBuilder: (context, index) {
            final entry = rows[index];
            return DesktopContextMenuRegion(
              touch: true,
              onContextMenu: (position) => _showAlbumMenu(entry, position),
              child: _buildAlbumTile(entry, colors, coverExtent: coverExtent),
            );
          },
        );
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    if (_artists) {
      ref.listen(settingsProvider.select((s) => s.libraryArtistGrouping), (
        _,
        _,
      ) {
        setState(() {
          _selectedArtist = null;
          _rows = const [];
        });
        if (_scroll.hasClients) _scroll.jumpTo(0);
      });
    }
    // A source chosen here or on another Library page starts the list over.
    ref.listen(librarySourceProvider, (_, _) {
      if (!mounted || !_followsSource) return;
      setState(() => _rows = const []);
      if (_scroll.hasClients) _scroll.jumpTo(0);
    });
    final source = _followsSource || _overview
        ? ref.watch(librarySourceProvider)
        : null;
    final searchingLibrary = _overview && _query.isNotEmpty && !_editShown;
    // What editing hides goes once the rows have settled.
    final restHidden = _editing && _edit.value >= 1;
    Widget rest(Widget sliver) => _phoneOverview
        ? SliverFadeTransition(opacity: _restShown, sliver: sliver)
        : sliver;
    final listInset = _artistSplit ? 0.0 : wideListInset(context);
    final result = searchingLibrary
        ? const AsyncData(LibraryBrowseState([], hasMore: false))
        : _genres
        ? ref.watch(libraryGenresProvider).whenData(_genreRows)
        : ref.watch(libraryBrowseProvider(_request));
    _loading = result.isLoading || (result.value?.isLoadingMore ?? false);
    _hasMore = result.value?.hasMore ?? false;
    // A new search keeps the last rows until it is read, so typing does not
    // blink.
    if (result.hasValue && !searchingLibrary) {
      _rows = result.requireValue.entries;
    } else if (result.hasError) {
      _rows = const [];
    }
    void reload() => _genres
        ? ref.invalidate(libraryGenresProvider)
        : ref.invalidate(libraryBrowseProvider(_request));
    final periods = _recent ? _addedPeriods(_rows) : const <_AddedPeriod>[];
    // The sidebar's Recently Added opens the overview, whose other places it
    // lists itself.
    final besideSidebar =
        _phoneOverview && MornyeTabletScope.besideSidebarOf(context);
    final title =
        widget.artist ??
        (_recent || besideSidebar
            ? context.l10n.libraryRecentlyAdded
            : _overview
            ? context.l10n.navLibrary
            : _artists
            ? context.l10n.searchArtists
            : _genres
            ? context.l10n.libraryGenres
            : context.l10n.searchAlbums);
    // The artist split hands its field to the detail pane's toolbar.
    final ownToolbarSearch =
        isDesktopPlatform && !widget.embedded && !_artistSplit;
    late final actions = <Widget>[
      if (_overview) const OpenAudioButton(),
      if (ownToolbarSearch && _overview)
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 8, end: 4),
          child: _searchField(compact: true),
        )
      else if (!isDesktopPlatform)
        IconButton(
          tooltip: context.l10n.librarySearchHint,
          icon: Icon(context.adaptiveIcon(Icons.search)),
          onPressed: _toggleSearch,
        ),
      if (_overview)
        Consumer(
          builder: (context, ref, _) {
            final count = ref.watch(
              downloadQueueLookupProvider.select(
                (s) => s.notCompletedItemIds.length,
              ),
            );
            return TextButton.icon(
              onPressed: () => widget.onOpenSection('downloads'),
              icon: Badge(
                isLabelVisible: count > 0,
                label: Text('$count'),
                child: Icon(context.adaptiveIcon(Icons.downloading_outlined)),
              ),
              label: Text(context.l10n.libraryDownloads),
            );
          },
        )
      else if (!_artists && !_genres) ...[
        // Recently Added keeps its own order.
        if (!_recent)
          Builder(
            builder: (buttonContext) => IconButton(
              tooltip: context.l10n.searchSortTitle,
              icon: Icon(context.adaptiveIcon(Icons.sort)),
              onPressed: () => _chooseSort(buttonContext),
            ),
          ),
        Builder(
          builder: (buttonContext) => IconButton(
            tooltip: context.l10n.libraryFilterTitle,
            icon: Badge(
              isLabelVisible: _completeness != null || _source != null,
              child: Icon(context.adaptiveIcon(Icons.filter_list)),
            ),
            onPressed: () => _followsSource
                ? _chooseFilters(buttonContext)
                : _chooseCompleteness(buttonContext),
          ),
        ),
      ],
      if (ownToolbarSearch && !_overview) _searchField(compact: true),
      ?widget.toolbarSearch,
    ];
    Widget pageHeader(String title) => AppSliverHeader.page(
      title: title,
      actions: actions,
      desktopBand: !_artists && !_genres && !widget.embedded,
    );
    late final searchField = Padding(
      padding: EdgeInsets.fromLTRB(
        _touchMargin + listInset,
        8,
        _touchMargin + listInset,
        16,
      ),
      child: _searchField(compact: false),
    );
    final scrollView = AppRefreshIndicator(
      onRefresh: () async {
        if (searchingLibrary) return;
        reload();
        await (_genres
            ? ref.read(libraryGenresProvider.future)
            : ref.read(libraryBrowseProvider(_request).future));
      },
      // A click on empty space clears a held cover's ring.
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: _selectedAlbum == null
            ? null
            : () => setState(() => _selectedAlbum = null),
        child: CustomScrollView(
          controller: _scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (_phoneOverview)
              AppSliverHeader.tabRoot(
                title: title,
                titleTrailing: MornyeLibraryHeaderControls(
                  swap: _editHeader,
                  editing: _editing,
                  onSearch: _toggleSearch,
                  // Beside the sidebar there are no rows to edit.
                  onEdit: besideSidebar ? null : () => _setEditing(true),
                  onDone: () => _setEditing(false),
                ),
                titleTrailingWidth: MornyeLibraryHeaderControls.width,
                alignToContent: true,
              )
            else if (_overview)
              AppSliverHeader.tabRoot(
                title: title,
                actions: actions,
                alignToContent: true,
              )
            else if (_recent && widget.artist == null)
              // Only the toolbar changes when a heading passes under it.
              ValueListenableBuilder<int>(
                valueListenable: _topPeriod,
                builder: (_, top, _) => pageHeader(
                  periods.isEmpty
                      ? title
                      : periods[top.clamp(0, periods.length - 1)].name,
                ),
              )
            else
              pageHeader(title),
            AppRefreshIndicator.sliver(enabled: !searchingLibrary && !_editing),
            SliverToBoxAdapter(
              // The field opens its room, so the page slides under it.
              child: RoomSwitcher(
                child: !_showSearch
                    ? null
                    // Editing folds the field away and keeps what it holds.
                    : _phoneOverview
                    ? SizeTransition(
                        sizeFactor: _restShown,
                        alignment: Alignment.topCenter,
                        child: FadeTransition(
                          opacity: _restShown,
                          child: ExcludeFocus(
                            excluding: _editing,
                            child: searchField,
                          ),
                        ),
                      )
                    : searchField,
              ),
            ),
            // Artists has no Filters button to show a chosen source.
            if (_artists && _followsSource)
              SliverToBoxAdapter(
                child: LibrarySourceNote(
                  padding: EdgeInsets.fromLTRB(
                    mornyePageMargin() + listInset,
                    0,
                    mornyePageMargin() + listInset - 8,
                    4,
                  ),
                ),
              ),
            // The results and the page they cover fade in for each other.
            LoadedSliverFadeIn(
              key: const ValueKey('library-body'),
              loading: false,
              // A tablet's rows leave their two columns to be edited.
              form: (
                searchingLibrary,
                _phoneOverview &&
                    _editShown &&
                    MornyeTabletScope.maybeOf(context) != null,
              ),
              sliver: SliverMainAxisGroup(
                slivers: [
                  if (searchingLibrary)
                    LibrarySearchResults(
                      query: _query,
                      source: source,
                      // A played song continues into the Songs list in its saved
                      // sort and the Library's source; the Songs page's other
                      // filters last only while it is open.
                      songList: (
                        filterMode: 'all',
                        sortMode: ref.watch(
                          settingsProvider.select((s) => s.historySortMode),
                        ),
                        source: source,
                        quality: null,
                        format: null,
                        metadata: null,
                        includeLocal: ref.watch(
                          settingsProvider.select((s) => s.localLibraryEnabled),
                        ),
                      ),
                      onOpenArtist: _openArtist,
                    ),
                  if (!searchingLibrary) ...[
                    if (_phoneOverview && (_query.isEmpty || _editShown))
                      ..._buildSectionSlivers(listInset)
                    else if (_overview && _query.isEmpty)
                      SliverPadding(
                        // Rows center at the reading width on tablets.
                        padding: EdgeInsets.fromLTRB(
                          mornyePageMargin() + listInset,
                          0,
                          mornyePageMargin() + listInset,
                          20,
                        ),
                        sliver: SliverList.list(
                          children: [
                            for (final category in [
                              (
                                Icons.queue_music,
                                context.l10n.searchPlaylists,
                                () => widget.onOpenSection('playlists'),
                              ),
                              (
                                Icons.mic_none,
                                context.l10n.searchArtists,
                                () => _openPage(MornyeLibraryPage.artists),
                              ),
                              (
                                Icons.album_outlined,
                                context.l10n.searchAlbums,
                                () => _openPage(MornyeLibraryPage.albums),
                              ),
                              (
                                Icons.music_note_outlined,
                                context.l10n.searchSongs,
                                () => widget.onOpenSection('all'),
                              ),
                              (
                                Icons.category_outlined,
                                context.l10n.libraryGenres,
                                () => _openPage(MornyeLibraryPage.genres),
                              ),
                              (
                                Icons.folder_outlined,
                                context.l10n.libraryFolders,
                                () => pushPage<void>(
                                  context,
                                  (_) => const LibraryDirectoryScreen(),
                                ),
                              ),
                            ]) ...[
                              // The desktop shell paints its background without a
                              // Material, which would hide the row's ink.
                              Material(
                                type: MaterialType.transparency,
                                child: ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  minVerticalPadding: 12,
                                  leading: AppIcon.adaptive(
                                    category.$1,
                                    color: colors.primary,
                                    size: 28,
                                  ),
                                  title: Text(
                                    category.$2,
                                    style: const TextStyle(fontSize: 22),
                                  ),
                                  trailing: AppIcon.adaptive(
                                    Icons.chevron_right,
                                    color: colors.onSurfaceVariant,
                                  ),
                                  onTap: category.$3,
                                ),
                              ),
                              const Divider(height: 1, indent: 48),
                            ],
                          ],
                        ),
                      ),
                    // The seasonal Rewind, beside the listening history it replays.
                    if (_overview &&
                        !restHidden &&
                        _query.isEmpty &&
                        ref.watch(playerUiEnabledProvider) &&
                        ref.watch(
                          settingsProvider.select(
                            (s) => s.listeningStatisticsEnabled,
                          ),
                        ))
                      rest(
                        SliverToBoxAdapter(
                          child: ListeningRewindBanner(
                            margin: EdgeInsets.fromLTRB(
                              mornyePageMargin() + listInset,
                              0,
                              mornyePageMargin() + listInset,
                              16,
                            ),
                          ),
                        ),
                      ),
                    if (_overview && !restHidden)
                      rest(
                        SliverToBoxAdapter(
                          child: MornyeSidebarFold(
                            folded: besideSidebar,
                            child: Padding(
                              padding: EdgeInsets.fromLTRB(
                                mornyePageMargin() + listInset,
                                8,
                                mornyePageMargin() + listInset,
                                16,
                              ),
                              child: Semantics(
                                header: true,
                                child: Text(
                                  _query.isEmpty
                                      ? context.l10n.libraryRecentlyAdded
                                      : context.l10n.searchAlbums,
                                  style: Theme.of(context)
                                      .textTheme
                                      .headlineSmall
                                      ?.copyWith(fontWeight: FontWeight.bold),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (!_overview &&
                        !_artists &&
                        !_genres &&
                        widget.artist == null &&
                        _completeness == incompleteAlbumFilter &&
                        _rows.isNotEmpty)
                      SliverToBoxAdapter(
                        child: Padding(
                          // The button's own margin lines its text up with covers.
                          padding: EdgeInsetsDirectional.only(
                            start: isDesktopPlatform
                                ? DesktopAlbumGrid.edge + listInset - 12
                                : _touchMargin + listInset - 12,
                            top: isDesktopPlatform ? 12 : 0,
                            bottom: isDesktopPlatform ? 0 : 8,
                          ),
                          child: const Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: AlbumGapFillButton(),
                          ),
                        ),
                      ),
                    if (widget.toolbar case final toolbar?)
                      SliverToBoxAdapter(child: toolbar)
                    else if (widget.artist != null)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsetsDirectional.only(
                            start: 16 + listInset,
                          ),
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: ExpressiveButton(
                              text: true,
                              // A Library artist's page never opens itself.
                              onPressed: () => navigateToArtist(
                                context,
                                artistName: widget.artist!,
                                libraryFallback: false,
                              ),
                              child: Text(context.l10n.libraryArtistPage),
                            ),
                          ),
                        ),
                      ),
                    // The rows, or why there are none, fade in as one once read. A
                    // quick read shows no mark first.
                    LoadedSliverFadeIn(
                      key: const ValueKey('library-rows'),
                      loading: _loading && _rows.isEmpty,
                      loadingDelay: loadingMarkDelay,
                      form: _rows.isEmpty,
                      sliver: SliverMainAxisGroup(
                        slivers: [
                          if (_rows.isNotEmpty &&
                              !restHidden &&
                              _hasAllArtists(context))
                            SliverToBoxAdapter(
                              child: _buildAllArtistsRow(context, colors),
                            ),
                          if (_rows.isNotEmpty && !restHidden)
                            if (_artists || _genres)
                              SliverList.builder(
                                itemCount: _rows.length,
                                itemBuilder: (context, index) {
                                  final entry = _rows[index];
                                  void open() => _genres
                                      ? pushPage<void>(
                                          context,
                                          (_) => LibraryMixScreen.genre(
                                            genre: entry,
                                          ),
                                        )
                                      : _openArtist(entry.artist);
                                  final desktop = isDesktopPlatform;
                                  final side = desktop ? 36.0 : 56.0;
                                  final artwork = SizedBox.square(
                                    dimension: side,
                                    // An artist's own picture, over one of their covers.
                                    child: _genres
                                        ? LibraryBrowseArtwork(entry: entry)
                                        : LibraryArtistPicture(
                                            artist: entry.artist,
                                            cacheWidth:
                                                (side *
                                                        MediaQuery.devicePixelRatioOf(
                                                          context,
                                                        ))
                                                    .ceil(),
                                            fallback: (_) =>
                                                LibraryBrowseArtwork(
                                                  entry: entry,
                                                ),
                                          ),
                                  );
                                  final leading = _genres
                                      ? ClipRRect(
                                          borderRadius: BorderRadius.circular(
                                            desktop ? 6 : 8,
                                          ),
                                          child: artwork,
                                        )
                                      : ClipOval(child: artwork);
                                  final name = _genres
                                      ? entry.name
                                      : entry.artist;
                                  // The split list marks its shown artist in the accent,
                                  // over the hairlines on both sides.
                                  final shown = _shownArtist(context);
                                  final selected =
                                      _artistSplit && entry.artist == shown;
                                  final beforeSelected =
                                      _artistSplit &&
                                      index + 1 < _rows.length &&
                                      _rows[index + 1].artist == shown;
                                  final rowColumn = Column(
                                    children: [
                                      DesktopContextMenuRegion(
                                        touch: true,
                                        onContextMenu: (position) =>
                                            showContextMenu(
                                              context,
                                              position: position,
                                              title: name,
                                              groups: [
                                                [
                                                  ContextMenuAction(
                                                    icon: Icons.open_in_new,
                                                    label: context
                                                        .l10n
                                                        .desktopMenuOpen,
                                                    onSelected: open,
                                                  ),
                                                  homePinMenuAction(
                                                    context,
                                                    ref,
                                                    homePinOfBrowseEntry(
                                                      entry,
                                                      _genres
                                                          ? HomePinKind.genre
                                                          : HomePinKind.artist,
                                                    ),
                                                  ),
                                                ],
                                                if (!_genres)
                                                  artistPictureMenuActions(
                                                    context,
                                                    ref,
                                                    entry.artist,
                                                  ),
                                              ],
                                            ),
                                        child: desktop
                                            // The reference app's source rows: 54pt, a
                                            // name only, no hover or press fill.
                                            ? InkWell(
                                                onTap: _artistSplit
                                                    ? () => _pickArtist(
                                                        entry.artist,
                                                      )
                                                    : open,
                                                hoverColor: Colors.transparent,
                                                highlightColor:
                                                    Colors.transparent,
                                                splashFactory:
                                                    NoSplash.splashFactory,
                                                child: SizedBox(
                                                  height: 53,
                                                  child: Row(
                                                    children: [
                                                      SizedBox(
                                                        width: 19 + listInset,
                                                      ),
                                                      leading,
                                                      const SizedBox(width: 9),
                                                      Expanded(
                                                        child: Text(
                                                          name,
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style: Theme.of(context)
                                                              .textTheme
                                                              .bodyMedium
                                                              ?.copyWith(
                                                                fontSize: 13,
                                                                color: selected
                                                                    ? _shownRowText(
                                                                        context,
                                                                        colors,
                                                                      )
                                                                    : colors
                                                                          .onSurface,
                                                              ),
                                                        ),
                                                      ),
                                                      SizedBox(
                                                        width: 19 + listInset,
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              )
                                            : ListTile(
                                                contentPadding:
                                                    EdgeInsets.symmetric(
                                                      horizontal:
                                                          mornyePageMargin() +
                                                          listInset,
                                                      vertical: 2,
                                                    ),
                                                leading: leading,
                                                title: Text(name),
                                                subtitle: Text(
                                                  context.l10n.queueTrackCount(
                                                    entry.trackCount,
                                                  ),
                                                ),
                                                trailing: const RowChevron(
                                                  size: 24,
                                                ),
                                                onTap: open,
                                              ),
                                      ),
                                      Divider(
                                        height: 1,
                                        thickness: desktop ? 1 : null,
                                        color: selected || beforeSelected
                                            ? Colors.transparent
                                            : desktop
                                            ? colors.onSurface.withValues(
                                                alpha: 0.13,
                                              )
                                            : null,
                                        indent: (desktop ? 64 : 92) + listInset,
                                        endIndent:
                                            (desktop
                                                ? 19
                                                : mornyePageMargin()) +
                                            listInset,
                                      ),
                                    ],
                                  );
                                  if (!selected) return rowColumn;
                                  return _shownRowFill(
                                    context,
                                    colors,
                                    rowColumn,
                                  );
                                },
                              )
                            else if (_recent)
                              SliverMainAxisGroup(
                                slivers: [
                                  for (final (index, period)
                                      in periods.indexed) ...[
                                    if (index > 0)
                                      SliverToBoxAdapter(
                                        child: _buildPeriodHeading(
                                          period.name,
                                          listInset,
                                          _periodKeys[index],
                                        ),
                                      ),
                                    _buildAlbumGrid(
                                      period.rows,
                                      colors,
                                      listInset,
                                      top: index == 0 ? 30 : 0,
                                    ),
                                  ],
                                ],
                              )
                            else
                              rest(_buildAlbumGrid(_rows, colors, listInset)),
                          if (restHidden)
                            const SliverToBoxAdapter()
                          else if (result.hasError ||
                              result.value?.loadMoreError != null)
                            rest(
                              SliverToBoxAdapter(
                                child: Center(
                                  child: ExpressiveButton(
                                    text: true,
                                    onPressed: reload,
                                    icon: const AppIcon.adaptive(Icons.refresh),
                                    child: Text(context.l10n.dialogRetry),
                                  ),
                                ),
                              ),
                            )
                          else if (_loading && (_rows.isEmpty || _hasMore))
                            rest(
                              const SliverToBoxAdapter(
                                child: Padding(
                                  padding: EdgeInsets.all(24),
                                  child: Center(child: AppLoadingIndicator()),
                                ),
                              ),
                            )
                          else if (_rows.isEmpty)
                            rest(
                              SliverFillRemaining(
                                hasScrollBody: false,
                                child: _buildEmptyText(context, colors),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const NavBarSliverSpacer(),
          ],
        ),
      ),
    );
    if (_artistSplit) {
      final shown = _shownArtist(context);
      final search = _searchField(compact: true);
      final paneFade = AppMotion.effects(
        context,
        const AppMotionSpec(Duration(milliseconds: 150), Curves.easeOut),
      );
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: _artistListWidth,
            child: Focus(
              focusNode: _artistListFocus,
              onFocusChange: (_) => setState(() {}),
              onKeyEvent: _onArtistListKey,
              child: scrollView,
            ),
          ),
          VerticalDivider(
            width: 1,
            thickness: 1,
            color: colors.onSurface.withValues(alpha: 0.13),
          ),
          Expanded(
            // Comes in with the list beside it.
            child: AnimatedOpacity(
              opacity: _rows.isEmpty ? 0 : 1,
              duration: paneFade.duration,
              curve: paneFade.curve,
              child: switch (shown) {
                final artist? => SidebarRootPage(
                  child: LibraryArtistScreen(
                    key: ValueKey(artist),
                    artist: artist,
                    embedded: true,
                    toolbarSearch: search,
                  ),
                ),
                null when _hasAllArtists(context) && _rows.isNotEmpty =>
                  SidebarRootPage(
                    child: LibraryMixScreen.allArtists(
                      key: const ValueKey('library-all-artists'),
                      toolbarSearch: search,
                      onOpenArtist: _showArtist,
                    ),
                  ),
                null => const SizedBox.shrink(),
              },
            ),
          ),
        ],
      );
    }
    if (!_phoneOverview) return scrollView;
    // Back while editing leaves editing, which has already saved.
    return PopScope(
      canPop: !_editing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _editing) _setEditing(false);
      },
      child: scrollView,
    );
  }

  /// Why the page has no rows: a search or filter that matches nothing, an
  /// artist with no albums left, a first scan still running, or an empty
  /// Library.
  Widget _buildEmptyText(BuildContext context, ColorScheme colors) {
    final l10n = context.l10n;
    final filtered =
        _query.isNotEmpty || _completeness != null || _source != null;
    final scanning =
        !filtered &&
        widget.artist == null &&
        ref.watch(localLibraryProvider.select((s) => s.isScanning));
    final title = filtered
        ? l10n.libraryBrowseNoMatches
        : widget.artist != null
        ? l10n.artistShuffleEmpty
        : scanning
        ? l10n.libraryScanning
        : l10n.libraryEmptyCollection;
    if (context.isMornye && !isDesktopPlatform) {
      // Songs without a genre leave Genres empty too, so only the other
      // lists take an empty page for an empty Library.
      final nothingYet =
          !filtered && !scanning && widget.artist == null && !_genres;
      return EmptyState(
        icon: filtered ? Icons.search : Icons.library_music_outlined,
        title: title,
        message: _query.isNotEmpty
            ? l10n.searchEmptyResultSubtitle
            : nothingYet
            ? l10n.libraryEmptySongsMessage
            : null,
        action: nothingYet
            ? ExpressiveButton(
                onPressed: () => openSettingsPart(
                  context,
                  SettingsPart.folders,
                  page: (_) => const LibrarySettingsPage(),
                ),
                child: Text(l10n.libraryOpenSettings),
              )
            : null,
      );
    }
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: mornyePageMargin() + wideListInset(context),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(title, textAlign: TextAlign.center),
            if (_query.isNotEmpty)
              Text(
                l10n.searchEmptyResultSubtitle,
                textAlign: TextAlign.center,
                style: TextStyle(color: colors.onSurfaceVariant),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _playAlbum(LibraryBrowseEntry entry) async {
    try {
      if (entry.source == 'mixed') {
        await playMixedAlbum(ref, entry.key);
      } else if (entry.source == 'local') {
        await playLocalAlbum(ref, await _loadLocalAlbum(entry));
      } else {
        await playDownloadedAlbum(
          ref,
          albumName: entry.name,
          artistName: entry.artist,
        );
      }
    } catch (e) {
      if (mounted) showCannotOpenFileSnackBar(context, e);
    }
  }

  /// The reference app's album menu, with the actions this app has: play
  /// and shuffle, pin and add to a playlist, queue, then share.
  Future<void> _showAlbumMenu(LibraryBrowseEntry entry, Offset position) async {
    var songs = const <LocalLibraryItem>[];
    var items = const <UnifiedLibraryItem>[];
    if (entry.source == 'local') {
      try {
        songs = await _loadLocalAlbum(entry);
        items = [
          for (final song in songs) UnifiedLibraryItem.fromLocalLibrary(song),
        ];
      } catch (_) {}
      if (!mounted) return;
    } else if (entry.source == 'mixed') {
      try {
        items = await ref.read(libraryAlbumSongsProvider(entry.key).future);
      } catch (_) {}
      if (!mounted) return;
    }
    final gap = await readLibraryAlbumGap(ref, (
      key: entry.key,
      name: entry.name,
      artist: entry.artist,
    ));
    if (!mounted) return;
    final l10n = context.l10n;
    final root = Navigator.of(context, rootNavigator: true).context;
    final player = ref.read(playerUiEnabledProvider) && items.isNotEmpty;
    Future<void> enqueue({required bool playNext}) =>
        enqueueLibraryItemsWithFeedback(
          root,
          ref.read(musicPlayerControllerProvider),
          items,
          playNext: playNext,
        );
    showContextMenu(
      context,
      position: position,
      title: _albumName(entry),
      subtitle: entry.artist,
      groups: [
        [
          ContextMenuAction(
            icon: Icons.open_in_new,
            label: l10n.desktopMenuOpen,
            onSelected: () => _openAlbum(entry),
          ),
          ContextMenuAction(
            icon: Icons.play_arrow,
            label: l10n.tooltipPlay,
            kind: MenuKind.play,
            onSelected: () => _playAlbum(entry),
          ),
          if (player)
            ContextMenuAction(
              icon: Icons.shuffle,
              label: l10n.actionShuffle,
              kind: MenuKind.shuffle,
              onSelected: () => entry.source == 'mixed'
                  ? playMixedAlbum(ref, entry.key, shuffle: true)
                  : shuffleLocalAlbum(ref, songs),
            ),
        ],
        [
          homePinMenuAction(
            context,
            ref,
            homePinOfBrowseEntry(entry, HomePinKind.album),
          ),
          if (items.isNotEmpty)
            ContextMenuAction(
              icon: Icons.playlist_add,
              label: l10n.collectionAddToPlaylist,
              kind: MenuKind.addToPlaylist,
              onSelected: () => showAddTracksToPlaylistSheet(
                root,
                ref,
                [for (final item in items) item.toTrack()],
                playlistNamePrefill: albumPlaylistName(
                  album: entry.name,
                  artist: entry.artist,
                ),
              ),
            ),
        ],
        if (player)
          [
            ContextMenuAction(
              icon: Icons.playlist_play,
              label: l10n.trackPlayNext,
              kind: MenuKind.playNext,
              onSelected: () => enqueue(playNext: true),
            ),
            ContextMenuAction(
              icon: Icons.queue_music,
              label: l10n.trackAddToQueue,
              kind: MenuKind.addToQueue,
              onSelected: () => enqueue(playNext: false),
            ),
          ],
        albumGapMenuActions(context, ref, gap),
        [
          ContextMenuAction(
            icon: Icons.ios_share,
            label: l10n.trackMetadataShare,
            kind: MenuKind.share,
            hosted: true,
            onSelected: () => showSongShare(
              root,
              title: entry.name,
              artist: entry.artist,
              album: true,
            ),
          ),
        ],
      ],
    );
  }

  String _albumName(LibraryBrowseEntry entry) =>
      libraryAlbumTitle(context, entry.name);

  /// An album as the Library's own Material grid draws it.
  Widget _materialAlbumTile(
    LibraryBrowseEntry entry,
    VoidCallback onTap, {
    int? coverExtent,
  }) {
    final theme = Theme.of(context);
    final radius = BorderRadius.circular(materialTileCoverRadius);
    final completeness = entry.completeness;
    return MornyeZoomSource(
      radius: materialTileCoverRadius,
      child: Semantics(
        button: true,
        child: ExpressivePressable.builder(
          tapBounce:
              !materialPhoneLayout(context) ||
              theme.platform != TargetPlatform.android,
          builder: (context, pressed) => ShelfTileInk(
            onTap: onTap,
            onHighlightChanged: pressed,
            borderRadius: radius,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AspectRatio(
                  aspectRatio: 1,
                  child: ClipRRect(
                    borderRadius: radius,
                    child: LibraryBrowseArtwork(
                      entry: entry,
                      localCacheExtent: coverExtent,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  _albumName(entry),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  completeness == null
                      ? entry.artist
                      : '${entry.artist} · ${completeness.badge}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAlbumTile(
    LibraryBrowseEntry entry,
    ColorScheme colors, {
    int? coverExtent,
  }) {
    // On desktop a click opens the album with no ring; a press held past
    // the long-press time rings the cover on release instead.
    Future<void> open() async {
      await _openAlbum(entry);
      if (mounted && _selectedAlbum != null) {
        setState(() => _selectedAlbum = null);
      }
    }

    if (isDesktopPlatform) {
      return DesktopAlbumTile(
        cover: LibraryBrowseArtwork(entry: entry),
        title: _albumName(entry),
        subtitle: entry.artist,
        selected: _selectedAlbum == entry.key,
        badge: entry.completeness == null
            ? null
            : _buildCompletenessBadge(entry.completeness!),
        onTap: open,
        onLongPressUp: () => setState(() => _selectedAlbum = entry.key),
      );
    }
    if (_materialTouch) {
      return _materialAlbumTile(entry, open, coverExtent: coverExtent);
    }
    return MornyeZoomSource(
      radius: 8,
      child: Semantics(
        button: true,
        selected: false,
        child: TvTapTarget(
          behavior: HitTestBehavior.opaque,
          onTap: open,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: 1,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LibraryBrowseArtwork(
                        entry: entry,
                        localCacheExtent: coverExtent,
                      ),
                    ),
                    if (entry.completeness != null)
                      PositionedDirectional(
                        end: 8,
                        bottom: 8,
                        child: _buildCompletenessBadge(entry.completeness!),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: mornyeTileCaptionGap),
              Text(
                _albumName(entry),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: mornyeTileText,
              ),
              Text(
                entry.artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: mornyeTileText.copyWith(color: colors.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A scanned album keeps its thumbnail. Downloads prefer the file's artwork.
class LibraryBrowseArtwork extends StatelessWidget {
  const LibraryBrowseArtwork({
    super.key,
    required this.entry,
    this.cacheWidth,
    this.localCacheExtent,
  });
  final LibraryBrowseEntry entry;

  /// The known decode width in pixels, or null to let the cover size itself.
  final int? cacheWidth;

  /// The side in pixels of a square local cover crop in the phone grid.
  final int? localCacheExtent;

  @override
  Widget build(BuildContext context) {
    final localCacheWidth = localCacheExtent ?? cacheWidth;
    Widget fallback(BuildContext context) => ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Center(
        child: Icon(
          context.adaptiveIcon(Icons.album_outlined),
          size: 40,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
    if (entry.source == 'downloaded') {
      return DownloadedAlbumCover(
        songFile: entry.samplePath,
        storedCover: entry.cover,
        placeholder: fallback,
        cacheWidth: cacheWidth,
        localCacheExtent: localCacheExtent,
      );
    }
    if (entry.source == 'local') {
      return LocalLibraryArtworkBuilder(
        coverPath: entry.cover,
        filePath: entry.samplePath,
        builder: (context, cover) => cover == null
            ? fallback(context)
            : LocalOrNetworkCoverImage(
                url: cover,
                placeholder: fallback,
                localCacheWidth: localCacheWidth,
                localCacheHeight: localCacheExtent,
                networkCacheWidth: cacheWidth,
              ),
      );
    }
    return LocalOrNetworkCoverImage(
      url: entry.cover ?? '',
      placeholder: fallback,
      songFile: entry.samplePath,
      localCacheWidth: localCacheWidth,
      localCacheHeight: localCacheExtent,
      networkCacheWidth: cacheWidth,
    );
  }
}
