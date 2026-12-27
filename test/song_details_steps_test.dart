import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/screens/track_metadata_edit_sheet.dart';
import 'package:mornye/screens/track_metadata_screen.dart';
import 'package:mornye/services/downloaded_embedded_cover_resolver.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/batch_convert_sheet.dart';
import 'package:mornye/widgets/sheet_pages.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/song_menu.dart';

class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => const ExtensionState(isInitialized: true);
}

/// The steps of a song's actions in the sheet of its More menu.
void main() {
  const channel = MethodChannel('com.zarz.mornye/backend');
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  const path = 'content://library/document/song.flac';
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  late Directory root;
  late Completer<void> search;
  late Completer<void> writing;
  final calls = <String>[];

  setUp(() async {
    calls.clear();
    search = Completer();
    writing = Completer();
    SharedPreferences.setMockInitialValues({});
    debugDesktopPlatformOverride = false;
    root = await Directory.systemTemp.createTemp('song-steps-');
    DownloadedEmbeddedCoverResolver.setPersistentCacheDirectoryForTesting(root);
    messenger.setMockMethodCallHandler(paths, (_) async => root.path);
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      switch (call.method) {
        case 'safStat':
          return jsonEncode({'exists': true, 'size': 100});
        case 'readFileMetadata' || 'readAudioMetadata':
          return jsonEncode({
            'title': 'Song A',
            'artist': 'Artist',
            'album': 'Old Album',
            'genre': 'Rock',
            'lyrics': '',
          });
        case 'extractCoverToFile':
          return jsonEncode({'error': 'No cover'});
        case 'getLyricsLRCWithSource':
          return jsonEncode({'lyrics': ''});
        case 'getSafFileModTimes':
          return '{}';
        case 'parseCueSheet':
          return jsonEncode({
            'album': 'Old Album',
            'artist': 'Artist',
            'audio_path': 'content://library/document/album.flac',
            'tracks': [
              {'number': 1, 'title': 'First Part', 'artist': 'Artist'},
            ],
          });
        case 'reEnrichFile':
          final request =
              jsonDecode((call.arguments as Map)['request_json'] as String)
                  as Map;
          if (request['preview_only'] != true) {
            await writing.future;
            return {'method': 'native'};
          }
          if (request['selected_candidate'] == null) {
            await search.future;
            return {
              'method': 'preview',
              'enriched_metadata': <String, dynamic>{},
              'candidates': [
                for (final id in ['one', 'two'])
                  {
                    'provider_id': 'provider-a',
                    'id': id,
                    'name': 'Song A',
                    'artists': 'Artist',
                    'album_name': 'Album $id',
                    'match': 'strong',
                    'match_score': 0,
                  },
              ],
            };
          }
          final id = (request['selected_candidate'] as Map)['id'];
          if (id == 'two') {
            throw PlatformException(code: 'offline', message: 'No answer');
          }
          return {
            'method': 'preview',
            'enriched_metadata': {'album_name': 'New Album'},
          };
        default:
          return null;
      }
    });
  });

  tearDown(() async {
    debugDesktopPlatformOverride = null;
    DownloadedEmbeddedCoverResolver.setPersistentCacheDirectoryForTesting(null);
    messenger.setMockMethodCallHandler(paths, null);
    messenger.setMockMethodCallHandler(channel, null);
    await root.delete(recursive: true);
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 24; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 4)),
      );
    }
  }

  Future<void> openRow(
    WidgetTester tester,
    String label, {
    String format = 'flac',
  }) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [extensionProvider.overrideWith(_Extensions.new)],
        child: MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: TrackMetadataScreen(
            localItem: LocalLibraryItem(
              id: 'song',
              trackName: 'Song A',
              artistName: 'Artist',
              albumName: 'Old Album',
              genre: 'Rock',
              filePath: path,
              scannedAt: DateTime(2026),
              format: format,
            ),
          ),
        ),
      ),
    );
    await settle(tester);
    await openSongTools(tester, settle: settle);
    await tester.ensureVisible(find.text(label));
    await tester.tap(find.text(label));
    await settle(tester);
  }

  final sheets = find.byType(BottomSheet);
  Finder back() => find.byTooltip('Back').hitTestable();
  bool inMenu(WidgetTester tester, String row) =>
      sheets.evaluate().length == 1 &&
      find.text(row).hitTestable().evaluate().isNotEmpty;

  testWidgets('re-enrich goes from the search to the review in the menu', (
    tester,
  ) async {
    await openRow(tester, 'Re-enrich');
    expect(sheets, findsOneWidget);
    expect(find.text('Searching metadata online...'), findsOneWidget);
    search.complete();
    await settle(tester);
    expect(find.textContaining('Album one').hitTestable(), findsOneWidget);

    // One that cannot be looked up is a page, with the results before it.
    await tester.tap(find.textContaining('Album two'));
    await settle(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.textContaining('Failed: '), findsOneWidget);
    await tester.tap(back());
    await settle(tester);

    await tester.tap(find.textContaining('Album one'));
    await settle(tester);
    expect(find.textContaining('New Album').hitTestable(), findsOneWidget);
    await tester.tap(back());
    await settle(tester);
    expect(find.textContaining('Album one').hitTestable(), findsOneWidget);
    expect(sheets, findsOneWidget);
    await tester.tap(back());
    await settle(tester);
    expect(inMenu(tester, 'Re-enrich'), isTrue);
    expect(calls.where((call) => call == 'reEnrichFile'), hasLength(3));
  });

  testWidgets('re-enrich given up while it searches is the menu again', (
    tester,
  ) async {
    await openRow(tester, 'Re-enrich');
    await tester.tap(back());
    await settle(tester);
    expect(inMenu(tester, 'Re-enrich'), isTrue);
    search.complete();
    await settle(tester);
    expect(inMenu(tester, 'Re-enrich'), isTrue);
  });

  testWidgets('re-enrich writes on when its sheet is closed', (tester) async {
    search.complete();
    await openRow(tester, 'Re-enrich');
    await tester.tap(find.textContaining('Album one'));
    await settle(tester);
    await tester.tap(find.text('Apply changes'));
    await settle(tester);
    expect(find.text('Re-enriching metadata...'), findsOneWidget);
    expect(back(), findsNothing);
    await tester.tapAt(const Offset(200, 20));
    await settle(tester);
    expect(sheets, findsNothing);
    calls.clear();
    writing.complete();
    await settle(tester);
    // The page reads what was written.
    expect(calls, contains('readFileMetadata'));
    expect(calls, isNot(contains('reEnrichFile')));
    // Past the time the page gives its lyrics to be read.
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('the tags are edited in the menu, which Back leads to', (
    tester,
  ) async {
    await openRow(tester, 'Edit Metadata');
    expect(sheets, findsOneWidget);
    expect(find.byType(EditMetadataSheet), findsOneWidget);
    expect(find.byType(SheetPageHeader).hitTestable(), findsOneWidget);
    await tester.tap(back());
    await settle(tester);
    expect(find.byType(EditMetadataSheet), findsNothing);
    expect(inMenu(tester, 'Edit Metadata'), isTrue);
  });

  testWidgets('typed tags ask before Back, a tap beside and a pull down', (
    tester,
  ) async {
    await openRow(tester, 'Edit Metadata');
    final title = find.byWidgetPredicate(
      (widget) => widget is EditableText && widget.controller.text == 'Song A',
    );
    await tester.ensureVisible(title);
    await tester.enterText(title, 'Song B');
    await settle(tester);

    for (final leave in <Future<void> Function()>[
      () => tester.tap(back()),
      () => tester.binding.handlePopRoute(),
      () => tester.tapAt(const Offset(200, 20)),
      () => tester.fling(
        find.text('Edit Metadata').hitTestable(),
        const Offset(0, 700),
        2000,
      ),
    ]) {
      await leave();
      await settle(tester);
      expect(find.text('Discard Changes?').hitTestable(), findsOneWidget);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(sheets, findsOneWidget);
      await tester.tap(find.text('Cancel').hitTestable());
      await settle(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Song B').hitTestable(), findsOneWidget);
    }
    await tester.tap(back());
    await settle(tester);
    await tester.tap(find.text('Discard').hitTestable());
    await settle(tester);
    expect(find.byType(EditMetadataSheet), findsNothing);
    expect(inMenu(tester, 'Edit Metadata'), isTrue);
  });

  testWidgets('a conversion is set, asked about and set again in the menu', (
    tester,
  ) async {
    await openRow(tester, 'Convert Format');
    expect(sheets, findsOneWidget);
    final convert = find.text('FLAC → Opus @ 128k').hitTestable();
    expect(find.byType(BatchConvertSheet), findsOneWidget);
    await tester.tap(find.text('Opus').hitTestable());
    await settle(tester);
    await tester.tap(convert);
    await settle(tester);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('Confirm Conversion').hitTestable(), findsOneWidget);
    // Cancel leads back to the options as they were set.
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(sheets, findsOneWidget);
    expect(convert, findsOneWidget);
    await tester.tap(back());
    await settle(tester);
    expect(inMenu(tester, 'Convert Format'), isTrue);
  });

  testWidgets('a CUE sheet is read, shown and split from the menu', (
    tester,
  ) async {
    await openRow(tester, 'Split CUE Sheet', format: 'cue+flac');
    expect(sheets, findsOneWidget);
    expect(find.text('First Part').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Split into Tracks'));
    await settle(tester);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('Split CUE Album').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(find.text('First Part').hitTestable(), findsOneWidget);
    await tester.tap(find.text('Split into Tracks').hitTestable());
    await settle(tester);
    expect(calls, isNot(contains('safCopyToTemp')));
    await tester.tap(find.text('Split into Tracks').hitTestable());
    await settle(tester);
    expect(sheets, findsNothing);
    expect(calls, contains('safCopyToTemp'));
  });
}
