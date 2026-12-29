import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/track_provider.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/widgets/app_shape.dart';
import 'package:mornye/widgets/desktop/desktop_selection.dart';
import 'package:mornye/widgets/desktop/track_list_table.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/mornye_squircle_border.dart';

import 'support/search_results_fixture.dart';
import 'support/tooltip_finder.dart';

const _wide = Size(1280, 1800);

const _grid = AppSettings(
  searchProvider: 'example',
  hasSearchedBefore: true,
  searchViewMode: 'grid',
);

/// Answers every search with nothing, or with [error].
class _Outcome extends SearchFixtureResults {
  _Outcome({this.error});

  final String? error;

  @override
  Future<void> customSearch(
    String extensionId,
    String query, {
    Map<String, dynamic>? options,
    String? selectedFilter,
    bool allowVerificationRetry = true,
  }) async {
    state = TrackState(
      hasSearchText: true,
      searchExtensionId: 'example',
      error: error,
    );
  }
}

double _fontSize(WidgetTester tester, String text) =>
    tester.widget<Text>(find.text(text).first).style!.fontSize!;

/// Whether a filled Material sits between [finder] and the page.
bool _onFill(WidgetTester tester, Finder finder) => tester
    .widgetList<Material>(
      find.ancestor(of: finder, matching: find.byType(Material)),
    )
    .any((material) {
      final color = material.color;
      return material.type != MaterialType.transparency &&
          color != null &&
          color.a > 0 &&
          color != Theme.of(tester.element(finder)).colorScheme.surface &&
          color != Theme.of(tester.element(finder)).scaffoldBackgroundColor;
    });

/// Whether a filled rounded box sits between [finder] and the page.
bool _onTile(WidgetTester tester, Finder finder) => tester
    .widgetList<DecoratedBox>(
      find.ancestor(of: finder, matching: find.byType(DecoratedBox)),
    )
    .any((box) {
      final decoration = box.decoration;
      return decoration is ShapeDecoration &&
          (decoration.color?.a ?? 0) > 0 &&
          decoration.shape is MornyeSquircleBorder;
    });

/// Answers like [SearchFixtureResults], and lets a test set what it holds.
class _Settable extends SearchFixtureResults {
  _Settable() : super(count: 3, songCount: 4);

  void hold(TrackState next) => state = next;
}

void main() {
  testWidgets('Mornye desktop list sets flat rows and the song table', (
    tester,
  ) async {
    await pumpSearchFixture(
      tester,
      size: _wide,
      mornye: true,
      desktop: true,
      results: SearchFixtureResults(count: 3, songCount: 4),
      filters: searchFixtureAllFilters,
    );
    final album = find.byKey(const ValueKey('album-album-0'));
    expect(tester.getSize(album).height, searchDesktopRowHeight);
    expect(_onFill(tester, find.text('Found album 0')), isFalse);
    // Three albums share one line of columns.
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('album-album-2'))).dy,
      tester.getTopLeft(album).dy,
    );
    expect(find.byType(TrackListTable), findsOneWidget);
    expect(find.text('Found track 3'), findsOneWidget);
    TrackListTable songs() =>
        tester.widget<TrackListTable>(find.byType(TrackListTable));
    final before = songs();
    before.onSelect(before.ids.last, DesktopClick.replace, before.ids);
    await tester.pumpAndSettle();
    expect(songs().selectedIds, {before.ids.last});
    expect(songs().ids, same(before.ids));
    expect(songs().tracks, same(before.tracks));
    expect(_fontSize(tester, 'Albums'), 15);
    expect(_fontSize(tester, 'Found album 0'), 13);
    // Sort and the view switch carry no tooltip.
    expect(findByTooltip('Grid'), findsNothing);
    expect(find.bySemanticsLabel('Grid'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (style, mornye, desktop) in [
    ('Material desktop', false, true),
    ('Mornye tablet', true, false),
  ]) {
    testWidgets('$style list keeps its rows', (tester) async {
      await pumpSearchFixture(
        tester,
        size: _wide,
        mornye: mornye,
        desktop: desktop,
        results: SearchFixtureResults(count: 3, songCount: 4),
        filters: searchFixtureAllFilters,
      );
      expect(find.byType(TrackListTable), findsNothing);
      expect(
        tester.getSize(find.byKey(const ValueKey('album-album-0'))).height,
        greaterThan(searchDesktopRowHeight),
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Mornye desktop grid shelves take Home measures', (tester) async {
    await pumpSearchFixture(
      tester,
      size: _wide,
      mornye: true,
      desktop: true,
      settings: _grid,
      results: SearchFixtureResults(count: 3, songCount: 8),
      filters: searchFixtureAllFilters,
    );
    // Top Results are the reference app's filled tiles, three across.
    final top = find.byKey(const ValueKey('top-album-album-0'));
    expect(tester.getSize(top).height, searchTopResultHeight);
    expect(_onTile(tester, find.text('Found album 0').first), isTrue);
    final song = tester.getRect(
      find.byKey(const ValueKey('top-track-track-0')),
    );
    expect(tester.getRect(top).left - song.right, searchCoverGap);
    expect(_fontSize(tester, 'Found album 0'), 15);
    final first = tester.getRect(find.byKey(const ValueKey('album-album-0')));
    final second = tester.getRect(find.byKey(const ValueKey('album-album-1')));
    expect(first.width, 204);
    expect(second.left - first.right, 20);
    expect(_fontSize(tester, 'Artists'), 15);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an empty field shows no results left from a typed query', (
    tester,
  ) async {
    final results = _Settable();
    await pumpSearchFixture(
      tester,
      size: _wide,
      mornye: true,
      desktop: true,
      settings: _grid,
      results: results,
      filters: searchFixtureAllFilters,
    );
    expect(find.text('Search Results'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();

    // Results of a query the field no longer holds, as when the page
    // missed the edit that cleared it.
    final leftOver = [
      searchFixtureItem('album', 0),
      searchFixtureItem('artist', 0),
      searchFixtureItem('track', 0, source: 'example'),
    ];
    results.hold(TrackState(hasSearchText: true, tracks: leftOver));
    await tester.pump();
    expect(find.text('Search Results'), findsNothing);
    expect(find.text('Found album 0'), findsNothing);
    expect(find.text('Recently Searched'), findsOneWidget);
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(TextField)),
    );
    expect(container.read(trackProvider).tracks, isEmpty);

    // A link opened from elsewhere fills Search without typing.
    results.hold(TrackState(tracks: leftOver));
    await tester.pumpAndSettle();
    expect(find.text('Found album 0'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  for (final mornye in [false, true]) {
    final style = mornye ? 'Mornye' : 'Material';

    testWidgets('$style desktop empty result', (tester) async {
      await pumpSearchFixture(
        tester,
        size: _wide,
        mornye: mornye,
        desktop: true,
        results: _Outcome(),
      );
      expect(find.text('No results'), findsOneWidget);
      // Mornye on a computer says it in a gray line, no illustration.
      expect(
        find.byType(AppShapeBadge),
        mornye ? findsNothing : findsOneWidget,
      );
      if (mornye) expect(_fontSize(tester, 'No results'), 15);
      expect(tester.takeException(), isNull);
    });

    testWidgets('$style desktop failed search', (tester) async {
      await pumpSearchFixture(
        tester,
        size: _wide,
        mornye: mornye,
        desktop: true,
        results: _Outcome(error: 'boom'),
      );
      expect(find.byType(ErrorCard), mornye ? findsNothing : findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
