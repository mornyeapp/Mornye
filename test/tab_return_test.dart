import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/tab_return.dart';
import 'package:mornye/widgets/pinned_section_sliver_list.dart';

void main() {
  final tab = GlobalKey<NavigatorState>();

  Future<void> pumpTab(
    WidgetTester tester,
    Widget page, {
    bool reducedMotion = false,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.dark(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reducedMotion),
        child: child!,
      ),
      home: Navigator(
        key: tab,
        onGenerateRoute: (_) =>
            MaterialPageRoute<void>(builder: (_) => Material(child: page)),
      ),
    ),
  );

  // The list the Library uses, which starts over once its top is in reach.
  Widget list(ScrollController scroll, {Set<int>? built}) => CustomScrollView(
    controller: scroll,
    slivers: [
      PinnedSectionSliverList(
        headerIndexes: const [],
        delegate: SliverChildBuilderDelegate(childCount: 400, (_, index) {
          built?.add(index);
          return SizedBox(height: 60, child: Text('Row $index'));
        }),
      ),
    ],
  );

  testWidgets('an open page closes first, then the page glides to its top', (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final built = <int>{};
    await pumpTab(tester, list(scroll, built: built));
    scroll.jumpTo(12000);
    await tester.pump();
    for (final name in ['Album', 'Artist']) {
      tab.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => Material(child: Text(name))),
      );
    }
    await tester.pumpAndSettle();
    expect(find.text('Artist'), findsOneWidget);

    expect(returnTab(tab.currentState!), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('Album'), findsNothing);
    expect(find.text('Artist'), findsNothing);
    expect(scroll.offset, 12000);

    built.clear();
    expect(returnTab(tab.currentState!), isTrue);
    await tester.pump();
    // The last stretch moves; the rows in between are never built.
    expect(scroll.offset, inInclusiveRange(1, 240));
    await tester.pumpAndSettle();
    expect(scroll.offset, 0);
    expect(built.where((row) => row > 40), isEmpty);

    expect(returnTab(tab.currentState!), isFalse);
  });

  testWidgets('a page near its top glides the whole way', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await pumpTab(tester, list(scroll));
    scroll.jumpTo(700);
    await tester.pump();
    returnTab(tab.currentState!);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 32));
    expect(scroll.offset, inExclusiveRange(240, 700));
    var last = scroll.offset;
    while (tester.binding.hasScheduledFrame) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(scroll.offset, lessThanOrEqualTo(last + 0.01));
      last = scroll.offset;
    }
    expect(scroll.offset, 0);
  });

  testWidgets('reduced motion goes there at once', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await pumpTab(tester, list(scroll), reducedMotion: true);
    scroll.jumpTo(700);
    returnTab(tab.currentState!);
    expect(scroll.offset, 0);
  });

  testWidgets('a header over its list comes back with it', (tester) async {
    await pumpTab(
      tester,
      NestedScrollView(
        headerSliverBuilder: (_, _) => const [
          SliverToBoxAdapter(child: SizedBox(height: 200, child: Text('Top'))),
        ],
        body: ListView.builder(
          itemCount: 400,
          itemExtent: 60,
          itemBuilder: (_, index) => Text('Row $index'),
        ),
      ),
    );
    await tester.fling(
      find.byType(NestedScrollView),
      const Offset(0, -500),
      5000,
    );
    await tester.pumpAndSettle();
    expect(find.text('Top'), findsNothing);
    expect(returnTab(tab.currentState!), isTrue);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Top')).dy, 0);
    expect(find.text('Row 0'), findsOneWidget);
  });

  testWidgets('a page that asks before it closes still asks', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await pumpTab(tester, list(scroll));
    var asked = 0;
    tab.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => PopScope(
          canPop: false,
          onPopInvokedWithResult: (_, _) => asked++,
          child: const Material(child: Text('Editor')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(returnTab(tab.currentState!), isTrue);
    await tester.pumpAndSettle();
    expect(asked, 1);
    expect(find.text('Editor'), findsOneWidget);
  });
}
