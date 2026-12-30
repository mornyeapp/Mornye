import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/sqlite_helpers.dart' as sqlite;
import 'package:mornye/utils/path_match_keys.dart';

import 'support/sqlite_process_database.dart';

const _external = 'com.android.externalstorage.documents';

String _document(String authority, String id, {String? tree}) => Uri(
  scheme: 'content',
  host: authority,
  pathSegments: [
    if (tree != null) ...['tree', tree],
    'document',
    id,
  ],
).toString();

/// Every way the app may meet each of some files with difficult names.
List<String> _paths() {
  const names = [
    'Music/Album/01 Song.flac',
    'Music/Album/01 song.FLAC',
    'Music/Album/01 Song.opus',
    'Music/Album/02 Été [Live].m4a',
    'Music/ALBUM/ÉTÉ.mp3',
    'Music/album/été.mp3',
    'Music/A%20B.mp3',
    'Music/A B.mp3',
    'Music/100%.flac',
    'Music/100%25.flac',
    'Music/夜/歌 #1.flac',
    'Music/夜/歌 ?.flac',
    'Music/.hidden/a+b.ogg',
    'Music/a+b.ogg',
    'Music/a&b=c;d\'e.wav',
    'Music/no extension',
    'Song.flac',
  ];
  return [
    for (final name in names) ...[
      for (final root in const [
        '/storage/emulated/0',
        '/storage/emulated/legacy',
        '/storage/self/primary',
        '/sdcard',
        '/mnt/sdcard',
        '/storage/ABCD-1234',
        '/storage/abcd-1234',
        '/Volumes/Disk',
        '/var/mobile/Containers/Data/Application/A/Documents',
      ]) ...['$root/$name', Uri.file('$root/$name', windows: false).toString()],
      for (final (authority, id, tree) in [
        (_external, 'primary:$name', 'primary:Music'),
        (_external, 'primary:$name', 'primary:Music/Album'),
        (_external, 'primary:$name', null),
        (_external, 'ABCD-1234:$name', 'ABCD-1234:Music'),
        (_external, 'ABCD-1234:$name', null),
        ('org.example.documents', 'account:$name', 'account:Music'),
        ('org.example.documents', 'account:$name', null),
      ]) ...[
        _document(authority, id, tree: tree),
        '${_document(authority, id, tree: tree)}#track01',
        Uri.decodeFull(_document(authority, id, tree: tree)),
      ],
      'EXISTS:/sdcard/$name',
      'network://server/$name',
      'C:\\${name.replaceAll('/', '\\')}',
      '\\\\?\\C:\\${name.replaceAll('/', '\\')}',
      '\\\\server\\share\\${name.replaceAll('/', '\\')}',
    ],
  ];
}

void main() {
  tearDown(() => debugPathKeysOnAndroid = Platform.isAndroid);

  test('a file on Android is stored under a few keys', () {
    debugPathKeysOnAndroid = true;
    final path = _document(
      _external,
      'primary:Music/Album/01 Song.flac',
      tree: 'primary:Music',
    );
    expect(buildPathMatchKeys(path).length, greaterThan(50));
    expect(buildStoredPathKeys(path), {
      '/storage/emulated/0/Music/Album/01 Song.flac',
      '/storage/emulated/0/music/album/01 song.flac',
      '/storage/emulated/0/Music/Album/01 Song',
      '/storage/emulated/0/music/album/01 song',
      'android-file:/storage/emulated/0/Music/Album/01 Song.flac',
    });
    expect(folderPathKeyPrefixes('/sdcard/Music'), {
      '/storage/emulated/0/Music/',
    });
  });

  for (final android in [true, false]) {
    test('the keys left out change no match, Android: $android', () {
      debugPathKeysOnAndroid = android;
      final paths = _paths();
      final all = [for (final path in paths) buildPathMatchKeys(path)];
      final exact = [
        for (final path in paths) buildPhysicalPathMatchKeys(path),
      ];
      final stored = [for (final path in paths) buildStoredPathKeys(path)];
      final wrong = <String>[];
      for (var x = 0; x < paths.length; x++) {
        expect(all[x].containsAll(stored[x]), isTrue);
        for (var y = 0; y < paths.length; y++) {
          final same = all[x].any(all[y].contains);
          if (stored[x].any(all[y].contains) != same) {
            wrong.add('lookup ${paths[y]} in ${paths[x]}');
          }
          if (stored[x].any(stored[y].contains) != same) {
            wrong.add('join ${paths[y]} with ${paths[x]}');
          }
          // A lookup of one exact file may only lose files that are others.
          if (stored[x].any(exact[y].contains) !=
                  all[x].any(exact[y].contains) &&
              physicalFilePathsMatch(paths[x], paths[y])) {
            wrong.add('exact ${paths[y]} in ${paths[x]}');
          }
        }
      }
      expect(wrong.take(20), isEmpty, reason: '${wrong.length} in all');
    });

    test('an index of an earlier version shrinks, Android: $android', () async {
      debugPathKeysOnAndroid = android;
      final db = await SqliteProcessDatabase.open();
      addTearDown(db.close);
      await db.execute('CREATE TABLE library (id TEXT, file_path TEXT)');
      await db.execute(
        'CREATE TABLE library_path_keys (item_id TEXT NOT NULL, '
        'path_key TEXT NOT NULL, PRIMARY KEY (item_id, path_key))',
      );
      final paths = _paths()..shuffle(Random(7));
      for (var start = 0; start < paths.length; start += 40) {
        final batch = db.batch();
        for (var i = start; i < min(start + 40, paths.length); i++) {
          batch.insert('library', {'id': 'i$i', 'file_path': paths[i]});
          for (final key in buildPathMatchKeys(paths[i])) {
            batch.insert('library_path_keys', {
              'item_id': 'i$i',
              'path_key': key,
            });
          }
        }
        await batch.commit(noResult: true);
      }
      var rebuilt = 0;
      Future<bool> compact() => sqlite.compactPathKeys(
        db,
        'library',
        'library_path_keys',
        onRebuilt: (_) async => rebuilt++,
      );
      expect(await compact(), isTrue);
      final kept = <String, Set<String>>{};
      for (final row in await db.query('library_path_keys')) {
        (kept[row['item_id']! as String] ??= {}).add(
          row['path_key']! as String,
        );
      }
      for (var i = 0; i < paths.length; i++) {
        final keys = kept['i$i']!;
        expect(buildPathMatchKeys(paths[i]).containsAll(keys), isTrue);
        expect(
          buildStoredPathKeys(paths[i]).difference(keys),
          isEmpty,
          reason: paths[i],
        );
      }
      final ordinary = paths.indexOf(
        _document(
          _external,
          'primary:Music/Album/01 Song.flac',
          tree: 'primary:Music',
        ),
      );
      expect(
        kept['i$ordinary'],
        hasLength(android ? 5 : greaterThan(5)),
        reason: '${kept['i$ordinary']}',
      );
      expect(await compact(), isFalse);
      expect(rebuilt, 1);
    });
  }

  test('space of deleted rows goes back to the device', () async {
    final root = await Directory.systemTemp.createTemp('free-pages-');
    addTearDown(() => root.delete(recursive: true));
    final file = File('${root.path}/a.db');
    final db = await SqliteProcessDatabase.open(path: file.path);
    addTearDown(db.close);
    await db.execute('PRAGMA auto_vacuum = INCREMENTAL');
    await db.execute('CREATE TABLE a (b TEXT)');
    await db.execute(
      'WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n '
      'WHERE i < 9000) INSERT INTO a SELECT hex(zeroblob(500)) FROM n',
    );
    final full = await file.length();
    await db.execute('DELETE FROM a');
    await sqlite.returnFreePages(db, step: 500, pause: Duration.zero);
    expect(await file.length(), lessThan(full ~/ 20));
  });
}
