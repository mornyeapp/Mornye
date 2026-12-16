import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/backup_service.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/history_row_mapper.dart';
import 'package:mornye/services/history_schema.dart';
import 'package:mornye/services/library_row_mapper.dart';
import 'package:mornye/services/library_schema.dart';

import 'support/sqlite_process_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'a foreign backup reuses unique local recordings and preserves desktop history',
    () async {
      final dir = await Directory.systemTemp.createTemp('document-history');
      addTearDown(() => dir.delete(recursive: true));
      final historyPath = '${dir.path}/history.db';
      final history = await SqliteProcessDatabase.open(path: historyPath);
      await HistorySchema.create(history, HistoryDatabase.schemaVersion);
      Map<String, dynamic> entry(String id, String path) => {
        'id': id,
        'trackName': id,
        'artistName': 'Band',
        'albumName': 'Album',
        'filePath': path,
        'downloadedAt': '2026-01-02',
        'service': 'example',
      };
      await history.insert(
        'history',
        HistoryRowMapper.jsonToDbRow(entry('before', '/music/before.flac')),
      );
      await history.close();
      final db = await SqliteProcessDatabase.open();
      addTearDown(db.close);
      await LibrarySchema.create(db, LibrarySchema.version);
      await db.execute('ATTACH DATABASE ? AS history_db', [historyPath]);
      Future<String> scan(
        String id,
        String track, {
        String album = 'Album',
      }) async {
        final audio = await File('${dir.path}/$id.flac').create();
        await db.insert(
          'library',
          LibraryRowMapper.encode({
            'id': id,
            'filePath': audio.path,
            'artistName': 'Band',
            'albumName': album,
            'trackName': track,
            'scannedAt': '2026-01-02',
          }, sourceId: 'legacy'),
        );
        return audio.path;
      }

      final included = await scan('one', 'matched');
      await scan('other-edition', 'matched', album: 'Album (Deluxe)');
      await scan('copy-a', 'ambiguous');
      await scan('copy-b', 'ambiguous');
      final backup = BackupBundle(
        formatVersion: 3,
        appVersion: '5.5.0',
        createdAt: null,
        settings: null,
        collections: const {},
        playlistCovers: const {},
        extensions: const {},
        history: [
          for (final id in ['matched', 'ambiguous', 'phone-only'])
            entry(id, 'content://documents/$id'),
        ],
      );
      await BackupService.mergeDocumentHistory(db, backup);
      await BackupService.mergeDocumentHistory(db, backup);
      final rows = await db.rawQuery(
        'SELECT id,file_path FROM history_db.history ORDER BY id',
      );
      expect(rows, [
        {'id': 'before', 'file_path': '/music/before.flac'},
        {'id': 'matched', 'file_path': included},
      ]);
      expect(
        await db.rawQuery(
          "SELECT * FROM history_db.history_path_keys WHERE item_id='matched'",
        ),
        isNotEmpty,
      );
    },
  );
}
