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
      '0d15c3954889957312fc2b5dba99a45788cdc459b838d821c687ab36f8a1fb03',
  'filter:source-downloaded':
      '40bf35812d06292c4c073d265af5b906725d3d0a5bd6040871d5c75ccd74bbe7',
  'filter:source-local':
      'e22abd6e8bbe563ed3d399bb7fe60e7fabd43b003bd9288ef5507bf0f3463b38',
  'filter:source-other':
      '1dfbcd33b728d1b056cb3926150a7e4c7130a6e3fb933c631833eaf27ae428b3',
  'filter:no-local':
      '40bf35812d06292c4c073d265af5b906725d3d0a5bd6040871d5c75ccd74bbe7',
  'filter:no-local-source-local':
      'bc2302a433701952fbf54fd6b51d5465fc6f381caa9e0c6a142b9ac670547e3a',
  'filter:singles':
      '6aebb650e5c0978b5733518ae2abee8f135479edaecbc26e6a94d1fb64cf7b6a',
  'filter:singles-downloaded':
      'a0457f300108f0e6b5f1407760ffdd2cf3bc18f921677b1d70571e6692237e67',
  'filter:search':
      '128b68af55d699311b34d2fe66c1ac0fd5fc0beeb307e989421aaa74b1b40bce',
  'filter:album-artist':
      '08f61aef675d95d5134d7373a52fd8f92028018cfa4771305b44fe250c9e4601',
  'filter:quality-hires':
      '1dab12b9d138416c7e0f0f3d6ca233a13d35f28474a471970798bf0124bd3bbb',
  'filter:quality-cd':
      '3f615924c2bc05035ee22b480adb0a126c39f2d798d8c08eee48b23e58e6a82f',
  'filter:quality-lossy':
      '37c4535b78b32ebba92d5340f53e831fe087c30fbf4075b7d1ab412b48e5dd9c',
  'filter:format-m4a':
      'c95638454943955b7624d1c5abf978fce21e9e93e704eb29f6bf8ac0bb50047a',
  'filter:format-unknown':
      '6b8418bff0511d2cafe375131f3540d31ab5fd11d758b948f9cb554bd38c964c',
  'filter:metadata-complete':
      'baaab039150415952e18a47ed4e788af9c5836c6593c782c17606e8d7fe70354',
  'filter:metadata-missing-any':
      'bf1a6e99a04717c95f9dd0811999b3ffd7ee3bafd53cda7cd8f8a6ea2bceeea7',
  'filter:metadata-missing-year':
      '40e34a528faf99620f37bb1a4d0a6ae66521d743cdde91d73961583b65541cc8',
  'filter:metadata-missing-genre':
      '195f5b556e9258022491f201d7d9dba92e9494a6d173d42bed63bd5cec427144',
  'filter:metadata-missing-album-artist':
      '2eb16ae50c785a3182dd571c08707cf4d30acaa509fd3defbb5554a7e3c12988',
  'filter:metadata-missing-track-number':
      '915a46d685b5f75f8880c2cc846e5349912f0830e201a5df0880cfc364be10ba',
  'filter:metadata-missing-disc-number':
      'a3c5eb739ce2192d576171b5c331bd03d22d4bff960a5d1867ed702f2ca83c0c',
  'filter:metadata-missing-artist':
      '10988e33b177fb597324a16d064cd9bf56512a3c1159d792dc412806b742ac5d',
  'filter:metadata-incorrect-isrc-format':
      '2e32951d4a9f666ecb9c18657b8b863dfedfa703a1e4ee6aa9a34369faa87242',
  'filter:metadata-missing-isrc':
      'c45b2e728b57fbc390eba52fe84ca00537eb5e77a199063eda2e0e3c6d27d5dd',
  'filter:metadata-missing-label':
      '42850d25454f8fb832d018c80594e26e1b0c429a38d9851993d8e3ba7e715cd9',
  'filter:metadata-missing-lyrics':
      '5479fe263c126271d2f0c3cd35712445e43a85f13aa66e0271b4a90dd61df6e8',
  'filter:metadata-has-replaygain':
      '046c8c9455e2c220356e413079ac20b9bbcb8864685a2b882d003ac983cd4c35',
  'filter:metadata-missing-replaygain':
      '7536d33a843abd51150c71dbeb21ab59af997507141dc64c5a99ced2d4361d74',
  'filter:metadata-incomplete-album':
      '70f12e11c5d81392efae1c797a902952542a565b6b6c0ae7af9abb396e74530d',
  'filter:metadata-unknown-album-completeness':
      '2a1c396675373405c9634c085fc3c3c1fec045f312ce41c97c32347754fd71be',
  'filter:metadata-unknown-metadata':
      '9f25753b1c609d056b0e92b8a5180569e375e7fa83bf81e619ef3e987a6b9927',
  'filter:single-track-albums':
      'a8922e5ab92d853ae298a20416237073f6527f4b66bdbc11ac8f61577137fe22',
  'filter:single-track-albums-incomplete':
      '70f12e11c5d81392efae1c797a902952542a565b6b6c0ae7af9abb396e74530d',
  'filter:combined':
      '598a5f3f254ccc0feca33e97650963cca451ed2bd1cc33d387932ffd108821a0',
  'filter:combined-local':
      '853fdf79274c4135dd6ea9da3179584ccf11f83b5dc48537e3b5d9e5aaf7a828',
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
