import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/lock_screen_main.dart';
import 'package:mornye/models/lock_player_look.dart';
import 'package:mornye/models/lock_player_state.dart';
import 'package:mornye/widgets/lock_player/lock_player_view.dart';

const _channel = MethodChannel('com.zarz.mornye/lock_page');

LockPlayerState _song(String title) => LockPlayerState(
  song: LockPlayerSong(id: title, title: title, artist: 'Artist'),
  playing: true,
  position: const Duration(seconds: 1),
);

void main() {
  final asked = <MethodCall>[];

  Future<void> tell(WidgetTester tester, String method, Object? value) async {
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      _channel.name,
      _channel.codec.encodeMethodCall(MethodCall(method, value)),
      (_) {},
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> pump(WidgetTester tester) async {
    asked.clear();
    tester.view
      ..physicalSize = const Size(400, 860)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (
      call,
    ) async {
      asked.add(call);
      return null;
    });
    await tester.pumpWidget(const LockScreenApp());
  }

  testWidgets('asks for its picture, then follows what it is told', (
    tester,
  ) async {
    tester.binding.resetFirstFrameSent();
    await pump(tester);
    expect(asked.single.method, 'ready');
    expect(tester.binding.sendFramesToEngine, isFalse);
    expect(find.byType(LockPlayerView), findsNothing);

    // A wake can arrive before the app sends its first snapshot.
    await tell(tester, 'show', {'awake': true});
    expect(tester.binding.sendFramesToEngine, isFalse);
    await tell(tester, 'show', {
      'look': {
        ...const LockPlayerLook(
          enabled: true,
          style: LockPlayerStyle.cover,
        ).toJson(),
        'locale': 'de',
        'theme': 'light',
        'mornye': true,
        'calm': true,
      },
      'state': _song('Paper Moons').toMap(),
      'awake': true,
    });
    expect(tester.binding.sendFramesToEngine, isTrue);
    final page = tester.widget<LockPlayerView>(find.byType(LockPlayerView));
    expect(page.style, LockPlayerStyle.cover);
    expect(page.light, isTrue);
    expect(page.mornye, isTrue);
    expect(page.awake, isTrue);
    expect(page.calm, isTrue);
    // The app's language, not the phone's.
    expect(find.bySemanticsLabel('Nächster Titel'), findsOneWidget);
    expect(find.bySemanticsLabel('Paper Moons, Artist'), findsOneWidget);

    // Only what changed comes, and the rest stays.
    await tell(tester, 'show', {'state': _song('Glass Hour').toMap()});
    expect(find.bySemanticsLabel('Glass Hour, Artist'), findsOneWidget);
    expect(
      tester.widget<LockPlayerView>(find.byType(LockPlayerView)).style,
      LockPlayerStyle.cover,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('an unlock before the first picture releases the wait', (
    tester,
  ) async {
    tester.binding.resetFirstFrameSent();
    await pump(tester);
    await tell(tester, 'show', {'state': _song('Paper Moons').toMap()});
    expect(tester.binding.sendFramesToEngine, isFalse);
    await tester.pumpWidget(const SizedBox());
    expect(tester.binding.sendFramesToEngine, isTrue);
  });

  testWidgets('its buttons reach the player, and Back steps aside', (
    tester,
  ) async {
    await pump(tester);
    await tell(tester, 'show', {
      'look': const LockPlayerLook(enabled: true).toJson(),
      'state': _song('Paper Moons').toMap(),
      'awake': true,
    });
    asked.clear();
    await tester.tapAt(tester.getCenter(find.bySemanticsLabel('Next track')));
    await tester.pump(const Duration(seconds: 1));
    expect(asked.single.method, 'command');
    // No next song is known, so the player decides.
    expect(asked.single.arguments, {'name': 'next', 'value': 0});

    asked.clear();
    await tester.binding.handlePopRoute();
    expect(asked.single.method, 'aside');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  });
}
