import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';

const _rowHeight = 48.0;

Widget _rows(ScrollController controller, int count) => ListView(
  controller: controller,
  children: [
    for (var i = 0; i < count; i++)
      SizedBox(height: _rowHeight, child: Text('Row $i')),
  ],
);

Future<void> _open(
  WidgetTester tester,
  Future<void> Function(BuildContext context) show, {
  ThemeData? theme,
  bool settle = true,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: theme ?? AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => show(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  if (settle) await tester.pumpAndSettle();
}

Widget _same(BuildContext _, Widget body, Widget? _) => body;

double _listHeight(WidgetTester tester) =>
    tester.getSize(find.byType(ListView)).height;

double _screenHeight(WidgetTester tester) =>
    tester.view.physicalSize.height / tester.view.devicePixelRatio;

void main() {
  for (final (mornye, desktop) in [
    (true, false),
    (true, true),
    (false, true),
  ]) {
    testWidgets('late content grows the sheet without a jump '
        '(Mornye $mornye, computer $desktop)', (tester) async {
      debugDesktopPlatformOverride = desktop;
      addTearDown(() => debugDesktopPlatformOverride = null);
      final body = ValueNotifier(const SizedBox(height: 60));
      addTearDown(body.dispose);
      await _open(
        tester,
        (context) => showAppBottomSheet<void>(
          context: context,
          title: 'Rows',
          maxHeightFactor: .9,
          builder: (_) =>
              ValueListenableBuilder(valueListenable: body, builder: _same),
        ),
        theme: mornye ? MornyeTheme.build(Brightness.light) : null,
      );
      // The body is laid out in full, so only what holds it can be measured.
      final sheet = find
          .ancestor(
            of: find.byType(AppBottomSheet),
            matching: find.byType(SheetResizeBox),
          )
          .first;
      double height() => tester.getSize(sheet).height;
      final before = height();

      body.value = const SizedBox(height: 260);
      await tester.pump();
      expect(height(), moreOrLessEquals(before));
      await tester.pump(const Duration(milliseconds: 60));
      expect(height(), inExclusiveRange(before, before + 200));
      await tester.pumpAndSettle();
      expect(height(), moreOrLessEquals(before + 200));

      // Content that eases its own height has the sheet right behind it.
      for (var i = 1; i < 6; i++) {
        body.value = SizedBox(height: 260 - 10.0 * i);
        await tester.pump(const Duration(milliseconds: 16));
        expect(height(), closeTo(before + 200 - 10 * i, 10.5));
      }
      await tester.pumpAndSettle();
      expect(height(), moreOrLessEquals(before + 150));
    });
  }

  for (final mornye in [false, true]) {
    Future<Finder> changingSheet(
      WidgetTester tester,
      ValueNotifier<SizedBox> body,
    ) async {
      await _open(
        tester,
        (context) => showAppBottomSheet<void>(
          context: context,
          title: 'Rows',
          builder: (_) =>
              ValueListenableBuilder(valueListenable: body, builder: _same),
        ),
        theme: mornye ? MornyeTheme.build(Brightness.light) : null,
      );
      return find
          .ancestor(
            of: find.byType(AppBottomSheet),
            matching: find.byType(SheetResizeBox),
          )
          .first;
    }

    testWidgets('a resize that reverses on the next frame keeps its height '
        '(Mornye $mornye)', (tester) async {
      final body = ValueNotifier(const SizedBox(height: 60));
      addTearDown(body.dispose);
      final sheet = await changingSheet(tester, body);
      double height() => tester.getSize(sheet).height;
      final before = height();
      body.value = const SizedBox(height: 260);
      await tester.pump();
      body.value = const SizedBox(height: 60);
      await tester.pump(const Duration(microseconds: 8333));
      expect(height(), inInclusiveRange(before, before + 30));
      await tester.pumpAndSettle();
      expect(height(), closeTo(before, .01));
    });

    testWidgets('a second block of content eases from the visible height '
        '(Mornye $mornye)', (tester) async {
      final body = ValueNotifier(const SizedBox(height: 60));
      addTearDown(body.dispose);
      final sheet = await changingSheet(tester, body);
      double height() => tester.getSize(sheet).height;
      final start = height();
      body.value = const SizedBox(height: 160);
      await tester.pump();
      body.value = const SizedBox(height: 300);
      await tester.pump(const Duration(microseconds: 8333));
      expect(height(), inInclusiveRange(start, start + 30));
      await tester.pumpAndSettle();
      expect(height(), closeTo(start + 240, .01));
    });

    testWidgets('letting a resizing sheet return resumes from the drag '
        '(Mornye $mornye)', (tester) async {
      final body = ValueNotifier(const SizedBox(height: 120));
      addTearDown(body.dispose);
      final sheet = await changingSheet(tester, body);
      double height() => tester.getSize(sheet).height;
      final start = height();
      body.value = const SizedBox(height: 280);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 48));
      final visible = height();
      final finger = await tester.startGesture(tester.getCenter(sheet));
      await finger.moveBy(const Offset(0, 28));
      await tester.pump();
      await finger.moveBy(const Offset(0, 20));
      await tester.pump();
      final route = ModalRoute.of(tester.element(sheet))!;
      expect(route.animation!.value, inExclusiveRange(.5, 1));
      body.value = const SizedBox(height: 320);
      await tester.pump(const Duration(milliseconds: 80));
      expect(height(), closeTo(visible, .01));
      await finger.up();
      await tester.pump();
      expect(height(), closeTo(visible, .01));
      await tester.pumpAndSettle();
      expect(height(), closeTo(start + 200, .01));
    });

    for (final growing in [true, false]) {
      testWidgets('Back carries the visible height of a resizing sheet '
          '(Mornye $mornye, growing $growing)', (tester) async {
        const short = SizedBox(height: 60);
        const tall = SizedBox(height: 260);
        final body = ValueNotifier(growing ? short : tall);
        addTearDown(body.dispose);
        final sheet = await changingSheet(tester, body);
        double height() => tester.getSize(sheet).height;
        final start = height();
        body.value = growing ? tall : short;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 48));
        final visible = height();
        expect((visible - start).abs(), inExclusiveRange(0, 200));
        Navigator.pop(tester.element(sheet));
        await tester.pump();
        expect(height(), closeTo(visible, .01));
        body.value = const SizedBox(height: 350);
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(microseconds: 8333));
          expect(height(), closeTo(visible, .01));
        }
        await tester.pumpAndSettle();
        expect(find.byType(AppBottomSheet), findsNothing);
      });
    }

    testWidgets('content that comes while the sheet rises does not make it '
        'leap (Mornye $mornye)', (tester) async {
      final body = ValueNotifier(const SizedBox(height: 60));
      addTearDown(body.dispose);
      await _open(
        tester,
        (context) => showAppBottomSheet<void>(
          context: context,
          title: 'Rows',
          builder: (_) =>
              ValueListenableBuilder(valueListenable: body, builder: _same),
        ),
        theme: mornye ? MornyeTheme.build(Brightness.light) : null,
        settle: false,
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final sheet = find.byType(AppBottomSheet);
      final top = tester.getTopLeft(sheet).dy;
      final bottom = _screenHeight(tester);
      expect(top, lessThan(bottom - 20));
      body.value = const SizedBox(height: 260);
      await tester.pump();
      expect(tester.getTopLeft(sheet).dy, moreOrLessEquals(top));
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(sheet).dy, moreOrLessEquals(bottom));
    });
  }

  Future<void> openRows(
    WidgetTester tester,
    ValueNotifier<double> rows, {
    ThemeData? theme,
    bool settle = true,
    bool keyboardInside = false,
  }) {
    Widget body(BuildContext _, ScrollController controller) =>
        SingleChildScrollView(
          controller: controller,
          child: ValueListenableBuilder(
            valueListenable: rows,
            builder: (_, height, _) =>
                SizedBox(key: const ValueKey('rows'), height: height),
          ),
        );
    return _open(
      tester,
      (context) => keyboardInside
          ? showAppScrollableBottomSheet<void>(
              context: context,
              title: 'Rows',
              builder: body,
            )
          : showAppModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              builder: (context) => Padding(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.viewInsetsOf(context).bottom,
                ),
                child: AppScrollableSheet(builder: body),
              ),
            ),
      theme: theme,
      settle: settle,
    );
  }

  final rowsBox = find.byKey(const ValueKey('rows'));
  double sheetTop(WidgetTester tester) => tester
      .getTopLeft(
        find.ancestor(of: rowsBox, matching: find.byType(SheetResizeBox)).last,
      )
      .dy;

  testWidgets('content that gets shorter stays at the top of its sheet', (
    tester,
  ) async {
    final rows = ValueNotifier(300.0);
    addTearDown(rows.dispose);
    await openRows(tester, rows);
    final top = sheetTop(tester);
    final above = tester.getTopLeft(rowsBox).dy - top;

    rows.value = 180;
    await tester.pump();
    expect(sheetTop(tester), moreOrLessEquals(top));
    for (var i = 0; i < 30; i++) {
      expect(
        tester.getTopLeft(rowsBox).dy - sheetTop(tester),
        moreOrLessEquals(above, epsilon: .5),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();
    expect(sheetTop(tester), moreOrLessEquals(top + 120, epsilon: 1));
  });

  testWidgets(
    'a Mornye computer never shows a dialog taller than its content',
    (tester) async {
      debugDesktopPlatformOverride = true;
      addTearDown(() => debugDesktopPlatformOverride = null);
      final rows = ValueNotifier(200.0);
      addTearDown(rows.dispose);
      await openRows(
        tester,
        rows,
        theme: MornyeTheme.build(Brightness.light),
        settle: false,
      );
      await tester.pump();
      final box = find
          .ancestor(of: rowsBox, matching: find.byType(SheetResizeBox))
          .last;
      var shown = 0;
      for (var i = 0; i < 12; i++) {
        final visible = tester
            .widgetList<Visibility>(
              find.ancestor(of: rowsBox, matching: find.byType(Visibility)),
            )
            .every((each) => each.visible);
        if (visible) {
          shown++;
          expect(tester.getSize(box).height, lessThan(320));
        }
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(shown, greaterThan(8));
    },
  );

  for (final inside in [false, true]) {
    testWidgets('a sheet goes up and down with the keyboard '
        '(${inside ? 'inside' : 'below'} it)', (tester) async {
      final rows = ValueNotifier(120.0);
      addTearDown(rows.dispose);
      addTearDown(tester.view.resetViewInsets);
      final ratio = tester.view.devicePixelRatio;
      void keyboard(double height) =>
          tester.view.viewInsets = FakeViewPadding(bottom: height * ratio);
      await openRows(tester, rows, keyboardInside: inside);
      final foot = _screenHeight(tester);
      // The rows scroll in a sheet that is too short, so their top is measured.
      final above = foot - tester.getTopLeft(rowsBox).dy;
      Future<void> move(double height) async {
        keyboard(height);
        await tester.pump(const Duration(milliseconds: 16));
        // One step behind at most.
        expect(
          tester.getTopLeft(rowsBox).dy,
          closeTo(foot - height - above, 25),
        );
      }

      for (var i = 1; i <= 10; i++) {
        await move(24.0 * i);
      }
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.getTopLeft(rowsBox).dy, closeTo(foot - 240 - above, 1));
      for (var i = 9; i >= 0; i--) {
        await move(24.0 * i);
      }
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(rowsBox).dy, closeTo(foot - above, 1));
    });
  }

  testWidgets('a tall sheet over a keyboard stays under the status bar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 50);
    tester.view.viewPadding = const FakeViewPadding(top: 50);
    addTearDown(tester.view.reset);
    await _open(
      tester,
      (context) => showAppModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => const AppBottomSheet(
          title: 'Tall',
          maxHeightFactor: 0.85,
          child: SingleChildScrollView(child: SizedBox(height: 2000)),
        ),
      ),
    );
    Rect sheet() => tester.getRect(find.byType(AppBottomSheet));
    expect(sheet().top, moreOrLessEquals(900 * 0.15));

    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    expect(sheet().top, moreOrLessEquals(50));

    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pumpAndSettle();
    expect(sheet().top, moreOrLessEquals(900 * 0.15));
  });

  testWidgets('a list that fills the sheet ends at its last row', (
    tester,
  ) async {
    await _open(
      tester,
      (context) => showAppScrollableBottomSheet<void>(
        context: context,
        title: 'Rows',
        builder: (context, controller) => _rows(controller, 3),
      ),
    );

    expect(_listHeight(tester), moreOrLessEquals(3 * _rowHeight));
    expect(
      tester.getBottomLeft(find.byType(ListView)).dy,
      moreOrLessEquals(_screenHeight(tester)),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a list longer than the sheet keeps the sheet at its cap', (
    tester,
  ) async {
    await _open(
      tester,
      (context) => showAppScrollableBottomSheet<void>(
        context: context,
        title: 'Rows',
        builder: (context, controller) => _rows(controller, 40),
      ),
    );

    expect(
      tester.getSize(find.byType(AppBottomSheet)).height,
      moreOrLessEquals(_screenHeight(tester) * 0.85),
    );
    expect(find.text('Row 39'), findsNothing);
  });

  testWidgets('the sheet grows with a list that gains rows', (tester) async {
    final count = ValueNotifier(2);
    addTearDown(count.dispose);
    await _open(
      tester,
      (context) => showAppScrollableBottomSheet<void>(
        context: context,
        title: 'Rows',
        builder: (context, controller) => ValueListenableBuilder(
          valueListenable: count,
          builder: (context, rows, _) => _rows(controller, rows),
        ),
      ),
    );
    expect(_listHeight(tester), moreOrLessEquals(2 * _rowHeight));

    count.value = 5;
    await tester.pumpAndSettle();
    expect(_listHeight(tester), moreOrLessEquals(5 * _rowHeight));
    expect(find.text('Row 4'), findsOneWidget);
  });

  for (final grow in [true, false]) {
    testWidgets('content that eases its height '
        '${grow ? 'up' : 'down'} keeps the sheet open', (tester) async {
      final tall = ValueNotifier(!grow);
      addTearDown(tall.dispose);
      await _open(
        tester,
        (context) => showAppScrollableBottomSheet<void>(
          context: context,
          title: 'Rows',
          builder: (context, controller) => ListView(
            controller: controller,
            children: [
              ValueListenableBuilder(
                valueListenable: tall,
                builder: (context, tall, _) => AnimatedSize(
                  duration: const Duration(milliseconds: 300),
                  alignment: Alignment.topCenter,
                  child: SizedBox(
                    height: (tall ? 8 : 1) * _rowHeight,
                    child: const Text('Body'),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      tall.value = grow;
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(find.text('Body'), findsOneWidget, reason: 'frame $i');
      }
      await tester.pumpAndSettle();
      expect(find.text('Body'), findsOneWidget);
      expect(
        _listHeight(tester),
        moreOrLessEquals((grow ? 8 : 1) * _rowHeight),
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a sheet with its own cap opens no taller than it', (
    tester,
  ) async {
    await _open(
      tester,
      (context) => showAppModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (context) => AppScrollableSheet(
          initialSize: 0.6,
          maxSize: 0.9,
          builder: (context, controller) => _rows(controller, 40),
        ),
      ),
    );
    expect(
      tester.getSize(find.byType(ListView)).height,
      moreOrLessEquals(_screenHeight(tester) * 0.6),
    );

    // A drag up grows it to the larger cap.
    await tester.drag(find.text('Row 2'), const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byType(ListView)).height,
      moreOrLessEquals(_screenHeight(tester) * 0.9),
    );
  });
}
