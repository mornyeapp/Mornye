import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/utils/path_match_keys.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Map<String, dynamic> _download(String id, String path, int day) => {
  'id': id,
  'trackName': 'Track $id',
  'artistName': 'Artist',
  'albumName': 'Album',
  'filePath': path,
  'service': 'example-provider',
  'downloadedAt': DateTime.utc(2026, 8, day).toIso8601String(),
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('history-paths-batch-');
    sqfliteFfiInit();
    final previousFactory = databaseFactoryOrNull;
    databaseFactory = databaseFactoryFfi;
    messenger.setMockMethodCallHandler(paths, (_) async => root.path);
    addTearDown(() async {
      await HistoryDatabase.instance.close();
      messenger.setMockMethodCallHandler(paths, null);
      databaseFactory = previousFactory;
      await root.delete(recursive: true);
    });
  });

  test(
    'an album download matches only files belonging to the requested edition',
    () async {
      final db = HistoryDatabase.instance;
      final standard = {
        ..._download('standard', '/standard/1.flac', 1),
        'trackName': 'Song',
        'isrc': 'USAAA2600001',
        'spotifyId': 'recording',
      };
      final deluxe = {
        ...standard,
        ..._download('deluxe', '/deluxe/1.flac', 2),
        'trackName': 'Song',
        'albumName': 'Album (Deluxe)',
      };
      HistoryLookupRequest lookup(String album) => HistoryLookupRequest(
        spotifyId: 'recording',
        isrc: 'USAAA2600001',
        trackName: 'Song',
        artistName: 'Artist',
        albumName: album,
      );
      final requests = [lookup('Album'), lookup('Album (Deluxe)')];
      await db.upsert(standard);
      expect((await db.findExistingTracks(requests)).map((row) => row?['id']), [
        'standard',
        null,
      ]);
      await db.upsert(deluxe);
      expect((await db.findExistingTracks(requests)).map((row) => row?['id']), [
        'standard',
        'deluxe',
      ]);
      expect((await db.findExistingTrack(requests.first))?['id'], 'standard');
    },
  );

  test(
    'a network repair rechecks the row and the destination at commit',
    () async {
      final db = HistoryDatabase.instance;
      const old = 'network://nas/Album/Song_converted.flac';
      const current = 'network://nas/Album/Song.flac';
      await db.upsert(_download('old', old, 1));
      final snapshot = (await db.getEntryWithPath('old'))!;
      Future<Set<String>> repair() => db.applyInspectedEntries(
        {'old': snapshot},
        remove: const [],
        repairs: const {'old': HistoryPathRepair(current)},
      );
      await db.upsert(_download('other', current, 2));
      expect(await repair(), isEmpty);
      expect((await db.getById('old'))?['filePath'], old);
      await db.upsert(_download('other', 'network://nas/Other.flac', 3));
      expect(await repair(), {'old'});
      expect(await db.findByFilePath(old), isNull);
      expect((await db.findByFilePath(current))?['id'], 'old');
      await db.upsert(_download('old', old, 4));
      expect(await repair(), isEmpty);
      expect((await db.getById('old'))?['filePath'], old);
    },
  );

  test(
    'ambiguous network repairs do not merge downloads in one batch',
    () async {
      final db = HistoryDatabase.instance;
      const first = 'network://nas/Album/Song.flac';
      const second = 'network://nas/Album/Song_converted_converted.flac';
      const candidate = 'network://nas/Album/Song_converted.flac';
      await db.upsert(_download('one', first, 1));
      await db.upsert(_download('two', second, 2));
      final applied = await db.applyInspectedEntries(
        {
          'one': (await db.getEntryWithPath('one'))!,
          'two': (await db.getEntryWithPath('two'))!,
        },
        remove: const [],
        repairs: const {
          'one': HistoryPathRepair(candidate),
          'two': HistoryPathRepair(candidate),
        },
      );
      expect(applied, isEmpty);
      expect((await db.findByFilePath(first))?['id'], 'one');
      expect((await db.findByFilePath(second))?['id'], 'two');
      expect(await db.findByFilePath(candidate), isNull);
    },
  );

  test('many paths at once give what each gives alone', () async {
    // Enough paths that the asked one's keys fall in two queries.
    final fillers = <String>[];
    var keys = 0;
    for (var i = 0; keys < 446; i++) {
      final path = '/music/filler/f$i';
      fillers.add(path);
      keys += buildPathMatchKeys(path).length;
    }
    expect(keys, lessThan(450));
    const asked = '/music/Album/Song.flac';

    await HistoryDatabase.instance.upsertBatch([
      _download('older', asked, 1),
      // The same song converted later, found by its name without the
      // extension.
      _download('newer', '/music/Album/Song.mp3', 9),
      _download('filler', fillers[3], 2),
    ]);

    final alone = await HistoryDatabase.instance.findByFilePath(asked);
    expect(alone?['id'], 'newer');

    final together = await HistoryDatabase.instance.findByFilePaths([
      ...fillers,
      asked,
      '/music/nowhere.flac',
    ]);
    expect(together[asked]?['id'], 'newer');
    expect(together[fillers[3]]?['id'], 'filler');
    expect(together.length, 2);
  });
}
