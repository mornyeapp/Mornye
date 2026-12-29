import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/song_bpm_provider.dart';
import 'package:mornye/services/playback_deck.dart';
import 'package:mornye/services/song_bpm.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_slider.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/playback_bpm_controls.dart';
import 'package:mornye/widgets/playback_tempo_sheet.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _song = MediaItem(id: 'song', title: 'Song', artist: 'Artist');

const _bookPart = MediaItem(
  id: 'book:part',
  title: 'Part one',
  extras: {'kind': 'book', 'collectionId': 'book'},
);

const _field = ValueKey('playback-bpm-field');
const _slower = ValueKey('playback-bpm-slower');
const _faster = ValueKey('playback-bpm-faster');
const _tap = ValueKey('playback-bpm-tap');
const _halve = ValueKey('playback-bpm-halve');
const _double = ValueKey('playback-bpm-double');

class _Player extends MusicPlayerController {
  final tempos = <SongTempo?>[];

  @override
  Future<void> setSongTempo(SongTempo? tempo) async => tempos.add(tempo);
}

typedef _Sheet = ({
  ProviderContainer container,
  SongBpmStore store,
  _Player player,
});

/// True once the next song plays.
final _skipped = NotifierProvider<_Skipped, bool>(_Skipped.new);

class _Skipped extends Notifier<bool> {
  @override
  bool build() => false;

  void skip() => state = true;
}

/// Opens the Speed and pitch sheet while [item] plays, a song whose tempo
/// was measured as [bpm], and the one after it as [next].
Future<_Sheet> _open(
  WidgetTester tester, {
  FutureOr<int?> bpm = 120,
  FutureOr<int?> next,
  MediaItem item = _song,
  double speed = 1,
  SongTempo? own,
  bool mornye = false,
  bool desktop = false,
  bool settle = true,
}) async {
  tester.view.physicalSize = desktop
      ? const Size(1280, 800)
      : const Size(412, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  debugDesktopPlatformOverride = desktop ? true : null;
  addTearDown(() => debugDesktopPlatformOverride = null);
  final store = SongBpmStore(read: () async => null, write: (_) async {});
  final player = _Player();
  final container = ProviderContainer(
    overrides: [
      initialSettingsProvider.overrideWithValue(
        AppSettings(playbackSpeed: speed),
      ),
      currentMediaItemProvider.overrideWithBuild(
        (ref, notifier) => Stream.value(item),
      ),
      musicPlayerControllerProvider.overrideWithValue(player),
      playerSongTempoProvider.overrideWithValue(own),
      songBpmStoreProvider.overrideWithValue(store),
      playingSongBpmKeyProvider.overrideWithValue('key'),
      measuredSongBpmProvider.overrideWith(
        (ref) => ref.watch(_skipped) ? next : bpm,
      ),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showPlaybackTempoSheet(context),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Open'));
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }
  return (container: container, store: store, player: player);
}

String _shown(WidgetTester tester) => tester
    .widget<EditableText>(
      find.descendant(
        of: find.byKey(_field),
        matching: find.byType(EditableText),
      ),
    )
    .controller
    .text;

double _speed(_Sheet sheet) =>
    sheet.container.read(settingsProvider).playbackSpeed;

Future<void> _type(WidgetTester tester, String bpm) async {
  await tester.enterText(find.byKey(_field), bpm);
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

/// Taps the beat [count] times, [bpm] times a minute, from [after] on.
Future<void> _tapAlong(
  WidgetTester tester,
  double bpm,
  int count, {
  Duration after = Duration.zero,
}) async {
  final beat = Duration(
    microseconds: (Duration.microsecondsPerMinute / bpm).round(),
  );
  for (var i = 0; i < count; i++) {
    debugBeatTapClock = () => after + beat * i;
    await tester.tap(find.byKey(_tap));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  tearDown(() {
    debugBeatTapClock = null;
    playbackSpeed.value = 1;
    playbackPitch.value = PlaybackPitch.none;
    playbackTempoSupport.value = PlaybackTempoSupport.full;
  });

  for (final (name, mornye, desktop) in [
    ('Material phone', false, false),
    ('Material computer', false, true),
    ('Mornye phone', true, false),
    ('Mornye computer', true, true),
  ]) {
    testWidgets('$name: a typed tempo sets the exact speed', (tester) async {
      final sheet = await _open(tester, mornye: mornye, desktop: desktop);
      expect(find.text('This song is 120 BPM'), findsOneWidget);
      expect(_shown(tester), '120');

      await _type(tester, '133');
      expect(_speed(sheet), closeTo(133 / 120, 1e-9));
      expect(_shown(tester), '133');

      await tester.tap(find.byKey(_faster));
      await tester.pumpAndSettle();
      expect(_shown(tester), '134');
      expect(_speed(sheet), closeTo(134 / 120, 1e-9));

      await tester.tap(find.byKey(_slower));
      await tester.pumpAndSettle();
      expect(_shown(tester), '133');

      await _type(tester, '120');
      expect(_speed(sheet), 1);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a tempo past the speed range plays the nearest', (tester) async {
    final sheet = await _open(tester);
    await _type(tester, '50');
    expect(_speed(sheet), minPlaybackSpeed);
    expect(_shown(tester), '60');
    expect(find.text('This song can play from 60 to 240 BPM'), findsOneWidget);

    // Another speed, such as Reset's, takes the note away.
    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    expect(_shown(tester), '120');
    expect(find.text('This song is 120 BPM'), findsOneWidget);

    await _type(tester, '180');
    expect(_speed(sheet), 1.5);
    expect(find.text('This song is 120 BPM'), findsOneWidget);
  });

  testWidgets('an emptied field shows the tempo again', (tester) async {
    final sheet = await _open(tester);
    await _type(tester, '');
    expect(_shown(tester), '120');
    expect(_speed(sheet), 1);
  });

  testWidgets('the tempo follows the speed slider', (tester) async {
    final sheet = await _open(tester);
    tester
        .widget<AppSlider>(find.byKey(const ValueKey('playback-speed-slider')))
        .onChanged!(1.5);
    await tester.pump();
    expect(_shown(tester), '180');
    expect(_speed(sheet), 1);
  });

  testWidgets('a song that keeps its speed keeps the new one', (tester) async {
    final sheet = await _open(tester, own: const SongTempo(pitch: 2));
    await _type(tester, '180');
    expect(sheet.player.tempos.single!.speed, 1.5);
    expect(sheet.player.tempos.single!.pitch, 2);
    expect(_speed(sheet), 1);
  });

  testWidgets('tapping gives a song without a beat its tempo', (tester) async {
    final sheet = await _open(tester, bpm: null);
    expect(
      find.text('No steady beat found. Tap along to set it.'),
      findsOneWidget,
    );
    expect(_shown(tester), isEmpty);
    await _tapAlong(tester, 90, 2);
    expect(find.text('Keep tapping'), findsOneWidget);
    await _tapAlong(tester, 90, 4, after: const Duration(seconds: 9));
    expect(sheet.store.valueFor('key'), 90);
    expect(find.text('This song is 90 BPM'), findsOneWidget);
    expect(_shown(tester), '90');
    expect(_speed(sheet), 1);
  });

  testWidgets('taps are heard at the speed the song plays at', (tester) async {
    final sheet = await _open(tester, bpm: null, speed: 1.5);
    await _tapAlong(tester, 150, 5);
    expect(sheet.store.valueFor('key'), 100);
    expect(_shown(tester), '150');
    expect(_speed(sheet), 1.5);
  });

  testWidgets('a wrong half or double is put right without a new speed', (
    tester,
  ) async {
    final sheet = await _open(tester, bpm: 62);
    await tester.tap(find.byKey(_double));
    await tester.pumpAndSettle();
    expect(find.text('This song is 124 BPM'), findsOneWidget);
    expect(sheet.store.valueFor('key'), 124);
    await tester.tap(find.byKey(_halve));
    await tester.pumpAndSettle();
    expect(sheet.store.valueFor('key'), 62);
    expect(_speed(sheet), 1);
  });

  testWidgets('says that it listens while the song is measured', (
    tester,
  ) async {
    final measured = Completer<int?>();
    await _open(tester, bpm: measured.future, settle: false);
    expect(find.text('Listening for the beat…'), findsOneWidget);
    measured.complete(98);
    await tester.pumpAndSettle();
    expect(find.text('This song is 98 BPM'), findsOneWidget);
  });

  testWidgets('the next song never shows the tempo of the last one', (
    tester,
  ) async {
    final measured = Completer<int?>();
    final sheet = await _open(tester, next: measured.future);
    sheet.container.read(_skipped.notifier).skip();
    await tester.pump();
    await tester.pump();
    expect(find.text('Listening for the beat…'), findsOneWidget);
    expect(_shown(tester), isEmpty);
    measured.complete(98);
    await tester.pumpAndSettle();
    expect(_shown(tester), '98');
  });

  testWidgets('an output without speed disables it', (tester) async {
    playbackTempoSupport.value = PlaybackTempoSupport.none;
    await _open(tester, mornye: true, desktop: true);
    for (final key in [_slower, _faster]) {
      expect(
        tester.widget<DesktopGlyphButton>(find.byKey(key)).onPressed,
        isNull,
      );
    }
    for (final key in [_tap, _halve, _double]) {
      expect(
        tester.widget<DesktopPushButton>(find.byKey(key)).onPressed,
        isNull,
      );
    }
  });

  testWidgets('a book has no beats a minute', (tester) async {
    await _open(tester, item: _bookPart);
    expect(find.byType(PlaybackBpmControls), findsNothing);
  });
}
