import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/services/batch_track_actions.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_action_button.dart';
import 'package:mornye/widgets/sheet_pages.dart';

void main() {
  for (final mornye in [false, true]) {
    testWidgets('mixed batch retains the 48 kHz option ($mornye)', (
      tester,
    ) async {
      final items = [
        for (final (depth, rate) in [(16, 44100), (24, 96000)])
          UnifiedLibraryItem.fromLocalLibrary(
            LocalLibraryItem(
              id: '$rate',
              trackName: 'Track',
              artistName: 'Artist',
              albumName: 'Album',
              filePath: '/music/$rate.flac',
              format: 'flac',
              bitDepth: depth,
              sampleRate: rate,
              scannedAt: DateTime(2026),
            ),
          ),
      ];
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: mornye ? MornyeTheme.build(Brightness.light) : ThemeData(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: _BatchConvertHarness(items: items),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('open-batch-convert')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('48 kHz'));
      await tester.tap(find.text('48 kHz'));
      await tester.pumpAndSettle();
      expect(find.text('48 kHz'), findsOneWidget);
      expect(find.text('16-bit'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  test('a batch where every file failed leads with the failure', () {
    final l10n = lookupAppLocalizations(const Locale('en'));
    final failed = batchConvertResultMessage(
      l10n,
      successCount: 0,
      total: 2,
      targetFormat: 'MP3',
      failures: ['Song', 'Other'],
    );
    expect(failed, 'Could not convert 2 songs');
    expect(
      batchConvertResultMessage(
        l10n,
        successCount: 1,
        total: 2,
        targetFormat: 'MP3',
        failures: ['Song'],
      ),
      'Converted 1 of 2 songs to MP3 • Could not convert Song',
    );
    expect(
      batchConvertResultMessage(
        lookupAppLocalizations(const Locale('id')),
        successCount: 0,
        total: 1,
        targetFormat: 'MP3',
        failures: ['Song'],
      ),
      'Tidak dapat mengubah format Song',
    );
    expect(
      batchConvertResultMessage(
        l10n,
        successCount: 1,
        total: 1,
        targetFormat: 'MP3',
        failures: const [],
      ),
      'Converted 1 of 1 song to MP3',
    );
  });

  test('a stopped batch says it stopped', () {
    for (final (locale, none, some) in [
      ('en', 'Conversion stopped', 'Stopped after converting 2 of 5'),
      (
        'id',
        'Perubahan format dihentikan',
        'Dihentikan setelah mengubah format 2 dari 5',
      ),
    ]) {
      final l10n = lookupAppLocalizations(Locale(locale));
      String message(int converted) => batchConvertResultMessage(
        l10n,
        successCount: converted,
        total: 5,
        targetFormat: 'MP3',
        failures: const [],
        stopped: true,
      );
      expect(message(0), none);
      expect(message(2), some);
    }
  });

  testWidgets('a selection with nothing to convert says so', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: _BatchConvertHarness(
            items: [
              UnifiedLibraryItem(
                id: 'track-1',
                trackName: 'Track',
                artistName: 'Artist',
                albumName: 'Album',
                filePath: '/music/track.dsf',
                addedAt: DateTime(2026),
                source: LibraryItemSource.local,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('open-batch-convert')));
    await tester.pumpAndSettle();
    expect(find.text('No convertible songs selected'), findsOneWidget);
    expect(find.byKey(const Key('open-batch-convert')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'batch conversion keeps a valid context after its launcher is removed',
    (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            localizationsDelegates: [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: _BatchConvertHarness(),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('open-batch-convert')));
      await tester.pumpAndSettle();

      final convertButton = find.widgetWithText(
        AppActionButton,
        'Convert 1 song',
      );
      await tester.scrollUntilVisible(
        convertButton,
        300,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(convertButton);
      await tester.pumpAndSettle();

      expect(find.byType(SheetQuestionPage), findsOneWidget);
      expect(
        find.textContaining('Original files will be deleted'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}

class _BatchConvertHarness extends ConsumerStatefulWidget {
  const _BatchConvertHarness({this.items});

  final List<UnifiedLibraryItem>? items;

  @override
  ConsumerState<_BatchConvertHarness> createState() =>
      _BatchConvertHarnessState();
}

class _BatchConvertHarnessState extends ConsumerState<_BatchConvertHarness> {
  bool _showLauncher = true;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _showLauncher
          ? Builder(
              builder: (launcherContext) => FilledButton(
                key: const Key('open-batch-convert'),
                onPressed: () => showBatchConvertSheet(
                  launcherContext,
                  ref,
                  widget.items ??
                      [
                        UnifiedLibraryItem(
                          id: 'track-1',
                          trackName: 'Track',
                          artistName: 'Artist',
                          albumName: 'Album',
                          filePath: '/music/track.flac',
                          addedAt: DateTime(2026),
                          source: LibraryItemSource.local,
                        ),
                      ],
                  onExitSelectionMode: () {},
                  onSheetOpen: () => setState(() => _showLauncher = false),
                ),
                child: const Text('Open'),
              ),
            )
          : const SizedBox.shrink(),
    );
  }
}
