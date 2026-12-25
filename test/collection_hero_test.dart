import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/collection_hero/album_carousel.dart';
import 'package:mornye/widgets/collection_hero/album_row.dart';
import 'package:mornye/widgets/collection_hero/collection_collage.dart';
import 'package:mornye/widgets/collection_hero/collection_hero.dart';
import 'package:mornye/widgets/collection_hero/cover_collage.dart';
import 'package:mornye/widgets/collection_hero/hero_buttons.dart';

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
