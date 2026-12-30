import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/services/audio_analysis_cache.dart';
import 'package:mornye/services/cache_maintenance_service.dart';
import 'package:mornye/services/cover_cache_manager.dart';
import 'package:mornye/services/explore_cache_store.dart';
import 'package:mornye/services/motion_artwork_store.dart';
import 'package:mornye/services/platform_bridge.dart';

/// What the app keeps on disk to be fast, by kind.
class CacheOverview {
  const CacheOverview({
    required this.appCacheStats,
    this.tempStats,
    required this.tempIsSameAsAppCache,
    required this.coverStats,
    required this.motionStats,
    required this.libraryCoverStats,
    required this.audioAnalysisStats,
    required this.exploreCacheBytes,
    required this.hasExploreCache,
    required this.trackCacheEntries,
  });

  final DirectoryStats appCacheStats;
  final DirectoryStats? tempStats;
  final bool tempIsSameAsAppCache;
  final CacheStats coverStats;
  final DirectoryStats motionStats;
  final DirectoryStats libraryCoverStats;
  final DirectoryStats audioAnalysisStats;
  final int exploreCacheBytes;
  final bool hasExploreCache;
  final int trackCacheEntries;

  int get totalKnownDiskCacheBytes {
    return appCacheStats.totalSizeBytes +
        (tempStats?.totalSizeBytes ?? 0) +
        coverStats.totalSizeBytes +
        libraryCoverStats.totalSizeBytes +
        audioAnalysisStats.totalSizeBytes +
        motionStats.totalSizeBytes +
        exploreCacheBytes;
  }

  static Future<CacheOverview> measure() async {
    // Observe all directory errors immediately. A platform failure can
    // affect several paths before even the first directory resolves.
    final (appCacheDir, tempDir, support, prefs) = await (
      getApplicationCacheDirectory(),
      getTemporaryDirectory(),
      getApplicationSupportDirectory(),
      SharedPreferences.getInstance(),
    ).wait;
    final appCachePath = p.normalize(appCacheDir.path);
    final tempPath = p.normalize(tempDir.path);
    final tempIsSameAsAppCache = appCachePath == tempPath;

    final scan = CacheMaintenanceService.scanDirectory;
    final (
      app,
      temp,
      covers,
      motion,
      library,
      analysis,
      explore,
      tracks,
    ) = await (
      scan(Directory(appCachePath)),
      tempIsSameAsAppCache
          ? Future<DirectoryStats?>.value()
          : scan(Directory(tempPath)),
      CoverCacheManager.getStats(),
      scan(MotionArtworkStore.directoryIn(support.path)),
      scan(Directory('${support.path}/library_covers')),
      scan(AudioAnalysisDiskCache.directoryIn(support.path)),
      ExploreCacheStore(prefs).sizeBytes(),
      _trackCacheSize(),
    ).wait;

    return CacheOverview(
      appCacheStats: app,
      tempStats: temp,
      tempIsSameAsAppCache: tempIsSameAsAppCache,
      coverStats: covers,
      motionStats: motion,
      libraryCoverStats: library,
      audioAnalysisStats: analysis,
      exploreCacheBytes: explore,
      hasExploreCache: explore > 0,
      trackCacheEntries: tracks,
    );
  }

  static Future<int> _trackCacheSize() async {
    try {
      return await PlatformBridge.getTrackCacheSize();
    } catch (_) {
      return 0;
    }
  }
}

/// What was measured last, for pages that only mention it. The Storage part
/// of Settings measures anew.
final cacheOverviewProvider =
    NotifierProvider<CacheOverviewNotifier, CacheOverview?>(
      CacheOverviewNotifier.new,
    );

class CacheOverviewNotifier extends Notifier<CacheOverview?> {
  Future<CacheOverview>? _active;
  int _revision = 0;
  int _measured = 0;

  @override
  CacheOverview? build() => null;

  /// A clear can finish before the scan that began on entry to Settings.
  /// Keep the last known sizes on screen until a fresh scan is ready.
  void filesChanged() => _revision++;

  Future<CacheOverview> measure() => _active ??= _read();

  Future<CacheOverview> _read() async {
    try {
      while (true) {
        final revision = _revision;
        final CacheOverview sizes;
        try {
          sizes = await CacheOverview.measure();
        } catch (_) {
          if (!ref.mounted || revision == _revision) rethrow;
          // Removing files during a scan may also make that scan fail.
          continue;
        }
        if (!ref.mounted) return sizes;
        if (revision != _revision) continue;
        _measured = revision;
        state = sizes;
        return sizes;
      }
    } finally {
      _active = null;
    }
  }

  /// Measures unless that was done since the app started.
  Future<void> ensure() async {
    if (state != null && _measured == _revision) return;
    try {
      await measure();
    } catch (_) {
      // The page that needs the numbers says why there are none.
    }
  }
}
