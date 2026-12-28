import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/autoplay_history.dart';
import 'package:mornye/services/autoplay_personalization.dart';
import 'package:mornye/services/autoplay_ranker.dart';
import 'package:mornye/services/autoplay_taste.dart';
import 'package:mornye/services/learning_backup.dart';
import 'package:mornye/services/link/sync/link_history_sync_schema.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/services/sqlite_helpers.dart';
import 'package:mornye/services/suggestion_outcomes.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<Directory> _directory() async {
  final directory = await Directory.systemTemp.createTemp('learning-backup-');
  addTearDown(() => directory.delete(recursive: true));
  return directory;
}

Future<Database> _database(
  Future<Database> Function(DatabaseFactory, String) open,
) async {
  sqfliteFfiInit();
  final db = await open(
    databaseFactoryFfi,
    '${(await _directory()).path}/store.db',
  );
  addTearDown(db.close);
  return db;
}

Map<String, Object?> _listening(String key, {int plays = 1}) => {
  'day': '2026-11-01',
  'track_key': key,
  'title': 'Title $key',
  'artist': 'Artist',
  'album': 'Album',
  'artwork': null,
  'milliseconds': plays * 1000,
  'plays': plays,
};

void main() {
  test('the learning file keeps the model, rotation and every row', () async {
    final path = '${(await _directory()).path}/learning.ndjson';
    const snapshot = LearningSnapshot(
      model: '{"version":2}',
      rotation: {'a': 'b'},
      tables: {
        'taste.plays': [
          {'id': 1, 'song': 'artist|title', 'reward': 0.5},
        ],
        'statistics.listening': [
          {'day': '2026-12-05', 'plays': 2},
        ],
      },
    );
    expect(await writeLearningFile(path, snapshot), 5);
    final read = await readLearningFile(path);
    expect(read.model, snapshot.model);
    expect(read.rotation, snapshot.rotation);
    expect(read.of('taste'), {'plays': snapshot.tables['taste.plays']});
    expect(read.of('statistics'), {
      'listening': snapshot.tables['statistics.listening'],
    });
  });

  test('a file of another kind or a later version is refused', () async {
    final directory = await _directory();
    File write(String name, String text) =>
        File('${directory.path}/$name')..writeAsStringSync(text);

    await expectLater(
      readLearningFile(write('other', '{"id":"track"}\n').path),
      throwsFormatException,
    );
    await expectLater(
      readLearningFile(write('later', '{"version":2}\n').path),
      throwsFormatException,
    );
    await expectLater(
      readLearningFile(write('empty', '\n').path),
      throwsFormatException,
    );
    final extra = write(
      'extra',
      '{"version":1}\n{"future":true}\n[1]\n'
          '{"part":"taste.plays","row":{"id":1}}\n',
    );
    expect((await readLearningFile(extra.path)).of('taste'), {
      'plays': [
        {'id': 1},
      ],
    });
  });

  test('restored rows keep only the table columns and plain values', () async {
    final db = await _database(AutoplayRanker.openWithFactory);
    await db.insert('outcomes', {
      'at': 1,
      'reward': 1,
      'weight': 1,
      'parts': '{}',
    });
    await replaceRowsFromBackup(db, 'outcomes', [
      {
        'id': 7,
        'at': 2,
        'reward': 0.5,
        'weight': 1,
        'parts': '{"x":1}',
        'unknown': 'dropped',
      },
      {'unknown': 'skipped'},
    ]);
    expect(await db.query('outcomes'), [
      {'id': 7, 'at': 2, 'reward': 0.5, 'weight': 1.0, 'parts': '{"x":1}'},
    ]);
  });

  test('the ranker takes the restored outcomes as its own', () async {
    final source = await _database(AutoplayRanker.openWithFactory);
    for (var i = 1; i <= 3; i++) {
      await source.insert('outcomes', {
        'at': i,
        'reward': i.isOdd ? 1.0 : 0.0,
        'weight': 1.0,
        'parts': '{"x":$i}',
      });
    }
    final backedUp = await AutoplayRanker(
      open: () async => source,
    ).backupOutcomes();

    final target = await _database(AutoplayRanker.openWithFactory);
    await target.insert('outcomes', {
      'at': 9,
      'reward': 1.0,
      'weight': 1.0,
      'parts': '{}',
    });
    final ranker = AutoplayRanker(
      open: () async => target,
      train: (outcomes) async => trainAutoplayRanker(outcomes),
    );
    addTearDown(ranker.dispose);
    await ranker.restoreOutcomes(backedUp);
    expect(await ranker.backupOutcomes(), backedUp);
  });

  test('the taste log is restored and its model learned again', () async {
    final db = await _database(AutoplayTaste.openWithFactory);
    await db.insert('model', {
      'id': 1,
      'version': 1,
      'through': 9,
      'positives': 3,
    });
    await db.insert('vectors', {'token': 'old', 'vector': Uint8List(4)});
    final taste = AutoplayTaste(
      open: () async => db,
      train: (plays) async => trainAutoplayTaste(plays),
    );
    addTearDown(taste.dispose);
    final plays = [
      {
        'id': 3,
        'at': 5,
        'kind': 'listened',
        'reward': 1.0,
        'song': 'artist|title',
        'artist': 'artist',
      },
    ];
    await taste.restorePlays(plays);
    expect(await db.query('model'), isEmpty);
    expect(await db.query('vectors'), isEmpty);
    expect(await taste.backupPlays(), plays);
  });

  test('suggestion outcomes replace both logs', () async {
    final db = await _database(SuggestionOutcomes.openWithFactory);
    await db.insert('mix_outcomes', {'at': 1, 'kind': 'mood', 'played': 1});
    final outcomes = SuggestionOutcomes(open: () async => db);
    addTearDown(outcomes.dispose);
    final impression = {
      'id': 2,
      'day': '2026-12-05',
      'song': 9,
      'at': 3,
      'rank': 0,
      'source_rank': 1,
      'fit': null,
      'actions': 0,
    };
    await outcomes.restoreTables({
      'impressions': [impression],
    });
    expect(await outcomes.backupTables(), {
      'mix_outcomes': isEmpty,
      'impressions': [impression],
    });
  });

  test(
    'restored listening totals are not sent to Link as new playback',
    () async {
      final db = await _database(ListeningStatisticsStore.openWithFactory);
      final device = (await db.query(
        listeningSyncStateTable,
      )).single['device_id'];
      await db.insert('listening', _listening('before'));
      await db.insert('listening_thumbnails', {
        'track_key': 'before',
        'name': 'old.png',
      });

      await restoreListeningBackup(db, {
        'listening': [_listening('restored', plays: 3)],
        listeningSyncTable: [
          {
            ..._listening('restored', plays: 3),
            'origin': 'other-phone',
            'local_key': 'restored',
            'seq': 40,
          },
        ],
      });

      expect((await readListeningBackup(db))['listening'], [
        _listening('restored', plays: 3),
      ]);
      expect(await db.query('listening_thumbnails'), isEmpty);
      final synced = await db.query(listeningSyncTable);
      expect(synced.map((row) => row['origin']), ['other-phone']);
      final state = (await db.query(listeningSyncStateTable)).single;
      expect(state['device_id'], device);
      expect(state['applying'], 0);
      expect(state['seq'], 40);

      // Playback after the restore is this device's own growth again.
      await db.update(
        'listening',
        {'plays': 4, 'milliseconds': 4000},
        where: 'track_key = ?',
        whereArgs: ['restored'],
      );
      final growth = await db.query(
        listeningSyncTable,
        where: 'origin = ?',
        whereArgs: [device],
      );
      expect(growth.single['plays'], 1);
      expect(growth.single['seq'], 41);
    },
  );

  test('the autoplay model is replaced, or emptied without one', () async {
    String? saved;
    final service = AutoplayPersonalization(
      load: () async => null,
      save: (value) async => saved = value,
    );
    addTearDown(service.dispose);
    final model = AutoplayPreferenceModel()
      ..learn(
        const AutoplayLearningTrack(source: 's', title: 'T', artist: 'A'),
        at: DateTime(2026, 12, 5),
        reward: 1,
      );
    await service.restoreModel(model.encode());
    expect(saved, model.encode());
    expect(await service.backupModel(), model.encode());

    await service.restoreModel(null);
    expect(await service.backupModel(), isNull);
  });

  test('the rotation keeps only well formed fingerprints', () async {
    String? written;
    final history = AutoplayHistory(
      read: () async => null,
      write: (value) async => written = value,
    );
    final a = 'a' * 64, b = 'b' * 64;
    await history.restoreEntries({a: b, 'short': b, b: 'short', 'c' * 64: 1});
    expect(await history.backupEntries(), {a: b});
    expect(jsonDecode(written!), {a: b});
  });
}
