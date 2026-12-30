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
      '652ed2363d818b6717bef29ecfc73865e783bb7310ae72bc922894f7d508c872',
  'sort:oldest':
      '5614bb269188f3f4b69621974809014686aff72a8d5800eb946503bcb5fcdfc7',
  'sort:a-z':
      '8078ba7bafec8bc3e91d3f0f653db5a2d22762ccbb6ce7a017b7a7d3074f695d',
  'sort:z-a':
      '13675f1aa1533954c803c09c6a40f5a4da5f721a139f645f3c9246a4f205c1a6',
  'sort:artist-asc':
      'bc531b6149970c61507912badfb7bd8ced97df79ede09a623d3b414fde2c6608',
  'sort:artist-desc':
      '6c01b15d05ad3ef645c6d60ec6a3c2b02246341e84c3dd50b93b807b2edd83bc',
  'sort:album-asc':
      '11c10074dc2078076743502351efbc194755a46c5d8cefcb3f90c77212c5f664',
  'sort:album-desc':
      '7c4e30aa95c0da4345c52cfff1d4a732f0b4ca527b455383e8cdb395d526a41e',
  'sort:release-oldest':
      '30df0e7bef1f7787f7da09f44d332a0d4e9ebd409badf4d1691cbf395bad4c65',
  'sort:release-newest':
      '03fdede9cd702203b88b9a3ec7d95a4959aea97006368b9caa18ce432c219e53',
  'sort:genre-asc':
      'acc4cbd72555e75d2019be9f4c1217ba375a68665f4d6e3392a08cb83bba156e',
  'sort:genre-desc':
      'eb529f50089a0ce82a41121e752d308edf164c915ce65d0cb9e688ef39ab2782',
  'sort:size-asc':
      'b69b9ccf3ee70603627bef5b6bd23d36054e748390782e22e8487cdc00f895d4',
  'sort:size-desc':
      'f92e314b133b79e9e5bcbec1402bc010b6f04c2a7132d1b4ac482dc989ef56df',
  'sort:unknown-sort':
      '652ed2363d818b6717bef29ecfc73865e783bb7310ae72bc922894f7d508c872',
  'filter:default':
      'ac08d5870153b8e954efff460a0aeadcf785fcf5f6dc668eade519e15d089807',
  'filter:source-downloaded':
      '4a32b1aa2d4d132b7b797090cddd2f848483434282a1e2252e91685d29f1580e',
  'filter:source-local':
      'a74bc0ab8b181468c0ad7d33cab2c8d1f2868c1ecc1913a29880c00c16f32499',
  'filter:source-other':
      'dce818588f870c73e0adecdec47e01866a36bc78cffd1cbfb6d3ea720f47357d',
  'filter:no-local':
      '4a32b1aa2d4d132b7b797090cddd2f848483434282a1e2252e91685d29f1580e',
  'filter:no-local-source-local':
      '061fd9f8969b3edb84cd9370e1c59c8231730bdacda1e72c2dd1d03051f03b24',
  'filter:singles':
      'b44044f89a0ba75cece910f1d26d2fce757ac71f215426207cb20999cb4cfda1',
  'filter:singles-downloaded':
      '9800a2962aecdcd17153ccc7e1dada9c0c1255f0945bf3955b27872012db6106',
  'filter:search':
      'd5a245b705342525988f891732de07db871674222511d43156294f70317132aa',
  'filter:album-artist':
      'fe8a0e1c838c8aeef3a78907a957b52b359e1f40436ba10ee85cca45f24863a6',
  'filter:quality-hires':
      'f9bf8603046c12853136cd0f484ea043f2c2e8cba3e85583a50233a0289e03c6',
  'filter:quality-cd':
      '2c669d1d84db92e3edc4c139974c47cc1d93b1b070b3e7aff057b95afd495334',
  'filter:quality-lossy':
      'd5e7a66d164961c6b0ddb4e0ce2f07a856ea7d86a2a9c513c9ddbc1584728bce',
  'filter:format-m4a':
      '171b6ede866a0cbfc911a4d2076fa74cfc963bf4f4157795c010670e11270c6c',
  'filter:format-unknown':
      '6037f5efa5d502efc3d140da01b333ef4fec08d36cc33ebaa3cac2d6fbcfe27c',
  'filter:metadata-complete':
      '32f74aeaee189fc860589a3da0b329a40abdd6f24a6a4443c1787d1dfcb52feb',
  'filter:metadata-missing-any':
      'c39166591d4cd008ec4dbac7a580389a2ecfef35e0edb752163c6987f23a9ad8',
  'filter:metadata-missing-year':
      'f61cb0ec54363c93ef7d65df26157db156db90fbbdad260931c71de30aaddc68',
  'filter:metadata-missing-genre':
      '5b2045e809fa6d691bc5710cb6b06dac0f577585411dc7606cd9156071edb30e',
  'filter:metadata-missing-album-artist':
      'dfaf207e25a6786a393893d6bec238a87c1670ec38d8fd629a3c07f72ee1ef2c',
  'filter:metadata-missing-track-number':
      'fd2fccf0a2b842dde7a172f00b08a3e427248d251adf56fa75be68f79ccf34ab',
  'filter:metadata-missing-disc-number':
      'c25e3ff1e85a422f0431b57a6dedf35072dba8cb1aed6d3d51a59aa1fde59f88',
  'filter:metadata-missing-artist':
      '3cfddadde3fe743896bdbff58aa606f64db11fcb8a2beebdd3c0e5f2c6107fbc',
  'filter:metadata-incorrect-isrc-format':
      '818aa4902bf73859698d8831b08c861cf1e17a2df58ba3d1fef4e226b4b9cf78',
  'filter:metadata-missing-isrc':
      'e74111b94bbc239bb03ab24f4464c4cf19f562e9d5d406b6d53bcdc56639f34c',
  'filter:metadata-missing-label':
      'ff08b2d4b839a1696e6fb4c3185c35ae72e14af51ca6da992864738df8679039',
  'filter:metadata-missing-lyrics':
      'f5dd1970334e3c32eb6c5c61693257365d47ad51b5a33732ab8c906b388e9055',
  'filter:metadata-has-replaygain':
      '6de4e0b7486b63aa865912240f2bd8299a5dd423db4bef93087ad3c252e44e17',
  'filter:metadata-missing-replaygain':
      'd8ebeec2895626edf5e6d14770af2b4ecc68da2f0cd7cb4b11f929f6a4e4740c',
  'filter:metadata-incomplete-album':
      'c6845dd7b61d401135606bd98a94b541b2523320e23d3ca92ba1a5a40b683056',
  'filter:metadata-unknown-album-completeness':
      '88e33b98e3dc74e373e2e7865c8430f8a7f70c1fec63d7bba98407839a439d50',
  'filter:metadata-unknown-metadata':
      'e98d5299641a9db7410d2752c2f8d81cf1f6b2de7be78415a5be11811a480f13',
  'filter:single-track-albums':
      '22704192830979e488df80100e051dd556ca654b67be71be2b9647048209440a',
  'filter:single-track-albums-incomplete':
      'c6845dd7b61d401135606bd98a94b541b2523320e23d3ca92ba1a5a40b683056',
  'filter:combined':
      'e434f503be4382835866a6a8d163561d4b57045838c318ea836d61c195de3c3e',
  'filter:combined-local':
      'cd84b17e36625c2ed1345ac993063e7f9d601481aa8b2222cca5f319fbdc995b',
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
