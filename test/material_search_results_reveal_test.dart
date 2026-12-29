import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/recent_access_provider.dart';
import 'package:mornye/providers/track_provider.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/motion/step_swap.dart';

import 'support/search_results_fixture.dart';
import 'support/tooltip_finder.dart';

/// Stays loading until [_ready] completes, then answers with two albums and
/// three songs.
class _LateResults extends SearchFixtureResults {
  // Held, so the fixture does not wait for the shimmer to settle.
  _LateResults() : super(holdLoading: true);

  Completer<void> _ready = Completer<void>();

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
    await _ready.future;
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

/// Frame by frame: a late first frame does not move the dissolve on, and
/// the skeleton never settles.
Future<void> _dissolve(WidgetTester tester) async {
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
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

    results._ready.complete();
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

      results._ready.complete();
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

  for (final (device, size) in [
    ('phone', const Size(390, 844)),
    ('tablet', const Size(1180, 820)),
  ]) {
    testWidgets('a refined search on a Material $device dissolves back into '
        'the skeleton', (tester) async {
      final results = await _searchHeld(tester, mornye: false, size: size);
      results._ready.complete();
      await tester.pumpAndSettle();
      final chips = tester.element(find.text('All'));
      final filters = tester.getRect(find.text('All'));

      results._ready = Completer();
      await tester.enterText(find.byType(TextField), 'Example two');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      // The rows leave over the skeleton instead of in one frame.
      final skeleton = find.byType(HomeSearchSkeleton);
      expect(skeleton, findsOneWidget);
      expect(_opacityAbove(tester, skeleton), lessThan(1));
      expect(find.text('Found album 0'), findsOneWidget);
      expect(_opacityAbove(tester, find.text('Found album 0')), lessThan(1));
      await _dissolve(tester);
      expect(find.text('Found album 0'), findsNothing);
      expect(_opacityAbove(tester, skeleton), 1);
      expect(tester.element(find.text('All')), same(chips));
      expect(tester.getRect(find.text('All')), filters);

      results._ready.complete();
      await tester.pumpAndSettle();
      expect(find.text('Found album 0'), findsOneWidget);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  }

  testWidgets('the recents dissolve into a search on a Material phone', (
    tester,
  ) async {
    await pumpSearchFixture(
      tester,
      size: const Size(390, 844),
      mornye: false,
      results: SearchFixtureResults(holdLoading: true),
      recent: [
        RecentAccessItem(
          id: 'visit',
          name: 'Earlier visit',
          type: RecentAccessType.album,
          accessedAt: DateTime(2026),
          providerId: 'example',
        ),
      ],
      search: false,
    );
    await tester.tap(find.byType(TextField));
    await tester.pump();
    // The buttons of the field trade places on a fade as well.
    final buttons = find.ancestor(
      of: findByTooltip('Paste'),
      matching: find.byType(StepSwap),
    );
    expect(StepSwap.debugMotionOf(tester.renderObject(buttons)), isNotNull);
    await tester.pumpAndSettle();
    final recent = find.text('Earlier visit');
    expect(_opacityAbove(tester, recent), 1);

    await tester.enterText(find.byType(TextField), 'Example');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(recent, findsOneWidget);
    expect(find.byType(HomeSearchSkeleton), findsOneWidget);
    expect(_opacityAbove(tester, recent), lessThan(1));
    await _dissolve(tester);
    expect(recent, findsNothing);
  });

  testWidgets('a dismissed recent closes up on a Material phone', (
    tester,
  ) async {
    await pumpSearchFixture(
      tester,
      size: const Size(390, 844),
      mornye: false,
      results: SearchFixtureResults(),
      recent: [
        for (var i = 0; i < 3; i++)
          RecentAccessItem(
            id: 'visit $i',
            name: 'Visit $i',
            type: RecentAccessType.album,
            accessedAt: DateTime(2026, 1, 9 - i),
            providerId: 'example',
          ),
      ],
      search: false,
    );
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    double top(int visit) => tester.getTopLeft(find.text('Visit $visit')).dy;
    final (first, second) = (top(1), top(2));

    await tester.tap(findByTooltip('Dismiss').at(1));
    await tester.pump();
    expect(top(2), second);
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 150));
    expect(top(2), inExclusiveRange(first, second));
    expect(
      findByTooltip('Dismiss').hitTestable().evaluate().length,
      findByTooltip('Dismiss').evaluate().length - 1,
    );

    await tester.pumpAndSettle();
    expect(find.text('Visit 1'), findsNothing);
    expect(top(2), first);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a Mornye phone swaps the skeleton for the results at once', (
    tester,
  ) async {
    final results = await _searchHeld(tester, mornye: true);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(HomeSearchSkeleton), findsOneWidget);

    results._ready.complete();
    await tester.pump();
    await tester.pump();
    expect(find.byType(HomeSearchSkeleton), findsNothing);
    expect(find.text('Found album 0'), findsOneWidget);
    expect(find.byType(SliverFadeTransition), findsNothing);
  });
}
