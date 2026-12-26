import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/played_songs_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/listening_rewind/rewind_card.dart';
import 'package:mornye/screens/listening_rewind/rewind_covers.dart';
import 'package:mornye/screens/listening_rewind/rewind_route.dart';
import 'package:mornye/screens/listening_rewind/rewind_stage.dart';
import 'package:mornye/screens/listening_rewind_screen.dart';
import 'package:mornye/services/listening_rewind.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/animated_cover.dart';
import 'support/fixed_settings.dart';
import 'support/listening_year.dart';

Future<void> _pump(
  WidgetTester tester,
  Widget home, {
  ListeningRewindSpotlight? spotlight,
  List<ListeningRewindPeriod> periods = ListeningRewindPeriod.values,
  List<String> covers = const [],
  double width = 412,
  double text = 1,
  bool mornye = false,
  bool still = true,
  MaterialMotionTier tier = MaterialMotionTier.flagship,
  TextDirection? direction,
}) async {
  tester.view
    ..physicalSize = Size(width, 900)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(FixedSettingsNotifier.new),
        listeningRewindSpotlightProvider.overrideWith((ref) async => spotlight),
        listeningRewindPeriodsProvider.overrideWith((ref) async => periods),
        listeningRewindCoversProvider.overrideWith(
          (ref, period) async => covers,
        ),
        listeningRewindProvider.overrideWith(
          (ref, period) async => rewindOf(listeningYear(), period),
        ),
        shownSongsInLibraryProvider.overrideWith((ref, shown) async => []),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: still,
            textScaler: TextScaler.linear(text),
          ),
          child: MaterialMotionScope(
            tier: tier,
            child: Directionality(
              textDirection: direction ?? Directionality.of(context),
              child: child!,
            ),
          ),
        ),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topCenter,
            child: SingleChildScrollView(child: home),
          ),
        ),
      ),
    ),
  );
  for (var i = 0; i < 3; i++) {
    await tester.pump(const Duration(milliseconds: 10));
  }
}

List<RewindCard> _cards(WidgetTester tester) =>
    tester.widgetList<RewindCard>(find.byType(RewindCard)).toList();

const _ready = ['file:///rewind-a.png', 'file:///rewind-b.png'];

Future<void> _pictures(WidgetTester tester) async {
  final cache = PaintingBinding.instance.imageCache;
  final image = (await tester.runAsync(() => createTestImage()))!;
  addTearDown(image.dispose);
  for (final cover in _ready) {
    for (final width in [RewindCovers.small, RewindCovers.digit]) {
      final provider = coverImageProvider(cover, cacheWidth: width)!;
      final key = await provider.obtainKey(ImageConfiguration.empty);
      cache.putIfAbsent(
        key,
        () => OneFrameImageStreamCompleter(
          SynchronousFuture(ImageInfo(image: image.clone())),
        ),
      );
      addTearDown(() => cache.evict(key));
    }
  }
}

/// Repaint requests over one interval between automatic cover turns.
Future<int> _turns(WidgetTester tester) async {
  final stages = tester
      .widgetList<CustomPaint>(
        find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is RewindPainter,
        ),
      )
      .map((paint) => (paint.painter! as RewindPainter).stage)
      .toList();
  expect(stages, isNotEmpty);
  var count = 0;
  void tick() => count++;
  for (final stage in stages) {
    stage.addListener(tick);
  }
  await tester.pump(const Duration(milliseconds: 4400));
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  for (final stage in stages) {
    stage.removeListener(tick);
  }
  return count;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Rewind cards with no changing covers never turn', (
    tester,
  ) async {
    await _pump(tester, const ListeningRewindStrip(), still: false);
    final count = await _turns(tester);
    await tester.pumpWidget(const SizedBox());
    expect(count, 0);
  });

  testWidgets('a GIF leaves a resting Rewind card and its blur alone', (
    tester,
  ) async {
    final folder = Directory.systemTemp.createTempSync('rewind-cover');
    addTearDown(() => folder.deleteSync(recursive: true));
    final file = File('${folder.path}/cover.gif')
      ..writeAsBytesSync(base64Decode(animatedCoverGif));
    final cover = file.uri.toString();
    await _pump(
      tester,
      const Column(children: [ListeningRewindStrip(), SizedBox(height: 1500)]),
      periods: const [ListeningRewindPeriod.weeks],
      covers: [cover],
      tier: MaterialMotionTier.low,
      still: false,
    );
    final paint = tester.widget<CustomPaint>(
      find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is RewindPainter,
      ),
    );
    final stage = (paint.painter! as RewindPainter).stage;
    Future<void> frame() async {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 120));
    }

    for (var i = 0; i < 100 && stage.covers.of(cover) == null; i++) {
      await frame();
    }
    final poster = stage.covers.of(cover);
    final blur = stage.covers.blurred(cover);
    expect(poster, isNotNull);
    expect(blur, isNotNull);
    final scroll = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position;
    scroll.jumpTo(scroll.maxScrollExtent);
    await tester.pump();
    var paints = 0;
    stage.addListener(() => paints++);
    for (var i = 0; i < 8; i++) {
      await frame();
    }
    expect(paints, 0);
    expect(stage.covers.of(cover), same(poster));
    expect(stage.covers.blurred(cover), same(blur));
    await tester.pumpWidget(const SizedBox());
    expect(poster!.debugDisposed, isTrue);
    expect(blur!.debugDisposed, isTrue);
  });

  testWidgets('Rewind cards wait for a picture before rolling it in', (
    tester,
  ) async {
    await _pump(
      tester,
      const ListeningRewindStrip(),
      periods: const [ListeningRewindPeriod.weeks],
      covers: const ['missing-a', 'missing-b'],
      still: false,
    );
    final count = await _turns(tester);
    await tester.pumpWidget(const SizedBox());
    expect(count, 0);
  });

  testWidgets('one missing cover cannot stall later covers', (tester) async {
    await _pictures(tester);
    await _pump(
      tester,
      const ListeningRewindStrip(),
      periods: const [ListeningRewindPeriod.weeks],
      covers: [_ready.first, 'unavailable', _ready.last],
      still: false,
    );
    final first = await _turns(tester);
    final second = await _turns(tester);
    await tester.pumpWidget(const SizedBox());
    expect(first, greaterThan(0));
    expect(second, greaterThan(0));
  });

  testWidgets(
    'Rewind cards turn their covers only in sight on a capable tier',
    (tester) async {
      final tier = ValueNotifier(MaterialMotionTier.high);
      addTearDown(tier.dispose);
      await _pictures(tester);
      await _pump(
        tester,
        ValueListenableBuilder(
          valueListenable: tier,
          builder: (context, level, child) =>
              MaterialMotionScope(tier: level, child: child!),
          child: const Column(
            children: [ListeningRewindStrip(), SizedBox(height: 1500)],
          ),
        ),
        periods: const [ListeningRewindPeriod.weeks],
        covers: _ready,
        still: false,
      );
      final scroll = tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position;
      scroll.jumpTo(scroll.maxScrollExtent);
      await tester.pump();
      final hidden = await _turns(tester);
      scroll.jumpTo(0);
      await tester.pump();
      final shown = await _turns(tester);
      tier.value = MaterialMotionTier.low;
      await tester.pump();
      final low = await _turns(tester);
      await tester.pumpWidget(const SizedBox());
      expect([hidden, shown, low], [0, greaterThan(0), 0]);
    },
  );

  testWidgets('the Library shows the year in December and the last weeks in '
      'other months', (tester) async {
    await _pump(
      tester,
      const ListeningRewindBanner(),
      spotlight: ListeningRewindSpotlight.yearly,
    );
    expect(_cards(tester).single.form, RewindCardForm.big);
    expect(_cards(tester).single.period, ListeningRewindPeriod.year);
    expect(
      find.bySemanticsLabel(RegExp('^Your year in music is here')),
      findsOneWidget,
    );

    await tester.pumpWidget(const SizedBox());
    await _pump(
      tester,
      const ListeningRewindBanner(),
      spotlight: ListeningRewindSpotlight.monthly,
    );
    expect(_cards(tester).single.form, RewindCardForm.low);
    expect(_cards(tester).single.period, ListeningRewindPeriod.weeks);
    expect(find.bySemanticsLabel('Rewind, Last 4 weeks'), findsOneWidget);
  });

  testWidgets('no Rewind to offer takes no room', (tester) async {
    await _pump(tester, const ListeningRewindBanner());
    expect(_cards(tester), isEmpty);
    expect(tester.getSize(find.byType(ListeningRewindBanner)).height, 0);
  });

  testWidgets('a low tier opens the story without a full screen clip reveal', (
    tester,
  ) async {
    await _pump(
      tester,
      const ListeningRewindBanner(),
      still: false,
      tier: MaterialMotionTier.low,
      spotlight: ListeningRewindSpotlight.yearly,
    );
    await tester.tap(find.byType(RewindCard));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final story = find.byType(ListeningRewindScreen);
    final route = ModalRoute.of(tester.element(story))! as RewindRoute;
    // It slides in whole.
    expect(route.animation!.value, inExclusiveRange(0, 1));
    expect(route.entrance.value, 1);
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(route.animation!.isCompleted, isTrue);
    route.navigator!.pop();
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(story, findsNothing);
    expect(_cards(tester).single.form, RewindCardForm.slim);
  });

  testWidgets('a story once opened leaves a slim card for the rest of the '
      'year', (tester) async {
    await _pump(
      tester,
      const ListeningRewindBanner(),
      spotlight: ListeningRewindSpotlight.yearly,
    );
    final big = tester.getSize(find.byType(RewindCard)).height;
    await tester.tap(find.byType(RewindCard));
    await tester.pump();
    await tester.pump();
    expect(find.byType(ListeningRewindScreen), findsOneWidget);
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(ListeningRewindScreen), findsNothing);
    expect(_cards(tester).single.form, RewindCardForm.slim);
    expect(tester.getSize(find.byType(RewindCard)).height, lessThan(big * .6));
    expect(find.bySemanticsLabel(RegExp(r'Play it again$')), findsOneWidget);
    final kept = await SharedPreferences.getInstance();
    expect(kept.getInt('listening_rewind_watched_year'), DateTime.now().year);
  });

  testWidgets('a story opens out of its card and closes back into it', (
    tester,
  ) async {
    await _pump(
      tester,
      const ListeningRewindBanner(),
      spotlight: ListeningRewindSpotlight.monthly,
      still: false,
    );
    Future<void> run(double seconds) async {
      for (var i = 0; i < seconds * 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    await run(1.5);
    final card = tester.getRect(find.byType(RewindCard));
    await tester.tapAt(card.center);
    await run(.2);
    expect(find.byType(ListeningRewindScreen), findsOneWidget);
    await run(2);
    // Closing in the middle of the story leads to the same card.
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await run(2);
    expect(find.byType(ListeningRewindScreen), findsNothing);
    expect(tester.getRect(find.byType(RewindCard)), card);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the strip offers the periods that have a story', (tester) async {
    await _pump(
      tester,
      const ListeningRewindStrip(heading: Text('Rewind')),
      periods: const [],
    );
    expect(find.text('Rewind'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await _pump(
      tester,
      const ListeningRewindStrip(heading: Text('Rewind')),
      periods: const [ListeningRewindPeriod.weeks],
    );
    expect(find.text('Rewind'), findsOneWidget);
    expect(_cards(tester).single.form, RewindCardForm.low);

    await tester.pumpWidget(const SizedBox());
    await _pump(tester, const ListeningRewindStrip());
    expect(_cards(tester), hasLength(4));
    await tester.tap(find.bySemanticsLabel('Rewind, Last 3 months'));
    await tester.pump();
    await tester.pump();
    expect(
      tester
          .widget<ListeningRewindScreen>(find.byType(ListeningRewindScreen))
          .period,
      ListeningRewindPeriod.quarter,
    );
  });

  testWidgets('no line of a card lies on another once it wraps', (
    tester,
  ) async {
    for (final spotlight in ListeningRewindSpotlight.values) {
      for (final (width, text) in [
        (412.0, 1.0),
        (940.0, 1.0),
        (1100.0, 1.0),
        (1100.0, 1.4),
        (1440.0, 1.0),
      ]) {
        await _pump(
          tester,
          const ListeningRewindBanner(),
          spotlight: spotlight,
          width: width,
          text: text,
        );
        final lines = <Rect>[];
        expect(
          find
              .descendant(
                of: find.byType(RewindCard),
                matching: find.byType(CustomPaint),
              )
              .last,
          paints..everything((method, arguments) {
            // Digits and Play are drawn around a middle of their own.
            if (method == #drawParagraph && (arguments[1] as Offset).dx > 0) {
              final words = arguments[0] as ui.Paragraph;
              lines.add(
                (arguments[1] as Offset) &
                    Size(words.longestLine, words.height),
              );
            }
            return true;
          }),
        );
        expect(lines, isNotEmpty);
        for (final (i, line) in lines.indexed) {
          for (final other in lines.skip(i + 1)) {
            expect(
              line.overlaps(other),
              isFalse,
              reason: '$spotlight at $width, text $text: $line and $other',
            );
          }
        }
        await tester.pumpWidget(const SizedBox());
      }
    }
  });

  for (final mornye in [false, true]) {
    for (final width in [320.0, 412.0, 800.0, 1440.0]) {
      testWidgets('the cards fill $width points in a row, also with large text '
          '(Mornye: $mornye)', (tester) async {
        for (final direction in TextDirection.values) {
          await _pump(
            tester,
            const Column(
              children: [
                ListeningRewindBanner(
                  margin: EdgeInsets.symmetric(horizontal: 16),
                ),
                ListeningRewindStrip(
                  margin: EdgeInsets.symmetric(horizontal: 16),
                ),
              ],
            ),
            spotlight: ListeningRewindSpotlight.yearly,
            width: width,
            text: 1.6,
            mornye: mornye,
            direction: direction,
          );
          expect(tester.takeException(), isNull);
          final cards = [
            for (final card in find.byType(RewindCard).evaluate())
              tester.getRect(find.byWidget(card.widget)),
          ];
          expect((cards.first.left, cards.first.right), (16, width - 16));
          final tiles = cards.skip(1).toList()
            ..sort((a, b) => a.left.compareTo(b.left));
          expect(tiles.first.left, 16);
          expect(tiles.last.right, moreOrLessEquals(width - 16));
          expect({for (final tile in tiles) tile.top}, hasLength(1));
          for (var i = 1; i < tiles.length; i++) {
            expect(tiles[i].left, greaterThan(tiles[i - 1].right));
          }
          await tester.pumpWidget(const SizedBox());
        }
      });
    }
  }
}
