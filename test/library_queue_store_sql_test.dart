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
      '41420ea0f60838bfb59f01f85ac0b984f31e37628c1f8c3f4c8a71403856af51',
  'filter:source-downloaded':
      'e686350940788c088583967ed3b31d1943456f8577d91b13fa537e76f62686c6',
  'filter:source-local':
      'b5308b5931ab0e54c4e86e988e8c7377e6c0ae4203cc77aba8e31e297b9659c5',
  'filter:source-other':
      'd3198c898c4a4816944b9f02b032d2ef0830f69052ac0f4604e18bf92d958cb9',
  'filter:no-local':
      '822c8e838e248a0a838552d96d8e55daca2fe50a7419f7c4e22b7ab06f4b03a4',
  'filter:no-local-source-local':
      '4a18457793204ee9e12606ed3cd00049116bb76f275823e749596376cae49250',
  'filter:singles':
      '869b8ff4df0314bf6b6e33576129e1fbdb768610f45cae9475aae16de7675277',
  'filter:singles-downloaded':
      'eb077b3dfbfc8849b8b5df0114f071659c5dfa42d1962a3f0bb4f016ed3676d1',
  'filter:search':
      'd7a186e9d20cad9704f7ddbe6bbd9fb4595fb5955d4d40fe4c540c094436b6fc',
  'filter:album-artist':
      '48418c3b8b0a2a260898cd04d112b9593ae89399042c3e314681d5538f4bf6c5',
  'filter:quality-hires':
      'f53e3078827c6fe184e55619dc864b0f6e6c8a37287843fc59fdd96d1d0f239e',
  'filter:quality-cd':
      '2b0fe414968f833259eabc11bbe409ee13ce19489cb7619e3c04cc7a5136b07a',
  'filter:quality-lossy':
      'ac411122c9bdc0bb77043ea15cb7ad9adc1a5446356b0ef6e6f13b8794452454',
  'filter:format-m4a':
      '38a3a4908f0372f1daa38ab68dc2eafc3c8128d5653a20ed73d8b9f894ebee3f',
  'filter:format-unknown':
      'dfdf4fec94fb6e1613d5d66f2864739ef795936dce670349f9988b317e9116a1',
  'filter:metadata-complete':
      '5cfdc4d2a83504a7f9a589095249e9049ecad9495b4a3e16f5e8bdc6623926e8',
  'filter:metadata-missing-any':
      'e925b4072cdac8d573583232c2806b9585fcb4d202541d10ffa3dbecb2f1e68e',
  'filter:metadata-missing-year':
      '6590a4d9d5a9b4651cb8540e328decbc25e5bbc13d23d9758c7604d34b0e5a03',
  'filter:metadata-missing-genre':
      'fabdc246bf8bc728fdd75db13485022ee355bee7fc2505d762a62808d66af553',
  'filter:metadata-missing-album-artist':
      'f06fbb592be46ffdf517a54dd2a1f0c2c857cbc7e2629fe8425daa2ef15f6a8d',
  'filter:metadata-missing-track-number':
      'bb3d40261a18c5e8b4d2b05c5d67e8a12077447b65fff46a2d71f104407b26f8',
  'filter:metadata-missing-disc-number':
      '116b17f1d04776b42e8cc483bd974756d298c973b964f8ff1ff3537635053cd9',
  'filter:metadata-missing-artist':
      'eb8ec4375d38a1e1b13004b06d0ebf2e5a8cf0c286e916bcfada43cb581206be',
  'filter:metadata-incorrect-isrc-format':
      '97d5927c9d1cd7cfea0f2f5f38bc35b7296cae1934c916da9fe34bab835c1718',
  'filter:metadata-missing-isrc':
      'f5f01669199141ee5971a2d9f27a6c093bacfe53ff45553c039f10460788e849',
  'filter:metadata-missing-label':
      '2d852d014477b9551e01008e0711b4737062a11f43d040e19ef700015ffca6f2',
  'filter:metadata-missing-lyrics':
      'cf1682a0d6765e5aeac4f8a6efb79319b6f1da24d6fe71fd1e1d3e448c043d1b',
  'filter:metadata-has-replaygain':
      'b08819bd4bddca28955068ebb42ca00237bb1aeeb99926c0f6f55347bb2aeb21',
  'filter:metadata-missing-replaygain':
      'aafe4d6172c7a3a4753674e86a7a7f4e1cc94ee2090f91ce0b022402ed125763',
  'filter:metadata-incomplete-album':
      'c9f85e9ebcef773dca2173efa0f3024566616a5efe893692e16cc2df33f998cf',
  'filter:metadata-unknown-album-completeness':
      '95ecadbcc36ca2f0a7af78a5a52052235a325c8563435591ef7f4c5aa826cb02',
  'filter:metadata-unknown-metadata':
      '3c0d7aca14f23e60ddfceda05138ef578d9855af4aa030794b2df971ba916f4c',
  'filter:single-track-albums':
      'e98b38694a035e422cf6af05ec051e1312f261a2d55a27cd8ad0dc8bada55a8f',
  'filter:single-track-albums-incomplete':
      'c9f85e9ebcef773dca2173efa0f3024566616a5efe893692e16cc2df33f998cf',
  'filter:combined':
      'ef9c4542a9fc99b0f52672f4c8ecc25571a39569b311203fb79f5bf764a20894',
  'filter:combined-local':
      '0c3726b52def94336904f5253a08843cab6e01a0d3266196c425c1f7df5fd228',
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
