import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/local_track_batch_actions.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/batch_metadata_re_enrich.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/re_enrich_undo.dart';
import 'package:mornye/services/re_enrich_undo_store.dart';
import 'package:mornye/services/song_lyrics_check.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/re_enrich_field_dialog.dart';

import 'support/re_enrich_settings.dart';

LocalLibraryItem _song(
  String id, {
  String artist = 'Artist',
  String? genre,
  String? composer,
  bool hasLyrics = false,
  String? path,
}) => LocalLibraryItem(
  id: id,
  trackName: 'Song $id',
  artistName: artist,
  albumName: 'Album',
  albumArtist: 'Unknown Artist',
  genre: genre,
  composer: composer,
  hasLyrics: hasLyrics,
  filePath: path ?? '/music/$id.flac',
  scannedAt: DateTime(2026),
);

const _channel = MethodChannel('com.zarz.mornye/backend');

void _backend(
  WidgetTester? tester,
  Future<Object?> Function(MethodCall call) handler,
) {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(_channel, handler);
  addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
}

Widget _app(Widget child, {bool mornye = false}) => ProviderScope(
  overrides: [settingsProvider.overrideWith(ReEnrichTestSettings.new)],
  child: MaterialApp(
    theme: mornye ? MornyeTheme.build(Brightness.dark) : null,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: child),
  ),
);

BatchReEnrichRunner _runner({
  required Future<bool> Function(String, {required String local}) hasLyrics,
  required List<String> written,
}) => BatchReEnrichRunner(
  hasLyrics: hasLyrics,
  beginPhase: () async => ReEnrichTestSettings().build(),
  reEnrich: (request) async {
    written.add(request['file_path'] as String);
    expect(request['update_fields'], ['lyrics']);
    return {'method': 'native', 'lyrics_status': 'updated'};
  },
  writeSidecar: ({required audioFilePath, required reEnrichResult}) async {},
  undo: _noUndo,
);

final _noUndo = ReEnrichUndo(
  store: ReEnrichUndoStore(
    directory: () async => throw const FileSystemException('No storage'),
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('common values are shared, mixed or in neither', () {
    final common = commonManualValues([
      _song('1', genre: 'Pop', composer: 'One'),
      _song('2', genre: ' Pop ', composer: 'Two'),
    ]);
    expect(common.shared, {
      'artist_name': 'Artist',
      'album_name': 'Album',
      'genre': 'Pop',
    });
    expect(common.mixed, {'composer'});
    // A song without the tag differs from one that has it.
    expect(commonManualValues([_song('1', genre: 'Pop'), _song('2')]).mixed, {
      'genre',
    });
  });

  for (final mornye in [false, true]) {
    testWidgets('Edit details returns only what was changed ($mornye)', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(390, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      ReEnrichFieldSelection? result;
      await tester.pumpWidget(
        _app(
          mornye: mornye,
          Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await showReEnrichFieldDialog(
                context,
                selectedCount: 2,
                editing: [
                  _song('1', genre: 'Pop', composer: 'One'),
                  _song('2', genre: 'Pop', composer: 'Two'),
                ],
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Edit details'), findsOneWidget);
      expect(find.text('Fill missing tags'), findsNothing);
      expect(find.text('Mixed'), findsOneWidget);

      Finder field(String text) => find.byWidgetPredicate(
        (widget) => widget is EditableText && widget.controller.text == text,
      );
      // Nothing changed: nothing to review.
      await tester.tap(find.text('Review changes'));
      await tester.pumpAndSettle();
      expect(find.text('Edit details'), findsOneWidget);

      await tester.enterText(field('Pop'), 'Rock');
      await tester.enterText(field('Artist'), '');
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Review changes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Review changes'));
      await tester.pumpAndSettle();
      expect(result?.mode, ReEnrichBatchMode.manualValues);
      expect(result?.manualValues, {'genre': 'Rock'});
      expect(tester.takeException(), isNull);
    });
  }

  test('a lyrics lookup leaves songs alone whose file has lyrics', () async {
    final written = <String>[];
    final kept = <String>[];
    final failed = <String>[];
    final count =
        await _runner(
          written: written,
          hasLyrics: (source, {required local}) async {
            expect(local, source);
            if (source.contains('3')) throw StateError('unreadable');
            return source.contains('2');
          },
        ).apply(
          [
            for (final id in ['1', '2', '3'])
              BatchReEnrichPreview(
                item: _song(id),
                updateFields: const [ReEnrichFields.lyrics],
                enrichedMetadata: const {},
                changes: const [],
              ),
          ],
          shouldStop: () => false,
          onProgress: (_, _) {},
          onHasLyrics: (item) => kept.add(item.id),
          onFailed: (item, _) => failed.add(item.id),
        );
    expect(count, 1);
    expect(written, ['/music/1.flac']);
    expect(kept, ['2']);
    expect(failed, ['3']);
  });

  test('a song has lyrics in its tags or in a file beside it', () async {
    var embedded = false;
    _backend(null, (call) async {
      expect(call.method, 'readAudioMetadata');
      return {'trackName': 'Song', 'hasLyrics': embedded};
    });
    final folder = await Directory.systemTemp.createTemp('lyrics');
    addTearDown(() => folder.delete(recursive: true));
    final song = '${folder.path}/song.flac';
    expect(await songHasLyrics(song, local: song), isFalse);
    embedded = true;
    expect(await songHasLyrics(song, local: song), isTrue);
    embedded = false;
    await File('${folder.path}/song.lrc').writeAsString('[ti:Only a tag]');
    expect(await songHasLyrics(song, local: song), isFalse);
    await File('${folder.path}/song.lrc').writeAsString('[00:01.00]Line');
    expect(await songHasLyrics(song, local: song), isTrue);
  });

  Future<List<String>> findLyrics(
    WidgetTester tester,
    List<LocalLibraryItem> songs,
  ) async {
    final events = <String>[];
    await tester.pumpWidget(
      _app(
        Consumer(
          builder: (context, ref, _) => TextButton(
            onPressed: () => reEnrichLocalTracks(
              context,
              ref,
              songs,
              task: ReEnrichTask.findLyrics,
              isActive: () => true,
              onSelectionHide: () async => events.add('hide'),
              onSelectionRestore: () => events.add('restore'),
              onComplete: () => events.add('complete'),
              refreshLibrary: (written) async =>
                  events.add('wrote ${written.join(',')}'),
              undo: _noUndo,
            ),
            child: const Text('Start'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Start'));
    await tester.pumpAndSettle();
    return events;
  }

  testWidgets('Find lyrics shows them, skips songs with lyrics and says so', (
    tester,
  ) async {
    final requests = <String>[];
    _backend(tester, (call) async {
      if (call.method == 'readAudioMetadata') {
        return {'trackName': 'Song', 'hasLyrics': false};
      }
      if (call.method == 'getLyricsLRCWithSource') {
        return {
          'lyrics': (call.arguments as Map)['track_name'] == 'Song 1'
              ? '[00:01.00]Found'
              : '',
        };
      }
      if (call.method != 'reEnrichFile') return null;
      final request =
          jsonDecode((call.arguments as Map)['request_json'] as String) as Map;
      requests.add('${request['track_name']}: ${request['chosen_lyrics']}');
      return {'method': 'native', 'lyrics_status': 'updated'};
    });
    // Documents of a folder grant keep this off the real file system.
    final events = await findLyrics(tester, [
      _song('1', path: 'content://music/1.flac'),
      _song('2', path: 'content://music/2.flac'),
      _song('3', hasLyrics: true),
    ]);
    expect(find.textContaining('No lyrics found for 1 song'), findsOneWidget);
    expect(requests, isEmpty);
    await tester.tap(find.text('Save lyrics (1)'));
    await tester.pumpAndSettle();
    expect(requests, ['Song 1: [00:01.00]Found']);
    expect(
      find.text(
        'Lyrics added to 1 song.\nNo lyrics found for 1 song.\n'
        '1 song already has lyrics and is skipped.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(events, ['hide', 'wrote 1', 'complete']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Find lyrics has nothing to do when every song has them', (
    tester,
  ) async {
    _backend(tester, (call) async => fail('No backend call expected'));
    final events = await findLyrics(tester, [_song('1', hasLyrics: true)]);
    expect(
      find.text('All selected songs already have lyrics.'),
      findsOneWidget,
    );
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(events, ['hide', 'restore']);
  });
}
