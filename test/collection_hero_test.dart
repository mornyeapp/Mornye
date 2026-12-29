import 'dart:math' as math;
import 'dart:ui' show PictureRecorder, lerpDouble;

import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/collection_hero/album_carousel.dart';
import 'package:mornye/widgets/collection_hero/album_row.dart';
import 'package:mornye/widgets/collection_hero/collection_collage.dart';
import 'package:mornye/widgets/collection_hero/collection_hero.dart';
import 'package:mornye/widgets/collection_hero/cover_collage.dart';
import 'package:mornye/widgets/collection_hero/hero_buttons.dart';
import 'package:mornye/widgets/collection_hero/hero_shapes.dart';
import 'package:mornye/widgets/collection_hero/hero_sliver.dart';
import 'package:mornye/widgets/decorative_phase.dart';
import 'package:mornye/widgets/soft_cover_path.dart';

const _cover = Key('cover');

Widget _app(Widget home, {bool reduceMotion = false, TextDirection? text}) =>
    MaterialApp(
      theme: AppTheme.dark(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
        child: Directionality(
          textDirection: text ?? TextDirection.ltr,
          child: child!,
        ),
      ),
      home: Scaffold(body: home),
    );

void _phone(WidgetTester tester, [Size size = const Size(412, 892)]) {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1
    ..padding = const FakeViewPadding(top: 40);
  addTearDown(tester.view.reset);
}

void main() {
  group('cover outlines', () {
    for (final side in [32.0, 2048.0]) {
      test('keeps the corners, button and soft outline at $side', () {
        final half = side / 2;
        final center = Offset(half, half);
        final plain = heroOutline(center: center, half: half, bottom: half);
        expect(plain.getBounds(), Rect.fromLTRB(0, 0, side, side));
        expect(plain.contains(Offset(side * .02, side * .02)), isTrue);
        expect(plain.contains(Offset(side * .02, side * .98)), isFalse);

        // A cut at the top straddles the first and last samples.
        for (final edge in [Offset(half, 0), Offset(half, side)]) {
          final bite = heroOutline(
            center: center,
            half: half,
            biteCenter: edge,
            biteRadius: side / 8,
          );
          final inside = Offset.lerp(edge, center, .1)!;
          expect(bite.contains(inside.translate(side * .04, 0)), isFalse);
          expect(bite.contains(inside.translate(-side * .04, 0)), isFalse);
          expect(bite.contains(Offset.lerp(edge, center, .3)!), isTrue);
        }

        const outline = SoftShape.cookie9;
        final soft = softCoverPath(side, 12, outline, 1);
        final scaled = softPath([
          for (final radius in outline.radii) radius * half,
        ]).shift(center);
        for (var x = .5; x < 32; x++) {
          for (var y = .5; y < 32; y++) {
            final point = Offset(x, y) * (side / 32);
            expect(soft.contains(point), scaled.contains(point));
          }
        }
      });
    }

    test('the points left out do not show', () async {
      const side = 206.0;
      const scale = 3.0;
      Future<Uint8List> paint(double tolerance, int step) async {
        final along = step / 10;
        final recorder = PictureRecorder();
        final half = lerpDouble(side / 2, 22, along)!;
        Canvas(recorder)
          ..scale(scale)
          ..clipPath(
            heroOutline(
              center: const Offset(side / 2 + 2.3, side / 2 + 1.7),
              half: half,
              top: step == 0 ? 0 : 12,
              bottom: half * .27,
              melt: ((along - .5) * 2).clamp(0, 1),
              shape: SoftShape.cookie9.radii,
              turn: along * 1.4,
              biteCenter: Offset(side * (.84 + along * .2), side * .95),
              biteRadius: 34,
              tolerance: tolerance,
            ),
          )
          ..drawPaint(Paint()..color = const Color(0xffffffff));
        const pixels = 640;
        final image = await recorder.endRecording().toImage(pixels, pixels);
        final bytes = await image.toByteData();
        image.dispose();
        return bytes!.buffer.asUint8List();
      }

      // From .5 on it melts, with every point.
      for (var step = 0; step <= 5; step++) {
        final all = await paint(0, step);
        final fewer = await paint(.002, step);
        var worst = 0;
        for (var i = 3; i < all.length; i += 4) {
          worst = math.max(worst, (all[i] - fewer[i]).abs());
        }
        expect(worst, lessThanOrEqualTo(6), reason: 'step $step');
      }
    });

    test('a square with straight edges needs few points', () {
      final square = [
        for (var i = 0; i < 360; i++)
          100 /
              math.max(
                math.sin(i * math.pi / 180).abs(),
                math.cos(i * math.pi / 180).abs(),
              ),
      ];
      expect(outlineCorners(square, .002).length, lessThan(8));
    });
  });

  testWidgets('the play disc turns only when visible with enough motion', (
    tester,
  ) async {
    addTearDown(DecorativePhase.debugResetClock);
    var taps = 0;
    Future<void> show(
      MaterialMotionTier tier, {
      bool visible = true,
      bool reduce = false,
    }) => tester.pumpWidget(
      _app(
        TickerMode(
          enabled: visible,
          child: MaterialMotionScope(
            tier: tier,
            child: SizedBox.square(
              dimension: 64,
              child: HeroMainButton(
                icon: Icons.pause,
                label: 'Pause',
                onPressed: () => taps++,
                playing: true,
              ),
            ),
          ),
        ),
        reduceMotion: reduce,
      ),
    );

    await show(MaterialMotionTier.high);
    expect(DecorativePhase.debugClockRunning, isTrue);
    await show(MaterialMotionTier.mid);
    expect(DecorativePhase.debugClockRunning, isFalse);
    await show(MaterialMotionTier.low);
    await tester.tap(find.byType(HeroMainButton));
    expect(taps, 1);
    expect(DecorativePhase.debugClockRunning, isFalse);
    await show(MaterialMotionTier.flagship);
    expect(DecorativePhase.debugClockRunning, isTrue);
    await show(MaterialMotionTier.flagship, visible: false);
    expect(DecorativePhase.debugClockRunning, isFalse);
    await show(MaterialMotionTier.flagship, reduce: true);
    expect(DecorativePhase.debugClockRunning, isFalse);
  });

  group('the header', () {
    var plays = 0;
    late ScrollController scroll;

    Widget page({
      String title = 'Album',
      bool playing = false,
      HeroPictureKind kind = HeroPictureKind.cover,
      Widget meta = const Text('Details'),
      bool crowded = false,
    }) => CustomScrollView(
      controller: scroll,
      slivers: [
        AlbumDetailHeader(
          title: title,
          expandedHeight: 400,
          showTitleInAppBar: false,
          background: const SizedBox(),
          hero: kind,
          heroPicture: (_, _) =>
              const ColoredBox(key: _cover, color: Colors.red),
          subtitle: const Text('Artist'),
          meta: meta,
          actions: AlbumPlayActions(
            playLabel: playing ? 'Pause' : 'Play',
            shuffleTooltip: 'Shuffle',
            isPlaying: playing,
            onPlay: () => plays++,
            onShuffle: () {},
            onDownload: crowded ? () {} : null,
            onAddToPlaylist: crowded ? () {} : null,
          ),
          appBarActions: const [
            IconButton(icon: Icon(Icons.more_horiz), onPressed: null),
          ],
        ),
        CollectionSliver(
          listMargin: 0,
          sliver: SliverList.builder(
            itemCount: 60,
            itemBuilder: (_, index) =>
                SizedBox(height: 60, child: Text('Row $index')),
          ),
        ),
      ],
    );

    setUp(() {
      plays = 0;
      scroll = ScrollController();
    });
    tearDown(() => scroll.dispose());

    testWidgets('opens with the cover across the screen and Play in its '
        'corner, and takes both into the bar', (tester) async {
      _phone(tester);
      await tester.pumpWidget(_app(page()));
      await tester.pumpAndSettle();
      final cover = tester.getRect(find.byKey(_cover));
      expect(cover.left, 0);
      expect(cover.width, 412);
      final play = find.byType(HeroMainButton);
      final corner = tester.getRect(play);
      expect(corner.right, greaterThan(340));
      expect(corner.center.dy, closeTo(cover.bottom, 60));
      await tester.tap(play);
      expect(plays, 1);
      final title = tester.getRect(find.text('Album'));
      expect(title.top, greaterThan(cover.bottom - 20));

      scroll.jumpTo(700);
      await tester.pump();
      expect(tester.getRect(find.byKey(_cover)).width, closeTo(45, 1));
      final docked = tester.getRect(play);
      expect(docked.width, closeTo(46, 2));
      expect(docked.center.dy, closeTo(40 + kToolbarHeight / 2, 2));
      // The title is in the bar, between the cover and the button.
      final inBar = tester.getRect(find.text('Album'));
      expect(inBar.center.dy, closeTo(docked.center.dy, 3));
      expect(inBar.left, greaterThan(tester.getRect(find.byKey(_cover)).right));
      expect(inBar.right, lessThan(docked.left));
      await tester.tap(play);
      expect(plays, 2);

      scroll.jumpTo(0);
      await tester.pump();
      expect(tester.getRect(find.byKey(_cover)), cover);
      expect(tester.getRect(find.text('Album')), title);
      expect(tester.takeException(), isNull);
    });

    testWidgets('keeps its outline while the songs scroll under the bar', (
      tester,
    ) async {
      _phone(tester);
      await tester.pumpWidget(_app(page()));
      await tester.pumpAndSettle();
      final hero = tester.renderObject<RenderHeroSliver>(
        find.byWidgetPredicate((w) => w is HeroSliver),
      );
      final whole = hero.picturePath;
      scroll.jumpTo(700);
      await tester.pump();
      final docked = hero.picturePath;
      expect(docked, isNotNull);
      expect(docked, isNot(same(whole)));
      scroll.jumpTo(760);
      await tester.pump();
      expect(hero.picturePath, same(docked));
      scroll.jumpTo(300);
      await tester.pump();
      expect(hero.picturePath, isNot(same(docked)));
    });

    testWidgets('gives the clock back its color after a page that changed it', (
      tester,
    ) async {
      _phone(tester);
      SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.dark);
      await tester.pumpWidget(_app(page()));
      await tester.pumpAndSettle();
      Brightness? icons() => SystemChrome.latestStyle?.statusBarIconBrightness;
      expect(icons(), Brightness.light);

      // The same with the cover in the bar.
      scroll.jumpTo(700);
      SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.dark);
      await tester.pumpAndSettle();
      expect(icons(), Brightness.light);
    });

    testWidgets('leaves a title of several lines on the page and shows it in '
        'the bar on one', (tester) async {
      _phone(tester);
      const long = 'An Example Album With a Name That Needs Two Lines Here';
      await tester.pumpWidget(_app(page(title: long)));
      await tester.pumpAndSettle();
      expect(find.text(long).hitTestable(), findsOneWidget);
      scroll.jumpTo(700);
      await tester.pump();
      final inBar = [
        for (final element in find.text(long).evaluate())
          tester.getRect(find.byElementPredicate((e) => e == element)),
      ].where((rect) => rect.center.dy > 40 && rect.center.dy < 96);
      expect(inBar, hasLength(1));
      expect(inBar.single.height, lessThan(40));
      expect(tester.takeException(), isNull);
    });

    for (final text in TextDirection.values) {
      testWidgets('keeps a title that reaches the button clear of it '
          '(${text.name})', (tester) async {
        _phone(tester, const Size(360, 640));
        const wide = 'Ten Letter';
        await tester.pumpWidget(_app(page(title: wide), text: text));
        await tester.pumpAndSettle();
        final button = tester.getRect(find.byType(HeroMainButton));
        final title = tester.getRect(find.text(wide));
        expect(title.width, greaterThan(200));
        expect(title.overlaps(button), isFalse);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('mirrors for a right to left language', (tester) async {
      _phone(tester);
      await tester.pumpWidget(_app(page(), text: TextDirection.rtl));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byType(HeroMainButton)).left, lessThan(72));
      scroll.jumpTo(700);
      await tester.pump();
      expect(tester.getRect(find.byKey(_cover)).left, greaterThan(290));
      expect(tester.takeException(), isNull);
    });

    for (final (name, size) in [
      ('lying', const Size(892, 412)),
      ('short', const Size(360, 500)),
    ]) {
      testWidgets('keeps the smaller cover on a $name screen', (tester) async {
        _phone(tester, size);
        await tester.pumpWidget(_app(page()));
        await tester.pumpAndSettle();
        expect(find.byType(CollectionHero), findsNothing);
        expect(find.byType(HeroMainButton), findsNothing);
        expect(find.text('Play'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    for (final text in TextDirection.values) {
      testWidgets('a wide page keeps the cover and its buttons still beside '
          'the songs (${text.name})', (tester) async {
        _phone(tester, const Size(1280, 800));
        await tester.pumpWidget(_app(page(), text: text));
        await tester.pumpAndSettle();
        Rect at(Finder finder) {
          final rect = tester.getRect(finder);
          return text == TextDirection.ltr
              ? rect
              : Rect.fromLTRB(
                  1280 - rect.right,
                  rect.top,
                  1280 - rect.left,
                  rect.bottom,
                );
        }

        final cover = at(find.byKey(_cover));
        expect(cover.left, 24);
        expect(cover.top, 40 + kToolbarHeight + 8);
        expect(cover.width, 412);
        final play = at(find.byType(HeroMainButton));
        expect(cover.contains(play.center), isTrue);
        final title = at(find.text('Album').first);
        expect(title.left, closeTo(24, 1));
        expect(title.top, greaterThan(cover.bottom - 10));
        final songs = at(find.text('Row 0'));
        expect(songs.left, 24 + 412 + 48);
        expect(songs.top, lessThan(cover.top + 40));

        scroll.jumpTo(700);
        await tester.pump();
        expect(at(find.byKey(_cover)), cover);
        expect(at(find.byType(HeroMainButton)), play);
        expect(at(find.text('Album').first), title);
        await tester.tap(find.byType(HeroMainButton));
        expect(plays, 1);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('buttons that a narrow column has no room for grow narrower', (
      tester,
    ) async {
      _phone(tester, const Size(804, 600));
      await tester.pumpWidget(_app(page(crowded: true)));
      await tester.pumpAndSettle();
      final buttons = find.byType(HeroRowButton);
      expect(buttons, findsNWidgets(3));
      final last = tester.getRect(buttons.last);
      expect(last.width, inInclusiveRange(44, HeroRowButton.width - 1));
      expect(last.top, tester.getRect(buttons.first).top);
      expect(
        last.right,
        lessThan(tester.getRect(find.text('Row 0')).left - 16),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('an upright tablet stands the cover beside its title, over '
        'the songs', (tester) async {
      _phone(tester, const Size(800, 1280));
      await tester.pumpWidget(_app(page()));
      await tester.pumpAndSettle();
      final cover = tester.getRect(find.byKey(_cover));
      expect(cover.left, 28);
      expect(cover.width, closeTo(368, 1));
      final title = tester.getRect(find.text('Album').first);
      expect(title.left, greaterThan(cover.right));
      expect(title.bottom, lessThan(cover.bottom));
      expect(tester.getRect(find.text('Row 0')).top, greaterThan(cover.bottom));

      scroll.jumpTo(900);
      await tester.pump();
      final docked = tester.getRect(find.byKey(_cover));
      expect(docked.width, lessThan(60));
      expect(docked.center.dy, closeTo(40 + kToolbarHeight / 2, 2));
      await tester.tap(find.byType(HeroMainButton));
      expect(plays, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('details that ease to their size come to rest beside and over '
        'the buttons', (tester) async {
      for (final width in [700.0, 800.0, 900.0, 1100.0, 1280.0]) {
        _phone(tester, Size(width, 700));
        await tester.pumpWidget(
          _app(
            page(
              meta: const AnimatedSize(
                duration: Duration(milliseconds: 200),
                child: Text('24 songs of an album, 1 hour 32 minutes'),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        expect(tester.binding.hasScheduledFrame, isFalse, reason: '$width');
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'a line that would be cut beside the buttons stands over them',
      (tester) async {
        _phone(tester, const Size(800, 700));
        for (final (name, over) in [
          ('Mia', false),
          ('An Artist With a Name', true),
        ]) {
          await tester.pumpWidget(
            _app(
              page(
                meta: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final line = tester.getRect(find.text(name));
          final buttons = tester.getRect(find.byType(HeroRowButton).first);
          expect(line.bottom <= buttons.top, over, reason: name);
        }
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('turning a tablet keeps the page and where it was', (
      tester,
    ) async {
      _phone(tester, const Size(800, 1280));
      await tester.pumpWidget(_app(page()));
      await tester.pumpAndSettle();
      final row = tester.element(find.text('Row 0'));
      tester.view.physicalSize = const Size(1280, 800);
      await tester.pumpAndSettle();
      expect(tester.element(find.text('Row 0')), same(row));
      expect(tester.getRect(find.byKey(_cover)).width, 412);
      expect(tester.takeException(), isNull);
    });

    testWidgets('says Play and Pause to a screen reader', (tester) async {
      _phone(tester);
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_app(page(kind: HeroPictureKind.collage)));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Play'), findsOneWidget);
      // As every icon button of the app, by its tooltip.
      expect(tester.getSemantics(find.byTooltip('Shuffle')).tooltip, 'Shuffle');
      await tester.pumpWidget(_app(page(playing: true)));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.bySemanticsLabel('Pause'), findsOneWidget);
      handle.dispose();
    });
  });

  group('the collage', () {
    test('takes one song of each album, those with a cover first', () {
      final songs = [
        (album: 'A', cover: false),
        (album: 'A', cover: true),
        (album: 'B', cover: false),
        for (final album in ['C', 'D', 'E', 'F', 'G'])
          (album: album, cover: true),
      ];
      List<String> picks(List<({String album, bool cover})> songs) => [
        for (final song in collagePicks(
          songs,
          album: (song) => song.album,
          hasCover: (song) => song.cover,
        ))
          song.album,
      ];
      expect(picks(songs), ['A', 'C', 'D', 'E', 'F']);
      expect(picks(songs.take(3).toList()), ['A', 'B']);
    });

    Widget collage(List<String> names, {String? lead}) => Center(
      child: CoverCollage(
        size: 412,
        lead: lead,
        covers: [
          for (final name in names)
            CollageCover(
              name,
              (_, size) => ColoredBox(key: ValueKey(name), color: Colors.blue),
            ),
        ],
      ),
    );

    testWidgets('moving a collage piece leaves its unchanged clip alone', (
      tester,
    ) async {
      _phone(tester);
      const names = ['a', 'b', 'c', 'd', 'e'];
      await tester.pumpWidget(_app(collage(names)));
      CustomClipper<Path> outline(String name) => tester
          .widget<ClipPath>(
            find
                .ancestor(
                  of: find.byKey(ValueKey(name)),
                  matching: find.byType(ClipPath),
                )
                .first,
          )
          .clipper!;
      var moved = 0;
      var changed = 0;
      final b = outline('b');
      final c = outline('c');
      void move() => moved++;
      void change() => changed++;
      b.addListener(move);
      c.addListener(change);
      await tester.pumpWidget(_app(collage(names, lead: 'c')));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      b.removeListener(move);
      c.removeListener(change);
      expect(changed, greaterThan(0));
      expect(moved, 0);
    });

    testWidgets('a quieter collage settles with the right lead', (
      tester,
    ) async {
      _phone(tester);
      const names = ['a', 'b', 'c', 'd', 'e'];
      final shown = ValueNotifier((MaterialMotionTier.mid, 'a'));
      addTearDown(shown.dispose);
      await tester.pumpWidget(
        _app(
          ValueListenableBuilder(
            valueListenable: shown,
            builder: (_, value, _) => MaterialMotionScope(
              tier: value.$1,
              child: collage(names, lead: value.$2),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      double side(String name) =>
          tester.getRect(find.byKey(ValueKey(name))).width;
      final large = side('a');
      shown.value = (MaterialMotionTier.mid, 'c');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 32));
      expect(side('c'), lessThan(large));
      shown.value = (MaterialMotionTier.low, 'c');
      await tester.pump();
      expect(side('c'), closeTo(large, .1));
      shown.value = (MaterialMotionTier.low, 'b');
      await tester.pump();
      expect(side('b'), closeTo(large, .1));
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('leaves the corner of the button free in both reading '
        'directions', (tester) async {
      _phone(tester);
      const names = ['a', 'b', 'c', 'd', 'e'];
      for (final text in TextDirection.values) {
        await tester.pumpWidget(_app(collage(names), text: text));
        await tester.pump();
        final box = tester.getRect(find.byType(CoverCollage));
        final corner = text == TextDirection.ltr
            ? box.bottomRight.translate(-70, -70)
            : box.bottomLeft.translate(70, -70);
        for (final name in names) {
          final piece = tester.getRect(find.byKey(ValueKey(name)));
          expect(piece.contains(corner), isFalse, reason: '$name $text');
        }
      }
    });

    for (final reduceMotion in [false, true]) {
      testWidgets('gives the song that plays the large place (reduced motion: '
          '$reduceMotion)', (tester) async {
        _phone(tester);
        const names = ['a', 'b', 'c', 'd', 'e'];
        double side(String name) =>
            tester.getRect(find.byKey(ValueKey(name))).width;
        await tester.pumpWidget(
          _app(collage(names), reduceMotion: reduceMotion),
        );
        await tester.pump();
        final large = side('a');
        expect(large, greaterThan(side('c') * 1.8));

        await tester.pumpWidget(
          _app(collage(names, lead: 'c'), reduceMotion: reduceMotion),
        );
        await tester.pump();
        if (reduceMotion) expect(side('c'), closeTo(large, 1));
        for (var i = 0; i < 90; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(side('c'), closeTo(large, 1));
        expect(side('a'), lessThan(large / 1.8));
        expect(tester.takeException(), isNull);
      });
    }
  });

  testWidgets('scrolling an album row keeps the cover clips', (tester) async {
    _phone(tester, const Size(900, 700));
    await tester.pumpWidget(
      _app(
        AlbumRow(
          albums: [
            for (var i = 0; i < 20; i++)
              CarouselAlbum(
                id: 'album $i',
                title: 'Album $i',
                details: '',
                cover: (_, _) =>
                    ColoredBox(key: Key('cover $i'), color: Colors.teal),
                onOpen: () {},
              ),
          ],
        ),
      ),
    );
    final art = find.byKey(const Key('cover 0'));
    final start = tester.getCenter(art);
    final clipper = tester
        .widget<ClipPath>(
          find.ancestor(of: art, matching: find.byType(ClipPath)).first,
        )
        .clipper!;
    var changes = 0;
    void changed() => changes++;
    clipper.addListener(changed);
    await tester.sendEventToBinding(
      PointerScrollEvent(position: start, scrollDelta: const Offset(48, 0)),
    );
    await tester.pumpAndSettle();
    expect(tester.getCenter(art).dx, closeTo(start.dx - 48, .1));
    expect(changes, 0);
    await tester.tap(find.byKey(const Key('cover 1')));
    await tester.pumpAndSettle();
    expect(changes, greaterThan(0));
    expect(find.text('Album 1'), findsOneWidget);
    clipper.removeListener(changed);
  });

  for (final text in TextDirection.values) {
    testWidgets('a long album name at the end of a row leaves its year under '
        'the cover (${text.name})', (tester) async {
      _phone(tester, const Size(900, 700));
      await tester.pumpWidget(
        _app(
          text: text,
          ListView(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            children: [
              AlbumRow(
                albums: [
                  for (final (id, title) in [
                    ('a', 'A name far longer than the cover it stands under'),
                    ('b', 'Short'),
                  ])
                    CarouselAlbum(
                      id: id,
                      title: title,
                      details: '2026',
                      cover: (_, size) =>
                          ColoredBox(key: Key('art $id'), color: Colors.teal),
                      onOpen: () {},
                    ),
                ],
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      final cover = tester.getRect(find.byKey(const Key('art a')));
      final title = tester.getRect(find.textContaining('A name far longer'));
      expect(title.width, greaterThan(cover.width));
      expect(
        text == TextDirection.ltr ? title.left : title.right,
        text == TextDirection.ltr ? cover.left : cover.right,
      );
      expect(
        tester.getCenter(find.text('2026')).dx,
        moreOrLessEquals(cover.center.dx, epsilon: 1),
      );
    });
  }

  group('album controls during song selection', () {
    late List<String> calls;
    late List<CarouselAlbum> albums;
    final first = find.byKey(_cover);

    setUp(() {
      calls = [];
      albums = [
        for (var i = 0; i < 3; i++)
          CarouselAlbum(
            id: '$i',
            title: 'Album $i',
            details: i == 1 ? '' : '202$i',
            cover: (_, _) =>
                ColoredBox(key: i == 0 ? _cover : null, color: Colors.teal),
            onOpen: () => calls.add('open $i'),
            onMenu: (_) => calls.add('menu $i'),
          ),
      ];
    });

    Future<void> show(WidgetTester tester, {required bool enabled}) =>
        tester.pumpWidget(
          _app(
            ListView(
              children: [
                ArtistAlbumStrip(
                  enabled: enabled,
                  albums: albums,
                  onFront: (i) => calls.add('front $i'),
                ),
              ],
            ),
          ),
        );

    for (final (layout, size) in [
      ('row', const Size(900, 700)),
      ('carousel', const Size(412, 892)),
    ]) {
      testWidgets('the $layout drops a pending tap and hold', (tester) async {
        _phone(tester, size);
        await show(tester, enabled: true);
        final tap = await tester.startGesture(tester.getCenter(first));
        await show(tester, enabled: false);
        await tap.up();
        await tester.pumpAndSettle();

        await show(tester, enabled: true);
        final hold = await tester.startGesture(tester.getCenter(first));
        await show(tester, enabled: false);
        await show(tester, enabled: true);
        await tester.pump(const Duration(milliseconds: 600));
        await hold.up();
        expect(calls, isEmpty);

        await tester.tap(first);
        await tester.longPress(first);
        await tester.pumpAndSettle();
        expect(calls, ['open 0', 'menu 0']);
      });

      testWidgets('the $layout stops a drag already in progress', (
        tester,
      ) async {
        _phone(tester, size);
        await show(tester, enabled: true);
        final start = tester.getCenter(first);
        final drag = await tester.startGesture(start);
        await drag.moveBy(const Offset(-25, 0));
        await drag.moveBy(const Offset(-25, 0));
        await tester.pump();
        await show(tester, enabled: false);
        await drag.moveBy(const Offset(-115, 0));
        await drag.up();
        await tester.pumpAndSettle();
        expect(calls, isEmpty);
        expect(tester.getCenter(first).dx, closeTo(start.dx, 1));
      });
    }

    testWidgets('Enter only opens an album in an enabled row', (tester) async {
      _phone(tester, const Size(900, 700));
      await show(tester, enabled: true);
      final focus = Focus.of(tester.element(first));
      focus.requestFocus();
      await tester.pump();
      expect(focus.hasFocus, isTrue);
      await show(tester, enabled: false);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(calls, isEmpty);
      expect(focus.canRequestFocus, isFalse);
      await show(tester, enabled: true);
      Focus.of(tester.element(first)).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(calls, ['open 0']);
    });

    testWidgets('a disabled carousel has no screen reader actions', (
      tester,
    ) async {
      _phone(tester);
      await show(tester, enabled: false);
      expect(
        tester.getSemantics(find.bySemanticsLabel('Album 0')),
        isSemantics(
          isEnabled: false,
          hasTapAction: false,
          hasLongPressAction: false,
          hasIncreaseAction: false,
          hasDecreaseAction: false,
        ),
      );
      await show(tester, enabled: true);
      tester.semantics.increase(find.semantics.byLabel('Album 0'));
      await tester.pumpAndSettle();
      expect(calls, ['front 1']);
      // Albums without a year or song count can still turn both ways.
      expect(
        tester.getSemantics(find.bySemanticsLabel('Album 1')),
        isSemantics(hasIncreaseAction: true, hasDecreaseAction: true),
      );
    });
  });

  group('the album carousel', () {
    late List<String> opened;
    late List<int> fronts;

    Widget carousel({int count = 6}) => ListView(
      children: [
        AlbumCarousel(
          onFront: fronts.add,
          albums: [
            for (var i = 0; i < count; i++)
              CarouselAlbum(
                id: '$i',
                title: 'Album $i',
                details: '202$i',
                cover: (_, size) =>
                    ColoredBox(key: ValueKey('cover-$i'), color: Colors.teal),
                onOpen: () => opened.add('$i'),
              ),
          ],
        ),
      ],
    );

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 80; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    setUp(() {
      opened = [];
      fronts = [];
    });

    for (final (reduceMotion, text) in [
      (false, TextDirection.ltr),
      (true, TextDirection.ltr),
      (false, TextDirection.rtl),
    ]) {
      testWidgets('brings a tapped cover to the front and opens the one there '
          '(reduced motion: $reduceMotion, ${text.name})', (tester) async {
        _phone(tester);
        await tester.pumpWidget(
          _app(carousel(), reduceMotion: reduceMotion, text: text),
        );
        expect(find.text('Album 0'), findsOneWidget);
        final front = tester.getCenter(find.byKey(const ValueKey('cover-0')));
        expect(front.dx, closeTo(206, 1));

        final toNext = text == TextDirection.ltr ? 150.0 : -150.0;
        await tester.tapAt(front.translate(toNext, 0));
        if (reduceMotion) {
          await tester.pump();
        } else {
          await settle(tester);
        }
        expect(opened, isEmpty);
        expect(find.text('Album 1'), findsOneWidget);
        expect(find.text('Album 0'), findsNothing);
        await tester.tapAt(front);
        await tester.pump(const Duration(milliseconds: 400));
        expect(opened, ['1']);
        await settle(tester);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a lower tier keeps the chosen album and follows the finger', (
      tester,
    ) async {
      _phone(tester);
      Future<void> show(MaterialMotionTier tier) => tester.pumpWidget(
        _app(MaterialMotionScope(tier: tier, child: carousel())),
      );
      await show(MaterialMotionTier.high);
      final middle = tester.getCenter(find.byKey(const ValueKey('cover-0')));
      await tester.tapAt(middle.translate(150, 0));
      await tester.pump();
      await show(MaterialMotionTier.low);
      await tester.pump(const Duration(milliseconds: 16));
      expect(fronts, [1]);
      final next = find.byKey(const ValueKey('cover-1'));
      expect(tester.getCenter(next).dx, closeTo(middle.dx, 1));
      final drag = await tester.startGesture(middle);
      await drag.moveBy(const Offset(-30, 0));
      await drag.moveBy(const Offset(-95, 0));
      await tester.pump();
      expect(tester.getCenter(next).dx, lessThan(middle.dx - 60));
      await drag.up();
      await tester.pump();
      expect(find.text('Album 2'), findsOneWidget);
      expect(opened, isEmpty);
    });

    testWidgets('follows a drag and stops at the ends', (tester) async {
      _phone(tester);
      await tester.pumpWidget(_app(carousel()));
      final middle = tester.getCenter(find.byType(AlbumCarousel));
      await tester.timedDragFrom(
        middle,
        const Offset(-330, 0),
        // Slow enough to carry no momentum past the cover it stops at.
        const Duration(milliseconds: 2500),
      );
      await settle(tester);
      expect(fronts, [1, 2]);
      expect(find.text('Album 2'), findsOneWidget);

      await tester.flingFrom(middle, const Offset(-200, 0), 4000);
      await settle(tester);
      await tester.flingFrom(middle, const Offset(-200, 0), 4000);
      await settle(tester);
      expect(find.text('Album 5'), findsOneWidget);
      expect(opened, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('steps with a screen reader', (tester) async {
      _phone(tester);
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(_app(carousel(), reduceMotion: true));
      final node = tester.getSemantics(find.bySemanticsLabel('Album 0'));
      expect(node.value, '2020');
      expect(node.increasedValue, 'Album 1');
      tester.semantics.increase(find.semantics.byLabel('Album 0'));
      await tester.pump();
      expect(find.bySemanticsLabel('Album 1'), findsOneWidget);
      handle.dispose();
    });
  });
}
