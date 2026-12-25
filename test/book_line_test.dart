import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/semantics.dart' show SemanticsAction;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/audiobooks/audiobook_models.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/audiobooks/audiobook_view_data.dart';
import 'package:mornye/widgets/audiobooks/book_line.dart';
import 'package:mornye/widgets/audiobooks/book_timeline.dart';

const _root = '/storage/books/Novel';

Audiobook _book(List<int?> minutes) => Audiobook(
  id: audiobookIdFor(_root),
  folderId: 'bookfolder:one',
  rootSource: _root,
  title: 'Novel',
  parts: [
    for (final (index, length) in minutes.indexed)
      AudiobookPart(
        index: index,
        source: '$_root/$index.mp3',
        title: 'Part ${index + 1}',
        duration: length == null ? null : Duration(minutes: length),
      ),
  ],
  addedAt: DateTime(2026),
);

AudiobookOutlineRow _row(int number, int part, {int? chapter, int start = 0}) =>
    AudiobookOutlineRow(
      number: number,
      partIndex: part,
      chapterIndex: chapter,
      title: 'Row $number',
      start: Duration(minutes: start),
    );

/// A first file with two chapters, the first of them after a short opening,
/// and a second file that is one row.
final _rows = [
  _row(1, 0, chapter: 0, start: 1),
  _row(2, 0, chapter: 1, start: 20),
  _row(3, 1),
];

void main() {
  group('BookTimeline', () {
    test('has no places while the length of a file is unknown', () {
      expect(BookTimeline.of(_book([30, null]), _rows), isNull);
      expect(BookTimeline.of(_book([30, 60]), const []), isNull);
      expect(BookTimeline.of(_book([30]), _rows), isNull);
    });

    test('puts files and their chapters on one stretch of time', () {
      final line = BookTimeline.of(_book([30, 60]), _rows)!;
      expect(line.total, const Duration(minutes: 90));
      // What comes before the first chapter of a file belongs to it.
      expect(line.startOf(0), Duration.zero);
      expect(line.endOf(0), const Duration(minutes: 20));
      expect(line.lengthOf(1), const Duration(minutes: 10));
      expect(line.lengthOf(2), const Duration(minutes: 60));
      expect(
        line.placeOf(1, const Duration(minutes: 5)),
        const Duration(minutes: 35),
      );
      // A position past the end of its file stays inside it.
      expect(
        line.placeOf(0, const Duration(minutes: 40)),
        const Duration(minutes: 30),
      );
    });

    test('finds the chapter and the file at a place', () {
      final line = BookTimeline.of(_book([30, 60]), _rows)!;
      expect(line.rowAt(Duration.zero), 0);
      expect(line.rowAt(const Duration(minutes: 20)), 1);
      expect(line.rowAt(const Duration(minutes: 30)), 2);
      expect(line.rowAt(const Duration(minutes: 90)), 2);
      expect(line.fileAt(const Duration(minutes: 29)), (
        part: 0,
        position: const Duration(minutes: 29),
      ));
      expect(line.fileAt(const Duration(minutes: 30)), (
        part: 1,
        position: Duration.zero,
      ));
      expect(line.fileAt(const Duration(minutes: 200)), (
        part: 1,
        position: const Duration(minutes: 60),
      ));
      expect(line.shareOf(const Duration(minutes: 45)), .5);
      expect(line.placeAt(.5), const Duration(minutes: 45));
    });
  });

  group('BookLine', () {
    late ValueNotifier<Duration> place;
    late ValueNotifier<int?> pointed;
    late List<Duration> jumps;

    setUp(() {
      place = ValueNotifier(const Duration(minutes: 9));
      pointed = ValueNotifier(null);
      jumps = [];
    });

    /// A line 450 wide for 90 minutes, five dots a minute.
    Future<Rect> pump(
      WidgetTester tester, {
      TextDirection textDirection = TextDirection.ltr,
    }) async {
      final timeline = BookTimeline.of(_book([30, 60]), _rows)!;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Directionality(
              textDirection: textDirection,
              child: Center(
                child: SizedBox(
                  width: 450,
                  child: BookLine(
                    timeline: timeline,
                    place: place,
                    bookmarks: const {'a': Duration(minutes: 40)},
                    titleOf: (row) => timeline.rows[row].title,
                    onJump: jumps.add,
                    pointed: pointed,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return tester.getRect(find.byType(BookLine));
    }

    testWidgets('its blocks pop in on time, also on slow frames', (
      tester,
    ) async {
      final timeline = BookTimeline.of(_book([30, 60]), _rows)!;
      Future<int> frames({required bool opens}) async {
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey(opens),
            theme: AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: BookLine(
              timeline: timeline,
              place: place,
              bookmarks: const {},
              titleOf: (row) => timeline.rows[row].title,
              onJump: jumps.add,
              pointed: pointed,
              opens: opens,
            ),
          ),
        );
        return tester.pumpAndSettle(const Duration(milliseconds: 200));
      }

      expect(await frames(opens: true), inInclusiveRange(6, 12));
      expect(await frames(opens: false), lessThan(4));
    });

    testWidgets('a tap goes to that place', (tester) async {
      final line = await pump(tester);
      await tester.tapAt(line.centerLeft + const Offset(225, 0));
      await tester.pumpAndSettle();
      expect(jumps, [const Duration(minutes: 45)]);
      expect(pointed.value, isNull);
    });

    testWidgets('a finger sees where it is and only then goes there', (
      tester,
    ) async {
      final line = await pump(tester);
      final finger = await tester.startGesture(
        line.centerLeft + const Offset(45, 0),
      );
      await finger.moveBy(const Offset(40, 0));
      await finger.moveBy(const Offset(40, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Row 2'), findsOne);
      expect(find.text('25:00'), findsOne);
      expect(pointed.value, 1);
      expect(jumps, isEmpty);

      await finger.up();
      await tester.pumpAndSettle();
      expect(jumps, [const Duration(minutes: 25)]);
      expect(find.text('Row 2'), findsNothing);
      expect(pointed.value, isNull);
    });

    testWidgets('its very end leaves the last seconds', (tester) async {
      final line = await pump(tester);
      await tester.tapAt(line.centerRight - const Offset(1, 0));
      await tester.pumpAndSettle();
      expect(jumps.single, const Duration(minutes: 89, seconds: 48));
      await tester.dragFrom(line.center, const Offset(400, 0));
      await tester.pumpAndSettle();
      expect(jumps.last, const Duration(minutes: 89, seconds: 55));
    });

    testWidgets('it runs from right to left with the text', (tester) async {
      final line = await pump(tester, textDirection: TextDirection.rtl);
      await tester.tapAt(line.centerRight - const Offset(45, 0));
      await tester.pumpAndSettle();
      expect(jumps, [const Duration(minutes: 9)]);
    });

    testWidgets('a pointer names the chapter under it', (tester) async {
      final line = await pump(tester);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(line.centerLeft + const Offset(400, 0));
      await tester.pumpAndSettle();
      expect(pointed.value, 2);
      expect(find.text('Row 3'), findsOne);
      expect(find.text('Chapter 3 · 1 h'), findsOne);
      await mouse.moveTo(Offset.zero);
      await tester.pumpAndSettle();
      expect(pointed.value, isNull);
      expect(find.text('Row 3'), findsNothing);
      expect(jumps, isEmpty);
    });

    testWidgets('a screen reader steps from chapter to chapter', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await pump(tester);
      final node = tester.getSemantics(
        find.byWidgetPredicate(
          (widget) => widget is Semantics && widget.properties.slider == true,
        ),
      );
      expect(node.value, 'Row 1, 9:00');
      node.owner!.performAction(node.id, SemanticsAction.increase);
      expect(jumps, [const Duration(minutes: 20)]);
      semantics.dispose();
    });
  });
}
