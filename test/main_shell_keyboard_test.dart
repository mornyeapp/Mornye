import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/recent_access_provider.dart';
import 'package:mornye/providers/repo_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/routes/now_playing_route.dart';
import 'package:mornye/screens/home_tab.dart';
import 'package:mornye/screens/main_shell.dart';
import 'package:mornye/screens/settings/appearance_settings_page.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/widgets/tv/tv_room_shell.dart';
import 'package:mornye/widgets/tv_navigation.dart';
import 'package:mornye/widgets/tv_shell.dart';
import 'package:mornye/widgets/expressive_navigation_bar.dart';
import 'package:mornye/widgets/mornye_bottom_bar.dart';
import 'package:mornye/widgets/mini_player.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/tooltip_finder.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const backend = MethodChannel('com.zarz.mornye/backend');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final languageTags = <Object?>[];
  var left = 0;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    languageTags.clear();
    left = 0;
    messenger.setMockMethodCallHandler(backend, (call) async {
      if (call.method == 'setMetadataLanguage') {
        languageTags.add((call.arguments as Map)['tag']);
      } else if (call.method == 'exitApp') {
        left++;
      }
      return null;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(backend, null));

  Future<ValueNotifier<Locale>> pumpShell(
    WidgetTester tester, {
    bool tv = false,
    bool mornye = true,
    bool externalPlayer = false,
    bool search = false,
    bool covers = false,
    Stream<MediaItem?>? media,
  }) async {
    debugAndroidTvOverride = tv;
    addTearDown(() => debugAndroidTvOverride = null);
    tester.view.physicalSize = tv ? const Size(960, 540) : const Size(430, 932);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final locale = ValueNotifier(const Locale('en'));
    addTearDown(locale.dispose);
    final router = GoRouter(
      routes: [GoRoute(path: '/', builder: (_, _) => const MainShell())],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(
            () => _Settings(externalPlayer: externalPlayer, covers: covers),
          ),
          if (media != null)
            currentMediaItemProvider.overrideWithBuild(
              (ref, notifier) => media,
            ),
          if (externalPlayer) ...[
            currentMediaItemProvider.overrideWithBuild(
              (ref, notifier) => Stream.value(
                const MediaItem(id: 'old', title: 'Old internal song'),
              ),
            ),
            playbackResumeProvider.overrideWith(
              (ref) async => (
                media: const PlayableMedia(
                  id: 'saved',
                  source: '/music/saved.flac',
                  title: 'Saved song',
                  artist: 'Artist',
                ),
                position: const Duration(seconds: 23),
              ),
            ),
          ],
          extensionProvider.overrideWith(() => _Extensions(search: search)),
          exploreProvider.overrideWith(_Explore.new),
          repoProvider.overrideWith(_Repo.new),
          downloadHistoryProvider.overrideWith(_History.new),
          recentAccessProvider.overrideWith(_Recent.new),
        ],
        child: ValueListenableBuilder(
          valueListenable: locale,
          builder: (context, value, _) => MaterialApp.router(
            theme: mornye
                ? MornyeTheme.build(Brightness.dark)
                : AppTheme.dark(),
            builder: tv
                ? (context, child) => MediaQuery(
                    data: MediaQuery.of(
                      context,
                    ).copyWith(navigationMode: NavigationMode.directional),
                    child: AdaptiveUiScaler(
                      child: SafeArea(
                        minimum: mornye
                            ? const EdgeInsets.symmetric(
                                horizontal: 40,
                                vertical: 24,
                              )
                            : EdgeInsets.zero,
                        child: TvNavigation(child: child!),
                      ),
                    ),
                  )
                : null,
            locale: value,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    return locale;
  }

  bool collapsed(WidgetTester tester) =>
      tester.widget<MornyeBottomBar>(find.byType(MornyeBottomBar)).collapsed;

  testWidgets(
    'Material restores its viewport and navigation after the player',
    (tester) async {
      Future<void> settleFrames() async {
        for (var i = 0; i < 30; i++) {
          await tester.pump(const Duration(milliseconds: 20));
        }
      }

      final media = StreamController<MediaItem?>();
      addTearDown(media.close);
      await pumpShell(tester, mornye: false, search: true, media: media.stream);
      tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
      tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 24);
      media.add(
        const MediaItem(id: 'song', title: 'Current song', artist: 'Artist'),
      );
      await settleFrames();
      Finder page(HomeTabMode mode) => find.descendant(
        of: find.byWidgetPredicate(
          (widget) => widget is HomeTab && widget.mode == mode,
        ),
        matching: find.byType(CustomScrollView),
      );
      final scroll = page(HomeTabMode.browse);
      final bar = find.byType(FloatingNavigationBar);
      // Only the selected destination shows its label; each keeps a tooltip.
      Finder destination(String label) =>
          find.descendant(of: bar, matching: findByTooltip(label));
      // A loaded song folds Continue listening away (the player has it); the
      // shortcut pills stay.
      expect(find.text('Continue listening'), findsNothing);
      expect(find.text('Equalizer'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(tester.getRect(scroll).bottom, 932);
      // The field lives on Search.
      await tester.tap(destination('Search'));
      await settleFrames();
      final searchScroll = page(HomeTabMode.search);
      expect(tester.getRect(searchScroll).bottom, 932);
      await tester.tap(find.byType(TextField));
      await tester.pump();
      expect(tester.testTextInput.isVisible, isTrue);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pump();
      expect(tester.getRect(searchScroll).bottom, 632);
      final home = tester.element(searchScroll);
      final navigator = Navigator.of(home, rootNavigator: true);
      unawaited(navigator.push(NowPlayingRoute(child: const Scaffold())));
      await settleFrames();
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pump();
      navigator.pop();
      await settleFrames();
      expect(tester.testTextInput.isVisible, isFalse);
      expect(tester.getRect(searchScroll).bottom, 932);
      await tester.tap(destination('Home'));
      await settleFrames();
      expect(find.text('Equalizer'), findsOneWidget);
      expect(tester.getRect(scroll).bottom, 932);
      // Home fits this screen; a shorter one gives the drag room to scroll.
      tester.view.physicalSize = const Size(430, 300);
      await tester.pump();
      final player = tester.getRect(find.byType(MiniPlayer));
      final viewport = tester.state<ScrollableState>(
        find.descendant(of: scroll, matching: find.byType(Scrollable)).first,
      );
      await tester.dragFrom(
        Offset(player.center.dx, player.top - 20),
        const Offset(0, -120),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(viewport.position.pixels, greaterThan(0));
      tester.view.physicalSize = const Size(430, 932);
      await tester.pump();
      // Settings opens from Home's profile button, not the bar.
      expect(destination('Settings'), findsNothing);
      await tester.tap(destination('Library'));
      await settleFrames();
      expect(tester.widget<FloatingNavigationBar>(bar).selectedIndex, 1);
      await tester.tap(destination('Home'));
      await settleFrames();
      expect(tester.widget<FloatingNavigationBar>(bar).selectedIndex, 0);
      expect(tester.getRect(scroll).bottom, 932);
      expect(tester.takeException(), isNull);
    },
  );

  for (final mornye in [false, true]) {
    testWidgets('external mode hides Home playback and mini player ($mornye)', (
      tester,
    ) async {
      await pumpShell(tester, mornye: mornye, externalPlayer: true);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Continue Listening'), findsNothing);
      expect(find.text('Old internal song'), findsNothing);
      expect(find.text('Saved song'), findsNothing);
      for (final player in find.byType(MiniPlayer).evaluate()) {
        expect(tester.getSize(find.byWidget(player.widget)).height, 0);
      }
      expect(tester.takeException(), isNull);
    });
  }

  void scrollHome(WidgetTester tester, {required double pixels}) {
    // Search also uses HomeTab and can already be mounted behind Home.
    final home = tester.element(
      find.byWidgetPredicate(
        (w) => w is HomeTab && w.mode == HomeTabMode.browse,
      ),
    );
    ScrollUpdateNotification(
      metrics: FixedScrollMetrics(
        minScrollExtent: 0,
        maxScrollExtent: 2000,
        pixels: pixels,
        viewportDimension: 800,
        axisDirection: AxisDirection.down,
        devicePixelRatio: 1,
      ),
      context: home,
      scrollDelta: 40,
      dragDetails: DragUpdateDetails(globalPosition: Offset.zero),
    ).dispatch(home);
  }

  testWidgets('keyboard frames do not re-run the shell side effects', (
    tester,
  ) async {
    await pumpShell(tester);
    expect(languageTags, ['en']);
    // A back press at a tab root checks the keyboard too.
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(find.text('Press back again to exit'), findsOneWidget);
    final homeTab = find.byKey(const ValueKey('tab-home')).first;
    final tabs = tester.widget(homeTab);

    for (final inset in [80.0, 160.0, 240.0, 300.0, 150.0, 0.0]) {
      tester.view.viewInsets = FakeViewPadding(bottom: inset);
      await tester.pump(const Duration(milliseconds: 16));
    }

    expect(languageTags, ['en']);
    // The shell did not rebuild its tab navigators.
    expect(tester.widget(homeTab), same(tabs));
    // Lets the back press snack bar time out.
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a locale change still re-runs the shell side effects', (
    tester,
  ) async {
    final locale = await pumpShell(tester);
    locale.value = const Locale('id');
    await tester.pump();
    await tester.pump();

    expect(languageTags, ['en', 'id']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the tab bar stays expanded while the keyboard is up', (
    tester,
  ) async {
    await pumpShell(tester);
    expect(collapsed(tester), isFalse);

    scrollHome(tester, pixels: 400);
    await tester.pump();
    expect(collapsed(tester), isTrue);

    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pump();
    expect(collapsed(tester), isFalse);

    // Scrolling back to the top with the keyboard up does not reach the bar.
    scrollHome(tester, pixels: 0);
    await tester.pump();
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pump();
    expect(collapsed(tester), isTrue);
    expect(tester.takeException(), isNull);
  });

  for (final covers in [false, true]) {
    testWidgets('Back leaves a search with its words, as covers: $covers', (
      tester,
    ) async {
      Future<void> settle() async {
        for (var i = 0; i < 24; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
      }

      await pumpShell(tester, mornye: false, search: true, covers: covers);
      ShellNavigationService.requestTab(ShellTab.search);
      await settle();
      final field = find.byType(EditableText).hitTestable();
      await tester.tap(field);
      await settle();
      await tester.enterText(field, 'example song');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await settle();
      // The keyboard is gone, as after the first Back, but not the focus.
      tester.widget<EditableText>(field).focusNode.requestFocus();
      await tester.pump();
      await tester.binding.handlePopRoute();
      await settle();
      expect(tester.widget<EditableText>(field).controller.text, isEmpty);
      expect(tester.widget<EditableText>(field).focusNode.hasFocus, isFalse);
    });
  }

  testWidgets('TV remote opens Settings and Back returns Home', (tester) async {
    await pumpShell(tester, tv: true);
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(MornyeBottomBar), findsNothing);
    final tvShell = tester.widget<TvShell>(find.byType(TvShell));
    for (var i = 1; i < tvShell.destinations.length; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      tester.widget<TvShell>(find.byType(TvShell)).selectedIndex,
      tvShell.destinations.length - 1,
    );
    final back = tester.binding.handlePopRoute();
    await tester.pump();
    await back;
    await tester.pump();
    expect(tester.widget<TvShell>(find.byType(TvShell)).selectedIndex, 0);
    expect(left, 0);
    final leave = tester.binding.handlePopRoute();
    await tester.pump();
    await leave;
    expect(left, 1);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a remote gets back to the TV menu from every tab', (
    tester,
  ) async {
    await pumpShell(tester, tv: true, search: true);
    await tester.pump(const Duration(milliseconds: 200));
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pump(const Duration(milliseconds: 100));
    }

    FocusNode? focused() => FocusManager.instance.primaryFocus;
    bool onMenu() =>
        focused()?.debugLabel?.startsWith('TV destination') ?? false;
    final count = tester
        .widget<TvShell>(find.byType(TvShell))
        .destinations
        .length;
    var fields = 0;
    for (var tab = 0; tab < count; tab++) {
      String target() => 'TV destination $tab';
      final above = int.parse(focused()!.debugLabel!.split(' ').last) > tab;
      while (focused()?.debugLabel != target()) {
        expect(onMenu(), isTrue);
        await press(
          above ? LogicalKeyboardKey.arrowUp : LogicalKeyboardKey.arrowDown,
        );
      }
      await press(LogicalKeyboardKey.select);
      await tester.pump(const Duration(milliseconds: 400));
      expect(focused()?.debugLabel, target());
      await press(LogicalKeyboardKey.arrowRight);
      expect(onMenu(), isFalse, reason: 'tab $tab has nothing to select');
      for (var down = 0; down < 6 && !onMenu(); down++) {
        await press(LogicalKeyboardKey.arrowDown);
      }
      final input = find.byType(EditableText).hitTestable();
      if (input.evaluate().isNotEmpty) {
        fields++;
        final field = tester.widget<EditableText>(input.first).focusNode;
        field.requestFocus();
        await tester.pump();
        expect(field.hasPrimaryFocus, isTrue);
        await press(LogicalKeyboardKey.arrowDown);
        expect(field.hasPrimaryFocus, isFalse, reason: 'field in tab $tab');
      }
      for (var left = 0; left < 12 && !onMenu(); left++) {
        await press(LogicalKeyboardKey.arrowLeft);
      }
      expect(onMenu(), isTrue, reason: 'tab $tab at ${focused()?.rect}');
    }
    expect(fields, greaterThan(0));
    expect(tester.testTextInput.isVisible, isFalse);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 1));
  });

  group('the Material television', () {
    TvRoomShell shell(WidgetTester tester) =>
        tester.widget<TvRoomShell>(find.byType(TvRoomShell));
    String? focused() => FocusManager.instance.primaryFocus?.debugLabel;
    Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    Future<void> back(WidgetTester tester) async {
      final done = tester.binding.handlePopRoute();
      await tester.pump();
      await done;
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('every page gives the remote a place and the rail back', (
      tester,
    ) async {
      await pumpShell(tester, tv: true, mornye: false, search: true);
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(TvShell), findsNothing);
      final destinations = shell(tester).destinations;
      expect(focused(), isNot('TV rail'));
      for (final (at, destination) in destinations.indexed) {
        for (var left = 0; left < 12 && focused() != 'TV rail'; left++) {
          await press(tester, LogicalKeyboardKey.arrowLeft);
        }
        expect(focused(), 'TV rail', reason: 'before ${destination.label}');
        for (var up = 0; up < destinations.length; up++) {
          await press(tester, LogicalKeyboardKey.arrowUp);
        }
        for (var down = 0; down < at; down++) {
          await press(tester, LogicalKeyboardKey.arrowDown);
        }
        await press(tester, LogicalKeyboardKey.select);
        await tester.pump(const Duration(milliseconds: 600));
        expect(shell(tester).selected, destination.index);
        // Home still waits for the Library, which no test database answers.
        if (destination.index == 0) continue;
        expect(focused(), isNotNull, reason: destination.label);
        expect(focused(), isNot('TV rail'), reason: destination.label);
      }
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('Back goes to the rail, then Home, then out', (tester) async {
      await pumpShell(tester, tv: true, mornye: false);
      await tester.pump(const Duration(milliseconds: 600));
      ShellNavigationService.requestTab(ShellTab.settings);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(focused(), 'TV settings');
      await back(tester);
      expect(focused(), 'TV rail');
      expect(shell(tester).selected, isNot(0));
      await back(tester);
      expect(shell(tester).selected, 0);
      expect(left, 0);
      if (focused() != 'TV rail') await back(tester);
      await back(tester);
      expect(left, 1);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('Settings opens a page beside the list and returns to it', (
      tester,
    ) async {
      await pumpShell(tester, tv: true, mornye: false);
      await tester.pump(const Duration(milliseconds: 600));
      ShellNavigationService.requestTab(ShellTab.settings);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byType(AppearanceSettingsPage), findsOneWidget);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(find.byType(AppearanceSettingsPage), findsNothing);
      expect(focused(), 'TV settings');
      await press(tester, LogicalKeyboardKey.arrowRight);
      expect(focused(), isNot('TV settings'));
      expect(focused(), isNot('TV rail'));
      for (var left = 0; left < 6 && focused() != 'TV settings'; left++) {
        await press(tester, LogicalKeyboardKey.arrowLeft);
      }
      expect(focused(), 'TV settings');
      await press(tester, LogicalKeyboardKey.select);
      expect(focused(), isNot('TV settings'));
      await back(tester);
      expect(focused(), 'TV settings');
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 1));
    });
  });
}

/// The saved repositories were read, and there are none.
class _Repo extends RepoNotifier {
  @override
  RepoState build() => const RepoState(isInitialized: true);
}

class _Settings extends SettingsNotifier {
  _Settings({this.externalPlayer = false, this.covers = false});

  final bool externalPlayer;
  final bool covers;

  @override
  AppSettings build() => AppSettings(
    searchProvider: 'example',
    hasSearchedBefore: true,
    coverSearch: covers,
    playerMode: externalPlayer ? 'external' : 'internal',
  );
}

class _Extensions extends ExtensionNotifier {
  _Extensions({this.search = false});

  final bool search;

  @override
  ExtensionState build() => ExtensionState(
    isInitialized: true,
    extensions: [
      if (search)
        const Extension(
          id: 'example',
          name: 'example',
          displayName: 'Example',
          version: '1.0.0',
          description: '',
          enabled: true,
          status: 'loaded',
          searchBehavior: SearchBehavior(enabled: true),
        ),
    ],
  );
}

class _Explore extends ExploreNotifier {
  @override
  ExploreState build() => const ExploreState();
}

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

class _Recent extends RecentAccessNotifier {
  @override
  RecentAccessState build() => const RecentAccessState(isLoaded: true);
}
