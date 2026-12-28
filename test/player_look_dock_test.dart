import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/player_look_provider.dart';
import 'package:mornye/screens/main_shell.dart';
import 'package:mornye/screens/now_playing_screen.dart';
import 'package:mornye/screens/player_look/player_looks_page.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/desktop_commands.dart';
import 'package:mornye/widgets/desktop/desktop_inspector.dart';
import 'package:mornye/widgets/desktop/desktop_now_playing.dart';
import 'package:mornye/widgets/mini_player.dart';
import 'package:mornye/widgets/player_look/look_controls.dart';
import 'package:mornye/widgets/player_look/look_dock.dart';
import 'package:mornye/widgets/player_look/look_page.dart';
import 'package:mornye/widgets/player_look/look_panel.dart';
import 'package:mornye/widgets/player_volume_control.dart';

import 'support/tablet_shell.dart';

const _phone = Size(412, 915);
const _computer = Size(1440, 900);

const _songs = [
  MediaItem(
    id: 'song',
    title: 'A song',
    artist: 'An artist',
    duration: Duration(minutes: 3),
  ),
  MediaItem(id: 'next', title: 'The next song', artist: 'Another artist'),
];

void main() {
  setUpTabletShell();
  setUp(() => desktopInspectorPanel.value = null);
  tearDown(() => desktopInspectorPanel.value = null);

  Future<void> pump(
    WidgetTester tester,
    Size size,
    String look, {
    ThemeData? theme,
    MediaItem song = const MediaItem(
      id: 'song',
      title: 'A song',
      artist: 'An artist',
      duration: Duration(minutes: 3),
    ),
  }) async {
    if (size == _computer) debugDesktopPlatformOverride = true;
    await pumpTabletShell(
      tester,
      size: size,
      items: Stream.value(song),
      theme: theme,
      overrides: [
        playQueueProvider.overrideWith((ref) => Stream.value(_songs)),
        systemVolumeProvider.overrideWith((ref) => Stream.value(.5)),
      ],
    );
    ProviderScope.containerOf(
      tester.element(find.byType(MainShell)),
    ).read(playerLooksProvider.notifier).choose(look);
    await settleShell(tester);
  }

  final panel = find.byType(LookPanel);
  final page = find.byType(OwnPlayerPage);
  final title = find.descendant(
    of: find.byType(MiniPlayer),
    matching: find.text('A song'),
  );
  // The running title takes no touches of its own.
  Future<void> tapMini(WidgetTester tester) async {
    await tester.tapAt(tester.getCenter(title));
    await settleShell(tester);
  }

  group('on a phone', () {
    testWidgets('the panel comes up in place of the mini player', (
      tester,
    ) async {
      await pump(tester, _phone, 'panel');
      expect(panel, findsNothing);
      await tapMini(tester);
      expect(panel, findsOneWidget);
      expect(find.byType(NowPlayingScreen), findsOneWidget);
      // The page over it stays in use.
      final top = tester.getTopLeft(panel).dy;
      expect(top, greaterThan(_phone.height * .4));
      expect(page, findsNothing);

      await tester.binding.handlePopRoute();
      await settleShell(tester);
      expect(panel, findsNothing);
      expect(find.byType(MiniPlayer).hitTestable(), findsOneWidget);
    });

    testWidgets('a pull brings the panel up, and another the whole player', (
      tester,
    ) async {
      await pump(tester, _phone, 'panel');
      final pull = await tester.startGesture(tester.getCenter(title));
      for (var i = 0; i < 8; i++) {
        await pull.moveBy(const Offset(0, -20));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(panel, findsOneWidget);
      await pull.up();
      await settleShell(tester);
      expect(desktopInspectorPanel.value, DesktopInspectorPanel.player);

      await tester.fling(
        find.descendant(of: panel, matching: find.text('A song')),
        const Offset(0, -260),
        1600,
      );
      await settleShell(tester);
      expect(page, findsOneWidget);
      expect(find.text('The next song'), findsWidgets);

      // Back goes to the panel first.
      await tester.binding.handlePopRoute();
      await settleShell(tester);
      expect(page, findsNothing);
      expect(panel, findsOneWidget);
    });

    testWidgets('a pull down closes the panel', (tester) async {
      await pump(tester, _phone, 'panel');
      await tapMini(tester);
      await tester.fling(
        find.descendant(of: panel, matching: find.text('A song')),
        const Offset(0, 260),
        1600,
      );
      await settleShell(tester);
      expect(panel, findsNothing);
      expect(desktopInspectorPanel.value, isNull);
    });

    testWidgets('a panel chosen from the whole player takes its place', (
      tester,
    ) async {
      await pump(tester, _phone, 'turntable');
      await tapMini(tester);
      expect(page, findsOneWidget);
      // As *Player design* in its menu does.
      tester.widget<LookHost>(find.byType(LookHost).first).onCustomize!();
      await settleShell(tester);
      expect(find.byType(PlayerLooksPage), findsOneWidget);
      for (var i = 0; i < 7; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await settleShell(tester);
      }
      expect(find.text('Half the page. The app stays in use'), findsOneWidget);
      await tester.tap(find.text('Use'));
      await settleShell(tester);
      await settleShell(tester);
      expect(find.byType(PlayerLooksPage), findsNothing);
      expect(page, findsNothing);
      expect(panel, findsOneWidget);
      expect(tester.getBottomLeft(panel).dy, closeTo(_phone.height, 1));
    });

    testWidgets('every other player is a page', (tester) async {
      for (final look in const ['turntable', 'queue', 'side', 'lyrics']) {
        await pump(tester, _phone, look);
        await tapMini(tester);
        expect(tester.takeException(), isNull, reason: look);
        expect(page, findsOneWidget, reason: look);
        expect(panel, findsNothing, reason: look);
        await tester.binding.handlePopRoute();
        await settleShell(tester);
        expect(page, findsNothing, reason: look);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('the classic player stays the app\'s own', (tester) async {
      await pump(tester, _phone, 'classic');
      await tapMini(tester);
      expect(find.byType(NowPlayingScreen), findsOneWidget);
      expect(page, findsNothing);
      expect(panel, findsNothing);
    });

    testWidgets('the radio keeps the classic player', (tester) async {
      await pump(
        tester,
        _phone,
        'panel',
        song: const MediaItem(
          id: 'song',
          title: 'A song',
          extras: {'kind': 'radio'},
        ),
      );
      await tapMini(tester);
      expect(find.byType(NowPlayingScreen), findsOneWidget);
      expect(panel, findsNothing);
    });

    testWidgets('a window on its side keeps the classic player', (
      tester,
    ) async {
      await pump(tester, const Size(860, 400), 'turntable');
      await tapMini(tester);
      expect(find.byType(NowPlayingScreen), findsOneWidget);
      expect(page, findsNothing);
    });

    testWidgets('the Mornye style does not take part', (tester) async {
      await pump(
        tester,
        _phone,
        'panel',
        theme: MornyeTheme.build(Brightness.dark),
      );
      expect(find.byType(LookDock), findsNothing);
      await tapMini(tester);
      expect(find.byType(NowPlayingScreen), findsOneWidget);
      expect(page, findsNothing);
      expect(panel, findsNothing);
    });
  });

  testWidgets('a tablet has the panel beside the pages', (tester) async {
    await pump(tester, landscapeTablet, 'panel');
    await tapMini(tester);
    expect(panel, findsOneWidget);
    final box = tester.getRect(panel);
    expect(box.left, greaterThan(landscapeTablet.width - lookDockWidth - 1));
    expect(box.height, greaterThan(landscapeTablet.height * .8));
    expect(find.byType(NowPlayingScreen), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(const ValueKey('look-panel-close')));
    await settleShell(tester);
    expect(panel, findsNothing);
    expect(find.byType(MiniPlayer).hitTestable(), findsOneWidget);
  });

  testWidgets('an upright tablet has it at the bottom', (tester) async {
    await pump(tester, uprightTablet, 'panel');
    await tapMini(tester);
    expect(panel, findsOneWidget);
    expect(tester.getTopLeft(panel).dy, greaterThan(uprightTablet.height / 2));
    expect(tester.getSize(panel).width, lessThanOrEqualTo(560));
  });

  group('on a computer', () {
    testWidgets('the panel takes the inspector\'s place', (tester) async {
      await pump(tester, _computer, 'panel');
      openDesktopNowPlaying();
      await settleShell(tester);
      expect(panel, findsOneWidget);
      expect(desktopNowPlayingOpen.value, isFalse);

      // Up Next opens inside it.
      desktopInspectorPanel.value = DesktopInspectorPanel.upNext;
      await settleShell(tester);
      expect(panel, findsOneWidget);
      expect(find.byType(DesktopInspector), findsNothing);
      expect(find.text('The next song'), findsWidgets);
      expect(tester.takeException(), isNull);

      desktopInspectorPanel.value = null;
      await settleShell(tester);
      expect(panel, findsNothing);
    });

    testWidgets('the usual Now Playing leads to the others', (tester) async {
      await pump(tester, _computer, PlayerLook.classicId);
      openDesktopNowPlaying();
      await settleShell(tester);
      expect(page, findsNothing);
      await tester.tap(find.byTooltip('Player design'));
      await settleShell(tester);
      expect(find.byType(PlayerLooksPage), findsOneWidget);
      Navigator.of(tester.element(find.byType(PlayerLooksPage))).pop();
      await settleShell(tester);
      desktopNowPlayingOpen.value = false;
      await settleShell(tester);
    });

    testWidgets('a panel chosen from Now Playing takes its place', (
      tester,
    ) async {
      await pump(tester, _computer, 'turntable');
      openDesktopNowPlaying();
      await settleShell(tester);
      await tester.tap(find.byTooltip('More').last);
      await settleShell(tester);
      await tester.tap(find.text('Player design'));
      await settleShell(tester);
      final looks = tester.element(find.byType(PlayerLooksPage));
      ProviderScope.containerOf(
        looks,
      ).read(playerLooksProvider.notifier).choose('panel');
      Navigator.of(looks).pop();
      await settleShell(tester);
      expect(desktopNowPlayingOpen.value, isFalse);
      expect(panel, findsOneWidget);
      desktopInspectorPanel.value = null;
      await settleShell(tester);
    });

    testWidgets('another player fills Now Playing', (tester) async {
      await pump(tester, _computer, 'turntable');
      openDesktopNowPlaying();
      await settleShell(tester);
      expect(find.byType(DesktopNowPlaying), findsOneWidget);
      expect(page, findsOneWidget);
      final alone = tester.getSize(page).width;

      desktopInspectorPanel.value = DesktopInspectorPanel.upNext;
      await settleShell(tester);
      expect(tester.getSize(page).width, lessThan(alone));
      expect(tester.takeException(), isNull);
      desktopNowPlayingOpen.value = false;
      await settleShell(tester);
    });
  });
}
