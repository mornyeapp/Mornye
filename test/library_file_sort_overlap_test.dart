import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show
        Database,
        databaseFactoryFfiNoIsolate,
        inMemoryDatabasePath,
        sqfliteFfiInit;
import 'package:mornye/services/library_file_sizes.dart';

Future<Database> _downloads(int count) async {
  final db = await databaseFactoryFfiNoIsolate.openDatabase(
    inMemoryDatabasePath,
  );
  addTearDown(db.close);
  await db.execute("ATTACH DATABASE ':memory:' AS history_db");
  await db.execute(
    'CREATE TABLE history_db.history(id TEXT PRIMARY KEY, file_path TEXT)',
  );
  await db.execute(
    '''
    WITH RECURSIVE rows(i) AS (
      VALUES(1) UNION ALL SELECT i+1 FROM rows WHERE i < ?
    )
    INSERT INTO history_db.history(id,file_path)
    SELECT CAST(i AS TEXT), '/music/' || i FROM rows
  ''',
    [count],
  );
  return db;
}

void main() {
  setUpAll(sqfliteFfiInit);

  for (final datesFirst in [true, false]) {
    final first = datesFirst ? 'date' : 'size';
    test(
      'switching from $first while reading downloads checks each file once',
      () async {
        // Exercise two full batches and a partial one with ties.
        final db = await _downloads(133);
        final reads = <String>[];
        var inFlight = 0;
        var peak = 0;
        final reader = LibraryFileSizes(
          db,
          readFile: (path) async {
            reads.add(path);
            inFlight++;
            if (peak < inFlight) peak = inFlight;
            await Future<void>.delayed(Duration.zero);
            inFlight--;
            return (size: 12, modified: 45);
          },
        );
        Future<void> size() =>
            reader.refresh(includeHistory: true, includeLocal: false);
        await Future.wait([
          if (datesFirst) reader.refreshDownloadDates(),
          size(),
          if (!datesFirst) reader.refreshDownloadDates(),
          size(),
        ]);
        await reader.recheck;
        expect(reads.toSet(), hasLength(133));
        expect(reads.length, 133);
        expect(peak, lessThanOrEqualTo(4));
        final result = await db.rawQuery('''
          SELECT COUNT(*) AS total FROM history_db.track_file_sizes
          WHERE size_bytes=12 AND modified_at=45
        ''');
        expect(result.single['total'], 133);
      },
    );
  }

  test('a cached size page can open while date lookups are pending', () async {
    final db = await _downloads(1);
    final read = Completer<void>();
    final release = Completer<void>();
    var initial = true;
    final index = LibraryFileSizes(
      db,
      readFile: (path) async {
        if (initial) return (size: 12, modified: null);
        read.complete();
        await release.future;
        return (size: 12, modified: 45);
      },
    );
    Future<void> sizes() =>
        index.refresh(includeHistory: true, includeLocal: false);
    await sizes();
    initial = false;
    await db.update('history_db.track_file_sizes', {'checked_at': 0});
    final dates = index.refreshDownloadDates();
    await read.future;
    try {
      await sizes().timeout(const Duration(seconds: 2));
    } finally {
      release.complete();
      await dates;
      await index.recheck;
    }
  });

  test('a background check and a size sort share the same read', () async {
    final db = await _downloads(1);
    final read = Completer<void>();
    final release = Completer<void>();
    var initial = true;
    var checks = 0;
    final index = LibraryFileSizes(
      db,
      readFile: (path) async {
        if (initial) return (size: null, modified: 45);
        checks++;
        if (!read.isCompleted) read.complete();
        await release.future;
        return (size: 12, modified: 46);
      },
    );
    Future<void> sizes() =>
        index.refresh(includeHistory: true, includeLocal: false);
    await sizes();
    initial = false;
    await db.update('history_db.track_file_sizes', {'checked_at': 0});
    await index.refreshDownloadDates();
    await read.future;
    final foreground = sizes();
    // Give the foreground read a turn before the file becomes available.
    await Future<void>.delayed(Duration.zero);
    release.complete();
    await foreground;
    await index.recheck;
    expect(checks, 1);
  });

  test(
    'date pages cover ties, expired failures and same-path replacements',
    () async {
      final db = await _downloads(200);
      final checked = <String>[];
      var initial = true;
      final index = LibraryFileSizes(
        db,
        readFile: (path) async {
          if (initial) return (size: 12, modified: null);
          checked.add(path);
          if (path == '/music/153' &&
              checked.where((p) => p == path).length == 1) {
            await db.rawUpdate(
              "UPDATE history_db.history SET file_path = file_path WHERE id = '153'",
            );
            return (size: 999, modified: 999);
          }
          if (path == '/music/101') throw StateError('document unavailable');
          return (size: 12, modified: 45);
        },
      );
      await index.refresh(includeHistory: true, includeLocal: false);
      // Finish the once-per-session check before replacing a document
      // during a later foreground page read.
      await index.refreshDownloadDates();
      await index.recheck;
      initial = false;
      await db.execute('''
        UPDATE history_db.track_file_sizes
        SET checked_at = CAST(item_id AS INTEGER) % 3
        WHERE item_id != '13'
      ''');
      await index.refreshDownloadDates();
      expect(checked.toSet(), hasLength(199));
      expect(checked, hasLength(199));
      expect(checked, isNot(contains('/music/13')));
      final replacement = (await db.rawQuery(
        "SELECT * FROM history_db.track_file_sizes WHERE item_id = '153'",
      )).single;
      expect(replacement['modified_at'], isNull);
      expect(replacement['checked_at'], 0);
      await index.refreshDownloadDates();
      expect(checked, hasLength(200));
      expect(checked.last, '/music/153');
    },
  );
}
