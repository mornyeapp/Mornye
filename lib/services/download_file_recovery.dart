import 'dart:async';
import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/models/download_history.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/utils/file_access.dart';
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('DownloadFileRecovery');

/// Finds a moved download in the selected destination without moving files or
/// changing a valid old path. Folder structure and the complete filename must
/// match; an unrelated same-name file elsewhere in the tree is not a match.
class DownloadFileRecovery {
  DownloadFileRecovery({
    HistoryDatabase? history,
    Future<SharedPreferences> Function()? preferences,
    Future<bool> Function(String)? exists,
    Future<List<Map<String, dynamic>>> Function(List<Map<String, dynamic>>)?
    inspect,
  }) : _history = history ?? HistoryDatabase.instance,
       _preferences = preferences ?? SharedPreferences.getInstance,
       _exists = exists ?? fileExists,
       _inspect = inspect ?? PlatformBridge.inspectSafFiles;

  static final instance = DownloadFileRecovery();
  static const previousDirectoriesKey = 'download_previous_directories_v1';
  final HistoryDatabase _history;
  final Future<SharedPreferences> Function() _preferences;
  final Future<bool> Function(String) _exists;
  final Future<List<Map<String, dynamic>>> Function(List<Map<String, dynamic>>)
  _inspect;
  final _pending = <String, Future<String?>>{};
  static final _listeners = <void Function()>{};

  static void Function() subscribe(void Function() listener) {
    _listeners.add(listener);
    return () => _listeners.remove(listener);
  }

  static Future<void> rememberDirectories(
    SharedPreferences preferences,
    Iterable<String> directories,
  ) async {
    final roots = <String>{
      ...directories.where((path) => path.startsWith('/')).toList().reversed,
      ...?preferences.getStringList(previousDirectoriesKey),
    };
    await preferences.setStringList(
      previousDirectoriesKey,
      roots.take(32).toList(),
    );
  }

  Future<String?> recover(
    String source, {
    String? historyId,
    AppSettings? settings,
    bool knownMissing = false,
  }) {
    if (!source.startsWith('/') && !source.startsWith('content://')) {
      return Future.value(null);
    }
    final key = '$historyId\n$source';
    return _pending.putIfAbsent(key, () async {
      try {
        return await _recover(
          source,
          historyId: historyId,
          settings: settings,
          knownMissing: knownMissing,
        );
      } finally {
        _pending.remove(key);
      }
    });
  }

  Future<String?> _recover(
    String source, {
    String? historyId,
    AppSettings? settings,
    required bool knownMissing,
  }) async {
    if (!knownMissing && await _exists(source)) return null;
    final row = historyId == null ? null : await _history.getById(historyId);
    final json = row ?? await _history.findByFilePath(source);
    if (json == null) return null;
    final item = DownloadHistoryItem.fromJson(json);
    if (item.filePath != source) {
      return await _exists(item.filePath) ? item.filePath : null;
    }
    final folder = await destination(settings: settings);
    final repair = await folder?.find(
      item.id,
      source,
      name: item.safFileName,
      directory: item.safRelativeDir,
    );
    if (repair == null || repair.path == source) return null;
    final updated = await _history.updateFilePath(
      item.id,
      repair.path,
      newStorageMode: repair.storageMode,
      newDownloadTreeUri: repair.treeUri,
      newSafRelativeDir: repair.directory,
      newSafFileName: repair.name,
      expectedFilePath: source,
      expectedDownloadedAt: json['downloadedAt'] as String,
    );
    if (!updated) {
      throw StateError('The download changed while recovering its path');
    }
    for (final listener in List.of(_listeners)) {
      try {
        listener();
      } catch (error) {
        _log.w('Could not refresh recovered download history: $error');
      }
    }
    _log.i('Recovered a moved download in the selected folder');
    return repair.path;
  }

  /// Read the destination once per inspection. A later playback or cleanup
  /// gets a fresh view of the user's folder preferences.
  Future<DownloadFolderSearch?> destination({
    AppSettings? settings,
    bool batch = false,
  }) async {
    final preferences = await _preferences();
    if (settings == null) {
      final raw = preferences.getString('app_settings');
      if (raw == null) return null;
      settings = AppSettings.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    }
    if (settings.networkDownloadFolder.isNotEmpty) return null;
    final roots = [
      settings.downloadDirectory,
      ...?preferences.getStringList(previousDirectoriesKey),
    ]..sort((first, second) => second.length.compareTo(first.length));
    return DownloadFolderSearch._(
      this,
      settings,
      roots,
      batch ? _LookupBatch(fileExistenceByPath) : null,
    );
  }
}

/// Looks for exact matches without updating history or refreshing the UI.
class DownloadFolderSearch {
  DownloadFolderSearch._(
    this._files,
    this._settings,
    this._roots,
    this._checks,
  );

  final DownloadFileRecovery _files;
  final AppSettings _settings;
  final List<String> _roots;
  final _LookupBatch<String, Map<String, bool?>>? _checks;
  late final _lookup = _LookupBatch(
    (List<Map<String, dynamic>> requests) async => {
      for (final row in await _files._inspect(requests))
        if (row['key'] case final String id) id: row,
    },
  );

  Future<HistoryPathRepair?> find(
    String id,
    String source, {
    String? name,
    String? directory,
    String? inspectedTreeUri,
  }) async {
    if (!source.startsWith('/') && !isContentUri(source)) return null;
    final settings = _settings;
    final saf =
        settings.storageMode == 'saf' && settings.downloadTreeUri.isNotEmpty;
    // Only a full history inspection has already searched this folder.
    // Playback checked the saved document ID, which a provider can replace
    // without changing the name or location of the audio file.
    if (saf &&
        isContentUri(source) &&
        inspectedTreeUri == settings.downloadTreeUri) {
      return null;
    }
    final relativePaths = <String>{};
    if (name != null && name.isNotEmpty && !name.contains('/')) {
      relativePaths.add(p.posix.join(directory ?? '', name));
    }
    if (source.startsWith('/')) {
      for (final root in _roots) {
        if (root.startsWith('/') && p.posix.isWithin(root, source)) {
          relativePaths.add(p.posix.relative(source, from: root));
        }
      }
    }
    relativePaths.removeWhere(
      (path) =>
          p.posix.isAbsolute(path) ||
          p.posix
              .split(path)
              .any((part) => part == '..' || part.contains('\u0000')),
    );
    for (final relative in relativePaths) {
      final parent = p.posix.dirname(relative);
      final directory = parent == '.' ? '' : parent;
      final filename = p.posix.basename(relative);
      String? replacement;
      if (saf) {
        final results = await _lookup.read([
          {
            'key': id,
            'tree_uri': settings.downloadTreeUri,
            'relative_dir': directory,
            'current_uri': '',
            'file_names': [filename],
            'exact_relative_dir': true,
          },
        ]);
        final found = results[id];
        if (found?['status'] == 'missing') continue;
        if (found == null ||
            found['status'] != 'found' ||
            found['uri'] is! String) {
          throw StateError(
            'The selected download folder could not be inspected',
          );
        }
        if (found['relative_dir'] != directory ||
            found['file_name'] != filename) {
          // Playback can try another candidate. Cleanup needs positive
          // evidence of absence before it can remove a history entry.
          if (_checks == null) continue;
          throw StateError('The selected folder returned a different file');
        }
        replacement = found['uri'] as String;
        if (!isContentUri(replacement)) {
          throw StateError(
            'The selected download folder returned an invalid document URI',
          );
        }
        if (replacement == source) return HistoryPathRepair(source);
      } else if (settings.downloadDirectory.startsWith('/')) {
        replacement = p.posix.join(settings.downloadDirectory, relative);
      }
      if (replacement == null || replacement == source) continue;
      // The original may have reappeared while the other folder was loading.
      // An inconclusive provider response must never authorize a deletion.
      final checks = _checks;
      if (checks != null && (saf || isContentUri(source))) {
        final states = await checks.read([source, replacement]);
        if (states[source] == true) return HistoryPathRepair(source);
        if (states[replacement] == null ||
            (saf && states[replacement] != true)) {
          throw StateError('Could not confirm the new download location');
        }
        if (states[replacement] == false) continue;
      } else {
        if (!await _files._exists(replacement)) continue;
        if (await _files._exists(source)) return HistoryPathRepair(source);
      }
      return HistoryPathRepair(
        replacement,
        storageMode: saf ? 'saf' : 'app',
        treeUri: saf ? settings.downloadTreeUri : '',
        directory: directory,
        name: filename,
      );
    }
    return null;
  }
}

/// Share one native query across the lookups started together by a bounded
/// inspection. Drop the batch before IO so a later lookup gets fresh results.
class _LookupBatch<T, R> {
  _LookupBatch(this._load);

  final Future<R> Function(List<T>) _load;
  var _requests = <T>[];
  Future<R>? _pending;

  Future<R> read(List<T> values) {
    _requests.addAll(values);
    return _pending ??= Future.microtask(() {
      final batch = _requests;
      _requests = [];
      _pending = null;
      return _load(batch);
    });
  }
}
