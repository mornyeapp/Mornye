import 'dart:convert';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/lock_screen_main.dart';
import 'package:mornye/models/lock_look_ready.dart';
import 'package:mornye/models/lock_player_look.dart';
import 'package:mornye/models/lock_player_state.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/services/look_pictures.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/lock_player/lock_look_page.dart';
import 'package:mornye/widgets/lock_player/lock_player_stage.dart';
import 'package:mornye/widgets/lock_player/lock_player_view.dart';
import 'package:mornye/widgets/player_look/look_clock.dart';
import 'package:mornye/widgets/player_look/look_controls.dart';
import 'package:mornye/widgets/player_look/look_playback.dart';
import 'package:mornye/widgets/player_look/look_player.dart';
import 'package:mornye/widgets/player_look/look_words.dart';

const _channel = MethodChannel('com.zarz.mornye/lock_page');

LockPlayerSong _song(String title) => LockPlayerSong(
  id: title,
  title: title,
  artist: 'Artist',
  length: const Duration(minutes: 3),
);

LockPlayerState _state({
  String title = 'Second',
  String? previous = 'First',
  String? next = 'Third',
  List<String> later = const [],
  int seconds = 1,
  double speed = 1,
}) => LockPlayerState(
  song: _song(title),
  previous: previous == null ? null : _song(previous),
  next: next == null ? null : _song(next),
  later: [for (final title in later) _song(title)],
  index: 1,
  playing: true,
  position: Duration(seconds: seconds),
  at: DateTime.now().millisecondsSinceEpoch,
  speed: speed,
  canLove: true,
);

const _lyrics = LockPlayerLyrics('Second', [
  LockPlayerLine(0, 'Hold the line', [(0, 0), (.4, 5), (.8, 9)]),
  LockPlayerLine(4, 'until the morning'),
]);

/// One people made from a ready one.
PlayerLook _own(String base) => readyLockLooks
    .firstWhere((look) => look.id == base)
    .copyWith(id: '$base-1', base: base);
final _record = _own('record');

Finder _button(String name) => find.byWidgetPredicate(
  (widget) => widget is LookKey && widget.tooltip == name,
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
    await tester.pump(const Duration(milliseconds: 600));
  }

  Future<void> pump(
    WidgetTester tester, {
    PlayerLook? look,
    LockPlayerState? state,
    LockPlayerLyrics lyrics = _lyrics,
    bool swipeSkips = true,
    String? palette,
  }) async {
    asked.clear();
    tester.view
      ..physicalSize = const Size(412, 915)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (
      call,
    ) async {
      asked.add(call);
      return null;
    });
    await tester.pumpWidget(const LockScreenApp());
    await tell(tester, 'show', {
      'look': {
        ...LockPlayerLook(enabled: true, swipeSkips: swipeSkips).toJson(),
        'own': jsonEncode((look ?? _record).toJson()),
        'files': 'no such folder',
        'color': 0xff2266aa,
        'palette': ?palette,
        'font': '',
        'customize': true,
        'calm': true,
      },
      'state': (state ?? _state()).toMap(),
      'lyrics': lyrics.toMap(),
      'awake': true,
    });
    asked.clear();
  }

  Future<void> close(WidgetTester tester) async {
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  LookPlayback playback(WidgetTester tester) =>
      LookPlayback.of(tester.element(find.byType(LookPlayer)));

  List<(String, int)> commands() => [
    for (final call in asked)
      if (call.arguments case {
        'name': final String name,
        'value': final int to,
      })
        (name, to),
  ];

  testWidgets('shows the time, the song and what the player tells', (
    tester,
  ) async {
    await pump(tester);
    expect(find.byType(LockPlayerView), findsNothing);
    expect(find.byType(LookClockView), findsOneWidget);
    expect(find.textContaining('Second', findRichText: true), findsWidgets);
    expect(playback(tester).playing, isTrue);
    expect(playback(tester).next.single.title, 'Third');

    await tester.tap(_button('Pause'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(commands(), [('toggle', 0)]);
    // It does not wait for the player.
    expect(playback(tester).playing, isFalse);
    await close(tester);
  });

  testWidgets('its theme grows out of the color as the app does', (
    tester,
  ) async {
    for (final palette in [null, ...AccentPalette.values]) {
      await pump(tester, palette: palette?.name);
      final stage = find.byType(LockPlayerStage);
      final theme = tester.widget<LockPlayerStage>(stage).own!.$2;
      expect(
        theme.colorScheme.primary,
        AppTheme.seedScheme(
          const Color(0xff2266aa),
          theme.brightness,
          palette: palette ?? AccentPalette.calm,
        ).primary,
      );
      await close(tester);
    }
  });

  testWidgets('a sideways pull follows the first move and can be caught', (
    tester,
  ) async {
    await pump(tester);
    double shift() =>
        tester.widget<LookSwipe>(find.byType(LookSwipe)).offset.value;
    final start = tester.getCenter(find.byType(LookClockView));
    final finger = await tester.startGesture(start);
    await finger.moveBy(const Offset(-46, 0));
    await tester.pump();
    expect(shift(), closeTo(-23.66, .15));
    await finger.moveBy(const Offset(-136, 0));
    await finger.cancel();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 32));
    final caught = shift();
    expect(caught, lessThan(-45));
    final again = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 72));
    expect(shift(), closeTo(caught, .01));
    await again.moveBy(const Offset(32, 0));
    await tester.pump();
    expect(shift(), greaterThan(caught));
    expect(shift(), lessThan(caught + 19));
    await again.cancel();
    await settle(tester);
    expect(shift(), 0);
    expect(commands(), isEmpty);
    await close(tester);
  });

  testWidgets('a pull up follows the first move and can be caught', (
    tester,
  ) async {
    await pump(tester);
    double y() => tester.getCenter(find.byType(LookPlayer)).dy;
    final rest = y();
    const start = Offset(206, 600);
    final finger = await tester.startGesture(start);
    await finger.moveBy(const Offset(0, -56));
    await tester.pump();
    expect(y() - rest, closeTo(-56 * .9 * 1.02, .5));
    await finger.moveBy(const Offset(0, -90));
    await finger.cancel();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 32));
    final caught = y();
    final again = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 72));
    expect(y(), closeTo(caught, .01));
    await again.moveBy(const Offset(0, 42));
    await tester.pump();
    expect(y() - caught, closeTo(42 * .9 * 1.02, 3));
    await again.cancel();
    await settle(tester);
    expect(y(), closeTo(rest, .01));
    expect(asked, isEmpty);
    await close(tester);
  });

  testWidgets('a swipe goes to the next song at once', (tester) async {
    await pump(tester, state: _state(later: ['Fourth']));
    await tester.fling(find.byType(LookClockView), const Offset(-220, 0), 1200);
    await tester.pump(const Duration(milliseconds: 600));
    expect(commands(), [('skip', 1)]);
    expect(asked.single.arguments, containsPair('index', 2));
    expect(asked.single.arguments, containsPair('id', 'Third'));
    expect(playback(tester).title, 'Third');
    expect(playback(tester).index, 2);
    expect(playback(tester).next.single.title, 'Fourth');

    // What the player still says about the song before is late.
    await tell(tester, 'show', {'state': _state(seconds: 2).toMap()});
    expect(playback(tester).title, 'Third');
    await tell(tester, 'show', {
      'state': _state(title: 'Third', previous: 'Second', next: null).toMap(),
    });
    expect(playback(tester).title, 'Third');
    expect(playback(tester).next, isEmpty);
    await close(tester);
  });

  testWidgets('cancelling past the threshold never unlocks or steps aside', (
    tester,
  ) async {
    await pump(tester);
    for (final dy in [-292.0, 292.0]) {
      final finger = await tester.startGesture(const Offset(206, 500));
      await finger.moveBy(Offset(0, dy));
      await tester.pump();
      await finger.cancel();
      await settle(tester);
      expect(asked, isEmpty);
      expect(tester.getTopLeft(find.byType(LookPlayer)).dy, closeTo(0, .01));
    }
    await close(tester);
  });

  testWidgets('without swiping between songs the page stays', (tester) async {
    await pump(tester, swipeSkips: false);
    await tester.fling(find.byType(LookClockView), const Offset(-220, 0), 1200);
    await tester.pump(const Duration(milliseconds: 600));
    expect(commands(), isEmpty);
    expect(playback(tester).title, 'Second');
    await close(tester);
  });

  testWidgets('pushed up it unlocks, also from a disc, and can come back', (
    tester,
  ) async {
    await pump(tester);
    double top() => tester.getTopLeft(find.byType(LookPlayer)).dy;
    await tester.flingFrom(const Offset(206, 600), const Offset(0, -260), 1400);
    await settle(tester);
    expect(asked.single.method, 'unlock');
    expect(top(), lessThan(-800));

    await tell(tester, 'settle', null);
    await settle(tester);
    expect(top(), 0);

    // A short push falls back by itself.
    asked.clear();
    await tester.dragFrom(const Offset(206, 600), const Offset(0, -60));
    await settle(tester);
    expect(asked, isEmpty);
    expect(top(), 0);
    await close(tester);
  });

  testWidgets('pulled down it steps aside', (tester) async {
    await pump(tester);
    await tester.flingFrom(const Offset(206, 300), const Offset(0, 300), 1400);
    await tester.pump(const Duration(milliseconds: 100));
    expect(asked, isEmpty);
    await tester.pump(const Duration(milliseconds: 300));
    expect(asked.single.method, 'aside');
    await close(tester);
  });

  testWidgets('held it asks to be changed', (tester) async {
    await pump(tester);
    await tester.longPress(find.byType(LookClockView));
    expect(asked.single.method, 'customize');
    await close(tester);
  });

  testWidgets('it fetches the pictures that lie on it', (tester) async {
    await tester.runAsync(() async {
      await pump(tester, look: _own('desk'));
      await LookPictures.instance.load('asset:dawn');
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    expect(LookPictures.instance.peek('asset:plant'), isNotNull);
    await close(tester);
  });

  testWidgets('only a song that takes its time shows that it loads', (
    tester,
  ) async {
    await pump(tester);
    final loads = find.descendant(
      of: _button('Pause'),
      matching: find.byType(AppLoadingIndicator),
    );
    Future<void> speed(double to) =>
        tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          _channel.name,
          _channel.codec.encodeMethodCall(
            MethodCall('show', {'state': _state(speed: to).toMap()}),
          ),
          (_) {},
        );
    await speed(0);
    await tester.pump(const Duration(milliseconds: 200));
    expect(loads, findsNothing);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 200));
    expect(loads, findsOneWidget);
    await speed(1);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 500));
    expect(loads, findsNothing);
    await close(tester);
  });

  testWidgets('its button opens the lyrics over any look', (tester) async {
    final look = _record.withPage(
      LookForm.phone,
      _record
          .page(LookForm.phone)
          .copyWith(
            parts: {..._record.page(LookForm.phone).parts, LookPart.lyrics},
          ),
    );
    await pump(tester, look: look);
    expect(find.byType(LookLyricBox), findsNothing);
    final digits = tester.getSize(find.byType(LookClockView));

    await tester.tap(_button('Lyrics'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    // On their way the digits stand as they will in the end.
    final way = tester.getSize(find.byType(LookClockView));
    await settle(tester);
    expect(tester.getSize(find.byType(LookClockView)), way);
    expect(find.byType(LookLyricBox), findsOneWidget);
    expect(find.textContaining('morning', findRichText: true), findsWidgets);
    expect(
      tester.getSize(find.byType(LookClockView)).height,
      lessThan(digits.height),
    );

    await tester.tap(_button('Lyrics'));
    await settle(tester);
    expect(tester.getSize(find.byType(LookClockView)), digits);
    await close(tester);
  });

  testWidgets('the title glides to its other side', (tester) async {
    await pump(tester, look: _own('dial'));
    await settle(tester);
    Rect title() => tester.getRect(find.text('Second'));
    final before = title();
    expect(before.center.dx, closeTo(206, 1));

    await tester.tap(_button('Lyrics'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1));
    expect(title().left, closeTo(before.left, 6));
    expect(title().height, closeTo(before.height, 1));
    await settle(tester);
    expect(title().center.dx, lessThan(before.center.dx - 10));
    expect(title().height, lessThan(before.height));
    await close(tester);
  });

  testWidgets('a look of lyrics shows the time for a song without them', (
    tester,
  ) async {
    final lyrics = readyLockLooks[LockPlayerStyle.lyrics.index].copyWith(
      id: 'lyrics-1',
      base: 'lyrics',
      title: LookTitle.heavy,
    );
    await pump(tester, look: lyrics);
    expect(find.byType(LookLyricBox), findsOneWidget);
    final small = tester.getSize(find.byType(LookClockView)).height;

    await tell(tester, 'show', {
      'lyrics': const LockPlayerLyrics('Second', []).toMap(),
    });
    await settle(tester);
    expect(find.byType(LookLyricBox), findsNothing);
    expect(
      tester.getSize(find.byType(LookClockView)).height,
      greaterThan(small * 3),
    );
    await close(tester);
  });

  testWidgets('shuffle and repeat reach the player', (tester) async {
    final page = _record.page(LookForm.phone);
    await pump(
      tester,
      look: _record.withPage(
        LookForm.phone,
        page.copyWith(
          parts: {...page.parts, LookPart.shuffle, LookPart.repeat},
        ),
      ),
    );
    final remote = playback(tester).remote!;
    remote
      ..shuffle(true)
      ..repeat(AudioServiceRepeatMode.all);
    await tester.pump(const Duration(milliseconds: 100));
    expect(commands(), [
      ('shuffle', 1),
      ('repeat', AudioServiceRepeatMode.all.index),
    ]);
    await close(tester);
  });

  testWidgets('a station has no timeline and no heart', (tester) async {
    await pump(
      tester,
      look: readyLockLooks[LockPlayerStyle.clock.index].copyWith(
        id: 'clock-1',
        base: 'clock',
      ),
      state: const LockPlayerState(
        song: LockPlayerSong(id: 'radio', title: 'Radio', artist: ''),
        playing: true,
        speed: 1,
      ),
      lyrics: const LockPlayerLyrics('radio', []),
    );
    final parts = tester
        .widget<LookPlayer>(find.byType(LookPlayer))
        .look
        .page(LookForm.phone)
        .parts;
    expect(parts, isNot(contains(LookPart.timeline)));
    expect(parts, isNot(contains(LookPart.favorite)));
    expect(parts, contains(LookPart.clock));
    await close(tester);
  });

  testWidgets('while the display is off it rests', (tester) async {
    await pump(tester);
    await tell(tester, 'show', {'awake': false});
    expect(
      TickerMode.valuesOf(tester.element(find.byType(LookPlayer))).enabled,
      isFalse,
    );
    await tell(tester, 'show', {'awake': true});
    expect(
      tester
          .widget<Opacity>(
            find
                .descendant(
                  of: find.byType(LockLookPage),
                  matching: find.byType(Opacity),
                )
                .first,
          )
          .opacity,
      1,
    );
    await close(tester);
  });

  test('sung words keep their times and spaces', () {
    final lines = lockLookLines(_lyrics);
    expect(lines.first.text, 'Hold the line');
    expect(
      [for (final word in lines.first.words) word.text],
      ['Hold ', 'the ', 'line'],
    );
    expect(lines.first.words[1].time, const Duration(milliseconds: 400));
  });
}
