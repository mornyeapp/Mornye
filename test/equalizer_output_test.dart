import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/equalizer_output.dart';
import 'package:mornye/models/equalizer_settings.dart';
import 'package:mornye/providers/equalizer_provider.dart';
import 'package:mornye/providers/lyrics_output_offset_provider.dart';
import 'package:mornye/screens/equalizer_screen.dart';
import 'package:mornye/services/lyrics_output.dart';
import 'package:mornye/services/playback_equalizer.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/tooltip_finder.dart';

const _car = LyricsOutput('bluetooth', 'Car Audio');
const _speaker = LyricsOutput('speaker', 'Example Phone');
const _general = EqualizerSettings(enabled: true, preamp: -2);
const _forCar = EqualizerSettings(
  enabled: true,
  parametric: true,
  filters: [EqualizerFilter(gain: 3)],
);

const _forSpeaker = EqualizerSettings(enabled: true, bass: 5);

/// The stored values of [general] and of the [outputs] with their own.
Map<String, Object> _stored({
  EqualizerSettings general = _general,
  Map<LyricsOutput, EqualizerSettings> outputs = const {},
}) => {
  EqualizerController.storageKey: jsonEncode({
    'settings': general.toJson(),
    'presets': const <Object>[],
  }),
  if (outputs.isNotEmpty)
    EqualizerController.outputsStorageKey: encodeEqualizerOutputs({
      for (final MapEntry(:key, :value) in outputs.entries)
        key.key: EqualizerOutput(key, value),
    }),
};

ProviderContainer _container(ValueListenable<LyricsOutput?> output) {
  final container = ProviderContainer(
    overrides: [lyricsOutputSourceProvider.overrideWithValue(output)],
  );
  addTearDown(container.dispose);
  container.listen(equalizerProvider, (_, _) {});
  return container;
}

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 450));

Future<Map<String, EqualizerOutput>> _savedOutputs() async =>
    decodeEqualizerOutputs(
      (await SharedPreferences.getInstance()).getString(
        EqualizerController.outputsStorageKey,
      ),
    );

Future<EqualizerSettings> _savedGeneral() async {
  final prefs = await SharedPreferences.getInstance();
  final data = jsonDecode(prefs.getString(EqualizerController.storageKey)!);
  return EqualizerSettings.fromJson(
    Map<String, dynamic>.from((data as Map)['settings'] as Map),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    playbackEqualizer.value = const EqualizerSettings();
    playbackEqualizerError.value = null;
  });

  group('the setting that plays', () {
    test('is the general one on every output while none is bound', () async {
      SharedPreferences.setMockInitialValues(_stored());
      final output = ValueNotifier<LyricsOutput?>(null);
      final container = _container(output);
      final notifier = container.read(equalizerProvider.notifier);
      await notifier.ensureLoaded();
      for (final next in [_speaker, _car, _speaker]) {
        output.value = next;
        expect(playbackEqualizer.value.preamp, -2);
      }
      notifier.update(playbackEqualizer.value.copyWith(preamp: -5));
      output.value = _car;
      expect(playbackEqualizer.value.preamp, -5);
      await _settle();
      expect((await _savedGeneral()).preamp, -5);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(EqualizerController.outputsStorageKey), isFalse);
    });

    test('follows the output at once, on the switch too', () async {
      SharedPreferences.setMockInitialValues(
        _stored(outputs: {_car: _forCar.copyWith(enabled: false)}),
      );
      final output = ValueNotifier<LyricsOutput?>(_speaker);
      final container = _container(output);
      await container.read(equalizerProvider.notifier).ensureLoaded();
      expect(playbackEqualizer.value.enabled, isTrue);
      output.value = _car;
      expect(playbackEqualizer.value.enabled, isFalse);
      expect(playbackEqualizer.value.parametric, isTrue);
      expect(playbackEqualizer.value.filters.single.gain, 3);
      output.value = _speaker;
      expect(playbackEqualizer.value.preamp, -2);
    });

    test('is the own one when its output is known before the load', () async {
      SharedPreferences.setMockInitialValues(_stored(outputs: {_car: _forCar}));
      final container = _container(ValueNotifier(_car));
      await container.read(equalizerProvider.notifier).ensureLoaded();
      expect(playbackEqualizer.value.parametric, isTrue);
      expect(container.read(equalizerProvider).general.preamp, -2);
    });
  });

  test(
    'a bound output keeps its changes, the general setting its own',
    () async {
      SharedPreferences.setMockInitialValues(_stored());
      final output = ValueNotifier<LyricsOutput?>(_car);
      final container = _container(output);
      final notifier = container.read(equalizerProvider.notifier);
      await notifier.ensureLoaded();
      final before = playbackEqualizer.value;
      notifier.bindOutput();
      expect(playbackEqualizer.value, same(before));

      notifier.applyPreset(
        EqualizerPreset.builtIn.firstWhere((p) => p.name == 'Rock'),
      );
      notifier.savePreset('Mine');
      output.value = _speaker;
      expect(playbackEqualizer.value.gains, everyElement(0));
      notifier.update(playbackEqualizer.value.copyWith(preamp: -7));
      output.value = _car;
      expect(playbackEqualizer.value.gains.first, 4);
      await _settle();

      expect((await _savedGeneral()).preamp, -7);
      expect((await _savedGeneral()).gains, everyElement(0));
      final saved = await _savedOutputs();
      expect(saved.keys, [_car.key]);
      expect(saved[_car.key]!.settings.gains.first, 4);
      // Presets are shared by every output.
      expect(
        container.read(equalizerProvider).presets.single.settings.gains.first,
        4,
      );

      notifier.forgetOutput(_car.key);
      expect(playbackEqualizer.value.preamp, -7);
      await _settle();
      expect(await _savedOutputs(), isEmpty);
    },
  );

  test('an edit before the load goes to the bound output', () async {
    SharedPreferences.setMockInitialValues(
      _stored(outputs: {_car: _forCar, _speaker: _forCar}),
    );
    final container = _container(ValueNotifier(_car));
    container
        .read(equalizerProvider.notifier)
        .update(const EqualizerSettings(enabled: true, preamp: -9));
    await _settle();
    expect(playbackEqualizer.value.preamp, -9);
    expect((await _savedGeneral()).preamp, -2);
    final saved = await _savedOutputs();
    expect(saved[_car.key]!.settings.preamp, -9);
    expect(saved[_speaker.key]!.settings.parametric, isTrue);
  });

  test('a backup brings back each setting in its own place', () async {
    final backup = _stored(
      general: _general.copyWith(preamp: -6),
      outputs: {_speaker: _forSpeaker},
    );
    SharedPreferences.setMockInitialValues(_stored(outputs: {_car: _forCar}));
    final output = ValueNotifier<LyricsOutput?>(_car);
    final container = _container(output);
    final notifier = container.read(equalizerProvider.notifier);
    await notifier.restoreFromBackup(
      backup[EqualizerController.storageKey]! as String,
    );
    // The car keeps what was made for it here.
    expect(playbackEqualizer.value.filters.single.gain, 3);
    expect(container.read(equalizerProvider).general.preamp, -6);

    await notifier.restoreOutputsFromBackup(
      backup[EqualizerController.outputsStorageKey]! as String,
    );
    output.value = _speaker;
    expect(playbackEqualizer.value.bass, 5);
    await _settle();
    expect((await _savedOutputs()).keys, {_car.key, _speaker.key});
    expect((await _savedGeneral()).preamp, -6);
  });

  test('damaged entries are skipped, the others stay', () {
    final good =
        jsonDecode(
              encodeEqualizerOutputs({
                _car.key: const EqualizerOutput(_car, _forCar),
              }),
            )
            as Map<String, dynamic>;
    final outputs = decodeEqualizerOutputs(
      jsonEncode({
        ...good,
        'speaker': {'type': 'speaker', 'name': '', 'settings': 5},
        'usb:x': {
          'type': 'usb',
          'name': 'x',
          'settings': {'gains': 'none'},
        },
        'usb:wrong': {
          'type': 'usb',
          'name': 'y',
          'settings': _general.toJson(),
        },
        'list': <Object>[],
      }),
    );
    expect(outputs.keys, [_car.key]);
    for (final raw in [null, '', '{', '[]', '7']) {
      expect(decodeEqualizerOutputs(raw), isEmpty);
    }
  });

  group('the page', () {
    Future<(ProviderContainer, ValueNotifier<LyricsOutput?>)> pump(
      WidgetTester tester, {
      required bool mornye,
      LyricsOutput? output = _car,
    }) async {
      tester.view.physicalSize = const Size(420, 3200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final source = ValueNotifier<LyricsOutput?>(output);
      final container = _container(source);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.dark)
                : AppTheme.light(),
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const EqualizerScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return (container, source);
    }

    testWidgets('gives the output playing now its own setting from its '
        'sheet and removes it there', (tester) async {
      final (container, source) = await pump(tester, mornye: false);
      expect(find.text('On every output'), findsOneWidget);
      await tester.tap(find.text('Car Audio'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Only for Car Audio'));
      await tester.pumpAndSettle();
      expect(container.read(equalizerProvider).outputs.keys, [_car.key]);
      expect(find.text('Only this output'), findsOneWidget);

      // Still listed while something else plays.
      source.value = _speaker;
      await tester.pumpAndSettle();
      expect(find.text('Only for Phone speaker'), findsOneWidget);
      expect(find.text('Car Audio'), findsOneWidget);
      await tester.tap(findByTooltip('Remove'));
      await tester.pumpAndSettle();
      expect(find.text('Remove the setting for Car Audio?'), findsOneWidget);
      // It is asked in the sheet of the outputs, where Back leads to them.
      final sheets = find.byType(BottomSheet, skipOffstage: false);
      expect(sheets, findsOneWidget);
      await tester.tap(findByTooltip('Back').hitTestable());
      await tester.pumpAndSettle();
      expect(container.read(equalizerProvider).outputs.keys, [_car.key]);
      await tester.tap(findByTooltip('Remove'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
      await tester.pumpAndSettle();
      expect(container.read(equalizerProvider).outputs, isEmpty);
      expect(sheets, findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    // A television keeps the page with rows.
    for (final mornye in [false, true]) {
      testWidgets('binds the output playing now, says so and removes it '
          '(Mornye: $mornye)', (tester) async {
        debugAndroidTvOverride = !mornye;
        addTearDown(() => debugAndroidTvOverride = null);
        final (container, source) = await pump(tester, mornye: mornye);
        expect(find.text('Equalizer per output'), findsNothing);
        await tester.tap(find.text('Use this for Car Audio'));
        await tester.pumpAndSettle();
        expect(find.text('Only for Car Audio'), findsOneWidget);
        expect(find.text('Equalizer per output'), findsOneWidget);
        // Its row, with a switched off equalizer.
        expect(find.text('Car Audio'), findsOneWidget);
        expect(find.text('Off'), findsOneWidget);

        source.value = _speaker;
        await tester.pumpAndSettle();
        expect(find.text('Only for Car Audio'), findsNothing);
        expect(find.text('Use this for Phone speaker'), findsOneWidget);
        expect(find.text('Car Audio'), findsOneWidget);

        await tester.tap(findByTooltip('Remove'));
        await tester.pumpAndSettle();
        expect(find.text('Remove the setting for Car Audio?'), findsOneWidget);
        await tester.tap(find.text('Remove'));
        await tester.pumpAndSettle();
        expect(container.read(equalizerProvider).outputs, isEmpty);
        expect(find.text('Equalizer per output'), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('offers nothing without a known output or on a computer', (
      tester,
    ) async {
      await pump(tester, mornye: false, output: null);
      expect(find.textContaining('Use this for'), findsNothing);

      SharedPreferences.setMockInitialValues(_stored(outputs: {_car: _forCar}));
      debugDesktopPlatformOverride = true;
      await tester.pumpWidget(const SizedBox());
      await pump(tester, mornye: false, output: null);
      expect(find.textContaining('Use this for'), findsNothing);
      expect(find.text('On every output'), findsNothing);
      expect(find.text('Equalizer per output'), findsNothing);
      debugDesktopPlatformOverride = null;
    });
  });
}
