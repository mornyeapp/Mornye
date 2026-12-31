import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/tv_idle_provider.dart';
import 'package:mornye/screens/tv/tv_player_page.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/tv/tv_idle_screen.dart';
import 'package:mornye/widgets/tv/tv_room.dart';
import 'package:mornye/widgets/tv_navigation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';

class _Controller implements MusicPlayerController {
  final calls = <String>[];

  @override
  Future<void> togglePlayPause(bool isPlaying) async =>
      calls.add(isPlaying ? 'pause' : 'play');

  @override
  Future<void> next() async => calls.add('next');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _song = MediaItem(
  id: 'song',
  title: 'Paper Moons',
  artist: 'Mira Solen',
  duration: Duration(minutes: 3),
);

void main() {
  late _Controller controller;

  setUp(() {
    debugAndroidTvOverride = true;
    controller = _Controller();
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(() => debugAndroidTvOverride = null);

  Future<void> pumpTv(
    WidgetTester tester,
    Widget child, {
    MediaItem? playing,
    bool idle = false,
  }) async {
    tester.view.physicalSize = const Size(960, 540);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(FixedSettingsNotifier.new),
          musicPlayerControllerProvider.overrideWithValue(controller),
          currentMediaItemProvider.overrideWithBuild(
            (ref, notifier) => Stream.value(playing),
          ),
          playbackStateProvider.overrideWith(
            (ref) => Stream.value(PlaybackState(playing: playing != null)),
          ),
          playbackPlayingProvider.overrideWith((ref) => playing != null),
          playbackLoadingProvider.overrideWith((ref) => false),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              navigationMode: NavigationMode.directional,
              padding: tvSafeInsets,
            ),
            child: TvIdleScreen(
              active: idle,
              child: TvNavigation(child: child!),
            ),
          ),
          home: Scaffold(body: TvRoom(child: child)),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  group('the menu of a held OK', () {
    final chosen = <String>[];
    ContextMenuAction action(
      String label, {
      MenuKind? kind,
      bool destructive = false,
      bool? switched,
    }) => ContextMenuAction(
      icon: Icons.star,
      label: label,
      kind: kind,
      destructive: destructive,
      switched: switched,
      onSelected: () => chosen.add(label),
    );

    Future<void> open(WidgetTester tester) async {
      chosen.clear();
      await pumpTv(
        tester,
        Builder(
          builder: (context) => TextButton(
            autofocus: true,
            onPressed: () => showContextMenu(
              context,
              position: Offset.zero,
              title: 'Paper Moons',
              subtitle: 'Mira Solen',
              groups: [
                [action('Remove', destructive: true)],
                [
                  action('Play', kind: MenuKind.play),
                  action('Play next', kind: MenuKind.playNext),
                ],
                [
                  action('Save cover', kind: MenuKind.saveCover),
                  action('Save lyrics', kind: MenuKind.saveLyrics),
                ],
                [action('Shuffle', switched: false)],
              ],
            ),
            child: const Text('Open'),
          ),
        ),
      );
      await press(tester, LogicalKeyboardKey.select);
    }

    testWidgets('stands at the right with its rows in one list', (
      tester,
    ) async {
      await open(tester);
      final play = tester.getRect(find.text('Play'));
      expect(play.left, greaterThan(960 - 352));
      double top(String label) => tester.getTopLeft(find.text(label)).dy;
      expect(top('Mira Solen'), lessThan(top('Play')));
      expect(top('Play'), lessThan(top('Play next')));
      expect(top('Shuffle'), lessThan(top('Remove')));
      // Two tools share a page.
      expect(find.text('Save cover'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('runs a row once it has left', (tester) async {
      await open(tester);
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.select);
      expect(chosen, ['Play next']);
      expect(find.text('Play'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('goes into a page and back with the arrows', (tester) async {
      await open(tester);
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.arrowDown);
      await press(tester, LogicalKeyboardKey.select);
      expect(find.text('Save cover'), findsOneWidget);
      expect(find.text('Play next'), findsNothing);
      await press(tester, LogicalKeyboardKey.arrowLeft);
      expect(find.text('Play next'), findsOneWidget);
      // The remote is back on the row the page belongs to.
      await press(tester, LogicalKeyboardKey.select);
      expect(find.text('Save cover'), findsOneWidget);
      final back = tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 400));
      await back;
      expect(find.text('Play next'), findsOneWidget);
      await press(tester, LogicalKeyboardKey.arrowLeft);
      expect(find.text('Play next'), findsNothing);
      expect(chosen, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a switch turns before the menu leaves', (tester) async {
      await open(tester);
      for (var i = 0; i < 3; i++) {
        await press(tester, LogicalKeyboardKey.arrowDown);
      }
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(chosen, ['Shuffle']);
      expect(find.text('Play next'), findsOneWidget);
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('Play next'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('the idle screen', () {
    var pressed = 0;
    Widget page() => Center(
      child: TextButton(
        autofocus: true,
        onPressed: () => pressed++,
        child: const Text('Page'),
      ),
    );

    testWidgets('covers a playing television, and the first key only wakes '
        'it', (tester) async {
      pressed = 0;
      await pumpTv(tester, page(), playing: _song, idle: true);
      await tester.pump(const Duration(minutes: TvIdleMinutes.usual));
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(find.byType(TvIdlePage), findsOneWidget);
      expect(find.text('Paper Moons'), findsOneWidget);
      expect(find.text('Page').hitTestable(), findsNothing);
      await press(tester, LogicalKeyboardKey.select);
      expect(find.byType(TvIdlePage), findsNothing);
      expect(pressed, 0);
      await press(tester, LogicalKeyboardKey.select);
      expect(pressed, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Back only wakes it', (tester) async {
      await pumpTv(tester, page(), playing: _song, idle: true);
      await tester.pump(const Duration(minutes: TvIdleMinutes.usual));
      await tester.pump(const Duration(seconds: 2));
      expect(find.byType(TvIdlePage), findsOneWidget);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(find.byType(TvIdlePage), findsNothing);
      expect(find.text('Page'), findsOneWidget);
    });

    testWidgets('stays away without music, and when set to never', (
      tester,
    ) async {
      await pumpTv(tester, page(), idle: true);
      await tester.pump(const Duration(minutes: 20));
      await tester.pump(const Duration(seconds: 2));
      expect(find.byType(TvIdlePage), findsNothing);

      SharedPreferences.setMockInitialValues({TvIdleMinutes.prefsKey: 0});
      await tester.pumpWidget(const SizedBox());
      await pumpTv(tester, page(), playing: _song, idle: true);
      await tester.pump(const Duration(minutes: 20));
      await tester.pump(const Duration(seconds: 2));
      expect(find.byType(TvIdlePage), findsNothing);
    });
  });

  group('the player', () {
    testWidgets('brings its controls with a key and lets them go', (
      tester,
    ) async {
      await pumpTv(
        tester,
        Builder(
          builder: (context) => TextButton(
            autofocus: true,
            onPressed: () => openTvPlayer(context),
            child: const Text('Open'),
          ),
        ),
        playing: _song,
      );
      await press(tester, LogicalKeyboardKey.select);
      expect(find.byType(TvPlayerPage), findsOneWidget);
      String? focused() => FocusManager.instance.primaryFocus?.debugLabel;
      expect(focused(), 'TV player');
      expect(find.text('Paper Moons'), findsWidgets);
      await press(tester, LogicalKeyboardKey.arrowDown);
      expect(focused(), 'TV player play');
      await press(tester, LogicalKeyboardKey.select);
      expect(controller.calls, ['pause']);
      await press(tester, LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.select);
      expect(controller.calls, ['pause', 'next']);
      for (final from in ['a button', 'the timeline']) {
        for (var i = 0; i < 14; i++) {
          await tester.pump(const Duration(milliseconds: 500));
        }
        expect(focused(), 'TV player', reason: 'after $from');
        await press(tester, LogicalKeyboardKey.arrowDown);
        expect(focused(), 'TV player play', reason: 'after $from');
        await press(tester, LogicalKeyboardKey.arrowDown);
        expect(focused(), 'TV player timeline');
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    });

    for (final own in [true, false]) {
      testWidgets(
        own
            ? 'keeps the cover it opened with for that song'
            : "leaves a playlist's picture once a song of it plays",
        (tester) async {
          const picture = Key('picture');
          await pumpTv(
            tester,
            Builder(
              builder: (context) => TextButton(
                autofocus: true,
                onPressed: () => openTvPlayer(
                  context,
                  starting: Future.value(),
                  intro: (
                    title: 'Paper Moons',
                    subtitle: 'Mira Solen',
                    cover: null,
                    art: (_, _) => const SizedBox(key: picture),
                    own: own,
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
            playing: _song,
          );
          await press(tester, LogicalKeyboardKey.select);
          expect(find.byKey(picture), findsOneWidget);
          for (var i = 0; i < 30; i++) {
            await tester.pump(const Duration(milliseconds: 100));
          }
          expect(find.byKey(picture), own ? findsOneWidget : findsNothing);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(seconds: 2));
        },
      );
    }
  });
}
