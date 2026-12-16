import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/track_detail_actions.dart';

void main() {
  test('the import question counts one song in the singular', () {
    final l10n = lookupAppLocalizations(const Locale('en'));
    expect(
      l10n.dialogImportPlaylistMessage(1),
      'Found 1 track in the playlist file. Add it to the download queue?',
    );
    expect(
      l10n.dialogImportPlaylistMessage(3),
      'Found 3 tracks in the playlist file. Add them to download queue?',
    );
    // The reading step names no file type, since M3U files import too.
    expect(l10n.playlistImportReading, 'Reading the playlist file...');
    expect(
      lookupAppLocalizations(const Locale('id')).playlistImportReading,
      'Membaca file playlist...',
    );
  });

  for (final mornye in [false, true]) {
    testWidgets('an import that adds nothing says why (mornye: $mornye)', (
      tester,
    ) async {
      late BuildContext messageContext;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: mornye ? MornyeTheme.build(Brightness.light) : ThemeData(),
            builder: (context, child) => AppScaffoldMessenger(child: child!),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (context) {
                messageContext = context;
                return const Scaffold(body: SizedBox.expand());
              },
            ),
          ),
        ),
      );
      showQueuedSnackbar(messageContext, 0, 4);
      await tester.pumpAndSettle();
      expect(
        find.text('All 4 tracks are already downloaded or queued'),
        findsOneWidget,
      );
      expect(find.textContaining('0 added'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
