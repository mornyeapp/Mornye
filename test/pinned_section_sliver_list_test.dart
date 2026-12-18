import 'dart:collection';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/widgets/pinned_section_sliver_list.dart';

class _CountingHeaders extends UnmodifiableListView<int> {
  _CountingHeaders(super.source);

  int reads = 0;

  @override
  int operator [](int index) {
    reads++;
    return super[index];
  }
}

void main() {
  Widget list(
    ScrollController controller, {
    double textScale = 1,
    bool pinned = true,
    List<int>? sectionIds,
    ValueChanged<int>? onHeaderTap,
    ValueChanged<int>? onTrackTap,
    List<Widget> leadingSlivers = const [],
    List<Widget> trailingSlivers = const [],
  }) => MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
      child: Scaffold(
        body: CustomScrollView(
          controller: controller,
          scrollCacheExtent: const ScrollCacheExtent.pixels(0),
          slivers: [
            ...leadingSlivers,
            PinnedSectionSliverList(
              headerIndexes: [
                if (pinned)
                  for (var i = 0; i < (sectionIds?.length ?? 120); i++) i * 9,
              ],
              delegate: SliverChildBuilderDelegate((context, index) {
                if (index % 9 == 0) {
                  final section = sectionIds?[index ~/ 9] ?? index ~/ 9;
                  return GestureDetector(
                    key: ValueKey('section-$section'),
                    behavior: HitTestBehavior.opaque,
                    onTap: onHeaderTap == null
                        ? null
                        : () => onHeaderTap(section),
                    child: Semantics(
                      header: true,
                      child: ColoredBox(
                        color: Colors.white,
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: Text(
                            'Section $section',
                            key: ValueKey('header-$section'),
                            style: const TextStyle(fontSize: 20, height: 1),
                          ),
                        ),
                      ),
                    ),
                  );
                }
                return GestureDetector(
                  key: ValueKey('track-$index'),
                  behavior: HitTestBehavior.opaque,
                  onTap: onTrackTap == null ? null : () => onTrackTap(index),
                  child: SizedBox(
                    height: index.isEven ? 50 : 70,
                    child: Text('Track $index'),
                  ),
                );
              }, childCount: (sectionIds?.length ?? 120) * 9),
            ),
            ...trailingSlivers,
          ],
        ),
      ),
    ),
  );

  testWidgets('offscreen sections do not build a sample row or header', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(list(controller));
    expect(find.textContaining('Track ').evaluate().length, lessThan(15));
    expect(find.text('Section 119'), findsNothing);
    expect(find.textContaining('Section ').evaluate().length, lessThan(4));
  });

  for (final pinned in [true, false]) {
    testWidgets('scrubbing a measured range skips variable-height rows '
        '(pinned: $pinned)', (tester) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final built = <int>[];
      await tester.pumpWidget(
        MaterialApp(
          home: CustomScrollView(
            controller: controller,
            slivers: [
              PinnedSectionSliverList(
                headerIndexes: pinned ? const [0, 60, 180] : const [],
                delegate: SliverChildBuilderDelegate((context, index) {
                  built.add(index);
                  return SizedBox(
                    height: index.isEven ? 50 : 70,
                    child: Text('Row $index'),
                  );
                }, childCount: 300),
              ),
            ],
          ),
        ),
      );
      // The first pass measures every row, including the ones skipped over.
      controller.jumpTo(15000);
      await tester.pump();
      for (final index in [120, 208, 45, 226]) {
        built.clear();
        final offset = (index ~/ 2) * 120 + (index.isOdd ? 50 : 0);
        controller.jumpTo(offset + 0.25);
        await tester.pump();
        final row = find.text('Row $index');
        expect(tester.getTopLeft(row).dy, -0.25);
        if (pinned) {
          final header = index >= 180
              ? 180
              : index >= 60
              ? 60
              : 0;
          final pinnedRow = find.text('Row $header', skipOffstage: false);
          expect(tester.getTopLeft(pinnedRow).dy, 0);
        }
        expect(built.length, lessThan(25));
      }
    });

    testWidgets('returning to search skips distant rows (pinned: $pinned)', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final built = <int>[];
      await tester.pumpWidget(
        MaterialApp(
          home: CustomScrollView(
            controller: controller,
            slivers: [
              const SliverToBoxAdapter(child: SizedBox(height: 90)),
              PinnedSectionSliverList(
                headerIndexes: pinned ? const [0, 180] : const [],
                delegate: SliverChildBuilderDelegate((context, index) {
                  built.add(index);
                  return SizedBox(
                    height: index.isEven ? 50 : 70,
                    child: Text('Item $index'),
                  );
                }, childCount: 300),
              ),
            ],
          ),
        ),
      );
      final initial = built.toList();
      controller.jumpTo(14490);
      await tester.pump();
      expect(tester.getTopLeft(find.text('Item 240')).dy, 0);
      if (pinned) {
        expect(find.text('Item 180', skipOffstage: false), findsOneWidget);
      }
      built.clear();
      controller.jumpTo(0);
      await tester.pump();
      expect(tester.getTopLeft(find.text('Item 0')).dy, 90);
      expect(built, initial);
      expect(find.text('Item 180', skipOffstage: false), findsNothing);
    });
  }

  testWidgets('a jump measures each repeated part once and forgets it', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final measured = <bool>[];
    final rows = List.generate(300, (_) => Object());
    await tester.pumpWidget(
      MaterialApp(
        home: CustomScrollView(
          controller: controller,
          scrollCacheExtent: const ScrollCacheExtent.pixels(0),
          slivers: [
            PinnedSectionSliverList(
              headerIndexes: const [],
              rowLayout: (items: rows, style: 1),
              delegate: SliverChildBuilderDelegate((context, index) {
                final measure = PinnedSectionSliverList.measurementsOf(context);
                Widget part() {
                  if (measure != null) measured.add(index.isEven);
                  return SizedBox(
                    height: index.isEven ? 50 : 70,
                    child: Text('Row $index'),
                  );
                }

                return measure?.reuse(index.isEven, part) ?? part();
              }, childCount: rows.length),
            ),
          ],
        ),
      ),
    );
    for (final index in [100, 200]) {
      measured.clear();
      controller.jumpTo(index * 60.0 + 0.25);
      await tester.pump();
      expect(measured, unorderedEquals([true, false]));
      expect(tester.getTopLeft(find.text('Row $index')).dy, -0.25);
      expect(tester.getTopLeft(find.text('Row ${index + 1}')).dy, 49.75);
    }
  });

  testWidgets('a long jump keeps tall rows and the last child complete', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final measured = <int>[];
    final rows = List.generate(100, (_) => Object());
    await tester.pumpWidget(
      MaterialApp(
        home: CustomScrollView(
          controller: controller,
          slivers: [
            PinnedSectionSliverList(
              headerIndexes: const [],
              rowLayout: (items: rows, style: 1),
              delegate: SliverChildBuilderDelegate((context, index) {
                final measuring =
                    PinnedSectionSliverList.measurementsOf(context) != null;
                if (measuring) measured.add(index);
                return SizedBox(
                  height: index == 30 ? 3000 : 50,
                  child: Text(measuring ? 'Measure' : 'Row $index'),
                );
              }, childCount: rows.length),
            ),
          ],
        ),
      ),
    );
    controller.jumpTo(3500);
    await tester.pump();
    expect(measured, contains(30));
    expect(find.text('Measure', skipOffstage: false), findsNothing);
    expect(tester.getTopLeft(find.text('Row 30')).dy, -2000);

    controller.jumpTo(12000);
    await tester.pump();
    expect(measured, contains(97));
    expect(measured, isNot(contains(99)));
    expect(find.text('Measure', skipOffstage: false), findsNothing);
    controller.jumpTo(7275);
    await tester.pump();
    expect(tester.getTopLeft(find.text('Row 95')).dy, 425);
  });

  testWidgets('appending a page reuses only unchanged song measurements', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final built = <int>[];
    final songs = List.generate(600, (_) => Object());
    Widget page(List<Object> rows, {double height = 50}) => MaterialApp(
      home: CustomScrollView(
        controller: controller,
        slivers: [
          PinnedSectionSliverList(
            headerIndexes: [0, if (rows.length > 300) 301],
            rowLayout: (items: rows, style: height),
            delegate: SliverChildBuilderDelegate((context, index) {
              built.add(index);
              if (index == 0 || index == 301) {
                return SizedBox(height: 40, child: Text('Header $index'));
              }
              final row = index > 301 ? index - 2 : index - 1;
              return SizedBox(
                height: identical(songs[row], rows[row]) ? height : 100,
                child: Text('Song $row'),
              );
            }, childCount: rows.length + (rows.length > 300 ? 2 : 1)),
          ),
        ],
      ),
    );
    await tester.pumpWidget(page(songs.sublist(0, 300)));
    controller.jumpTo(14040);
    await tester.pump();
    await tester.pumpWidget(page(songs));
    built.clear();
    controller.jumpTo(7040.25);
    await tester.pump();
    expect(tester.getTopLeft(find.text('Song 140')).dy, -0.25);
    expect(built.length, lessThan(25));

    controller.jumpTo(0);
    await tester.pump();
    final edited = List<Object>.of(songs)..[90] = Object();
    await tester.pumpWidget(page(edited));
    controller.jumpTo(7090.25);
    await tester.pump();
    expect(tester.getTopLeft(find.text('Song 140')).dy, -0.25);

    controller.jumpTo(0);
    await tester.pump();
    await tester.pumpWidget(page(edited, height: 60));
    controller.jumpTo(6080.25);
    await tester.pump();
    expect(tester.getTopLeft(find.text('Song 100')).dy, -0.25);
  });

  testWidgets('a new delegate forgets measurements of offscreen rows', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    Widget songs(double height) => MaterialApp(
      home: CustomScrollView(
        controller: controller,
        slivers: [
          PinnedSectionSliverList(
            headerIndexes: const [],
            delegate: SliverChildBuilderDelegate(
              (_, index) => SizedBox(
                height: index < 40 ? 50 : height,
                child: Text('Row $index'),
              ),
              childCount: 300,
            ),
          ),
        ],
      ),
    );
    await tester.pumpWidget(songs(50));
    controller.jumpTo(12000);
    await tester.pump();
    controller.jumpTo(0);
    await tester.pump();
    // Only offscreen items change. Row 100 starts at 40 * 50 + 60 * 80.
    await tester.pumpWidget(songs(80));
    controller.jumpTo(6800);
    await tester.pump();
    expect(tester.getTopLeft(find.text('Row 100')).dy, 0);
  });

  testWidgets('resizing and text scaling invalidate measured heights', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    addTearDown(tester.view.reset);
    final scale = ValueNotifier(1.0);
    addTearDown(scale.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ValueListenableBuilder<double>(
          valueListenable: scale,
          builder: (_, value, child) => MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(value)),
            child: child!,
          ),
          child: CustomScrollView(
            controller: controller,
            slivers: [
              PinnedSectionSliverList(
                headerIndexes: const [],
                delegate: SliverChildBuilderDelegate(
                  (_, index) => LayoutBuilder(
                    builder: (context, constraints) => SizedBox(
                      height: MediaQuery.textScalerOf(
                        context,
                      ).scale(constraints.maxWidth < 500 ? 60 : 50),
                      child: Text('Row $index'),
                    ),
                  ),
                  childCount: 300,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    Future<void> visit(double offset, int index) async {
      controller.jumpTo(offset);
      await tester.pump();
      expect(tester.getTopLeft(find.text('Row $index')).dy, 0);
      controller.jumpTo(0);
      await tester.pump();
    }

    await visit(12000, 240);
    tester.view.physicalSize = const Size(400, 600);
    await tester.pump();
    await visit(12000, 200);
    scale.value = 1.25;
    await tester.pump();
    await visit(12000, 160);
  });

  testWidgets('returning to the top keeps overlapping and kept-alive rows', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: CustomScrollView(
          controller: controller,
          scrollCacheExtent: const ScrollCacheExtent.pixels(0),
          slivers: [
            PinnedSectionSliverList(
              headerIndexes: const [0, 100],
              delegate: SliverChildBuilderDelegate(
                (context, index) => KeepAlive(
                  keepAlive: index == 120,
                  child: SizedBox(height: 50, child: Text('Item $index')),
                ),
                childCount: 200,
                addAutomaticKeepAlives: false,
                addRepaintBoundaries: false,
                addSemanticIndexes: false,
              ),
            ),
          ],
        ),
      ),
    );
    final near = tester.element(find.text('Item 5'));
    controller.jumpTo(150);
    await tester.pump();
    controller.jumpTo(0);
    await tester.pump();
    expect(tester.element(find.text('Item 5')), same(near));

    controller.jumpTo(5900);
    await tester.pump();
    final kept = tester.element(find.text('Item 120'));
    controller.jumpTo(0);
    await tester.pump();
    expect(tester.getTopLeft(find.text('Item 0')).dy, 0);
    expect(find.text('Item 100', skipOffstage: false), findsNothing);
    controller.jumpTo(5900);
    await tester.pump();
    expect(tester.element(find.text('Item 120')), same(kept));
    expect(tester.getTopLeft(find.text('Item 120')).dy, 100);
  });

  testWidgets('one section lookup covers every visible row in a long run', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final headers = _CountingHeaders(List.generate(128, (i) => 4 + i * 100));
    await tester.pumpWidget(
      MaterialApp(
        home: CustomScrollView(
          controller: controller,
          slivers: [
            PinnedSectionSliverList(
              headerIndexes: headers,
              delegate: SliverChildBuilderDelegate(
                (_, index) => SizedBox(height: 32, child: Text('Row $index')),
                childCount: 12804,
              ),
            ),
          ],
        ),
      ),
    );
    // The first four rows have no heading. Move into the first section,
    // beyond the cache, then scroll by one logical pixel.
    expect(tester.getTopLeft(find.text('Row 4')).dy, 128);
    controller.jumpTo(800);
    await tester.pump();
    headers.reads = 0;
    controller.jumpTo(801);
    await tester.pump();
    // Eight binary search probes at most, plus the two adjacent indexes.
    expect(headers.reads, lessThanOrEqualTo(10));
    expect(tester.getTopLeft(find.text('Row 4', skipOffstage: false)).dy, 0);
  });

  testWidgets('pins variable-height sections and restores a reverse header', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(list(controller));
    for (final (offset, section) in [
      (100.0, 0),
      (650.0, 1),
      (2700.0, 5),
      (650.0, 1),
      (100.0, 0),
    ]) {
      controller.jumpTo(offset);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(
        tester
            .getTopLeft(
              find.byKey(ValueKey('header-$section'), skipOffstage: false),
            )
            .dy,
        closeTo(8, 0.01),
      );
      expect(find.textContaining('Section ').evaluate().length, lessThan(4));
    }
    controller.jumpTo(500);
    await tester.pump();
    expect(
      tester
          .getTopLeft(
            find.byKey(const ValueKey('header-0'), skipOffstage: false),
          )
          .dy,
      lessThan(8),
    );
  });

  testWidgets('large text and rebuilt data preserve header layout', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(list(controller));
    controller.jumpTo(150);
    await tester.pump();
    await tester.pumpWidget(list(controller, textScale: 2));
    expect(tester.takeException(), isNull);
    expect(
      tester
          .getTopLeft(
            find.byKey(const ValueKey('header-0'), skipOffstage: false),
          )
          .dy,
      closeTo(8, 0.01),
    );
    expect(
      tester
          .getSize(find.byKey(const ValueKey('header-0'), skipOffstage: false))
          .height,
      closeTo(40, 0.01),
    );
    controller.jumpTo(0);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('retained header stays accessible and releases after filtering', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(list(controller));
    controller.jumpTo(150);
    await tester.pump();
    final header = find.byKey(const ValueKey('header-0'), skipOffstage: false);
    expect(tester.getSemantics(header).getSemanticsData().label, 'Section 0');
    await tester.pumpWidget(list(controller, pinned: false));
    expect(header, findsNothing);
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('revealing a retained header preserves deep and reverse scroll', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(list(controller));
    for (final (offset, section) in [(2700.0, 5), (650.0, 1)]) {
      controller.jumpTo(offset);
      await tester.pump();
      final header = find.byKey(
        ValueKey('header-$section'),
        skipOffstage: false,
      );
      tester.renderObject(header).showOnScreen();
      await tester.pump();
      expect(
        controller.offset,
        offset,
        reason: 'showOnScreen section $section',
      );
      await Scrollable.ensureVisible(tester.element(header));
      await tester.pump();
      expect(
        controller.offset,
        offset,
        reason: 'ensureVisible section $section',
      );
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('retained header receives taps above the covered track', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final headers = <int>[];
    final rows = <int>[];
    await tester.pumpWidget(
      list(controller, onHeaderTap: headers.add, onTrackTap: rows.add),
    );
    controller.jumpTo(2700);
    await tester.pump();
    await tester.tapAt(const Offset(200, 18));
    expect(headers, [5]);
    expect(rows, isEmpty);
    await tester.tapAt(const Offset(200, 48));
    expect(rows, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('revealing rows respects both edges of the pinned header', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(list(controller));
    final covered = find.byKey(const ValueKey('track-47'));
    final trailing = find.byKey(const ValueKey('track-57'));
    for (final explicit in [false, true]) {
      controller.jumpTo(2700);
      await tester.pump();
      if (explicit) {
        await Scrollable.ensureVisible(tester.element(covered));
      } else {
        tester.renderObject(covered).showOnScreen();
      }
      await tester.pump();
      expect(tester.getTopLeft(covered).dy, closeTo(36, 0.01));

      controller.jumpTo(2700);
      await tester.pump();
      if (explicit) {
        await Scrollable.ensureVisible(tester.element(trailing), alignment: 1);
      } else {
        tester.renderObject(trailing).showOnScreen();
      }
      await tester.pump();
      expect(tester.getBottomLeft(trailing).dy, closeTo(600, 0.01));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('following slivers do not inherit section obstruction', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      list(
        controller,
        sectionIds: [0, 1],
        trailingSlivers: const [
          SliverToBoxAdapter(
            child: SizedBox(height: 800, child: Text('Following content')),
          ),
        ],
      ),
    );
    controller.jumpTo(650);
    await tester.pump();
    final following = find.text('Following content');
    await Scrollable.ensureVisible(tester.element(following));
    await tester.pump();
    expect(tester.getTopLeft(following).dy, closeTo(0, 0.01));
    expect(tester.takeException(), isNull);
  });

  testWidgets('row reveal combines section and preceding pinned headers', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    for (final (scale, offset, row, top) in [
      (1.0, 2740.0, 47, 76.0),
      (2.0, 690.0, 11, 96.0),
    ]) {
      if (controller.hasClients) {
        controller.jumpTo(0);
        await tester.pump();
      }
      await tester.pumpWidget(
        list(
          controller,
          textScale: scale,
          leadingSlivers: const [
            PinnedHeaderSliver(child: SizedBox(height: 40)),
          ],
        ),
      );
      for (final explicit in [false, true]) {
        controller.jumpTo(offset);
        await tester.pump();
        final target = find.byKey(ValueKey('track-$row'));
        if (explicit) {
          await Scrollable.ensureVisible(tester.element(target));
        } else {
          tester.renderObject(target).showOnScreen();
        }
        await tester.pump();
        expect(tester.getTopLeft(target).dy, closeTo(top, 0.01));
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets('removing the active section releases its retained header', (
    tester,
  ) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(list(controller));
    controller.jumpTo(2700);
    await tester.pump();
    expect(find.text('Section 5', skipOffstage: false), findsOneWidget);
    await tester.pumpWidget(
      list(
        controller,
        sectionIds: [
          for (var i = 0; i < 120; i++)
            if (i != 5) i,
        ],
      ),
    );
    expect(find.text('Section 5', skipOffstage: false), findsNothing);
    expect(find.text('Section 6', skipOffstage: false), findsOneWidget);
    expect(controller.offset, 2700);
    expect(
      tester
          .getTopLeft(
            find.byKey(const ValueKey('header-6'), skipOffstage: false),
          )
          .dy,
      closeTo(8, 0.01),
    );
    expect(
      find.textContaining('Section ', skipOffstage: false).evaluate().length,
      lessThan(4),
    );
    await tester.pumpWidget(list(controller, sectionIds: []));
    expect(find.textContaining('Section ', skipOffstage: false), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
