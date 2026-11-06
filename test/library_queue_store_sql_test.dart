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
/// issues. Captured from the reference implementation; a mismatch means the
/// Library order, filter or paging SQL changed.
const _expectedDigests = <String, String>{
  'sort:latest':
      '32ffe03bb221e2fc726157498930566e85940a10bf20aceba69514b433a0e6d5',
  'sort:oldest':
      'ba51c4e62b17d822161346ee6ced68794b782fcb5cbafe4fb0e4c08c5f18a4ee',
  'sort:a-z':
      '6dc7e3f325b8a9f2ae9444234f275fb0567fdb9ff2fcc65dc102645b2bcfe72e',
  'sort:z-a':
      '8d1361fc81213bf98e8ee6c1375771173f7b3a6f1cc7bc680ae204c0f72c520c',
  'sort:artist-asc':
      '2fec11078a08ac755ee7b6c9924f2655cd53ca44ba9fc758087443c4ae2db0f3',
  'sort:artist-desc':
      '16553ff85a5e19b72d514e1a7ec76c44a465a5d529ffc51cc95ed6c8277d43f6',
  'sort:album-asc':
      'a1c4231ea65ce95fbd472309fa65da3dde7052cdf1e28fcdf58eb34b47d2efab',
  'sort:album-desc':
      '322cafafc1e1c1c762ecf0b965db5e62baafb96f82aa2b3bf9df0d41b0ebb784',
  'sort:release-oldest':
      '9b5e1d43d7432bf9818b8fa70478f7a14a1c587d02a46977c11d1220e9889f05',
  'sort:release-newest':
      'ec996931310c2e577aea5ed5a2b4451d76d7410ba3d0d6a99d61490372409752',
  'sort:genre-asc':
      'aaae49c02f9eca25ee01161414e899aca00b3a184c1f6cce67c1f431ed89ecd6',
  'sort:genre-desc':
      'a8658b4c0661dd131b9ba5fad68817d4163772453ca727b43506a1a3d91d8675',
  'sort:size-asc':
      '85218343e8e68e7c05d84bff284463fee4501e3b804f547b1957b24434dee79e',
  'sort:size-desc':
      '00ef42759ab1af305bda3c4a1875038b946b181185b1bb4a46fa043460e3c771',
  'sort:unknown-sort':
      '32ffe03bb221e2fc726157498930566e85940a10bf20aceba69514b433a0e6d5',
  'filter:default':
      'dcbe4dd0867c032ac7bca766358701110f1338ffa2c2f2b5d591547c92771475',
  'filter:source-downloaded':
      'ebe7a840b90c70457193b5093b08669f8e0d513c1560cc8c555124755e493aac',
  'filter:source-local':
      'c81d9b800ddc8618f41d89d25aebea4c453bf0fdd96fdd81fc461b95304c900e',
  'filter:source-other':
      '2b2785f1d197fe894b5c0cf30d4173f00283608980569e2b3634c175a0116379',
  'filter:no-local':
      '020f32a9fdfe4464001ecfe7a34006ef8d40ebe20a88c9d8811ddd1647663b1b',
  'filter:no-local-source-local':
      'd2f37c655344747f6d1ffddec7581afedc3ed6f398d5b328adeb71517f4c225b',
  'filter:singles':
      '299dfa988be5b23c36db6b77bcaa007d461ab254fcb1a271cc1f57e7cb6e0fd1',
  'filter:singles-downloaded':
      'b3e3c80cc102474ccd64dccc9a2a07e736f59c3cd5abb118f077756af35df8f7',
  'filter:search':
      '7144fc4b75e727d656680497c0eaf946d61539d1ebcac528d507ecc437bfabf1',
  'filter:album-artist':
      '0552be9b62d22ae13f556784c25c3dfb723c45141d72ee1e72ebfb8d28e6a679',
  'filter:quality-hires':
      '1c8ccd14228b5896f53fe79bb2248abd2758f2de58e528597e67b06d8aa14c55',
  'filter:quality-cd':
      '49763bb7828d978c75177c0becd965f2b1aeb489f2c6b4336c4dac915c1ed64b',
  'filter:quality-lossy':
      'b2e9817763da19f91817cd2b8dbd6d41db63f2c7d9f4acda5e0b50d4bf7ef4f2',
  'filter:format-m4a':
      '9df742cfe2652e8caf29f392a8a9edaa689d46da20ab297287fb708713e1aaff',
  'filter:format-unknown':
      '781abced814e18a55255210656689ca506a3a287d8eea84acad7c36469e5901c',
  'filter:metadata-complete':
      '95f389171ebacd5df925d903e82ce7ac0b606d933eaf4e620959e61656a58914',
  'filter:metadata-missing-any':
      '0b520f599b0642cc1f866cb353054eb59b0280451879ab0c289e299a6d913f5a',
  'filter:metadata-missing-year':
      'ec7eb95ccb0f530ba82974c70d2c9daf268c100ff0fcae8b2c93c6639f788ccd',
  'filter:metadata-missing-genre':
      '6faccee60deaa1a32fe0dc9d4f3f693845c35c7622a12a422b26c90a94906d27',
  'filter:metadata-missing-album-artist':
      '661783d72eb373f138dca806c709ddec8d0a42c39df6389d2ddfa1b5a7e7587d',
  'filter:metadata-missing-track-number':
      '6fd3cd2172ce21ced5d84081e02c75d5f0e5668c91a6f27a49d7c96f934de941',
  'filter:metadata-missing-disc-number':
      '2fffe0016207f22d9935acba6bd307b6a0f14fbdc3522e16bc7b329d018cc896',
  'filter:metadata-missing-artist':
      '17d7539a0863644a6fde27983d7cf4ee9c89f3a4fc54e77a0981d4ab10313f0d',
  'filter:metadata-incorrect-isrc-format':
      '21f29733fbe8c7226cf2ca0d953aa0ad57af3bd010bad2cb4d1ba395b408f906',
  'filter:metadata-missing-isrc':
      '243bbb3e6bd270d1a2c1e4dcda1f23d4a130b14105879ae8e41d7555faf4758e',
  'filter:metadata-missing-label':
      '648673b995cff1ecf7df46adebd1c5416bdb7664a5abc0e552d7d778443d4d97',
  'filter:metadata-missing-lyrics':
      'cdf322216e146d92c5b1c60fd843dc486b8851b141d79c13f48b1287e002916c',
  'filter:metadata-has-replaygain':
      '2cb3a943b43e690e4459a0001b12ffe4509f4c6f8a0127836defdaf15174b826',
  'filter:metadata-missing-replaygain':
      '13dd7fbfca12412f43dfe821124f6c55dc3d11dcb9ecadf5fbec77faf415c2d8',
  'filter:metadata-incomplete-album':
      '26fc6b8288821146c6715290b1a6936529dc8126a9ad53f8ab2e4a137b8da3fe',
  'filter:metadata-unknown-album-completeness':
      'bdc6065439f534331e751499c2d618cf051f6c0971f9aa87b4e29038c15db09e',
  'filter:metadata-unknown-metadata':
      '2ef0f704ecb6d1169996d3f3eac7c3487113529046304d0276d629e075724ce7',
  'filter:single-track-albums':
      '28ccb99833ff4f2cf121f02279132ddfe2ab50e4094c4e61754ebabfba698dfe',
  'filter:single-track-albums-incomplete':
      '26fc6b8288821146c6715290b1a6936529dc8126a9ad53f8ab2e4a137b8da3fe',
  'filter:combined':
      '2f8bf917a20759326ec41d893223d65b4f5775806532aa7c853e26aee4c53a00',
  'filter:combined-local':
      '4a34923a432505497fea06684ef891b0f89e1da8b05002a2588c53f7dc586f97',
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
