// audio_session marks its device types experimental.
// ignore_for_file: experimental_member_use

import 'dart:async';
import 'dart:convert';

import 'package:audio_session/audio_session.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/lyrics_output_offset_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/song_lyrics_offset_provider.dart';
import 'package:mornye/providers/theme_provider.dart';
import 'package:mornye/screens/settings/lyrics_settings_page.dart';
import 'package:mornye/services/audio_route_info.dart';
import 'package:mornye/services/lyrics_output.dart';
import 'package:mornye/services/playback_automation.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/app_slider.dart';
import 'package:mornye/widgets/lyrics_size_setting.dart';

import 'support/tooltip_finder.dart';

const _car = LyricsOutput('bluetooth', 'Car Audio');
const _speaker = LyricsOutput('speaker', 'Example Phone');

final _song = songLyricsOffsetKey('Example Song', 'Example Artist');

AudioDevice _device(
  String id,
  AudioDeviceType type, {
  String name = '',
  bool output = true,
  bool input = false,
}) => AudioDevice(
  id: id,
  name: name,
  isInput: input,
  isOutput: output,
  type: type,
);

class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => const ExtensionState();
}

/// The providers on their own container, following [output].
ProviderContainer _container(ValueNotifier<LyricsOutput?> output) {
  final container = ProviderContainer(
    overrides: [lyricsOutputSourceProvider.overrideWithValue(output)],
  );
  addTearDown(container.dispose);
  container.listen(lyricsOutputOffsetsProvider, (_, _) {});
  return container;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('outputs', () {
    test('a key goes by kind and name; the phone\'s own outputs by kind', () {
      expect(_car.key, 'bluetooth:car audio');
      expect(const LyricsOutput('bluetooth_le', ' Car Audio ').key, _car.key);
      expect(
        const LyricsOutput('usb_headset', 'Example DAC').key,
        const LyricsOutput('usb', 'example dac').key,
      );
      expect(_speaker.key, 'speaker');
      expect(const LyricsOutput('speaker', 'Other Phone').key, 'speaker');
      expect(_speaker.builtIn, isTrue);
      expect(_car.builtIn, isFalse);
    });

    test('without the route\'s answer, Bluetooth comes before a wire and '
        'a wire before the speaker', () {
      final speaker = _device(
        '1',
        AudioDeviceType.builtInSpeaker,
        name: 'Example Phone',
      );
      final wired = _device('2', AudioDeviceType.wiredHeadphones);
      final car = _device(
        '3',
        AudioDeviceType.bluetoothA2dp,
        name: ' Car Audio ',
      );
      final call = _device(
        '4',
        AudioDeviceType.bluetoothSco,
        name: 'Car Audio',
        input: true,
      );
      final mic = _device(
        '5',
        AudioDeviceType.builtInMic,
        output: false,
        input: true,
      );
      expect(likelyMediaOutput({speaker, mic}), (
        type: 'speaker',
        name: 'Example Phone',
      ));
      expect(likelyMediaOutput({speaker, wired, mic}), (
        type: 'wired_headphones',
        name: '',
      ));
      expect(likelyMediaOutput({call, speaker, wired, car}), (
        type: 'bluetooth',
        name: 'Car Audio',
      ));
      expect(likelyMediaOutput({mic, call}), isNull);
    });
  });

  group('storage', () {
    test(
      'an output keeps its own timing; the rest follow the app-wide one',
      () async {
        final output = ValueNotifier<LyricsOutput?>(_car);
        final container = _container(output);
        final notifier = container.read(lyricsOutputOffsetsProvider.notifier);
        await notifier.ensureLoaded();
        await notifier.setOffsetMs(_car, 800);
        expect(container.read(lyricsOutputOffsetMsProvider), 800);
        expect(container.read(themeProvider).lyricsOffsetMs, 0);

        // A song's own offset adds to the output's.
        await container
            .read(songLyricsOffsetsProvider.notifier)
            .setOffsetMs(_song, 200);
        final forSong = lyricsOffsetMsForSongProvider(_song);
        container.listen(forSong, (_, _) {});
        expect(container.read(forSong), 1000);
        output.value = _speaker;
        expect(container.read(lyricsOutputOffsetMsProvider), 0);
        expect(container.read(forSong), 200);

        // An unknown output, as on a computer, has the app-wide timing.
        output.value = null;
        await container.read(themeProvider.notifier).setLyricsOffsetMs(300);
        expect(container.read(lyricsOutputOffsetMsProvider), 300);

        final prefs = await SharedPreferences.getInstance();
        expect(storedLyricsOutputOffsetMs(prefs, _car), 800);
        expect(storedLyricsOutputOffsetMs(prefs, _speaker), 300);
        expect(storedLyricsOutputOffsetMs(prefs, null), 300);

        final again = _container(ValueNotifier(_car));
        await again.read(lyricsOutputOffsetsProvider.notifier).ensureLoaded();
        expect(again.read(lyricsOutputOffsetMsProvider), 800);
      },
    );

    test(
      'the app-wide value stores nothing, and forget removes an output',
      () async {
        final container = _container(ValueNotifier(_car));
        final notifier = container.read(lyricsOutputOffsetsProvider.notifier);
        await notifier.ensureLoaded();
        await notifier.setOffsetMs(_car, 0);
        expect(container.read(lyricsOutputOffsetsProvider), isEmpty);

        await notifier.setOffsetMs(_car, 600);
        expect(container.read(lyricsOutputOffsetsProvider), {
          _car.key: const LyricsOutputOffset(_car, 600),
        });
        await notifier.forget(_car.key);
        expect(container.read(lyricsOutputOffsetsProvider), isEmpty);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString(kLyricsOutputOffsetsKey), isNull);
      },
    );

    test('past the limit the output set longest ago gives way', () async {
      final container = _container(ValueNotifier(null));
      final notifier = container.read(lyricsOutputOffsetsProvider.notifier);
      await notifier.ensureLoaded();
      LyricsOutput speaker(Object id) =>
          LyricsOutput('bluetooth', 'Speaker $id');
      for (var i = 0; i <= kMaxLyricsOutputOffsets; i++) {
        await notifier.setOffsetMs(speaker(i), 100, persist: false);
      }
      var offsets = container.read(lyricsOutputOffsetsProvider);
      expect(offsets, hasLength(kMaxLyricsOutputOffsets));
      expect(offsets.containsKey(speaker(0).key), isFalse);

      // Setting one again makes it the newest.
      await notifier.setOffsetMs(speaker(1), 200, persist: false);
      await notifier.setOffsetMs(speaker('new'), 100, persist: false);
      offsets = container.read(lyricsOutputOffsetsProvider);
      expect(offsets.containsKey(speaker(1).key), isTrue);
      expect(offsets.containsKey(speaker(2).key), isFalse);
    });

    test('damaged storage reads as no timings', () {
      expect(decodeLyricsOutputOffsets('not json'), isEmpty);
      expect(decodeLyricsOutputOffsets('[]'), isEmpty);
      expect(
        decodeLyricsOutputOffsets(
          jsonEncode({
            _car.key: [800, 'bluetooth', 'Car Audio'],
            'bluetooth:another name': [800, 'bluetooth', 'Car Audio'],
            'speaker': ['soon', 'speaker', ''],
            'usb:example dac': [100, 'usb'],
          }),
        ),
        {_car.key: const LyricsOutputOffset(_car, 800)},
      );
      expect(
        decodeLyricsOutputOffsets(
          jsonEncode({
            'speaker': [9000, 'speaker', 'Example Phone'],
          }),
        )['speaker']?.offsetMs,
        kMaxLyricsOffsetMs,
      );
    });
  });

  group('watcher', () {
    testWidgets('follows the route, else the likeliest connected device', (
      tester,
    ) async {
      AudioRouteDevice? routed = const AudioRouteDevice(
        type: 'bluetooth',
        name: 'Car Audio',
      );
      final devices = StreamController<Set<AudioDevice>>();
      final watcher = LyricsOutputWatcher(
        supported: true,
        readRoute: () async => AudioRouteInfo(device: routed),
        devices: () => devices.stream,
      );
      watcher.start();
      final phone = _device(
        '1',
        AudioDeviceType.builtInSpeaker,
        name: 'Example Phone',
      );
      devices.add({
        phone,
        _device('2', AudioDeviceType.bluetoothA2dp, name: 'Car Audio'),
      });
      await tester.pump();
      expect(watcher.current.value, _car);

      // Android before 13 names no device: the guess from those connected.
      routed = null;
      devices.add({phone});
      await tester.pump();
      expect(
        watcher.current.value,
        const LyricsOutput('speaker', 'Example Phone'),
      );

      // The route is read again a moment after a device comes or goes.
      routed = const AudioRouteDevice(type: 'wired_headphones');
      await tester.pump(watcher.settle);
      expect(watcher.current.value, const LyricsOutput('wired_headphones'));

      watcher.stop();
      // Awaiting a stream's close or cancel never ends under testWidgets.
      unawaited(devices.close());
    });

    test('stays unknown where the platform has no output to follow', () {
      final watcher = LyricsOutputWatcher(
        supported: false,
        readRoute: () async => fail('read the route'),
        devices: () => fail('listened for devices'),
      );
      watcher.start();
      expect(watcher.current.value, isNull);
    });
  });

  testWidgets('the player sheet names the output and keeps its timing apart', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final output = ValueNotifier<LyricsOutput?>(_car);
    final container = ProviderContainer(
      overrides: [lyricsOutputSourceProvider.overrideWithValue(output)],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.dark(),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showLyricsTimingSheet(
                  context,
                  songKey: _song,
                  songTitle: 'Example Song',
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

    final allSongs = find.byKey(const ValueKey('lyrics-offset-all-songs'));
    Finder inRow(String text) =>
        find.descendant(of: allSongs, matching: find.text(text));
    expect(inRow('All songs'), findsOneWidget);
    expect(inRow('On Car Audio'), findsOneWidget);
    tester
        .widget<AppSlider>(
          find.descendant(of: allSongs, matching: find.byType(AppSlider)),
        )
        .onChangeEnd!(700);
    await tester.pumpAndSettle();
    expect(
      container.read(lyricsOutputOffsetsProvider)[_car.key]?.offsetMs,
      700,
    );
    expect(container.read(themeProvider).lyricsOffsetMs, 0);
    expect(inRow('0.7 s later'), findsOneWidget);

    // The phone's speaker has none of its own.
    output.value = _speaker;
    await tester.pumpAndSettle();
    expect(inRow('On Phone speaker'), findsOneWidget);
    expect(inRow('In sync'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Settings lists each output\'s timing and forgets one on '
      'Remove', (tester) async {
    SharedPreferences.setMockInitialValues({
      kLyricsOffsetKey: 300,
      kLyricsOutputOffsetsKey: jsonEncode({
        _car.key: [800, 'bluetooth', 'Car Audio'],
        _speaker.key: [0, 'speaker', 'Example Phone'],
      }),
    });
    tester.view.physicalSize = const Size(430, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        initialSettingsProvider.overrideWithValue(const AppSettings()),
        extensionProvider.overrideWith(_Extensions.new),
        lyricsOutputSourceProvider.overrideWithValue(ValueNotifier(_car)),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          // A phone lists the outputs in its Lyrics view part.
          home: const LyricsSettingsPage(section: LyricsSettingsSection.view),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text(
        'Show synced lyrics later or earlier on Car Audio. Each audio '
        'output, such as a car or a Bluetooth speaker, keeps its own timing',
      ),
      findsOneWidget,
    );
    expect(find.text('Lyrics timing per output'), findsOneWidget);
    final car = find.byKey(ValueKey('lyrics-output-${_car.key}'));
    final speaker = find.byKey(ValueKey('lyrics-output-${_speaker.key}'));
    final other = find.byKey(const ValueKey('lyrics-output-other'));
    Finder inRow(Finder row, String text) =>
        find.descendant(of: row, matching: find.text(text));
    expect(inRow(car, 'Car Audio'), findsOneWidget);
    expect(inRow(car, '0.8 s later'), findsOneWidget);
    expect(inRow(speaker, 'Phone speaker'), findsOneWidget);
    expect(inRow(speaker, 'In sync'), findsOneWidget);
    expect(inRow(other, 'Other outputs'), findsOneWidget);
    expect(inRow(other, '0.3 s later'), findsOneWidget);
    // The output set last comes first.
    expect(tester.getTopLeft(speaker).dy, lessThan(tester.getTopLeft(car).dy));
    expect(tester.getTopLeft(car).dy, lessThan(tester.getTopLeft(other).dy));

    await tester.tap(
      find.descendant(of: car, matching: findByTooltip('Remove')),
    );
    await tester.pumpAndSettle();
    expect(car, findsNothing);
    expect(container.read(lyricsOutputOffsetMsProvider), 300);

    await tester.tap(
      find.descendant(of: other, matching: findByTooltip('Reset')),
    );
    await tester.pumpAndSettle();
    expect(container.read(themeProvider).lyricsOffsetMs, 0);
    expect(other, findsNothing);
    expect(tester.takeException(), isNull);
  });
}
