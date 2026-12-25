import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show Uint8List;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/equalizer_settings.dart';
import 'package:mornye/providers/equalizer_provider.dart';
import 'package:mornye/screens/equalizer_screen.dart';
import 'package:mornye/services/playback_equalizer.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_switch.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/desktop/desktop_sheet_controls.dart'
    show DesktopSlider, DesktopValueLabel;
import 'package:mornye/widgets/mornye_level_slider.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Keeps what a save dialog was asked to write.
class _Saver extends FilePickerPlatform {
  final saved = <String, String>{};

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    @Deprecated('Unused here') List<String>? allowedExtensions,
    dynamic Function(FilePickerStatus)? onFileSaving,
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    saved[fileName] = utf8.decode(bytes);
    return Uri.file('/saved/$fileName');
  }
}

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  required bool mornye,
  required bool desktop,
}) async {
  debugDesktopPlatformOverride = desktop;
  addTearDown(() => debugDesktopPlatformOverride = null);
  tester.view.physicalSize = const Size(1400, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer();
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const EqualizerScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    playbackEqualizer.value = const EqualizerSettings();
    playbackEqualizerError.value = null;
  });

  testWidgets('Mornye on a computer uses checkboxes and no grouped cards', (
    tester,
  ) async {
    final container = await _pump(tester, mornye: true, desktop: true);
    expect(find.byType(SettingsGroup), findsNothing);
    expect(find.byType(AppSwitch), findsNothing);
    // On, headroom, limiter and compressor.
    expect(find.byType(DesktopCheckRow), findsNWidgets(4));
    final heading = tester.widget<Text>(find.text('Bands'));
    expect(heading.style?.fontSize, 15);
    final faders = tester
        .widgetList<MornyeLevelSlider>(find.byType(MornyeLevelSlider))
        .where((slider) => slider.vertical);
    expect(faders, hasLength(10));
    expect(faders.every((slider) => slider.knobRadius == 7.25), isTrue);
    expect(find.text('Reset'), findsOneWidget);

    expect(container.read(equalizerProvider).settings.enabled, isFalse);
    await tester.tap(find.text('Enable equalizer'));
    await tester.pump();
    expect(container.read(equalizerProvider).settings.enabled, isTrue);
    expect(tester.takeException(), isNull);
  });

  for (final desktop in [false, true]) {
    testWidgets(
      'tone and compressor sliders keep their steps (desktop=$desktop)',
      (tester) async {
        final container = await _pump(tester, mornye: true, desktop: desktop);
        final notifier = container.read(equalizerProvider.notifier);
        notifier.update(const EqualizerSettings(compressor: true));
        await tester.pumpAndSettle();
        final sliders = {
          for (final slider in tester.widgetList<MornyeLevelSlider>(
            find.byType(MornyeLevelSlider),
          ))
            if (!slider.vertical) slider.semanticLabel: slider,
        };
        for (final (title, min, max, step) in [
          ('Preamp', -24, 12, 0.5),
          ('Bass', -12, 12, 0.5),
          ('Treble', -12, 12, 0.5),
          ('Balance', -100, 100, 1),
          ('Threshold', -60, 0, 0.5),
          ('Ratio', 1, 20, 0.5),
          ('Attack', 1, 100, 1),
          ('Release', 20, 1000, 10),
        ]) {
          final slider = sliders[title]!;
          expect(
            (slider.min, slider.max, slider.step),
            (min, max, step),
            reason: title,
          );
        }
        sliders['Balance']!.onChanged!(31.6);
        sliders['Release']!.onChanged!(166);
        sliders['Ratio']!.onChanged!(2.4);
        await tester.pumpAndSettle();
        final settings = container.read(equalizerProvider).settings;
        expect(settings.balance, 0.32);
        expect(settings.release, 170);
        expect(settings.ratio, 2.5);
        notifier.update(const EqualizerSettings(parametric: true));
        await tester.pumpAndSettle();
        expect(find.text('Bass'), findsNothing);
        expect(find.text('Treble'), findsNothing);
        expect(find.text('Release'), findsNothing);
      },
    );
  }

  testWidgets('a computer saves an exported preset as a file', (tester) async {
    final saver = _Saver();
    final original = FilePickerPlatform.instance;
    FilePickerPlatform.instance = saver;
    addTearDown(() => FilePickerPlatform.instance = original);
    await _pump(tester, mornye: true, desktop: true);
    await tester.tap(find.text('Flat').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Share preset'));
    await tester.pumpAndSettle();
    expect(saver.saved.keys, ['mornye-equalizer.json']);
    expect(saver.saved.values.single, contains('Flat'));
  });

  for (final mornye in [false, true]) {
    testWidgets('unreadable settings are told in the app language '
        '(mornye: $mornye)', (tester) async {
      SharedPreferences.setMockInitialValues({
        EqualizerController.storageKey: '{',
      });
      final container = await _pump(tester, mornye: mornye, desktop: mornye);
      expect(
        container.read(equalizerProvider).error,
        EqualizerStorageError.read,
      );
      final l10n = tester.element(find.byType(EqualizerScreen)).l10n;
      expect(find.text(l10n.equalizerReadFailed), findsOneWidget);
    });
  }

  testWidgets('Mornye on a computer picks a preset from the pop-up', (
    tester,
  ) async {
    final container = await _pump(tester, mornye: true, desktop: true);
    // Untouched settings match the Flat preset.
    await tester.tap(find.text('Flat').first);
    await tester.pumpAndSettle();
    expect(find.text('Save preset'), findsOneWidget);
    expect(find.text('Import preset'), findsOneWidget);
    final rock = EqualizerPreset.builtIn.firstWhere((p) => p.name == 'Rock');
    await tester.tap(find.text('Rock').last);
    await tester.pumpAndSettle();
    expect(
      container.read(equalizerProvider).settings.gains,
      rock.settings.gains,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Mornye on a computer lists filters with checkboxes', (
    tester,
  ) async {
    final container = await _pump(tester, mornye: true, desktop: true);
    container
        .read(equalizerProvider.notifier)
        .update(
          const EqualizerSettings(
            parametric: true,
            filters: [EqualizerFilter(frequency: 220, gain: -2)],
          ),
        );
    await tester.pumpAndSettle();
    expect(find.text('220 Hz'), findsOneWidget);
    expect(find.text('Add filter'), findsOneWidget);
    // The filter's box joins the four page checkboxes.
    expect(find.byType(DesktopCheckRow), findsNWidgets(5));
    await tester.tap(find.bySemanticsLabel(RegExp('220 Hz')).first);
    await tester.pump();
    expect(
      container.read(equalizerProvider).settings.filters.single.enabled,
      isFalse,
    );
  });

  testWidgets('Mornye on a computer edits a filter in a compact panel', (
    tester,
  ) async {
    final container = await _pump(tester, mornye: true, desktop: true);
    container
        .read(equalizerProvider.notifier)
        .update(
          const EqualizerSettings(
            parametric: true,
            filters: [EqualizerFilter(frequency: 220, gain: -2)],
          ),
        );
    await tester.pumpAndSettle();
    await tester.tap(find.text('220 Hz'));
    await tester.pumpAndSettle();
    // Thin sliders under 13 pt labels with a small pencil each.
    expect(find.byType(DesktopSlider), findsNWidgets(3));
    expect(find.byType(DesktopValueLabel), findsNWidgets(3));
    final pencils = find.byWidgetPredicate(
      (w) => w is DesktopGlyphButton && w.icon == CupertinoIcons.pencil,
    );
    expect(pencils, findsNWidgets(3));
    expect(tester.getSize(pencils.first), const Size(22, 22));
    final remove = find.widgetWithText(DesktopPushButton, 'Remove filter');
    final done = find.widgetWithText(DesktopPushButton, 'Done');
    expect(tester.widget<DesktopPushButton>(remove).destructive, isTrue);
    expect(tester.widget<DesktopPushButton>(done).accent, isTrue);
    await tester.tap(done);
    await tester.pumpAndSettle();
    expect(find.byType(DesktopSlider), findsNothing);
    expect(container.read(equalizerProvider).settings.filters, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  for (final (mornye, desktop) in [(true, false), (false, true)]) {
    testWidgets('mornye $mornye on desktop $desktop edits a filter with '
        'its own sliders', (tester) async {
      final container = await _pump(tester, mornye: mornye, desktop: desktop);
      container
          .read(equalizerProvider.notifier)
          .update(
            const EqualizerSettings(
              parametric: true,
              filters: [EqualizerFilter(frequency: 220, gain: -2)],
            ),
          );
      await tester.pumpAndSettle();
      await tester.tap(find.text('220 Hz'));
      await tester.pumpAndSettle();
      expect(find.byType(DesktopSlider), findsNothing);
      expect(find.byType(DesktopPushButton), findsNothing);
      expect(find.text('Remove filter'), findsOneWidget);
    });

    testWidgets('mornye $mornye on desktop $desktop keeps its layout', (
      tester,
    ) async {
      await _pump(tester, mornye: mornye, desktop: desktop);
      expect(find.byType(SettingsGroup), findsWidgets);
      expect(find.byType(AppSwitch), findsWidgets);
      expect(find.byType(DesktopCheckRow), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
