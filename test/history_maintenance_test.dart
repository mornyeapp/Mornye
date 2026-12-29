import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/history_maintenance.dart';

import 'support/inspection_history.dart';

class _ReloadDatabase implements HistoryDatabase {
  _ReloadDatabase(this.rows);

  final Map<String, DownloadHistoryItem> rows;
  final snapshotRead = Completer<void>();
  final count = Completer<int>();
  bool failDeletion = false;

  @override
  Future<bool> migrateFromSharedPreferences() async => false;

  @override
  Future<int> getCount() => count.future;

  @override
  Future<List<Map<String, dynamic>>> getAll({int? limit, int? offset}) async {
    final snapshot = rows.values.map((item) => item.toJson()).toList();
    snapshotRead.complete();
    return snapshot;
  }

  @override
  Future<List<String>> getPhysicalFileIds(Iterable<String> paths) async => [
    for (final item in rows.values)
      if (paths.contains(item.filePath)) item.id,
  ];

  @override
  Future<int> deleteByIds(List<String> ids) async {
    if (failDeletion) throw StateError('database write failed');
    final previousCount = rows.length;
    rows.removeWhere((id, _) => ids.contains(id));
    return previousCount - rows.length;
  }

  @override
  Future<void> clearAll() async {
    if (failDeletion) throw StateError('database write failed');
    rows.clear();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _HistoryNotifier extends DownloadHistoryNotifier {
  _HistoryNotifier(HistoryDatabase database, this._recent)
    : super(database: database);

  final DownloadHistoryItem _recent;

  @override
  DownloadHistoryState build() =>
      DownloadHistoryState(items: [_recent], totalCount: 1);
}

ProviderContainer _history(HistoryDatabase db, DownloadHistoryItem recent) =>
    ProviderContainer.test(
      overrides: [
        downloadHistoryProvider.overrideWith(
          () => _HistoryNotifier(db, recent),
        ),
      ],
    );

class _MutationDatabase extends InspectionHistory {
  _MutationDatabase(DownloadHistoryItem item) : super([item]);

  final writeStarted = Completer<void>();
  final releaseWrite = Completer<void>();
  bool failWrite = false;

  @override
  Future<void> upsert(Map<String, dynamic> json) async {
    if (!writeStarted.isCompleted) writeStarted.complete();
    await releaseWrite.future;
    if (failWrite) throw StateError('database write failed');
    final item = DownloadHistoryItem.fromJson(json);
    rows[item.id] = item;
  }

  @override
  Future<int> deleteByIds(List<String> ids) async {
    final previousCount = rows.length;
    rows.removeWhere((id, _) => ids.contains(id));
    return previousCount - rows.length;
  }

  @override
  Future<int> getCount() async => rows.length;

  @override
  Future<Set<String>> updateExistingBatch(
    List<Map<String, dynamic>> items,
  ) async {
    final changedIds = <String>{};
    for (final json in items) {
      final id = json['id'] as String;
      if (!rows.containsKey(id)) continue;
      rows[id] = DownloadHistoryItem.fromJson(json);
      changedIds.add(id);
    }
    return changedIds;
  }
}

class _InspectionDatabase extends _MutationDatabase {
  _InspectionDatabase(super.item);

  final snapshotRead = Completer<void>();
  final releaseSnapshot = Completer<void>();

  @override
  Future<List<Map<String, dynamic>>> getEntriesWithPathsPage({
    required int limit,
    int offset = 0,
  }) async {
    final snapshot = await super.getEntriesWithPathsPage(
      limit: limit,
      offset: offset,
    );
    if (!snapshotRead.isCompleted) snapshotRead.complete();
    await releaseSnapshot.future;
    return snapshot;
  }
}

class _HistoryRows implements DatabaseExecutor {
  final statements = <Map<String, Object?>>[];
  final _keys = _PathKeys();

  @override
  Future<int> update(
    String table,
    Map<String, Object?> values, {
    String? where,
    List<Object?>? whereArgs,
    ConflictAlgorithm? conflictAlgorithm,
  }) async {
    statements.add({
      'sql':
          'UPDATE $table SET ${values.keys.map((key) => '$key = ?').join(', ')} WHERE $where',
      'args': [...values.values, ...?whereArgs],
    });
    return whereArgs!.single == 'kept' ? 1 : 0;
  }

  @override
  Batch batch() => _keys;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _PathKeys implements Batch {
  final statements = <Map<String, Object?>>[];

  @override
  void delete(String table, {String? where, List<Object?>? whereArgs}) {
    statements.add({
      'sql': 'DELETE FROM $table WHERE $where',
      'args': whereArgs,
    });
  }

  @override
  void insert(
    String table,
    Map<String, Object?> values, {
    String? nullColumnHack,
    ConflictAlgorithm? conflictAlgorithm,
  }) {
    expect(conflictAlgorithm, ConflictAlgorithm.ignore);
    statements.add({
      'sql':
          'INSERT OR IGNORE INTO $table (${values.keys.join(', ')}) VALUES (${values.keys.map((_) => '?').join(', ')})',
      'args': values.values.toList(),
    });
  }

  @override
  Future<List<Object?>> commit({
    bool? exclusive,
    bool? noResult,
    bool? continueOnError,
  }) async => [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

DownloadHistoryItem _track(String id) => DownloadHistoryItem(
  id: id,
  trackName: 'Song $id',
  artistName: 'Artist',
  albumName: 'Album',
  filePath: '/music/$id.flac',
  service: 'test',
  downloadedAt: DateTime.utc(2026),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  test('an older reload cannot restore a deleted physical file', () async {
    final item = _track('removed');
    final db = _ReloadDatabase({item.id: item});
    final container = _history(db, item);
    final notifier = container.read(downloadHistoryProvider.notifier);
    final reload = notifier.reloadFromStorage();
    await db.snapshotRead.future;
    final removal = notifier.removePhysicalFiles([item.filePath]);
    await Future<void>.delayed(Duration.zero);
    expect(db.rows.keys, [
      item.id,
    ], reason: 'deletion waits for the older reload');
    db.count.complete(1);
    await Future.wait([reload, removal]);
    final state = container.read(downloadHistoryProvider);
    expect(db.rows, isEmpty);
    expect(state.items, isEmpty);
    expect(state.lookupItems, isEmpty);
    expect(state.totalCount, 0);
  });

  test(
    'failed index deletion is reported and keeps the current state',
    () async {
      final item = _track('retained');
      final db = _ReloadDatabase({item.id: item})..failDeletion = true;
      final container = _history(db, item);
      await expectLater(
        container.read(downloadHistoryProvider.notifier).removePhysicalFiles([
          item.filePath,
        ]),
        throwsStateError,
      );
      expect(db.rows.keys, [item.id]);
      expect(container.read(downloadHistoryProvider).items, [item]);
      expect(container.read(downloadHistoryProvider).totalCount, 1);
    },
  );

  for (final deletion in ['single', 'many', 'clear']) {
    Future<void> remove(DownloadHistoryNotifier notifier, String id) =>
        switch (deletion) {
          'single' => notifier.removeFromHistory(id),
          'many' => notifier.removeManyFromHistory([id]),
          _ => notifier.clearHistory(),
        };

    test('$deletion deletion waits for an older reload', () async {
      final item = _track('removed');
      final db = _ReloadDatabase({item.id: item});
      final container = _history(db, item);
      final notifier = container.read(downloadHistoryProvider.notifier);
      final reload = notifier.reloadFromStorage();
      await db.snapshotRead.future;
      final deletion = remove(notifier, item.id);
      await Future<void>.delayed(Duration.zero);
      expect(db.rows.keys, [item.id]);
      db.count.complete(1);
      await Future.wait([reload, deletion]);
      final state = container.read(downloadHistoryProvider);
      expect(db.rows, isEmpty);
      expect(state.items, isEmpty);
      expect(state.lookupItems, isEmpty);
      expect(state.totalCount, 0);
    });

    test('failed $deletion deletion keeps the visible record', () async {
      final item = _track('retained');
      final db = _ReloadDatabase({item.id: item})..failDeletion = true;
      final container = _history(db, item);
      await remove(container.read(downloadHistoryProvider.notifier), item.id);
      final state = container.read(downloadHistoryProvider);
      expect(db.rows.keys, [item.id]);
      expect(state.items, [item]);
      expect(state.totalCount, 1);
      expect(state.loadedIndexVersion, 0);
    });
  }

  for (final audioOnly in [false, true]) {
    Future<void> update(DownloadHistoryNotifier notifier, String id) =>
        audioOnly
        ? notifier.updateAudioMetadataForItem(id: id, quality: '24-bit/96kHz')
        : notifier.updateMetadataForItem(
            id: id,
            trackName: 'Updated',
            artistName: 'Artist',
            albumName: 'Album',
          );

    test('failed metadata save keeps state (audio: $audioOnly)', () async {
      final item = _track('retained');
      final db = _MutationDatabase(item)..failWrite = true;
      db.releaseWrite.complete();
      final container = _history(db, item);
      await expectLater(
        update(container.read(downloadHistoryProvider.notifier), item.id),
        throwsStateError,
      );
      final state = container.read(downloadHistoryProvider);
      expect(db.rows.values, [item]);
      expect(state.items, [item]);
      expect(state.lookupItems, [item]);
      expect(state.loadedIndexVersion, 0);
    });

    test(
      'metadata cannot revive a deleted record (audio: $audioOnly)',
      () async {
        final item = _track('removed');
        final db = _MutationDatabase(item);
        final container = _history(db, item);
        final notifier = container.read(downloadHistoryProvider.notifier);
        final updating = update(notifier, item.id);
        await db.writeStarted.future;
        final deleting = notifier.removeFromHistory(item.id);
        await Future<void>.delayed(Duration.zero);
        expect(db.rows.keys, [item.id]);
        expect(container.read(downloadHistoryProvider).items, [item]);
        db.releaseWrite.complete();
        await Future.wait([updating, deleting]);
        final state = container.read(downloadHistoryProvider);
        expect(db.rows, isEmpty);
        expect(state.items, isEmpty);
        expect(state.lookupItems, isEmpty);
        expect(state.totalCount, 0);
      },
    );
  }

  test(
    'audio inspection returns the stored row and ignores a replaced path',
    () async {
      final item = _track('kept');
      final db = _MutationDatabase(item);
      db.releaseWrite.complete();
      final container = _history(db, item);
      final notifier = container.read(downloadHistoryProvider.notifier);
      expect(
        await notifier.updateAudioMetadataForItem(
          id: item.id,
          inspectedItem: item.copyWith(filePath: '/different.flac'),
          bitDepth: 24,
        ),
        isNull,
      );
      final previousDownload = DownloadHistoryItem.fromJson({
        ...item.toJson(),
        'downloadedAt': '2025-12-01T00:00:00Z',
      });
      expect(
        await notifier.updateAudioMetadataForItem(
          id: item.id,
          inspectedItem: previousDownload,
          bitDepth: 24,
        ),
        isNull,
      );
      expect(db.writeStarted.isCompleted, isFalse);
      final saved = await notifier.updateAudioMetadataForItem(
        id: item.id,
        inspectedItem: item,
        bitDepth: 24,
      );
      expect(saved, same(container.read(downloadHistoryProvider).items.single));
      expect(saved!.bitDepth, 24);
      expect(
        await notifier.updateAudioMetadataForItem(id: item.id, bitDepth: 24),
        same(saved),
      );
    },
  );

  test('audio inspection fills gaps without reverting a newer edit', () async {
    final original = _track(
      'edited',
    ).copyWith(replayGainMetadataScanVersion: 2);
    final db = _MutationDatabase(original);
    final container = _history(db, original);
    final notifier = container.read(downloadHistoryProvider.notifier);
    final edit = notifier.updateMetadataForItem(
      id: original.id,
      trackName: 'Edited',
      artistName: original.artistName,
      albumName: original.albumName,
      trackNumber: 7,
      lyricsMetadataScanVersion: 2,
    );
    await db.writeStarted.future;
    final scan = notifier.updateAudioMetadataForItem(
      id: original.id,
      inspectedItem: original,
      bitDepth: 24,
      trackNumber: 3,
      hasLyrics: true,
      lyricsMetadataScanVersion: 1,
      replayGainMetadataScanVersion: 1,
    );
    db.releaseWrite.complete();
    await edit;
    final result = await scan;
    expect(result, same(container.read(downloadHistoryProvider).items.single));
    for (final item in [result!, db.rows[original.id]!]) {
      expect(item.trackName, 'Edited');
      expect(item.trackNumber, 7);
      expect(item.bitDepth, 24);
      expect(item.hasLyrics, isFalse);
      expect(item.lyricsMetadataScanVersion, 2);
      expect(item.replayGainMetadataScanVersion, 2);
    }
  });

  test('inspecting old downloads keeps the recent lookup bounded', () async {
    final recent = _track('recent');
    final db = _MutationDatabase(recent)..releaseWrite.complete();
    final older = List.generate(600, (i) => _track('older-$i'));
    db.rows.addEntries(older.map((item) => MapEntry(item.id, item)));
    final container = _history(db, recent);
    final notifier = container.read(downloadHistoryProvider.notifier);
    for (final item in older) {
      await notifier.updateAudioMetadataForItem(
        id: item.id,
        inspectedItem: item,
        bitDepth: 24,
      );
    }
    final history = container.read(downloadHistoryProvider);
    expect(history.lookupItems.length, lessThan(300));
    expect(history.items, [recent]);
    expect(history.getById(recent.id), same(recent));
    expect(history.getById(older.last.id)?.bitDepth, 24);
    expect(db.rows.length, 601);
    expect(db.rows.values.where((row) => row.bitDepth == 24), hasLength(600));
  });

  test(
    'independent variants keep separate ids and replace only their own',
    () async {
      final original = _track('album');
      final variant = _track('edition').copyWith(filePath: original.filePath);
      final db = _MutationDatabase(original)..releaseWrite.complete();
      final container = _history(db, original);
      final notifier = container.read(downloadHistoryProvider.notifier);
      for (final depth in [16, 24]) {
        await notifier.addToHistory(
          variant.copyWith(bitDepth: depth),
          preserveTrackVariant: true,
        );
        final state = container.read(downloadHistoryProvider);
        expect(state.items.map((item) => item.id), ['edition', 'album']);
        expect(state.lookupItems, state.items);
        expect(state.getById('album'), same(original));
        expect(state.getByFilePath(original.filePath)?.bitDepth, depth);
        expect(state.totalCount, 2);
      }
    },
  );

  test('a tag taken out of the file leaves the stored history', () async {
    final item = _track(
      'kept',
    ).copyWith(genre: 'Rock', trackNumber: 3, label: 'Label');
    final db = _MutationDatabase(item);
    db.releaseWrite.complete();
    final container = _history(db, item);
    await container
        .read(downloadHistoryProvider.notifier)
        .updateMetadataForItem(
          id: item.id,
          trackName: item.trackName,
          artistName: item.artistName,
          albumName: item.albumName,
          genre: '',
          trackNumber: 0,
        );
    for (final stored in [
      db.rows[item.id]!,
      container.read(downloadHistoryProvider).items.single,
    ]) {
      expect(stored.genre, isNull);
      expect(stored.trackNumber, isNull);
      expect(stored.label, 'Label');
    }
  });

  test('delayed maintenance preserves newer metadata edits', () async {
    final original = _track('kept').copyWith(composer: 'Old composer');
    final db = _MutationDatabase(original);
    db.releaseWrite.complete();
    final container = _history(db, original);
    final notifier = container.read(downloadHistoryProvider.notifier);
    await notifier.updateMetadataForItem(
      id: original.id,
      trackName: 'User title',
      artistName: original.artistName,
      albumName: original.albumName,
      composer: 'User composer',
    );
    await notifier.applyMaintenanceUpdates([
      HistoryMaintenanceUpdate(
        original: original,
        updated: original.copyWith(
          quality: '24-bit/96kHz',
          composer: 'Probed composer',
          filePath: '/music/repaired.flac',
        ),
      ),
    ]);
    final stored = db.rows[original.id]!;
    final visible = container.read(downloadHistoryProvider).items.single;
    for (final item in [stored, visible]) {
      expect(item.trackName, 'User title');
      expect(item.composer, 'User composer');
      expect(item.quality, '24-bit/96kHz');
      expect(item.filePath, '/music/repaired.flac');
    }
  });

  test('an automatic scan removes a download two runs found missing', () async {
    final folder = await Directory.systemTemp.createTemp('history_scan');
    addTearDown(() => folder.delete(recursive: true));
    final kept = File('${folder.path}/kept.flac')..writeAsStringSync('song');
    DownloadHistoryItem song(String id, String path) => DownloadHistoryItem(
      id: id,
      trackName: id,
      artistName: 'Artist',
      albumName: 'Album',
      filePath: path,
      service: 'example',
      downloadedAt: DateTime(2026),
    );
    final back = File('${folder.path}/back.flac');
    final database = InspectionHistory([
      song('kept', kept.path),
      song('back', back.path),
      for (var i = 0; i < 100; i++)
        song('gone$i', '${folder.path}/gone$i.flac'),
    ]);
    SharedPreferences.setMockInitialValues({});
    Future<int> scan(ProviderContainer run) =>
        run.read(downloadHistoryProvider.notifier).removeConfirmedOrphans();
    ProviderContainer start() => _history(database, song('kept', kept.path));

    // However often one run scans, it only notes what is missing.
    final first = start();
    expect(await scan(first), 0);
    expect(await scan(first), 0);
    expect(database.rows, hasLength(102));

    back.writeAsStringSync('song');
    expect(await scan(start()), 100);
    expect(database.rows.keys, {'kept', 'back'});

    // A file that came back starts over.
    back.deleteSync();
    expect(await scan(start()), 0);
    expect(database.rows.keys, {'kept', 'back'});
  });

  test('newer tag scan results survive an older metadata probe', () {
    final original = _track('kept');
    final current = original.copyWith(
      lyricsMetadataScanVersion: 2,
      replayGainMetadataScanVersion: 2,
    );
    final merged = HistoryMaintenanceUpdate(
      original: original,
      updated: original.copyWith(
        hasLyrics: true,
        lyricsMetadataScanVersion: 1,
        hasReplayGain: true,
        replayGainMetadataScanVersion: 1,
      ),
    ).mergeInto(current)!;
    expect(merged.hasLyrics, isFalse);
    expect(merged.hasReplayGain, isFalse);
    expect(merged.lyricsMetadataScanVersion, 2);
    expect(merged.replayGainMetadataScanVersion, 2);
  });

  for (final changed in ['date', 'path', 'directory', 'filename']) {
    test('old orphan inspection keeps a replacement ($changed)', () async {
      // The folder must be readable. An unavailable drive proves no absence.
      final root = await Directory.systemTemp.createTemp('history-snapshot-');
      addTearDown(() => root.delete(recursive: true));
      final original = _track(
        'replaced',
      ).copyWith(filePath: '${root.path}/old.flac');
      final db = _InspectionDatabase(original);
      db.releaseWrite.complete();
      final container = _history(db, original);
      final notifier = container.read(downloadHistoryProvider.notifier);
      final cleanup = notifier.cleanupOrphanedDownloads();
      final preview = notifier.findOrphanedDownloads();
      await db.snapshotRead.future;
      final replacement = DownloadHistoryItem.fromJson({
        ...original.toJson(),
        if (changed == 'path') 'filePath': '${root.path}/new.flac',
        if (changed == 'directory') 'safRelativeDir': 'New album',
        if (changed == 'filename') 'safFileName': 'Replaced.flac',
        if (changed == 'date')
          'downloadedAt': original.downloadedAt
              .add(const Duration(days: 1))
              .toUtc()
              .toIso8601String(),
      });
      await notifier.addToHistory(replacement);
      db.releaseSnapshot.complete();
      expect(await cleanup, 0);
      expect(await preview, isEmpty);
      expect(db.rows[original.id]!.filePath, replacement.filePath);
      expect(
        container.read(downloadHistoryProvider).items.single.filePath,
        replacement.filePath,
      );
      expect(container.read(downloadHistoryProvider).totalCount, 1);
    });
  }

  test(
    'late maintenance cannot recreate deleted rows or their path keys',
    () async {
      final db = _HistoryRows();
      final updated = await updateExistingHistoryRows(db, [
        {
          'id': 'removed',
          'file_path': '/music/removed.flac',
          'quality': '24-bit',
        },
        {'id': 'kept', 'file_path': '/music/kept.opus', 'quality': 'Opus'},
      ]);
      expect(updated, {'kept'});
      final result = await Process.run('python3', [
        '-c',
        r'''
import json, sqlite3, sys
db = sqlite3.connect(':memory:')
db.executescript("""
CREATE TABLE history(id TEXT PRIMARY KEY, file_path TEXT, quality TEXT);
CREATE TABLE history_path_keys(item_id TEXT, path_key TEXT, UNIQUE(item_id,path_key));
INSERT INTO history VALUES ('removed','/music/removed.flac','16-bit'),('kept','/music/kept.flac','16-bit');
INSERT INTO history_path_keys SELECT id,file_path FROM history;
DELETE FROM history WHERE id='removed';
DELETE FROM history_path_keys WHERE item_id='removed';
""")
with db:
    for statement in json.loads(sys.argv[1]):
        db.execute(statement['sql'], statement['args'])
print(json.dumps({
  'rows': list(db.execute('SELECT id,file_path,quality FROM history')),
  'keys': list(db.execute('SELECT item_id,path_key FROM history_path_keys'))
}))
''',
        jsonEncode([...db.statements, ...db._keys.statements]),
      ]);
      expect(result.exitCode, 0, reason: result.stderr.toString());
      final data = jsonDecode(result.stdout as String) as Map<String, dynamic>;
      expect(data['rows'], [
        ['kept', '/music/kept.opus', 'Opus'],
      ]);
      expect(
        (data['keys'] as List).every((row) => (row as List).first == 'kept'),
        isTrue,
      );
      expect(data['keys'], isNotEmpty);
    },
  );

  test(
    '20 removed downloads stay removed when an old metadata probe finishes',
    () {
      final oldSnapshot = [for (var i = 0; i < 20; i++) _track('$i')];
      final fresh = _track('new-download');
      final current = DownloadHistoryState(
        items: [fresh],
        totalCount: 1,
        loadedIndexVersion: 7,
      );
      final result = mergeHistoryMaintenanceUpdates(current, [
        oldSnapshot.last.copyWith(quality: '24-bit'),
      ], {});
      expect(identical(result, current), isTrue);
      expect(result.items.map((item) => item.id), ['new-download']);
      expect(result.lookupItems.map((item) => item.id), ['new-download']);
      expect(result.totalCount, 1);
    },
  );

  test(
    'live ordering, new downloads and lookup-only items survive maintenance',
    () {
      final kept = _track('kept');
      final fresh = _track('fresh');
      final lookupOnly = _track('lookup');
      final current = DownloadHistoryState(
        items: [fresh, kept],
        lookupItems: [lookupOnly, fresh, kept],
        totalCount: 42,
        loadedIndexVersion: 3,
      );
      final result = mergeHistoryMaintenanceUpdates(
        current,
        [
          kept.copyWith(quality: '24-bit'),
          lookupOnly.copyWith(quality: 'Opus'),
          _track('deleted'),
        ],
        {'kept', 'lookup'},
      );
      expect(result.items.map((item) => item.id), ['fresh', 'kept']);
      expect(result.items.last.quality, '24-bit');
      expect(result.lookupItems.map((item) => item.id), [
        'lookup',
        'fresh',
        'kept',
      ]);
      expect(result.lookupItems.first.quality, 'Opus');
      expect(result.totalCount, 42);
      expect(result.loadedIndexVersion, 4);
    },
  );
}
