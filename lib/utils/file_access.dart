import 'dart:io';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, visibleForTesting;
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/services/network_storage_service.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/source_deletion_events.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/ios_container_paths.dart';
import 'package:mornye/utils/mime_utils.dart';

/// Returns whether [path] is an absolute local filesystem path (POSIX `/...`
/// or Windows drive/UNC path, excluding root-relative `\...` paths).
bool isAbsoluteLocalPath(String path) {
  final trimmed = path.trim();
  if (trimmed.isEmpty) return false;
  if (trimmed.startsWith('/')) return true;
  return p.windows.isAbsolute(trimmed) && !p.windows.isRootRelative(trimmed);
}

/// Whether the queue should run its iOS output-directory path-shape check
/// (which can replace [outputDir] with the default Documents folder when the
/// path looks like iCloud Drive or an invalid container path).
///
/// A security-scoped bookmark is the source of truth for a folder picked
/// from Files: its persisted path may legitimately contain substrings that
/// look like iCloud Drive, or fail the structural writable-path check, even
/// though the bookmark itself grants real write access. Running the
/// path-shape check anyway would reset - and via setDownloadDirectory,
/// permanently drop - a perfectly valid bookmarked folder. When a bookmark
/// is present, the queue's later bookmark-resolution step is authoritative
/// instead.
bool shouldValidateIosOutputDir({
  required bool isIOS,
  required bool isSafMode,
  required String outputDir,
  required String downloadDirectoryBookmark,
}) {
  return isIOS &&
      !isSafMode &&
      outputDir.isNotEmpty &&
      downloadDirectoryBookmark.isEmpty;
}

/// Regular expression to detect iOS app container paths.
/// Matches paths like /var/mobile/Containers/Data/Application/{UUID}
/// or /private/var/mobile/Containers/Data/Application/{UUID}
final _iosContainerRootPattern = RegExp(
  r'^(/private)?/var/mobile/Containers/Data/Application/[A-F0-9\-]+/?$',
  caseSensitive: false,
);
final _iosContainerPathWithoutLeadingSlashPattern = RegExp(
  r'^(private/)?var/mobile/Containers/Data/Application/[A-F0-9\-]+/.+',
  caseSensitive: false,
);
final _iosLegacyRelativeDocumentsPattern = RegExp(
  r'^Data/Application/[A-F0-9\-]+/Documents(?:/(.*))?$',
  caseSensitive: false,
);
final _iosNestedLegacyDocumentsPattern = RegExp(
  r'/Documents/Data/Application/[A-F0-9\-]+/Documents(?:/(.*))?$',
  caseSensitive: false,
);

String _normalizeRecoveredIosSuffix(String suffix) {
  final trimmed = suffix.trim();
  if (trimmed.isEmpty) return '';
  return trimmed.startsWith('/') ? trimmed.substring(1) : trimmed;
}

String _joinRecoveredIosPath(String documentsPath, String suffix) {
  final normalizedSuffix = _normalizeRecoveredIosSuffix(suffix);
  if (normalizedSuffix.isEmpty) return documentsPath;
  return '$documentsPath/$normalizedSuffix';
}

/// Checks if a path is a valid writable directory on iOS.
/// Returns false if:
/// - The path is the app container root (not writable)
/// - The path is an iCloud Drive path (not accessible by the backend)
/// - The path is outside the app sandbox
bool isValidIosWritablePath(String path) {
  if (!Platform.isIOS) return true;
  if (path.isEmpty) return false;
  if (!path.startsWith('/')) return false;

  if (_iosContainerRootPattern.hasMatch(path)) {
    return false;
  }

  if (path.contains('Mobile Documents') ||
      path.contains('CloudDocs') ||
      path.contains('com~apple~CloudDocs')) {
    return false;
  }

  if (_iosNestedLegacyDocumentsPattern.hasMatch(path)) {
    return false;
  }

  final containerPattern = RegExp(
    r'/var/mobile/Containers/Data/Application/[A-F0-9\-]+',
    caseSensitive: false,
  );
  final match = containerPattern.firstMatch(path);
  if (match != null) {
    final remainingPath = path.substring(match.end);
    if (remainingPath.isEmpty || remainingPath == '/') {
      return false;
    }
  }

  return true;
}

/// Validates and potentially corrects an iOS path.
/// Returns a valid Documents subdirectory path if the input is invalid.
Future<String> validateOrFixIosPath(
  String path, {
  String subfolder = 'Mornye',
}) async {
  if (!Platform.isIOS) return path;

  final docDir = await getApplicationDocumentsDirectory();
  final trimmed = rebaseIosSandboxPath(path.trim(), docDir.path);

  final nestedLegacyMatch = _iosNestedLegacyDocumentsPattern.firstMatch(
    trimmed,
  );
  if (nestedLegacyMatch != null) {
    return _joinRecoveredIosPath(docDir.path, nestedLegacyMatch.group(1) ?? '');
  }

  if (isValidIosWritablePath(trimmed)) {
    return trimmed;
  }

  final candidates = <String>[];

  if (trimmed.isNotEmpty) {
    candidates.add(trimmed);
  }

  if (_iosContainerPathWithoutLeadingSlashPattern.hasMatch(trimmed)) {
    candidates.add('/$trimmed');
  }

  final legacyRelativeMatch = _iosLegacyRelativeDocumentsPattern.firstMatch(
    trimmed,
  );
  if (legacyRelativeMatch != null) {
    candidates.add(
      _joinRecoveredIosPath(docDir.path, legacyRelativeMatch.group(1) ?? ''),
    );
  }

  if (!trimmed.startsWith('/')) {
    final documentsMarker = 'Documents/';
    final index = trimmed.indexOf(documentsMarker);
    if (index >= 0) {
      final suffix = trimmed.substring(index + documentsMarker.length).trim();
      candidates.add(_joinRecoveredIosPath(docDir.path, suffix));
    }
  }

  for (final candidate in candidates) {
    if (isValidIosWritablePath(candidate)) {
      return candidate;
    }
  }

  final musicDir = Directory('${docDir.path}/$subfolder');
  if (!await musicDir.exists()) {
    await musicDir.create(recursive: true);
  }
  return musicDir.path;
}

/// Why a folder picked on iOS cannot be used.
enum IosFolderProblem {
  notAFolder,
  iCloudDrive,
  appFolder;

  String message(AppLocalizations l10n) => switch (this) {
    notAFolder => l10n.errorInvalidFolderSelected,
    iCloudDrive => l10n.setupIcloudNotSupported,
    appFolder => l10n.setupAppFolderNotAllowed,
  };
}

/// What is wrong with an iOS path, or null when it can be used.
/// A bookmark supplied by the native picker grants access independently of
/// the folder's path shape. Actual access is checked when resolving that grant.
IosFolderProblem? validateIosPath(String path, {String bookmark = ''}) {
  if (!path.startsWith('/')) return IosFolderProblem.notAFolder;

  if (bookmark.trim().isNotEmpty) return null;

  if (_iosContainerRootPattern.hasMatch(path)) {
    return IosFolderProblem.appFolder;
  }

  if (path.contains('Mobile Documents') ||
      path.contains('CloudDocs') ||
      path.contains('com~apple~CloudDocs')) {
    return IosFolderProblem.iCloudDrive;
  }

  if (_iosNestedLegacyDocumentsPattern.hasMatch(path)) {
    return IosFolderProblem.appFolder;
  }

  final containerPattern = RegExp(
    r'/var/mobile/Containers/Data/Application/[A-F0-9\-]+',
    caseSensitive: false,
  );
  final match = containerPattern.firstMatch(path);
  if (match != null) {
    final remainingPath = path.substring(match.end);
    if (remainingPath.isEmpty || remainingPath == '/') {
      return IosFolderProblem.appFolder;
    }
  }

  return null;
}

class FileAccessStat {
  final int? size;
  final DateTime? modified;

  const FileAccessStat({this.size, this.modified});
}

/// Deletes [file] when it exists and swallows any error.
Future<void> deleteFileQuietly(File file) async {
  try {
    if (await file.exists()) await file.delete();
  } catch (_) {}
}

bool isContentUri(String? path) {
  return path != null && path.startsWith('content://');
}

bool isSameContentUri(String? first, String? second) {
  if (first == null || second == null) return false;
  if (first == second) return true;
  if (!isContentUri(first) || !isContentUri(second)) return false;

  String decode(String value) {
    try {
      return Uri.decodeFull(value);
    } catch (_) {
      return value;
    }
  }

  return decode(first) == decode(second);
}

/// Pattern matching CUE virtual path suffixes like #track01, #track12, etc.
final _cueTrackSuffix = RegExp(r'#track(\d+)$');

RegExpMatch? _cueSuffix(String path) =>
    path.contains('#') ? _cueTrackSuffix.firstMatch(path) : null;

const cueVirtualTrackRequiresSplitMessage =
    'This CUE track is virtual. Use Split into Tracks first.';

bool isCueVirtualPath(String? path) => path != null && _cueSuffix(path) != null;

/// Strip the #trackNN suffix from a CUE virtual path to get the base .cue path.
/// Returns the path unchanged if it's not a CUE virtual path.
String stripCueTrackSuffix(String path) {
  final match = _cueSuffix(path);
  return match == null ? path : path.substring(0, match.start);
}

/// The track number of a CUE virtual path, or null for any other path.
int? cueTrackNumber(String path) {
  final digits = _cueSuffix(path)?.group(1);
  return digits == null ? null : int.tryParse(digits);
}

Future<bool> fileExists(String? path) =>
    backingFileExists(stripCueTrackSuffix(path ?? ''));

/// Playback check for an already resolved path. Removing a second suffix
/// could change the name of the actual document during a batch fallback.
Future<bool> backingFileExists(String path) async {
  if (path.isEmpty) return false;
  // Network identities are resolved by the built-in player, not File.exists.
  if (path.startsWith('network://')) return true;
  if (isContentUri(path)) {
    // A phone's content URI can arrive with synced statistics; a computer has
    // no way to open one.
    if (isDesktopPlatform) return false;
    return PlatformBridge.safExists(path);
  }
  return File(path).exists();
}

/// Probe distinct document URIs. A missing answer is inconclusive, including
/// when a new playback request has superseded the remaining batches.
Future<Map<String, bool?>> safFileStates(
  List<String> saf, {
  bool Function()? isCancelled,
}) async {
  final results = <String, bool?>{};
  const batchSize = 64;
  for (var start = 0; start < saf.length; start += batchSize) {
    if (isCancelled?.call() == true) break;
    final end = start + batchSize < saf.length ? start + batchSize : saf.length;
    final batch = saf.sublist(start, end);
    try {
      results.addAll(await PlatformBridge.safExistsBatch(batch));
    } catch (_) {
      // Missing native method on an older build is also inconclusive.
    }
  }
  return results;
}

/// Bounded, tri-state checks for destructive library cleanup. Unknown results
/// retain their database rows. CUE tracks are checked against the backing file.
Future<Map<String, bool?>> fileExistenceByPath(List<String> paths) async {
  final realPaths = {for (final path in paths) path: stripCueTrackSuffix(path)};
  final unique = realPaths.values.toSet();
  final saf = unique.where(isContentUri).toList(growable: false);
  final results = saf.isEmpty ? <String, bool?>{} : await safFileStates(saf);
  // Offline network paths remain inconclusive during destructive cleanup.
  final local = unique
      .where((path) => !isContentUri(path) && !path.startsWith('network://'))
      .toList();
  const concurrency = 16;
  for (var start = 0; start < local.length; start += concurrency) {
    final end = start + concurrency < local.length
        ? start + concurrency
        : local.length;
    await Future.wait(
      local.sublist(start, end).map((path) async {
        results[path] = await _localFileState(path);
      }),
    );
  }
  return {for (final item in realPaths.entries) item.key: results[item.value]};
}

/// Whether a download's file is still on storage, for removing its History
/// row: false only when storage that can be read no longer holds it, null when
/// that cannot be told (a permission error, no media access, or a drive, card
/// or share that is not there now). CUE tracks are checked against the
/// backing file.
Future<bool?> storedFileState(String? path) async {
  if (path == null || path.isEmpty) return null;
  // Offline network paths remain inconclusive, as in [fileExistenceByPath].
  if (path.startsWith('network://')) return null;
  final realPath = stripCueTrackSuffix(path);
  if (isContentUri(realPath)) {
    // A computer cannot open a phone's content URI; see [fileExists].
    if (isDesktopPlatform) return false;
    // The single check also says "gone" for a folder that lost its grant.
    return (await safFileStates([realPath]))[realPath];
  }
  return _localFileState(realPath);
}

/// Android hides other apps' audio from an app without media access, so a
/// file missing from shared storage then proves nothing. The app's own
/// folder under `Android/data` stays readable either way.
bool _inAndroidSharedStorage(String path) =>
    defaultTargetPlatform == TargetPlatform.android &&
    (path.startsWith('/storage/') || path.startsWith('/sdcard/')) &&
    !path.contains('/Android/data/');

Future<bool>? _sharedStorageCheck;

/// Checks running side by side share one answer. A later one asks again, as
/// the user can grant access at any time.
Future<bool> _canReadAndroidSharedStorage() => _sharedStorageCheck ??=
    _hasMediaAccess().whenComplete(() => _sharedStorageCheck = null);

Future<bool> _hasMediaAccess() async {
  for (final permission in [
    Permission.audio,
    Permission.storage,
    Permission.manageExternalStorage,
  ]) {
    try {
      if (await permission.isGranted) return true;
    } catch (_) {
      // An unanswered check is no grant.
    }
  }
  return false;
}

Future<bool?> _localFileState(String path) async {
  if (path.isEmpty) return null;
  try {
    final stat = await File(path).stat();
    if (stat.type == FileSystemEntityType.notFound) {
      // Dart's stat also returns notFound for permission errors. Opening
      // exposes the OS error without reading the audio file's contents.
      final handle = await File(path).open();
      await handle.close();
    }
    return true;
  } on FileSystemException catch (error) {
    final code = error.osError?.errorCode;
    final absent = code == 2 || code == (Platform.isWindows ? 3 : 20);
    if (!absent) return null;
    if (_inAndroidSharedStorage(path) &&
        !await _canReadAndroidSharedStorage()) {
      return null;
    }
    return await _storageAvailableFor(path) ? false : null;
  } catch (_) {
    return null;
  }
}

/// Whether the storage that held [path] is there to be asked. An unplugged
/// drive, an ejected card or an unmounted share takes its whole folder tree
/// with it, and the files return when it does, so their absence alone is no
/// deletion. A deleted album or artist folder still leaves a parent folder on
/// the same storage, which keeps that removal conclusive.
Future<bool> _storageAvailableFor(String path) async {
  var directory = p.dirname(path);
  for (var depth = 0; depth < 64; depth++) {
    final FileSystemEntityType type;
    try {
      type = await FileSystemEntity.type(directory);
    } catch (_) {
      return false;
    }
    if (type == FileSystemEntityType.directory) {
      return !isStorageMountContainer(directory);
    }
    if (type != FileSystemEntityType.notFound) return false;
    final parent = p.dirname(directory);
    if (parent == directory) return false;
    directory = parent;
  }
  return false;
}

/// Folders that hold mounted drives, cards and shares rather than files of
/// their own: a filesystem root, a Windows drive or share root, `/Volumes` on
/// macOS, the `/media`, `/run/media` and `/mnt` mount points on Linux, and
/// `/storage` on Android. When one of these is the nearest folder left of a
/// file's path, the storage beneath it is gone, not the file.
@visibleForTesting
bool isStorageMountContainer(String directory, {p.Context? context}) {
  final path = context ?? p.context;
  final normalized = path.normalize(directory);
  if (path.rootPrefix(normalized) == normalized ||
      path.dirname(normalized) == normalized) {
    return true;
  }
  if (path.style == p.Style.windows) return false;
  return switch (path.split(normalized).skip(1).toList()) {
    ['Volumes'] ||
    ['media'] ||
    ['media', _] ||
    ['run', 'media'] ||
    ['run', 'media', _] ||
    ['mnt'] ||
    ['mnt', _] ||
    ['storage'] ||
    ['storage', 'emulated'] => true,
    _ => false,
  };
}

/// Whether [directory] is a folder the system or the user keeps for more
/// than one library: a mount container, a drive or volume, a folder right
/// inside one (such as Android's Music or Download), the home folder or a
/// folder right inside it. Cleanup never deletes these, even when empty.
bool isSharedTopFolder(String directory, {p.Context? context, String? home}) {
  final path = context ?? p.context;
  final normalized = path.normalize(directory);
  var current = normalized;
  for (var depth = 0; depth <= 2; depth++) {
    if (isStorageMountContainer(current, context: path)) return true;
    current = path.dirname(current);
  }
  final homeFolder = home ?? _homeFolder();
  if (homeFolder == null || homeFolder.isEmpty) return false;
  final normalizedHome = path.normalize(homeFolder);
  return path.equals(normalized, normalizedHome) ||
      path.isWithin(normalized, normalizedHome) ||
      path.equals(path.dirname(normalized), normalizedHome);
}

String? _homeFolder() =>
    Platform.environment[Platform.isWindows ? 'USERPROFILE' : 'HOME'];

/// Deletes [path] and reports whether the file is confirmed absent afterward.
///
/// SAF providers are allowed to reject a delete request by returning `false`.
/// Callers that also remove a Library row must only do so when this returns
/// `true`, otherwise the app would hide a file that still exists on storage.
/// A guarded delete requires a positive deletion result. Run its check after
/// releasing the local player, immediately before touching the file.
Future<bool> deleteFile(
  String? path, {
  SourceDeletionEvents? deletionEvents,
  NetworkStorageService? networkStorage,
  Future<bool> Function()? beforeDelete,
}) async {
  if (path == null || path.isEmpty) return false;
  if (path.startsWith('EXISTS:')) {
    path = path.substring(7).trim();
    if (path.isEmpty) return false;
  }
  // CUE virtual paths should NOT be deleted through this function —
  // deleting album.cue would remove ALL tracks. Callers should handle
  // CUE deletion specially (e.g. only delete when all tracks are removed).
  if (isCueVirtualPath(path)) return false;
  bool confirmedAbsent;
  try {
    if (path.startsWith('network://')) {
      if (beforeDelete != null && !await beforeDelete()) return false;
      confirmedAbsent = await (networkStorage ?? NetworkStorageService.instance)
          .deleteFile(path);
    } else if (isContentUri(path)) {
      if (beforeDelete != null && !await beforeDelete()) return false;
      final deleted = await PlatformBridge.safDelete(path);
      confirmedAbsent =
          deleted ||
          (beforeDelete == null && !await PlatformBridge.safExists(path));
    } else {
      final source = path;
      return await (deletionEvents ?? SourceDeletionEvents.instance).delete(
        source,
        () async {
          final file = File(source);
          if (beforeDelete != null) {
            if (!await beforeDelete()) return false;
            await file.delete();
          } else if (await file.exists()) {
            await file.delete();
          }
          return !await file.exists();
        },
      );
    }
  } catch (_) {
    return false;
  }
  if (confirmedAbsent) {
    await (deletionEvents ?? SourceDeletionEvents.instance).publish(path);
  }
  return confirmedAbsent;
}

Future<FileAccessStat?> fileStat(String? path) async {
  if (path == null || path.isEmpty) return null;
  if (path.startsWith('network://')) return const FileAccessStat();
  final realPath = stripCueTrackSuffix(path);
  if (isContentUri(realPath)) {
    final stat = await PlatformBridge.safStat(realPath);
    final exists = stat['exists'] as bool? ?? true;
    if (!exists) return null;
    return FileAccessStat(
      size: stat['size'] as int?,
      modified: stat['modified'] != null
          ? DateTime.fromMillisecondsSinceEpoch(stat['modified'] as int)
          : null,
    );
  }

  final stat = await FileStat.stat(realPath);
  if (stat.type == FileSystemEntityType.notFound) {
    // Dart stat hides every OS error behind notFound. A metadata-only lookup
    // exposes the errno without opening or copying audio on the normal path.
    try {
      return FileAccessStat(size: await File(realPath).length());
    } on FileSystemException catch (error) {
      final code = error.osError?.errorCode;
      if (code == 2 || code == (Platform.isWindows ? 3 : 20)) return null;
      rethrow;
    }
  }
  return FileAccessStat(size: stat.size, modified: stat.modified);
}

Future<void> openFile(String path, {NetworkStorageService? storage}) async {
  if (isCueVirtualPath(path)) {
    throw Exception(cueVirtualTrackRequiresSplitMessage);
  }

  final realPath = path.startsWith('network://')
      ? await (storage ?? NetworkStorageService.instance).resolve(path)
      : path;
  final uri = Uri.tryParse(realPath);
  if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https')) {
    if (!isDesktopPlatform && !Platform.isIOS) {
      await PlatformBridge.openContentUri(
        realPath,
        mimeType: audioMimeTypeForPath(uri.path),
      );
    } else if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      throw Exception('No application can open this audio stream');
    }
    return;
  }
  if (isContentUri(realPath)) {
    await PlatformBridge.openContentUri(realPath, mimeType: '');
    return;
  }
  if (isDesktopPlatform) {
    // open_filex has no desktop implementation; the OS opens file URIs with
    // the user's default application.
    if (!await launchUrl(Uri.file(realPath))) {
      throw Exception('No application can open $realPath');
    }
    return;
  }
  final mimeType = audioMimeTypeForPath(realPath);
  final result = await OpenFilex.open(realPath, type: mimeType);
  if (result.type != ResultType.done) {
    throw Exception(result.message);
  }
}
