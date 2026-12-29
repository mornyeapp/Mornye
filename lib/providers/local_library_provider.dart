import 'dart:async';
import 'dart:io';
import 'dart:math' show max, min;
import 'package:mornye/utils/saf_display_path.dart';
import 'package:flutter/painting.dart' show PaintingBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path/path.dart' as p;
import 'package:mornye/models/library_scan_failure.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/library_album_artwork_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/cover_store.dart';
import 'package:mornye/services/downloaded_embedded_cover_resolver.dart';
import 'package:mornye/services/library_cleanup.dart';
import 'package:mornye/services/library_collections_database.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/library_scan_intake.dart';
import 'package:mornye/services/network_library_scanner.dart';
import 'package:mornye/services/network_storage_service.dart';
import 'package:mornye/services/notification_service.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/file_access.dart';
import 'package:mornye/utils/local_library_scan_prefs.dart';
import 'package:mornye/utils/progress_stream_poller.dart';

part 'local_library_provider_sources.dart';
part 'local_library_provider_scan.dart';
part 'local_library_provider_covers.dart';

final _log = AppLogger('LocalLibrary');

const _excludedDownloadedCountKey = 'local_library_excluded_downloaded_count';
final _prefs = SharedPreferences.getInstance();

class LocalLibraryState {
  final bool isLoading;
  final bool loadFailed;
  final bool isScanning;
  final bool scanIsFinalizing;
  final bool scanIsPaused;
  final double scanProgress;
  final String? scanCurrentFile;
  final int scanTotalFiles;
  final int scannedFiles;
  final int scanErrorCount;
  final bool scanWasCancelled;
  final int totalCount;
  final int loadedIndexVersion;
  final DateTime? lastScannedAt;
  final List<LocalLibrarySource> sources;
  final String? scanningSourceId;
  final int excludedDownloadedCount;

  /// Files the last scan of each source could not read, by source ID.
  final Map<String, LibraryScanFailures> scanFailures;
  final Set<String> _trackKeySet;
  final Set<String> _isrcSet;

  LocalLibraryState({
    this.isLoading = false,
    this.loadFailed = false,
    this.isScanning = false,
    this.scanIsFinalizing = false,
    this.scanIsPaused = false,
    this.scanProgress = 0,
    this.scanCurrentFile,
    this.scanTotalFiles = 0,
    this.scannedFiles = 0,
    this.scanErrorCount = 0,
    this.scanWasCancelled = false,
    this.totalCount = 0,
    this.loadedIndexVersion = 0,
    this.lastScannedAt,
    this.sources = const <LocalLibrarySource>[],
    this.scanningSourceId,
    this.excludedDownloadedCount = 0,
    this.scanFailures = const {},
    Set<String>? trackKeySet,
    Set<String>? isrcSet,
  }) : _trackKeySet = trackKeySet ?? const <String>{},
       _isrcSet = isrcSet ?? const <String>{};

  bool hasIsrc(String isrc) => _isrcSet.contains(isrc);

  bool hasTrack(String trackName, String artistName) {
    final key = LibraryDatabase.matchKeyFor(trackName, artistName);
    return _trackKeySet.contains(key);
  }

  bool existsInLibrary({String? isrc, String? trackName, String? artistName}) {
    if (isrc != null && isrc.isNotEmpty && hasIsrc(isrc)) {
      return true;
    }
    if (trackName != null && artistName != null) {
      return hasTrack(trackName, artistName);
    }
    return false;
  }

  LocalLibraryState copyWith({
    bool? isLoading,
    bool? loadFailed,
    bool? isScanning,
    bool? scanIsFinalizing,
    bool? scanIsPaused,
    double? scanProgress,
    String? scanCurrentFile,
    int? scanTotalFiles,
    int? scannedFiles,
    int? scanErrorCount,
    bool? scanWasCancelled,
    int? totalCount,
    int? loadedIndexVersion,
    DateTime? lastScannedAt,
    bool clearLastScannedAt = false,
    List<LocalLibrarySource>? sources,
    String? scanningSourceId,
    bool clearScanningSourceId = false,
    int? excludedDownloadedCount,
    Map<String, LibraryScanFailures>? scanFailures,
    Set<String>? trackKeySet,
    Set<String>? isrcSet,
  }) {
    return LocalLibraryState(
      isLoading: isLoading ?? this.isLoading,
      loadFailed: loadFailed ?? this.loadFailed,
      isScanning: isScanning ?? this.isScanning,
      scanIsFinalizing: scanIsFinalizing ?? this.scanIsFinalizing,
      scanIsPaused: scanIsPaused ?? this.scanIsPaused,
      scanProgress: scanProgress ?? this.scanProgress,
      scanCurrentFile: scanCurrentFile ?? this.scanCurrentFile,
      scanTotalFiles: scanTotalFiles ?? this.scanTotalFiles,
      scannedFiles: scannedFiles ?? this.scannedFiles,
      scanErrorCount: scanErrorCount ?? this.scanErrorCount,
      scanWasCancelled: scanWasCancelled ?? this.scanWasCancelled,
      totalCount: totalCount ?? this.totalCount,
      loadedIndexVersion: loadedIndexVersion ?? this.loadedIndexVersion,
      lastScannedAt: clearLastScannedAt
          ? null
          : lastScannedAt ?? this.lastScannedAt,
      sources: sources ?? this.sources,
      scanningSourceId: clearScanningSourceId
          ? null
          : scanningSourceId ?? this.scanningSourceId,
      excludedDownloadedCount:
          excludedDownloadedCount ?? this.excludedDownloadedCount,
      scanFailures: scanFailures ?? this.scanFailures,
      trackKeySet: trackKeySet ?? _trackKeySet,
      isrcSet: isrcSet ?? _isrcSet,
    );
  }
}

typedef LocalLibraryAvailabilityProbe =
    Future<bool?> Function(String path, {String? bookmark});

/// Whether the songs of the `network://` source [source] (its host) show:
/// true or false, or null to keep them as they are. Mornye Link decides it,
/// so a paired device's songs hide while it is not connected.
typedef NetworkSourceAvailability = bool? Function(String source);

class LocalLibraryNotifier extends Notifier<LocalLibraryState> {
  LocalLibraryNotifier({
    LibraryDatabase? database,
    LocalLibraryAvailabilityProbe? availabilityProbe,
    NetworkStorageService? networkStorage,
  }) : _db = database ?? LibraryDatabase.instance,
       _networkStorage = networkStorage ?? NetworkStorageService.instance,
       _availabilityProbe = availabilityProbe;

  final LibraryDatabase _db;
  final NetworkStorageService _networkStorage;
  void Function()? _unsubscribeNetworkRemoval;
  final LocalLibraryAvailabilityProbe? _availabilityProbe;

  /// Network outages are transient: without a decision here a network
  /// source keeps its state, so its indexed songs stay visible.
  NetworkSourceAvailability? _networkAvailability;
  final NotificationService _notificationService = NotificationService();
  int _songsBeforeScan = 0;
  static const _progressPollingInterval = Duration(milliseconds: 350);
  static const _progressStreamBootstrapTimeout = Duration(milliseconds: 900);
  late final ProgressStreamPoller<Map<String, dynamic>> _progressPoller =
      ProgressStreamPoller<Map<String, dynamic>>(
        streamProvider: PlatformBridge.libraryScanProgressStream,
        pollProvider: PlatformBridge.getLibraryScanProgress,
        onProgress: _handleLibraryScanProgress,
        pollingInterval: _progressPollingInterval,
        bootstrapTimeout: _progressStreamBootstrapTimeout,
        onStreamProcessingError: (e) =>
            _log.w('Library scan progress stream processing failed: $e'),
        onStreamFailed: (error) => _log.w(
          'Library scan progress stream failed, fallback to polling: $error',
        ),
        onStreamTimeout: () =>
            _log.w('Library scan progress stream timeout, fallback to polling'),
        onPollError: (e) => _log.w('Library scan progress polling failed: $e'),
      );
  bool _isLoaded = false;
  bool _hasLoadedFromDatabase = false;
  Future<void>? _loadFuture;
  Future<void>? _scanRecovery;
  Future<void> _scanNotificationTail = Future<void>.value();
  bool _scanCancelRequested = false;
  bool _scanPauseRequested = false;
  bool _scanInProgress = false;
  bool _scanNotificationsEnabled = true;

  /// New and changed files read since [checkForNewSongs] last began.
  int _filesRead = 0;
  Future<void>? _scanCompletion;
  NetworkLibraryScanner? _networkScanner;

  /// Stores a first scan's songs as they are found; null in later scans.
  LibraryScanIntake? _scanIntake;
  String? _activeScanPath;
  String? _activeScanSourceId;
  String? _nativeLibraryRequestId;
  final Set<String> _pendingReconnectScans = {};
  bool _drainingReconnectScans = false;
  StreamSubscription<void>? _storageEventsSubscription;
  Timer? _storageEventDebounce;
  Timer? _downloadScanTimer;
  final _downloadScanSources = <String>{};
  bool _scanningDownloadSources = false;
  Timer? _availabilityRetry;
  int _availabilityRetryCount = 0;
  int _sourceVersion = 0;
  int _availabilityRequestVersion = 0;
  bool _scanReconnectedOnRefresh = false;
  Future<void>? _availabilityRefreshFuture;
  Future<({List<String> reconnected, bool changed, int requestVersion})>?
  _availabilityCheckFuture;
  static const _scanNotificationHeartbeat = Duration(seconds: 4);
  int _lastScanNotificationPercent = -1;
  int _lastScanNotificationTotalFiles = -1;
  DateTime _lastScanNotificationAt = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  LocalLibraryState build() {
    _unsubscribeNetworkRemoval = _networkStorage.connectionRemovals.subscribe(
      _onNetworkConnectionRemoved,
    );
    ref.onDispose(() {
      _unsubscribeNetworkRemoval?.call();
      _scanCancelRequested = true;
      _scanPauseRequested = false;
      _pendingReconnectScans.clear();
      _downloadScanTimer?.cancel();
      _downloadScanSources.clear();
      unawaited(
        _networkScanner?.cancelPending().catchError((Object error) {
          _log.w('Failed to cancel disposed network scan reads: $error');
        }),
      );
      if (_scanInProgress) {
        final requestId = _nativeLibraryRequestId;
        if (requestId != null) {
          unawaited(
            PlatformBridge.cancelNativeDataJob(requestId).catchError((
              Object error,
            ) {
              _log.w('Failed to cancel disposed library ingestion: $error');
            }),
          );
        }
        unawaited(
          PlatformBridge.cancelLibraryScan().catchError((Object error) {
            _log.w('Failed to cancel disposed library scan: $error');
          }),
        );
      }
      _progressPoller.stop();
      _storageEventsSubscription?.cancel();
      _storageEventDebounce?.cancel();
      _availabilityRetry?.cancel();
    });

    if (Platform.isAndroid) {
      _storageEventsSubscription = PlatformBridge.libraryStorageEvents().listen(
        (_) {
          _storageEventDebounce?.cancel();
          _storageEventDebounce = Timer(
            const Duration(milliseconds: 900),
            () => refreshSourceAvailability(scanReconnected: true),
          );
        },
        onError: (Object e) =>
            _log.w('Library storage event stream failed: $e'),
      );
    }

    Future.microtask(_ensureLoadedFromDatabase);
    return LocalLibraryState(isLoading: true);
  }

  Future<void> _ensureLoadedFromDatabase() {
    if (!ref.mounted || _hasLoadedFromDatabase) {
      return Future<void>.value();
    }
    return _loadFuture ??= _loadFromDatabase();
  }

  Future<void> _loadFromDatabase() async {
    if (_hasLoadedFromDatabase) return;
    if (_isLoaded) {
      return _loadFuture ?? Future<void>.value();
    }
    _isLoaded = true;
    state = state.copyWith(isLoading: true, loadFailed: false);

    try {
      await _recoverInterruptedScan();
      if (!ref.mounted) return;
      // Folder configuration is independent of the potentially expensive
      // track index and storage probes. Publish it before either can fail.
      final configuredSources = await _db.getSources();
      if (!ref.mounted) return;
      state = state.copyWith(sources: configuredSources);
      await ref.read(settingsProvider.notifier).ensureLoaded();
      await _migrateLegacySource();
      final reconnectedSources = await _refreshSourceAvailabilityInDatabase();
      while (ref.mounted) {
        final sourceVersion = _sourceVersion;
        final sources = await _db.getSources();
        if (!ref.mounted) return;
        if (sourceVersion != _sourceVersion) continue;
        state = state.copyWith(sources: sources);
        final summary = await Future.wait<Object>([
          _db.getCount(),
          _db.getLookupIndex(),
        ]);
        final prefsFuture = _prefs;
        final count = summary[0] as int;
        final lookupIndex = summary[1] as LocalLibraryLookupIndex;

        DateTime? lastScannedAt;
        var excludedDownloadedCount = 0;
        var scanFailures = const <String, LibraryScanFailures>{};
        try {
          final prefs = await prefsFuture;
          lastScannedAt = readLocalLibraryLastScannedAt(prefs);
          excludedDownloadedCount =
              prefs.getInt(_excludedDownloadedCountKey) ?? 0;
          scanFailures = readLocalLibraryScanFailures(prefs);
        } catch (e) {
          _log.w('Failed to load lastScannedAt: $e');
        }

        if (!ref.mounted) return;
        if (sourceVersion != _sourceVersion) {
          if (_hasLoadedFromDatabase) break;
          continue;
        }
        state = state.copyWith(
          totalCount: count,
          loadedIndexVersion: state.loadedIndexVersion + 1,
          lastScannedAt: lastScannedAt,
          excludedDownloadedCount: excludedDownloadedCount,
          scanFailures: scanFailures,
          sources: sources,
          trackKeySet: lookupIndex.matchKeys,
          isrcSet: lookupIndex.isrcs,
        );
        ref.read(localLibraryIndexRevisionProvider.notifier)._bump();
        _log.i(
          'Loaded local library summary: $count items, lastScannedAt: '
          '$lastScannedAt, excludedDownloadedCount: $excludedDownloadedCount',
        );
        _hasLoadedFromDatabase = true;
        break;
      }
      if (ref.mounted && reconnectedSources.reconnected.isNotEmpty) {
        unawaited(
          Future<void>.microtask(
            () => _scanSourcesSequentially(reconnectedSources.reconnected),
          ),
        );
      }
    } catch (e, stack) {
      _isLoaded = false;
      if (ref.mounted) state = state.copyWith(loadFailed: true);
      _log.e('Failed to load library from database: $e', e, stack);
    } finally {
      _loadFuture = null;
      if (ref.mounted) state = state.copyWith(isLoading: false);
    }
  }

  /// Tells listeners one track's metadata or artwork changed. For edits that
  /// keep its name, ISRC and folder, so the lookup index is still right.
  void notifyTrackMetadataChanged() {
    if (!ref.mounted) return;
    if (!_hasLoadedFromDatabase) {
      unawaited(reloadFromStorage());
      return;
    }
    state = state.copyWith(loadedIndexVersion: state.loadedIndexVersion + 1);
    ref.read(localLibraryIndexRevisionProvider.notifier)._bump();
  }

  /// Lightweight revision bump after album/track cover files change in storage.
  void notifyArtworkChanged() => notifyTrackMetadataChanged();

  /// Tag edits can change the name and ISRC lookup keys. Keep the current
  /// folder availability instead of probing every storage provider again.
  Future<void> refreshEditedTags() async {
    if (!ref.mounted) return;
    final loading = _loadFuture;
    if (loading != null) await loading;
    if (!ref.mounted) return;
    if (!_hasLoadedFromDatabase) return _ensureLoadedFromDatabase();
    await _refreshSummaryFromStorage();
  }

  Future<void> indexDownloadedDocument(String path) async {
    try {
      await _ensureLoadedFromDatabase();
      if (!ref.mounted) return;
      final file = Uri.parse(path);
      for (final source in state.sources) {
        if (source.enabled &&
            source.available &&
            safTreeContainsDocument(source.path, file)) {
          _downloadScanSources.add(source.id);
        }
      }
      if (_downloadScanSources.isEmpty) return;
      _downloadScanTimer?.cancel();
      _downloadScanTimer = Timer(
        const Duration(seconds: 2),
        _scanDownloadSources,
      );
    } catch (error, stack) {
      _log.e('Could not schedule library scan after download', error, stack);
    }
  }

  Future<void> _scanDownloadSources() async {
    if (_scanningDownloadSources) return;
    _scanningDownloadSources = true;
    try {
      while (ref.mounted && _downloadScanSources.isNotEmpty) {
        final source = _downloadScanSources.first;
        _downloadScanSources.remove(source);
        await startSourceScan(source, notify: false, waitForCurrentScan: true);
      }
    } catch (error, stack) {
      _log.e('Could not scan library after download', error, stack);
    } finally {
      _scanningDownloadSources = false;
    }
  }

  Future<void> reloadFromStorage() async {
    final loading = _loadFuture;
    if (loading != null) {
      await loading;
      return;
    }
    _isLoaded = false;
    _hasLoadedFromDatabase = false;
    _sourceVersion++;
    _loadFuture = null;
    await _ensureLoadedFromDatabase();
  }

  Future<LocalLibrarySource> addSource({
    required String path,
    required String displayName,
    String? bookmark,
    String? volumeId,
    bool isRemovable = false,
  }) async {
    final trimmedPath = path.trim();
    if (trimmedPath.isEmpty) {
      throw const FormatException('Library folder path is empty');
    }
    final existing = await _db.getSourceByPath(trimmedPath);
    if (existing != null) {
      _sourceVersion++;
      await _db.updateSourceState(
        existing.id,
        enabled: true,
        available: true,
        lastSeenAt: DateTime.now(),
      );
      await _refreshSummaryFromStorage();
      return existing.copyWith(
        enabled: true,
        available: true,
        lastSeenAt: DateTime.now(),
      );
    }

    final source = LocalLibrarySource(
      id: _newSourceId(trimmedPath),
      path: trimmedPath,
      displayName: displayName.trim().isEmpty
          ? _displayNameForPath(trimmedPath)
          : displayName.trim(),
      bookmark: bookmark?.trim().isEmpty == true ? null : bookmark,
      volumeId: volumeId?.trim().isEmpty == true ? null : volumeId,
      isRemovable: isRemovable || _looksLikeRemovablePath(trimmedPath),
      enabled: true,
      available: true,
      lastSeenAt: DateTime.now(),
    );
    _sourceVersion++;
    await _db.upsertSource(source);
    await _refreshSummaryFromStorage();
    return source;
  }

  Future<void> setSourceEnabled(String sourceId, bool enabled) async {
    final source = state.sources
        .where((entry) => entry.id == sourceId)
        .firstOrNull;
    _sourceVersion++;
    if (!enabled) await _cancelSourceScan(sourceId);
    await _db.updateSourceState(sourceId, enabled: enabled);
    await _refreshSummaryFromStorage();
    if (enabled &&
        source?.available == true &&
        source?.isIndexed == true &&
        !_scanInProgress) {
      unawaited(startSourceScan(sourceId));
    }
  }

  Future<void> removeSource(String sourceId) async {
    _sourceVersion++;
    _pendingReconnectScans.remove(sourceId);
    await _cancelSourceScan(sourceId);
    await _db.removeSource(sourceId);
    await _setScanFailures(sourceId, null);
    await _refreshSummaryFromStorage();
  }

  Future<void> _cancelSourceScan(String sourceId) async {
    if (!_scanInProgress || _activeScanSourceId != sourceId) return;
    final completion = _scanCompletion;
    final waitForScan = state.isScanning;
    await cancelScan();
    // Preflight can still be awaiting an availability probe. Its source
    // version checks discard the result after this source change.
    if (waitForScan && completion != null) await completion;
  }

  Future<void> _onNetworkConnectionRemoved(String connectionId) async {
    if (!ref.mounted) return;
    bool matches(String path) {
      final uri = Uri.tryParse(path);
      return uri?.scheme == 'network' && uri?.host == connectionId;
    }

    _sourceVersion++;
    if (matches(_activeScanPath ?? '') && _activeScanSourceId != null) {
      await _cancelSourceScan(_activeScanSourceId!);
    }
    if (!ref.mounted) return;
    final sources = await _db.getSources();
    if (!ref.mounted) return;
    for (final source in sources.where((source) => matches(source.path))) {
      _pendingReconnectScans.remove(source.id);
      await _db.updateSourceState(source.id, available: false);
      if (!ref.mounted) return;
    }
    await _refreshSummaryFromStorage();
  }

  /// Applies [availability] to the network sources now and at every later
  /// availability refresh.
  Future<void> setNetworkSourceAvailability(
    NetworkSourceAvailability availability,
  ) {
    _networkAvailability = availability;
    return refreshSourceAvailability();
  }

  Future<void> refreshSourceAvailability({bool scanReconnected = false}) {
    _availabilityRequestVersion++;
    _scanReconnectedOnRefresh |= scanReconnected;
    return _availabilityRefreshFuture ??= _refreshSourceAvailability()
        .whenComplete(() {
          _availabilityRefreshFuture = null;
          _scanReconnectedOnRefresh = false;
        });
  }

  Future<void> scanAllSources({
    bool forceFullScan = false,
    bool notify = true,
  }) async {
    await _ensureLoadedFromDatabase();
    final sourceIds = state.sources
        .where((source) => source.enabled && source.available)
        .map((source) => source.id)
        .toList(growable: false);
    await _scanSourcesSequentially(
      sourceIds,
      forceFullScan: forceFullScan,
      notify: notify,
    );
  }

  /// Looks through every folder for new files and returns how many songs that
  /// added. Null when it was cancelled or failed, or when files only changed.
  Future<int?> checkForNewSongs() async {
    await _ensureLoadedFromDatabase();
    // A scan under way finds the same files, so count from where it began.
    final before = state.totalCount;
    _filesRead = 0;
    final active = _scanCompletion;
    if (active != null) await active;
    if (!ref.mounted) return null;
    await scanAllSources(notify: false);
    if (!ref.mounted || state.scanWasCancelled) return null;
    final added = state.totalCount - before;
    if (added > 0) return added;
    final failed = state.sources.any(
      (source) =>
          source.enabled && source.available && source.lastScanError != null,
    );
    return added == 0 && _filesRead == 0 && !failed ? 0 : null;
  }

  /// Automatic callers can suppress result notices and wait for the current
  /// scan's cleanup, which can outlive the visible scanning state.
  Future<void> startSourceScan(
    String sourceId, {
    bool forceFullScan = false,
    bool notify = true,
    bool waitForCurrentScan = false,
  }) async {
    final reconnect = _pendingReconnectScans.contains(sourceId);
    while (ref.mounted) {
      final source = await _sourceForScan(sourceId);
      if (source == null ||
          (reconnect && !_pendingReconnectScans.contains(sourceId))) {
        return;
      }
      if (_scanInProgress) {
        if (!reconnect && !waitForCurrentScan) return;
        final active = _scanCompletion;
        if (active != null) await active;
        continue;
      }
      await startScan(
        source.path,
        forceFullScan: forceFullScan,
        iosBookmark: source.bookmark,
        sourceId: source.id,
        notify: notify,
        waitForCurrentScan: reconnect || waitForCurrentScan,
      );
      return;
    }
  }

  Future<void> startScan(
    String folderPath, {
    bool forceFullScan = false,
    String? iosBookmark,
    String? sourceId,
    bool notify = true,
    bool waitForCurrentScan = false,
  }) async {
    if (!ref.mounted) return;
    await _recoverInterruptedScan();
    if (!ref.mounted) return;
    while (_scanInProgress || state.isScanning) {
      if (!waitForCurrentScan) {
        _log.w('Scan already in progress');
        return;
      }
      final active = _scanCompletion;
      if (active == null) return;
      await active;
      if (!ref.mounted) return;
    }

    final completion = Completer<void>();
    _scanCompletion = completion.future;
    _scanInProgress = true;
    _scanNotificationsEnabled = notify;
    _activeScanPath = folderPath;
    _activeScanSourceId = sourceId;
    if (sourceId != null) _pendingReconnectScans.remove(sourceId);
    _scanCancelRequested = false;
    _scanPauseRequested = false;
    _nativeLibraryRequestId = PlatformBridge.supportsCoreBackend
        ? 'library-scan-${DateTime.now().microsecondsSinceEpoch}'
        : null;
    try {
      await _runScan(
        folderPath,
        forceFullScan: forceFullScan,
        iosBookmark: iosBookmark,
        sourceId: sourceId,
      );
    } finally {
      if (ref.mounted) {
        state = state.copyWith(
          isScanning: false,
          scanIsFinalizing: false,
          clearScanningSourceId: true,
          scanIsPaused: false,
        );
      }
      _scanInProgress = false;
      _scanNotificationsEnabled = true;
      _activeScanPath = null;
      _activeScanSourceId = null;
      _scanCompletion = null;
      _nativeLibraryRequestId = null;
      completion.complete();
    }
  }

  Future<void> cancelScan() async {
    if (!ref.mounted || (!_scanInProgress && !state.isScanning)) return;

    _log.i('Cancelling library scan');
    _scanCancelRequested = true;
    try {
      await _networkScanner?.cancelPending();
    } catch (error) {
      _log.w('Failed to cancel network scan reads: $error');
    }
    final requestId = _nativeLibraryRequestId;
    if (requestId != null) {
      try {
        await PlatformBridge.cancelNativeDataJob(requestId);
      } catch (error) {
        _log.w('Failed to cancel library data job: $error');
      }
    }
    _pendingReconnectScans.clear();
    _availabilityRequestVersion++;
    _scanReconnectedOnRefresh = false;
    // Native cancel also releases a paused scan.
    _scanPauseRequested = false;
    if (state.isScanning && !_isScanningNetwork) {
      await PlatformBridge.cancelLibraryScan();
    }
    if (!ref.mounted) return;
    state = state.copyWith(
      scanIsFinalizing: false,
      scanIsPaused: false,
      scanWasCancelled: true,
    );
    _stopProgressPolling();
    await _showScanCancelledNotification();
  }

  /// Holds the running scan in place. Files already processed stay in the
  /// native scan's memory, so [resumeScan] continues with the next file.
  Future<void> pauseScan() async {
    if (!state.isScanning ||
        state.scanIsFinalizing ||
        state.scanIsPaused ||
        _scanCancelRequested) {
      return;
    }
    _log.i('Pausing library scan at ${state.scannedFiles} files');
    _scanPauseRequested = true;
    state = state.copyWith(scanIsPaused: true);
    try {
      if (!_isScanningNetwork) await PlatformBridge.pauseLibraryScan();
    } catch (e) {
      _log.w('Failed to pause library scan: $e');
      _scanPauseRequested = false;
      state = state.copyWith(scanIsPaused: false);
      return;
    }
    // A paused scan does no work; release the foreground service and wake
    // lock (iOS background task) until the user resumes.
    await _notificationService.endBackgroundWork(
      NotificationService.libraryScanWorkKind,
    );
    await _showScanPausedNotification(state.scannedFiles);
  }

  Future<void> resumeScan() async {
    if (!state.isScanning || !state.scanIsPaused || !_scanPauseRequested) {
      return;
    }
    _log.i('Resuming library scan from ${state.scannedFiles} files');
    // Reacquire background work first so resumed reads survive screen-off.
    await _notificationService.beginLibraryScanWork();
    await _cancelScanPausedNotification();
    _scanPauseRequested = false;
    _resetScanNotificationTracking();
    state = state.copyWith(scanIsPaused: false);
    await _releaseNativeScanPause();
  }

  Future<int> cleanupMissingFiles({String? iosBookmark}) async {
    final removed = await _visitMissingFiles();
    if (removed > 0) await _refreshSummaryFromStorage();
    return removed;
  }

  /// The songs [cleanupMissingFiles] would remove. Nothing changes.
  Future<List<LocalLibraryItem>> findMissingFiles() async {
    final ids = <String>[];
    await _visitMissingFiles(onMissing: ids.addAll);
    return [
      for (final row in await _db.getByIds(ids)) LocalLibraryItem.fromJson(row),
    ];
  }

  /// Removes the rows of files that are gone from every folder that can be
  /// read, or only tells [onMissing] about them.
  Future<int> _visitMissingFiles({
    void Function(Iterable<String> ids)? onMissing,
  }) async {
    await refreshSourceAvailability();
    var removed = 0;
    for (final source in state.sources) {
      if (!source.enabled || !source.available) continue;
      IosSecurityScopedAccess? securityAccess;
      try {
        if (Platform.isIOS &&
            source.bookmark != null &&
            source.bookmark!.isNotEmpty) {
          securityAccess = await PlatformBridge.startAccessingIosBookmark(
            source.bookmark!,
          );
          if (securityAccess == null) continue;
        }
        removed += await _db.cleanupMissingFiles(
          sourceId: source.id,
          onMissing: onMissing,
          canDelete: () async {
            if (isContentUri(source.path)) {
              return await PlatformBridge.probeSafTreeReadAccess(source.path) ==
                  true;
            }
            // Recheck access after the file probes, before deleting a page.
            // An empty but readable source is valid; an offline one throws.
            await Directory(
              securityAccess?.path ?? source.path,
            ).list(followLinks: false).take(1).drain<void>();
            return true;
          },
        );
      } finally {
        if (securityAccess != null) {
          await PlatformBridge.stopAccessingIosBookmark(securityAccess);
        }
      }
    }
    return removed;
  }

  Future<void> clearLibrary() async {
    _sourceVersion++;
    await _db.clearAll();

    try {
      final prefs = await SharedPreferences.getInstance();
      await clearLocalLibraryLastScannedAt(prefs);
      await prefs.remove(_excludedDownloadedCountKey);
      await writeLocalLibraryScanFailures(prefs, const {});
    } catch (e) {
      _log.w('Failed to clear lastScannedAt: $e');
    }

    await _refreshSummaryFromStorage();
    state = state.copyWith(clearLastScannedAt: true, scanFailures: const {});
    _log.i('Library cleared');
  }

  Future<void> removePhysicalFiles(Iterable<String> filePaths) async {
    await removeItems(await _db.getPhysicalFileIds(filePaths));
  }

  Future<void> removeItem(String id) async {
    await removeItems([id]);
  }

  Future<void> removeItems(Iterable<String> ids) async {
    if (ids.isEmpty) return;
    await _db.deleteByIds(ids);
    await _refreshSummaryFromStorage();
  }

  Future<LocalLibraryItem?> getById(String id) async {
    final json = await _db.getById(id);
    return json == null ? null : LocalLibraryItem.fromJson(json);
  }

  Future<LocalLibraryItem?> getByIsrcAsync(String isrc) async {
    final json = await _db.getByIsrc(isrc);
    return json == null ? null : LocalLibraryItem.fromJson(json);
  }

  Future<LocalLibraryItem?> findByTrackAndArtistAsync(
    String trackName,
    String artistName,
  ) async {
    final json = await _db.findFirstByTrackAndArtist(trackName, artistName);
    return json == null ? null : LocalLibraryItem.fromJson(json);
  }

  Future<LocalLibraryItem?> findExistingAsync({
    String? id,
    String? isrc,
    String? trackName,
    String? artistName,
  }) async {
    if (id != null && id.isNotEmpty) {
      final byId = await getById(id);
      if (byId != null) return byId;
    }
    if (isrc != null && isrc.isNotEmpty) {
      final byIsrc = await getByIsrcAsync(isrc);
      if (byIsrc != null) return byIsrc;
    }
    if (trackName != null && artistName != null) {
      return findByTrackAndArtistAsync(trackName, artistName);
    }
    return null;
  }

  /// Reads the persisted index even while the in-memory summary is loading.
  Future<List<LocalLibraryItem?>> findExistingBatchAsync(
    List<LocalLibraryBatchLookupRequest> requests,
  ) async {
    final rows = await _db.findExistingBatch(requests);
    return rows
        .map((row) => row == null ? null : LocalLibraryItem.fromJson(row))
        .toList(growable: false);
  }
}

final localLibraryProvider =
    NotifierProvider<LocalLibraryNotifier, LocalLibraryState>(
      LocalLibraryNotifier.new,
    );

/// Moves with [LocalLibraryState.loadedIndexVersion] without creating the
/// Library notifier, so a view can refresh when the index changes and leave
/// loading it to the startup warmup.
final localLibraryIndexRevisionProvider =
    NotifierProvider<LocalLibraryIndexRevision, int>(
      LocalLibraryIndexRevision.new,
    );

class LocalLibraryIndexRevision extends Notifier<int> {
  @override
  int build() => 0;

  void _bump() => state++;
}
