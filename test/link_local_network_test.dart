import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/link/client/link_client_discovery.dart';
import 'package:mornye/services/link/client/link_local_network.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/link_client_fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('Wi-Fi and Ethernet need no adapter lookup', () async {
    for (final route in [
      ConnectivityResult.wifi,
      ConnectivityResult.ethernet,
    ]) {
      expect(
        await linkOnLocalNetwork(
          connectivity: () async => [route],
          interfaces: () => fail('unnecessary interface lookup'),
        ),
        isTrue,
      );
    }
  });

  Future<bool> local(String name, String ip, ConnectivityResult route) =>
      linkOnLocalNetwork(
        connectivity: () async => [route],
        interfaces: () async => [
          (name: 'rmnet_data0', addresses: [InternetAddress('10.0.0.4')]),
          (name: name, addresses: [InternetAddress(ip)]),
        ],
      );

  test(
    'USB, hotspots and bridges can work offline or alongside mobile data',
    () async {
      for (final (name, ip) in [
        ('rndis0', '192.168.42.129'),
        ('usb0', '192.168.99.1'),
        ('ncm0', '169.254.50.2'),
        ('ap0', '192.168.43.1'),
        ('ap_br_wlan0', '192.168.91.1'),
        ('swlan0', '192.168.77.1'),
        ('wlan1', '10.10.0.1'),
        ('bridge100', '172.20.10.1'),
        ('en5', 'fd12::1'),
      ]) {
        for (final route in [
          ConnectivityResult.mobile,
          ConnectivityResult.none,
        ]) {
          expect(await local(name, ip, route), isTrue, reason: '$name $route');
        }
      }
    },
  );

  test(
    'cellular, VPN and unaddressable interfaces do not imply a LAN',
    () async {
      for (final (name, ip) in [
        ('pdp_ip0', '10.0.0.3'),
        ('ccmni0', '172.16.0.5'),
        ('tun0', '192.168.20.1'),
        ('utun4', 'fd00::2'),
        ('awdl0', 'fe80::8'),
        ('wlan0', 'fe80::4'),
        ('ap0', '0.0.0.0'),
        ('usb0', '127.0.0.1'),
      ]) {
        expect(
          await local(name, ip, ConnectivityResult.mobile),
          isFalse,
          reason: name,
        );
      }
      expect(
        await linkOnLocalNetwork(
          connectivity: () async => [ConnectivityResult.none],
          interfaces: () async => throw const SocketException('Unavailable'),
        ),
        isFalse,
      );
    },
  );

  test(
    'tethering changes restart discovery and sessions on the same carrier',
    () async {
      final sharing = StreamController<bool>.broadcast();
      addTearDown(sharing.close);
      final harness = LinkClientHarness(tetheringChanges: sharing.stream)
        ..onWifi = false;
      addTearDown(harness.container.dispose);
      await harness.start();
      final release = harness.controller.acquireDiscovery();
      await pumpEventQueue();
      expect(harness.state.localNetworkAvailable, isFalse);
      expect(harness.browser.started, 0);
      sharing.add(true);
      await pumpEventQueue();
      expect(harness.state.discovery, LinkDiscoveryStatus.searching);
      expect(harness.browser.started, 1);
      await harness.controller.pair(linkTestTarget('a'), '123456');
      final session = harness.sessions.single;
      session.emit(LinkConnectionState.connected);
      release();
      await pumpEventQueue();
      expect(sharing.hasListener, isTrue);
      sharing.add(false);
      await pumpEventQueue();
      expect(harness.state.localNetworkAvailable, isFalse);
      expect(harness.state.discovery, LinkDiscoveryStatus.idle);
      sharing.add(true);
      await pumpEventQueue();
      expect(session.localNetworks, [true, false, true]);
      expect(harness.sessions, [session]);
    },
  );

  test(
    'a late default network check cannot turn off hotspot discovery',
    () async {
      final sharing = StreamController<bool>.broadcast();
      addTearDown(sharing.close);
      final slow = Completer<bool>();
      final harness = LinkClientHarness(
        tetheringChanges: sharing.stream,
        checkNetwork: () => slow.future,
      );
      addTearDown(harness.container.dispose);
      await harness.start();
      final release = harness.controller.acquireDiscovery();
      await pumpEventQueue();
      sharing.add(true);
      await pumpEventQueue();
      slow.complete(false);
      await pumpEventQueue();
      expect(harness.state.discovery, LinkDiscoveryStatus.searching);
      release();
      await pumpEventQueue();
      expect(sharing.hasListener, isFalse);
    },
  );

  testWidgets(
    'without callbacks an open Link page notices USB, then stops checking',
    (tester) async {
      var checks = 0;
      var plugged = false;
      final harness = LinkClientHarness(
        checkNetwork: () async {
          checks++;
          return plugged;
        },
      );
      addTearDown(harness.container.dispose);
      await harness.start();
      final release = harness.controller.acquireDiscovery();
      await tester.pump();
      expect(harness.state.localNetworkAvailable, isFalse);
      plugged = true;
      await tester.pump(const Duration(seconds: 5));
      expect(harness.state.discovery, LinkDiscoveryStatus.searching);
      release();
      await tester.pump();
      final count = checks;
      await tester.pump(const Duration(seconds: 10));
      expect(checks, count);
    },
  );
}
