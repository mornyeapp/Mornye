import 'dart:convert';
import 'dart:math' as math;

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

class _CountScale extends TextScaler {
  const _CountScale(this.onScale);

  final VoidCallback onScale;

  @override
  double get textScaleFactor => 1;

  @override
  double scale(double fontSize) {
    onScale();
    return fontSize;
  }
}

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

  testWidgets(
    'a long preview builds only nearby lines and follows a far seek',
    (tester) async {
      final lyrics = _timed(420);
      final sung = ValueNotifier<SungLine?>((lyrics: lyrics, index: 326));
      addTearDown(sung.dispose);
      int? tapped;
      await tester.pumpWidget(
        _view(
          FollowingWords(
            lyrics: lyrics,
            sung: sung,
            size: WordsSize.card,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 20),
            onLine: (line) => tapped = line.time.inSeconds,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final lines = find.descendant(
        of: find.byType(FollowingWords),
        matching: find.byType(Text, skipOffstage: false),
        skipOffstage: false,
      );
      expect(lines.evaluate().length, lessThan(36));
      double top(int i) => tester.getTopLeft(find.text('Line $i')).dy;
      final baseline = top(326);
      expect(baseline, inInclusiveRange(75, 95));
      await tester.tap(find.text('Line 326'));
      expect(tapped, 326);
      sung.value = (lyrics: lyrics, index: 327);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(top(327), inExclusiveRange(baseline, baseline + 37));
      await tester.pumpAndSettle();
      expect(top(327), closeTo(baseline, .1));
      sung.value = (lyrics: lyrics, index: 29);
      await tester.pumpAndSettle();
      expect(top(29), closeTo(baseline, .1));
      expect(lines.evaluate().length, lessThan(36));
      sung.value = (lyrics: lyrics, index: 419);
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(find.text('Line 419')).dy, closeTo(239, .1));
      sung.value = (lyrics: lyrics, index: -1);
      await tester.pumpAndSettle();
      expect(top(0), closeTo(13, .1));
    },
  );

  testWidgets('a long plain preview keeps access to its last line', (
    tester,
  ) async {
    final lyrics = SongLyrics.parse(
      null,
      List.generate(320, (index) => 'Plain $index').join('\n'),
    )!;
    await tester.pumpWidget(
      _view(
        FollowingWords(
          lyrics: lyrics,
          sung: const AlwaysStoppedAnimation(null),
          size: WordsSize.card,
        ),
      ),
    );
    expect(find.text('Plain 0'), findsOneWidget);
    expect(find.text('Plain 319'), findsNothing);
    final scroll = tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byType(FollowingWords),
            matching: find.byType(Scrollable),
          ),
        )
        .position;
    scroll.jumpTo(scroll.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(find.text('Plain 319'), findsOneWidget);
    expect(scroll.extentAfter, 0);
  });

  for (final length in [40, 140]) {
    testWidgets('following waits for a long drag to finish ($length)', (
      tester,
    ) async {
      final lyrics = _timed(length);
      final sung = ValueNotifier<SungLine?>((lyrics: lyrics, index: 21));
      addTearDown(sung.dispose);
      await tester.pumpWidget(
        _view(FollowingWords(lyrics: lyrics, sung: sung, size: WordsSize.card)),
      );
      await tester.pumpAndSettle();
      final area = find.byType(FollowingWords);
      final scroll = tester
          .state<ScrollableState>(
            find.descendant(of: area, matching: find.byType(Scrollable)),
          )
          .position;
      final start = scroll.pixels;
      final finger = await tester.startGesture(tester.getCenter(area));
      await finger.moveBy(const Offset(0, 40));
      await tester.pump();
      await finger.moveBy(const Offset(0, 32));
      await tester.pump();
      final held = scroll.pixels;
      expect(held, lessThan(start));
      sung.value = (lyrics: lyrics, index: 32);
      await tester.pump(const Duration(seconds: 4));
      await tester.pump(const Duration(milliseconds: 150));
      expect(scroll.pixels, held);

      await finger.up();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));
      expect(scroll.pixels, held);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('Line 32')).dy, closeTo(84.2, 1));
    });
  }

  testWidgets('opening at the start does not measure the entire song', (
    tester,
  ) async {
    Future<int> count(int length) async {
      final lyrics = _timed(length);
      var calls = 0;
      final scaler = _CountScale(() => calls++);
      await tester.pumpWidget(
        _view(
          MediaQuery(
            data: MediaQueryData(textScaler: scaler),
            child: FollowingWords(
              key: ValueKey(length),
              lyrics: lyrics,
              sung: AlwaysStoppedAnimation((lyrics: lyrics, index: 0)),
              size: WordsSize.card,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Line 0'), findsOneWidget);
      return calls;
    }

    final short = await count(120);
    final long = await count(720);
    expect(short, isPositive);
    expect(long, lessThanOrEqualTo(short + 5));
  });

  testWidgets('wrapped lines still align beyond the initial scroll range', (
    tester,
  ) async {
    const words = 'One two three four five six seven eight nine';
    final translation = base64.encode(
      utf8.encode('More words on a separate line'),
    );
    final lyrics = SongLyrics.parse(
      [
        '[x-translation:180000:$translation]',
        for (var i = 0; i < 212; i++)
          '[${(i ~/ 60).toString().padLeft(2, '0')}:${(i % 60).toString().padLeft(2, '0')}.00]${i < 24 ? 'Short' : words} $i',
      ].join('\n'),
      null,
    )!;
    final sung = ValueNotifier<SungLine?>((lyrics: lyrics, index: 0));
    addTearDown(sung.dispose);
    Widget page(double scale) => _view(
      MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: FollowingWords(
          lyrics: lyrics,
          sung: sung,
          size: WordsSize.card,
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 20),
        ),
      ),
    );
    await tester.pumpWidget(page(1));
    sung.value = (lyrics: lyrics, index: 180);
    await tester.pumpAndSettle();
    final current = find.text('$words 180');
    expect(tester.getTopLeft(current).dy, closeTo(84.2, .1));
    expect(find.text('More words on a separate line'), findsOneWidget);
    await tester.pumpWidget(page(1.6));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(current).dy, closeTo(84.2, .1));
    sung.value = (lyrics: lyrics, index: 181);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('$words 181')).dy, closeTo(84.2, .1));
    sung.value = (lyrics: lyrics, index: 211);
    await tester.pumpAndSettle();
    final last = tester.getRect(find.text('$words 211'));
    expect(last.top, closeTo(math.max(84.2, 239 - last.height), .1));
  });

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
