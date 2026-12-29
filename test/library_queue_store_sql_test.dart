import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/services/album_completeness.dart';
import 'package:mornye/services/library_queue_store.dart';
import 'package:mornye/services/sqlite_helpers.dart' as sqlite;

import 'support/counting_list.dart';
import 'support/recording_database.dart';

// Whitespace outside literals is insignificant, and no literal in the queue
// SQL contains a whitespace run.
String _normalized(String sql) => sql.replaceAll(RegExp(r'\s+'), ' ').trim();

class _RecordingDatabase extends RecordingDatabase<String> {
  _RecordingDatabase()
    : super(
        (sql, arguments) => '${_normalized(sql)}\n${jsonEncode(arguments)}',
      );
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
/// issues, including the folder ID returned to the metadata editor.
const _expectedDigests = <String, String>{
  'sort:latest':
      'cd362421991a97541b27de5487968165685f2365fcf623d0cb0af2d1108c1415',
  'sort:oldest':
      '638e8fe7260459f6b8db00b8910284572e7af5df0e48984445a3c6cc67f642f0',
  'sort:a-z':
      '4eaa0b67d63e188189002341c28298d058470a2f69209138bc8e366821aa203a',
  'sort:z-a':
      '1d8469d2599b074a266bd5d624ce6a4608df20d30cbbb034305ef26b64e0ba30',
  'sort:artist-asc':
      '84d5e94a19025ed844a4e36def61bf58eadf0adaf4c1815960191fd530fe79d6',
  'sort:artist-desc':
      '86e6f7f31a760de55ec9155bf5eaa7e86ef32b7e45cf2c69c94c65429de13707',
  'sort:album-asc':
      'bc9ed620af357fad9702c9d009872328709cddfc1a8e93d0c7564d62a5a60b54',
  'sort:album-desc':
      '9ff1b7534dc7d9ea963ea593c1d96bd1dfac6727e971188c3466dfa0f3ac03d5',
  'sort:release-oldest':
      '70041e51019fd68ce03391ea8df528eda7904a57267aaf89e458573c48163f89',
  'sort:release-newest':
      'f6322616c719ef8aa5c3e540c32f50ea222572bd26588f0fd355f8f9a3b25ab4',
  'sort:genre-asc':
      'dcd10b857ae32d3411abfc0b719d8eaf305c3b2eb19c85bf5729d91429bcd2d6',
  'sort:genre-desc':
      '1a39d9ebdc3fc69e4a140545e3327a3a713662769c6880353dab2aef44ba1681',
  'sort:size-asc':
      '12909cc4af493acd1eedaacbd3494fd8299c9aada8dcb8f774d0fef17cad03b7',
  'sort:size-desc':
      'eaaf819c58c9bf87297abb8353b504e5832f1b19db0dbc92646008bc9ce1174a',
  'sort:unknown-sort':
      'cd362421991a97541b27de5487968165685f2365fcf623d0cb0af2d1108c1415',
  'filter:default':
      '5b63fb47f29a40fa16e392b4d7abaea26d51f48c8450ba16b3bec9cafc7a68a7',
  'filter:source-downloaded':
      '07307b30c299352f0e51146a326badcff3eb7b60ba34b94f706f48026207755a',
  'filter:source-local':
      'c390275ccfa6acf175ec0ce0fa034a409707ffaa415c4ae2a3870ca2a4da01eb',
  'filter:source-other':
      'ba623db94d8c4a6fd04f818033d232ca1afecb638e94d8f9c109ec266c50a1ab',
  'filter:no-local':
      '07307b30c299352f0e51146a326badcff3eb7b60ba34b94f706f48026207755a',
  'filter:no-local-source-local':
      '061fd9f8969b3edb84cd9370e1c59c8231730bdacda1e72c2dd1d03051f03b24',
  'filter:singles':
      'c33558032100293a992ebbed26dc60df0ad30cbd52cdf5d8941bd7c1427b97c0',
  'filter:singles-downloaded':
      '8000a95dfc76312a1663da58a3349e26ca6071348af917acacc0d9347e5621ce',
  'filter:search':
      '3997b6a1bc58e2998856621fee8b6972ce6ff33aa78a6c61e65ead881d50d281',
  'filter:album-artist':
      '862080fedd1c5677a63a5ee2699d15372ae522682a81a39b2600c0012075d02c',
  'filter:quality-hires':
      '8d64f9572de64c7e5cee62b9783620d75945badf1245239680ad92fd16b2dfee',
  'filter:quality-cd':
      '921cf49d9858fcb1f44bba4bf920ebf50c2f078d538b7be611d818f6b395c6a3',
  'filter:quality-lossy':
      'b4128e7891a504a45ad42caecf87df8c6104614b57320e9c3f20cf49154294bc',
  'filter:format-m4a':
      '799ccc9c0f0414362c80f36b96cb5ab82930f9f1463a59b94417a89f7147b536',
  'filter:format-unknown':
      '0cd3e000f990f18574d403d5a06d93231cb0be293dac247b50887b5a50683ef0',
  'filter:metadata-complete':
      '22d09f0b2553947bea8f849651e2047bb8a553aff3f9f0f1146581a1e4a20629',
  'filter:metadata-missing-any':
      '5ae56915832cd4661755496863eab281d6f654ed5349e2df7999ecdb1e98aa1a',
  'filter:metadata-missing-year':
      'd1433dcf08a4d448d262491583bcf1a8f4c15dea0dcead433e828ca894d6fb86',
  'filter:metadata-missing-genre':
      'fc72d998721a7a3920c42de2a74d89659a89f60b0b4341336c35763e9720e0be',
  'filter:metadata-missing-album-artist':
      'd3cbfe696f5c272fc8f93b2d65b0050e498c6492cf177988e09525fcb41cb3fa',
  'filter:metadata-missing-track-number':
      '2ff715b0c7499b42f0a6f4e2ee1582f0577ef3b14aca8ce8c5e54eb9d412852a',
  'filter:metadata-missing-disc-number':
      '4c761c96e8c2a249150d98c20b57d50d9482ed54970e58e6cecc5ea27f2b5310',
  'filter:metadata-missing-artist':
      'cae1ecd7af5cad4f8398cad751b3e692e4cce19b7b1bb6391afd92e92e8e8c84',
  'filter:metadata-incorrect-isrc-format':
      '678e361af920c80b9c87dfcbdbbfe704b596e0432050c70e19a2a40e6f1d236e',
  'filter:metadata-missing-isrc':
      '20c3b648b610cdecd7ecdb971b8ff4744727011621458d7aea807f12f8a370ea',
  'filter:metadata-missing-label':
      'df926ebb4e7cd14172b625093119204d8ad3ca69ea78c6f1243f351759907b3a',
  'filter:metadata-missing-lyrics':
      'ba492ade8403ab946488503c6d94b7fcd7b24feb0c414346fae16deba5883b7a',
  'filter:metadata-has-replaygain':
      '714ec6fba6cf5486fee5e4d222e73e59352d6939dae179c68b3c3fbae3419766',
  'filter:metadata-missing-replaygain':
      '04436e490cbef81bc93bcb007d3989ef03043af9690f73a23b6634f3f014e55a',
  'filter:metadata-incomplete-album':
      '08bd0eb1b2699ece388cdde9d7b1d8c4aa66c036cf8718d7f3b4b983293078b3',
  'filter:metadata-unknown-album-completeness':
      'f3380323e0e2517fabd5967dda4b7006b8a2ef667e5624f2432ed898dd2558f3',
  'filter:metadata-unknown-metadata':
      '8074fa38feb2313abef55efbe9e14fd1ae9853f15e539ac6c3a5f045735def69',
  'filter:single-track-albums':
      '46df1ae072613bfceb00a234580157762bc9ac0a6bb5a9330e76d348096f8393',
  'filter:single-track-albums-incomplete':
      '08bd0eb1b2699ece388cdde9d7b1d8c4aa66c036cf8718d7f3b4b983293078b3',
  'filter:combined':
      '8ed636ed8c5f16ad810082e07d6a8eb06e6b66e070444d15165c327bbeacd425',
  'filter:combined-local':
      'e5bd5fbf0393ee333643678f41afb83218c7177c1ac1cc908be8046feaf11720',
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
  test(
    'album filters read genres once per source and bind both queries',
    () async {
      final tags = CountingList([' Jazz ', 'Soul']);
      final db = _RecordingDatabase();
      final store = LibraryQueueStore(db, historyFts: true, localFts: false);
      await store.albumPage(
        QueueLibraryDbQuery(
          genreTags: tags,
          searchQuery: 'Music',
          combineAlbumSources: true,
          includeLocal: true,
        ),
      );
      final args =
          jsonDecode(db.queries.single.split('\n').last) as List<dynamic>;
      expect(args, [
        'jazz',
        'soul',
        '"music"',
        'jazz',
        'soul',
        '"music"',
        'jazz',
        'soul',
        '%music%',
        'jazz',
        'soul',
        '%music%',
        100,
        0,
      ]);
      expect(tags.reads, tags.length * 2);
    },
  );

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
