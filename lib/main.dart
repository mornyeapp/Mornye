import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:mornye/models/animation_choice.dart';
import 'package:mornye/services/audio_file_open_service.dart';
import 'package:audio_service/audio_service.dart' show AudioService;
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart'
    show SystemChrome, SystemUiMode, rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/app.dart';
import 'package:mornye/constants/app_info.dart';
import 'package:mornye/controllers/extension_auth_launcher.dart';
import 'package:mornye/l10n/supported_locales.dart';
import 'package:mornye/models/app_icon_variant.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/lock_screen_main.dart';
import 'package:mornye/providers/app_icon_provider.dart';
import 'package:mornye/providers/automatic_preamp_sync.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/library_mixes_provider.dart'
    show installBrowserMixes;
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/lock_player_wiring.dart';
import 'package:mornye/providers/media_kinds_wiring.dart';
import 'package:mornye/providers/moving_cover_wiring.dart';
import 'package:mornye/providers/outside_wiring.dart';
import 'package:mornye/providers/system_search_wiring.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/providers/user_profile_provider.dart';
import 'package:mornye/services/notification_service.dart';
import 'package:mornye/services/opened_audio_cache.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/runtime_profile.dart';
import 'package:mornye/services/share_intent_service.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/services/startup_preferences.dart';
import 'package:mornye/services/cover_cache_manager.dart';
import 'package:mornye/services/track_artwork_folder.dart';
import 'package:mornye/services/app_state_database.dart';
import 'package:mornye/services/app_actions.dart';
import 'package:mornye/services/app_navigation_service.dart';
import 'package:mornye/services/app_orientation.dart';
import 'package:mornye/services/activity_attachment.dart';
import 'package:mornye/services/app_crash_service.dart';
import 'package:mornye/services/app_icon_service.dart';
import 'package:mornye/services/background_favorites.dart';
import 'package:mornye/services/backend_network_watch.dart';
import 'package:mornye/services/desktop_deep_links.dart';
import 'package:mornye/services/desktop_diagnostics.dart';
import 'package:mornye/services/desktop_library_watcher.dart';
import 'package:mornye/services/frame_boost.dart';
import 'package:mornye/services/media_kit_playback_deck.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart';
import 'package:mornye/services/link/desktop/link_phone_playback.dart';
import 'package:mornye/services/link/features/link_phone_features.dart';
import 'package:mornye/services/link/features/link_remote_playback.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_source_presence.dart';
import 'package:mornye/services/link/together/link_together_controller.dart';
import 'package:mornye/services/library_search.dart';
import 'package:mornye/services/lock_player_service.dart';
import 'package:mornye/services/media_library_browser.dart';
import 'package:mornye/services/music_player_service.dart';
import 'package:mornye/services/playback_notification.dart';
import 'package:mornye/services/player_widget_service.dart';
import 'package:mornye/screens/library_hit_page.dart';
import 'package:mornye/screens/outside_page.dart';
import 'package:mornye/screens/now_playing_screen.dart';
import 'package:mornye/screens/tv/tv_player_page.dart';
import 'package:mornye/theme/material_motion.dart' show MaterialMotionTier;
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/image_cache_utils.dart' show growDesktopImageCache;
import 'package:mornye/utils/local_library_scan_prefs.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/page_choices.dart';
import 'package:mornye/utils/raster_snapshots.dart';
import 'package:mornye/utils/view_display.dart';
import 'package:mornye/widgets/desktop/desktop_commands.dart'
    show desktopBindings, restoreDesktopSidebar;
import 'package:mornye/widgets/desktop/desktop_inspector.dart'
    show bindDesktopFullScreenLyrics;
import 'package:mornye/widgets/desktop/desktop_player_bar.dart'
    show desktopMiniPlayerLyrics;
import 'package:mornye/widgets/desktop/desktop_table_columns.dart'
    show restoreDesktopSongsColumns;
import 'package:mornye/widgets/desktop/desktop_wheel_smoother.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart'
    show listenDesktopWindowFullScreen, loadDesktopWindowFrame;
import 'package:mornye/widgets/mornye_tablet_shell.dart'
    show restoreMornyeTabletSidebar;
import 'package:mornye/widgets/opening/app_opening.dart';
import 'package:mornye/widgets/player_look/look_dock.dart' show LookDock;
import 'package:mornye/widgets/tv/tv_room.dart' show tvRoom;

final _log = AppLogger('Main');
_StartupBenchmark? _startupBenchmark;

/// Desktop binding: eases mouse wheel notches before they reach the
/// scrollables (see [DesktopWheelSmoother]).
class _DesktopBinding extends WidgetsFlutterBinding {
  static _DesktopBinding? _instance;

  static WidgetsBinding ensureInitialized() => _instance ??= _DesktopBinding();

  late final _wheel = DesktopWheelSmoother.forBinding(
    this,
    dispatch: _handlePointerEvent,
  );

  void _handlePointerEvent(PointerEvent event) =>
      super.handlePointerEvent(event);

  @override
  void handlePointerEvent(PointerEvent event) {
    if (_wheel.handlePointerEvent(event)) return;
    super.handlePointerEvent(event);
  }
}

/// Named by `LockPlayerActivity`, whose engine finds functions in this file only.
@pragma('vm:entry-point')
void lockScreenMain() => runLockScreen();

void main() {
  if (const bool.fromEnvironment('CORE_BACKEND_STARTUP_BENCHMARK')) {
    _startupBenchmark = _StartupBenchmark();
  }
  // Catch uncaught Dart errors so a failing async path is logged, not fatal.
  // Native backend crashes still can't be caught here.
  runZonedGuarded(
    () async {
      final binding = isDesktopPlatform && kDesktopWheelSmoothing
          ? _DesktopBinding.ensureInitialized()
          : WidgetsFlutterBinding.ensureInitialized();
      // The preferences plugin answers without an Activity, so on Android
      // the load overlaps the Activity's creation.
      final preferences = loadStartupPreferences();
      // Desktop: log files and the unclean-exit marker, awaited before the
      // error hooks below start writing to them.
      final desktopDiagnostics = DesktopDiagnostics.initialize();
      Future<(InstallationState?, Object?)>? installMarker;
      if (Platform.isAndroid) {
        // A media service can start the engine before MainActivity registers
        // the backend and platform channels. Calls made earlier would fail or
        // never be answered, leaving extensions uninitialized. Playback has
        // its channels on the engine, so a car's media browser that started
        // the app can browse and play at once.
        if (!isActivityAttached(binding)) {
          unawaited(_startBackgroundPlayback());
        }
        await waitForActivityAttachment(binding);
        unawaited(RasterSnapshots.start());
        startFrameBoost();
        // Overlap the install marker IPC with preferences and orientation.
        installMarker = PlatformBridge.ensureInstallMarker()
            .then<(InstallationState?, Object?)>(
              (state) => (state, null),
              onError: (Object error) => (null, error),
            );
        // Android 15 and later enforce this; older versions stop the app
        // above the navigation bar, so no screen could reach the bottom edge.
        unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
      }
      // Asked after attachment, so an app a media browser started long
      // before it opens still reads the current wallpaper colors.
      final dynamicColors = DynamicColors.request();
      // Count time spent loading settings and orientation against the
      // palette's budget. A later answer still reaches the live theme.
      final launchPalette = dynamicColors.settle(
        const Duration(milliseconds: 100),
      );
      // Awaited before runApp, which reports a failure once.
      final orientation = _initializeOrientation()..ignore();
      if (isDesktopPlatform) MediaKitPlaybackDeck.releaseOutputsOnExit();
      LicenseRegistry.addLicense(() async* {
        yield LicenseEntryWithLineBreaks(
          const [AppInfo.appName],
          '${AppInfo.copyright}\n\n${AppInfo.license}\n\n'
          '${await rootBundle.loadString('LICENSE')}\n\n'
          '${await rootBundle.loadString('COPYING')}',
        );
        yield LicenseEntryWithLineBreaks(const [
          'Inter',
        ], await rootBundle.loadString('assets/fonts/Inter-LICENSE.txt'));
        yield LicenseEntryWithLineBreaks(
          const ['Google Sans Flex'],
          await rootBundle.loadString(
            'assets/fonts/GoogleSansFlex-LICENSE.txt',
          ),
        );
        yield LicenseEntryWithLineBreaks(const [
          'libsmb2',
        ], await rootBundle.loadString('assets/licenses/libsmb2.txt'));
        yield LicenseEntryWithLineBreaks(const [
          'Material Color Utilities (native palette)',
          'Dart SDK (native Random compatibility)',
        ], await rootBundle.loadString('assets/licenses/native_palette.txt'));
        yield LicenseEntryWithLineBreaks(const [
          'rusqlite',
          'roxmltree',
        ], await rootBundle.loadString('assets/licenses/native_data_jobs.txt'));
        yield LicenseEntryWithLineBreaks(const [
          'TinyASR',
        ], await rootBundle.loadString('assets/licenses/tinyasr.txt'));
        yield LicenseEntryWithLineBreaks(const [
          'Demucs',
        ], await rootBundle.loadString('assets/licenses/demucs.txt'));
        yield LicenseEntryWithLineBreaks(const [
          'Unihan (Unicode Han Database)',
          'phrase-pinyin-data',
        ], await rootBundle.loadString('assets/licenses/romanization.txt'));
        yield LicenseEntryWithLineBreaks(const [
          'ListenBrainz icon',
          'Simple Icons',
        ], await rootBundle.loadString('assets/licenses/logos.txt'));
        yield LicenseEntryWithLineBreaks(const [
          'FFmpeg',
        ], await rootBundle.loadString('assets/licenses/ffmpeg.txt'));
        // FFmpegKit (mobile) and the Linux and Windows FFmpeg builds.
        yield LicenseEntryWithLineBreaks(const [
          'FFmpeg',
          'FFmpegKit',
        ], await rootBundle.loadString('LICENSE'));
        if (Platform.isAndroid) {
          yield LicenseEntryWithLineBreaks(const [
            'libusb',
            'libusb1-sys',
          ], await rootBundle.loadString('assets/licenses/usb.txt'));
          yield LicenseEntryWithLineBreaks(const [
            'Oboe',
          ], await rootBundle.loadString('assets/licenses/oboe.txt'));
          yield LicenseEntryWithLineBreaks(const [
            'WavPack',
          ], await rootBundle.loadString('assets/licenses/wavpack.txt'));
          yield LicenseEntryWithLineBreaks(const [
            'libFLAC',
          ], await rootBundle.loadString('assets/licenses/flac.txt'));
        }
      });
      _startupBenchmark?.observeFirstFrame();

      await desktopDiagnostics;
      final previousOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        previousOnError?.call(details);
        // The context names what was being done, such as the channel.
        final context = details.context?.toDescription();
        _log.e(
          'Uncaught Flutter error: ${details.exceptionAsString()}'
          '${context == null ? '' : ' ($context)'}'
          '${firstStackFrames(details.stack)}',
        );
        unawaited(
          AppCrashService.recordRuntimeError(
            details.exception,
            details.stack,
            handled: true,
          ),
        );
      };
      WidgetsBinding.instance.platformDispatcher.onError = (error, stack) {
        _log.e('Uncaught platform error: $error${firstStackFrames(stack)}');
        unawaited(AppCrashService.recordRuntimeError(error, stack));
        return true;
      };

      final prefs = await preferences;
      PageChoices.restore(prefs);
      var bootstrapSettings = loadBootstrapSettings(prefs);
      // The SAF check overlaps the install marker read. An installation
      // reset rewrites the settings, so its result is then replaced.
      var safValidation = _startSafTreeValidation(bootstrapSettings);
      if (await _prepareAndroidInstallationState(
        prefs,
        installMarker: installMarker,
      )) {
        bootstrapSettings = loadBootstrapSettings(prefs);
        safValidation = _startSafTreeValidation(bootstrapSettings);
      }
      final profile = RuntimeProfile.load(prefs);
      musicPlayerRuntime.configure(bootstrapSettings);
      installMediaKindPlayback();
      if (Platform.isAndroid) {
        installBrowserMixes(musicPlayerRuntime);
        AudioService.setAndroidBrowserStartHandler(_startBrowserPlayback);
      }
      if (isDesktopPlatform) {
        unawaited(loadDesktopWindowFrame());
        restoreDesktopSidebar(prefs);
        desktopMiniPlayerLyrics.value = PageChoices.miniPlayerLyrics;
        desktopBindings.restore(prefs);
        restoreDesktopSongsColumns(prefs);
      } else {
        restoreMornyeTabletSidebar(prefs);
      }
      final bootstrapTheme = loadBootstrapThemeSettings(prefs);
      _dressOutside(bootstrapSettings, bootstrapTheme);
      final initialSafValidation = safValidation == null
          ? null
          : _detectInitialSafAccessLoss(safValidation);
      final runtimeProfile = await profile;
      _configureImageCache(runtimeProfile);
      await orientation;
      // Usually answered by now, so the first frame has the final theme. Only
      // a Material theme with dynamic color uses the answer.
      if (bootstrapTheme.style != AppThemeStyle.mornye &&
          bootstrapTheme.useDynamicColor) {
        await launchPalette;
      }
      runApp(
        ProviderScope(
          overrides: [
            lowEndDeviceProvider.overrideWithValue(runtimeProfile.lowEnd),
            materialMotionTierProvider.overrideWithValue(runtimeProfile.motion),
            deviceSupportsBackdropBlurProvider.overrideWithValue(
              runtimeProfile.enableBackdropBlur,
            ),
            // The RAM tiers describe Android hardware. Other platforms keep
            // the existing full material by default.
            deviceSupportsLiquidGlassProvider.overrideWithValue(
              !Platform.isAndroid || runtimeProfile.enableBackdropBlur,
            ),
            initialSettingsProvider.overrideWithValue(bootstrapSettings),
            initialProfilePreferencesProvider.overrideWithValue(prefs),
            initialSafValidationProvider.overrideWithValue(
              initialSafValidation,
            ),
            initialThemeSettingsProvider.overrideWithValue(bootstrapTheme),
            initialDynamicColorsProvider.overrideWithValue(dynamicColors),
            openingIconProvider.overrideWithValue(
              AppIconVariant.fromId(prefs.getString(kOpeningIconKey)),
            ),
            openingShownProvider.overrideWithValue(
              Platform.isAndroid ? AppIconService.instance.openingShown : null,
            ),
            // While the paired desktop plays in the phone's place, the
            // player screens show and drive it; on the desktop, the phone
            // it follows.
            activeRemotePlaybackProvider.overrideWith(
              (ref) =>
                  ref.watch(linkRemotePlaybackProvider) ??
                  ref.watch(linkFollowedPhonePlaybackProvider),
            ),
            // Songs picked on the desktop go to the chosen phone, also
            // before it plays in the desktop's place.
            pickRemotePlaybackProvider.overrideWith(
              (ref) =>
                  ref.watch(linkRemotePlaybackProvider) ??
                  ref.watch(linkPickPhonePlaybackProvider),
            ),
            // Playing together, this phone sounds while its screens show
            // the computer: its volume controls stay its own.
            soundsBesideRemoteProvider.overrideWith(
              (ref) => ref.watch(
                linkPlayTogetherProvider.select((state) => state.active),
              ),
            ),
            // Also while songs transfer, so the computer can still ask for
            // this phone's files and hear how a transfer stands, and while
            // the two play together.
            linkKeepConnectedProvider.overrideWith(
              (ref) =>
                  ref.watch(linkRemotePlaybackProvider) != null ||
                  ref.watch(linkPhoneTransfersActiveProvider) ||
                  ref.watch(
                    linkPlayTogetherProvider.select((state) => state.active),
                  ),
            ),
          ],
          child: EagerInitialization(
            child: FrameBoostScrolls(
              child: MornyeApp(
                disableOverscrollEffects:
                    runtimeProfile.disableOverscrollEffects,
              ),
            ),
          ),
        ),
      );
      musicPlayerRuntime.prepareCovers();
      // Waits until startup settles, then analyzes how songs sound for
      // Autoplay. Media browsers that start without the app shell skip it.
      musicPlayerRuntime.startSongAnalysis();
      if (Platform.isAndroid) {
        unawaited(AppActionService.instance.answerAssistant(_playForAssistant));
      }
      unawaited(
        AppActionService.instance.initialize(
          onAction: _runAppAction,
          onPlay: (query, extras) async {
            await restorePersistedPlaybackSession();
            final handler = await initMusicPlayer();
            if (await handler.playSpoken(query, extras)) return true;
            if (Platform.isAndroid) {
              query.trim().isEmpty
                  ? ShellNavigationService.requestTab(ShellTab.library)
                  : _openSearch(query: query);
            }
            return false;
          },
          onContinue: (title, artist, position) async {
            await restorePersistedPlaybackSession();
            final handler = await initMusicPlayer();
            if (await handler.continueSong(title, artist, position)) return;
            ShellNavigationService.requestSearch(
              query: '$title $artist',
              atLaunch: true,
            );
          },
          onSearch: (query) => _openSearch(query: query),
          onOpen: _openSearchResult,
          onPage: openNotificationLink,
          onNotice: NotificationService().receiveTap,
        ),
      );
      NotificationService().onOpen = (link) =>
          unawaited(openNotificationLink(link));
      if (Platform.isAndroid || Platform.isIOS) {
        unawaited(
          PlayerWidgetService.instance.initialize((command) async {
            await restorePersistedPlaybackSession();
            final handler = await initMusicPlayer();
            if (command == 'open') {
              await WidgetsBinding.instance.endOfFrame;
              final navigator =
                  AppNavigationService.rootNavigatorKey.currentState;
              final context = navigator?.context;
              if (navigator == null ||
                  context == null ||
                  !context.mounted ||
                  handler.mediaItem.value == null) {
                return;
              }
              if (tvRoom(context)) {
                openTvPlayer(context);
              } else if (!LookDock.openBeside()) {
                unawaited(
                  navigator.push<void>(
                    NowPlayingRoute(child: const NowPlayingScreen()),
                  ),
                );
              }
            } else {
              await PlayerWidgetService.control(handler, command);
            }
          }),
        );
      }
    },
    (error, stack) {
      _log.e('Uncaught zone error: $error');
      unawaited(AppCrashService.recordRuntimeError(error, stack));
    },
  );
}

void _openSearch({String? query, bool identify = false}) {
  // Now Playing or another page over the shell would cover Search.
  AppNavigationService.rootNavigatorKey.currentState?.popUntil(
    (route) => route.isFirst,
  );
  ShellNavigationService.requestSearch(
    query: query,
    identify: identify,
    atLaunch: true,
  );
}

/// Plays the song, or shows the album, artist or playlist, a result of the
/// system's search names. One gone from the Library is searched for instead.
Future<bool> _openSearchResult(String id) async {
  final hit = MediaLibraryBrowser.parseSearchId(id);
  if (hit == null) return false;
  if (hit.kind == LibrarySearchKind.songs) {
    await restorePersistedPlaybackSession();
    final handler = await initMusicPlayer();
    if (await handler.playBrowserItem(id)) return true;
  } else {
    final found = await musicPlayerRuntime.browser.found(id);
    if (found != null) return openLibraryHit(found);
  }
  _openSearch(query: hit.title);
  return true;
}

Future<bool> _runAppAction(AppAction action) async {
  switch (action) {
    case AppAction.search || AppAction.recognize:
      _openSearch(identify: action == AppAction.recognize);
      return true;
    case AppAction.shuffle || AppAction.loved:
      await restorePersistedPlaybackSession();
      final handler = await initMusicPlayer();
      final played = await handler.playBrowserItem(
        action == AppAction.shuffle
            ? MediaLibraryBrowser.shuffleId
            : MediaLibraryBrowser.playLovedId,
      );
      if (!played) ShellNavigationService.requestTab(ShellTab.library);
      return played;
  }
}

// Opt-in release measurement. The ordinary startup path owns initialization;
// reporting and validation happen after both measured boundaries are captured.
class _StartupBenchmark {
  final _watch = Stopwatch()..start();
  late final Future<int> _firstFrame;

  void observeFirstFrame() {
    _firstFrame = WidgetsBinding.instance.waitUntilFirstFrameRasterized.then(
      (_) => _watch.elapsedMicroseconds,
    );
  }

  void extensionsReady(ExtensionState state, AppSettings settings) {
    final ready = _watch.elapsedMicroseconds;
    unawaited(_report(state, settings, ready));
  }

  Future<void> _report(
    ExtensionState state,
    AppSettings settings,
    int ready,
  ) async {
    try {
      if (!kReleaseMode) throw StateError('Startup benchmark requires release');
      final firstFrame = await _firstFrame.timeout(const Duration(seconds: 30));
      if (!state.isInitialized || state.error != null) {
        throw StateError('Extensions are not ready: ${state.error}');
      }
      final backends = await PlatformBridge.getBackendImplementations();
      const backend = String.fromEnvironment('EXPECTED_CORE_BACKEND');
      if (!const ['go', 'rust'].contains(backend) ||
          backends.length != 4 ||
          backends.values.any((value) => value != backend)) {
        throw StateError('Unexpected backend ownership: $backends');
      }
      await _write({
        'result': 'CORE_BACKEND_STARTUP_PASS backend=$backend',
        'startup': {
          'schema': 1,
          'backend': backend,
          'mode': 'release',
          'start_boundary': 'Dart main entry before bindings',
          'first_frame_boundary': 'first rasterized frame observed',
          'ready_boundary': 'production ensureInitialized completed',
          'cache': 'fresh process; warm filesystem',
          'first_frame_us': firstFrame,
          'extensions_ready_us': ready,
          'settings_sha256': sha256
              .convert(utf8.encode(jsonEncode(settings.toJson())))
              .toString(),
          'extensions': [
            for (final extension in state.extensions)
              {
                'id': extension.id,
                'enabled': extension.enabled,
                'status': extension.status,
              },
          ],
        },
      });
    } catch (error) {
      await _write({'result': 'CORE_BACKEND_STARTUP_FAIL $error'});
    }
  }

  Future<void> _write(Map<String, Object?> result) async {
    final support = await getApplicationSupportDirectory();
    await File(
      '${support.path}/core-backend-probe-result.json',
    ).writeAsString(jsonEncode({'pid': pid, ...result}), flush: true);
  }
}

/// Tells the widgets their style before the first song reaches them; the app
/// shell, which follows changes, may never open.
void _dressOutside(AppSettings settings, ThemeSettings theme) {
  final look = settings.outsideLook;
  NotificationService().updateLook(look, dress: widgetDressOf(look, theme));
}

/// The player, its saved session and the media controls, from the stored
/// settings, for a media browser such as Android Auto that starts the app
/// without an Activity. The app shell takes the controls over once it opens.
Future<void> _startBackgroundPlayback() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    // An Activity that attached meanwhile runs the full startup instead.
    if (isActivityAttached(WidgetsBinding.instance)) return;
    final settings = loadBootstrapSettings(prefs);
    final runtime = musicPlayerRuntime
      ..configure(settings)
      ..prepareCovers();
    final l10n = appLocalizationsFor(settings.locale);
    runtime.updateStrings(
      unknownTitle: l10n.unknownTitle,
      unknownArtist: l10n.unknownArtist,
    );
    final theme = loadBootstrapThemeSettings(prefs);
    _dressOutside(settings, theme);
    final dependencies = runtime.dependencies;
    runtime.configureBackgroundNotification(
      presentation: PlaybackNotification(
        mornye: theme.style == AppThemeStyle.mornye,
        favoriteLabel: l10n.trackOptionAddToLoved,
        unfavoriteLabel: l10n.trackOptionRemoveFromLoved,
        shuffleOnLabel: l10n.nowPlayingShuffleOn,
        shuffleOffLabel: l10n.nowPlayingPlayInOrder,
      ),
      favorites: BackgroundFavorites(
        library: dependencies.libraryDatabase,
        history: dependencies.historyDatabase,
        collections: dependencies.collectionsDatabase,
        covers: dependencies.coverStore,
      ),
    );
    installMediaKindPlayback();
    installBrowserMixes(runtime);
    AudioService.setAndroidBrowserStartHandler(_startBrowserPlayback);
    unawaited(AppActionService.instance.answerAssistant(_playForAssistant));
    await _startBrowserPlayback();
  } catch (error, stack) {
    _log.e('Failed to start playback without the app open', error, stack);
  }
}

/// Plays what an assistant asks for from the Library, with or without the app
/// open. Unlike a spoken request it never opens Search.
Future<({String title, String artist})?> _playForAssistant(
  String query,
  Map<String, dynamic> extras,
) async {
  await restorePersistedPlaybackSession();
  final handler = await initMusicPlayer();
  if (!await handler.playSpoken(query, extras)) return null;
  final song = handler.mediaItem.value;
  return (title: song?.title ?? '', artist: song?.artist ?? '');
}

Future<void> _startBrowserPlayback() async {
  await musicPlayerRuntime.restoreSession();
  await musicPlayerRuntime.initialize();
}

/// Resolves Android TV, then the orientation, alongside the other startup
/// calls.
Future<void> _initializeOrientation() async {
  await initializeAndroidTv();
  // MainActivity.onCreate already asks phones for portrait and lets tablets
  // follow the device, as the request below would, and the router observer
  // repeats it on the first page. TV gets fixed landscape there and the user
  // landscape here.
  if (Platform.isAndroid && !isAndroidTv) return;
  await setAppOrientation();
}

/// Returns whether a restored-installation reset started, which may have
/// rewritten the stored settings.
Future<bool> _prepareAndroidInstallationState(
  SharedPreferences prefs, {
  Future<(InstallationState?, Object?)>? installMarker,
}) async {
  if (!Platform.isAndroid) return false;

  var resetStarted = false;
  try {
    final hasPersistedSettings = hasPersistedAppSettings(prefs);
    final InstallationState installState;
    if (installMarker != null) {
      final (state, error) = await installMarker;
      if (error != null) throw error;
      installState = state!;
    } else {
      installState = await PlatformBridge.ensureInstallMarker();
    }
    final shouldReset = shouldResetRestoredInstallation(
      hasPersistedSettings: hasPersistedSettings,
      installState: installState,
    );
    if (!shouldReset) return false;

    resetStarted = true;
    _log.w(
      'Android restored state into a fresh installation; resetting '
      'installation-bound settings',
    );
    await resetRestoredInstallationSettings(prefs);
    await RuntimeProfile.clearForRestore(prefs);
    await prefs.remove(localLibraryLastScannedAtKey);
    await AppStateDatabase.instance.clearPendingQueueAfterInstallationRestore();
  } catch (e) {
    // Startup SAF validation remains the second line of defense if an OEM or
    // bridge implementation prevents install-marker inspection.
    _log.w('Failed to inspect restored installation state: $e');
  }
  return resetStarted;
}

/// Starts the startup SAF grant check for [settings]. A failure is captured
/// with the result, so a check that is replaced never reports an error.
Future<(bool, Object?)>? _startSafTreeValidation(AppSettings settings) {
  if (!Platform.isAndroid ||
      settings.isFirstLaunch ||
      settings.storageMode != 'saf' ||
      settings.downloadTreeUri.isEmpty) {
    return null;
  }

  return PlatformBridge.validateSafTreeAccess(settings.downloadTreeUri)
      .timeout(const Duration(seconds: 2))
      .then<(bool, Object?)>(
        (accessible) => (accessible, null),
        onError: (Object error) => (true, error),
      );
}

/// True when the grant is lost, null when the check gave no answer.
Future<bool?> _detectInitialSafAccessLoss(
  Future<(bool, Object?)> validation,
) async {
  final (accessible, error) = await validation;
  if (error != null) {
    // A transient bridge failure must not trap the user at launch. Download
    // preflight validates strictly again before any write starts.
    _log.w('Failed to validate SAF access during startup: $error');
    return null;
  }
  return !accessible;
}

void _configureImageCache(RuntimeProfile runtimeProfile) {
  final imageCache = PaintingBinding.instance.imageCache;
  // Keep memory cache bounded so cover-heavy pages don't retain too many
  // full-resolution images simultaneously.
  imageCache.maximumSize = runtimeProfile.imageCacheMaximumSize;
  imageCache.maximumSizeBytes = runtimeProfile.imageCacheMaximumSizeBytes;
  _fitImageCacheToWindow();
}

/// On a computer the window's size sets how many covers show at once.
void _fitImageCacheToWindow() {
  if (!isDesktopPlatform) return;
  final window = WidgetsBinding.instance.platformDispatcher.implicitView;
  if (window == null) return;
  growDesktopImageCache(
    PaintingBinding.instance.imageCache,
    window.physicalSize,
  );
}

class EagerInitialization extends ConsumerStatefulWidget {
  const EagerInitialization({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<EagerInitialization> createState() =>
      _EagerInitializationState();
}

class _EagerInitializationState extends ConsumerState<EagerInitialization>
    with WidgetsBindingObserver {
  ProviderSubscription<bool>? _localLibraryEnabledSub;
  Timer? _downloadHistoryWarmupTimer;
  Timer? _localLibraryWarmupTimer;
  bool _localLibraryWarmupScheduled = false;
  bool _autoScanTriggeredOnLaunch = false;
  StreamSubscription<void>? _verificationNotificationSubscription;
  StreamSubscription<void>? _extensionAuthCallbackSubscription;
  DesktopDeepLinks? _deepLinks;
  DesktopLibraryWatcher? _desktopLibraryWatcher;
  ProviderSubscription<bool>? _desktopLibraryWatchSub;
  ProviderSubscription<List<LocalLibrarySource>>? _desktopLibrarySourcesSub;
  ProviderSubscription<Object?>? _stationMovesSub;
  void Function()? _browserStartsUndo;
  ProviderSubscription<Object?>? _movingCoverSub;
  List<ProviderSubscription<Object?>> _lockPlayerSubs = const [];
  SystemSearchSync? _systemSearch;
  AutomaticPreampSync? _automaticPreamp;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _logRefreshRate();
      BackendNetworkWatch.instance.start();
      unawaited(TrackArtworkFolder.instance.initialize());
      _verificationNotificationSubscription =
          PlatformBridge.verificationNotificationEvents().listen(
            (_) => unawaited(_consumeVerificationNotification()),
          );
      _extensionAuthCallbackSubscription =
          PlatformBridge.extensionAuthCallbackEvents().listen(
            (_) => unawaited(_completeExtensionCallback()),
          );
      // After the callback subscription, so a launch URL is not missed.
      _deepLinks = DesktopDeepLinks(handleCallbacks: isDesktopPlatform)
        ..start();
      if (isDesktopPlatform) {
        listenDesktopWindowFullScreen();
        bindDesktopFullScreenLyrics();
        // Starts the Mornye Link server when the owner turned it on.
        ref.read(linkDesktopHostProvider);
        // Hides a phone's songs while it is not connected.
        ref.read(linkSourcePresenceProvider);
      }
      _initializeAppServices();
      _initializeExtensions();
      _initializeDeferredProviders();
      installAppPodcastChapters(ref);
      _stationMovesSub = watchStationMoves(ref);
      _browserStartsUndo = noteBrowserStarts(ref);
      _automaticPreamp = AutomaticPreampSync(ref);
      if (Platform.isAndroid) {
        final device = ref.read(materialMotionTierProvider);
        final calm = ref.listenManual(
          chosenMotionTierProvider(MotionArea.player),
          (_, tier) => LockPlayerService.instance.calm =
              (tier ?? device) == MaterialMotionTier.low,
          fireImmediately: true,
        );
        _lockPlayerSubs = [calm, ...watchLockPlayer(ref)];
      }
      if (Platform.isIOS) {
        _movingCoverSub = watchMovingCover(ref);
        _systemSearch = SystemSearchSync(
          ref,
          strings: () => appLocalizationsFor(ref.read(settingsProvider).locale),
        );
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    CoverCacheManager.stopMaintenance();
    _localLibraryEnabledSub?.close();
    _downloadHistoryWarmupTimer?.cancel();
    _localLibraryWarmupTimer?.cancel();
    _verificationNotificationSubscription?.cancel();
    _extensionAuthCallbackSubscription?.cancel();
    unawaited(_deepLinks?.dispose());
    BackendNetworkWatch.instance.stop();
    _desktopLibraryWatchSub?.close();
    _stationMovesSub?.close();
    _browserStartsUndo?.call();
    _movingCoverSub?.close();
    for (final subscription in _lockPlayerSubs) {
      subscription.close();
    }
    _systemSearch?.dispose();
    _automaticPreamp?.dispose();
    _stopDesktopLibraryWatcher();
    NotificationService().verificationNotifications.setHandler(null);
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    _fitImageCacheToWindow();
    _logRefreshRate();
    refreshAppOrientationForDisplay();
  }

  double? _loggedRefreshRate;

  /// Notes the refresh rate the device gives the app, each time it changes,
  /// so a report of choppy motion shows whether the phone held the app at
  /// 60 Hz.
  void _logRefreshRate() {
    if (!mounted) return;
    final rate = displayOf(View.maybeOf(context))?.refreshRate;
    if (rate == null || rate == _loggedRefreshRate) return;
    _loggedRefreshRate = rate;
    _log.i('Display refresh rate: ${rate.toStringAsFixed(0)} Hz');
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _logRefreshRate();
      if (TrackArtworkFolder.instance.enabled) {
        unawaited(TrackArtworkFolder.instance.refresh());
      }
      unawaited(_consumeVerificationNotification());
      CoverCacheManager.scheduleMaintenance();
      // Native downloads can finish while Flutter is suspended. Refresh the
      // persisted history even when no queued item remains to reconcile.
      if (ref.read(downloadHistoryProvider.exists)) {
        unawaited(
          ref.read(downloadHistoryProvider.notifier).refreshFromStorage(),
        );
      }
      _maybeAutoScanLocalLibrary();
      if (ref.read(localLibraryProvider.exists)) {
        unawaited(
          ref
              .read(localLibraryProvider.notifier)
              .refreshSourceAvailability(scanReconnected: true),
        );
      }
      if (ref.read(downloadQueueProvider.exists)) {
        ref
            .read(downloadQueueProvider.notifier)
            .resumePendingDownloadsOnForeground();
      }
    } else if (state == AppLifecycleState.paused) {
      CoverCacheManager.stopMaintenance();
      // Last reliable moment before the OS may kill the process: make sure
      // any debounced download-queue persistence reaches disk.
      if (ref.read(downloadQueueProvider.exists)) {
        unawaited(
          ref
              .read(downloadQueueProvider.notifier)
              .flushQueuePersistence()
              .catchError((Object error) {
                _log.e('Failed to flush background download queue: $error');
              }),
        );
      }
      unawaited(PlatformBridge.releaseNativeMemory());
    }
  }

  @override
  void didHaveMemoryPressure() {
    // OS memory pressure: drop decoded bitmaps (disk caches stay intact) and
    // ask the native backend to release disposable runtimes and caches.
    // Forgetting the live ones frees nothing: a shown cover keeps its pixels
    // and the next request would decode a second copy.
    PaintingBinding.instance.imageCache.clear();
    if (CoverCacheManager.isInitialized) {
      CoverCacheManager.instance.store.emptyMemoryCache();
    }
    unawaited(PlatformBridge.releaseNativeMemory(underPressure: true));
  }

  void _initializeDeferredProviders() {
    _downloadHistoryWarmupTimer = _scheduleProviderWarmup(
      const Duration(milliseconds: 400),
      () => ref.read(downloadHistoryProvider),
    );
    _maybeScheduleLocalLibraryWarmup(
      ref.read(
        settingsProvider.select((settings) => settings.localLibraryEnabled),
      ),
    );

    _localLibraryEnabledSub = ref.listenManual<bool>(
      settingsProvider.select((settings) => settings.localLibraryEnabled),
      (previous, next) {
        if (next == true) {
          _maybeScheduleLocalLibraryWarmup(true);
        }
      },
    );

    if (isDesktopPlatform) {
      _desktopLibraryWatchSub = ref.listenManual<bool>(
        settingsProvider.select(_desktopLibraryWatchEnabled),
        (_, _) => _updateDesktopLibraryWatcher(),
      );
    }
  }

  static bool _desktopLibraryWatchEnabled(AppSettings settings) =>
      settings.localLibraryEnabled && settings.localLibraryAutoScan != 'off';

  /// Starts or stops the desktop folder watcher. Starts only once the
  /// library provider is warm, so watching never delays startup.
  void _updateDesktopLibraryWatcher() {
    if (!isDesktopPlatform || !mounted) return;
    if (!_desktopLibraryWatchEnabled(ref.read(settingsProvider)) ||
        !ref.read(localLibraryProvider.exists)) {
      _stopDesktopLibraryWatcher();
      return;
    }
    if (_desktopLibraryWatcher != null) return;
    final watcher = _desktopLibraryWatcher = DesktopLibraryWatcher(
      scanSource: (sourceId) => ref
          .read(localLibraryProvider.notifier)
          .startSourceScan(sourceId, notify: false, waitForCurrentScan: true),
      isScanning: () => ref.read(localLibraryProvider).isScanning,
    );
    _desktopLibrarySourcesSub = ref.listenManual<List<LocalLibrarySource>>(
      localLibraryProvider.select((state) => state.sources),
      (_, sources) => unawaited(watcher.updateSources(sources)),
      fireImmediately: true,
    );
  }

  void _stopDesktopLibraryWatcher() {
    _desktopLibrarySourcesSub?.close();
    _desktopLibrarySourcesSub = null;
    unawaited(_desktopLibraryWatcher?.dispose());
    _desktopLibraryWatcher = null;
  }

  Timer _scheduleProviderWarmup(Duration delay, VoidCallback action) {
    return Timer(delay, () {
      if (!mounted) return;
      action();
    });
  }

  void _maybeScheduleLocalLibraryWarmup(bool enabled) {
    if (!enabled || _localLibraryWarmupScheduled) return;
    _localLibraryWarmupScheduled = true;
    _localLibraryWarmupTimer = _scheduleProviderWarmup(
      const Duration(milliseconds: 1600),
      () {
        if (!ref.read(settingsProvider).localLibraryEnabled) {
          _localLibraryWarmupScheduled = false;
          return;
        }
        ref.read(localLibraryProvider);
        _updateDesktopLibraryWatcher();
        if (!_autoScanTriggeredOnLaunch) {
          _autoScanTriggeredOnLaunch = true;
          Future.delayed(const Duration(milliseconds: 500), () {
            if (mounted) _maybeAutoScanLocalLibrary();
          });
        }
      },
    );
  }

  Future<void> _maybeAutoScanLocalLibrary() async {
    if (!mounted) return;

    final settings = ref.read(settingsProvider);
    if (!settings.localLibraryEnabled) return;
    if (settings.localLibraryAutoScan == 'off') return;

    if (isDesktopPlatform) {
      // The desktop backend only answers a scan once this has set it up.
      try {
        await ref.read(extensionProvider.notifier).ensureInitialized();
      } catch (_) {
        // Reported by _initializeExtensions; the scan shows its own error.
      }
      if (!mounted) return;
    }

    final libraryState = ref.read(localLibraryProvider);
    if (libraryState.isScanning) return;

    final now = DateTime.now();
    final prefs = await SharedPreferences.getInstance();
    final pendingSourceId = prefs.getString(localLibraryActiveScanSourceKey);
    if (pendingSourceId != null && pendingSourceId.trim().isNotEmpty) {
      await ref
          .read(localLibraryProvider.notifier)
          .startSourceScan(
            pendingSourceId.trim(),
            notify: prefs.getBool(localLibraryActiveScanNotifyKey) ?? true,
          );
      return;
    }
    final lastScanned = readLocalLibraryLastScannedAt(prefs);

    if (lastScanned != null) {
      final elapsed = now.difference(lastScanned);

      switch (settings.localLibraryAutoScan) {
        case 'on_open':
          if (elapsed.inMinutes < 10) return;
          break;
        case 'daily':
          if (elapsed.inHours < 24) return;
          break;
        case 'weekly':
          if (elapsed.inDays < 7) return;
          break;
        default:
          return;
      }
    }

    await ref.read(localLibraryProvider.notifier).scanAllSources(notify: false);
    if (!mounted || ref.read(localLibraryProvider).scanWasCancelled) return;
    try {
      await ref.read(downloadHistoryProvider.notifier).removeConfirmedOrphans();
    } catch (e) {
      debugPrint('Failed to check the download history: $e');
    }
  }

  Future<void> _initializeAppServices() async {
    try {
      await Future.wait([
        CoverCacheManager.initialize().then(
          (_) => CoverCacheManager.scheduleMaintenance(),
        ),
        NotificationService().initialize(),
        ShareIntentService().initialize(),
        AudioFileOpenService.instance.initialize(),
      ]);
    } catch (e) {
      debugPrint('Failed to initialize app services: $e');
    }
    if (Platform.isAndroid) {
      await Future<void>.delayed(const Duration(seconds: 40));
      await deleteOldOpenedAudio();
    }
  }

  Future<void> _initializeExtensions() async {
    try {
      await ref.read(extensionProvider.notifier).ensureInitialized();
      _startupBenchmark?.extensionsReady(
        ref.read(extensionProvider),
        ref.read(settingsProvider),
      );
      if (!mounted) return;
      NotificationService().verificationNotifications.setHandler((
        target,
      ) async {
        if (!mounted) return;
        try {
          await ref
              .read(downloadQueueProvider.notifier)
              .handleVerificationNotificationTap(target);
        } catch (error) {
          _log.w('Could not open verification notification: $error');
          if (mounted) showExtensionVerificationUnavailable(target.extensionId);
        }
      });
      await _consumeVerificationNotification();
    } catch (e) {
      debugPrint('Failed to initialize extensions: $e');
    }
  }

  Future<void> _consumeVerificationNotification() async {
    if (!mounted || !Platform.isAndroid) return;
    try {
      final payload = await PlatformBridge.consumeVerificationNotification();
      if (mounted) {
        NotificationService().verificationNotifications.receive(payload);
      }
    } catch (error) {
      _log.w('Could not read pending verification notification: $error');
    }
  }

  Future<void> _completeExtensionCallback() async {
    try {
      await ref.read(extensionProvider.notifier).ensureInitialized();
      await PlatformBridge.processPendingExtensionCallbacks();
    } catch (error) {
      _log.w('Could not complete extension verification: $error');
    }
  }

  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}
