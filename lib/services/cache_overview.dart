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
    final appCacheDirFuture = getApplicationCacheDirectory();
    final tempDirFuture = getTemporaryDirectory();
    final appSupportDirFuture = getApplicationSupportDirectory();
    final coverStatsFuture = CoverCacheManager.getStats();
    final motionStatsFuture = MotionArtworkStore.defaultDirectory().then(
      CacheMaintenanceService.scanDirectory,
    );
    final prefsFuture = SharedPreferences.getInstance();
    final trackCacheEntriesFuture = _trackCacheSize();

    final appCacheDir = await appCacheDirFuture;
    final tempDir = await tempDirFuture;
    final appCachePath = p.normalize(appCacheDir.path);
    final tempPath = p.normalize(tempDir.path);
    final tempIsSameAsAppCache = appCachePath == tempPath;

    final appCacheStatsFuture = CacheMaintenanceService.scanDirectory(
      Directory(appCachePath),
    );
    final tempStatsFuture = tempIsSameAsAppCache
        ? Future<DirectoryStats?>.value(null)
        : CacheMaintenanceService.scanDirectory(Directory(tempPath));

    final appSupportDir = await appSupportDirFuture;
    final libraryCoverStatsFuture = CacheMaintenanceService.scanDirectory(
      Directory('${appSupportDir.path}/library_covers'),
    );
    final audioAnalysisStatsFuture = CacheMaintenanceService.scanDirectory(
      AudioAnalysisDiskCache.directoryIn(appSupportDir.path),
    );

    // The first scan to fail ends the wait; the others must not report
    // theirs as uncaught.
    for (final scan in <Future<Object?>>[
      coverStatsFuture,
      motionStatsFuture,
      appCacheStatsFuture,
      tempStatsFuture,
      libraryCoverStatsFuture,
      audioAnalysisStatsFuture,
    ]) {
      scan.ignore();
    }
    final prefs = await prefsFuture;
    final exploreBytes = await ExploreCacheStore(prefs).sizeBytes();

    return CacheOverview(
      appCacheStats: await appCacheStatsFuture,
      tempStats: await tempStatsFuture,
      tempIsSameAsAppCache: tempIsSameAsAppCache,
      coverStats: await coverStatsFuture,
      motionStats: await motionStatsFuture,
      libraryCoverStats: await libraryCoverStatsFuture,
      audioAnalysisStats: await audioAnalysisStatsFuture,
      exploreCacheBytes: exploreBytes,
      hasExploreCache: exploreBytes > 0,
      trackCacheEntries: await trackCacheEntriesFuture,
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
  @override
  CacheOverview? build() => null;

  Future<CacheOverview> measure() async =>
      state = await CacheOverview.measure();

  /// Measures unless that was done since the app started.
  Future<void> ensure() async {
    if (state != null) return;
    try {
      await measure();
    } catch (_) {
      // The page that needs the numbers says why there are none.
    }
  }
}
