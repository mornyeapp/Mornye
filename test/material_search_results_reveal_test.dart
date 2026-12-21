import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/track_provider.dart';
import 'package:mornye/widgets/animation_utils.dart';

import 'support/search_results_fixture.dart';

/// Stays loading until [ready] completes, then answers with two albums and
/// three songs.
class _LateResults extends SearchFixtureResults {
  // Held, so the fixture does not wait for the shimmer to settle.
  _LateResults() : super(holdLoading: true);

  final ready = Completer<void>();

  @override
  Future<void> customSearch(
    String extensionId,
    String query, {
    Map<String, dynamic>? options,
    String? selectedFilter,
    bool allowVerificationRetry = true,
  }) async {
    final filter = selectedFilter ?? state.selectedSearchFilter;
    state = TrackState(
      isLoading: true,
      hasSearchText: true,
      selectedSearchFilter: filter,
    );
    await ready.future;
    state = TrackState(
      hasSearchText: true,
      searchExtensionId: 'example',
      selectedSearchFilter: filter,
      tracks: [
        for (var i = 0; i < 2; i++) searchFixtureItem('album', i),
        for (var i = 0; i < 3; i++)
          searchFixtureItem('track', i, source: 'example'),
      ],
    );
  }
}

/// Searches with the answer held back, so the skeleton shows.
Future<_LateResults> _searchHeld(
  WidgetTester tester, {
  required bool mornye,
  Size size = const Size(390, 844),
  bool desktop = false,
}) {
  final results = _LateResults();
  return pumpSearchFixture(
    tester,
    size: size,
    mornye: mornye,
    desktop: desktop,
    results: results,
  ).then((_) => results);
}

double _opacityAbove(WidgetTester tester, Finder finder) {
  var opacity = 1.0;
  for (final element in finder.evaluate()) {
    element.visitAncestorElements((ancestor) {
      final widget = ancestor.widget;
      if (widget is SliverFadeTransition) {
        opacity *= widget.opacity.value;
      }
      return true;
    });
    break;
  }
  return opacity;
}

void main() {
  testWidgets('a Material phone fades new results in over the skeleton', (
    tester,
  ) async {
    final results = await _searchHeld(tester, mornye: false);
    await tester.pump(const Duration(milliseconds: 300));
    final skeleton = find.byType(HomeSearchSkeleton);
    expect(skeleton, findsOneWidget);

    results.ready.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    // Both show: the rows come in over the skeleton, which is still there.
    expect(find.text('Found album 0'), findsOneWidget);
    expect(skeleton, findsOneWidget);
    final rows = _opacityAbove(tester, find.text('Found album 0'));
    expect(rows, greaterThan(0));
    expect(rows, lessThan(1));
    expect(_opacityAbove(tester, skeleton), greaterThan(rows));

    await tester.pumpAndSettle();
    expect(skeleton, findsNothing);
    expect(_opacityAbove(tester, find.text('Found album 0')), 1);
    // Nothing keeps a frame going once the results stand.
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  for (final (device, size, desktop) in [
    ('tablet', const Size(1180, 820), false),
    ('computer', const Size(1280, 800), true),
  ]) {
    testWidgets('a Material $device fades new results in as well', (
      tester,
    ) async {
      final results = await _searchHeld(
        tester,
        mornye: false,
        size: size,
        desktop: desktop,
      );
      await tester.pump(const Duration(milliseconds: 300));
      final skeleton = find.byType(HomeSearchSkeleton);
      expect(skeleton, findsOneWidget);

      results.ready.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(skeleton, findsOneWidget);
      final rows = _opacityAbove(tester, find.text('Found album 0'));
      expect(rows, greaterThan(0));
      expect(rows, lessThan(1));

      await tester.pumpAndSettle();
      expect(skeleton, findsNothing);
      expect(_opacityAbove(tester, find.text('Found album 0')), 1);
    });
  }

  testWidgets('a Mornye phone swaps the skeleton for the results at once', (
    tester,
  ) async {
    final results = await _searchHeld(tester, mornye: true);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(HomeSearchSkeleton), findsOneWidget);

    results.ready.complete();
    await tester.pump();
    await tester.pump();
    expect(find.byType(HomeSearchSkeleton), findsNothing);
    expect(find.text('Found album 0'), findsOneWidget);
    expect(find.byType(SliverFadeTransition), findsNothing);
  });
}
