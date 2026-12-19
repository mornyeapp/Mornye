import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/controllers/queue_library_pager.dart';

class _Request implements QueueLibraryPageKey {
  const _Request(
    this.offset, {
    this.scope = 'all',
    this.sort = 'latest',
    this.cursor,
  });

  @override
  final int offset;
  final String scope;
  final String sort;
  final int? cursor;

  @override
  QueueLibraryPageScope get pageScope => (filterMode: scope, filters: sort);

  @override
  bool operator ==(Object other) =>
      other is _Request &&
      other.offset == offset &&
      other.pageScope == pageScope &&
      other.cursor == cursor;

  @override
  int get hashCode => Object.hash(offset, pageScope, cursor);
}

class _Page implements QueueLibraryPageContent {
  const _Page(this.rows);

  final List<String> rows;

  @override
  bool get isEmpty => rows.isEmpty;
}

void main() {
  late int combines;
  late QueueLibraryPager<String, _Request, _Page> pager;

  // The combine every Library page uses: rows of all pages, in order.
  _Page combine(List<_Page> pages) {
    combines++;
    if (pages.length == 1) return pages.first;
    return _Page([for (final page in pages) ...page.rows]);
  }

  setUp(() {
    combines = 0;
    pager = QueueLibraryPager(pageSize: 2, combinePages: combine);
  });

  for (final count in [600, 601]) {
    test('Select All exposes $count filtered rows to batch actions', () async {
      const pageSize = 300;
      final pager = QueueLibraryPager<String, _Request, _Page>(
        pageSize: pageSize,
        combinePages: combine,
      );
      final rows = List.generate(count, (i) => 'song-$i');
      final reads = <int>[];
      final result = await pager.loadAllForSelection(
        filterMode: 'singles',
        requestAt: (offset, previous) {
          if (offset > 0) expect(previous!.rows.last, rows[offset - 1]);
          return _Request(offset, scope: 'singles');
        },
        readPage: (request) async {
          expect(request.scope, 'singles');
          reads.add(request.offset);
          return _Page(rows.skip(request.offset).take(pageSize).toList());
        },
        isLastPage: (page) => page.rows.length < pageSize,
        isCurrent: () => true,
      );
      expect(reads, [0, 300, 600]);
      expect(result!.rows, rows);
      final offset = pager.pageOffsetFor('singles');
      expect(offset, count == 600 ? 300 : 600);
      expect(
        pager.resolvePageData(null, _Request(offset, scope: 'singles')).rows,
        rows,
      );
      expect(pager.pageOffsetFor('all'), 0);
    });
  }

  test('abandoning Select All keeps the original visible page', () async {
    const first = _Page(['a', 'b']);
    pager.resolvePageData(const AsyncData(first), const _Request(0));
    var current = true;
    final result = await pager.loadAllForSelection(
      filterMode: 'all',
      requestAt: (offset, _) => _Request(offset),
      readPage: (request) async {
        if (request.offset == 0) return const _Page(['c', 'd']);
        current = false;
        return const _Page(['e']);
      },
      isLastPage: (page) => page.rows.length < 2,
      isCurrent: () => current,
    );
    expect(result, isNull);
    expect(pager.resolvePageData(null, const _Request(0)), same(first));
    expect(pager.pageOffsetFor('all'), 0);
  });

  test('combines the loaded pages once per page change', () {
    const first = _Page(['a', 'b']);
    const second = _Page(['c', 'd']);
    pager.resolvePageData(const AsyncData(first), const _Request(0));
    expect(combines, 1);

    final combined = pager.resolvePageData(
      const AsyncData(second),
      const _Request(2),
    );
    expect(combines, 2);
    expect(combined.rows, ['a', 'b', 'c', 'd']);

    // Rebuilds resolve the same pages again (with or without the live value)
    // and get the very same combined object back.
    for (final value in [const AsyncData(second), null]) {
      expect(pager.resolvePageData(value, const _Request(2)), same(combined));
    }
    expect(combines, 2);

    // A refreshed page is a new object, so the rows are combined again.
    const refreshed = _Page(['c', 'e']);
    final updated = pager.resolvePageData(
      const AsyncData(refreshed),
      const _Request(2),
    );
    expect(combines, 3);
    expect(updated.rows, ['a', 'b', 'c', 'e']);
  });

  test('keeps a combined result per scope and drops them on reset', () {
    const songs = [
      _Page(['a', 'b']),
      _Page(['c', 'd']),
    ];
    const singles = [
      _Page(['x', 'y']),
      _Page(['z']),
    ];
    for (final (scope, pages) in [('all', songs), ('singles', singles)]) {
      pager.resolvePageData(AsyncData(pages[0]), _Request(0, scope: scope));
      pager.resolvePageData(AsyncData(pages[1]), _Request(2, scope: scope));
    }
    final count = combines;

    final all = pager.resolvePageData(null, const _Request(2));
    final single = pager.resolvePageData(
      null,
      const _Request(2, scope: 'singles'),
    );
    expect(all.rows, ['a', 'b', 'c', 'd']);
    expect(single.rows, ['x', 'y', 'z']);
    expect(combines, count);

    pager.resetPaging();
    final reloaded = pager.resolvePageData(
      const AsyncData(_Page(['a', 'b'])),
      const _Request(0),
    );
    expect(reloaded.rows, ['a', 'b']);
    expect(combines, count + 1);
  });

  test('a new cursor replaces one page and invalidates its combined list', () {
    const first = _Request(0);
    const second = _Request(2, cursor: 1);
    const third = _Request(4, cursor: 2);
    pager.replaceLoadedPages('all', const [
      (first, _Page(['a', 'b'])),
      (second, _Page(['c', 'd'])),
      (third, _Page(['e'])),
    ]);
    final original = pager.resolvePageData(null, third);
    final loading = pager.resolvePageData(
      const AsyncLoading<_Page>(),
      const _Request(6),
    );
    expect(loading, same(original));
    expect(combines, 1);

    const revised = _Page(['C', 'D']);
    pager.replaceLoadedPages('all', const [(_Request(2, cursor: 9), revised)]);
    expect(pager.cachedPageAt(second, 2), same(revised));
    expect(pager.resolvePageData(null, third).rows, ['a', 'b', 'C', 'D', 'e']);
    expect(combines, 2);
  });

  test('a different sort keeps a separate snapshot of the same filter', () {
    const latest = _Request(0);
    const title = _Request(0, sort: 'a-z');
    const recent = _Page(['b', 'a']);
    const alphabetic = _Page(['a', 'b']);
    pager.resolvePageData(const AsyncData(recent), latest);
    expect(pager.resolvePageData(null, title).isEmpty, isTrue);
    pager.resolvePageData(const AsyncData(alphabetic), title);
    expect(pager.resolvePageData(null, latest), same(recent));
    expect(pager.resolvePageData(null, title), same(alphabetic));
  });

  test('trimming other scopes keeps every page of a long active list', () {
    const old = _Request(0, scope: 'old');
    pager.resolvePageData(const AsyncData(_Page(['old'])), old);
    final pages = [
      for (var i = 0; i < 110; i++) (_Request(i * 2), _Page(['song-$i'])),
    ];
    pager.replaceLoadedPages('all', pages);
    final combined = pager.resolvePageData(
      AsyncData(pages.last.$2),
      pages.last.$1,
    );
    expect(combined.rows, [for (var i = 0; i < 110; i++) 'song-$i']);
    expect(pager.cachedPageAt(old, 0), isNull);
    expect(pager.resolvePageData(null, old).rows, isEmpty);
    expect(pager.resolvePageData(null, pages.last.$1), same(combined));
  });

  // Scrolls [mode] to its end, which asks for one more page.
  Future<void> reachEnd(WidgetTester tester, String mode) async {
    await tester.pumpWidget(const SizedBox());
    pager.handleScrollNotification(
      notification: ScrollEndNotification(
        metrics: FixedScrollMetrics(
          minScrollExtent: 0,
          maxScrollExtent: 100,
          pixels: 100,
          viewportDimension: 50,
          axisDirection: AxisDirection.down,
          devicePixelRatio: 1,
        ),
        context: tester.element(find.byType(SizedBox)),
      ),
      filterMode: mode,
      hasMoreLibrary: true,
      isPageLoading: false,
      setState: (change) => change(),
    );
  }

  testWidgets('a refresh swaps every loaded page in and keeps the offset', (
    tester,
  ) async {
    pager.resolvePageData(
      const AsyncData(_Page(['a', 'b'])),
      const _Request(0),
    );
    await reachEnd(tester, 'all');
    pager.resolvePageData(
      const AsyncData(_Page(['c', 'd'])),
      const _Request(2),
    );
    expect(pager.pagedOffsets, {'all': 2});

    pager.replaceLoadedPages('all', const [
      (_Request(0), _Page(['a', 'B'])),
      (_Request(2), _Page(['c', 'D'])),
    ]);

    expect(pager.pageOffsetFor('all'), 2);
    expect(pager.resolvePageData(null, const _Request(2)).rows, [
      'a',
      'B',
      'c',
      'D',
    ]);
  });

  testWidgets(
    'refreshing another list preserves the active pages until a switch',
    (tester) async {
      const first = _Request(0);
      const second = _Request(2);
      const page = _Page(['c', 'd']);
      pager.resolvePageData(const AsyncData(_Page(['a', 'b'])), first);
      await reachEnd(tester, 'all');
      final active = pager.resolvePageData(const AsyncData(page), second);
      final other = [
        for (var i = 0; i < 96; i++)
          (_Request(i * 2, scope: 'albums'), _Page(['album-$i'])),
      ];
      pager.replaceLoadedPages('albums', other);
      expect(pager.resolvePageData(null, second), same(active));
      expect(pager.pageOffsetFor('all'), 2);

      final albums = pager.resolvePageData(
        AsyncData(other.last.$2),
        other.last.$1,
      );
      expect(albums.rows, hasLength(96));
      expect(pager.pageOffsetFor('all'), 0);
      expect(pager.cachedPageAt(first, 0), isNull);
      expect(pager.cachedPageAt(second, 2), isNull);
    },
  );

  testWidgets('an empty first page clears later pages and their offset', (
    tester,
  ) async {
    pager.resolvePageData(
      const AsyncData(_Page(['a', 'b'])),
      const _Request(0),
    );
    await reachEnd(tester, 'all');
    pager.resolvePageData(const AsyncData(_Page(['c'])), const _Request(2));
    pager.replaceLoadedPages('all', const [(_Request(0), _Page([]))]);
    expect(pager.pageOffsetFor('all'), 0);
    expect(pager.resolvePageData(null, const _Request(2)).isEmpty, isTrue);
  });

  testWidgets('a refresh that finds the list shorter ends it there', (
    tester,
  ) async {
    pager.resolvePageData(
      const AsyncData(_Page(['a', 'b'])),
      const _Request(0),
    );
    await reachEnd(tester, 'all');
    pager.resolvePageData(
      const AsyncData(_Page(['c', 'd'])),
      const _Request(2),
    );

    pager.replaceLoadedPages('all', const [
      (_Request(0), _Page(['a'])),
      (_Request(2), _Page([])),
    ]);

    expect(pager.pagedOffsets, isEmpty);
    expect(pager.pageOffsetFor('all'), 0);
    expect(pager.resolvePageData(null, const _Request(0)).rows, ['a']);
  });

  test('the fallback still covers an empty combined page', () {
    const fallback = _Page(['snapshot']);
    expect(
      pager.resolvePageData(
        const AsyncData(_Page([])),
        const _Request(0),
        nonEmptyFallback: () => fallback,
      ),
      same(fallback),
    );
  });
}
