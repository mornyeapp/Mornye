import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mornye/models/settings.dart';
import 'package:mornye/controllers/queue_library_refresh_policy.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/widgets/pinned_section_sliver_list.dart';

void main() {
  const empty = QueueLibraryCounts(
    allTrackCount: 0,
    albumCount: 0,
    singleTrackCount: 0,
  );
  const cached = QueueLibraryCounts(
    allTrackCount: 20,
    albumCount: 2,
    singleTrackCount: 3,
  );
  const fallback = QueueLibraryCounts(
    allTrackCount: 15,
    albumCount: 1,
    singleTrackCount: 4,
  );

  test('keeps cached counts when a download refresh returns empty', () {
    final resolved = resolveQueueLibraryCountsSnapshot(
      current: empty,
      cached: cached,
      activeDownloadFallback: fallback,
    );

    expect(identical(resolved, cached), isTrue);
  });

  test('uses in-memory history when no page cache exists yet', () {
    final resolved = resolveQueueLibraryCountsSnapshot(
      current: empty,
      activeDownloadFallback: fallback,
    );

    expect(identical(resolved, fallback), isTrue);
  });

  test('allows a legitimate empty refresh without an active fallback', () {
    final resolved = resolveQueueLibraryCountsSnapshot(
      current: empty,
      cached: cached,
    );

    expect(identical(resolved, empty), isTrue);
    expect(
      shouldRetainQueueLibraryPageSnapshot(
        currentIsEmpty: true,
        cachedHasContent: true,
        activeDownloadFallbackAvailable: false,
      ),
      isFalse,
    );
  });

  test('retains a non-empty page only while its fallback is available', () {
    expect(
      shouldRetainQueueLibraryPageSnapshot(
        currentIsEmpty: true,
        cachedHasContent: true,
        activeDownloadFallbackAvailable: true,
      ),
      isTrue,
    );
    expect(
      shouldRetainQueueLibraryPageSnapshot(
        currentIsEmpty: false,
        cachedHasContent: true,
        activeDownloadFallbackAvailable: true,
      ),
      isFalse,
    );
  });

  test('completion bridge prefers distinct finalized path candidates', () {
    expect(
      resolveCompletionBridgePlayableCandidates(
        historyFilePath: ' /music/final.flac ',
        completedItemFilePath: '/music/completed.flac',
      ),
      ['/music/final.flac', '/music/completed.flac'],
    );
    expect(
      resolveCompletionBridgePlayableCandidates(
        historyFilePath: ' /music/final.flac ',
        completedItemFilePath: '/music/final.flac',
      ),
      ['/music/final.flac'],
    );
    expect(
      resolveCompletionBridgePlayablePath(
        historyFilePath: ' ',
        completedItemFilePath: ' /music/completed.flac ',
      ),
      '/music/completed.flac',
    );
    expect(
      resolveCompletionBridgePlayablePath(
        historyFilePath: null,
        completedItemFilePath: '',
      ),
      isNull,
    );
  });

  test(
    'completion bridge survives partial album cancellation until landing',
    () {
      expect(
        shouldRetainCompletionBridge(
          queueItemExists: true,
          isRequeued: false,
          hasActiveDownloads: false,
          libraryRowLanded: false,
          hasHistoryItem: true,
          expired: true,
        ),
        isTrue,
      );
      expect(
        shouldRetainCompletionBridge(
          queueItemExists: true,
          isRequeued: false,
          hasActiveDownloads: false,
          libraryRowLanded: true,
          hasHistoryItem: true,
          expired: true,
        ),
        isFalse,
      );
    },
  );

  test('unpersisted completion bridge retains only its short grace period', () {
    expect(
      shouldRetainCompletionBridge(
        queueItemExists: true,
        isRequeued: false,
        hasActiveDownloads: false,
        libraryRowLanded: false,
        hasHistoryItem: false,
        expired: false,
      ),
      isTrue,
    );
    expect(
      shouldRetainCompletionBridge(
        queueItemExists: true,
        isRequeued: false,
        hasActiveDownloads: false,
        libraryRowLanded: false,
        hasHistoryItem: false,
        expired: true,
      ),
      isFalse,
    );
  });

  test('removed completion cannot reappear during another download', () {
    for (final expired in [false, true]) {
      for (final hasHistoryItem in [false, true]) {
        expect(
          shouldRetainCompletionBridge(
            queueItemExists: false,
            isRequeued: false,
            hasActiveDownloads: true,
            libraryRowLanded: false,
            hasHistoryItem: hasHistoryItem,
            expired: expired,
          ),
          isFalse,
        );
      }
    }
  });

  test('completion bridge fallback follows the current label mode', () {
    expect(
      buildCompletionBridgeFallbackQualityLabel(
        mode: AppSettings.libraryQualityLabelFileFormat,
        completedItemFilePath: '/music/completed.flac',
        storedQuality: '24-bit/96kHz',
      ),
      'FLAC',
    );
    expect(
      buildCompletionBridgeFallbackQualityLabel(
        mode: AppSettings.libraryQualityLabelBitDepthOnly,
        completedItemFilePath: '/music/completed.flac',
        storedQuality: '24-bit/96kHz',
      ),
      '24-bit',
    );
    expect(
      buildCompletionBridgeFallbackQualityLabel(
        mode: AppSettings.libraryQualityLabelBitrate,
        completedItemFilePath: '/music/completed.flac',
        storedQuality: '24-bit/96kHz',
      ),
      isNull,
    );
  });

  test(
    'completion probe falls back from stale history to completed path',
    () async {
      final checkedPaths = <String>[];
      final probe = CompletionBridgePlayableProbeCache(
        pathExists: (path) async {
          checkedPaths.add(path);
          return path == '/music/completed.flac';
        },
        retryDelays: const [],
      );
      addTearDown(probe.dispose);

      final result = probe.listenable(
        historyFilePath: '/music/stale.flac',
        completedItemFilePath: '/music/completed.flac',
      );
      expect(result.value.status, CompletionBridgePlayableStatus.checking);
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(checkedPaths, ['/music/stale.flac', '/music/completed.flac']);
      expect(result.value.status, CompletionBridgePlayableStatus.playable);
      expect(result.value.path, '/music/completed.flac');
    },
  );

  testWidgets('library file cache skips rows discarded during a jump', (
    tester,
  ) async {
    final checks = <String>[];
    final cache = LibraryFileAvailabilityCache(
      pathExists: (path) async {
        checks.add(path);
        return path != '100';
      },
      normalizePath: (path) => path ?? '',
      retryDelays: const [],
    );
    addTearDown(cache.dispose);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: CustomScrollView(
          controller: scroll,
          scrollCacheExtent: const ScrollCacheExtent.pixels(0),
          slivers: [
            PinnedSectionSliverList(
              headerIndexes: const [],
              delegate: SliverChildBuilderDelegate((_, index) {
                return ValueListenableBuilder<bool>(
                  valueListenable: cache.listenable('$index', forRow: true),
                  builder: (_, found, _) => SizedBox(
                    height: 50,
                    child: Text(found ? 'Song $index' : 'Missing $index'),
                  ),
                );
              }, childCount: 300),
            ),
          ],
        ),
      ),
    );
    await tester.pump(Duration.zero);
    expect(checks, contains('0'));
    checks.clear();
    scroll.jumpTo(12000);
    await tester.pump();
    await tester.pump(Duration.zero);
    expect(checks, contains('240'));
    final mounted = find.byType(
      ValueListenableBuilder<bool>,
      skipOffstage: false,
    );
    expect(checks.length, mounted.evaluate().length);
    expect(checks.length, lessThan(20));
    expect(checks, isNot(contains('100')));

    scroll.jumpTo(5000);
    await tester.pump();
    await tester.pump(Duration.zero);
    expect(checks, contains('100'));
    expect(find.text('Missing 100'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('explicit file checks survive a discarded row', (tester) async {
    final checks = <String>[];
    final cache = LibraryFileAvailabilityCache(
      pathExists: (path) async {
        checks.add(path);
        return false;
      },
      normalizePath: (path) => path ?? '',
      retryDelays: const [],
    );
    addTearDown(cache.dispose);
    final shared = cache.listenable('shared', forRow: true);
    expect(cache.listenable('shared'), same(shared));
    final direct = cache.listenable('direct');
    expect(cache.listenable('direct', forRow: true), same(direct));
    final updated = cache.listenable('updated', forRow: true);
    cache.refreshForPath('updated');
    await tester.pump(Duration.zero);
    expect(checks, unorderedEquals(['shared', 'direct', 'updated']));
    expect([shared.value, direct.value, updated.value], everyElement(isFalse));
  });

  testWidgets('library file cache keeps a shared row and publication retries', (
    tester,
  ) async {
    var checks = 0;
    final cache = LibraryFileAvailabilityCache(
      pathExists: (_) async => ++checks == 2,
      normalizePath: (path) => path ?? '',
      retryDelays: const [Duration(milliseconds: 15)],
    );
    addTearDown(cache.dispose);
    final first = cache.listenable('track', forRow: true);
    final second = cache.listenable('track', forRow: true);
    void watchFirst() {}
    void watchSecond() {}
    first.addListener(watchFirst);
    second.addListener(watchSecond);
    first.removeListener(watchFirst);
    await tester.pump(Duration.zero);
    expect(checks, 1);
    second.removeListener(watchSecond);
    await tester.pump(const Duration(milliseconds: 20));
    expect(checks, 2);
    expect(second.value, isTrue);
  });

  test('library file cache hides transient publication misses', () async {
    var checks = 0;
    final cache = LibraryFileAvailabilityCache(
      pathExists: (_) async => ++checks >= 3,
      normalizePath: (path) => path ?? '',
      retryDelays: const [Duration.zero, Duration.zero],
    );
    addTearDown(cache.dispose);

    final availability = cache.listenable('/music/new.flac');
    final publishedValues = <bool>[];
    availability.addListener(() => publishedValues.add(availability.value));
    expect(availability.value, isTrue);

    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(checks, 3);
    expect(availability.value, isTrue);
    expect(publishedValues, isNot(contains(false)));
  });

  test('library file cache rechecks a stale confirmed miss', () async {
    var exists = false;
    final cache = LibraryFileAvailabilityCache(
      pathExists: (_) async => exists,
      normalizePath: (path) => path ?? '',
      retryDelays: const [],
      missingRecheckAfter: Duration.zero,
    );
    addTearDown(cache.dispose);

    final availability = cache.listenable('/music/late.flac');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(availability.value, isFalse);

    exists = true;
    expect(identical(cache.listenable('/music/late.flac'), availability), true);
    await Future<void>.delayed(const Duration(milliseconds: 10));

    expect(availability.value, isTrue);
  });

  test('completion probe heals the normal library file cache', () async {
    final availabilityCache = LibraryFileAvailabilityCache(
      pathExists: (_) async => false,
      normalizePath: (path) => path ?? '',
      retryDelays: const [],
    );
    addTearDown(availabilityCache.dispose);

    final availability = availabilityCache.listenable(
      'content://downloads/final.flac',
    );
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(availability.value, isFalse);

    final completionProbe = CompletionBridgePlayableProbeCache(
      pathExists: (_) async => true,
      onPlayable: availabilityCache.markExists,
      retryDelays: const [],
    );
    addTearDown(completionProbe.dispose);
    completionProbe.listenable(
      completedItemFilePath: 'content://downloads/final.flac',
    );
    await Future<void>.delayed(const Duration(milliseconds: 10));

    expect(availability.value, isTrue);
  });

  test(
    'download completion explicitly refreshes cached missing paths',
    () async {
      var exists = false;
      final cache = LibraryFileAvailabilityCache(
        pathExists: (_) async => exists,
        normalizePath: (path) => path ?? '',
        retryDelays: const [],
      );
      addTearDown(cache.dispose);

      final availability = cache.listenable('/music/reused.flac');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(availability.value, isFalse);

      exists = true;
      cache.refreshForPath('/music/reused.flac');
      expect(availability.value, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(availability.value, isTrue);
    },
  );

  test(
    'completion probe retries publication before reporting missing',
    () async {
      var checks = 0;
      final probe = CompletionBridgePlayableProbeCache(
        pathExists: (_) async => ++checks >= 3,
        retryDelays: const [Duration.zero, Duration.zero],
      );
      addTearDown(probe.dispose);

      final result = probe.listenable(
        completedItemFilePath: 'content://downloads/final.flac',
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(checks, 3);
      expect(result.value.status, CompletionBridgePlayableStatus.playable);
      expect(result.value.path, 'content://downloads/final.flac');
    },
  );

  test('completion probe can refresh a cached missing destination', () async {
    var exists = false;
    final checks = <String>[];
    final probe = CompletionBridgePlayableProbeCache(
      pathExists: (path) async {
        checks.add(path);
        return exists && path == '/music/reused.flac';
      },
      retryDelays: const [],
    );
    addTearDown(probe.dispose);

    final result = probe.listenable(
      historyFilePath: '/music/old.flac',
      completedItemFilePath: '/music/reused.flac',
    );
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(result.value.status, CompletionBridgePlayableStatus.missing);

    exists = true;
    checks.clear();
    probe.refreshForPaths({'/music/old.flac', '/music/reused.flac'});
    expect(result.value.status, CompletionBridgePlayableStatus.checking);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(result.value.status, CompletionBridgePlayableStatus.playable);
    expect(result.value.path, '/music/reused.flac');
    expect(checks, ['/music/old.flac', '/music/reused.flac']);
  });

  test(
    'completion probe does not evict an actively listened notifier',
    () async {
      final probe = CompletionBridgePlayableProbeCache(
        pathExists: (_) async => true,
        retryDelays: const [],
        maxEntries: 2,
      );
      addTearDown(probe.dispose);

      final first = probe.listenable(
        completedItemFilePath: '/music/first.flac',
      );
      void listener() {}

      first.addListener(listener);
      final second = probe.listenable(
        completedItemFilePath: '/music/second.flac',
      );
      probe.listenable(completedItemFilePath: '/music/third.flac');
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(
        identical(
          first,
          probe.listenable(completedItemFilePath: '/music/first.flac'),
        ),
        isTrue,
      );
      expect(
        identical(
          second,
          probe.listenable(completedItemFilePath: '/music/second.flac'),
        ),
        isFalse,
      );
      expect(() => first.removeListener(listener), returnsNormally);
    },
  );

  test('completion bridge cards probe before showing Play or missing', () {
    final source = File(
      'lib/screens/queue_tab_collection_items.dart',
    ).readAsStringSync();
    // One builder draws both the grid cell and the list row.
    final bridgeStart = source.indexOf('Widget _buildBridgeItem(');
    final badgeStart = source.indexOf('Widget _buildLibraryQualityBadge(');

    expect(bridgeStart, greaterThanOrEqualTo(0));
    expect(badgeStart, greaterThan(bridgeStart));

    final bridgeSource = source.substring(bridgeStart, badgeStart);

    expect(bridgeSource, contains('resolveCompletionBridgePlayablePath('));
    expect(
      bridgeSource,
      contains('_completionBridgePlayableProbe.listenable('),
    );
    expect(bridgeSource, contains('CompletionBridgePlayableStatus.checking'));
    expect(bridgeSource, contains('semanticLabel:'));
    expect(bridgeSource, contains('queueCheckingDownloadedFile'));
    expect(bridgeSource, contains('_LibraryPlaybackButton('));
    expect(bridgeSource, contains('grid: grid'));
    expect(bridgeSource, contains('TrackGridCard('));
    expect(bridgeSource, contains('TrackCard('));
  });

  group('a long list during a batch of downloads', () {
    late int pages;
    late int reads;
    late QueueLibraryRefreshPace pace;

    setUp(() {
      pages = 20;
      reads = 0;
      pace = QueueLibraryRefreshPace(
        loadedPages: () => pages,
        refresh: () => reads++,
      );
    });
    tearDown(() => pace.dispose());

    testWidgets('is read again less often, and right after the batch', (
      tester,
    ) async {
      for (var i = 0; i < 20; i++) {
        pace.changed(downloading: true);
        await tester.pump(const Duration(seconds: 1));
      }
      expect(reads, 3);
      pace.batchEnded();
      expect(reads, 4);
      // Nothing new since.
      await tester.pump(const Duration(seconds: 20));
      pace.batchEnded();
      expect(reads, 4);
      // The last download can be told of after the end.
      pace.changed(downloading: false);
      expect(reads, 5);
    });

    testWidgets('reads the last change even when the batch goes on', (
      tester,
    ) async {
      pace
        ..changed(downloading: true)
        ..changed(downloading: true);
      expect(reads, 1);
      await tester.pump(const Duration(seconds: 8));
      expect(reads, 2);
      await tester.pump(const Duration(seconds: 20));
      expect(reads, 2);
    });

    test('a short one is always read at once', () {
      pages = 2;
      for (var i = 0; i < 5; i++) {
        pace.changed(downloading: true);
      }
      expect(reads, 5);
    });
  });
}
