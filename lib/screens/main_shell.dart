import 'dart:async';
import 'dart:io';
import 'package:mornye/controllers/clickable_metadata.dart' show pushPage;
import 'package:mornye/controllers/open_audio_controller.dart';
import 'package:mornye/services/audio_file_open_service.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart' show ValueListenable, listEquals;
import 'package:flutter/gestures.dart' show GestureBinding;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/saf_migration_prompt_store.dart';
import 'package:mornye/providers/app_backup_provider.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/providers/extension_auto_update_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/lock_screen_lyrics_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/network_upload_provider.dart';
import 'package:mornye/providers/outside_wiring.dart';
import 'package:mornye/providers/media_kinds_wiring.dart' show podcastFeedLink;
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/screens/podcasts/podcast_show_screen.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/version_watch_provider.dart';
import 'package:mornye/providers/playback_notification_provider.dart';
import 'package:mornye/providers/repo_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/providers/track_provider.dart';
import 'package:mornye/providers/user_profile_provider.dart';
import 'package:mornye/providers/preview_player_provider.dart';
import 'package:mornye/routes/player_morph.dart' show playerMorphsParts;
import 'package:mornye/screens/home_tab.dart';
import 'package:mornye/screens/library_directory_screen.dart';
import 'package:mornye/screens/library_tracks_folder_screen.dart';
import 'package:mornye/screens/listening_statistics_screen.dart';
import 'package:mornye/screens/mornye_library_screen.dart';
import 'package:mornye/screens/player_look/player_looks_page.dart';
import 'package:mornye/screens/repo_tab.dart';
import 'package:mornye/screens/queue_tab.dart';
import 'package:mornye/screens/tv/tv_library_page.dart';
import 'package:mornye/screens/tv/tv_player_page.dart';
import 'package:mornye/screens/tv/tv_radio_page.dart';
import 'package:mornye/screens/tv/tv_search_page.dart';
import 'package:mornye/screens/settings/donate_page.dart';
import 'package:mornye/screens/settings/places/place_parts.dart'
    show settingsPartPage;
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/screens/settings/places/settings_place_route.dart';
import 'package:mornye/screens/settings/profile_settings_page.dart';
import 'package:mornye/screens/settings/settings_tab.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/player_look_file.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/services/share_intent_service.dart';
import 'package:mornye/services/music_playback_deck.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/services/desktop_icon_progress.dart';
import 'package:mornye/services/desktop_sleep.dart';
import 'package:mornye/services/discord_presence_service.dart';
import 'package:mornye/services/app_actions.dart';
import 'package:mornye/services/notification_service.dart';
import 'package:mornye/services/app_remote_config_service.dart';
import 'package:mornye/services/update_checker.dart';
import 'package:mornye/services/version_memory.dart';
import 'package:mornye/widgets/app_announcement_dialog.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/download_queue_feedback.dart';
import 'package:mornye/widgets/folder_sheet.dart';
import 'package:mornye/widgets/picture_sheet/picture_sheet.dart'
    show showPictureSheet;
import 'package:mornye/widgets/open_audio_button.dart';
import 'package:mornye/widgets/opening/opening_places.dart';
import 'package:mornye/widgets/update_dialog.dart';
import 'package:mornye/widgets/nav_destination_icons.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/mini_player.dart';
import 'package:mornye/widgets/page_ground.dart';
import 'package:mornye/widgets/player_look/look_dock.dart';
import 'package:mornye/widgets/player_underlay.dart';
import 'package:mornye/widgets/row_player.dart';
import 'package:mornye/widgets/tablet_navigation_bar.dart';
import 'package:mornye/widgets/tv/tv_room.dart';
import 'package:mornye/widgets/tv/tv_room_shell.dart';
import 'package:mornye/widgets/tv_shell.dart';
import 'package:mornye/widgets/lazy_tab_view.dart';
import 'package:mornye/models/home_pin.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/screens/radio_tab.dart';
import 'package:mornye/widgets/link/link_actions.dart';
import 'package:mornye/widgets/expressive_navigation_bar.dart';
import 'package:mornye/widgets/floating_chrome_row.dart';
import 'package:mornye/widgets/holiday_snow.dart';
import 'package:mornye/widgets/mornye_bottom_bar.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/mornye_page_sheet.dart';
import 'package:mornye/widgets/mornye_selection_bar.dart'
    show MornyePickPillSeat;
import 'package:mornye/widgets/mornye_tablet_player.dart';
import 'package:mornye/widgets/mornye_tablet_scope.dart';
import 'package:mornye/widgets/mornye_tablet_shell.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/material_expressive.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/widgets/selection_bottom_bar.dart';
import 'package:mornye/widgets/search_moved_hint.dart';
import 'package:mornye/widgets/desktop/desktop_inspector.dart';
import 'package:mornye/widgets/desktop/desktop_link_transfer_actions.dart';
import 'package:mornye/widgets/desktop/desktop_navigation.dart';
import 'package:mornye/widgets/desktop/desktop_player_bar.dart'
    show
        DesktopPlayerBar,
        desktopMiniPlayerOpen,
        desktopPlayerTucked,
        setDesktopMiniPlayer;
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/saf_download_tree.dart';
import 'package:mornye/utils/tab_return.dart';
import 'package:mornye/utils/user_facing_error.dart' show isRateLimitMessage;

part 'main_shell_startup_prompts.dart';

final _log = AppLogger('MainShell');

/// The badge counts on Library (queued downloads) and Store (extension
/// updates). Only the icon or sidebar row watches each count, so a download
/// finishing leaves the rest of the navigation and its player alone.
int _watchQueuedCount(WidgetRef ref) =>
    ref.watch(downloadQueueProvider.select((s) => s.queuedCount));

int _watchRepoUpdatesCount(WidgetRef ref) =>
    ref.watch(repoProvider.select((s) => s.updatesAvailableCount));

class MainShell extends ConsumerStatefulWidget {
  const MainShell({super.key});

  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  // A tab switch changes the selected controls and the visible pages. Keep
  // the scaffold, navigation destinations and tab navigators between taps.
  late final ValueNotifier<int> _selection;
  int get _currentIndex => _selection.value;

  Widget _withSelection(Widget Function(int index) build) =>
      ValueListenableBuilder<int>(
        valueListenable: _selection,
        builder: (_, index, _) => build(index),
      );

  final _mornyeChrome = MornyeChromeController();
  // Preserves the tab view element (and its kept-alive tabs) when the body
  // structure swaps between rail and bottom-bar layouts on rotation.
  final GlobalKey _pageViewKey = GlobalKey();
  // Lets a message measure how far a selection bar rises above this bar.
  final GlobalKey _bottomBarKey = GlobalKey();
  late PageController _pageController;
  final _prepareLibrary = ValueNotifier(false);
  final _libraryAhead = ValueNotifier(0);
  late final Widget _libraryRoot = isAndroidTv
      ? _TvTabRoot(
          television: const TvLibraryPage(),
          child: _LibraryTabRoot(ahead: _libraryAhead),
        )
      : _LibraryTabRoot(ahead: _libraryAhead);
  // The fingers on the screen, followed only until the Library is prepared.
  Set<int>? _fingers;
  late final AnimationController _tabJumpTransitionController;
  // Material fade through between destinations: [_fadeThroughToCurrentTab]
  // fades the page shown out on [_tabExitController], then
  // [_playTabFadeThrough] fades the new one in and sets the curves.
  // Transitions update their layers directly; no shell subtree rebuilds per
  // animation frame.
  late final AnimationController _tabExitController;
  bool _tabLeaving = false;
  static const _tabExitDuration = Duration(milliseconds: 90);
  late final CurvedAnimation _tabJumpOpacity = CurvedAnimation(
    parent: _tabJumpTransitionController,
    curve: Easing.standardDecelerate,
  );
  late final CurvedAnimation _tabJumpScaleCurve = CurvedAnimation(
    parent: _tabJumpTransitionController,
    curve: Easing.standardDecelerate,
  );
  // One opacity layer for both halves: the lower of the two.
  late final Animation<double> _tabOpacity = AnimationMin<double>(
    _tabJumpOpacity,
    _tabExitController,
  );
  late final Animation<double> _tabJumpScale = Tween<double>(
    begin: MaterialTabTransition.enterScale,
    end: 1,
  ).animate(_tabJumpScaleCurve);
  bool _hasCheckedUpdate = false;
  bool _hasCheckedAppAnnouncement = false;
  bool _initialSafRepairComplete = false;
  bool _safRepairDialogVisible = false;
  bool _usbVolumeWarningShown = false;
  StreamSubscription<String>? _shareSubscription;
  StreamSubscription<String>? _shareTextSubscription;
  StreamSubscription<List<OpenAudioFile>>? _audioOpenSubscription;
  DateTime? _lastBackPress;
  late final PageBackSwipe _backSwipe = PageBackSwipe(_backNavigators);
  final GlobalKey<NavigatorState> _homeTabNavigatorKey =
      ShellNavigationService.homeTabNavigatorKey;
  final GlobalKey<NavigatorState> _libraryTabNavigatorKey =
      ShellNavigationService.libraryTabNavigatorKey;
  final GlobalKey<NavigatorState> _repoTabNavigatorKey =
      ShellNavigationService.repoTabNavigatorKey;
  final GlobalKey<NavigatorState> _searchTabNavigatorKey =
      ShellNavigationService.searchTabNavigatorKey;

  /// Settings' own pages where it is a destination; its detail pane
  /// registers the back navigator with [ShellNavigationService].
  final GlobalKey<NavigatorState> _settingsTabNavigatorKey =
      GlobalKey<NavigatorState>();

  /// The Material television's rail, which Back leads to.
  final _tvShell = GlobalKey<TvRoomShellState>();

  late final _PreviewStopNavigatorObserver _homePreviewStopObserver;
  late final _PreviewStopNavigatorObserver _libraryPreviewStopObserver;
  late final _PreviewStopNavigatorObserver _repoPreviewStopObserver;
  late final _PreviewStopNavigatorObserver _searchPreviewStopObserver;

  /// Whether Library shows its root page, so the Mornye sidebar returns to
  /// the Library root's link, and the Material rail and a tablet's bar to
  /// Library.
  late final _libraryDepthObserver = _PageDepthObserver(
    onRoot: () => desktopSidebarLink.value = null,
  );
  late final Listenable _chromeSurfaceListenable = Listenable.merge([
    ShellNavigationService.chromeBrightness,
    ShellNavigationService.chromeSurface,
  ]);

  /// The style the current tab index was chosen under.
  bool? _indexStyleMornye;

  /// A style change keeps the tab. Material builds its pager anew, and a
  /// pager opens on the page its controller started with: give it one that
  /// starts on the current tab.
  void _keepTabAcrossStyles() {
    final mornye = context.isMornye;
    final previous = _indexStyleMornye;
    _indexStyleMornye = mornye;
    if (previous == null || previous == mornye) return;
    _followTabOrder(_tabs);
    if (mornye) return;
    final stale = _pageController;
    _pageController = PageController(initialPage: _currentIndex);
    WidgetsBinding.instance.addPostFrameCallback((_) => stale.dispose());
  }

  /// The destination order the shell last built.
  List<ShellTab>? _shownOrder;

  /// The tab an order change found no destination for, until another tab is
  /// opened: trying the other style and coming back returns to it.
  ShellTab? _tabLeftBehind;

  /// A destination shown or hidden (the Store, Radio, Settings on a Material
  /// phone) keeps the tab open, or Home while its tab is gone.
  void _followTabOrder(List<ShellTab> order) {
    final previous = _shownOrder;
    _shownOrder = order;
    if (previous == null || listEquals(previous, order)) return;
    final tab = _currentIndex < previous.length
        ? previous[_currentIndex]
        : ShellTab.home;
    var index = order.indexOf(tab);
    final leftBehind = _tabLeftBehind;
    _tabLeftBehind = null;
    if (index < 0) {
      _tabLeftBehind = tab;
      index = 0;
    } else if (leftBehind != null && index == 0) {
      index = order.indexOf(leftBehind);
      if (index < 0) {
        _tabLeftBehind = leftBehind;
        index = 0;
      }
    }
    if (index == _currentIndex) return;
    _selection.value = index;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _pageController.hasClients) {
        _pageController.jumpToPage(_currentIndex);
      }
    });
  }

  /// Whether Settings is a destination here; else the profile button opens
  /// it as a page. Reads the style noted in [didChangeDependencies], since
  /// tab requests also arrive outside a build.
  bool get _settingsTab => shellSettingsIsTab(
    mornye: _indexStyleMornye ?? false,
    showRadio: ref.read(settingsProvider).showsRadioTab,
  );

  /// The destinations of the bar, rail or sidebar, in order.
  List<ShellTab> _tabOrder(AppSettings settings) => shellTabOrder(
    showRadio: settings.showsRadioTab,
    showStore: settings.showExtensionStore,
    settingsTab: _settingsTab,
  );

  List<ShellTab> get _tabs => _tabOrder(ref.read(settingsProvider));

  ShellTab _tabAt(int index) {
    final tabs = _tabs;
    return index < tabs.length ? tabs[index] : ShellTab.settings;
  }

  int? _indexOf(ShellTab tab) {
    final index = _tabs.indexOf(tab);
    return index < 0 ? null : index;
  }

  /// What the services below were last configured with. Theme and media
  /// query changes also reach [didChangeDependencies]; the services only
  /// need a new language.
  AppLocalizations? _servicesL10n;
  String? _servicesLanguageTag;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _keepTabAcrossStyles();
    if (MediaQuery.disableAnimationsOf(context) &&
        (_tabExitController.isAnimating ||
            _tabJumpTransitionController.isAnimating)) {
      // A page jump can notify the tab's navigator. Finish after layout.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !MediaQuery.disableAnimationsOf(context)) return;
        if (_tabLeaving) {
          _showCurrentTabPage();
        } else {
          _tabExitController.value = 1;
          _tabJumpTransitionController.value = 1;
        }
      });
    }
    final l10n = context.l10n;
    final languageTag = Localizations.localeOf(context).toLanguageTag();
    if (identical(l10n, _servicesL10n) && languageTag == _servicesLanguageTag) {
      return;
    }
    _servicesL10n = l10n;
    _servicesLanguageTag = languageTag;
    NotificationService().updateStrings(l10n);
    ref.read(versionWatchProvider).refresh();
    unawaited(AppActionService.instance.setTitles(l10n));
    final playback = ref.read(musicPlayerRuntimeProvider);
    playback.updateStrings(
      unknownTitle: l10n.unknownTitle,
      unknownArtist: l10n.unknownArtist,
    );
    final settings = ref.read(settingsProvider);
    playback.configure(settings);
    unawaited(
      DiscordPresenceService.instance.setEnabled(
        settings.discordRichPresenceEnabled,
      ),
    );
    listeningRecorder.setEnabled(settings.listeningStatisticsEnabled);
    // Deezer & co. localize artist/genre names by IP unless told the app's
    // language (issue #480).
    unawaited(PlatformBridge.setMetadataLanguage(languageTag));
  }

  ProviderSubscription<void>? _iconProgress;
  ProviderSubscription<void>? _sleepPause;
  late final List<ProviderSubscription<Object?>> _outside;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addObserver(_backSwipe);
    // From the container: a widget's own listeners pause under a page.
    final container = ProviderScope.containerOf(context, listen: false);
    if (isDesktopPlatform) {
      _iconProgress = container.listen(desktopIconProgressProvider, (_, _) {});
      _sleepPause = container.listen(desktopSleepPauseProvider, (_, _) {});
    }
    final look = container.listen(
      outsideWiringProvider,
      (_, now) => NotificationService().updateLook(now.look, dress: now.dress),
      fireImmediately: true,
    );
    final versions = container.listen(
      settingsProvider.select(
        (settings) => (
          settings.outsideLook.versions,
          settings.checkForUpdates,
          settings.updateChannel,
        ),
      ),
      (_, _) => container.read(versionWatchProvider).refresh(),
    );
    _outside = [look, versions];
    usbAudioStatus.addListener(_onUsbAudioStatusChanged);
    void onNavigate() {
      ref.read(previewPlayerProvider.notifier).stop();
      // A computer's player comes back whole on another page.
      desktopPlayerTucked.value = false;
    }

    _homePreviewStopObserver = _PreviewStopNavigatorObserver(onNavigate);
    _libraryPreviewStopObserver = _PreviewStopNavigatorObserver(onNavigate);
    _repoPreviewStopObserver = _PreviewStopNavigatorObserver(onNavigate);
    _searchPreviewStopObserver = _PreviewStopNavigatorObserver(onNavigate);
    final settings = ref.read(settingsProvider);
    final tabs = _tabOrder(settings);
    final startupTab = switch (settings.effectiveStartupTab) {
      StartupTab.home => ShellTab.home,
      StartupTab.search => ShellTab.search,
      StartupTab.library => ShellTab.library,
      StartupTab.radio => ShellTab.radio,
    };
    _selection = ValueNotifier(tabs.indexOf(startupTab));
    _pageController = PageController(initialPage: _currentIndex);
    _tabJumpTransitionController = AnimationController(
      // Building a destination for the first time can take several frames.
      // Keep its entrance in step with a page pushed on the navigator.
      vsync: SteadyStartTicks(this, smoothGaps: true),
      duration: const Duration(milliseconds: 180),
      value: 1,
    );
    _tabExitController = AnimationController(
      vsync: this,
      duration: _tabExitDuration,
      value: 1,
    )..addListener(_onTabExit);
    ShellNavigationService.registerTabSelectionHandler(
      owner: this,
      initialTab: startupTab,
      handler: _onShellTabRequested,
      libraryLinkHandler: _requestDesktopLibraryLink,
    );
    ShellNavigationService.syncState(
      currentTabIndex: _currentIndex,
      tabs: tabs,
    );
    if (startupTab == ShellTab.home &&
        !isDesktopPlatform &&
        !isAndroidTv &&
        ref.read(materialMotionTierProvider) != MaterialMotionTier.low) {
      _fingers = {};
      GestureBinding.instance.pointerRouter.addGlobalRoute(_trackFinger);
      WidgetsBinding.instance.addPostFrameCallback(_prepareLibraryWhenIdle);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // Null when the startup check gave no answer: it is then asked again.
      final safLost = await ref.read(initialSafValidationProvider);
      if (!mounted) return;
      await _repairSafAccessIfNeeded(
        knownLost: safLost ?? false,
        alreadyChecked: safLost != null,
      );
      _initialSafRepairComplete = true;
      if (!mounted) return;
      unawaited(_pointAtMovedSearch());
      unawaited(_restorePlayback());
      // Off the startup path: waits for extensions, then fills the Store
      // badge and installs updates without the Store tab being opened.
      unawaited(
        ref.read(extensionAutoUpdateProvider.notifier).checkAfterStartup(),
      );
      if (ref.read(settingsProvider).usesBuiltInPlayer) {
        unawaited(() async {
          // Feeds wait behind the extensions, and refresh without them too.
          try {
            await ref.read(extensionProvider.notifier).ensureInitialized();
          } catch (_) {}
          if (!mounted) return;
          await ref.read(podcastRefresherProvider).checkAfterStartup();
        }());
      }
      unawaited(_autoBackupAfterStartup());
      // Library menus are built synchronously and offer an upload only once
      // the writable connections are known.
      ref.read(networkUploadConnectionsProvider);
      _setupShareListener();
      await _checkSafMigration();
      if (!mounted) return;
      final updateDialogShown = await _checkForUpdates();
      if (!updateDialogShown) {
        await _checkAppAnnouncement();
      }
    });
  }

  // A drag has no ticker of its own until the finger lets go.
  void _trackFinger(PointerEvent event) {
    if (event is PointerDownEvent) {
      _fingers?.add(event.pointer);
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _fingers?.remove(event.pointer);
      // One frame to look again: a finger that only rested leaves none.
      WidgetsBinding.instance.scheduleFrame();
    }
  }

  void _stopTrackingFingers() {
    if (_fingers == null) return;
    _fingers = null;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_trackFinger);
  }

  // Lay out just the adjacent navigator on an idle frame, then the header of
  // the Library a [part] at a time, each on another idle frame. The Library's
  // database and folder reads still wait for the user to open it.
  void _prepareLibraryWhenIdle(Duration start, [int part = 0]) {
    if (!mounted) return;
    final binding = WidgetsBinding.instance;
    if (context.isMornye ||
        _currentIndex != 0 ||
        _tabLeaving ||
        !_pageController.hasClients ||
        part == 0 && _libraryTabNavigatorKey.currentState != null) {
      return _stopTrackingFingers();
    }
    final moving =
        (_fingers?.isNotEmpty ?? false) ||
        binding.transientCallbackCount > Snowfall.frameCallbacksOf(context);
    // The header shows how much the start has read by itself.
    final waiting = moving || part > 0 && QueueTab.aheadOf(ref) == null;
    // The opening moves for up to 5 seconds and Home comes to rest after it.
    // Don't keep checking a continuously animating Home or request frames.
    if (waiting &&
        binding.currentFrameTimeStamp - start < const Duration(seconds: 8)) {
      binding.addPostFrameCallback((_) => _prepareLibraryWhenIdle(start, part));
      return;
    }
    if (waiting || _pageController.page != 0) return _stopTrackingFingers();
    _libraryAhead.value = part;
    _prepareLibrary.value = true;
    // KeepAlive retains the navigator. Restore the normal cache immediately
    // so no other destination builds before its first visit.
    binding.addPostFrameCallback((_) {
      if (!mounted) return;
      _prepareLibrary.value = false;
      if (part == QueueTab.aheadParts) return _stopTrackingFingers();
      binding.addPostFrameCallback(
        (_) => _prepareLibraryWhenIdle(start, part + 1),
      );
    });
  }

  /// Shows the pointer to the Search tab over Home when it is owed. The
  /// migration that notes it runs with the settings load.
  Future<void> _pointAtMovedSearch() async {
    try {
      await ref.read(settingsProvider.notifier).ensureLoaded();
      if (mounted && _currentIndex == 0) await SearchMovedHint.showIfOwed();
    } on Object catch (error) {
      _log.w('Could not show the Search hint: $error');
    }
  }

  /// Restores the last session, then its song's cover from the file once
  /// extensions are ready; the desktop backend reads files only then.
  Future<void> _restorePlayback() async {
    final runtime = ref.read(musicPlayerRuntimeProvider);
    try {
      await runtime.restoreSession();
      await ref.read(extensionProvider.notifier).ensureInitialized();
      if (!mounted) return;
      await runtime.recoverRestoredArtwork();
    } on Object catch (error) {
      _log.w('Could not restore the playing song\'s cover: $error');
    }
  }

  /// Saves a due automatic backup once the settings are loaded, off the
  /// startup path.
  Future<void> _autoBackupAfterStartup() async {
    try {
      await ref.read(settingsProvider.notifier).ensureLoaded();
    } catch (_) {}
    if (!mounted) return;
    await ref.read(autoBackupRunnerProvider).check();
  }

  void _onUsbAudioStatusChanged() {
    if (usbAudioStatus.value.reason == 'active') {
      _usbVolumeWarningShown = false;
    }
    if (usbAudioStatus.value.reason != 'volume_unavailable' ||
        _usbVolumeWarningShown) {
      return;
    }
    _usbVolumeWarningShown = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || usbAudioStatus.value.reason != 'volume_unavailable') {
        return;
      }
      showAppSnackBar(
        context,
        content: Text(context.l10n.usbVolumeUnavailable),
        duration: const Duration(seconds: 8),
      );
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _initialSafRepairComplete) {
      unawaited(_repairSafAccessIfNeeded());
      unawaited(ref.read(extensionAutoUpdateProvider.notifier).checkOnResume());
      if (ref.read(settingsProvider).usesBuiltInPlayer) {
        unawaited(ref.read(podcastRefresherProvider).checkOnResume());
      }
      unawaited(ref.read(autoBackupRunnerProvider).check());
    } else if (state == AppLifecycleState.paused) {
      unawaited(
        ref.read(musicPlayerRuntimeProvider).handler?.persistCurrentSession(),
      );
    }
  }

  void _setupShareListener() {
    final audio = AudioFileOpenService.instance;
    _audioOpenSubscription = audio.requests.listen(_openAudioFiles);
    for (final files in audio.takePending()) {
      unawaited(_openAudioFiles(files));
    }
    final pendingUrl = ShareIntentService().consumePendingUrl();
    if (pendingUrl != null) {
      _handleSharedUrl(pendingUrl);
    }

    _shareSubscription = ShareIntentService().sharedUrlStream.listen(
      (url) {
        _handleSharedUrl(url);
      },
      onError: (Object error) {
        _log.e('Share stream error: $error');
      },
      cancelOnError: false,
    );

    final pendingText = ShareIntentService().consumePendingText();
    if (pendingText != null) _searchSharedText(pendingText);
    _shareTextSubscription = ShareIntentService().sharedTextStream.listen(
      _searchSharedText,
    );
  }

  /// Text shared without a link is most likely a title, so search for it.
  void _searchSharedText(String text) {
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    ShellNavigationService.requestSearch(query: text, atLaunch: true);
  }

  Future<void> _openAudioFiles(List<OpenAudioFile> files) async {
    final songs = <OpenAudioFile>[];
    for (final file in files) {
      if (PlayerLookFile.isNamed(file.displayName) ||
          !file.isAudio && await PlayerLookFile.isOne(file.source)) {
        if (!mounted) return;
        await openPlayerLookFile(context, ref, file.source);
      } else {
        songs.add(file);
      }
    }
    if (songs.isEmpty) return;
    if (!mounted) return;
    try {
      await ref.read(openAudioControllerProvider.notifier).open(songs);
    } catch (error) {
      if (mounted) showOpenAudioError(context, error);
    }
  }

  Future<void> _handleSharedUrl(String url) async {
    if (!mounted) return;

    // A podcast feed opens its show before any extension reads the link:
    // in Radio, or on the open tab while Radio is off.
    final feedUrl = ref.read(settingsProvider).usesBuiltInPlayer
        ? podcastFeedLink(url)
        : null;
    if (feedUrl != null) {
      Navigator.of(context).popUntil((route) => route.isFirst);
      radioTabPage.value = RadioTabPage.podcasts;
      _onShellTabRequested(ShellTab.radio);
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final radio = ShellNavigationService.radioTabNavigatorKey.currentState;
      radio?.popUntil((route) => route.isFirst);
      final navigator =
          radio ??
          ShellNavigationService.activeTabNavigator() ??
          Navigator.of(context);
      unawaited(
        navigator.push(
          SteadyPageRoute<void>(
            builder: (_) => PodcastShowScreen(feedUrl: feedUrl),
          ),
        ),
      );
      return;
    }

    Navigator.of(context).popUntil((route) => route.isFirst);
    _onShellTabRequested(ShellTab.search);
    _searchTabNavigatorKey.currentState?.popUntil((route) => route.isFirst);
    // Mount the lazy Search page before the metadata listener handles the link.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    ref.read(settingsProvider.notifier).setHasSearchedBefore();
    if (mounted) {
      final linkClient = ref.read(linkPhoneClientProvider);
      showAppSnackBar(
        context,
        content: Text(context.l10n.loadingSharedLink),
        // A paired desktop can take the link instead.
        action: linkClient == null || !linkTakesSharedUrls(linkClient)
            ? null
            : SnackBarAction(
                label: context.l10n.linkSendToDesktop(
                  linkDesktopName(linkClient),
                ),
                onPressed: () => showLinkSharedUrlSheet(context, ref, url),
              ),
      );
    }
    await ref.read(trackProvider.notifier).fetchFromUrl(url);
    final trackState = ref.read(trackProvider);
    if (trackState.error != null && mounted) {
      final l10n = context.l10n;
      final errorMsg = trackState.error!;
      final isRateLimit = isRateLimitMessage(errorMsg);
      final displayMessage = errorMsg == 'url_not_recognized'
          ? l10n.errorUrlNotRecognizedMessage
          : isRateLimit
          ? l10n.errorRateLimitedMessage
          : l10n.errorUrlFetchFailed;
      showAppSnackBar(
        context,
        content: Text(displayMessage),
        // Retrying an unrecognized URL is deterministic; skip the action.
        action: errorMsg == 'url_not_recognized'
            ? null
            : SnackBarAction(
                label: l10n.dialogRetry,
                onPressed: () => _handleSharedUrl(url),
              ),
      );
    }
  }

  @override
  void dispose() {
    _iconProgress?.close();
    _sleepPause?.close();
    for (final subscription in _outside) {
      subscription.close();
    }
    WidgetsBinding.instance.removeObserver(this);
    WidgetsBinding.instance.removeObserver(_backSwipe);
    usbAudioStatus.removeListener(_onUsbAudioStatusChanged);
    ShellNavigationService.unregisterTabSelectionHandler(this);
    _shareSubscription?.cancel();
    _shareTextSubscription?.cancel();
    _audioOpenSubscription?.cancel();
    _pageController.dispose();
    _stopTrackingFingers();
    _prepareLibrary.dispose();
    _libraryAhead.dispose();
    _selection.dispose();
    _settingsSlide.dispose();
    _tabJumpOpacity.dispose();
    _tabJumpScaleCurve.dispose();
    _tabJumpTransitionController.dispose();
    _tabExitController.dispose();
    _mornyeChrome.dispose();
    _libraryDepthObserver.dispose();
    super.dispose();
  }

  void _resetHomeToMain() {
    ref.read(previewPlayerProvider.notifier).stop();
    _homeTabNavigatorKey.currentState?.popUntil((route) => route.isFirst);
    FocusManager.instance.primaryFocus?.unfocus();
  }

  /// Tapping Search again returns to its opening page: the field is emptied
  /// and the feed shows instead of results or recent searches.
  void _resetSearchToMain() {
    ref.read(previewPlayerProvider.notifier).stop();
    _searchTabNavigatorKey.currentState?.popUntil((route) => route.isFirst);
    // Unfocus BEFORE clear so _onTrackStateChanged can properly
    // clear _urlController (it checks !_searchFocusNode.hasFocus)
    FocusManager.instance.primaryFocus?.unfocus();
    ref.read(trackProvider.notifier).clear();
  }

  /// The Mornye bar's search button opens Search on its feed; pressed there,
  /// or with no feed to open on, it goes to the field.
  void _openSearchFromBar() {
    final index = _indexOf(ShellTab.search)!;
    if (_currentIndex == index || ref.read(homeFeedExtensionProvider) == null) {
      ShellNavigationService.requestSearch();
    } else {
      _onNavTap(index);
    }
  }

  void _onShellTabRequested(ShellTab tab, {bool tapped = false}) {
    // Picking a destination returns from Now Playing to the content pane.
    if (isDesktopPlatform) {
      desktopNowPlayingOpen.value = false;
      if (tab == ShellTab.search && desktopMiniPlayerOpen.value) {
        unawaited(setDesktopMiniPlayer(open: false));
      }
    }
    if (tab == ShellTab.settings && !_settingsTab) {
      unawaited(_openProfileSettings());
      return;
    }
    final index = _indexOf(tab);
    if (index == null) return;
    _onNavTap(index, resetHome: tab != ShellTab.search, tapped: tapped);
  }

  bool _settingsPageOpen = false;
  final _settingsSlide = ValueNotifier<Animation<double>?>(null);

  /// Settings on a phone or tablet: Mornye's page sheet, or a Material page.
  Future<void> _openProfileSettings() async {
    if (_settingsPageOpen) return;
    _settingsPageOpen = true;
    FocusManager.instance.primaryFocus?.unfocus();
    ref.read(previewPlayerProvider.notifier).stop();
    try {
      if (context.isMornye) {
        await showSettingsSheet(
          context,
          onSlide: (slide) {
            if (mounted) _settingsSlide.value = slide;
          },
        );
      } else {
        await Navigator.of(context, rootNavigator: true).push(
          SteadyPageRoute<void>(
            builder: (_) => const Scaffold(body: SettingsTab(asPage: true)),
          ),
        );
      }
    } finally {
      _settingsPageOpen = false;
      if (mounted) _settingsSlide.value = null;
    }
  }

  /// Shows the destination at [index]. Picked again ([tapped]) it returns to
  /// its first page, then to the top of that page; a request from elsewhere
  /// for the open tab leaves it where it is.
  void _onNavTap(int index, {bool resetHome = true, bool tapped = true}) {
    _mornyeChrome.expand();
    if (tapped && index == _currentIndex && _tabAt(index) != ShellTab.search) {
      ref.read(previewPlayerProvider.notifier).stop();
      FocusManager.instance.primaryFocus?.unfocus();
      final navigator = _navigatorForTab(index);
      if (navigator != null && returnTab(navigator)) {
        HapticFeedback.selectionClick();
      }
      return;
    }
    if (index == 0 && resetHome && (context.isMornye || _currentIndex == 0)) {
      _resetHomeToMain();
    }
    if (index == 0 && _currentIndex == 0) {
      return;
    }
    // A request to search (a shortcut, a shared link) keeps what is typed.
    if (resetHome &&
        index == _currentIndex &&
        _tabAt(index) == ShellTab.search) {
      _resetSearchToMain();
      return;
    }
    // Settings again returns from an open category to the list.
    if (index == _currentIndex && _tabAt(index) == ShellTab.settings) {
      _settingsTabNavigatorKey.currentState?.popUntil((route) => route.isFirst);
      return;
    }

    if (_currentIndex != index) {
      HapticFeedback.selectionClick();
      // Stop any preview snippet when leaving the current tab. (_onPageChanged
      // cannot do this because _currentIndex is already updated below.)
      ref.read(previewPlayerProvider.notifier).stop();
      _tabLeftBehind = null;
      _selection.value = index;
      ShellNavigationService.syncState(
        currentTabIndex: _currentIndex,
        tabs: _tabs,
      );
      if (!isAndroidTv) FocusManager.instance.primaryFocus?.unfocus();
      if (context.isMornye || isAndroidTv) {
        // The glass pill owns the tab transition. Sliding/fading the whole
        // page at the same time continuously invalidates its live backdrop.
        _tabJumpTransitionController.value = 1;
      } else {
        // Top-level destinations have no spatial order, so Material fades
        // through to the page (M3 fade through) instead of sliding through
        // its neighbours.
        _fadeThroughToCurrentTab();
      }
    }
  }

  /// Material fade through to the page of [_currentIndex]: the page shown
  /// fades out, then the new one fades in ([_playTabFadeThrough]). A change
  /// made while a page is still fading in starts from the opacity it has,
  /// and another destination during the fade out changes where it ends.
  /// Returning to the page still on screen cancels the exit in place.
  void _fadeThroughToCurrentTab() {
    if (!materialExpressiveEnabled(context)) {
      _showCurrentTabPage();
      return;
    }
    if (_tabLeaving) {
      if (_pageController.hasClients && _pageController.page == _currentIndex) {
        _tabLeaving = false;
        final restore = AppMotion.effectsFast(
          context,
          const AppMotionSpec(_tabExitDuration, Easing.standardDecelerate),
        );
        _tabExitController.animateTo(
          1,
          duration: restore.duration,
          curve: restore.curve,
        );
        // The outgoing tab might itself have been partway through arriving.
        // Resume its zoom without jumping back to the entrance scale.
        if (!_tabJumpTransitionController.isCompleted) {
          _tabJumpTransitionController.forward();
        }
      }
      return;
    }
    final shown = _tabOpacity.value;
    _tabJumpTransitionController.stop();
    if (shown <= 0.01) {
      _showCurrentTabPage();
      return;
    }
    _tabLeaving = true;
    _tabExitController
      ..value = shown
      ..animateTo(
        0,
        duration: MotionPace.duration(_tabExitDuration) * shown,
        curve: Easing.standardAccelerate,
      );
  }

  void _onTabExit() {
    // The last tick can round to transparent a frame before animateTo
    // completes. Switch on that tick so a blank page never reaches paint.
    if (_tabLeaving && _tabExitController.value < 0.5 / 255) {
      _showCurrentTabPage();
    }
  }

  /// Jumps to the page of [_currentIndex] and fades it in. The fade starts a
  /// frame along, so the frame of the jump already shows the new page.
  void _showCurrentTabPage() {
    _tabLeaving = false;
    _jumpToPage(_currentIndex);
    _playTabFadeThrough(along: SteadyStartTicks.frameFor(context));
    _tabExitController.value = 1;
  }

  /// Fades the Material tab view in after a destination change: opacity on
  /// the effects spring, a scale up from 92 percent on the standard spatial
  /// spring, whose overshoot stays far below a pixel, so the page never
  /// spills over the rail. Reduced motion shows the page at once.
  void _playTabFadeThrough({Duration along = Duration.zero}) {
    if (!materialExpressiveEnabled(context)) {
      _tabJumpTransitionController.value = 1;
      return;
    }
    const fallback = AppMotionSpec(
      Duration(milliseconds: 180),
      Easing.standardDecelerate,
    );
    final opacity = AppMotion.effects(context, fallback);
    // Stop scheduling frames as soon as the fade is over on a phone that
    // does not also zoom the whole destination.
    final scale =
        MaterialMotionScope.of(
          context,
          MotionArea.pages,
        ).atLeast(MaterialMotionTier.mid)
        ? AppMotion.materialPage
        : opacity;
    final total = opacity.duration > scale.duration
        ? opacity.duration
        : scale.duration;
    final micros = total.inMicroseconds;
    _tabJumpOpacity.curve = Interval(
      0,
      opacity.duration.inMicroseconds / micros,
      curve: opacity.curve,
    );
    _tabJumpScaleCurve.curve = Interval(
      0,
      scale.duration.inMicroseconds / micros,
      curve: scale.curve,
    );
    _tabJumpTransitionController
      ..duration = total
      ..forward(from: (along.inMicroseconds / micros).clamp(0.0, 1.0));
  }

  bool _jumpingToPage = false;

  /// Shows [page] of the tab view. A page added since the last layout is
  /// past the old extent, where the jump reports the clamped page; the
  /// shell has picked the page already, so that report is ignored.
  void _jumpToPage(int page) {
    if (!_pageController.hasClients) return;
    _jumpingToPage = true;
    try {
      _pageController.jumpToPage(page);
    } finally {
      _jumpingToPage = false;
    }
  }

  void _onPageChanged(int index) {
    if (_jumpingToPage) return;
    _mornyeChrome.expand();
    if (_currentIndex != index) {
      ref.read(previewPlayerProvider.notifier).stop();
      _tabLeftBehind = null;
      _selection.value = index;
      ShellNavigationService.syncState(
        currentTabIndex: _currentIndex,
        tabs: _tabs,
      );
      FocusManager.instance.primaryFocus?.unfocus();
    }
  }

  /// Reads the keyboard inset without depending on it, so keyboard frames
  /// do not rebuild the shell.
  bool get _keyboardVisible {
    final media = context.getInheritedWidgetOfExactType<MediaQuery>()!;
    return media.data.viewInsets.bottom > 0;
  }

  /// Whether scrolling may collapse the Mornye tab bar in a window of [size].
  /// A tablet's stands at the top and stays.
  bool _canMinimizeChromeAt(Size size, TextScaler textScaler) =>
      !isDesktopPlatform &&
      context.isMornye &&
      shellPhoneLayout(size) &&
      !useNavigationRailForWidth(size.width) &&
      textScaler.scale(15) <= 20;

  /// [_canMinimizeChromeAt] for the window now, read without depending on
  /// its size, so the tab pages' scroll listeners do not rebuild the shell.
  bool get _canMinimizeChrome {
    final media = context.getInheritedWidgetOfExactType<MediaQuery>()!.data;
    return _canMinimizeChromeAt(media.size, media.textScaler);
  }

  /// The navigators a back press pops from, in [_handleBackPress]'s order.
  Iterable<NavigatorState?> _backNavigators() {
    if (!mounted) return const [];
    return [
      Navigator.of(context, rootNavigator: true),
      _navigatorForTab(_currentIndex),
    ];
  }

  /// Search empties its field only once that has lost the focus, which on its
  /// own happens after the results are gone.
  void _leaveSearchField() => FocusManager.instance
    ..primaryFocus?.unfocus()
    ..applyFocusChangesIfNeeded();

  /// The rail, then Home, then out of the app.
  Future<void> _leaveTvPage(TvRoomShellState shell) async {
    if (!shell.handleBack()) await PlatformBridge.exitApp();
  }

  Future<void> _handleBackPress() async {
    final rootNavigator = Navigator.of(context, rootNavigator: true);
    final handledByRootNavigator = await rootNavigator.maybePop();
    if (handledByRootNavigator) {
      _lastBackPress = null;
      return;
    }

    // On the open rail Back is about the rail, not the page behind it.
    if (_tvShell.currentState case final shell? when shell.railFocused) {
      return _leaveTvPage(shell);
    }

    final currentNavigator = _navigatorForTab(_currentIndex);
    final handledByCurrentNavigator =
        await currentNavigator?.maybePop() ?? false;
    if (handledByCurrentNavigator) {
      _lastBackPress = null;
      return;
    }

    if (!mounted) return;

    if (_tvShell.currentState case final shell?) {
      return _leaveTvPage(shell);
    }

    // A docked player closes once the pages have nothing left to go back to.
    if (!isDesktopPlatform && desktopInspectorPanel.value != null) {
      desktopInspectorPanel.value = null;
      _lastBackPress = null;
      return;
    }

    final trackState = ref.read(trackProvider);
    final isSearchTab = _tabAt(_currentIndex) == ShellTab.search;

    if (isSearchTab &&
        trackState.isShowingRecentAccess &&
        !trackState.isLoading &&
        (trackState.hasSearchText || trackState.hasContent)) {
      _leaveSearchField();
      ref.read(previewPlayerProvider.notifier).stop();
      ref.read(trackProvider.notifier).clear();
      _lastBackPress = null;
      return;
    }

    if (isSearchTab && trackState.isShowingRecentAccess) {
      ref.read(trackProvider.notifier).setShowingRecentAccess(false);
      FocusManager.instance.primaryFocus?.unfocus();
      _lastBackPress = null;
      return;
    }

    if (isSearchTab &&
        !trackState.isLoading &&
        (trackState.hasSearchText || trackState.hasContent)) {
      _leaveSearchField();
      ref.read(previewPlayerProvider.notifier).stop();
      ref.read(trackProvider.notifier).clear();
      _lastBackPress = null;
      return;
    }

    if (isSearchTab && _keyboardVisible) {
      FocusManager.instance.primaryFocus?.unfocus();
      _lastBackPress = null;
      return;
    }

    if (_currentIndex != 0) {
      _onNavTap(0);
      _lastBackPress = null;
      return;
    }

    if (isSearchTab && trackState.isLoading) {
      return;
    }

    // SystemNavigator.pop would come back here: MainActivity sends every
    // Back to Flutter until exitApp.
    if (isAndroidTv) {
      await PlatformBridge.exitApp();
      return;
    }

    final now = DateTime.now();
    if (_lastBackPress != null &&
        now.difference(_lastBackPress!) < const Duration(seconds: 2)) {
      unawaited(PlatformBridge.exitApp());
    } else {
      _lastBackPress = now;
      showAppSnackBar(
        context,
        content: Text(context.l10n.pressBackAgainToExit),
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
      );
    }
  }

  List<DesktopDestination> _desktopDestinations(List<ShellTab> tabs) {
    final l10n = context.l10n;
    final mornye = context.isMornye;
    return [
      for (final tab in tabs)
        switch (tab) {
          ShellTab.home => DesktopDestination(
            tab: tab,
            icon: mornye ? CupertinoIcons.house : Icons.home_outlined,
            selectedIcon: mornye ? CupertinoIcons.house_fill : Icons.home,
            label: l10n.navHome,
          ),
          ShellTab.library => DesktopDestination(
            tab: tab,
            icon: mornye
                ? CupertinoIcons.square_stack
                : Icons.library_music_outlined,
            selectedIcon: mornye
                ? CupertinoIcons.square_stack_fill
                : Icons.library_music,
            label: l10n.navLibrary,
            // Mornye shows the queue on its Downloads link instead.
            watchCount: mornye ? null : _watchQueuedCount,
          ),
          ShellTab.radio => DesktopDestination(
            tab: tab,
            icon: mornye
                ? CupertinoIcons.dot_radiowaves_left_right
                : Icons.radio_outlined,
            selectedIcon: mornye
                ? CupertinoIcons.dot_radiowaves_left_right
                : Icons.radio,
            label: l10n.navRadio,
          ),
          ShellTab.repository => DesktopDestination(
            tab: tab,
            icon: mornye
                ? CupertinoIcons.square_grid_2x2
                : Icons.extension_outlined,
            selectedIcon: mornye
                ? CupertinoIcons.square_grid_2x2_fill
                : Icons.extension,
            label: l10n.navStore,
            watchCount: _watchRepoUpdatesCount,
          ),
          ShellTab.search => DesktopDestination(
            tab: tab,
            icon: mornye ? CupertinoIcons.search : Icons.search,
            selectedIcon: mornye ? CupertinoIcons.search : Icons.search,
            label: l10n.mornyeSearch,
          ),
          ShellTab.settings => DesktopDestination(
            tab: tab,
            icon: mornye ? CupertinoIcons.gear_alt : Icons.settings_outlined,
            selectedIcon: mornye
                ? CupertinoIcons.gear_alt_fill
                : Icons.settings,
            label: l10n.navSettings,
          ),
        },
    ];
  }

  /// The pages under the Mornye desktop sidebar's Library heading.
  /// Recently Added is the Library root.
  List<DesktopSidebarLink> _desktopLibraryLinks() {
    final l10n = context.l10n;
    return [
      DesktopSidebarLink(
        id: 'recent',
        icon: CupertinoIcons.clock,
        label: l10n.libraryRecentlyAdded,
      ),
      DesktopSidebarLink(
        id: 'artists',
        icon: CupertinoIcons.music_mic,
        label: l10n.searchArtists,
      ),
      DesktopSidebarLink(
        id: 'albums',
        icon: CupertinoIcons.square_stack,
        label: l10n.searchAlbums,
      ),
      DesktopSidebarLink(
        id: 'songs',
        icon: CupertinoIcons.music_note,
        label: l10n.searchSongs,
      ),
      DesktopSidebarLink(
        id: 'genres',
        icon: CupertinoIcons.guitars,
        label: l10n.libraryGenres,
      ),
      DesktopSidebarLink(
        id: 'folders',
        icon: CupertinoIcons.folder,
        label: l10n.libraryFolders,
      ),
      DesktopSidebarLink(
        id: 'downloads',
        icon: CupertinoIcons.arrow_down_circle,
        label: l10n.libraryDownloads,
        watchCount: _watchQueuedCount,
      ),
    ];
  }

  /// The page a desktop sidebar or rail link opens in the Library tab, or
  /// null for the Library root.
  Widget? _desktopLibraryPage(String id) {
    if (DesktopSidebarLink.playlistOf(id) case final playlistId?) {
      return LibraryTracksFolderScreen(
        mode: LibraryTracksFolderMode.playlist,
        playlistId: playlistId,
      );
    }
    // Only the Library root links to sections from its own page.
    return switch (id) {
      'artists' => Scaffold(
        body: MornyeLibraryScreen(
          page: MornyeLibraryPage.artists,
          onOpenSection: (_) {},
        ),
      ),
      'albums' => Scaffold(
        body: MornyeLibraryScreen(
          page: MornyeLibraryPage.albums,
          onOpenSection: (_) {},
        ),
      ),
      'songs' => const Scaffold(body: QueueTab(librarySection: 'all')),
      'genres' => Scaffold(
        body: MornyeLibraryScreen(
          page: MornyeLibraryPage.genres,
          onOpenSection: (_) {},
        ),
      ),
      'folders' => const LibraryDirectoryScreen(),
      'downloads' => const Scaffold(
        body: QueueTab(librarySection: 'downloads'),
      ),
      DesktopSidebarLink.lovedId => const LibraryTracksFolderScreen(
        mode: LibraryTracksFolderMode.loved,
      ),
      DesktopSidebarLink.allPlaylistsId => const Scaffold(
        body: QueueTab(librarySection: 'playlists'),
      ),
      _ => null,
    };
  }

  static const _linkExit = AppMotionSpec(Duration.zero, Curves.linear);

  /// Shows a Library page or playlist picked in the Mornye desktop sidebar,
  /// or a playlist picked in the Material rail or a tablet's bar, in the
  /// Library tab, in place of the page it showed.
  void _openDesktopLibraryLink(String id) =>
      _showLibraryLink(id, _desktopLibraryPage(id));

  /// Shows a pin picked in a Mornye tablet's sidebar the same way.
  Future<void> _openTabletPin(HomePin pin) async {
    final page = await homePinPage(context, pin);
    if (!mounted || page == null) return;
    _showLibraryLink(DesktopSidebarLink.pinId(pin.key), page);
  }

  void _showLibraryLink(String id, Widget? page) {
    // A link replaces the Library page at once, as in a source list, so the
    // Library root never shows on the way from another tab. Material fades
    // the new page in like a destination change; Mornye cuts.
    void show(NavigatorState navigator) {
      navigator.popUntil((route) => route.isFirst);
      if (page != null) {
        unawaited(
          navigator.push(
            PageRouteBuilder<void>(
              transitionDuration: Duration.zero,
              reverseTransitionDuration: isDesktopPlatform
                  ? Duration.zero
                  : AppMotion.effects(context, _linkExit).duration,
              // A tablet's page keeps its back button and fades away under
              // it: upright its bar shows no playlists. A Mornye tablet does
              // without it while the sidebar stands beside the page.
              pageBuilder: (context, _, _) => SidebarRootPage(
                active:
                    isDesktopPlatform ||
                    MornyeTabletScope.besideSidebarOf(context),
                child: page,
              ),
              transitionsBuilder: (_, animation, _, child) => isDesktopPlatform
                  ? child
                  : FadeTransition(opacity: animation, child: child),
            ),
          ),
        );
      }
      desktopSidebarLink.value = page == null ? null : id;
      if (!context.isMornye) _playTabFadeThrough();
    }

    final navigator = _libraryTabNavigatorKey.currentState;
    if (navigator != null) show(navigator);
    _onShellTabRequested(ShellTab.library);
    if (navigator != null) return;
    // The Library navigator mounts with the tab on its first visit.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final navigator = _libraryTabNavigatorKey.currentState;
      if (mounted && navigator != null) show(navigator);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  /// Only the Mornye desktop sidebar has Library links; Material keeps a
  /// plain Library tab request.
  bool _requestDesktopLibraryLink(String id) {
    if (!mounted || !isDesktopPlatform || !context.isMornye) return false;
    _openDesktopLibraryLink(id);
    return true;
  }

  /// Opens the profile from the Mornye desktop sidebar's account row: in
  /// the Settings detail pane, or as a page when Settings shows only its
  /// list.
  void _openDesktopProfile() {
    final profile = ref.read(userProfileProvider).value;
    _onShellTabRequested(ShellTab.settings);
    if (profile == null) return;
    // Settings registers its detail pane once it has built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final navigator =
          ShellNavigationService.activeBackNavigator() ?? Navigator.of(context);
      unawaited(
        navigator.push(
          SteadyPageRoute<void>(
            builder: (_) => MornyeSettingsTheme(
              child: ProfileSettingsPage(profile: profile),
            ),
          ),
        ),
      );
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  NavigatorState? _navigatorForTab(int index) => switch (_tabAt(index)) {
    ShellTab.home => _homeTabNavigatorKey.currentState,
    ShellTab.library => _libraryTabNavigatorKey.currentState,
    ShellTab.radio => ShellNavigationService.radioTabNavigatorKey.currentState,
    ShellTab.repository => _repoTabNavigatorKey.currentState,
    ShellTab.search => _searchTabNavigatorKey.currentState,
    ShellTab.settings => _settingsTabNavigatorKey.currentState,
  };

  @override
  Widget build(BuildContext context) {
    ref.watch(
      playbackNotificationProvider((
        favorite: context.l10n.trackOptionAddToLoved,
        unfavorite: context.l10n.trackOptionRemoveFromLoved,
        shuffleOn: context.l10n.nowPlayingShuffleOn,
        shuffleOff: context.l10n.nowPlayingPlayInOrder,
      )),
    );
    ref.watch(lockScreenLyricsTranslationsProvider);
    ref.listen(settingsProvider, (_, settings) {
      ref.read(musicPlayerRuntimeProvider).configure(settings);
    });
    ref.listen(activeRemotePlaybackProvider, (_, remote) {
      unawaited(ref.read(musicPlayerRuntimeProvider).showRemote(remote));
    });
    ref.listen(soundsBesideRemoteProvider, (_, beside) {
      ref.read(musicPlayerRuntimeProvider).soundsBesideRemote = beside;
    });
    ref.listen(settingsProvider.select((s) => s.discordRichPresenceEnabled), (
      _,
      enabled,
    ) {
      unawaited(DiscordPresenceService.instance.setEnabled(enabled));
    });
    ref.listen(
      settingsProvider.select((s) => s.listeningStatisticsEnabled),
      (_, enabled) => listeningRecorder.setEnabled(enabled),
    );
    ref.listen(extensionAutoUpdateProvider, (_, notice) {
      if (notice == null) return;
      showAppSnackBar(
        context,
        content: Text(context.l10n.extensionsAutoUpdatedCount(notice.count)),
      );
    });
    final showStore = ref.watch(
      settingsProvider.select((s) => s.showExtensionStore),
    );
    final showRadio = ref.watch(
      settingsProvider.select((s) => s.showsRadioTab),
    );
    final heroAnimationsEnabled = ref.watch(
      settingsProvider.select((s) => s.heroAnimationsEnabled),
    );
    final settingsTab = shellSettingsIsTab(
      mornye: context.isMornye,
      showRadio: showRadio,
    );
    final order = shellTabOrder(
      showRadio: showRadio,
      showStore: showStore,
      settingsTab: settingsTab,
    );
    _followTabOrder(order);
    ShellNavigationService.syncState(
      currentTabIndex: _currentIndex,
      tabs: order,
    );

    final tabs = <Widget>[
      _TabNavigator(
        key: const ValueKey('tab-home'),
        navigatorKey: _homeTabNavigatorKey,
        observers: [_homePreviewStopObserver],
        heroAnimationsEnabled: heroAnimationsEnabled,
        child: const _HomeTabRoot(),
      ),
      ValueListenableBuilder<int>(
        key: const ValueKey('tab-library'),
        valueListenable: _selection,
        builder: (_, index, child) =>
            _TabShown(shown: index == 1, child: child!),
        child: _TabNavigator(
          navigatorKey: _libraryTabNavigatorKey,
          observers: [_libraryPreviewStopObserver, _libraryDepthObserver],
          heroAnimationsEnabled: heroAnimationsEnabled,
          child: _libraryRoot,
        ),
      ),
      if (showRadio)
        _TabNavigator(
          key: const ValueKey('tab-radio'),
          navigatorKey: ShellNavigationService.radioTabNavigatorKey,
          heroAnimationsEnabled: heroAnimationsEnabled,
          child: const _TvTabRoot(television: TvRadioPage(), child: RadioTab()),
        ),
      if (showStore)
        _TabNavigator(
          key: const ValueKey('tab-repo'),
          navigatorKey: _repoTabNavigatorKey,
          observers: [_repoPreviewStopObserver],
          heroAnimationsEnabled: heroAnimationsEnabled,
          child: const _TvTabRoot(
            television: TvPageFrame(child: RepoTab()),
            child: RepoTab(),
          ),
        ),
      _TabNavigator(
        key: const ValueKey('tab-search'),
        navigatorKey: _searchTabNavigatorKey,
        observers: [_searchPreviewStopObserver],
        heroAnimationsEnabled: heroAnimationsEnabled,
        child: const _TvTabRoot(
          television: TvSearchPage(),
          child: HomeTab(mode: HomeTabMode.search),
        ),
      ),
      // Without its tab Settings opens as a page. The Mornye style on a TV
      // keeps its categories over the whole screen.
      if (settingsTab && isAndroidTv && context.isMornye)
        const SettingsTab(key: ValueKey('tab-settings'))
      else if (settingsTab)
        _TabNavigator(
          key: const ValueKey('tab-settings'),
          navigatorKey: _settingsTabNavigatorKey,
          heroAnimationsEnabled: heroAnimationsEnabled,
          child: const SettingsTab(),
        ),
    ];

    final maxIndex = tabs.length - 1;
    if (_currentIndex > maxIndex) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _selection.value = maxIndex;
          if (_pageController.hasClients) {
            _pageController.jumpToPage(maxIndex);
          }
        }
      });
    }

    Widget observeScroll(Widget child, int index) =>
        NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            // The chrome stays expanded while the keyboard is up.
            if (_canMinimizeChrome &&
                index == _currentIndex &&
                !_keyboardVisible) {
              return _mornyeChrome.handleScroll(notification);
            }
            return false;
          },
          child: child,
        );

    final stacked = context.isMornye || isAndroidTv;
    final cacheLeaving =
        context.isMornye &&
        !isDesktopPlatform &&
        !isAndroidTv &&
        ref.watch(lowEndDeviceProvider);
    final pages = [
      for (var index = 0; index < tabs.length; index++)
        KeyedSubtree(
          key: tabs[index].key,
          child: observeScroll(tabs[index], index),
        ),
    ];
    final pageView = KeyedSubtree(
      key: _pageViewKey,
      child: stacked
          ? _withSelection(
              (index) => LazyTabView(
                index: index.clamp(0, maxIndex),
                cacheLeaving: cacheLeaving,
                preloadKeys: isAndroidTv
                    ? const {}
                    : {const ValueKey('tab-search')},
                // A phone cross-fades its tabs as the platform's music app
                // does, briefly, so the glass bar's backdrop settles soon.
                fade: context.isMornye && !isDesktopPlatform && !isAndroidTv
                    ? AppMotion.effectsFast(
                        context,
                        const AppMotionSpec(Duration.zero, Curves.linear),
                        mornye: MornyeMotion.effectsFast,
                      )
                    : null,
                children: pages,
              ),
            )
          : MaterialTabTransition(
              opacity: _tabOpacity,
              scale: _tabJumpScale,
              child: ValueListenableBuilder<bool>(
                valueListenable: _prepareLibrary,
                builder: (_, prepare, _) => PageView.builder(
                  // PageView caches one neighbour for this frame only.
                  allowImplicitScrolling: prepare && _currentIndex == 0,
                  controller: _pageController,
                  itemCount: tabs.length,
                  onPageChanged: _onPageChanged,
                  physics: const NeverScrollableScrollPhysics(),
                  // A page keeps its state when a destination before it is
                  // shown or hidden.
                  findChildIndexCallback: (key) {
                    final index = order.indexOf(
                      (key as ValueKey<ShellTab>).value,
                    );
                    return index < 0 ? null : index;
                  },
                  itemBuilder: (context, index) => _KeepAliveTabPage(
                    key: ValueKey(order[index]),
                    index: index,
                    selection: _selection,
                    child: pages[index],
                  ),
                ),
              ),
            ),
    );

    // From here only the navigation chrome follows the window size and the
    // badge counts. It gets the same tab view each time, so none of them
    // rebuilds the shell or the routes of its tabs; pages read them
    // themselves.
    if (isAndroidTv) {
      final body = SelectionOverlayHost(child: pageView);
      final destinations = _navigationDestinations(order);
      if (tvRoom(context)) {
        return DownloadQueueFeedback(
          child: BackButtonListener(
            onBackButtonPressed: () async {
              await _handleBackPress();
              return true;
            },
            child: Scaffold(
              backgroundColor: Colors.transparent,
              body: _withSelection(
                (index) => TvRoomShell(
                  key: _tvShell,
                  destinations: [
                    for (final tab in _tvRailOrder)
                      if (order.indexOf(tab) case final at when at >= 0)
                        TvDestination(
                          index: at,
                          icon: destinations[at].icon,
                          selectedIcon: destinations[at].selectedIcon!,
                          label: destinations[at].label,
                        ),
                  ],
                  selected: index.clamp(0, maxIndex),
                  onSelected: _onNavTap,
                  onOpenPlayer: (context, from) =>
                      openTvPlayer(context, from: from),
                  child: body,
                ),
              ),
            ),
          ),
        );
      }
      return DownloadQueueFeedback(
        child: BackButtonListener(
          onBackButtonPressed: () async {
            await _handleBackPress();
            return true;
          },
          child: Scaffold(
            body: _withSelection(
              (index) => TvShell(
                destinations: destinations,
                selectedIndex: index.clamp(0, maxIndex),
                onSelected: _onNavTap,
                child: body,
              ),
            ),
          ),
        ),
      );
    }

    if (isDesktopPlatform) {
      // Desktop windows: a rail (Material) or source-list sidebar (Mornye)
      // with a persistent player; no bottom tabs or touch gestures.
      final mornye = context.isMornye;
      // The selection bar floats over the pages, not the sidebar.
      final body = SelectionOverlayHost(child: pageView);
      final destinations = _desktopDestinations(order);
      final links = mornye
          ? _desktopLibraryLinks()
          : const <DesktopSidebarLink>[];
      return DownloadQueueFeedback(
        child: DesktopLinkTransferNotices(
          child: ValueListenableBuilder(
            valueListenable: messagePane,
            builder: (context, pane, child) => FloatingChromeFrame(
              start: pane.start,
              end: pane.end,
              maxWidth:
                  (mornye
                      ? DesktopPlayerBar.mornyeWidth
                      : FloatingChrome.computerWidth) +
                  2 * FloatingChrome.sideMargin,
              child: child!,
            ),
            child: Scaffold(
              body: _withSelection(
                (index) => DesktopShellLayout(
                  destinations: destinations,
                  selected: order[index.clamp(0, maxIndex)],
                  onSelected: (tab) => _onShellTabRequested(tab, tapped: true),
                  libraryLinks: links,
                  onOpenLibraryLink: _openDesktopLibraryLink,
                  onOpenProfile: mornye ? _openDesktopProfile : null,
                  body: body,
                ),
              ),
            ),
          ),
        ),
      );
    }

    final shell = SelectionOverlayHost(
      bottomBarKey: _bottomBarKey,
      child: BackButtonListener(
        onBackButtonPressed: () async {
          await _handleBackPress();
          return true;
        },
        child: Consumer(
          child: pageView,
          builder: (context, ref, pageView) => _mobileScaffold(
            context,
            ref,
            pageView: pageView!,
            order: order,
            destinations: _navigationDestinations(order),
            maxIndex: maxIndex,
          ),
        ),
      ),
    );
    // Mornye holds its glass bar still. Material does the same only under a
    // player that grows part by part: a larger one flies its cover out of
    // the live page. Its sheets keep the page live.
    final filterUnderlay =
        !context.isMornye &&
        Theme.of(context).platform == TargetPlatform.android;
    return DownloadQueueFeedback(
      child: ValueListenableBuilder<Animation<double>?>(
        valueListenable: _settingsSlide,
        builder: (context, slide, child) => ClipRect(
          clipBehavior: slide == null ? Clip.none : Clip.hardEdge,
          clipper: slide == null
              ? null
              : MornyeSheetBackdropClipper(context, slide),
          child: child,
        ),
        // Follows the window's size alone, without building the shell again.
        child: Builder(
          builder: (context) => PlayerUnderlay(
            enabled: context.isMornye,
            picturesPlayer: playerMorphsParts(context),
            motionFilterQuality: filterUnderlay
                ? PageScalePolicy.filterFor(context)
                : null,
            child: shell,
          ),
        ),
      ),
    );
  }

  /// Phone, tablet and TV destinations in [tabs] order, with the download
  /// count on Library.
  List<NavigationDestination> _navigationDestinations(List<ShellTab> tabs) {
    final l10n = context.l10n;
    final mornye = context.isMornye;
    final destinations = <NavigationDestination>[
      for (final tab in tabs)
        switch (tab) {
          ShellTab.home => NavigationDestination(
            icon: AppIcon(
              mornye ? CupertinoIcons.house_fill : Icons.home_outlined,
            ),
            selectedIcon: BouncingIcon(child: const AppIcon(Icons.home)),
            label: l10n.navHome,
          ),
          ShellTab.library => NavigationDestination(
            icon: mornye
                ? const MornyeNavigationIcon(
                    icon: CupertinoIcons.square_stack_fill,
                    watchCount: _watchQueuedCount,
                  )
                : const NavigationBadge(
                    watchCount: _watchQueuedCount,
                    child: AppIcon(Icons.library_music_outlined),
                  ),
            selectedIcon: SlidingIcon(
              child: const NavigationBadge(
                watchCount: _watchQueuedCount,
                child: AppIcon(Icons.library_music),
              ),
            ),
            label: l10n.navLibrary,
          ),
          ShellTab.radio => NavigationDestination(
            icon: AppIcon(
              mornye
                  ? CupertinoIcons.dot_radiowaves_left_right
                  : Icons.radio_outlined,
            ),
            selectedIcon: BouncingIcon(child: const AppIcon(Icons.radio)),
            label: l10n.navRadio,
          ),
          ShellTab.repository => NavigationDestination(
            icon: mornye
                ? const MornyeNavigationIcon(
                    icon: CupertinoIcons.square_grid_2x2,
                    watchCount: _watchRepoUpdatesCount,
                  )
                : const NavigationBadge(
                    watchCount: _watchRepoUpdatesCount,
                    child: AppIcon(Icons.extension_outlined),
                  ),
            selectedIcon: BouncingIcon(
              child: const NavigationBadge(
                watchCount: _watchRepoUpdatesCount,
                child: AppIcon(Icons.extension),
              ),
            ),
            label: l10n.navStore,
          ),
          ShellTab.search =>
            mornye
                ? NavigationDestination(
                    icon: const Icon(CupertinoIcons.search),
                    label: l10n.mornyeSearch,
                  )
                : NavigationDestination(
                    // Home's search field moved here; people who had it are
                    // shown once.
                    icon: const SearchMovedHintAnchor(
                      child: AppIcon(Icons.search),
                    ),
                    selectedIcon: BouncingIcon(
                      child: const AppIcon(Icons.search),
                    ),
                    label: l10n.mornyeSearch,
                  ),
          // TV lists Settings here, Material in Radio's place; else Home's
          // profile button opens it.
          ShellTab.settings =>
            mornye
                ? NavigationDestination(
                    icon: const Icon(CupertinoIcons.gear_alt),
                    label: l10n.navSettings,
                  )
                : NavigationDestination(
                    icon: const AppIcon(Icons.settings_outlined),
                    selectedIcon: SpinIcon(
                      child: const AppIcon(Icons.settings),
                    ),
                    label: l10n.navSettings,
                  ),
        },
    ];
    if (mornye) return destinations;
    return [
      for (final destination in destinations)
        NavigationDestination(
          icon: destination.icon,
          // The app's mark lands here as the app opens.
          selectedIcon: OpeningSpot(
            place: OpeningPlace.tab,
            child: destination.selectedIcon!,
          ),
          label: destination.label,
        ),
    ];
  }

  /// The phone and tablet chrome around [pageView]: the bottom bar, or the
  /// rail in wide windows, and the mini player.
  Widget _mobileScaffold(
    BuildContext context,
    WidgetRef ref, {
    required Widget pageView,
    required List<ShellTab> order,
    required List<NavigationDestination> destinations,
    required int maxIndex,
  }) {
    final screenSize = MediaQuery.sizeOf(context);
    final phone = shellPhoneLayout(screenSize);
    // A Material tablet: the phone's floating chrome at a tablet's width.
    final wide = !context.isMornye && !phone;
    // Material follows its expanded window class: landscape tablets get the
    // rail, portrait tablets keep the bottom bar. A Mornye tablet has its tabs
    // at the top or in a sidebar, and the rail is for wide, low windows.
    final mornyeTablet = context.isMornye && !phone;
    final useNavigationRail = context.isMornye
        ? !mornyeTablet && useNavigationRailForWidth(screenSize.width)
        : useMaterialNavigationRailForWidth(screenSize.width);
    // The window's class at the default Interface size, so a larger size
    // keeps an expanded window's compact chrome.
    final compactMornyeChrome =
        context.isMornye &&
        screenSize.width * AdaptiveUiScale.userOf(context) >=
            expandedLayoutBreakpoint;
    final canMinimizeChrome = _canMinimizeChromeAt(
      screenSize,
      MediaQuery.textScalerOf(context),
    );
    // After a tablet turned, its bar opens along the edge it moved to.
    final turned = wide && _barAside != null && _barAside != useNavigationRail;
    _barAside = wide ? useNavigationRail : null;
    // Material floats its two shapes no wider than reads as one control;
    // beside the rail they float over the pane alone. An upright tablet lays
    // them on one row.
    var chromeStart = 0.0;
    if (!context.isMornye && useNavigationRail) {
      final padding = MediaQuery.paddingOf(context);
      final rtl = Directionality.of(context) == TextDirection.rtl;
      chromeStart =
          ExpressiveNavigationRail.width +
          (wide ? 0 : 1) +
          (rtl ? padding.right : padding.left);
    }
    final chromeMaxWidth = context.isMornye
        ? null
        : _wideChromeWidth + 2 * FloatingChrome.sideMargin;

    final scaffold = Scaffold(
      extendBody: true,
      // The tab view keeps one element across the rail<->bar structure
      // swap via _pageViewKey so rotation doesn't remount tab navigators.
      body: useNavigationRail
          ? Row(
              children: [
                if (wide)
                  _tabletBar(
                    destinations: destinations,
                    maxIndex: maxIndex,
                    insets: MediaQuery.viewPaddingOf(context),
                    opens: turned,
                  )
                else
                  Builder(
                    builder: (context) {
                      final rtl =
                          Directionality.of(context) == TextDirection.rtl;
                      return SafeArea(
                        left: !rtl,
                        right: rtl,
                        bottom: false,
                        child: _withSelection((index) {
                          // Beside a page tinted by its cover the rail takes
                          // that page's tone.
                          final rail = PageGroundBuilder(
                            surface: Theme.of(
                              context,
                            ).colorScheme.surfaceContainer,
                            container: true,
                            builder: (_, color, _) => ExpressiveNavigationRail(
                              selectedIndex: index.clamp(0, maxIndex),
                              onDestinationSelected: _onNavTap,
                              backgroundColor: color,
                              destinations: destinations,
                            ),
                          );
                          // A fixed width, so the floating chrome knows where
                          // the pane beside it starts.
                          return !context.isMornye
                              ? SizedBox(
                                  width: ExpressiveNavigationRail.width,
                                  child: rail,
                                )
                              : rail;
                        }),
                      );
                    },
                  ),
                if (!wide) const VerticalDivider(width: 1),
                // Width-based layout (centered columns, grids) measures
                // the space beside the rail rather than the whole screen.
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final mediaQuery = MediaQuery.of(context);
                      final rtl =
                          Directionality.of(context) == TextDirection.rtl;
                      return MediaQuery(
                        data: mediaQuery
                            .copyWith(
                              size: Size(
                                constraints.maxWidth,
                                mediaQuery.size.height,
                              ),
                            )
                            .removePadding(removeLeft: !rtl, removeRight: rtl),
                        child: wide
                            ? _fadingBesideBar(context, pageView)
                            : pageView,
                      );
                    },
                  ),
                ),
              ],
            )
          : pageView,
      bottomNavigationBar: Builder(
        key: _bottomBarKey,
        builder: (context) {
          if (context.isMornye) {
            final mornyeBlurEnabled =
                ref.watch(mornyeBlurEnabledProvider) ||
                (usesMornyePhoneGlassSettings &&
                    !ref.watch(lowEndDeviceProvider));
            return ListenableBuilder(
              listenable: _chromeSurfaceListenable,
              builder: (context, child) => Theme(
                data: ShellNavigationService.chromeBrightness.value == null
                    ? Theme.of(context)
                    : MornyeTheme.fromContext(
                        context,
                        brightness:
                            ShellNavigationService.chromeBrightness.value!,
                        chromeSurface:
                            ShellNavigationService.chromeSurface.value,
                      ),
                child: child!,
              ),
              child: SafeArea(
                top: false,
                minimum: EdgeInsets.fromLTRB(20, 0, 20, mornyeTablet ? 18 : 8),
                // One compact, centered pill rather than a bar spread across
                // a landscape phone. A tablet has its player alone here.
                child: Center(
                  heightFactor: 1,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: mornyeTablet
                          ? MornyeTabletPlayer.widthFor(
                              MediaQuery.widthOf(context),
                            )
                          : compactMornyeChrome
                          ? 600
                          : double.infinity,
                    ),
                    child: mornyeTablet
                        ? const MornyePickPillSeat(
                            child: MiniPlayer(wide: true, bottomPadding: 0),
                          )
                        : useNavigationRail
                        ? const MiniPlayer()
                        : _KeyboardOpenProvider(
                            child: ListenableBuilder(
                              listenable: Listenable.merge([
                                _mornyeChrome,
                                _selection,
                              ]),
                              builder: (context, _) => MornyeBottomBar(
                                collapsed:
                                    canMinimizeChrome &&
                                    _mornyeChrome.value &&
                                    !_KeyboardOpenScope.of(context),
                                destinations: destinations,
                                selectedIndex: _currentIndex.clamp(0, maxIndex),
                                onSelected: _onNavTap,
                                onHome: () => _onNavTap(0),
                                onSearch: _openSearchFromBar,
                                blurEnabled: mornyeBlurEnabled,
                              ),
                            ),
                          ),
                  ),
                ),
              ),
            );
          }
          final blurEnabled = ref.watch(backdropBlurEnabledProvider);
          return LookDock(
            chrome: _floatingChrome(
              context,
              destinations: destinations,
              maxIndex: maxIndex,
              showBar: !useNavigationRail,
              blur: blurEnabled,
              maxWidth: chromeMaxWidth,
              leading: chromeStart,
              oneRow: wide && !useNavigationRail,
              opens: turned,
            ),
          );
        },
      ),
    );
    if (mornyeTablet) {
      return _mornyeTablet(context, ref, order: order, page: scaffold);
    }
    // Messages read where the chrome sits from this frame.
    return LookBeside(
      builder: (context, end, pages) => FloatingChromeFrame(
        start: chromeStart,
        end: end,
        maxWidth: chromeMaxWidth,
        child: pages,
      ),
      child: scaffold,
    );
  }

  /// A Mornye tablet's tabs or sidebar around [page], with messages over the
  /// page alone.
  Widget _mornyeTablet(
    BuildContext context,
    WidgetRef ref, {
    required List<ShellTab> order,
    required Widget page,
  }) {
    final width = MediaQuery.widthOf(context);
    final destinations = _desktopDestinations(order);
    final links = _desktopLibraryLinks();
    final blurEnabled =
        ref.watch(mornyeBlurEnabledProvider) ||
        (usesMornyePhoneGlassSettings && !ref.watch(lowEndDeviceProvider));
    final frame = ListenableBuilder(
      listenable: _chromeSurfaceListenable,
      builder: (context, page) => _withSelection((index) {
        final tab = order[index.clamp(0, order.length - 1)];
        return MornyeTabletFrame(
          destinations: destinations,
          selected: tab,
          onSelected: (tab) => _onNavTap(_indexOf(tab)!),
          onSearch: _openSearchFromBar,
          libraryLinks: links,
          onOpenLibraryLink: _openDesktopLibraryLink,
          onOpenPin: _openTabletPin,
          blurEnabled: blurEnabled,
          chromeTheme: switch (ShellNavigationService.chromeBrightness.value) {
            null => null,
            final brightness => MornyeTheme.fromContext(
              context,
              brightness: brightness,
              chromeSurface: ShellNavigationService.chromeSurface.value,
            ),
          },
          child: page!,
        );
      }),
      child: page,
    );
    return ValueListenableBuilder<bool>(
      valueListenable: mornyeTabletSidebar,
      builder: (context, sidebar, child) => FloatingChromeFrame(
        start: sidebar && MornyeTabletFrame.holdsSidebar(width)
            ? MornyeTabletFrame.sidebarWidth
            : 0,
        maxWidth: null,
        child: child!,
      ),
      child: frame,
    );
  }

  /// Whether a tablet's bar last stood beside the page; null off a tablet.
  bool? _barAside;

  /// The bar beside a landscape tablet's page, on the page's own ground.
  Widget _tabletBar({
    required List<NavigationDestination> destinations,
    required int maxIndex,
    required EdgeInsets insets,
    required bool opens,
  }) => Builder(
    builder: (context) {
      final rtl = Directionality.of(context) == TextDirection.rtl;
      return PageGroundBuilder(
        surface: Theme.of(context).colorScheme.surface,
        builder: (_, ground, bar) => ColoredBox(color: ground, child: bar),
        child: SafeArea(
          left: !rtl,
          right: rtl,
          top: false,
          bottom: false,
          child: ValueListenableBuilder<String?>(
            valueListenable: desktopSidebarLink,
            builder: (context, link, _) => _withSelection((index) {
              final library = _tabAt(index) == ShellTab.library;
              return TabletNavigationBar(
                destinations: destinations,
                selectedIndex: index.clamp(0, maxIndex),
                // Library leaves an open playlist for its own page; the tab
                // alone would show the playlist again.
                onDestinationSelected: (index) =>
                    link != null && _tabAt(index) == ShellTab.library
                    ? _openDesktopLibraryLink(DesktopSidebarLink.libraryRootId)
                    : _onNavTap(index),
                openPlaylistId: library
                    ? DesktopSidebarLink.playlistOf(link)
                    : null,
                onOpenPlaylist: (id) => _openDesktopLibraryLink(
                  id == null
                      ? DesktopSidebarLink.libraryRootId
                      : DesktopSidebarLink.playlistId(id),
                ),
                insets: insets,
                opens: opens,
              );
            }),
          ),
        ),
      );
    },
  );

  /// Fades what scrolls sideways under a tablet's bar into the page's
  /// ground, over the width of the page's own margin.
  Widget _fadingBesideBar(BuildContext context, Widget page) => Stack(
    children: [
      Positioned.fill(child: page),
      PositionedDirectional(
        start: 0,
        top: 0,
        bottom: 0,
        width: 16,
        child: IgnorePointer(
          child: PageGroundBuilder(
            surface: Theme.of(context).colorScheme.surface,
            builder: (_, ground, _) => DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: AlignmentDirectional.centerStart,
                  end: AlignmentDirectional.centerEnd,
                  colors: [ground, ground.withValues(alpha: 0)],
                ),
              ),
            ),
          ),
        ),
      ),
    ],
  );

  /// The widest the floating mini player and bar grow.
  static const double _wideChromeWidth = 560;

  /// A Material phone's chrome: the mini player and the navigation bar
  /// float as two shapes in the app scheme, without the cover's colours.
  /// They centre within [maxWidth] in the pane [leading] past the rail, or
  /// share one row of the window ([oneRow]) where it has room for both.
  Widget _floatingChrome(
    BuildContext context, {
    required List<NavigationDestination> destinations,
    required int maxIndex,
    required bool showBar,
    required bool blur,
    double? maxWidth,
    double leading = 0,
    bool oneRow = false,
    bool opens = false,
  }) {
    final dark = Theme.of(context).colorScheme.brightness == Brightness.dark;
    const margin = FloatingChrome.sideMargin;
    // Holiday snow settles on the bar while no mini player covers it.
    Widget bar() => SnowLedge(
      radius: FloatingNavigationBar.height / 2,
      child: _withSelection(
        (index) => FloatingNavigationBar(
          selectedIndex: index.clamp(0, maxIndex),
          onDestinationSelected: _onNavTap,
          destinations: destinations,
          blur: blur,
          opens: opens,
        ),
      ),
    );
    final row = oneRow
        ? FloatingChromeRow.fit(
            context,
            destinations,
            width:
                MediaQuery.sizeOf(context).width -
                MediaQuery.paddingOf(context).horizontal,
          )
        : null;
    Widget shapes = row != null
        ? Padding(
            padding: const EdgeInsets.only(top: FloatingChrome.gap),
            child: FloatingChromeRow(
              barWidth: row.bar,
              away: RowPlayer.instance.clearance,
              docked: RowPlayer.instance.dockShown,
              bar: bar(),
              player: (beside) => MiniPlayer(
                floating: true,
                bottomPadding: 0,
                beside: beside,
                showNext: row.next,
              ),
            ),
          )
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showBar) const SizedBox(height: FloatingChrome.gap),
              MiniPlayer(
                floating: true,
                bottomPadding: showBar ? FloatingChrome.gap : 0,
              ),
              if (showBar)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: margin),
                  child: bar(),
                ),
            ],
          );
    if (maxWidth != null && row == null) {
      shapes = Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: shapes,
        ),
      );
    }
    Widget chrome = FloatingChrome(
      blur: blur,
      clearance: RowPlayer.instance.clearance,
      clearedHeight: () => RowPlayer.instance.clearedHeight,
      child: SelectionCoveredChrome(child: RepaintBoundary(child: shapes)),
    );
    if (leading > 0) {
      chrome = Padding(
        padding: EdgeInsetsDirectional.only(start: leading),
        child: chrome,
      );
    }
    return AnnotatedRegion<SystemUiOverlayStyle>(
      // The gesture area shows the page colour the chrome fades into.
      value: SystemUiOverlayStyle(
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarDividerColor: Colors.transparent,
        systemNavigationBarIconBrightness: dark
            ? Brightness.light
            : Brightness.dark,
        systemNavigationBarContrastEnforced: false,
      ),
      child: chrome,
    );
  }
}

/// Tells the Mornye bottom bar only whether the keyboard is open, so the
/// frames of the keyboard's own animation do not rebuild the bar.
class _KeyboardOpenProvider extends StatelessWidget {
  const _KeyboardOpenProvider({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => _KeyboardOpenScope(
    open: MediaQuery.viewInsetsOf(context).bottom > 0,
    child: child,
  );
}

class _KeyboardOpenScope extends InheritedWidget {
  const _KeyboardOpenScope({required this.open, required super.child});

  final bool open;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_KeyboardOpenScope>()!.open;

  @override
  bool updateShouldNotify(_KeyboardOpenScope oldWidget) =>
      open != oldWidget.open;
}

class _TabNavigator extends StatefulWidget {
  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;
  final List<NavigatorObserver> observers;
  final bool heroAnimationsEnabled;

  const _TabNavigator({
    super.key,
    required this.navigatorKey,
    required this.child,
    this.observers = const [],
    required this.heroAnimationsEnabled,
  });

  @override
  State<_TabNavigator> createState() => _TabNavigatorState();
}

class _TabNavigatorState extends State<_TabNavigator> {
  late final ShellChromeObserver _chromeObserver = ShellChromeObserver(
    widget.navigatorKey,
  );
  // Nested navigators get no HeroController from MaterialApp; without one,
  // Hero widgets on routes pushed inside a tab never fly.
  final HeroController _heroController = coverHeroController();
  final _nowPlayingCloser = DesktopNowPlayingCloser();

  /// The navigator as last built. A [Navigator] that is built again builds
  /// the page of every route on it again, so every tab's pages would follow
  /// each switch of tab; the same one is handed back until what it is made
  /// from changes.
  Navigator? _navigator;

  @override
  void didUpdateWidget(_TabNavigator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.child, oldWidget.child) ||
        widget.navigatorKey != oldWidget.navigatorKey ||
        widget.heroAnimationsEnabled != oldWidget.heroAnimationsEnabled ||
        !listEquals(widget.observers, oldWidget.observers)) {
      _navigator = null;
    }
  }

  @override
  void reassemble() {
    super.reassemble();
    _navigator = null;
  }

  @override
  void dispose() {
    _chromeObserver.detach();
    _heroController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _navigator ??= Navigator(
      key: widget.navigatorKey,
      routeDirectionalTraversalEdgeBehavior: isAndroidTv
          ? TraversalEdgeBehavior.parentScope
          : TraversalEdgeBehavior.stop,
      observers: [
        _chromeObserver,
        if (widget.heroAnimationsEnabled) _heroController,
        if (isDesktopPlatform) _nowPlayingCloser,
        ...widget.observers,
      ],
      onGenerateInitialRoutes: (_, _) => [
        MaterialPageRoute<void>(
          requestFocus: !isAndroidTv,
          // The holiday snow falls behind a tab's own page only.
          builder: (_) =>
              MornyeTabletRoot(child: SnowPage(child: widget.child)),
        ),
      ],
    );
  }
}

class _PreviewStopNavigatorObserver extends NavigatorObserver {
  _PreviewStopNavigatorObserver(this._onNavigate);

  final VoidCallback _onNavigate;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    if (previousRoute != null) {
      _onNavigate();
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    _onNavigate();
  }
}

/// Counts the pages in a tab navigator for the desktop shell. Navigators
/// push their first page while building, so [depth] and [onRoot] follow
/// after the frame rather than marking the shell dirty mid-build.
class _PageDepthObserver extends NavigatorObserver {
  _PageDepthObserver({this.onRoot});

  final VoidCallback? onRoot;
  final depth = ValueNotifier<int>(0);
  int _pages = 0;
  bool _scheduled = false;
  bool _disposed = false;

  void _change(int delta) {
    _pages += delta;
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (_disposed) return;
      depth.value = _pages;
      if (_pages <= 1) onRoot?.call();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  static int _pageCount(Route<dynamic>? route) =>
      route is PageRoute<dynamic> ? 1 : 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _change(_pageCount(route));

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _change(-_pageCount(route));

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _change(-_pageCount(route));

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _change(_pageCount(newRoute) - _pageCount(oldRoute));

  void dispose() {
    _disposed = true;
    depth.dispose();
  }
}

/// Whether a tab is the one on screen, for the tab's root page. It reaches
/// the page from above the tab's navigator: handed down as a parameter it
/// would build the navigator again, and every page on it.
class _TabShown extends InheritedWidget {
  const _TabShown({required this.shown, required super.child});

  final bool shown;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_TabShown>()?.shown ?? true;

  @override
  bool updateShouldNotify(_TabShown oldWidget) => shown != oldWidget.shown;
}

/// The rail of the Material television. The Store is reached from Settings.
const _tvRailOrder = [
  ShellTab.search,
  ShellTab.home,
  ShellTab.library,
  ShellTab.radio,
  ShellTab.settings,
];

/// A tab's page made for the television's Material interface, or the page
/// every other device has.
class _TvTabRoot extends StatelessWidget {
  const _TvTabRoot({required this.television, required this.child});

  final Widget television;
  final Widget child;

  @override
  Widget build(BuildContext context) => tvRoom(context) ? television : child;
}

class _HomeTabRoot extends StatelessWidget {
  const _HomeTabRoot();

  @override
  Widget build(BuildContext context) => OpeningSpot(
    place: OpeningPlace.home,
    hasMusic: homeMayHaveMusic(),
    child: tvRoom(context) ? const TvHomePage() : const HomeTab(),
  );
}

/// Library's root page: one [QueueTab] for the life of the tab. A switch of
/// tab changes what it listens to and builds nothing of the Library again.
class _LibraryTabRoot extends ConsumerStatefulWidget {
  const _LibraryTabRoot({required this.ahead});

  /// How many parts of the tab to have ready before the first visit.
  final ValueListenable<int> ahead;

  @override
  ConsumerState<_LibraryTabRoot> createState() => _LibraryTabRootState();
}

class _LibraryTabRootState extends ConsumerState<_LibraryTabRoot> {
  final _shown = ValueNotifier(false);
  QueueTab? _tab;
  bool _visited = false;
  bool _defer = false;

  /// What the parts built ahead show, and the look they were built in.
  Object? _aheadOf;
  Object? _look;

  @override
  void initState() {
    super.initState();
    widget.ahead.addListener(_buildAhead);
  }

  void _buildAhead() {
    if (_visited || _shown.value || widget.ahead.value == 0) return;
    final from = QueueTab.aheadOf(ref);
    // Parts that no longer show the same are not changed on a page no one
    // sees: the first visit builds the tab itself.
    if (from == null || _tab == null && widget.ahead.value > 1) return;
    if (_tab != null && from != _aheadOf) return _dropAhead();
    _aheadOf = from;
    setState(
      () => _tab = QueueTab(
        key: _tab?.key ?? UniqueKey(),
        tabActive: _shown,
        ahead: widget.ahead.value,
      ),
    );
  }

  void _dropAhead() => setState(() => _tab = _aheadOf = null);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _shown.value = _TabShown.of(context);
    if (_visited) return;
    final look = (
      Theme.of(context),
      MediaQuery.sizeOf(context),
      MediaQuery.textScalerOf(context),
      Localizations.localeOf(context),
    );
    if (look != _look) _tab = _aheadOf = null;
    _look = look;
    if (!_shown.value) {
      _defer = true;
      return;
    }
    // Give the tap its feedback frame first, while Home is still fading.
    // A cold visit or a reduced-motion jump needs the page immediately.
    if (!_defer || !materialExpressiveEnabled(context)) {
      _defer = false;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _shown.value && _defer) setState(() => _defer = false);
    });
  }

  @override
  void dispose() {
    widget.ahead.removeListener(_buildAhead);
    _shown.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_shown.value && !_defer && !_visited) {
      _visited = true;
      final ready = _tab != null && QueueTab.aheadOf(ref) == _aheadOf;
      _tab = QueueTab(key: ready ? _tab!.key : null, tabActive: _shown);
    }
    return _tab ?? const SizedBox.shrink();
  }
}

class _KeepAliveTabPage extends StatefulWidget {
  final int index;
  final ValueNotifier<int> selection;
  final Widget child;

  const _KeepAliveTabPage({
    super.key,
    required this.index,
    required this.selection,
    required this.child,
  });

  @override
  State<_KeepAliveTabPage> createState() => _KeepAliveTabPageState();
}

class _KeepAliveTabPageState extends State<_KeepAliveTabPage>
    with AutomaticKeepAliveClientMixin<_KeepAliveTabPage> {
  late bool _shown;

  @override
  void initState() {
    super.initState();
    _shown = widget.selection.value == widget.index;
    widget.selection.addListener(_selectionChanged);
  }

  @override
  void didUpdateWidget(_KeepAliveTabPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selection != widget.selection) {
      oldWidget.selection.removeListener(_selectionChanged);
      widget.selection.addListener(_selectionChanged);
    }
    _shown = widget.selection.value == widget.index;
  }

  // A switch only affects the two pages changing visibility. Other parked
  // pages keep their focus, ticker and media wrappers untouched.
  void _selectionChanged() {
    final shown = widget.selection.value == widget.index;
    if (shown != _shown) setState(() => _shown = shown);
  }

  @override
  void dispose() {
    widget.selection.removeListener(_selectionChanged);
    super.dispose();
  }

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ExcludeFocus(
      excluding: !_shown,
      child: TickerMode(
        enabled: _shown,
        // A root flight only needs the visible tab. Its nested navigator
        // still searches inside its own routes when it pushes or pops.
        child: HeroMode(
          enabled: _shown,
          // The previous tab can still be painted while it fades out.
          child: IgnorePointer(
            ignoring: !_shown,
            child: ExcludeSemantics(
              excluding: !_shown,
              child: HiddenTabMediaQuery(hidden: !_shown, child: widget.child),
            ),
          ),
        ),
      ),
    );
  }
}
