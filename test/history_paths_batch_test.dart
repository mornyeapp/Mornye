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
