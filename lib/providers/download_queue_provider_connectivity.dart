// ignore_for_file: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
part of 'download_queue_provider.dart';

extension _DownloadQueueConnectivity on DownloadQueueNotifier {
  void _startConnectivityMonitoring() {
    _connectivitySub?.cancel();
    _connectivitySub = ConnectivityMonitor.instance.changes.listen(
      _handleConnectivityResults,
      onError: (Object error, StackTrace stackTrace) {
        _log.w('Connectivity monitoring failed: $error');
      },
      cancelOnError: false,
    );
  }

  void _stopConnectivityMonitoring() {
    if (!ref.mounted) {
      _connectivitySub?.cancel();
      _connectivitySub = null;
      return;
    }
    _networkPausedByWifiOnly = false;
    // Keep listening while network-failed items remain so the reconnect
    // retry prompt can still fire when the queue is otherwise idle.
    if (ref.mounted && _hasNetworkFailedItems) return;
    _connectivitySub?.cancel();
    _connectivitySub = null;
  }

  bool get _hasNetworkFailedItems => state.items.any(
    (item) =>
        item.status == DownloadStatus.failed &&
        item.errorType == DownloadErrorType.network,
  );

  /// Publishes a retry opportunity; mounted UI consumers choose presentation.
  void _maybeOfferRetryAfterReconnect(List<ConnectivityResult> results) {
    final failedCount = state.items
        .where(
          (item) =>
              item.status == DownloadStatus.failed &&
              item.errorType == DownloadErrorType.network,
        )
        .length;
    if (!_connectivityPolicy.shouldOfferRetry(
      results: results,
      failedCount: failedCount,
      now: DateTime.now(),
    )) {
      return;
    }
    state = state.copyWith(
      reconnectRetry: DownloadQueueReconnectRetry(failedCount),
    );
  }

  void _handleDownloadNetworkModeChanged(String mode) {
    if (mode == 'wifi_only') {
      if (state.isProcessing || _networkPausedByWifiOnly) {
        _startConnectivityMonitoring();
      }
      return;
    }

    final shouldResume = _networkPausedByWifiOnly && state.isPaused;
    // Keep monitoring active in every mode while downloading so idle
    // connections are still recycled when the network switches.
    if (state.isProcessing) {
      _networkPausedByWifiOnly = false;
      _startConnectivityMonitoring();
    } else {
      _stopConnectivityMonitoring();
    }
    if (shouldResume) {
      resumeQueue();
    }
  }

  void _handleConnectivityResults(List<ConnectivityResult> results) {
    BackendNetworkWatch.instance.note(results);
    _maybeOfferRetryAfterReconnect(results);

    final settings = ref.read(settingsProvider);
    if (settings.downloadNetworkMode != 'wifi_only') return;

    if (DownloadConnectivityPolicy.allowsWifiOnly(
      results,
      desktop: isDesktopPlatform,
    )) {
      if (_networkPausedByWifiOnly && state.isPaused) {
        _networkPausedByWifiOnly = false;
        _log.i('Download connection restored, resuming network-paused queue');
        resumeQueue();
      }
      return;
    }

    if (state.isProcessing && !state.isPaused) {
      _networkPausedByWifiOnly = true;
      _log.w('Download connection lost, pausing active queue');
      pauseQueue(persistAcrossRestarts: false);
    }
  }
}
