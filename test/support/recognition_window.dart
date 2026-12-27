import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/recognized_song.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/music_recognition_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/recognition/recognition_route.dart';
import 'package:mornye/screens/recognition/recognition_stage.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart'
    show linkDevicesAvailableProvider;
import 'package:mornye/services/music_player_service.dart' show SleepTimerMode;
import 'package:mornye/services/music_recognition.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/services/user_profile_store.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/desktop/desktop_commands.dart';
import 'package:mornye/widgets/desktop/desktop_navigation.dart';
import 'package:mornye/widgets/desktop/desktop_now_playing.dart';
import 'package:mornye/widgets/desktop/desktop_player_bar.dart';
import 'package:mornye/widgets/desktop/desktop_shortcuts.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart';
import 'package:mornye/widgets/desktop/keyboard_focus_ring.dart';
import 'package:mornye/widgets/player_volume_control.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../music_recognition_test.dart'
    show FakeLibrary, FakeMicrophone, FakeRecognizer, SearchExtension;
import 'fixed_settings.dart';

class _Player implements MusicPlayerController {
  final calls = <String>[];

  @override
  Future<void> togglePlayPause(bool isPlaying) async =>
      calls.add(isPlaying ? 'pause' : 'play');

  @override
  SleepTimerMode get sleepTimerMode => SleepTimerMode.off;

  @override
  bool get sleepAtEndOfSong => false;

  @override
  DateTime? get sleepTimerEndsAt => null;

  @override
  bool get canSleepAtItemEnd => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Collections extends LibraryCollectionsNotifier {
  @override
  LibraryCollectionsState build() => LibraryCollectionsState(isLoaded: true);
}

class _History extends RecognitionHistoryNotifier {
  _History(this.songs);

  final List<RecognizedSong> songs;

  @override
  List<RecognizedSong> build() => songs;

  @override
  Future<void> add(RecognizedSong song) async =>
      state = addToRecognitionHistory(state, song);

  @override
  Future<void> clear() async => state = const [];
}

/// Identify Song in the window of a computer, opened from a search page.
class RecognitionWindow {
  RecognitionWindow._(this.tester);

  final WidgetTester tester;
  final mic = FakeMicrophone();
  final recognizer = FakeRecognizer();
  final _player = _Player();
  final popped = <String?>[];
  final _microphone = GlobalKey();

  List<String> get playerCalls => _player.calls;

  /// The app's font, so that words are as wide as on a computer.
  static Future<void> loadFont() => (FontLoader(
    AppTheme.bundledFontFamily,
  )..addFont(rootBundle.load('assets/fonts/GoogleSansFlex.ttf'))).load();

  static Future<RecognitionWindow> pump(
    WidgetTester tester, {
    Size size = const Size(1280, 800),
    Brightness brightness = Brightness.light,
    ColorScheme? scheme,
    List<RecognizedSong> history = const [],
    FakeLibrary? library,
    bool searches = true,
    bool still = false,
    double text = 1,
    double? interface,
    Locale locale = const Locale('en'),
    bool rtl = false,
    bool player = true,
    bool mornye = false,
    bool titleBar = false,
    MediaItem item = const MediaItem(
      id: 'track',
      title: 'A song',
      artist: 'An artist',
      duration: Duration(minutes: 3),
    ),
    bool playing = false,
    Widget behind = const SizedBox.expand(),
  }) async {
    final window = RecognitionWindow._(tester);
    SharedPreferences.setMockInitialValues({});
    debugDesktopPlatformOverride = true;
    debugDesktopTitleBarInContentOverride = titleBar;
    desktopSidebarCollapsed.value = false;
    desktopPlayerDismissed.value = false;
    desktopPlayerTucked.value = false;
    ShellNavigationService.syncState(
      currentTabIndex: 0,
      tabs: const [ShellTab.home, ShellTab.library],
    );
    addTearDown(() {
      debugDesktopPlatformOverride = null;
      debugDesktopTitleBarInContentOverride = null;
    });
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final root = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          recognitionMicrophoneProvider.overrideWithValue(window.mic),
          musicRecognizerProvider.overrideWithValue(window.recognizer),
          recognitionLibraryProvider.overrideWithValue(
            library ?? FakeLibrary(),
          ),
          recognitionHistoryProvider.overrideWith(() => _History(history)),
          extensionProvider.overrideWith(
            () => SearchExtension(searches: searches),
          ),
          settingsProvider.overrideWith(FixedSettingsNotifier.new),
          currentMediaItemProvider.overrideWithBuild(
            (ref, notifier) => Stream.value(player ? item : null),
          ),
          linkDevicesAvailableProvider.overrideWithValue(false),
          playbackStateProvider.overrideWith(
            (ref) => Stream.value(
              PlaybackState(
                playing: playing,
                processingState: AudioProcessingState.ready,
              ),
            ),
          ),
          activeRemotePlaybackProvider.overrideWithValue(null),
          musicPlayerControllerProvider.overrideWithValue(window._player),
          systemVolumeProvider.overrideWith((ref) => Stream.value(.5)),
          systemVolumeWriterProvider.overrideWithValue((_) async {}),
          desktopSidebarPlaylistsProvider.overrideWithValue(const []),
          desktopSidebarProfileProvider.overrideWithValue(
            const UserProfile(name: 'Ada Lovelace'),
          ),
          playerCollectionTrackProvider.overrideWith(
            (ref, item) async => Track(
              id: item.id,
              name: item.title,
              artistName: item.artist ?? '',
              albumName: item.album ?? '',
              duration: 0,
            ),
          ),
          libraryCollectionsProvider.overrideWith(_Collections.new),
        ],
        child: MaterialApp(
          navigatorKey: root,
          debugShowCheckedModeBanner: false,
          locale: locale,
          theme: mornye
              ? MornyeTheme.build(brightness)
              : brightness == Brightness.dark
              ? AppTheme.dark(dynamicScheme: scheme)
              : AppTheme.light(dynamicScheme: scheme),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) {
            Widget app(BuildContext context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                disableAnimations: still,
                textScaler: TextScaler.linear(text),
              ),
              child: KeyboardFocusRing(
                child: AppScaffoldMessenger(
                  child: DesktopShortcuts(navigatorKey: root, child: child!),
                ),
              ),
            );
            return Directionality(
              textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
              child: interface == null
                  ? app(context)
                  : AdaptiveUiScaler(
                      userScale: interface,
                      child: Builder(builder: app),
                    ),
            );
          },
          home: Scaffold(
            body: DesktopShellLayout(
              destinations: [
                for (final tab in desktopDestinationTabs(
                  showStore: true,
                  showRadio: false,
                ))
                  DesktopDestination(
                    tab: tab,
                    icon: Icons.circle_outlined,
                    selectedIcon: Icons.circle,
                    label: tab.name,
                  ),
              ],
              selected: ShellTab.home,
              onSelected: (_) {},
              nowPlaying: const DesktopNowPlaying(),
              body: Navigator(
                key: ShellNavigationService.homeTabNavigatorKey,
                onGenerateRoute: (_) => MaterialPageRoute<void>(
                  builder: (context) => Stack(
                    alignment: Alignment.topCenter,
                    children: [
                      Positioned.fill(child: behind),
                      Positioned(
                        top: 80,
                        child: IconButton(
                          key: window._microphone,
                          tooltip: 'Identify Song',
                          icon: const Icon(Icons.mic),
                          onPressed: () => window._open(context),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    return window;
  }

  bool _listens = true;

  Future<void> _open(BuildContext context) async => popped.add(
    await openMusicRecognition(
      context,
      listenOnOpen: _listens,
      from: _microphone.currentContext,
    ),
  );

  /// Presses the microphone and waits for the page, unless [settles] is off.
  Future<void> open({bool listens = true, bool settles = true}) async {
    _listens = listens;
    await tester.tap(find.byKey(_microphone));
    await tester.pump();
    if (settles) await settle();
  }

  /// Four seconds of music for the microphone, and the answer to them.
  Future<void> hear(RecognitionResponse answer) async {
    mic.feed(4);
    await tester.pump();
    await tester.pump();
    recognizer.reply(answer);
    await tester.pump();
  }

  Future<void> settle([int turns = 30]) async {
    for (var i = 0; i < turns; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Finder get canvas => find.byWidgetPredicate(
    (widget) =>
        widget is CustomPaint &&
        widget.painter is RecognitionPainter &&
        (widget.painter! as RecognitionPainter).ahead,
  );

  RecognitionStage get stage =>
      (tester.widget<CustomPaint>(canvas).painter! as RecognitionPainter).stage;

  /// The page beside the sidebar.
  Rect get pane => tester.getRect(canvas);
}
