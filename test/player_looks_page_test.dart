import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/models/player_look_ready.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/player_look_provider.dart';
import 'package:mornye/screens/player_look/player_looks_page.dart';
import 'package:mornye/services/look_pictures.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/player_volume_control.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _song = MediaItem(
  id: 'song',
  title: 'A song',
  artist: 'An artist',
  duration: Duration(minutes: 3),
);

void main() {
  late LookPictures pictures;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    pictures = LookPictures.instance;
    LookPictures.instance = LookPictures(
      directory: () async => Directory('no such directory'),
    );
  });
  tearDown(() => LookPictures.instance = pictures);

  Future<PlayerLooks Function()> open(
    WidgetTester tester, {
    Size size = const Size(412, 915),
    ThemeData? theme,
    double textScale = 1,
    TextDirection direction = TextDirection.ltr,
    Stream<MediaItem?>? song,
    bool still = true,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentMediaItemProvider.overrideWithBuild(
            (ref, notifier) => song ?? Stream.value(_song),
          ),
          playQueueProvider.overrideWith((ref) => Stream.value([_song])),
          playbackStateProvider.overrideWith((ref) => const Stream.empty()),
          systemVolumeProvider.overrideWith((ref) => Stream.value(.5)),
        ],
        child: MaterialApp(
          theme: theme ?? AppTheme.dark(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
              disableAnimations: still,
            ),
            child: Directionality(textDirection: direction, child: child!),
          ),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => openPlayerLooks(context),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.text('Open')),
    );
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    return () => container.read(playerLooksProvider);
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 120));
    }
  }

  Future<void> next(WidgetTester tester, [int times = 1]) async {
    for (var i = 0; i < times; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await settle(tester);
    }
  }

  testWidgets('chooses a player and closes', (tester) async {
    final looks = await open(tester);
    expect(find.text('Classic'), findsOneWidget);
    await next(tester, 4);
    expect(find.text('Record'), findsOneWidget);
    expect(looks().chosen, PlayerLook.classicId);
    await tester.tap(find.text('Use'));
    await settle(tester);
    expect(looks().chosen, 'record');
    expect(find.byType(PlayerLooksPage), findsNothing);
  });

  testWidgets('leaves everything as it was when closed', (tester) async {
    final looks = await open(tester);
    await next(tester, 2);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.byType(PlayerLooksPage), findsNothing);
    expect(looks(), const PlayerLooks());
  });

  testWidgets('a swipe goes one player on', (tester) async {
    await open(tester);
    await tester.drag(find.byType(PlayerLooksPage), const Offset(-190, 0));
    await settle(tester);
    expect(find.text('Turntable'), findsOneWidget);
  });

  testWidgets('a finger keeps its hold where the colors change', (
    tester,
  ) async {
    await open(tester);
    await next(tester, 4);
    for (final name in ['Window', 'Mixtape', 'Desk', 'Panel']) {
      final finger = await tester.startGesture(const Offset(330, 380));
      for (var x = 310.0; x >= 110; x -= 20) {
        await finger.moveTo(Offset(x, 380));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await finger.up();
      await settle(tester);
      expect(find.text(name), findsOneWidget);
    }
  });

  testWidgets('every quick press of an arrow key counts', (tester) async {
    final looks = await open(tester, still: false);
    for (var i = 0; i < 4; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 40));
    }
    // The key that takes it does not wait for the cards either.
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(tester);
    expect(looks().chosen, 'record');
  });

  testWidgets('a dark picture turns the light page around it dark', (
    tester,
  ) async {
    await tester.runAsync(() => LookPictures.instance.load('asset:rain'));
    await open(tester, theme: AppTheme.light());
    (Brightness, Color?) page() {
      final close = find.descendant(
        of: find.byTooltip('Close'),
        matching: find.byType(RichText),
      );
      return (
        Theme.of(tester.element(close)).brightness,
        tester.widget<RichText>(close).text.style?.color,
      );
    }

    Brightness? bar() => tester
        .widget<AnnotatedRegion<SystemUiOverlayStyle>>(
          find
              .descendant(
                of: find.byType(PlayerLooksPage),
                matching: find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
              )
              .first,
        )
        .value
        .statusBarIconBrightness;

    expect(page().$1, Brightness.light);
    expect(bar(), Brightness.dark);
    await next(tester, 5);
    expect(find.text('Window'), findsOneWidget);
    final (brightness, icon) = page();
    expect(brightness, Brightness.dark);
    expect(icon!.computeLuminance(), greaterThan(.4));
    expect(bar(), Brightness.light);
  });

  testWidgets('another song reaches the small players too', (tester) async {
    final songs = StreamController<MediaItem?>();
    addTearDown(songs.close);
    songs.add(_song);
    await open(tester, song: songs.stream, still: false);
    await tester.tap(find.text('Customize'));
    await settle(tester);
    expect(find.text('A song'), findsWidgets);
    songs.add(_song.copyWith(id: 'next', title: 'Another song'));
    await settle(tester);
    await settle(tester);
    expect(find.text('Another song'), findsWidgets);
    expect(find.text('A song'), findsNothing);
  });

  testWidgets('keeps a change as a copy, which can be undone and deleted', (
    tester,
  ) async {
    final looks = await open(tester);
    await next(tester);
    await tester.tap(find.text('Customize'));
    await settle(tester);
    await tester.ensureVisible(find.text('Buttons'));
    await tester.tap(find.text('Buttons'));
    await settle(tester);
    await tester.tap(find.text('Joined'));
    await settle(tester);
    expect(looks().own.single.buttons, LookButtons.joined);
    expect(looks().own.single.base, 'turntable');

    await tester.tap(find.byTooltip('Undo'));
    await settle(tester);
    expect(looks().own.single.buttons, isNot(LookButtons.joined));

    // Back leaves the editor first, then the page.
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.text('My Turntable'), findsOneWidget);
    await tester.tap(find.byTooltip('Delete'));
    await settle(tester);
    expect(looks().own, isEmpty);
    expect(find.text('Turntable'), findsOneWidget);
    await tester.tap(find.text('Undo').last);
    await settle(tester);
    expect(looks().own, hasLength(1));
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('moves a part on a phone', (tester) async {
    final looks = await open(tester);
    await next(tester);
    await tester.tap(find.text('Customize'));
    await settle(tester);
    await tester.tap(find.byTooltip('Move parts'));
    await settle(tester);
    const at = Offset(206, 300);
    final gesture = await tester.startGesture(at);
    await tester.pump(const Duration(milliseconds: 60));
    await gesture.moveBy(const Offset(30, 60));
    await tester.pump();
    await gesture.moveBy(const Offset(20, 60));
    await tester.pump();
    await gesture.up();
    await settle(tester);
    final look = looks().own.single;
    expect(look.layout, LookLayout.free);
    expect(look.page(LookForm.phone).items, isNotEmpty);
    // The other forms keep their own places.
    expect(look.page(LookForm.tablet).items, isEmpty);
  });

  for (final (name, size) in const [
    ('a small phone', Size(360, 640)),
    ('a phone on its side', Size(860, 390)),
    ('an upright tablet', Size(800, 1280)),
    ('a tablet', Size(1280, 800)),
    ('a wide window', Size(1920, 1000)),
  ]) {
    testWidgets('fits $name with large text', (tester) async {
      await open(
        tester,
        size: size,
        theme: AppTheme.light(),
        textScale: 1.5,
        direction: TextDirection.rtl,
      );
      expect(tester.takeException(), isNull);
      for (final look in readyPlayerLooks.skip(1)) {
        await next(tester);
        expect(tester.takeException(), isNull, reason: look.id);
      }
      // The one with the most options: a picture and free parts.
      while (find.text('Window').evaluate().isEmpty) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await settle(tester);
      }
      await tester.tap(find.text('Customize'));
      await settle(tester);
      expect(tester.takeException(), isNull);
      for (final tab in const [
        'Cover',
        'Pictures',
        'Title',
        'Timeline',
        'Buttons',
        'Parts',
        'Color',
      ]) {
        await tester.ensureVisible(find.text(tab).last);
        await tester.tap(find.text(tab).last);
        await settle(tester);
        expect(tester.takeException(), isNull, reason: tab);
      }
    });
  }
}
