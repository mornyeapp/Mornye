import 'dart:async';
import 'dart:io';
import 'dart:math' as math show exp, max, min;
import 'dart:math' show Random;
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:audio_service/audio_service.dart' show MediaItem;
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
import 'package:mornye/widgets/queue_swipe.dart';
import 'package:mornye/widgets/swipe_delete_dismissible.dart';
import 'package:mornye/widgets/download_state_switcher.dart';
import 'package:mornye/widgets/track_card.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/theme/mornye_icons.dart';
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
import 'package:mornye/widgets/app_slider.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/holiday_snow.dart';
import 'package:mornye/widgets/shelf_tile_ink.dart';
import 'package:mornye/widgets/album_detail_header.dart'
    show HeaderCircleButton, HeaderFilledButton, libraryAlbumTitle;
import 'package:mornye/widgets/album_gap_fill_sheet.dart';
import 'package:mornye/widgets/app_search_field.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/library_artist_picture.dart';
import 'package:mornye/widgets/library_directory_view.dart';
import 'package:mornye/widgets/library_pull_refresh.dart';
import 'package:mornye/services/library_search.dart' show LibrarySearchKind;
import 'package:mornye/widgets/library_search_results.dart';
import 'package:mornye/widgets/loaded_sliver_fade_in.dart'
    show LoadedSliverFadeIn, fadeLoadedState, loadingMarkDelay;
import 'package:mornye/widgets/library_source_note.dart';
import 'package:mornye/widgets/library_track_selection_bar.dart';
import 'package:mornye/widgets/library_view_toggle.dart';
import 'package:mornye/widgets/cover_columns.dart';
import 'package:mornye/widgets/cover_restack.dart';
import 'package:mornye/widgets/genre_card.dart';
import 'package:mornye/widgets/search_tools_row.dart';
import 'package:mornye/widgets/soft_cover.dart';
import 'package:mornye/widgets/up_next/song_face.dart' show songShapeOf;
import 'package:mornye/screens/onboarding/onboarding_shapes.dart'
    show SoftShape;
import 'package:mornye/utils/genre_tags.dart';
import 'package:mornye/utils/library_artist_name.dart';
import 'package:mornye/widgets/library_selection_playback_actions.dart';
import 'package:mornye/widgets/local_library_artwork_builder.dart';
import 'package:mornye/widgets/drag_select.dart';
import 'package:mornye/widgets/library_playlist_drag_source.dart';
import 'package:mornye/widgets/playlist_picker_sheet.dart';
import 'package:mornye/widgets/playlist_pocket/library_pocket.dart';
import 'package:mornye/widgets/playlist_pocket/playlist_shelf.dart';
import 'package:mornye/widgets/playlist_pocket/pocket_motion.dart';
import 'package:mornye/widgets/playlist_pocket/songs_in_hand.dart';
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
import 'package:mornye/widgets/header_toolbar_actions.dart'
    show HeaderPassingAction, HeaderToolbarGroup, showHeaderMenu;
import 'package:mornye/providers/library_search_provider.dart';
import 'package:mornye/providers/library_source_provider.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/widgets/app_shape.dart';
import 'package:mornye/widgets/library_fast_scroller.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/arrival_day.dart';
import 'package:mornye/utils/audio_quality_badge_policy.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/utils/file_access.dart';
import 'package:mornye/utils/library_format_filters.dart';
import 'package:mornye/utils/library_sort_order.dart';
import 'package:mornye/utils/library_source_options.dart';
import 'package:mornye/utils/ordered_range_selection.dart';
import 'package:mornye/utils/page_choices.dart';
import 'package:mornye/utils/saf_download_tree.dart';
import 'package:mornye/models/download_item.dart';
import 'package:mornye/models/home_pin.dart';
import 'package:mornye/models/library_source.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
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
import 'package:mornye/widgets/collection_hero/collection_press.dart';
import 'package:mornye/widgets/track_artwork_thumbnail.dart';
import 'package:mornye/screens/library_artist_screen.dart';
import 'package:mornye/screens/library_tracks_folder_screen.dart';
import 'package:mornye/screens/library_mix_screen.dart';
import 'package:mornye/screens/local_album_screen.dart';
import 'package:mornye/screens/mornye_library_screen.dart';
import 'package:mornye/screens/settings/library_settings_page.dart';
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/screens/settings/places/settings_place_route.dart';
import 'package:mornye/controllers/catalog_track_selection.dart';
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
import 'package:mornye/widgets/motion/arriving_row.dart' show moveListRows;
import 'package:mornye/widgets/motion/leaving_rows.dart';
import 'package:mornye/widgets/motion/rolling_count_text.dart';
import 'package:mornye/widgets/motion/room_switcher.dart';
import 'package:mornye/widgets/motion/selection_shift.dart';
import 'package:mornye/widgets/motion/step_swap.dart';
import 'package:mornye/widgets/opens_at.dart';
import 'package:mornye/widgets/selection_action_button.dart';
import 'package:mornye/widgets/mornye_context_menu.dart';
import 'package:mornye/widgets/mornye_pick_motion.dart';
import 'package:mornye/widgets/mornye_letter_index.dart';
import 'package:mornye/widgets/mornye_section_list.dart';
import 'package:mornye/widgets/mornye_song_list.dart';
import 'package:mornye/widgets/mornye_selection_bar.dart';
import 'package:mornye/widgets/mornye_tablet_scope.dart';
import 'package:mornye/widgets/selection_bottom_bar.dart';
import 'package:mornye/widgets/smoothed_progress.dart';
import 'package:mornye/widgets/song_row_tap.dart';
import 'package:mornye/widgets/track_collection_quick_actions.dart';
import 'package:mornye/widgets/track_detail_actions.dart';
import 'package:mornye/widgets/two_finger_pinch_listener.dart';
import 'package:mornye/utils/desktop_folders.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/compact_menu.dart' show CompactMenuPress;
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
import 'package:mornye/widgets/desktop/desktop_sidebar_playlist_menu.dart'
    show showDesktopPlaylistMenu;
import 'package:mornye/widgets/settings_form_choice.dart'
    show SettingsFormPopUp;
import 'package:mornye/widgets/desktop/desktop_table_columns.dart';
import 'package:mornye/widgets/desktop/desktop_top_row.dart'
    show DesktopWindowButtonRoom;
import 'package:mornye/widgets/desktop/hover_play_button.dart';
import 'package:mornye/widgets/desktop/library_track_menu.dart';
import 'package:mornye/widgets/desktop/row_action_reveal.dart';
import 'package:mornye/widgets/desktop/selection_bar_room.dart';
import 'package:mornye/widgets/desktop/sliver_wheel_zoom.dart';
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
part 'queue_tab_covers.dart';
part 'queue_tab_mornye_songs.dart';

typedef _QueueSummary = ({int failed, bool active, bool paused, bool retry});

_QueueSummary _watchQueueSummary(WidgetRef ref) => ref.watch(
  downloadQueueProvider.select(
    (state) => (
      failed: state.failedCount,
      active: state.queuedCount > 0,
      paused: state.isPaused,
      retry: state.failedCount > 0 && !state.isProcessing,
    ),
  ),
);

class QueueTab extends ConsumerStatefulWidget implements WideContentPage {
  final String? librarySection;

  /// Whether the shell shows this tab; it does when this is null. A
  /// listenable, so a switch of tab reaches the tab without building it
  /// again.
  final ValueListenable<bool>? tabActive;

  /// How many of [aheadParts] stand ready before the first visit, null from
  /// that visit on. Until then the tab reads nothing and shows no page.
  final int? ahead;

  /// The title, the page pills and the tools.
  static const aheadParts = 3;

  const QueueTab({super.key, this.librarySection, this.tabActive, this.ahead});

  /// What the parts built ahead are made of, or null while building them
  /// would start a read or show something else than the first visit does.
  static Object? aheadOf(WidgetRef ref) {
    final settings = ref.read(settingsProvider);
    final local = settings.localLibraryEnabled;
    if (!ref.read(downloadHistoryProvider.exists) ||
        !ref.read(downloadQueueProvider.exists) ||
        !ref.read(libraryCollectionsProvider.exists) ||
        local && !ref.read(localLibraryProvider.exists)) {
      return null;
    }
    final mode = settings.historyFilterMode;
    final history = ref.read(downloadHistoryProvider);
    final collections = ref.read(libraryCollectionsProvider);
    final library = local ? ref.read(localLibraryProvider) : null;
    final songs = library?.totalCount ?? 0;
    if (!const {'all', 'albums', 'singles'}.contains(mode) ||
        !{'last', mode}.contains(settings.defaultLibraryView) ||
        settings.historySortMode.startsWith('favorite-') ||
        ref.read(downloadQueueProvider).items.isNotEmpty ||
        history.loadedIndexVersion == 0 ||
        !collections.isLoaded ||
        (library?.isLoading ?? false) ||
        history.totalCount + songs == 0) {
      return null;
    }
    return (
      settings,
      history.totalCount,
      songs,
      collections,
      ref.read(librarySourceProvider),
      ref.read(playerUiEnabledProvider),
    );
  }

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

  /// Songs whose cell shows the web cover until their file's own is in.
  final _webCoverShown = <String>{};
  final Set<String> _dirtyEmbeddedCoverPaths = {};
  bool _embeddedCoverBroadcastAll = false;

  bool _isSelectionMode = false;
  bool _hasMoreSelectableTracks = false;
  Object? _pendingSelectAll;
  bool _isDraggingLibraryTrack = false;

  /// Where a finger carries songs over a tablet's page.
  final _carriedSongs = ValueNotifier<Offset?>(null);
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
      _slideSelectItemIds = const [];
    },
  );

  /// The filter page and song order a slide runs over, and the selection it
  /// began with.
  String? _slideSelectFilter;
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

  /// The Material Library: whether the search field is open over the tools,
  /// the covers that restack, the size chosen on each page, and the pinch
  /// or wheel that changes it.
  bool _searchOpen = false;
  final _restack = GlobalKey<CoverRestackState>();
  final _coverColumns = <String, int>{};
  Offset? _pinchAt;
  double _pinchBase = 1;
  double _wheelTravel = 0;

  /// Counts page refreshes, so a newer one or a reset drops an older read.
  int _pageRefresh = 0;
  late final _refreshPace = QueueLibraryRefreshPace(
    loadedPages: () => _pager.pagedOffsets.values.fold(
      0,
      (pages, offset) => pages + offset ~/ _libraryPageSize + 1,
    ),
    refresh: () => unawaited(_refreshLoadedPages()),
  );

  /// The page the tab shows, whether the Library holds more of it than is
  /// loaded, and whether it is being read.
  ({String mode, bool hasMore, bool loading}) _openPage = (
    mode: '',
    hasMore: false,
    loading: false,
  );

  /// The songs loaded for that page and how many it has in all.
  ({List<UnifiedLibraryItem> songs, int total}) _openSongs = (
    songs: const [],
    total: 0,
  );

  /// The next page is being read, which the end of the list shows.
  final _loadingMore = ValueNotifier(false);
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
    // Playlists have none of these. Keep the saved song order.
    return section == 'playlists' && _songOnlySort(mode) ? 'latest' : mode;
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
  DateTime? _sectionDay;
  List<_LibrarySection> _cachedTrackSections = const [];

  // The list of a Mornye phone's Songs, and the letter a finger asked for.
  final _songListKey = GlobalKey();
  final _songIndexShown = ValueNotifier(false);
  MornyeSectionLayout? _songLayout;
  String? _songLetterWanted;
  bool _songLetterReading = false;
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

  /// Per mode, what the page derives from its loaded songs: their ids, the
  /// songs without the pinned download rows, their navigation lists and the
  /// desktop table rows. Each is kept while its inputs stay the same, so a
  /// click or a resize does not walk every loaded song.
  final Map<String, _LoadedSongs> _loadedSongsByMode = {};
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

  /// Counts the changes [_keep] cannot see in what a part is built from: the
  /// tab's own fields and the theme, size and language around it.
  int _changes = 0;
  final _kept = <String, (Object, Widget)>{};

  /// The [part] as it was last built while [from] stays the same. A provider
  /// that concerns another part then leaves its rows and covers alone.
  Widget _keep(String part, Object from, Widget Function() build) {
    final key = (_changes, from);
    final kept = _kept[part];
    if (kept != null && kept.$1 == key) return kept.$2;
    final widget = build();
    _kept[part] = (key, widget);
    return widget;
  }

  @override
  void setState(VoidCallback fn) {
    _changes++;
    super.setState(fn);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _changes++;
  }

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
    _searchFocusNode.addListener(_onSearchFocusChanged);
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
    previous?.dispose();
  }

  /// When the shell switches back to this tab and a fixed default view is
  /// configured, jump the filter pager to it.
  void _applyDefaultLibraryViewOnTabVisible() {
    if (widget.librarySection != null || widget.ahead != null) return;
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
    _refreshPace.dispose();
    _loadingMore.dispose();
    _songIndexShown.dispose();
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
    _carriedSongs.dispose();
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
    if (!mounted) return;
    if (_coverLibrary(context) && !isDesktopPlatform) {
      _openSearch();
    } else {
      _searchFocusNode.requestFocus();
    }
  }

  Widget _buildSearchAction() => HeaderPassingAction(
    child: ValueListenableBuilder<bool>(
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
          child: !hidden
              ? const SizedBox.shrink()
              : context.isMornye && !isDesktopPlatform
              ? HeaderCircleButton(
                  key: const ValueKey('library-search-action'),
                  icon: Icons.search,
                  tooltip: context.l10n.mornyeSearch,
                  onPressed: _revealSearchField,
                )
              : AppIconButton(
                  key: const ValueKey('library-search-action'),
                  icon: const AppIcon(Icons.search),
                  tooltip: context.l10n.mornyeSearch,
                  onPressed: _revealSearchField,
                ),
        );
      },
    ),
  );

  // Counts and page rows arrive separately. Keep the field across both
  // updates, while still following the locale and the width of the pane.
  late final _scrollingSearch = SliverToBoxAdapter(
    key: _searchFieldKey,
    child: Builder(
      builder: (context) {
        final songs = _mornyeSongs(context);
        final edge = touchPageMargin(context) + wideListInset(context);
        return Padding(
          padding: EdgeInsets.fromLTRB(edge, 8, edge, 0),
          child: GestureDetector(
            onTap: () {},
            child: AppSearchField(
              controller: _searchController,
              focusNode: _searchFocusNode,
              hintText: songs
                  ? context.l10n.libraryFindIn(context.l10n.searchSongs)
                  : context.l10n.librarySearchHint,
              clearTooltip: context.l10n.dialogClear,
              samplesBackdrop: false,
              onChanged: _onSearchChanged,
              onClear: _clearSearch,
            ),
          ),
        );
      },
    ),
  );

  /// Mornye on a computer lists Songs in a desktop music library app's
  /// striped table, with the page's tools in the toolbar, unless the
  /// list with covers was chosen. A pane too narrow for the columns shows
  /// that list too.
  bool _songsTableLayout(BuildContext context, String filterMode) =>
      _songsTableOffered(context, filterMode) && _desktopSongsTable;

  /// The narrowest pane whose columns still show a title.
  static const _songsTableMinWidth = 480.0;

  bool _songsTableOffered(BuildContext context, String filterMode) =>
      context.isMornye &&
      isDesktopPlatform &&
      widget.librarySection != null &&
      (filterMode == 'all' || filterMode == 'singles') &&
      MediaQuery.sizeOf(context).width >= _songsTableMinWidth;

  /// Switches Songs between the table and the list with covers, the choice
  /// Appearance has too.
  Widget _songsViewSwitch(BuildContext context) => IconButton(
    key: const ValueKey('songs-view-switch'),
    tooltip: _desktopSongsTable
        ? context.l10n.librarySongsShowCovers
        : context.l10n.librarySongsShowTable,
    icon: AppIcon(
      _desktopSongsTable ? CupertinoIcons.square_list : CupertinoIcons.table,
    ),
    onPressed: () => ref
        .read(settingsProvider.notifier)
        .setDesktopSongsTable(!_desktopSongsTable),
  );

  /// The Songs table's toolbar: More with Shuffle and Create playlist, then
  /// the switch to the list with covers, Filters and the library search
  /// field.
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
      _songsViewSwitch(context),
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
          buttons: 3,
        ),
    ];
  }

  /// A computer's short toolbar search, named after its page as the
  /// reference's toolbar fields, among [buttons] of the page's own.
  Widget _toolbarSearchField(Key key, String section, {int buttons = 1}) =>
      Builder(
        builder: (context) => SizedBox(
          width: DesktopWindowButtonRoom.searchWidth(context, buttons: buttons),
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
        ),
      );

  void _resetLibraryPaging() {
    _songLetterWanted = null;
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
  }) {
    // Asked as it scrolls: the page itself may be older than the last read.
    final open = _openPage;
    return _pager.handleScrollNotification(
      notification: notification,
      filterMode: filterMode,
      hasMoreLibrary: open.mode == filterMode && open.hasMore,
      isPageLoading: open.loading || _loadingMore.value,
      setState: (turnPage) => unawaited(_loadNextPage(filterMode, turnPage)),
    );
  }

  /// Reads the page after the loaded ones, then shows it with [turnPage].
  /// Until then only the end of the list tells of it, so that a scroll meets
  /// one rebuild of the tab per page.
  Future<void> _loadNextPage(String filterMode, VoidCallback turnPage) async {
    final localLibraryEnabled = ref.read(settingsProvider).localLibraryEnabled;
    _QueueLibraryPageRequest requestAt(
      int offset, [
      QueueLibraryDbCursor? cursor,
    ]) => _pageRequestAt(
      filterMode,
      offset,
      localLibraryEnabled: localLibraryEnabled,
      cursor: cursor,
    );
    final loaded = _pager.pageOffsetFor(filterMode);
    final last = requestAt(loaded);
    final next = _queueLibraryPageProvider(
      requestAt(
        loaded + _libraryPageSize,
        _pager.cachedPageAt(last, loaded)?.nextCursor,
      ),
    );
    final page = ref.listenManual(next, (_, _) {});
    _loadingMore.value = true;
    try {
      await ref.read(next.future);
      if (!mounted) return;
      // The list may have started over or changed its order since.
      if (_pager.pageOffsetFor(filterMode) == loaded &&
          requestAt(loaded).pageScope == last.pageScope) {
        setState(turnPage);
      }
    } catch (_) {
      // The next scroll near the end asks again.
    } finally {
      if (mounted) _loadingMore.value = false;
      // The build of this frame takes the page over.
      WidgetsBinding.instance.addPostFrameCallback((_) => page.close());
    }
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
    if (index < 0 || index >= _filterModes.length) return;
    final filterMode = _modeForPage(index);
    final covers = _coverLibrary(context);
    if (ref.read(settingsProvider).historyFilterMode != filterMode) {
      if (_isSelectionMode) _exitSelectionMode();
      if (_isPlaylistSelectionMode) _exitPlaylistSelectionMode();
      ref.read(settingsProvider.notifier).setHistoryFilterMode(filterMode);
    } else if (covers) {
      // The selected pill can be ahead of a swipe or a pending change.
      final pager = _filterPageController;
      if (pager != null && pager.hasClients && pager.page == index) return;
    }
    if (covers) {
      void showPage() {
        final controller = _filterPageController;
        if (controller?.hasClients ?? false) controller!.jumpToPage(index);
      }

      // Folder rows have no flying covers. Start their fade on first layout.
      final pile = _restack.currentState;
      if (filterMode == 'folders' && pile != null) {
        pile.run(showPage, patience: Duration.zero);
      } else {
        _restackCovers(showPage);
      }
      return;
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
    _showAlbumsAs(singles: singles);
  }

  void _showAlbumsAs({required bool singles}) {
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

  String? _resolveDownloadedEmbeddedCoverPath(String? filePath) {
    return DownloadedEmbeddedCoverResolver.resolve(
      filePath,
      onChanged: _embeddedCoverChangedCallback(filePath),
      width: listCoverSize,
    );
  }

  ValueListenable<bool> _fileExistsListenable(String? filePath) {
    return _fileExistsCache.listenable(filePath);
  }

  void _refreshCompletionBridgePaths(Set<String> paths) {
    for (final path in paths) {
      _fileExistsCache.refreshForPath(path);
    }
    _completionBridgePlayableProbe.refreshForPaths(paths);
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
    final ahead = widget.ahead;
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
        refreshPaths: _refreshCompletionBridgePaths,
      );
    });
    // What was removed leaves the list at once, also while a batch runs.
    void libraryChanged(int before, int now) => _refreshPace.changed(
      downloading: now >= before && ref.read(_batchRunsProvider),
    );
    ref.listen<(int, int)>(
      downloadHistoryProvider.select(
        (state) => (state.loadedIndexVersion, state.totalCount),
      ),
      (previous, next) {
        if (previous == null || previous.$1 == next.$1) return;
        _refreshCompletionBridgePaths(
          _completionBridgeTracker.pathsToRefresh(
            ref.read(downloadHistoryProvider),
          ),
        );
        // The family provider already reruns for the new revision. Retain its
        // last successful page while SQLite is loading so metadata backfills
        // and download completions cannot flash the Library as empty.
        libraryChanged(previous.$2, next.$2);
      },
    );
    ref.listen(_batchRunsProvider, (_, runs) {
      if (!runs) _refreshPace.batchEnded();
    });
    if (localLibraryEnabled) {
      ref.listen<(int, int)>(
        localLibraryProvider.select(
          (state) => (state.loadedIndexVersion, state.totalCount),
        ),
        (previous, next) {
          if (previous == null || previous.$1 == next.$1) return;
          // Keep stale rows visible until the refreshed query replaces them.
          libraryChanged(previous.$2, next.$2);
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
      final slots = _leavingDownloads.slots(
        ids,
        immutable: true,
        animate: moveListRows(context),
      );
      return CustomScrollView(
        slivers: [
          AppSliverHeader.page(
            title: context.l10n.libraryDownloads,
            actions: desktopList && ids.isNotEmpty
                ? [
                    Consumer(
                      builder: (context, ref, _) => Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 9,
                        children: _queueActions(
                          context,
                          ref,
                          _watchQueueSummary(ref),
                          toolbar: true,
                        ),
                      ),
                    ),
                  ]
                : null,
          ),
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
              if (ids.isEmpty &&
                  (materialPhoneLayout(context) ||
                      context.isMornye && !isDesktopPlatform))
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
    final playerUi = ref.watch(playerUiEnabledProvider);
    final listeningStatisticsEnabled =
        playerUi &&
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
        : ahead != null
        ? const AsyncLoading<QueueLibraryCounts>()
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
        : ahead != null
        ? const AsyncLoading<_QueueLibraryPageData>()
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

    final currentPageData = pageData(historyFilterMode);
    final currentLoadedCount = historyFilterMode == 'albums'
        ? currentPageData.orderedAlbums.length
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
    _openPage = (
      mode: historyFilterMode,
      hasMore: hasMoreLibrary,
      loading: isLibraryPageLoading,
    );
    final hasAnyLibraryItems =
        queueCounts.allTrackCount > 0 || queueCounts.albumCount > 0;
    final hasLibraryContent =
        historyTotalCount > 0 ||
        inMemoryHistoryItems.isNotEmpty ||
        (localLibraryEnabled && localLibraryTotalCount > 0);
    final hasActiveSearch =
        _searchQuery.isNotEmpty || _searchController.text.trim().isNotEmpty;
    // The pill counts playlists without building a tile entry for each one.
    final collectionCount =
        collectionState.playlistCount +
        _specialCollectionEntries(collectionState).length;
    // Folder discovery can finish after Songs is on screen. Only an
    // otherwise empty Library needs its result to reveal the search field.
    final showSearchField =
        hasQueueItems ||
        hasLibraryContent ||
        hasAnyLibraryItems ||
        hasActiveSearch ||
        collectionCount > 0 ||
        (localLibraryEnabled &&
            (widget.librarySection == null ||
                historyFilterMode == 'playlists') &&
            ref.watch(
              folderPlaylistsProvider.select(
                (files) => files.value?.isNotEmpty ?? false,
              ),
            ));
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
    final covers = _coverLibrary(context);
    final pagesInToolsRow =
        covers &&
        showSearchField &&
        MediaQuery.widthOf(context) >= _oneRowWidth;
    if (covers && localLibraryEnabled && ahead == null) {
      // The pills show no count, but Playlists opens with its files found.
      ref.listen(folderPlaylistsProvider, (_, _) {});
    }
    Widget buildPageTabs(double inset) => Consumer(
      builder: (context, ref, _) {
        final folderCount = localLibraryEnabled && !covers
            ? ref.watch(
                folderPlaylistsProvider.select(
                  (files) => files.value?.length ?? 0,
                ),
              )
            : 0;
        // Pills leave the count of their page to the note by the title.
        int? count(int items) => covers ? null : items;
        return _LibraryPageTabs(
          pills: covers,
          pager: _filterPageController,
          pillInset: inset,
          selectedIndex: _pageIndexFor(historyFilterMode),
          onSelected: _animateToFilterPage,
          tabs: [
            (context.l10n.searchSongs, count(queueCounts.allTrackCount)),
            (context.l10n.historyFilterAlbums, count(queueCounts.albumCount)),
            // Artist totals need a full scan; the tab shows none rather than
            // a guess.
            (context.l10n.searchArtists, null),
            (context.l10n.libraryGenres, null),
            (
              context.l10n.searchPlaylists,
              count(collectionCount + folderCount),
            ),
            (context.l10n.libraryFolders, null),
          ],
        );
      },
    );
    Widget pageTabs(double inset) => _keep('pages', (
      inset,
      historyFilterMode,
      _filterPageController,
      localLibraryEnabled,
      covers ? null : (collectionCount, queueCounts),
    ), () => buildPageTabs(inset));
    if (!searchingLibrary) {
      _scheduleBlankLibraryRepair(
        hasQueueItems: hasQueueItems,
        hasLibraryContent: hasLibraryContent,
        hasAnyLibraryItems: hasAnyLibraryItems,
        isLibraryPageLoading: isLibraryPageLoading,
      );
    }

    final selectionItems = currentPageData.items;
    _openSongs = (songs: selectionItems, total: currentTotalCount);
    Widget coverTools() {
      final pages = pagesInToolsRow ? pageTabs(4) : null;
      final hasSongs =
          hasLibraryContent ||
          hasAnyLibraryItems ||
          _activeFilterCount > 0 ||
          _albumsShowSingles;
      final shuffles =
          historyFilterMode == 'all' &&
          playerUi &&
          (currentTotalCount > 0 ||
              // An unfiltered Library that has songs offers it before they
              // are counted.
              isLibraryPageLoading && hasSongs && _activeFilterCount == 0);
      Widget build() => _coverToolsSliver(
        context,
        pages: pages,
        mode: historyFilterMode,
        hasSongs: hasSongs,
        viewMode: historyViewMode,
        shuffles: shuffles,
      );
      // The order of the playlists is watched where its tools are built.
      if (historyFilterMode == 'playlists') return build();
      return _keep('tools', (
        pages,
        historyFilterMode,
        hasSongs,
        historyViewMode,
        shuffles,
        _sortMode,
        _activeFilterCount,
      ), build);
    }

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
          _pendingSelectAll == null &&
          !(covers && _searchOpen),
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) {
          if (_isPlaylistSelectionMode) {
            _exitPlaylistSelectionMode();
          } else if (_isSelectionMode || _pendingSelectAll != null) {
            _exitSelectionMode();
          } else if (_searchOpen) {
            _closeSearch();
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
                  _keep(
                    'header',
                    (
                      covers,
                      historyFilterMode,
                      searchingLibrary,
                      queueCounts.allTrackCount,
                      queueCounts.albumCount,
                      queueCounts.singleTrackCount,
                      collectionState,
                      localLibraryEnabled,
                      showSearchField,
                      rootToolbarSearch,
                      ahead == null,
                    ),
                    () => AppSliverHeader.tabRoot(
                      title: context.l10n.navLibrary,
                      alignToContent: true,
                      // A count known as the page shows does not fade in.
                      headingNote: ahead != null
                          ? const SizedBox.shrink()
                          : covers
                          ? _pageCountNote(
                              mode: historyFilterMode,
                              searching: searchingLibrary,
                              counts: queueCounts,
                              collections: collectionState,
                              localLibraryEnabled: localLibraryEnabled,
                            )
                          : null,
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
                    ),
                  )
                else if (songsTable)
                  AppSliverHeader.page(
                    title: context.l10n.searchSongs,
                    actions: _buildSongsTableToolbar(
                      context,
                      songs: selectionItems,
                      totalTrackCount: currentTotalCount,
                      showSearchField: showSearchField,
                    ),
                  )
                else if (_mornyeSongs(context))
                  AppSliverHeader.page(
                    title: context.l10n.searchSongs,
                    actions: _mornyeSongsToolbar(
                      context,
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
                      if (showSearchField &&
                          _songsTableOffered(context, historyFilterMode))
                        _songsViewSwitch(context),
                      if (showSearchField && toolbarSearch)
                        _toolbarSearchField(
                          const ValueKey('library-toolbar-search'),
                          widget.librarySection == 'playlists'
                              ? context.l10n.searchPlaylists
                              : context.l10n.searchSongs,
                          buttons: 2,
                        )
                      else if (showSearchField)
                        _buildSearchAction(),
                    ],
                  ),

                const SliverToBoxAdapter(child: MinimizedBatchList()),
                if (showSearchField &&
                    !covers &&
                    !songsTable &&
                    !toolbarSearch &&
                    !rootToolbarSearch)
                  if (!_mornyeSongs(context))
                    _scrollingSearch
                  else if (_songsToolbarSearch(context) == null)
                    _restsWhilePicking(context, _scrollingSearch),

                // Playlists can contain online tracks or be empty. Navigation
                // must stay reachable before any songs are downloaded or scanned.
                if ((!searchingLibrary || covers) &&
                    widget.librarySection == null &&
                    !pagesInToolsRow &&
                    (ahead ?? QueueTab.aheadParts) > 1)
                  SliverToBoxAdapter(
                    // An open search takes the pages' place.
                    child: FoldAway(
                      shown:
                          !covers ||
                          (isDesktopPlatform
                              ? !searchingLibrary
                              : !_searchOpen),
                      child: Padding(
                        // Material's pills scroll out to the pane's edges.
                        padding: covers
                            ? const EdgeInsets.only(top: 8)
                            : EdgeInsets.fromLTRB(
                                16 + listInset,
                                12,
                                16 + listInset,
                                4,
                              ),
                        child: pageTabs(16 + listInset),
                      ),
                    ),
                  ),
                if (covers &&
                    showSearchField &&
                    (ahead ?? QueueTab.aheadParts) > 2)
                  coverTools(),
              ],
              body: ahead != null
                  ? const SizedBox.shrink()
                  : searchingLibrary
                  ? CustomScrollView(
                      key: const ValueKey('library-search-results'),
                      keyboardDismissBehavior: searchedListKeyboard,
                      slivers: [
                        LibrarySearchResults(
                          query: _searchQuery,
                          source: _filterSource,
                          kind: _mornyeSongs(context)
                              ? LibrarySearchKind.songs
                              : null,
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
                      pageRef: ref,
                      colorScheme: colorScheme,
                      filterMode: historyFilterMode,
                      historyViewMode: 'list',
                      hasQueueItems: false,
                      page: currentPageData,
                      counts: queueCounts,
                      localLibraryEnabled: localLibraryEnabled,
                      collectionState: collectionState,
                      isPageLoading: isLibraryPageLoading,
                      notCompletedItemIds: notCompletedItemIds,
                      listeningStatisticsEnabled: listeningStatisticsEnabled,
                    )
                  : QueueSwipePager(
                      controller: _filterPageController!,
                      child: CoverRestack(
                        key: _restack,
                        child: SharedAxisPageSwitch(
                          controller: _filterPageController!,
                          child: PageView.builder(
                            controller: _filterPageController!,
                            physics: const ClampingScrollPhysics(),
                            onPageChanged: _onFilterPageChanged,
                            itemCount: _filterModes.length,
                            itemBuilder: (context, index) {
                              // These two read their own lists.
                              if (_filterModes[index] == 'artists') {
                                return _keep(
                                  'artists',
                                  colorScheme,
                                  () => _buildArtistsPage(context, colorScheme),
                                );
                              }
                              if (_filterModes[index] == 'genres') {
                                return _keep(
                                  'genres',
                                  colorScheme,
                                  () => _buildGenresPage(context, colorScheme),
                                );
                              }
                              if (_filterModes[index] == 'folders') {
                                return const LibraryDirectoryView(
                                  showHeader: false,
                                );
                              }
                              final filterMode = _modeForPage(index);
                              final page = pageData(filterMode);
                              // Covers already there do not show that a page
                              // is being read.
                              final settled =
                                  covers &&
                                  !hasQueueItems &&
                                  _completionBridge.isEmpty &&
                                  switch (filterMode) {
                                    'albums' => page.orderedAlbums.isNotEmpty,
                                    'playlists' =>
                                      _searchQuery.isEmpty &&
                                          collectionState.playlistCount > 0,
                                    'singles' =>
                                      page.items.isNotEmpty &&
                                          queueCounts.singleTrackCount > 0,
                                    _ =>
                                      page.items.isNotEmpty &&
                                          queueCounts.allTrackCount > 0,
                                  };
                              // A page swiped in for the first time is read
                              // once it is chosen.
                              final loading =
                                  !settled &&
                                  (isLibraryPageLoading ||
                                      filterMode != historyFilterMode &&
                                          page.isEmpty &&
                                          hasAnyLibraryItems);
                              // A lazily built page owns its subscriptions. In
                              // particular, playlist changes stay on Playlists.
                              Widget content() => Consumer(
                                builder: (context, pageRef, _) =>
                                    _buildFilterContent(
                                      context: context,
                                      pageRef: pageRef,
                                      colorScheme: colorScheme,
                                      filterMode: filterMode,
                                      historyViewMode: historyViewMode,
                                      hasQueueItems: hasQueueItems,
                                      notCompletedItemIds: notCompletedItemIds,
                                      listeningStatisticsEnabled:
                                          listeningStatisticsEnabled,
                                      page: page,
                                      counts: queueCounts,
                                      localLibraryEnabled: localLibraryEnabled,
                                      collectionState: collectionState,
                                      isPageLoading: loading,
                                    ),
                              );
                              // The page being left keeps its covers while
                              // the next one is read.
                              return !settled
                                  ? content()
                                  : _keep(filterMode, (
                                      page,
                                      colorScheme,
                                      historyViewMode,
                                      _sortMode,
                                      _libraryQualityLabelMode,
                                      _filterSource,
                                      listeningStatisticsEnabled,
                                      queueCounts.allTrackCount,
                                      queueCounts.albumCount,
                                      queueCounts.singleTrackCount,
                                      localLibraryEnabled,
                                      collectionState,
                                      DateUtils.dateOnly(DateTime.now()),
                                    ), content);
                            },
                          ),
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
          if (ahead == null && _playlistShelf(context))
            Builder(
              builder: (context) => Positioned(
                left: 24,
                right: 24,
                bottom: MediaQuery.paddingOf(context).bottom + 12,
                child: PlaylistShelf<UnifiedLibraryItem>(
                  carried: _carriedSongs,
                  onDrop: (item, playlist) =>
                      _dropOnShelf(item, playlist, selectionItems),
                  onNew: (item) => _dropOnNewPlaylist(item, selectionItems),
                ),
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

  /// The same actions sit in the desktop toolbar or beside the heading.
  List<Widget> _queueActions(
    BuildContext context,
    WidgetRef ref,
    _QueueSummary queue, {
    bool toolbar = false,
  }) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    Widget action(
      String key,
      String tooltip,
      VoidCallback onPressed,
      IconData desktopIcon,
      Widget icon,
      Color color,
    ) => toolbar
        ? IconButton(
            key: ValueKey('downloads-$key'),
            tooltip: tooltip,
            icon: Icon(desktopIcon),
            onPressed: onPressed,
          )
        : AppIconButton(
            tooltip: tooltip,
            icon: icon,
            color: color,
            onPressed: onPressed,
            visualDensity: VisualDensity.compact,
          );
    return [
      if (queue.retry)
        action(
          'retry-all',
          l10n.queueRetryAllFailed(queue.failed),
          () => ref.read(downloadQueueProvider.notifier).retryAllFailed(),
          CupertinoIcons.arrow_clockwise,
          Icon(context.adaptiveIcon(Icons.replay_rounded), size: 20),
          colors.primary,
        ),
      if (queue.active || queue.paused)
        action(
          'pause',
          queue.paused ? l10n.actionResume : l10n.actionPause,
          () => ref.read(downloadQueueProvider.notifier).togglePause(),
          queue.paused ? CupertinoIcons.play_fill : CupertinoIcons.pause_fill,
          GlyphSwap(
            value: queue.paused,
            child: Icon(
              queue.paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
              size: 20,
            ),
          ),
          colors.onSurfaceVariant,
        ),
      action(
        'clear-all',
        l10n.queueClearAll,
        () => _showClearAllDialog(context, ref, colors),
        CupertinoIcons.trash,
        Icon(context.adaptiveIcon(Icons.clear_all_rounded), size: 20),
        colors.error,
      ),
    ];
  }

  Widget _buildQueueHeaderSliver(
    BuildContext context,
    ColorScheme colorScheme,
  ) {
    return Consumer(
      builder: (context, ref, child) {
        final queue = _watchQueueSummary(ref);
        final queueCount = ref.watch(
          downloadQueueLookupProvider.select(
            (lookup) => lookup.notCompletedItemIds.length,
          ),
        );
        // Says what the unfinished items are doing, not always Downloading.
        final title = !queue.active
            ? queue.failed == queueCount
                  ? context.l10n.queueFailedCount(queueCount)
                  : context.l10n.queueStoppedCount(queueCount)
            : queue.paused
            ? context.l10n.queuePausedCount(queueCount)
            : context.l10n.queueDownloadingCount(queueCount);
        return SliverToBoxAdapter(
          child: DownloadStateSwitcher.header(
            state: queueCount == 0 ? 'dl_header_empty' : 'dl_header',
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
                        ..._queueActions(context, ref, queue),
                      ],
                    ),
                  ),
          ),
        );
      },
    );
  }
}
