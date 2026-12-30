import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/automatic_preamp_sync.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/automatic_preamp.dart';
import 'package:mornye/widgets/app_slider.dart';
import 'package:mornye/widgets/playback_normalization_settings.dart';
import 'package:mornye/widgets/settings_group.dart';

void main() {
  Future<ProviderContainer> pump(
    WidgetTester tester, {
    bool enabled = true,
    AutomaticPreamp? automatic,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer(
      overrides: [
        initialSettingsProvider.overrideWithValue(
          AppSettings(
            playbackNormalization: true,
            playbackNormalizationPreamp: automatic == null ? 0 : -3,
            playbackNormalizationAutomatic: automatic != null,
          ),
        ),
        if (automatic != null)
          automaticPreampProvider.overrideWithValue(automatic),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: PlaybackNormalizationSettings(enabled: enabled),
            ),
          ),
        ),
      ),
    );
    return container;
  }

  testWidgets('pre-amp shows its target and saves at the end of a drag', (
    tester,
  ) async {
    final container = await pump(tester);
    expect(find.text('Pre-amp'), findsOneWidget);
    expect(find.text('0 dB (target -18 LUFS)'), findsOneWidget);

    final slider = tester.widget<AppSlider>(find.byType(AppSlider));
    slider.onChanged!(-7);
    await tester.pump();
    expect(find.text('-7 dB (target -25 LUFS)'), findsOneWidget);
    expect(container.read(settingsProvider).playbackNormalizationPreamp, 0);

    slider.onChangeEnd!(-7);
    await tester.pump();
    expect(container.read(settingsProvider).playbackNormalizationPreamp, -7);

    // The expressive segmented group also lays out a measuring copy.
    await tester.tap(find.text('Album').first);
    await tester.pump();
    expect(container.read(settingsProvider).playbackNormalizationMode, 'album');
  });

  testWidgets('the mode buttons stay put while dragging the pre-amp', (
    tester,
  ) async {
    final container = await pump(tester);
    final mode = find.byType(SettingsSegmentedChoice<String>);
    final button = tester.widget(mode);
    for (var i = 1; i <= 12; i++) {
      tester.widget<AppSlider>(find.byType(AppSlider)).onChanged!(
        -i.toDouble(),
      );
      await tester.pump(const Duration(microseconds: 8333));
      expect(tester.widget(mode), same(button));
      expect(tester.widget<AppSlider>(find.byType(AppSlider)).value, -i);
    }
    expect(container.read(settingsProvider).playbackNormalizationPreamp, 0);
    tester.widget<AppSlider>(find.byType(AppSlider)).onChangeEnd!(-12);
    await tester.pump();
    expect(container.read(settingsProvider).playbackNormalizationPreamp, -12);
  });

  testWidgets('automatic mode drops an unfinished manual change', (
    tester,
  ) async {
    final automatic = AutomaticPreamp();
    final container = await pump(tester, automatic: automatic);
    final settings = container.read(settingsProvider.notifier);
    settings.setPlaybackNormalizationAutomatic(false);
    await tester.pump();
    AppSlider slider() => tester.widget<AppSlider>(find.byType(AppSlider));
    final manual = slider();
    manual.onChanged!(-12);
    await tester.pump();
    expect(slider().value, -12);
    settings.setPlaybackNormalizationAutomatic(true);
    await tester.pump();
    expect(slider().onChanged, isNull);
    expect(slider().value, -3);
    manual.onChangeEnd!(-12);
    await tester.pump();
    expect(container.read(settingsProvider).playbackNormalizationPreamp, -3);
    settings.setPlaybackNormalizationAutomatic(false);
    await tester.pump();
    expect(slider().value, -3);
  });

  testWidgets('reading another batch only changes the progress message', (
    tester,
  ) async {
    final automatic = AutomaticPreamp();
    await pump(tester, automatic: automatic);
    final slider = tester.widget<AppSlider>(find.byType(AppSlider));
    for (var i = 32; i <= 128; i += 32) {
      automatic.showReading(i, 1200);
      await tester.pump();
      expect(find.textContaining('$i of 1,200'), findsOneWidget);
      expect(tester.widget<AppSlider>(find.byType(AppSlider)), same(slider));
    }
  });

  testWidgets('bit-perfect output disables the controls', (tester) async {
    await pump(tester, enabled: false);
    expect(tester.widget<AppSlider>(find.byType(AppSlider)).onChanged, isNull);
  });

  testWidgets('the automatic pre-amp shows its value and the song behind it', (
    tester,
  ) async {
    LibraryGain gain(double highest, String title) => LibraryGain(
      songs: 3,
      highest: highest,
      typical: -8,
      title: title,
      artist: 'Artist',
    );
    final automatic = AutomaticPreamp();
    final container = await pump(tester, automatic: automatic);
    AppSlider slider() => tester.widget<AppSlider>(find.byType(AppSlider));

    // Until the tags were read, the value set by hand still applies.
    expect(slider().onChanged, isNull);
    expect(find.text('-3 dB (target -21 LUFS)'), findsOneWidget);
    automatic.showReading(32, 1200);
    await tester.pump();
    expect(find.textContaining('32 of 1,200'), findsOneWidget);

    await automatic.save((track: gain(6.3, 'Quiet'), album: gain(19, 'Hush')));
    await tester.pump();
    expect(find.text('-6.3 dB (target -24.3 LUFS)'), findsOneWidget);
    expect(slider().value, -6.3);
    expect(slider().onChanged, isNull);
    expect(find.textContaining('“Quiet” by Artist'), findsOneWidget);

    container
        .read(settingsProvider.notifier)
        .setPlaybackNormalizationMode('album');
    await tester.pump();
    expect(find.text('-15 dB (target -33 LUFS)'), findsOneWidget);
    expect(find.textContaining('as low as it goes'), findsOneWidget);
    expect(find.textContaining('“Hush” by Artist'), findsOneWidget);

    await automatic.save((track: gain(-2, 'Loud'), album: LibraryGain.none));
    await tester.pump();
    expect(find.text('0 dB (target -18 LUFS)'), findsOneWidget);
    expect(find.textContaining('has ReplayGain tags yet'), findsOneWidget);
    container
        .read(settingsProvider.notifier)
        .setPlaybackNormalizationMode('track');
    await tester.pump();
    expect(find.textContaining('has to be turned up'), findsOneWidget);
    expect(find.textContaining('Loud'), findsNothing);
  });

  testWidgets('the never clips promise goes once quiet songs rise', (
    tester,
  ) async {
    final container = await pump(tester);
    expect(find.textContaining('never clips'), findsOneWidget);

    container
        .read(settingsProvider.notifier)
        .setPlaybackNormalizationBoost(true);
    await tester.pump();
    expect(container.read(settingsProvider).playbackNormalizationBoost, isTrue);
    expect(find.textContaining('never clips'), findsNothing);
    expect(find.text('Lower values play quieter.'), findsOneWidget);
  });
}
