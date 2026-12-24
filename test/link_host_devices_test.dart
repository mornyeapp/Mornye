import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/services/link/desktop/link_desktop_backend.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart';
import 'package:mornye/services/link/desktop/link_player.dart';
import 'package:mornye/services/link/features/link_connect_devices.dart';
import 'package:mornye/services/link/features/link_phone_client.dart';
import 'package:mornye/services/link/features/link_phone_player.dart';
import 'package:mornye/services/link/link_permissions.dart';
import 'package:mornye/services/link/link_protocol.dart';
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

void main() {
  late FakeLinkBackend backend;
  late FakeLinkPlayer player;
  late ProviderContainer container;
  final phones = <LinkBridgedPhone>[];

  setUp(() {
    debugDesktopPlatformOverride = true;
    backend = FakeLinkBackend()
      ..catalogSongs = 1
      ..deviceList = [
        const LinkPairedDevice(
          deviceId: 'p1',
          name: 'Pixel',
          platform: 'android',
        ),
        const LinkPairedDevice(
          deviceId: 'p2',
          name: 'Tablet',
          platform: 'android',
        ),
      ];
    player = FakeLinkPlayer();
  });

  tearDown(() async {
    for (final phone in phones) {
      await phone.close();
    }
    phones.clear();
    debugDesktopPlatformOverride = null;
  });

  Future<void> flush(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump();
    }
  }

  LinkDesktopHost host() => container.read(linkDesktopHostProvider.notifier);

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
    container.read(linkDesktopHostProvider);
    await flush(tester);
  }

  /// Connects [clients]; the new phone among them runs the phone session.
  Future<LinkBridgedPhone> connect(WidgetTester tester) async {
    backend.connect(const [_pixel, _tablet]);
    await flush(tester);
    final phone = LinkBridgedPhone(
      backend,
      'p1',
      hostFeatures: const [LinkHostFeatures.connectDevices],
    );
    phones.add(phone);
    await flush(tester);
    return phone;
  }

  /// Ends a test with no timer left behind.
  Future<void> finish(WidgetTester tester) async {
    for (final phone in phones) {
      await phone.close();
    }
    phones.clear();
    container.dispose();
    await tester.pump();
  }

  Future<T> ask<T>(WidgetTester tester, Future<T> request) async {
    var done = false;
    request
        .then((_) => done = true, onError: (Object _) => done = true)
        .ignore();
    await flush(tester);
    expect(done, isTrue, reason: 'the host did not answer');
    return request;
  }

  List<Map<String, dynamic>> devicesSentTo(String deviceId) => [
    for (final sent in backend.sent)
      if (sent.deviceId == deviceId &&
          sent.message['type'] == LinkMessageTypes.devices)
        sent.message,
  ];

  Map<String, dynamic> row(Map<String, dynamic> payload, String id) =>
      ((payload['devices'] as List).cast<Map<String, dynamic>>()).firstWhere(
        (device) => device['id'] == id,
      );

  void tabletPlays({bool playing = true}) => backend.message('p2', {
    'type': LinkMessageTypes.playerState,
    'state': LinkPlayerState(
      track: const TrackRef(title: 'Secret', artist: 'Band'),
      playing: playing,
      positionMs: 1000,
      updatedMs: DateTime.now().millisecondsSinceEpoch,
    ).toJson(),
  });

  testWidgets('lists this phone, this host and the other phones as each '
      'phone sees them', (tester) async {
    await boot(tester);
    final pixel = await connect(tester);
    final list =
        await ask(tester, pixel.client.get(LinkOps.devices))
            as Map<String, dynamic>;

    expect(list['targetId'], 'server-1');
    expect(list.containsKey('activeId'), isFalse);
    expect(
      [
        for (final device
            in (list['devices'] as List).cast<Map<String, dynamic>>())
          device['id'],
      ],
      ['p1', 'server-1', 'p2'],
    );
    expect(row(list, 'p1'), containsPair('self', true));
    expect(row(list, 'p1'), containsPair('canPlay', true));
    expect(row(list, 'server-1'), containsPair('name', 'Studio'));
    // Drawn as a computer by every phone that reads the list.
    expect(row(list, 'server-1'), containsPair('kind', 'window'));
    expect(row(list, 'server-1'), containsPair('canPlay', true));
    expect(row(list, 'p2'), containsPair('kind', 'phone'));
    // The tablet never said it answers commands: it cannot be a target.
    expect(row(list, 'p2'), containsPair('canPlay', false));
    expect(row(list, 'p2'), containsPair('why', LinkDeviceWhy.update));
    expect(row(list, 'p2'), containsPair('self', false));
    expect(row(list, 'server-1').containsKey('why'), isFalse);
    await finish(tester);
  });

  testWidgets('a phone that read the list hears when another one sounds, '
      'but not what it plays; one that never asked hears nothing', (
    tester,
  ) async {
    await boot(tester);
    final pixel = await connect(tester);
    await ask(tester, pixel.client.get(LinkOps.devices));
    final pushes = <Map<String, dynamic>>[];
    final subscription = pixel.client.messages
        .where((message) => message['type'] == LinkMessageTypes.devices)
        .listen(pushes.add);
    addTearDown(subscription.cancel);

    // The tablet granted nothing: the pixel hears nothing of its playing.
    tabletPlays();
    await tester.pump(const Duration(milliseconds: 300));
    for (final push in pushes) {
      expect(push.containsKey('activeId'), isFalse);
      expect(row(push, 'p2').containsKey('state'), isFalse);
    }
    expect(devicesSentTo('p2'), isEmpty);

    // It answers commands but lets nobody reach its player, then lets this
    // host only: still nothing for the pixel.
    for (final allows in [
      null,
      [LinkPermission.player.wire],
    ]) {
      backend.message('p2', {
        'type': LinkQueueControl.clientFeatures,
        'features': [LinkQueueControl.phoneFeature],
        LinkQueueControl.allows: ?allows,
      });
      await tester.pump(const Duration(milliseconds: 300));
      expect(row(pushes.last, 'p2'), containsPair('canPlay', false));
      expect(
        row(pushes.last, 'p2'),
        containsPair('why', LinkDeviceWhy.notAllowed),
      );
      expect(row(pushes.last, 'p2').containsKey('state'), isFalse);
      expect(pushes.last.containsKey('activeId'), isFalse);
    }

    // Once it lets other phones reach it, they see that it plays, not what.
    backend.message('p2', {
      'type': LinkQueueControl.clientFeatures,
      'features': [LinkQueueControl.phoneFeature],
      LinkQueueControl.allows: [
        LinkPermission.player.wire,
        LinkPermission.relay.wire,
      ],
    });
    await tester.pump(const Duration(milliseconds: 300));
    expect(row(pushes.last, 'p2'), containsPair('canPlay', true));
    expect(pushes.last['activeId'], 'p2');
    final tablet = row(pushes.last, 'p2');
    expect((tablet['state'] as Map)['playing'], isTrue);
    expect((tablet['state'] as Map).containsKey('track'), isFalse);

    // Its position moving on tells nothing new.
    final told = pushes.length;
    tabletPlays();
    await tester.pump(const Duration(milliseconds: 300));
    expect(pushes, hasLength(told));

    // Paused, it still holds the song: it stays the active device.
    tabletPlays(playing: false);
    await tester.pump(const Duration(milliseconds: 300));
    expect(pushes.last['activeId'], 'p2');

    // This computer starts: it sounds now.
    player.emit(
      LinkPlayerSnapshot(
        queue: [playerItem('a')],
        index: 0,
        playing: true,
        updatedMs: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(pushes.last['activeId'], 'server-1');
    expect((row(pushes.last, 'server-1')['state'] as Map)['track'], isNotNull);

    // Without this host's `player` the tablet is no target.
    await host().setPermissions('p2', {LinkPermission.catalog});
    await tester.pump(const Duration(milliseconds: 300));
    expect(row(pushes.last, 'p2'), containsPair('canPlay', false));
    expect(row(pushes.last, 'p2'), containsPair('why', LinkDeviceWhy.offHere));

    // A new connection of the pixel hears nothing until it reads again.
    final before = pushes.length;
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
    tabletPlays();
    await tester.pump(const Duration(milliseconds: 300));
    expect(pushes, hasLength(before));
    await finish(tester);
  });

  testWidgets('a phone before 5.5.6 reads the list but never says what it '
      'allows: it sees itself and this host and reaches no other phone', (
    tester,
  ) async {
    await boot(tester);
    final pixel = await connect(tester);
    tabletPlays();
    await flush(tester);
    final old = LinkHostBridgeClient(
      backend,
      'p2',
      features: const [LinkHostFeatures.connectDevices],
    );
    final list =
        await ask(tester, old.get(LinkOps.devices)) as Map<String, dynamic>;
    expect(
      [
        for (final device
            in (list['devices'] as List).cast<Map<String, dynamic>>())
          device['id'],
      ],
      ['p2', 'server-1'],
    );
    expect(list.containsKey('activeId'), isTrue);
    expect(list['activeId'], 'p2');
    for (final (op, args) in [
      (LinkOps.command, const LinkCommand(LinkActions.pause).toJson()),
      (LinkOps.handoffCurrent, const <String, Object>{}),
      (LinkOps.transfer, const <String, Object>{}),
    ]) {
      Object? error;
      await ask(
        tester,
        old
            .post(op, {...args, 'target': 'p1'})
            .then(
              (_) {},
              onError: (Object failure) {
                error = failure;
              },
            ),
      );
      expect(
        (error! as LinkException).code,
        LinkDeviceErrors.unsupported,
        reason: op,
      );
    }
    expect(pixel.player.calls, isNot(contains('pause')));
    await old.close();
    await finish(tester);
  });

  testWidgets('the phone client reads the list and follows its pushes', (
    tester,
  ) async {
    await boot(tester);
    final pixel = await connect(tester);
    final phone = ProviderContainer(
      overrides: [linkPhoneClientProvider.overrideWithValue(pixel.client)],
    );
    addTearDown(phone.dispose);
    final devicesProvider = linkConnectDevicesProvider(
      pixel.client.server.serverId,
    );
    phone.listen(devicesProvider, (_, _) {});
    await flush(tester);
    var devices = phone.read(devicesProvider);
    expect(devices.enabled, isTrue);
    expect(devices.loading, isFalse);
    expect(
      [for (final device in devices.devices) device.id],
      ['p1', 'server-1', 'p2'],
    );
    expect(devices.devices.first.self, isTrue);
    expect(devices.activeId, isNull);

    // The phone's own song, paused, keeps its row checked.
    pixel.player.update(
      LinkPhoneSnapshot(
        queue: [linkMediaItem(linkLocalMedia('x', title: 'Mine'))],
        index: 0,
      ),
    );
    await pixel.player.play();
    await tester.pump(const Duration(milliseconds: 300));
    await pixel.player.pause();
    await tester.pump(const Duration(milliseconds: 300));
    devices = phone.read(devicesProvider);
    expect(devices.activeId, 'p1');
    expect(devices.devices.first.state?.track?.title, 'Mine');
    phone.dispose();
    await finish(tester);
  });

  testWidgets('a phone of a host that does not announce the list asks for '
      'none and names no device', (tester) async {
    await boot(tester);
    backend.connect(const [_pixel, _tablet]);
    await flush(tester);
    // As an older host, or this one before it announces the feature.
    final pixel = LinkBridgedPhone(backend, 'p1');
    phones.add(pixel);
    final phone = ProviderContainer(
      overrides: [linkPhoneClientProvider.overrideWithValue(pixel.client)],
    );
    addTearDown(phone.dispose);
    final devicesProvider = linkConnectDevicesProvider(
      pixel.client.server.serverId,
    );
    phone.listen(devicesProvider, (_, _) {});
    await flush(tester);
    expect(phone.read(devicesProvider).enabled, isFalse);
    expect(pixel.client.asked, isEmpty);
    expect(devicesSentTo('p1'), isEmpty);
    phone.dispose();
    await finish(tester);
  });
}
