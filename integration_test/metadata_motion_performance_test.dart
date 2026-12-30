import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/track_metadata_edit_sheet.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';

import '../test/support/fixed_settings.dart';
import 'performance_probe.dart';

class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => const ExtensionState(isInitialized: true);
}

/// Use a synthetic form. No file, online lookup or persisted setting is needed.
void main() {
  final binding = PerformanceTestBinding.ensureInitialized();
  for (final mornye in [false, true]) {
    final style = mornye ? 'cupertino' : 'material';
    testWidgets('reverse the auto-fill disclosure on $style', (tester) async {
      final probe = PerformanceProbe(binding, tester, suite: 'metadata_$style');
      const channel = MethodChannel('com.zarz.mornye/backend');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => '{"error":"no cover"}',
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            extensionProvider.overrideWith(_Extensions.new),
            settingsProvider.overrideWith(FixedSettingsNotifier.new),
          ],
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.dark)
                : AppTheme.dark(),
            locale: const Locale('en'),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Builder(
                builder: (context) => EditMetadataSheet(
                  colorScheme: Theme.of(context).colorScheme,
                  initialValues: const {'title': 'Example', 'artist': 'Artist'},
                  filePath: '/fixture/missing.flac',
                  durationMs: 0,
                  artistTagMode: 'all',
                ),
              ),
            ),
          ),
        ),
      );
      Future<void> frames(int count) async {
        for (var i = 0; i < count; i++) {
          await binding.endOfFrame;
        }
      }

      await probe.wait(const Duration(milliseconds: 1200));
      final toggle = tester.getCenter(find.text('Auto-fill from online'));
      final choices = find.text('Find metadata');
      await probe.measure(
        'open_and_reverse',
        () async {
          await frames(1);
          await tester.tapAt(toggle);
          await frames(10);
          expect(choices, findsOneWidget);
          await tester.tapAt(toggle);
          await frames(6);
          await tester.tapAt(toggle);
          await frames(14);
          await tester.tapAt(toggle);
          await frames(15);
        },
        warmup: () async {},
        beforeRun: () async => expect(choices, findsNothing),
        continuous: true,
      );
      expect(choices, findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await probe.finish();
    });
  }
}
