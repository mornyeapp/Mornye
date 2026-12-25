import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/widgets/app_switch.dart';
import 'package:mornye/widgets/player_gesture_regions.dart';
import 'package:mornye/widgets/player_playback_controls.dart'
    show PlayerPlaybackModeToolbar;
import 'package:mornye/widgets/player_queue_sheet.dart';
import 'package:mornye/widgets/up_next/up_next_look.dart' show inkOn;
import 'package:mornye/widgets/up_next/up_next_page.dart';
import 'package:mornye/widgets/up_next/up_next_stage.dart';

import 'support/queue_player.dart';

/// Two played songs, the playing one, three after it and two similar ones.
QueuePlayer _player({int current = 2}) => QueuePlayer(
  [
    for (final title in ['One', 'Two', 'Three', 'Four', 'Five', 'Six'])
      queueSong(title),
    for (final title in ['Seven', 'Eight']) queueSong(title, suggested: true),
  ],
  current: current,
  position: const Duration(seconds: 20),
);

Finder _row(String title) => find.bySemanticsLabel('$title, Artist');

Finder _key(String key) => find.byKey(ValueKey(key));

void main() {
  testWidgets('a phone opens its queue from More, not from the header', (
    tester,
  ) async {
    await pumpQueuePlayer(tester, _player());
    expect(find.byTooltip('Up next'), findsNothing);
    await tester.tap(find.byTooltip('More'));
    await queueFrames(tester);
    await tester.tap(find.text('Up next'));
    await queueFrames(tester);
    expect(find.byType(UpNextPage), findsOneWidget);
    expect(find.byType(PlayerQueueSheet), findsNothing);
    expect(_row('Four'), findsOneWidget);
  });

  testWidgets('the player folds under the finger and opens past halfway', (
    tester,
  ) async {
    await pumpQueuePlayer(tester, _player());
    final stage = upNextHost(tester).stage;
    final foot = tester.getCenter(find.byType(PlayerQueueSwipeRegion).last);
    final finger = await tester.startGesture(foot);
    await finger.moveBy(const Offset(0, -30));
    await finger.moveBy(const Offset(0, -60));
    await tester.pump();
    final first = stage.fold;
    expect(first, inExclusiveRange(0, .5));
    expect(stage.opened.value, isFalse);
    await finger.moveBy(const Offset(0, -200));
    await tester.pump();
    expect(stage.fold, greaterThan(first));
    expect(stage.opened.value, isTrue);
    await finger.up();
    await queueFrames(tester);
    expect(stage.fold, 1);
    expect(stage.covers.value, isTrue);
  });

  testWidgets('a short pull lets the player come back', (tester) async {
    await pumpQueuePlayer(tester, _player());
    final stage = upNextHost(tester).stage;
    final foot = tester.getCenter(find.byType(PlayerQueueSwipeRegion).last);
    await tester.timedDragFrom(
      foot,
      const Offset(0, -80),
      const Duration(milliseconds: 600),
    );
    await queueFrames(tester);
    expect(stage.fold, 0);
    expect(find.byType(UpNextPage), findsNothing);
  });

  testWidgets('pulling the list down, the card and back all close it', (
    tester,
  ) async {
    await pumpQueuePlayer(tester, _player());
    final stage = upNextHost(tester).stage;
    for (final close in [
      () => tester.drag(_row('Four'), const Offset(0, 330)),
      () => tester.tap(_key('up-next-card')),
      () => tester.tap(_key('up-next-close')),
      () => tester.binding.handlePopRoute(),
    ]) {
      await openUpNext(tester);
      await close();
      await queueFrames(tester);
      expect(stage.fold, 0);
      expect(find.byType(UpNextPage), findsNothing);
    }
  });

  testWidgets('the back gesture shows the player and may be taken back', (
    tester,
  ) async {
    await pumpQueuePlayer(tester, _player());
    await openUpNext(tester);
    final stage = upNextHost(tester).stage;
    Future<void> back(String method, [double progress = 0]) =>
        tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          'flutter/backgesture',
          const StandardMethodCodec().encodeMethodCall(
            MethodCall(
              method,
              method.endsWith('BackGesture') && !method.startsWith('commit')
                  ? {
                      'touchOffset': [5.0, 300.0],
                      'progress': progress,
                      'swipeEdge': 0,
                    }
                  : null,
            ),
          ),
          (_) {},
        );
    await back('startBackGesture');
    await back('updateBackGestureProgress', 1);
    await tester.pump();
    await back('cancelBackGesture');
    await queueFrames(tester);
    expect(stage.fold, 1);
    await back('startBackGesture');
    await back('commitBackGesture');
    await queueFrames(tester);
    expect(stage.fold, 0);
  });

  testWidgets('tapping a song plays it and it takes the card', (tester) async {
    final player = _player();
    await pumpQueuePlayer(tester, player);
    await openUpNext(tester);
    await tester.tap(_row('Five'));
    await queueFrames(tester);
    expect(player.log, ['play 4']);
    expect(_row('Six'), findsOneWidget);
    expect(find.bySemanticsLabel('Five, Artist'), findsOneWidget);
    expect(
      tester.getRect(find.bySemanticsLabel('Five, Artist')).top,
      lessThan(tester.getRect(_row('Six')).top),
    );
  });

  testWidgets('a held song moves with the finger', (tester) async {
    final player = _player();
    await pumpQueuePlayer(tester, player);
    await openUpNext(tester);
    final six = tester.getCenter(_row('Six'));
    final finger = await tester.startGesture(six);
    await queueFrames(tester, 30);
    for (var i = 0; i < 8; i++) {
      await finger.moveTo(
        Offset.lerp(six, tester.getCenter(_row('Four')), (i + 1) / 8)!,
      );
      await queueFrames(tester, 2);
    }
    await finger.up();
    await queueFrames(tester);
    expect(player.log, ['move 5 3']);
    expect(player.titles.sublist(3, 6), ['Six', 'Four', 'Five']);
  });

  testWidgets('the grip moves a song at once', (tester) async {
    final player = _player();
    await pumpQueuePlayer(tester, player);
    await openUpNext(tester);
    final row = tester.getRect(_row('Four'));
    final finger = await tester.startGesture(
      Offset(row.right - 20, row.center.dy),
    );
    for (var i = 0; i < 6; i++) {
      await finger.moveBy(const Offset(0, 15));
      await queueFrames(tester, 2);
    }
    await finger.up();
    await queueFrames(tester);
    expect(player.log, ['move 3 4']);
  });

  testWidgets('a similar song dragged up is chosen', (tester) async {
    final player = _player();
    await pumpQueuePlayer(
      tester,
      player,
      settings: const AppSettings(autoplay: true),
    );
    await openUpNext(tester);
    final row = tester.getRect(_row('Seven'));
    final finger = await tester.startGesture(
      Offset(row.right - 20, row.center.dy),
    );
    final to = tester.getCenter(_row('Five')).dy;
    for (var i = 0; i < 8; i++) {
      await finger.moveBy(Offset(0, (to - row.center.dy) / 8));
      await queueFrames(tester, 2);
    }
    await finger.up();
    await queueFrames(tester);
    expect(player.log.single, endsWith('chosen'));
    expect(player.titles.indexOf('Seven'), lessThan(6));
  });

  testWidgets('a swipe removes a song and Undo brings it back', (tester) async {
    final player = _player();
    await pumpQueuePlayer(tester, player);
    await openUpNext(tester);
    await tester.drag(_row('Five'), const Offset(-160, 0));
    await queueFrames(tester);
    expect(player.log, ['remove 4']);
    expect(_row('Five'), findsNothing);
    expect(find.text('Removed Five'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await queueFrames(tester);
    expect(player.titles[4], 'Five');
    expect(_row('Five'), findsOneWidget);
  });

  testWidgets('the other way it plays next, without a second copy', (
    tester,
  ) async {
    final player = _player();
    await pumpQueuePlayer(tester, player);
    await openUpNext(tester);
    await tester.drag(_row('Six'), const Offset(160, 0));
    await queueFrames(tester);
    expect(player.log, ['move 5 3 chosen']);
    expect(player.titles.where((title) => title == 'Six'), hasLength(1));
    expect(find.text('Six plays next'), findsOneWidget);
  });

  testWidgets('a message leaves with the page', (tester) async {
    await pumpQueuePlayer(tester, _player());
    await openUpNext(tester);
    await tester.drag(_row('Five'), const Offset(-160, 0));
    await queueFrames(tester);
    expect(find.text('Undo'), findsOneWidget);
    final stage = upNextHost(tester).stage..close();
    while (stage.fold > .06) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.byType(UpNextPage), findsOneWidget);
    expect(find.text('Undo'), findsNothing);
    await queueFrames(tester);
    expect(tester.takeException(), isNull);
  });

  test('light and dark words never fade into what they lie on', () {
    double contrast(Color a, Color b) {
      final (x, y) = (a.computeLuminance(), b.computeLuminance());
      return (x > y ? x + .05 : y + .05) / (x > y ? y + .05 : x + .05);
    }

    const black = Color(0xFF000000);
    const white = Color(0xFFFFFFFF);
    const card = Color(0xFFD0D0D0);
    var faint = 0;
    for (var i = 0; i <= 100; i++) {
      final ground = Color.lerp(black, card, i / 100)!;
      if (contrast(inkOn(ground, white, black, i / 100), ground) < 3) faint++;
    }
    expect(faint, lessThan(6));
    expect(inkOn(black, white, black, 0), white);
    expect(inkOn(card, white, black, 1), black);
  });

  testWidgets('with Swipe songs to queue off, only removal swipes', (
    tester,
  ) async {
    final player = _player();
    await pumpQueuePlayer(
      tester,
      player,
      settings: const AppSettings(swipeToQueue: false),
    );
    await openUpNext(tester);
    await tester.drag(_row('Six'), const Offset(160, 0));
    await queueFrames(tester);
    expect(player.log, isEmpty);
    await tester.drag(_row('Six'), const Offset(-160, 0));
    await queueFrames(tester);
    expect(player.log, ['remove 5']);
  });

  testWidgets('a locked queue only plays', (tester) async {
    final player = _player();
    await pumpQueuePlayer(
      tester,
      player,
      settings: const AppSettings(queueLocked: true),
    );
    await openUpNext(tester);
    await tester.drag(_row('Five'), const Offset(-160, 0));
    await tester.timedDragFrom(
      tester.getCenter(_row('Five')),
      const Offset(150, 0),
      const Duration(seconds: 1),
    );
    await queueFrames(tester);
    expect(player.log, isEmpty);
    await tester.tap(_row('Five'));
    expect(player.log, ['play 4']);
  });

  testWidgets('the played songs wait behind their button', (tester) async {
    final player = _player();
    await pumpQueuePlayer(tester, player);
    await openUpNext(tester);
    expect(_row('One'), findsNothing);
    await tester.tap(_key('up-next-played'));
    await queueFrames(tester);
    expect(_row('One'), findsOneWidget);
    expect(
      tester.getRect(_row('Two')).bottom,
      lessThan(tester.getRect(_key('up-next-card')).top),
    );
    await tester.tap(_row('One'));
    expect(player.log, ['play 0']);
    await queueFrames(tester);
    // Nothing played before it.
    expect(_key('up-next-played'), findsNothing);
  });

  testWidgets('the card plays, pauses and seeks', (tester) async {
    final player = _player();
    await pumpQueuePlayer(tester, player);
    await openUpNext(tester);
    await tester.tap(_key('up-next-play'));
    await queueFrames(tester);
    final line = tester.getRect(_key('up-next-seek'));
    await tester.tapAt(line.center);
    await queueFrames(tester);
    expect(player.log, ['pause', 'seek 100']);
    // The bottom of the player has not taken either of them.
    expect(upNextHost(tester).stage.fold, 1);
  });

  testWidgets('Autoplay has its switch between the songs', (tester) async {
    await pumpQueuePlayer(
      tester,
      _player(),
      settings: const AppSettings(autoplay: true),
    );
    await openUpNext(tester);
    expect(find.text('Similar songs follow'), findsOneWidget);
    final row = tester.getRect(find.byType(AppSwitch)).center.dy;
    expect(row, greaterThan(tester.getRect(_row('Six')).bottom));
    expect(row, lessThan(tester.getRect(_row('Seven')).top));
    await tester.tap(find.byType(AppSwitch));
    await queueFrames(tester);
    expect(tester.widget<AppSwitch>(find.byType(AppSwitch)).value, isFalse);
  });

  testWidgets('a queue without a next song offers the Library', (tester) async {
    await pumpQueuePlayer(tester, QueuePlayer([queueSong('Only')]));
    await openUpNext(tester);
    expect(find.text('Shuffle library'), findsOneWidget);
    expect(_key('up-next-played'), findsNothing);
    expect(
      find.bySemanticsLabel(RegExp('^Up next, Last song, ends at')),
      findsOneWidget,
    );
  });

  testWidgets('a screen reader moves and removes songs with actions', (
    tester,
  ) async {
    final player = _player();
    await pumpQueuePlayer(tester, player);
    await openUpNext(tester);
    void act(String title, String action) {
      final node = tester.getSemantics(_row(title));
      final id = CustomSemanticsAction.getIdentifier(
        CustomSemanticsAction(label: action),
      );
      expect(node.getSemanticsData().customSemanticsActionIds, contains(id));
      tester.binding.performSemanticsAction(
        SemanticsActionEvent(
          type: SemanticsAction.customAction,
          viewId: tester.view.viewId,
          nodeId: node.id,
          arguments: id,
        ),
      );
    }

    act('Five', 'Move up');
    await queueFrames(tester);
    act('Five', 'Move down');
    await queueFrames(tester);
    act('Six', 'Play next');
    await queueFrames(tester);
    act('Four', 'Remove from Queue');
    await queueFrames(tester);
    expect(player.log, ['move 4 3', 'move 3 4', 'move 5 3 chosen', 'remove 4']);
  });

  testWidgets('reduced motion swaps the pages at once', (tester) async {
    await pumpQueuePlayer(tester, _player(), still: true);
    final stage = upNextHost(tester).stage;
    upNextHost(tester).open();
    await tester.pump();
    expect(stage.fold, 1);
    expect(_row('Four'), findsOneWidget);
    await tester.tap(_key('up-next-close'));
    await tester.pump();
    expect(stage.fold, 0);
  });

  testWidgets('an episode has no shuffle, Autoplay or Library offer', (
    tester,
  ) async {
    await pumpQueuePlayer(
      tester,
      QueuePlayer([
        for (final title in ['One', 'Two']) queueSong(title, kind: 'episode'),
      ]),
    );
    await openUpNext(tester);
    expect(find.byType(PlayerPlaybackModeToolbar), findsNothing);
    expect(find.byType(AppSwitch), findsNothing);
  });

  testWidgets('turning the phone gives every part back to the player', (
    tester,
  ) async {
    await pumpQueuePlayer(tester, _player());
    await openUpNext(tester);
    final upright = tester.view.physicalSize;
    tester.view.physicalSize = Size(upright.height, upright.width);
    await queueFrames(tester);
    expect(find.byType(UpNextPage), findsNothing);
    final parts = find.byType(UpNextPart);
    expect(parts, findsWidgets);
    for (var i = 0; i < parts.evaluate().length; i++) {
      expect(parts.at(i), isNot(paintsNothing));
    }
    tester.view.physicalSize = upright;
    await queueFrames(tester);
    expect(upNextHost(tester).stage.fold, 0);
    await openUpNext(tester);
    expect(_row('Four'), findsOneWidget);
  });

  testWidgets('a phone on its side and a tablet keep the sheet', (
    tester,
  ) async {
    for (final size in const [Size(915, 412), Size(800, 1280)]) {
      await pumpQueuePlayer(tester, _player(), size: size);
      expect(upNextHost(tester).open(), isFalse);
      await tester.tap(find.byTooltip('Up next'));
      await queueFrames(tester);
      expect(find.byType(PlayerQueueSheet), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    }
  });
}
