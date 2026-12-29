import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/network_storage_service.dart';

/// Mirrors the projection and conditional writes used by cleanup.
class InspectionHistory extends Fake implements HistoryDatabase {
  InspectionHistory(Iterable<DownloadHistoryItem> items)
    : rows = {for (final item in items) item.id: item};

  final Map<String, DownloadHistoryItem> rows;
  final offsets = <int>[];
  final readSizes = <int>[];
  int writes = 0;

  ProviderContainer open({
    bool safFolders = false,
    NetworkStorageService? networkStorage,
  }) => ProviderContainer.test(
    overrides: [
      downloadHistoryProvider.overrideWith(
        () => _InspectionNotifier(this, safFolders, networkStorage),
      ),
    ],
  );

  Map<String, dynamic> _path(DownloadHistoryItem item) => {
    'id': item.id,
    'file_path': item.filePath,
    'storage_mode': item.storageMode,
    'download_tree_uri': item.downloadTreeUri,
    'saf_relative_dir': item.safRelativeDir,
    'saf_file_name': item.safFileName,
    'downloaded_at': item.downloadedAt.toUtc().toIso8601String(),
  };

  @override
  Future<List<Map<String, dynamic>>> getEntriesWithPathsPage({
    required int limit,
    int offset = 0,
  }) async {
    offsets.add(offset);
    return rows.values.skip(offset).take(limit).map(_path).toList();
  }

  @override
  Future<Map<String, dynamic>?> getEntryWithPath(String id) async =>
      rows[id] == null ? null : _path(rows[id]!);

  @override
  Future<Set<String>> applyInspectedEntries(
    Map<String, Map<String, dynamic>> originals, {
    required Iterable<String> remove,
    required Map<String, HistoryPathRepair> repairs,
  }) async {
    writes++;
    final changed = <String>{};
    for (final id in {...remove, ...repairs.keys}) {
      final item = rows[id];
      if (item == null || !mapEquals(_path(item), originals[id])) continue;
      if (repairs[id] case final repair?) {
        rows[id] = item.copyWith(
          filePath: repair.path,
          storageMode: repair.storageMode,
          downloadTreeUri: repair.treeUri,
          safFileName: repair.name,
          safRelativeDir: repair.directory,
        );
      } else {
        rows.remove(id);
      }
      changed.add(id);
    }
    return changed;
  }

  @override
  Future<Map<String, dynamic>?> getById(String id) async {
    readSizes.add(1);
    return rows[id]?.toJson();
  }

  @override
  Future<Map<String, Map<String, dynamic>>> getByIds(
    Iterable<String> ids,
  ) async {
    readSizes.add(ids.length);
    return {
      for (final id in ids)
        if (rows[id] case final item?) id: item.toJson(),
    };
  }
}

class _InspectionNotifier extends DownloadHistoryNotifier {
  _InspectionNotifier(
    this.history,
    bool safFolders,
    NetworkStorageService? storage,
  ) : super(database: history, safFolders: safFolders, networkStorage: storage);

  final InspectionHistory history;

  @override
  DownloadHistoryState build() => DownloadHistoryState(
    items: history.rows.values.toList(),
    totalCount: history.rows.length,
  );
}
