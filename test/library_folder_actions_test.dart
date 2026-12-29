import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/library_scan_failure.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/library_settings_page.dart';
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';
import 'support/settings_part_page.dart';

class _Library extends LocalLibraryNotifier {
  final removed = <String>[];

  @override
  LocalLibraryState build() => LocalLibraryState(
    totalCount: 5,
    sources: const [
      LocalLibrarySource(
        id: 'music',
        path: '/music',
        displayName: 'Saved music',
        trackCount: 5,
      ),
    ],
    scanFailures: const {
      'music': LibraryScanFailures(
        count: 1,
        files: [LibraryScanFailure(path: '/music/Broken.flac', message: 'bad')],
      ),
    },
  );

  @override
  Future<void> removeSource(String id) async => removed.add(id);
}

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

void main() {
  final sheets = find.byType(BottomSheet, skipOffstage: false);

  Future<_Library> open(WidgetTester tester, {bool mornye = false}) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(430, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final library = _Library();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(
            () => FixedSettingsNotifier(
              const AppSettings(localLibraryEnabled: true),
            ),
          ),
          localLibraryProvider.overrideWith(() => library),
          downloadHistoryProvider.overrideWith(_History.new),
        ],
        child: MaterialApp(
          theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: mornye
              ? const LibrarySettingsPage()
              : const SettingsPartPage(SettingsPart.folders),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Saved music'), 200);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Saved music'));
    await tester.pumpAndSettle();
    return library;
  }

  testWidgets('the actions of a folder go on in their sheet', (tester) async {
    final library = await open(tester);
    await tester.tap(find.text('See which files and why'));
    await tester.pumpAndSettle();
    expect(find.text('Broken.flac'), findsOneWidget);
    expect(sheets, findsOneWidget);
    await tester.tap(find.byTooltip('Back').hitTestable());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Remove library folder').hitTestable());
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(sheets, findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(library.removed, isEmpty);

    await tester.tap(find.text('Remove library folder').hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
    await tester.pumpAndSettle();
    expect(library.removed, ['music']);
    expect(sheets, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('in Mornye the sheet closes before the question', (tester) async {
    final library = await open(tester, mornye: true);
    await tester.tap(find.text('Remove library folder'));
    await tester.pumpAndSettle();
    expect(sheets, findsNothing);
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(library.removed, ['music']);
    expect(tester.takeException(), isNull);
  });
}
