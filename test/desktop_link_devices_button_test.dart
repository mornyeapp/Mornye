import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/link/desktop/link_desktop_backend.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart';
import 'package:mornye/services/link/desktop/link_phone_playback.dart';
import 'package:mornye/services/app_navigation_service.dart';
import 'package:mornye/services/link/desktop/link_player.dart';
import 'package:mornye/services/link/link_permissions.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/link/link_transfers.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/desktop_link_devices_button.dart';
import 'package:mornye/widgets/desktop/desktop_plain_row.dart';
import 'package:mornye/widgets/link/link_devices_sheet.dart';
import 'package:mornye/widgets/link/link_refusal_notices.dart';
import 'package:mornye/widgets/link/link_transfers_view.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/link_desktop_fakes.dart';

class _Settings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings();
}

const _phone = LinkClientInfo(
  deviceId: 'p1',
  name: 'Pixel',
  platform: 'android',
);

void main() {
  late FakeLinkBackend backend;
  late FakeLinkPlayer player;

  setUp(() {
    debugDesktopPlatformOverride = true;
    backend = FakeLinkBackend();
    player = FakeLinkPlayer()
      ..current = LinkPlayerSnapshot(
        queue: [playerItem('a'), playerItem('b')],
        index: 1,
        positionMs: 12000,
        updatedMs: 0,
      );
  });
  tearDown(() => debugDesktopPlatformOverride = null);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 500));
  }

  Finder button() => find.byKey(const ValueKey('desktop-link-devices-button'));
  Finder sheet() => find.byKey(const ValueKey('desktop-link-devices-sheet'));
  Finder phone() => find.byKey(const ValueKey('link-device-phone-p1'));
  // Mornye on a computer draws plain rows; Material keeps settings rows.
  bool? selected(WidgetTester tester, Finder finder) =>
      switch (tester.widget(finder)) {
        SettingsItem(:final selected) => selected,
        DesktopPlainRow(:final selected) => selected,
        _ => null,
      };

  Future<void> pumpButton(
    WidgetTester tester, {
    bool mornye = false,
    bool enabled = true,
    bool refusalNotices = false,
  }) async {
    SharedPreferences.setMockInitialValues({
      linkDesktopEnabledKey: enabled,
      linkDesktopNameKey: 'Studio',
    });
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(_Settings.new),
          activeRemotePlaybackProvider.overrideWith(
            (ref) => ref.watch(linkFollowedPhonePlaybackProvider),
          ),
          ...linkHostOverrides(backend: backend, player: player),
        ],
        child: Consumer(
          builder: (context, ref, child) {
            // As the app root does on a computer.
            if (refusalNotices) {
              ref.listen(linkRefusalNoticesProvider, (_, _) {});
            }
            return child!;
          },
          child: MaterialApp(
            navigatorKey: refusalNotices
                ? AppNavigationService.rootNavigatorKey
                : null,
            theme: mornye
                ? MornyeTheme.build(Brightness.light)
                : AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(
              body: Align(
                alignment: Alignment.bottomRight,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [LinkPlayingOnLabel(), DesktopLinkDevicesButton()],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await settle(tester);
    });
    await settle(tester);
  }

  Future<void> connectPhone(WidgetTester tester, {bool playing = false}) async {
    backend.connect([_phone]);
    await settle(tester);
    backend.message('p1', {
      'type': LinkMessageTypes.playerState,
      'state': LinkPlayerState(
        track: const TrackRef(title: 'Phone song', artist: 'Phone artist'),
        playing: playing,
        positionMs: 30000,
        durationMs: 200000,
        updatedMs: DateTime.now().millisecondsSinceEpoch,
      ).toJson(),
    });
    await settle(tester);
  }

  Map<String, dynamic> lastCommand() => backend.sent
      .lastWhere((entry) => entry.message['type'] == LinkMessageTypes.command)
      .message;

  void announce(String deviceId) => backend.message(deviceId, {
    'type': LinkQueueControl.clientFeatures,
    'features': [LinkQueueControl.phoneFeature],
  });

  /// The phone [deviceId] says the last command it got went well.
  void answerLast(String deviceId) => backend.message(deviceId, {
    'type': LinkQueueControl.commandResult,
    LinkQueueControl.commandId: backend.sent
        .lastWhere(
          (entry) =>
              entry.deviceId == deviceId &&
              entry.message['type'] == LinkMessageTypes.command,
        )
        .message[LinkQueueControl.commandId],
    'ok': true,
  });

  testWidgets('hidden while server is off or no phone has connected', (
    tester,
  ) async {
    await pumpButton(tester, enabled: false);
    expect(button(), findsNothing);
    backend.connect([_phone]);
    await settle(tester);
    expect(button(), findsNothing);
  });

  testWidgets('appears with a phone and disappears when it leaves', (
    tester,
  ) async {
    await pumpButton(tester);
    expect(button(), findsNothing);
    await connectPhone(tester);
    expect(button(), findsOneWidget);
    backend.connect(const []);
    await settle(tester);
    expect(button(), findsNothing);
  });

  for (final mornye in [false, true]) {
    final style = mornye ? 'Mornye' : 'Material';

    testWidgets('$style: device choices replace the phone command menu', (
      tester,
    ) async {
      await pumpButton(tester, mornye: mornye);
      await connectPhone(tester);
      await tester.tap(button());
      await settle(tester);
      expect(sheet(), findsOneWidget);
      expect(find.text('This computer'), findsOneWidget);
      expect(find.text('Pixel'), findsOneWidget);
      expect(find.text('File changes'), findsOneWidget);
      expect(selected(tester, phone()), isFalse);
      expect(find.text('Open link'), findsNothing);
      expect(find.byKey(const ValueKey('link-phone-seek')), findsNothing);

      await tester.tap(phone());
      await settle(tester);
      expect(sheet(), findsNothing);
      expect(find.text('Playing on Pixel'), findsOneWidget);
      final args = lastCommand()['args'] as Map<String, dynamic>;
      expect(lastCommand()['action'], LinkActions.playQueue);
      expect(args['index'], 1);
      expect(args['positionMs'], 12000);
      expect(args['playing'], isTrue);
      expect((args['queue'] as List).map((ref) => (ref as Map)['title']), [
        'Title a',
        'Title b',
      ]);
      expect(player.calls, ['pause']);
      await tester.tap(button());
      await settle(tester);
      expect(selected(tester, phone()), isTrue);
      final before = backend.sent.length;
      await tester.tap(phone());
      await settle(tester);
      expect(backend.sent.length, before);
      expect(tester.takeException(), isNull);
    });

    testWidgets('$style: This computer requests the phone current queue', (
      tester,
    ) async {
      await pumpButton(tester, mornye: mornye);
      await connectPhone(tester, playing: true);
      expect(find.text('Playing on Pixel'), findsOneWidget);
      await tester.tap(button());
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('link-device-computer')));
      await settle(tester);
      expect(lastCommand()['action'], LinkActions.playOnDesktop);
      // Until the computer really starts, keep controlling the phone.
      expect(find.text('Playing on Pixel'), findsOneWidget);
      player.emit(
        LinkPlayerSnapshot(
          queue: [playerItem('phone-song')],
          index: 0,
          playing: true,
          updatedMs: 0,
        ),
      );
      await settle(tester);
      expect(find.text('Playing on Pixel'), findsNothing);
    });

    testWidgets('$style: File changes opens the activity sheet', (
      tester,
    ) async {
      await pumpButton(tester, mornye: mornye);
      await connectPhone(tester);
      await tester.tap(button());
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('link-file-changes-entry')));
      await settle(tester);
      expect(sheet(), findsNothing);
      expect(find.text('No file changes yet'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('$style: transfer ring keeps its size and opens Transfers', (
      tester,
    ) async {
      await pumpButton(tester, mornye: mornye);
      await connectPhone(tester);
      final size = tester.getSize(button());
      final store = ProviderScope.containerOf(
        tester.element(button()),
      ).read(linkTransfersProvider.notifier);
      store.add(
        LinkTransfer(
          direction: LinkTransferDirection.incoming,
          peerId: 'p1',
          peerName: 'Pixel',
          entries: [LinkTransferEntry(title: 'Song', artist: 'Artist')],
          status: LinkTransferStatus(
            transferId: List.filled(32, 'a').join(),
            state: LinkTransferState.running,
            total: 1,
            index: 0,
          ),
          startedAt: DateTime(2026),
        ),
      );
      await settle(tester);
      expect(
        find.byKey(const ValueKey('desktop-link-transfers-ring')),
        findsOneWidget,
      );
      expect(tester.getSize(button()), size);
      await tester.tap(button());
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('link-transfers-entry')));
      await settle(tester);
      expect(sheet(), findsNothing);
      expect(find.byType(LinkTransfersDialog), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('$style: a chosen phone away keeps its row and its picks', (
      tester,
    ) async {
      backend.deviceList = [
        const LinkPairedDevice(
          deviceId: 'p1',
          name: 'Pixel',
          platform: 'android',
        ),
      ];
      await pumpButton(tester, mornye: mornye);
      await connectPhone(tester);
      announce('p1');
      await settle(tester);
      await tester.tap(button());
      await settle(tester);
      await tester.tap(phone());
      await settle(tester);
      answerLast('p1');
      await settle(tester);
      final container = ProviderScope.containerOf(tester.element(button()));
      final host = container.read(linkDesktopHostProvider.notifier);
      String? chosen() => container.read(linkDesktopHostProvider).chosenPhone;
      expect(chosen(), 'p1');

      await tester.tap(button());
      await settle(tester);
      expect(selected(tester, phone()), isTrue);
      expect(find.text('Plays what you pick here'), findsOneWidget);
      expect(find.text('Continue the song here'), findsOneWidget);
      expect(find.byKey(const ValueKey('link-device-play-here')), findsNothing);
      Navigator.of(tester.element(sheet())).pop();
      await settle(tester);

      // It leaves: still listed by its id, with nothing sent elsewhere.
      backend.connect(const []);
      await settle(tester);
      expect(button(), findsOneWidget);
      final sent = backend.sent.length;
      final pick = host.playOnPhone('p1', [
        PlayableMedia(
          id: 'm1',
          source: '/music/m1.flac',
          title: 'Picked',
          artist: 'Band',
        ),
      ]);
      await settle(tester);
      expect((await pick).outcome, LinkPickOutcome.away);
      expect(backend.sent.length, sent);
      await tester.tap(button());
      await settle(tester);
      expect(find.text('Pixel'), findsOneWidget);
      expect(find.text('Not connected. Your pick is waiting'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('link-device-try-again')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('link-device-play-here')));
      await settle(tester);
      expect(sheet(), findsNothing);
      expect(player.calls.last, 'playQueue');
      expect(player.playedQueue!.single.title, 'Picked');
      expect(chosen(), isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('$style: a chosen phone that has not answered says so', (
      tester,
    ) async {
      await pumpButton(tester, mornye: mornye);
      await connectPhone(tester);
      announce('p1');
      await settle(tester);
      await tester.tap(button());
      await settle(tester);
      await tester.tap(phone());
      await settle(tester);
      answerLast('p1');
      await settle(tester);
      final container = ProviderScope.containerOf(tester.element(button()));
      final host = container.read(linkDesktopHostProvider.notifier);
      final pick = host.playOnPhone('p1', [
        PlayableMedia(
          id: 'm1',
          source: '/music/m1.flac',
          title: 'Picked',
          artist: 'Band',
        ),
      ]);
      await settle(tester);
      await tester.pump(LinkDesktopHost.commandTimeout);
      expect((await pick).outcome, LinkPickOutcome.noAnswer);
      await settle(tester);
      await tester.tap(button());
      await settle(tester);
      expect(
        find.text('Has not answered yet. Your pick is waiting'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('link-device-try-again')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('$style: a phone without the player here cannot be chosen '
        'and its row says why', (tester) async {
      backend.deviceList = [
        LinkPairedDevice(
          deviceId: 'p1',
          name: 'Pixel',
          platform: 'android',
          permissions: {
            for (final permission in LinkPermission.all)
              if (permission != LinkPermission.player) permission,
          },
        ),
      ];
      await pumpButton(tester, mornye: mornye);
      await connectPhone(tester, playing: true);
      announce('p1');
      await settle(tester);
      // Playing there does not take over this computer's player.
      expect(find.text('Playing on Pixel'), findsNothing);
      await tester.tap(button());
      await settle(tester);
      expect(
        find.text('Turn on Control the player for this phone to play on it'),
        findsOneWidget,
      );
      int commands() => backend.sent
          .where((entry) => entry.message['type'] == LinkMessageTypes.command)
          .length;
      final before = commands();
      await tester.tap(phone(), warnIfMissed: false);
      await settle(tester);
      expect(sheet(), findsOneWidget, reason: 'nothing to choose');
      expect(selected(tester, phone()), isFalse);
      expect(commands(), before);
      expect(player.calls, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('$style: a phone that does not let this computer control '
        'its player says so in plain words when picked', (tester) async {
      backend.deviceList = [
        LinkPairedDevice(
          deviceId: 'p1',
          name: 'Pixel',
          platform: 'android',
          permissions: LinkPermission.all,
        ),
      ];
      await pumpButton(tester, mornye: mornye, refusalNotices: true);
      await connectPhone(tester);
      announce('p1');
      await settle(tester);
      await tester.tap(button());
      await settle(tester);
      await tester.tap(phone());
      await settle(tester);
      final play = lastCommand();
      expect(play['action'], LinkActions.playQueue);
      // As a phone that refuses answers: why, then the command's result.
      backend.message('p1', {
        'type': 'refused',
        'about': LinkMessageTypes.command,
        'permission': 'player',
      });
      backend.message('p1', {
        'type': LinkQueueControl.commandResult,
        LinkQueueControl.commandId: play[LinkQueueControl.commandId],
        'ok': false,
        'reason': 'forbidden',
      });
      await settle(tester);
      expect(
        find.text(
          'Pixel does not allow this device to control its player. You can '
          'allow it in Mornye Link on Pixel.',
        ),
        findsOneWidget,
      );
      expect(find.text('Playing on Pixel'), findsNothing);
      // No other message follows it.
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(seconds: 5));
        await settle(tester);
        expect(find.text('The phone did not receive it'), findsNothing);
        expect(find.text('Pixel could not make that change'), findsNothing);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('$style: a phone without a name says so in its row', (
      tester,
    ) async {
      await pumpButton(tester, mornye: mornye);
      backend.connect([
        const LinkClientInfo(deviceId: 'p9', name: '', platform: 'android'),
      ]);
      await settle(tester);
      await tester.tap(button());
      await settle(tester);
      expect(find.text('Unnamed device'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('$style: two phones with one name are two choices', (
      tester,
    ) async {
      await pumpButton(tester, mornye: mornye);
      backend.connect([
        _phone,
        const LinkClientInfo(
          deviceId: 'p2',
          name: 'Pixel',
          platform: 'android',
        ),
      ]);
      await settle(tester);
      announce('p1');
      announce('p2');
      await settle(tester);
      await tester.tap(button());
      await settle(tester);
      expect(find.text('Pixel'), findsNWidgets(2));
      await tester.tap(find.byKey(const ValueKey('link-device-phone-p2')));
      await settle(tester);
      answerLast('p2');
      await settle(tester);
      await tester.tap(button());
      await settle(tester);
      final second = find.byKey(const ValueKey('link-device-phone-p2'));
      expect(selected(tester, second), isTrue);
      expect(selected(tester, phone()), isFalse);
      expect(
        find.descendant(
          of: second,
          matching: find.text('Plays what you pick here'),
        ),
        findsOneWidget,
      );
      expect(find.text('Plays what you pick here'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('$style: a phone that plays moves to a silent one, which '
        'waits in its row; an old phone says why it cannot take it', (
      tester,
    ) async {
      await pumpButton(tester, mornye: mornye);
      backend.connect(const [
        _phone,
        LinkClientInfo(deviceId: 'p2', name: 'Tablet', platform: 'android'),
        LinkClientInfo(deviceId: 'p3', name: 'Old Phone', platform: 'android'),
      ]);
      await settle(tester);
      for (final id in ['p1', 'p2']) {
        backend.message(id, {
          'type': LinkQueueControl.clientFeatures,
          'features': [LinkQueueControl.phoneFeature],
          LinkQueueControl.allows: [LinkPermission.player.wire],
        });
      }
      backend.message('p1', {
        'type': LinkMessageTypes.playerState,
        'state': LinkPlayerState(
          track: const TrackRef(title: 'Phone song', artist: 'Phone artist'),
          queue: const [TrackRef(title: 'Phone song', artist: 'Phone artist')],
          index: 0,
          playing: true,
          positionMs: 30000,
          durationMs: 200000,
          updatedMs: DateTime.now().millisecondsSinceEpoch,
        ).toJson(),
      });
      await settle(tester);
      await tester.tap(button());
      await settle(tester);
      Finder rowOf(String id) => find.byKey(ValueKey('link-device-phone-$id'));
      bool lit(Finder row) => tester
          .widget<SettingsDimmed>(
            find.ancestor(of: row, matching: find.byType(SettingsDimmed)),
          )
          .enabled;
      expect(
        find.descendant(
          of: rowOf('p3'),
          matching: find.text('Needs a newer app version'),
        ),
        findsOneWidget,
      );
      expect(lit(rowOf('p3')), isFalse);
      // The second line says what a click does.
      expect(
        find.descendant(
          of: rowOf('p2'),
          matching: find.text('Takes over from Pixel'),
        ),
        findsOneWidget,
      );

      await tester.tap(rowOf('p2'));
      await settle(tester);
      final play = lastCommand();
      expect(backend.sent.last.deviceId, 'p2');
      expect(play['action'], LinkActions.playQueue);
      // The sheet stays open; only the tablet's row is lit, and it waits.
      expect(sheet(), findsOneWidget);
      expect(
        find.descendant(
          of: rowOf('p2'),
          matching: find.text('Waiting for it to start'),
        ),
        findsOneWidget,
      );
      expect(lit(rowOf('p2')), isTrue);
      expect(lit(rowOf('p1')), isFalse);
      expect(lit(find.byKey(const ValueKey('link-device-computer'))), isFalse);

      // The tablet refuses: the Pixel never got a pause.
      backend.message('p2', {
        'type': LinkQueueControl.commandResult,
        LinkQueueControl.commandId: play[LinkQueueControl.commandId],
        'ok': false,
        'reason': 'forbidden',
      });
      await settle(tester);
      expect(sheet(), findsNothing);
      expect(
        find.text(
          "Tablet doesn't allow this. It can be allowed in Mornye Link on "
          'Tablet.',
        ),
        findsOneWidget,
      );
      expect(
        backend.sent.where(
          (entry) =>
              entry.deviceId == 'p1' &&
              entry.message['type'] == LinkMessageTypes.command,
        ),
        isEmpty,
      );
      expect(player.calls, isEmpty);

      // Again: the tablet starts, the Pixel refuses its pause. The message
      // names the Pixel.
      ScaffoldMessenger.of(tester.element(button())).removeCurrentSnackBar();
      await settle(tester);
      await tester.tap(button());
      await settle(tester);
      await tester.tap(rowOf('p2'));
      await settle(tester);
      answerLast('p2');
      await settle(tester);
      final pause = lastCommand();
      expect(backend.sent.last.deviceId, 'p1');
      expect(pause['action'], LinkActions.pause);
      backend.message('p1', {
        'type': LinkQueueControl.commandResult,
        LinkQueueControl.commandId: pause[LinkQueueControl.commandId],
        'ok': false,
        'reason': 'forbidden',
      });
      await settle(tester);
      expect(
        find.text(
          "Pixel doesn't let its music move. It can be allowed in Mornye "
          'Link on Pixel.',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 30));
    });
  }

  testWidgets('failed phone delivery preserves the computer selection', (
    tester,
  ) async {
    await pumpButton(tester);
    await connectPhone(tester);
    backend.delivered = 0;
    await tester.tap(button());
    await settle(tester);
    await tester.tap(phone());
    await settle(tester);
    expect(find.text('Playing on Pixel'), findsNothing);
    expect(player.calls, isEmpty);
    expect(find.text('The phone did not receive it'), findsOneWidget);
  });
}
