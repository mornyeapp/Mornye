import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:mornye/services/podcasts/podcast_repository.dart';

/// How old the last refresh must be before returning to the foreground
/// refreshes followed shows again.
const podcastRefreshInterval = Duration(hours: 3);

typedef PodcastRefreshSettings = ({
  bool autoRefresh,
  bool newEpisodeNotice,
  bool autoDownload,
  bool removePlayedDownloads,
});

/// Refreshes followed shows after startup, on returning to the foreground
/// and every [interval] while the app stays open, then posts the new
/// episode notice and queues downloads as the settings ask.
class PodcastRefresher {
  PodcastRefresher({
    required Future<PodcastRefreshResult> Function() refreshAll,
    required PodcastRefreshSettings Function() settings,
    required Future<void> Function(List<PodcastNewEpisode> episodes) notify,
    required Future<void> Function(List<PodcastNewEpisode> episodes) download,
    Future<void> Function()? removePlayed,
    DateTime Function()? clock,
    this.interval = podcastRefreshInterval,
  }) : _refreshAll = refreshAll,
       _settings = settings,
       _notify = notify,
       _download = download,
       _removePlayed = removePlayed,
       _clock = clock ?? DateTime.now;

  final Future<PodcastRefreshResult> Function() _refreshAll;
  final PodcastRefreshSettings Function() _settings;
  final Future<void> Function(List<PodcastNewEpisode>) _notify;
  final Future<void> Function(List<PodcastNewEpisode>) _download;
  final Future<void> Function()? _removePlayed;
  final DateTime Function() _clock;
  final Duration interval;

  DateTime? _lastCheckAt;
  Future<void>? _running;
  Timer? _next;
  bool _disposed = false;

  DateTime? get lastCheckAt => _lastCheckAt;

  /// Runs the first refresh once startup has settled.
  Future<void> checkAfterStartup() {
    if (_lastCheckAt != null) return _running ?? Future<void>.value();
    return _check();
  }

  /// Refreshes again on returning to the foreground when the last refresh
  /// is older than [interval].
  Future<void> checkOnResume() {
    final last = _lastCheckAt;
    if (last == null || _clock().difference(last) < interval) {
      return _running ?? Future<void>.value();
    }
    return _check();
  }

  Future<void> _check() {
    final running = _running;
    if (running != null) return running;
    if (_disposed) return Future<void>.value();
    _lastCheckAt = _clock();
    // An app left open, as on a computer, is never resumed.
    _next?.cancel();
    _next = Timer(interval, () => unawaited(_check()));
    return _running = _run().whenComplete(() => _running = null);
  }

  void dispose() {
    _disposed = true;
    _next?.cancel();
  }

  Future<void> _run() async {
    try {
      final settings = _settings();
      if (settings.removePlayedDownloads) await _removePlayed?.call();
      if (!settings.autoRefresh) return;
      final result = await _refreshAll();
      if (result.newEpisodes.isEmpty) return;
      final latest = _settings();
      if (latest.newEpisodeNotice) await _notify(result.newEpisodes);
      if (latest.autoDownload) await _download(result.newEpisodes);
    } catch (error) {
      debugPrint('Podcast refresh failed: $error');
    }
  }
}
