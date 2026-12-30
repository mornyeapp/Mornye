import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:mornye/services/connectivity_monitor.dart';
import 'package:mornye/services/download_connectivity_policy.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('BackendNetworkWatch');

/// Drops the idle backend connections when the network changes. They belong to
/// the old network, and the next search or cover would wait on them until it
/// times out.
class BackendNetworkWatch {
  BackendNetworkWatch({
    Future<void> Function() cleanup = PlatformBridge.cleanupConnections,
  }) : _cleanup = cleanup;

  static final instance = BackendNetworkWatch();

  final Future<void> Function() _cleanup;
  final _policy = DownloadConnectivityPolicy();
  StreamSubscription<List<ConnectivityResult>>? _changes;

  /// Watches for as long as the app runs. Windows would have to ask for the
  /// network again and again, and Linux may have no service that knows it:
  /// there only a running download reports changes, through [note].
  void start() {
    if (Platform.isWindows || Platform.isLinux) return;
    _changes ??= ConnectivityMonitor.instance.changes.listen(
      note,
      onError: (Object error) => _log.w('Network watch failed: $error'),
    );
  }

  void stop() {
    unawaited(_changes?.cancel());
    _changes = null;
  }

  void note(List<ConnectivityResult> results) {
    if (!_policy.shouldCleanup(results, DateTime.now())) return;
    _log.i('Network changed, closing idle backend connections');
    unawaited(
      _cleanup().catchError((Object error) {
        _log.w('Failed to close connections after a network change: $error');
      }),
    );
  }
}
