import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoButton, CupertinoIcons;
import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/played_songs_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/listening_rewind/calendar_pages.dart';
import 'package:mornye/screens/listening_rewind/opening_pages.dart';
import 'package:mornye/screens/listening_rewind/rewind_chrome.dart';
import 'package:mornye/screens/listening_rewind/rewind_page.dart';
import 'package:mornye/screens/listening_rewind_screen.dart';
import 'package:mornye/services/listening_rewind.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_action_button.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/desktop/desktop_window.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/tv_navigation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';
import 'support/listening_year.dart';
import 'support/painted_objects.dart';
import 'support/rewind_sounds.dart';
import 'support/tooltip_finder.dart';

const _phone = Size(412, 892);

class _Palette extends RewindCovers {
  CoverHue? ready;

  @override
  CoverHue? hueOf(String? uri) => ready;
}

class _MeasuredStage extends RewindStage {
  _MeasuredStage() : super(RewindCovers());

  int layouts = 0;
  int columns = 0;

  @override
  Rect get words {
    columns++;
    return super.words;
  }

  @override
  TextPainter layOut(
    String text, {
    required double size,
    required Color color,
    FontWeight weight = FontWeight.w600,
    double tracking = -.01,
    double? height,
    double maxWidth = double.infinity,
    int? maxLines = 1,
    TextAlign align = TextAlign.start,
    Paint? foreground,
  }) {
    layouts++;
    return super.layOut(
      text,
      size: size,
      color: color,
      weight: weight,
      tracking: tracking,
      height: height,
      maxWidth: maxWidth,
      maxLines: maxLines,
      align: align,
      foreground: foreground,
    );
  }
}

/// Keeps the texts that are drawn on it.
class _TextCanvas extends Fake implements Canvas {
  final texts = <({int rows, double height})>[];

  @override
  void drawParagraph(ui.Paragraph paragraph, Offset offset) =>
      texts.add((rows: paragraph.numberOfLines, height: paragraph.height));
}

RewindStage _storyStage(WidgetTester tester) {
  final paint = tester.widget<CustomPaint>(
    find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is RewindPainter,
    ),
  );
  return (paint.painter! as RewindPainter).stage;
}

Future<RewindTale> _yearOn(RewindStage stage) async {
  await initializeDateFormatting('en');
  return RewindTale(
    stage: stage,
    rewind: rewindOf(listeningYear(), ListeningRewindPeriod.year),
    period: ListeningRewindPeriod.year,
    l10n: await AppLocalizations.delegate.load(const Locale('en')),
    locale: 'en',
  );
}

/// How the fourteen pages of a full year begin, in their order.
const _year = [
  'Year-end Rewind',
  'Where your year began',
  'You listened for',
  'Month by month',
  'You found 4 new artists',
  'Artists on rotation',
  'Your top artist',
  'Always by your side',
  'Songs on repeat',
  'Your top song',
  "Couldn't stop playing",
  'The album you kept coming back to',
  'Thursday is your day',
  'That was your 2026',
];

Future<void> _open(
  WidgetTester tester, {
  ListeningRewind? rewind,
  List<String> covers = const [],
  ListeningRewindPeriod period = ListeningRewindPeriod.year,
  Size size = _phone,
  bool mornye = false,
  bool still = true,
  bool recording = true,
  double text = 1,
  TextDirection? direction,
  RewindSounds? sounds,
  bool Function(ListeningTrack track)? inLibrary,
  Widget Function(Widget child)? around,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final told = rewind ?? rewindOf(listeningYear(), period);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(
          () => FixedSettingsNotifier(
            AppSettings(listeningStatisticsEnabled: recording),
          ),
        ),
        listeningRewindProvider.overrideWith((ref, period) async => told),
        listeningRewindCoversProvider.overrideWith(
          (ref, period) async => covers,
        ),
        // With sounds, default to having every song of the year.
        shownSongsInLibraryProvider.overrideWith(
          (ref, shown) async => [
            if (sounds != null)
              for (final total in shown.totals)
                if (inLibrary?.call(total.track) ?? true)
                  (track: total.track, item: _owned(total.track)),
          ],
        ),
        if (sounds != null)
          musicPlayerRuntimeProvider.overrideWithValue(sounds.runtime()),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
        locale: const Locale('en'),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: still,
            textScaler: TextScaler.linear(text),
          ),
          child: Directionality(
            textDirection: direction ?? Directionality.of(context),
            child: around?.call(child!) ?? child!,
          ),
        ),
        home: ListeningRewindScreen(period: period),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

UnifiedLibraryItem _owned(ListeningTrack track) => UnifiedLibraryItem(
  id: track.key,
  trackName: track.title,
  artistName: track.artist,
  albumName: track.album,
  filePath: track.key,
  addedAt: DateTime(2026),
  source: LibraryItemSource.downloaded,
);

/// What a screen reader hears of the page that shows.
String _told(WidgetTester tester) => tester
    .widgetList<Semantics>(
      find.descendant(
        of: find.byType(ListeningRewindScreen),
        matching: find.byType(Semantics),
      ),
    )
    .map((widget) => widget.properties.label)
    .whereType<String>()
    .firstWhere((label) => label.startsWith('Slide '));

int _page(WidgetTester tester) => int.parse(_told(tester).split(' ')[1]);

/// Time in steps as short as a slow frame, which the story counts whole.
Future<void> _run(WidgetTester tester, double seconds) async {
  for (var i = 0; i < seconds * 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _next(WidgetTester tester, {bool back = false}) async {
  final story = tester.getRect(find.byType(ListeningRewindScreen));
  await tester.tapAt(
    Offset(back ? story.left + 40 : story.right - 40, story.center.dy),
  );
  await tester.pump();
}

Future<void> _toEnd(WidgetTester tester) async {
  for (var i = 0; i < 20 && find.text('Share').evaluate().isEmpty; i++) {
    await _next(tester);
  }
  expect(find.text('Share'), findsOneWidget);
}

/// Takes the shared file's path instead of the system's share sheet, and
/// fails with [error].
Completer<String> _shareTarget(WidgetTester tester, {Object? error}) {
  final folder = Directory.systemTemp.createTempSync('rewind-share-');
  addTearDown(() => folder.deleteSync(recursive: true));
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  const share = MethodChannel('dev.fluttercommunity.plus/share');
  final shared = Completer<String>();
  messenger
    ..setMockMethodCallHandler(paths, (_) async => folder.path)
    ..setMockMethodCallHandler(share, (call) async {
      shared.complete(
        ((call.arguments as Map)['paths'] as List).single as String,
      );
      if (error != null) throw error;
      return 'dev.fluttercommunity.plus/share/success';
    });
  addTearDown(() {
    messenger
      ..setMockMethodCallHandler(paths, null)
      ..setMockMethodCallHandler(share, null);
  });
  return shared;
}

Future<void> _choose(
  WidgetTester tester,
  String choice,
  Completer<String> shared,
) async {
  await tester.tap(find.text('Share'));
  await tester.pumpAndSettle();
  expect(find.byType(RewindShareCard), findsOneWidget);
  await tester.runAsync(() => tester.tap(find.text(choice)));
  await _waitForShare(tester, shared);
}

Future<void> _waitForShare(
  WidgetTester tester,
  Completer<String> shared,
) async {
  await tester.pump();
  for (var i = 0; i < 200 && !shared.isCompleted; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 10));
  }
  expect(shared.isCompleted, isTrue);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('the Rewind stage', () {
    test('picks up the cover hue after painting fallback tones', () async {
      final covers = _Palette();
      final stage = RewindStage(covers);
      addTearDown(covers.dispose);
      addTearDown(stage.dispose);
      final tale = await _yearOn(stage);
      const fallback = Color(0xFF6B52D6);
      final first = tale.hue('cover', fallback);
      final old = first.at(72, chroma: 46);
      expect(tale.hue('cover', fallback), same(first));
      expect(first.at(72, chroma: 46), same(old));
      covers.ready = const CoverHue(60, 45);
      final live = tale.hue('cover', fallback);
      expect(live.at(72, chroma: 46), isNot(old));
      expect(live.at(72, chroma: 4), isNot(live.at(72, chroma: 46)));
      expect(live.at(72, turn: 35), isNot(live.at(72)));
      expect(live.at(15), isNot(live.at(72)));
    });

    testWidgets('keeps the fitted minutes as the water moves', (tester) async {
      final stage = _MeasuredStage();
      addTearDown(stage.covers.dispose);
      addTearDown(stage.dispose);
      final minutes = MinutesPage(await _yearOn(stage));
      addTearDown(minutes.dispose);
      final brush = RewindBrush(TestRecordingCanvas(), stage);
      minutes.paint(brush, 4, 1);
      stage.layouts = 0;
      for (var i = 0; i < 6; i++) {
        stage.advance(.016);
        minutes.paint(brush, 4 + stage.now, 1);
      }
      expect(stage.layouts, 0);

      stage.layout(const Size(900, 420), EdgeInsets.zero);
      minutes.paint(brush, 5, 1);
      expect(stage.layouts, greaterThan(0));
      stage.layouts = 0;
      stage.setFonts(
        const TextStyle(),
        const TextStyle(fontFamilyFallback: ['Ahem']),
      );
      minutes.paint(brush, 5, 1);
      expect(stage.layouts, greaterThan(0));
    });

    testWidgets('lays out the year once and keeps its settled dots', (
      tester,
    ) async {
      final stage = _MeasuredStage();
      addTearDown(stage.covers.dispose);
      addTearDown(stage.dispose);
      final loyal = LoyalPage(await _yearOn(stage));
      addTearDown(loyal.dispose);
      final canvas = TestRecordingCanvas();
      final brush = RewindBrush(canvas, stage);
      loyal.paint(brush, 2, 1);
      int calls(Symbol method) => canvas.invocations
          .where((i) => i.invocation.memberName == method)
          .length;
      expect(calls(#drawCircle), 365);
      expect(stage.columns, lessThan(30));
      loyal.paint(brush, 4, 1);
      final seeds = loyal.seeds;
      Object? picture() => canvas.invocations
          .singleWhere((i) => i.invocation.memberName == #drawPicture)
          .invocation
          .positionalArguments
          .first;
      final dots = picture();
      canvas.invocations.clear();
      stage.columns = 0;
      loyal.paint(brush, 5, 1);
      expect(calls(#drawCircle), 0);
      expect(picture(), same(dots));
      expect(stage.columns, lessThan(30));
      canvas.invocations.clear();
      stage.rtl = true;
      loyal.paint(brush, 5, 1);
      expect(picture(), isNot(same(dots)));
      expect(loyal.seeds.first.dx, closeTo(stage.width - seeds.first.dx, .01));
    });

    testWidgets('lets an empty message rest without a story clock', (
      tester,
    ) async {
      await _open(
        tester,
        still: false,
        rewind: rewindOf([], ListeningRewindPeriod.year),
      );
      await _run(tester, 1);
      expect(find.textContaining('Not enough listening'), findsOneWidget);
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('a stationary number wakes once for a late cover', (
      tester,
    ) async {
      const lateCover = 'file:///rewind-delayed.png';
      final picture = Completer<ImageInfo>();
      final cache = PaintingBinding.instance.imageCache;
      final provider = coverImageProvider(
        lateCover,
        cacheWidth: RewindCovers.digit,
      )!;
      final key = await provider.obtainKey(ImageConfiguration.empty);
      cache.putIfAbsent(
        key,
        () => OneFrameImageStreamCompleter(picture.future),
      );
      addTearDown(() => cache.evict(key));
      await _open(
        tester,
        period: ListeningRewindPeriod.weeks,
        covers: const ['missing', 'unavailable', lateCover],
        still: false,
        around: (child) => MediaQuery(
          data: const MediaQueryData(size: _phone, accessibleNavigation: true),
          child: child,
        ),
      );
      final stage = _storyStage(tester);
      await _run(tester, 5);
      final waiting = stage.now;
      await _run(tester, 1);
      expect(stage.now, waiting);
      expect(tester.binding.hasScheduledFrame, isFalse);
      picture.complete(
        ImageInfo(image: (await tester.runAsync(() => createTestImage()))!),
      );
      await _run(tester, 3);
      expect(stage.now, greaterThan(waiting));
      final settled = stage.now;
      await _run(tester, 1);
      expect(stage.now, settled);
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(_page(tester), 1);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('keeps low motion on time and turns after a pause', (
      tester,
    ) async {
      final visible = ValueNotifier(true);
      addTearDown(visible.dispose);
      await _open(
        tester,
        still: false,
        around: (child) => MaterialMotionScope(
          tier: MaterialMotionTier.low,
          child: ValueListenableBuilder(
            valueListenable: visible,
            builder: (context, enabled, child) =>
                TickerMode(enabled: enabled, child: child!),
            child: child,
          ),
        ),
      );
      final stage = _storyStage(tester);
      await _run(tester, 3);
      final row = tester.renderObject(find.byType(RewindTopRow));
      final progress = tester.widget<RewindProgress>(
        find.byType(RewindProgress),
      );
      final before = progress.value.value;
      final painted = await paintedObjects(() => _run(tester, .5));
      expect(progress.value.value, greaterThan(before));
      expect(painted, isNot(contains(row)));
      expect(_page(tester), 1);
      visible.value = false;
      await tester.pump();
      final paused = stage.now;
      await _run(tester, 3);
      expect(stage.now, paused);
      visible.value = true;
      await tester.pump();
      await _run(tester, 1);
      expect(_page(tester), 1);
      await _run(tester, 2);
      expect(_page(tester), 2);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a reader takes over and reduced motion finishes a turn', (
      tester,
    ) async {
      final options = ValueNotifier((false, false));
      addTearDown(options.dispose);
      await _open(
        tester,
        still: false,
        around: (child) => ValueListenableBuilder(
          valueListenable: options,
          builder: (context, settings, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              accessibleNavigation: settings.$1,
              disableAnimations: settings.$2,
            ),
            child: child!,
          ),
          child: child,
        ),
      );
      await _run(tester, 3.2);
      options.value = (true, false);
      await _run(tester, 4);
      expect(_page(tester), 1);
      expect(
        tester.widget<RewindProgress>(find.byType(RewindProgress)).value.value,
        1,
      );
      await _next(tester);
      await tester.pump(const Duration(milliseconds: 40));
      options.value = (false, true);
      await tester.pump();
      final stage = _storyStage(tester);
      final paused = stage.now;
      expect(_page(tester), 2);
      await _run(tester, 1);
      expect(stage.now, paused);
      expect(tester.binding.hasScheduledFrame, isFalse);
      await _next(tester);
      expect(_page(tester), 3);
    });

    for (final (tier, mornye) in [
      for (final tier in MaterialMotionTier.values) (tier, false),
      (MaterialMotionTier.low, true),
    ]) {
      testWidgets(
        'keeps Share still when the last page settles on ${tier.name} '
        '(Mornye: $mornye)',
        (tester) async {
          await _open(
            tester,
            still: false,
            mornye: mornye,
            around: (child) => MaterialMotionScope(tier: tier, child: child),
          );
          await _toEnd(tester);
          await _run(tester, 4.3);
          expect(_page(tester), _year.length);
          final stage = _storyStage(tester);
          var paints = 0;
          stage.addListener(() => paints++);
          final built = await builtWidgets(() async {
            for (var i = 0; i < 24; i++) {
              await tester.pump(const Duration(milliseconds: 8));
            }
          });
          if (mornye || tier == MaterialMotionTier.flagship) {
            expect(paints, 24);
          } else if (tier == MaterialMotionTier.high) {
            expect(paints, inInclusiveRange(4, 7));
          } else {
            expect(paints, 0);
            expect(tester.binding.hasScheduledFrame, isFalse);
          }
          expect(built, isNot(contains(AnimatedBuilder)));
          expect(built, isNot(contains(ValueListenableBuilder<double>)));
          expect(find.text('Share').hitTestable(), findsOneWidget);
          await _next(tester, back: true);
          await _run(tester, 1.2);
          expect(_page(tester), _year.length - 1);
          await tester.pumpWidget(const SizedBox());
        },
      );
    }

    testWidgets('does not turn the story behind its share sheet', (
      tester,
    ) async {
      await _open(tester, still: false);
      await _toEnd(tester);
      await _run(tester, 4);
      final stage = _storyStage(tester);
      await tester.tap(find.text('Share'));
      await _run(tester, 1);
      expect(find.byType(RewindShareCard), findsOneWidget);
      final paused = stage.now;
      await _run(tester, 1);
      expect(stage.now, paused);
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await _run(tester, 1);
      expect(stage.now, greaterThan(paused));
      await tester.pumpWidget(const SizedBox());
    });
  });

  for (final mornye in [false, true]) {
    testWidgets('a year tells its pages in order, by hand only with reduced '
        'motion (Mornye: $mornye)', (tester) async {
      await _open(tester, mornye: mornye);
      for (final (i, begins) in _year.indexed) {
        expect(
          _told(tester),
          startsWith('Slide ${i + 1} of ${_year.length}. $begins'),
        );
        expect(tester.takeException(), isNull);
        if (i < _year.length - 1) await _next(tester);
      }
      // The last page stays, and the left third goes back.
      await _next(tester);
      expect(_page(tester), _year.length);
      await _next(tester, back: true);
      expect(_page(tester), _year.length - 1);

      // Nothing moves and nothing goes on by itself.
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pump(const Duration(minutes: 1));
      expect(_page(tester), _year.length - 1);
    });
  }

  group('a number that counts up', () {
    for (final (language, rtl, write) in [
      (
        'English',
        false,
        (int n) => 'You found $n new artist${n == 1 ? '' : 's'}',
      ),
      ('Chinese', false, (int n) => n == 1 ? '你发现了1位新艺术家' : '你发现了 $n 位新艺术家'),
      ('right to left', true, (int n) => 'وجدت $n من الفنانين الجدد'),
    ]) {
      test('keeps the title in its rows ($language)', () async {
        final font = File('assets/fonts/GoogleSansFlex.ttf').readAsBytesSync();
        await (FontLoader(
          'Rewind',
        )..addFont(Future.value(ByteData.sublistView(font)))).load();
        final stage = RewindStage(RewindCovers())
          ..rtl = rtl
          ..setFonts(
            const TextStyle(fontFamily: 'Rewind'),
            const TextStyle(fontFamily: 'Rewind'),
          );
        for (final width
            in language == 'Chinese' ? [220.0, 300.0] : [220.0, 364.0]) {
          for (final total in [678, 1111]) {
            var count = total;
            final words = RewindWords(stage, [
              RewindLine.headline(
                write(total),
                live: () => write(count),
                lines: 3,
              ),
            ], color: const Color(0xFF000000))..layout(width);
            ({int rows, double height}) drawn() {
              final canvas = _TextCanvas();
              words.paint(canvas, Offset.zero, 60);
              return canvas.texts.single;
            }

            final whole = drawn();
            expect(whole.rows, greaterThan(1));
            for (count = 1; count < total; count++) {
              expect(drawn(), whole, reason: '$count of $total at $width');
            }
            words.dispose();
          }
        }
        stage.dispose();
        stage.covers.dispose();
      });
    }
  });

  for (final (size, mornye) in [
    (_phone, false),
    (_phone, true),
    (const Size(1280, 800), false),
  ]) {
    testWidgets('going back, a page dissolves into what it came out of '
        '($size, Mornye: $mornye)', (tester) async {
      await _open(tester, size: size, mornye: mornye, still: false);
      await _run(tester, 1);
      Future<ByteData> picture() async => (await tester.runAsync(() async {
        final layer =
            tester.binding.renderViews.single.debugLayer! as OffsetLayer;
        final image = await layer.toImage(Offset.zero & size, pixelRatio: .1);
        final pixels = await image.toByteData();
        image.dispose();
        return pixels!;
      }))!;
      // The doors, the ranking of the artists and the ranking of the songs.
      for (final page in [4, 5, 8]) {
        while (_page(tester) < page + 2) {
          await _next(tester);
          await _run(tester, .8);
        }
        await _next(tester, back: true);
        await _run(tester, .3);
        var last = await picture();
        for (var frame = 0; frame < 30; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          final now = await picture();
          var changed = 0;
          for (var i = 0; i < now.lengthInBytes; i += 4) {
            var by = 0;
            for (var part = 0; part < 3; part++) {
              by += (now.getUint8(i + part) - last.getUint8(i + part)).abs();
            }
            if (by > 90) changed++;
          }
          expect(
            changed * 400 / now.lengthInBytes,
            lessThan(2),
            reason: 'percent of the window, page $page, frame $frame',
          );
          last = now;
        }
        await _run(tester, .2);
      }
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('a page names what its period holds', (tester) async {
    await _open(tester, period: ListeningRewindPeriod.weeks);
    // The pages about a whole year are not part of four weeks.
    expect(_told(tester), 'Slide 1 of 11. Rewind. Last 4 weeks');
    await _next(tester);
    expect(_told(tester), contains('16% more than the period before'));
    final told = <String>[];
    for (var i = 0; i < 9; i++) {
      await _next(tester);
      told.add(_told(tester));
    }
    expect(told.join(), isNot(contains('Month by month')));
    expect(told.join(), isNot(contains('Always by your side')));
    expect(told.last, contains("That's your Rewind"));
  });

  testWidgets('a page without anything to tell is left out', (tester) async {
    await _open(
      tester,
      rewind: rewindOf([
        listeningRow(DateTime(2026, 12, 20), 1, 30),
        listeningRow(DateTime(2026, 12, 21), 2, 20),
      ], ListeningRewindPeriod.weeks),
      period: ListeningRewindPeriod.weeks,
    );
    final told = <String>[];
    for (var i = 0; i < 12; i++) {
      told.add(_told(tester));
      await _next(tester);
      expect(tester.takeException(), isNull);
    }
    expect(told.join(), contains('Your top song'));
    // Two songs and two artists make no ranking.
    expect(told.join(), isNot(contains('Songs on repeat')));
    expect(told.join(), isNot(contains('Artists on rotation')));
  });

  testWidgets('a page goes on by itself, and holding stops its time', (
    tester,
  ) async {
    await _open(tester, still: false);
    await _run(tester, 3);
    expect(_page(tester), 1);

    final finger = await tester.startGesture(const Offset(300, 450));
    await _run(tester, 12);
    expect(_page(tester), 1);
    // A held page rests completely, and the row over it is away.
    expect(tester.binding.hasScheduledFrame, isFalse);
    await finger.up();
    await _run(tester, 1);
    expect(_page(tester), 1);
    await _run(tester, 5);
    expect(_page(tester), 2);

    // Time away, in one long frame, is not told time.
    await tester.pump(const Duration(minutes: 1));
    expect(_page(tester), 2);
    await _run(tester, 8);
    expect(_page(tester), 3);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a finger turns the page and lets it fall back', (tester) async {
    await _open(tester, still: false);
    await _run(tester, 1);
    var finger = await tester.startGesture(const Offset(380, 450));
    for (var i = 0; i < 6; i++) {
      await finger.moveBy(const Offset(-45, 0));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await finger.up();
    await _run(tester, 1);
    expect(_page(tester), 2);

    finger = await tester.startGesture(const Offset(380, 450));
    for (var i = 0; i < 4; i++) {
      await finger.moveBy(const Offset(-15, 0));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pump(const Duration(milliseconds: 300));
    await finger.up();
    await _run(tester, 1);
    expect(_page(tester), 2);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the last page keeps its buttons until it is turned', (
    tester,
  ) async {
    double seen() {
      final share = find.ancestor(
        of: find.text('Share'),
        matching: find.byType(Opacity),
      );
      return share.evaluate().isEmpty
          ? 0
          : tester.widget<Opacity>(share.first).opacity;
    }

    await _open(tester, still: false);
    await _toEnd(tester);
    await _run(tester, 4);
    expect(seen(), 1);

    // Let go before it had turned, the page goes on where it was.
    final finger = await tester.startGesture(const Offset(150, 450));
    for (var i = 0; i < 6; i++) {
      await finger.moveBy(const Offset(12, 0));
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pump(const Duration(milliseconds: 300));
    final dragged = seen();
    expect(dragged, inExclusiveRange(0, 1));
    await finger.up();
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(seen(), greaterThanOrEqualTo(dragged - .05));
    }
    expect(seen(), 1);

    await _next(tester, back: true);
    expect(seen(), greaterThan(.5));
    await _run(tester, 1);
    expect(find.text('Share'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Left and Right on a remote turn the pages', (tester) async {
    debugAndroidTvOverride = true;
    addTearDown(() => debugAndroidTvOverride = null);
    await _open(
      tester,
      size: const Size(960, 540),
      around: (child) => TvNavigation(child: child),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(_page(tester), 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(_page(tester), 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(_page(tester), 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('right to left, the left side and the left key go on', (
    tester,
  ) async {
    await _open(tester, direction: TextDirection.rtl);
    await _next(tester, back: true);
    expect(_page(tester), 2);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(_page(tester), 3);
    await _next(tester);
    expect(_page(tester), 2);
  });

  for (final (name, size, text) in [
    ('small phone', const Size(320, 568), 1.6),
    ('phone on its side', const Size(780, 360), 1.6),
    ('tablet', const Size(800, 1280), 1.0),
    ('wide window', const Size(1920, 1000), 1.0),
  ]) {
    for (final mornye in [false, true]) {
      testWidgets('long names fit every page of a $name while it moves '
          '(Mornye: $mornye)', (tester) async {
        final long = 'A very long name that cannot fit on one line ' * 3;
        final rows = [
          for (final row in listeningYear())
            {
              ...row,
              'title': '${row['title']} $long',
              'album': '${row['album']} $long',
            },
        ];
        await _open(
          tester,
          rewind: rewindOf(rows, ListeningRewindPeriod.year),
          size: size,
          mornye: mornye,
          still: false,
          text: text,
        );
        for (var page = 1; page < _year.length; page++) {
          await _next(tester);
          await _run(tester, .4);
          expect(tester.takeException(), isNull);
          await _run(tester, 1.6);
          expect(_page(tester), page + 1);
          expect(tester.takeException(), isNull);
        }
        await tester.pumpWidget(const SizedBox());
      });
    }
  }

  testWidgets('a phone ends on a wide Share in the page\'s own ink', (
    tester,
  ) async {
    await _open(tester);
    await _toEnd(tester);
    final share = find.ancestor(
      of: find.text('Share'),
      matching: find.byType(ExpressiveButton),
    );
    final style = tester.widget<ExpressiveButton>(share).style!;
    final page = tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor;
    expect(style.foregroundColor?.resolve({}), page);
    expect(style.backgroundColor?.resolve({}), isNot(page));
    expect(tester.getSize(share).height, greaterThanOrEqualTo(56));
    expect(tester.getSize(share).width, greaterThan(_phone.width * .8));
  });

  for (final (choice, fileName, size) in [
    ('Share summary card', 'mornye_rewind_card.png', const Size(1080, 1920)),
    ('Share this slide', 'mornye_rewind.png', _phone),
  ]) {
    testWidgets('$choice shares $fileName at $size', (tester) async {
      await _open(tester);
      final shared = _shareTarget(tester);
      await _toEnd(tester);
      await _choose(tester, choice, shared);
      final path = await shared.future;
      expect(path, endsWith(fileName));
      final image = await tester.runAsync(() async {
        final codec = await ui.instantiateImageCodec(
          await File(path).readAsBytes(),
        );
        return (await codec.getNextFrame()).image;
      });
      expect(Size(image!.width + .0, image.height + .0), size);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'a missing cover cannot block sharing or delay a different page',
    (tester) async {
      const cover = 'file:///rewind-unresponsive.png';
      final cache = PaintingBinding.instance.imageCache;
      final provider = coverImageProvider(
        cover,
        cacheWidth: RewindCovers.small,
      )!;
      final key = await provider.obtainKey(ImageConfiguration.empty);
      final picture = Completer<ImageInfo>();
      cache.putIfAbsent(
        key,
        () => OneFrameImageStreamCompleter(picture.future),
      );
      addTearDown(() => cache.evict(key));
      final pictures = RewindCovers();
      addTearDown(pictures.dispose);
      pictures.beginPaint();
      pictures.of(cover);
      pictures.endPaint();
      var done = false;
      unawaited(pictures.waitForPictures().then((_) => done = true));
      await tester.pump(const Duration(milliseconds: 500));
      expect(done, isFalse);
      await tester.pump(const Duration(milliseconds: 1200));
      expect(done, isTrue);
      pictures.beginPaint();
      pictures.endPaint();
      pictures.of(cover);
      await pictures.waitForPictures();
    },
  );

  testWidgets('a summary PNG waits for the actual song and artist cover', (
    tester,
  ) async {
    const cover = 'file:///rewind-late-share.png';
    final cache = PaintingBinding.instance.imageCache;
    final picture = Completer<ImageInfo>();
    final provider = coverImageProvider(cover, cacheWidth: RewindCovers.small)!;
    final key = await provider.obtainKey(ImageConfiguration.empty);
    cache.putIfAbsent(key, () => OneFrameImageStreamCompleter(picture.future));
    addTearDown(() => cache.evict(key));
    await _open(
      tester,
      rewind: rewindOf([
        ...listeningYear(covers: [cover]),
        for (var i = 20; i < 23; i++)
          listeningRow(
            listeningToday,
            i,
            1,
            artwork: 'file:///rewind-gone-$i.png',
          ),
      ], ListeningRewindPeriod.year),
    );
    final shared = _shareTarget(tester);
    await _toEnd(tester);
    await tester.tap(find.text('Share'));
    await tester.pumpAndSettle();
    await tester.runAsync(() => tester.tap(find.text('Share summary card')));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(shared.isCompleted, isFalse);

    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(const Color(0xFF12B85F), BlendMode.src);
    final drawn = recorder.endRecording();
    final image = (await tester.runAsync(() => drawn.toImage(4, 4)))!;
    drawn.dispose();
    picture.complete(ImageInfo(image: image));
    await _waitForShare(tester, shared);
    final path = await shared.future;
    final data = await tester.runAsync(() async {
      final codec = await ui.instantiateImageCodec(
        await File(path).readAsBytes(),
      );
      final png = (await codec.getNextFrame()).image;
      final pixels = await png.toByteData();
      png.dispose();
      codec.dispose();
      return pixels;
    });
    // Centers of the first artist shape and the first song's square.
    for (final (x, y) in [(79, 277), (67, 404)]) {
      expect(data!.getUint32((y * 3 * 1080 + x * 3) * 4), 0x12B85FFF);
    }
    // All four digits can use the remaining cover even when each was
    // assigned exactly one file and the other three could not load.
    for (var i = 0; i < 4; i++) {
      final start = 29 + i * 77;
      final colored = [
        for (var y = 60; y < 140; y += 4)
          for (var x = start; x < start + 68; x += 4)
            if (data!.getUint32((y * 3 * 1080 + x * 3) * 4) == 0x12B85FFF) x,
      ];
      expect(colored, isNotEmpty, reason: 'Digit $i lost its cover');
    }
  });

  testWidgets('a failed card share says so inside the sheet', (tester) async {
    await _open(tester);
    final shared = _shareTarget(
      tester,
      error: PlatformException(code: 'unavailable'),
    );
    await _toEnd(tester);
    await _choose(tester, 'Share summary card', shared);
    await tester.pump();
    expect(find.text('Could not share your Rewind'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.byType(RewindShareCard), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final mornye in [false, true]) {
    testWidgets('the summary card keeps its size with long names '
        '(Mornye: $mornye)', (tester) async {
      final long = 'A very long name that cannot fit on one line ' * 3;
      await tester.pumpWidget(
        MaterialApp(
          theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Center(
            child: FittedBox(
              child: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(2)),
                child: RewindShareCard(
                  rewind: rewindOf([
                    for (var i = 0; i < 6; i++)
                      {
                        ...listeningRow(DateTime(2026, 10, i + 1), i, 400000),
                        'title': '$long$i',
                        'artist': '$long$i',
                      },
                  ], ListeningRewindPeriod.year),
                  period: ListeningRewindPeriod.year,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.getSize(find.byType(RewindShareCard)), rewindShareCardSize);
      expect(tester.takeException(), isNull);
    });
  }

  for (final recording in [true, false]) {
    testWidgets('an empty period explains how to fill a Rewind '
        '(recording: $recording)', (tester) async {
      await _open(
        tester,
        rewind: ListeningRewind.compute(
          range: ListeningRewindRange.of(
            ListeningRewindPeriod.weeks,
            listeningToday,
          ),
          summary: const ListeningSummary(),
          previousMilliseconds: 0,
        ),
        recording: recording,
      );
      expect(find.textContaining('Not enough listening'), findsOneWidget);
      // Off, the message says so instead of asking for more listening.
      expect(
        find.textContaining('Record listening is off'),
        recording ? findsNothing : findsOneWidget,
      );
      expect(
        find.textContaining('Play some music'),
        recording ? findsOneWidget : findsNothing,
      );
      expect(findByTooltip('Close'), findsOneWidget);
    });
  }

  group('the music behind the pages', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    /// Real time for the players and their fades, and frames for the story.
    Future<void> hear(WidgetTester tester, bool Function() ready) async {
      for (var i = 0; i < 400 && !ready(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(ready(), isTrue);
    }

    String? caption() => find
        .textContaining(' · ')
        .evaluate()
        .map((element) => (element.widget as Text).data)
        .lastOrNull;

    for (final mornye in [false, true]) {
      testWidgets('is a song of the year, named until it is turned off '
          '(Mornye: $mornye)', (tester) async {
        final sounds = RewindSounds();
        final rewind = rewindOf(listeningYear(), ListeningRewindPeriod.year);
        final top = rewind.summary.tracks.first.track;
        await _open(tester, mornye: mornye, sounds: sounds);
        await hear(tester, () => sounds.playing.length == 1);
        // The page of the top song comes later and keeps it.
        expect(sounds.playing.single, isNot(top.key));

        while (!_told(tester).contains('Your top song')) {
          await _next(tester);
        }
        await hear(
          tester,
          () => sounds.playing.length == 1 && sounds.playing.single == top.key,
        );
        expect(caption(), '${top.title} · ${top.artist}');

        await tester.tap(findByTooltip('Turn music off'));
        await hear(tester, () => sounds.playing.isEmpty);
        await tester.pump(const Duration(seconds: 1));
        expect(caption(), isNull);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool('listening_rewind_music'), isFalse);

        // The next story remembers it.
        await tester.pumpWidget(const SizedBox());
        final later = RewindSounds();
        await _open(tester, mornye: mornye, sounds: later);
        await hear(
          tester,
          () => find.byType(AppIconButton).evaluate().length > 1,
        );
        expect(findByTooltip('Turn music on'), findsOneWidget);
        expect(later.playing, isEmpty);
        await tester.tap(findByTooltip('Turn music on'));
        await hear(tester, () => later.playing.length == 1);

        await tester.pumpWidget(const SizedBox());
        await hear(tester, () => later.voices.every((deck) => deck.disposed));
      });
    }

    testWidgets(
      'a missing top track keeps its ranking while another song plays',
      (tester) async {
        final sounds = RewindSounds();
        final rewind = rewindOf(listeningYear(), ListeningRewindPeriod.year);
        final top = rewind.summary.tracks.first.track;
        sounds.broken.add(top.key);
        await _open(tester, rewind: rewind, sounds: sounds);
        await hear(tester, () => sounds.playing.isNotEmpty);
        while (!_told(tester).contains('Your top song')) {
          await _next(tester);
        }
        await _run(tester, .25);
        await hear(tester, () => caption() != null);
        // The previous page can still be audible during the crossfade.
        await _run(tester, 1);
        await hear(tester, () => sounds.playing.length == 1);
        final heard = rewind.summary.tracks
            .singleWhere((song) => song.track.key == sounds.playing.single)
            .track;
        expect(heard.key, isNot(top.key));
        expect(caption(), '${heard.title} · ${heard.artist}');
        expect(_told(tester), contains(top.title));
        expect(rewind.summary.tracks.first.track.key, top.key);
        await tester.pumpWidget(const SizedBox());
        await hear(tester, () => sounds.voices.every((deck) => deck.disposed));
      },
    );

    for (final broken in [false, true]) {
      testWidgets(
        'searches past the highlights only when needed (broken: $broken)',
        (tester) async {
          final sounds = RewindSounds();
          final rewind = rewindOf([
            for (var i = 0; i < 183; i++)
              listeningRow(DateTime(2026), i, 200 - i)
                ..['artist'] = 'Artist $i'
                ..['album'] = 'Album $i',
          ], ListeningRewindPeriod.year);
          final checked = <String>[];
          final first = rewind.summary.tracks.first.track;
          final other = rewind.summary.tracks[125].track;
          if (broken) sounds.broken.add(first.key);
          await _open(
            tester,
            rewind: rewind,
            sounds: sounds,
            inLibrary: (track) {
              checked.add(track.key);
              return track.key == other.key || broken && track.key == first.key;
            },
          );
          await hear(tester, () => sounds.playing.isNotEmpty);
          expect(sounds.playing, [other.key]);
          expect(caption(), '${other.title} · ${other.artist}');
          expect(checked.toSet(), hasLength(checked.length));
          expect(
            checked,
            isNot(contains(rewind.summary.tracks.last.track.key)),
          );
          await tester.pumpWidget(const SizedBox());
          await hear(
            tester,
            () => sounds.voices.every((deck) => deck.disposed),
          );
        },
      );
    }

    testWidgets('has no button without a song in the Library', (tester) async {
      await _open(tester);
      await _run(tester, .5);
      expect(findByTooltip('Turn music on'), findsNothing);
      expect(findByTooltip('Turn music off'), findsNothing);
    });

    testWidgets('waits for the button with a screen reader', (tester) async {
      final sounds = RewindSounds();
      await _open(
        tester,
        sounds: sounds,
        around: (child) => MediaQuery(
          data: const MediaQueryData(size: _phone, accessibleNavigation: true),
          child: child,
        ),
      );
      await hear(
        tester,
        () => findByTooltip('Turn music on').evaluate().isNotEmpty,
      );
      await _run(tester, 1);
      expect(sounds.voices, isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('listening_rewind_music'), isNull);
    });

    testWidgets('leaves the bars where they are', (tester) async {
      await _open(tester);
      final quiet = tester.getRect(find.byType(RewindProgress));
      await tester.pumpWidget(const SizedBox());
      final sounds = RewindSounds();
      await _open(tester, sounds: sounds, text: 2);
      await hear(tester, () => caption() != null);
      final bars = tester.getRect(find.byType(RewindProgress));
      expect(bars.top, quiet.top);
      expect(bars.height, quiet.height);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await hear(tester, () => sounds.voices.every((deck) => deck.disposed));
    });
  });

  group('on a computer', () {
    setUp(() {
      debugDesktopPlatformOverride = true;
      debugDesktopTitleBarInContentOverride = true;
    });
    tearDown(() {
      debugDesktopPlatformOverride = null;
      debugDesktopTitleBarInContentOverride = null;
    });
    const window = Size(1400, 900);

    Finder glyph(IconData icon) => find.ancestor(
      of: find.byIcon(icon),
      matching: find.byType(CupertinoButton),
    );

    testWidgets('Mornye gives the story window chrome and side buttons', (
      tester,
    ) async {
      await _open(tester, size: window, mornye: true);
      // Close is a small glyph button after the window controls.
      final close = glyph(CupertinoIcons.xmark);
      expect(close, findsOneWidget);
      expect(tester.getSize(close), const Size.square(28));
      expect(
        tester.getTopLeft(close).dx,
        greaterThanOrEqualTo(desktopWindowControlsWidth),
      );
      expect(tester.getCenter(close).dy, desktopTitleBarHeight / 2);
      expect(find.byType(DesktopWindowDragArea), findsOneWidget);

      // Nothing leads back from the first page.
      final back = glyph(CupertinoIcons.chevron_left);
      final forward = glyph(CupertinoIcons.chevron_right);
      expect(back, findsNothing);
      await tester.tap(forward);
      await tester.pump();
      expect(_page(tester), 2);
      await tester.tap(back);
      await tester.pump();
      expect(_page(tester), 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(_page(tester), 2);
    });

    testWidgets('Material starts the story bars past the window controls', (
      tester,
    ) async {
      addTearDown(() => desktopWindowFullScreen.value = false);
      await _open(tester, size: window);
      final bars = find.byType(RewindProgress);
      expect(
        tester.getTopLeft(bars).dx,
        greaterThan(desktopWindowControlsWidth),
      );
      expect(find.byType(DesktopWindowDragArea), findsOneWidget);
      desktopWindowFullScreen.value = true;
      await tester.pump();
      expect(tester.getTopLeft(bars).dx, 16);
      expect(findByTooltip('Close').hitTestable(), findsOneWidget);
    });

    testWidgets('Mornye ends on capsules, Share and the card in the accent', (
      tester,
    ) async {
      await _open(tester, size: window, mornye: true);
      await _toEnd(tester);
      expect(glyph(CupertinoIcons.chevron_right), findsNothing);
      final share = find.widgetWithText(DesktopPushButton, 'Share');
      expect(tester.widget<DesktopPushButton>(share).accent, isTrue);
      expect(find.byType(AppActionButton), findsNothing);

      await tester.tap(share);
      await tester.pumpAndSettle();
      final card = find.widgetWithText(DesktopPushButton, 'Share summary card');
      final page = find.widgetWithText(DesktopPushButton, 'Share this slide');
      expect(tester.widget<DesktopPushButton>(card).accent, isTrue);
      expect(tester.widget<DesktopPushButton>(page).accent, isFalse);
      expect(tester.getCenter(card).dy, tester.getCenter(page).dy);
      expect(tester.getRect(page).right, lessThan(tester.getRect(card).left));
    });

    for (final mornye in const [false, true]) {
      testWidgets('an arrow without a page fades away (Mornye: $mornye)', (
        tester,
      ) async {
        await _open(tester, size: window, mornye: mornye, still: false);
        Finder side(bool back) => find.byWidgetPredicate(
          (widget) => widget is RewindSideButton && widget.back == back,
        );
        Finder arrow(bool back) => find.descendant(
          of: side(back),
          matching: find.byKey(const ValueKey('shown')),
        );
        expect(arrow(true), findsNothing);
        await tester.tap(arrow(false));
        await _run(tester, 1);
        await tester.tap(arrow(true));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        expect(arrow(true), findsOneWidget);
        await _run(tester, 1);
        expect(arrow(true), findsNothing);
        await tester.pumpWidget(const SizedBox());
      });
    }

    testWidgets('Material keeps its own row and a full Share', (tester) async {
      await _open(tester, size: window);
      expect(findByTooltip('Next'), findsOneWidget);
      await _toEnd(tester);
      expect(find.byType(DesktopPushButton), findsNothing);
      expect(find.widgetWithText(ExpressiveButton, 'Share'), findsOneWidget);
    });

    testWidgets('an empty Rewind says so in a short gray line', (tester) async {
      await _open(
        tester,
        size: window,
        mornye: true,
        rewind: rewindOf([], ListeningRewindPeriod.year),
      );
      final line = tester.widget<Text>(
        find.textContaining('Not enough listening'),
      );
      expect(line.style?.fontSize, 13);
      expect(line.style?.color?.a, lessThan(1));
      expect(glyph(CupertinoIcons.xmark), findsOneWidget);
    });
  });
}
