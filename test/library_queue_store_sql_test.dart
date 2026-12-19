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
      '4c2bcbbfaf143ac43c3648c932d584a4d944e4da983bb38afd4bb3999926c235',
  'filter:source-downloaded':
      'c9b0cfc146456219aeadb21ed9d5ba6b0cec73374085935e934bf1c6110249f2',
  'filter:source-local':
      'de5da2a36cacc6e1f0fa0c69222c467de460e8462c486e2227775d757d22351b',
  'filter:source-other':
      'cb16bcbbb0bae5b0d94d206678b135ee60d6516be3c978b1d70dc3854ad526c8',
  'filter:no-local':
      'c9b0cfc146456219aeadb21ed9d5ba6b0cec73374085935e934bf1c6110249f2',
  'filter:no-local-source-local':
      'bc2302a433701952fbf54fd6b51d5465fc6f381caa9e0c6a142b9ac670547e3a',
  'filter:singles':
      'ff394a87681474b603e0fc3f09e14c1855ae5a31684bcfa87670a5cbb8671859',
  'filter:singles-downloaded':
      '586917bf596e9261aaa2ae75a8c118069e7d49bf71cc8366ba626f5f40fc8186',
  'filter:search':
      '5c6fece3349026481f62e4b120909c3eeebecc93c8f9c3463a2872d14ba7e9c1',
  'filter:album-artist':
      '066cc846f48a79e15c3638b2a175fc49fbe4efd544e52d11c5cf40c8a25844cd',
  'filter:quality-hires':
      '48cd9f63710130df035e836956bbd161d3d43cef366f9848c81c53200f64e764',
  'filter:quality-cd':
      '6083df6651ab8bfbe7f4c8a499616f2399dc36522996d1394f6b92dbb493f4ec',
  'filter:quality-lossy':
      '2327d54e0c7218226d45bb73308543b8986e7bcf9e52496737a34b1e019119ea',
  'filter:format-m4a':
      'd67ef5c94cbd0788f4cf5556d0cc199ff655c08c3c2d9d0f9a6dcc072557d448',
  'filter:format-unknown':
      'a9577dd21d2e171f6461b7ebee992aae2b2e6a9481cacd08d4c560995930de16',
  'filter:metadata-complete':
      '75f4ee66ac7d1e16ad5ff91f6129ee483d62921344a7e3d97556218e99a22de0',
  'filter:metadata-missing-any':
      '16d03f09e1682a78bf42b5f8d6a3caee22eb0a26492dfc87e7ea160e81936fac',
  'filter:metadata-missing-year':
      '5225cf62ddf541c0f54cd2e9d6702c2af08d24092d7877fe37efa988d608d362',
  'filter:metadata-missing-genre':
      '7eae107e20fad9d9a8dd6107f74b8ed53265be58ac5160125b65186848459626',
  'filter:metadata-missing-album-artist':
      '0474d64d71b7eb8aaf5da6847865bce6ab64837d8da3b8e7e33bc418f584e651',
  'filter:metadata-missing-track-number':
      'b1ab820abbc09e27fc9ffe5430cc4ae85b1cd365133da65bf329862ce8b8c326',
  'filter:metadata-missing-disc-number':
      '32b0aee69d6beb325791166ce1ddf9ef3725078fb8edaacd1e4073d1b04b53df',
  'filter:metadata-missing-artist':
      '1af3fe8723f4298b9a5c4dac156f63844d15df1b60cfe5f2f34218ab7b221e17',
  'filter:metadata-incorrect-isrc-format':
      '6d6fef5b7fd08ae2a93dacce7483c41b0096566ed8d0221baa9dc9837374c252',
  'filter:metadata-missing-isrc':
      'a1c003b351ade1857cafd51da95b88bc6d94b4d503111e479c8f903f653c0c5d',
  'filter:metadata-missing-label':
      '901aaf44b87eb1da77e19eff1f73c9b3281d0da3276361ec0189ba7d673a3664',
  'filter:metadata-missing-lyrics':
      '1066a11d5f47c61601f1f2a85cc932254cbc3c070177b89226f9cce0d328044f',
  'filter:metadata-has-replaygain':
      '2b992e32f13d08179b48c2670454312a83dc3d4d776ceb0f85b224de83e1223e',
  'filter:metadata-missing-replaygain':
      '0f189fb71ca1e17a2adf3122d298453bc3431ed1b4c17e0ec40022f7c9a7b635',
  'filter:metadata-incomplete-album':
      'e032fd4e3008598feb1e5e6f883b77d7503195599fb3c03ef8f2f9c5a95b39ee',
  'filter:metadata-unknown-album-completeness':
      'f36fc24be6e5b952e061f6a0700388bcfdf8de7136ca629a3e1f7e60e05b0260',
  'filter:metadata-unknown-metadata':
      '674b8cb7e74c82a16661319c199b52ae73301f6a3e4384d9b2b3aaddff60f202',
  'filter:single-track-albums':
      '671c9408efea50d052234c849370b83797258b3d9097b1c0e3bd27a08c585692',
  'filter:single-track-albums-incomplete':
      'e032fd4e3008598feb1e5e6f883b77d7503195599fb3c03ef8f2f9c5a95b39ee',
  'filter:combined':
      '65357ce7893e6e98b85f7a539e2786f63aac64ecc4f833da9b8432e9e36c05e1',
  'filter:combined-local':
      '3c0f51259b13809862d0ac9662af5775a90ac25629267ac92d0e2b68b4aae0fa',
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
