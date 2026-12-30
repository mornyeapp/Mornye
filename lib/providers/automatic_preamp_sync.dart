import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/automatic_preamp.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/utils/logger.dart';

/// The automatic pre-amp Settings shows; the player reads the same one.
final automaticPreampProvider = Provider<AutomaticPreamp>(
  (ref) => AutomaticPreamp.instance,
);

/// Keeps the automatic pre-amp in step with the Library while it is on: once
/// some time after the start, then when a scan, a run of downloads or a tag
/// edit has settled. Reads no file while it is off.
class AutomaticPreampSync {
  AutomaticPreampSync(
    this._ref, {
    SongGainIndex? index,
    this.startDelay = const Duration(seconds: 10),
    this.settle = const Duration(seconds: 5),
  }) : _preamp = _ref.read(automaticPreampProvider),
       _index =
           index ??
           SongGainIndex(
             openDatabase: LibraryDatabase.instance.openWithHistory,
             readMetadata: PlatformBridge.readFileMetadata,
           ) {
    _preamp.edits.addListener(_edited);
    _timer = Timer(startDelay, () => unawaited(_start()));
  }

  static final _log = AppLogger('AutomaticPreamp');

  final WidgetRef _ref;
  final AutomaticPreamp _preamp;
  final SongGainIndex _index;
  final Duration startDelay;

  /// How long the Library has to stay unchanged before it is read.
  final Duration settle;

  final _subscriptions = <ProviderSubscription<Object?>>[];
  Timer? _timer;
  bool _running = false;
  bool _disposed = false;

  bool get _wanted {
    if (_disposed) return false;
    final settings = _ref.read(settingsProvider);
    return settings.playbackNormalization &&
        settings.playbackNormalizationAutomatic;
  }

  Future<void> _start() async {
    try {
      await _ref.read(settingsProvider.notifier).ensureLoaded();
    } catch (_) {
      return;
    }
    if (_disposed) return;
    final switches = _ref.listenManual(
      settingsProvider.select(
        (s) => (
          normalization: s.playbackNormalization,
          automatic: s.playbackNormalizationAutomatic,
        ),
      ),
      (before, now) {
        if (now.normalization && now.automatic) {
          // Someone just turned it on and waits for it.
          _schedule(Duration.zero);
        } else if (before?.automatic == true && !now.automatic) {
          unawaited(_preamp.clear());
        }
      },
    );
    void changed(Object? _, Object? _) => _schedule();
    _subscriptions.addAll([
      switches,
      _ref.listenManual(
        downloadHistoryProvider.select((state) => state.loadedIndexVersion),
        changed,
      ),
      _ref.listenManual(localLibraryIndexRevisionProvider, changed),
      _ref.listenManual(
        settingsProvider.select((s) => s.localLibraryEnabled),
        changed,
      ),
    ]);
    _schedule(Duration.zero);
  }

  /// The tags of a file changed here, so its gain is read again, now or once
  /// the automatic pre-amp is turned on.
  Future<void> _edited() async {
    final path = _preamp.edits.value;
    if (path == null) return;
    try {
      await _index.forget(path);
    } catch (error) {
      _log.w('Could not note an edited gain: ${error.runtimeType}');
    }
    _schedule();
  }

  void _schedule([Duration? wait]) {
    if (!_wanted) return;
    _timer?.cancel();
    _timer = Timer(wait ?? settle, () => unawaited(_run()));
  }

  Future<void> _run() async {
    if (!_wanted) return;
    final includeLocal = _ref.read(settingsProvider).localLibraryEnabled;
    final queue = _ref.read(downloadQueueProvider);
    // A scan or a run of downloads ends with a change of its own; only the
    // first reading does not wait for it.
    final busy =
        queue.isProcessing && !queue.isPaused ||
        includeLocal && _ref.read(localLibraryProvider).isScanning;
    if (_running || busy && _preamp.value.gains != null) {
      _schedule();
      return;
    }
    _running = true;
    try {
      final complete = await _index.refresh(
        includeLocal: includeLocal,
        isCancelled: () => !_wanted,
        onProgress: _preamp.showReading,
      );
      if (!complete) return;
      final gains = await _index.gains(includeLocal: includeLocal);
      if (_wanted) await _preamp.save(gains);
    } catch (error) {
      _log.w('Could not read the gains of the Library: ${error.runtimeType}');
    } finally {
      _running = false;
      _preamp.stopReading();
    }
  }

  void dispose() {
    _disposed = true;
    _preamp.edits.removeListener(_edited);
    _timer?.cancel();
    for (final subscription in _subscriptions) {
      subscription.close();
    }
  }
}
