import 'dart:async';
import 'dart:math';
import 'dart:io';
import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/models/download_history.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/services/artwork_repair.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/download_file_recovery.dart';
import 'package:mornye/services/history_maintenance.dart';
import 'package:mornye/services/source_metadata_events.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/file_access.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/utils/audio_format_utils.dart';
import 'package:mornye/utils/int_utils.dart';
import 'package:mornye/utils/lyrics_metadata_helper.dart';
import 'package:mornye/utils/path_match_keys.dart';

export 'package:mornye/models/download_history.dart';

part 'download_history_provider_maintenance.dart';

final _historyLog = AppLogger('DownloadHistory');

/// Merge a delayed maintenance result into the live lists, never its old
/// snapshot. Deletions, new downloads, ordering and counts stay authoritative.
DownloadHistoryState mergeHistoryMaintenanceUpdates(
  DownloadHistoryState current,
  Iterable<DownloadHistoryItem> updates,
  Set<String> persistedIds,
) {
  final byId = {
    for (final item in updates)
      if (persistedIds.contains(item.id)) item.id: item,
  };
  if (byId.isEmpty) return current;
  return current.copyWith(
    items: [for (final item in current.items) byId[item.id] ?? item],
    lookupItems: [
      for (final item in current.lookupItems) byId[item.id] ?? item,
    ],
    loadedIndexVersion: current.loadedIndexVersion + 1,
  );
}

typedef StartupOrphanDecision = ({
  Set<String> confirmedIds,
  Set<String> pendingIds,
});

StartupOrphanDecision reconcileStartupOrphanSuspects({
  required Set<String> checkedIds,
  required Set<String> missingIds,
  required Set<String> previousSuspectIds,
}) {
  final currentMissing = missingIds.intersection(checkedIds);
  return (
    confirmedIds: currentMissing.intersection(previousSuspectIds),
    pendingIds: currentMissing.difference(previousSuspectIds),
  );
}

/// Android hides other apps' audio from an app without media access, so a
/// file missing from shared storage then proves nothing. The app's own
/// folder under `Android/data` stays readable either way.
bool _inAndroidSharedStorage(String path) =>
    (path.startsWith('/storage/') || path.startsWith('/sdcard/')) &&
    !path.contains('/Android/data/');

Future<bool> _canReadAndroidSharedStorage() async {
  for (final permission in [
    Permission.audio,
    Permission.storage,
    Permission.manageExternalStorage,
  ]) {
    try {
      if (await permission.isGranted) return true;
    } catch (_) {
      // An unanswered check is no grant.
    }
  }
  return false;
}

bool historyItemsReferToSameStoredFile(
  DownloadHistoryItem first,
  DownloadHistoryItem second,
) {
  if (first.id == second.id) return true;
  final firstKeys = buildPathMatchKeys(first.filePath);
  if (firstKeys.isEmpty) return false;
  return buildPathMatchKeys(
    second.filePath,
  ).any((key) => firstKeys.contains(key));
}

bool _differentAlbumEdition(
  DownloadHistoryItem first,
  DownloadHistoryItem second,
) {
  final a = first.albumName.trim().toLowerCase();
  final b = second.albumName.trim().toLowerCase();
  return a.isNotEmpty && b.isNotEmpty && a != b;
}

/// Compares every field [DownloadHistoryItem.toJson] persists.
bool _sameHistoryItem(DownloadHistoryItem a, DownloadHistoryItem b) =>
    identical(a, b) ||
    (a.id == b.id &&
        a.trackName == b.trackName &&
        a.artistName == b.artistName &&
        a.albumName == b.albumName &&
        a.albumArtist == b.albumArtist &&
        a.coverUrl == b.coverUrl &&
        a.filePath == b.filePath &&
        a.originFilePath == b.originFilePath &&
        a.originAvailable == b.originAvailable &&
        a.storageMode == b.storageMode &&
        a.downloadTreeUri == b.downloadTreeUri &&
        a.safRelativeDir == b.safRelativeDir &&
        a.safFileName == b.safFileName &&
        a.safRepaired == b.safRepaired &&
        a.service == b.service &&
        a.downloadedAt.isAtSameMomentAs(b.downloadedAt) &&
        a.isrc == b.isrc &&
        a.spotifyId == b.spotifyId &&
        a.trackNumber == b.trackNumber &&
        a.totalTracks == b.totalTracks &&
        a.discNumber == b.discNumber &&
        a.totalDiscs == b.totalDiscs &&
        a.duration == b.duration &&
        a.releaseDate == b.releaseDate &&
        a.quality == b.quality &&
        a.bitDepth == b.bitDepth &&
        a.sampleRate == b.sampleRate &&
        a.bitrate == b.bitrate &&
        a.format == b.format &&
        a.genre == b.genre &&
        a.composer == b.composer &&
        a.label == b.label &&
        a.copyright == b.copyright &&
        a.explicit == b.explicit &&
        a.hasLyrics == b.hasLyrics &&
        a.lyricsMetadataScanVersion == b.lyricsMetadataScanVersion &&
        a.hasReplayGain == b.hasReplayGain &&
        a.replayGainMetadataScanVersion == b.replayGainMetadataScanVersion);

bool _sameHistoryItems(
  List<DownloadHistoryItem> current,
  List<DownloadHistoryItem> loaded,
) {
  if (current.length != loaded.length) return false;
  for (var i = 0; i < current.length; i++) {
    if (!_sameHistoryItem(current[i], loaded[i])) return false;
  }
  return true;
}

String? resolvePersistedHistoryQuality({
  required String? incoming,
  required String? existing,
}) {
  return nonPlaceholderQuality(incoming) ??
      nonPlaceholderQuality(existing) ??
      normalizeOptionalString(incoming) ??
      normalizeOptionalString(existing);
}

class DownloadHistoryNotifier extends Notifier<DownloadHistoryState> {
  DownloadHistoryNotifier({HistoryDatabase? database, bool? safFolders})
    : _db = database ?? HistoryDatabase.instance,
      _safFolders = safFolders ?? Platform.isAndroid;

  /// Whether downloads in picked (SAF) folders can be inspected here.
  final bool _safFolders;

  static const int _initialHistoryLoadLimit = 100;
  static const int _inMemoryHistoryTrimTrigger = 300;
  static const int _inMemoryHistoryTrimTarget = 200;
  static const int _safRepairMaxPerLaunch = 60;
  static const int _orphanCleanupMaxPerLaunch = 80;
  static const int _audioMetadataBackfillMaxPerLaunch = 24;
  static const _startupMaintenanceDelay = Duration(seconds: 4);
  static const _startupMaintenanceStepGap = Duration(milliseconds: 250);
  static const _startupSafRepairCursorKey =
      'history_startup_saf_repair_cursor_v1';
  static const _startupOrphanCursorKey = 'history_startup_orphan_cursor_v1';
  static const _startupOrphanSuspectPrefix =
      'history_startup_orphan_suspect_v2_';
  static const _legacyStartupOrphanSuspectPrefix =
      'history_startup_orphan_suspect_v1_';
  static const _startupAudioCursorKey = 'history_startup_audio_cursor_v1';
  static const _audioProbeFailedPathsKey =
      'history_audio_probe_failed_paths_v1';
  static const _audioProbeFailedPathsMax = 300;
  static const _audioMetadataProbedPathsKey =
      'history_audio_metadata_probed_paths_v1';
  static const _audioMetadataProbedPathsMax = 500;
  final HistoryDatabase _db;
  bool _isLoaded = false;
  bool _isSafRepairInProgress = false;
  bool _isAudioMetadataBackfillInProgress = false;
  bool _startupMaintenanceScheduled = false;
  Future<void> _historyWriteChain = Future<void>.value();
  Future<void>? _reloadFuture;
  Future<void>? _refreshFuture;
  Future<({int downloads, int entries})>? _artworkRepair;
  Timer? _indexBumpTimer;
  DateTime? _lastIndexBumpAt;
  static const _indexBumpWindow = Duration(seconds: 1);

  @override
  DownloadHistoryState build() {
    ref.onDispose(() => _indexBumpTimer?.cancel());
    ref.onDispose(
      DownloadFileRecovery.subscribe(() {
        unawaited(refreshFromStorage());
      }),
    );
    _scheduleLoadFromDatabase();
    return DownloadHistoryState();
  }

  void _scheduleLoadFromDatabase() {
    if (_isLoaded) return;
    _isLoaded = true;
    Future.microtask(() async {
      if (!ref.mounted) return;
      await reloadFromStorage();
    });
  }

  Future<void> _loadFromDatabase({bool publishUnchanged = true}) async {
    if (!ref.mounted) return;
    try {
      final migrated = await _db.migrateFromSharedPreferences();
      if (!ref.mounted) return;
      if (migrated) {
        _historyLog.i('Migrated history from SharedPreferences to SQLite');
      }

      var pathsMigrated = false;
      if (Platform.isIOS) {
        pathsMigrated = await _db.migrateIosContainerPaths();
        if (!ref.mounted) return;
        if (pathsMigrated) {
          _historyLog.i('Migrated iOS container paths after app update');
        }
      }

      final countFuture = _db.getCount();
      final jsonList = await _db.getAll(limit: _initialHistoryLoadLimit);
      final items = jsonList
          .map((e) => DownloadHistoryItem.fromJson(e))
          .toList();
      final totalCount = await countFuture;
      if (!ref.mounted) return;

      if (publishUnchanged ||
          migrated ||
          pathsMigrated ||
          !_holdsLoadedSnapshot(items, totalCount)) {
        state = state.copyWith(
          items: items,
          totalCount: totalCount,
          loadedIndexVersion: state.loadedIndexVersion + 1,
          lookupItems: items,
        );
      }
      _historyLog.i(
        'Loaded ${items.length}/$totalCount recent history items from SQLite database',
      );
      _scheduleStartupMaintenance(items);
    } catch (e, stack) {
      _historyLog.e('Failed to load history from database: $e', e, stack);
    }
  }

  Future<void> reloadFromStorage() => _reloadFuture ??=
      _enqueueHistoryWrite(_loadFromDatabase).whenComplete(() {
        _reloadFuture = null;
      });

  /// A read already in progress can hold a snapshot from before the native
  /// worker committed the completed download.
  Future<void> reloadAfterNativeWrite() =>
      _enqueueHistoryWrite(_loadFromDatabase);

  /// Reloads history another writer may have changed, such as a native
  /// download that finished while the app was suspended. Unlike
  /// [reloadFromStorage], an unchanged snapshot publishes nothing, so Library
  /// views and the Link catalog keep their revision.
  Future<void> refreshFromStorage() =>
      _reloadFuture ??
      (_refreshFuture ??=
          _enqueueHistoryWrite(
            () => _loadFromDatabase(publishUnchanged: false),
          ).whenComplete(() {
            _refreshFuture = null;
          }));

  bool _holdsLoadedSnapshot(List<DownloadHistoryItem> items, int totalCount) =>
      state.totalCount == totalCount &&
      _sameHistoryItems(state.items, items) &&
      _sameHistoryItems(state.lookupItems, items);

  void _bumpHistoryRevision() {
    state = state.copyWith(loadedIndexVersion: state.loadedIndexVersion + 1);
  }

  Future<({DownloadHistoryItem item, String? existingId})> _resolveHistoryItem(
    DownloadHistoryItem item,
  ) async {
    DownloadHistoryItem? existing =
        state.getById(item.id) ?? state.getByFilePath(item.filePath);

    if (existing == null) {
      final json = await _db.getById(item.id);
      if (json != null) {
        existing = DownloadHistoryItem.fromJson(json);
      }
    }

    if (existing == null) {
      final json = await _db.findByFilePath(item.filePath);
      if (json != null) {
        existing = DownloadHistoryItem.fromJson(json);
      }
    }

    // Extensionless lookup also finds converted files. A different release
    // at a different physical path owns its own history entry.
    if (existing != null &&
        existing.id != item.id &&
        _differentAlbumEdition(existing, item) &&
        !physicalFilePathsMatch(existing.filePath, item.filePath)) {
      existing = null;
    }
    final incomingItem = existing != null && existing.id != item.id
        ? DownloadHistoryItem.fromJson(item.toJson()..['id'] = existing.id)
        : item;
    final mergedItem = existing == null
        ? incomingItem
        : incomingItem.copyWith(
            coverUrl:
                normalizeCoverReference(item.coverUrl) ??
                (_differentAlbumEdition(existing, item)
                    ? null
                    : existing.coverUrl),
            quality: resolvePersistedHistoryQuality(
              incoming: item.quality,
              existing: existing.quality,
            ),
            bitDepth: item.bitDepth ?? existing.bitDepth,
            sampleRate: item.sampleRate ?? existing.sampleRate,
            bitrate: item.bitrate ?? existing.bitrate,
            format:
                normalizeOptionalString(item.format) ??
                normalizeOptionalString(existing.format),
            trackNumber: item.trackNumber ?? existing.trackNumber,
            totalTracks: item.totalTracks ?? existing.totalTracks,
            discNumber: item.discNumber ?? existing.discNumber,
            totalDiscs: item.totalDiscs ?? existing.totalDiscs,
            genre:
                normalizeOptionalString(item.genre) ??
                normalizeOptionalString(existing.genre),
            composer:
                normalizeOptionalString(item.composer) ??
                normalizeOptionalString(existing.composer),
            label:
                normalizeOptionalString(item.label) ??
                normalizeOptionalString(existing.label),
            copyright:
                normalizeOptionalString(item.copyright) ??
                normalizeOptionalString(existing.copyright),
            explicit: item.explicit || existing.explicit,
            hasLyrics:
                item.lyricsMetadataScanVersion >=
                    existing.lyricsMetadataScanVersion
                ? item.hasLyrics
                : existing.hasLyrics,
            lyricsMetadataScanVersion: max(
              item.lyricsMetadataScanVersion,
              existing.lyricsMetadataScanVersion,
            ),
            hasReplayGain:
                item.replayGainMetadataScanVersion >=
                    existing.replayGainMetadataScanVersion
                ? item.hasReplayGain
                : existing.hasReplayGain,
            replayGainMetadataScanVersion: max(
              item.replayGainMetadataScanVersion,
              existing.replayGainMetadataScanVersion,
            ),
          );
    return (item: mergedItem, existingId: existing?.id);
  }

  List<DownloadHistoryItem> _boundedHistoryItems(
    List<DownloadHistoryItem> items,
  ) => items.length >= _inMemoryHistoryTrimTrigger
      ? items.sublist(0, _inMemoryHistoryTrimTarget)
      : items;

  void _putResolvedHistoryInMemory(
    DownloadHistoryItem item,
    String? existingId,
  ) {
    if (existingId != null) {
      final updatedItems = _boundedHistoryItems([
        item,
        ...state.items.where((candidate) => candidate.id != existingId),
      ]);
      final updatedLookupItems = _boundedHistoryItems([
        item,
        ...state.lookupItems.where((candidate) => candidate.id != existingId),
      ]);
      state = state.copyWith(
        items: updatedItems,
        lookupItems: updatedLookupItems,
      );
      _historyLog.d('Updated existing history entry: ${item.trackName}');
    } else if (state.items.length + 1 >= _inMemoryHistoryTrimTrigger ||
        state.lookupItems.length + 1 >= _inMemoryHistoryTrimTrigger) {
      final boundedItems = _boundedHistoryItems([item, ...state.items]);
      final boundedLookup = _boundedHistoryItems([item, ...state.lookupItems]);
      state = state.copyWith(
        items: boundedItems,
        lookupItems: boundedLookup,
        totalCount: state.totalCount + 1,
      );
      _historyLog.d('Added new history entry: ${item.trackName}');
    } else {
      state = state.copyWithPrependedLookup(
        item,
        items: [item, ...state.items],
        totalCount: state.totalCount + 1,
      );
      _historyLog.d('Added new history entry: ${item.trackName}');
    }
  }

  List<DownloadHistoryItem> _lookupItemsWithUpdates(
    Iterable<DownloadHistoryItem> updates, {
    Set<String> deletedIds = const <String>{},
  }) {
    final byId = <String, DownloadHistoryItem>{
      for (final item in state.lookupItems)
        if (!deletedIds.contains(item.id)) item.id: item,
    };
    for (final item in updates) {
      if (!deletedIds.contains(item.id)) {
        byId[item.id] = item;
      }
    }
    return byId.values.toList(growable: false);
  }

  Future<void> addToHistory(
    DownloadHistoryItem item, {
    Track? requestedTrack,
    bool preserveTrackVariant = false,
    bool existingFile = false,
  }) => _enqueueHistoryWrite(
    () => _persistHistoryItem(
      item,
      'save to database',
      requestedTrack: requestedTrack,
      preserveTrackVariant: preserveTrackVariant,
      existingFile: existingFile,
    ),
  );

  /// Serialized with Link, NAS transfers and ordinary History mutations.
  /// A concurrent transfer must not publish a second row for one origin.
  Future<void> saveOfflineCopy(DownloadHistoryItem item) =>
      _enqueueHistoryWrite(() async {
        final origin = item.originFilePath;
        if (origin == null || !origin.startsWith('network://')) {
          throw const FormatException('An offline copy needs a network origin');
        }
        final existing = await _db.findOfflineCopy(origin);
        var incoming = item;
        if (existing != null) {
          final path = existing['filePath'] as String;
          if (path != item.filePath && await fileExists(path)) {
            throw const OfflineCopyAlreadySaved();
          }
          incoming = DownloadHistoryItem.fromJson(
            item.toJson()..['id'] = existing['id'],
          );
        }
        await _persistHistoryItem(
          incoming,
          'save offline copy',
          preserveTrackVariant: true,
        );
      });

  Future<void> adoptNativeHistoryItem(
    DownloadHistoryItem item, {
    Track? requestedTrack,
    bool preserveTrackVariant = false,
    bool existingFile = false,
  }) => _enqueueHistoryWrite(
    () => _persistHistoryItem(
      item,
      'adopt native history item',
      requestedTrack: requestedTrack,
      preserveTrackVariant: preserveTrackVariant,
      existingFile: existingFile,
    ),
  );

  Future<void> _enqueueHistoryWrite(Future<void> Function() operation) {
    final pending = _historyWriteChain.then((_) => operation());
    _historyWriteChain = pending.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return pending;
  }

  /// Background probes return sparse changes; this owner reconciles them
  /// against the current stored record before publishing their result.
  Future<void> applyMaintenanceUpdates(
    Iterable<HistoryMaintenanceUpdate> updates,
  ) => _enqueueHistoryWrite(() async {
    final merged = <DownloadHistoryItem>[];
    for (final update in updates) {
      final json = await _db.getById(update.original.id);
      if (json == null) continue;
      final current = DownloadHistoryItem.fromJson(json);
      final item = update.mergeInto(current);
      if (item != null && !identical(item, current)) merged.add(item);
    }
    if (merged.isEmpty) return;
    final persistedIds = await _db.updateExistingBatch(
      merged.map((item) => item.toJson()).toList(growable: false),
    );
    if (!ref.mounted || persistedIds.isEmpty) return;
    state = mergeHistoryMaintenanceUpdates(state, merged, persistedIds);
  });

  Future<void> _persistHistoryItem(
    DownloadHistoryItem item,
    String action, {
    Track? requestedTrack,
    required bool preserveTrackVariant,
    bool existingFile = false,
  }) async {
    try {
      if (existingFile) {
        final stored = await _db.findByPhysicalFilePath(item.filePath);
        if (stored != null &&
            _differentAlbumEdition(
              DownloadHistoryItem.fromJson(stored),
              item,
            )) {
          return;
        }
      }
      if (requestedTrack != null &&
          normalizeCoverReference(item.coverUrl) == null) {
        final cover =
            normalizeCoverReference(requestedTrack.coverUrl) ??
            await recoverEmbeddedArtwork(item.filePath);
        if (cover != null) item = item.copyWith(coverUrl: cover);
      }
      var saved = item;
      if (preserveTrackVariant) {
        await _db.upsert(item.toJson());
        _putInMemoryTrackVariant(item);
      } else {
        final resolved = await _resolveHistoryItem(item);
        saved = resolved.item;
        await _db.upsert(resolved.item.toJson());
        _putResolvedHistoryInMemory(resolved.item, resolved.existingId);
      }
      _scheduleIndexBump();
      if (ref.mounted && saved.coverUrl != null) {
        await _publishDownloadArtwork(saved, requestedTrack);
      }
    } catch (e, stack) {
      _historyLog.e('Failed to $action: $e', e, stack);
      rethrow;
    }
  }

  Future<void> _publishDownloadArtwork(
    DownloadHistoryItem item,
    Track? requestedTrack,
  ) async {
    try {
      final artwork = ArtworkIndex()..addDownload(item);
      // Enrichment may change both the source and id. Keep the exact key
      // that the playlist had when its song was queued.
      if (requestedTrack != null) {
        artwork.addTrack(requestedTrack.copyWith(coverUrl: item.coverUrl));
      }
      final keys = <String>{
        if (requestedTrack != null) trackCollectionKey(requestedTrack),
        for (final id in [
          item.id,
          ...HistoryDatabase.spotifyLookupCandidates(item.spotifyId),
        ])
          for (final source in [
            'builtin',
            item.service,
            item.collectionTrackSource,
          ])
            '$source:$id',
        if (item.isrc?.trim().isNotEmpty == true)
          'isrc:${item.isrc!.trim().toUpperCase()}',
      };
      await ref
          .read(libraryCollectionsProvider.notifier)
          .fillPlaylistArtwork(artwork, keys: keys);
    } catch (error) {
      // A playlist write must not turn a saved download into a failed one.
      _historyLog.w('Could not update playlist artwork: $error');
    }
  }

  Future<({int downloads, int entries})> repairMissingArtwork(
    List<Track> csv,
  ) => _artworkRepair ??= _repairMissingArtwork(csv).whenComplete(() {
    _artworkRepair = null;
  });

  Future<({int downloads, int entries})> _repairMissingArtwork(
    List<Track> csv,
  ) async {
    final collections = ref.read(libraryCollectionsProvider.notifier);
    final result = await repairDownloadArtwork(_db, csv: csv);
    if (result.downloads > 0) await reloadAfterNativeWrite();
    final entries = await collections.fillPlaylistArtwork(result.artwork);
    return (downloads: result.downloads, entries: entries);
  }

  /// Coalesces the post-persist count refresh + index bump to at most one per
  /// [_indexBumpWindow]. Every bump invalidates the DB-derived views (queue
  /// union queries, grouped counts, per-row exists checks) across all
  /// keep-alive tabs, so per-item bumps during a batch fan out into repeated
  /// full-table work.
  void _scheduleIndexBump() {
    if (_indexBumpTimer != null) return;
    final now = DateTime.now();
    final sinceLast = _lastIndexBumpAt == null
        ? _indexBumpWindow
        : now.difference(_lastIndexBumpAt!);
    if (sinceLast >= _indexBumpWindow) {
      _lastIndexBumpAt = now;
      unawaited(_bumpIndexNow());
      return;
    }
    _indexBumpTimer = Timer(_indexBumpWindow - sinceLast, () {
      _indexBumpTimer = null;
      _lastIndexBumpAt = DateTime.now();
      unawaited(_bumpIndexNow());
    });
  }

  Future<void> _bumpIndexNow() => _enqueueHistoryWrite(() async {
    int? persistedCount;
    try {
      persistedCount = await _db.getCount();
    } catch (error) {
      _historyLog.w('History saved but count refresh failed: $error');
    }
    state = state.copyWith(
      totalCount: persistedCount ?? state.totalCount,
      loadedIndexVersion: state.loadedIndexVersion + 1,
    );
  });

  DownloadHistoryItem _putInMemoryTrackVariant(DownloadHistoryItem item) {
    final isReplacement = state.items.any((existing) => existing.id == item.id);
    final items = _boundedHistoryItems([
      item,
      ...state.items.where((existing) => existing.id != item.id),
    ]);
    final totalCount = isReplacement ? state.totalCount : state.totalCount + 1;
    final exceedsLookupCap =
        state.lookupItems.length + 1 >= _inMemoryHistoryTrimTrigger;
    state =
        state.lookupItems.any((existing) => existing.id == item.id) ||
            exceedsLookupCap
        ? state.copyWith(
            items: items,
            totalCount: totalCount,
            lookupItems: _boundedHistoryItems([
              item,
              ...state.lookupItems.where((existing) => existing.id != item.id),
            ]),
          )
        : state.copyWithPrependedLookup(
            item,
            items: items,
            totalCount: totalCount,
          );
    _historyLog.d('Added independent history variant: ${item.trackName}');
    return item;
  }

  Future<void> removeFromHistory(String id) => removeManyFromHistory([id]);

  Future<void> removePhysicalFiles(Iterable<String> filePaths) {
    final paths = filePaths.toList();
    // Serialize with reloads so a snapshot read before deletion cannot restore
    // the removed entries after both indexes have been cleaned.
    return _enqueueHistoryWrite(() async {
      await _removePersistedHistoryItems(await _db.getPhysicalFileIds(paths));
    });
  }

  Future<void> removeManyFromHistory(Iterable<String> ids) async {
    final requestedIds = ids.toList(growable: false);
    try {
      await _enqueueHistoryWrite(
        () => _removePersistedHistoryItems(requestedIds),
      );
    } catch (error, stack) {
      _historyLog.e('Failed to delete from database: $error', error, stack);
    }
  }

  Future<void> _removePersistedHistoryItems(Iterable<String> ids) async {
    final removedIds = ids.toSet();
    if (removedIds.isEmpty) return;
    // Persist first: a failed deletion must not invalidate every Library view
    // or silently remove an entry from the visible history snapshot.
    final deletedCount = await _db.deleteByIds(removedIds.toList());
    if (deletedCount == 0) return;
    state = state.copyWith(
      items: state.items
          .where((item) => !removedIds.contains(item.id))
          .toList(),
      totalCount: (state.totalCount - deletedCount).clamp(0, state.totalCount),
      lookupItems: state.lookupItems
          .where((item) => !removedIds.contains(item.id))
          .toList(growable: false),
      loadedIndexVersion: state.loadedIndexVersion + 1,
    );
  }

  Future<DownloadHistoryItem?> getBySpotifyIdAsync(String spotifyId) async {
    final inMemory = state.getBySpotifyId(spotifyId);
    if (inMemory != null) return inMemory;

    final json = await _db.getBySpotifyId(spotifyId);
    if (json == null) return null;
    return DownloadHistoryItem.fromJson(json);
  }

  Future<DownloadHistoryItem?> getByIsrcAsync(String isrc) async {
    final inMemory = state.getByIsrc(isrc);
    if (inMemory != null) return inMemory;

    final json = await _db.getByIsrc(isrc);
    if (json == null) return null;
    return DownloadHistoryItem.fromJson(json);
  }

  Future<DownloadHistoryItem?> getByFilePathAsync(String filePath) async {
    final inMemory = state.getByFilePath(filePath);
    if (inMemory != null) return inMemory;

    final json = await _db.findByFilePath(filePath);
    if (json == null) return null;
    return DownloadHistoryItem.fromJson(json);
  }

  /// Resolves many file paths using in-memory indexes first, then a single
  /// batched SQLite query for any misses.
  Future<Map<String, DownloadHistoryItem>> getByFilePathsAsync(
    Iterable<String> filePaths,
  ) async {
    final result = <String, DownloadHistoryItem>{};
    final misses = <String>[];
    for (final path in filePaths) {
      if (result.containsKey(path)) continue;
      final inMemory = state.getByFilePath(path);
      if (inMemory != null) {
        result[path] = inMemory;
      } else {
        misses.add(path);
      }
    }
    if (misses.isEmpty) return result;
    final fromDb = await _db.findByFilePaths(misses);
    for (final entry in fromDb.entries) {
      result[entry.key] = DownloadHistoryItem.fromJson(entry.value);
    }
    return result;
  }

  Future<DownloadHistoryItem?> findByTrackAndArtistAsync(
    String trackName,
    String artistName,
  ) async {
    final inMemory = state.findByTrackAndArtist(trackName, artistName);
    if (inMemory != null) return inMemory;

    final json = await _db.findByTrackAndArtist(trackName, artistName);
    if (json == null) return null;
    return DownloadHistoryItem.fromJson(json);
  }

  Future<DownloadHistoryItem?> findExistingTrackAsync(
    HistoryLookupRequest request,
  ) async {
    final bySpotifyId = state.getBySpotifyId(request.spotifyId);
    if (bySpotifyId != null) return bySpotifyId;

    final isrc = request.isrc?.trim();
    if (isrc != null && isrc.isNotEmpty) {
      final byIsrc = state.getByIsrc(isrc);
      if (byIsrc != null) return byIsrc;
    }

    final byTrackArtist = state.findByTrackAndArtist(
      request.trackName,
      request.artistName,
    );
    if (byTrackArtist != null) return byTrackArtist;

    final json = await _db.findExistingTrack(request);
    if (json == null) return null;
    return DownloadHistoryItem.fromJson(json);
  }

  /// Checks existence for many tracks in one batched SQLite CTE lookup after
  /// hitting the in-memory indexes first.
  Future<List<bool>> hasExistingBatchAsync(
    List<HistoryLookupRequest> requests,
  ) async {
    if (requests.isEmpty) return const [];
    final hits = List<bool>.filled(requests.length, false);
    final missIndices = <int>[];
    final missRequests = <HistoryLookupRequest>[];
    for (var i = 0; i < requests.length; i++) {
      final request = requests[i];
      if (state.getBySpotifyId(request.spotifyId) != null) {
        hits[i] = true;
        continue;
      }
      final isrc = request.isrc?.trim();
      if (isrc != null && isrc.isNotEmpty && state.getByIsrc(isrc) != null) {
        hits[i] = true;
        continue;
      }
      if (state.findByTrackAndArtist(request.trackName, request.artistName) !=
          null) {
        hits[i] = true;
        continue;
      }
      missIndices.add(i);
      missRequests.add(request);
    }
    if (missRequests.isEmpty) return hits;
    final dbMatches = await _db.findExistingTracks(missRequests);
    for (var i = 0; i < missIndices.length; i++) {
      if (dbMatches[i] != null) hits[missIndices[i]] = true;
    }
    return hits;
  }

  Future<({DownloadHistoryItem item, int index})?> _historyItemForUpdate(
    String id,
  ) async {
    final index = state.items.indexWhere((item) => item.id == id);
    if (index >= 0) {
      return (item: state.items[index], index: index);
    }

    final json = await _db.getById(id);
    if (json == null) return null;
    return (item: DownloadHistoryItem.fromJson(json), index: -1);
  }

  Future<void> updateAudioMetadataForItem({
    required String id,
    String? quality,
    int? bitDepth,
    int? sampleRate,
    int? bitrate,
    String? format,
    int? trackNumber,
    int? totalTracks,
    int? discNumber,
    int? totalDiscs,
    int? duration,
    String? composer,
    bool? explicit,
    bool? hasLyrics,
    int? lyricsMetadataScanVersion,
    bool? hasReplayGain,
    int? replayGainMetadataScanVersion,
  }) => _enqueueHistoryWrite(() async {
    final target = await _historyItemForUpdate(id);
    if (target == null) {
      _historyLog.w(
        'Cannot update audio metadata for missing history item: $id',
      );
      return;
    }

    final current = target.item;
    final updated = current.copyWith(
      quality: quality,
      bitDepth: bitDepth,
      sampleRate: sampleRate,
      bitrate: bitrate,
      format: format,
      trackNumber: trackNumber,
      totalTracks: totalTracks,
      discNumber: discNumber,
      totalDiscs: totalDiscs,
      duration: duration,
      composer: composer,
      explicit: explicit,
      hasLyrics: hasLyrics,
      lyricsMetadataScanVersion: lyricsMetadataScanVersion,
      hasReplayGain: hasReplayGain,
      replayGainMetadataScanVersion: replayGainMetadataScanVersion,
    );

    if (updated.quality == current.quality &&
        updated.bitDepth == current.bitDepth &&
        updated.sampleRate == current.sampleRate &&
        updated.bitrate == current.bitrate &&
        updated.format == current.format &&
        updated.trackNumber == current.trackNumber &&
        updated.totalTracks == current.totalTracks &&
        updated.discNumber == current.discNumber &&
        updated.totalDiscs == current.totalDiscs &&
        updated.duration == current.duration &&
        updated.composer == current.composer &&
        updated.explicit == current.explicit &&
        updated.hasLyrics == current.hasLyrics &&
        updated.lyricsMetadataScanVersion ==
            current.lyricsMetadataScanVersion &&
        updated.hasReplayGain == current.hasReplayGain &&
        updated.replayGainMetadataScanVersion ==
            current.replayGainMetadataScanVersion) {
      return;
    }

    await _db.upsert(updated.toJson());
    final updatedItems = target.index >= 0
        ? ([...state.items]..[target.index] = updated)
        : state.items;
    state = state.copyWith(
      items: updatedItems,
      lookupItems: _lookupItemsWithUpdates([updated]),
    );
    // Swiping through older tracks can backfill several quality records in a
    // short burst. Coalesce their DB-derived Library refreshes just like
    // download completion writes instead of rebuilding every view per swipe.
    _scheduleIndexBump();
  });

  Future<void> updateMetadataForItem({
    required String id,
    required String trackName,
    required String artistName,
    required String albumName,
    String? coverUrl,
    String? albumArtist,
    String? isrc,
    int? trackNumber,
    int? totalTracks,
    int? discNumber,
    int? totalDiscs,
    String? releaseDate,
    String? genre,
    String? composer,
    String? label,
    String? copyright,
    bool? explicit,
    bool? hasLyrics,
    int? lyricsMetadataScanVersion,
  }) => _enqueueHistoryWrite(() async {
    final target = await _historyItemForUpdate(id);
    if (target == null) {
      _historyLog.w('Cannot update metadata for missing history item: $id');
      return;
    }

    final current = target.item;
    // An empty text or a zero is a tag taken out of the file.
    final updated = current
        .copyWith(
          trackName: trackName,
          artistName: artistName,
          albumName: albumName,
          coverUrl: coverUrl,
          albumArtist: albumArtist,
          isrc: isrc,
          trackNumber: trackNumber,
          totalTracks: totalTracks,
          discNumber: discNumber,
          totalDiscs: totalDiscs,
          releaseDate: releaseDate,
          genre: genre,
          composer: composer,
          label: label,
          copyright: copyright,
          explicit: explicit,
          hasLyrics: hasLyrics,
          lyricsMetadataScanVersion: lyricsMetadataScanVersion,
        )
        .without([
          if (albumArtist == '') 'albumArtist',
          if (isrc == '') 'isrc',
          if (trackNumber == 0) 'trackNumber',
          if (totalTracks == 0) 'totalTracks',
          if (discNumber == 0) 'discNumber',
          if (totalDiscs == 0) 'totalDiscs',
          if (releaseDate == '') 'releaseDate',
          if (genre == '') 'genre',
          if (composer == '') 'composer',
          if (label == '') 'label',
          if (copyright == '') 'copyright',
        ]);

    await _db.upsert(updated.toJson());
    final updatedItems = target.index >= 0
        ? ([...state.items]..[target.index] = updated)
        : state.items;
    state = state.copyWith(
      items: updatedItems,
      lookupItems: _lookupItemsWithUpdates([updated]),
    );
    _bumpHistoryRevision();
    if (hasLyrics != null) {
      // Listeners can enqueue a metadata probe themselves. Publish after the
      // history write without waiting inside its serialized write queue.
      unawaited(SourceMetadataEvents.instance.publish(updated.filePath));
    }
  });

  static const _audioExtensions = [
    '.flac',
    '.m4a',
    '.mp3',
    '.opus',
    '.ogg',
    '.wav',
    '.aiff',
    '.aac',
    '.mp4',
  ];

  Future<String?> _findConvertedSibling(String originalPath) async {
    final dotIndex = originalPath.lastIndexOf('.');
    if (dotIndex < 0) return null;
    final directoryPrefix = originalPath.substring(
      0,
      originalPath.lastIndexOf(Platform.pathSeparator) + 1,
    );
    final fileName = originalPath.substring(
      originalPath.lastIndexOf(Platform.pathSeparator) + 1,
    );

    for (final candidateName in _conversionRenameCandidates(
      fileName,
      includeAlternateExtensions: true,
    )) {
      final candidatePath = '$directoryPrefix$candidateName';
      if (candidatePath == originalPath) continue;
      try {
        if (await fileExists(candidatePath)) return candidatePath;
      } catch (_) {}
    }
    return null;
  }

  Future<
    ({
      List<String> orphanedIds,
      Map<String, String> replacementPaths,
      Map<String, String> replacementFileNames,
      Map<String, String> replacementRelativeDirs,
      Map<String, String> pathById,
      Set<String> recoveredIds,
    })
  >
  _inspectOrphanedEntries(
    List<Map<String, dynamic>> entries, {
    bool recoverMovedFiles = false,
  }) async {
    final orphanedIds = <String>[];
    // Downloads found in the current download folder after a move; recovery
    // has already stored their new paths.
    final recoveredIds = <String>{};
    final replacementPaths = <String, String>{};
    final replacementFileNames = <String, String>{};
    final replacementRelativeDirs = <String, String>{};
    final pathById = <String, String>{};
    final regularEntries = <Map<String, dynamic>>[];
    final safEntries = <Map<String, dynamic>>[];

    for (final entry in entries) {
      final id = entry['id'] as String;
      final filePath = (entry['file_path'] as String? ?? '').trim();
      if (filePath.isEmpty) continue;
      pathById[id] = filePath;
      if (entry['storage_mode'] == 'saf') {
        safEntries.add(entry);
      } else {
        regularEntries.add(entry);
      }
    }

    const checkChunkSize = 16;
    final sharedStorageReadable =
        !Platform.isAndroid ||
        regularEntries.isEmpty ||
        await _canReadAndroidSharedStorage();

    for (var i = 0; i < regularEntries.length; i += checkChunkSize) {
      final end = (i + checkChunkSize < regularEntries.length)
          ? i + checkChunkSize
          : regularEntries.length;
      final chunk = regularEntries.sublist(i, end);

      final checks = await Future.wait<MapEntry<String, bool?>?>(
        chunk.map((entry) async {
          final id = entry['id'] as String;
          final filePath = entry['file_path'] as String;
          try {
            // Only a confirmed absence removes a row: an unplugged drive, an
            // unmounted share or a lost permission keeps the download.
            var stored = await storedFileState(filePath);
            if (stored == true) return MapEntry(id, true);
            if (!sharedStorageReadable && _inAndroidSharedStorage(filePath)) {
              stored = null;
            }

            final moved = Platform.isAndroid || recoverMovedFiles
                ? await DownloadFileRecovery(
                    history: _db,
                  ).recover(filePath, historyId: id, knownMissing: true)
                : null;
            if (moved != null) {
              recoveredIds.add(id);
              return MapEntry(id, true);
            }
            final sibling = await _findConvertedSibling(filePath);
            if (sibling != null) {
              _historyLog.i(
                'Found converted sibling for $id: $filePath -> $sibling',
              );
              replacementPaths[id] = sibling;
              pathById[id] = sibling;
              return MapEntry(id, true);
            }

            return MapEntry(id, stored);
          } catch (e) {
            _historyLog.w('Error checking file existence for $id: $e');
            return MapEntry(id, null);
          }
        }),
      );

      for (final check in checks) {
        if (check != null && check.value == null) {
          _historyLog.d(
            'Keeping download whose storage cannot be checked: ${check.key} '
            '(${pathById[check.key] ?? ''})',
          );
        }
        if (check == null || check.value != false) continue;
        orphanedIds.add(check.key);
        _historyLog.d(
          'Found orphaned entry: ${check.key} (${pathById[check.key] ?? ''})',
        );
      }
    }

    if (safEntries.isNotEmpty && _safFolders) {
      final requests = <Map<String, dynamic>>[];
      for (final entry in safEntries) {
        final id = entry['id'] as String;
        final filePath = entry['file_path'] as String;
        var fileName = (entry['saf_file_name'] as String? ?? '').trim();
        if (fileName.isEmpty && isContentUri(filePath)) {
          fileName = _fileNameFromUri(filePath);
        }
        requests.add({
          'key': id,
          'tree_uri': entry['download_tree_uri'] as String? ?? '',
          'relative_dir': entry['saf_relative_dir'] as String? ?? '',
          'current_uri': isContentUri(filePath) ? filePath : '',
          'file_names': _conversionRenameCandidates(
            fileName,
            includeAlternateExtensions: true,
          ),
        });
      }

      try {
        final results = await PlatformBridge.inspectSafFiles(requests);
        final resultsById = <String, Map<String, dynamic>>{
          for (final result in results)
            if ((result['key'] as String? ?? '').isNotEmpty)
              result['key'] as String: result,
        };
        for (final entry in safEntries) {
          final id = entry['id'] as String;
          final result = resultsById[id];
          final status = result?['status'] as String? ?? 'unknown';
          // A folder that cannot be read, as on a removed SD card, proves
          // nothing missing, but its files may be in the new folder by now.
          final unreachable = recoverMovedFiles && status == 'unknown';
          if (status == 'missing' || unreachable) {
            try {
              final moved = await DownloadFileRecovery(history: _db).recover(
                entry['file_path'] as String,
                historyId: id,
                knownMissing: true,
              );
              if (moved != null) {
                recoveredIds.add(id);
                continue;
              }
            } catch (error) {
              _historyLog.w(
                'Retaining download while its new folder is unavailable: $error',
              );
              continue;
            }
            orphanedIds.add(id);
            _historyLog.d(
              'Found orphaned SAF entry: $id (${pathById[id] ?? ''})',
            );
            continue;
          }
          if (status != 'found' || result == null) continue;

          final uri = (result['uri'] as String? ?? '').trim();
          if (uri.isEmpty) continue;
          final fileName = (result['file_name'] as String? ?? '').trim();
          final relativeDir = (result['relative_dir'] as String? ?? '').trim();
          final oldPath = pathById[id] ?? '';
          final oldFileName = (entry['saf_file_name'] as String? ?? '').trim();
          final oldRelativeDir = (entry['saf_relative_dir'] as String? ?? '')
              .trim();
          if (uri != oldPath ||
              (fileName.isNotEmpty && fileName != oldFileName) ||
              (relativeDir.isNotEmpty && relativeDir != oldRelativeDir)) {
            replacementPaths[id] = uri;
            if (fileName.isNotEmpty) replacementFileNames[id] = fileName;
            if (relativeDir.isNotEmpty) {
              replacementRelativeDirs[id] = relativeDir;
            }
            pathById[id] = uri;
          }
        }
      } catch (error) {
        // A bridge or provider error is inconclusive. Never delete SAF history
        // when the batch inspection could not establish that files are absent.
        _historyLog.w('Unable to inspect SAF history entries: $error');
      }
    }

    return (
      orphanedIds: orphanedIds,
      replacementPaths: replacementPaths,
      replacementFileNames: replacementFileNames,
      replacementRelativeDirs: replacementRelativeDirs,
      pathById: pathById,
      recoveredIds: recoveredIds,
    );
  }

  void _applyHistoryPathAndDeletionChanges({
    required List<String> deletedIds,
    required Map<String, String> replacementPaths,
    Map<String, String> replacementFileNames = const {},
    Map<String, String> replacementRelativeDirs = const {},
  }) {
    if (deletedIds.isEmpty && replacementPaths.isEmpty) {
      return;
    }
    final deletedSet = deletedIds.toSet();
    DownloadHistoryItem? updateItem(DownloadHistoryItem item) {
      if (deletedSet.contains(item.id)) {
        return null;
      }
      final replacementPath = replacementPaths[item.id];
      final replacementFileName = replacementFileNames[item.id];
      final replacementRelativeDir = replacementRelativeDirs[item.id];
      if (replacementPath != null &&
          (replacementPath != item.filePath ||
              (replacementFileName != null &&
                  replacementFileName != item.safFileName) ||
              (replacementRelativeDir != null &&
                  replacementRelativeDir != item.safRelativeDir))) {
        return item.copyWith(
          filePath: replacementPath,
          safFileName: replacementFileName,
          safRelativeDir: replacementRelativeDir,
        );
      }
      return item;
    }

    state = state.copyWith(
      items: state.items
          .map(updateItem)
          .whereType<DownloadHistoryItem>()
          .toList(),
      loadedIndexVersion: state.loadedIndexVersion + 1,
      lookupItems: state.lookupItems
          .map(updateItem)
          .whereType<DownloadHistoryItem>()
          .toList(growable: false),
      totalCount: max(0, state.totalCount - deletedSet.length),
    );
  }

  Future<({int deleted, int repaired})> _commitInspectedHistoryChanges({
    required List<Map<String, dynamic>> entries,
    required List<String> orphanedIds,
    required Map<String, String> replacementPaths,
    required Map<String, String> replacementFileNames,
    required Map<String, String> replacementRelativeDirs,
  }) async {
    var outcome = (deleted: 0, repaired: 0);
    await _enqueueHistoryWrite(() async {
      final byId = {for (final entry in entries) entry['id'] as String: entry};
      final deletions = <Map<String, dynamic>>[];
      final repairedPaths = <String, String>{};
      final repairedNames = <String, String>{};
      final repairedDirs = <String, String>{};
      for (final id in {...orphanedIds, ...replacementPaths.keys}) {
        final entry = byId[id];
        final json = await _db.getById(id);
        if (entry == null || json == null) continue;
        final current = DownloadHistoryItem.fromJson(json);
        final inspectedAt = DateTime.tryParse(
          entry['downloaded_at']?.toString() ?? '',
        );
        if (current.filePath != entry['file_path'] ||
            current.storageMode != entry['storage_mode'] ||
            current.downloadTreeUri != entry['download_tree_uri'] ||
            (inspectedAt != null &&
                !current.downloadedAt.isAtSameMomentAs(inspectedAt))) {
          continue;
        }
        final replacement = replacementPaths[id];
        if (replacement == null) {
          deletions.add(entry);
          continue;
        }
        final name = current.safFileName == entry['saf_file_name']
            ? replacementFileNames[id]
            : null;
        final relativeDir = current.safRelativeDir == entry['saf_relative_dir']
            ? replacementRelativeDirs[id]
            : null;
        final repaired = await _db.updateFilePath(
          id,
          replacement,
          newSafFileName: name,
          newSafRelativeDir: relativeDir,
          expectedFilePath: entry['file_path'] as String,
          expectedDownloadedAt: entry['downloaded_at'] as String?,
        );
        if (!repaired) continue;
        repairedPaths[id] = replacement;
        if (name != null) repairedNames[id] = name;
        if (relativeDir != null) repairedDirs[id] = relativeDir;
      }
      final deletedIds = deletions.isEmpty
          ? <String>[]
          : await _db.deleteInspectedEntries(deletions);
      _applyHistoryPathAndDeletionChanges(
        deletedIds: deletedIds,
        replacementPaths: repairedPaths,
        replacementFileNames: repairedNames,
        replacementRelativeDirs: repairedDirs,
      );
      outcome = (deleted: deletedIds.length, repaired: repairedPaths.length);
    });
    return outcome;
  }

  Future<int> _cleanupOrphanedDownloadsIncremental({
    required int maxItems,
    required SharedPreferences prefs,
  }) async {
    final cursor = prefs.getInt(_startupOrphanCursorKey) ?? 0;
    final safeCursor = cursor < 0 ? 0 : cursor;
    final entries = await _db.getEntriesWithPathsPage(
      limit: maxItems,
      offset: safeCursor,
    );
    if (entries.isEmpty) {
      await prefs.remove(_startupOrphanCursorKey);
      return 0;
    }

    final result = await _inspectOrphanedEntries(entries);
    final checkedIds = result.pathById.keys.toSet();
    final previousSuspectIds = <String>{
      for (final id in checkedIds)
        if (prefs.getBool('$_startupOrphanSuspectPrefix$id') == true) id,
    };
    final decision = reconcileStartupOrphanSuspects(
      checkedIds: checkedIds,
      missingIds: result.orphanedIds.toSet(),
      previousSuspectIds: previousSuspectIds,
    );
    final prefWrites = <Future<bool>>[];
    for (final id in checkedIds) {
      final key = '$_startupOrphanSuspectPrefix$id';
      final legacyKey = '$_legacyStartupOrphanSuspectPrefix$id';
      if (prefs.containsKey(legacyKey)) {
        prefWrites.add(prefs.remove(legacyKey));
      }
      if (decision.pendingIds.contains(id)) {
        if (prefs.getBool(key) != true) {
          prefWrites.add(prefs.setBool(key, true));
        }
        _historyLog.d(
          'Deferring orphan removal until next pass: $id (${result.pathById[id] ?? ''})',
        );
      } else if (prefs.containsKey(key)) {
        prefWrites.add(prefs.remove(key));
      }
    }
    for (final replacement in result.replacementPaths.entries) {
      final key = '$_startupOrphanSuspectPrefix${replacement.key}';
      if (prefs.containsKey(key)) {
        prefWrites.add(prefs.remove(key));
      }
    }
    if (prefWrites.isNotEmpty) {
      await Future.wait(prefWrites);
    }

    final confirmedOrphanIds = decision.confirmedIds.toList(growable: false);
    final committed = await _commitInspectedHistoryChanges(
      entries: entries,
      orphanedIds: confirmedOrphanIds,
      replacementPaths: result.replacementPaths,
      replacementFileNames: result.replacementFileNames,
      replacementRelativeDirs: result.replacementRelativeDirs,
    );

    if (entries.length < maxItems) {
      await prefs.remove(_startupOrphanCursorKey);
    } else {
      final nextCursor = result.orphanedIds.isNotEmpty
          ? safeCursor
          : safeCursor + entries.length;
      await prefs.setInt(_startupOrphanCursorKey, nextCursor);
    }

    if (committed.deleted > 0 || committed.repaired > 0) {
      _historyLog.i(
        'Startup orphan cleanup pass: removed=${committed.deleted}, repaired=${committed.repaired}, checked=${entries.length}',
      );
    }
    return committed.deleted;
  }

  Future<int> cleanupOrphanedDownloads() async {
    _historyLog.i('Starting orphaned downloads cleanup...');
    final orphanedIds = <String>[];
    final replacementPaths = <String, String>{};
    final replacementFileNames = <String, String>{};
    final replacementRelativeDirs = <String, String>{};
    final inspectedEntries = <Map<String, dynamic>>[];
    const pageSize = 256;
    var offset = 0;

    while (true) {
      final entries = await _db.getEntriesWithPathsPage(
        limit: pageSize,
        offset: offset,
      );
      if (entries.isEmpty) {
        break;
      }

      inspectedEntries.addAll(entries);
      final result = await _inspectOrphanedEntries(entries);
      orphanedIds.addAll(result.orphanedIds);
      replacementPaths.addAll(result.replacementPaths);
      replacementFileNames.addAll(result.replacementFileNames);
      replacementRelativeDirs.addAll(result.replacementRelativeDirs);

      if (entries.length < pageSize) {
        break;
      }
      // Deletions are applied only after inspection finishes, so advance by
      // the full page. Subtracting missing rows here can repeatedly fetch the
      // same page forever when an entire page is orphaned.
      offset += entries.length;
    }

    if (orphanedIds.isEmpty && replacementPaths.isEmpty) {
      _historyLog.i('No orphaned entries found');
      return 0;
    }

    final committed = await _commitInspectedHistoryChanges(
      entries: inspectedEntries,
      orphanedIds: orphanedIds,
      replacementPaths: replacementPaths,
      replacementFileNames: replacementFileNames,
      replacementRelativeDirs: replacementRelativeDirs,
    );

    _historyLog.i(
      'Cleaned up ${committed.deleted} orphaned entries and repaired ${committed.repaired} paths',
    );
    return committed.deleted;
  }

  /// The downloads [cleanupOrphanedDownloads] would remove. Nothing changes.
  Future<List<DownloadHistoryItem>> findOrphanedDownloads() async {
    const pageSize = 256;
    final ids = <String>[];
    for (var offset = 0; ; offset += pageSize) {
      final entries = await _db.getEntriesWithPathsPage(
        limit: pageSize,
        offset: offset,
      );
      if (entries.isEmpty) break;
      ids.addAll((await _inspectOrphanedEntries(entries)).orphanedIds);
      if (entries.length < pageSize) break;
    }
    if (ids.isEmpty) return const [];
    return [
      for (final json in (await _db.getByIds(ids)).values)
        DownloadHistoryItem.fromJson(json),
    ];
  }

  /// Relinks downloads whose files were moved: into the current download
  /// folder with the same subfolders and name, or to a converted copy next to
  /// the old file. Unlike [cleanupOrphanedDownloads], nothing is removed;
  /// downloads whose files cannot be found are only counted as [missing].
  Future<({int relinked, int missing})> findMovedDownloads() async {
    _historyLog.i('Looking for moved downloads...');
    final missingIds = <String>{};
    final recoveredIds = <String>{};
    final replacementPaths = <String, String>{};
    final replacementFileNames = <String, String>{};
    final replacementRelativeDirs = <String, String>{};
    final inspectedEntries = <Map<String, dynamic>>[];
    const pageSize = 256;
    var offset = 0;

    while (true) {
      final entries = await _db.getEntriesWithPathsPage(
        limit: pageSize,
        offset: offset,
      );
      if (entries.isEmpty) break;
      inspectedEntries.addAll(entries);
      final result = await _inspectOrphanedEntries(
        entries,
        recoverMovedFiles: true,
      );
      missingIds.addAll(result.orphanedIds);
      recoveredIds.addAll(result.recoveredIds);
      replacementPaths.addAll(result.replacementPaths);
      replacementFileNames.addAll(result.replacementFileNames);
      replacementRelativeDirs.addAll(result.replacementRelativeDirs);
      if (entries.length < pageSize) break;
      // Recovery changes paths, not rows, so the pages stay in place.
      offset += entries.length;
    }

    var repaired = 0;
    if (replacementPaths.isNotEmpty) {
      final committed = await _commitInspectedHistoryChanges(
        entries: inspectedEntries,
        orphanedIds: const [],
        replacementPaths: replacementPaths,
        replacementFileNames: replacementFileNames,
        replacementRelativeDirs: replacementRelativeDirs,
      );
      repaired = committed.repaired;
    }
    final relinked = recoveredIds.length + repaired;
    _historyLog.i(
      'Relinked $relinked moved downloads; ${missingIds.length} still missing',
    );
    return (relinked: relinked, missing: missingIds.length);
  }

  Future<void> clearHistory() async {
    try {
      await _enqueueHistoryWrite(() async {
        await _db.clearAll();
        state = DownloadHistoryState(
          loadedIndexVersion: state.loadedIndexVersion + 1,
        );
      });
    } catch (error, stack) {
      _historyLog.e('Failed to clear database: $error', error, stack);
    }
  }

  /// Serializes backup replacement with existing history writes. Repair iOS
  /// paths before publishing the restored history to Library and maintenance.
  Future<void> restoreFromBackupOperation(Future<void> Function() restore) =>
      _enqueueHistoryWrite(() async {
        await restore();
        await _db.migrateIosContainerPaths(force: true);
        await _loadFromDatabase();
      });
}

final downloadHistoryProvider =
    NotifierProvider<DownloadHistoryNotifier, DownloadHistoryState>(
      DownloadHistoryNotifier.new,
    );

HistoryLookupRequest historyLookupForTrack(
  Track track, {
  bool matchAlbum = false,
}) {
  return HistoryLookupRequest(
    spotifyId: track.id,
    isrc: track.isrc,
    trackName: track.name,
    artistName: track.artistName,
    albumName: matchAlbum ? track.albumName : null,
  );
}

// Batch lookups deliberately avoid per-row SAF verification; startup repair
// reconciles stale rows.
final downloadHistoryBatchExistsProvider = FutureProvider.autoDispose
    .family<Set<String>, HistoryBatchLookupRequest>((ref, request) async {
      ref.watch(
        downloadHistoryProvider.select((state) => state.loadedIndexVersion),
      );
      final rows = await HistoryDatabase.instance.findExistingTracks(
        request.tracks,
      );
      return <String>{
        for (var i = 0; i < rows.length; i++)
          if (rows[i] != null) request.tracks[i].lookupKey,
      };
    });

/// The in-memory index keys of one lookup, derived once per request.
typedef _MemoryLookupKeys = ({
  List<String> spotifyIds,
  String isrc,
  String trackArtist,
});

_MemoryLookupKeys _memoryLookupKeys(HistoryLookupRequest request) => (
  spotifyIds: HistoryDatabase.spotifyLookupCandidates(request.spotifyId),
  isrc: request.isrc?.trim() ?? '',
  trackArtist: DownloadHistoryState.trackArtistKey(
    request.trackName,
    request.artistName,
  ),
);

bool _historyLookupExistsInMemory(
  DownloadHistoryState state,
  _MemoryLookupKeys keys,
) {
  for (final candidate in keys.spotifyIds) {
    if (state.getBySpotifyId(candidate) != null) return true;
  }

  if (keys.isrc.isNotEmpty && state.getByIsrc(keys.isrc) != null) {
    return true;
  }

  return state.findByTrackArtistKey(keys.trackArtist) != null;
}

Set<String> _mergeVisibleHistoryKeys(
  DownloadHistoryState state,
  List<_MemoryLookupKeys> memoryKeys,
  List<String> lookupKeys,
  Set<String> persistedKeys,
) {
  final keys = <String>{...persistedKeys};
  for (var i = 0; i < memoryKeys.length; i++) {
    if (_historyLookupExistsInMemory(state, memoryKeys[i])) {
      keys.add(lookupKeys[i]);
    }
  }
  return keys;
}

Set<String> mergeVisibleHistoryLookupKeys({
  required DownloadHistoryState state,
  required HistoryBatchLookupRequest request,
  required Set<String> persistedKeys,
}) => _mergeVisibleHistoryKeys(
  state,
  request.tracks.map(_memoryLookupKeys).toList(growable: false),
  request.lookupKeys,
  persistedKeys,
);

class _VisibleHistoryBatchExistsNotifier extends Notifier<Set<String>> {
  _VisibleHistoryBatchExistsNotifier(this.request);

  final HistoryBatchLookupRequest request;
  late final List<String> _lookupKeys = request.lookupKeys;
  late final List<_MemoryLookupKeys> _memoryKeys = request.tracks
      .map(_memoryLookupKeys)
      .toList(growable: false);
  late final ({
    Map<String, List<String>> bySpotifyId,
    Map<String, List<String>> byIsrc,
    Map<String, List<String>> byTrackArtist,
  })
  _reverseIndex = _buildReverseIndex();
  List<DownloadHistoryItem>? _mergedLookupItems;
  Set<String>? _mergedPersistedKeys;
  Set<String> _merged = const <String>{};

  ({
    Map<String, List<String>> bySpotifyId,
    Map<String, List<String>> byIsrc,
    Map<String, List<String>> byTrackArtist,
  })
  _buildReverseIndex() {
    final bySpotifyId = <String, List<String>>{};
    final byIsrc = <String, List<String>>{};
    final byTrackArtist = <String, List<String>>{};
    for (var i = 0; i < _memoryKeys.length; i++) {
      final memory = _memoryKeys[i];
      final lookupKey = _lookupKeys[i];
      for (final candidate in memory.spotifyIds) {
        (bySpotifyId[candidate] ??= <String>[]).add(lookupKey);
      }
      if (memory.isrc.isNotEmpty) {
        (byIsrc[memory.isrc] ??= <String>[]).add(lookupKey);
      }
      if (memory.trackArtist.isNotEmpty) {
        (byTrackArtist[memory.trackArtist] ??= <String>[]).add(lookupKey);
      }
    }
    return (
      bySpotifyId: bySpotifyId,
      byIsrc: byIsrc,
      byTrackArtist: byTrackArtist,
    );
  }

  List<String>? _matchingLookupKeys(DownloadHistoryItem item) {
    List<String>? matched;
    void addAll(List<String>? keys) {
      if (keys == null) return;
      (matched ??= <String>[]).addAll(keys);
    }

    // Untrimmed, as the history indexes the full merge reads store them.
    final spotifyId = item.spotifyId;
    if (spotifyId != null && spotifyId.isNotEmpty) {
      addAll(_reverseIndex.bySpotifyId[spotifyId]);
    }
    final isrc = item.isrc;
    if (isrc != null && isrc.isNotEmpty) {
      addAll(_reverseIndex.byIsrc[isrc]);
    }
    final trackArtist = DownloadHistoryState.trackArtistKey(
      item.trackName,
      item.artistName,
    );
    if (trackArtist.isNotEmpty) {
      addAll(_reverseIndex.byTrackArtist[trackArtist]);
    }
    return matched;
  }

  @override
  Set<String> build() {
    final history = ref.watch(downloadHistoryProvider);
    final persistedKeys = ref
        .watch(downloadHistoryBatchExistsProvider(request))
        .maybeWhen(
          skipLoadingOnReload: true,
          skipLoadingOnRefresh: true,
          data: (keys) => keys,
          orElse: () => const <String>{},
        );
    final lookupItems = history.lookupItems;
    final previousLookupItems = _mergedLookupItems;
    // The lookup indexes live and change with lookupItems, so revision bumps
    // and count refreshes cannot change which tracks are held in memory.
    if (identical(lookupItems, previousLookupItems) &&
        identical(persistedKeys, _mergedPersistedKeys)) {
      return _merged;
    }
    // One finished download prepends one row: match just that row against the
    // request's reverse index instead of every requested track.
    if (previousLookupItems != null &&
        previousLookupItems.isNotEmpty &&
        identical(persistedKeys, _mergedPersistedKeys) &&
        lookupItems.length == previousLookupItems.length + 1 &&
        identical(lookupItems[1], previousLookupItems.first) &&
        identical(lookupItems.last, previousLookupItems.last)) {
      final matched = _matchingLookupKeys(lookupItems.first);
      _mergedLookupItems = lookupItems;
      if (matched == null || matched.every(_merged.contains)) {
        return _merged;
      }
      _merged = <String>{..._merged, ...matched};
      return _merged;
    }
    _merged = _mergeVisibleHistoryKeys(
      history,
      _memoryKeys,
      _lookupKeys,
      persistedKeys,
    );
    _mergedLookupItems = lookupItems;
    _mergedPersistedKeys = persistedKeys;
    return _merged;
  }

  @override
  bool updateShouldNotify(Set<String> previous, Set<String> next) =>
      !setEquals(previous, next);
}

final _visibleHistoryBatchExistsProvider = NotifierProvider.autoDispose
    .family<
      _VisibleHistoryBatchExistsNotifier,
      Set<String>,
      HistoryBatchLookupRequest
    >(_VisibleHistoryBatchExistsNotifier.new);

/// UI-facing history lookup that keeps the last database result visible while
/// a batch query reloads and immediately merges downloads persisted in memory.
/// This prevents completed tracks from losing their Play action until the
/// remainder of a large download batch finishes.
final downloadHistoryVisibleBatchExistsProvider = Provider.autoDispose
    .family<Set<String>, HistoryBatchLookupRequest>(
      (ref, request) => ref.watch(_visibleHistoryBatchExistsProvider(request)),
    );

class DownloadedAlbumTracksRequest {
  final String albumName;
  final String artistName;

  const DownloadedAlbumTracksRequest({
    required this.albumName,
    required this.artistName,
  });

  @override
  bool operator ==(Object other) =>
      other is DownloadedAlbumTracksRequest &&
      other.albumName == albumName &&
      other.artistName == artistName;

  @override
  int get hashCode => Object.hash(albumName, artistName);
}

final downloadedAlbumTracksProvider = FutureProvider.autoDispose
    .family<List<DownloadHistoryItem>, DownloadedAlbumTracksRequest>((
      ref,
      request,
    ) async {
      ref.watch(
        downloadHistoryProvider.select((state) => state.loadedIndexVersion),
      );
      final rows = await HistoryDatabase.instance.getAlbumTracks(
        request.albumName,
        request.artistName,
      );
      return rows.map(DownloadHistoryItem.fromJson).toList(growable: false);
    });
