import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:mornye/services/auto_backup.dart';

/// A folder held in memory.
class _MemoryFolder implements AutoBackupFolder {
  _MemoryFolder(Iterable<String> names) : files = {...names};

  final Set<String> files;
  bool unreachable = false;

  @override
  Future<List<String>> listNames() async {
    if (unreachable) throw const AutoBackupFolderUnavailable('gone');
    return files.toList();
  }

  @override
  Future<void> put(File source, String name) async => files.add(name);

  @override
  Future<void> delete(String name) async => files.remove(name);
}

void main() {
  group('file names', () {
    test('name the time to the minute and sort in time order', () {
      expect(
        autoBackupFileName(DateTime(2026, 12, 9, 8, 5)),
        'Mornye-auto-2026-12-09-0805.sflb',
      );
      expect(isAutoBackupFileName('Mornye-auto-2026-12-09-0805.sflb'), isTrue);
    });

    test('anything else in the folder is not ours', () {
      for (final name in [
        'Mornye-auto-2026-12-09-0805.sflb.part',
        'Mornye-auto-2026-12-09-0805 (1).sflb',
        'mornye-auto-2026-12-09-0805.sflb',
        'Mornye-auto-2026-12-09.sflb',
        'mornye_backup_20261209_080500.sflb',
        'Mornye-auto-2026-12-09-0805.zip',
        'notes.txt',
      ]) {
        expect(isAutoBackupFileName(name), isFalse, reason: name);
      }
    });
  });

  test('rotation deletes only our oldest files beyond the newest three', () {
    final names = [
      'Mornye-auto-2026-12-05-0900.sflb',
      'notes.txt',
      'Mornye-auto-2026-12-08-0900.sflb',
      'Mornye-auto-2026-12-01-0900.sflb',
      'Mornye-auto-2026-12-07-0900.sflb',
      'Mornye-auto-2026-11-30-0900.sflb (1)',
      'mornye_backup_20261101_090000.sflb',
      'Mornye-auto-2026-12-06-0900.sflb',
    ];
    expect(autoBackupsToDelete(names), [
      'Mornye-auto-2026-12-01-0900.sflb',
      'Mornye-auto-2026-12-05-0900.sflb',
    ]);
    expect(autoBackupsToDelete(names.take(3)), isEmpty);
  });

  group('due', () {
    final now = DateTime(2026, 12, 9, 8);

    test('the first backup is due at once', () {
      expect(autoBackupDue(frequency: autoBackupDaily, now: now), isTrue);
    });

    test('daily once the calendar day changed', () {
      bool due(DateTime last) => autoBackupDue(
        frequency: autoBackupDaily,
        now: now,
        lastSuccess: last,
        lastAttempt: last,
      );
      expect(due(DateTime(2026, 12, 9, 0, 1)), isFalse);
      expect(due(DateTime(2026, 12, 8, 23, 59)), isTrue);
    });

    test('weekly after seven days', () {
      bool due(DateTime last) => autoBackupDue(
        frequency: autoBackupWeekly,
        now: now,
        lastSuccess: last,
        lastAttempt: last,
      );
      expect(due(DateTime(2026, 12, 3, 22)), isFalse);
      expect(due(DateTime(2026, 12, 2, 9)), isTrue);
    });

    test('a failure waits an hour before trying again', () {
      final success = DateTime(2026, 12, 1);
      bool due(Duration since) => autoBackupDue(
        frequency: autoBackupDaily,
        now: now,
        lastSuccess: success,
        lastAttempt: now.subtract(since),
      );
      expect(due(const Duration(minutes: 10)), isFalse);
      expect(due(const Duration(hours: 1)), isTrue);
    });

    test('a clock set back does not hold backups off', () {
      final future = DateTime(2027, 1, 1);
      expect(
        autoBackupDue(
          frequency: autoBackupWeekly,
          now: now,
          lastSuccess: future,
          lastAttempt: future,
        ),
        isTrue,
      );
    });
  });

  group('runner', () {
    late Directory root;
    late AutoBackupStatus status;
    var writes = 0;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('auto-backup-');
      status = const AutoBackupStatus();
      writes = 0;
    });
    tearDown(() => root.delete(recursive: true));

    AutoBackupRunner runner({
      required DateTime now,
      AutoBackupFolder? folder,
      bool enabled = true,
      String path = '',
    }) => AutoBackupRunner(
      settings: () => (
        enabled: enabled,
        frequency: autoBackupDaily,
        folder: path.isEmpty ? 'folder' : path,
        bookmark: '',
      ),
      writeBackup: (output) async {
        writes++;
        return File(p.join(output.path, 'backup.sflb')).writeAsString('zip');
      },
      loadStatus: () async => status,
      saveStatus: (next) async => status = next,
      openFolder: folder == null
          ? null
          : <T>(
              AutoBackupSettings settings,
              Future<T> Function(AutoBackupFolder folder) body,
            ) => body(folder),
      temporaryDirectory: () => root.createTemp('staging-'),
      clock: () => now,
    );

    test('saves into a folder, keeps three and leaves other files', () async {
      final folder = Directory(p.join(root.path, 'backups'))..createSync();
      for (final name in [
        'Mornye-auto-2026-12-06-0900.sflb',
        'Mornye-auto-2026-12-07-0900.sflb',
        'Mornye-auto-2026-12-08-0900.sflb',
        'Mornye-auto-2026-12-08-0900.sflb.part',
        'family photos.zip',
      ]) {
        File(p.join(folder.path, name)).writeAsStringSync('x');
      }
      final now = DateTime(2026, 12, 9, 7, 30);
      await runner(now: now, path: folder.path).check();
      final names =
          folder.listSync().map((entry) => p.basename(entry.path)).toList()
            ..sort();
      expect(names, [
        'Mornye-auto-2026-12-07-0900.sflb',
        'Mornye-auto-2026-12-08-0900.sflb',
        'Mornye-auto-2026-12-08-0900.sflb.part',
        'Mornye-auto-2026-12-09-0730.sflb',
        'family photos.zip',
      ]);
      expect(
        File(
          p.join(folder.path, 'Mornye-auto-2026-12-09-0730.sflb'),
        ).readAsStringSync(),
        'zip',
      );
      expect(status.lastSuccess, now);
      expect(status.error, isNull);
      expect(status.running, isFalse);
      // The staging copy is gone.
      expect(root.listSync().whereType<Directory>().length, 1);
    });

    test('runs only when due and enabled', () async {
      final folder = _MemoryFolder(const []);
      final now = DateTime(2026, 12, 9, 7);
      status = AutoBackupStatus(lastSuccess: now, lastAttempt: now);
      await runner(now: now, folder: folder).check();
      await runner(
        now: now.add(const Duration(days: 1)),
        folder: folder,
        enabled: false,
      ).check();
      expect(writes, 0);
      await runner(
        now: now.add(const Duration(days: 1)),
        folder: folder,
      ).check();
      expect(writes, 1);
      expect(folder.files, ['Mornye-auto-2026-12-10-0700.sflb']);
    });

    test('a lost folder is recorded and the last success kept', () async {
      final folder = _MemoryFolder(const [])..unreachable = true;
      final last = DateTime(2026, 12, 1);
      status = AutoBackupStatus(lastSuccess: last, lastAttempt: last);
      final now = DateTime(2026, 12, 9, 7);
      await runner(now: now, folder: folder).check();
      expect(status.error, AutoBackupStatus.folderUnavailable);
      expect(status.lastSuccess, last);
      expect(status.lastAttempt, now);
      // Within the hour it is not tried again.
      folder.unreachable = false;
      await runner(
        now: now.add(const Duration(minutes: 5)),
        folder: folder,
      ).check();
      expect(folder.files, isEmpty);
    });

    test('a run in progress is joined, not repeated', () async {
      final folder = _MemoryFolder(const []);
      final shared = runner(now: DateTime(2026, 12, 9, 7), folder: folder);
      await Future.wait([shared.check(), shared.check()]);
      expect(writes, 1);
    });
  });
}
