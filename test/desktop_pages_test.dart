import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/download_item.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/system_volume_provider.dart';
import 'package:mornye/screens/settings/settings_tab.dart';
import 'package:mornye/services/app_remote_config_service.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/cover_viewer.dart';
import 'package:mornye/widgets/desktop/desktop_commands.dart';
import 'package:mornye/widgets/desktop/desktop_downloads_button.dart';
import 'package:mornye/widgets/desktop/desktop_inspector.dart';
import 'package:mornye/widgets/desktop/desktop_navigation.dart';
import 'package:mornye/widgets/desktop/desktop_now_playing.dart';
import 'package:mornye/widgets/playback_seek_slider.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/desktop/desktop_shortcuts.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart'
    show desktopWindowFullScreen;

import 'support/tooltip_finder.dart';

class _Queue extends DownloadQueueNotifier {
  _Queue(this._items);

  final List<DownloadItem> _items;
  final cancelled = <String>[];

  @override
  DownloadQueueState build() =>
      const DownloadQueueState().copyWith(items: _items);

  @override
  void cancelItem(String id) => cancelled.add(id);

  void replace(List<DownloadItem> items) =>
      state = state.copyWith(items: items);

  void update(int index, DownloadItem item) =>
      state = state.withItemReplacements({index: item});
}

DownloadItem _download(
  String id,
  String title,
  DownloadStatus status, {
  double progress = 0,
}) => DownloadItem(
  id: id,
  track: Track(
    id: id,
    name: title,
    artistName: 'An artist',
    albumName: 'An album',
    duration: 180,
  ),
  service: 'service',
  status: status,
  progress: progress,
  createdAt: DateTime(2026),
);

const _track = MediaItem(id: 'track', title: 'A song', artist: 'An artist');

ThemeData _theme(bool mornye) =>
    mornye ? MornyeTheme.build(Brightness.light) : AppTheme.light();

/// Clicks the player's button with [key], which the Material player shows
/// while a mouse rests on it.
Future<void> _tapInPlayer(WidgetTester tester, String key) async {
  final island = find.byKey(const ValueKey('desktop-player-island'));
  TestGesture? mouse;
  if (island.evaluate().isNotEmpty) {
    mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getRect(island).centerLeft + const Offset(90, 0));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
  }
  await tester.tap(find.byKey(ValueKey(key)));
  await tester.pumpAndSettle();
  if (mouse == null) return;
  await mouse.removePointer();
  // A tooltip still open under the mouse would take Escape.
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    debugDesktopPlatformOverride = true;
    desktopNowPlayingOpen.value = false;
    desktopInspectorPanel.value = null;
    desktopSidebarCollapsed.value = false;
  });

  tearDown(() {
    debugDesktopPlatformOverride = null;
    desktopWindowFullScreen.value = false;
    desktopNowPlayingOpen.value = false;
    desktopInspectorPanel.value = null;
    desktopSidebarCollapsed.value = false;
  });

  Future<void> setWindow(WidgetTester tester, double width) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Widget app({
    required bool mornye,
    required Widget home,
    List<Override> overrides = const [],
    GlobalKey<NavigatorState>? navigatorKey,
  }) => ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      navigatorKey: navigatorKey,
      theme: _theme(mornye),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: navigatorKey == null
          ? null
          : (context, child) =>
                DesktopShortcuts(navigatorKey: navigatorKey, child: child!),
      home: home,
    ),
  );

  test('downloads ring matches the rows visible in the popover', () {
    const progress = [-0.2, 0.0, 1 / 3, 0.5, 1.4, 0.71, 0.1];
    final items = [
      for (var i = 0; i < 90; i++)
        _download(
          '$i',
          'Song $i',
          DownloadStatus.values[i * 5 % DownloadStatus.values.length],
          progress: progress[i % progress.length],
        ),
      // The last row for a duplicate ID is the one the popover displays.
      _download('0', 'Retry', DownloadStatus.finalizing),
    ];
    for (var length = 0; length <= items.length; length++) {
      // The ring must count exactly the rows the popover lists.
      final lookup = DownloadQueueLookup.fromItems(items.sublist(0, length));
      final active = [
        for (final id in lookup.activeItemIds) lookup.byItemId[id]!,
      ];
      var total = 0.0;
      for (final item in active) {
        total += item.status == DownloadStatus.finalizing
            ? 1
            : item.status == DownloadStatus.downloading
            ? item.progress.clamp(0.0, 1.0)
            : 0;
      }
      expect(desktopDownloadsRing(lookup), (
        count: active.length,
        progressPercent: active.isEmpty
            ? 0
            : (total / active.length * 100).round(),
      ));
    }
  });

  for (final mornye in [false, true]) {
    final style = mornye ? 'Mornye' : 'Material';

    // Material has places instead, see settings_places_test.dart.
    if (mornye) {
      group('Mornye settings', () {
        testWidgets('shows categories beside the selected page', (
          tester,
        ) async {
          final semantics = tester.ensureSemantics();
          await setWindow(tester, 1400);
          await tester.pumpWidget(
            app(
              mornye: true,
              home: Scaffold(
                body: SettingsTab(
                  remoteConfigService: AppRemoteConfigService(
                    client: MockClient((_) async => http.Response('{}', 200)),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final list = find.byKey(const ValueKey('settings-category-list'));
          expect(list, findsOneWidget);
          final appearance = find.descendant(
            of: list,
            matching: find.byKey(
              const ValueKey('settings-category:Appearance'),
            ),
          );
          expect(appearance, findsOneWidget);
          // The first category opens in the detail pane, not as a route.
          expect(find.byType(Navigator), findsNWidgets(2));

          await tester.tap(appearance);
          await tester.pumpAndSettle();
          final detail = find.descendant(
            of: find.byType(Navigator).last,
            matching: find.text('Appearance'),
          );
          expect(detail, findsWidgets);
          expect(
            tester.getSemantics(
              find.descendant(of: appearance, matching: find.byType(InkWell)),
            ),
            isSemantics(isSelected: true, hasTapAction: true),
          );
          semantics.dispose();
          expect(list, findsOneWidget);
          expect(tester.takeException(), isNull);
        });

        testWidgets('opens on the first category, with support beside About', (
          tester,
        ) async {
          final semantics = tester.ensureSemantics();
          // Tall enough to build every category.
          tester.view.physicalSize = const Size(1400, 2400);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(
            app(
              mornye: true,
              home: Scaffold(
                body: SettingsTab(
                  remoteConfigService: AppRemoteConfigService(
                    client: MockClient(
                      (_) async => http.Response(
                        '{"donate":{"monthly_goal":{"enabled":true,'
                        '"active":true,"progress_ratio":0.09,'
                        '"progress_percent":9,"display":{"percentage":true}}}}',
                        200,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final list = find.byKey(const ValueKey('settings-category-list'));
          final categories = [
            for (final element
                in find
                    .descendant(
                      of: list,
                      matching: find.byWidgetPredicate((widget) {
                        final key = widget.key;
                        return key is ValueKey<String> &&
                            key.value.startsWith('settings-category:');
                      }),
                    )
                    .evaluate())
              (element.widget.key! as ValueKey<String>).value,
          ];
          expect(categories.sublist(0, 2), [
            'settings-category:profile',
            'settings-category:Appearance',
          ]);
          expect(categories.sublist(categories.length - 2), [
            'settings-category:Support Development',
            'settings-category:About',
          ]);
          expect(
            tester.getSemantics(
              find.descendant(
                of: find.byKey(const ValueKey('settings-category:Appearance')),
                matching: find.byType(InkWell),
              ),
            ),
            isSemantics(isSelected: true),
          );
          // The goal and its percentage belong to the Donate page.
          expect(
            find.descendant(of: list, matching: find.text('9%')),
            findsNothing,
          );
          semantics.dispose();
          expect(tester.takeException(), isNull);
        });

        testWidgets('a new category takes the place of the last one', (
          tester,
        ) async {
          await setWindow(tester, 1400);
          await tester.pumpWidget(
            app(
              mornye: true,
              home: Scaffold(
                body: SettingsTab(
                  remoteConfigService: AppRemoteConfigService(
                    client: MockClient((_) async => http.Response('{}', 200)),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final other = find.byWidgetPredicate((widget) {
            final key = widget.key;
            return key is ValueKey<String> &&
                key.value.startsWith('settings-category:') &&
                // The profile page spins until its overview has loaded.
                key.value != 'settings-category:profile' &&
                key.value != 'settings-category:Appearance';
          }).first;
          await tester.tap(other);
          await tester.pump();
          // The previous category's navigator is gone at once.
          expect(find.byType(Navigator), findsNWidgets(2));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        });

        testWidgets('has a scrollbar and the wheel reaches the last category', (
          tester,
        ) async {
          // A short window: the last categories start below the fold.
          tester.view.physicalSize = const Size(1400, 480);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(
            app(
              mornye: true,
              home: Scaffold(
                body: SettingsTab(
                  remoteConfigService: AppRemoteConfigService(
                    client: MockClient((_) async => http.Response('{}', 200)),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final list = find.byKey(const ValueKey('settings-category-list'));
          // Without a wheel, the bar is the only way down with a mouse.
          expect(
            find.descendant(of: list, matching: find.byType(Scrollbar)),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: find.byType(Navigator).last,
              matching: find.byType(Scrollbar),
            ),
            findsWidgets,
          );
          final about = find.byKey(const ValueKey('settings-category:About'));
          expect(about.hitTestable(), findsNothing);
          final wheel = TestPointer(1, PointerDeviceKind.mouse);
          await tester.sendEventToBinding(wheel.hover(tester.getCenter(list)));
          for (
            var i = 0;
            i < 20 && about.hitTestable().evaluate().isEmpty;
            i++
          ) {
            await tester.sendEventToBinding(wheel.scroll(const Offset(0, 120)));
            await tester.pumpAndSettle();
          }
          expect(about.hitTestable(), findsOneWidget);
          expect(tester.takeException(), isNull);
        }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

        testWidgets('the single list has a scrollbar', (tester) async {
          await setWindow(tester, 600);
          await tester.pumpWidget(
            app(
              mornye: true,
              home: Scaffold(
                body: SettingsTab(
                  remoteConfigService: AppRemoteConfigService(
                    client: MockClient((_) async => http.Response('{}', 200)),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.byType(Scrollbar), findsWidgets);
        }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

        testWidgets('keeps the single list in narrow panes', (tester) async {
          await setWindow(tester, 600);
          await tester.pumpWidget(
            app(
              mornye: true,
              home: Scaffold(
                body: SettingsTab(
                  remoteConfigService: AppRemoteConfigService(
                    client: MockClient((_) async => http.Response('{}', 200)),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('settings-category-list')),
            findsNothing,
          );
        });
      });
    }

    group('$style inspector', () {
      List<Override> playerOverrides({Stream<MediaItem?>? items}) => [
        currentMediaItemProvider.overrideWithBuild(
          (ref, notifier) => items ?? Stream.value(_track),
        ),
        playbackStateProvider.overrideWith(
          (ref) => Stream.value(PlaybackState()),
        ),
        playQueueProvider.overrideWith((ref) => Stream.value(const [_track])),
        systemVolumeProvider.overrideWith((ref) => Stream.value(0.5)),
        downloadQueueProvider.overrideWith(() => _Queue(const [])),
      ];

      Future<void> pumpShell(
        WidgetTester tester,
        double width, {
        Widget nowPlaying = const Center(child: Text('now playing')),
        Stream<MediaItem?>? items,
      }) async {
        await setWindow(tester, width);
        final navigatorKey = GlobalKey<NavigatorState>();
        await tester.pumpWidget(
          app(
            mornye: mornye,
            navigatorKey: navigatorKey,
            overrides: playerOverrides(items: items),
            home: Scaffold(
              body: DesktopShellLayout(
                destinations: const [
                  DesktopDestination(
                    tab: ShellTab.home,
                    icon: Icons.circle_outlined,
                    selectedIcon: Icons.circle,
                    label: 'home',
                  ),
                ],
                selected: ShellTab.home,
                onSelected: (_) {},
                // Destinations live in nested navigators, like the shell's.
                body: Navigator(
                  onGenerateRoute: (_) => PageRouteBuilder<void>(
                    pageBuilder: (_, _, _) =>
                        const Center(child: Text('content')),
                  ),
                ),
                nowPlaying: nowPlaying,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      Future<void> pressShortcut(
        WidgetTester tester,
        LogicalKeyboardKey key,
      ) async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.control);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
        await tester.sendKeyEvent(key);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.control);
        await tester.pumpAndSettle();
      }

      testWidgets('sits beside the content at 1400', (tester) async {
        await pumpShell(tester, 1400);
        final lyrics = find.byKey(const ValueKey('desktop-inspector-lyrics'));
        expect(lyrics, findsNothing);

        await _tapInPlayer(tester, 'desktop-player-lyrics');
        expect(lyrics, findsOneWidget);
        expect(
          tester.getSize(lyrics).width,
          mornye ? mornyeInspectorWidth : desktopInspectorWidth,
        );
        final content = tester.getRect(
          find.ancestor(
            of: find.text('content'),
            matching: find.byType(Center),
          ),
        );
        expect(content.right, tester.getRect(lyrics).left);
        // Mornye's side panel runs the window's height.
        if (mornye) expect(tester.getRect(lyrics).height, 800);

        await pressShortcut(tester, LogicalKeyboardKey.keyU);
        expect(lyrics, findsNothing);
        final upNext = find.byKey(const ValueKey('desktop-inspector-upNext'));
        expect(upNext, findsOneWidget);
        // Escape leaves an inspector beside the content open.
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(upNext, findsOneWidget);

        await _tapInPlayer(tester, 'desktop-player-up-next');
        expect(desktopInspectorPanel.value, isNull);
        expect(tester.takeException(), isNull);
      });

      if (mornye) {
        testWidgets('a full screen window puts the panel beside the content', (
          tester,
        ) async {
          desktopWindowFullScreen.value = true;
          addTearDown(() => desktopWindowFullScreen.value = false);
          await pumpShell(tester, 1400);
          await pressShortcut(tester, LogicalKeyboardKey.keyU);
          final upNext = find.byKey(const ValueKey('desktop-inspector-upNext'));
          expect(tester.getSize(upNext).width, mornyeInspectorWidth);
          expect(tester.getRect(upNext).height, 800);
          expect(tester.takeException(), isNull);
        });
      }

      if (!mornye) {
        testWidgets('sits beside a page with room for it and stays on Escape', (
          tester,
        ) async {
          await pumpShell(tester, 1000);
          await pressShortcut(tester, LogicalKeyboardKey.keyL);
          final lyrics = find.byKey(const ValueKey('desktop-inspector-lyrics'));
          final content = tester.getRect(
            find.ancestor(
              of: find.text('content'),
              matching: find.byType(Center),
            ),
          );
          expect(content.right, tester.getRect(lyrics).left);
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(lyrics, findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }

      // Material floats it once the page beside it would be under 560 dp.
      final narrow = mornye ? 1000.0 : 900.0;
      testWidgets('floats over the content at $narrow', (tester) async {
        await pumpShell(tester, narrow);
        await pressShortcut(tester, LogicalKeyboardKey.keyL);
        final lyrics = find.byKey(const ValueKey('desktop-inspector-lyrics'));
        expect(lyrics, findsOneWidget);
        final content = tester.getRect(
          find.ancestor(
            of: find.text('content'),
            matching: find.byType(Center),
          ),
        );
        expect(content.right, narrow);
        expect(tester.getRect(lyrics).right, narrow);
        expect(tester.getRect(lyrics).left, lessThan(content.right));

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(lyrics, findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('Now Playing covers the window and Escape returns', (
        tester,
      ) async {
        await pumpShell(tester, 1400);
        desktopNowPlayingOpen.value = true;
        await tester.pumpAndSettle();
        expect(find.text('now playing'), findsOneWidget);
        expect(find.text('content'), findsNothing);
        expect(find.text('home'), findsNothing);
        expect(
          tester.getSize(find.byKey(const ValueKey('desktop-now-playing'))),
          const Size(1400, 800),
        );

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text('now playing'), findsNothing);
        expect(find.text('content'), findsOneWidget);
      });

      if (mornye) {
        testWidgets('the Now Playing menu closes when the song changes', (
          tester,
        ) async {
          final items = StreamController<MediaItem?>();
          addTearDown(items.close);
          await pumpShell(
            tester,
            1400,
            nowPlaying: const DesktopNowPlaying(),
            items: items.stream,
          );
          items.add(_track);
          desktopNowPlayingOpen.value = true;
          await tester.pumpAndSettle();
          final l10n = AppLocalizations.of(
            tester.element(find.byType(DesktopNowPlaying)),
          );
          await tester.tap(
            findByTooltip(
              MaterialLocalizations.of(
                tester.element(find.byType(DesktopNowPlaying)),
              ).moreButtonTooltip,
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text(l10n.mornyeGetInfo), findsOneWidget);

          // Its actions would apply to the song that ended.
          items.add(
            const MediaItem(id: 'next', title: 'Next song', artist: 'Other'),
          );
          await tester.pumpAndSettle();
          expect(find.text('Next song'), findsWidgets);
          expect(find.text(l10n.mornyeGetInfo), findsNothing);
          expect(tester.takeException(), isNull);
        });

        testWidgets('the Now Playing menu opens the cover viewer', (
          tester,
        ) async {
          final items = StreamController<MediaItem?>();
          addTearDown(items.close);
          await pumpShell(
            tester,
            1400,
            nowPlaying: const DesktopNowPlaying(),
            items: items.stream,
          );
          items.add(_track.copyWith(artUri: Uri.file('/no/such/cover.jpg')));
          desktopNowPlayingOpen.value = true;
          await tester.pumpAndSettle();
          final now = tester.element(find.byType(DesktopNowPlaying));
          await tester.tap(
            findByTooltip(MaterialLocalizations.of(now).moreButtonTooltip),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text(AppLocalizations.of(now).coverViewerOpen));
          // The menu leaves, then the cover decodes for at most 250 ms.
          for (var frame = 0; frame < 20; frame++) {
            await tester.pump(const Duration(milliseconds: 50));
          }
          await tester.pumpAndSettle();
          expect(find.byType(CoverViewer), findsOneWidget);
          // Escape closes the viewer and leaves Now Playing open.
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
          await tester.pumpAndSettle();
          expect(find.byType(CoverViewer), findsNothing);
          expect(find.byType(DesktopNowPlaying), findsOneWidget);
          expect(tester.takeException(), isNull);
        });
      }

      testWidgets('Now Playing lines the timeline up with the cover', (
        tester,
      ) async {
        await pumpShell(tester, 1400, nowPlaying: const DesktopNowPlaying());
        desktopNowPlayingOpen.value = true;
        await tester.pumpAndSettle();
        // The Material backdrop blurs another copy of the artwork.
        final cover = tester.getRect(
          find.byWidgetPredicate(
            (widget) => widget is PlayerArtwork && widget.iconSize == 96,
          ),
        );
        final timeline = tester.getRect(find.byType(PlaybackSeekSlider));
        if (mornye) {
          // A 28% column; paused, the cover steps back to 73% of it.
          expect(timeline.width, closeTo(1400 * 0.28, 0.01));
          expect(cover.center.dx, closeTo(timeline.center.dx, 0.01));
          expect(cover.width, closeTo(timeline.width * 0.73, 0.01));
        } else {
          expect(timeline.left, cover.left);
          expect(timeline.right, cover.right);
        }
      });

      testWidgets('full screen opens lyrics in Now Playing', (tester) async {
        bindDesktopFullScreenLyrics();
        await pumpShell(tester, 1400, nowPlaying: const DesktopNowPlaying());
        final player = find.byKey(const ValueKey('desktop-now-playing'));
        final inspectorLyrics = find.byKey(
          const ValueKey('desktop-inspector-lyrics'),
        );

        // A window that is not full screen shows lyrics in the panel.
        await _tapInPlayer(tester, 'desktop-player-lyrics');
        expect(player, findsNothing);
        expect(inspectorLyrics, findsOneWidget);
        desktopInspectorPanel.value = null;

        desktopWindowFullScreen.value = true;
        await tester.pumpAndSettle();
        await _tapInPlayer(tester, 'desktop-player-lyrics');
        expect(player, findsOneWidget);
        expect(
          find.byKey(const ValueKey('desktop-now-playing-lyrics')),
          findsOneWidget,
        );
        expect(find.text('content'), findsNothing);

        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(player, findsNothing);
        expect(desktopInspectorPanel.value, isNull);
        expect(find.text('content'), findsOneWidget);

        // Entering full screen with lyrics open moves them into the player.
        desktopWindowFullScreen.value = false;
        desktopInspectorPanel.value = DesktopInspectorPanel.lyrics;
        await tester.pumpAndSettle();
        expect(inspectorLyrics, findsOneWidget);
        desktopWindowFullScreen.value = true;
        await tester.pumpAndSettle();
        expect(player, findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('desktop-now-playing-close')),
        );
        await tester.pumpAndSettle();
        expect(player, findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('nested navigators leave the chrome readable', (
        tester,
      ) async {
        final semantics = tester.ensureSemantics();
        await pumpShell(tester, 1400);
        expect(find.bySemanticsLabel('content'), findsOneWidget);
        expect(find.bySemanticsLabel(RegExp('home')), findsWidgets);
        semantics.dispose();
      });
    });

    testWidgets('$style downloads popover lists active downloads', (
      tester,
    ) async {
      await setWindow(tester, 1200);
      final queue = _Queue([
        _download(
          'a',
          'Running song',
          DownloadStatus.downloading,
          progress: 0.4,
        ),
        _download('b', 'Waiting song', DownloadStatus.queued),
        _download('c', 'Done song', DownloadStatus.completed, progress: 1),
      ]);
      final requested = <ShellTab>[];
      final links = <String>[];
      final owner = Object();
      ShellNavigationService.registerTabSelectionHandler(
        owner: owner,
        handler: requested.add,
        // Like the shell: only the Mornye sidebar has Library links.
        libraryLinkHandler: (id) {
          if (!mornye) return false;
          links.add(id);
          return true;
        },
      );
      addTearDown(
        () => ShellNavigationService.unregisterTabSelectionHandler(owner),
      );
      await tester.pumpWidget(
        app(
          mornye: mornye,
          overrides: [downloadQueueProvider.overrideWith(() => queue)],
          home: const Scaffold(body: Center(child: DesktopDownloadsButton())),
        ),
      );
      await tester.pump();
      expect(
        find.byKey(const ValueKey('desktop-downloads-progress')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('desktop-downloads-button')));
      await tester.pumpAndSettle();
      final popover = find.byKey(const ValueKey('desktop-downloads-popover'));
      expect(popover, findsOneWidget);
      expect(find.text('Running song'), findsOneWidget);
      expect(find.text('Waiting song'), findsOneWidget);
      expect(find.text('Done song'), findsNothing);
      expect(find.textContaining('40%'), findsOneWidget);

      await tester.tap(findByTooltip('Cancel download').first);
      expect(queue.cancelled, ['a']);

      await tester.tap(
        find.byKey(const ValueKey('desktop-downloads-show-all')),
      );
      await tester.pumpAndSettle();
      // Mornye opens its Downloads page, not whichever Library page was
      // open last.
      expect(requested, mornye ? isEmpty : [ShellTab.library]);
      expect(links, mornye ? ['downloads'] : isEmpty);
      expect(popover, findsNothing);
    });

    testWidgets('$style downloads popover builds only visible rows', (
      tester,
    ) async {
      await setWindow(tester, 1200);
      final queue = _Queue([
        for (var i = 0; i < 200; i++)
          _download('$i', 'Waiting song $i', DownloadStatus.queued),
      ]);
      await tester.pumpWidget(
        app(
          mornye: mornye,
          overrides: [downloadQueueProvider.overrideWith(() => queue)],
          home: const Scaffold(body: Center(child: DesktopDownloadsButton())),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('desktop-downloads-button')));
      await tester.pumpAndSettle();

      expect(find.text('Waiting song 0'), findsOneWidget);
      expect(find.byType(PlayerArtwork).evaluate().length, lessThan(20));
      expect(find.text('Waiting song 49'), findsNothing);
      final list = find.byKey(const ValueKey('desktop-downloads-list'));
      await tester.drag(list, const Offset(0, -4000));
      await tester.pumpAndSettle();
      expect(find.text('Waiting song 49'), findsOneWidget);
      expect(find.text('Waiting song 50'), findsNothing);
      expect(find.byType(PlayerArtwork).evaluate().length, lessThan(20));
      expect(
        find.byKey(const ValueKey('desktop-downloads-show-all')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('$style progress updates keep unrelated download rows', (
      tester,
    ) async {
      await setWindow(tester, 1200);
      final running = _download(
        'a',
        'Running song',
        DownloadStatus.downloading,
        progress: 0.4,
      );
      final queue = _Queue([
        running,
        _download('b', 'Waiting song', DownloadStatus.queued),
      ]);
      await tester.pumpWidget(
        app(
          mornye: mornye,
          overrides: [downloadQueueProvider.overrideWith(() => queue)],
          home: const Scaffold(body: Center(child: DesktopDownloadsButton())),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('desktop-downloads-button')));
      await tester.pumpAndSettle();
      final waitingTitle = tester.widget<Text>(find.text('Waiting song'));
      final list = tester.widget<ListView>(
        find.byKey(const ValueKey('desktop-downloads-list')),
      );

      queue.update(0, running.copyWith(progress: 0.7));
      await tester.pump();
      expect(find.textContaining('70%'), findsOneWidget);
      expect(tester.widget(find.text('Waiting song')), same(waitingTitle));
      expect(
        tester.widget(find.byKey(const ValueKey('desktop-downloads-list'))),
        same(list),
      );

      queue.update(0, running.copyWith(status: DownloadStatus.completed));
      await tester.pumpAndSettle();
      expect(find.text('Running song'), findsNothing);
      expect(find.text('Waiting song'), findsOneWidget);
      queue.replace([]);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('desktop-downloads-list')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('desktop-downloads-show-all')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('$style downloads button rebuilds only for its ring', (
      tester,
    ) async {
      final done = _download('c', 'Done song', DownloadStatus.completed);
      final queue = _Queue([
        _download('a', 'Running song', DownloadStatus.downloading),
        done,
      ]);
      await tester.pumpWidget(
        app(
          mornye: mornye,
          overrides: [downloadQueueProvider.overrideWith(() => queue)],
          home: const Scaffold(body: Center(child: DesktopDownloadsButton())),
        ),
      );
      final ring = find.byKey(const ValueKey('desktop-downloads-progress'));
      final idle = tester.widget<AppProgressIndicator>(ring);

      // A failed item changes the queue but not the count or the ring.
      queue.replace([
        _download('a', 'Running song', DownloadStatus.downloading),
        done,
        _download('d', 'Failed song', DownloadStatus.failed),
      ]);
      await tester.pump();
      expect(identical(tester.widget(ring), idle), isTrue);

      queue.replace([
        _download('a', 'Running song', DownloadStatus.downloading, progress: 1),
        done,
      ]);
      await tester.pump();
      expect(tester.widget<AppProgressIndicator>(ring).value, 1);
    });

    for (final desktop in [true, false]) {
      testWidgets(
        '$style sheet helper shows a ${desktop ? 'dialog' : 'sheet'}',
        (tester) async {
          debugDesktopPlatformOverride = desktop;
          await setWindow(tester, 1200);
          await tester.pumpWidget(
            app(
              mornye: mornye,
              home: Scaffold(
                body: Builder(
                  builder: (context) => Center(
                    child: TextButton(
                      onPressed: () => showAppBottomSheet<void>(
                        context: context,
                        title: 'Sheet title',
                        builder: (_) => const Text('Sheet body'),
                      ),
                      child: const Text('open'),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.tap(find.text('open'));
          await tester.pumpAndSettle();
          expect(find.text('Sheet body'), findsOneWidget);
          final dialog = find.byKey(const ValueKey('app-sheet-dialog'));
          if (desktop) {
            expect(dialog, findsOneWidget);
            expect(find.byType(BottomSheet), findsNothing);
            final surface = find
                .descendant(of: dialog, matching: find.byType(Material))
                .first;
            expect(
              tester.getSize(surface).width,
              lessThanOrEqualTo(appSheetDialogMaxWidth),
            );
            final rect = tester.getRect(surface);
            expect(rect.center.dx, closeTo(600, 1));
          } else {
            expect(dialog, findsNothing);
            expect(find.byType(BottomSheet), findsOneWidget);
          }
        },
      );
    }
  }
}
