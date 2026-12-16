import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/services/album_completeness.dart';
import 'package:mornye/services/library_queue_store.dart';
import 'package:mornye/services/sqlite_helpers.dart' as sqlite;

// Whitespace outside literals is insignificant, and no literal in the queue
// SQL contains a whitespace run.
String _normalized(String sql) => sql.replaceAll(RegExp(r'\s+'), ' ').trim();

/// Records every query and returns no rows, so the generated SQL can be pinned
/// without a database.
class _RecordingDatabase implements Database {
  final queries = <String>[];

  @override
  Future<List<Map<String, Object?>>> rawQuery(
    String sql, [
    List<Object?>? arguments,
  ]) async {
    queries.add('${_normalized(sql)}\n${jsonEncode(arguments)}');
    return const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ReadOnlyError extends DatabaseException {
  _ReadOnlyError() : super('readonly database');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ReadOnlyDatabase extends _RecordingDatabase {
  final cursor = _PlaybackCursor();
  int? bufferSize;

  @override
  Future<void> execute(String sql, [List<Object?>? arguments]) async {
    throw _ReadOnlyError();
  }

  @override
  Future<QueryCursor> rawQueryCursor(
    String sql,
    List<Object?>? arguments, {
    int? bufferSize,
  }) async {
    this.bufferSize = bufferSize;
    queries.add(_normalized(sql));
    return cursor;
  }
}

class _PlaybackCursor implements QueryCursor {
  int position = -1;
  int closes = 0;

  @override
  Map<String, Object?> get current => {
    'file_path': position == 1 ? '  ' : '/song-$position.flac',
    'id': position,
  };

  @override
  Future<bool> moveNext() async => ++position < 1500;

  @override
  Future<void> close() async {
    closes++;
  }
}

const _sortModes = [
  'latest',
  'oldest',
  'a-z',
  'z-a',
  'artist-asc',
  'artist-desc',
  'album-asc',
  'album-desc',
  'release-oldest',
  'release-newest',
  'genre-asc',
  'genre-desc',
  'size-asc',
  'size-desc',
  'unknown-sort',
];

const _cursor4 = QueueLibraryDbCursor(['c0', 'c1', 2, 'c3']);
const _cursor5 = QueueLibraryDbCursor(['c0', 1, 'c2', 'c3', 'c4']);

final _filters =
    <String, QueueLibraryDbQuery Function(String, QueueLibraryDbCursor?)>{
      'default': (sort, cursor) =>
          QueueLibraryDbQuery(sortMode: sort, cursor: cursor),
      'source-downloaded': (sort, cursor) => QueueLibraryDbQuery(
        sortMode: sort,
        cursor: cursor,
        source: 'downloaded',
      ),
      'source-local': (sort, cursor) =>
          QueueLibraryDbQuery(sortMode: sort, cursor: cursor, source: 'local'),
      'source-other': (sort, cursor) =>
          QueueLibraryDbQuery(sortMode: sort, cursor: cursor, source: 'other'),
      'no-local': (sort, cursor) => QueueLibraryDbQuery(
        sortMode: sort,
        cursor: cursor,
        includeLocal: false,
      ),
      'no-local-source-local': (sort, cursor) => QueueLibraryDbQuery(
        sortMode: sort,
        cursor: cursor,
        includeLocal: false,
        source: 'local',
      ),
      'singles': (sort, cursor) => QueueLibraryDbQuery(
        sortMode: sort,
        cursor: cursor,
        filterMode: 'singles',
      ),
      'singles-downloaded': (sort, cursor) => QueueLibraryDbQuery(
        sortMode: sort,
        cursor: cursor,
        filterMode: 'singles',
        source: 'downloaded',
      ),
      'search': (sort, cursor) => QueueLibraryDbQuery(
        sortMode: sort,
        cursor: cursor,
        searchQuery: ' Hello_50% \\ World ',
      ),
      'album-artist': (sort, cursor) => QueueLibraryDbQuery(
        sortMode: sort,
        cursor: cursor,
        albumArtist: 'Some Artist',
      ),
      'quality-hires': (sort, cursor) => QueueLibraryDbQuery(
        sortMode: sort,
        cursor: cursor,
        quality: ' HiRes ',
      ),
      'quality-cd': (sort, cursor) =>
          QueueLibraryDbQuery(sortMode: sort, cursor: cursor, quality: 'cd'),
      'quality-lossy': (sort, cursor) =>
          QueueLibraryDbQuery(sortMode: sort, cursor: cursor, quality: 'lossy'),
      'format-m4a': (sort, cursor) =>
          QueueLibraryDbQuery(sortMode: sort, cursor: cursor, format: 'M4A'),
      'format-unknown': (sort, cursor) =>
          QueueLibraryDbQuery(sortMode: sort, cursor: cursor, format: 'x_y%'),
      for (final metadata in [
        'complete',
        'missing-any',
        'missing-year',
        'missing-genre',
        'missing-album-artist',
        'missing-track-number',
        'missing-disc-number',
        'missing-artist',
        'incorrect-isrc-format',
        'missing-isrc',
        'missing-label',
        'missing-lyrics',
        'has-replaygain',
        'missing-replaygain',
        'incomplete-album',
        'unknown-album-completeness',
        'unknown-metadata',
      ])
        'metadata-$metadata': (sort, cursor) => QueueLibraryDbQuery(
          sortMode: sort,
          cursor: cursor,
          metadata: metadata,
        ),
      'single-track-albums': (sort, cursor) => QueueLibraryDbQuery(
        sortMode: sort,
        cursor: cursor,
        includeSingleTrackAlbums: true,
      ),
      'single-track-albums-incomplete': (sort, cursor) => QueueLibraryDbQuery(
        sortMode: sort,
        cursor: cursor,
        includeSingleTrackAlbums: true,
        metadata: 'incomplete-album',
      ),
      'combined': (sort, cursor) => QueueLibraryDbQuery(
        sortMode: sort,
        cursor: cursor,
        source: 'downloaded',
        filterMode: 'singles',
        searchQuery: 'hello',
        albumArtist: 'Some Artist',
        quality: 'hires',
        format: 'flac',
        metadata: 'missing-genre',
        limit: 7,
        offset: 21,
      ),
      'combined-local': (sort, cursor) => QueueLibraryDbQuery(
        sortMode: sort,
        cursor: cursor,
        source: 'local',
        filterMode: 'singles',
        searchQuery: 'hello',
        albumArtist: 'Some Artist',
        quality: 'cd',
        format: 'ogg',
        metadata: 'unknown-album-completeness',
        limit: 7,
        offset: 21,
      ),
    };

/// SHA-256 of the normalized SQL and bound arguments of every query each case
/// issues. Captured from 3dcbae367 before changing full queue reads. A
/// mismatch means the Library order, filter or paging SQL changed.
const _expectedDigests = <String, String>{
  'sort:latest':
      '65d7a026228d227f1c6b29ad21722f2769a7508b126a03897ed0fc2841ab906b',
  'sort:oldest':
      '53f9502e5dedfb6307fb14974f6d94384c63681aa24f7d3b1c887c7f00e0bd51',
  'sort:a-z':
      '047597e40bc0fd0e186b9a9c762c8174e092219f30b1e77d06b586e89a9b0c70',
  'sort:z-a':
      '1b4edf88555f3e9198a7dd4c35300ea2e57bba3998e726849a446f36791693aa',
  'sort:artist-asc':
      '5881a3363cb1c210eff69eefb5f61eb090ce95a43a4b5078e7ecfa67a316ed85',
  'sort:artist-desc':
      'bc4585f56bd31f72ac0cac4c7176a0891941f5f1e233352356fd021139e805ce',
  'sort:album-asc':
      '21089248153033d54ef79d92df405b52e271f8067ac075ae6853d0a027b0a580',
  'sort:album-desc':
      '06ab30e4fa9f855f9889b6df506831ddc3a69940553c0a1609c54e2d9903be5f',
  'sort:release-oldest':
      '3267c1a8e43ec3de04bc298dc49b763aae65e920274df710aa36d07a01f13f02',
  'sort:release-newest':
      '3263ff3aa5778b03dfe31c2721a9268997b6c471b9f92078ad9a6b4bfeb06b15',
  'sort:genre-asc':
      '7d383b5dc13cc5291ccc4234de7bc0b6d7f995f83d4b5c4176b60948b1035477',
  'sort:genre-desc':
      'c0064f2d100bf50dbeb79418a7ffccf4782aeb1ff426fe19e1e84cbd5dfb74aa',
  'sort:size-asc':
      '5de67efc6d123f1f3600fd43f26dd2814c408c69e0bd212584aaa8f4051fd518',
  'sort:size-desc':
      '217ccd6b8aa8c9493caf30f35758622d257412ce22d7b0d8c065c126046c7071',
  'sort:unknown-sort':
      '65d7a026228d227f1c6b29ad21722f2769a7508b126a03897ed0fc2841ab906b',
  'filter:default':
      'c7ebb5a1aa235511ed5110e4f60d97439eb89ec266a007d922cf7181ee1470bb',
  'filter:source-downloaded':
      '678dcf43b4594b29369ef9bf2c0d869634ff1ab4646c040ea3bf16ddfa769aa3',
  'filter:source-local':
      '134c6e8ce7a42cd5e09feb4030e884a3575d12a153aac8d78fcb88f63ff266d6',
  'filter:source-other':
      '323454ac1d6f8cdeba66d6767399643221a1509e8ec4e3e006b55e65b4e44fde',
  'filter:no-local':
      '678dcf43b4594b29369ef9bf2c0d869634ff1ab4646c040ea3bf16ddfa769aa3',
  'filter:no-local-source-local':
      'bc2302a433701952fbf54fd6b51d5465fc6f381caa9e0c6a142b9ac670547e3a',
  'filter:singles':
      'c00c43a2dd5bc1b75de86d4d8b221f999e792ad3e82b62e76a4be4562071036f',
  'filter:singles-downloaded':
      'd9fd0d2e75a0cc80e3b7f7c5b087bc44da6d3d27a238f68d842392778430c61a',
  'filter:search':
      '47893e6f90b92a3732bb88bfd35ea3e9dd9c117858c4e215ebca80e3da2d82d8',
  'filter:album-artist':
      '061cb8621902636199186ad7cbf17787b24ff3dff8ceeb8c8578289ae03f28ed',
  'filter:quality-hires':
      '642e06bbf2e618a6cc584f54c448016989d2c025c8dbd34787640b16243df0de',
  'filter:quality-cd':
      'd0f70e675bd1ee58e37295c162e856f83f656128e72eec5984ffcd5283ebc7c8',
  'filter:quality-lossy':
      'c1c6a45f900088e9c7ed9344e73430f5907c3065e0bd03be72d26ea37fc1d568',
  'filter:format-m4a':
      '01612856dcc134f3639f0d69a5ab6b2a4d1f3ad4c4f83b9001e7a3329d55662f',
  'filter:format-unknown':
      'ec28e4bc3c079707365ff4efa15397488b19a5c8e2c8024cf79c796c6741ddc8',
  'filter:metadata-complete':
      'b10b7fb1dd563c5029aa41b5cf6556c5d2baad25c05f9ea2005f14fc1ed276d5',
  'filter:metadata-missing-any':
      '53fe707be4e9b382df40d8e487b857d8515e41f51d1e68c56d1990e12efcf4a7',
  'filter:metadata-missing-year':
      '6eb36ed4690bfe1793c476e4eed5c8da347d676cb294ec348c5d83b0d9817283',
  'filter:metadata-missing-genre':
      '71cc12ed6d3854418b2605de617abb1809e19e25bd0b1017ac227fa0520b4f18',
  'filter:metadata-missing-album-artist':
      '37304e866638bc2bed7fa27cd06a7236b7cb3a4d545d0dea3ac5fa5a90bccce3',
  'filter:metadata-missing-track-number':
      'cb4246f88b68f787b33df4d92256bd90e9edf8ba4bddfa1824b8ff663b946d6f',
  'filter:metadata-missing-disc-number':
      '544d207a264a4490613e26140ad61706e8be3d5d0cfc498c1ae6b7b543f035e4',
  'filter:metadata-missing-artist':
      '84fa6beaec8e4945096d2743b5ff910e8cd61b72ba2e5ccbdfec6d2d7fdf506c',
  'filter:metadata-incorrect-isrc-format':
      'ee8e9bf322b013616b190392b136a5295cc0b73a51c87adc23c7d578d8ba826d',
  'filter:metadata-missing-isrc':
      'd750b2616543a0f80fce7d3206e1a4351efba58ad94182e84817e39cbdb0d677',
  'filter:metadata-missing-label':
      '9877eab342acec975893ddf35459c00f58b354771a0c5355d6ee99781bbd4cf4',
  'filter:metadata-missing-lyrics':
      '6082822d972bc4dab07bdc68149c9a5ac1ce9fc10711c1abcd1932e8eb0e64ac',
  'filter:metadata-has-replaygain':
      '3ebb957576ee4749c325203e6da44c64275c412b21f259d80186783dc7e435af',
  'filter:metadata-missing-replaygain':
      'fd820a0991f37c82d7ddf491471f88fd323427569a82911d814e4bbe4db38874',
  'filter:metadata-incomplete-album':
      '7206aa8a9be0baa49a3ae48aded10b82d9fe5ffe559e63d0009e94b05f12e3e5',
  'filter:metadata-unknown-album-completeness':
      '2e975b4ffe107f5d755725d165b4143892423ecd5aacd095ce452dca7e1969c8',
  'filter:metadata-unknown-metadata':
      '7b199620bb2790078341c760ca7ea4153425ac3a50697b432cc31e28cd64551a',
  'filter:single-track-albums':
      '7e3e7e8da167707c8ee29bcf94826525412956883ef44103a2fb29664b3dd57e',
  'filter:single-track-albums-incomplete':
      '7206aa8a9be0baa49a3ae48aded10b82d9fe5ffe559e63d0009e94b05f12e3e5',
  'filter:combined':
      'f3f748a50f0d724bae630148450e930671c6fce3d4ef004705124c057560bdd0',
  'filter:combined-local':
      '96e37308687e50573cb6e86ea43b3d42ceaf94af861ea6d75e1987c0c328ffd5',
};

/// Each shadow check of the snapshot SQL, with the row check it replaces.
final _rowChecks = {
  for (final includeLocal in [true, false])
    _normalized(
      albumInventorySql(includeLocal: includeLocal, shadowSnapshot: true),
    ): _normalized(
      albumInventorySql(includeLocal: includeLocal),
    ),
  for (final alias in ['l', 'candidate'])
    _normalized(sqlite.libraryNotShadowedSql(alias, snapshot: true)):
        _normalized(sqlite.libraryNotShadowedSql(alias)),
};
final _snapshotSql = <String>[];

/// Also issues the shadow-snapshot SQL, which must equal the pinned SQL once
/// each shadow check is put back to its row check.
Future<String> _digest(
  Future<void> Function(LibraryQueueStore store) issue,
) async {
  final queries = <String>[];
  for (final fts in [false, true]) {
    final db = _RecordingDatabase();
    await issue(LibraryQueueStore(db, historyFts: fts, localFts: fts));
    queries.addAll(db.queries);
    final snapshot = _RecordingDatabase();
    await issue(
      LibraryQueueStore(
        snapshot,
        historyFts: fts,
        localFts: fts,
        shadowSnapshot: true,
      ),
    );
    _snapshotSql.addAll(snapshot.queries);
    expect([
      for (final sql in snapshot.queries)
        _rowChecks.entries.fold(
          sql,
          (sql, check) => sql.replaceAll(check.key, check.value),
        ),
    ], db.queries);
  }
  return sha256.convert(utf8.encode(queries.join('\n---\n'))).toString();
}

void main() {
  group('read-only playback cursor fallback', () {
    late _ReadOnlyDatabase db;
    late LibraryQueueStore store;
    const request = QueueLibraryDbQuery(sortMode: 'artist-asc');

    setUp(() {
      db = _ReadOnlyDatabase();
      store = LibraryQueueStore(db, historyFts: false, localFts: false);
    });

    test('sorts once, reads bounded batches and skips blank paths', () async {
      final ids = await store.playbackTracks(
        request,
        (row) => row['id'] as int,
      );
      expect(ids, [
        for (var i = 0; i < 1500; i++)
          if (i != 1) i,
      ]);
      expect(db.bufferSize, inInclusiveRange(1, 1499));
      expect(db.queries.single.split('ORDER BY'), hasLength(2));
      expect(db.queries.single, isNot(contains(' LIMIT ')));
      expect(db.cursor.closes, 1);
    });

    test(
      'a cancelled read releases the cursor and drops partial results',
      () async {
        var cancelled = true;
        Future<List<int>> read() => store.playbackTracks(request, (row) {
          final id = row['id'] as int;
          if (id == 520) cancelled = true;
          return id;
        }, isCancelled: () => cancelled);
        expect(await read(), isEmpty);
        expect(db.queries, isEmpty);
        cancelled = false;
        expect(await read(), isEmpty);
        expect(db.cursor.position, lessThan(522));
        expect(db.cursor.closes, 1);
      },
    );

    test('a failed decode also releases the cursor', () async {
      await expectLater(
        store.playbackTracks<int>(request, (_) => throw StateError('bad row')),
        throwsStateError,
      );
      expect(db.cursor.closes, 1);
    });
  });

  test(
    'queue SQL is pinned for every sort mode, filter and page shape',
    () async {
      final actual = <String, String>{};
      for (final sort in _sortModes) {
        actual['sort:$sort'] = await _digest((store) async {
          for (final cursor in [null, _cursor4, _cursor5]) {
            final request = QueueLibraryDbQuery(sortMode: sort, cursor: cursor);
            await store.trackPage(request);
            await store.albumPage(request);
          }
          final paged = QueueLibraryDbQuery(
            sortMode: sort,
            limit: 20,
            offset: 40,
          );
          await store.trackPage(paged);
          await store.albumPage(paged);
        });
      }
      for (final MapEntry(key: name, value: build) in _filters.entries) {
        actual['filter:$name'] = await _digest((store) async {
          for (final (sort, cursor) in [
            ('latest', null),
            ('latest', _cursor4),
            ('size-desc', null),
            ('size-desc', _cursor5),
            ('album-asc', _cursor4),
          ]) {
            final request = build(sort, cursor);
            await store.trackPage(request);
            await store.albumPage(request);
            await store.counts(request);
            await store.artistPage(request);
          }
        });
      }
      final mismatches = [
        for (final MapEntry(:key, :value) in actual.entries)
          if (_expectedDigests[key] != value) "    '$key': '$value',",
      ];
      expect(
        mismatches,
        isEmpty,
        reason: 'Changed SQL digests:\n${mismatches.join('\n')}',
      );
      expect(_expectedDigests.keys, unorderedEquals(actual.keys));
      // No snapshot query probes a row's path keys against History.
      expect(
        _snapshotSql.where((sql) => sql.contains('history_path_keys')),
        isEmpty,
      );
      expect(
        _snapshotSql.where((sql) => sql.contains('library_shadowed')),
        isNotEmpty,
      );
    },
  );
}
