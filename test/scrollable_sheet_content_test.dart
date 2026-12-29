import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/sheet_pages.dart';

typedef _Look = ({ThemeData theme, double text, String title});

void main() {
  late int builds;
  late List<ScrollController> given;
  final look = ValueNotifier<_Look>((
    theme: AppTheme.light(),
    text: 1,
    title: 'One',
  ));
  final form = ValueNotifier(SheetPageForm.sheet);

  Widget sheet(String title, {required int rows}) => AppScrollableSheet(
    initialSize: 0.6,
    maxSize: 0.9,
    builder: (context, controller) {
      builds++;
      given.add(controller);
      final size = MediaQuery.textScalerOf(context).scale(10);
      return ListView(
        controller: controller,
        shrinkWrap: true,
        children: [
          Text('$title $size ${Theme.of(context).brightness.name}'),
          for (var i = 0; i < rows; i++)
            SizedBox(height: 48, child: Text('Row $i')),
        ],
      );
    },
  );

  Future<void> open(WidgetTester tester, {required int rows}) async {
    builds = 0;
    given = [];
    look.value = (theme: AppTheme.light(), text: 1, title: 'One');
    form.value = SheetPageForm.sheet;
    // Only a new title gives the sheet a new builder.
    final sheets = <String, Widget>{};
    await tester.pumpWidget(
      ValueListenableBuilder(
        valueListenable: look,
        builder: (_, look, _) => MaterialApp(
          theme: look.theme,
          themeAnimationDuration: Duration.zero,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(look.text)),
            child: child!,
          ),
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: form,
              builder: (_, form, child) =>
                  SheetPageFrame(form: form, child: child!),
              child: sheets[look.title] ??= sheet(look.title, rows: rows),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final rows in [3, 40]) {
    testWidgets('$rows rows are built once while the sheet finds its height', (
      tester,
    ) async {
      await open(tester, rows: rows);
      final height = tester.getSize(find.byType(ListView)).height;
      expect(height, rows == 3 ? lessThan(200) : moreOrLessEquals(360));
      expect(builds, 1);
    });
  }

  testWidgets('a finger drags the sheet without building its content', (
    tester,
  ) async {
    await open(tester, rows: 40);
    final before = tester.getSize(find.byType(ListView)).height;
    final finger = await tester.startGesture(
      tester.getCenter(find.text('Row 2')),
    );
    for (var i = 0; i < 10; i++) {
      await finger.moveBy(const Offset(0, -20));
      await tester.pump(const Duration(milliseconds: 8));
    }
    await finger.up();
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byType(ListView)).height,
      greaterThan(before + 100),
    );
    expect(builds, 1);
  });

  testWidgets('a new builder, theme or text size builds the content again', (
    tester,
  ) async {
    await open(tester, rows: 3);
    expect(find.text('One 10.0 light'), findsOneWidget);

    look.value = (theme: look.value.theme, text: 1, title: 'Two');
    await tester.pumpAndSettle();
    expect(find.text('Two 10.0 light'), findsOneWidget);

    look.value = (theme: AppTheme.dark(), text: 1, title: 'Two');
    await tester.pumpAndSettle();
    expect(find.text('Two 10.0 dark'), findsOneWidget);

    look.value = (theme: look.value.theme, text: 2, title: 'Two');
    await tester.pumpAndSettle();
    expect(find.text('Two 20.0 dark'), findsOneWidget);
  });

  testWidgets('the content gets the controller of a sheet made anew', (
    tester,
  ) async {
    await open(tester, rows: 40);
    final first = given.last;

    // As a card nothing drags it, and back as a sheet it is another one.
    form.value = SheetPageForm.card;
    await tester.pumpAndSettle();
    form.value = SheetPageForm.sheet;
    await tester.pumpAndSettle();

    final list = tester.widget<ListView>(find.byType(ListView));
    expect(list.controller, isNot(same(first)));
    expect(list.controller, same(given.last));
    final before = tester.getSize(find.byType(ListView)).height;
    await tester.drag(find.text('Row 2'), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(ListView)).height, greaterThan(before));
  });
}
