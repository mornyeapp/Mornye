import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/audiobook_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/audiobooks/audiobook_view_data.dart';
import 'package:mornye/widgets/audiobooks/book_rows.dart';

class _Chapter extends AudiobookOutlineRow {
  _Chapter(int i, {this.onRead})
    : super(
        number: i + 1,
        title: 'Part $i',
        partIndex: 0,
        chapterIndex: i,
        start: Duration(minutes: i),
        length: const Duration(minutes: 1),
      );

  final VoidCallback? onRead;

  @override
  Duration? get length {
    onRead?.call();
    return super.length;
  }
}

Future<void> _pump(
  WidgetTester tester,
  List<_Chapter> rows, {
  MaterialMotionTier tier = MaterialMotionTier.flagship,
  bool reduced = false,
  ValueNotifier<int?>? pointer,
  ValueNotifier<int>? position,
}) async {
  final pointed = pointer ?? ValueNotifier<int?>(null);
  final current = position ?? ValueNotifier(0);
  addTearDown(pointed.dispose);
  addTearDown(current.dispose);
  final length = Duration(minutes: rows.length);
  const root = '/storage/books/A';
  final book = Audiobook(
    id: audiobookIdFor(root),
    folderId: 'bookfolder:one',
    rootSource: root,
    title: 'Book',
    parts: [
      AudiobookPart(
        index: 0,
        source: '$root/book.mp3',
        title: 'Book',
        duration: length,
      ),
    ],
    addedAt: DateTime(2026),
  );
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: AppTheme.light(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MaterialMotionScope(
          tier: tier,
          child: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: Scaffold(
              body: CustomScrollView(
                slivers: [
                  ValueListenableBuilder(
                    valueListenable: current,
                    builder: (context, row, _) => BookChapterRows(
                      book: book,
                      rows: rows,
                      stored: const {},
                      progress: row == 0
                          ? null
                          : AudiobookProgress(
                              bookId: book.id,
                              currentPart: 0,
                              position: Duration(minutes: row),
                              listened: Duration(minutes: row),
                              total: length,
                              started: true,
                              finished: false,
                            ),
                      missing: const {},
                      playingPart: null,
                      playing: false,
                      speed: 1,
                      pointed: pointed,
                      onPlay: (_) {},
                      onResume: () {},
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('pointing changes the old and new chapter backgrounds', (
    tester,
  ) async {
    final pointer = ValueNotifier<int?>(null);
    await _pump(tester, List.generate(24, _Chapter.new), pointer: pointer);
    var builds = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previous?.call(element, builtOnce);
      if (element.widget is ValueListenableBuilder<int?> ||
          element.widget is Builder) {
        builds++;
      }
    };
    try {
      for (var i = 0; i < 8; i++) {
        pointer.value = i;
        await tester.pump(const Duration(microseconds: 8333));
      }
    } finally {
      debugOnRebuildDirtyWidget = previous;
    }
    double opacity(int index) => tester
        .widget<ColoredBox>(
          find
              .ancestor(
                of: find.text('Part $index'),
                matching: find.byType(ColoredBox),
              )
              .first,
        )
        .color
        .a;
    expect(opacity(6), 0);
    expect(opacity(7), closeTo(.1, .001));
    expect(builds, lessThanOrEqualTo(8 * 3));
    pointer.value = null;
    await tester.pump();
    expect(opacity(7), 0);
  });

  testWidgets(
    'a folded book counts only the chapters crossed since last time',
    (tester) async {
      var firstReads = 0;
      final rows = [
        _Chapter(0, onRead: () => firstReads++),
        for (var i = 1; i < 1000; i++) _Chapter(i),
      ];
      final current = ValueNotifier(900);
      await _pump(tester, rows, position: current);
      expect(find.text('Played · 15 h'), findsOne);
      final before = firstReads;
      current.value++;
      await tester.pump();
      expect(find.text('Played · 15 h 1 min'), findsOne);
      current.value -= 2;
      await tester.pump();
      expect(find.text('Played · 14 h 59 min'), findsOne);
      expect(firstReads, before);
    },
  );

  testWidgets(
    'a long fold opens in place on slower devices and reduced motion',
    (tester) async {
      for (final (tier, reduced, slides) in [
        (MaterialMotionTier.low, false, false),
        (MaterialMotionTier.mid, false, false),
        (MaterialMotionTier.high, false, true),
        (MaterialMotionTier.flagship, true, false),
      ]) {
        await _pump(
          tester,
          List.generate(20, _Chapter.new),
          tier: tier,
          reduced: reduced,
          position: ValueNotifier(16),
        );
        final button = find.text('Chapters 1 to 16');
        expect(button, findsOne);
        expect(find.text('Part 0'), findsNothing);
        await tester.tap(button);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 32));
        expect(find.text('Part 0'), findsOne);
        final animations = find.ancestor(
          of: find.text('Part 0'),
          matching: find.byType(SizeTransition),
        );
        expect(animations, slides ? findsOne : findsNothing);
        await tester.pumpAndSettle();
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(find.text('Part 0'), findsNothing);
        await tester.pumpWidget(const SizedBox());
      }
    },
  );
}
