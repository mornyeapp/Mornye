import 'package:flutter/foundation.dart';
import 'package:mornye/models/download_history.dart';
import 'package:mornye/models/download_item.dart';
import 'package:mornye/providers/download_queue_state.dart';

/// Just-completed queue items that the Library keeps showing until their
/// History row lands in the paged Library query.
///
/// The owning State registers the `ref.listen` callbacks in `build` and calls
/// into this tracker; `shouldRetainCompletionBridge` in
/// queue_library_refresh_policy.dart decides when a bridged item expires.
class CompletionBridgeTracker {
  /// Bridged queue items by queue item id.
  final Map<String, DownloadItem> items = {};

  final Map<String, DateTime> addedAt = {};

  /// Bridged items whose cover precache has already been scheduled.
  final Set<String> precacheStarted = {};

  /// Handles a queue lookup change: drops bridged items that left the queue
  /// (rebuilding through [setState]) and bridges items that just completed,
  /// refreshing their file checks in one batch.
  void onQueueLookupChanged(
    DownloadQueueLookup? previous,
    DownloadQueueLookup next, {
    required void Function(VoidCallback fn) setState,
    required void Function(Set<String> paths) refreshPaths,
  }) {
    if (previous == null) return;
    // Sparse updates share the immutable ID list, even when a song
    // completes. Check for removals only when membership can have changed.
    if (!identical(previous.itemIds, next.itemIds) &&
        items.keys.any((id) => !next.byItemId.containsKey(id))) {
      setState(() {
        items.removeWhere((id, _) => !next.byItemId.containsKey(id));
        addedAt.removeWhere((id, _) => !next.byItemId.containsKey(id));
        precacheStarted.removeWhere((id) => !next.byItemId.containsKey(id));
      });
    }
    if (identical(previous.notCompletedItemIds, next.notCompletedItemIds)) {
      return;
    }
    // Full snapshots need an explicit comparison. Cancelled and failed
    // rows do not count as active downloads.
    final completed =
        next.justCompletedFrom(previous) ?? previous.activeItemIds;
    final paths = <String>{};
    for (final id in completed) {
      final nextItem = next.byItemId[id];
      if (nextItem == null || nextItem.status != DownloadStatus.completed) {
        continue;
      }
      if (nextItem.filePath?.trim() case final path? when path.isNotEmpty) {
        paths.add(path);
      }
      items[id] = nextItem;
      addedAt[id] = DateTime.now();
    }
    if (paths.isNotEmpty) refreshPaths(paths);
  }

  /// The saved destination may differ from the one still in the queue.
  Set<String> pathsToRefresh(DownloadHistoryState history) => {
    for (final item in items.values) ...[
      if (item.filePath?.trim() case final path? when path.isNotEmpty) path,
      if (history.completedDownload(item, recentOnly: true)?.filePath.trim()
          case final path? when path.isNotEmpty)
        path,
    ],
  };
}
