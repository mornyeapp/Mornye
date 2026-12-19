import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/backup_service.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/history_row_mapper.dart';
import 'package:mornye/services/history_schema.dart';

import 'support/sqlite_process_database.dart';

Map<String, dynamic> _entry(String id) => {
  'id': id,
  'trackName': id,
  'artistName': 'Band',
  'albumName': 'Album',
  'filePath': '/music/$id.flac',
  'downloadedAt': '2026-01-02',
  'service': 'example',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.zarz.mornye/backend');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  /// Restores a backup holding `same` and `new` over a history holding
  /// `old` and `same`, with the import job standing in for the native one.
  Future<(List<String>, String?)> restore(HistoryRestoreMode mode) async {
    final dir = await Directory.systemTemp.createTemp('history-merge-');
    addTearDown(() => dir.delete(recursive: true));
    final live = await SqliteProcessDatabase.open(path: '${dir.path}/h.db');
    addTearDown(live.close);
    await HistorySchema.create(live, HistoryDatabase.schemaVersion);
    for (final id in ['old', 'same']) {
      await live.insert('history', HistoryRowMapper.jsonToDbRow(_entry(id)));
    }
    final ndjson = File('${dir.path}/history.ndjson');
    final backup = [
      {..._entry('same'), 'trackName': 'from backup'},
      _entry('new'),
    ];
    await ndjson.writeAsString(backup.map(jsonEncode).join('\n'));
    String? sentMode;
    messenger.setMockMethodCallHandler(channel, (call) async {
      final request =
          jsonDecode((call.arguments as Map)['request_json'] as String)
              as Map<String, dynamic>;
      expect(request['operation'], 'backup_history_import');
      sentMode = request['mode'] as String?;
      final staging = await SqliteProcessDatabase.open(
        path: request['history_path'] as String,
      );
      try {
        // The job sees today's rows only when merging, as the Rust job
        // relies on.
        final rows = await staging.rawQuery('SELECT id FROM history');
        expect(rows.length, mode == HistoryRestoreMode.merge ? 2 : 0);
        if (sentMode == 'replace') await staging.execute('DELETE FROM history');
        for (final item in backup) {
          await staging.execute(
            'INSERT OR REPLACE INTO history(id, track_name, artist_name, '
            'album_name, file_path, downloaded_at, service) '
            'VALUES (?, ?, ?, ?, ?, ?, ?)',
            [
              item['id'],
              item['trackName'],
              item['artistName'],
              item['albumName'],
              item['filePath'],
              item['downloadedAt'],
              item['service'],
            ],
          );
        }
      } finally {
        await staging.close();
      }
      return {'committed': true, 'count': backup.length};
    });
    await BackupService.restoreNativeHistory(
      live,
      BackupBundle(
        formatVersion: 3,
        appVersion: '5.5.1',
        createdAt: null,
        settings: null,
        history: const [],
        collections: const {},
        playlistCovers: const {},
        extensions: const {},
        historyNdjsonPath: ndjson.path,
        historyCount: backup.length,
      ),
      mode: mode,
    );
    final rows = await live.rawQuery(
      'SELECT id, track_name FROM history ORDER BY id',
    );
    final same = rows.firstWhere((row) => row['id'] == 'same');
    expect(same['track_name'], 'from backup');
    return ([for (final row in rows) row['id'] as String], sentMode);
  }

  test('merge keeps current downloads and replaces same ids', () async {
    final (ids, mode) = await restore(HistoryRestoreMode.merge);
    expect(mode, 'merge');
    expect(ids, ['new', 'old', 'same']);
  });

  test('replace leaves only the backup history', () async {
    final (ids, mode) = await restore(HistoryRestoreMode.replace);
    expect(mode, 'replace');
    expect(ids, ['new', 'same']);
  });
}
