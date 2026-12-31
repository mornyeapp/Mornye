import 'dart:async';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:audio_service/audio_service.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/look_clock.dart';
import 'package:mornye/models/lock_player_look.dart';
import 'package:mornye/models/look_kind.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/models/player_look_ready.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/player_look_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/now_playing_screen.dart';
import 'package:mornye/screens/player_look/app_look_picture.dart';
import 'package:mornye/screens/player_look/look_edit_layer.dart';
import 'package:mornye/screens/player_look/look_editor_chrome.dart';
import 'package:mornye/screens/player_look/player_looks_page.dart';
import 'package:mornye/services/look_pictures.dart';
import 'package:mornye/services/player_look_file.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_choice_chip.dart';
import 'package:mornye/widgets/desktop/desktop_now_playing.dart';
import 'package:mornye/widgets/lock_player/lock_player_stage.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/player_look/look_player.dart';
import 'package:mornye/widgets/player_look/look_preview.dart';
import 'package:mornye/widgets/player_volume_control.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';
import 'support/painted_objects.dart';

const _song = MediaItem(
  id: 'song',
  title: 'A song',
  artist: 'An artist',
  duration: Duration(minutes: 3),
);

class _Gallery extends LookPictures {
  _Gallery() : super(directory: () async => Directory('no such directory'));

  final requested = <String>{};

  @override
  Future<LookPicture?> load(String id) {
    requested.add(id);
    return super.load(id);
  }
}

class _Saver extends FilePickerPlatform {
  final saved = <String, Uint8List>{};

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    @Deprecated('Unused here') List<String>? allowedExtensions,
    dynamic Function(FilePickerStatus)? onFileSaving,
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    saved[fileName] = bytes;
    return Uri.file('/saved/$fileName');
  }
}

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
    LookKind kind = LookKind.player,
    AppSettings settings = const AppSettings(),
    bool fromPlayer = false,
    bool held = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(() => FixedSettingsNotifier(settings)),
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
              onPressed: () => openPlayerLooks(
                context,
                kind: kind,
                fromPlayer: fromPlayer,
                held: held,
              ),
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
    if (!fromPlayer) await tester.pump(const Duration(seconds: 1));
    return () => container.read(looksProviderOf(kind));
  }

  Future<void> settle(WidgetTester tester) async {
    // Motion leaves out its slow first frames, and the players beside the
    // middle one come a frame apart.
    for (var i = 0; i < 18; i++) {
      await tester.pump(const Duration(milliseconds: 90));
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

  for (final held in [false, true]) {
    testWidgets('from the player${held ? ' under a finger' : ''} its card '
        'only fades while it stands still', (tester) async {
      await open(tester, still: false, fromPlayer: true, held: held);
      final page = find.byType(AppLookPicture, skipOffstage: false).last;
      final start = held ? 412 * .95 : 412.0;
      double shown() => tester
          .widget<FadeTransition>(
            find
                .ancestor(
                  of: find.byType(PlayerLooksPage, skipOffstage: false),
                  matching: find.byType(FadeTransition, skipOffstage: false),
                )
                .first,
          )
          .opacity
          .value;
      final widths = <double>[];
      void look(double full) {
        final width = tester.getSize(page).width;
        widths.add(width);
        if (shown() < 1) expect(width, closeTo(full, .01));
      }

      expect(shown(), lessThan(1));
      for (var i = 0; i < 90; i++) {
        look(start);
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(widths.first, closeTo(start, .01));
      final rest = widths.last;
      expect(rest, lessThan(412 * .7));
      expect(shown(), 1);
      // No step is much longer than the one before it.
      for (var i = 2; i < widths.length; i++) {
        expect(
          (widths[i] - widths[i - 1]).abs(),
          lessThan((widths[i - 1] - widths[i - 2]).abs() + 9),
        );
      }

      await tester.tap(find.byTooltip('Close'));
      await tester.pump();
      widths.clear();
      while (find.byType(PlayerLooksPage).evaluate().isNotEmpty) {
        look(412);
        await tester.pump(const Duration(milliseconds: 16));
        expect(widths.length, lessThan(60));
      }
      expect(widths.first, closeTo(rest, .01));
      expect(widths.last, closeTo(412, .01));
    });
  }

  testWidgets('changing a player keeps the others and readies its choices', (
    tester,
  ) async {
    final looks = await open(tester, still: false);
    await settle(tester);
    final beside = find.byWidgetPredicate(
      (widget) => widget is LookPreview && widget.look.id == looks().all[1].id,
      skipOffstage: false,
    );
    final built = tester.element(beside);
    expect(tester.getRect(beside).left, lessThan(412));

    final choices = find.byType(LookOptionsSheet, skipOffstage: false);
    final button = tester.getCenter(find.text('Customize'));
    final left = await tester.startGesture(button);
    await tester.pump();
    expect(choices, findsOneWidget);
    await left.cancel();
    await tester.pump();
    expect(choices, findsNothing);

    // Out of sight under the finger, with nothing left to build on the way.
    final finger = await tester.startGesture(button);
    await tester.pump();
    final early = tester.element(choices);
    await finger.up();
    await tester.pump();
    expect(tester.element(choices), same(early));
    expect(find.byType(LookOptionsSheet), findsNothing);
    final sheet = tester.element(choices);
    await settle(tester);
    expect(find.byType(LookOptionsSheet), findsOneWidget);
    expect(tester.element(choices), same(sheet));
    // The other one waits, unseen.
    expect(beside.hitTestable(), findsNothing);
    expect(tester.element(beside), same(built));

    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(choices, findsNothing);
    expect(tester.element(beside), same(built));
    expect(tester.getRect(beside).left, lessThan(412));
  });

  testWidgets('Done goes from the editor straight to the player', (
    tester,
  ) async {
    final looks = await open(tester, still: false, fromPlayer: true);
    await settle(tester);
    await tester.tap(find.text('Customize'));
    await settle(tester);
    await tester.tap(find.text('Done'));
    await tester.pump();
    expect(looks().chosen, PlayerLook.classicId);
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      // The chooser does not flash by on the way.
      expect(find.text('Use'), findsNothing);
    }
    // Long before it fills the window, it is the page it leads to.
    final own = find.byType(AppLookPicture);
    expect(tester.getSize(own).width, lessThan(400));
    final shows = find.ancestor(of: own, matching: find.byType(Opacity));
    expect(tester.widget<Opacity>(shows.first).opacity, 1);
    await settle(tester);
    expect(find.byType(PlayerLooksPage), findsNothing);
    expect(tester.takeException(), isNull);
  });

  Finder card(Type page) => find.descendant(
    of: find.byType(AppLookPicture),
    matching: find.byType(page),
  );

  testWidgets('the classic card is the player as people set it up', (
    tester,
  ) async {
    await open(
      tester,
      settings: const AppSettings(playerShowLyricSnippet: true),
    );
    expect(card(NowPlayingScreen), findsOneWidget);
    final volume = find.descendant(
      of: find.byType(AppLookPicture),
      matching: find.byType(PlayerVolumeControl),
    );
    expect(volume, findsOneWidget);
    // Changed, it starts with the same parts.
    await tester.tap(find.text('Customize'));
    await settle(tester);
    final gone = find.ancestor(
      of: find.byType(AppLookPicture),
      matching: find.byType(Opacity),
    );
    expect(tester.widget<Opacity>(gone.first).opacity, 0);
    // The empty one beside it is drawn whole again on the way back.
    final own = find.byKey(const ValueKey('own'), skipOffstage: false);
    double shown(int i) => tester
        .widget<Opacity>(
          find
              .descendant(
                of: own.at(i),
                matching: find.byType(Opacity, skipOffstage: false),
                skipOffstage: false,
              )
              .first,
        )
        .opacity;
    expect([for (var i = 0; i < 2; i++) shown(i)], unorderedEquals([0, 1]));
    final parts = tester
        .widgetList<LookPlayer>(find.byType(LookPlayer))
        .first
        .look
        .page(LookForm.phone)
        .parts;
    expect(parts, containsAll([LookPart.volume, LookPart.lyricLine]));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the classic card leaves out what is turned off', (tester) async {
    await open(tester, settings: const AppSettings(playerShowVolume: false));
    expect(card(NowPlayingScreen), findsOneWidget);
    expect(card(PlayerVolumeControl), findsNothing);
  });

  testWidgets('the classic card of a computer is its own player', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    await open(tester, size: const Size(1440, 900));
    expect(card(DesktopNowPlaying), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets("the app's own lock screens are shown as they are set", (
    tester,
  ) async {
    await open(
      tester,
      kind: LookKind.lock,
      settings: const AppSettings(
        lockPlayer: LockPlayerLook(enabled: true, movingCovers: false),
      ),
    );
    final stages = tester.widgetList<LockPlayerStage>(card(LockPlayerStage));
    expect(stages, isNotEmpty);
    for (final stage in stages) {
      expect(stage.picture, isTrue);
      expect(stage.look.movingCovers, isFalse);
      expect(stage.state.song?.title, 'A song');
      // As it plays, also while nothing does.
      expect((stage.state.playing, stage.state.speed), (true, 0));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('a changed player goes back to how it came', (tester) async {
    final looks = await open(tester);
    await next(tester);
    await tester.tap(find.text('Customize'));
    await settle(tester);
    Finder reset() => find.ancestor(
      of: find.text('Reset to default'),
      matching: find.byType(ExpressiveButton),
    );
    bool ready() => tester.widget<ExpressiveButton>(reset()).onPressed != null;
    expect(ready(), isFalse);

    await tester.ensureVisible(find.text('Buttons'));
    await tester.tap(find.text('Buttons'));
    await settle(tester);
    final before = readyPlayerLooks.firstWhere(
      (look) => look.id == 'turntable',
    );
    await tester.tap(find.text('Joined'));
    await settle(tester);
    expect(ready(), isTrue);
    await tester.ensureVisible(reset());
    await tester.tap(reset());
    await settle(tester);
    expect(looks().own.single.buttons, before.buttons);
    expect(looks().own.single.base, 'turntable');
    expect(ready(), isFalse);

    // One undo brings the change back.
    await tester.tap(find.byTooltip('Undo'));
    await settle(tester);
    expect(looks().own.single.buttons, LookButtons.joined);

    // The same from the menu of the closed player.
    await tester.tap(find.text('Done'));
    await settle(tester);
    await tester.tap(find.text('Open'));
    await settle(tester);
    expect(find.text('My Turntable'), findsOneWidget);
    final menu = MaterialLocalizations.of(tester.element(find.text('Use')));
    await tester.tap(find.byTooltip(menu.moreButtonTooltip).hitTestable());
    await settle(tester);
    await tester.tap(find.text('Reset to default'));
    await settle(tester);
    expect(looks().own.single.buttons, before.buttons);
    expect(looks().look.id, looks().own.single.id);
    await tester.tap(find.text('Undo').last);
    await settle(tester);
    expect(looks().own.single.buttons, LookButtons.joined);
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('chooses and changes a lock screen', (tester) async {
    final looks = await open(tester, kind: LookKind.lock);
    expect(find.text('Lock screens'), findsOneWidget);
    expect(find.text('Clock'), findsOneWidget);
    await next(tester, 3);
    expect(find.text('Record'), findsOneWidget);

    await tester.tap(find.text('Customize'));
    await settle(tester);
    await tester.tap(find.text('Flip'));
    await settle(tester);
    expect(looks().own.single.clock!.face, LookFace.flip);
    // A flip clock has cards in place of what digits are filled with.
    expect(find.text('Song'), findsNothing);
    await tester.tap(find.text('Date'));
    await settle(tester);
    await tester.tap(find.text('Calendar'));
    await settle(tester);
    expect(looks().own.single.clock!.date, LookDate.sheet);

    await tester.tap(find.text('Done'));
    await settle(tester);
    expect(looks().look.base, 'record');
    expect(looks().look.clock!.face, LookFace.flip);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a computer has idle screens, without anything to press', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    await open(tester, size: const Size(1440, 900), kind: LookKind.lock);
    expect(find.text('Idle screens'), findsOneWidget);
    await tester.tap(find.text('Customize'));
    await settle(tester);
    expect(find.text('Clock'), findsWidgets);
    expect(find.text('Buttons'), findsNothing);
    expect(find.text('Unlock'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 12));
    debugDesktopPlatformOverride = null;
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

  for (final kind in LookKind.values) {
    Finder cardOf(String id) => find.byWidgetPredicate(
      (widget) => switch (widget) {
        LookPreview(:final look) ||
        AppLookPicture(:final look) => look.id == id,
        _ => false,
      },
    );
    Finder preview(int index) => cardOf(kind.ready[index].id);

    testWidgets(
      'the first move and a reversal keep the ${kind.name} card under the finger',
      (tester) async {
        await open(tester, still: false, kind: kind);
        await settle(tester);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await settle(tester);
        // The last tenth of a pixel takes a moment more.
        await settle(tester);
        final first = find.byIcon(Icons.add);
        final centre = tester.getCenter(first);
        final finger = await tester.startGesture(centre);
        for (final x in [-44, -58, -61, -37, -3, 12, 48, 33, 26, 0, -35]) {
          await finger.moveTo(centre + Offset(x.toDouble(), 0));
          await tester.pump(const Duration(microseconds: 8333));
          // The first card only stretches by one quarter beyond its edge.
          final moved = x > 0 ? x * .25 : x.toDouble();
          expect(tester.getCenter(first).dx - centre.dx, closeTo(moved, .1));
        }
        await finger.cancel();
        await settle(tester);
        expect(tester.getCenter(first).dx, closeTo(centre.dx, .1));
      },
    );

    testWidgets(
      'the ${kind.name} card stops on contact, before deciding on a swipe',
      (tester) async {
        await open(tester, still: false, kind: kind);
        await settle(tester);
        final first = preview(0);
        final centre = tester.getCenter(first);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 54));
        final caught = tester.getCenter(first);
        expect(caught.dx, lessThan(centre.dx - 1));
        final finger = await tester.startGesture(centre);
        await tester.pump(const Duration(milliseconds: 64));
        expect(tester.getCenter(first), caught);
        await finger.moveBy(const Offset(-30, 0));
        await tester.pump(const Duration(microseconds: 8333));
        expect(tester.getCenter(first).dx, closeTo(caught.dx - 30, .1));
        await finger.cancel();
        await settle(tester);
        expect(tester.getCenter(first).dx, closeTo(centre.dx, .1));
      },
    );

    testWidgets('cancelling a fast ${kind.name} flick discards its velocity', (
      tester,
    ) async {
      await open(tester, still: false, kind: kind);
      await settle(tester);
      final first = preview(0);
      final centre = tester.getCenter(first);
      final finger = await tester.startGesture(centre);
      for (var i = 1; i <= 5; i++) {
        await finger.moveBy(
          const Offset(-14, 0),
          timeStamp: Duration(milliseconds: 7 * i),
        );
        await tester.pump(const Duration(milliseconds: 7));
      }
      await finger.cancel(timeStamp: const Duration(milliseconds: 40));
      await settle(tester);
      expect(tester.getCenter(first).dx, closeTo(centre.dx, .1));
    });

    testWidgets(
      'changing the width of a ${kind.name} card keeps its picture painted',
      (tester) async {
        await open(tester, still: false, kind: kind);
        await settle(tester);
        // The cover fades in for longer, and its end paints the card once.
        await settle(tester);
        final first = preview(0);
        final centre = tester.getCenter(first);
        final scene = tester.renderObject(
          card(
            kind == LookKind.lock ? LockPlayerStage : NowPlayingScreen,
          ).first,
        );
        final finger = await tester.startGesture(centre);
        await finger.moveBy(const Offset(-28, 0));
        await tester.pump();
        final start = tester.getSize(first);
        final painted = await paintedObjects(() async {
          for (var i = 0; i < 10; i++) {
            await finger.moveBy(const Offset(-3, 0));
            await tester.pump(const Duration(microseconds: 8333));
          }
        });
        expect(tester.getSize(first).width, lessThan(start.width - 10));
        expect(painted.where((object) => object == scene).length, 0);
        await finger.cancel();
        await settle(tester);
      },
    );

    testWidgets(
      'iOS Reduce Motion settles ${kind.name} previews even mid-spring',
      (tester) async {
        final dispatcher = tester.platformDispatcher;
        addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
        await open(tester, still: false, kind: kind);
        await settle(tester);
        final centre = tester.getCenter(preview(0));
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 24));
        dispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(reduceMotion: true);
        await tester.pump();
        expect(tester.getCenter(preview(1)).dx, closeTo(centre.dx, .1));
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
        await tester.pump();
        expect(tester.getCenter(preview(0)).dx, closeTo(centre.dx, .1));
        await settle(tester);
      },
    );

    testWidgets('a cancelled ${kind.name} swipe recentres the closest card', (
      tester,
    ) async {
      final looks = await open(tester, still: false, kind: kind);
      await settle(tester);
      final card = cardOf(looks().all.first.id);
      final center = tester.getCenter(card);
      final finger = await tester.startGesture(center);
      await finger.moveBy(const Offset(-28, 0));
      await tester.pump(const Duration(milliseconds: 10));
      await finger.moveBy(const Offset(-46, 0));
      await tester.pump(const Duration(milliseconds: 10));
      expect(tester.getCenter(card).dx, lessThan(center.dx - 15));
      await finger.cancel();
      await settle(tester);
      expect(tester.getCenter(card).dx, closeTo(center.dx, .5));
      expect(looks().own, isEmpty);
      await next(tester);
      expect(tester.getCenter(card).dx, lessThan(center.dx - 90));
    });

    testWidgets('unrelated pictures leave ${kind.name} previews alone', (
      tester,
    ) async {
      await open(tester, kind: kind);
      await settle(tester);
      expect(find.byType(LookPartView, skipOffstage: false), findsWidgets);
      final store = LookPictures.instance;
      final rebuilt = await builtWidgets(() async {
        for (final id in ['asset:mug', 'asset:toy', 'asset:moon']) {
          expect(store.peek(id), isNull);
          await tester.runAsync(() => store.load(id));
          expect(store.peek(id), isNotNull);
          await tester.pump();
        }
      });
      expect(rebuilt.where((type) => type == LookPartView).length, 0);
    });

    testWidgets('browsing ${kind.name} cards keeps existing previews built', (
      tester,
    ) async {
      final looks = await open(tester, still: false, kind: kind);
      await settle(tester);
      // The first one rests once it has left the middle, its page as it was.
      final existing = {
        for (final type in [LookPreview, NowPlayingScreen])
          ...find.byType(type).evaluate(),
        if (kind == LookKind.lock) ...preview(1).evaluate(),
      };
      expect(existing.length, greaterThan(kind == LookKind.lock ? 0 : 1));
      final card = cardOf(looks().all.first.id);
      final center = tester.getCenter(card);
      var rebuilt = 0;
      final previous = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        previous?.call(element, builtOnce);
        if (existing.contains(element)) rebuilt++;
      };
      addTearDown(() => debugOnRebuildDirtyWidget = previous);
      final finger = await tester.startGesture(const Offset(330, 380));
      for (var i = 0; i < 24; i++) {
        await finger.moveBy(const Offset(-8, 0));
        await tester.pump(const Duration(microseconds: 8333));
      }
      await finger.up();
      await settle(tester);
      expect(tester.getCenter(card).dx, lessThan(center.dx - 90));
      // A lock screen that comes to the middle begins to move.
      expect(rebuilt, kind == LookKind.lock ? 1 : 0);
    });
  }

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

  testWidgets('a side card tap still chooses it after stopping the spring', (
    tester,
  ) async {
    final looks = await open(tester, still: false);
    await settle(tester);
    final next = find.byWidgetPredicate(
      (widget) => widget is LookPreview && widget.look.id == looks().all[1].id,
    );
    await tester.tapAt(tester.getCenter(next));
    await settle(tester);
    expect(find.text('Turntable'), findsOneWidget);
    expect(tester.getCenter(next).dx, closeTo(206, 0.1));
    expect(looks().chosen, PlayerLook.classicId);
    final route = ModalRoute.of(tester.element(next))!;
    await tester.tapAt(tester.getCenter(next));
    await tester.pump();
    expect(looks().chosen, 'turntable');
    expect(route.isCurrent, isFalse);
    expect(route.animation!.status, AnimationStatus.reverse);
    await settle(tester);
    expect(find.byType(PlayerLooksPage), findsNothing);
  });

  testWidgets(
    'Reduce Motion finishes leaving the editor and allows another visit',
    (tester) async {
      final dispatcher = tester.platformDispatcher;
      addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
      await open(tester, still: false);
      await settle(tester);
      await tester.tap(find.text('Customize'));
      await settle(tester);
      expect(find.byType(LookEditLayer), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 46));
      dispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(reduceMotion: true);
      await tester.pump();
      await tester.pump();
      expect(find.byType(LookEditLayer), findsNothing);
      expect(find.text('Customize').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Customize'));
      await tester.pump();
      expect(find.byType(LookEditLayer), findsOneWidget);
      await settle(tester);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('only the chosen tile needs the full picture', (tester) async {
    final gallery = _Gallery();
    LookPictures.instance = gallery;
    await open(tester);
    await settle(tester);
    await tester.tap(find.text('Customize'));
    await settle(tester);
    gallery.requested.clear();
    final tab = find.text('Pictures').last;
    await tester.ensureVisible(tab);
    await tester.tap(tab);
    await settle(tester);
    final tile = find.byKey(const ValueKey('asset:train'));
    expect(tile.hitTestable(), findsOneWidget);
    expect(gallery.requested, isEmpty);
    await tester.tap(tile);
    await settle(tester);
    expect(gallery.requested, {'asset:train'});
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

  for (final kind in LookKind.values) {
    final lock = kind == LookKind.lock;
    final fresh = lock ? 'New lock screen' : 'New player';
    final mine = lock ? 'My lock screen' : 'My player';

    testWidgets('starts a ${kind.name} from an empty page', (tester) async {
      final looks = await open(tester, kind: kind);
      final before = looks();
      Finder plus() => find.byIcon(Icons.add);
      expect(plus(), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await settle(tester);
      expect(find.text(fresh), findsOneWidget);
      expect(find.text('Use'), findsNothing);
      await tester.tap(find.text('Create'));
      await settle(tester);
      LookPlayer page() =>
          tester.widgetList<LookPlayer>(find.byType(LookPlayer)).last;
      expect(page().look.page(LookForm.phone).parts, {
        if (lock) LookPart.clock,
      });

      // Nothing was made yet, so there is nothing to use.
      await tester.tap(find.text('Done'));
      await settle(tester);
      expect(find.byType(PlayerLooksPage), findsOneWidget);
      expect(looks(), before);

      await tester.tap(find.text('Create'));
      await settle(tester);
      await tester.tap(find.widgetWithText(AppChoiceChip, 'Cover'));
      await settle(tester);
      // The look of a part brings that part with it.
      final tab = find.descendant(
        of: find.byType(SingleChildScrollView),
        matching: find.text('Title'),
      );
      await tester.ensureVisible(tab.first);
      await tester.tap(tab.first);
      await settle(tester);
      expect(find.text('Left').hitTestable(), findsNothing);
      await tester.tap(find.text('Light'));
      await settle(tester);
      expect(find.text('Left').hitTestable(), findsOneWidget);
      final own = looks().own.single;
      expect(own.base, PlayerLook.blankId);
      expect(own.page(LookForm.phone).parts, {
        if (lock) LookPart.clock,
        LookPart.cover,
        LookPart.title,
      });
      // Other windows get the usual parts until they are changed as well.
      expect(own.has(LookForm.computer, LookPart.timeline), isTrue);
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.text(mine), findsOneWidget);
      // It leaves room for the next one.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await settle(tester);
      expect(find.text(fresh), findsOneWidget);

      await next(tester);
      await tester.tap(find.text('Use'));
      await settle(tester);
      expect(looks().look.id, own.id);

      // Deleted, the usual one is back in use.
      await tester.tap(find.text('Open'));
      await settle(tester);
      final menu = MaterialLocalizations.of(tester.element(find.text('Use')));
      await tester.tap(find.byTooltip(menu.moreButtonTooltip).hitTestable());
      await settle(tester);
      await tester.tap(find.text('Delete'));
      await settle(tester);
      expect(looks().own, isEmpty);
      expect(looks().look, kind.ready.first);
      expect(find.text(lock ? 'Clock' : 'Classic'), findsOneWidget);
      expect(find.text('Use'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 10));
    });

    testWidgets(
      'opens an empty ${kind.name} page from its strip and the menu',
      (tester) async {
        final looks = await open(tester, kind: kind);
        await tester.tap(find.byIcon(Icons.add), warnIfMissed: false);
        await settle(tester);
        expect(find.text('Done').hitTestable(), findsOneWidget);
        expect(find.text(fresh), findsWidgets);
        await tester.binding.handlePopRoute();
        await settle(tester);

        await next(tester, 5);
        final menu = MaterialLocalizations.of(tester.element(find.text('Use')));
        await tester.tap(find.byTooltip(menu.moreButtonTooltip).hitTestable());
        await settle(tester);
        await tester.tap(find.text(fresh).last);
        await settle(tester);
        await tester.tap(find.widgetWithText(AppChoiceChip, 'Cover'));
        await settle(tester);
        expect(looks().own.single.fromBlank, isTrue);
        final reset = find.text('Reset to default');
        await tester.ensureVisible(reset);
        await tester.tap(reset);
        await settle(tester);
        expect(looks().own.single.pages, kind.blank(LookForm.phone).pages);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final kind in LookKind.values) {
    testWidgets('adding ${kind.name} parts beside the page keeps the choices '
        'where they are', (tester) async {
      final looks = await open(tester, size: const Size(1280, 800), kind: kind);
      await tester.tap(find.byIcon(Icons.add), warnIfMissed: false);
      await settle(tester);
      Finder chip(String part) => find.widgetWithText(AppChoiceChip, part);
      final last = chip('Next song');
      final before = tester.getTopLeft(last);
      for (final part in ['Cover', 'Title', 'Timeline', 'Shuffle']) {
        await tester.tap(chip(part));
        await settle(tester);
        expect(tester.getTopLeft(last), before, reason: part);
      }
      expect(
        looks().own.single.page(LookForm.tablet).parts,
        containsAll(const [
          LookPart.cover,
          LookPart.title,
          LookPart.timeline,
          LookPart.shuffle,
        ]),
      );
    });
  }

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
    final menu = MaterialLocalizations.of(tester.element(find.text('Use')));
    await tester.tap(find.byTooltip(menu.moreButtonTooltip).hitTestable());
    await settle(tester);
    await tester.tap(find.text('Delete'));
    await settle(tester);
    expect(looks().own, isEmpty);
    expect(find.text('Turntable'), findsOneWidget);
    await tester.tap(find.text('Undo').last);
    await settle(tester);
    expect(looks().own, hasLength(1));
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('saves a player with its name and its maker', (tester) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    final before = FilePickerPlatform.instance;
    final saver = FilePickerPlatform.instance = _Saver();
    addTearDown(() => FilePickerPlatform.instance = before);
    // With motion on, as the text fields are plain ones without it.
    final looks = await open(tester, size: const Size(1440, 900), still: false);
    // A ready player is everyone's already.
    await tester.tap(find.byTooltip('Share this player'), warnIfMissed: false);
    await settle(tester);
    expect(find.text('Made by'), findsNothing);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(PlayerLooksPage)),
    );
    final notifier = container.read(playerLooksProvider.notifier);
    final desk = readyPlayerLooks.firstWhere((look) => look.id == 'desk');
    notifier.keep(notifier.copyOf(desk));
    await settle(tester);
    while (find.text('My Desk').evaluate().isEmpty) {
      await next(tester);
    }
    await tester.tap(find.byTooltip('Share this player'));
    await settle(tester);
    expect(find.text('Name'), findsOneWidget);
    expect(find.text('Made by'), findsOneWidget);
    expect(find.textContaining('/${PlayerLook.mostName}'), findsNothing);
    final [name, by] = tester
        .widgetList<EditableText>(find.byType(EditableText))
        .toList();
    expect(name.controller.text, 'My Desk');
    final title = find.byType(EditableText).first;
    final maker = find.byType(EditableText).last;
    final picture = find.descendant(
      of: find.byType(AppAlertDialog),
      matching: find.byType(LookThumbnail),
    );
    final save = find.ancestor(
      of: find.text('Save'),
      matching: find.byType(AppDialogAction),
    );
    await tester.enterText(title, '   ');
    await tester.pump();
    expect(tester.widget<AppDialogAction>(save).onPressed, isNull);
    await tester.enterText(title, 'R');
    await tester.pump();
    expect(tester.widget<AppDialogAction>(save).onPressed, isNotNull);
    final shown = tester.widget<LookThumbnail>(picture);
    for (final next in ['Ra', 'Rain', 'Rainy desk']) {
      await tester.enterText(title, next);
      await tester.pump();
      expect(tester.widget<LookThumbnail>(picture), same(shown));
    }
    await tester.enterText(maker, 'Kim');
    expect(by.controller.text, 'Kim');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await settle(tester);

    expect(saver.saved.keys, ['Rainy desk.mornyeplayer']);
    expect(looks().own.single.name, 'Rainy desk');
    expect(find.text('Rainy desk'), findsOneWidget);
    expect(find.text('Made by you'), findsOneWidget);
    final about = ZipDecoder()
        .decodeBytes(saver.saved.values.single)
        .findFile('player.json')!;
    expect(String.fromCharCodes(about.content), contains('"by":"Kim"'));
  });

  testWidgets('shows a player out of a file, also over the one changed', (
    tester,
  ) async {
    final looks = await open(tester);
    final folder = Directory.systemTemp.createTempSync('looks_page');
    addTearDown(() => folder.deleteSync(recursive: true));
    Future<String> file(String base, String name) async {
      final look = readyPlayerLooks.firstWhere((look) => look.id == base);
      final file = File('${folder.path}/$name.mornyeplayer');
      file.writeAsBytesSync(
        await PlayerLookFile.write(
          look.copyWith(id: '$base-1', base: base),
          name: name,
          by: 'Kim',
        ),
      );
      return file.path;
    }

    Future<void> openFile(String path) async {
      final opener = tester.element(find.text('Open', skipOffstage: false));
      await tester.runAsync(() async {
        unawaited(
          openPlayerLookFile(
            opener,
            tester.element(find.byType(PlayerLooksPage)) as WidgetRef,
            path,
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await settle(tester);
    }

    await openFile(await tester.runAsync(() => file('desk', 'Rainy')) ?? '');
    expect(find.byType(PlayerLooksPage), findsOneWidget);
    expect(find.text('Rainy'), findsOneWidget);
    expect(find.text('Made by Kim'), findsOneWidget);

    await tester.tap(find.text('Customize'));
    await settle(tester);
    await openFile(await tester.runAsync(() => file('giant', 'Big')) ?? '');
    await settle(tester);
    expect(find.text('Big'), findsOneWidget);
    expect(looks().own.map((look) => look.name), ['Rainy', 'Big']);
    // Opening one does not take the place of the player in use.
    expect(looks().chosen, PlayerLook.classicId);
  });

  Future<PlayerLooks Function()> arrange(WidgetTester tester) async {
    final looks = await open(tester, still: false);
    await settle(tester);
    await next(tester);
    await tester.tap(find.text('Customize'));
    await settle(tester);
    await tester.tap(find.byTooltip('Move parts'));
    await settle(tester);
    return looks;
  }

  LookEditLayer layer(WidgetTester tester) =>
      tester.widget<LookEditLayer>(find.byType(LookEditLayer));

  Offset cover(WidgetTester tester) {
    final frame = layer(tester).frame;
    final item = frame.items[LookSlot.cover]!;
    final box = tester.renderObject<RenderBox>(find.byType(LookEditLayer));
    return box.localToGlobal(frame.shift + Offset(item.cx, item.cy));
  }

  const frame = Duration(microseconds: 8333);

  testWidgets('a part follows the first drag sample from the touch point', (
    tester,
  ) async {
    await arrange(tester);
    final start = cover(tester);
    final finger = await tester.startGesture(start);
    const offset = Offset(64, 56);
    await finger.moveBy(offset);
    await tester.pump(frame);
    final moved = cover(tester) - start;
    await finger.up();
    await settle(tester);
    // A guide may attract either axis by up to seven screen pixels.
    expect(moved.dx, closeTo(offset.dx, 7.1));
    expect(moved.dy, closeTo(offset.dy, 7.1));
  });

  for (final how in ['cancel', 'escape', 'back']) {
    testWidgets('a held part returns without a copy on $how', (tester) async {
      final looks = await arrange(tester);
      final editor = layer(tester).editor;
      final initial = editor.look;
      final start = cover(tester);
      final finger = await tester.startGesture(start);
      await finger.moveBy(const Offset(48, 0));
      await tester.pump(frame);
      await finger.moveBy(const Offset(20, 56));
      await tester.pump(frame);
      expect(editor.held, LookSlot.cover);
      expect(cover(tester), isNot(start));
      switch (how) {
        case 'cancel':
          await finger.cancel();
        case 'escape':
          await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        case 'back':
          await tester.binding.handlePopRoute();
      }
      await tester.pump(frame);
      if (how != 'cancel') {
        await finger.moveBy(const Offset(0, 40));
        await finger.up();
      }
      await settle(tester);
      expect(editor.resting, isTrue);
      expect(editor.guides, isEmpty);
      expect(editor.look, same(initial));
      expect(editor.canUndo, isFalse);
      expect(looks().own, isEmpty);
      if (how == 'back') return;
      expect((cover(tester) - start).distance, lessThan(.5));
      final again = await tester.startGesture(start);
      await again.moveBy(const Offset(-48, 48));
      await tester.pump(frame);
      await again.up();
      await settle(tester);
      expect(looks().own, hasLength(1));
    });
  }

  testWidgets('a held part and a pinch share one undo until the last finger', (
    tester,
  ) async {
    final looks = await arrange(tester);
    final editor = layer(tester).editor;
    final start = cover(tester);
    final first = await tester.startGesture(start);
    await first.moveBy(const Offset(-42, 0));
    await tester.pump(frame);
    await first.moveBy(const Offset(-20, 50));
    await tester.pump(frame);
    final moved = cover(tester);
    final initialWidth = editor.items[LookSlot.cover]!.w;
    final second = await tester.startGesture(moved + const Offset(92, 0));
    await tester.pump(frame);
    expect(looks().own, isEmpty);
    await second.moveBy(const Offset(32, 8));
    await tester.pump(frame);
    final resized = editor.items[LookSlot.cover]!;
    expect(resized.w, greaterThan(initialWidth));
    expect((cover(tester) - moved).distance, lessThan(.5));
    await second.up();
    await first.moveBy(const Offset(-12, -32));
    await tester.pump(frame);
    expect(looks().own, isEmpty);
    expect(editor.items[LookSlot.cover], resized);
    await first.up();
    await settle(tester);
    expect(looks().own, hasLength(1));
    expect(editor.resting, isTrue);
    editor.undo();
    await settle(tester);
    expect(editor.canUndo, isFalse);
    expect((cover(tester) - start).distance, lessThan(.5));
  });

  testWidgets('moving a held part keeps the editor buttons built', (
    tester,
  ) async {
    await arrange(tester);
    final finger = await tester.startGesture(cover(tester));
    await finger.moveBy(const Offset(42, 0));
    await settle(tester);
    final buttons = {
      for (final type in [LookEditorHeader, LookEditorToolbar])
        ...find
            .descendant(of: find.byType(type), matching: find.byType(Icon))
            .evaluate(),
    };
    expect(buttons, isNotEmpty);
    var builds = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previous?.call(element, builtOnce);
      if (buttons.contains(element)) builds++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = previous);
    for (var i = 0; i < 12; i++) {
      await finger.moveBy(const Offset(1, 3));
      await tester.pump(frame);
    }
    final whileHeld = builds;
    await finger.up();
    await settle(tester);
    expect(whileHeld, 0);
    expect(layer(tester).editor.canUndo, isTrue);
  });

  testWidgets('a moving cover can be caught where undo has reached', (
    tester,
  ) async {
    await arrange(tester);
    final editor = layer(tester).editor;
    final parts = find.descendant(
      of: find.byWidgetPredicate((w) => w is LookPreview && w.overlay != null),
      matching: find.byWidgetPredicate(
        (w) => w is LookPartView && w.slot == LookSlot.cover,
      ),
    );
    final start = tester.getCenter(parts);
    final first = await tester.startGesture(start);
    await first.moveBy(const Offset(120, 60));
    await tester.pump(frame);
    await first.up();
    await settle(tester);
    final moved = tester.getCenter(parts);
    editor.undo();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final visible = tester.getCenter(parts);
    expect((visible - moved).distance, greaterThan(1));
    expect((visible - start).distance, greaterThan(15));
    final again = await tester.startGesture(visible);
    const by = Offset(-50, 30);
    await again.moveBy(by);
    await tester.pump(frame);
    final grabbed = tester.getCenter(parts);
    await again.cancel();
    await settle(tester);
    expect(grabbed.dx, closeTo(visible.dx + by.dx, 7.1));
    expect(grabbed.dy, closeTo(visible.dy + by.dy, 7.1));
    expect((tester.getCenter(parts) - start).distance, lessThan(.5));
  });

  for (final cancel in [true, false]) {
    testWidgets('ending a pinch without another move, cancel $cancel', (
      tester,
    ) async {
      final looks = await arrange(tester);
      final editor = layer(tester).editor;
      final start = cover(tester);
      final one = await tester.startGesture(start - const Offset(40, 0));
      final two = await tester.startGesture(start + const Offset(40, 0));
      await one.moveBy(const Offset(-55, 0));
      await tester.pump(frame);
      expect(editor.held, LookSlot.cover);
      if (cancel) {
        await two.cancel();
        await one.moveBy(const Offset(-24, 30));
        await tester.pump(frame);
      } else {
        await two.up();
      }
      expect(looks().own, isEmpty);
      await one.up();
      await settle(tester);
      expect(editor.resting, isTrue);
      expect(editor.canUndo, !cancel);
      expect(looks().own, hasLength(cancel ? 0 : 1));
    });
  }

  testWidgets('a held cover moves without rebuilding the same parts', (
    tester,
  ) async {
    await arrange(tester);
    final start = cover(tester);
    final finger = await tester.startGesture(start);
    await finger.moveBy(const Offset(42, 0));
    await settle(tester);
    final parts = find
        .descendant(
          of: find.byWidgetPredicate(
            (w) => w is LookPreview && w.overlay != null,
          ),
          matching: find.byType(LookPartView),
        )
        .evaluate()
        .toSet();
    expect(parts.length, greaterThanOrEqualTo(4));
    final rebuilt = <String, int>{};
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previous?.call(element, builtOnce);
      if (parts.contains(element)) {
        final part = element.widget as LookPartView;
        rebuilt.update(part.slot, (n) => n + 1, ifAbsent: () => 1);
      }
    };
    addTearDown(() => debugOnRebuildDirtyWidget = previous);
    for (var i = 0; i < 12; i++) {
      await finger.moveBy(const Offset(3, 2));
      await tester.pump(frame);
    }
    expect(cover(tester).dx - start.dx, closeTo(78, 7.1));
    expect(rebuilt, isEmpty);
    final width = layer(tester).frame.items[LookSlot.cover]!.w;
    final other = await tester.startGesture(
      cover(tester) - const Offset(62, 0),
    );
    await other.moveBy(const Offset(-8, -4));
    await tester.pump(frame);
    expect(layer(tester).frame.items[LookSlot.cover]!.w, greaterThan(width));
    expect(rebuilt[LookSlot.cover], greaterThan(0));
    await other.up();
    await finger.up();
    await settle(tester);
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
