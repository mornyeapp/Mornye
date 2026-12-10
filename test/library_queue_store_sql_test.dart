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
      'bc7bb53cd292adb75295323258fd651a196de155d30293101d5a6a977d1a85c7',
  'filter:source-downloaded':
      'da1641b2c8223c0b91346873fba1f453b80ab5a3dc3dc29782a127527f836649',
  'filter:source-local':
      'a96391f3c0a5436bda944b703391622259a46b5a411db8cc6f4ae6745ea93ac5',
  'filter:source-other':
      'a61a02d47169859aeef64b4ddf669abdc642e9b94d488460eb55db037fc079fa',
  'filter:no-local':
      'a7d6472872ede2f48cd93df6a4aec920a6c62ff1b608aac802920f82c2e51cc5',
  'filter:no-local-source-local':
      '415f11fa5f4788fa1229c7c2b619967c32b06266ad426538cbb4a67313abb677',
  'filter:singles':
      'ff8daad08662e53829fc35c81118aabd68f9925d330944e1d0aabef2bceafdcb',
  'filter:singles-downloaded':
      '9451ab6c5a1889a5398d5a4ce3bf1559ccd0484518dd5f666f44cd93a3cd51a6',
  'filter:search':
      'f90b2716f857d75f949be4350de11ef5bc76eb22a3edffb353beddf30198a23d',
  'filter:album-artist':
      '51095e1888e1c97cd20ea91f8c3ce33e904c93fb56359bee7e5b1c953cedea55',
  'filter:quality-hires':
      '1f5543118dbb84b10046a6a2792104bdf8307ff076b9f3ff333cba0fdc40b2b6',
  'filter:quality-cd':
      '6b8b07b661d089d3eeee4bda6631830e8bc112f76df855ef229732b2fa00f77e',
  'filter:quality-lossy':
      '1f096a8122a568e3fe072b108e8c77a6c9e720702f6da2ee139a59bb64d25bbc',
  'filter:format-m4a':
      '90a4effa79b3f560bad6f397d6934a761b7a206310b49264b5411c310af08b2c',
  'filter:format-unknown':
      '74e932852b96a815c01e2ad04a2ee20630eafd8a7eaef5f16abe70f61d9ed9e2',
  'filter:metadata-complete':
      'd282d1e112947cc764a282a81a1b29212dbd270a1a0e50e4b34b1bc0acc64d39',
  'filter:metadata-missing-any':
      'a72ee5f5a1549299942f3c273d9827062dc2817de3088cbe5a8c6c2788a1ce55',
  'filter:metadata-missing-year':
      '60248d6f0a4f7a8997c713f2e23fb4f53512fda8ddcc56095ea058692a3141a6',
  'filter:metadata-missing-genre':
      '84dc6c42ca7dd5176a48dad3e67eb4f5447f833d6cebfbcc0f4d9c5fcfdd1c22',
  'filter:metadata-missing-album-artist':
      '2466c8b6c57473b0a7fb945177cc09ec55c18bbc5d9cee0bd93c8e00e0b8a821',
  'filter:metadata-missing-track-number':
      '39270b7b9ea2e3d4aa44fd8eb307f0cb9718719b5add0f2110fbfa692ba9d5de',
  'filter:metadata-missing-disc-number':
      '17ce8b27e750d54d7b19717f6f1e193d70f139c5a85b9dcad4f1a035b03bd663',
  'filter:metadata-missing-artist':
      'c5e69899ca2d7322063e7377a4898374a43ff53ebd0d1ad321e685599601f797',
  'filter:metadata-incorrect-isrc-format':
      'e1f36bf0b8ad8d20a9f7e723a7e82f95ff76ee0dfb9f387d0fc637e7fa4b3277',
  'filter:metadata-missing-isrc':
      '614fe199ea2a53f18b4795d97fa25e7ce3fe1a9ce94baa4f431b9790f59a92be',
  'filter:metadata-missing-label':
      '62a684841f171539e3c6f7e4fef08b89844436555d33c8fdb2ff304cf9fbf836',
  'filter:metadata-missing-lyrics':
      'df6594092065e3d6d1ceb9e4ece9cac4d72fe1179a3551f88de10032ca306492',
  'filter:metadata-has-replaygain':
      'e8f2f3e806f61c213ca78ce39c97b18faabde01d0137ebb5731c6fe52814dd1f',
  'filter:metadata-missing-replaygain':
      '3be01da251ab260175cc703ddad3b43144ea95e0c1905aceaff0f9a724e4a1f4',
  'filter:metadata-incomplete-album':
      'b1060d86fde0eaad54da03b0c6a5f23ec0b17088b26b921f851a4866c53160b3',
  'filter:metadata-unknown-album-completeness':
      'f73f6f4f7eb4c75ec1a40000fd371a52a2fa64a16559685b5e2f529cf806f57b',
  'filter:metadata-unknown-metadata':
      '795f1bc01af8a9b72ed9a688c4dca3dbfd5129c99fed1408adfc99dccb100430',
  'filter:single-track-albums':
      '4a2f4dd45ce146b720821b6652eb2688c359cedbc865923f717bb8bbf951888d',
  'filter:single-track-albums-incomplete':
      'b1060d86fde0eaad54da03b0c6a5f23ec0b17088b26b921f851a4866c53160b3',
  'filter:combined':
      '86bfb389c0350497a1b6b935b50db2bab52ed8c219bae5dc584a80b9ed2ebc6a',
  'filter:combined-local':
      'f44b4f0fc777c6b0b54ba1573bac1d9e84b13bdd0551c980afeebcf977eb764e',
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
