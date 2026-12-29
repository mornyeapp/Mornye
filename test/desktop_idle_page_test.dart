import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/lock_player_look.dart';
import 'package:mornye/models/lock_player_state.dart';
import 'package:mornye/models/outside_style.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/player_look_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/lock_player_feed.dart';
import 'package:mornye/widgets/desktop/desktop_idle_page.dart';
import 'package:mornye/widgets/lock_player/lock_look_page.dart';
import 'package:mornye/widgets/lock_player/lock_player_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

LockPlayerState _song({bool playing = true}) => LockPlayerState(
  song: const LockPlayerSong(id: 'a', title: 'Song', artist: 'Artist'),
  playing: playing,
);

void main() {
  late LockPlayerFeed feed;
  late ProviderContainer container;
  var taps = 0;

  Future<void> pump(
    WidgetTester tester, {
    bool enabled = true,
    Size size = const Size(1200, 800),
  }) async {
    SharedPreferences.setMockInitialValues({});
    taps = 0;
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    feed = LockPlayerFeed()..state.value = _song();
    container = ProviderContainer(
      overrides: [
        initialSettingsProvider.overrideWithValue(
          AppSettings(
            lockPlayer: LockPlayerLook(enabled: enabled, movingCovers: false),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) =>
              DesktopIdlePage(feed: feed, child: child!),
          home: Material(
            child: TextButton(
              onPressed: () => taps++,
              child: const Text('Play all'),
            ),
          ),
        ),
      ),
    );
  }

  final idle = find.byType(LockPlayerView);

  Future<void> leave(WidgetTester tester, Duration time) async {
    await tester.pump(time);
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('comes after its minutes and goes at the first movement', (
    tester,
  ) async {
    await pump(tester);
    await leave(tester, const Duration(minutes: 2));
    expect(idle, findsNothing);
    await leave(tester, const Duration(minutes: 1));
    expect(idle, findsOneWidget);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: const Offset(10, 10));
    await mouse.moveTo(const Offset(300, 300));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(idle, findsNothing);
  });

  testWidgets('a click that closes it does nothing under it', (tester) async {
    await pump(tester);
    await leave(tester, const Duration(minutes: 3));
    expect(idle, findsOneWidget);
    await tester.tapAt(tester.getCenter(find.text('Play all')));
    await leave(tester, const Duration(seconds: 1));
    expect(idle, findsNothing);
    expect(taps, 0);
    await tester.tap(find.text('Play all'));
    expect(taps, 1);
  });

  testWidgets('a key counts as use', (tester) async {
    await pump(tester);
    await leave(tester, const Duration(minutes: 2));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await leave(tester, const Duration(minutes: 2));
    expect(idle, findsNothing);
    await leave(tester, const Duration(minutes: 1));
    expect(idle, findsOneWidget);
  });

  testWidgets('waits for a song that plays', (tester) async {
    await pump(tester);
    feed.state.value = _song(playing: false);
    await leave(tester, const Duration(minutes: 5));
    expect(idle, findsNothing);
    feed.state.value = _song();
    await leave(tester, const Duration(seconds: 20));
    expect(idle, findsOneWidget);
  });

  testWidgets('stays away from the small player', (tester) async {
    await pump(tester, size: const Size(360, 200));
    await leave(tester, const Duration(minutes: 5));
    expect(idle, findsNothing);
  });

  testWidgets('one put together shows, without buttons, until a click', (
    tester,
  ) async {
    await pump(tester);
    container.read(lockLooksProvider.notifier).choose('bedside');
    await leave(tester, const Duration(minutes: 3));
    expect(idle, findsNothing);
    expect(find.byType(LockLookPage), findsOneWidget);
    expect(find.byTooltip('Pause'), findsNothing);
    await tester.tapAt(const Offset(600, 400));
    await leave(tester, const Duration(seconds: 1));
    expect(find.byType(LockLookPage), findsNothing);
    expect(taps, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('its style can be another than the app has', (tester) async {
    await pump(tester);
    await leave(tester, const Duration(minutes: 3));
    bool mornye() => tester.widget<LockPlayerView>(idle).mornye;
    expect(mornye(), isFalse);
    container
        .read(settingsProvider.notifier)
        .setLockPlayer(
          const LockPlayerLook(
            enabled: true,
            movingCovers: false,
            design: OutsideStyle.mornye,
          ),
        );
    await leave(tester, const Duration(minutes: 3));
    expect(mornye(), isTrue);
    expect(find.bySemanticsLabel('Pause'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('stays away while off', (tester) async {
    await pump(tester, enabled: false);
    await leave(tester, const Duration(minutes: 30));
    expect(idle, findsNothing);
    container
        .read(settingsProvider.notifier)
        .setLockPlayer(
          const LockPlayerLook(enabled: true, movingCovers: false),
        );
    await leave(tester, const Duration(minutes: 3));
    expect(idle, findsOneWidget);
  });
}
