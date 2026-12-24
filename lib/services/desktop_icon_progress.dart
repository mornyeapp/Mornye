import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/providers/download_progress.dart';
import 'package:mornye/providers/download_queue_provider.dart';

/// How the bar on the app's icon looks: [failing] while nothing in the run
/// has come through yet, only errors.
enum DesktopIconProgressState { none, running, paused, failing }

typedef DesktopIconProgress = ({DesktopIconProgressState state, int percent});

const _noProgress = (state: DesktopIconProgressState.none, percent: 0);

/// Shows the download run on the app's icon: in the Dock, on the taskbar
/// button, or in the docks of Linux desktops that know the signal.
final desktopIconProgressProvider = Provider<void>((ref) {
  final icon = _IconProgress(ref);
  ref.onDispose(icon.dispose);
  ref.listen(downloadQueueProvider, (_, _) => icon.queueChanged());
});

class _IconProgress {
  _IconProgress(this._ref);

  static const _interval = Duration(milliseconds: 500);

  /// A run left paused this long is no longer something going on.
  static const _pausedFor = Duration(minutes: 1);

  final Ref _ref;
  DesktopIconProgress _shown = _noProgress;
  Timer? _next;
  Timer? _pauseEnd;
  bool _changed = false;

  void queueChanged() {
    _changed = true;
    // The run's counters settle after the queue tells of its change.
    _next ??= Timer(Duration.zero, _update);
  }

  void _update() {
    _next = null;
    if (!_changed) return;
    _changed = false;
    _next = Timer(_interval, _update);
    _show(_read());
  }

  DesktopIconProgress _read() {
    final queue = _ref.read(downloadQueueProvider);
    if (queue.queuedCount == 0 &&
        queue.activeDownloadsCount == 0 &&
        queue.lookup.finalizingCount == 0) {
      return _noProgress;
    }
    if (queue.isPaused) {
      // Pausing puts the running songs back in the queue; the bar stays where
      // it was. A queue that was paused all along never shows one.
      return _shown.state == DesktopIconProgressState.none
          ? _noProgress
          : (state: DesktopIconProgressState.paused, percent: _shown.percent);
    }
    if (!queue.isProcessing) return _noProgress;
    final run = _ref.read(downloadQueueProvider.notifier).runResults();
    return (
      state: run.failed > 0 && run.completed == 0
          ? DesktopIconProgressState.failing
          : DesktopIconProgressState.running,
      percent: downloadRunPercent(
        finished: run.completed + run.failed,
        items: queue.items,
      ),
    );
  }

  void _show(DesktopIconProgress progress) {
    if (progress == _shown) return;
    _shown = progress;
    _pauseEnd?.cancel();
    _pauseEnd = progress.state == DesktopIconProgressState.paused
        ? Timer(_pausedFor, () => _show(_noProgress))
        : null;
    unawaited(_send(progress));
  }

  static Future<void> _send(DesktopIconProgress progress) async {
    try {
      await const MethodChannel('com.zarz.mornye/window').invokeMethod<void>(
        'setDownloadProgress',
        {'state': progress.state.name, 'percent': progress.percent},
      );
    } on MissingPluginException {
      // A runner without the bar.
    } on PlatformException {
      // The window may close while the call is in flight.
    }
  }

  void dispose() {
    _next?.cancel();
    _show(_noProgress);
  }
}
