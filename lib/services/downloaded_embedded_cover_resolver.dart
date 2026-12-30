import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:mornye/services/list_cover_copy.dart';
import 'package:mornye/services/native_file_hash.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/utils/file_access.dart';

export 'package:mornye/services/list_cover_copy.dart' show listCoverSize;

class _EmbeddedCoverCacheEntry {
  /// The song's own full size file; null while only [listPath] is known.
  String? previewPath;
  final int? sourceModTimeMillis;
  DateTime? lastValidatedAt;

  /// Whether a player or a page was given [previewPath], so the file stays.
  bool originalWanted = false;

  /// The shared copy lists show; without it they show [previewPath]. It never
  /// comes while they already do: a cover on screen would fade in again.
  String? listPath;

  /// Whether the copy lists show the next time was asked for.
  bool copyAsked = false;

  /// The song is being read again: nothing more is stored for this entry.
  bool retired = false;

  _EmbeddedCoverCacheEntry({
    required this.previewPath,
    this.sourceModTimeMillis,
    this.listPath,
  });
}

class _PreviewsCleared extends ChangeNotifier {
  void fire() => notifyListeners();
}

class _PendingPreviewValidation {
  final _EmbeddedCoverCacheEntry entry;
  final Set<VoidCallback> callbacks = {};
  _PendingPreviewValidation(this.entry);

  void notify() {
    for (final callback in callbacks) {
      callback();
    }
  }
}

class _PendingEmbeddedCoverExtraction {
  final String cleanPath;
  final bool forceRefresh;
  final int? knownModTime;
  final int generation;
  final Completer<String?> completer = Completer<String?>();
  final LinkedHashSet<VoidCallback> callbacks = LinkedHashSet<VoidCallback>();
  bool isForeground;

  /// Whether anyone asked for the full size file, not only lists.
  bool wantsOriginal = false;
  bool started = false;
  bool cancelled = false;

  _PendingEmbeddedCoverExtraction({
    required this.cleanPath,
    required this.forceRefresh,
    required this.knownModTime,
    required this.generation,
    required this.isForeground,
  });

  void join(VoidCallback? onChanged, {required bool forList}) {
    if (!forList) wantsOriginal = true;
    if (onChanged != null) callbacks.add(onChanged);
  }

  Future<String?> get future => completer.future;
}

/// Shared resolver for embedded cover previews from downloaded/local files.
///
/// The in-memory LRU is backed by a source-versioned persistent cache, while
/// all misses still pass through the bounded, foreground-prioritized scheduler
/// so Library scrolling cannot fan out native I/O.
class DownloadedEmbeddedCoverResolver {
  static const int _maxCacheEntries = 180;
  static const int _maxFailedExtractEntries = 360;
  static const int _maxConcurrentExtractions = 2;
  static const int _maxQueuedBackgroundExtractions = 24;
  static const int _maxDroppedCallbacks = 160;
  static const String _persistentCacheDirectoryName = 'embedded_cover_previews';
  // v1 SAF previews could contain the Library's 800px thumbnail instead of
  // original embedded artwork. Re-extract even when the audio has not changed.
  static const String _persistentCacheVersion = 'v2';
  static const int _maxPersistentCacheEntries = 384;
  static const int _maxPersistentCacheBytes = 160 << 20;
  static const int _persistentCacheSweepTargetBytes = 128 << 20;

  static final LinkedHashMap<String, _EmbeddedCoverCacheEntry> _cache =
      LinkedHashMap<String, _EmbeddedCoverCacheEntry>();
  static final Map<String, _PendingEmbeddedCoverExtraction> _pendingExtract =
      <String, _PendingEmbeddedCoverExtraction>{};
  static final Queue<_PendingEmbeddedCoverExtraction>
  _foregroundExtractionQueue = Queue<_PendingEmbeddedCoverExtraction>();
  static final Queue<_PendingEmbeddedCoverExtraction>
  _backgroundExtractionQueue = Queue<_PendingEmbeddedCoverExtraction>();

  /// Who asked for a cover the full queue dropped, the latest last. They hear
  /// of it once the queue is empty, so those still on screen ask again.
  static final LinkedHashSet<VoidCallback> _droppedCallbacks =
      LinkedHashSet<VoidCallback>();
  static int _activeExtractions = 0;
  static bool _drainScheduled = false;
  static final Map<String, int> _cacheGeneration = <String, int>{};
  static final Set<String> _pendingRefresh = <String>{};
  static final _pendingPreviewValidation =
      <String, _PendingPreviewValidation>{};
  static Future<void>? _previewValidationFuture;
  static const _previewValidationInterval = Duration(seconds: 5);
  static const _previewValidationBatchSize = 8;
  static const _maxPendingPreviewValidations = 64;
  static DateTime Function() _validationClock = DateTime.now;
  static final _failedExtract = <String, DateTime>{};
  static const _failureRetryDelay = Duration(seconds: 30);

  static Directory? _persistentCacheDirectoryOverride;
  static Future<String>? _persistentCacheRootFuture;
  static String? _persistentCacheRootPath;
  static Future<void>? _persistentMaintenanceFuture;
  static Timer? _persistentMaintenanceTimer;
  static bool _persistentMaintenanceRequested = false;
  static const _persistentMaintenanceInterval = Duration(seconds: 20);
  // The root zone: the sweep outlives the list that happened to ask first.
  static Timer Function(Duration, void Function()) _maintenanceTimerFactory =
      Zone.root.createTimer;

  /// Names since the last sweep by their song's prefix: other files with the
  /// same prefix belong to an older state of the song.
  static final _publishedPreviews = <String, String>{};
  static int _stagingSequence = 0;

  /// Songs with the same picture share one copy, named by its content.
  static const _listCopyPrefix = '${_persistentCacheVersion}_list_';
  static const _maxSourcesWithoutPreview = 2000;
  // Copies wait for each other: one that never ends must not hold the rest.
  static const _listCopyTimeout = Duration(seconds: 15);
  static Duration _listCopyLimit = _listCopyTimeout;
  static final _pendingListCopies = <String, Future<bool>>{};
  static final _listWork = <Future<void>>{};
  static final _failedListCopies = <String>{};
  static final _listCopyTurns = <Completer<void>>[];
  static bool _listCopyRuns = false;
  static Future<File?> Function(String source, String stem) _listCoverWriter =
      writeListCover;

  static String cleanFilePath(String? filePath) {
    if (filePath == null) return '';
    if (filePath.startsWith('EXISTS:')) {
      return filePath.substring(7);
    }
    return filePath;
  }

  /// Whether [filePath] names a song on this device to read artwork from:
  /// a plain path or a SAF document, not network storage.
  static bool isLocalSource(String? filePath) {
    final cleanPath = cleanFilePath(filePath);
    return cleanPath.isNotEmpty &&
        (isContentUri(cleanPath) || p.isAbsolute(cleanPath));
  }

  static Future<int?> readFileModTimeMillis(String? filePath) async {
    final cleanPath = cleanFilePath(filePath);
    if (cleanPath.isEmpty) return null;

    if (isContentUri(cleanPath)) {
      try {
        final modTimes = await PlatformBridge.getSafFileModTimes([cleanPath]);
        final modTime = modTimes[cleanPath];
        return modTime != null && modTime > 0 ? modTime : null;
      } catch (_) {
        return null;
      }
    }

    try {
      final stat = await File(cleanPath).stat();
      if (stat.type == FileSystemEntityType.notFound) return null;
      final modTime = stat.modified.millisecondsSinceEpoch;
      return modTime > 0 ? modTime : null;
    } catch (_) {
      return null;
    }
  }

  /// Lets an album press borrow a known original without starting extraction,
  /// pinning a preview or mistaking a shared list copy for the original.
  static String? peekOriginal(String? filePath) {
    final path = cleanFilePath(filePath);
    if (!isLocalSource(path) || _pendingRefresh.contains(path)) return null;
    return _cache[path]?.previewPath;
  }

  /// The embedded cover of [filePath] when it is known, else null until
  /// [onChanged]. A list gives the [width] in pixels it decodes: up to
  /// [listCoverSize] it gets the small copy that songs with the same picture
  /// share, once an earlier list had it made. Without [width], and until
  /// then, it is the original.
  static String? resolve(
    String? filePath, {
    VoidCallback? onChanged,
    int? width,
  }) {
    final cleanPath = cleanFilePath(filePath);
    if (cleanPath.isEmpty) return null;
    final forList = width != null && width <= listCoverSize;

    if (_pendingRefresh.remove(cleanPath)) {
      unawaited(
        _ensureCover(
          cleanPath,
          forceRefresh: true,
          onChanged: onChanged,
          isForeground: true,
          forList: forList,
        ),
      );
    }

    final cached = _cache[cleanPath];
    if (cached != null) {
      _touch(cleanPath, cached);
      _validateCachedPreviewAsync(cleanPath, cached, onChanged: onChanged);
      if (forList) {
        if (cached.listPath == null) _prepareListCopy(cleanPath, cached);
        return cached.listPath ?? cached.previewPath;
      }
      if (cached.previewPath case final path?) {
        cached.originalWanted = true;
        return path;
      }
    }

    // A downloaded file is the source of truth for its artwork. Start the
    // extraction on a cold cache so Library does not remain stuck on the
    // metadata provider's online cover until Metadata Screen is opened.
    unawaited(_ensureCover(cleanPath, onChanged: onChanged, forList: forList));
    // The same picture, smaller, until the original is there.
    return cached?.listPath;
  }

  /// Returns the cached embedded cover, waiting for one shared extraction when
  /// needed. Navigation uses this to start its Hero and blurred backdrop from
  /// the same file artwork instead of swapping from the online fallback after
  /// the route is already visible.
  static Future<String?> resolveOrExtract(
    String? filePath, {
    VoidCallback? onChanged,
  }) async {
    final cleanPath = cleanFilePath(filePath);
    if (cleanPath.isEmpty) return null;

    if (_pendingRefresh.remove(cleanPath)) {
      return _ensureCover(
        cleanPath,
        forceRefresh: true,
        onChanged: onChanged,
        isForeground: true,
      );
    }

    final cached = _cache[cleanPath];
    if (cached != null) {
      _touch(cleanPath, cached);
      _validateCachedPreviewAsync(cleanPath, cached, onChanged: onChanged);
      if (cached.previewPath case final path?) {
        cached.originalWanted = true;
        return path;
      }
    }

    return await _ensureCover(
          cleanPath,
          onChanged: onChanged,
          isForeground: true,
        ) ??
        _cache[cleanPath]?.listPath;
  }

  /// Whether [previewPath] belongs to this resolver. Persistent previews stay
  /// owned even after memory-LRU eviction, so borrowers must never delete a
  /// file or recursively delete its shared parent directory.
  static bool isManagedPreviewPath(String? previewPath) {
    if (previewPath == null || previewPath.isEmpty) return false;
    if (_cache.values.any((entry) => entry.previewPath == previewPath)) {
      return true;
    }
    return _isPathInsidePersistentRoot(previewPath);
  }

  static Future<void> scheduleRefreshForPath(
    String? filePath, {
    int? beforeModTime,
    bool force = false,
    VoidCallback? onChanged,
  }) async {
    final cleanPath = cleanFilePath(filePath);
    if (cleanPath.isEmpty) return;

    if (!force) {
      if (beforeModTime == null) return;
      final afterModTime = await readFileModTimeMillis(cleanPath);
      if (afterModTime != null && afterModTime == beforeModTime) {
        return;
      }
    }

    _pendingRefresh.add(cleanPath);
    _failedExtract.remove(cleanPath);
    onChanged?.call();
  }

  /// A full scan skips files in download history. Let the next visible row
  /// check them immediately, without reading every download during the scan.
  static void recheckAfterFullScan() {
    _failedExtract.clear();
    _cache.removeWhere((_, entry) {
      // Without a timestamp, only a new extraction can detect an edit.
      if (entry.sourceModTimeMillis == null) return true;
      entry.lastValidatedAt = null;
      return false;
    });
  }

  static Future<void> invalidate(String? filePath) async {
    final cleanPath = cleanFilePath(filePath);
    if (cleanPath.isEmpty) return;

    _cacheGeneration[cleanPath] = (_cacheGeneration[cleanPath] ?? 0) + 1;
    final cached = _cache.remove(cleanPath);
    _cancelPendingExtraction(cleanPath);
    _cacheGeneration.remove(cleanPath);
    _pendingRefresh.remove(cleanPath);
    _pendingPreviewValidation.remove(cleanPath);
    _failedExtract.remove(cleanPath);
    if (cached != null) {
      await _cleanupCacheEntry(cached);
    }
    await _deletePersistentVariantsForSource(cleanPath);
  }

  /// Fires once previews were deleted from outside a song's own refresh, as
  /// when the user clears the app cache. A widget that keeps a resolved path
  /// listens and resolves again: its file is gone and nothing else says so,
  /// so it would show an empty cover until the app restarts.
  static Listenable get previewsCleared => _previewsCleared;
  static final _previewsCleared = _PreviewsCleared();

  /// Tells [previewsCleared] listeners to resolve again. Call it after the
  /// last delete of a clear: a preview extracted any earlier could be wiped
  /// with the directory it was written to.
  static void announcePreviewsCleared() => _previewsCleared.fire();

  /// Clears resolver state together with its App Cache-backed disk entries.
  /// Running native work is generation-cancelled and awaited before the disk
  /// directory is wiped, so a completed clear leaves no late staging output.
  /// Follow it with [announcePreviewsCleared].
  static Future<void> clearPersistentCache() async {
    final keys = <String>{..._cache.keys, ..._pendingExtract.keys};
    for (final key in keys) {
      _cacheGeneration[key] = (_cacheGeneration[key] ?? 0) + 1;
      _cancelPendingExtraction(key);
      _cacheGeneration.remove(key);
    }
    while (_activeExtractions > 0) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    _cacheGeneration.clear();

    // The copies still to be made are let go, so the clear does not wait.
    for (final entry in _cache.values) {
      entry.retired = true;
    }
    _cache.clear();
    _pendingRefresh.clear();
    _pendingPreviewValidation.clear();
    await _previewValidationFuture;
    _failedExtract.clear();
    await Future.wait(_listWork.toList());

    final maintenance = _persistentMaintenanceFuture;
    if (maintenance != null) await maintenance;
    final directory = await _getPersistentCacheDirectory();
    await _clearDirectoryContents(directory);
  }

  @visibleForTesting
  static void setPersistentCacheDirectoryForTesting(Directory? directory) {
    if (_activeExtractions != 0 || _pendingExtract.isNotEmpty) {
      throw StateError('Cannot replace persistent cache while work is active');
    }
    _persistentCacheDirectoryOverride = directory;
    _persistentCacheRootFuture = null;
    _persistentCacheRootPath = directory == null
        ? null
        : _normalizedAbsolutePath(directory.path);
  }

  /// Simulates a process restart without deleting persistent preview files.
  @visibleForTesting
  static Future<void> resetMemoryStateForTesting({
    bool preservePersistentFiles = true,
  }) async {
    _persistentMaintenanceTimer?.cancel();
    _persistentMaintenanceTimer = null;
    final maintenance = _persistentMaintenanceFuture;
    if (maintenance != null) await maintenance;

    final keys = <String>{..._cache.keys, ..._pendingExtract.keys};
    for (final key in keys) {
      _cacheGeneration[key] = (_cacheGeneration[key] ?? 0) + 1;
      _cancelPendingExtraction(key);
    }
    while (_activeExtractions > 0) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }

    _cache.clear();
    _pendingExtract.clear();
    _foregroundExtractionQueue.clear();
    _backgroundExtractionQueue.clear();
    _droppedCallbacks.clear();
    _pendingRefresh.clear();
    _pendingPreviewValidation.clear();
    await _previewValidationFuture;
    await Future.wait(_listWork.toList());
    // The last copies may have asked for a sweep.
    _persistentMaintenanceTimer?.cancel();
    _persistentMaintenanceTimer = null;
    _validationClock = DateTime.now;
    _failedExtract.clear();
    _failedListCopies.clear();
    _publishedPreviews.clear();
    _persistentMaintenanceRequested = false;
    _listCoverWriter = writeListCover;
    _listCopyLimit = _listCopyTimeout;
    _maintenanceTimerFactory = Zone.root.createTimer;
    _cacheGeneration.clear();
    _drainScheduled = false;

    if (!preservePersistentFiles) {
      final directory = await _getPersistentCacheDirectory();
      await _clearDirectoryContents(directory);
    }
  }

  @visibleForTesting
  static Future<void> runPersistentCacheMaintenanceForTesting({
    int maxEntries = _maxPersistentCacheEntries,
    int maxBytes = _maxPersistentCacheBytes,
    int targetBytes = _persistentCacheSweepTargetBytes,
  }) async {
    final scheduled = _persistentMaintenanceFuture;
    if (scheduled != null) await scheduled;
    final directory = await _getPersistentCacheDirectory();
    await _runPersistentCacheMaintenance(
      directory,
      maxEntries: maxEntries,
      maxBytes: maxBytes,
      targetBytes: targetBytes,
    );
  }

  static void _touch(String cleanPath, _EmbeddedCoverCacheEntry entry) {
    _cache
      ..remove(cleanPath)
      ..[cleanPath] = entry;
  }

  static void _trimCacheIfNeeded() {
    while (_cache.length > _maxCacheEntries) {
      // The preview file stays: players and sessions may still show it.
      // Only the disk budget in _runPersistentCacheMaintenance removes it.
      final oldestKey = _cache.keys.first;
      _cache.remove(oldestKey);
      _cacheGeneration[oldestKey] = (_cacheGeneration[oldestKey] ?? 0) + 1;
      _cancelPendingExtraction(oldestKey);
      _cacheGeneration.remove(oldestKey);
      _pendingRefresh.remove(oldestKey);
      _pendingPreviewValidation.remove(oldestKey);
      _failedExtract.remove(oldestKey);
    }
  }

  static void _rememberFailedExtract(String cleanPath) {
    _failedExtract
      ..remove(cleanPath)
      ..[cleanPath] = _validationClock();
    while (_failedExtract.length > _maxFailedExtractEntries) {
      _failedExtract.remove(_failedExtract.keys.first);
    }
  }

  static void _validateCachedPreviewAsync(
    String cleanPath,
    _EmbeddedCoverCacheEntry entry, {
    VoidCallback? onChanged,
  }) {
    final existing = _pendingPreviewValidation[cleanPath];
    if (existing != null && identical(existing.entry, entry)) {
      if (onChanged != null) existing.callbacks.add(onChanged);
      return;
    }
    final lastValidated = entry.lastValidatedAt;
    if (lastValidated != null &&
        _validationClock().difference(lastValidated) <
            _previewValidationInterval) {
      return;
    }
    if (_pendingPreviewValidation.length >= _maxPendingPreviewValidations) {
      return; // A later visible cache hit can retry; extraction is unaffected.
    }
    final request = _PendingPreviewValidation(entry);
    if (onChanged != null) request.callbacks.add(onChanged);
    _pendingPreviewValidation[cleanPath] = request;
    _previewValidationFuture ??= Future.microtask(_drainPreviewValidations);
  }

  static Future<void> _drainPreviewValidations() async {
    try {
      while (_pendingPreviewValidation.isNotEmpty) {
        final batch = _pendingPreviewValidation.entries
            .take(_previewValidationBatchSize)
            .toList(growable: false);
        final safPaths = batch
            .where(
              (item) =>
                  isContentUri(item.key) &&
                  item.value.entry.sourceModTimeMillis != null,
            )
            .map((item) => item.key)
            .toList(growable: false);
        Map<String, int> safModTimes = const {};
        if (safPaths.isNotEmpty) {
          try {
            safModTimes = await PlatformBridge.getSafFileModTimes(safPaths);
          } catch (_) {
            // An unavailable provider is not evidence of changed artwork.
          }
        }
        await Future.wait(
          batch.map((item) async {
            final path = item.key;
            final request = item.value;
            final entry = request.entry;
            bool isCurrent() =>
                identical(_cache[path], entry) &&
                identical(_pendingPreviewValidation[path], request);
            try {
              if (!isCurrent()) return;
              var exists = true;
              for (final file in {entry.previewPath, entry.listPath}) {
                if (file != null && !await fileExists(file)) exists = false;
              }
              if (!isCurrent()) return;
              if (!exists) {
                _cache.remove(path);
                _failedExtract.remove(path);
                await _cleanupCacheEntry(entry);
                request.notify();
                return;
              }
              final cachedModTime = entry.sourceModTimeMillis;
              final currentModTime = cachedModTime == null
                  ? null
                  : isContentUri(path)
                  ? safModTimes[path]
                  : await readFileModTimeMillis(path);
              if (!isCurrent()) return;
              entry.lastValidatedAt = _validationClock();
              if (currentModTime != null &&
                  currentModTime > 0 &&
                  currentModTime != cachedModTime) {
                await _ensureCover(
                  path,
                  forceRefresh: true,
                  knownModTime: currentModTime,
                  onChanged: request.notify,
                  forList: !entry.originalWanted,
                );
              }
            } catch (_) {
              // Keep the cached preview on inconclusive I/O failures.
            } finally {
              if (identical(_pendingPreviewValidation[path], request)) {
                _pendingPreviewValidation.remove(path);
              }
            }
          }),
        );
      }
    } finally {
      _previewValidationFuture = null;
    }
  }

  @visibleForTesting
  static void setValidationClockForTesting(DateTime Function() clock) {
    _validationClock = clock;
  }

  @visibleForTesting
  static Future<void> waitForPreviewValidationForTesting() async {
    await _previewValidationFuture;
  }

  static Future<String?> _ensureCover(
    String cleanPath, {
    bool forceRefresh = false,
    int? knownModTime,
    VoidCallback? onChanged,
    bool isForeground = false,
    bool forList = false,
  }) {
    if (cleanPath.isEmpty) return Future<String?>.value();

    final inFlight = _pendingExtract[cleanPath];
    if (inFlight != null) {
      inFlight.join(onChanged, forList: forList);
      if (isForeground && !inFlight.started && !inFlight.isForeground) {
        inFlight.isForeground = true;
        if (_backgroundExtractionQueue.remove(inFlight)) {
          _foregroundExtractionQueue.addLast(inFlight);
        }
        _scheduleExtractionDrain();
      }
      return inFlight.future;
    }

    final cached = _cache[cleanPath];
    if (!forceRefresh && cached?.previewPath != null) {
      if (!forList) cached!.originalWanted = true;
      return Future<String?>.value(cached!.previewPath);
    }
    if (!forceRefresh && _failedExtract.containsKey(cleanPath)) {
      // A SAF provider may temporarily be offline or still opening its remote
      // file. Do not turn that failure into "no artwork" for the whole session.
      // Retry on demand, with a cooldown so scrolling cannot flood the NAS.
      // A plain file can fail as well, such as a read before the desktop
      // backend has started: playing or opening the song asks again, a list
      // does not, so files without a cover are not read at every scroll.
      final failedAt = _failedExtract[cleanPath]!;
      if ((!isContentUri(cleanPath) && !isForeground) ||
          _validationClock().difference(failedAt) < _failureRetryDelay) {
        return Future<String?>.value();
      }
      _failedExtract.remove(cleanPath);
    }

    final job = _PendingEmbeddedCoverExtraction(
      cleanPath: cleanPath,
      forceRefresh: forceRefresh,
      knownModTime: knownModTime,
      generation: _cacheGeneration[cleanPath] ?? 0,
      isForeground: isForeground,
    )..join(onChanged, forList: forList);
    if (forceRefresh) cached?.retired = true;
    _pendingExtract[cleanPath] = job;
    if (isForeground) {
      _foregroundExtractionQueue.addLast(job);
    } else {
      _backgroundExtractionQueue.addLast(job);
      _trimBackgroundExtractionQueue();
    }
    _scheduleExtractionDrain();
    return job.future;
  }

  static void _trimBackgroundExtractionQueue() {
    while (_backgroundExtractionQueue.length >
        _maxQueuedBackgroundExtractions) {
      final staleJob = _backgroundExtractionQueue.removeFirst();
      staleJob.cancelled = true;
      _droppedCallbacks.addAll(staleJob.callbacks);
      while (_droppedCallbacks.length > _maxDroppedCallbacks) {
        _droppedCallbacks.remove(_droppedCallbacks.first);
      }
      if (identical(_pendingExtract[staleJob.cleanPath], staleJob)) {
        _pendingExtract.remove(staleJob.cleanPath);
      }
      if (!staleJob.completer.isCompleted) {
        staleJob.completer.complete(null);
      }
    }
  }

  static void _scheduleExtractionDrain() {
    if (_drainScheduled) return;
    _drainScheduled = true;
    scheduleMicrotask(() {
      _drainScheduled = false;
      _drainExtractionQueue();
    });
  }

  static void _drainExtractionQueue() {
    while (_activeExtractions < _maxConcurrentExtractions) {
      final _PendingEmbeddedCoverExtraction? job;
      if (_foregroundExtractionQueue.isNotEmpty) {
        job = _foregroundExtractionQueue.removeFirst();
      } else if (_backgroundExtractionQueue.isNotEmpty) {
        job = _backgroundExtractionQueue.removeFirst();
      } else {
        if (_activeExtractions == 0 && _droppedCallbacks.isNotEmpty) {
          final dropped = _droppedCallbacks.toList();
          _droppedCallbacks.clear();
          for (final callback in dropped) {
            callback();
          }
        }
        return;
      }

      if (job.cancelled || !identical(_pendingExtract[job.cleanPath], job)) {
        if (!job.completer.isCompleted) job.completer.complete(null);
        continue;
      }

      job.started = true;
      _activeExtractions++;
      unawaited(_executeExtractionJob(job));
    }
  }

  static Future<void> _executeExtractionJob(
    _PendingEmbeddedCoverExtraction job,
  ) async {
    String? result;
    try {
      result = await _extractCover(job);
    } finally {
      if (!job.completer.isCompleted) job.completer.complete(result);
      if (identical(_pendingExtract[job.cleanPath], job)) {
        _pendingExtract.remove(job.cleanPath);
      }
      _activeExtractions--;
      _scheduleExtractionDrain();
    }
  }

  static bool _isCurrentExtraction(_PendingEmbeddedCoverExtraction job) {
    return !job.cancelled &&
        (_cacheGeneration[job.cleanPath] ?? 0) == job.generation;
  }

  static Future<String?> _extractCover(
    _PendingEmbeddedCoverExtraction job,
  ) async {
    final cleanPath = job.cleanPath;
    String? outputPath;
    try {
      if (!_isCurrentExtraction(job)) return null;
      final candidateModTime =
          job.knownModTime ?? await readFileModTimeMillis(cleanPath);
      final modTime = candidateModTime != null && candidateModTime > 0
          ? candidateModTime
          : null;
      if (!_isCurrentExtraction(job)) return null;

      final directory = await _getPersistentCacheDirectory();
      final persistentPath = p.join(
        directory.path,
        _persistentFileName(cleanPath, modTime),
      );
      // A list needs only the shared copy, which outlives the original.
      if (modTime != null && !job.forceRefresh && !job.wantsOriginal) {
        final listPath = await _findListCopy(persistentPath, cleanPath);
        if (!_isCurrentExtraction(job)) return null;
        if (listPath != null && !job.wantsOriginal) {
          // Whoever asks for the original from here on starts a new read.
          _pendingExtract.remove(cleanPath);
          _commit(
            job,
            _EmbeddedCoverCacheEntry(
              previewPath: null,
              sourceModTimeMillis: modTime,
              listPath: listPath,
            ),
          );
          _notifyCoverChanged(job);
          _schedulePersistentMaintenance(onlyFirst: true);
          return null;
        }
      }
      // Without a timestamp a disk copy cannot be validated: it is extracted
      // again once per memory miss and named by its content below.
      if (modTime != null &&
          !job.forceRefresh &&
          await _isReusablePersistentPreview(persistentPath, cleanPath)) {
        if (!_isCurrentExtraction(job)) return null;
        await _touchPersistentPreview(persistentPath);
        final next = _EmbeddedCoverCacheEntry(
          previewPath: persistentPath,
          sourceModTimeMillis: modTime,
        );
        _commit(job, next);
        _notifyCoverChanged(job);
        _schedulePersistentMaintenance(onlyFirst: true);
        return persistentPath;
      }

      outputPath = p.join(
        directory.path,
        '.${p.basenameWithoutExtension(persistentPath)}.stage_'
        '${DateTime.now().microsecondsSinceEpoch}_${_stagingSequence++}.jpg',
      );

      final result = await PlatformBridge.extractCoverToFile(
        cleanPath,
        outputPath,
      );

      if (!_isCurrentExtraction(job)) {
        await _cleanupCoverPath(outputPath);
        return null;
      }

      final outputFile = File(outputPath);
      final hasCover =
          result['error'] == null &&
          await outputFile.exists() &&
          await outputFile.length() > 0;
      if (!hasCover) {
        _rememberFailedExtract(cleanPath);
        if (job.forceRefresh) {
          final previous = _cache.remove(cleanPath);
          if (previous != null) await _cleanupCacheEntry(previous);
          await _deletePersistentVariantsForSource(cleanPath);
          _notifyCoverChanged(job);
        }
        await _cleanupCoverPath(outputPath);
        return null;
      }

      if (!_isCurrentExtraction(job)) {
        await _cleanupCoverPath(outputPath);
        return null;
      }

      // An unchanged cover keeps its path; an edited one gets a new path, so
      // no decoded image of the old cover is shown for it.
      final targetPath = modTime != null
          ? persistentPath
          : p.join(
              directory.path,
              _persistentFileName(
                cleanPath,
                null,
                content: await _contentHash(outputPath),
              ),
            );
      if (!_isCurrentExtraction(job)) {
        await _cleanupCoverPath(outputPath);
        return null;
      }
      final listHash = modTime == null || job.forceRefresh
          ? null
          : await _storedListHash(targetPath, cleanPath);
      // Known before the file is there, so no sweep takes it for an old one.
      _publishedPreviews[_persistentFilePrefix(cleanPath)] = p.basename(
        targetPath,
      );
      final finalPath = await _publishPersistentPreview(
        stagingPath: outputPath,
        targetPath: targetPath,
        cleanPath: cleanPath,
        listHash: listHash,
      );
      outputPath = finalPath;

      if (!_isCurrentExtraction(job)) {
        await _cleanupCoverPath(finalPath);
        return null;
      }

      final previous = _cache[cleanPath];
      final next = _EmbeddedCoverCacheEntry(
        previewPath: finalPath,
        sourceModTimeMillis: modTime,
      );
      _commit(job, next);

      if (previous != null && previous.previewPath != finalPath) {
        await _cleanupCacheEntry(previous);
      }
      _schedulePersistentMaintenance();
      _notifyCoverChanged(job);
      return finalPath;
    } catch (_) {
      if (_isCurrentExtraction(job)) {
        _rememberFailedExtract(cleanPath);
        if (job.forceRefresh) {
          final previous = _cache.remove(cleanPath);
          if (previous != null) await _cleanupCacheEntry(previous);
          await _deletePersistentVariantsForSource(cleanPath);
          _notifyCoverChanged(job);
        }
      }
      await _cleanupCoverPath(outputPath);
      return null;
    }
  }

  /// Makes [next] the entry of the job's song, keeping what lists show.
  static void _commit(
    _PendingEmbeddedCoverExtraction job,
    _EmbeddedCoverCacheEntry next,
  ) {
    final previous = _cache[job.cleanPath];
    next.originalWanted = job.wantsOriginal || previous?.originalWanted == true;
    if (!job.forceRefresh &&
        previous?.sourceModTimeMillis == next.sourceModTimeMillis) {
      next.listPath ??= previous?.listPath;
    }
    _touch(job.cleanPath, next);
    _failedExtract.remove(job.cleanPath);
    _trimCacheIfNeeded();
  }

  static void _notifyCoverChanged(_PendingEmbeddedCoverExtraction job) {
    for (final callback in job.callbacks.toList(growable: false)) {
      try {
        callback();
      } catch (_) {}
    }
  }

  /// Makes the copy of [entry] lists show the next time the song is read.
  static void _prepareListCopy(
    String cleanPath,
    _EmbeddedCoverCacheEntry entry,
  ) {
    final preview = entry.previewPath;
    // Without a time stamp the song is not known again the next time.
    if (entry.copyAsked ||
        preview == null ||
        entry.sourceModTimeMillis == null) {
      return;
    }
    entry.copyAsked = true;
    late final Future<void> work;
    work = () async {
      try {
        await _noteListCopy(cleanPath, entry, preview);
      } catch (_) {
        // Lists go on showing the original.
      }
      _listWork.remove(work);
    }();
    _listWork.add(work);
  }

  static Future<void> _noteListCopy(
    String cleanPath,
    _EmbeddedCoverCacheEntry entry,
    String preview,
  ) async {
    final stored = await _storedListHash(preview, cleanPath);
    final hash =
        stored ??
        (await hashFileSha256(
          preview,
        ).timeout(_listCopyLimit)).substring(0, 32);
    final target = p.join(p.dirname(preview), '$_listCopyPrefix$hash.jpg');
    final made = await (_pendingListCopies[hash] ??=
        _makeListCopy(entry, preview, target).whenComplete(() {
          _pendingListCopies.remove(hash);
        }));
    if (made &&
        stored == null &&
        !entry.retired &&
        identical(_cache[cleanPath], entry)) {
      await _writeSourceSidecar(preview, cleanPath, listHash: hash);
    }
  }

  static Future<bool> _makeListCopy(
    _EmbeddedCoverCacheEntry entry,
    String source,
    String target,
  ) async {
    if (await _hasContent(target)) {
      await _touchPersistentPreview(target);
      return true;
    }
    if (_failedListCopies.contains(target)) return false;
    // One at a time: a list asks for a screenful of albums at once. The last
    // one asked for goes first, as the others may have scrolled away.
    if (_listCopyRuns) {
      final turn = Completer<void>();
      _listCopyTurns.add(turn);
      await turn.future;
    }
    _listCopyRuns = true;
    try {
      if (entry.retired) return false;
      final copy = await _listCoverWriter(
        source,
        p.join(
          p.dirname(target),
          '.${p.basenameWithoutExtension(target)}.stage_'
          '${DateTime.now().microsecondsSinceEpoch}_${_stagingSequence++}',
        ),
      ).timeout(_listCopyLimit);
      if (copy == null) {
        _failedListCopies.add(target);
        return false;
      }
      // The original may have been replaced while it was read.
      if (entry.retired) {
        await _deleteFileIfPresent(copy);
        return false;
      }
      await copy.rename(target);
      _schedulePersistentMaintenance();
      return true;
    } catch (_) {
      _failedListCopies.add(target);
      return false;
    } finally {
      _listCopyRuns = _listCopyTurns.isNotEmpty;
      if (_listCopyRuns) _listCopyTurns.removeLast().complete();
    }
  }

  @visibleForTesting
  static void setListCoverWriterForTesting(
    Future<File?> Function(String source, String stem) writer, {
    Duration limit = _listCopyTimeout,
  }) {
    _listCoverWriter = writer;
    _listCopyLimit = limit;
  }

  /// What lists show of [filePath], after the copy for the next time is made.
  @visibleForTesting
  static Future<String?> listCoverForTesting(String filePath) async {
    resolve(filePath, width: listCoverSize);
    await Future.wait(_listWork.toList());
    return resolve(filePath, width: listCoverSize);
  }

  @visibleForTesting
  static void setMaintenanceTimerForTesting(
    Timer Function(Duration, void Function()) factory,
  ) => _maintenanceTimerFactory = factory;

  static void _cancelPendingExtraction(String cleanPath) {
    final job = _pendingExtract.remove(cleanPath);
    if (job == null) return;
    job.cancelled = true;
    if (!job.started) {
      _foregroundExtractionQueue.remove(job);
      _backgroundExtractionQueue.remove(job);
    }
    if (!job.completer.isCompleted) job.completer.complete(null);
  }

  static Future<Directory> _getPersistentCacheDirectory() async {
    final override = _persistentCacheDirectoryOverride;
    final String rootPath;
    if (override != null) {
      rootPath = override.path;
    } else {
      final future = _persistentCacheRootFuture ??= () async {
        final appCache = await getApplicationCacheDirectory();
        return p.join(appCache.path, _persistentCacheDirectoryName);
      }();
      rootPath = await future;
    }

    final directory = Directory(rootPath);
    _persistentCacheRootPath = _normalizedAbsolutePath(rootPath);
    if (!await directory.exists()) await directory.create(recursive: true);
    return directory;
  }

  /// A source without a timestamp (null [modTime]) is named `_0_<content>`
  /// by a hash of the extracted preview.
  static String _persistentFileName(
    String cleanPath,
    int? modTime, {
    String? content,
  }) {
    return '${_persistentFilePrefix(cleanPath)}'
        '${(modTime ?? 0).toRadixString(16)}'
        '${content == null ? '' : '_$content'}.jpg';
  }

  static String _persistentFilePrefix(String cleanPath) =>
      '${_persistentCacheVersion}_${_stablePathHash(cleanPath)}_';

  static Future<String> _contentHash(String path) async {
    return (await hashFileSha256(path)).substring(0, 16);
  }

  /// Two independently mixed 63-bit FNV-1a lanes keep filenames compact.
  /// The exact source path is also stored in a sidecar and verified on every
  /// disk hit, so even a theoretical hash collision cannot serve wrong art.
  static String _stablePathHash(String value) {
    const mask = 0x7fffffffffffffff;
    const prime = 0x100000001b3;
    var first = 0x4bf29ce484222325;
    var second = 0x6c62272e07bb0142;
    for (final byte in utf8.encode(value)) {
      first ^= byte;
      first = (first * prime) & mask;
      second ^= (byte + 0x9d) & 0xff;
      second = ((second * prime) + 0x9e3779b9) & mask;
    }
    return '${first.toRadixString(16).padLeft(16, '0')}'
        '${second.toRadixString(16).padLeft(16, '0')}';
  }

  static String _persistentSourceSidecarPath(String previewPath) =>
      '$previewPath.source';

  static final _listHashPattern = RegExp(r'^[0-9a-f]{32}$');

  /// A sidecar holds the song's path and, once a list has asked, on a second
  /// line the name of the shared copy. It stays when the original is swept.
  static ({bool matches, String? listHash}) _parseSource(
    String content,
    String cleanPath,
  ) {
    if (content == cleanPath) return (matches: true, listHash: null);
    if (content.startsWith('$cleanPath\n')) {
      final hash = content.substring(cleanPath.length + 1);
      if (_listHashPattern.hasMatch(hash)) {
        return (matches: true, listHash: hash);
      }
    }
    return (matches: false, listHash: null);
  }

  static Future<String?> _storedListHash(
    String previewPath,
    String cleanPath,
  ) async {
    try {
      final sidecar = File(_persistentSourceSidecarPath(previewPath));
      return _parseSource(await sidecar.readAsString(), cleanPath).listHash;
    } on FileSystemException {
      return null;
    }
  }

  static bool _isListCopy(String path) =>
      p.basename(path).startsWith(_listCopyPrefix);

  static Future<bool> _hasContent(String path) async {
    final stat = await File(path).stat();
    return stat.type == FileSystemEntityType.file && stat.size > 0;
  }

  /// The shared copy made earlier for the song whose original is, or was, at
  /// [previewPath].
  static Future<String?> _findListCopy(
    String previewPath,
    String cleanPath,
  ) async {
    final hash = await _storedListHash(previewPath, cleanPath);
    if (hash == null) return null;
    final path = p.join(p.dirname(previewPath), '$_listCopyPrefix$hash.jpg');
    if (!await _hasContent(path)) return null;
    await _touchPersistentPreview(path);
    return path;
  }

  static Future<bool> _isReusablePersistentPreview(
    String previewPath,
    String cleanPath,
  ) async {
    final preview = File(previewPath);
    final sidecar = File(_persistentSourceSidecarPath(previewPath));
    try {
      if (!await preview.exists() || await preview.length() <= 0) return false;
      if (!await sidecar.exists()) return false;
      if (!_parseSource(await sidecar.readAsString(), cleanPath).matches) {
        return false;
      }
      final input = await preview.open();
      try {
        final header = await input.read(4);
        // Older ID3 extraction could cache an extra NUL before JPEG data.
        return !(header.length == 4 &&
            header[0] == 0 &&
            header[1] == 0xff &&
            header[2] == 0xd8 &&
            header[3] == 0xff);
      } finally {
        await input.close();
      }
    } catch (_) {
      return false;
    }
  }

  static Future<String> _publishPersistentPreview({
    required String stagingPath,
    required String targetPath,
    required String cleanPath,
    String? listHash,
  }) async {
    await _writeSourceSidecar(targetPath, cleanPath, listHash: listHash);
    // Rename replaces the target atomically, so readers never miss it.
    await File(stagingPath).rename(targetPath);
    return targetPath;
  }

  static Future<void> _writeSourceSidecar(
    String previewPath,
    String cleanPath, {
    String? listHash,
  }) async {
    final sidecar = File(_persistentSourceSidecarPath(previewPath));
    final sidecarStaging = File(
      '${sidecar.path}.stage_${DateTime.now().microsecondsSinceEpoch}_'
      '${_stagingSequence++}',
    );
    try {
      await sidecarStaging.writeAsString(
        listHash == null ? cleanPath : '$cleanPath\n$listHash',
        flush: true,
      );
      if (await sidecar.exists()) await sidecar.delete();
      await sidecarStaging.rename(sidecar.path);
    } finally {
      await _deleteFileIfPresent(sidecarStaging);
    }
  }

  static Future<void> _touchPersistentPreview(String previewPath) async {
    try {
      await File(previewPath).setLastModified(DateTime.now());
    } catch (_) {}
  }

  /// Every file added is followed by a sweep, at most one per interval: a
  /// sweep lists the whole folder. A disk hit adds nothing and asks for the
  /// first one of a session only.
  static void _schedulePersistentMaintenance({bool onlyFirst = false}) {
    if (_persistentMaintenanceTimer != null) return;
    if (onlyFirst && _persistentMaintenanceRequested) return;
    _persistentMaintenanceRequested = true;
    _persistentMaintenanceTimer = _maintenanceTimerFactory(
      _persistentMaintenanceInterval,
      () {
        _persistentMaintenanceTimer = null;
        _startPersistentMaintenance();
      },
    );
  }

  static void _startPersistentMaintenance() {
    final running = _persistentMaintenanceFuture;
    late final Future<void> future;
    future = () async {
      try {
        await running;
        final directory = await _getPersistentCacheDirectory();
        await _runPersistentCacheMaintenance(
          directory,
          maxEntries: _maxPersistentCacheEntries,
          maxBytes: _maxPersistentCacheBytes,
          targetBytes: _persistentCacheSweepTargetBytes,
        );
      } catch (_) {
        // The next file added asks for another sweep.
      } finally {
        if (identical(_persistentMaintenanceFuture, future)) {
          _persistentMaintenanceFuture = null;
        }
      }
    }();
    _persistentMaintenanceFuture = future;
  }

  static Future<void> _runPersistentCacheMaintenance(
    Directory directory, {
    required int maxEntries,
    required int maxBytes,
    required int targetBytes,
  }) async {
    if (maxEntries < 0 || maxBytes < 0 || targetBytes < 0) {
      throw ArgumentError('Persistent cache limits must not be negative');
    }
    if (!await directory.exists()) return;

    final originals = <File>[];
    final listCopies = <File>[];
    final sources = <File>[];
    final stats = <String, FileStat>{};
    var totalSize = 0;
    var copiesSize = 0;
    final now = DateTime.now();
    final published = Map.of(_publishedPreviews);
    _publishedPreviews.clear();
    final songPrefix = RegExp('^${_persistentCacheVersion}_[0-9a-f]{32}_');

    await for (final entity in directory.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      try {
        if (name.startsWith('v1_') && name.endsWith('.jpg')) {
          await entity.delete();
          await _deleteFileIfPresent(
            File(_persistentSourceSidecarPath(entity.path)),
          );
          continue;
        }
        final isAbandonedImageStage =
            name.startsWith('.$_persistentCacheVersion') &&
            name.contains('.stage_');
        final isAbandonedSidecarStage = name.contains('.jpg.source.stage_');
        if (isAbandonedImageStage || isAbandonedSidecarStage) {
          final stat = await entity.stat();
          if (now.difference(stat.modified) > const Duration(hours: 1)) {
            await entity.delete();
          }
          continue;
        }
        final prefix = songPrefix.stringMatch(name);
        final newest = _publishedPreviews[prefix] ?? published[prefix];
        if (newest != null && name != newest && name != '$newest.source') {
          await entity.delete();
          continue;
        }
        if (name.endsWith('.jpg.source')) {
          sources.add(entity);
          continue;
        }
        if (!name.startsWith('${_persistentCacheVersion}_') ||
            !name.endsWith('.jpg')) {
          continue;
        }
        final stat = await entity.stat();
        (_isListCopy(name) ? listCopies : originals).add(entity);
        stats[entity.path] = stat;
        totalSize += stat.size;
        if (_isListCopy(name)) copiesSize += stat.size;
      } catch (_) {}
    }
    await _trimSourcesWithoutPreview(sources, stats);

    // The large originals make room, as the player reads one again from its
    // song. The small copies serve whole screens of a list and only keep to a
    // quarter of the space, also when no original may go.
    if (copiesSize > maxBytes ~/ 4) {
      _sortByAge(listCopies, stats);
      for (final file in listCopies) {
        if (copiesSize <= targetBytes ~/ 4) break;
        if (!_release(file.path)) continue;
        try {
          await file.delete();
          copiesSize -= stats[file.path]!.size;
          totalSize -= stats[file.path]!.size;
        } catch (_) {}
      }
    }

    var remainingEntries = originals.length;
    if (remainingEntries <= maxEntries && totalSize <= maxBytes) return;
    final byteGoal = totalSize > maxBytes ? targetBytes : maxBytes;
    _sortByAge(originals, stats);
    for (final file in originals) {
      if (remainingEntries <= maxEntries && totalSize <= byteGoal) break;
      if (!_release(file.path)) continue;
      try {
        await file.delete();
        remainingEntries--;
        totalSize -= stats[file.path]!.size;
        await _dropPlainSource(file.path);
      } catch (_) {}
    }
  }

  static void _sortByAge(List<File> files, Map<String, FileStat> stats) =>
      files.sort(
        (a, b) => stats[a.path]!.modified.compareTo(stats[b.path]!.modified),
      );

  /// Takes [path] back from the entries that only noted it. False when a
  /// player, a page or a list was given the file.
  static bool _release(String path) {
    // The names are unique, and a sweep asks for hundreds of them.
    final name = p.basename(path);
    bool isTarget(String? other) => other != null && other.endsWith(name);
    final noted = <_EmbeddedCoverCacheEntry>[];
    for (final entry in _cache.values) {
      if (isTarget(entry.listPath)) return false;
      if (!isTarget(entry.previewPath)) continue;
      if (entry.originalWanted || entry.listPath == null) return false;
      noted.add(entry);
    }
    for (final entry in noted) {
      entry.previewPath = null;
    }
    return true;
  }

  /// Deletes the sidecar of a swept original unless it names a shared copy.
  static Future<void> _dropPlainSource(String previewPath) async {
    final sidecar = File(_persistentSourceSidecarPath(previewPath));
    try {
      final lines = (await sidecar.readAsString()).split('\n');
      if (lines.length > 1 && _listHashPattern.hasMatch(lines.last)) return;
    } on FileSystemException {
      return;
    }
    await _deleteFileIfPresent(sidecar);
  }

  /// Sidecars left without their original still lead lists to the shared
  /// copy; only the latest ones are kept.
  static Future<void> _trimSourcesWithoutPreview(
    List<File> sources,
    Map<String, FileStat> previews,
  ) async {
    final alone = [
      for (final source in sources)
        if (!previews.containsKey(
          source.path.substring(0, source.path.length - '.source'.length),
        ))
          source,
    ];
    if (alone.length <= _maxSourcesWithoutPreview) return;
    final written = <String, DateTime>{};
    for (final source in alone) {
      written[source.path] = (await source.stat()).modified;
    }
    alone.sort((a, b) => written[b.path]!.compareTo(written[a.path]!));
    for (final source in alone.skip(_maxSourcesWithoutPreview)) {
      await _deleteFileIfPresent(source);
    }
  }

  static Future<void> _deletePersistentVariantsForSource(
    String cleanPath,
  ) async {
    final directory = await _getPersistentCacheDirectory();
    final prefix = _persistentFilePrefix(cleanPath);
    _publishedPreviews.remove(prefix);
    try {
      await for (final entity in directory.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        final isSidecar = name.endsWith('.jpg.source');
        if (!name.startsWith(prefix) ||
            (!isSidecar && !name.endsWith('.jpg'))) {
          continue;
        }

        final sidecar = isSidecar
            ? entity
            : File(_persistentSourceSidecarPath(entity.path));
        if (await sidecar.exists()) {
          try {
            if (!_parseSource(
              await sidecar.readAsString(),
              cleanPath,
            ).matches) {
              continue;
            }
          } catch (_) {
            continue;
          }
        }
        if (!isSidecar) await _deleteFileIfPresent(entity);
        await _deleteFileIfPresent(sidecar);
      }
    } catch (_) {}
  }

  static bool _isPathInsidePersistentRoot(String candidatePath) {
    final root = _persistentCacheRootPath;
    if (root == null) return false;
    try {
      final candidate = _normalizedAbsolutePath(candidatePath);
      return p.equals(candidate, root) || p.isWithin(root, candidate);
    } catch (_) {
      return false;
    }
  }

  static String _normalizedAbsolutePath(String path) =>
      p.normalize(p.absolute(path));

  static Future<void> _cleanupCacheEntry(_EmbeddedCoverCacheEntry entry) =>
      _cleanupCoverPath(entry.previewPath);

  /// Only files inside the persistent root are ever deleted here.
  static Future<void> _cleanupCoverPath(String? coverPath) async {
    if (coverPath == null ||
        coverPath.isEmpty ||
        !_isPathInsidePersistentRoot(coverPath)) {
      return;
    }
    await _deleteFileIfPresent(File(coverPath));
    await _deleteFileIfPresent(File(_persistentSourceSidecarPath(coverPath)));
  }

  static Future<void> _deleteFileIfPresent(File file) async {
    await deleteFileQuietly(file);
  }

  static Future<void> _clearDirectoryContents(Directory directory) async {
    if (!await directory.exists()) {
      await directory.create(recursive: true);
      return;
    }
    try {
      await for (final entity in directory.list(followLinks: false)) {
        try {
          await entity.delete(recursive: true);
        } catch (_) {}
      }
    } catch (_) {}
    if (!await directory.exists()) await directory.create(recursive: true);
  }
}
