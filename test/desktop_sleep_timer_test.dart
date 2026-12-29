import 'dart:math' as math;

import 'package:audio_service/audio_service.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RenderAnimatedOpacity;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/services/user_profile_store.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/desktop/desktop_commands.dart';
import 'package:mornye/widgets/desktop/desktop_inspector.dart';
import 'package:mornye/widgets/desktop/desktop_navigation.dart';
import 'package:mornye/widgets/desktop/desktop_player_bar.dart';
import 'package:mornye/widgets/desktop/keyboard_focus_ring.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/player_volume_control.dart';
import 'package:mornye/widgets/sleep_timer/desk/sleep_dial.dart';
import 'package:mornye/widgets/sleep_timer/desk/sleep_timer_card.dart';
import 'package:mornye/widgets/sleep_timer/desk/sleep_timer_host.dart';
import 'package:mornye/widgets/sleep_timer/sleep_flower.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';
import 'support/sleep_timer_player.dart';

class _Collections extends LibraryCollectionsNotifier {
  @override
  LibraryCollectionsState build() => LibraryCollectionsState(isLoaded: true);
}

const _song = MediaItem(
  id: 'track',
  title: 'A song',
  artist: 'An artist',
  duration: Duration(minutes: 4),
);

final _island = find.byKey(const ValueKey('desktop-player-island'));
final _menu = find.byKey(const ValueKey('desktop-player-more'));
final _card = find.byType(SleepTimerCard);
final _flower = find.byKey(const ValueKey('sleep-flower'));
final _pill = find.byKey(const ValueKey('sleep-timer-pill'));
final _more = find.byKey(const ValueKey('sleep-timer-more'));
final _off = find.byKey(const ValueKey('sleep-timer-off'));
final _dim = find.byKey(const ValueKey('sleep-timer-dim'));
final _pageButton = find.byKey(const ValueKey('desktop-now-playing-sleep'));

double _darkness(WidgetTester tester) => _dim.evaluate().isEmpty
    ? 0
    : tester.renderObject<RenderAnimatedOpacity>(_dim).opacity.value;

SleepFlower _shown(WidgetTester tester) => tester.widget<SleepFlower>(
  find.descendant(of: _flower, matching: find.byType(SleepFlower)),
);

/// The place on the flower's petals at [minutes] around its first row.
Offset _at(WidgetTester tester, double minutes) {
  final dial = tester.getRect(_flower);
  final angle = minutes / 60 * 2 * math.pi;
  return dial.center +
      Offset(math.sin(angle), -math.cos(angle)) *
          SleepFlower.radiusFor(dial.width) *
          .75;
}

/// The computer's shell with a song in its player.
Future<SleepTimerPlayer> _pump(
  WidgetTester tester, {
  Size size = const Size(1280, 800),
  bool mornye = false,
  bool still = false,
  Locale locale = const Locale('en'),
  TextDirection? direction,
  double text = 1,
  double interface = 1,
  MediaKind kind = MediaKind.song,
  ({Duration left, Duration total})? rest,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final player = SleepTimerPlayer();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        ...player.overrides,
        settingsProvider.overrideWith(
          () =>
              FixedSettingsNotifier(const AppSettings(playerMode: 'internal')),
        ),
        currentMediaItemProvider.overrideWithBuild(
          (ref, notifier) => Stream.value(_song),
        ),
        playbackStateProvider.overrideWith(
          (ref) => Stream.value(
            PlaybackState(processingState: AudioProcessingState.ready),
          ),
        ),
        activeRemotePlaybackProvider.overrideWithValue(null),
        systemVolumeProvider.overrideWith((ref) => Stream.value(.5)),
        desktopSidebarPlaylistsProvider.overrideWithValue(const []),
        desktopSidebarProfileProvider.overrideWithValue(
          const UserProfile(name: 'Ada Lovelace'),
        ),
        playerCollectionTrackProvider.overrideWith(
          (ref, item) async => Track(
            id: item.id,
            name: item.title,
            artistName: item.artist ?? '',
            albumName: '',
            duration: 240,
          ),
        ),
        libraryCollectionsProvider.overrideWith(_Collections.new),
        playerMediaKindProvider.overrideWithValue(kind),
        playerChaptersProvider.overrideWithValue(const []),
        playerSleepRestProvider.overrideWith((ref) => rest),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.light) : AppTheme.light(),
        locale: locale,
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => AdaptiveUiScaler(
          userScale: interface,
          child: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: still),
              child: Directionality(
                textDirection: direction ?? Directionality.of(context),
                child: KeyboardFocusRing(
                  child: AppScaffoldMessenger(child: child!),
                ),
              ),
            ),
          ),
        ),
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
            body: ListView(
              children: [
                for (var row = 0; row < 60; row++)
                  SizedBox(height: 40, child: Text('Row $row')),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return player;
}

Future<void> _open(
  WidgetTester tester, [
  SleepCardOrigin origin = SleepCardOrigin.more,
]) async {
  desktopSleepCard.value = origin;
  await tester.pumpAndSettle();
}

Future<TestPointer> _mouseAt(WidgetTester tester, Offset at) async {
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: at);
  addTearDown(mouse.removePointer);
  await tester.pumpAndSettle();
  return TestPointer(9, PointerDeviceKind.mouse)..hover(at);
}

/// Lets the clocks and the timers of the page end.
Future<void> _leave(WidgetTester tester, SleepTimerPlayer player) async {
  desktopSleepCard.value = null;
  desktopNowPlayingOpen.value = false;
  player.stop();
  await tester.pump(const Duration(seconds: 4));
  await tester.pumpAndSettle();
}

void main() {
  void reset() {
    desktopSleepCard.value = null;
    desktopSleepPillUp.value = false;
    desktopNowPlayingOpen.value = false;
    desktopInspectorPanel.value = null;
    desktopPlayerDismissed.value = false;
    desktopPlayerTucked.value = false;
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    debugDesktopPlatformOverride = true;
    reset();
  });

  tearDown(() {
    reset();
    debugDesktopPlatformOverride = null;
  });

  testWidgets('More opens the card at its button, inside the window', (
    tester,
  ) async {
    final player = await _pump(tester);
    await _mouseAt(tester, tester.getCenter(_island));
    await tester.tap(_menu);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sleep timer'));
    await tester.pumpAndSettle();
    final card = tester.getRect(_card);
    final island = tester.getRect(_island);
    expect(card.width, 340);
    expect(card.bottom, island.top - 10);
    expect(card.right, lessThanOrEqualTo(island.right));
    expect(card.right, greaterThan(tester.getCenter(_menu).dx));
    expect(
      find.text('Scroll on the flower, or type the minutes'),
      findsOneWidget,
    );
    expect(_shown(tester).number, '0');
    expect(_off, findsNothing);
    // Set with no OK, and it says when the music stops.
    await tester.tap(find.text('45 min'));
    await tester.pumpAndSettle();
    expect(player.calls, ['sleep:45']);
    expect(_card, findsOneWidget);
    expect(find.textContaining('Music stops at'), findsOneWidget);
    await tester.tap(_off);
    await tester.pumpAndSettle();
    expect(player.calls, ['sleep:45', 'sleepOff']);
    expect(_off, findsNothing);
    // A click beside it only closes it.
    await tester.tapAt(const Offset(500, 200));
    await tester.pumpAndSettle();
    expect(_card, findsNothing);
    expect(desktopSleepCard.value, isNull);
    await _leave(tester, player);
  });

  testWidgets('More names what a running timer does', (tester) async {
    final player = await _pump(tester);
    player.setSleepTimerEndOfSong();
    await _mouseAt(tester, tester.getCenter(_island));
    await tester.tap(_menu);
    await tester.pumpAndSettle();
    expect(find.text('Ends after this song'), findsOneWidget);
    await tester.tap(find.text('Sleep timer'));
    await tester.pumpAndSettle();
    expect(_card, findsOneWidget);
    await _leave(tester, player);
  });

  testWidgets('the Mornye style has neither the pill nor the card', (
    tester,
  ) async {
    final player = await _pump(tester, mornye: true);
    player.run(const Duration(seconds: 30));
    desktopSleepCard.value = SleepCardOrigin.more;
    await tester.pump(const Duration(seconds: 1));
    expect(_pill, findsNothing);
    expect(_card, findsNothing);
    expect(_dim, findsNothing);
    expect(desktopSleepPillUp.value, isFalse);
    await _leave(tester, player);
  });

  testWidgets('keys set the time and close the card', (tester) async {
    final player = await _pump(tester);
    await _open(tester);
    Future<void> press(LogicalKeyboardKey key) async {
      await tester.sendKeyEvent(key);
      await tester.pump();
    }

    await press(LogicalKeyboardKey.arrowUp);
    await press(LogicalKeyboardKey.arrowRight);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await press(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await press(LogicalKeyboardKey.arrowDown);
    expect(player.calls, ['sleep:5', 'sleep:10', 'sleep:25', 'sleep:20']);

    player.calls.clear();
    await press(LogicalKeyboardKey.digit4);
    await press(LogicalKeyboardKey.numpad8);
    expect(player.calls, ['sleep:4', 'sleep:48']);
    expect(_shown(tester).number, '48');
    // A digit after a rest starts a new number.
    await tester.pump(const Duration(milliseconds: 1200));
    await press(LogicalKeyboardKey.digit9);
    await press(LogicalKeyboardKey.digit9);
    await press(LogicalKeyboardKey.digit9);
    expect(player.calls.last, 'sleep:120');
    await tester.pump(const Duration(milliseconds: 1200));
    await press(LogicalKeyboardKey.digit0);
    expect(player.calls.last, 'sleepOff');
    await tester.pumpAndSettle();

    await press(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(_card, findsNothing);
    await _open(tester);
    await press(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_card, findsNothing);
    await _leave(tester, player);
  });

  testWidgets('Tab reaches the choices, and Enter presses one', (tester) async {
    final player = await _pump(tester);
    await _open(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(player.calls, ['sleep:15']);
    expect(_card, findsOneWidget);
    expect(tester.takeException(), isNull);
    await _leave(tester, player);
  });

  testWidgets('a notch of the wheel is a petal, and the page stays', (
    tester,
  ) async {
    final player = await _pump(tester);
    await _open(tester);
    final row = tester.getTopLeft(find.text('Row 2'));
    final mouse = await _mouseAt(tester, tester.getCenter(_flower));
    Future<void> turn(double down) async {
      await tester.sendEventToBinding(mouse.scroll(Offset(0, down)));
      await tester.pump();
    }

    await turn(-120);
    await turn(-120);
    await turn(-120);
    await turn(120);
    expect(player.calls, ['sleep:5', 'sleep:10', 'sleep:15', 'sleep:10']);
    // Beside the card nothing scrolls either.
    mouse.hover(const Offset(500, 300));
    await turn(400);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Row 2')), row);
    expect(_card, findsOneWidget);
    await _leave(tester, player);
  });

  testWidgets('a fine wheel is collected and cannot run away', (tester) async {
    final player = await _pump(tester);
    await _open(tester);
    final mouse = await _mouseAt(tester, tester.getCenter(_flower));
    var time = const Duration(seconds: 1);
    Future<void> turn(double down, int after) async {
      time += Duration(milliseconds: after);
      await tester.sendEventToBinding(
        mouse.scroll(Offset(0, down), timeStamp: time),
      );
    }

    for (var step = 0; step < 4; step++) {
      await turn(-9, 40);
    }
    expect(player.calls, ['sleep:5']);
    // A push that runs on for half a second at full speed.
    for (var step = 0; step < 60; step++) {
      await turn(-29, 8);
    }
    expect(player.calls.length, lessThan(10));
    await _leave(tester, player);
  });

  testWidgets('fingers on a trackpad open and fold petals', (tester) async {
    final player = await _pump(tester);
    await _open(tester);
    final fingers = await tester.createGesture(
      kind: PointerDeviceKind.trackpad,
    );
    final at = tester.getCenter(_flower);
    await fingers.panZoomStart(at);
    for (var up = 10.0; up <= 80; up += 10) {
      await fingers.panZoomUpdate(at, pan: Offset(0, -up));
    }
    expect(player.calls, ['sleep:5', 'sleep:10']);
    for (var up = 70.0; up >= 20; up -= 10) {
      await fingers.panZoomUpdate(at, pan: Offset(0, -up));
    }
    await fingers.panZoomEnd();
    expect(player.calls.last, 'sleep:5');
    await _leave(tester, player);
  });

  testWidgets('a petal says what it gives, and a click sets it', (
    tester,
  ) async {
    final player = await _pump(tester);
    await _open(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: _at(tester, 20));
    addTearDown(mouse.removePointer);
    await mouse.moveTo(_at(tester, 28));
    await tester.pumpAndSettle();
    expect(find.textContaining('30 min, until '), findsOneWidget);
    expect(player.calls, isEmpty);
    await mouse.down(_at(tester, 28));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(player.calls, ['sleep:30']);
    expect(find.textContaining('Music stops at'), findsOneWidget);
    await _leave(tester, player);
  });

  for (final (whole, time) in [
    (false, r'\d{1,2}:\d\d\s[AP]M'),
    (true, r'\d\d:\d\d'),
  ]) {
    testWidgets('the time follows a ${whole ? 24 : 12} hour clock', (
      tester,
    ) async {
      tester.platformDispatcher.alwaysUse24HourFormatTestValue = whole;
      addTearDown(tester.platformDispatcher.clearAlwaysUse24HourTestValue);
      final player = await _pump(tester);
      player.run(const Duration(minutes: 30));
      await _open(tester);
      final line = tester.widget<Text>(find.textContaining('Music stops at'));
      expect(line.data, matches(RegExp('^Music stops at $time\$')));
      await _leave(tester, player);
    });
  }

  testWidgets('a drag round goes on past an hour', (tester) async {
    final player = await _pump(tester);
    await _open(tester);
    final hand = await tester.startGesture(
      _at(tester, 12),
      kind: PointerDeviceKind.mouse,
    );
    for (var minutes = 14; minutes <= 74; minutes += 2) {
      await hand.moveTo(_at(tester, minutes.toDouble()));
    }
    await tester.pump();
    expect(_shown(tester).minutes, 75);
    // Nothing is set before the hand lets go.
    expect(player.calls, isEmpty);
    await hand.up();
    await tester.pumpAndSettle();
    expect(player.calls, ['sleep:75']);
    await _leave(tester, player);
  });

  test('a pointer past an hour means the petal it is on', () {
    const radius = 100.0;
    final middle = SleepFlower.sideFor(radius) / 2;
    Offset at(double minutes, double distance) {
      final angle = minutes / 60 * 2 * math.pi;
      return Offset(middle, middle) +
          Offset(math.sin(angle), -math.cos(angle)) * distance;
    }

    int petal(Offset position, {required bool secondRow}) =>
        SleepDial.petalAt(position, radius, secondRow: secondRow);
    expect(petal(at(12, 75), secondRow: false), 15);
    expect(petal(at(12, 20), secondRow: false), 0);
    expect(petal(at(12, 160), secondRow: false), 0);
    // The second row looks out between two petals of the first.
    expect(petal(at(5, 110), secondRow: true), 65);
    expect(petal(at(59, 110), secondRow: true), 120);
    expect(petal(at(12, 75), secondRow: true), 15);
  });

  testWidgets('the end of the song is offered and shown', (tester) async {
    final player = await _pump(
      tester,
      rest: (
        left: const Duration(minutes: 2, seconds: 24),
        total: const Duration(minutes: 4),
      ),
    );
    await _open(tester);
    await tester.tap(find.text('End of song'));
    await tester.pumpAndSettle();
    expect(player.calls, ['sleepItem']);
    expect(_shown(tester).number, '2:24');
    expect(find.text('Ends after this song'), findsOneWidget);
    await _leave(tester, player);
  });

  testWidgets('a station offers no end', (tester) async {
    final player = await _pump(tester, kind: MediaKind.radio);
    await _open(tester);
    expect(find.text('15 min'), findsOneWidget);
    expect(find.byKey(const ValueKey('sleep-timer-item-end')), findsNothing);
    player.setSleepTimer(const Duration(minutes: 15));
    await tester.pumpAndSettle();
    expect(_off, findsOneWidget);
    expect(find.textContaining('Playback stops at'), findsOneWidget);
    await _leave(tester, player);
  });

  testWidgets('the flower flies into a pill that keeps its place', (
    tester,
  ) async {
    final player = await _pump(tester);
    final height = tester.getSize(_island).height;
    await _open(tester);
    expect(_pill, findsNothing);
    await tester.tap(find.text('45 min'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    // One flower on its way: the card's is gone, the pill's not there yet.
    final hidden = tester
        .widgetList<Opacity>(
          find.ancestor(
            of: find.byType(SleepFlower),
            matching: find.byType(Opacity),
          ),
        )
        .where((widget) => widget.opacity == 0);
    expect(hidden.length, greaterThanOrEqualTo(2));
    await tester.pumpAndSettle();
    expect(find.text('45 min'), findsOneWidget);

    final rest = tester.getRect(_pill);
    final island = tester.getRect(_island);
    expect(rest.bottom, lessThan(island.top));
    expect(rest.right, closeTo(island.right, 1));
    expect(island.height, height);
    // The bar opens under the pointer, the pill stays.
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(_island));
    addTearDown(mouse.removePointer);
    await tester.pumpAndSettle();
    expect(tester.getRect(_island).width, greaterThan(island.width));
    expect(tester.getRect(_pill), rest);
    await mouse.moveTo(const Offset(600, 200));
    await tester.pumpAndSettle();

    await tester.tap(_pill);
    await tester.pumpAndSettle();
    expect(_card, findsOneWidget);
    expect(_pill, findsNothing);
    await _leave(tester, player);
  });

  testWidgets('messages stand above the pill', (tester) async {
    final player = await _pump(tester);
    final page = tester.element(find.text('Row 2'));
    player.setSleepTimer(const Duration(minutes: 20));
    await tester.pumpAndSettle();
    showAppSnackBar(page, content: const Text('a message'));
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.text('a message')).bottom,
      lessThan(tester.getRect(_pill).top),
    );
    await tester.pump(const Duration(seconds: 10));
    await _leave(tester, player);
    expect(desktopSleepPillUp.value, isFalse);
  });

  testWidgets('the last minute counts, darkens the bar, and says good night', (
    tester,
  ) async {
    final player = await _pump(tester);
    player.run(const Duration(minutes: 5));
    await tester.pumpAndSettle();
    expect(_more, findsNothing);
    expect(_darkness(tester), 0);
    player.run(const Duration(seconds: 20));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(_more, findsOneWidget);
    expect(_darkness(tester), inInclusiveRange(.2, .56));
    // Only the bar: the shade lies inside it.
    final shade = tester.getRect(_dim);
    final island = tester.getRect(_island);
    expect(island.expandToInclude(shade), island);
    await tester.tap(_more);
    await tester.pump(const Duration(seconds: 1));
    expect(player.calls, ['more:10']);
    expect(_more, findsNothing);

    player.run(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 1));
    player.fallAsleep();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Good night'), findsOneWidget);
    expect(find.text('Paused by the sleep timer'), findsOneWidget);
    expect(find.text('An artist'), findsNothing);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('Good night'), findsNothing);
    expect(_darkness(tester), closeTo(.3, .01));
    // It wakes under the pointer.
    final over = await _mouseAt(tester, tester.getCenter(_island));
    await tester.sendEventToBinding(
      over.hover(tester.getCenter(_island) + const Offset(2, 0)),
    );
    await tester.pumpAndSettle();
    expect(_darkness(tester), 0);
    // And tells the artist again once the music goes on.
    player.paused.value = false;
    await tester.pumpAndSettle();
    expect(find.text('An artist'), findsOneWidget);
    await _leave(tester, player);
  });

  testWidgets('nothing moves by itself, open or closed', (tester) async {
    final player = await _pump(tester);
    player.run(const Duration(minutes: 45));
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pump(const Duration(seconds: 20));
    expect(tester.binding.hasScheduledFrame, isFalse);
    await _open(tester);
    await tester.pump(const Duration(seconds: 20));
    expect(tester.binding.hasScheduledFrame, isFalse);
    await _leave(tester, player);
  });

  testWidgets('with reduced motion every state is there at once', (
    tester,
  ) async {
    final player = await _pump(tester, still: true);
    desktopSleepCard.value = SleepCardOrigin.more;
    await tester.pump();
    await tester.pump();
    final card = tester.getRect(_card);
    expect(card.width, 340);
    player.setSleepTimer(const Duration(minutes: 30));
    await tester.pump();
    desktopSleepCard.value = null;
    await tester.pump();
    await tester.pump();
    expect(_card, findsNothing);
    expect(_pill, findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isFalse);
    await _leave(tester, player);
  });

  testWidgets('a screen reader turns the flower and hears when it stops', (
    tester,
  ) async {
    final player = await _pump(tester);
    await _open(tester);
    // The card, then its flower.
    final flower = find.semantics.byPredicate((node) {
      final data = node.getSemanticsData();
      return data.flagsCollection.isSlider && data.label == 'Sleep timer';
    });
    tester.semantics.increase(flower);
    await tester.pumpAndSettle();
    expect(player.calls, ['sleep:5']);
    expect(flower.evaluate().single, isSemantics(value: '5 minutes'));
    expect(find.semantics.byLabel('15 min'), findsOne);
    desktopSleepCard.value = null;
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(_pill),
      isSemantics(isButton: true, label: 'Sleep timer'),
    );
    await _leave(tester, player);
  });

  testWidgets('the open player has its own button, card and pill', (
    tester,
  ) async {
    final player = await _pump(tester);
    desktopNowPlayingOpen.value = true;
    await tester.pumpAndSettle();
    await tester.tap(_pageButton);
    await tester.pumpAndSettle();
    final card = tester.getRect(_card);
    expect(card.right, 1280 - 20);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(player.calls, ['sleep:5']);
    // Escape closes the card first, the player stays.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_card, findsNothing);
    expect(desktopNowPlayingOpen.value, isTrue);
    // The pill took the button's place.
    expect(_pageButton, findsNothing);
    final page = _pill.hitTestable();
    expect(page, findsOneWidget);
    await tester.tap(page);
    await tester.pumpAndSettle();
    expect(_card, findsOneWidget);
    // The card goes with the player it stands on.
    desktopNowPlayingOpen.value = false;
    await tester.pumpAndSettle();
    expect(_card, findsNothing);
    await _leave(tester, player);
  });

  testWidgets('it follows the window while it opens and stands', (
    tester,
  ) async {
    final player = await _pump(tester);
    player.run(const Duration(minutes: 45));
    await tester.pumpAndSettle();
    desktopSleepCard.value = SleepCardOrigin.more;
    for (final size in const [
      Size(1000, 700),
      Size(700, 500),
      Size(420, 720),
      Size(1000, 420),
      Size(1600, 1000),
    ]) {
      await tester.pump(const Duration(milliseconds: 60));
      tester.view.physicalSize = size;
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.takeException(), isNull, reason: '$size');
      expect(desktopSleepCard.value, isNotNull, reason: '$size');
      expect(_card, findsOneWidget, reason: '$size');
    }
    await tester.pumpAndSettle();
    expect(tester.getRect(_card).bottom, tester.getRect(_island).top - 10);
    desktopSleepCard.value = null;
    await tester.pump(const Duration(milliseconds: 90));
    tester.view.physicalSize = const Size(900, 640);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      tester.getRect(_pill).right,
      closeTo(tester.getRect(_island).right, 1),
    );
    await _leave(tester, player);
  });

  for (final (name, size, locale, direction, text, interface) in const [
    ('a large window', Size(1600, 1000), Locale('en'), null, 1.0, 1.0),
    ('a small window', Size(900, 640), Locale('de'), null, 1.5, 1.0),
    ('a narrow window', Size(420, 720), Locale('de'), null, 1.5, 1.0),
    ('a low window', Size(1000, 420), Locale('de'), null, 1.5, 1.0),
    ('a larger interface', Size(1280, 800), Locale('en'), null, 1.0, 1.5),
    (
      'right to left',
      Size(1280, 800),
      Locale('en'),
      TextDirection.rtl,
      1.0,
      1.0,
    ),
    (
      'right to left, narrow',
      Size(420, 720),
      Locale('en'),
      TextDirection.rtl,
      1.5,
      1.0,
    ),
  ]) {
    testWidgets('the card and the pill fit $name', (tester) async {
      final player = await _pump(
        tester,
        size: size,
        locale: locale,
        direction: direction,
        text: text,
        interface: interface,
      );
      final window = Offset.zero & size;
      for (final page in [false, true]) {
        desktopNowPlayingOpen.value = page;
        await tester.pumpAndSettle();
        await _open(tester, page ? SleepCardOrigin.page : SleepCardOrigin.more);
        for (final minutes in [0, 95]) {
          if (minutes > 0) player.run(Duration(minutes: minutes));
          await tester.pumpAndSettle();
          final card = tester.getRect(_card);
          expect(window.expandToInclude(card), window, reason: '$card');
          expect(tester.takeException(), isNull);
        }
        desktopSleepCard.value = null;
        await tester.pumpAndSettle();
        player.run(const Duration(seconds: 40));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        final pill = tester.getRect(_pill.last);
        expect(window.expandToInclude(pill), window, reason: '$pill');
        if (!page && size.width < desktopNarrowBreakpoint) {
          // The page fades out from the pill's top, not behind it.
          final fade = find.byKey(const ValueKey('desktop-narrow-fade'));
          expect(tester.getRect(fade).top, lessThanOrEqualTo(pill.top));
        }
        expect(tester.takeException(), isNull);
        player.stop();
        await tester.pumpAndSettle();
      }
      await _leave(tester, player);
    });
  }
}
