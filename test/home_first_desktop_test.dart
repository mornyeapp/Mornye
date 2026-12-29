import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/home_pin.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/providers/home_first_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/screens/home_first/desk/home_first_desk.dart';
import 'package:mornye/screens/home_first/home_first_flow.dart';
import 'package:mornye/screens/home_first/home_first_scope.dart';
import 'package:mornye/screens/home_first/home_first_view.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/motion/rolling_count_text.dart';

import 'support/desk_first_home.dart';

const _windows = [
  Size(1280, 800),
  Size(1600, 1000),
  Size(900, 640),
  Size(420, 720),
  Size(1000, 420),
];

const _start = 'Your music starts here';
final _page = find.byType(HomeFirstDesk);

/// The heading or the line under it reads [text].
Finder _says(String text) => find.descendant(
  of: _page,
  matching: find.byWidgetPredicate(
    (widget) => widget is RollingCountText && widget.data == text,
  ),
);

double _greeting(WidgetTester tester) =>
    tester.widget<AppSliverHeader>(find.byType(AppSliverHeader)).arrival.value;

HomeFirstContent _content(WidgetTester tester) =>
    tester.widget<HomeFirstDesk>(_page).content;

Future<TestGesture> _mouse(WidgetTester tester) async {
  final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await mouse.addPointer(location: Offset.zero);
  addTearDown(mouse.removePointer);
  return mouse;
}

void main() {
  late Directory folder;
  setUpAll(() => folder = Directory.systemTemp.createTempSync('music'));
  tearDownAll(() => folder.deleteSync(recursive: true));

  group('where it shows', () {
    testWidgets('a Material computer', (tester) async {
      final home = DeskFirstHome(tester);
      await home.open();
      await home.run(1);
      expect(_page, findsOneWidget);
      expect(find.byType(HomeFirstView), findsNothing);
      expect(_says(_start), findsOneWidget);
    });

    testWidgets('not in the Mornye style', (tester) async {
      final home = DeskFirstHome(tester);
      await home.open(mornye: true);
      await tester.pump(const Duration(seconds: 1));
      expect(_page, findsNothing);
    });

    testWidgets('a phone keeps its own', (tester) async {
      final home = DeskFirstHome(tester);
      await home.open(desktop: false, size: const Size(390, 844));
      await home.run(1);
      expect(_page, findsNothing);
      expect(find.byType(HomeFirstView), findsOneWidget);
    });

    testWidgets('not over pins, which only Home has', (tester) async {
      final home = DeskFirstHome(tester);
      await home.open(pins: const [HomePin.loved]);
      await home.run(1.5);
      expect(_page, findsNothing);
      expect(find.text('Loved'), findsOneWidget);
      expect(_greeting(tester), 1);
    });

    testWidgets('and makes room for a pin that comes later', (tester) async {
      final home = DeskFirstHome(tester);
      await home.open();
      await home.run(1.5);
      home.pin(HomePin.loved);
      await home.run(4);
      expect(_page, findsNothing);
      expect(find.text('Loved'), findsOneWidget);
      expect(_greeting(tester), 1);
    });

    testWidgets('not with songs in the Library', (tester) async {
      final home = DeskFirstHome(tester);
      await home.open(stored: 40);
      await home.run(1.5);
      expect(_page, findsNothing);
      expect(_greeting(tester), 1);
    });
  });

  testWidgets('an empty Home greets nobody', (tester) async {
    final semantics = tester.ensureSemantics();
    final home = DeskFirstHome(tester);
    await home.open();
    await home.run(2);
    expect(_greeting(tester), 0);
    final header = tester.widget<AppSliverHeader>(find.byType(AppSliverHeader));
    expect(find.semantics.byLabel(header.title), findsNothing);
    semantics.dispose();
  });

  group('the offers', () {
    testWidgets('are nine, one for each place', (tester) async {
      final home = DeskFirstHome(tester);
      await home.open();
      await home.run(1);
      expect(
        [for (final way in _content(tester).ways) way.label],
        [
          'Restore a backup',
          'Live radio',
          'Podcasts',
          'A playlist file (M3U, CSV)',
          'Songs on this computer',
          'Search, with an extension',
          'Audiobooks',
          'Songs on your server or NAS',
          'Songs on your other devices',
        ],
      );
    });

    testWidgets('hold a search only with an extension that can', (
      tester,
    ) async {
      final home = DeskFirstHome(tester);
      await home.open(searches: true);
      await home.run(1);
      expect(_content(tester).ways[5].label, 'Search for a song');
      expect(_content(tester).lead.label, 'Find a song');
      await home.press(LogicalKeyboardKey.enter);
      expect(home.tabs, [ShellTab.search]);
    });

    testWidgets('show quietly under the pointer, and open with a click', (
      tester,
    ) async {
      final home = DeskFirstHome(tester);
      await home.open();
      await home.run(1);
      final mouse = await _mouse(tester);
      await mouse.moveTo(home.place(8));
      await home.run(1);
      expect(home.places.quiet.value, closeTo(1, .02));
      expect(home.places.places[8].lit.value, closeTo(1, .02));
      expect(_says('Songs on your other devices'), findsOneWidget);
      await mouse.moveTo(home.place(1));
      await home.run(.5);
      expect(_says('Live radio'), findsOneWidget);
      await mouse.down(home.place(1));
      await mouse.up();
      await home.run(.3);
      expect(home.tabs, [ShellTab.radio]);
      await mouse.moveTo(const Offset(320, 60));
      await home.run(1);
      expect(home.places.quiet.value, closeTo(0, .02));
    });

    testWidgets('leave the room between the places to the page', (
      tester,
    ) async {
      final home = DeskFirstHome(tester);
      await home.open();
      await home.run(1);
      final between = Offset.lerp(home.place(0), home.place(4), .5)!;
      await tester.tapAt(between);
      await home.run(.3);
      expect(home.tabs, isEmpty);
    });

    testWidgets('follow the arrow keys, Enter and Escape', (tester) async {
      final home = DeskFirstHome(tester);
      await home.open();
      await home.run(2);
      final before = FocusManager.instance.primaryFocus;
      await home.press(LogicalKeyboardKey.arrowUp);
      await home.run(.1);
      expect(home.places.ringed?.index, 4);
      await home.press(LogicalKeyboardKey.arrowUp);
      await home.press(LogicalKeyboardKey.arrowUp);
      await home.run(.5);
      expect(home.places.ringed?.index, 1);
      expect(_says('Live radio'), findsOneWidget);
      // The focus of the page stays where it was.
      expect(FocusManager.instance.primaryFocus, before);
      await home.press(LogicalKeyboardKey.enter);
      expect(home.tabs, [ShellTab.radio]);
      await home.press(LogicalKeyboardKey.escape);
      await home.run(.5);
      expect(home.places.ringed, isNull);
    });

    testWidgets('are one stop of Tab', (tester) async {
      final home = DeskFirstHome(tester);
      await home.open();
      await home.run(1.5);
      var tabs = 0;
      while (home.places.ringed == null && tabs++ < 20) {
        await home.press(LogicalKeyboardKey.tab);
        await home.run(.1);
      }
      expect(home.places.ringed?.index, 4);
      await home.press(LogicalKeyboardKey.arrowUp);
      await home.press(LogicalKeyboardKey.space);
      await home.run(.1);
      expect(home.tabs, [ShellTab.radio]);
      expect(home.player.toggles, isEmpty);
      await home.press(LogicalKeyboardKey.tab);
      await home.run(.1);
      expect(home.places.ringed, isNull);
    });

    testWidgets('are said to a screen reader', (tester) async {
      final semantics = tester.ensureSemantics();
      final home = DeskFirstHome(tester);
      await home.open();
      await home.run(1);
      for (final way in _content(tester).ways) {
        expect(find.semantics.byLabel(way.label), findsAtLeast(1));
      }
      semantics.dispose();
    });
  });

  group('a folder', () {
    testWidgets('held over the window draws the places to it', (tester) async {
      final home = DeskFirstHome(tester);
      await home.open();
      await home.run(1.5);
      home.hold(home.place(3) - const Offset(300, 0));
      await home.run(.6);
      expect(_says('Drop it here'), findsOneWidget);
      expect(_says('It joins your Library'), findsOneWidget);
      expect(home.places.places[3].lit.value, closeTo(1, .05));
      // In place of the window's own picture.
      expect(find.byIcon(Icons.library_add_outlined), findsNothing);
      home.hold(null);
      await home.run(1);
      expect(_says(_start), findsOneWidget);
    });

    testWidgets('dropped anywhere joins, counts, plays and becomes Home', (
      tester,
    ) async {
      final home = DeskFirstHome(tester);
      await home.open();
      await home.run(1.5);
      await home.drop(const Offset(60, 600), folder.path);
      expect(home.library.added, [folder.path]);
      expect(home.library.scans, [folder.path]);
      home.scan(300, 1250, stored: 250);
      await home.run(.6);
      expect(_says('300 songs'), findsOneWidget);
      expect(find.text('Added 1 folders to your library'), findsNothing);
      final wave = tester.widget<AppProgressIndicator>(
        find.descendant(of: _page, matching: find.byType(AppProgressIndicator)),
      );
      expect(wave.value, closeTo(300 / 1250, .02));
      await home.run(2.5);
      expect(home.places.places.where((p) => p.art != null), hasLength(9));
      expect(_greeting(tester), 0);
      await home.press(LogicalKeyboardKey.enter);
      expect(home.player.shuffles, 1);
      home.scan(1250, 1250, stored: 1250, done: true);
      await home.run(.3);
      expect(_says('1,250 songs'), findsOneWidget);
      expect(_says('From your Music folder'), findsOneWidget);
      await home.run(6);
      expect(_page, findsNothing);
      expect(_greeting(tester), 1);
      expect(find.text('Quick play'), findsOneWidget);
    });

    testWidgets('with three songs looks finished', (tester) async {
      final home = DeskFirstHome(tester);
      await home.open();
      await home.run(1.5);
      await home.drop(const Offset(700, 300), folder.path);
      home.scan(3, 3, stored: 3, done: true);
      await home.run(1);
      expect(_says('3 songs'), findsOneWidget);
      await home.run(6);
      expect(_page, findsNothing);
      expect(find.text('Recently added'), findsOneWidget);
    });

    testWidgets('without songs says so, and the offers come back', (
      tester,
    ) async {
      final home = DeskFirstHome(tester);
      await home.open();
      await home.run(1.5);
      await home.drop(const Offset(700, 300), folder.path);
      home.scan(0, 0);
      await home.run(.5);
      home.scan(0, 0, done: true);
      await home.run(1);
      expect(_says('No songs in Music'), findsOneWidget);
      expect(_says(_start), findsOneWidget);
      expect(find.text('Add a folder'), findsOneWidget);
    });

    testWidgets('that cannot be read says so', (tester) async {
      final home = DeskFirstHome(tester);
      await home.open();
      await home.run(1.5);
      await home.drop(const Offset(700, 300), folder.path);
      home.library.put(
        LocalLibraryState(
          sources: const [
            LocalLibrarySource(
              id: 'folder',
              path: '/home/someone/Music',
              displayName: '/home/someone/Music',
              available: false,
            ),
          ],
        ),
      );
      await home.run(1);
      expect(_says("Couldn't scan your music folder"), findsOneWidget);
      expect(find.text('Add a folder'), findsOneWidget);
    });

    testWidgets('that is no folder gives the page back', (tester) async {
      final home = DeskFirstHome(tester);
      await home.open();
      await home.run(1.5);
      await home.drop(const Offset(700, 300), '${folder.path}/notes.txt');
      await home.run(1);
      expect(_says('It joins your Library'), findsNothing);
      expect(find.text('Add a folder'), findsOneWidget);
      expect(home.library.added, isEmpty);
    });
  });

  testWidgets('what plays first lands in a place', (tester) async {
    final home = DeskFirstHome(tester);
    await home.open();
    await home.run(1.5);
    home.play(0);
    await home.run(3);
    expect(home.places.places.where((p) => p.art != null), hasLength(1));
    expect(_says('Your first song'), findsOneWidget);
    expect(_says('Play 0 by Someone'), findsOneWidget);
  });

  testWidgets('the first run closes into the songs it brought', (tester) async {
    final home = DeskFirstHome(tester);
    await home.open(stored: 1250, run: HomeFirstRun.covered);
    await home.run(3);
    // Behind the last page of the first run it waits.
    expect(home.controller.stage, HomeFirstStage.places);
    expect(home.places.places.every((place) => place.art == null), isTrue);
    home.container.read(homeFirstRunProvider.notifier).open();
    await home.run(1);
    expect(_page, findsOneWidget);
    expect(_says('1,250 songs'), findsOneWidget);
    await home.run(7);
    expect(_page, findsNothing);
    expect(_greeting(tester), 1);
  });

  group('every window', () {
    for (final size in _windows) {
      for (final (name, locale, text, scale, direction) in [
        ('plain', 'en', 1.0, 1.0, null),
        ('German, large text', 'de', 1.5, 1.0, null),
        ('large interface', 'en', 1.0, 1.5, null),
        ('right to left', 'en', 1.0, 1.0, TextDirection.rtl),
      ]) {
        testWidgets('${size.width.round()} by ${size.height.round()}, $name', (
          tester,
        ) async {
          final home = DeskFirstHome(tester);
          await home.open(
            size: size,
            locale: Locale(locale),
            text: text,
            scale: scale,
            direction: direction,
            brightness: Brightness.light,
          );
          await home.run(2);
          expect(_page, findsOneWidget);
          // The words keep clear of the shapes and of the player.
          final words = tester.getRect(
            find.byKey(const ValueKey('home-first-pair')),
          );
          final player = tester.getRect(
            find.byKey(const ValueKey('desktop-player-island')),
          );
          if (scale == 1) expect(words.overlaps(player), isFalse);
          await home.drop(size.center(Offset.zero), folder.path);
          home.scan(300, 1250, stored: 250);
          await home.run(2);
          home.scan(1250, 1250, stored: 1250, done: true);
          await home.run(7);
          expect(_page, findsNothing);
        });
      }
    }

    testWidgets('changes at any moment', (tester) async {
      final home = DeskFirstHome(tester);
      await home.open();
      var turn = 0;
      Future<void> turns(int count) async {
        for (var i = 0; i < count; i++) {
          home.resize(_windows[turn++ % _windows.length]);
          await home.run(.1);
        }
      }

      await turns(12);
      home.hold(const Offset(300, 300));
      await turns(5);
      await home.drop(const Offset(300, 300), folder.path);
      home.scan(300, 1250, stored: 250);
      await turns(20);
      home.scan(1250, 1250, stored: 1250, done: true);
      await turns(70);
      expect(_page, findsNothing);
    });
  });

  testWidgets('without motion every state is there at once', (tester) async {
    final home = DeskFirstHome(tester);
    await home.open(still: true);
    await home.run(.2);
    expect(_says(_start), findsOneWidget);
    expect(home.places.places.every((place) => place.showsGlyph), isTrue);
    await home.drop(const Offset(700, 300), folder.path);
    home.scan(1250, 1250, stored: 1250, done: true);
    await home.run(4);
    expect(_page, findsNothing);
    expect(_greeting(tester), 1);
  });

  testWidgets('nothing moves at rest, or while another tab shows', (
    tester,
  ) async {
    final visible = ValueNotifier(true);
    addTearDown(visible.dispose);
    final home = DeskFirstHome(tester);
    await home.open(visible: visible);
    await home.run(1);
    // Between two offers the page stands still.
    var resting = 0;
    for (var i = 0; i < 90; i++) {
      await tester.pump(const Duration(microseconds: 33333));
      if (!tester.binding.hasScheduledFrame) resting++;
    }
    expect(resting, greaterThan(20));
    visible.value = false;
    await home.run(1);
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(home.controller.stage, HomeFirstStage.places);
  });
}
