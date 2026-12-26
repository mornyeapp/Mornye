import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/now_playing_screen.dart';
import 'package:mornye/widgets/up_next/up_next_hint.dart';
import 'package:mornye/widgets/up_next/up_next_page.dart';
import 'package:mornye/widgets/up_next/up_next_stage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/queue_player.dart';

QueuePlayer _player({int current = 0}) => QueuePlayer(
  [
    for (final title in ['One', 'Two', 'Three']) queueSong(title),
  ],
  current: current,
  position: const Duration(seconds: 20),
);

/// Opens the player over the page [pumpQueuePlayer] shows, as the mini
/// player does.
Future<UpNextStage> _open(
  WidgetTester tester,
  QueuePlayer player, {
  int shown = 0,
  bool still = false,
}) async {
  await pumpQueuePlayer(tester, player, still: still);
  SharedPreferences.setMockInitialValues({UpNextHint.memory: shown});
  final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
  unawaited(navigator.push(NowPlayingRoute(child: const NowPlayingScreen())));
  await tester.pump();
  final route = NowPlayingRoute.routeOf(
    tester.element(find.byType(UpNextHost, skipOffstage: false).last),
  )!;
  var frames = 0;
  while (!route.animation!.isCompleted) {
    await tester.pump(const Duration(milliseconds: 16));
    expect(frames++, lessThan(120));
  }
  // Its first frame is laid out offstage and reads as completed too.
  expect(frames, still ? 0 : greaterThan(10));
  await tester.pump();
  return tester.state<UpNextHostState>(find.byType(UpNextHost).last).stage;
}

Future<int?> _shown() async =>
    (await SharedPreferences.getInstance()).getInt(UpNextHint.memory);

/// Until the finger holds the player up.
Future<void> _lift(WidgetTester tester) => queueFrames(tester, 140);

void main() {
  testWidgets('an opened player shows once how its queue opens', (
    tester,
  ) async {
    final stage = await _open(tester, _player());
    // It waits for the player to be there, then a moment longer.
    await queueFrames(tester, 60);
    expect(stage.awake.value, isFalse);
    await _lift(tester);
    expect(stage.fold, closeTo(.27, .01));
    expect(stage.hint, 1);
    expect(stage.opened.value, isFalse);
    await queueFrames(tester, 160);
    expect(stage.fold, 0);
    expect(stage.hint, 0);
    expect(stage.awake.value, isFalse);
    expect(await _shown(), 1);
  });

  testWidgets('an interrupted queue hint lets go after a long frame', (
    tester,
  ) async {
    final player = _player();
    final stage = await _open(tester, player);
    await _lift(tester);
    expect(stage.pulling, isTrue);
    // The first frame back can be later than the entire hint.
    await tester.pump(const Duration(seconds: 5));
    await queueFrames(tester);
    expect(stage.pulling, isFalse);
    expect(stage.awake.value, isFalse);
    expect(stage.fold, 0);
    expect(stage.hint, 0);
    await tester.tapAt(const Offset(206, 731));
    expect(player.log, ['pause']);
  });

  testWidgets('an interrupted queue hint gives the modes back on rotation', (
    tester,
  ) async {
    // On the last showing no later hint can restore shuffle and repeat.
    final stage = await _open(tester, _player(), shown: UpNextHint.most - 1);
    await _lift(tester);
    expect(stage.hint, 1);
    expect(await _shown(), UpNextHint.most);
    final upright = tester.view.physicalSize;
    tester.view.physicalSize = Size(upright.height, upright.width);
    await queueFrames(tester, 3);
    expect(stage.awake.value, isFalse);
    tester.view.physicalSize = upright;
    await queueFrames(tester, 3);
    stage.open();
    await queueFrames(tester);
    expect(stage.opened.value, isTrue);
    expect(stage.hint, 0);
  });

  testWidgets('it stays away after three openings', (tester) async {
    final stage = await _open(tester, _player(), shown: UpNextHint.most);
    await _lift(tester);
    expect(stage.awake.value, isFalse);
    expect(await _shown(), UpNextHint.most);
  });

  testWidgets('it needs a song that plays next', (tester) async {
    final stage = await _open(tester, _player(current: 2));
    await _lift(tester);
    expect(stage.awake.value, isFalse);
    expect(await _shown(), 0);
  });

  testWidgets('a swipe on it opens the queue and is remembered', (
    tester,
  ) async {
    final stage = await _open(tester, _player());
    await _lift(tester);
    final finger = await tester.startGesture(const Offset(206, 700));
    for (var i = 0; i < 12; i++) {
      await finger.moveBy(const Offset(0, -22));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await finger.up();
    await queueFrames(tester);
    expect(stage.opened.value, isTrue);
    expect(stage.hint, 0);
    expect(await _shown(), UpNextHint.most);
  });

  testWidgets('a tap on the lifted player only ends it', (tester) async {
    final player = _player();
    final stage = await _open(tester, player);
    await _lift(tester);
    // The skip button lies here while the player is in its place.
    await tester.tapAt(const Offset(336, 731));
    await queueFrames(tester);
    expect(stage.fold, 0);
    expect(player.log, isEmpty);
    await tester.tapAt(const Offset(206, 731));
    expect(player.log, ['pause']);
  });

  testWidgets('a touch before it starts keeps it away', (tester) async {
    final player = _player();
    final stage = await _open(tester, player);
    await queueFrames(tester, 40);
    await tester.tapAt(const Offset(206, 731));
    await _lift(tester);
    expect(player.log, ['pause']);
    expect(stage.awake.value, isFalse);
    expect(await _shown(), 0);
  });

  testWidgets('closing the player ends it', (tester) async {
    final stage = await _open(tester, _player());
    await _lift(tester);
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pump();
    expect(stage.fold, 0);
    await queueFrames(tester);
    expect(find.byType(UpNextHint), findsOneWidget);
  });

  testWidgets('reduced motion says it in a message', (tester) async {
    final stage = await _open(tester, _player(), still: true);
    await _lift(tester);
    expect(stage.awake.value, isFalse);
    expect(
      find.descendant(
        of: find.byType(SnackBar),
        matching: find.text('Swipe up to see what plays next'),
      ),
      findsOneWidget,
    );
    expect(await _shown(), 1);
  });
}
