import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/services/link/desktop/link_desktop_backend.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart';
import 'package:mornye/services/link/desktop/link_player.dart';
import 'package:mornye/services/link/features/link_computer_permissions.dart';
import 'package:mornye/services/link/features/link_connect_devices.dart';
import 'package:mornye/services/link/features/link_phone_client.dart';
import 'package:mornye/services/link/features/link_phone_player.dart';
import 'package:mornye/services/link/features/link_track_resolver.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_permissions.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/link/together/link_together_protocol.dart';
import 'package:mornye/services/music_player_service.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/link_desktop_fakes.dart';
import 'support/link_fakes.dart';
import 'support/link_host_bridge.dart';

/// This computer's own player, which these tests never start.
class _SilentRuntime extends MusicPlayerRuntime {
  @override
  Future<MusicPlayerHandler> initialize() =>
      Future.error(StateError('No player in this test'));
}

const _pixel = LinkClientInfo(
  deviceId: 'p1',
  name: 'Pixel',
  platform: 'android',
);
const _tablet = LinkClientInfo(
  deviceId: 'p2',
  name: 'Tablet',
  platform: 'android',
);

/// A phone's song from a network share: naming it reads no file here.
PlayableMedia _song(String id, String title) => PlayableMedia(
  id: id,
  source: 'smb://nas/music/$id.flac',
  title: title,
  artist: 'Band',
  album: 'Album',
);

/// On every device, this computer's Library included.
final _first = _song('first', 'First');

/// Only on the Pixel.
final _onlyHere = _song('only', 'Only here');

void main() {
  late FakeLinkBackend backend;
  late FakeLinkPlayer player;
  late ProviderContainer container;
  final phones = <LinkBridgedPhone>[];
  final lists = <ProviderContainer>[];

  setUp(() {
    debugDesktopPlatformOverride = true;
    backend = FakeLinkBackend()
      ..catalogSongs = 1
      ..deviceList = [
        for (final client in const [_pixel, _tablet])
          LinkPairedDevice(
            deviceId: client.deviceId,
            name: client.name,
            platform: client.platform,
          ),
      ];
    player = FakeLinkPlayer();
  });

  tearDown(() {
    for (final list in lists) {
      list.dispose();
    }
    lists.clear();
    phones.clear();
    debugDesktopPlatformOverride = null;
  });

  /// Runs what is due now, the phones' state reports included.
  Future<void> flush(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(Duration.zero);
    }
  }

  LinkDesktopHost host() => container.read(linkDesktopHostProvider.notifier);
  LinkDesktopHostState hostState() => container.read(linkDesktopHostProvider);

  Future<void> boot(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({
      linkDesktopEnabledKey: true,
      linkDesktopNameKey: 'Studio',
    });
    container = ProviderContainer(
      overrides: [
        ...linkHostOverrides(
          backend: backend,
          player: player,
          exporter: FakeLinkCatalogExporter(
            songs: [catalogSong('l:a', title: 'First', artist: 'Band')],
          ),
        ),
        musicPlayerRuntimeProvider.overrideWithValue(_SilentRuntime()),
      ],
    );
    container.listen(linkDesktopHostProvider, (_, _) {});
    await flush(tester);
  }

  /// The Pixel plays its queue of [_first] and [_onlyHere]; the tablet has
  /// [_first] and plays nothing.
  Future<({LinkBridgedPhone pixel, LinkBridgedPhone tablet})> connect(
    WidgetTester tester, {
    LinkComputerAllows? pixelAllows,
    LinkComputerAllows? tabletAllows,
    bool pixelPlays = true,
  }) async {
    backend.connect(const [_pixel, _tablet]);
    await flush(tester);
    final pixel = LinkBridgedPhone(
      backend,
      'p1',
      hostFeatures: const [LinkHostFeatures.connectDevices],
      tracks: [LinkLocalTrack(_first), LinkLocalTrack(_onlyHere)],
      allows: pixelAllows,
    );
    final tablet = LinkBridgedPhone(
      backend,
      'p2',
      hostFeatures: const [LinkHostFeatures.connectDevices],
      tracks: [LinkLocalTrack(_song('first-2', 'First'))],
      allows: tabletAllows,
    );
    phones.addAll([pixel, tablet]);
    if (pixelPlays) {
      pixel.player.update(
        LinkPhoneSnapshot(
          queue: [linkMediaItem(_first), linkMediaItem(_onlyHere)],
          index: 0,
          positionMs: 30000,
        ),
      );
      await pixel.player.play();
    }
    await flush(tester);
    return (pixel: pixel, tablet: tablet);
  }

  /// The real Devices list of [phone].
  ProviderContainer devicesOf(LinkBridgedPhone phone) {
    final list = ProviderContainer(
      overrides: [linkPhoneClientProvider.overrideWithValue(phone.client)],
    );
    list.listen(linkConnectDevicesProvider, (_, _) {});
    lists.add(list);
    return list;
  }

  /// Moves playback to [target] from [list], the way its sheet does; the
  /// error it ends with, if any.
  Future<Object?> transfer(
    WidgetTester tester,
    ProviderContainer list,
    String target,
  ) async {
    Object? error;
    var done = false;
    list
        .read(linkConnectDevicesProvider.notifier)
        .transferTo(target)
        .then(
          (_) => done = true,
          onError: (Object failure) {
            error = failure;
            done = true;
          },
        )
        .ignore();
    await flush(tester);
    expect(done, isTrue, reason: 'no answer came');
    return error;
  }

  /// The code [LinkDesktopHost.movePlayback] to [target] refuses with.
  Future<String?> moveRefusal(WidgetTester tester, String target) async {
    String? code;
    host()
        .movePlayback(target)
        .then(
          (_) {},
          onError: (Object failure) {
            code = (failure as LinkException).code;
          },
        )
        .ignore();
    await flush(tester);
    return code;
  }

  /// The code a move to [target] ends with, null when it moved; unflushed.
  Future<String?> moveRefusalAfter(String target) => host()
      .movePlayback(target)
      .then<String?>(
        (_) => null,
        onError: (Object failure) => (failure as LinkException).code,
      );

  /// [deviceId] says it takes commands and lets everyone reach it, but
  /// answers none.
  void rawAnnounce(String deviceId) => backend.message(deviceId, {
    'type': LinkQueueControl.clientFeatures,
    'features': [LinkQueueControl.phoneFeature],
    LinkQueueControl.allows: [
      for (final permission in LinkPermission.values) permission.wire,
    ],
  });

  /// [deviceId] announces itself as [rawAnnounce] and plays "First".
  void rawPhonePlays(String deviceId) {
    rawAnnounce(deviceId);
    backend.message(deviceId, {
      'type': LinkMessageTypes.playerState,
      'state': LinkPlayerState(
        track: const TrackRef(title: 'First', artist: 'Band'),
        playing: true,
        positionMs: 1000,
        updatedMs: DateTime.now().millisecondsSinceEpoch,
        queue: const [TrackRef(title: 'First', artist: 'Band')],
        index: 0,
      ).toJson(),
    });
  }

  /// The actions of the commands sent to [deviceId].
  List<Object?> commandsTo(String deviceId) => [
    for (final sent in backend.sent)
      if (sent.deviceId == deviceId &&
          sent.message['type'] == LinkMessageTypes.command)
        sent.message['action'],
  ];

  Future<void> finish(WidgetTester tester) async {
    for (final list in lists) {
      list.dispose();
    }
    lists.clear();
    for (final phone in phones) {
      await phone.close();
    }
    phones.clear();
    container.dispose();
    await tester.pump();
  }

  testWidgets('a phone to another: the target starts, then the source '
      'pauses; songs the target lacks are counted', (tester) async {
    await boot(tester);
    final (:pixel, :tablet) = await connect(tester);
    final list = devicesOf(pixel);
    await flush(tester);
    expect(list.read(linkConnectDevicesProvider).activeId, 'p1');
    pixel.player.calls.clear();

    // Until the tablet says it started, the Pixel goes on.
    final hold = tablet.player.holdPlayQueue = Completer<void>();
    final reply = pixel.client.post(LinkOps.transfer, {'target': 'p2'});
    await flush(tester);
    expect(commandsTo('p2'), [LinkActions.playQueue]);
    expect(pixel.player.calls, isEmpty);
    hold.complete();
    await flush(tester);
    expect(((await reply)! as Map)['skipped'], 1);
    expect(tablet.player.played!.items.single.title, 'First');
    expect(tablet.player.played!.playing, isTrue);
    // A little behind where the source was, never ahead.
    expect(tablet.player.played!.position.inMilliseconds, lessThan(31000));
    expect(pixel.player.calls, ['pause']);
    expect(pixel.player.snapshot.playing, isFalse);
    await tester.pump(const Duration(milliseconds: 300));
    expect(list.read(linkConnectDevicesProvider).activeId, 'p2');
    expect(hostState().followedPhone, 'p2');
    // Nothing sounded here.
    expect(player.calls, isEmpty);
    await finish(tester);
  });

  testWidgets('a phone to this computer plays what it has, counts the rest '
      'and pauses the phone', (tester) async {
    await boot(tester);
    final (:pixel, tablet: _) = await connect(tester);
    final list = devicesOf(pixel);
    await flush(tester);
    pixel.player.calls.clear();

    expect(await transfer(tester, list, 'server-1'), isNull);
    expect(player.calls, contains('playQueue'));
    expect(player.playedQueue!.single.title, 'First');
    expect(player.playedPlaying, isTrue);
    expect(pixel.player.calls, contains('pause'));
    await finish(tester);
  });

  testWidgets('this computer to a phone: the phone starts first, then this '
      'computer pauses and shows that phone', (tester) async {
    await boot(tester);
    final (:pixel, :tablet) = await connect(tester, pixelPlays: false);
    player.emit(
      LinkPlayerSnapshot(
        queue: [playerItem('a')],
        index: 0,
        playing: true,
        positionMs: 5000,
        updatedMs: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    final list = devicesOf(pixel);
    await flush(tester);
    expect(list.read(linkConnectDevicesProvider).activeId, 'server-1');

    expect(await transfer(tester, list, 'p2'), isNull);
    expect(tablet.player.calls, contains('playQueue'));
    expect(player.calls, ['pause']);
    expect(hostState().followedPhone, 'p2');
    await finish(tester);
  });

  testWidgets('a phone chosen on this computer stays chosen when its '
      'playback moves to another phone', (tester) async {
    await boot(tester);
    final (pixel: _, tablet: _) = await connect(tester);
    final chosen = host().choosePhone('p1');
    await flush(tester);
    expect(await chosen, isTrue);
    expect(hostState().chosenPhone, 'p1');

    final moving = host().movePlayback('p2');
    await flush(tester);
    expect(await moving, 1);
    expect(hostState().chosenPhone, 'p2');
    expect(hostState().followedPhone, 'p2');
    await finish(tester);
  });

  testWidgets('a target that does not answer: the row shows the wait, a '
      'second move is refused, the source plays on', (tester) async {
    await boot(tester);
    final (:pixel, :tablet) = await connect(tester);
    final list = devicesOf(pixel);
    await flush(tester);
    pixel.player.calls.clear();
    final hold = tablet.player.holdPlayQueue = Completer<void>();

    final moving = list
        .read(linkConnectDevicesProvider.notifier)
        .transferTo('p2');
    Object? error;
    moving
        .then(
          (_) {},
          onError: (Object failure) {
            error = failure;
          },
        )
        .ignore();
    await flush(tester);
    expect(list.read(linkConnectDevicesProvider).transferringTo, 'p2');

    // A second transfer meanwhile, from another phone, is refused.
    Object? busy;
    tablet.client
        .post(LinkOps.transfer, {'target': 'server-1'})
        .then(
          (_) {},
          onError: (Object failure) {
            busy = failure;
          },
        )
        .ignore();
    await flush(tester);
    expect((busy! as LinkException).code, LinkDeviceErrors.busy);
    expect(await moveRefusal(tester, 'server-1'), LinkDeviceErrors.busy);

    await tester.pump(LinkDesktopHost.commandTimeout);
    await flush(tester);
    expect((error! as LinkException).code, LinkDeviceErrors.noAnswer);
    final devices = list.read(linkConnectDevicesProvider);
    expect(devices.transferringTo, isNull);
    expect(devices.error, isA<LinkException>());
    expect(pixel.player.calls, isEmpty);
    expect(pixel.player.snapshot.playing, isTrue);

    // It starts after all and is paused again: one player at a time.
    hold.complete();
    await flush(tester);
    expect(tablet.player.calls, containsAllInOrder(['playQueue', 'pause']));
    expect(player.calls, isEmpty);
    await finish(tester);
  });

  testWidgets('a source that refuses its pause keeps playing and the target '
      'stops again', (tester) async {
    var pause = true;
    await boot(tester);
    final (:pixel, :tablet) = await connect(
      tester,
      pixelAllows: (_, permission) =>
          permission != LinkPermission.player || pause,
    );
    // The Pixel lets this host control its player, then withdraws it
    // without telling: its own gate refuses the pause, and the refusal
    // names the Pixel, not the tablet.
    pause = false;
    expect(await moveRefusal(tester, 'p2'), LinkDeviceErrors.sourceRefused);
    expect(pixel.player.snapshot.playing, isTrue);
    expect(tablet.player.calls, containsAllInOrder(['playQueue', 'pause']));
    await finish(tester);
  });

  testWidgets('a source that leaves mid-move is paused when it is back, '
      'also minutes later', (tester) async {
    await boot(tester);
    final (:pixel, :tablet) = await connect(tester);
    final hold = tablet.player.holdPlayQueue = Completer<void>();
    final moving = host().movePlayback('p2');
    await flush(tester);

    // The Pixel loses its connection while the tablet looks songs up.
    pixel.client.setConnection(LinkConnectionState.disconnected);
    backend.connect(const [_tablet]);
    await flush(tester);
    hold.complete();
    await flush(tester);
    await tester.pump(LinkDesktopHost.sourcePauseWait);
    await flush(tester);
    expect(await moving, 1);
    expect(tablet.player.snapshot.playing, isTrue);
    expect(pixel.player.snapshot.playing, isTrue);

    // Back after the command wait: the client list first, as Rust sends
    // it, then the phone's own frames.
    await tester.pump(const Duration(minutes: 2));
    backend.connect(const [
      LinkClientInfo(
        deviceId: 'p1',
        name: 'Pixel',
        platform: 'android',
        connectedMs: 5,
      ),
      _tablet,
    ]);
    await flush(tester);
    pixel.client.setConnection(LinkConnectionState.connected);
    await flush(tester);
    expect(pixel.player.snapshot.playing, isFalse);
    expect(tablet.player.snapshot.playing, isTrue);
    await finish(tester);
  });

  testWidgets('a start that comes after a timed-out move is paused again, '
      'also when a refused move or a move elsewhere came between', (
    tester,
  ) async {
    await boot(tester);
    final (:pixel, :tablet) = await connect(tester);
    // Refused at once ('nobody'), then moved to this computer instead.
    for (final (between, code) in [
      ('nobody', LinkDeviceErrors.away),
      ('server-1', null),
    ]) {
      final hold = tablet.player.holdPlayQueue = Completer<void>();
      tablet.player.calls.clear();
      final first = moveRefusalAfter('p2');
      await flush(tester);
      await tester.pump(LinkDesktopHost.commandTimeout);
      await flush(tester);
      expect(await first, LinkDeviceErrors.noAnswer);
      expect(await moveRefusal(tester, between), code);
      hold.complete();
      await flush(tester);
      expect(tablet.player.calls, containsAllInOrder(['playQueue', 'pause']));
      expect(tablet.player.snapshot.playing, isFalse, reason: between);
    }
    // The music went to this computer only.
    expect(pixel.player.snapshot.playing, isFalse);
    expect(player.playedPlaying, isTrue);
    await finish(tester);
  });

  /// A move to the tablet that it starts while away, given up on; the
  /// tablet back [after] that, with [meanwhile] done first.
  Future<({LinkBridgedPhone pixel, LinkBridgedPhone tablet})> startedAway(
    WidgetTester tester, {
    required Duration after,
    Future<void> Function(LinkBridgedPhone pixel)? meanwhile,
  }) async {
    final (:pixel, :tablet) = await connect(tester);
    final hold = tablet.player.holdPlayQueue = Completer<void>();
    final refused = moveRefusalAfter('p2');
    await flush(tester);
    tablet.client.setConnection(LinkConnectionState.disconnected);
    backend.connect(const [_pixel]);
    await flush(tester);
    hold.complete();
    await flush(tester);
    await tester.pump(LinkDesktopHost.commandTimeout);
    await flush(tester);
    expect(await refused, LinkDeviceErrors.noAnswer);
    expect(tablet.player.snapshot.playing, isTrue);

    await meanwhile?.call(pixel);
    await tester.pump(after);
    backend.connect(const [
      _pixel,
      LinkClientInfo(
        deviceId: 'p2',
        name: 'Tablet',
        platform: 'android',
        connectedMs: 7,
      ),
    ]);
    await flush(tester);
    tablet.client.setConnection(LinkConnectionState.connected);
    await flush(tester);
    // The start is never sent again.
    expect(commandsTo('p2').where((sent) => sent == LinkActions.playQueue), [
      LinkActions.playQueue,
    ]);
    return (pixel: pixel, tablet: tablet);
  }

  testWidgets('a target that started the moved song while away is paused '
      'when back within minutes while the source still plays', (tester) async {
    await boot(tester);
    final (:pixel, :tablet) = await startedAway(
      tester,
      after: const Duration(minutes: 2),
    );
    expect(tablet.player.snapshot.playing, isFalse);
    expect(pixel.player.snapshot.playing, isTrue);
    await finish(tester);
  });

  testWidgets('a target that started the moved song while away is paused '
      'when back while the song plays where it went next', (tester) async {
    await boot(tester);
    final (:pixel, :tablet) = await startedAway(
      tester,
      after: const Duration(minutes: 2),
      // Told nothing moved, the person sends the music to this computer,
      // whose player then says it plays that song.
      meanwhile: (_) async {
        expect(await moveRefusal(tester, 'server-1'), isNull);
        final song = player.playedQueue![player.playedIndex!];
        player.emit(
          LinkPlayerSnapshot(
            queue: [LinkPlayerItem.fromMediaItem(song.toMediaItem())],
            index: 0,
            playing: true,
            updatedMs: 0,
          ),
        );
        await flush(tester);
      },
    );
    expect(commandsTo('p2'), [LinkActions.playQueue, LinkActions.pause]);
    expect(tablet.player.snapshot.playing, isFalse);
    expect(pixel.player.snapshot.playing, isFalse);
    expect(player.playedPlaying, isTrue);
    await finish(tester);
  });

  for (final (left, after, pixelPlays) in [
    ('when it plays alone', const Duration(minutes: 2), false),
    ('after the owed pause ran out', const Duration(minutes: 11), true),
  ]) {
    testWidgets('a target that started the moved song while away is not '
        'paused $left', (tester) async {
      await boot(tester);
      final (:pixel, :tablet) = await startedAway(
        tester,
        after: after,
        meanwhile: pixelPlays ? null : (pixel) => pixel.player.pause(),
      );
      expect(commandsTo('p2'), [LinkActions.playQueue]);
      expect(tablet.player.snapshot.playing, isTrue);
      expect(pixel.player.snapshot.playing, pixelPlays);
      await finish(tester);
    });
  }

  testWidgets('a target back an hour after a start given up on keeps its '
      'own queue and is not paused', (tester) async {
    await boot(tester);
    backend.connect(const [_pixel, _tablet]);
    await flush(tester);
    final pixel = LinkBridgedPhone(
      backend,
      'p1',
      hostFeatures: const [LinkHostFeatures.connectDevices],
      tracks: [LinkLocalTrack(_first)],
    );
    phones.add(pixel);
    pixel.player.update(
      LinkPhoneSnapshot(queue: [linkMediaItem(_first)], index: 0),
    );
    await pixel.player.play();
    // The tablet takes commands, but nothing reaches it.
    rawAnnounce('p2');
    await flush(tester);
    final moving = moveRefusalAfter('p2');
    await flush(tester);
    await tester.pump(LinkDesktopHost.commandTimeout);
    await flush(tester);
    expect(await moving, LinkDeviceErrors.noAnswer);
    backend.connect(const [_pixel]);
    await flush(tester);

    // An hour later the tablet is back, playing a song of its own.
    await tester.pump(const Duration(hours: 1));
    final mine = _song('mine', 'Mine');
    final tablet = LinkBridgedPhone(
      backend,
      'p2',
      hostFeatures: const [LinkHostFeatures.connectDevices],
      tracks: [LinkLocalTrack(_song('first-2', 'First')), LinkLocalTrack(mine)],
    );
    phones.add(tablet);
    tablet.client.setConnection(LinkConnectionState.disconnected);
    await flush(tester);
    tablet.player.update(
      LinkPhoneSnapshot(queue: [linkMediaItem(mine)], index: 0),
    );
    await tablet.player.play();
    backend.connect(const [
      _pixel,
      LinkClientInfo(
        deviceId: 'p2',
        name: 'Tablet',
        platform: 'android',
        connectedMs: 9,
      ),
    ]);
    await flush(tester);
    tablet.player.calls.clear();
    tablet.client.setConnection(LinkConnectionState.connected);
    await flush(tester);
    expect(commandsTo('p2'), [LinkActions.playQueue]);
    expect(tablet.player.calls, isNot(contains('playQueue')));
    expect(tablet.player.calls, isNot(contains('pause')));
    expect(tablet.player.snapshot.queue.single.title, 'Mine');
    expect(tablet.player.snapshot.playing, isTrue);
    await finish(tester);
  });

  testWidgets('a connected source that does not answer its pause owes it: '
      'the move ends in time and the source is paused once heard again', (
    tester,
  ) async {
    await boot(tester);
    backend.connect(const [_pixel, _tablet]);
    await flush(tester);
    rawPhonePlays('p1');
    final tablet = LinkBridgedPhone(
      backend,
      'p2',
      hostFeatures: const [LinkHostFeatures.connectDevices],
      tracks: [LinkLocalTrack(_song('first-2', 'First'))],
    );
    phones.add(tablet);
    await flush(tester);
    var done = false;
    host().movePlayback('p2').then((_) => done = true).ignore();
    await flush(tester);
    expect(tablet.player.snapshot.playing, isTrue);
    // Well within the 20 s a request may last.
    await tester.pump(LinkDesktopHost.sourcePauseWait);
    await flush(tester);
    expect(done, isTrue);
    expect(commandsTo('p1'), [LinkActions.pause]);

    // Heard playing the song that moved: paused again. Later states do not.
    rawPhonePlays('p1');
    await flush(tester);
    expect(commandsTo('p1'), [LinkActions.pause, LinkActions.pause]);
    rawPhonePlays('p1');
    await flush(tester);
    expect(commandsTo('p1'), hasLength(2));
    await tester.pump(LinkDesktopHost.commandTimeout);
    await finish(tester);
  });

  testWidgets('taking another phone\'s music from its own row moves it in '
      'two steps: this phone starts, the other owes its pause', (tester) async {
    await boot(tester);
    backend.connect(const [_pixel, _tablet]);
    await flush(tester);
    rawPhonePlays('p1');
    final tablet = LinkBridgedPhone(
      backend,
      'p2',
      hostFeatures: const [LinkHostFeatures.connectDevices],
      tracks: [LinkLocalTrack(_song('first-2', 'First'))],
    );
    phones.add(tablet);
    final list = devicesOf(tablet);
    await flush(tester);
    await tester.pump(LinkDesktopHost.stateDelay);
    await flush(tester);
    expect(list.read(linkConnectDevicesProvider).activeId, 'p1');

    final taking = list
        .read(linkConnectDevicesProvider.notifier)
        .transferTo('p2');
    await flush(tester);
    // Another move meanwhile waits its turn.
    expect(await moveRefusal(tester, 'server-1'), LinkDeviceErrors.busy);
    await tester.pump(LinkDesktopHost.sourcePauseWait);
    await flush(tester);
    expect(await taking, 0);
    expect(tablet.player.snapshot.playing, isTrue);
    expect(commandsTo('p1'), [LinkActions.pause]);
    rawPhonePlays('p1');
    await flush(tester);
    expect(commandsTo('p1'), [LinkActions.pause, LinkActions.pause]);
    await tester.pump(LinkDesktopHost.commandTimeout);
    await finish(tester);
  });

  testWidgets('music paused long ago does not move; a locked queue refuses '
      'a move and the source plays on', (tester) async {
    await boot(tester);
    final (:pixel, :tablet) = await connect(tester);
    tablet.queueLocked = true;
    expect(await moveRefusal(tester, 'p2'), LinkDeviceErrors.locked);
    expect(tablet.player.snapshot.playing, isFalse);
    expect(pixel.player.snapshot.playing, isTrue);
    tablet.queueLocked = false;

    // Paused a minute ago: it moves, and the tablet plays.
    await pixel.player.pause();
    await flush(tester);
    await tester.pump(const Duration(minutes: 1));
    expect(await moveRefusal(tester, 'p2'), isNull);
    expect(tablet.player.snapshot.playing, isTrue);
    expect(pixel.player.snapshot.playing, isFalse);

    // Paused longer ago than that: nothing moves.
    await tablet.player.pause();
    await flush(tester);
    await tester.pump(
      LinkDesktopHost.moveSourceRecent + const Duration(seconds: 1),
    );
    expect(await moveRefusal(tester, 'p1'), LinkDeviceErrors.nothing);
    expect(pixel.player.snapshot.playing, isFalse);
    await finish(tester);
  });

  testWidgets('a waiting command goes again on a new connection only, with '
      'the same id', (tester) async {
    await boot(tester);
    backend.connect(const [_pixel, _tablet]);
    await flush(tester);
    rawPhonePlays('p1');
    rawAnnounce('p2');
    await flush(tester);
    final moving = moveRefusalAfter('p2');
    await flush(tester);
    expect(commandsTo('p2'), [LinkActions.playQueue]);

    // The same connection says it again: nothing is sent twice.
    rawAnnounce('p2');
    await flush(tester);
    expect(commandsTo('p2'), hasLength(1));

    backend.connect(const [
      _pixel,
      LinkClientInfo(
        deviceId: 'p2',
        name: 'Tablet',
        platform: 'android',
        connectedMs: 9,
      ),
    ]);
    await flush(tester);
    rawAnnounce('p2');
    await flush(tester);
    final sent = [
      for (final entry in backend.sent)
        if (entry.deviceId == 'p2' &&
            entry.message['type'] == LinkMessageTypes.command)
          entry.message[LinkQueueControl.commandId],
    ];
    expect(sent, hasLength(2));
    expect(sent.toSet(), hasLength(1));
    await tester.pump(LinkDesktopHost.commandTimeout);
    await flush(tester);
    expect(await moving, LinkDeviceErrors.noAnswer);
    await finish(tester);
  });

  testWidgets('songs relayed to another phone go 200 at most, around the '
      'chosen one', (tester) async {
    await boot(tester);
    final (:pixel, tablet: _) = await connect(tester, pixelPlays: false);
    final queue = [
      for (var i = 0; i < 250; i++)
        TrackRef(title: 'Song $i', artist: 'Band').toJson(),
    ];
    for (final (op, index) in [
      (LinkOps.handoffPlay, 230),
      (LinkOps.queueAdd, null),
    ]) {
      pixel.client.post(op, {
        'queue': queue,
        'index': ?index,
        'target': 'p2',
      }).ignore();
      await flush(tester);
      final sent = backend.sent
          .lastWhere(
            (entry) =>
                entry.deviceId == 'p2' &&
                entry.message['type'] == LinkMessageTypes.command,
          )
          .message;
      final args = sent['args'] as Map<String, dynamic>;
      final songs = (args['queue'] as List).cast<Map<String, dynamic>>();
      expect(songs, hasLength(LinkDesktopHost.phoneQueueChunk), reason: op);
      expect(args[LinkQueueControl.relayed], isTrue, reason: op);
      if (index != null) {
        expect(songs[args['index'] as int]['title'], 'Song $index');
      }
    }
    await tester.pump(LinkDesktopHost.commandTimeout);
    await finish(tester);
  });

  testWidgets('a phone that cannot take a queue cannot move music to '
      'itself', (tester) async {
    await boot(tester);
    final (pixel: _, tablet: _) = await connect(tester);
    final old = LinkHostBridgeClient(
      backend,
      'p3',
      features: const [LinkHostFeatures.connectDevices],
    );
    backend.connect(const [
      _pixel,
      _tablet,
      LinkClientInfo(deviceId: 'p3', name: 'Old Phone', platform: 'android'),
    ]);
    await flush(tester);
    backend.message('p3', {
      'type': LinkQueueControl.clientFeatures,
      'features': const <String>[],
      LinkQueueControl.allows: [
        for (final permission in LinkPermission.values) permission.wire,
      ],
    });
    await flush(tester);
    Object? error;
    old
        .post(LinkOps.transfer, {'target': 'p3'})
        .then(
          (_) {},
          onError: (Object failure) {
            error = failure;
          },
        )
        .ignore();
    await flush(tester);
    expect((error! as LinkException).code, LinkDeviceErrors.cannotPlay);
    await old.close();
    await finish(tester);
  });

  testWidgets('a phone that lets this host but not other phones reach it '
      'takes moves from this computer only', (tester) async {
    await boot(tester);
    final (:pixel, :tablet) = await connect(
      tester,
      tabletAllows: (_, permission) => permission != LinkPermission.relay,
    );
    final list = devicesOf(pixel);
    await flush(tester);
    expect(
      (await transfer(tester, list, 'p2'))! as LinkException,
      isA<LinkException>().having(
        (e) => e.code,
        'code',
        LinkDeviceErrors.refused,
      ),
    );
    expect(tablet.player.calls, isEmpty);
    expect(await moveRefusal(tester, 'p2'), isNull);
    expect(tablet.player.snapshot.playing, isTrue);
    await tester.pump(LinkDesktopHost.sourcePauseWait);
    await finish(tester);
  });

  testWidgets('the computer\'s handoff to its chosen phone and a move wait '
      'for each other', (tester) async {
    await boot(tester);
    final (pixel: _, :tablet) = await connect(tester, pixelPlays: false);
    player.emit(
      LinkPlayerSnapshot(
        queue: [playerItem('a')],
        index: 0,
        playing: true,
        updatedMs: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    await flush(tester);
    tablet.player.holdPlayQueue = Completer<void>();
    final moving = moveRefusalAfter('p2');
    await flush(tester);
    expect(await host().choosePhone('p1'), isFalse);
    tablet.player.holdPlayQueue!.complete();
    await flush(tester);
    expect(await moving, isNull);
    await finish(tester);
  });

  testWidgets('nothing to move, and any move during Play together, are '
      'refused in plain words', (tester) async {
    await boot(tester);
    final (pixel: _, :tablet) = await connect(tester, pixelPlays: false);

    expect(await moveRefusal(tester, 'p2'), LinkDeviceErrors.nothing);

    backend.request(
      LinkTogetherOps.start,
      deviceId: 'p1',
      args: {'session': 'session-1', 'role': 'leader'},
    );
    await flush(tester);
    expect(hostState().togetherPhone, 'p1');
    expect(await moveRefusal(tester, 'p2'), LinkDeviceErrors.cannotPlay);
    // Taking what the Pixel plays is a move too.
    Object? taken;
    tablet.client
        .get(LinkOps.handoffCurrent, {'target': 'p1'})
        .then(
          (_) {},
          onError: (Object failure) {
            taken = failure;
          },
        )
        .ignore();
    await flush(tester);
    expect((taken! as LinkException).code, LinkDeviceErrors.cannotPlay);
    await finish(tester);
  });
}
