import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/link/features/link_connect_devices.dart';
import 'package:mornye/services/link/features/link_phone_client.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_protocol.dart';

import 'support/link_fakes.dart';

Map<String, dynamic> _devices({
  String? activeId,
  String? targetId,
  List<Map<String, dynamic>> devices = const [],
}) => {'activeId': activeId, 'targetId': targetId, 'devices': devices};

void main() {
  group('connect.devices', () {
    test(
      'does not request devices when the host omitted the feature list',
      () async {
        final client = FakeLinkClient();
        final container = ProviderContainer(
          overrides: [linkPhoneClientProvider.overrideWithValue(client)],
        );
        addTearDown(container.dispose);

        expect(
          container
              .read(linkConnectDevicesProvider(linkTestServer.serverId))
              .enabled,
          isFalse,
        );
        await Future<void>.delayed(Duration.zero);

        expect(client.gets, isEmpty);
      },
    );

    test(
      'a new welcome can enable or remove devices on a live pairing',
      () async {
        final features = <String>[];
        final client = FakeLinkClient(
          server: linkTestServer.copyWith(features: features),
          onGet: (op, _) => _devices(activeId: 'window'),
        );
        final container = ProviderContainer(
          overrides: [linkPhoneClientProvider.overrideWithValue(client)],
        );
        addTearDown(client.close);
        addTearDown(container.dispose);
        final provider = linkConnectDevicesProvider(linkTestServer.serverId);
        container.listen(provider, (_, _) {});
        expect(container.read(provider).enabled, isFalse);

        client.setConnection(LinkConnectionState.disconnected);
        features.add(LinkHostFeatures.connectDevices);
        client.setConnection(LinkConnectionState.connected);
        await container.pump();
        expect(container.read(provider).enabled, isTrue);
        await pumpEventQueue();
        expect(client.gets, [LinkOps.devices]);
        expect(container.read(provider).activeId, 'window');

        client.setConnection(LinkConnectionState.disconnected);
        features.clear();
        client.setConnection(LinkConnectionState.connected);
        await container.pump();
        expect(container.read(provider).enabled, isFalse);
        expect(container.read(provider).activeId, isNull);
        expect(client.gets, [LinkOps.devices]);
      },
    );

    test('reads devices and applies devices push frames', () async {
      final response = _devices(
        devices: [
          {
            'id': 'browser-1',
            'name': 'Browser',
            'kind': 'browser',
            'canPlay': true,
            'active': false,
            'self': false,
            'extra': 'ignored',
          },
        ],
      );
      final client = FakeLinkClient(
        server: linkTestServer.copyWith(
          features: const [LinkHostFeatures.connectDevices],
        ),
        onGet: (op, _) => op == LinkOps.devices ? response : null,
      );
      final container = ProviderContainer(
        overrides: [linkPhoneClientProvider.overrideWithValue(client)],
      );
      addTearDown(container.dispose);

      final initial = container.read(
        linkConnectDevicesProvider(linkTestServer.serverId),
      );
      expect(initial.enabled, isTrue);
      await Future<void>.delayed(Duration.zero);

      var state = container.read(
        linkConnectDevicesProvider(linkTestServer.serverId),
      );
      expect(client.gets, [LinkOps.devices]);
      expect(state.activeId, isNull);
      expect(state.targetId, isNull);
      expect(state.devices.single.kind, 'browser');

      client.push({
        'type': LinkMessageTypes.devices,
        ..._devices(
          activeId: 'mornye-1',
          targetId: 'browser-1',
          devices: [
            {
              'id': 'mornye-1',
              'name': 'Mornye',
              'kind': 'mornye',
              'canPlay': true,
              'active': true,
              'self': true,
            },
          ],
        ),
      });
      state = container.read(
        linkConnectDevicesProvider(linkTestServer.serverId),
      );
      expect(state.activeId, 'mornye-1');
      expect(state.targetId, 'browser-1');
      expect(state.selectedId, 'mornye-1');
      expect(state.devices.single.self, isTrue);
    });

    test('selects the active device when the host has no targetId', () {
      final state = LinkConnectDevicesState.fromJson(
        _devices(
          activeId: 'mornye-1',
          devices: [
            {
              'id': 'mornye-1',
              'name': 'Mornye',
              'kind': 'mornye',
              'canPlay': true,
              'active': true,
              'self': true,
            },
          ],
        ),
        enabled: true,
      )!;

      expect(state.targetId, isNull);
      expect(state.selectedId, 'mornye-1');
    });

    test('transfer posts the selected target and stores the reply', () async {
      final client = FakeLinkClient(
        server: linkTestServer.copyWith(
          features: const [LinkHostFeatures.connectDevices],
        ),
        onGet: (op, _) => op == LinkOps.devices ? _devices() : null,
        onPost: (op, body) =>
            op == LinkOps.transfer && body['target'] == 'cast-1'
            ? _devices(activeId: 'cast-1', targetId: 'cast-1')
            : null,
      );
      final container = ProviderContainer(
        overrides: [linkPhoneClientProvider.overrideWithValue(client)],
      );
      addTearDown(container.dispose);
      container.read(linkConnectDevicesProvider(linkTestServer.serverId));
      await Future<void>.delayed(Duration.zero);

      await container
          .read(linkConnectDevicesProvider(linkTestServer.serverId).notifier)
          .transferTo('cast-1');

      expect(client.posts.single.op, LinkOps.transfer);
      expect(client.posts.single.body, {'target': 'cast-1'});
      expect(
        container
            .read(linkConnectDevicesProvider(linkTestServer.serverId))
            .selectedId,
        'cast-1',
      );
    });

    test(
      'target helpers preserve legacy requests and add explicit targets',
      () {
        expect(linkTargetBody({'action': 'pause'}, null), {'action': 'pause'});
        expect(linkTargetBody({'action': 'pause'}, 'cast-1'), {
          'action': 'pause',
          'target': 'cast-1',
        });
        expect(linkTargetQuery(const {}, null), isEmpty);
        expect(linkTargetQuery(const {}, 'cast-1'), {'target': 'cast-1'});
      },
    );

    test('ignores malformed and unknown device fields safely', () {
      final state = LinkConnectDevicesState.fromJson({
        'activeId': 7,
        'targetId': null,
        'devices': [
          null,
          {'name': 'Missing id'},
          {
            'id': 'unknown-1',
            'kind': 'future-kind',
            'canPlay': true,
            'state': {'playing': true},
          },
        ],
      }, enabled: true)!;
      expect(state.activeId, isNull);
      expect(state.targetId, isNull);
      expect(state.devices, hasLength(1));
      expect(state.devices.single.kind, 'future-kind');
      expect(state.devices.single.state?.playing, isTrue);
    });
  });

  group('linkConnectDeviceListedElsewhere', () {
    LinkConnectDevice device(String id, String kind) => LinkConnectDevice(
      id: id,
      name: 'Mornye on Linux',
      kind: kind,
      canPlay: true,
      active: false,
      self: false,
    );

    test('hides a paired computer whose own devices are listed', () {
      expect(
        linkConnectDeviceListedElsewhere(
          device(linkPeerDeviceId('media'), 'mornye'),
          {'mac', 'media'},
        ),
        isTrue,
      );
    });

    test('hides a computer that paired with the host as its client', () {
      expect(
        linkConnectDeviceListedElsewhere(device('phone:media', 'mornye'), {
          'mac',
          'media',
        }),
        isTrue,
      );
    });

    test('keeps a phone even when its ID matches a listed host', () {
      expect(
        linkConnectDeviceListedElsewhere(device('phone:media', 'phone'), {
          'media',
        }),
        isFalse,
      );
    });

    test('keeps a computer the phone does not list on its own', () {
      expect(
        linkConnectDeviceListedElsewhere(
          device(linkPeerDeviceId('media'), 'mornye'),
          {'mac'},
        ),
        isFalse,
      );
    });

    test('keeps every other kind of device', () {
      expect(
        linkConnectDeviceListedElsewhere(device('media', 'window'), {'media'}),
        isFalse,
      );
    });
  });
}
