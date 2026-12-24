import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/utils/file_access.dart';

import 'support/inspection_history.dart';

DownloadHistoryItem _download(String id, String path) => DownloadHistoryItem(
  id: id,
  trackName: 'Song $id',
  artistName: 'Artist',
  albumName: 'Album',
  filePath: path,
  service: 'test',
  downloadedAt: DateTime.utc(2026),
);

/// A path on a drive that is not plugged in: nothing of it exists below the
/// filesystem root.
String _unpluggedPath(String name) => p.join(
  p.rootPrefix(Directory.systemTemp.path),
  'mornye-unplugged-$pid',
  'Album',
  name,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  test('only a final numeric CUE suffix identifies a virtual track', () {
    for (final path in ['song.flac', 'Song #track01.flac', '音楽.cue#track']) {
      expect(isCueVirtualPath(path), isFalse);
      expect(stripCueTrackSuffix(path), path);
      expect(cueTrackNumber(path), isNull);
      final virtual = '$path#track002';
      expect(isCueVirtualPath(virtual), isTrue);
      expect(stripCueTrackSuffix(virtual), path);
      expect(cueTrackNumber(virtual), 2);
    }
  });

  group('mount containers', () {
    test('posix folders that hold drives, cards and shares', () {
      for (final path in [
        '/',
        '/Volumes',
        '/media',
        '/media/user',
        '/run/media/user',
        '/mnt',
        '/mnt/nas',
        '/storage',
        '/storage/emulated',
      ]) {
        expect(isStorageMountContainer(path, context: p.posix), isTrue);
      }
      for (final path in [
        '/Users/me/Music',
        '/Volumes/Drive',
        '/media/user/Drive',
        '/run/media/user/Drive',
        '/mnt/nas/Music',
        '/storage/emulated/0',
        '/storage/1234-ABCD',
        '/home/me',
      ]) {
        expect(isStorageMountContainer(path, context: p.posix), isFalse);
      }
    });

    test('windows drive and share roots', () {
      for (final path in [r'C:\', r'E:\', r'\\server\share']) {
        expect(isStorageMountContainer(path, context: p.windows), isTrue);
      }
      for (final path in [r'C:\Users', r'E:\Music', r'\\server\share\Music']) {
        expect(isStorageMountContainer(path, context: p.windows), isFalse);
      }
    });
  });

  group('stored file state', () {
    late Directory root;
    late Directory album;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('stored_file_state_');
      album = await Directory(
        p.join(root.path, 'Artist', 'Album'),
      ).create(recursive: true);
    });

    tearDown(() => root.delete(recursive: true));

    test(
      'cleanup rechecks just the affected rows in bounded batches',
      () async {
        final kept = await File(p.join(album.path, 'kept.flac')).create();
        final db = InspectionHistory([
          for (var i = 0; i < 256; i++) _download('kept$i', kept.path),
          for (var i = 0; i < 515; i++)
            _download('gone$i', p.join(album.path, 'gone$i')),
        ]);
        final notifier = db.open().read(downloadHistoryProvider.notifier);
        final missing = await notifier.findOrphanedDownloads();
        expect(missing.map((item) => item.id).toSet(), {
          for (var i = 0; i < 515; i++) 'gone$i',
        });
        expect(db.rows, hasLength(771));
        expect(db.writes, 0);
        expect(db.offsets, [0, 256, 512, 768]);
        expect(db.readSizes, [256, 256, 3]);
        db.offsets.clear();
        db.readSizes.clear();
        expect(await notifier.cleanupOrphanedDownloads(), 515);
        expect(db.rows, hasLength(256));
        expect(db.writes, 1);
        expect(db.offsets, [0, 256, 512, 768]);
        expect(db.readSizes, isEmpty);
      },
    );

    test('a file that is there, and a CUE track of it, are present', () async {
      final file = await File(p.join(album.path, '01.flac')).writeAsString('');
      expect(await storedFileState(file.path), isTrue);
      expect(await storedFileState('${file.path}#track01'), isTrue);
    });

    test('a file gone from its folder or with its folder is absent', () async {
      expect(await storedFileState(p.join(album.path, '02.flac')), isFalse);
      final goneAlbum = p.join(root.path, 'Artist', 'Gone', '01.flac');
      expect(await storedFileState(goneAlbum), isFalse);
      expect((await fileExistenceByPath([goneAlbum]))[goneAlbum], isFalse);
    });

    test('a file on storage that is not there cannot be told', () async {
      final unplugged = _unpluggedPath('01.flac');
      expect(await storedFileState(unplugged), isNull);
      expect((await fileExistenceByPath([unplugged]))[unplugged], isNull);
      expect(await storedFileState('network://share/Song.flac'), isNull);
      expect(await storedFileState(''), isNull);
    });
  });

  test(
    'orphan cleanup removes deleted downloads and keeps those on missing storage',
    () async {
      final root = await Directory.systemTemp.createTemp('orphan_storage_');
      addTearDown(() => root.delete(recursive: true));
      final album = await Directory(
        p.join(root.path, 'Artist', 'Album'),
      ).create(recursive: true);
      final kept = await File(
        p.join(album.path, '01 Kept.flac'),
      ).writeAsString('');
      final db = InspectionHistory([
        _download('kept', kept.path),
        _download('deleted', p.join(album.path, '02 Deleted.flac')),
        _download(
          'folder',
          p.join(root.path, 'Artist', 'Removed Album', '01.flac'),
        ),
        _download('unplugged', _unpluggedPath('01 Song.flac')),
      ]);
      final container = db.open();

      final removed = await container
          .read(downloadHistoryProvider.notifier)
          .cleanupOrphanedDownloads();

      expect(removed, 2);
      expect(db.rows.keys, unorderedEquals(['kept', 'unplugged']));
      expect(
        container.read(downloadHistoryProvider).items.map((item) => item.id),
        unorderedEquals(['kept', 'unplugged']),
      );
    },
  );
}
