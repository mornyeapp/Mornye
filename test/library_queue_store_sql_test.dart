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
      'e58a63e802f6142d85a190846a7e6b2af108f2c976ac7810cbf2c3d96cc70e2f',
  'filter:source-downloaded':
      '152833d8bc6146177af127e329f3ce8bc003e7220a9976180b8674e6a11ee3c9',
  'filter:source-local':
      'd6cc766db2b34bcf4897b2b8f9af705a9a1ca06ca0c06fc60484a88d56838a0c',
  'filter:source-other':
      'b2d25d82300c735631b525254ca2ef5f7b1079f9da0f3672409260b40df4dbc7',
  'filter:no-local':
      '152833d8bc6146177af127e329f3ce8bc003e7220a9976180b8674e6a11ee3c9',
  'filter:no-local-source-local':
      'bc2302a433701952fbf54fd6b51d5465fc6f381caa9e0c6a142b9ac670547e3a',
  'filter:singles':
      '4212d5386885ee250d4e792cbbe4e3abede1d340c3db10e6f58f5004c2344e44',
  'filter:singles-downloaded':
      '57d4e125aa81d585e4b0a924f0ce6e87d4a4310558ae9a4ffb725db5096856df',
  'filter:search':
      '21015133428b8e0407b10d5d8f46f4e5ba2d6fa24a6b7d4a9ae480b3a50a9225',
  'filter:album-artist':
      'a2d96c47e2cb08eab1ada9dc0899786e60ea37bafe4873647a7190f832afb0ab',
  'filter:quality-hires':
      'd940d72b1890476855bd6b8ea852d6684041943065a8d84093f1211fd6f71c05',
  'filter:quality-cd':
      '4aec65d3fb39508b388aac67f5f942f8f373483721aeb6047df6dc579bd7790b',
  'filter:quality-lossy':
      '3abf948c568c6a4db7aa961e70584d3d807ea4fea925184a346918059985fa13',
  'filter:format-m4a':
      '8394dd939b27ad4fb4cacf708c1957af28eacd8cfad05bff86d4c3c0b74f8ef0',
  'filter:format-unknown':
      'd6953cf2013b9e61cd564e2567a412c084e3b9bf60cbc03ec2f27f85a0b692f0',
  'filter:metadata-complete':
      '87a24a0fe3b2017561d27a94d80b61e1bbb774a653f2a075a3e29e8d3d07cba5',
  'filter:metadata-missing-any':
      '4d33153d5a4a2cf52b8ae15044a7719cf522a9dba914a86605b034962e6dfffe',
  'filter:metadata-missing-year':
      'a9f2e43faee48316d729764bf6347f6a4569fab56ddaa0b20f121cb54973c205',
  'filter:metadata-missing-genre':
      'd5431598cbf213dba5066fcb94c75013fda7ddb8b16b73d569eb29d727e6db39',
  'filter:metadata-missing-album-artist':
      'b16499faf401126af37ee2ef8ae09fccbcc8f0ad5ab92ae887696718b66e9c53',
  'filter:metadata-missing-track-number':
      '2d8fc089a37df7644f2c0d4dccce874b60f1dc799f9238112b0622020641d427',
  'filter:metadata-missing-disc-number':
      '8fcbb8512683dfbdf2ce94e1b049de3a7681f8b7486910cd97eda6b490c30a41',
  'filter:metadata-missing-artist':
      '1ac24a27e9bc727fca17788a13ccf819c906c8c7e21cefb848da9b3425726ec1',
  'filter:metadata-incorrect-isrc-format':
      '61b35a05b89bd444c15e29be19d724a69f49906b09c0f475001d023a46ee29b5',
  'filter:metadata-missing-isrc':
      'cbb7ed0f52e7d9ec8265fbf570e0473440cd81ac211946b3d93b5069d6e03a2c',
  'filter:metadata-missing-label':
      '8a3c87fb871c292c5ea57c6c4038fb56bdee24608a04bf40448d1f41e7f26004',
  'filter:metadata-missing-lyrics':
      '3b0e4ba2790bdda82c822969d414f3bbf2f1c40ed2df8b9dabf8414c0bc28e24',
  'filter:metadata-has-replaygain':
      'f5be271f80cae82527ddec259272d349f63c9b23b23f2fab487ba592ae07fa65',
  'filter:metadata-missing-replaygain':
      '9a55e7bfd684086435c9cc2c48931ec765d072c7483b006674e359703a1febc5',
  'filter:metadata-incomplete-album':
      'cc43e689e41267098122f9843b5e93ab944b1b8fa49fc727f097d790a8077798',
  'filter:metadata-unknown-album-completeness':
      '874430d469daa01d7b1e433d6125f286a990999566ec05533e1319a254095f80',
  'filter:metadata-unknown-metadata':
      'bdad4a65b706ae1a4f6ebc1e35d96103dadbfe79173b2edd051d3dbaf9c2b5cb',
  'filter:single-track-albums':
      '8b3897311273c3a0b3b94e39a709e3542c20425b703c9e848cfcb002794f29fb',
  'filter:single-track-albums-incomplete':
      'cc43e689e41267098122f9843b5e93ab944b1b8fa49fc727f097d790a8077798',
  'filter:combined':
      'e4648ce94488a27d10ceb15792595f3e1fe54dc1d15af8613b8236c8049fe78d',
  'filter:combined-local':
      '3da14701ad70838e6663e3e1483d21b768ad446b14d4cca4b40efb1efa6cd9ea',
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
