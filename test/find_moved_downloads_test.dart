import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/services/download_file_recovery.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/inspection_history.dart';

/// [DownloadFileRecovery] follows only `/` paths and Android SAF folders, so
/// a file moved between drive-letter folders is not recovered on Windows.
final String? _movedFilesSkip = Platform.isWindows
    ? 'Moved files are only recovered on / paths and SAF folders'
    : null;

DownloadHistoryItem _download(String id, String path) => DownloadHistoryItem(
  id: id,
  trackName: 'Song $id',
  artistName: 'Artist',
  albumName: 'Album',
  filePath: path,
  service: 'example',
  downloadedAt: DateTime.utc(2026, 1, 1),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late String oldFolder;
  late String newFolder;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('moved_downloads_');
    oldFolder = p.join(root.path, 'old');
    newFolder = p.join(root.path, 'new');
    await Directory(oldFolder).create();
    await Directory(newFolder).create();
    SharedPreferences.setMockInitialValues({
      'app_settings': jsonEncode(
        AppSettings(downloadDirectory: newFolder).toJson(),
      ),
      DownloadFileRecovery.previousDirectoriesKey: [oldFolder],
    });
  });
  tearDown(() => root.delete(recursive: true));

  Future<File> file(String path) async {
    final created = File(path);
    await created.parent.create(recursive: true);
    return created.writeAsString('audio');
  }

  Future<({int relinked, int missing})> run(InspectionHistory history) =>
      history
          .open(safFolders: true)
          .read(downloadHistoryProvider.notifier)
          .findMovedDownloads();

  test('relinks moved downloads and only counts the missing ones', () async {
    final movedOld = p.join(oldFolder, 'Artist', 'Album', '01 - Song.flac');
    final movedNew = p.join(newFolder, 'Artist', 'Album', '01 - Song.flac');
    final present = p.join(newFolder, 'Artist', 'Album', '02 - Kept.flac');
    final gone = p.join(oldFolder, 'Artist', 'Album', '03 - Gone.flac');
    final elsewhere = p.join(oldFolder, 'Other', '04 - Elsewhere.flac');
    await file(movedNew);
    await file(present);
    // Same file name in another folder of the new download folder: not a
    // match, as the subfolders differ.
    await file(p.join(newFolder, 'Somewhere', '04 - Elsewhere.flac'));

    final history = InspectionHistory([
      _download('moved', movedOld),
      _download('present', present),
      _download('gone', gone),
      _download('elsewhere', elsewhere),
    ]);
    final result = await run(history);

    expect(result.relinked, 1);
    expect(result.missing, 2);
    expect(history.readSizes, isEmpty);
    expect(history.writes, 1);
    expect(history.rows['moved']!.filePath, movedNew);
    expect(history.rows['present']!.filePath, present);
    // Nothing is removed from History.
    expect(history.rows.keys, {'moved', 'present', 'gone', 'elsewhere'});
    expect(history.rows['gone']!.filePath, gone);
    expect(history.rows['elsewhere']!.filePath, elsewhere);
  }, skip: _movedFilesSkip);

  test('relinks a download converted next to its old file', () async {
    final original = p.join(newFolder, 'Artist', 'Album', '01 - Song.flac');
    final converted = p.join(newFolder, 'Artist', 'Album', '01 - Song.opus');
    await file(converted);

    final history = InspectionHistory([_download('converted', original)]);
    final result = await run(history);

    expect(result, (relinked: 1, missing: 0));
    expect(history.rows['converted']!.filePath, converted);
  });

  group('downloads in a picked folder', () {
    const channel = MethodChannel('com.zarz.mornye/backend');
    const oldTree = 'content://example.documents/tree/card%3AMusic';
    const newTree = 'content://example.documents/tree/phone%3AMusic';
    String oldUri(String name) => '$oldTree/document/card%3AMusic%2F$name';
    String newUri(String name) => '$newTree/document/phone%3AMusic%2F$name';

    DownloadHistoryItem picked(String id, String name) => DownloadHistoryItem(
      id: id,
      trackName: 'Song $id',
      artistName: 'Artist',
      albumName: 'Album',
      filePath: oldUri(name),
      service: 'example',
      downloadedAt: DateTime.utc(2026, 1, 1),
      storageMode: 'saf',
      downloadTreeUri: oldTree,
      safRelativeDir: '',
      safFileName: name,
    );

    /// The old folder answers as [oldFolder] says; the new one holds [copied].
    void storage({
      required String oldFolder,
      required Set<String> copied,
      List<int>? lookups,
      List<int>? checks,
      void Function()? onLookup,
      Set<String> unknown = const {},
      Set<String> returned = const {},
      Set<String> incomplete = const {},
    }) {
      SharedPreferences.setMockInitialValues({
        'app_settings': jsonEncode(
          const AppSettings(
            storageMode: 'saf',
            downloadTreeUri: newTree,
          ).toJson(),
        ),
      });
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        final arguments = call.arguments as Map<Object?, Object?>?;
        if (call.method == 'safExists') {
          return copied.map(newUri).contains(arguments!['uri']);
        }
        if (call.method == 'safExistsBatch') {
          final paths = (jsonDecode(arguments!['uris_json'] as String) as List)
              .cast<String>();
          checks?.add(paths.length);
          return jsonEncode({
            for (final path in paths)
              path: unknown.map(newUri).contains(path)
                  ? 'unknown'
                  : returned.map(oldUri).contains(path) ||
                        copied.map(newUri).contains(path)
                  ? 'found'
                  : oldFolder,
          });
        }
        if (call.method != 'inspectSafFiles') return null;
        final requests =
            (jsonDecode(arguments!['requests_json'] as String) as List)
                .cast<Map<String, dynamic>>();
        if (requests.first['tree_uri'] == newTree) {
          lookups?.add(requests.length);
          onLookup?.call();
        }
        String name(Map<String, dynamic> request) =>
            (request['file_names'] as List).first as String;
        return jsonEncode({
          'results': [
            for (final request in requests)
              if (request['tree_uri'] != newTree)
                {'key': request['key'], 'status': oldFolder}
              else if (copied.contains(name(request)))
                {
                  'key': request['key'],
                  'status': 'found',
                  if (!incomplete.contains(name(request)))
                    'uri': newUri(name(request)),
                  'file_name': name(request),
                  'relative_dir': request['relative_dir'],
                }
              else
                {'key': request['key'], 'status': 'missing'},
          ],
        });
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    }

    test('a play tap repairs a changed document ID before pruning', () async {
      final lookups = <int>[];
      storage(oldFolder: 'missing', copied: {'Song.flac'}, lookups: lookups);
      final song = picked('song', 'Song.flac').copyWith(
        filePath: '$newTree/document/retired',
        downloadTreeUri: newTree,
      );
      final history = InspectionHistory([song]);
      final notifier = history
          .open(safFolders: true)
          .read(downloadHistoryProvider.notifier);
      expect(await notifier.settleMissingDownload(song), newUri('Song.flac'));
      expect(history.rows['song']?.filePath, newUri('Song.flac'));
      expect(lookups, [1]);
    });

    test('a late SAF lookup cannot play a removed download', () async {
      final song = picked('song', 'Song.flac').copyWith(
        filePath: '$newTree/document/retired',
        downloadTreeUri: newTree,
      );
      final history = InspectionHistory([song]);
      storage(
        oldFolder: 'missing',
        copied: {'Song.flac'},
        onLookup: () => history.rows.remove(song.id),
      );
      final notifier = history
          .open(safFolders: true)
          .read(downloadHistoryProvider.notifier);
      expect(await notifier.settleMissingDownload(song), isNull);
      expect(history.rows, isEmpty);
    });

    test('a file that returned during a tap needs no folder search', () async {
      final lookups = <int>[];
      storage(oldFolder: 'missing', copied: {'Song.flac'}, lookups: lookups);
      final song = picked(
        'song',
        'Song.flac',
      ).copyWith(filePath: newUri('Song.flac'), downloadTreeUri: newTree);
      final history = InspectionHistory([song]);
      final notifier = history
          .open(safFolders: true)
          .read(downloadHistoryProvider.notifier);
      expect(await notifier.settleMissingDownload(song), song.filePath);
      expect(lookups, isEmpty);
      expect(history.writes, 0);
    });

    test('cleanup does not search an inspected SAF tree twice', () async {
      final lookups = <int>[];
      storage(oldFolder: 'missing', copied: {}, lookups: lookups);
      final song = picked(
        'gone',
        'Gone.flac',
      ).copyWith(filePath: newUri('Gone.flac'), downloadTreeUri: newTree);
      final history = InspectionHistory([song]);
      expect(await run(history), (relinked: 0, missing: 1));
      expect(lookups, [1]);
    });

    test('preview leaves a moved download unchanged until cleanup', () async {
      storage(oldFolder: 'missing', copied: {'Copied.opus'});
      final song = picked('copied', 'Copied.opus');
      final history = InspectionHistory([song]);
      final container = history.open(safFolders: true);
      final downloads = container.read(downloadHistoryProvider.notifier);
      expect(await downloads.findOrphanedDownloads(), isEmpty);
      expect(history.rows['copied'], same(song));
      expect(history.writes, 0);
      expect(await downloads.cleanupOrphanedDownloads(), 0);
      final current = container.read(downloadHistoryProvider).items.single;
      expect(current.filePath, newUri('Copied.opus'));
      expect(current.downloadTreeUri, newTree);
      expect(history.rows['copied']!.downloadTreeUri, newTree);
      expect(history.writes, 1);
    });

    test(
      'moved files share folder lookups without full history reads',
      () async {
        final names = {for (var i = 0; i < 35; i++) 'Song$i.opus'};
        final lookups = <int>[];
        final checks = <int>[];
        storage(
          oldFolder: 'missing',
          copied: names,
          lookups: lookups,
          checks: checks,
        );
        final history = InspectionHistory([
          for (final name in names) picked(name, name),
        ]);
        expect(await run(history), (relinked: 35, missing: 0));
        expect(lookups, [16, 16, 3]);
        expect(checks, [32, 32, 6]);
        expect(history.readSizes, isEmpty);
        expect(history.writes, 1);
        for (final name in names) {
          expect(history.rows[name]!.filePath, newUri(name));
        }
      },
    );

    test(
      'uncertain copies and originals that reappear stay in history',
      () async {
        final names = {
          'Unreadable.opus',
          'Returned.opus',
          'MissingUri.opus',
          'Moved.opus',
        };
        storage(
          oldFolder: 'missing',
          copied: names,
          unknown: {'Unreadable.opus'},
          returned: {'Returned.opus'},
          incomplete: {'MissingUri.opus'},
        );
        final history = InspectionHistory([
          for (final name in names) picked(name, name),
        ]);
        final downloads = history
            .open(safFolders: true)
            .read(downloadHistoryProvider.notifier);
        expect(await downloads.findOrphanedDownloads(), isEmpty);
        expect(await downloads.cleanupOrphanedDownloads(), 0);
        for (final name in names) {
          expect(
            history.rows[name]!.filePath,
            name == 'Moved.opus' ? newUri(name) : oldUri(name),
          );
        }
      },
    );

    test('are relinked when their old storage is gone', () async {
      storage(oldFolder: 'unknown', copied: {'Copied.opus'});
      final history = InspectionHistory([
        picked('copied', 'Copied.opus'),
        picked('left', 'Left Behind.opus'),
      ]);

      final result = await run(history);

      expect(result, (relinked: 1, missing: 1));
      expect(history.rows['copied']!.filePath, newUri('Copied.opus'));
      expect(history.rows['left']!.filePath, oldUri('Left Behind.opus'));
      expect(history.rows.keys, {'copied', 'left'});
    });

    test('are relinked when their old folder no longer has them', () async {
      storage(oldFolder: 'missing', copied: {'Copied.opus'});
      final history = InspectionHistory([picked('copied', 'Copied.opus')]);

      expect(await run(history), (relinked: 1, missing: 0));
      expect(history.rows['copied']!.filePath, newUri('Copied.opus'));
    });

    for (final (folder, name) in [
      ('Music/Old/', '100% Song.opus'),
      ('Music/Old/', 'Part 1:100% Song.opus'),
      ('', 'Part 2:100% Song.opus'),
    ]) {
      test('are found by the name in their address ($name)', () async {
        storage(oldFolder: 'missing', copied: {name, '100% Song.opus'});
        final history = InspectionHistory([
          DownloadHistoryItem(
            id: 'unnamed',
            trackName: 'Song',
            artistName: 'Artist',
            albumName: 'Album',
            filePath:
                '$newTree/document/phone%3A${Uri.encodeComponent('$folder$name')}',
            service: 'example',
            downloadedAt: DateTime.utc(2026, 1, 1),
            storageMode: 'saf',
            downloadTreeUri: newTree,
          ),
        ]);

        expect(await run(history), (relinked: 1, missing: 0));
        expect(history.rows['unnamed']!.filePath, newUri(name));
      });
    }
  });

  test('reports nothing when every download is in place', () async {
    final present = p.join(newFolder, 'Song.flac');
    await file(present);

    final history = InspectionHistory([_download('present', present)]);
    expect(await run(history), (relinked: 0, missing: 0));
    expect(history.rows['present']!.filePath, present);
  });
}
