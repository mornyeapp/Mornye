import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/screens/track_metadata_screen.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/tooltip_finder.dart';

final _date = DateTime(2026, 8, 5, 14, 30);

Future<void> _pump(WidgetTester tester, Widget screen, Locale locale) async {
  tester.view.physicalSize = const Size(393, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: AppTheme.dark(),
        locale: locale,
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: screen,
      ),
    ),
  );
  await tester.pumpAndSettle();
  // Lyrics a file lacks are asked for once more after a moment.
  await tester.pump(const Duration(seconds: 6));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.zarz.mornye/backend');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    messenger.setMockMethodCallHandler(channel, (call) async {
      return switch (call.method) {
        'safStat' => jsonEncode({'exists': true, 'size': 100}),
        'readAudioMetadata' ||
        'readFileMetadata' ||
        'getSafFileModTimes' => '{}',
        'extractCoverToFile' => jsonEncode({'error': 'No cover'}),
        _ => null,
      };
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  testWidgets('the file date follows the app language', (tester) async {
    await _pump(
      tester,
      TrackMetadataScreen(
        item: DownloadHistoryItem(
          id: 'downloaded-song',
          trackName: 'Song',
          artistName: 'Artist',
          albumName: 'Album',
          filePath: 'content://library/document/song.flac',
          service: 'example-provider',
          downloadedAt: _date,
          format: 'flac',
        ),
      ),
      const Locale('id'),
    );

    expect(
      find.text(DateFormat.yMMMd('id').add_Hm().format(_date)),
      findsOneWidget,
    );
    expect(find.textContaining('Aug'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final local in [false, true]) {
    testWidgets('the file date is called Downloaded only for downloads '
        '(local=$local)', (tester) async {
      const path = 'content://library/document/song.flac';
      await _pump(
        tester,
        local
            ? TrackMetadataScreen(
                localItem: LocalLibraryItem(
                  id: 'local-song',
                  trackName: 'Song',
                  artistName: 'Artist',
                  albumName: 'Album',
                  filePath: path,
                  scannedAt: _date,
                  format: 'flac',
                ),
              )
            : TrackMetadataScreen(
                item: DownloadHistoryItem(
                  id: 'downloaded-song',
                  trackName: 'Song',
                  artistName: 'Artist',
                  albumName: 'Album',
                  filePath: path,
                  service: 'example-provider',
                  downloadedAt: _date,
                  format: 'flac',
                ),
              ),
        const Locale('en'),
      );

      expect(find.text('Downloaded'), local ? findsNothing : findsOneWidget);
      expect(find.text('Added'), local ? findsOneWidget : findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a share that fails says so in the app language', (tester) async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      return switch (call.method) {
        'safStat' => jsonEncode({'exists': true, 'size': 100}),
        'safExists' => true,
        'shareContentUri' => throw PlatformException(code: 'unavailable'),
        'readAudioMetadata' ||
        'readFileMetadata' ||
        'getSafFileModTimes' => '{}',
        'extractCoverToFile' => jsonEncode({'error': 'No cover'}),
        _ => null,
      };
    });
    await _pump(
      tester,
      TrackMetadataScreen(
        item: DownloadHistoryItem(
          id: 'downloaded-song',
          trackName: 'Song',
          artistName: 'Artist',
          albumName: 'Album',
          filePath: 'content://library/document/song.flac',
          service: 'example-provider',
          downloadedAt: _date,
          format: 'flac',
        ),
      ),
      const Locale('en'),
    );

    await tester.tap(findByTooltip('Show menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Share').last);
    await tester.pumpAndSettle();

    expect(find.text('Could not share this song'), findsOneWidget);
    expect(find.textContaining('Failed to share file'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
