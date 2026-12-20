import 'package:audio_service/audio_service.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/recent_access_provider.dart';
import 'package:mornye/providers/repo_provider.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/system_volume_provider.dart';
import 'package:mornye/screens/main_shell.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/desktop_commands.dart';
import 'package:mornye/widgets/desktop/desktop_navigation.dart';
import 'package:mornye/widgets/desktop/desktop_player_bar.dart';
import 'package:mornye/widgets/desktop/desktop_shortcuts.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/tooltip_finder.dart';

final _l10n = lookupAppLocalizations(const Locale('en'));

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 40; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

/// The computer app at [size], with the title bar over its content, on
/// Settings.
Future<void> _pumpSettings(
  WidgetTester tester,
  Size size, {
  ThemeData? theme,
}) async {
  debugDesktopPlatformOverride = true;
  debugDesktopTitleBarInContentOverride = true;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final rootKey = GlobalKey<NavigatorState>();
  final router = GoRouter(
    navigatorKey: rootKey,
    routes: [GoRoute(path: '/', builder: (_, _) => const MainShell())],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        initialSettingsProvider.overrideWithValue(
          const AppSettings(searchProvider: 'example', hasSearchedBefore: true),
        ),
        lowEndDeviceProvider.overrideWithValue(false),
        settingsProvider.overrideWith(_Settings.new),
        extensionProvider.overrideWith(_Extensions.new),
        exploreProvider.overrideWith(_Explore.new),
        downloadHistoryProvider.overrideWith(_History.new),
        recentAccessProvider.overrideWith(_Recent.new),
        localLibraryProvider.overrideWith(_Local.new),
        libraryCollectionsProvider.overrideWith(_Collections.new),
        downloadQueueProvider.overrideWith(_Queue.new),
        repoProvider.overrideWith(_Repo.new),
        currentMediaItemProvider.overrideWithBuild(
          (ref, notifier) => Stream<MediaItem?>.value(null),
        ),
        playbackStateProvider.overrideWith(
          (ref) => Stream.value(PlaybackState()),
        ),
        systemVolumeProvider.overrideWith((ref) => Stream.value(0.5)),
        desktopSidebarPlaylistsProvider.overrideWithValue(const []),
        desktopSidebarProfileProvider.overrideWithValue(null),
      ],
      child: MaterialApp.router(
        theme: theme ?? AppTheme.dark(),
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
        builder: (context, child) =>
            DesktopShortcuts(navigatorKey: rootKey, child: child!),
      ),
    ),
  );
  await tester.pump();
  await _settle(tester);
  ShellNavigationService.requestTab(ShellTab.settings);
  await _settle(tester);
}

Future<void> _openAppearance(WidgetTester tester) async {
  await tester.tap(find.text(_l10n.settingsAppearance).hitTestable().first);
  await _settle(tester);
}

/// The open page's back button.
final _back = findByTooltip(RegExp(r'^Back\b'));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const backend = MethodChannel('com.zarz.mornye/backend');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    SchedulerBinding.instance.schedulingStrategy =
        ({required priority, required scheduler}) => true;
    SharedPreferences.setMockInitialValues({});
    messenger.setMockMethodCallHandler(backend, (_) async => null);
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => call.method == 'readAll' ? <String, String>{} : null,
    );
    desktopSidebarCollapsed.value = false;
    desktopSidebarLink.value = null;
  });
  tearDown(() {
    debugDesktopPlatformOverride = null;
    debugDesktopTitleBarInContentOverride = null;
  });

  testWidgets('a category in one pane keeps the rail and the player bar', (
    tester,
  ) async {
    await _pumpSettings(tester, const Size(800, 600));
    expect(find.byKey(const ValueKey('settings-category-list')), findsNothing);
    await _openAppearance(tester);

    expect(find.byType(DesktopPlayerBar).hitTestable(), findsOneWidget);
    expect(
      find.byKey(const ValueKey('desktop-rail:home')).hitTestable(),
      findsOneWidget,
    );
    // The page's back button stays clear of the window buttons.
    final back = _back.hitTestable();
    expect(back, findsOneWidget);
    expect(
      tester
          .getRect(back)
          .overlaps(
            const Offset(0, 0) &
                const Size(desktopWindowControlsWidth, desktopTitleBarHeight),
          ),
      isFalse,
    );

    await tester.tap(back);
    await _settle(tester);
    expect(_back, findsNothing);
    expect(find.text(_l10n.settingsAppearance).hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a Mornye category in one pane keeps the sidebar and the '
      'player bar', (tester) async {
    await _pumpSettings(
      tester,
      const Size(800, 600),
      theme: MornyeTheme.build(Brightness.dark),
    );
    await _openAppearance(tester);

    expect(find.byType(DesktopPlayerBar).hitTestable(), findsOneWidget);
    expect(
      find
          .descendant(
            of: find.byType(DesktopSidebar),
            matching: find.text(_l10n.navHome),
          )
          .hitTestable(),
      findsOneWidget,
    );
    await tester.tap(_back.hitTestable());
    await _settle(tester);
    expect(_back, findsNothing);
    expect(find.text(_l10n.settingsAppearance).hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (name, key, control) in [
    ('Escape', LogicalKeyboardKey.escape, false),
    ('Back', LogicalKeyboardKey.bracketLeft, true),
  ]) {
    testWidgets('$name returns from a category to the list', (tester) async {
      await _pumpSettings(tester, const Size(800, 600));
      await _openAppearance(tester);
      expect(_back, findsOneWidget);
      if (control) await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
      await tester.sendKeyEvent(key);
      if (control) await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
      await _settle(tester);
      expect(_back, findsNothing);
      expect(find.text(_l10n.settingsAppearance).hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Settings again returns from a category to the list', (
    tester,
  ) async {
    await _pumpSettings(tester, const Size(800, 600));
    await _openAppearance(tester);
    expect(_back, findsOneWidget);
    ShellNavigationService.requestTab(ShellTab.settings);
    await _settle(tester);
    expect(_back, findsNothing);
    expect(tester.takeException(), isNull);
  });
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
  @override
  DownloadHistoryState build() => DownloadHistoryState();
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
}

class _Repo extends RepoNotifier {
  @override
  RepoState build() => const RepoState(isInitialized: true);

  @override
  Future<void> initialize(String cacheDir) async {}
}
