import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/song_details/song_words.dart';

SongLyrics _timed(int length) => SongLyrics.parse(
  [
    for (var i = 0; i < length; i++)
      '[${(i ~/ 60).toString().padLeft(2, '0')}:${(i % 60).toString().padLeft(2, '0')}.00]Line $i',
  ].join('\n'),
  null,
)!;

Widget _view(
  Widget child, {
  MaterialMotionTier tier = MaterialMotionTier.high,
}) => MaterialApp(
  home: MaterialMotionScope(
    tier: tier,
    child: Scaffold(body: SizedBox(width: 360, height: 264, child: child)),
  ),
);

void main() {
  testWidgets('a new line only changes the two affected highlights', (
    tester,
  ) async {
    final lyrics = _timed(120);
    final sung = ValueNotifier<SungLine?>((lyrics: lyrics, index: 0));
    addTearDown(sung.dispose);
    int? tapped;
    await tester.pumpWidget(
      _view(
        SingleChildScrollView(
          child: SongWordsLines(
            lyrics: lyrics,
            sung: sung,
            size: WordsSize.card,
            onLine: (line) => tapped = line.time.inSeconds,
          ),
        ),
      ),
    );
    final styles = find.descendant(
      of: find.byType(SongWordsLines),
      matching: find.byType(AnimatedDefaultTextStyle),
    );
    final before = tester.widgetList<AnimatedDefaultTextStyle>(styles).toList();
    expect(before, hasLength(120));
    sung.value = (lyrics: lyrics, index: 2);
    await tester.pump();
    final after = tester.widgetList<AnimatedDefaultTextStyle>(styles).toList();
    final changed = [
      for (var i = 0; i < before.length; i++)
        if (!identical(before[i], after[i])) i,
    ];
    expect(changed.length, 2);
    expect(changed, [0, 2]);
    expect(after[0].style.color, before[2].style.color);
    expect(after[2].style.color, before[0].style.color);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Line 2'));
    expect(tapped, 2);
    sung.value = null;
    await tester.pumpAndSettle();
    final paused = tester.widgetList<AnimatedDefaultTextStyle>(styles);
    expect(paused.map((row) => row.style.color).toSet(), hasLength(1));
    expect(paused.first.style.color, isNot(after[0].style.color));
  });

  testWidgets(
    'seeking back before the first scroll tick stops the old target',
    (tester) async {
      final lyrics = _timed(36);
      final sung = ValueNotifier<SungLine?>((lyrics: lyrics, index: 0));
      addTearDown(sung.dispose);
      await tester.pumpWidget(
        _view(
          FollowingWords(lyrics: lyrics, sung: sung, size: WordsSize.sheet),
        ),
      );
      sung.value = (lyrics: lyrics, index: 30);
      sung.value = (lyrics: lyrics, index: 0);
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.text('Line 0')).dy,
        inInclusiveRange(0, 20),
      );
    },
  );

  testWidgets(
    'low motion keeps the current line in sight without a long glide',
    (tester) async {
      final lyrics = _timed(48);
      final sung = ValueNotifier<SungLine?>((lyrics: lyrics, index: 0));
      addTearDown(sung.dispose);
      await tester.pumpWidget(
        _view(
          FollowingWords(lyrics: lyrics, sung: sung, size: WordsSize.sheet),
          tier: MaterialMotionTier.low,
        ),
      );
      await tester.pumpAndSettle();
      sung.value = (lyrics: lyrics, index: 31);
      await tester.pump();
      expect(
        tester.getTopLeft(find.text('Line 31')).dy,
        inInclusiveRange(65, 100),
      );
      await tester.drag(find.byType(FollowingWords), const Offset(0, 70));
      await tester.pumpAndSettle();
      final held = tester.getTopLeft(find.text('Line 31')).dy;
      sung.value = (lyrics: lyrics, index: 39);
      await tester.pump();
      expect(tester.getTopLeft(find.text('Line 31')).dy, held);
      await tester.pump(const Duration(seconds: 4));
      await tester.pump();
      expect(
        tester.getTopLeft(find.text('Line 39')).dy,
        inInclusiveRange(65, 100),
      );
    },
  );

  testWidgets(
    'the current line follows a mid-scroll change to reduced motion',
    (tester) async {
      final lyrics = _timed(36);
      final sung = ValueNotifier<SungLine?>((lyrics: lyrics, index: 0));
      addTearDown(sung.dispose);
      await tester.pumpWidget(
        _view(
          FollowingWords(lyrics: lyrics, sung: sung, size: WordsSize.sheet),
        ),
      );
      sung.value = (lyrics: lyrics, index: 30);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.getTopLeft(find.text('Line 30')).dy, greaterThan(110));
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      await tester.pump();
      await tester.pump();
      expect(
        tester.getTopLeft(find.text('Line 30')).dy,
        inInclusiveRange(65, 100),
      );
    },
  );

  testWidgets('replacing a song follows its current line after layout', (
    tester,
  ) async {
    final first = _timed(36);
    final second = _timed(48);
    final current = ValueNotifier<SungLine?>((lyrics: first, index: 22));
    addTearDown(current.dispose);
    final other = ValueNotifier<SungLine?>((lyrics: second, index: 31));
    addTearDown(other.dispose);
    Widget page(SongLyrics lyrics, ValueNotifier<SungLine?> sung) =>
        _view(FollowingWords(lyrics: lyrics, sung: sung, size: WordsSize.card));
    await tester.pumpWidget(page(first, current));
    await tester.pumpAndSettle();
    final baseline = tester.getTopLeft(find.text('Line 22')).dy;
    expect(baseline, inInclusiveRange(65, 100));
    await tester.pumpWidget(page(second, other));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('Line 31')).dy, closeTo(baseline, 1));
  });
}
