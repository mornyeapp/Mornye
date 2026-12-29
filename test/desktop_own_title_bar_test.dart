import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/app.dart' show appScrollBehavior;
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/download_item.dart';
import 'package:mornye/models/home_shortcut.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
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
import 'package:mornye/screens/listening_rewind_screen.dart';
import 'package:mornye/screens/local_album_screen.dart';
import 'package:mornye/screens/lyrics_share_screen.dart';
import 'package:mornye/screens/main_shell.dart';
import 'package:mornye/screens/setup_screen.dart';
import 'package:mornye/screens/tutorial_screen.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/listening_rewind.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_alert_dialog.dart' show showAppDialog;
import 'package:mornye/widgets/app_search_field.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/cover_viewer.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/desktop_commands.dart';
import 'package:mornye/widgets/desktop/desktop_inspector.dart';
import 'package:mornye/widgets/desktop/desktop_navigation.dart';
import 'package:mornye/widgets/desktop/desktop_player_bar.dart'
    show desktopMiniPlayerOpen;
import 'package:mornye/widgets/desktop/desktop_shortcuts.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart';
import 'package:mornye/widgets/desktop/desktop_window_buttons.dart';
import 'package:mornye/widgets/desktop/desktop_window_controls.dart';
import 'package:mornye/widgets/top_bar_frost.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/tooltip_finder.dart';

const _channel = MethodChannel('com.zarz.mornye/window');
final _l10n = lookupAppLocalizations(const Locale('en'));
final _calls = <MethodCall>[];

const _windows = TargetPlatformVariant({TargetPlatform.windows});
const _linux = TargetPlatformVariant({TargetPlatform.linux});
const _both = TargetPlatformVariant({
  TargetPlatform.windows,
  TargetPlatform.linux,
});

final _buttons = find.byType(DesktopWindowButtons);
Finder _button(String name) => find.byKey(ValueKey('desktop-window-$name'));

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 40; i++) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

/// A message from the window's runner.
Future<void> _runner(String method, Object? arguments) =>
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          _channel.name,
          const StandardMethodCodec().encodeMethodCall(
            MethodCall(method, arguments),
          ),
          (_) {},
        );

Map<String, Object?> _frame({
  bool own = true,
  bool maximized = false,
  bool snapLayouts = false,
  List<int>? contrast,
}) => {
  'ownTitleBar': own,
  'maximized': maximized,
  'snapLayouts': snapLayouts,
  'contrast': contrast,
};

/// The whole computer app, in a window whose runner reports its frame.
Future<void> _pumpApp(
  WidgetTester tester, {
  required bool mornye,
  bool dark = true,
  Size size = const Size(1280, 800),
  double interfaceSize = 1,
  bool own = true,
  Locale locale = const Locale('en'),
  TextDirection? direction,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await _runner('windowFrameChanged', _frame(own: own));
  final rootKey = GlobalKey<NavigatorState>();
  final router = GoRouter(
    navigatorKey: rootKey,
    routes: [GoRoute(path: '/', builder: (_, _) => const MainShell())],
  );
  addTearDown(router.dispose);
  final brightness = dark ? Brightness.dark : Brightness.light;
  final queue = [
    DownloadItem(
      id: 'completed',
      track: const Track(
        id: 'song',
        name: 'Song',
        artistName: 'Artist',
        albumName: 'Album',
        duration: 1000,
      ),
      service: 'example',
      status: DownloadStatus.completed,
      createdAt: DateTime(2026),
    ),
  ];
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        initialSettingsProvider.overrideWithValue(
          const AppSettings(
            searchProvider: 'example',
            hasSearchedBefore: true,
            showRadioTab: true,
            listeningStatisticsEnabled: false,
          ),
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
        downloadQueueLookupProvider.overrideWithValue(
          DownloadQueueLookup.fromItems(queue),
        ),
        repoProvider.overrideWith(_Repo.new),
        currentMediaItemProvider.overrideWithBuild(
          (ref, notifier) => Stream<MediaItem?>.value(
            const MediaItem(
              id: 'song',
              title: 'Song',
              artist: 'Artist',
              duration: Duration(minutes: 3),
            ),
          ),
        ),
        playbackStateProvider.overrideWith(
          (ref) => Stream.value(PlaybackState()),
        ),
        systemVolumeProvider.overrideWith((ref) => Stream.value(0.5)),
        desktopSidebarPlaylistsProvider.overrideWithValue(const []),
        desktopSidebarProfileProvider.overrideWithValue(null),
      ],
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        theme: mornye
            ? MornyeTheme.build(brightness)
            : dark
            ? AppTheme.dark()
            : AppTheme.light(),
        locale: locale,
        scrollBehavior: appScrollBehavior(
          disableOverscrollEffects: false,
          materialStyle: !mornye,
        ),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
        builder: (context, child) => AdaptiveUiScaler(
          userScale: interfaceSize,
          child: Directionality(
            textDirection: direction ?? Directionality.of(context),
            child: DesktopShortcuts(navigatorKey: rootKey, child: child!),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  await _settle(tester);
}

final _rewind = ListeningRewind.compute(
  range: ListeningRewindRange.of(
    ListeningRewindPeriod.weeks,
    DateTime(2026, 10, 14, 21),
  ),
  summary: ListeningSummary.fromRows([
    for (final (index, key) in ['a', 'b', 'c'].indexed)
      {
        'day': '2026-10-0${index + 1}',
        'track_key': key,
        'title': 'Song $key',
        'artist': 'Artist',
        'album': 'Album',
        'artwork': null,
        'milliseconds': (index + 1) * 600000,
        'plays': 1,
      },
  ]),
  previousMilliseconds: 0,
);

/// [page] on its own in the app's window.
Future<void> _pumpPage(
  WidgetTester tester,
  Widget page, {
  required bool mornye,
  required Size size,
  double interfaceSize = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await _runner('windowFrameChanged', _frame());
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        initialSettingsProvider.overrideWithValue(const AppSettings()),
        settingsProvider.overrideWith(_Settings.new),
        listeningRewindProvider.overrideWith((ref, period) async => _rewind),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => AdaptiveUiScaler(
          userScale: interfaceSize,
          child: DesktopWindowFrame(child: child!),
        ),
        home: page,
      ),
    ),
  );
  await _settle(tester);
}

Future<void> _open(WidgetTester tester, ShellTab tab) async {
  ShellNavigationService.requestTab(tab);
  await _settle(tester);
}

/// Text and controls of the page that lie under the window buttons, which
/// hide them. Covers and rows scrolled there are taller than the row, and
/// at 80% the buttons reach a little into what starts under a page's row.
Set<String> _underButtons(WidgetTester tester) {
  final page = tester.renderObject<RenderBox>(
    find.byType(DesktopTopRowGestures),
  );
  final bounds = tester.getRect(_buttons);
  final found = <String>{};
  for (var x = bounds.left - 7; x < bounds.right; x += 6) {
    for (var y = 1.0; y < bounds.bottom; y += 6) {
      final result = BoxHitTestResult();
      page.hitTest(result, position: page.globalToLocal(Offset(x, y)));
      for (final entry in result.path) {
        final target = entry.target;
        if (target is! RenderBox || target.size.height > 90) continue;
        final center = target.localToGlobal(target.size.center(Offset.zero));
        if (center.dy > bounds.bottom) continue;
        if (target is RenderParagraph) {
          found.add('text "${target.text.toPlainText()}"');
        } else if (target is RenderMouseRegion &&
                target.cursor != MouseCursor.defer ||
            target is RenderSemanticsGestureHandler && target.onTap != null) {
          found.add('$target ${target.size}');
        }
      }
    }
  }
  return found;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    SchedulerBinding.instance.schedulingStrategy =
        ({required priority, required scheduler}) => true;
    SharedPreferences.setMockInitialValues({});
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.zarz.mornye/backend'),
      (_) async => null,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async => call.method == 'readAll' ? <String, String>{} : null,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => '/test/documents',
    );
    messenger.setMockMethodCallHandler(_channel, (call) async {
      _calls.add(call);
      return null;
    });
    debugDesktopPlatformOverride = true;
    debugDesktopTitleBarInContentOverride = false;
    debugDesktopNativeTitleBarColoredOverride = true;
    DesktopTitleBarColor.debugReset();
    listenDesktopWindowFullScreen();
    desktopSidebarCollapsed.value = false;
    desktopSidebarLink.value = null;
    _calls.clear();
  });
  tearDown(() async {
    await _runner('windowFrameChanged', _frame(own: false));
    await _runner('windowButtonsChanged', const {});
    await _runner('windowModeChanged', 'windowed');
    desktopNowPlayingOpen.value = false;
    desktopInspectorPanel.value = null;
    TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    );
    debugDesktopPlatformOverride = null;
    debugDesktopTitleBarInContentOverride = null;
    debugDesktopNativeTitleBarColoredOverride = null;
    messenger.setMockMethodCallHandler(_channel, null);
  });

  for (final mornye in [false, true]) {
    final style = mornye ? 'Mornye' : 'Material';
    final row = mornye ? 52.0 : 56.0;

    for (final (size, interfaceSize) in [
      (const Size(1280, 800), 0.8),
      (const Size(1280, 800), 1.0),
      (const Size(1280, 800), 1.3),
      (const Size(800, 600), 1.0),
      (const Size(800, 600), 1.3),
    ]) {
      testWidgets('$style pages keep clear of the window buttons in a '
          '${size.width.toInt()} px window at $interfaceSize', (tester) async {
        await _pumpApp(
          tester,
          mornye: mornye,
          size: size,
          interfaceSize: interfaceSize,
        );
        // Native size at every Interface size, flush with the corner.
        expect(
          tester.getRect(_buttons),
          rectMoreOrLessEquals(
            Rect.fromLTRB(size.width - 138, 0, size.width, row),
            epsilon: 0.01,
          ),
        );
        expect(
          _calls.lastWhere((c) => c.method == 'setWindowButtons').arguments,
          {'width': 46.0, 'height': row},
        );
        for (final tab in ShellTab.values) {
          await _open(tester, tab);
          expect(_underButtons(tester), isEmpty, reason: '${tab.name} page');
        }
        // Every Settings page, whose header is one of its own.
        await _open(tester, ShellTab.settings);
        await tester.tap(
          find.text(_l10n.settingsAppearance).hitTestable().first,
        );
        await _settle(tester);
        expect(_underButtons(tester), isEmpty, reason: 'Appearance page');
        expect(tester.takeException(), isNull);
      }, variant: _windows);
    }

    testWidgets('$style keeps the native title bar until the runner reports '
        'the new frame', (tester) async {
      await _pumpApp(tester, mornye: mornye, own: false);
      expect(_buttons, findsNothing);
      final field = find.byType(AppSearchField).hitTestable();
      await _open(tester, ShellTab.library);
      final native = tester.getRect(field);
      expect(native.right, greaterThan(1280 - 138));

      await _runner('windowFrameChanged', _frame());
      await _settle(tester);
      expect(_buttons, findsOneWidget);
      expect(tester.getRect(field).right, lessThanOrEqualTo(1280 - 146));

      await _runner('windowFrameChanged', _frame(own: false));
      await _settle(tester);
      expect(_buttons, findsNothing);
      expect(tester.getRect(field), native);
    }, variant: _both);

    testWidgets('$style shows no window buttons in full screen, borderless '
        'or the mini player', (tester) async {
      await _pumpApp(tester, mornye: mornye);
      expect(_buttons, findsOneWidget);
      final shell = tester.state(find.byType(MainShell));
      for (final mode in ['fullscreen', 'borderless']) {
        await _runner('windowModeChanged', mode);
        await _settle(tester);
        expect(_buttons, findsNothing, reason: mode);
      }
      await _runner('windowModeChanged', 'windowed');
      await _settle(tester);
      expect(_buttons, findsOneWidget);

      desktopMiniPlayerOpen.value = true;
      await tester.pump();
      expect(_buttons, findsNothing);
      desktopMiniPlayerOpen.value = false;
      await _settle(tester);
      expect(_buttons, findsOneWidget);
      expect(tester.state(find.byType(MainShell)), same(shell));
    }, variant: _both);

    testWidgets('$style Now Playing and its panels keep clear of the window '
        'buttons', (tester) async {
      await _pumpApp(tester, mornye: mornye);
      for (final panel in DesktopInspectorPanel.values) {
        // Only a player that docks beside the pages fills this one.
        if (panel == DesktopInspectorPanel.player) continue;
        desktopInspectorPanel.value = panel;
        await _settle(tester);
        expect(_underButtons(tester), isEmpty, reason: '${panel.name} panel');
        if (!mornye) {
          // The panel closes from its own left, clear of the window's X.
          final header = find.byKey(
            ValueKey('desktop-inspector-${panel.name}'),
          );
          final close = find.descendant(
            of: header,
            matching: findByTooltip(RegExp('^Close')),
          );
          expect(
            tester.getCenter(close).dx - tester.getRect(header).left,
            lessThan(48),
          );
        }
      }
      desktopInspectorPanel.value = null;
      desktopNowPlayingOpen.value = true;
      await _settle(tester);
      expect(_button('close').hitTestable(), findsOneWidget);
      expect(_underButtons(tester), isEmpty);
      expect(tester.takeException(), isNull);
    }, variant: _both);

    testWidgets('$style albums and dialogs keep clear of the window buttons', (
      tester,
    ) async {
      await _pumpApp(tester, mornye: mornye);
      await _open(tester, ShellTab.library);
      final library = tester.element(find.byType(MainShell));
      ShellNavigationService.libraryTabNavigatorKey.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => LocalAlbumScreen(
            albumName: 'Album',
            artistName: 'Artist',
            tracks: [
              for (var i = 1; i < 60; i++)
                LocalLibraryItem(
                  id: '$i',
                  trackName: 'Song $i',
                  artistName: 'Artist',
                  albumName: 'Album',
                  filePath: '/music/$i.flac',
                  trackNumber: i,
                  duration: 200,
                  scannedAt: DateTime(2026),
                ),
            ],
          ),
        ),
      );
      await _settle(tester);
      expect(_underButtons(tester), isEmpty);

      // Tall enough to reach the window's top.
      showAppDialog<void>(
        context: library,
        builder: (_) => const AlertDialog(
          content: SizedBox(height: 2000, width: 2000, child: Text('Tall')),
        ),
      );
      await _settle(tester);
      expect(
        tester.getRect(find.byType(AlertDialog)).top,
        greaterThanOrEqualTo(row),
      );
      // The buttons work over the dialog and its scrim.
      await tester.tap(_button('minimize'));
      expect(_calls.last.method, 'minimizeWindow');
    }, variant: _windows);

    testWidgets('$style moves and maximizes the window from its empty top '
        'row only', (tester) async {
      await _pumpApp(tester, mornye: mornye);
      await _open(tester, ShellTab.library);
      List<String> sent() => [
        for (final call in _calls)
          if (call.method != 'setTitleBarColor') call.method,
      ];
      final field = tester.getRect(find.byType(AppSearchField).hitTestable());
      // Between the page's name and its buttons.
      const empty = Offset(600, 26);

      _calls.clear();
      final drag = await tester.startGesture(
        empty,
        kind: PointerDeviceKind.mouse,
      );
      await drag.moveBy(const Offset(0, 40));
      await drag.up();
      await tester.pump(const Duration(seconds: 1));
      expect(sent(), ['startDrag']);

      _calls.clear();
      for (var i = 0; i < 2; i++) {
        final click = await tester.startGesture(
          empty,
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump(const Duration(milliseconds: 40));
        await click.up();
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(sent(), ['titleBarDoubleClick']);

      _calls.clear();
      final menu = await tester.startGesture(
        empty,
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryButton,
      );
      await menu.up();
      await tester.pump();
      expect(sent(), ['showSystemMenu']);

      _calls.clear();
      for (final control in [
        field.center,
        // Below the row the page keeps its presses.
        const Offset(700, 400),
      ]) {
        final press = await tester.startGesture(
          control,
          kind: PointerDeviceKind.mouse,
        );
        await press.moveBy(const Offset(0, 40));
        await press.up();
        await tester.pump(const Duration(seconds: 1));
      }
      expect(sent(), isEmpty);

      // The row is as tall as the buttons at every Interface size.
      for (final interfaceSize in [0.8, 1.3]) {
        await _pumpApp(tester, mornye: mornye, interfaceSize: interfaceSize);
        await _open(tester, ShellTab.library);
        for (final (y, moves) in [(4.0, true), (48.0, true), (62.0, false)]) {
          _calls.clear();
          final press = await tester.startGesture(
            Offset(600, y),
            kind: PointerDeviceKind.mouse,
          );
          await press.moveBy(const Offset(0, 40));
          await press.up();
          await tester.pump(const Duration(seconds: 1));
          expect(sent(), [
            if (moves) 'startDrag',
          ], reason: '$y at $interfaceSize');
        }
      }
    }, variant: _both);

    testWidgets('$style keeps the native title bar pages on macOS', (
      tester,
    ) async {
      // Even if a runner answered as the Windows one does.
      await _pumpApp(tester, mornye: mornye);
      expect(_buttons, findsNothing);
      expect(find.byType(DesktopTopRowGestures), findsNothing);
      expect(
        MediaQuery.paddingOf(tester.element(find.byType(MainShell))).top,
        0,
      );
      expect(
        _calls.map((call) => call.method),
        isNot(contains('setWindowButtons')),
      );
    }, variant: const TargetPlatformVariant({TargetPlatform.macOS}));

    testWidgets('$style draws the buttons a Linux desktop shows', (
      tester,
    ) async {
      debugDesktopNativeTitleBarColoredOverride = null;
      await _pumpApp(tester, mornye: mornye);
      expect(tester.getRect(_buttons), Rect.fromLTRB(1280 - 138, 0, 1280, row));
      for (final tab in ShellTab.values) {
        await _open(tester, tab);
        expect(_underButtons(tester), isEmpty, reason: '${tab.name} page');
      }
      // The runner has no bar to color and leaves the pointer to the page.
      expect(
        _calls.map((call) => call.method),
        isNot(
          anyOf(contains('setWindowButtons'), contains('setTitleBarColor')),
        ),
      );
      expect(DesktopTitleBarColor.dark.value, isTrue);

      for (final (name, method) in [
        ('minimize', 'minimizeWindow'),
        ('maximize', 'zoomWindow'),
        ('close', 'closeWindow'),
      ]) {
        await tester.tap(_button(name));
        await tester.pump();
        expect(_calls.last.method, method);
      }

      // GNOME shows only close; the page takes the room of the others.
      await _open(tester, ShellTab.library);
      final field = find.byType(AppSearchField).hitTestable();
      final three = tester.getRect(field).right;
      await _runner('windowFrameChanged', {
        ..._frame(),
        'buttons': ['close'],
      });
      await _settle(tester);
      expect(tester.getRect(_buttons), Rect.fromLTRB(1280 - 46, 0, 1280, row));
      expect(_button('minimize'), findsNothing);
      expect(tester.getRect(field).right, three + 92);
      expect(_underButtons(tester), isEmpty);

      await _runner('windowFrameChanged', {..._frame(), 'buttons': <String>[]});
      await _settle(tester);
      expect(_button('close'), findsNothing);
      expect(tester.getRect(field).right, greaterThan(three + 92));
      expect(tester.takeException(), isNull);
    }, variant: _linux);
  }

  testWidgets('a narrow Mornye Search gives its row to the field and sets the '
      'switch under it', (tester) async {
    // The test font is wide, so the switch is too.
    await _pumpApp(tester, mornye: true, size: const Size(1440, 800));
    await _open(tester, ShellTab.search);
    final field = find.byType(AppSearchField).hitTestable();
    final scope = find.byKey(const ValueKey('search-scope'));
    expect(tester.getRect(scope).right, lessThanOrEqualTo(1440 - 146));
    expect(tester.getCenter(scope).dy, tester.getCenter(field).dy);
    // Still in the middle of the pane.
    final pane = tester.getRect(find.byType(DesktopSidebar)).right;
    expect(tester.getCenter(field).dx, closeTo((pane + 1440) / 2, 1));

    await _pumpApp(tester, mornye: true, size: const Size(800, 600));
    await _open(tester, ShellTab.search);
    expect(tester.getRect(field).right, lessThanOrEqualTo(800 - 146));
    expect(tester.getRect(field).width, greaterThanOrEqualTo(280));
    expect(tester.getRect(scope).top, greaterThanOrEqualTo(52));
  }, variant: _windows);

  testWidgets('a cover and a menu open under the window buttons', (
    tester,
  ) async {
    for (final mornye in [false, true]) {
      await _pumpPage(
        tester,
        const Scaffold(),
        mornye: mornye,
        size: const Size(800, 600),
      );
      final page = tester.element(find.byType(Scaffold));
      unawaited(openCoverViewer(page, title: 'Album', artist: 'Artist'));
      await _settle(tester);
      expect(findByTooltip(_l10n.coverViewerSave), findsOneWidget);
      expect(_underButtons(tester), isEmpty, reason: 'cover, Mornye $mornye');
      Navigator.of(page, rootNavigator: true).pop();
      await _settle(tester);

      // Too tall for the space under the row, opened from the corner.
      unawaited(
        showContextMenu(
          page,
          position: const Offset(790, 60),
          groups: [
            [
              for (var i = 0; i < 40; i++)
                ContextMenuAction(
                  icon: Icons.add,
                  label: 'Action $i',
                  onSelected: () {},
                ),
            ],
          ],
        ),
      );
      await _settle(tester);
      expect(
        tester.getRect(find.text('Action 0')).top,
        greaterThan(mornye ? 52 : 56),
      );
      expect(_underButtons(tester), isEmpty, reason: 'menu, Mornye $mornye');
    }
    expect(tester.takeException(), isNull);
  }, variant: _windows);

  testWidgets('pages outside the shell keep clear of the window buttons', (
    tester,
  ) async {
    for (final mornye in [false, true]) {
      for (final (size, interfaceSize) in [
        (const Size(800, 600), 1.0),
        (const Size(800, 600), 1.3),
        (const Size(1280, 800), 0.8),
      ]) {
        for (final page in [
          const SetupScreen(),
          const TutorialScreen(),
          const ListeningRewindScreen(period: ListeningRewindPeriod.weeks),
          LyricsShareScreen(
            mediaItem: const MediaItem(id: 'track', title: 'Track'),
            lines: [
              for (var i = 0; i < 40; i++) (text: 'Line $i', background: false),
            ],
            initialSelection: const {0, 1},
          ),
        ]) {
          await _pumpPage(
            tester,
            page,
            mornye: mornye,
            size: size,
            interfaceSize: interfaceSize,
          );
          expect(
            _underButtons(tester),
            isEmpty,
            reason: '$page, Mornye $mornye, $size at $interfaceSize',
          );
        }
      }
    }
    expect(tester.takeException(), isNull);
  }, variant: _windows);

  testWidgets('a Mornye page frosts its top row only once it scrolls', (
    tester,
  ) async {
    for (final interfaceSize in [0.8, 1.0, 1.3]) {
      await _pumpPage(
        tester,
        mornye: true,
        size: const Size(1280, 800),
        interfaceSize: interfaceSize,
        Builder(
          // The shell takes the row back from its pages.
          builder: (context) => MediaQuery.removePadding(
            context: context,
            removeTop: true,
            child: Scaffold(
              body: CustomScrollView(
                slivers: [
                  const AppSliverHeader.tabRoot(title: 'Home'),
                  SliverList.builder(
                    itemCount: 60,
                    itemBuilder: (_, index) => Text('Row $index'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      final frost = find.descendant(
        of: find.byType(TopBarFrost).first,
        matching: find.byWidgetPredicate(
          (widget) => widget is LeafRenderObjectWidget,
        ),
      );
      double progress() =>
          tester.renderObject<RenderTopBarFrost>(frost.first).progress;
      expect(progress(), 0, reason: 'at rest, $interfaceSize');
      expect(tester.widget<Opacity>(find.byType(Opacity).first).opacity, 1);
      Scrollable.of(tester.element(frost.first)).position.jumpTo(200);
      await tester.pump();
      expect(progress(), 1, reason: 'scrolled, $interfaceSize');
    }
  }, variant: _windows);

  testWidgets('the window buttons are light over the dark glass panel and '
      'dark over a light page', (tester) async {
    await _pumpApp(
      tester,
      mornye: true,
      dark: false,
      size: const Size(800, 600),
    );
    expect(DesktopTitleBarColor.dark.value, isFalse);
    desktopInspectorPanel.value = DesktopInspectorPanel.upNext;
    await _settle(tester);
    expect(DesktopTitleBarColor.dark.value, isTrue);
    desktopInspectorPanel.value = null;
    await _settle(tester);
    expect(DesktopTitleBarColor.dark.value, isFalse);
  }, variant: _both);

  testWidgets('the window buttons follow the pointer the runner reports', (
    tester,
  ) async {
    await _pumpApp(tester, mornye: true);
    Color? fill(String name) =>
        (tester
                    .widget<AnimatedContainer>(
                      find.descendant(
                        of: _button(name),
                        matching: find.byType(AnimatedContainer),
                      ),
                    )
                    .decoration
                as BoxDecoration?)
            ?.color;
    expect(fill('close')?.a, 0);

    await _runner('windowButtonsChanged', {'hovered': 'close'});
    await tester.pump();
    expect(fill('close'), const Color(0xffc42b1c));
    expect(fill('maximize')?.a, 0);
    await _runner('windowButtonsChanged', {
      'hovered': 'close',
      'pressed': 'close',
    });
    await tester.pump();
    expect(fill('close'), const Color(0xffb2271a));
    await _runner('windowButtonsChanged', {'hovered': 'minimize'});
    await tester.pump();
    expect(fill('close')?.a, 0);
    expect(fill('minimize')!.a, closeTo(0.09, 0.01));

    // The tooltip waits as every other one does.
    expect(find.text(_l10n.desktopMinimizeWindow), findsNothing);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(_l10n.desktopMinimizeWindow), findsOneWidget);
    await _runner('windowButtonsChanged', const {});
    await _settle(tester);
    expect(find.text(_l10n.desktopMinimizeWindow), findsNothing);

    // Windows 11 shows its window layouts there instead.
    await _runner('windowFrameChanged', _frame(snapLayouts: true));
    await _runner('windowButtonsChanged', {'hovered': 'maximize'});
    await _settle(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text(_l10n.desktopZoomWindow), findsNothing);
  }, variant: _windows);

  testWidgets('the window buttons take a contrast theme\'s colors', (
    tester,
  ) async {
    await _pumpApp(tester, mornye: false, dark: false);
    await _runner(
      'windowFrameChanged',
      _frame(contrast: [0x000000, 0xffffff, 0x1aebff, 0x000001]),
    );
    await _runner('windowButtonsChanged', {'hovered': 'maximize'});
    await _settle(tester);
    Color? fill(String name) =>
        (tester
                    .widget<AnimatedContainer>(
                      find.descendant(
                        of: _button(name),
                        matching: find.byType(AnimatedContainer),
                      ),
                    )
                    .decoration
                as BoxDecoration?)
            ?.color;
    expect(fill('minimize'), const Color(0xff000000));
    expect(fill('maximize'), const Color(0xff1aebff));
  }, variant: _windows);

  testWidgets('the window buttons are named for a screen reader and no stop '
      'for Tab', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pumpApp(tester, mornye: true);
    for (final (name, label, method) in [
      ('minimize', _l10n.desktopMinimizeWindow, 'minimizeWindow'),
      ('maximize', _l10n.desktopZoomWindow, 'zoomWindow'),
      ('close', 'Close', 'closeWindow'),
    ]) {
      final node = tester.getSemantics(_button(name));
      expect(
        node,
        isSemantics(label: label, isButton: true, hasTapAction: true),
      );
      expect(node, isSemantics(isFocusable: false));
      tester.binding.performSemanticsAction(
        SemanticsActionEvent(
          type: SemanticsAction.tap,
          nodeId: node.id,
          viewId: tester.view.viewId,
        ),
      );
      await tester.pump();
      expect(_calls.last.method, method);
    }
    expect(
      find.descendant(of: _buttons, matching: find.byType(Focus)),
      findsNothing,
    );
    semantics.dispose();
  }, variant: _windows);

  testWidgets('a right-to-left language keeps the window buttons at the right, '
      'over the navigation', (tester) async {
    for (final mornye in [false, true]) {
      await _pumpApp(
        tester,
        mornye: mornye,
        direction: TextDirection.rtl,
        size: const Size(1000, 700),
      );
      expect(tester.getRect(_buttons).right, 1000);
      expect(
        tester.getRect(_button('minimize')).left,
        lessThan(tester.getRect(_button('close')).left),
      );
      for (final tab in ShellTab.values) {
        await _open(tester, tab);
        expect(_underButtons(tester), isEmpty, reason: '${tab.name} $mornye');
      }
    }
  }, variant: _windows);

  for (final interfaceSize in [0.8, 1.0, 1.3]) {
    for (final direction in TextDirection.values) {
      testWidgets('Material Home keeps its shortcuts under the window buttons '
          'at $interfaceSize, ${direction.name}', (tester) async {
        final chips = find.byKey(const ValueKey('home-shortcut-chips'));
        final last = find.byKey(const ValueKey(HomeShortcut.networkStorage));
        for (final width in [1000.0, 1280.0]) {
          await _pumpApp(
            tester,
            mornye: false,
            size: Size(width, 800),
            interfaceSize: interfaceSize,
            direction: direction,
          );
          final buttons = tester.getRect(_buttons);
          expect(
            tester.getRect(chips).top,
            greaterThanOrEqualTo(buttons.bottom - 0.01),
          );
          if (direction == TextDirection.ltr) {
            expect(
              tester.getRect(last).right,
              moreOrLessEquals(width - 24 * interfaceSize, epsilon: 0.01),
            );
          }
          expect(_underButtons(tester), isEmpty, reason: '$width');
        }

        Future<void> drag(Offset from) async {
          _calls.clear();
          final press = await tester.startGesture(
            from,
            kind: PointerDeviceKind.mouse,
          );
          await press.moveBy(const Offset(0, 40));
          await press.up();
          await tester.pump(const Duration(seconds: 1));
        }

        // The row moves the window, though a mouse can pull the list it
        // belongs to. The shortcuts do not.
        await drag(const Offset(640, 26));
        expect([for (final call in _calls) call.method], ['startDrag']);
        for (final shortcut in HomeShortcut.defaults) {
          await drag(tester.getCenter(find.byKey(ValueKey(shortcut))));
          expect(_calls, isEmpty, reason: shortcut.name);
        }

        await tester.tap(last, kind: PointerDeviceKind.mouse);
        await _settle(tester);
        expect(chips.hitTestable(), findsNothing);
        expect(_underButtons(tester), isEmpty, reason: 'the opened page');
        expect(tester.takeException(), isNull);
      }, variant: _windows);
    }
  }

  testWidgets('the Settings scrollbar starts under the window buttons', (
    tester,
  ) async {
    await _pumpApp(tester, mornye: false, size: const Size(1100, 600));
    await _open(tester, ShellTab.settings);
    final bars = tester
        .stateList<RawScrollbarState>(
          find.byWidgetPredicate((widget) => widget is RawScrollbar),
        )
        .map((state) => MediaQuery.paddingOf(state.context).top);
    expect(bars, contains(56));
  }, variant: _windows);

  testWidgets('a maximized window offers to restore it, and an inactive one '
      'dims its buttons', (tester) async {
    await _pumpApp(tester, mornye: true);
    CustomPainter glyph(String name) => tester
        .widget<CustomPaint>(
          find.descendant(
            of: _button(name),
            matching: find.byType(CustomPaint),
          ),
        )
        .painter!;
    final maximize = glyph('maximize');
    await _runner('windowFrameChanged', _frame(maximized: true));
    await tester.pump();
    final restore = glyph('maximize');
    expect(restore.shouldRepaint(maximize), isTrue);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(glyph('maximize').shouldRepaint(restore), isTrue);
  }, variant: _windows);
}

class _Settings extends SettingsNotifier {
  @override
  AppSettings build() => ref.read(initialSettingsProvider);
}

class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => const ExtensionState(
    isInitialized: true,
    extensions: [
      Extension(
        id: 'example',
        name: 'example',
        displayName: 'Example',
        version: '1.0.0',
        description: '',
        enabled: true,
        status: 'loaded',
        capabilities: {'homeFeed': true},
        searchBehavior: SearchBehavior(enabled: true),
      ),
    ],
  );
}

class _Explore extends ExploreNotifier {
  @override
  ExploreState build() => ExploreState(
    providerId: 'example',
    sections: [
      for (final (index, title) in ['New releases', 'For you', 'Mixes'].indexed)
        ExploreSection(
          uri: 'example:$index',
          title: title,
          items: [
            for (var i = 0; i < 12; i++)
              ExploreItem(
                id: 'album-$index-$i',
                uri: 'example:album:$index:$i',
                type: 'album',
                name: 'Example album $i',
                artists: 'Example artist',
              ),
          ],
        ),
    ],
  );

  @override
  Future<void> fetchHomeFeed({bool forceRefresh = false}) async {}
}

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState(
    items: [
      for (var i = 0; i < 30; i++)
        DownloadHistoryItem(
          id: 'song-$i',
          trackName: 'Song $i',
          artistName: 'Artist',
          albumName: 'Album ${i ~/ 2}',
          filePath: '/music/$i.flac',
          service: 'example',
          downloadedAt: DateTime(2026, 1, 1 + i),
        ),
    ],
    totalCount: 30,
  );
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
