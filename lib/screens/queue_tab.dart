import 'dart:async';
import 'dart:io';
import 'dart:math' as math show exp;
import 'dart:math' show Random;
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:mornye/widgets/open_audio_button.dart';
import 'package:mornye/utils/logger.dart';
import 'package:flutter/foundation.dart'
    show ValueListenable, listEquals, setEquals;
import 'package:material_ui/material_ui.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassBackdropGroup;
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_choice_chip.dart';
import 'package:mornye/widgets/app_content_card.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/shared_axis_page_switch.dart';
import 'package:mornye/widgets/sliver_layout_info_builder.dart';
import 'package:mornye/widgets/queue_swipe.dart';
import 'package:mornye/widgets/swipe_delete_dismissible.dart';
import 'package:mornye/widgets/download_state_switcher.dart';
import 'package:mornye/widgets/track_card.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/routes/mornye_zoom_route.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/pinned_section_sliver_list.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/batch_progress_dialog.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/holiday_snow.dart';
import 'package:mornye/widgets/shelf_tile_ink.dart';
import 'package:mornye/widgets/album_detail_header.dart'
    show HeaderFilledButton;
import 'package:mornye/widgets/album_gap_fill_sheet.dart';
import 'package:mornye/widgets/app_search_field.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/library_artist_picture.dart';
import 'package:mornye/widgets/library_directory_view.dart';
import 'package:mornye/widgets/library_search_results.dart';
import 'package:mornye/widgets/loaded_sliver_fade_in.dart' show fadeLoadedState;
import 'package:mornye/widgets/library_source_note.dart';
import 'package:mornye/widgets/library_track_selection_bar.dart';
import 'package:mornye/widgets/library_view_toggle.dart';
import 'package:mornye/widgets/library_selection_playback_actions.dart';
import 'package:mornye/widgets/local_library_artwork_builder.dart';
import 'package:mornye/widgets/drag_select.dart';
import 'package:mornye/widgets/library_playlist_drag_source.dart';
import 'package:mornye/widgets/playlist_picker_sheet.dart';
import 'package:mornye/widgets/create_playlist_sheet.dart';
import 'package:mornye/widgets/tool_button_group.dart';
import 'package:flutter/rendering.dart'
    show RenderAbstractViewport, RenderSliver;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/library_genres_provider.dart';
import 'package:mornye/providers/library_counts_provider.dart';
import 'package:mornye/providers/folder_playlists_provider.dart';
import 'package:mornye/services/folder_playlists.dart';
import 'package:mornye/providers/playlist_order_provider.dart';
import 'package:mornye/screens/folder_playlist_screen.dart';
import 'package:mornye/screens/playlist_order_page.dart';
import 'package:mornye/widgets/header_toolbar_actions.dart' show showHeaderMenu;
import 'package:mornye/providers/library_directory_provider.dart';
import 'package:mornye/providers/library_search_provider.dart';
import 'package:mornye/providers/library_source_provider.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/widgets/app_shape.dart';
import 'package:mornye/widgets/library_fast_scroller.dart';
import 'package:mornye/widgets/link/link_download_to_host.dart'
    show linkDownloadTracksToHost;
import 'package:mornye/widgets/link/server_downloads/link_server_downloads_view.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/audio_quality_badge_policy.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/utils/file_access.dart';
import 'package:mornye/utils/library_format_filters.dart';
import 'package:mornye/utils/library_source_options.dart';
import 'package:mornye/utils/ordered_range_selection.dart';
import 'package:mornye/utils/page_choices.dart';
import 'package:mornye/utils/saf_download_tree.dart';
import 'package:mornye/models/download_item.dart';
import 'package:mornye/models/home_pin.dart';
import 'package:mornye/models/library_source.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/widgets/network_offline_actions.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/services/music_player_service.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/album_completeness.dart';
import 'package:mornye/services/local_track_redownload_service.dart';
import 'package:mornye/services/batch_track_actions.dart';
import 'package:mornye/services/downloaded_embedded_cover_resolver.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/library_collections_database.dart';
import 'package:mornye/services/track_file_resolver.dart';
import 'package:mornye/screens/track_metadata_screen.dart';
import 'package:mornye/screens/listening_rewind_screen.dart';
import 'package:mornye/screens/favorite_artists_screen.dart';
import 'package:mornye/screens/downloaded_album_screen.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/track_artwork_thumbnail.dart';
import 'package:mornye/screens/library_artist_screen.dart';
import 'package:mornye/screens/library_tracks_folder_screen.dart';
import 'package:mornye/screens/library_mix_screen.dart';
import 'package:mornye/screens/local_album_screen.dart';
import 'package:mornye/screens/mornye_library_screen.dart';
import 'package:mornye/screens/settings/library_settings_page.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/controllers/completion_bridge_tracker.dart';
import 'package:mornye/controllers/embedded_cover_versions.dart';
import 'package:mornye/controllers/extension_auth_launcher.dart'
    show extensionVerificationName;
import 'package:mornye/controllers/local_track_batch_actions.dart';
import 'package:mornye/controllers/queue_library_pager.dart';
import 'package:mornye/controllers/queue_library_refresh_policy.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/download_service_picker.dart';
import 'package:mornye/widgets/animated_library_sliver_grid.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/motion/fold_away.dart';
import 'package:mornye/widgets/motion/glyph_swap.dart';
import 'package:mornye/widgets/motion/leaving_rows.dart';
import 'package:mornye/widgets/motion/rolling_count_text.dart';
import 'package:mornye/widgets/motion/selection_shift.dart';
import 'package:mornye/widgets/selection_action_button.dart';
import 'package:mornye/widgets/selection_bottom_bar.dart';
import 'package:mornye/widgets/smoothed_progress.dart';
import 'package:mornye/widgets/song_row_tap.dart';
import 'package:mornye/widgets/track_collection_quick_actions.dart';
import 'package:mornye/widgets/two_finger_pinch_listener.dart';
import 'package:mornye/utils/desktop_folders.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/compact_menu.dart' show CompactMenuPress;
import 'package:mornye/widgets/collection_queue_actions.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_link_transfer_actions.dart';
import 'package:mornye/widgets/desktop/desktop_album_grid.dart';
import 'package:mornye/widgets/home_pin_action.dart';
import 'package:mornye/widgets/desktop/desktop_download_row.dart';
import 'package:mornye/widgets/desktop/desktop_grid_keys.dart';
import 'package:mornye/widgets/desktop/desktop_info_section.dart'
    show desktopInfoLabelGap, desktopInfoLabelWidth, desktopInfoNoteStyle;
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/desktop/desktop_selection.dart';
import 'package:mornye/widgets/desktop/desktop_sheet_controls.dart'
    show DesktopSheetButtons;
import 'package:mornye/widgets/settings_form_choice.dart'
    show SettingsFormPopUp;
import 'package:mornye/widgets/desktop/desktop_table_columns.dart';
import 'package:mornye/widgets/desktop/hover_play_button.dart';
import 'package:mornye/widgets/desktop/library_track_menu.dart';
import 'package:mornye/widgets/desktop/row_action_reveal.dart';
import 'package:mornye/widgets/desktop/selection_bar_room.dart';
import 'package:mornye/widgets/desktop/song_drag.dart';
import 'package:mornye/widgets/desktop/track_table.dart';
import 'package:mornye/widgets/tv_navigation.dart';

part 'queue_tab_helpers.dart';
part 'queue_tab_widgets.dart';
part 'queue_tab_selection.dart';
part 'queue_tab_navigation.dart';
part 'queue_tab_collection_items.dart';
part 'queue_tab_filter_widgets.dart';
part 'queue_tab_sections.dart';
part 'queue_tab_batch_actions.dart';
part 'queue_tab_item_widgets.dart';
part 'queue_tab_download_labels.dart';
part 'queue_tab_download_dialogs.dart';
part 'queue_tab_filter_sheet.dart';

const _historyItemForCompletionBridge = CompletionBridgeTracker.historyItemFor;

class QueueTab extends ConsumerStatefulWidget implements WideContentPage {
  final String? librarySection;

  /// Whether the shell shows this tab; it does when this is null. A
  /// listenable, so a switch of tab reaches the tab without building it
  /// again.
  final ValueListenable<bool>? tabActive;

  const QueueTab({super.key, this.librarySection, this.tabActive});

  @override
  ConsumerState<QueueTab> createState() => _QueueTabState();
}

class _QueueTabState extends ConsumerState<QueueTab> {
  static const int _libraryPageSize = 300;

  /// Downloads just finished or removed, kept while their rows close up.
  final _leavingDownloads = LeavingRows<String>();
  final LibraryFileAvailabilityCache _fileExistsCache =
      LibraryFileAvailabilityCache();
  late final CompletionBridgePlayableProbeCache _completionBridgePlayableProbe;
  // Desktop windows are much wider than a phone, so covers start larger
  // there; pinching (or a trackpad pinch) resizes within the range.
  static double get _libraryGridMinExtent => isDesktopPlatform ? 140 : 92;
  static double get _libraryGridDefaultExtent => isDesktopPlatform ? 180 : 126;
  static double get _libraryGridMaxExtent => isDesktopPlatform ? 260 : 190;
  bool _embeddedCoverRefreshScheduled = false;
  // One extracted embedded cover rebuilds only the rows showing that file,
  // not every visible cover in the tab.
  final _embeddedCoverVersions = EmbeddedCoverVersions();
  final Set<String> _dirtyEmbeddedCoverPaths = {};
  bool _embeddedCoverBroadcastAll = false;

  bool _isSelectionMode = false;
  bool _hasMoreSelectableTracks = false;
  Object? _pendingSelectAll;
  bool _isDraggingLibraryTrack = false;
  // The hold that started the selection still drags: Material's banner and
  // tools wait for the finger to lift before they fold.
  bool _foldWaitsForDrag = false;
  // Watched in build: the pager builds its pages after build returns.
  bool _desktopSongsTable = true;
  final Set<String> _selectedIds = {};
  String? _selectionAnchorId;

  /// Follows a finger that slides over songs after a long press.
  late final _slideSelect = DragSelectController(
    onUpdate: _applySlideSelection,
    onEnd: () {
      _slideSelectBase = null;
      _slideSelectFilter = null;
      _slideSelectItems = const [];
      _slideSelectItemIds = const [];
    },
  );

  /// The filter page and song order a slide runs over, and the selection it
  /// began with.
  String? _slideSelectFilter;
  List<UnifiedLibraryItem> _slideSelectItems = const [];
  List<String> _slideSelectItemIds = const [];
  Set<String>? _slideSelectBase;
  final SelectionOverlayController _selectionOverlay =
      SelectionOverlayController();
  List<UnifiedLibraryItem> _selectionOverlayItems = const [];
  double _selectionOverlayBottomPadding = 0;

  /// Keeps the selection overlays hidden while a modal launched from the
  /// selection toolbar is open, so they don't reappear over its animation.
  bool _suppressSelectionOverlay = false;

  /// A right-click selected a song for its menu only. The selection toolbar
  /// stays hidden until the menu and its chosen action have run.
  bool _contextMenuSelection = false;

  bool _isPlaylistSelectionMode = false;
  final Set<String> _selectedPlaylistIds = {};
  final SelectionOverlayController _playlistSelectionOverlay =
      SelectionOverlayController();
  List<UserPlaylistCollection> _playlistSelectionOverlayItems = const [];
  double _playlistSelectionOverlayBottomPadding = 0;

  PageController? _filterPageController;

  /// Pages of the Library pager: Songs, Albums, Artists, Genres, Playlists
  /// and Folders. Singles share the Albums page behind [_albumsShowSingles].
  final List<String> _filterModes = [
    'all',
    'albums',
    'artists',
    'genres',
    'playlists',
    'folders',
  ];
  bool _albumsShowSingles = false;

  int _pageIndexFor(String mode) =>
      _filterModes.indexOf(mode == 'singles' ? 'albums' : mode);

  /// Data mode of the page at [index], resolving Albums to Singles when the
  /// Albums page shows singles.
  String _modeForPage(int index) {
    final mode = _filterModes[index];
    return mode == 'albums' && _albumsShowSingles ? 'singles' : mode;
  }

  /// The page the pager rests on. It changes once a move has settled, so a
  /// drag under way is never cut short by the page it is heading for.
  int _restingPage = 0;

  bool _isPageControllerInitialized = false;
  bool _pagerReplacedBySearch = false;
  bool _wasTabVisible = false;
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final ScrollController _libraryScrollController = ScrollController();
  final GlobalKey<NestedScrollViewState> _libraryScrollKey = GlobalKey();
  final GlobalKey _searchFieldKey = GlobalKey();

  /// The search field has scrolled under the pinned header, which then
  /// offers a Search action that brings it back.
  final ValueNotifier<bool> _searchFieldHidden = ValueNotifier(false);
  bool _searchFieldCheckScheduled = false;

  /// Counts page refreshes, so a newer one or a reset drops an older read.
  int _pageRefresh = 0;
  String _searchQuery = '';
  Timer? _searchDebounce;
  final CompletionBridgeTracker _completionBridgeTracker =
      CompletionBridgeTracker();
  Map<String, DownloadItem> get _completionBridge =>
      _completionBridgeTracker.items;
  Map<String, DateTime> get _completionBridgeAt =>
      _completionBridgeTracker.addedAt;
  Set<String> get _bridgePrecacheStarted =>
      _completionBridgeTracker.precacheStarted;

  /// The Library's source choice, which Albums, Artists and the search
  /// share with this page.
  String? get _filterSource => ref.read(librarySourceProvider);
  String? _filterQuality;
  String? _filterFormat;
  String? _filterMetadata;
  String get _sortMode {
    final settings = ref.read(settingsProvider);
    final mode = settings.historySortMode;
    final section = widget.librarySection ?? settings.historyFilterMode;
    if (librarySongColumnSortModes.contains(mode) &&
        (!isDesktopPlatform || (section != 'all' && section != 'singles'))) {
      return 'latest';
    }
    // Playlists have no size or release year. Keep the saved song order.
    return section == 'playlists' &&
            (mode.startsWith('size-') || mode.startsWith('year-'))
        ? 'latest'
        : mode;
  }

  String _libraryQualityLabelMode = AppSettings.libraryQualityLabelBitDepthOnly;
  final _libraryGridExtent = ValueNotifier(
    (PageChoices.libraryGridExtent ?? _libraryGridDefaultExtent).clamp(
      _libraryGridMinExtent,
      _libraryGridMaxExtent,
    ),
  );

  /// Runs while a wheel zoom has not been kept yet.
  Timer? _libraryGridExtentKeep;
  double? _libraryGridPinchStartExtent;
  List<UnifiedLibraryItem>? _sectionItems;
  String? _sectionSort;
  String? _sectionLocale;
  List<_LibrarySection> _cachedTrackSections = const [];
  List<UserPlaylistCollection>? _playlistIndexesSource;
  String? _playlistIndexesQuery;
  (PlaylistSort, PlaylistOrder)? _playlistIndexesSort;
  List<int> _playlistIndexesCache = const [];
  (List<LibraryBrowseEntry>, List<_LibrarySection>)? _artistSectionsCache;
  (List<LibraryBrowseEntry>, List<_LibrarySection>)? _genreSectionsCache;

  /// In-memory History snapshots and counts, regrouped only when the
  /// (immutable) History list changes.
  List<DownloadHistoryItem>? _snapshotHistory;
  final Map<(String, int), _QueueLibraryPageData> _historySnapshots = {};
  final Map<int, QueueLibraryCounts> _historySnapshotCountsByTotal = {};

  /// Filter data per mode with the page and totals it came
  /// from, so an unchanged page keeps its filtered rows across rebuilds.
  final Map<String, (_QueueLibraryPageData, int?, int?, _FilterContentData)>
  _filterDataByMode = {};

  /// Per mode, what the page derives from its loaded songs: their ids, the
  /// songs without the pinned download rows, their navigation lists and the
  /// desktop table rows. Each is kept while its inputs stay the same, so a
  /// click or a resize does not walk every loaded song.
  final Map<String, _LoadedSongs> _loadedSongsByMode = {};
  final Map<
    String,
    (List<UnifiedLibraryItem>, List<DownloadHistoryItem>, _LibraryNavigation)
  >
  _navigationByMode = {};
  final Map<String, _LibrarySongTableRows> _songTableByMode = {};

  final QueueLibraryPager<
    LibraryCountsRequest,
    _QueueLibraryPageRequest,
    _QueueLibraryPageData
  >
  _pager = QueueLibraryPager(
    pageSize: _libraryPageSize,
    combinePages: _QueueLibraryPageData.combine,
  );

  double _queueCoverSize() {
    // A desktop pane's shortest side is always past 390, so desktop skips
    // the size read and resizes do not rebuild Library through it.
    final scale = isDesktopPlatform
        ? 1.0
        : (MediaQuery.sizeOf(context).shortestSide / 390).clamp(0.82, 1.0);
    final textScale = effectiveTextScale(context);
    return (56 * scale * (1 + ((textScale - 1) * 0.12))).clamp(46.0, 56.0);
  }

  /// setState is @protected, so the extension part files route rebuilds
  /// through this forwarder.
  void _setState(VoidCallback fn) => setState(fn);

  void _handleLibraryGridPinchStart() {
    _libraryGridPinchStartExtent = _libraryGridExtent.value;
  }

  void _handleLibraryGridPinchUpdate(double scale) {
    final startExtent = _libraryGridPinchStartExtent;
    if (startExtent == null) return;

    final nextExtent = (startExtent * scale).clamp(
      _libraryGridMinExtent,
      _libraryGridMaxExtent,
    );
    if ((nextExtent - _libraryGridExtent.value).abs() < 0.5) return;
    _libraryGridExtent.value = nextExtent;
  }

  void _handleLibraryGridPinchEnd() {
    final start = _libraryGridPinchStartExtent;
    _libraryGridPinchStartExtent = null;
    if (start != null && start != _libraryGridExtent.value) _keepGridExtent();
  }

  void _keepGridExtent() =>
      PageChoices.libraryGridExtent = _libraryGridExtent.value;

  /// Ctrl or Cmd with the mouse wheel resizes the grid within the pinch's
  /// range: wheel up for larger covers.
  void _handleLibraryGridWheel(double dy) {
    final nextExtent = (_libraryGridExtent.value * math.exp(-dy / 600)).clamp(
      _libraryGridMinExtent,
      _libraryGridMaxExtent,
    );
    if (nextExtent == _libraryGridExtent.value) return;
    _libraryGridExtent.value = nextExtent;
    _libraryGridExtentKeep?.cancel();
    _libraryGridExtentKeep = Timer(
      const Duration(milliseconds: 500),
      _keepGridExtent,
    );
  }

  @override
  void initState() {
    super.initState();
    widget.tabActive?.addListener(_applyDefaultLibraryViewOnTabVisible);
    DownloadedEmbeddedCoverResolver.previewsCleared.addListener(
      _onEmbeddedCoverChanged,
    );
    _completionBridgePlayableProbe = CompletionBridgePlayableProbeCache(
      onPlayable: _fileExistsCache.markExists,
    );
    _libraryScrollController.addListener(_scheduleSearchFieldCheck);
  }

  void _initializePageController() {
    if (_isPageControllerInitialized) return;
    _isPageControllerInitialized = true;
    final settings = ref.read(settingsProvider);
    final initialFilter =
        widget.librarySection ??
        (settings.defaultLibraryView == 'last'
            ? settings.historyFilterMode
            : settings.defaultLibraryView);
    final initialPage = _pageIndexFor(
      initialFilter,
    ).clamp(0, _filterModes.length - 1);
    _albumsShowSingles = initialFilter == 'singles';
    final initialMode = _modeForPage(initialPage);
    if (widget.librarySection == null &&
        settings.historyFilterMode != initialMode) {
      Future.microtask(() {
        if (!mounted) return;
        ref.read(settingsProvider.notifier).setHistoryFilterMode(initialMode);
      });
    }
    _restingPage = initialPage;
    _filterPageController = PageController(initialPage: initialPage);
  }

  /// Search results replace the pager, and a rebuilt pager opens on the page
  /// its controller started with: give it one that starts on the tab's page.
  void _reopenPagerAfterSearch(bool searching, String filterMode) {
    if (searching == _pagerReplacedBySearch) return;
    _pagerReplacedBySearch = searching;
    if (searching || widget.librarySection != null) return;
    final page = _pageIndexFor(filterMode).clamp(0, _filterModes.length - 1);
    final previous = _filterPageController;
    _filterPageController = PageController(initialPage: page);
    _restingPage = page;
    previous?.dispose();
  }

  /// When the shell switches back to this tab and a fixed default view is
  /// configured, jump the filter pager to it.
  void _applyDefaultLibraryViewOnTabVisible() {
    if (widget.librarySection != null) return;
    // Route transitions also disable TickerMode. Only a shell tab change
    // should reset the user's current album/single view.
    final isVisible = widget.tabActive?.value ?? true;
    final becameVisible = isVisible && !_wasTabVisible;
    _wasTabVisible = isVisible;
    if (!becameVisible) return;
    final defaultView = ref.read(settingsProvider).defaultLibraryView;
    if (defaultView == 'last') return;
    final index = _pageIndexFor(defaultView);
    if (index < 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_filterModes[index] == 'albums') {
        _setState(() => _albumsShowSingles = defaultView == 'singles');
      }
      if (ref.read(settingsProvider).historyFilterMode != defaultView) {
        ref.read(settingsProvider.notifier).setHistoryFilterMode(defaultView);
      }
      final controller = _filterPageController;
      if (controller != null &&
          controller.hasClients &&
          controller.page?.round() != index) {
        controller.jumpToPage(index);
      }
    });
  }

  @override
  void didUpdateWidget(QueueTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.tabActive, oldWidget.tabActive)) {
      oldWidget.tabActive?.removeListener(_applyDefaultLibraryViewOnTabVisible);
      widget.tabActive?.addListener(_applyDefaultLibraryViewOnTabVisible);
    }
  }

  @override
  void dispose() {
    widget.tabActive?.removeListener(_applyDefaultLibraryViewOnTabVisible);
    DownloadedEmbeddedCoverResolver.previewsCleared.removeListener(
      _onEmbeddedCoverChanged,
    );
    _slideSelect.dispose();
    _hideSelectionOverlay();
    _hidePlaylistSelectionOverlay();
    _fileExistsCache.dispose();
    _completionBridgePlayableProbe.dispose();
    if (_libraryGridExtentKeep?.isActive ?? false) _keepGridExtent();
    _libraryGridExtentKeep?.cancel();
    _libraryGridExtent.dispose();
    _filterPageController?.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    _libraryScrollController.dispose();
    _searchFieldHidden.dispose();
    _searchDebounce?.cancel();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    final normalized = value.trim().toLowerCase();
    _searchDebounce = Timer(const Duration(milliseconds: 350), () {
      if (!mounted || _searchQuery == normalized) return;
      setState(() {
        _searchQuery = normalized;
        _resetLibraryPaging();
      });
    });
  }

  void _clearSearch() {
    _searchFocusNode.unfocus();
    _searchDebounce?.cancel();
    if (_searchQuery.isEmpty) return;
    setState(() {
      _searchQuery = '';
      _resetLibraryPaging();
    });
  }

  void _scheduleSearchFieldCheck() {
    if (_searchFieldCheckScheduled) return;
    _searchFieldCheckScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _searchFieldCheckScheduled = false;
      if (mounted) _searchFieldHidden.value = _isSearchFieldHidden();
    });
  }

  /// Less than half of the search field shows below the pinned header,
  /// which paints over the part of the field it overlaps.
  bool _isSearchFieldHidden() {
    final sliver = _searchFieldKey.currentContext?.findRenderObject();
    if (sliver is! RenderSliver) return false;
    final geometry = sliver.geometry;
    if (geometry == null || geometry.scrollExtent <= 0) return false;
    final shown = geometry.paintExtent - sliver.constraints.overlap;
    return shown < geometry.scrollExtent / 2;
  }

  /// Brings the search field back from under the header and focuses it.
  /// A scrolled list jumps to its start first, so only the header and the
  /// field move.
  Future<void> _revealSearchField() async {
    final outer = _libraryScrollController;
    if (outer.hasClients && outer.offset > 0) {
      final inner = _libraryScrollKey.currentState?.innerController;
      if (inner != null &&
          inner.positions.any((position) => position.pixels > 0)) {
        inner.jumpTo(0);
      }
      if (MediaQuery.disableAnimationsOf(context)) {
        outer.jumpTo(0);
      } else {
        final motion = AppMotion.spatialSlow(
          context,
          const AppMotionSpec(Duration(milliseconds: 300), Curves.easeOutCubic),
        );
        await outer.animateTo(
          0,
          duration: motion.duration,
          curve: motion.curve,
        );
      }
    }
    if (mounted) _searchFocusNode.requestFocus();
  }

  Widget _buildSearchAction() => ValueListenableBuilder<bool>(
    valueListenable: _searchFieldHidden,
    builder: (context, hidden, _) {
      final motion = AppMotion.effectsFast(
        context,
        const AppMotionSpec(Duration(milliseconds: 150), Curves.easeOut),
      );
      return AnimatedSwitcher(
        duration: motion.duration,
        switchInCurve: motion.curve,
        switchOutCurve: motion.leaving,
        child: hidden
            ? AppIconButton(
                key: const ValueKey('library-search-action'),
                icon: const AppIcon(Icons.search),
                tooltip: context.l10n.mornyeSearch,
                onPressed: _revealSearchField,
              )
            : const SizedBox.shrink(),
      );
    },
  );

  /// Mornye on a computer lists Songs in a desktop music library app's
  /// striped table, with the page's tools in the toolbar, unless the
  /// earlier list was chosen in Appearance.
  bool _songsTableLayout(BuildContext context, String filterMode) =>
      context.isMornye &&
      isDesktopPlatform &&
      widget.librarySection != null &&
      (filterMode == 'all' || filterMode == 'singles') &&
      _desktopSongsTable;

  /// The Songs table's toolbar: More with Shuffle and Create playlist, then
  /// Filters and the library search field.
  List<Widget> _buildSongsTableToolbar(
    BuildContext context, {
    required List<UnifiedLibraryItem> songs,
    required int totalTrackCount,
    required bool showSearchField,
  }) {
    final l10n = context.l10n;
    final filterCount = _activeFilterCount;
    // As on the other Songs layouts: another app takes one song at a time.
    final shuffle =
        widget.librarySection == 'all' && ref.watch(playerUiEnabledProvider);
    return [
      Builder(
        builder: (buttonContext) => CompactMenuPress(
          builder: (_, onPressed) => IconButton(
            tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
            icon: const AppIcon.adaptive(Icons.more_horiz),
            onPressed: onPressed,
          ),
          onOpen: () => showContextMenu(
            buttonContext,
            position: contextMenuPositionBelow(buttonContext) ?? Offset.zero,
            groups: [
              [
                if (shuffle)
                  ContextMenuAction(
                    icon: Icons.shuffle,
                    label: l10n.actionShuffle,
                    onSelected: songs.isEmpty || _isSelectionMode
                        ? null
                        : () => _shuffleLibrarySongs(
                            songs,
                            complete: songs.length >= totalTrackCount,
                          ),
                  ),
                ContextMenuAction(
                  icon: Icons.add,
                  label: l10n.collectionCreatePlaylist,
                  onSelected: () => _showCreatePlaylistDialog(context),
                ),
              ],
            ],
          ),
        ),
      ),
      IconButton(
        tooltip: l10n.libraryFilterTitle,
        icon: Badge(
          isLabelVisible: filterCount > 0,
          label: Text('$filterCount'),
          child: const AppIcon.adaptive(Icons.filter_list),
        ),
        onPressed: () => _showFilterSheet(context),
      ),
      // Ready to type in, as on Albums, but it never takes focus by itself.
      if (showSearchField)
        _toolbarSearchField(
          const ValueKey('songs-toolbar-search'),
          l10n.searchSongs,
        ),
    ];
  }

  /// A computer's short toolbar search, named after its page as the
  /// reference's toolbar fields.
  Widget _toolbarSearchField(Key key, String section) => SizedBox(
    width: 220,
    child: AppSearchField(
      key: key,
      controller: _searchController,
      focusNode: _searchFocusNode,
      compact: true,
      hintText: context.l10n.libraryFindIn(section),
      clearTooltip: context.l10n.dialogClear,
      samplesBackdrop: false,
      onChanged: _onSearchChanged,
      onClear: _clearSearch,
    ),
  );

  void _resetLibraryPaging() {
    _pageRefresh++;
    _pager.resetPaging();
  }

  _QueueLibraryPageRequest _pageRequestAt(
    String filterMode,
    int offset, {
    required bool localLibraryEnabled,
    QueueLibraryDbCursor? cursor,
  }) => _QueueLibraryPageRequest(
    filterMode: filterMode,
    limit: _libraryPageSize,
    offset: offset,
    searchQuery: _searchQuery,
    filterSource: _filterSource,
    filterQuality: _filterQuality,
    filterFormat: _filterFormat,
    filterMetadata: _filterMetadata,
    sortMode: _sortMode,
    favoriteKeysJson: _sortMode.startsWith('favorite-')
        ? ref.read(libraryFavoriteSortKeysProvider)
        : '[]',
    localLibraryEnabled: localLibraryEnabled,
    cursor: cursor,
  );

  /// Reads every page of a list loaded past its first page again after the
  /// Library changed, so the list keeps its rows and its place.
  Future<void> _refreshLoadedPages() async {
    final refresh = ++_pageRefresh;
    final localLibraryEnabled = ref.read(settingsProvider).localLibraryEnabled;
    try {
      for (final loaded in _pager.pagedOffsets.entries) {
        final pages = <(_QueueLibraryPageRequest, _QueueLibraryPageData)>[];
        QueueLibraryDbCursor? cursor;
        for (
          var offset = 0;
          offset <= loaded.value;
          offset += _libraryPageSize
        ) {
          final request = _pageRequestAt(
            loaded.key,
            offset,
            localLibraryEnabled: localLibraryEnabled,
            cursor: cursor,
          );
          final page = await _readQueueLibraryPage(request);
          if (!mounted || refresh != _pageRefresh) return;
          pages.add((request, page));
          if (page.isEmpty) break;
          cursor = page.nextCursor;
        }
        _pager.replaceLoadedPages(loaded.key, pages);
      }
    } catch (_) {
      // The first page reloads by itself; the list starts over from it.
      if (!mounted || refresh != _pageRefresh) return;
      _pager.resetOffsets();
    }
    if (mounted) setState(() {});
  }

  void _scheduleBlankLibraryRepair({
    required bool hasQueueItems,
    required bool hasLibraryContent,
    required bool hasAnyLibraryItems,
    required bool isLibraryPageLoading,
  }) {
    _pager.scheduleBlankLibraryRepair(
      hasQueueItems: hasQueueItems,
      hasLibraryContent: hasLibraryContent,
      hasAnyLibraryItems: hasAnyLibraryItems,
      isLibraryPageLoading: isLibraryPageLoading,
      isMounted: () => mounted,
      repair: () {
        ref.read(downloadHistoryProvider.notifier).reloadFromStorage();
        if (ref.read(settingsProvider).localLibraryEnabled) {
          ref.read(localLibraryProvider.notifier).reloadFromStorage();
        }
        setState(() {});
      },
    );
  }

  bool _handleLibraryScrollNotification({
    required ScrollNotification notification,
    required String filterMode,
    required bool hasMoreLibrary,
    required bool isPageLoading,
  }) {
    return _pager.handleScrollNotification(
      notification: notification,
      filterMode: filterMode,
      hasMoreLibrary: hasMoreLibrary,
      isPageLoading: isPageLoading,
      setState: setState,
    );
  }

  void _onFilterPageChanged(int index) {
    if (widget.librarySection != null) return;
    // Selected songs and playlists belong to the page they were picked on.
    if (_isSelectionMode) _exitSelectionMode();
    if (_isPlaylistSelectionMode) _exitPlaylistSelectionMode();
    HapticFeedback.selectionClick();
    ref
        .read(settingsProvider.notifier)
        .setHistoryFilterMode(_modeForPage(index));
  }

  void _animateToFilterPage(int index) {
    if (index >= 0 && index < _filterModes.length) {
      final filterMode = _modeForPage(index);
      if (ref.read(settingsProvider).historyFilterMode != filterMode) {
        if (_isSelectionMode) _exitSelectionMode();
        if (_isPlaylistSelectionMode) _exitPlaylistSelectionMode();
        ref.read(settingsProvider.notifier).setHistoryFilterMode(filterMode);
      }
    }
    final motion = AppMotion.spatialSlow(
      context,
      const AppMotionSpec(Duration(milliseconds: 300), Curves.easeOutCubic),
    );
    if (_filterPageController case final controller?) {
      SharedAxisPageSwitch.animateToPage(controller, index, motion: motion);
    }
  }

  void _setAlbumsShowSingles(bool singles) {
    if (_albumsShowSingles == singles) return;
    if (_isSelectionMode) _exitSelectionMode();
    HapticFeedback.selectionClick();
    setState(() => _albumsShowSingles = singles);
    ref
        .read(settingsProvider.notifier)
        .setHistoryFilterMode(singles ? 'singles' : 'albums');
  }

  ValueListenable<int> _embeddedCoverListenable(String? filePath) {
    return _embeddedCoverVersions.of(
      DownloadedEmbeddedCoverResolver.cleanFilePath(filePath),
    );
  }

  void _onEmbeddedCoverChanged([String? filePath]) {
    if (!mounted) return;
    final cleanPath = DownloadedEmbeddedCoverResolver.cleanFilePath(filePath);
    if (cleanPath.isEmpty) {
      _embeddedCoverBroadcastAll = true;
    } else {
      _dirtyEmbeddedCoverPaths.add(cleanPath);
    }
    if (_embeddedCoverRefreshScheduled) return;
    _embeddedCoverRefreshScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _embeddedCoverRefreshScheduled = false;
      final all = _embeddedCoverBroadcastAll;
      final dirty = _dirtyEmbeddedCoverPaths.toList(growable: false);
      _embeddedCoverBroadcastAll = false;
      _dirtyEmbeddedCoverPaths.clear();
      if (mounted) _embeddedCoverVersions.bump(all ? null : dirty);
    });
  }

  /// The same callback object for a file on every build: the resolver keeps
  /// its callbacks in a set.
  VoidCallback _embeddedCoverChangedCallback(String? filePath) =>
      _embeddedCoverVersions.callbackFor(
        DownloadedEmbeddedCoverResolver.cleanFilePath(filePath),
        _onEmbeddedCoverChanged,
      );

  Future<void> _scheduleDownloadedEmbeddedCoverRefreshForPath(
    String? filePath, {
    int? beforeModTime,
    bool force = false,
  }) async {
    await DownloadedEmbeddedCoverResolver.scheduleRefreshForPath(
      filePath,
      beforeModTime: beforeModTime,
      force: force,
      onChanged: _embeddedCoverChangedCallback(filePath),
    );
  }

  String? _resolveDownloadedEmbeddedCoverPath(String? filePath) {
    return DownloadedEmbeddedCoverResolver.resolve(
      filePath,
      onChanged: _embeddedCoverChangedCallback(filePath),
    );
  }

  ValueListenable<bool> _fileExistsListenable(String? filePath) {
    return _fileExistsCache.listenable(filePath);
  }

  void _refreshCompletionBridgePath(String? filePath) {
    _fileExistsCache.refreshForPath(filePath);
    _completionBridgePlayableProbe.refreshForPath(filePath);
  }

  int get _activeFilterCount {
    int count = 0;
    if (_filterSource != null) count++;
    if (_filterQuality != null) count++;
    if (_filterFormat != null) count++;
    if (_filterMetadata != null) count++;
    return count;
  }

  void _resetFilters() {
    _clearFilters();
    ref.read(settingsProvider.notifier).setHistorySortMode('latest');
  }

  /// Clears the filters and keeps the chosen sort.
  void _clearFilters() {
    ref.read(librarySourceProvider.notifier).choose(null);
    setState(() {
      _filterQuality = null;
      _filterFormat = null;
      _filterMetadata = null;
      _resetLibraryPaging();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (context.isMornye && widget.librarySection == null) {
      // Like search results, Mornye's root replaces the Material pager.
      if (_isPageControllerInitialized) _pagerReplacedBySearch = true;
      return MornyeLibraryScreen(
        // The desktop sidebar lists the sections, so its root is Recently
        // Added, as in the reference app.
        page: isDesktopPlatform
            ? MornyeLibraryPage.recent
            : MornyeLibraryPage.overview,
        onOpenSection: (section) => pushPage<void>(
          context,
          (_) => Scaffold(body: QueueTab(librarySection: section)),
        ),
      );
    }
    _initializePageController();
    _applyDefaultLibraryViewOnTabVisible();
    ref.watch(settingsProvider.select((s) => s.historySortMode));
    if (_sortMode.startsWith('favorite-')) {
      // A star can move a song across page boundaries. Discard old cursors.
      ref.listen(libraryFavoriteSortKeysProvider, (_, _) {
        setState(_resetLibraryPaging);
      });
    }
    _desktopSongsTable = ref.watch(
      settingsProvider.select((s) => s.desktopSongsTable),
    );
    final localLibraryEnabled = ref.watch(
      settingsProvider.select((s) => s.localLibraryEnabled),
    );

    ref.listen(downloadQueueLookupProvider, (previous, next) {
      _completionBridgeTracker.onQueueLookupChanged(
        previous,
        next,
        setState: setState,
        refreshPath: _refreshCompletionBridgePath,
      );
    });
    ref.listen<int>(
      downloadHistoryProvider.select((state) => state.loadedIndexVersion),
      (previous, next) {
        if (previous == null || previous == next) return;
        final historyItems = ref.read(downloadHistoryProvider).items;
        _completionBridgeTracker.refreshPaths(
          historyItems,
          refreshPath: _refreshCompletionBridgePath,
        );
        // The family provider already reruns for the new revision. Retain its
        // last successful page while SQLite is loading so metadata backfills
        // and download completions cannot flash the Library as empty.
        unawaited(_refreshLoadedPages());
      },
    );
    if (localLibraryEnabled) {
      ref.listen<int>(
        localLibraryProvider.select((state) => state.loadedIndexVersion),
        (previous, next) {
          if (previous == null || previous == next) return;
          // Keep stale rows visible until the refreshed query replaces them.
          unawaited(_refreshLoadedPages());
        },
      );
    }

    if (widget.librarySection == 'downloads') {
      final ids = ref.watch(
        downloadQueueLookupProvider.select((s) => s.notCompletedItemIds),
      );
      final colors = Theme.of(context).colorScheme;
      // Mornye on a computer keeps the queue's tools in the page toolbar.
      final desktopList = context.isMornye && isDesktopPlatform;
      // A paired computer that downloads adds "This device | Server".
      final serverSegment = ref.watch(linkServerDownloadsAvailableProvider);
      final showServer =
          serverSegment && ref.watch(linkDownloadsShowServerProvider);
      if (showServer) {
        return CustomScrollView(
          slivers: [
            AppSliverHeader.page(title: context.l10n.libraryDownloads),
            const SliverToBoxAdapter(child: LinkDownloadsSegment()),
            const LinkServerDownloadsSection(),
            const NavBarSliverSpacer(),
          ],
        );
      }
      final slots = _leavingDownloads.slots(
        ids,
        animate:
            materialRefreshedLayout(context) &&
            !MediaQuery.disableAnimationsOf(context),
      );
      return CustomScrollView(
        slivers: [
          AppSliverHeader.page(
            title: context.l10n.libraryDownloads,
            actions: desktopList && ids.isNotEmpty
                ? _buildDesktopQueueToolbar(context)
                : null,
          ),
          if (serverSegment)
            const SliverToBoxAdapter(child: LinkDownloadsSegment()),
          const SliverToBoxAdapter(child: MinimizedBatchList()),
          _buildQueueHeaderSliver(context, colors),
          // The rows share the header's centered column on wide windows.
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: wideListInset(context)),
            sliver: SliverList.builder(
              itemCount: slots.length,
              findChildIndexCallback: materialRefreshedLayout(context)
                  ? (key) => _leavingDownloads.slotOf(slots, key)
                  : null,
              itemBuilder: (context, index) {
                final id = slots[index];
                final row = TrackCardSegment.at(
                  key: ValueKey(id),
                  index: index,
                  count: slots.length,
                  child: _QueueItemSliverRow(
                    itemId: id,
                    colorScheme: colors,
                    itemBuilder: _buildQueueItem,
                  ),
                );
                // A finished or removed download closes up where it stood.
                return !_leavingDownloads.isLeaving(id)
                    ? LeavingRow.live(_leavingDownloads, id, row, slot: index)
                    : LeavingRow.gone(
                        _leavingDownloads,
                        id,
                        onGone: () =>
                            setState(() => _leavingDownloads.gone(id)),
                      );
              },
            ),
          ),
          // The empty state fades in as the last download closes up, as a
          // loaded page fades in; rows coming back show at once.
          ...fadeLoadedState(
            context,
            loading: ids.isNotEmpty,
            key: const ValueKey('downloads-empty'),
            [
              if (ids.isEmpty && materialPhoneLayout(context))
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: EmptyState(
                    icon: Icons.download_done_rounded,
                    title: context.l10n.libraryNoActiveDownloads,
                    message: context.l10n.libraryNoActiveDownloadsMessage,
                  ),
                )
              else if (ids.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Text(
                      context.l10n.libraryNoActiveDownloads,
                      style: desktopList
                          ? TextStyle(
                              fontSize: 13,
                              color: colors.onSurfaceVariant,
                            )
                          : null,
                    ),
                  ),
                ),
            ],
          ),
          const NavBarSliverSpacer(),
        ],
      );
    }

    final hasQueueItems = ref.watch(
      downloadQueueLookupProvider.select((lookup) => lookup.itemIds.isNotEmpty),
    );
    // The pager shows pending downloads inline. Section pages keep them on
    // Downloads, so adding a download can leave Songs and Playlists alone.
    // Watch once here to avoid a subscription per PageView item build.
    final notCompletedItemIds = hasQueueItems && widget.librarySection == null
        ? ref.watch(
            downloadQueueLookupProvider.select(
              (lookup) => lookup.notCompletedItemIds,
            ),
          )
        : const <String>[];
    // Rewind replays what the built-in player recorded.
    final listeningStatisticsEnabled =
        ref.watch(playerUiEnabledProvider) &&
        ref.watch(settingsProvider.select((s) => s.listeningStatisticsEnabled));
    final historyTotalCount = ref.watch(
      downloadHistoryProvider.select((state) => state.totalCount),
    );
    // Completion-bridge cells need the finalized in-memory history record
    // immediately, before the database-backed Library page refresh lands.
    // Only subscribe while the queue or bridge is active.
    final inMemoryHistoryItems = hasQueueItems || _completionBridge.isNotEmpty
        ? ref.watch(downloadHistoryProvider.select((state) => state.items))
        : const <DownloadHistoryItem>[];
    final localLibraryTotalCount = localLibraryEnabled
        ? ref.watch(localLibraryProvider.select((state) => state.totalCount))
        : 0;
    // Watch with selector on key fields to reduce unnecessary rebuilds.
    // LibraryCollectionsState doesn't implement == so watching without
    // selector rebuilds on every provider notification.
    ref.watch(
      libraryCollectionsProvider.select(
        (s) => (
          s.wishlistCount,
          s.lovedCount,
          s.favoriteArtistCount,
          s.playlistCount,
          s.hasPlaylistTracks,
          s.isLoaded,
        ),
      ),
    );
    final collectionState = ref.read(libraryCollectionsProvider);
    final historyViewMode = ref.watch(
      settingsProvider.select((s) => s.historyViewMode),
    );
    final String historyFilterMode =
        widget.librarySection ??
        ref.watch<String>(settingsProvider.select((s) => s.historyFilterMode));
    // Keep this mode out of the page-provider request: changing only badge
    // text must not re-query the database or reset Library pagination.
    _libraryQualityLabelMode = ref.watch(
      settingsProvider.select((s) => s.libraryQualityLabelMode),
    );
    final colorScheme = Theme.of(context).colorScheme;
    // A source chosen on another Library page starts these lists over.
    ref.listen(librarySourceProvider, (_, _) {
      if (mounted) setState(_resetLibraryPaging);
    });
    ref.watch(librarySourceProvider);
    final countsRequest = LibraryCountsRequest(
      searchQuery: _searchQuery,
      filterSource: _filterSource,
      filterQuality: _filterQuality,
      filterFormat: _filterFormat,
      filterMetadata: _filterMetadata,
      localLibraryEnabled: localLibraryEnabled,
    );
    final searchingLibrary =
        _searchQuery.isNotEmpty &&
        !isAlbumCompletenessFilter(_filterMetadata) &&
        !_isSelectionMode &&
        !_isPlaylistSelectionMode;
    _reopenPagerAfterSearch(searchingLibrary, historyFilterMode);
    final countsValue = searchingLibrary
        ? const AsyncData(
            QueueLibraryCounts(
              allTrackCount: 0,
              albumCount: 0,
              singleTrackCount: 0,
            ),
          )
        : ref.watch(libraryCountsProvider(countsRequest));
    if (!identical(_snapshotHistory, inMemoryHistoryItems)) {
      _snapshotHistory = inMemoryHistoryItems;
      _historySnapshots.clear();
      _historySnapshotCountsByTotal.clear();
    }
    final historySnapshotFallbackEnabled =
        hasQueueItems &&
        inMemoryHistoryItems.isNotEmpty &&
        countsRequest.allowsInMemoryHistoryFallback;
    final historySnapshotCounts = historySnapshotFallbackEnabled
        ? _historySnapshotCountsByTotal.putIfAbsent(
            historyTotalCount,
            () => _historySnapshotCounts(
              inMemoryHistoryItems,
              persistedTotalCount: historyTotalCount,
            ),
          )
        : null;
    final queueCounts = _pager.resolveCounts(
      countsValue,
      countsRequest,
      nonEmptyFallback: historySnapshotCounts,
    );

    _QueueLibraryPageRequest pageRequest(String filterMode) {
      final offset = _pager.pageOffsetFor(filterMode);
      final baseRequest = _pageRequestAt(
        filterMode,
        offset,
        localLibraryEnabled: localLibraryEnabled,
      );
      if (offset == 0) return baseRequest;
      final previousPage = _pager.cachedPageAt(
        baseRequest,
        offset - _libraryPageSize,
      );
      return _pageRequestAt(
        filterMode,
        offset,
        localLibraryEnabled: localLibraryEnabled,
        cursor: previousPage?.nextCursor,
      );
    }

    final activePageRequest = pageRequest(historyFilterMode);
    // The Artists, Genres and Folders pages browse their own queries.
    final activePageValue =
        searchingLibrary ||
            historyFilterMode == 'artists' ||
            historyFilterMode == 'genres' ||
            historyFilterMode == 'folders'
        ? const AsyncData(_QueueLibraryPageData())
        : ref.watch(_queueLibraryPageProvider(activePageRequest));

    // The in-memory snapshot regroups every history item. It is only needed
    // when a page is still empty, so build it on demand and at most once per
    // mode for the (immutable) history list. Each mode resolves once per
    // build; the page view and the selection overlay share the result.
    final pageDataByMode = <String, _QueueLibraryPageData>{};
    _QueueLibraryPageData pageData(String filterMode) =>
        pageDataByMode.putIfAbsent(filterMode, () {
          final request = filterMode == historyFilterMode
              ? activePageRequest
              : pageRequest(filterMode);
          final historySnapshotAvailable =
              hasQueueItems &&
              inMemoryHistoryItems.isNotEmpty &&
              request.allowsInMemoryHistoryFallback;
          return _pager.resolvePageData(
            filterMode == historyFilterMode ? activePageValue : null,
            request,
            nonEmptyFallback: historySnapshotAvailable
                ? () => _historySnapshots.putIfAbsent(
                    (request.filterMode, request.limit),
                    () => _QueueLibraryPageData.fromHistorySnapshot(
                      inMemoryHistoryItems,
                      filterMode: request.filterMode,
                      limit: request.limit,
                    ),
                  )
                : null,
          );
        });

    _FilterContentData getFilterData(String filterMode) {
      final page = pageData(filterMode);
      final totalTrackCount = switch (filterMode) {
        'singles' => queueCounts.singleTrackCount,
        'albums' || 'playlists' => 0,
        _ => queueCounts.allTrackCount,
      };
      final totalAlbumCount = filterMode == 'albums'
          ? queueCounts.albumCount
          : null;
      final cached = _filterDataByMode[filterMode];
      if (cached != null &&
          identical(cached.$1, page) &&
          cached.$2 == totalTrackCount &&
          cached.$3 == totalAlbumCount) {
        return cached.$4;
      }
      final data = page.toFilterContentData(
        totalTrackCount: totalTrackCount,
        totalAlbumCount: totalAlbumCount,
      );
      _filterDataByMode[filterMode] = (
        page,
        totalTrackCount,
        totalAlbumCount,
        data,
      );
      return data;
    }

    final currentPageData = pageData(historyFilterMode);
    final currentLoadedCount = historyFilterMode == 'albums'
        ? currentPageData.groupedAlbums.length +
              currentPageData.groupedLocalAlbums.length
        : currentPageData.items.length;
    final currentTotalCount = switch (historyFilterMode) {
      'albums' => queueCounts.albumCount,
      'singles' => queueCounts.singleTrackCount,
      'playlists' || 'artists' || 'genres' || 'folders' => 0,
      _ => queueCounts.allTrackCount,
    };
    final hasMoreLibrary = currentLoadedCount < currentTotalCount;
    _hasMoreSelectableTracks =
        hasMoreLibrary ||
        (countsValue.isLoading && currentLoadedCount >= _libraryPageSize);
    final isLibraryPageLoading =
        countsValue.isLoading || activePageValue.isLoading;
    final hasAnyLibraryItems =
        queueCounts.allTrackCount > 0 || queueCounts.albumCount > 0;
    final hasLibraryContent =
        historyTotalCount > 0 ||
        inMemoryHistoryItems.isNotEmpty ||
        (localLibraryEnabled && localLibraryTotalCount > 0);
    final hasActiveSearch =
        _searchQuery.isNotEmpty || _searchController.text.trim().isNotEmpty;
    final folderCatalog =
        (widget.librarySection == null || historyFilterMode == 'playlists') &&
            localLibraryEnabled
        ? ref.watch(folderPlaylistsProvider)
        : const AsyncData(<FolderPlaylist>[]);
    final folderPlaylists = folderCatalog.value ?? const <FolderPlaylist>[];
    final hasCollections =
        folderPlaylists.isNotEmpty ||
        collectionState.playlistCount > 0 ||
        collectionState.wishlistCount > 0 ||
        collectionState.lovedCount > 0 ||
        collectionState.favoriteArtistCount > 0;
    final shouldShowLibraryControls =
        hasLibraryContent ||
        hasAnyLibraryItems ||
        hasCollections ||
        hasActiveSearch;
    final showSearchField = shouldShowLibraryControls || hasQueueItems;
    final songsTable = _songsTableLayout(context, historyFilterMode);
    // A computer's other section pages keep the search in the toolbar too.
    final toolbarSearch =
        context.isMornye &&
        isDesktopPlatform &&
        widget.librarySection != null &&
        !songsTable;
    // A Material computer's Library sets that short field in its toolbar in
    // place of the phone's bar under the title.
    final rootToolbarSearch =
        !context.isMornye && isDesktopPlatform && widget.librarySection == null;
    final listInset = wideListInset(context);
    final pagePills = materialRefreshedLayout(context);
    if (!searchingLibrary) {
      _scheduleBlankLibraryRepair(
        hasQueueItems: hasQueueItems,
        hasLibraryContent: hasLibraryContent,
        hasAnyLibraryItems: hasAnyLibraryItems,
        isLibraryPageLoading: isLibraryPageLoading,
      );
    }

    final selectionItems = getFilterData(
      historyFilterMode,
    ).filteredUnifiedItems;

    // Song rows take the queue swipe. A grid of songs and the collection
    // pages have none. Folders (null) needs its own subscription while
    // resting there, since songs can appear beside the folders.
    final swipeToQueue =
        !searchingLibrary &&
        widget.librarySection == null &&
        queueSwipeEnabled(ref);
    bool? rowSwipe(int index) {
      if (!swipeToQueue) return false;
      return switch (_modeForPage(index)) {
        'all' || 'singles' => historyViewMode != 'grid',
        'folders' => null,
        _ => false,
      };
    }

    final restingSwipe = rowSwipe(_restingPage);
    final bool rowsTakeSwipe =
        restingSwipe ??
        ref.watch<bool>(
          libraryDirectoryIndexProvider.select(
            (index) => index.value?.root.tracks.isNotEmpty ?? false,
          ),
        );

    // The back and search lenses share one backdrop read. The group needs
    // a box around the header slivers. Keep scrolling content out of it, as
    // it can pass behind either button.
    Widget libraryScrollView({
      required List<Widget> headerSlivers,
      required Widget body,
    }) {
      final groupToolbar =
          widget.librarySection != null &&
          context.isMornye &&
          !isDesktopPlatform;
      final scroll = NestedScrollView(
        key: _libraryScrollKey,
        controller: _libraryScrollController,
        // Crossing the top changes the inner scroll flag. The header only
        // changes with the Library, so reuse its search field and tabs.
        headerSliverBuilder: (_, _) => headerSlivers,
        body: groupToolbar
            ? GlassBackdropGroup(enabled: false, child: body)
            : body,
      );
      // Its outer list skips the shared scroll behaviour's backdrop.
      final snowy = SnowBackdrop(child: scroll);
      return groupToolbar ? GlassBackdropGroup(child: snowy) : snowy;
    }

    final page = PopScope(
      canPop:
          !_isSelectionMode &&
          !_isPlaylistSelectionMode &&
          _pendingSelectAll == null,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) {
          if (_isPlaylistSelectionMode) {
            _exitPlaylistSelectionMode();
          } else if (_isSelectionMode || _pendingSelectAll != null) {
            _exitSelectionMode();
          }
        }
      },
      child: Stack(
        children: [
          // ScrollConfiguration disables stretch overscroll to fix _StretchController exception
          // This is a known Flutter issue with NestedScrollView + Material 3 stretch indicator
          ScrollConfiguration(
            behavior: ScrollConfiguration.of(
              context,
            ).copyWith(overscroll: false),
            child: libraryScrollView(
              headerSlivers: [
                if (widget.librarySection == null)
                  AppSliverHeader.tabRoot(
                    title: context.l10n.navLibrary,
                    alignToContent: true,
                    actions: [
                      if (showSearchField && rootToolbarSearch)
                        _toolbarSearchField(
                          const ValueKey('library-root-toolbar-search'),
                          context.l10n.navLibrary,
                        )
                      else if (showSearchField)
                        _buildSearchAction(),
                      const OpenAudioButton(),
                    ],
                  )
                else if (songsTable)
                  AppSliverHeader.page(
                    title: context.l10n.searchSongs,
                    actions: _buildSongsTableToolbar(
                      context,
                      songs: selectionItems,
                      totalTrackCount: getFilterData(
                        historyFilterMode,
                      ).totalTrackCount,
                      showSearchField: showSearchField,
                    ),
                  )
                else
                  AppSliverHeader.page(
                    title: widget.librarySection == 'playlists'
                        ? context.l10n.searchPlaylists
                        : context.l10n.searchSongs,
                    actions: [
                      // A computer makes playlists from the toolbar.
                      if (toolbarSearch &&
                          widget.librarySection == 'playlists' &&
                          !_isPlaylistSelectionMode) ...[
                        ..._plainTools(_playlistOrderTools(context)),
                        IconButton(
                          key: const ValueKey('playlists-toolbar-create'),
                          tooltip: context.l10n.collectionCreatePlaylist,
                          icon: const AppIcon.adaptive(Icons.add),
                          onPressed: () => _showCreatePlaylistDialog(context),
                        ),
                      ],
                      if (showSearchField && toolbarSearch)
                        _toolbarSearchField(
                          const ValueKey('library-toolbar-search'),
                          widget.librarySection == 'playlists'
                              ? context.l10n.searchPlaylists
                              : context.l10n.searchSongs,
                        )
                      else if (showSearchField)
                        _buildSearchAction(),
                    ],
                  ),

                const SliverToBoxAdapter(child: MinimizedBatchList()),
                if (showSearchField &&
                    !songsTable &&
                    !toolbarSearch &&
                    !rootToolbarSearch)
                  SliverToBoxAdapter(
                    key: _searchFieldKey,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        16 + listInset,
                        8,
                        16 + listInset,
                        0,
                      ),
                      child: GestureDetector(
                        onTap: () {},
                        child: AppSearchField(
                          controller: _searchController,
                          focusNode: _searchFocusNode,
                          hintText: context.l10n.librarySearchHint,
                          clearTooltip: context.l10n.dialogClear,
                          samplesBackdrop: false,
                          onChanged: _onSearchChanged,
                          onClear: _clearSearch,
                        ),
                      ),
                    ),
                  ),

                // Playlists can contain online tracks or be empty. Navigation
                // must stay reachable before any songs are downloaded or scanned.
                if (!searchingLibrary && widget.librarySection == null)
                  SliverToBoxAdapter(
                    // Material's pills scroll out to the pane's edges.
                    child: Padding(
                      padding: pagePills
                          ? const EdgeInsets.only(top: 8)
                          : EdgeInsets.fromLTRB(
                              16 + listInset,
                              12,
                              16 + listInset,
                              4,
                            ),
                      child: _LibraryPageTabs(
                        pills: pagePills,
                        pager: _filterPageController,
                        pillInset: 16 + listInset,
                        selectedIndex: _pageIndexFor(historyFilterMode),
                        onSelected: _animateToFilterPage,
                        tabs: [
                          (context.l10n.searchSongs, queueCounts.allTrackCount),
                          (
                            context.l10n.historyFilterAlbums,
                            queueCounts.albumCount,
                          ),
                          // Artist totals need a full scan; the tab shows
                          // none rather than a guess.
                          (context.l10n.searchArtists, null),
                          (context.l10n.libraryGenres, null),
                          (
                            context.l10n.searchPlaylists,
                            _getVisibleCollectionEntries(
                                  collectionState,
                                ).length +
                                folderPlaylists.length,
                          ),
                          (context.l10n.libraryFolders, null),
                        ],
                      ),
                    ),
                  ),
              ],
              body: searchingLibrary
                  ? CustomScrollView(
                      key: const ValueKey('library-search-results'),
                      slivers: [
                        LibrarySearchResults(
                          query: _searchQuery,
                          source: _filterSource,
                          songList: _searchSongList(),
                          onOpenArtist: (artist) => pushPage<void>(
                            context,
                            (_) => LibraryArtistScreen(artist: artist),
                          ),
                        ),
                        const NavBarSliverSpacer(),
                      ],
                    )
                  : widget.librarySection != null
                  ? _buildFilterContent(
                      context: context,
                      colorScheme: colorScheme,
                      filterMode: historyFilterMode,
                      historyViewMode: 'list',
                      hasQueueItems: false,
                      filterData: getFilterData(historyFilterMode),
                      folderPlaylists: folderPlaylists,
                      collectionState: collectionState,
                      hasMoreLibrary: hasMoreLibrary,
                      isPageLoading: isLibraryPageLoading,
                      inMemoryHistoryItems: inMemoryHistoryItems,
                      notCompletedItemIds: notCompletedItemIds,
                      listeningStatisticsEnabled: listeningStatisticsEnabled,
                    )
                  : NotificationListener<ScrollEndNotification>(
                      onNotification: (notification) {
                        final metrics = notification.metrics;
                        if (notification.depth != 0 ||
                            metrics is! PageMetrics) {
                          return false;
                        }
                        final page = metrics.page?.round();
                        if (page != null && page != _restingPage) {
                          // Keep the new index for later view changes. Only
                          // rebuild now if the swipe handling changes.
                          if (rowSwipe(page) == restingSwipe) {
                            _restingPage = page;
                          } else {
                            setState(() => _restingPage = page);
                          }
                        }
                        return false;
                      },
                      child: SharedAxisPageSwitch(
                        controller: _filterPageController!,
                        child: PageView.builder(
                          controller: _filterPageController!,
                          // On a page of song rows that swipe to queue, the
                          // tabs alone change pages, so the two sideways
                          // swipes never compete.
                          physics: rowsTakeSwipe
                              ? const NeverScrollableScrollPhysics()
                              : const ClampingScrollPhysics(),
                          onPageChanged: _onFilterPageChanged,
                          itemCount: _filterModes.length,
                          itemBuilder: (context, index) {
                            if (_filterModes[index] == 'artists') {
                              return _buildArtistsPage(context, colorScheme);
                            }
                            if (_filterModes[index] == 'genres') {
                              return _buildGenresPage(context, colorScheme);
                            }
                            if (_filterModes[index] == 'folders') {
                              return const LibraryDirectoryView(
                                showHeader: false,
                              );
                            }
                            final filterMode = _modeForPage(index);
                            final filterData = getFilterData(filterMode);
                            return _buildFilterContent(
                              context: context,
                              colorScheme: colorScheme,
                              filterMode: filterMode,
                              historyViewMode: historyViewMode,
                              hasQueueItems: hasQueueItems,
                              notCompletedItemIds: notCompletedItemIds,
                              listeningStatisticsEnabled:
                                  listeningStatisticsEnabled,
                              filterData: filterData,
                              folderPlaylists: folderPlaylists,
                              collectionState: collectionState,
                              hasMoreLibrary: filterMode == historyFilterMode
                                  ? hasMoreLibrary
                                  : false,
                              isPageLoading: isLibraryPageLoading,
                              inMemoryHistoryItems: inMemoryHistoryItems,
                            );
                          },
                        ),
                      ),
                    ),
            ),
          ),
          if (_pendingSelectAll != null)
            const Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: EdgeInsets.all(12),
                child: AppLoadingIndicator(size: 20),
              ),
            ),
        ],
      ),
    );
    return DesktopListScope(
      onSelectAll: selectionItems.isEmpty
          ? null
          : () => _selectAll(selectionItems),
      onClearSelection: _isPlaylistSelectionMode
          ? _exitPlaylistSelectionMode
          : _isSelectionMode || _pendingSelectAll != null
          ? _exitSelectionMode
          : null,
      onDelete: _isSelectionMode && _pendingSelectAll == null
          ? () => _deleteSelected(selectionItems)
          : null,
      onActivate: () {
        final anchor = selectionItems
            .where((item) => item.id == _selectionAnchorId)
            .firstOrNull;
        if (anchor != null) _playLibraryItem(anchor, selectionItems);
      },
      // Keep the padding dependency off QueueTab. It would otherwise stay
      // subscribed even after selection ends and rebuild every visible row.
      child: Builder(
        builder: (context) {
          if (!_isSelectionMode && !_isPlaylistSelectionMode) return page;
          final bottomPadding = MediaQuery.paddingOf(context).bottom;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!context.mounted) return;
            if (_isSelectionMode) {
              _syncSelectionOverlay(
                items: selectionItems,
                bottomPadding: bottomPadding,
              );
            } else if (_isPlaylistSelectionMode) {
              _syncPlaylistSelectionOverlay(
                playlists: collectionState.playlists,
                bottomPadding: bottomPadding,
              );
            }
          });
          return page;
        },
      ),
    );
  }

  /// The Mornye desktop Downloads toolbar: Retry all while failed downloads
  /// wait, Pause or Resume, then Clear All, as round toolbar buttons.
  List<Widget> _buildDesktopQueueToolbar(BuildContext context) => [
    Consumer(
      builder: (context, ref, _) {
        final l10n = context.l10n;
        final failedCount = ref.watch(
          downloadQueueProvider.select((state) => state.failedCount),
        );
        final isProcessing = ref.watch(
          downloadQueueProvider.select((state) => state.isProcessing),
        );
        final isPaused = ref.watch(
          downloadQueueProvider.select((state) => state.isPaused),
        );
        final activeCount = ref.watch(
          downloadQueueProvider.select((state) => state.queuedCount),
        );
        final notifier = ref.read(downloadQueueProvider.notifier);
        final colorScheme = Theme.of(context).colorScheme;
        return Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 9,
          children: [
            if (failedCount > 0 && !isProcessing)
              IconButton(
                key: const ValueKey('downloads-retry-all'),
                tooltip: l10n.queueRetryAllFailed(failedCount),
                icon: const Icon(CupertinoIcons.arrow_clockwise),
                onPressed: notifier.retryAllFailed,
              ),
            if (activeCount > 0 || isPaused)
              IconButton(
                key: const ValueKey('downloads-pause'),
                tooltip: isPaused ? l10n.actionResume : l10n.actionPause,
                icon: Icon(
                  isPaused
                      ? CupertinoIcons.play_fill
                      : CupertinoIcons.pause_fill,
                ),
                onPressed: notifier.togglePause,
              ),
            IconButton(
              key: const ValueKey('downloads-clear-all'),
              tooltip: l10n.queueClearAll,
              icon: const Icon(CupertinoIcons.trash),
              onPressed: () => _showClearAllDialog(context, ref, colorScheme),
            ),
          ],
        );
      },
    ),
  ];

  Widget _buildQueueHeaderSliver(
    BuildContext context,
    ColorScheme colorScheme,
  ) {
    return Consumer(
      builder: (context, ref, child) {
        final queueCount = ref.watch(
          downloadQueueLookupProvider.select(
            (lookup) => lookup.notCompletedItemIds.length,
          ),
        );
        final failedCount = ref.watch(
          downloadQueueProvider.select((state) => state.failedCount),
        );
        final isProcessing = ref.watch(
          downloadQueueProvider.select((state) => state.isProcessing),
        );
        final isPaused = ref.watch(
          downloadQueueProvider.select((state) => state.isPaused),
        );
        final activeCount = ref.watch(
          downloadQueueProvider.select((state) => state.queuedCount),
        );
        // Says what the unfinished items are doing, not always Downloading.
        final title = activeCount == 0
            ? failedCount == queueCount
                  ? context.l10n.queueFailedCount(queueCount)
                  : context.l10n.queueStoppedCount(queueCount)
            : isPaused
            ? context.l10n.queuePausedCount(queueCount)
            : context.l10n.queueDownloadingCount(queueCount);
        // The header opens on the default spatial spring and fades on the
        // effects spring, both on one switcher clock; it leaves in the
        // fade's shorter time. Reduced motion switches at once.
        const still = AppMotionSpec(Duration.zero, Curves.linear);
        final reveal = AppMotion.spatial(
          context,
          still,
          mornye: MornyeMotion.standard,
        );
        final fade = AppMotion.effects(
          context,
          still,
          mornye: MornyeMotion.effects,
        );
        final length = reveal.duration > fade.duration
            ? reveal.duration
            : fade.duration;
        Curve over(AppMotionSpec spec) => length == Duration.zero
            ? Curves.linear
            : Interval(
                0,
                spec.duration.inMicroseconds / length.inMicroseconds,
                curve: spec.curve,
              );
        return SliverToBoxAdapter(
          child: AnimatedSwitcher(
            duration: length,
            reverseDuration: fade.duration,
            // Played backwards, the entrance springs would hold the leaving
            // header open and opaque for most of its exit.
            transitionBuilder: _QueueHeaderTransition.buildTransition,
            child: _QueueHeaderSlot(
              key: ValueKey(queueCount == 0 ? 'dl_header_empty' : 'dl_header'),
              revealCurve: over(reveal),
              fadeCurve: over(fade),
              exitCurve: fade.leaving,
              child: queueCount == 0
                  ? const SizedBox(width: double.infinity)
                  : context.isMornye && isDesktopPlatform
                  // A section heading, as Home's; the tools sit in the toolbar.
                  ? Padding(
                      padding: EdgeInsetsDirectional.fromSTEB(
                        DesktopDownloadLayout.gutter + wideListInset(context),
                        10,
                        DesktopDownloadLayout.gutter + wideListInset(context),
                        6,
                      ),
                      // Full width, so the switcher does not center it.
                      child: SizedBox(
                        width: double.infinity,
                        child: Semantics(
                          header: true,
                          child: Text(
                            title,
                            key: const ValueKey('downloads-desktop-heading'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: colorScheme.onSurface,
                                ),
                          ),
                        ),
                      ),
                    )
                  : Padding(
                      padding: EdgeInsetsDirectional.fromSTEB(
                        16 + wideListInset(context),
                        4,
                        4 + wideListInset(context),
                        4,
                      ),
                      child: Row(
                        children: [
                          AppIcon(
                            Icons.downloading_rounded,
                            size: 16,
                            color: colorScheme.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: RollingCountText(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.labelLarge
                                  ?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                    fontWeight: FontWeight.w600,
                                  ),
                            ),
                          ),
                          if (failedCount > 0 && !isProcessing)
                            AppIconButton(
                              onPressed: () => ref
                                  .read(downloadQueueProvider.notifier)
                                  .retryAllFailed(),
                              icon: const Icon(Icons.replay_rounded, size: 20),
                              tooltip: context.l10n.queueRetryAllFailed(
                                failedCount,
                              ),
                              color: colorScheme.primary,
                              visualDensity: VisualDensity.compact,
                            ),
                          if (activeCount > 0 || isPaused)
                            AppIconButton(
                              onPressed: () => ref
                                  .read(downloadQueueProvider.notifier)
                                  .togglePause(),
                              icon: GlyphSwap(
                                value: isPaused,
                                child: Icon(
                                  isPaused
                                      ? Icons.play_arrow_rounded
                                      : Icons.pause_rounded,
                                  size: 20,
                                ),
                              ),
                              tooltip: isPaused
                                  ? context.l10n.actionResume
                                  : context.l10n.actionPause,
                              color: colorScheme.onSurfaceVariant,
                              visualDensity: VisualDensity.compact,
                            ),
                          AppIconButton(
                            onPressed: () =>
                                _showClearAllDialog(context, ref, colorScheme),
                            icon: const Icon(Icons.clear_all_rounded, size: 20),
                            tooltip: context.l10n.queueClearAll,
                            color: colorScheme.error,
                            visualDensity: VisualDensity.compact,
                          ),
                        ],
                      ),
                    ),
            ),
          ),
        );
      },
    );
  }
}

class _QueueHeaderSlot extends StatelessWidget {
  const _QueueHeaderSlot({
    super.key,
    required this.revealCurve,
    required this.fadeCurve,
    required this.exitCurve,
    required this.child,
  });

  final Curve revealCurve;
  final Curve fadeCurve;
  final Curve exitCurve;
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

class _QueueHeaderTransition extends StatefulWidget {
  const _QueueHeaderTransition({
    super.key,
    required this.animation,
    required this.revealCurve,
    required this.fadeCurve,
    required this.exitCurve,
    required this.child,
  });

  final Animation<double> animation;
  final Curve revealCurve;
  final Curve fadeCurve;
  final Curve exitCurve;
  final Widget child;

  static Widget buildTransition(Widget child, Animation<double> animation) {
    final slot = child as _QueueHeaderSlot;
    return _QueueHeaderTransition(
      key: ValueKey(slot.key),
      animation: animation,
      revealCurve: slot.revealCurve,
      fadeCurve: slot.fadeCurve,
      exitCurve: slot.exitCurve,
      child: slot,
    );
  }

  @override
  State<_QueueHeaderTransition> createState() => _QueueHeaderTransitionState();
}

class _QueueHeaderTransitionState extends State<_QueueHeaderTransition> {
  late CurvedAnimation _size;
  late CurvedAnimation _opacity;
  late AnimationStatus _status;

  @override
  void initState() {
    super.initState();
    _initAnimations();
    _status = widget.animation.status;
    widget.animation.addStatusListener(_onStatus);
  }

  // A curve keeps the direction it started in, so an exit that cuts the
  // entrance short starts new curves to leave on the exit curve.
  void _onStatus(AnimationStatus status) {
    final cutShort =
        _status == AnimationStatus.forward && status == AnimationStatus.reverse;
    _status = status;
    if (!cutShort) return;
    setState(() {
      _disposeAnimations();
      _initAnimations();
    });
  }

  void _initAnimations() {
    _size = CurvedAnimation(
      parent: widget.animation,
      curve: widget.revealCurve,
      reverseCurve: widget.exitCurve,
    );
    _opacity = CurvedAnimation(
      parent: widget.animation,
      curve: widget.fadeCurve,
      reverseCurve: widget.exitCurve,
    );
  }

  void _disposeAnimations() {
    _size.dispose();
    _opacity.dispose();
  }

  @override
  void didUpdateWidget(_QueueHeaderTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animation != widget.animation) {
      oldWidget.animation.removeStatusListener(_onStatus);
      _disposeAnimations();
      _initAnimations();
      _status = widget.animation.status;
      widget.animation.addStatusListener(_onStatus);
      return;
    }
    // Every build makes new but equal curves; set them in place.
    _size
      ..curve = widget.revealCurve
      ..reverseCurve = widget.exitCurve;
    _opacity
      ..curve = widget.fadeCurve
      ..reverseCurve = widget.exitCurve;
  }

  @override
  void dispose() {
    widget.animation.removeStatusListener(_onStatus);
    _disposeAnimations();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizeTransition(
    sizeFactor: _size,
    alignment: Alignment.topCenter,
    child: FadeTransition(opacity: _opacity, child: widget.child),
  );
}
