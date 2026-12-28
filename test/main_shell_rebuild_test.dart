import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mornye/app.dart' show appScrollBehavior, buildAppContent;
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/download_item.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/folder_playlists_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/listening_rewind_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/recent_access_provider.dart';
import 'package:mornye/providers/repo_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/system_volume_provider.dart';
import 'package:mornye/screens/home_tab.dart';
import 'package:mornye/screens/main_shell.dart';
import 'package:mornye/widgets/profile_avatar.dart';
import 'package:mornye/screens/podcasts/podcast_show_screen.dart';
import 'package:mornye/screens/queue_tab.dart';
import 'package:mornye/screens/settings/places/settings_place_page.dart';
import 'package:mornye/screens/settings/places/settings_profile_card.dart';
import 'package:mornye/screens/settings/profile/profile_page.dart';
import 'package:mornye/screens/settings/settings_tab.dart';
import 'package:mornye/screens/track_metadata_screen.dart';
import 'package:mornye/services/share_intent_service.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/theme/player_artwork_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/seasonal_decoration.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/desktop/desktop_commands.dart';
import 'package:mornye/widgets/desktop/desktop_navigation.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart';
import 'package:mornye/widgets/expressive_navigation_bar.dart';
import 'package:mornye/widgets/lazy_tab_view.dart';
import 'package:mornye/widgets/library_view_toggle.dart' show LibraryPill;
import 'package:mornye/widgets/mini_player.dart';
import 'package:mornye/widgets/mornye_bottom_bar.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/mornye_page_sheet.dart';
import 'package:mornye/widgets/mornye_tablet_shell.dart';
import 'package:mornye/widgets/player_underlay.dart';
import 'package:mornye/widgets/selection_action_button.dart';
import 'package:mornye/widgets/selection_bottom_bar.dart';
import 'package:mornye/widgets/floating_chrome_row.dart';
import 'package:mornye/widgets/tablet_navigation_bar.dart';
import 'package:mornye/widgets/tool_button_group.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:mornye/widgets/app_snack_bar.dart';
import 'support/tooltip_finder.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const backend = MethodChannel('com.zarz.mornye/backend');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late SchedulingStrategy schedulingStrategy;

  setUp(() {
    schedulingStrategy = SchedulerBinding.instance.schedulingStrategy;
    // Idle tab preloads otherwise poll between frames under fake time.
    SchedulerBinding.instance.schedulingStrategy =
        ({required priority, required scheduler}) => true;
    SharedPreferences.setMockInitialValues({});
    messenger.setMockMethodCallHandler(backend, (_) async => null);
    desktopSidebarCollapsed.value = false;
    desktopSidebarLink.value = null;
  });
  tearDown(() {
    SchedulerBinding.instance.schedulingStrategy = schedulingStrategy;
    messenger.setMockMethodCallHandler(backend, null);
    debugDesktopPlatformOverride = null;
    debugDesktopTitleBarInContentOverride = null;
    desktopSidebarCollapsed.value = false;
    desktopSidebarLink.value = null;
  });

  late _Queue queue;
  late _Repo repo;

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 25; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  Future<void> pumpShell(
    WidgetTester tester, {
    required bool desktop,
    required bool mornye,
    bool appContent = false,
    bool lowEnd = false,
    MaterialMotionTier? motionTier,
    Stream<MediaItem?>? items,
    ValueNotifier<bool>? style,
    AppSettings settings = const AppSettings(
      searchProvider: 'example',
      hasSearchedBefore: true,
    ),
    Size? size,
    Locale? locale,
    double? userScale,
    DateTime? today,
    int songs = 0,
    List<String>? reads,
    Future<void> Function()? onFirstFrame,
  }) async {
    // Whether the Mornye style is on; a test may change it while it runs.
    final mornyeStyle = style ?? ValueNotifier(mornye);
    if (style == null) addTearDown(mornyeStyle.dispose);
    debugDesktopPlatformOverride = desktop;
    debugDesktopTitleBarInContentOverride = false;
    tester.view.physicalSize =
        size ?? (desktop ? const Size(1280, 800) : const Size(430, 932));
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) =>
              PageScalePolicy(lowEnd: lowEnd, child: const MainShell()),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          initialSettingsProvider.overrideWithValue(settings),
          lowEndDeviceProvider.overrideWithValue(lowEnd),
          if (today != null) seasonalTodayProvider.overrideWithValue(today),
          if (motionTier != null)
            materialMotionTierProvider.overrideWithValue(motionTier),
          settingsProvider.overrideWith(_Settings.new),
          extensionProvider.overrideWith(_Extensions.new),
          exploreProvider.overrideWith(_Explore.new),
          downloadHistoryProvider.overrideWith(() => _History(songs)),
          if (reads != null) ...[
            folderPlaylistsProvider.overrideWith((ref) {
              reads.add('folders');
              return const [];
            }),
            listeningRewindSpotlightProvider.overrideWith((ref) {
              reads.add('rewind');
              return null;
            }),
          ],
          recentAccessProvider.overrideWith(_Recent.new),
          localLibraryProvider.overrideWith(_Local.new),
          libraryCollectionsProvider.overrideWith(_Collections.new),
          downloadQueueProvider.overrideWith(() => queue = _Queue()),
          repoProvider.overrideWith(() => repo = _Repo()),
          currentMediaItemProvider.overrideWithBuild(
            (ref, notifier) => items ?? Stream.value(null),
          ),
          playbackStateProvider.overrideWith(
            (ref) => Stream.value(PlaybackState()),
          ),
          if (items != null)
            musicPlayerControllerProvider.overrideWithValue(_Controller()),
          systemVolumeProvider.overrideWith((ref) => Stream.value(0.5)),
          desktopSidebarPlaylistsProvider.overrideWithValue(const []),
          desktopSidebarProfileProvider.overrideWithValue(null),
        ],
        child: ValueListenableBuilder<bool>(
          valueListenable: mornyeStyle,
          builder: (context, mornye, _) => MaterialApp.router(
            theme: mornye
                ? MornyeTheme.build(Brightness.dark)
                : AppTheme.dark(),
            // The snow falls behind what the app's own lists scroll.
            scrollBehavior: today == null
                ? null
                : appScrollBehavior(disableOverscrollEffects: false),
            locale: locale,
            // Another language needs the strings of the Material widgets too.
            localizationsDelegates: locale == null
                ? AppLocalizations.localizationsDelegates
                : appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
            // A tablet's own 1.2 times the Interface size, as the app scales.
            builder: (context, child) {
              if (appContent) {
                return buildAppContent(
                  context,
                  child,
                  heroAnimationsEnabled: settings.heroAnimationsEnabled,
                );
              }
              final content = AppScaffoldMessenger(
                child: motionTier == null
                    ? child!
                    : MaterialMotionScope(tier: motionTier, child: child!),
              );
              if (userScale == null) return content;
              return AdaptiveUiScale(
                scale: 1.2 * userScale,
                userScale: userScale,
                child: content,
              );
            },
          ),
        ),
      ),
    );
    await onFirstFrame?.call();
    await tester.pump();
    await settle(tester);
  }

  for (final root in [false, true]) {
    testWidgets('cover flights follow reduced motion on the '
        '${root ? 'root' : 'tab'} navigator', (tester) async {
      final dispatcher = tester.platformDispatcher;
      addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
      await pumpShell(tester, desktop: false, mornye: false, appContent: true);
      final tab = ShellNavigationService.homeTabNavigatorKey.currentState!;
      final shell = tester.element(find.byType(MainShell));
      final navigator = root ? Navigator.of(shell, rootNavigator: true) : tab;
      const flight = Key('cover-flight');
      const thumbnail = Key('cover-row');
      SteadyPageRoute<void> page(double size) => SteadyPageRoute<void>(
        builder: (context) => Scaffold(
          body: Center(
            child: Hero(
              tag: 'cover',
              flightShuttleBuilder: (_, _, _, _, _) =>
                  const SizedBox.expand(key: flight),
              child: SizedBox.square(
                key: size == 40 ? thumbnail : null,
                dimension: size,
              ),
            ),
          ),
        ),
      );

      final row = page(40);
      unawaited(tab.push(row));
      await settle(tester);
      const usual = FakeAccessibilityFeatures();
      const reduce = FakeAccessibilityFeatures(reduceMotion: true);
      const disable = FakeAccessibilityFeatures(disableAnimations: true);
      for (final (push, pop) in [
        (usual, reduce),
        (reduce, disable),
        (disable, usual),
        (usual, usual),
      ]) {
        dispatcher.accessibilityFeaturesTestValue = push;
        await tester.pump();
        expect(tester.element(find.byType(MainShell)), same(shell));
        expect(ShellNavigationService.activeTabNavigator(), same(tab));
        expect(row.isCurrent, isTrue);
        unawaited(navigator.push(page(200)));
        await tester.pump();
        await tester.pump();
        expect(
          find.byKey(flight),
          push == usual ? findsOneWidget : findsNothing,
        );
        await settle(tester);
        dispatcher.accessibilityFeaturesTestValue = pop;
        await tester.pump();
        navigator.pop();
        await tester.pump();
        await tester.pump();
        expect(
          find.byKey(flight),
          pop == usual ? findsOneWidget : findsNothing,
        );
        await settle(tester);
        expect(find.byKey(thumbnail), findsOneWidget);
      }

      // A flight in either direction must give its cover back as motion stops.
      for (final returning in [false, true]) {
        dispatcher.accessibilityFeaturesTestValue = usual;
        await tester.pump();
        unawaited(navigator.push(page(200)));
        if (returning) {
          await settle(tester);
          navigator.pop();
        }
        await tester.pump();
        await tester.pump();
        expect(find.byKey(flight), findsOneWidget);
        dispatcher.accessibilityFeaturesTestValue = returning
            ? disable
            : reduce;
        await tester.pump();
        await tester.pump();
        expect(find.byKey(flight), findsNothing);
        if (!returning) navigator.pop();
        await settle(tester);
        expect(find.byKey(thumbnail), findsOneWidget);
      }
    });
  }

  for (final mornye in [false, true]) {
    for (final (tab, key) in [
      (StartupTab.search, ShellNavigationService.searchTabNavigatorKey),
      (StartupTab.library, ShellNavigationService.libraryTabNavigatorKey),
      (StartupTab.radio, ShellNavigationService.radioTabNavigatorKey),
    ]) {
      testWidgets(
        'starts on ${tab.name} and stays there when the preference changes (Mornye: $mornye)',
        (tester) async {
          await pumpShell(
            tester,
            desktop: tab == StartupTab.library,
            mornye: mornye,
            settings: AppSettings(
              startupTab: tab,
              showExtensionStore: mornye,
              showRadioTab: tab == StartupTab.radio || mornye,
              searchProvider: 'example',
              hasSearchedBefore: true,
            ),
          );
          expect(key.currentState, isNotNull);
          expect(
            ShellNavigationService.activeTabNavigator(),
            same(key.currentState),
          );
          expect(
            find.byKey(ValueKey('tab-${tab.name}')).last.hitTestable(),
            findsOneWidget,
          );
          expect(ShellNavigationService.canNavigateBack, isFalse);
          // Mornye ends Search's title line with the profile too.
          if (tab == StartupTab.search) {
            expect(
              find.byType(HomeProfileButton).hitTestable(),
              mornye ? findsOneWidget : findsNothing,
            );
          }

          final container = ProviderScope.containerOf(
            tester.element(find.byType(MainShell)),
          );
          await container
              .read(settingsProvider.notifier)
              .setStartupTab(StartupTab.home);
          await settle(tester);
          expect(
            ShellNavigationService.activeTabNavigator(),
            same(key.currentState),
          );
        },
      );
    }
  }

  for (final externalPlayer in [false, true]) {
    testWidgets(
      'a hidden Radio startup tab opens Home (external player: $externalPlayer)',
      (tester) async {
        await pumpShell(
          tester,
          desktop: false,
          mornye: false,
          settings: AppSettings(
            startupTab: StartupTab.radio,
            showRadioTab: externalPlayer,
            playerMode: externalPlayer ? 'external' : 'internal',
            searchProvider: 'example',
            hasSearchedBefore: true,
          ),
        );
        expect(find.byKey(const ValueKey('tab-radio')), findsNothing);
        expect(
          find.byKey(const ValueKey('tab-home')).last.hitTestable(),
          findsOneWidget,
        );
        expect(ShellNavigationService.canNavigateBack, isFalse);
      },
    );
  }

  /// Opens Library, pushes a probe page there and returns to Home, so the
  /// Library tab is mounted, hidden and holds a pushed page.
  Future<List<int>> pushProbeInLibrary(WidgetTester tester) async {
    final builds = [0];
    ShellNavigationService.requestTab(ShellTab.library);
    await settle(tester);
    expect(find.byType(QueueTab), findsOneWidget);
    unawaited(
      ShellNavigationService.libraryTabNavigatorKey.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => _ProbePage(builds)),
      ),
    );
    await settle(tester);
    ShellNavigationService.requestTab(ShellTab.home);
    await settle(tester);
    expect(builds.single, greaterThan(0));
    expect(
      ShellNavigationService.activeTabNavigator(),
      same(ShellNavigationService.homeTabNavigatorKey.currentState),
    );
    expect(find.byType(_ProbePage, skipOffstage: false), findsOneWidget);
    return builds;
  }

  /// The widgets MainShell creates on every build (its tab navigators),
  /// the Navigators those build, and the tab root pages the routes build.
  /// An unchanged instance means its parent did not build again.
  List<Widget> shellAndPages(WidgetTester tester) => [
    for (final key in const ['tab-home', 'tab-library'])
      tester.widget(find.byKey(ValueKey(key), skipOffstage: false).last),
    ...tester.widgetList(find.byType(Navigator, skipOffstage: false)),
    ...tester.widgetList(find.byType(HomeTab, skipOffstage: false)),
    tester.widget(find.byType(QueueTab, skipOffstage: false)),
  ];

  void expectSameInstances(List<Widget> before, List<Widget> after) {
    expect(after, hasLength(before.length));
    for (var i = 0; i < before.length; i++) {
      expect(after[i], same(before[i]), reason: '${before[i]}');
    }
  }

  for (final desktop in [true, false]) {
    for (final mornye in [false, true]) {
      final platform = desktop ? 'desktop' : 'phone';
      final style = mornye ? 'Mornye' : 'Material';

      testWidgets('resizing rebuilds no shell, route or page ($platform, '
          '$style)', (tester) async {
        await pumpShell(tester, desktop: desktop, mornye: mornye);
        final probeBuilds = await pushProbeInLibrary(tester);
        final builds = probeBuilds.single;
        final before = shellAndPages(tester);

        final start = tester.view.physicalSize;
        for (var frame = 1; frame <= 10; frame++) {
          tester.view.physicalSize = start + Offset(frame * 12, frame * -6);
          await tester.pump(const Duration(milliseconds: 16));
        }
        await settle(tester);

        expect(probeBuilds.single, builds);
        expectSameInstances(before, shellAndPages(tester));
        expect(tester.takeException(), isNull);
      });

      testWidgets('switching tabs rebuilds no page of a tab ($platform, '
          '$style)', (tester) async {
        await pumpShell(tester, desktop: desktop, mornye: mornye);
        final probeBuilds = await pushProbeInLibrary(tester);
        final builds = probeBuilds.single;
        List<Widget> pages() => [
          for (final key in const ['tab-home', 'tab-library'])
            tester.widget(find.byKey(ValueKey(key), skipOffstage: false).last),
          ...tester.widgetList(find.byType(HomeTab, skipOffstage: false)),
          tester.widget(find.byType(_ProbePage, skipOffstage: false)),
        ];
        final before = pages();

        for (final tab in [
          ShellTab.library,
          ShellTab.settings,
          ShellTab.home,
        ]) {
          ShellNavigationService.requestTab(tab);
          await settle(tester);
        }

        expect(probeBuilds.single, builds);
        expectSameInstances(before, pages());
        expect(tester.takeException(), isNull);
      });

      for (final (badge, setCount) in <(String, void Function(int))>[
        ('download', (count) => queue.setQueued(count)),
        ('Store update', (count) => repo.setUpdates(count)),
      ]) {
        testWidgets('a $badge count change rebuilds only the badges '
            '($platform, $style)', (tester) async {
          await pumpShell(tester, desktop: desktop, mornye: mornye);
          final probeBuilds = await pushProbeInLibrary(tester);
          final builds = probeBuilds.single;
          final before = shellAndPages(tester);
          expect(find.text('3'), findsNothing);

          var barBuilds = 0;
          final saved = debugOnRebuildDirtyWidget;
          debugOnRebuildDirtyWidget = (element, builtOnce) {
            saved?.call(element, builtOnce);
            final widget = element.widget;
            if (widget is DesktopShellLayout ||
                widget is MornyeBottomBar ||
                widget is FloatingNavigationBar ||
                widget is ExpressiveNavigationRail) {
              barBuilds++;
            }
          };
          addTearDown(() => debugOnRebuildDirtyWidget = saved);
          setCount(3);
          await settle(tester);
          expect(find.text('3'), findsWidgets);

          setCount(2);
          await settle(tester);
          expect(find.text('3'), findsNothing);
          expect(find.text('2'), findsWidgets);

          expect(barBuilds, 0);
          expect(probeBuilds.single, builds);
          expectSameInstances(before, shellAndPages(tester));
          expect(tester.takeException(), isNull);
        });
      }
    }
  }

  for (final desktop in [true, false]) {
    for (final mornye in [false, true]) {
      testWidgets('Library learns each switch to and from its tab '
          '(${desktop ? 'desktop' : 'phone'}, '
          '${mornye ? 'Mornye' : 'Material'})', (tester) async {
        await pumpShell(tester, desktop: desktop, mornye: mornye);
        bool libraryActive() => tester
            .widget<QueueTab>(find.byType(QueueTab, skipOffstage: false))
            .tabActive!
            .value;

        for (var round = 0; round < 2; round++) {
          ShellNavigationService.requestTab(ShellTab.library);
          await settle(tester);
          expect(libraryActive(), isTrue);
          ShellNavigationService.requestTab(ShellTab.home);
          await settle(tester);
          expect(libraryActive(), isFalse);
        }
        expect(tester.takeException(), isNull);
      });
    }
  }

  /// The tab view's fade and the page it shows. The shell's PageView is the
  /// first in the tree; Library holds its own.
  Finder tabView() => find.byType(PageView).first;
  // The shell's colour over the page shows it this far.
  double tabOpacity(WidgetTester tester) => tester
      .widget<MaterialTabTransition>(find.byType(MaterialTabTransition))
      .opacity
      .value;
  double? tabPage(WidgetTester tester) =>
      tester.widget<PageView>(tabView()).controller!.page;

  testWidgets('Material stages the first Library visit behind Home', (
    tester,
  ) async {
    await pumpShell(tester, desktop: false, mornye: false);
    await tester.pump(const Duration(seconds: 2));
    await settle(tester);
    final library = find.byType(QueueTab, skipOffstage: false);
    final navigator =
        ShellNavigationService.libraryTabNavigatorKey.currentState;
    expect(navigator, isNotNull);
    expect(navigator!.focusNode.hasFocus, isFalse);
    expect(tester.widget<PageView>(tabView()).allowImplicitScrolling, isFalse);
    expect(ShellNavigationService.searchTabNavigatorKey.currentState, isNull);
    expect(library, findsNothing);

    ShellNavigationService.requestTab(ShellTab.library);
    await tester.pump();
    // The first frame belongs to the navigation feedback.
    expect(library, findsNothing);
    await tester.pump(const Duration(milliseconds: 16));
    expect(tabPage(tester), 0);
    expect(library, findsOneWidget);
    final page = tester.state(library);
    await settle(tester);
    expect(tabPage(tester), 1);
    expect(tester.state(find.byType(QueueTab)), same(page));
    expect(
      ShellNavigationService.libraryTabNavigatorKey.currentState,
      same(navigator),
    );
    expect(ShellNavigationService.searchTabNavigatorKey.currentState, isNull);
    expect(tester.takeException(), isNull);
  });

  group('a Library with songs', () {
    const withSongs = AppSettings(
      searchProvider: 'example',
      hasSearchedBefore: true,
      localLibraryEnabled: true,
      defaultLibraryView: 'last',
    );
    final tab = find.byType(QueueTab, skipOffstage: false);
    final pills = find.byType(LibraryPill, skipOffstage: false);

    testWidgets('has its header ready behind Home and reads at the visit', (
      tester,
    ) async {
      final reads = <String>[];
      await pumpShell(
        tester,
        desktop: false,
        mornye: false,
        settings: withSongs,
        songs: 3,
        reads: reads,
      );
      await settle(tester);
      expect(tab, findsOneWidget);
      expect(pills, findsWidgets);
      expect(find.byType(ToolButtonGroup, skipOffstage: false), findsOneWidget);
      expect(
        find.descendant(
          of: tab,
          matching: find.byType(PageView, skipOffstage: false),
          skipOffstage: false,
        ),
        findsNothing,
      );
      await tester.pump(const Duration(seconds: 5));
      expect(reads, isEmpty);

      final state = tester.state(tab);
      final pill = pills.evaluate().first;
      ShellNavigationService.requestTab(ShellTab.library);
      await tester.pump();
      expect(reads, isEmpty);
      await settle(tester);
      expect(reads, unorderedEquals(['folders', 'rewind']));
      expect(tester.state(find.byType(QueueTab)), same(state));
      expect(pill.mounted, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('builds its header anew when it changed before the visit', (
      tester,
    ) async {
      await pumpShell(
        tester,
        desktop: false,
        mornye: false,
        settings: withSongs,
        songs: 3,
        reads: [],
      );
      final state = tester.state(tab);
      final container = ProviderScope.containerOf(tester.element(tab));
      (container.read(downloadHistoryProvider.notifier) as _History).add();
      ShellNavigationService.requestTab(ShellTab.library);
      await settle(tester);
      expect(tester.state(find.byType(QueueTab)), isNot(same(state)));
      expect(tester.takeException(), isNull);
    });

    for (final (reason, mornye, lowEnd) in [
      ('in the Mornye style', true, false),
      ('on a low-end phone', false, true),
    ]) {
      testWidgets('stays lazy $reason', (tester) async {
        await pumpShell(
          tester,
          desktop: false,
          mornye: mornye,
          lowEnd: lowEnd,
          settings: withSongs,
          songs: 3,
          reads: [],
        );
        expect(tab, findsNothing);
      });
    }
  });

  testWidgets('falling snow does not keep the Library from being prepared', (
    tester,
  ) async {
    await pumpShell(
      tester,
      desktop: false,
      mornye: false,
      appContent: true,
      motionTier: MaterialMotionTier.flagship,
      today: DateTime(2026, 12, 24),
    );
    await tester.pump(const Duration(seconds: 1));
    await settle(tester);
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    expect(
      ShellNavigationService.libraryTabNavigatorKey.currentState,
      isNotNull,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the Library waits for a finger to leave the screen', (
    tester,
  ) async {
    late TestGesture finger;
    await pumpShell(
      tester,
      desktop: false,
      mornye: false,
      onFirstFrame: () async =>
          finger = await tester.startGesture(const Offset(200, 500)),
    );
    final library = ShellNavigationService.libraryTabNavigatorKey;
    expect(library.currentState, isNull);
    await finger.up();
    await settle(tester);
    expect(library.currentState, isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a first Library tap immediately reversed leaves data lazy', (
    tester,
  ) async {
    await pumpShell(tester, desktop: false, mornye: false);
    ShellNavigationService.requestTab(ShellTab.library);
    await tester.pump();
    ShellNavigationService.requestTab(ShellTab.home);
    await settle(tester);
    expect(tabPage(tester), 0);
    expect(find.byType(QueueTab, skipOffstage: false), findsNothing);
    ShellNavigationService.requestTab(ShellTab.library);
    await settle(tester);
    expect(find.byType(QueueTab), findsOneWidget);
  });

  testWidgets('a low-end phone keeps the first Library visit lazy', (
    tester,
  ) async {
    await pumpShell(tester, desktop: false, mornye: false, lowEnd: true);
    expect(ShellNavigationService.libraryTabNavigatorKey.currentState, isNull);
    ShellNavigationService.requestTab(ShellTab.library);
    await settle(tester);
    expect(find.byType(QueueTab), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a low motion tier keeps the first destination lazy and '
      'visible through a rapid return to Home', (tester) async {
    await pumpShell(
      tester,
      desktop: false,
      mornye: false,
      motionTier: MaterialMotionTier.low,
    );
    expect(ShellNavigationService.libraryTabNavigatorKey.currentState, isNull);
    ShellNavigationService.requestTab(ShellTab.library);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(tabPage(tester), 1);
    final transition = tester.widget<MaterialTabTransition>(
      find.byType(MaterialTabTransition),
    );
    expect(transition.opacity.value, inExclusiveRange(0, 1));
    ShellNavigationService.requestTab(ShellTab.home);
    await settle(tester);
    expect(tabPage(tester), 0);
    expect(transition.opacity.value, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a prepared Library jump with reduced motion is immediate', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pumpShell(tester, desktop: false, mornye: false);
    expect(find.byType(QueueTab, skipOffstage: false), findsNothing);
    ShellNavigationService.requestTab(ShellTab.library);
    await tester.pump();
    expect(find.byType(QueueTab), findsOneWidget);
    expect(tabOpacity(tester), 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a parked Material tab keeps its visibility wrappers', (
    tester,
  ) async {
    await pumpShell(tester, desktop: false, mornye: false);
    ShellNavigationService.requestTab(ShellTab.library);
    await settle(tester);
    ShellNavigationService.requestTab(ShellTab.home);
    await settle(tester);
    final library = find.byType(QueueTab, skipOffstage: false);
    final scope = find.ancestor(
      of: library,
      matching: find.byType(HiddenTabMediaQuery, skipOffstage: false),
    );
    final parked = tester.widget<HiddenTabMediaQuery>(scope);
    expect(parked.hidden, isTrue);
    final excluded = find.ancestor(
      of: scope,
      matching: find.byWidgetPredicate(
        (widget) => widget is HeroMode && !widget.enabled,
        skipOffstage: false,
      ),
    );
    expect(excluded, findsWidgets);
    ShellNavigationService.requestTab(ShellTab.repository);
    await settle(tester);
    expect(tester.widget<HiddenTabMediaQuery>(scope), same(parked));
    ShellNavigationService.requestTab(ShellTab.library);
    await settle(tester);
    expect(excluded, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('only the visible Material tab offers covers to a root flight', (
    tester,
  ) async {
    await pumpShell(tester, desktop: false, mornye: false);
    final root = Navigator.of(
      tester.element(find.byType(MainShell)),
      rootNavigator: true,
    );
    const picture = ColoredBox(color: Colors.blue);
    var flights = 0;
    MaterialPageRoute<void> page(double size) => MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        body: Center(
          child: Hero(
            tag: 'album-art',
            flightShuttleBuilder: (_, _, _, _, _) {
              flights++;
              return picture;
            },
            child: SizedBox.square(dimension: size, child: picture),
          ),
        ),
      ),
    );
    ShellNavigationService.requestTab(ShellTab.library);
    await settle(tester);
    final library = ShellNavigationService.activeTabNavigator()!;
    unawaited(library.push(page(48)));
    await settle(tester);
    ShellNavigationService.requestTab(ShellTab.home);
    await settle(tester);
    unawaited(root.push(page(180)));
    await settle(tester);
    root.pop();
    await settle(tester);
    expect(flights, 0);
    ShellNavigationService.requestTab(ShellTab.library);
    await settle(tester);
    unawaited(root.push(page(180)));
    await settle(tester);
    expect(flights, 1);
    root.pop();
    await settle(tester);
    expect(flights, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Search takes focus when requested mid-way into track details', (
    tester,
  ) async {
    messenger.setMockMethodCallHandler(backend, (call) async {
      if (call.method == 'safStat') return '{"exists":false}';
      if (call.method == 'getSafFileModTimes') return '{}';
      return null;
    });
    await pumpShell(tester, desktop: false, mornye: false);
    final home = tester.element(find.byType(HomeTab));
    final item = DownloadHistoryItem(
      id: 'recent',
      trackName: 'Recent song',
      artistName: 'Artist',
      albumName: 'Album',
      filePath: 'content://library/document/recent.flac',
      service: 'example',
      downloadedAt: DateTime(2026),
    );
    var homeBuilds = 0;
    final saved = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, _) {
      if (identical(element, home)) homeBuilds++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = saved);
    final closed = openDownloadedTrackDetails(home, item);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(TrackMetadataScreen), findsOneWidget);
    ShellNavigationService.requestSearch();
    await settle(tester);
    final field = find.byType(EditableText).hitTestable();
    expect(field, findsOneWidget);
    expect(tester.widget<EditableText>(field).focusNode.hasFocus, isTrue);
    await tester.enterText(field, 'ab');
    await tester.pump();
    ShellNavigationService.requestTab(ShellTab.home);
    await settle(tester);
    expect(find.byType(TrackMetadataScreen), findsOneWidget);
    ShellNavigationService.activeTabNavigator()!.pop();
    await settle(tester);
    await closed;
    expect(find.byType(TrackMetadataScreen), findsNothing);
    expect(homeBuilds, 0);

    // On a repeat visit the user can also switch before the page push.
    final pending = openDownloadedTrackDetails(home, item);
    ShellNavigationService.requestSearch();
    await settle(tester);
    expect(find.byType(TrackMetadataScreen, skipOffstage: false), findsNothing);
    await pending;
    expect(tester.widget<EditableText>(field).focusNode.hasFocus, isTrue);
    expect(ShellNavigationService.hasPendingSearchQuery, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('each destination starts one frame in on the current display', (
    tester,
  ) async {
    addTearDown(tester.view.display.resetRefreshRate);
    await pumpShell(tester, desktop: false, mornye: false);
    final fade = AppMotion.effects(
      tester.element(tabView()),
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    for (final (hz, tab) in [
      (120.0, ShellTab.library),
      (90.0, ShellTab.home),
      (60.0, ShellTab.library),
    ]) {
      tester.view.display.refreshRate = hz;
      ShellNavigationService.requestTab(tab);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      final frame = (Duration.microsecondsPerSecond / hz).round();
      final expected = fade.curve.transform(
        frame / fade.duration.inMicroseconds,
      );
      expect(tabOpacity(tester), closeTo(expected, 0.00001), reason: '$hz Hz');
      expect((tabOpacity(tester) * 255).round(), greaterThan(0));
      await settle(tester);
    }
  });

  testWidgets('a delayed frame partway in keeps a tab coming in smoothly', (
    tester,
  ) async {
    tester.view.display.refreshRate = 120;
    addTearDown(tester.view.display.resetRefreshRate);
    await pumpShell(tester, desktop: false, mornye: false);
    ShellNavigationService.requestTab(ShellTab.library);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    const tick = Duration(microseconds: 8333);
    for (var i = 0; i < 7; i++) {
      await tester.pump(tick);
    }
    final start = tabOpacity(tester);
    await tester.pump(tick);
    final before = tabOpacity(tester);
    await tester.pump(tick * 4);
    expect(
      tabOpacity(tester) - before,
      inExclusiveRange(0, 2 * (before - start)),
    );
    await settle(tester);
    expect(tabOpacity(tester), 1);
  });

  testWidgets('a slow fade on a fast display shows the new destination', (
    tester,
  ) async {
    addTearDown(tester.view.display.resetRefreshRate);
    addTearDown(() => MotionPace.speed = 1);
    await pumpShell(tester, desktop: false, mornye: false);
    tester.view.display.refreshRate = 480;
    MotionPace.speed = 0.5;
    ShellNavigationService.requestTab(ShellTab.library);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 180));
    expect((tabOpacity(tester) * 255).round(), 1);
    await settle(tester);
  });

  for (final mornye in [false, true]) {
    testWidgets('a shared podcast feed opens its show on the open tab '
        '(${mornye ? 'Mornye' : 'Material'})', (tester) async {
      await pumpShell(
        tester,
        desktop: false,
        mornye: mornye,
        settings: _radioOff,
      );
      // The service keeps the link for a shell that starts later.
      addTearDown(ShareIntentService().consumePendingUrl);
      ShareIntentService().injectUrl('feed://example.com/show/rss');
      await settle(tester);
      await settle(tester);
      final show = tester.widget<PodcastShowScreen>(
        find.byType(PodcastShowScreen),
      );
      expect(show.feedUrl, 'http://example.com/show/rss');
      // Radio is off, so Home, the open tab, holds the page.
      expect(
        ShellNavigationService.homeTabNavigatorKey.currentState!.canPop(),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    });
  }

  for (final mornye in [false, true]) {
    testWidgets('shared text without a link is searched for '
        '(${mornye ? 'Mornye' : 'Material'})', (tester) async {
      await pumpShell(
        tester,
        desktop: false,
        mornye: mornye,
        settings: _radioOff,
      );
      ShareIntentService().handleSharedMedia([
        SharedMediaFile(path: 'Blue Song', type: SharedMediaType.text),
      ]);
      await settle(tester);
      await settle(tester);
      final field = tester.widget<EditableText>(
        find.byType(EditableText).hitTestable(),
      );
      expect(field.controller.text, 'Blue Song');
      expect(tester.takeException(), isNull);
    });
  }

  for (final profile in [false, true]) {
    testWidgets(
      'a hidden Settings tab ignores a held tap (profile: $profile)',
      (tester) async {
        await pumpShell(
          tester,
          desktop: false,
          mornye: false,
          settings: _radioOff,
        );
        ShellNavigationService.requestTab(ShellTab.settings);
        await settle(tester);
        await settle(tester);
        final target = profile
            ? find.byType(SettingsProfileCard)
            : find.text('Appearance');
        final hand = await tester.startGesture(
          tester.getCenter(target.hitTestable()),
        );
        await tester.pump(const Duration(milliseconds: 40));
        ShellNavigationService.requestTab(ShellTab.home);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 32));
        await hand.up();
        await settle(tester);
        await settle(tester);
        expect(find.byType(ProfilePage), findsNothing);
        expect(
          find.byType(SettingsPlacePage, skipOffstage: false),
          findsNothing,
        );
        expect(find.byType(HomeTab).hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('a hidden Settings tab ignores number shortcuts', (tester) async {
    await pumpShell(tester, desktop: true, mornye: false);
    ShellNavigationService.requestTab(ShellTab.settings);
    await settle(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
    await settle(tester);
    final page = tester.widget<SettingsPlacePage>(
      find.byType(SettingsPlacePage),
    );
    final place = page.route.place.value;
    ShellNavigationService.requestTab(ShellTab.home);
    await settle(tester);
    expect(find.byType(HomeTab).hitTestable(), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit6);
    await settle(tester);
    expect(page.route.place.value, place);
    ShellNavigationService.requestTab(ShellTab.settings);
    await settle(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit6);
    await settle(tester);
    expect(page.route.place.value, isNot(place));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a desktop style change keeps the page of the marked '
      'destination', (tester) async {
    final style = ValueNotifier(true);
    addTearDown(style.dispose);
    await pumpShell(tester, desktop: true, mornye: true, style: style);
    ShellNavigationService.requestTab(ShellTab.settings);
    await settle(tester);
    expect(find.byType(SettingsTab).hitTestable(), findsOneWidget);

    // Material builds its pager anew; it must open on Settings, not Home.
    style.value = false;
    await settle(tester);
    await settle(tester);
    expect(find.byType(SettingsTab).hitTestable(), findsOneWidget);
    expect(find.byType(HomeTab).hitTestable(), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('trying the Mornye style on a tablet and coming back returns '
      'to Settings', (tester) async {
    final style = ValueNotifier(false);
    addTearDown(style.dispose);
    await pumpShell(
      tester,
      desktop: false,
      mornye: false,
      style: style,
      size: _portraitTablet,
      // Material lists Settings only while Radio is off.
      settings: _radioOff,
    );
    ShellNavigationService.requestTab(ShellTab.settings);
    await settle(tester);
    expect(find.byType(SettingsTab).hitTestable(), findsOneWidget);

    // Mornye has no Settings destination, so Home shows meanwhile.
    style.value = true;
    await settle(tester);
    style.value = false;
    await settle(tester);
    await settle(tester);
    expect(find.byType(SettingsTab).hitTestable(), findsOneWidget);

    // A tab opened in between is where the person is; it stays.
    style.value = true;
    await settle(tester);
    ShellNavigationService.requestTab(ShellTab.library);
    await settle(tester);
    style.value = false;
    await settle(tester);
    await settle(tester);
    expect(find.byType(SettingsTab).hitTestable(), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final desktop in [true, false]) {
    final platform = desktop ? 'desktop' : 'phone';
    testWidgets('Material destinations fade through instead of sliding '
        '($platform)', (tester) async {
      await pumpShell(tester, desktop: desktop, mornye: false);
      expect(tabOpacity(tester), 1);

      ShellNavigationService.requestTab(ShellTab.library);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 32));
      // The page shown fades out first.
      expect(tabPage(tester), 0.0);
      final leaving = tabOpacity(tester);
      expect(leaving, inExclusiveRange(0, 1));
      await tester.pump(const Duration(milliseconds: 32));
      expect(tabPage(tester), 0.0);
      expect(tabOpacity(tester), lessThan(leaving));
      // Then the new page fades in.
      await tester.pump(const Duration(milliseconds: 60));
      expect(tabPage(tester), 1.0);
      final entering = tabOpacity(tester);
      expect(entering, lessThan(1));
      await tester.pump(const Duration(milliseconds: 32));
      expect(tabPage(tester), 1.0);
      expect(tabOpacity(tester), greaterThan(entering));
      await settle(tester);
      expect(tabPage(tester), 1.0);
      expect(tabOpacity(tester), 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('returning mid-exit restores the visible tab ($platform)', (
      tester,
    ) async {
      await pumpShell(tester, desktop: desktop, mornye: false);
      ShellNavigationService.requestTab(ShellTab.library);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      final dimmed = tabOpacity(tester);
      expect(dimmed, inExclusiveRange(0, 1));
      ShellNavigationService.requestTab(ShellTab.home);
      await tester.pump();
      expect(tabOpacity(tester), closeTo(dimmed, 0.001));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(tabPage(tester), 0);
        expect(tabOpacity(tester), greaterThan(dimmed));
      }
      await settle(tester);
      expect(tabOpacity(tester), 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a late first frame still shows the start of the incoming '
        'Material destination ($platform)', (tester) async {
      await pumpShell(tester, desktop: desktop, mornye: false);
      ShellNavigationService.requestTab(ShellTab.library);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tabPage(tester), 1.0);
      final first = tabOpacity(tester);
      // Building the destination took several frames. The next frame
      // should still be early in the entrance, with no blank in between.
      await tester.pump(const Duration(milliseconds: 150));
      final next = tabOpacity(tester);
      expect(next, inExclusiveRange(first, 0.65));
      await settle(tester);
      expect(tabOpacity(tester), 1);
      expect(tabPage(tester), 1.0);
    });

    testWidgets('no frame of a Material destination change is blank '
        '($platform)', (tester) async {
      await pumpShell(tester, desktop: desktop, mornye: false);
      ShellNavigationService.requestTab(ShellTab.library);
      await tester.pump();
      var arrived = false;
      for (var frame = 0; frame < 40 && !arrived; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        // The page leaving or the page arriving is always on screen.
        expect(tabOpacity(tester), greaterThan(0.02), reason: 'frame $frame');
        arrived = tabPage(tester) == 1.0 && tabOpacity(tester) == 1;
      }
      expect(arrived, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a destination change during the fade in fades out from '
        'where it is ($platform)', (tester) async {
      await pumpShell(tester, desktop: desktop, mornye: false);
      ShellNavigationService.requestTab(ShellTab.library);
      await tester.pump();
      // Past the fade out and partly into the fade in.
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 48));
      expect(tabPage(tester), 1.0);
      final shown = tabOpacity(tester);
      expect(shown, inExclusiveRange(0.05, 1));

      ShellNavigationService.requestTab(ShellTab.home);
      await tester.pump();
      // The page does not start again from nothing, nor jump yet.
      expect(tabPage(tester), 1.0);
      expect(tabOpacity(tester), closeTo(shown, 0.001));
      await tester.pump(const Duration(milliseconds: 16));
      expect(tabOpacity(tester), lessThan(shown));
      await settle(tester);
      expect(tabPage(tester), 0.0);
      expect(tabOpacity(tester), 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('reduced motion switches Material destinations at once '
        '($platform)', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await pumpShell(tester, desktop: desktop, mornye: false);

      ShellNavigationService.requestTab(ShellTab.library);
      await tester.pump();
      expect(tabPage(tester), 1.0);
      expect(tabOpacity(tester), 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('enabling reduced motion finishes a Material destination '
        'change in progress ($platform)', (tester) async {
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await pumpShell(tester, desktop: desktop, mornye: false);
      // First during the exit, then during the entrance.
      for (final (tab, page, delay) in [
        (ShellTab.library, 1.0, 32),
        (ShellTab.home, 0.0, 100),
      ]) {
        ShellNavigationService.requestTab(tab);
        await tester.pump();
        await tester.pump(Duration(milliseconds: delay));
        expect(tabOpacity(tester), inExclusiveRange(0, 1));
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        await tester.pump();
        await tester.pump();
        expect(tabPage(tester), page);
        expect(tabOpacity(tester), 1);
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
        await settle(tester);
      }
    });

    testWidgets('rapid Material destination changes settle on the last one '
        '($platform)', (tester) async {
      await pumpShell(tester, desktop: desktop, mornye: false);
      ShellNavigationService.requestTab(ShellTab.library);
      await settle(tester);
      final home = tester.state(find.byType(HomeTab, skipOffstage: false));
      final library = tester.state(find.byType(QueueTab, skipOffstage: false));
      // A phone opens Settings as a page, so the Store stands in for it.
      final other = desktop ? ShellTab.settings : ShellTab.repository;

      // Two requests in one frame, then one per frame mid-fade.
      ShellNavigationService.requestTab(other);
      ShellNavigationService.requestTab(ShellTab.home);
      await tester.pump();
      for (final tab in [ShellTab.library, other, ShellTab.home]) {
        ShellNavigationService.requestTab(tab);
        await tester.pump(const Duration(milliseconds: 16));
      }
      await settle(tester);

      expect(tabPage(tester), 0.0);
      expect(tabOpacity(tester), 1);
      // One page paints at rest; the others keep their state offstage.
      expect(find.byType(HomeTab), findsOneWidget);
      expect(find.byType(QueueTab), findsNothing);
      expect(
        tester.state(find.byType(HomeTab, skipOffstage: false)),
        same(home),
      );
      expect(
        tester.state(find.byType(QueueTab, skipOffstage: false)),
        same(library),
      );
      expect(tester.takeException(), isNull);
    });
  }

  for (final mornye in [true, false]) {
    final opens = mornye
        ? 'Mornye opens a page sheet once'
        : 'Material opens a page once';
    testWidgets('Settings on a phone: $opens', (tester) async {
      await pumpShell(tester, desktop: false, mornye: mornye);
      ShellNavigationService.requestTab(ShellTab.settings);
      await settle(tester);
      await settle(tester);
      if (mornye) {
        expect(find.byType(MornyePageSheetHeader), findsOneWidget);
        // A second request while the sheet is open does nothing.
        ShellNavigationService.requestTab(ShellTab.settings);
        await settle(tester);
        expect(find.byType(MornyePageSheetHeader), findsOneWidget);
        expect(find.byType(SettingsTab), findsOneWidget);
      } else {
        expect(find.byType(MornyePageSheetHeader), findsNothing);
        expect(find.byType(SettingsTab), findsOneWidget);
        expect(find.byType(HomeTab), findsNothing);
        // A second request while the page is open does nothing.
        ShellNavigationService.requestTab(ShellTab.settings);
        await settle(tester);
        expect(find.byType(SettingsTab), findsOneWidget);
        // Back returns to Home, whose tab never changed.
        Navigator.of(tester.element(find.byType(SettingsTab))).pop();
        await settle(tester);
        expect(find.byType(SettingsTab), findsNothing);
        expect(find.byType(HomeTab).hitTestable(), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a Material phone opens Settings from Home, not the bar', (
    tester,
  ) async {
    await pumpShell(tester, desktop: false, mornye: false);
    final bar = find.byType(FloatingNavigationBar);
    expect(bar, findsOneWidget);
    expect(find.byType(ExpressiveNavigationRail), findsNothing);
    expect(
      find.descendant(of: bar, matching: findByTooltip('Settings')),
      findsNothing,
    );
    expect(
      tester
          .widget<FloatingNavigationBar>(bar)
          .destinations
          .map((d) => d.label),
      // Radio is in the bar unless it is switched off.
      ['Home', 'Library', 'Radio', 'Repo', 'Search'],
    );
    await tester.tap(find.byType(HomeProfileButton));
    await settle(tester);
    await settle(tester);
    expect(find.byType(SettingsTab).hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a fading Home ignores taps on its profile button', (
    tester,
  ) async {
    await pumpShell(
      tester,
      desktop: false,
      mornye: false,
      motionTier: MaterialMotionTier.low,
    );
    final profile = find.byType(HomeProfileButton);
    final settings = find.semantics.byPredicate(
      (node) => node.tooltip == 'Settings',
    );
    expect(profile.hitTestable(), findsOneWidget);
    expect(settings, findsOne);
    final target = tester.getCenter(profile);
    ShellNavigationService.requestTab(ShellTab.library);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 32));
    // Home is still painted after Library has been selected.
    expect(tabPage(tester), 0);
    expect(settings, findsNothing);
    await tester.tapAt(target);
    await settle(tester);
    await settle(tester);
    expect(find.byType(SettingsTab), findsNothing);
    expect(tabPage(tester), 1);

    ShellNavigationService.requestTab(ShellTab.home);
    await settle(tester);
    expect(profile.hitTestable(), findsOneWidget);
    expect(settings, findsOne);
  });

  testWidgets('the floating bar labels only the selected destination', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpShell(
      tester,
      desktop: false,
      mornye: false,
      settings: const AppSettings(
        searchProvider: 'example',
        hasSearchedBefore: true,
        showRadioTab: true,
      ),
    );
    final bar = find.byType(FloatingNavigationBar);
    Finder label(String text) =>
        find.descendant(of: bar, matching: find.text(text));
    final labels = tester
        .widget<FloatingNavigationBar>(bar)
        .destinations
        .map((d) => d.label)
        .toList();
    expect(labels, hasLength(5));
    for (final (index, text) in labels.indexed) {
      expect(label(text), index == 0 ? findsOneWidget : findsNothing);
      // Every destination keeps its tooltip and a 48 dp target.
      final target = find.descendant(of: bar, matching: findByTooltip(text));
      expect(target, findsOneWidget);
      expect(tester.getSize(target).width, greaterThanOrEqualTo(48));
      expect(tester.getSize(target).height, greaterThanOrEqualTo(48));
    }
    expect(
      tester.getSemantics(
        find.descendant(of: bar, matching: findByTooltip('Library')),
      ),
      isSemantics(label: 'Library', isButton: true, isSelected: false),
    );

    ShellNavigationService.requestTab(ShellTab.library);
    await settle(tester);
    expect(label('Home'), findsNothing);
    expect(label('Library'), findsOneWidget);
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('the floating bar fits five destinations on a 360 dp phone at '
      'text scale 1.3', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpShell(
      tester,
      desktop: false,
      mornye: false,
      size: const Size(360, 760),
      settings: const AppSettings(
        searchProvider: 'example',
        hasSearchedBefore: true,
        showRadioTab: true,
      ),
    );
    final bar = find.byType(FloatingNavigationBar);
    expect(tester.getSize(bar), const Size(336, 64));
    for (final tab in [ShellTab.library, ShellTab.repository, ShellTab.home]) {
      ShellNavigationService.requestTab(tab);
      await settle(tester);
      expect(tester.takeException(), isNull);
    }
  });

  for (final lowEnd in [false, true]) {
    testWidgets(
      'Material player scaling follows the device policy (lowEnd $lowEnd)',
      (tester) async {
        await pumpShell(tester, desktop: false, mornye: false, lowEnd: lowEnd);
        final shell = tester.widget<PlayerUnderlay>(
          find.byType(PlayerUnderlay),
        );
        expect(shell.enabled, isFalse);
        expect(
          shell.motionFilterQuality,
          !lowEnd && defaultTargetPlatform == TargetPlatform.android
              ? FilterQuality.low
              : null,
        );
      },
      variant: TargetPlatformVariant({
        TargetPlatform.android,
        TargetPlatform.iOS,
      }),
    );
  }

  testWidgets('a Mornye phone keeps its own bar', (tester) async {
    await pumpShell(tester, desktop: false, mornye: true);
    final shell = tester.widget<PlayerUnderlay>(find.byType(PlayerUnderlay));
    expect(shell.enabled, isTrue);
    expect(shell.motionFilterQuality, isNull);
    expect(find.byType(MornyeBottomBar), findsOneWidget);
    expect(find.byType(FloatingNavigationBar), findsNothing);
    expect(find.byType(FloatingChrome), findsNothing);
    expect(
      find.descendant(
        of: find.byType(MornyeBottomBar),
        matching: find.text('Library'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'rapid Mornye tab returns keep the player and badges live on a low-end phone',
    (tester) async {
      final items = StreamController<MediaItem?>.broadcast();
      addTearDown(items.close);
      await pumpShell(
        tester,
        desktop: false,
        mornye: true,
        lowEnd: true,
        items: items.stream,
      );
      final builds = await pushProbeInLibrary(tester);
      final before = shellAndPages(tester);
      final initialBuilds = builds.single;
      Iterable<SnapshotWidget> pictures() => tester
          .widgetList<SnapshotWidget>(
            find.byType(SnapshotWidget, skipOffstage: false),
          )
          .where((widget) => widget.controller.allowSnapshotting);
      for (var i = 0; i < 6; i++) {
        ShellNavigationService.requestTab(
          i.isEven ? ShellTab.library : ShellTab.home,
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 32));
        expect(pictures(), hasLength(1));
        items.add(
          MediaItem(id: 'track-$i', title: 'Playing $i', artist: 'Artist'),
        );
        queue.setQueued(i + 1);
        if (i == 2) {
          tester.binding.handleMemoryPressure();
          expect(pictures(), isEmpty);
        }
        await tester.pump(const Duration(milliseconds: 16));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await settle(tester);
      expect(pictures(), isEmpty);
      // Search preloads a second HomeTab. Check the selected navigator.
      expect(
        ShellNavigationService.activeTabNavigator(),
        same(ShellNavigationService.homeTabNavigatorKey.currentState),
      );
      expect(find.text('6'), findsWidgets);
      expect(
        find.descendant(
          of: find.byType(MiniPlayer),
          matching: find.text('Playing 5'),
        ),
        findsWidgets,
      );
      expect(builds.single, initialBuilds);
      expectSameInstances(before, shellAndPages(tester));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a low-end phone skips bar blur until it is requested', (
    tester,
  ) async {
    await pumpShell(tester, desktop: false, mornye: true, lowEnd: true);
    final bar = find.byType(MornyeBottomBar);
    final filters = find.descendant(
      of: bar,
      matching: find.byType(BackdropFilter),
    );
    expect(bar, findsOneWidget);
    expect(filters, findsNothing);
    final settings = ProviderScope.containerOf(
      tester.element(bar),
    ).read(settingsProvider.notifier);
    settings.setForceBackdropBlur(true);
    await settle(tester);
    expect(filters, findsWidgets);
    settings.setForceBackdropBlur(false);
    await settle(tester);
    expect(filters, findsNothing);
  });

  final clippedShell = find.byWidgetPredicate(
    (widget) =>
        widget is ClipRect && widget.clipper is MornyeSheetBackdropClipper,
  );

  testWidgets('the Settings sheet clips only the shell it covers as it moves', (
    tester,
  ) async {
    await pumpShell(tester, desktop: false, mornye: true);
    tester.view.padding = const FakeViewPadding(top: 44);
    await tester.pump();
    final home = ShellNavigationService.activeTabNavigator();
    expect(home, isNotNull);
    expect(clippedShell, findsNothing);
    ShellNavigationService.requestTab(ShellTab.settings);
    await tester.pump();
    final clip = tester.widget<ClipRect>(clippedShell);
    final size = tester.getSize(clippedShell);
    Rect visibleArea() => clip.clipper!.getClip(size);
    expect(visibleArea(), Offset.zero & size);
    for (var i = 0; i < 9; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final opening = visibleArea();
    expect(opening.height, inExclusiveRange(size.height / 4, size.height));
    await settle(tester);
    await settle(tester);
    expect(clip.clipBehavior, Clip.hardEdge);
    final visible = visibleArea();
    final sheet = find
        .ancestor(
          of: find.byType(MornyePageSheetHeader),
          matching: find.byType(ClipRSuperellipse),
        )
        .last;
    final corners = tester.widget<ClipRSuperellipse>(sheet).borderRadius;
    final radius = corners.resolve(TextDirection.ltr).topLeft.y;
    expect(visible.width, size.width);
    expect(
      visible.bottom,
      greaterThanOrEqualTo(tester.getTopLeft(sheet).dy + radius),
    );
    expect(visible.bottom, lessThan(size.height / 4));

    final list = find
        .descendant(
          of: find.byType(SettingsTab),
          matching: find.byType(CustomScrollView),
        )
        .first;
    final drag = await tester.startGesture(tester.getCenter(list));
    await drag.moveBy(const Offset(0, 25));
    await drag.moveBy(const Offset(0, 60));
    await tester.pump();
    expect(visibleArea().height, greaterThan(visible.height));
    expect(
      visibleArea().bottom,
      closeTo(tester.getTopLeft(sheet).dy + radius, 0.01),
    );
    await tester.pump(const Duration(milliseconds: 150));
    await drag.up();
    await settle(tester);
    await settle(tester);
    expect(clippedShell, findsOneWidget);
    expect(visibleArea(), visible);

    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(clippedShell, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 16));
    expect(visibleArea().height, greaterThan(visible.height));
    await settle(tester);
    expect(clippedShell, findsNothing);
    expect(find.byType(SettingsTab), findsNothing);
    expect(ShellNavigationService.activeTabNavigator(), same(home));
  });

  testWidgets('a Settings sheet with reduced motion restores the whole shell', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pumpShell(tester, desktop: false, mornye: true);
    ShellNavigationService.requestTab(ShellTab.settings);
    await tester.pump();
    expect(clippedShell, findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(clippedShell, findsNothing);
  });

  testWidgets('Mornye keeps Settings behind the profile button without Radio', (
    tester,
  ) async {
    await pumpShell(tester, desktop: false, mornye: true, settings: _radioOff);
    expect(
      find.descendant(
        of: find.byType(MornyeTabBar),
        matching: find.text('Settings'),
      ),
      findsNothing,
    );
    expect(find.byType(HomeProfileButton).hitTestable(), findsOneWidget);
  });

  for (final (device, size) in [('phone', null), ('tablet', _portraitTablet)]) {
    testWidgets(
      'the Radio tab takes the place of Settings on a Material $device '
      'and gives it back',
      (tester) async {
        await pumpShell(
          tester,
          desktop: false,
          mornye: false,
          size: size,
          settings: _radioOff,
        );
        // The floating bar names every destination in a tooltip.
        final bar = find.byType(FloatingNavigationBar);
        Finder destination(String label) =>
            find.descendant(of: bar, matching: findByTooltip(label));
        final settings = ProviderScope.containerOf(
          tester.element(find.byType(MainShell)),
        ).read(settingsProvider.notifier);
        // Switched off: Settings is in the bar and Home has no profile button.
        expect(destination('Settings'), findsOneWidget);
        expect(destination('Radio'), findsNothing);
        expect(find.byType(HomeProfileButton), findsNothing);
        ShellNavigationService.requestTab(ShellTab.settings);
        await settle(tester);
        expect(find.byType(SettingsTab).hitTestable(), findsOneWidget);

        // Switched on from Settings: its tab is gone, so Home shows meanwhile.
        settings.setShowRadioTab(true);
        await settle(tester);
        await settle(tester);
        expect(destination('Settings'), findsNothing);
        expect(destination('Radio'), findsOneWidget);
        expect(find.byType(HomeTab).hitTestable(), findsOneWidget);
        expect(find.byType(HomeProfileButton), findsOneWidget);
        // Settings now opens as a page, once.
        ShellNavigationService.requestTab(ShellTab.settings);
        await settle(tester);
        ShellNavigationService.requestTab(ShellTab.settings);
        await settle(tester);
        expect(find.byType(SettingsTab).hitTestable(), findsOneWidget);
        expect(find.byType(HomeTab).hitTestable(), findsNothing);
        Navigator.of(tester.element(find.byType(SettingsTab))).pop();
        await settle(tester);

        // Switched off again without leaving Home: back on the Settings tab.
        settings.setShowRadioTab(false);
        await settle(tester);
        await settle(tester);
        expect(destination('Radio'), findsNothing);
        expect(find.byType(SettingsTab).hitTestable(), findsOneWidget);
        expect(find.byType(HomeProfileButton), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final (device, size) in [('phone', null), ('tablet', _portraitTablet)]) {
    testWidgets('a Settings category covers the bar on a Material $device', (
      tester,
    ) async {
      await pumpShell(
        tester,
        desktop: false,
        mornye: false,
        size: size,
        settings: _radioOff,
      );
      final bar = find.byType(FloatingNavigationBar).hitTestable();
      ShellNavigationService.requestTab(ShellTab.settings);
      await settle(tester);
      expect(bar, findsOneWidget);

      final category = find
          .descendant(
            of: find.byType(SettingsTab),
            matching: find.text('Appearance'),
          )
          .hitTestable();
      await tester.tap(category);
      await settle(tester);
      await settle(tester);
      expect(find.byType(SettingsPlacePage).hitTestable(), findsOneWidget);
      expect(bar, findsNothing);

      await tester.binding.handlePopRoute();
      await settle(tester);
      await settle(tester);
      expect(find.byType(SettingsPlacePage), findsNothing);
      expect(category, findsOneWidget);
      expect(bar, findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final (device, size) in [('phone', null), ('tablet', _portraitTablet)]) {
    testWidgets(
      'a tab opened on purpose stays when Radio goes away ($device)',
      (tester) async {
        await pumpShell(tester, desktop: false, mornye: false, size: size);
        final settings = ProviderScope.containerOf(
          tester.element(find.byType(MainShell)),
        ).read(settingsProvider.notifier);
        settings.setShowRadioTab(true);
        await settle(tester);
        // On a phone Radio adds a page past the old last one.
        ShellNavigationService.requestTab(ShellTab.search);
        await settle(tester);
        final search = ShellNavigationService.activeTabNavigator();
        expect(search, isNotNull);
        expect(
          search,
          same(ShellNavigationService.searchTabNavigatorKey.currentState),
        );

        settings.setShowRadioTab(false);
        await settle(tester);
        await settle(tester);
        expect(ShellNavigationService.activeTabNavigator(), same(search));
        expect(find.byType(SettingsTab).hitTestable(), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  /// The widget [type]'s state built last; a new instance means its state
  /// built again.
  Widget builtBy(WidgetTester tester, Type type) {
    late Widget child;
    tester
        .element(find.byType(type, skipOffstage: false).first)
        .visitChildElements((element) => child = element.widget);
    return child;
  }

  for (final desktop in [true, false]) {
    for (final mornye in [false, true]) {
      testWidgets('a switch of tab builds neither Home nor Library again '
          '(${desktop ? 'desktop' : 'phone'}, '
          '${mornye ? 'Mornye' : 'Material'})', (tester) async {
        await pumpShell(tester, desktop: desktop, mornye: mornye);
        ShellNavigationService.requestTab(ShellTab.library);
        await settle(tester);
        ShellNavigationService.requestTab(ShellTab.home);
        await settle(tester);
        final home = builtBy(tester, HomeTab);
        final library = builtBy(tester, QueueTab);

        for (final tab in [
          ShellTab.library,
          ShellTab.settings,
          ShellTab.home,
        ]) {
          ShellNavigationService.requestTab(tab);
          await settle(tester);
        }

        expect(builtBy(tester, HomeTab), same(home));
        expect(builtBy(tester, QueueTab), same(library));
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('desktop Material width changes rebuild neither Home nor a '
      'hidden Library', (tester) async {
    await pumpShell(tester, desktop: true, mornye: false);
    ShellNavigationService.requestTab(ShellTab.library);
    await settle(tester);
    ShellNavigationService.requestTab(ShellTab.home);
    await settle(tester);
    final home = builtBy(tester, HomeTab);
    final library = builtBy(tester, QueueTab);
    Size librarySize() => MediaQuery.sizeOf(
      tester.element(find.byType(QueueTab, skipOffstage: false).first),
    );
    final hiddenSize = librarySize();

    // Width-only frames, as in a live edge drag or the rail expanding.
    for (var frame = 1; frame <= 10; frame++) {
      tester.view.physicalSize = Size(1280.0 + frame * 12, 800);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await settle(tester);
    expect(builtBy(tester, HomeTab), same(home));
    expect(builtBy(tester, QueueTab), same(library));

    // Home follows a height change; the hidden Library keeps its size.
    tester.view.physicalSize = const Size(1400, 760);
    await settle(tester);
    expect(builtBy(tester, HomeTab), isNot(same(home)));
    expect(builtBy(tester, QueueTab), same(library));
    expect(librarySize(), hiddenSize);

    // Library takes the new size when it shows again.
    ShellNavigationService.requestTab(ShellTab.library);
    await settle(tester);
    expect(librarySize(), isNot(hiddenSize));
    expect(
      librarySize().height,
      MediaQuery.sizeOf(
        tester.element(find.byType(HomeTab, skipOffstage: false).first),
      ).height,
    );
    expect(tester.takeException(), isNull);
  });

  for (final shift in [false, true]) {
    testWidgets('a computer\'s ${shift ? 'Shift+Tab' : 'Tab'} passes over the '
        'Material tabs not shown', (tester) async {
      await pumpShell(tester, desktop: true, mornye: false);
      // Home stays built, kept alive, behind the Library.
      ShellNavigationService.requestTab(ShellTab.library);
      await settle(tester);
      final home = find.byType(HomeTab, skipOffstage: false);
      expect(home, findsOneWidget);
      final window = Offset.zero & tester.view.physicalSize;

      for (var i = 0; i < 80; i++) {
        if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
        await tester.pump();
        final focus = FocusManager.instance.primaryFocus!;
        expect(
          focus.context!.findAncestorWidgetOfExactType<HomeTab>(),
          isNull,
          reason: 'press ${i + 1} reached the hidden Home: $focus',
        );
        expect(window.contains(focus.rect.center), isTrue, reason: '$focus');
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a Material rail playlist link fades in like a destination', (
    tester,
  ) async {
    await pumpShell(tester, desktop: true, mornye: false);
    ShellNavigationService.requestTab(ShellTab.library);
    await settle(tester);
    expect(tabOpacity(tester), 1);

    tester
        .widget<DesktopShellLayout>(find.byType(DesktopShellLayout))
        .onOpenLibraryLink!(DesktopSidebarLink.allPlaylistsId);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(desktopSidebarLink.value, DesktopSidebarLink.allPlaylistsId);
    expect(tabOpacity(tester), inExclusiveRange(0, 1));
    await settle(tester);
    expect(tabOpacity(tester), 1);
    expect(tester.takeException(), isNull);
  });

  for (final mornye in [false, true]) {
    testWidgets('a phone turned into a tablet swaps the bar for a '
        'tablet\'s own (${mornye ? 'Mornye' : 'Material'})', (tester) async {
      await pumpShell(tester, desktop: false, mornye: mornye);
      unawaited(
        ShellNavigationService.homeTabNavigatorKey.currentState!.push(
          MaterialPageRoute<void>(builder: (_) => _ProbePage([0])),
        ),
      );
      await settle(tester);
      final probe = tester.element(find.byType(_ProbePage));
      final bar = find.byType(mornye ? MornyeBottomBar : FloatingNavigationBar);
      expect(bar, findsOneWidget);
      expect(find.byType(ExpressiveNavigationRail), findsNothing);

      // Past both styles' tablet breakpoints.
      tester.view.physicalSize = const Size(1500, 1000);
      await settle(tester);

      expect(
        find.byType(mornye ? MornyeTabletTabBar : TabletNavigationBar),
        findsOneWidget,
      );
      expect(bar, findsNothing);
      // The tab pages moved with the tab view instead of starting over.
      expect(tester.element(find.byType(_ProbePage)), same(probe));
      expect(tester.takeException(), isNull);
    });
  }

  // Material floats its shapes centred at most 560 dp wide in any window,
  // beside the rail over the pane alone: a tablet, a landscape phone, and a
  // tablet whose Interface size gives it the phone arrangement.
  for (final (device, size) in [
    ('phone', null),
    ('portrait tablet', _portraitTablet),
    ('landscape tablet', _landscapeTablet),
    ('landscape phone', _landscapePhone),
    ('scaled tablet', _scaledTablet),
  ]) {
    for (final blur in [false, true]) {
      testWidgets('the floating chrome keeps the app scheme on song change '
          '($device, blur: $blur)', (tester) async {
        PlayerArtworkTheme.debugPalette = _Palette({
          '/covers/a.jpg': ColorScheme.fromSeed(
            seedColor: Colors.teal,
            brightness: Brightness.dark,
          ),
        });
        addTearDown(() => PlayerArtworkTheme.debugPalette = null);
        final items = StreamController<MediaItem?>.broadcast();
        addTearDown(items.close);
        await pumpShell(
          tester,
          desktop: false,
          mornye: false,
          size: size,
          items: items.stream,
          settings: AppSettings(
            searchProvider: 'example',
            hasSearchedBefore: true,
            forceBackdropBlur: blur,
          ),
        );
        items.add(
          MediaItem(
            id: 'a',
            title: 'Song a',
            artist: 'Artist',
            duration: const Duration(minutes: 3),
            artUri: Uri.file('/covers/a.jpg'),
          ),
        );
        await settle(tester);
        final window = size ?? const Size(430, 932);
        final rail = size == _landscapeTablet || size == _landscapePhone;
        final app = Theme.of(
          tester.element(find.byType(MainShell)),
        ).colorScheme;
        final bar = find.byType(FloatingNavigationBar);
        final mini = find.byType(MiniPlayer);
        expect(bar, rail ? findsNothing : findsOneWidget);
        expect(
          find.byType(TabletNavigationBar),
          size == _landscapeTablet ? findsOneWidget : findsNothing,
        );
        expect(
          find.byType(ExpressiveNavigationRail),
          size == _landscapePhone ? findsOneWidget : findsNothing,
        );
        expect(
          find.ancestor(of: mini, matching: find.byType(PlayerArtworkTheme)),
          findsNothing,
        );
        for (final part in [if (!rail) bar, mini]) {
          expect(Theme.of(tester.element(part)).colorScheme, app);
          final surface = find.descendant(
            of: part,
            matching: find.byType(FloatingChromeSurface),
          );
          expect(surface, findsOneWidget);
          final fill = tester
              .widget<ColoredBox>(
                find
                    .descendant(of: surface, matching: find.byType(ColoredBox))
                    .first,
              )
              .color;
          expect(
            fill,
            blur
                ? app.surfaceContainerHigh.withValues(
                    alpha: FloatingChromeSurface.frostedOpacity,
                  )
                : app.surfaceContainerHigh,
          );
        }
        // Frosted shapes need the page behind them, so the scrim follows.
        expect(
          tester.widget<FloatingChrome>(find.byType(FloatingChrome)).blur,
          blur,
        );
        expect(FloatingChromeSurface.frostedOpacity, lessThan(0.8));
        // The shapes span the phone less 12 dp a side; in a wider pane they
        // are 560 dp wide, centred in the space beside the rail. An upright
        // tablet lays them on one row.
        final card = tester.getRect(
          find.descendant(
            of: mini,
            matching: find.byType(FloatingChromeSurface),
          ),
        );
        // A phone's rail keeps its divider.
        final divider = size == _landscapePhone ? 1.0 : 0.0;
        final paneLeft = rail ? ExpressiveNavigationRail.width + divider : 0.0;
        final paneWidth = window.width - paneLeft;
        // Messages can read where the shapes sit.
        final frame = tester.widget<FloatingChromeFrame>(
          find.byType(FloatingChromeFrame),
        );
        expect(frame.start, paneLeft);
        expect(frame.maxWidth, 560 + 24);
        expect(card.height, 64);
        final oneRow = size == _portraitTablet;
        if (!oneRow) expect(card.center.dx, paneLeft + paneWidth / 2);
        if (oneRow) {
          expect(card.right, window.width - FloatingChromeRow.margin);
        } else if (size == null) {
          expect(card.left, FloatingChrome.sideMargin);
        } else {
          expect(card.width, 560);
        }
        if (rail) {
          expect(card.bottom, window.height - FloatingChrome.bottomMargin);
          // A tablet's bar floats beside the page with nothing between.
          expect(
            find.descendant(
              of: find.byType(MainShell),
              matching: find.byType(VerticalDivider),
            ),
            size == _landscapePhone ? findsOneWidget : findsNothing,
          );
        } else if (oneRow) {
          final stadium = tester.getRect(bar);
          expect(stadium.left, FloatingChromeRow.margin);
          expect(card.left - stadium.right, FloatingChrome.gap);
          expect(stadium.top, card.top);
          expect(stadium.bottom, card.bottom);
          expect(stadium.bottom, window.height - FloatingChrome.bottomMargin);
        } else {
          // Two shapes of one width with an 8 dp gap between them.
          final stadium = tester.getRect(bar);
          expect(stadium.height, FloatingNavigationBar.height);
          expect(stadium.top - card.bottom, FloatingChrome.gap);
          expect(stadium.left, card.left);
          expect(stadium.width, card.width);
          expect(stadium.bottom, window.height - FloatingChrome.bottomMargin);
        }
        expect(tester.takeException(), isNull);
      });
    }
  }

  // A landscape tablet keeps Mornye's compact tab bar at a larger Interface
  // size; at 1.3 it is 820 dp, under the expanded breakpoint. A window that
  // narrow at the default size keeps the full bar.
  for (final userScale in [null, 1.3]) {
    testWidgets('a Mornye tab bar keeps its width at Interface size '
        '${userScale ?? 1}', (tester) async {
      await pumpShell(
        tester,
        desktop: false,
        mornye: true,
        size: _scaledTablet,
        userScale: userScale,
      );
      final bar = tester.getRect(find.byType(MornyeBottomBar));
      if (userScale == null) {
        expect(bar.width, greaterThan(600));
      } else {
        expect(bar.width, 600);
        expect(bar.center.dx, _scaledTablet.width / 2);
      }
      expect(tester.takeException(), isNull);
    });
  }

  // A narrow bar, such as a 360 dp phone at an Interface size of 1.3, shows
  // a chosen label whole or not at all, decided from its own width.
  for (final locale in [const Locale('en'), const Locale('id')]) {
    for (final width in [277.0, 302.0, 430.0]) {
      testWidgets('a floating bar label is never cut ($locale, $width dp)', (
        tester,
      ) async {
        await pumpShell(
          tester,
          desktop: false,
          mornye: false,
          size: Size(width, 700),
          locale: locale,
          settings: const AppSettings(
            searchProvider: 'example',
            hasSearchedBefore: true,
            showRadioTab: true,
          ),
        );
        final bar = find.byType(FloatingNavigationBar);
        final count = tester
            .widget<FloatingNavigationBar>(bar)
            .destinations
            .length;
        final shown = <int>[];
        for (var index = 0; index < count; index++) {
          tester
              .widget<FloatingNavigationBar>(bar)
              .onDestinationSelected(index);
          await settle(tester);
          final labels = find.descendant(of: bar, matching: find.byType(Text));
          for (final label in labels.evaluate()) {
            final paragraph = label.renderObject! as RenderParagraph;
            expect(paragraph.didExceedMaxLines, isFalse, reason: '$index');
          }
          if (labels.evaluate().isNotEmpty) shown.add(index);
          // The chosen pill keeps its fill with or without its label.
          final pill = find.descendant(
            of: bar,
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is DecoratedBox &&
                  widget.decoration is ShapeDecoration &&
                  (widget.decoration as ShapeDecoration).shape is StadiumBorder,
            ),
          );
          expect(tester.getSize(pill.first).width, greaterThanOrEqualTo(40));
        }
        // A phone at its own size still names every destination.
        if (width == 430) expect(shown, hasLength(count));
        expect(tester.takeException(), isNull);
      });
    }
  }

  // A Material sheet opens over the floating chrome and dims it; a page it
  // opens lands in the tab, and Back closes the sheet before the page.
  for (final (device, size) in [
    ('phone', null),
    ('portrait tablet', _portraitTablet),
    ('landscape tablet', _landscapeTablet),
  ]) {
    testWidgets('a sheet from a tab page covers the floating chrome '
        '($device)', (tester) async {
      final items = StreamController<MediaItem?>.broadcast();
      addTearDown(items.close);
      await pumpShell(
        tester,
        desktop: false,
        mornye: false,
        size: size,
        items: items.stream,
      );
      items.add(
        const MediaItem(
          id: 'a',
          title: 'Song a',
          artist: 'Artist',
          duration: Duration(minutes: 3),
        ),
      );
      await settle(tester);
      final tab = ShellNavigationService.homeTabNavigatorKey.currentState!;
      unawaited(
        tab.push(MaterialPageRoute<void>(builder: (_) => _ProbePage([0]))),
      );
      await settle(tester);
      final page = tester.element(find.byType(_ProbePage));
      final card = find.descendant(
        of: find.byType(MiniPlayer),
        matching: find.byType(FloatingChromeSurface),
      );
      final chrome = [
        card,
        if (size != _landscapeTablet) find.byType(FloatingNavigationBar),
      ];
      for (final part in chrome) {
        expect(part.hitTestable(), findsOneWidget);
      }

      Future<void> openSheet() async {
        unawaited(
          showAppBottomSheet<void>(
            context: page,
            title: 'Sort by',
            // As a song sheet's go-to actions do: the helper closes the
            // sheet and opens the page in the tab.
            builder: (sheetContext) => TextButton(
              onPressed: () => pushViaPreferredNavigator(
                sheetContext,
                (_) => const Text('detail page'),
              ),
              child: const Text('Open'),
            ),
          ),
        );
        await settle(tester);
      }

      await openSheet();
      final sheet = find.byType(BottomSheet);
      expect(
        ModalRoute.of(tester.element(sheet))!.navigator,
        same(Navigator.of(page, rootNavigator: true)),
      );
      // Its scrim lies over the card and the bar, which take no taps.
      final route = ModalRoute.of(tester.element(sheet))!;
      final scrim = find.byWidgetPredicate(
        (widget) =>
            widget is ModalBarrier &&
            widget.semanticsLabel == route.barrierLabel,
      );
      expect(scrim, findsOneWidget);
      expect(route.barrierColor?.a, greaterThan(0));
      for (final part in chrome) {
        expect(tester.getRect(scrim).contains(tester.getCenter(part)), isTrue);
        expect(part.hitTestable(), findsNothing);
      }

      // Back closes the sheet, not the page under it.
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(sheet, findsNothing);
      expect(find.byType(_ProbePage), findsOneWidget);

      // A page the sheet opens lands in the tab, under the chrome.
      await openSheet();
      await tester.tap(find.text('Open'));
      await settle(tester);
      final detail = find.text('detail page');
      expect(ModalRoute.of(tester.element(detail))!.navigator, same(tab));
      for (final part in chrome) {
        expect(part.hitTestable(), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a Mornye sheet from a tab page stays in the tab', (
    tester,
  ) async {
    await pumpShell(tester, desktop: false, mornye: true);
    final tab = ShellNavigationService.homeTabNavigatorKey.currentState!;
    unawaited(
      tab.push(MaterialPageRoute<void>(builder: (_) => _ProbePage([0]))),
    );
    await settle(tester);
    unawaited(
      showAppBottomSheet<void>(
        context: tester.element(find.byType(_ProbePage)),
        builder: (_) => const Text('sheet'),
      ),
    );
    await settle(tester);
    expect(
      ModalRoute.of(tester.element(find.text('sheet')))!.navigator,
      same(tab),
    );
    expect(tester.takeException(), isNull);
  });

  // The selection bar takes a tablet chrome's place, past the rail and as
  // wide; on a computer it rests above the player bar.
  for (final (device, size, desktop) in [
    ('portrait tablet', _portraitTablet, false),
    ('landscape tablet', _landscapeTablet, false),
    ('computer', const Size(1280, 800), true),
  ]) {
    testWidgets('a selection bar sits where the $device chrome does', (
      tester,
    ) async {
      final items = StreamController<MediaItem?>.broadcast();
      addTearDown(items.close);
      await pumpShell(
        tester,
        desktop: desktop,
        mornye: false,
        size: size,
        items: items.stream,
      );
      items.add(
        const MediaItem(
          id: 'a',
          title: 'Song a',
          artist: 'Artist',
          duration: Duration(minutes: 3),
        ),
      );
      await settle(tester);
      final page = tester.element(find.byType(HomeTab));
      final overlay = SelectionOverlayController();
      overlay.show(
        page,
        (_) => SelectionBottomBar(
          selectedCount: 1,
          allSelected: false,
          onClose: () {},
          onToggleSelectAll: () {},
          bottomPadding: 0,
          children: [
            SelectionActionButton(
              icon: Icons.download_rounded,
              label: 'Download',
              onPressed: () {},
              colorScheme: Theme.of(page).colorScheme,
            ),
          ],
        ),
      );
      await settle(tester);
      final bar = tester.getRect(
        find.descendant(
          of: find.byType(SelectionBottomBar),
          // A computer floats one line.
          matching: desktop
              ? find.byKey(const ValueKey('desktop-selection-toolbar'))
              : find.byType(FloatingChromeSurface),
        ),
      );
      if (desktop) {
        final player = find.byKey(const ValueKey('desktop-player-island'));
        expect(bar.bottom, tester.getRect(player).top - 12);
        expect(player.hitTestable(), findsOneWidget);
        // A message floats above both.
        showAppSnackBar(page, content: const Text('a message'));
        await settle(tester);
        expect(
          tester.getRect(find.text('a message')).bottom,
          lessThan(bar.top),
        );
      } else {
        final card = tester.getRect(
          find.descendant(
            of: find.byType(MiniPlayer),
            matching: find.byType(FloatingChromeSurface),
          ),
        );
        if (size == _portraitTablet) {
          // It takes the place of the whole row, in the middle of it.
          expect(bar.width, 560);
          expect(bar.center.dx, _portraitTablet.width / 2);
          expect(
            bar.bottom,
            _portraitTablet.height - FloatingChrome.bottomMargin,
          );
        } else {
          expect(bar.left, card.left);
          expect(bar.right, card.right);
        }
        if (size == _landscapeTablet) {
          final beside = find.byType(TabletNavigationBar);
          expect(bar.left, greaterThan(tester.getRect(beside).right));
        }
      }
      overlay.hide(animate: false);
      await settle(tester);
      expect(tester.takeException(), isNull);
    });
  }
}

/// A portrait tablet: the bar, not the rail, and Settings as a destination.
const _portraitTablet = Size(800, 1280);

/// The shell's usual test settings with the Radio tab switched off.
const _radioOff = AppSettings(
  searchProvider: 'example',
  hasSearchedBefore: true,
  showRadioTab: false,
);

/// A landscape tablet: the bar beside the page, the mini player over it.
const _landscapeTablet = Size(1280, 800);

/// A landscape phone: the phone arrangement with the rail.
const _landscapePhone = Size(915, 411);

/// A landscape tablet at an Interface size of 1.3 over its own 1.2: the
/// phone arrangement in a window wider than the chrome.
const _scaledTablet = Size(820, 513);

/// Answers each cover's scheme at once, without decoding an image.
class _Palette extends PlayerArtworkPalette {
  const _Palette(this.schemes);

  final Map<String, ColorScheme> schemes;

  @override
  ColorScheme? peek(String source, Brightness brightness) => schemes[source];

  @override
  Future<ColorScheme?> resolve(String source, Brightness brightness) =>
      Future.value(schemes[source]);
}

class _Controller implements MusicPlayerController {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A page that reads neither the window size nor the download queue, so it
/// builds again only when something above forces it.
class _ProbePage extends StatelessWidget {
  const _ProbePage(this.builds);

  final List<int> builds;

  @override
  Widget build(BuildContext context) {
    builds[0]++;
    return const SizedBox.expand();
  }
}

class _Settings extends SettingsNotifier {
  @override
  AppSettings build() => ref.read(initialSettingsProvider);
}

class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => const ExtensionState(isInitialized: true);
}

class _Explore extends ExploreNotifier {
  @override
  ExploreState build() => const ExploreState();
}

class _History extends DownloadHistoryNotifier {
  _History(this.songs);

  final int songs;

  @override
  DownloadHistoryState build() =>
      DownloadHistoryState(totalCount: songs, loadedIndexVersion: 1);

  void add() => state = state.copyWith(totalCount: state.totalCount + 1);
}

class _Recent extends RecentAccessNotifier {
  @override
  RecentAccessState build() => const RecentAccessState(isLoaded: true);
}

class _Local extends LocalLibraryNotifier {
  @override
  LocalLibraryState build() => LocalLibraryState();
}

class _Collections extends LibraryCollectionsNotifier {
  @override
  LibraryCollectionsState build() => LibraryCollectionsState(isLoaded: true);
}

class _Queue extends DownloadQueueNotifier {
  @override
  DownloadQueueState build() => const DownloadQueueState();

  void setQueued(int count) => state = state.copyWith(
    items: [
      for (var i = 0; i < count; i++)
        DownloadItem(
          id: 'queued-$i',
          track: Track(
            id: 'track-$i',
            name: 'Song $i',
            artistName: 'Artist',
            albumName: 'Album',
            duration: 1000,
          ),
          service: 'example-provider',
          createdAt: DateTime(2026),
        ),
    ],
  );
}

class _Repo extends RepoNotifier {
  @override
  RepoState build() => const RepoState(isInitialized: true);

  @override
  Future<void> initialize(String cacheDir) async {}

  void setUpdates(int count) => state = state.copyWith(
    extensions: [
      for (var i = 0; i < count; i++)
        RepoExtension(
          id: 'extension-$i',
          name: 'extension-$i',
          displayName: 'Extension $i',
          version: '1.0.0',
          description: '',
          category: RepoCategory.metadata,
          updatedAt: '2026-01-01',
          isInstalled: true,
          hasUpdate: true,
        ),
    ],
  );
}
