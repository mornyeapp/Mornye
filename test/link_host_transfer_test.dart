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

    final reply = pixel.client.post(LinkOps.transfer, {'target': 'p2'});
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
    // without telling: its own gate refuses the pause.
    pause = false;
    expect(await moveRefusal(tester, 'p2'), LinkDeviceErrors.refused);
    expect(pixel.player.snapshot.playing, isTrue);
    expect(tablet.player.calls, containsAllInOrder(['playQueue', 'pause']));
    await finish(tester);
  });

  testWidgets('a source that leaves mid-move is paused when it is back', (
    tester,
  ) async {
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
    expect(await moving, 1);
    expect(tablet.player.snapshot.playing, isTrue);
    expect(pixel.player.snapshot.playing, isTrue);

    pixel.client.setConnection(LinkConnectionState.connected);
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
    expect(pixel.player.snapshot.playing, isFalse);
    expect(tablet.player.snapshot.playing, isTrue);
    await finish(tester);
  });

  testWidgets('nothing to move, and any move during Play together, are '
      'refused in plain words', (tester) async {
    await boot(tester);
    final (pixel: _, tablet: _) = await connect(tester, pixelPlays: false);

    expect(await moveRefusal(tester, 'p2'), LinkDeviceErrors.nothing);

    backend.request(
      LinkTogetherOps.start,
      deviceId: 'p1',
      args: {'session': 'session-1', 'role': 'leader'},
    );
    await flush(tester);
    expect(hostState().togetherPhone, 'p1');
    expect(await moveRefusal(tester, 'p2'), LinkDeviceErrors.cannotPlay);
    await finish(tester);
  });
}
