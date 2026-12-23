import 'package:mornye/models/download_item.dart';
import 'package:mornye/providers/download_queue_state.dart';

/// A native transfer sample, preserving raw values for logging/notifications.
/// Applying it handles UI quantization and protects terminal queue states.
class DownloadProgressSample {
  DownloadProgressSample.fromNative(Map<Object?, Object?> data)
    : status = data['status'] as String? ?? 'downloading',
      preparationStage = data['stage']?.toString() ?? '',
      bytesReceived = (data['bytes_received'] as num?)?.toInt() ?? 0,
      bytesTotal = (data['bytes_total'] as num?)?.toInt() ?? 0,
      speedMBps = (data['speed_mbps'] as num?)?.toDouble() ?? 0,
      backendProgress = (data['progress'] as num?)?.toDouble() ?? 0,
      isDownloading = data['is_downloading'] as bool? ?? false;

  final String status;
  final String preparationStage;
  final int bytesReceived;
  final int bytesTotal;
  final double speedMBps;
  final double backendProgress;
  final bool isDownloading;

  double get progress =>
      bytesTotal > 0 ? bytesReceived / bytesTotal : backendProgress;
  bool get hasProgress =>
      isDownloading ||
      bytesReceived > 0 ||
      bytesTotal > 0 ||
      backendProgress > 0;

  DownloadItem applyTo(DownloadItem current) {
    if (current.status == DownloadStatus.completed ||
        current.status == DownloadStatus.failed ||
        current.status == DownloadStatus.skipped ||
        (current.status == DownloadStatus.finalizing &&
            status != 'finalizing')) {
      return current;
    }
    final DownloadStatus nextStatus;
    final double nextProgress;
    final double nextSpeed;
    final int nextBytesReceived;
    final int nextBytesTotal;
    final String nextStage;
    if (status == 'finalizing') {
      nextStatus = DownloadStatus.finalizing;
      nextProgress = 1;
      nextSpeed = current.speedMBps;
      nextBytesReceived = current.bytesReceived;
      nextBytesTotal = current.bytesTotal;
      nextStage = '';
    } else if (status == 'preparing') {
      nextStatus = DownloadStatus.downloading;
      nextProgress = 0;
      nextSpeed = 0;
      nextBytesReceived = 0;
      nextBytesTotal = 0;
      nextStage = preparationStage;
    } else if (hasProgress) {
      final clamped = progress.clamp(0.0, 1.0).toDouble();
      final rounded = double.parse(clamped.toStringAsFixed(2));
      nextStatus = DownloadStatus.downloading;
      nextProgress = clamped > 0 && rounded == 0 ? 0.01 : rounded;
      nextSpeed = speedMBps <= 0
          ? 0
          : double.parse(speedMBps.toStringAsFixed(1));
      // ~0.1 MiB, matching the queue's one-decimal MB display.
      nextBytesReceived = bytesReceived <= 0
          ? 0
          : (bytesReceived ~/ 104857) * 104857;
      nextBytesTotal = bytesTotal;
      nextStage = '';
    } else {
      return current;
    }
    if (current.status == nextStatus &&
        current.progress == nextProgress &&
        current.speedMBps == nextSpeed &&
        current.bytesReceived == nextBytesReceived &&
        current.bytesTotal == nextBytesTotal &&
        current.preparationStage == nextStage) {
      return current;
    }
    return current.copyWith(
      status: nextStatus,
      progress: nextProgress,
      speedMBps: nextSpeed,
      bytesReceived: nextBytesReceived,
      bytesTotal: nextBytesTotal,
      preparationStage: nextStage,
    );
  }
}

/// How far a run is: [done] of [total] songs, and [percent] of the whole,
/// which stays under 100 until the run ends.
typedef DownloadRun = ({int done, int total, int percent});

int downloadRunPercent({
  required int finished,
  required Iterable<DownloadItem> items,
}) => downloadRun(finished: finished, items: items).percent;

/// Counts the [finished] downloads and what [items] still has to do.
DownloadRun downloadRun({
  required int finished,
  required Iterable<DownloadItem> items,
}) {
  var total = finished;
  var done = finished.toDouble();
  for (final item in items) {
    switch (item.status) {
      case DownloadStatus.queued:
        total++;
      case DownloadStatus.downloading:
        total++;
        done += item.progress.clamp(0.0, 1.0);
      case DownloadStatus.finalizing:
        total++;
        done += 1;
      case DownloadStatus.completed ||
          DownloadStatus.failed ||
          DownloadStatus.skipped:
        break;
    }
  }
  return (
    done: finished,
    total: total,
    percent: total == 0 ? 0 : (done * 100 / total).floor().clamp(0, 99),
  );
}

/// How fast the running downloads are together and, when no other song waits
/// behind them and their sizes are known, how long they still take.
({double speedMBps, Duration? left}) downloadPace(
  Iterable<DownloadItem> items,
) {
  var speed = 0.0;
  var bytesLeft = 0;
  var known = true;
  for (final item in items) {
    if (item.status == DownloadStatus.queued) known = false;
    if (item.status != DownloadStatus.downloading) continue;
    speed += item.speedMBps;
    if (item.bytesTotal <= 0) known = false;
    bytesLeft += item.bytesTotal - item.bytesReceived;
  }
  final seconds = known && speed > 0 && bytesLeft > 0
      ? (bytesLeft / (speed * 1024 * 1024)).ceil()
      : 0;
  return (
    speedMBps: speed,
    left: seconds > 0 ? Duration(seconds: seconds) : null,
  );
}

/// Tracks sampling cadence and notification deduplication for one queue run.
/// Platform calls remain in the orchestrator; this policy is platform-neutral.
class DownloadProgressTracker {
  int _idleTick = 0;
  final Map<String, int> _logBuckets = {};
  (String, String, int, int)? _notification;
  (String, String)? _finalizing;
  (String, String, String, int, int)? _service;
  DateTime? _serviceUpdatedAt;

  void resetPolling() => _idleTick = 0;

  bool shouldPoll(DownloadQueueState state) {
    final lookup = state.lookup;
    if (state.items.isNotEmpty &&
        (lookup.activeDownloadsCount > 0 || lookup.finalizingCount > 0)) {
      resetPolling();
      return true;
    }
    if (state.isPaused || state.items.isEmpty || lookup.queuedCount == 0) {
      resetPolling();
      return false;
    }
    _idleTick = (_idleTick + 1) % 3;
    return _idleTick == 0;
  }

  void pruneLogs(DownloadQueueLookup lookup) =>
      _logBuckets.removeWhere((id, _) {
        final status = lookup.byItemId[id]?.status;
        return status == null ||
            status == DownloadStatus.completed ||
            status == DownloadStatus.failed ||
            status == DownloadStatus.skipped;
      });

  bool shouldLog(String id, double progress, {bool preparing = false}) {
    final percent = (progress * 100).floor().clamp(0, 100);
    final bucket = preparing ? -1 : (percent ~/ 10) * 10;
    if (_logBuckets[id] == bucket) return false;
    _logBuckets[id] = bucket;
    return true;
  }

  static int _percent(int progress, int total) =>
      ((progress * 100) / (total > 0 ? total : 1)).round().clamp(0, 100);

  bool shouldNotify({
    required String trackName,
    required String artistName,
    required int progress,
    required int total,
    required int queueCount,
  }) {
    final content = (
      trackName,
      artistName,
      _percent(progress, total),
      queueCount,
    );
    if (content == _notification) return false;
    _notification = content;
    return true;
  }

  bool shouldNotifyFinalizing(String? trackName, String artistName) {
    final content = trackName == null ? null : (trackName, artistName);
    if (content == _finalizing) return false;
    _finalizing = content;
    return content != null;
  }

  bool shouldUpdateService({
    required String trackName,
    required String artistName,
    required int progress,
    required int total,
    required int queueCount,
    required String status,
    required DateTime now,
  }) {
    final bucket = total <= 0 ? -1 : (_percent(progress, total) ~/ 2) * 2;
    final content = (trackName, artistName, status, queueCount, bucket);
    if (content == _service &&
        now.difference(_serviceUpdatedAt!) < const Duration(seconds: 5)) {
      return false;
    }
    _service = content;
    _serviceUpdatedAt = now;
    return true;
  }

  void reset() {
    resetPolling();
    _logBuckets.clear();
    _notification = null;
    _finalizing = null;
    _service = null;
    _serviceUpdatedAt = null;
  }
}
