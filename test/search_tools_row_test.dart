import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/search_tools_row.dart';

void main() {
  Widget row({required bool searching, bool reduceMotion = false}) =>
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduceMotion),
          child: Material(
            child: Center(
              child: SizedBox(
                width: 380,
                child: SearchToolsRow(
                  searching: searching,
                  start: TextButton(
                    onPressed: () {},
                    child: const Text('Newest'),
                  ),
                  tools: IconButton(
                    onPressed: () {},
                    icon: const Icon(Icons.search),
                  ),
                  field: (_) => const TextField(key: ValueKey('field')),
                ),
              ),
            ),
          ),
        ),
      );
  final field = find.byKey(const ValueKey('field'));

  testWidgets('the field opens over the tools and keeps the row height', (
    tester,
  ) async {
    await tester.pumpWidget(row(searching: false));
    final height = tester.getSize(find.byType(SearchToolsRow)).height;
    expect(field, findsNothing);
    expect(find.text('Newest').hitTestable(), findsOneWidget);

    await tester.pumpWidget(row(searching: true));
    await tester.pump(const Duration(milliseconds: 60));
    expect(tester.getSize(find.byType(SearchToolsRow)).height, height);
    await tester.pumpAndSettle();
    expect(field.hitTestable(), findsOneWidget);
    expect(find.text('Newest').hitTestable(), findsNothing);
    expect(tester.getSize(find.byType(SearchToolsRow)).height, height);

    await tester.pumpWidget(row(searching: false));
    await tester.pumpAndSettle();
    expect(field, findsNothing);
    expect(find.text('Newest').hitTestable(), findsOneWidget);
  });

  testWidgets('the field opens out of the search tool, not what stands before '
      'it', (tester) async {
    BuildContext? searchTool;
    Widget wide(bool searching) => MaterialApp(
      home: Material(
        child: Center(
          child: SizedBox(
            width: 800,
            child: SearchToolsRow(
              searching: searching,
              tools: Row(
                children: [
                  const SizedBox(width: 200, child: Text('Newest')),
                  Builder(
                    builder: (context) {
                      searchTool = context;
                      return const Icon(Icons.search, size: 46);
                    },
                  ),
                ],
              ),
              searchTool: () => searchTool,
              field: (_) => const TextField(key: ValueKey('field')),
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(wide(false));
    final row = tester.getTopLeft(find.byType(SearchToolsRow));
    final tool = tester.getRect(find.byIcon(Icons.search)).shift(-row);
    await tester.pumpWidget(wide(true));
    await tester.pump(const Duration(milliseconds: 1));
    final clip = tester.widget<ClipRRect>(
      find.ancestor(of: field, matching: find.byType(ClipRRect)).first,
    );
    final open = clip.clipper!.getClip(const Size(800, 56));
    expect(open.left, closeTo(tool.left, 8));
    expect(open.right, closeTo(tool.right, 8));
    await tester.pumpAndSettle();
  });

  testWidgets('reduced motion swaps them at once', (tester) async {
    await tester.pumpWidget(row(searching: false, reduceMotion: true));
    await tester.pumpWidget(row(searching: true, reduceMotion: true));
    await tester.pump();
    expect(field.hitTestable(), findsOneWidget);
    await tester.pumpWidget(row(searching: false, reduceMotion: true));
    await tester.pump();
    expect(field, findsNothing);
  });
}
