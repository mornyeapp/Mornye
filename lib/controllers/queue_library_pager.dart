import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/controllers/queue_library_refresh_policy.dart';
import 'package:mornye/services/library_database.dart' show QueueLibraryCounts;

typedef QueueLibraryPageScope = ({String filterMode, Object filters});

abstract interface class QueueLibraryPageKey {
  int get offset;

  /// The filters, sort and page size that define one list. The cursor
  /// may change during a refresh without moving the page to another list.
  QueueLibraryPageScope get pageScope;
}

abstract interface class QueueLibraryPageContent {
  bool get isEmpty;
}

/// Page offsets and the count and page snapshots behind the Library tab.
///
/// Snapshots outlive provider reloads so a refresh, a metadata backfill or a
/// download completion never flashes the Library as empty. The owning State
/// passes its `setState` and `mounted` checks to the methods that rebuild.
class QueueLibraryPager<
  C,
  R extends QueueLibraryPageKey,
  P extends QueueLibraryPageContent
> {
  QueueLibraryPager({
    required this.pageSize,
    required P Function(List<P> pages) combinePages,
  }) : _combinePages = combinePages;

  final int pageSize;
  final P Function(List<P> pages) _combinePages;

  final Map<String, int> _pageOffsetByFilter = {};
  bool _pageLoadScheduled = false;

  final Map<C, QueueLibraryCounts> _countsCache = {};
  final Map<QueueLibraryPageScope, Map<int, P>> _pageDataCache = {};

  /// Keep only the latest combined list for each recently viewed scope.
  final Map<QueueLibraryPageScope, ({int offset, P data})> _combined = {};
  DateTime? _lastBlankRepairAt;

  int pageOffsetFor(String filterMode) => _pageOffsetByFilter[filterMode] ?? 0;

  void resetOffsets() {
    _pageOffsetByFilter.clear();
  }

  void resetPaging() {
    resetOffsets();
    _pageDataCache.clear();
    _combined.clear();
  }

  /// The last page offset of every filter mode loaded past its first page.
  Map<String, int> get pagedOffsets => {
    for (final entry in _pageOffsetByFilter.entries)
      if (entry.value > 0) entry.key: entry.value,
  };

  /// Reads the entire filtered list for a batch action. Only publish pages
  /// once the read finishes and the user is still selecting in this list.
  Future<P?> loadAllForSelection({
    required String filterMode,
    required R Function(int offset, P? previous) requestAt,
    required Future<P> Function(R request) readPage,
    required bool Function(P page) isLastPage,
    required bool Function() isCurrent,
  }) async {
    final pages = <(R, P)>[];
    P? previous;
    for (var offset = 0; ; offset += pageSize) {
      final request = requestAt(offset, previous);
      final page = await readPage(request);
      if (!isCurrent()) return null;
      if (page.isEmpty && offset > 0) break;
      pages.add((request, page));
      if (page.isEmpty || isLastPage(page)) break;
      previous = page;
    }
    replaceLoadedPages(filterMode, pages);
    final last = pages.last.$1;
    _pageOffsetByFilter[filterMode] = last.offset;
    _trimPageDataCache(last.pageScope);
    return _combinedPage(last.pageScope, last.offset);
  }

  /// Swaps a fresh read of [filterMode]'s loaded pages in, first page first.
  /// A page past the first that came back empty ends the list before it.
  void replaceLoadedPages(String filterMode, List<(R, P)> pages) {
    for (final (request, page) in pages) {
      final scope = request.pageScope;
      if (page.isEmpty) {
        _pageDataCache[scope]?.removeWhere(
          (offset, _) => offset >= request.offset,
        );
        _combined.remove(scope);
        _pageOffsetByFilter[filterMode] = request.offset > 0
            ? request.offset - pageSize
            : 0;
        break;
      }
      _storePage(scope, request.offset, page);
    }
  }

  /// Moves [filterMode] on by a page that has been read.
  void turnPage(String filterMode) {
    _pageOffsetByFilter[filterMode] = pageOffsetFor(filterMode) + pageSize;
  }

  void _loadMore({
    required String filterMode,
    required bool hasMoreLibrary,
    required void Function(VoidCallback fn) setState,
  }) {
    if (_pageLoadScheduled) return;
    _pageLoadScheduled = true;
    setState(() {
      if (hasMoreLibrary) {
        _pageOffsetByFilter[filterMode] = pageOffsetFor(filterMode) + pageSize;
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _pageLoadScheduled = false;
    });
  }

  QueueLibraryCounts resolveCounts(
    AsyncValue<QueueLibraryCounts> value,
    C request, {
    QueueLibraryCounts? nonEmptyFallback,
  }) {
    return value.maybeWhen(
      data: (counts) {
        final cached = _countsCache[request];
        final resolved = resolveQueueLibraryCountsSnapshot(
          current: counts,
          cached: cached,
          activeDownloadFallback: nonEmptyFallback,
        );
        _countsCache[request] = resolved;
        _trimCountsCache();
        return resolved;
      },
      orElse: () =>
          _countsCache[request] ??
          nonEmptyFallback ??
          const QueueLibraryCounts(
            allTrackCount: 0,
            albumCount: 0,
            singleTrackCount: 0,
          ),
    );
  }

  /// [nonEmptyFallback] is non-null when an in-memory snapshot is available;
  /// it is only invoked when no cached or live page has content.
  P resolvePageData(
    AsyncValue<P>? value,
    R request, {
    P Function()? nonEmptyFallback,
  }) {
    final scope = request.pageScope;
    final data =
        value?.asData?.value ?? value?.whenOrNull(data: (page) => page);
    if (data != null) {
      final cached = _pageDataCache[scope]?[request.offset];
      if (!identical(cached, data) &&
          !shouldRetainQueueLibraryPageSnapshot(
            currentIsEmpty: data.isEmpty,
            cachedHasContent: cached != null && !cached.isEmpty,
            activeDownloadFallbackAvailable: nonEmptyFallback != null,
          )) {
        _storePage(scope, request.offset, data);
      }
      // Refreshing several lists must not let an inactive list evict the
      // one on screen. Only the active list gets a live provider value.
      _trimPageDataCache(scope);
    }

    final combined = _combinedPage(scope, request.offset);
    if (combined.isEmpty && nonEmptyFallback != null) {
      return nonEmptyFallback();
    }
    return combined;
  }

  void _storePage(QueueLibraryPageScope scope, int offset, P data) {
    final pages = _pageDataCache[scope] ??= {};
    if (identical(pages[offset], data)) return;
    pages[offset] = data;
    _combined.remove(scope);
  }

  /// An unchanged list needs no walk over the loaded pages on rebuild.
  P _combinedPage(QueueLibraryPageScope scope, int offset) {
    final cached = _combined[scope];
    final pages = _pageDataCache[scope];
    if (cached != null) {
      if (cached.offset == offset) return cached.data;
      // Scrolling requests the next page before its first result arrives.
      if (cached.offset + pageSize == offset && pages?[offset] == null) {
        return cached.data;
      }
    }
    final combined = _combinePages([
      for (var i = 0; i <= offset; i += pageSize) ?pages?[i],
    ]);
    _combined[scope] = (offset: offset, data: combined);
    if (_combined.length > 4) _combined.remove(_combined.keys.first);
    return combined;
  }

  void _invalidateDataCaches() {
    _countsCache.clear();
    _pageDataCache.clear();
    _combined.clear();
  }

  /// Clears the snapshots and runs [repair] after the frame when the queue
  /// has items but the Library shows nothing, at most once per 8 seconds.
  void scheduleBlankLibraryRepair({
    required bool hasQueueItems,
    required bool hasLibraryContent,
    required bool hasAnyLibraryItems,
    required bool isLibraryPageLoading,
    required bool Function() isMounted,
    required VoidCallback repair,
  }) {
    if (!hasQueueItems ||
        hasLibraryContent ||
        hasAnyLibraryItems ||
        isLibraryPageLoading) {
      return;
    }
    final now = DateTime.now();
    final last = _lastBlankRepairAt;
    if (last != null && now.difference(last) < const Duration(seconds: 8)) {
      return;
    }
    _lastBlankRepairAt = now;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!isMounted()) return;
      _invalidateDataCaches();
      repair();
    });
  }

  void _trimCountsCache() {
    const maxCountEntries = 24;
    while (_countsCache.length > maxCountEntries) {
      _countsCache.remove(_countsCache.keys.first);
    }
  }

  P? cachedPageAt(R request, int offset) =>
      _pageDataCache[request.pageScope]?[offset];

  void _trimPageDataCache(QueueLibraryPageScope active) {
    const maxPageEntries = 96;
    if (_pageDataCache.length < 2) return;
    var count = 0;
    for (final pages in _pageDataCache.values) {
      count += pages.length;
    }
    if (count <= maxPageEntries) return;
    // Evict complete lists. Keeping an offset after losing its first page
    // would show a list starting halfway through when switching back.
    _pageDataCache.removeWhere((scope, pages) {
      if (count <= maxPageEntries || scope == active) return false;
      count -= pages.length;
      _combined.remove(scope);
      if (scope.filterMode != active.filterMode) {
        _pageOffsetByFilter.remove(scope.filterMode);
      }
      return true;
    });
  }

  bool handleScrollNotification({
    required ScrollNotification notification,
    required String filterMode,
    required bool hasMoreLibrary,
    required bool isPageLoading,
    required void Function(VoidCallback fn) setState,
  }) {
    if (isPageLoading || !hasMoreLibrary || notification.depth != 0) {
      return false;
    }

    final metrics = notification.metrics;
    if (metrics.maxScrollExtent <= 0) return false;
    final threshold = metrics.maxScrollExtent * 0.7;
    final nearEnd =
        metrics.pixels >= threshold ||
        metrics.extentAfter <= metrics.viewportDimension * 1.5;
    if (!nearEnd) return false;

    _loadMore(
      filterMode: filterMode,
      hasMoreLibrary: hasMoreLibrary,
      setState: setState,
    );
    return false;
  }
}
