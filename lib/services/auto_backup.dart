import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:mornye/services/backup_service.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/utils/file_access.dart';
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('AutoBackup');

/// How many automatic backups a folder keeps; older ones are deleted.
const autoBackupKeep = 3;

/// How long a failed automatic backup waits before it is tried again.
const autoBackupRetryDelay = Duration(hours: 1);

/// The values of the `autoBackupFrequency` setting.
const autoBackupDaily = 'daily';
const autoBackupWeekly = 'weekly';

final _autoBackupName = RegExp(
  r'^Mornye-auto-\d{4}-\d{2}-\d{2}-\d{4}\.' +
      BackupService.fileExtension +
      r'$',
);

String _two(int value) => value.toString().padLeft(2, '0');

/// The file name of an automatic backup made at [time], such as
/// `Mornye-auto-2026-12-09-0815.sflb`. Names sort in time order.
String autoBackupFileName(DateTime time) =>
    'Mornye-auto-${time.year.toString().padLeft(4, '0')}-${_two(time.month)}-'
    '${_two(time.day)}-${_two(time.hour)}${_two(time.minute)}.'
    '${BackupService.fileExtension}';

/// Whether [name] is an automatic backup's file name. Only these files are
/// ever deleted from the folder.
bool isAutoBackupFileName(String name) => _autoBackupName.hasMatch(name);

/// The automatic backups among [names] beyond the newest [keep], oldest
/// first. Every other file is left out.
List<String> autoBackupsToDelete(
  Iterable<String> names, {
  int keep = autoBackupKeep,
}) {
  final ours = names.where(isAutoBackupFileName).toSet().toList()..sort();
  if (ours.length <= keep) return const [];
  return ours.sublist(0, ours.length - keep);
}

/// Whether an automatic backup is due at [now]: daily once the calendar day
/// changed since [lastSuccess], weekly after seven days. A failed attempt
/// after the last success waits [autoBackupRetryDelay].
bool autoBackupDue({
  required String frequency,
  required DateTime now,
  DateTime? lastSuccess,
  DateTime? lastAttempt,
}) {
  if (lastAttempt != null &&
      (lastSuccess == null || lastAttempt.isAfter(lastSuccess)) &&
      !now.isBefore(lastAttempt) &&
      now.difference(lastAttempt) < autoBackupRetryDelay) {
    return false;
  }
  if (lastSuccess == null) return true;
  // Calendar days from local dates; UTC midnights avoid daylight saving gaps.
  final days = DateTime.utc(now.year, now.month, now.day)
      .difference(
        DateTime.utc(lastSuccess.year, lastSuccess.month, lastSuccess.day),
      )
      .inDays;
  // A clock set back makes the last backup look newer than now.
  if (days < 0) return true;
  return days >= (frequency == autoBackupWeekly ? 7 : 1);
}

/// The folder could not be opened, listed or written: moved, deleted, or
/// its access grant lost.
class AutoBackupFolderUnavailable implements Exception {
  const AutoBackupFolderUnavailable([this.detail = '']);

  final String detail;

  @override
  String toString() => 'Backup folder unavailable: $detail';
}

/// A folder outside the app that keeps automatic backups.
abstract interface class AutoBackupFolder {
  /// The names of the files directly in the folder.
  Future<List<String>> listNames();

  /// Copies [source] into the folder as [name].
  Future<void> put(File source, String name);

  /// Deletes the file [name], as listed by [listNames].
  Future<void> delete(String name);
}

/// A folder by its path, on a computer or behind an iOS folder grant.
class DirectoryBackupFolder implements AutoBackupFolder {
  DirectoryBackupFolder(this.path);

  final String path;

  @override
  Future<List<String>> listNames() async {
    final directory = Directory(path);
    if (!await directory.exists()) throw AutoBackupFolderUnavailable(path);
    return [
      await for (final entry in directory.list(followLinks: false))
        if (entry is File) p.basename(entry.path),
    ];
  }

  @override
  Future<void> put(File source, String name) async {
    // A partial copy never carries a backup's name.
    final part = File(p.join(path, '$name.part'));
    try {
      await source.copy(part.path);
      await part.rename(p.join(path, name));
    } finally {
      await deleteFileQuietly(part);
    }
  }

  @override
  Future<void> delete(String name) async {
    final file = File(p.join(path, name));
    if (await file.exists()) await file.delete();
  }
}

/// An Android storage tree picked with persisted access.
class SafBackupFolder implements AutoBackupFolder {
  SafBackupFolder(this.treeUri);

  final String treeUri;
  final _uris = <String, String>{};

  @override
  Future<List<String>> listNames() async {
    final entries = await PlatformBridge.listSafFolder(
      PlatformBridge.safFolderDocumentUri(treeUri),
    );
    if (entries == null) throw AutoBackupFolderUnavailable(treeUri);
    _uris
      ..clear()
      ..addEntries([
        for (final entry in entries)
          if (!entry.folder) MapEntry(entry.name, entry.uri),
      ]);
    return _uris.keys.toList();
  }

  @override
  Future<void> put(File source, String name) async {
    final uri = await PlatformBridge.createSafFileFromPath(
      treeUri: treeUri,
      relativeDir: '',
      fileName: name,
      mimeType: 'application/octet-stream',
      srcPath: source.path,
    );
    if (uri == null || uri.isEmpty) throw AutoBackupFolderUnavailable(treeUri);
  }

  @override
  Future<void> delete(String name) async {
    final uri = _uris[name];
    if (uri != null) await PlatformBridge.safDelete(uri);
  }
}

/// What an automatic backup needs from the settings.
typedef AutoBackupSettings = ({
  bool enabled,
  String frequency,
  String folder,
  String bookmark,
});

/// The outcome of the automatic backups so far.
class AutoBackupStatus {
  const AutoBackupStatus({
    this.lastSuccess,
    this.lastAttempt,
    this.error,
    this.running = false,
  });

  final DateTime? lastSuccess;
  final DateTime? lastAttempt;

  /// Why the last attempt failed; null after a success.
  final String? error;
  final bool running;

  /// [error] when the folder itself could not be reached.
  static const folderUnavailable = 'folder_unavailable';

  AutoBackupStatus copyWith({bool? running}) => AutoBackupStatus(
    lastSuccess: lastSuccess,
    lastAttempt: lastAttempt,
    error: error,
    running: running ?? this.running,
  );
}

/// Opens [settings]' folder for [body]: a storage tree, an iOS folder grant
/// held for the duration, or a plain path.
Future<T> withAutoBackupFolder<T>(
  AutoBackupSettings settings,
  Future<T> Function(AutoBackupFolder folder) body,
) async {
  if (isContentUri(settings.folder)) {
    return body(SafBackupFolder(settings.folder));
  }
  if (Platform.isIOS && settings.bookmark.isNotEmpty) {
    final access = await PlatformBridge.startAccessingIosBookmark(
      settings.bookmark,
    );
    if (access == null) throw const AutoBackupFolderUnavailable();
    try {
      return await body(DirectoryBackupFolder(access.path));
    } finally {
      await PlatformBridge.stopAccessingIosBookmark(access);
    }
  }
  return body(DirectoryBackupFolder(settings.folder));
}

/// Saves a backup to the chosen folder when one is due, after startup and
/// on returning to the foreground, like the podcast refresh.
class AutoBackupRunner {
  AutoBackupRunner({
    required AutoBackupSettings Function() settings,
    required Future<File> Function(Directory output) writeBackup,
    required Future<AutoBackupStatus> Function() loadStatus,
    required Future<void> Function(AutoBackupStatus status) saveStatus,
    Future<T> Function<T>(
      AutoBackupSettings settings,
      Future<T> Function(AutoBackupFolder folder) body,
    )?
    openFolder,
    Future<Directory> Function()? temporaryDirectory,
    DateTime Function()? clock,
  }) : _settings = settings,
       _writeBackup = writeBackup,
       _loadStatus = loadStatus,
       _saveStatus = saveStatus,
       _openFolder = openFolder ?? withAutoBackupFolder,
       _temporaryDirectory =
           temporaryDirectory ?? (() => Directory.systemTemp.createTemp()),
       _clock = clock ?? DateTime.now;

  final AutoBackupSettings Function() _settings;
  final Future<File> Function(Directory output) _writeBackup;
  final Future<AutoBackupStatus> Function() _loadStatus;
  final Future<void> Function(AutoBackupStatus status) _saveStatus;
  final Future<T> Function<T>(
    AutoBackupSettings settings,
    Future<T> Function(AutoBackupFolder folder) body,
  )
  _openFolder;
  final Future<Directory> Function() _temporaryDirectory;
  final DateTime Function() _clock;

  Future<void>? _running;

  /// Runs a due backup; a run already going is joined, not repeated.
  Future<void> check() {
    final running = _running;
    if (running != null) return running;
    return _running = _run()
        .catchError((Object error) => _log.w('Automatic backup: $error'))
        .whenComplete(() => _running = null);
  }

  Future<void> _run() async {
    final settings = _settings();
    if (!settings.enabled || settings.folder.isEmpty) return;
    final before = await _loadStatus();
    final started = _clock();
    if (!autoBackupDue(
      frequency: settings.frequency,
      now: started,
      lastSuccess: before.lastSuccess,
      lastAttempt: before.lastAttempt,
    )) {
      return;
    }
    await _saveStatus(
      AutoBackupStatus(
        lastSuccess: before.lastSuccess,
        lastAttempt: before.lastAttempt,
        error: before.error,
        running: true,
      ),
    );
    Directory? staging;
    try {
      staging = await _temporaryDirectory();
      final file = await _writeBackup(staging);
      await _openFolder(settings, (folder) async {
        // Listing first proves the folder is reachable before writing.
        await folder.listNames();
        await folder.put(file, autoBackupFileName(started));
        for (final old in autoBackupsToDelete(await folder.listNames())) {
          await folder.delete(old);
        }
      });
      await _saveStatus(
        AutoBackupStatus(lastSuccess: started, lastAttempt: started),
      );
      _log.i('Automatic backup saved');
    } catch (error, stack) {
      if (error is AutoBackupFolderUnavailable) {
        _log.w('Automatic backup failed: $error');
      } else {
        _log.e('Automatic backup failed: $error', error, stack);
      }
      await _saveStatus(
        AutoBackupStatus(
          lastSuccess: before.lastSuccess,
          lastAttempt: started,
          error: error is AutoBackupFolderUnavailable
              ? AutoBackupStatus.folderUnavailable
              : '$error',
        ),
      );
    } finally {
      try {
        if (staging != null && await staging.exists()) {
          await staging.delete(recursive: true);
        }
      } catch (_) {}
    }
  }
}
