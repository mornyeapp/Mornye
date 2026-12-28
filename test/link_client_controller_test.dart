import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/link/client/link_client_discovery.dart';
import 'package:mornye/services/link/client/link_client_pairing.dart';
import 'package:mornye/services/link/client/link_client_session.dart';
import 'package:mornye/services/link/client/link_client_store.dart';
import 'package:mornye/services/link/features/link_phone_options.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_pairing_code.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/local_network_access.dart';
import 'package:mornye/services/network_storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/link_client_fakes.dart';

Future<LinkClientHarness> _started({
  bool supported = true,
  String platform = 'android',
  bool localNetworkAllowed = true,
  bool onWifi = true,
  Stream<void> networkChanges = const Stream<void>.empty(),
}) async {
  final harness =
      LinkClientHarness(
          supported: supported,
          platform: platform,
          networkChanges: networkChanges,
        )
        ..localNetworkAllowed = localNetworkAllowed
        ..onWifi = onWifi;
  addTearDown(harness.container.dispose);
  await harness.start();
  await pumpEventQueue();
  return harness;
}

Future<void> _lifecycle(List<AppLifecycleState> states) async {
  for (final state in states) {
    TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(state);
  }
  await pumpEventQueue();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    );
  });

  test('remembers what a host announces when pairing and connecting', () async {
    final harness = await _started();
    final base = linkTestTarget('a');
    final phone = LinkPairingTarget(
      address: base.address,
      info: LinkServerInfo(
        serverId: base.info.serverId,
        name: 'Pocket',
        protocol: base.info.protocol,
        appVersion: base.info.appVersion,
        fingerprint: base.info.fingerprint,
        pairing: true,
        platform: 'android',
        features: const [],
      ),
    );
    final record = await harness.controller.pair(phone, '123456');
    await pumpEventQueue();
    expect(record.isPhone, isTrue);
    expect(record.supports(LinkHostFeatures.downloads), isFalse);
    expect((await LinkClientStore().servers()).single.features, isEmpty);

    // The host updated meanwhile: its welcome tells the session.
    final session = harness.sessions
        .where((session) => session.server.serverId == 'a')
        .single;
    session.server = session.server.announced(
      platform: 'android',
      features: const [LinkHostFeatures.open],
    );
    session.emit(LinkConnectionState.connected);
    await pumpEventQueue();
    expect(harness.state.servers.single.features, [LinkHostFeatures.open]);
    expect((await LinkClientStore().servers()).single.features, [
      LinkHostFeatures.open,
    ]);
  });

  group('computers sharing one library', () {
    LinkPairingTarget sharing(String id, String host, String? libraryId) {
      final base = linkTestTarget(id, host: host);
      return LinkPairingTarget(
        address: base.address,
        info: LinkServerInfo(
          serverId: base.info.serverId,
          name: base.info.name,
          protocol: base.info.protocol,
          appVersion: base.info.appVersion,
          fingerprint: base.info.fingerprint,
          pairing: true,
          platform: 'linux',
          libraryId: libraryId,
        ),
      );
    }

    LinkServerRecord record(String id, String? libraryId) => LinkServerRecord(
      serverId: id,
      name: id,
      connectionId: 'c-$id',
      address: 'https://$id:1',
      fingerprint: 'f',
      libraryId: libraryId,
    );

    test('keeps the first of each library', () {
      expect(
        linkSharedLibraryConnections([
          record('a', 'nas'),
          record('b', 'nas'),
          record('c', 'other'),
          record('d', null),
          record('e', null),
        ]),
        {'c-b'},
      );
    });

    test(
      'pairing a second computer of the same library never scans it',
      () async {
        final harness = await _started();
        final a = await harness.controller.pair(
          sharing('a', '10.0.0.2', 'nas'),
          '123456',
        );
        await pumpEventQueue();
        final b = await harness.controller.pair(
          sharing('b', '10.0.0.3', 'nas'),
          '654321',
        );
        await pumpEventQueue();
        expect(harness.bridge.calls, contains('source ${a.connectionId}'));
        expect(
          harness.bridge.calls,
          isNot(contains('source ${b.connectionId}')),
        );
        expect(harness.bridge.calls, contains('hide ${b.connectionId}'));
        expect(harness.state.servers.last.libraryId, 'nas');
      },
    );

    test('a welcome naming the same library hides the later one', () async {
      final harness = await _started();
      final a = await harness.controller.pair(
        sharing('a', '10.0.0.2', null),
        '123456',
      );
      final b = await harness.controller.pair(
        sharing('b', '10.0.0.3', null),
        '654321',
      );
      await pumpEventQueue();
      expect(harness.bridge.librarySources, {
        a.connectionId: true,
        b.connectionId: true,
      });

      // Both computers were updated: their welcomes name the library.
      for (final session in harness.sessions) {
        session.server = session.server.announced(
          platform: 'linux',
          features: session.server.features,
          libraryId: 'nas',
        );
        session.emit(LinkConnectionState.connected);
      }
      await pumpEventQueue();
      expect(harness.bridge.librarySources[a.connectionId], isTrue);
      expect(harness.bridge.librarySources[b.connectionId], isFalse);
      await Future<void>.delayed(
        LinkClientController.rescanDelay + const Duration(milliseconds: 100),
      );
      expect(harness.bridge.calls.where((call) => call.startsWith('rescan ')), [
        'rescan ${a.connectionId}',
      ]);
      expect((await LinkClientStore().servers()).map((s) => s.libraryId), [
        'nas',
        'nas',
      ]);
    });

    test(
      'unpairing the computer that showed the songs shows the other',
      () async {
        final harness = await _started();
        await harness.controller.pair(
          sharing('a', '10.0.0.2', 'nas'),
          '123456',
        );
        final b = await harness.controller.pair(
          sharing('b', '10.0.0.3', 'nas'),
          '654321',
        );
        await pumpEventQueue();
        // Never added to Library, so never scanned.
        expect(harness.bridge.librarySources[b.connectionId], isNot(isTrue));

        await harness.controller.forget('a', removeLibrary: true);
        await pumpEventQueue();
        expect(harness.bridge.librarySources[b.connectionId], isTrue);
        expect(harness.bridge.calls.last, 'source ${b.connectionId}');
      },
    );
  });

  test('pairing publishes the first desktop and follows the choice', () async {
    final harness = await _started();
    expect(harness.state.loaded, isTrue);
    expect(harness.state.activeServerId, isNull);
    expect(harness.active, isNull);

    final a = await harness.controller.pair(linkTestTarget('a'), '123456');
    await pumpEventQueue();
    expect(harness.pairing.pins, ['123456']);
    final device = harness.pairing.devices.single;
    expect(device.name, 'Test phone');
    expect(device.platform, 'android');
    expect(device.deviceId, await LinkClientStore().deviceId());

    final connection = harness.bridge.connections[a.connectionId]!;
    expect(connection.protocol, NetworkProtocol.subsonic);
    expect(connection.subsonicAuth, SubsonicAuth.apiKey);
    expect(connection.apiKey, 'key-1');
    expect(connection.address, 'https://10.0.0.2:47710');
    expect(connection.name, 'Desktop a');
    expect(connection.trustedCertificateSha256, linkTestFingerprint('a'));
    expect(connection.onlyTrustedCertificate, isTrue);
    expect(harness.bridge.calls, [
      'save ${a.connectionId}',
      'source ${a.connectionId}',
    ]);
    expect(harness.state.activeServerId, isNull);
    expect(harness.sessions, hasLength(1));
    final first = harness.sessions.single;
    expect(harness.active, isNull);
    expect(first.apiKey, 'key-1');
    expect(first.calls, ['start']);
    final stored = await LinkClientStore().servers();
    expect(stored.single.toJson(), a.toJson());

    // A second desktop does not take over.
    await harness.controller.pair(
      linkTestTarget('b', host: '10.0.0.3'),
      '654321',
    );
    await pumpEventQueue();
    expect(harness.state.servers.map((s) => s.serverId), ['a', 'b']);
    expect(harness.sessions, hasLength(2));
    expect(harness.active, isNull);

    await harness.controller.setActive('b');
    await pumpEventQueue();
    expect(harness.sessions, hasLength(2));
    expect(first.disposed, isFalse);
    expect(harness.active, same(harness.sessions.last));
    expect(harness.active!.server.serverId, 'b');
    expect(await LinkClientStore().activeServerId(), 'b');

    final b = harness.state.activeServer!;
    await harness.controller.forget('b', removeLibrary: true);
    await pumpEventQueue();
    // The other paired desktop takes over; nobody has to pick it.
    expect(harness.state.activeServerId, 'a');
    expect(harness.active, same(first));
    expect(harness.sessions[1].disposed, isTrue);
    expect(harness.bridge.calls.last, 'remove ${b.connectionId}');

    await harness.controller.forget('a', removeLibrary: false);
    await pumpEventQueue();
    expect(harness.state.servers, isEmpty);
    expect(harness.active, isNull);
    expect(harness.bridge.connections, contains(a.connectionId));
    expect(await LinkClientStore().servers(), isEmpty);
  });

  test(
    'removing the current host falls back to another and routing stays per-server',
    () async {
      final harness = await _started();
      await harness.controller.pair(linkTestTarget('a'), '123456');
      await harness.controller.pair(
        linkTestTarget('b', host: '10.0.0.3'),
        '654321',
      );
      await pumpEventQueue();
      await harness.controller.setActive('b');
      await pumpEventQueue();

      final a = harness.sessions
          .where((session) => session.server.serverId == 'a')
          .single;
      final b = harness.sessions
          .where((session) => session.server.serverId == 'b')
          .single;
      expect(harness.clientFor('a'), same(a));
      expect(harness.clientFor('b'), same(b));

      await harness.controller.forget('b', removeLibrary: true);
      await pumpEventQueue();
      expect(harness.state.activeServerId, 'a');
      expect(harness.active, same(a));
      expect(harness.clientFor('b'), isNull);
      expect(harness.clientFor('a'), same(a));
      expect(a.disposed, isFalse);
      expect(b.disposed, isTrue);
    },
  );

  test(
    'the first host to connect becomes current without being picked',
    () async {
      final harness = await _started();
      await harness.controller.pair(linkTestTarget('a'), '123456');
      await harness.controller.pair(
        linkTestTarget('b', host: '10.0.0.3'),
        '654321',
      );
      await pumpEventQueue();
      expect(harness.state.activeServerId, isNull);
      final a = harness.sessions.firstWhere(
        (session) => session.server.serverId == 'a',
      );
      final b = harness.sessions.firstWhere(
        (session) => session.server.serverId == 'b',
      );

      b.emit(LinkConnectionState.connected);
      // Both welcomes can arrive before the first choice has been saved.
      a.emit(LinkConnectionState.connected);
      await pumpEventQueue();
      expect(harness.state.activeServerId, 'b');
      expect(harness.active, same(b));

      // Another host connecting later does not take over.
      a.emit(LinkConnectionState.disconnected);
      a.emit(LinkConnectionState.connected);
      await pumpEventQueue();
      expect(harness.state.activeServerId, 'b');
      expect(harness.clientFor('a'), same(a));
    },
  );

  test(
    'an offline destination stays selected while another host stays connected',
    () async {
      final harness = await _started();
      await harness.controller.pair(linkTestTarget('a'), '123456');
      await harness.controller.pair(
        linkTestTarget('b', host: '10.0.0.3'),
        '654321',
      );
      await pumpEventQueue();
      await harness.controller.setActive('a');
      await pumpEventQueue();
      final a = harness.sessions.firstWhere(
        (session) => session.server.serverId == 'a',
      );
      final b = harness.sessions.firstWhere(
        (session) => session.server.serverId == 'b',
      );

      a.emit(LinkConnectionState.connected);
      b.emit(LinkConnectionState.connected);
      await pumpEventQueue();
      a.emit(LinkConnectionState.disconnected, LinkSessionIssue.unreachable);
      await pumpEventQueue();

      expect(harness.state.activeServerId, 'a');
      expect(harness.active, same(a));
      expect(
        harness.state.connectionFor('a'),
        LinkConnectionState.disconnected,
      );
      expect(harness.state.issueFor('a'), LinkSessionIssue.unreachable);
      expect(harness.state.connectionFor('b'), LinkConnectionState.connected);
      expect(harness.clientFor('b'), same(b));

      b.emit(LinkConnectionState.disconnected, LinkSessionIssue.unauthorized);
      await pumpEventQueue();
      expect(harness.state.issueFor('b'), LinkSessionIssue.unauthorized);
      expect(harness.state.issue, LinkSessionIssue.unreachable);
    },
  );

  test('retrying one host does not restart another host', () async {
    final harness = await _started();
    await harness.controller.pair(linkTestTarget('a'), '123456');
    await harness.controller.pair(
      linkTestTarget('b', host: '10.0.0.3'),
      '654321',
    );
    await pumpEventQueue();
    await harness.controller.setActive('a');
    await pumpEventQueue();
    final a = harness.sessions.firstWhere(
      (session) => session.server.serverId == 'a',
    );
    final b = harness.sessions.firstWhere(
      (session) => session.server.serverId == 'b',
    );
    b.emit(LinkConnectionState.connected);
    a.emit(LinkConnectionState.disconnected, LinkSessionIssue.unreachable);
    await pumpEventQueue();
    final bCalls = List<String>.of(b.calls);

    harness.controller.retryServer('a');
    await pumpEventQueue();
    expect(a.calls.last, 'reconnect');
    expect(b.calls, bCalls);

    a.emit(LinkConnectionState.connected);
    await pumpEventQueue();
    expect(harness.state.activeServerId, 'a');
    expect(harness.state.connectionFor('a'), LinkConnectionState.connected);
    expect(harness.state.connectionFor('b'), LinkConnectionState.connected);
    expect(b.calls, bCalls);
  });

  test(
    'forget cancels that host event subscription and rescan timer',
    () async {
      final harness = await _started();
      final aRecord = await harness.controller.pair(
        linkTestTarget('a'),
        '123456',
      );
      final bRecord = await harness.controller.pair(
        linkTestTarget('b', host: '10.0.0.3'),
        '654321',
      );
      await pumpEventQueue();
      final a = harness.sessions.firstWhere(
        (session) => session.server.serverId == 'a',
      );
      final b = harness.sessions.firstWhere(
        (session) => session.server.serverId == 'b',
      );
      a.emit(LinkConnectionState.connected);
      a.push({'type': LinkMessageTypes.catalogChanged, 'version': 1});
      await pumpEventQueue();
      expect(a.hasMessageListener, isTrue);

      await harness.controller.forget('a', removeLibrary: false);
      await pumpEventQueue();
      expect(a.hasMessageListener, isFalse);
      expect(a.hasStateListener, isFalse);
      expect(b.hasMessageListener, isTrue);
      b.emit(LinkConnectionState.connected);
      b.push({'type': LinkMessageTypes.catalogChanged, 'version': 1});
      await Future<void>.delayed(
        LinkClientController.rescanDelay + const Duration(milliseconds: 50),
      );
      expect(harness.bridge.calls.where((call) => call.startsWith('rescan ')), [
        'rescan ${bRecord.connectionId}',
      ]);
      expect(
        harness.bridge.calls,
        isNot(contains('rescan ${aRecord.connectionId}')),
      );

      harness.container.dispose();
      await pumpEventQueue();
      expect(b.hasMessageListener, isFalse);
      expect(b.hasStateListener, isFalse);
    },
  );

  test(
    'public URL advertisements only prefill the per-host user setting',
    () async {
      final harness = await _started();
      final target = linkTestTarget(
        'a',
        publicEndpoint: const LinkPublicEndpoint(
          url: 'https://music.example.net',
        ),
      );
      final paired = await harness.controller.pair(target, '123456');

      expect(paired.address, target.address);
      expect(paired.publicAddress, isNull);
      expect(paired.suggestedPublicAddress, 'https://music.example.net');

      await harness.controller.setPublicAddress(
        paired.serverId,
        paired.suggestedPublicAddress,
      );
      expect(
        harness.state.servers.single.publicAddress,
        'https://music.example.net',
      );
      expect(harness.state.servers.single.address, target.address);

      await harness.controller.setPublicAddress(paired.serverId, null);
      expect(harness.state.servers.single.publicAddress, isNull);
      expect(
        harness.state.servers.single.suggestedPublicAddress,
        'https://music.example.net',
      );
    },
  );

  test('a mismatched public URL is disabled while LAN stays paired', () async {
    final harness = await _started();
    final paired = await harness.controller.pair(linkTestTarget('a'), '123456');
    await harness.controller.setPublicAddress(
      paired.serverId,
      'https://music.example.net',
    );
    final session = harness.sessions.single;
    session.server = session.server.copyWith(publicAddressInvalid: true);
    session.emit(
      LinkConnectionState.connected,
      LinkSessionIssue.identityMismatch,
    );
    await pumpEventQueue();

    final saved = harness.state.servers.single;
    expect(saved.publicAddress, 'https://music.example.net');
    expect(saved.publicAddressInvalid, isTrue);
    expect(saved.address, paired.address);
    expect(session.server.address, paired.address);
  });

  test(
    'the Library follows public TLS and restores the LAN certificate pin',
    () async {
      final harness = await _started();
      final paired = await harness.controller.pair(
        linkTestTarget('a'),
        '123456',
      );
      await harness.controller.setPublicAddress(
        paired.serverId,
        'https://music.example.net',
      );
      final session = harness.sessions.single
        ..publicOrigin = Uri.parse('https://music.example.net')
        ..usingSystemTrust = true;
      session.emit(LinkConnectionState.connected);
      await pumpEventQueue();
      expect(
        harness.bridge.calls,
        contains(
          'address ${paired.connectionId} https://music.example.net unpinned',
        ),
      );

      session
        ..publicOrigin = null
        ..usingSystemTrust = false;
      session.emit(LinkConnectionState.disconnected);
      await pumpEventQueue();
      expect(
        harness.bridge.calls,
        contains('address ${paired.connectionId} ${paired.address} pinned'),
      );
    },
  );

  test('pairing without a PIN waits for the person on this phone', () async {
    final harness = await _started();
    final target = linkTestTarget(
      'a',
      features: const [LinkHostFeatures.pairCompare],
    );
    final codes = <String>[];
    final asked = Completer<bool>();
    final agreed = Completer<bool>();

    final pairing = harness.controller.pairWithoutPin(
      target,
      cancellation: LinkPairingCancellation(),
      onCode: codes.add,
      confirm: ({required compared}) {
        asked.complete(compared);
        return agreed.future;
      },
    );
    // The host approved, which any device can claim: nothing is saved yet.
    expect(await asked.future, isTrue);
    await pumpEventQueue();
    expect(codes, [FakeLinkPairing.code]);
    expect(harness.state.servers, isEmpty);
    expect(harness.bridge.connections, isEmpty);

    agreed.complete(true);
    final record = await pairing;
    await pumpEventQueue();
    expect(harness.pairing.pins, isEmpty);
    expect(harness.pairing.devices.single.deviceId, isNotEmpty);
    expect(record.fingerprint, target.fingerprint);
    expect(harness.bridge.connections[record.connectionId]?.apiKey, 'key-1');
    expect(harness.state.servers.single.serverId, 'a');
    // Pairing does not pick the player destination.
    expect(harness.state.activeServerId, isNull);
  });

  test('a host that approved is not kept when the person refuses', () async {
    final harness = await _started();
    harness.pairing.requestCompared = false;
    bool? claimed;
    await expectLater(
      harness.controller.pairWithoutPin(
        linkTestTarget('a', features: const [LinkHostFeatures.pairCompare]),
        cancellation: LinkPairingCancellation(),
        confirm: ({required compared}) async {
          claimed = compared;
          return false;
        },
      ),
      throwsA(
        isA<LinkPairingException>().having(
          (error) => error.error,
          'error',
          LinkPairingError.cancelled,
        ),
      ),
    );
    await pumpEventQueue();
    expect(claimed, isFalse);
    expect(harness.state.servers, isEmpty);
    expect(harness.bridge.connections, isEmpty);
  });

  test(
    'an approval that arrives as pairing is cancelled is not kept',
    () async {
      final harness = await _started();
      harness.pairing.onRequestApproved = (cancellation) =>
          cancellation.cancel();

      await expectLater(
        harness.controller.pairWithoutPin(
          linkTestTarget('a', features: const [LinkHostFeatures.pairCompare]),
          cancellation: LinkPairingCancellation(),
          confirm: ({required compared}) async => true,
        ),
        throwsA(
          isA<LinkPairingException>().having(
            (error) => error.error,
            'error',
            LinkPairingError.cancelled,
          ),
        ),
      );
      await pumpEventQueue();

      expect(harness.state.servers, isEmpty);
      expect(harness.bridge.connections, isEmpty);
    },
  );

  test(
    'pairing without a PIN needs a host that announced the compared code',
    () async {
      final harness = await _started();

      for (final features in [
        null,
        const ['pair.request'],
      ]) {
        await expectLater(
          harness.controller.pairWithoutPin(
            linkTestTarget('a', features: features),
            cancellation: LinkPairingCancellation(),
            confirm: ({required compared}) async => true,
          ),
          throwsA(
            isA<LinkPairingException>().having(
              (error) => error.error,
              'error',
              LinkPairingError.incompatible,
            ),
          ),
        );
      }
      expect(harness.pairing.requestCancellations, isEmpty);
      expect(harness.bridge.calls, isEmpty);
    },
  );

  test('re-pairing replaces the key and keeps the connection', () async {
    final harness = await _started();
    final first = await harness.controller.pair(linkTestTarget('a'), '111111');
    harness.pairing.key = 'key-2';
    final second = await harness.controller.pair(
      linkTestTarget('a', host: '10.0.0.9'),
      '222222',
    );
    await pumpEventQueue();
    expect(second.connectionId, first.connectionId);
    expect(harness.state.servers, hasLength(1));
    expect(harness.state.servers.single.address, 'https://10.0.0.9:47710');
    expect(harness.bridge.connections[first.connectionId]!.apiKey, 'key-2');
    expect(harness.sessions.last.apiKey, 'key-2');
    expect(harness.sessions.first.disposed, isTrue);
    expect(harness.active, isNull);
  });

  test(
    'hiding computer songs keeps all pairings and the active session',
    () async {
      final harness = await _started();
      final a = await harness.controller.pair(linkTestTarget('a'), '123456');
      final b = await harness.controller.pair(linkTestTarget('b'), '123456');
      await pumpEventQueue();
      final session = harness.sessions
          .where((session) => session.server.serverId == 'a')
          .single;
      final options = harness.container.read(linkPhoneOptionsProvider.notifier);

      options.setShowComputerSongs(false);
      await pumpEventQueue();
      expect(harness.bridge.librarySources, {
        a.connectionId: false,
        b.connectionId: false,
      });
      expect(harness.bridge.connections, hasLength(2));
      expect(harness.state.servers, hasLength(2));
      expect(harness.active, isNull);
      expect(session.disposed, isFalse);
      expect(
        harness.container.read(linkPhoneOptionsProvider).shareSongs,
        isTrue,
      );

      options.setShowComputerSongs(true);
      await pumpEventQueue();
      expect(harness.bridge.librarySources.values, everyElement(isTrue));
      expect(harness.active, isNull);
      expect(harness.sessions, hasLength(2));
    },
  );

  test(
    'saved hidden songs stay hidden through pairing and catalog changes',
    () async {
      SharedPreferences.setMockInitialValues({
        LinkPhoneOptionsNotifier.showComputerSongsKey: false,
      });
      final harness = await _started();
      final record = await harness.controller.pair(
        linkTestTarget('a'),
        '123456',
      );
      await pumpEventQueue();
      expect(harness.bridge.librarySources, isEmpty);
      expect(harness.bridge.connections, contains(record.connectionId));
      final session = harness.sessions.single;
      session.emit(LinkConnectionState.connected);
      session.push({'type': LinkMessageTypes.catalogChanged, 'version': 1});
      await Future<void>.delayed(
        LinkClientController.rescanDelay + const Duration(milliseconds: 200),
      );
      expect(
        harness.bridge.calls.where((c) => c.startsWith('rescan')),
        isEmpty,
      );
      // Connecting makes it the current host on its own.
      expect(harness.active, same(session));

      harness.container
          .read(linkPhoneOptionsProvider.notifier)
          .setShowComputerSongs(true);
      await pumpEventQueue();
      expect(harness.bridge.librarySources[record.connectionId], isTrue);
    },
  );

  test(
    'startup hides cached computer songs before starting the session',
    () async {
      final record = LinkServerRecord(
        serverId: 'a',
        name: 'Desktop a',
        connectionId: 'connection-a',
        address: 'https://10.0.0.2:47710',
        fingerprint: linkTestFingerprint('a'),
      );
      SharedPreferences.setMockInitialValues({
        LinkClientStore.serversKey: jsonEncode([record.toJson()]),
        LinkPhoneOptionsNotifier.showComputerSongsKey: false,
      });
      final harness = LinkClientHarness();
      addTearDown(harness.container.dispose);
      harness.bridge.connections[record.connectionId] = const NetworkConnection(
        id: 'connection-a',
        name: 'Desktop a',
        protocol: NetworkProtocol.subsonic,
        address: 'https://10.0.0.2:47710',
        apiKey: 'saved-key',
        subsonicAuth: SubsonicAuth.apiKey,
      );
      harness.bridge.librarySources[record.connectionId] = true;
      await harness.start();
      expect(harness.bridge.librarySources[record.connectionId], isFalse);
      expect(harness.state.activeServerId, isNull);
      expect(harness.active, isNull);
      expect(harness.sessions.single.calls, ['start']);
    },
  );

  test('hiding songs waits for an in-flight Library addition', () async {
    final harness = await _started();
    final entered = Completer<void>();
    final release = Completer<void>();
    harness.bridge.beforeSourceAdd = () {
      entered.complete();
      return release.future;
    };
    final record = await harness.controller.pair(linkTestTarget('a'), '123456');
    await entered.future;
    harness.container
        .read(linkPhoneOptionsProvider.notifier)
        .setShowComputerSongs(false);
    await pumpEventQueue();
    release.complete();
    await pumpEventQueue();
    expect(harness.bridge.librarySources[record.connectionId], isFalse);
    expect(harness.bridge.connections, contains(record.connectionId));
  });

  test('hiding songs cancels a pending catalog refresh', () async {
    final harness = await _started();
    await harness.controller.pair(linkTestTarget('a'), '123456');
    await pumpEventQueue();
    final session = harness.sessions.single;
    await harness.controller.setActive('a');
    await pumpEventQueue();
    session.emit(LinkConnectionState.connected);
    session.push({'type': LinkMessageTypes.catalogChanged, 'version': 1});
    await pumpEventQueue();
    harness.container
        .read(linkPhoneOptionsProvider.notifier)
        .setShowComputerSongs(false);
    await Future<void>.delayed(
      LinkClientController.rescanDelay + const Duration(milliseconds: 200),
    );
    expect(harness.bridge.calls.where((c) => c.startsWith('rescan')), isEmpty);
  });

  test('a failed pairing saves nothing', () async {
    final harness = await _started();
    harness.pairing.error = LinkPairingError.badPin;
    await expectLater(
      harness.controller.pair(linkTestTarget('a'), '000000'),
      throwsA(
        isA<LinkPairingException>().having(
          (e) => e.error,
          'error',
          LinkPairingError.badPin,
        ),
      ),
    );
    expect(harness.state.servers, isEmpty);
    expect(harness.bridge.calls, isEmpty);
    expect(harness.active, isNull);
  });

  test('a known manual address reuses the saved pairing and Library', () async {
    final harness = await _started();
    final record = await harness.controller.pair(linkTestTarget('a'), '123456');
    await pumpEventQueue();
    await harness.controller.setActive('a');
    await pumpEventQueue();
    final session = harness.sessions.single;
    final moved = linkTestTarget('a', host: '192.168.18.5', pairing: false);

    expect(await harness.controller.reconnectPaired(moved), isTrue);
    expect(session.server.address, moved.address);
    expect(harness.state.activeServer!.connectionId, record.connectionId);
    expect(harness.bridge.connections[record.connectionId]!.apiKey, 'key-1');
    expect(harness.pairing.pins, ['123456']);
    expect(harness.sessions, [session]);
    expect(harness.bridge.calls.where((call) => call.startsWith('source ')), [
      'source ${record.connectionId}',
    ]);
  });

  test('a new computer or a refused key still needs pairing', () async {
    final harness = await _started();
    expect(
      await harness.controller.reconnectPaired(linkTestTarget('a')),
      isFalse,
    );
    await harness.controller.pair(linkTestTarget('a'), '123456');
    await pumpEventQueue();
    await harness.controller.setActive('a');
    await pumpEventQueue();
    harness.sessions.single.emit(
      LinkConnectionState.disconnected,
      LinkSessionIssue.unauthorized,
    );
    await pumpEventQueue();
    expect(
      await harness.controller.reconnectPaired(
        linkTestTarget('a', host: '192.168.18.5'),
      ),
      isFalse,
    );
    expect(harness.state.servers.single.address, 'https://10.0.0.2:47710');
  });

  test('a known manual address must keep the paired certificate', () async {
    final harness = await _started();
    await harness.controller.pair(linkTestTarget('a'), '123456');
    await pumpEventQueue();
    final other = linkTestTarget('b', host: '192.168.18.5');
    await expectLater(
      harness.controller.reconnectPaired(
        LinkPairingTarget(
          address: other.address,
          info: LinkServerInfo(
            serverId: 'a',
            name: other.info.name,
            protocol: other.info.protocol,
            appVersion: other.info.appVersion,
            fingerprint: other.fingerprint,
            pairing: false,
          ),
        ),
      ),
      throwsA(
        isA<LinkPairingException>().having(
          (error) => error.error,
          'error',
          LinkPairingError.certificateMismatch,
        ),
      ),
    );
    expect(harness.state.servers.single.address, 'https://10.0.0.2:47710');
    expect(harness.sessions.single.calls, ['start']);
  });

  test('a bad address fails before any request', () async {
    final harness = await _started();
    await expectLater(
      harness.controller.probe('host/path', 47710),
      throwsA(
        isA<LinkPairingException>().having(
          (e) => e.error,
          'error',
          LinkPairingError.invalidAddress,
        ),
      ),
    );
    expect(harness.pairing.probes, isEmpty);
  });

  test('stored desktops load with the saved active choice', () async {
    final records = [
      for (final id in ['a', 'b'])
        LinkServerRecord(
          serverId: id,
          name: 'Desktop $id',
          connectionId: 'connection-$id',
          address: 'https://10.0.0.2:47710',
          fingerprint: linkTestFingerprint(id),
        ),
    ];
    SharedPreferences.setMockInitialValues({
      LinkClientStore.serversKey: jsonEncode([
        for (final record in records) record.toJson(),
      ]),
      LinkClientStore.activeServerKey: 'b',
    });
    final harness = LinkClientHarness();
    addTearDown(harness.container.dispose);
    harness.bridge.connections['connection-b'] = const NetworkConnection(
      id: 'connection-b',
      name: 'Desktop b',
      protocol: NetworkProtocol.subsonic,
      address: 'https://10.0.0.2:47710',
      subsonicAuth: SubsonicAuth.apiKey,
      apiKey: 'stored-key',
    );
    await harness.start();
    await pumpEventQueue();
    expect(harness.state.servers, hasLength(2));
    expect(harness.state.activeServerId, 'b');
    expect(harness.sessions.single.apiKey, 'stored-key');
    expect(harness.active, same(harness.sessions.single));

    // A desktop whose connection was removed elsewhere must pair again.
    await harness.controller.setActive('a');
    await pumpEventQueue();
    expect(harness.active, isNull);
    expect(harness.state.issue, LinkSessionIssue.unauthorized);
  });

  test(
    'a stale saved destination is cleared without selecting a host',
    () async {
      final record = LinkServerRecord(
        serverId: 'a',
        name: 'Desktop a',
        connectionId: 'connection-a',
        address: 'https://10.0.0.2:47710',
        fingerprint: linkTestFingerprint('a'),
      );
      SharedPreferences.setMockInitialValues({
        LinkClientStore.serversKey: jsonEncode([record.toJson()]),
        LinkClientStore.activeServerKey: 'removed-host',
      });
      final harness = LinkClientHarness();
      addTearDown(harness.container.dispose);
      harness.bridge.connections[record.connectionId] = const NetworkConnection(
        id: 'connection-a',
        name: 'Desktop a',
        protocol: NetworkProtocol.subsonic,
        address: 'https://10.0.0.2:47710',
        subsonicAuth: SubsonicAuth.apiKey,
        apiKey: 'saved-key',
      );

      await harness.start();
      await pumpEventQueue();
      expect(harness.state.activeServerId, isNull);
      expect(harness.active, isNull);
      expect(await LinkClientStore().activeServerId(), isNull);
      expect(harness.sessions, hasLength(1));
    },
  );

  test('state follows the session and discovery follows the desktop', () async {
    final harness = await _started();
    final record = await harness.controller.pair(linkTestTarget('a'), '123456');
    await pumpEventQueue();
    final session = harness.sessions.single;
    await harness.controller.setActive('a');
    await pumpEventQueue();

    // Disconnected: discovery looks for the desktop.
    expect(harness.browser.started, 1);
    expect(harness.state.discovery, LinkDiscoveryStatus.searching);

    session.emit(LinkConnectionState.connected);
    await pumpEventQueue();
    expect(harness.state.connection, LinkConnectionState.connected);
    expect(harness.browser.stopped, 1);
    expect(harness.bridge.reachable[record.connectionId], isTrue);

    session.emit(
      LinkConnectionState.disconnected,
      LinkSessionIssue.unreachable,
    );
    await pumpEventQueue();
    expect(harness.state.issue, LinkSessionIssue.unreachable);
    expect(harness.browser.started, 2);
    // The desktop's songs fail quickly while it cannot be reached.
    expect(harness.bridge.reachable[record.connectionId], isFalse);

    // Seen again at the same address: reconnect at once.
    harness.browser.resolve('a', '10.0.0.2');
    await pumpEventQueue();
    expect(session.calls.last, 'reconnect');

    // Seen at a new address: the record, connection and session move.
    harness.browser.resolve('a', '10.0.0.7');
    await pumpEventQueue();
    expect(harness.state.servers.single.address, 'https://10.0.0.7:47710');
    expect(
      (await LinkClientStore().servers()).single.address,
      'https://10.0.0.7:47710',
    );
    expect(
      harness.bridge.calls.last,
      'address ${record.connectionId} https://10.0.0.7:47710',
    );
    expect(session.calls.last, 'update https://10.0.0.7:47710');
  });

  test('a rejected pairing no longer keeps discovery running', () async {
    final harness = await _started();
    await harness.controller.pair(linkTestTarget('a'), '123456');
    await pumpEventQueue();
    final session = harness.sessions.single;
    expect(harness.state.discovery, LinkDiscoveryStatus.searching);

    session.emit(
      LinkConnectionState.disconnected,
      LinkSessionIssue.unauthorized,
    );
    await pumpEventQueue();

    expect(harness.browser.stopped, 1);
    expect(harness.state.discovery, LinkDiscoveryStatus.idle);
  });

  test('another certificate under a known id is not followed', () async {
    final harness = await _started();
    await harness.controller.pair(linkTestTarget('a'), '123456');
    await pumpEventQueue();
    final session = harness.sessions.single;
    harness.browser.resolve('a', '10.0.0.66', fingerprint: 'cc' * 32);
    await pumpEventQueue();
    expect(harness.state.servers.single.address, 'https://10.0.0.2:47710');
    expect(session.calls, ['start']);
    expect(
      harness.state.certificateChanged(harness.state.servers.single),
      isTrue,
    );
  });

  test('an announced address is followed only once it is proven', () async {
    final harness = await _started();
    final record = await harness.controller.pair(linkTestTarget('a'), '123456');
    await pumpEventQueue();
    // Anyone can repeat the public id and fingerprint of a computer.
    harness.impostors.add('https://203.0.113.9:47710');
    harness.browser.resolve('a', '203.0.113.9');
    await pumpEventQueue();
    expect(harness.state.servers.single.address, 'https://10.0.0.2:47710');
    expect(
      harness.bridge.calls.where((call) => call.startsWith('address ')),
      isEmpty,
    );

    harness.browser.resolve('a', '10.0.0.7');
    await pumpEventQueue();
    expect(harness.state.servers.single.address, 'https://10.0.0.7:47710');
    expect(
      harness.bridge.calls.last,
      'address ${record.connectionId} https://10.0.0.7:47710',
    );
  });

  test('an address typed during the check wins over a found one', () async {
    final harness = await _started();
    await harness.controller.pair(linkTestTarget('a'), '123456');
    await pumpEventQueue();
    final proof = harness.proof = Completer<void>();
    harness.browser.resolve('a', '10.0.0.7');
    await pumpEventQueue();
    final typed = linkTestTarget('a', host: '100.64.0.9', pairing: false);
    expect(
      await harness.controller.reconnectPaired(typed, typed: true),
      isTrue,
    );
    proof.complete();
    await pumpEventQueue();
    expect(harness.state.servers.single.address, typed.address);
    expect(harness.state.servers.single.typedAddress, isTrue);
  });

  test('computers paired by earlier versions get the strict check', () async {
    final first = await _started();
    final record = await first.controller.pair(linkTestTarget('a'), '123456');
    await pumpEventQueue();
    final earlier = NetworkConnection.fromJson(
      first.bridge.connections[record.connectionId]!.toJson()
        ..remove('onlyTrustedCertificate'),
    );
    expect(earlier.onlyTrustedCertificate, isFalse);

    final next = LinkClientHarness();
    addTearDown(next.container.dispose);
    next.bridge.connections[record.connectionId] = earlier;
    await next.start();
    await pumpEventQueue();
    final updated = next.bridge.connections[record.connectionId]!;
    expect(updated.onlyTrustedCertificate, isTrue);
    expect(updated.trustedCertificateSha256, linkTestFingerprint('a'));
    expect(updated.apiKey, earlier.apiKey);
  });

  test('a late probe cannot replace a newer discovery result', () async {
    final harness = await _started();
    addTearDown(harness.controller.acquireDiscovery());
    final record = await harness.controller.pair(
      linkTestTarget('a'),
      '123456',
      typed: true,
    );
    await pumpEventQueue();
    harness.browser.resolve('a', '10.0.0.7');
    await pumpEventQueue();
    final target = linkTestTarget('a', host: '10.0.0.7');
    expect(harness.state.addressForApproval(record)?.address, target.address);

    harness.browser.resolve('a', '10.0.0.8');
    await pumpEventQueue();
    await expectLater(
      harness.controller.reconnectPaired(target, replacing: record),
      throwsA(
        isA<LinkPairingException>().having(
          (error) => error.error,
          'error',
          LinkPairingError.cancelled,
        ),
      ),
    );
    expect(harness.sessions.single.server.address, record.address);
    expect(harness.sessions.single.server.typedAddress, isTrue);
  });

  test('a typed address is not replaced by one discovery finds', () async {
    final harness = await _started();
    // Typed, as a VPN address is: the local network cannot have found it.
    final typed = linkTestTarget('a', host: '100.64.0.9');
    final record = await harness.controller.pair(typed, '123456', typed: true);
    await pumpEventQueue();
    final session = harness.sessions.single;
    expect(record.typedAddress, isTrue);
    expect(harness.browser.started, 0);
    // A fixed address alone no longer starts a search. Open Devices.
    addTearDown(harness.controller.acquireDiscovery());
    await pumpEventQueue();

    harness.browser.resolve('a', '10.0.0.7');
    await pumpEventQueue();
    expect(harness.state.servers.single.address, typed.address);
    expect((await LinkClientStore().servers()).single.address, typed.address);
    expect(
      harness.bridge.calls.where((call) => call.startsWith('address ')),
      isEmpty,
    );
    // The computer is awake: try the typed address again at once.
    expect(session.calls.last, 'reconnect');

    // A new PIN for the same computer keeps the typed address.
    await harness.controller.pair(typed, '123456');
    await pumpEventQueue();
    expect(harness.state.servers.single.typedAddress, isTrue);

    // Choosing the computer the network shows follows discovery again.
    final found = linkTestTarget('a', host: '10.0.0.7', pairing: false);
    expect(await harness.controller.reconnectPaired(found), isTrue);
    expect(harness.state.servers.single.typedAddress, isFalse);
    harness.browser.resolve('a', '10.0.0.8');
    await pumpEventQueue();
    expect(harness.state.servers.single.address, 'https://10.0.0.8:47710');
  });

  test('typing the address of a paired computer keeps it there', () async {
    final harness = await _started();
    addTearDown(harness.controller.acquireDiscovery());
    await harness.controller.pair(linkTestTarget('a'), '123456');
    await pumpEventQueue();
    expect(harness.state.servers.single.typedAddress, isFalse);

    // The same address, now typed: nothing moves but discovery lets go.
    final same = linkTestTarget('a', pairing: false);
    expect(await harness.controller.reconnectPaired(same, typed: true), isTrue);
    expect(harness.state.servers.single.typedAddress, isTrue);
    harness.browser.resolve('a', '10.0.0.7');
    await pumpEventQueue();
    expect(harness.state.servers.single.address, same.address);
    expect((await LinkClientStore().servers()).single.typedAddress, isTrue);
  });

  test('iOS pauses in the background without a playback lease', () async {
    final harness = await _started(platform: 'ios');
    await harness.controller.pair(linkTestTarget('a'), '123456');
    await pumpEventQueue();
    final session = harness.sessions.single;

    await _lifecycle([AppLifecycleState.inactive]);
    expect(session.calls, ['start']);

    await _lifecycle([AppLifecycleState.hidden, AppLifecycleState.paused]);
    expect(session.calls, ['start', 'pause']);
    expect(harness.browser.stopped, 1);

    await _lifecycle([
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]);
    expect(session.calls, ['start', 'pause', 'resume', 'reconnect']);
    expect(harness.browser.started, 2);
  });

  test('returning to the app starts one connect, not two', () async {
    var connects = 0;
    final harness = LinkClientHarness(
      platform: 'ios',
      createSession: (server, apiKey, device) => LinkClientSession(
        server: server,
        apiKey: apiKey,
        device: device,
        ensureAccess: (_) async {},
        // The computer never answers, so each attempt stays connecting.
        connectSocket: (_, _, _) {
          connects++;
          return Completer<LinkSocket>().future;
        },
      ),
    );
    addTearDown(harness.container.dispose);
    await harness.start();
    await harness.controller.pair(linkTestTarget('a'), '123456');
    await pumpEventQueue();
    expect(connects, 1);

    await _lifecycle([AppLifecycleState.hidden, AppLifecycleState.paused]);
    await _lifecycle([
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]);
    expect(connects, 2);
    // The player destination is chosen only after a connection succeeds.
    expect(harness.state.activeServerId, isNull);
    expect(harness.state.connectionFor('a'), LinkConnectionState.connecting);
  });

  test('what keeps the session connected also holds its route', () async {
    final harness = await _started();
    harness.keepConnected(true);
    await pumpEventQueue();
    await harness.controller.pair(linkTestTarget('a'), '123456');
    await pumpEventQueue();
    final session = harness.sessions.single;
    expect(session.routeHeld, isTrue);

    harness.keepConnected(false);
    await pumpEventQueue();
    expect(session.routeHeld, isFalse);
    harness.keepConnected(true);
    await pumpEventQueue();
    expect(session.routeHeld, isTrue);
  });

  test(
    'lifecycle applies to every paired host without changing destination',
    () async {
      final harness = await _started(platform: 'ios');
      await harness.controller.pair(linkTestTarget('a'), '123456');
      await harness.controller.pair(
        linkTestTarget('b', host: '10.0.0.3'),
        '654321',
      );
      await pumpEventQueue();
      await harness.controller.setActive('a');
      await pumpEventQueue();
      final a = harness.sessions
          .where((session) => session.server.serverId == 'a')
          .single;
      final b = harness.sessions
          .where((session) => session.server.serverId == 'b')
          .single;

      await _lifecycle([AppLifecycleState.hidden, AppLifecycleState.paused]);
      expect(a.calls, contains('pause'));
      expect(b.calls, contains('pause'));
      expect(harness.state.activeServerId, 'a');

      await _lifecycle([AppLifecycleState.inactive, AppLifecycleState.resumed]);
      await pumpEventQueue();
      expect(a.calls, contains('resume'));
      expect(b.calls, contains('resume'));
      expect(a.calls, contains('reconnect'));
      expect(b.calls, contains('reconnect'));
      expect(harness.state.activeServerId, 'a');
    },
  );

  test('the session stays connected in the background when asked', () async {
    final harness = await _started(platform: 'ios');
    await harness.controller.pair(linkTestTarget('a'), '123456');
    await pumpEventQueue();
    final session = harness.sessions.single;

    harness.keepConnected(true);
    await pumpEventQueue();
    await _lifecycle([AppLifecycleState.hidden, AppLifecycleState.paused]);
    expect(session.calls, ['start']);

    harness.keepConnected(false);
    await pumpEventQueue();
    expect(session.calls, ['start', 'pause']);

    harness.keepConnected(true);
    await pumpEventQueue();
    expect(session.calls, ['start', 'pause', 'resume']);

    await _lifecycle([
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]);
    harness.keepConnected(false);
    await pumpEventQueue();
    expect(session.calls, ['start', 'pause', 'resume', 'reconnect']);
  });

  test('an idle Android phone remains available after backgrounding', () async {
    final harness = await _started();
    await harness.controller.pair(linkTestTarget('a'), '123456');
    await harness.controller.pair(
      linkTestTarget('b', host: '10.0.0.3'),
      '654321',
    );
    await pumpEventQueue();
    await harness.controller.setActive('a');
    await pumpEventQueue();
    final session = harness.sessions.first;
    await harness.controller.setActive('a');
    await pumpEventQueue();
    session.emit(LinkConnectionState.connected);
    await pumpEventQueue();

    await _lifecycle([AppLifecycleState.hidden, AppLifecycleState.paused]);
    expect(session.calls, contains('start'));
    expect(harness.state.connection, LinkConnectionState.connected);
    expect(harness.backgroundConnections, [
      'Desktop a',
      'Desktop a, Desktop b',
    ]);
    final calls = [...session.calls];

    // No playback or transfer lease is needed for the PC to see this phone.
    harness.keepConnected(true);
    harness.keepConnected(false);
    await pumpEventQueue();
    expect(session.calls, calls);
    await harness.controller.forget('b', removeLibrary: false);
    await pumpEventQueue();
    expect(harness.backgroundConnections, [
      'Desktop a',
      'Desktop a, Desktop b',
      'Desktop a',
    ]);
    await harness.controller.forget('a', removeLibrary: false);
    await pumpEventQueue();
    expect(harness.backgroundConnections, [
      'Desktop a',
      'Desktop a, Desktop b',
      'Desktop a',
      null,
    ]);
    expect(session.disposed, isTrue);
  });

  test(
    'Android keeps reconnecting, but a revoked pairing releases work',
    () async {
      final harness = await _started();
      await harness.controller.pair(linkTestTarget('a'), '123456');
      await pumpEventQueue();
      final session = harness.sessions.single;
      await _lifecycle([AppLifecycleState.hidden, AppLifecycleState.paused]);
      session.emit(
        LinkConnectionState.disconnected,
        LinkSessionIssue.unreachable,
      );
      await pumpEventQueue();
      expect(harness.backgroundConnections, ['Desktop a']);
      expect(session.calls, ['start']);

      session.emit(
        LinkConnectionState.disconnected,
        LinkSessionIssue.unauthorized,
      );
      await pumpEventQueue();
      expect(harness.backgroundConnections, ['Desktop a', null]);
      expect(session.calls.last, 'pause');
    },
  );

  test(
    'disposing during a native start releases the eventual service',
    () async {
      final starting = Completer<void>();
      final harness = LinkClientHarness(
        updateBackgroundConnection: (name) async {
          if (name != null) await starting.future;
        },
      );
      await harness.start();
      await harness.controller.pair(linkTestTarget('a'), '123456');
      await pumpEventQueue();
      expect(harness.backgroundConnections, ['Desktop a']);
      harness.container.dispose();
      starting.complete();
      await pumpEventQueue();
      expect(harness.backgroundConnections, ['Desktop a', null]);
    },
  );

  test('catalog.changed rescans the desktop once bursts settle', () async {
    final harness = await _started();
    final record = await harness.controller.pair(linkTestTarget('a'), '123456');
    await pumpEventQueue();
    final session = harness.sessions.single;
    await harness.controller.setActive('a');
    await pumpEventQueue();
    session.emit(LinkConnectionState.connected);
    session.push({'type': LinkMessageTypes.catalogChanged, 'version': 1});
    session.push({'type': 'player.state'});
    session.push({'type': LinkMessageTypes.catalogChanged, 'version': 2});
    await pumpEventQueue();
    expect(harness.bridge.calls.where((c) => c.startsWith('rescan')), isEmpty);
    await Future<void>.delayed(
      LinkClientController.rescanDelay + const Duration(milliseconds: 200),
    );
    expect(harness.bridge.calls.where((c) => c.startsWith('rescan')), [
      'rescan ${record.connectionId}',
    ]);
  });

  test(
    'connecting and reconnecting refresh missed desktop catalog changes',
    () async {
      final harness = await _started();
      final record = await harness.controller.pair(
        linkTestTarget('a'),
        '123456',
      );
      await pumpEventQueue();
      final session = harness.sessions.single;
      await harness.controller.setActive('a');
      await pumpEventQueue();
      session.emit(LinkConnectionState.connected);
      await Future<void>.delayed(
        LinkClientController.rescanDelay + const Duration(milliseconds: 200),
      );
      expect(harness.bridge.calls.where((c) => c.startsWith('rescan')), [
        'rescan ${record.connectionId}',
      ]);
      // The server may think its push arrived before the old socket disconnected.
      session.emit(LinkConnectionState.disconnected);
      await pumpEventQueue();
      session.emit(LinkConnectionState.connected);
      await pumpEventQueue();
      session.emit(LinkConnectionState.connected);
      await Future<void>.delayed(
        LinkClientController.rescanDelay + const Duration(milliseconds: 200),
      );
      expect(harness.bridge.calls.where((c) => c.startsWith('rescan')), [
        'rescan ${record.connectionId}',
        'rescan ${record.connectionId}',
      ]);
    },
  );

  test('a disconnect cancels a pending desktop catalog refresh', () async {
    final harness = await _started();
    await harness.controller.pair(linkTestTarget('a'), '123456');
    await pumpEventQueue();
    final session = harness.sessions.single;
    session.emit(LinkConnectionState.connected);
    session.push({'type': LinkMessageTypes.catalogChanged, 'version': 1});
    await pumpEventQueue();
    session.emit(LinkConnectionState.disconnected);
    await Future<void>.delayed(
      LinkClientController.rescanDelay + const Duration(milliseconds: 200),
    );
    expect(harness.bridge.calls.where((c) => c.startsWith('rescan')), isEmpty);
  });

  test('a refused permission stops discovery until asked again', () async {
    final harness = await _started(localNetworkAllowed: false);
    final release = harness.controller.acquireDiscovery();
    addTearDown(release);
    await pumpEventQueue();
    expect(harness.state.discovery, LinkDiscoveryStatus.permissionDenied);
    expect(harness.browser.started, 0);

    await expectLater(
      harness.controller.requestLocalNetworkAccess(),
      throwsA(isA<LocalNetworkPermissionException>()),
    );
    harness.localNetworkAllowed = true;
    await harness.controller.requestLocalNetworkAccess();
    await pumpEventQueue();
    expect(harness.state.discovery, LinkDiscoveryStatus.searching);
    expect(harness.browser.started, 1);

    harness.browser.resolve('b', '10.0.0.3');
    await pumpEventQueue();
    expect(harness.state.unpaired.single.serverId, 'b');

    release();
    await pumpEventQueue();
    expect(harness.state.discovery, LinkDiscoveryStatus.idle);
    expect(harness.state.discovered, isEmpty);
  });

  test('the page hears when Wi-Fi is off', () async {
    final harness = await _started(onWifi: false);
    harness.controller.acquireDiscovery()();
    await pumpEventQueue();
    expect(harness.state.localNetworkAvailable, isFalse);
  });

  test(
    'Android can rediscover a paired computer off Wi-Fi on the Link page',
    () async {
      final harness = await _started(onWifi: false);
      await harness.controller.refreshLocalNetwork();
      final paired = await harness.controller.pair(
        linkTestTarget('a'),
        '123456',
      );
      final session = harness.sessions.single;
      session.emit(LinkConnectionState.connecting);
      await pumpEventQueue();
      expect(harness.state.discovery, LinkDiscoveryStatus.idle);

      final release = harness.controller.acquireDiscovery();
      addTearDown(release);
      await pumpEventQueue();
      expect(harness.state.discovery, LinkDiscoveryStatus.searching);
      expect(harness.state.localNetworkAvailable, isFalse);
      harness.browser.resolve('a', '192.168.42.7');
      await pumpEventQueue();
      expect(session.server.address, 'https://192.168.42.7:47710');
      expect(session.server.connectionId, paired.connectionId);
      expect(session.localNetworks, [false]);

      // The session stays alive while backgrounding ends the search.
      await _lifecycle([AppLifecycleState.inactive]);
      await _lifecycle([AppLifecycleState.hidden, AppLifecycleState.paused]);
      expect(harness.state.discovery, LinkDiscoveryStatus.idle);
      await _lifecycle([
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]);
      expect(harness.state.discovery, LinkDiscoveryStatus.searching);
      release();
      await pumpEventQueue();
      // Resuming started its own recovery window. It ends on connection.
      expect(harness.state.discovery, LinkDiscoveryStatus.searching);
      session.emit(LinkConnectionState.connected);
      await pumpEventQueue();
      expect(harness.state.discovery, LinkDiscoveryStatus.idle);
    },
  );

  testWidgets('a lost Android link gets one bounded search without Devices', (
    tester,
  ) async {
    final harness = LinkClientHarness()..onWifi = false;
    addTearDown(harness.container.dispose);
    await harness.start();
    await harness.controller.refreshLocalNetwork();
    await harness.controller.pair(linkTestTarget('a'), '123456');
    final session = harness.sessions.single;
    session.emit(LinkConnectionState.connected);
    await tester.pump();
    expect(harness.browser.started, 0);
    session.emit(
      LinkConnectionState.disconnected,
      LinkSessionIssue.unreachable,
    );
    await tester.pump();
    expect(harness.state.discovery, LinkDiscoveryStatus.searching);
    await tester.pump(LinkClientController.networkDiscoveryDuration);
    await tester.runAsync(pumpEventQueue);
    await tester.pump();
    expect(harness.state.discovery, LinkDiscoveryStatus.idle);
    session.emit(LinkConnectionState.connecting);
    await tester.pump();
    session.emit(
      LinkConnectionState.disconnected,
      LinkSessionIssue.unreachable,
    );
    await tester.pump();
    expect(harness.state.discovery, LinkDiscoveryStatus.idle);
  });

  test(
    'an Android network change follows only selected computers without Devices',
    () async {
      final changes = StreamController<void>.broadcast();
      addTearDown(changes.close);
      final harness = await _started(networkChanges: changes.stream);
      final controller = harness.controller;
      final a = await controller.pair(linkTestTarget('a'), '123456');
      final b = await controller.pair(linkTestTarget('b'), '123456');
      await controller.setAutoRediscovery(false, serverId: 'b');
      await controller.setAutoRediscovery(false);
      harness.onWifi = false;
      changes.add(null);
      await pumpEventQueue();
      expect(harness.state.discovery, LinkDiscoveryStatus.idle);
      expect(await LinkClientStore().autoRediscovery(), isFalse);
      expect((await LinkClientStore().servers()).map((s) => s.autoRediscover), [
        true,
        false,
      ]);

      await controller.setAutoRediscovery(true);
      await pumpEventQueue();
      expect(harness.state.discovery, LinkDiscoveryStatus.searching);
      // The phone's upstream can stay cellular across two tethering networks.
      final started = harness.browser.started;
      changes.add(null);
      await pumpEventQueue();
      expect(harness.browser.started, started + 1);
      harness.browser.resolve('b', '192.168.42.8');
      harness.browser.resolve('a', '192.168.42.7');
      await pumpEventQueue();
      expect(
        harness.sessions.first.server.address,
        'https://192.168.42.7:47710',
      );
      expect(harness.sessions.first.server.connectionId, a.connectionId);
      expect(harness.sessions.last.server.address, b.address);
      expect(harness.sessions.last.calls, isNot(contains('reconnect')));
      harness.sessions.first.emit(LinkConnectionState.connected);
      await pumpEventQueue();
      expect(harness.state.discovery, LinkDiscoveryStatus.idle);
    },
  );

  test('a background Android session recovers a lost PC on a tether', () async {
    final harness = await _started(onWifi: false);
    await harness.controller.refreshLocalNetwork();
    final paired = await harness.controller.pair(linkTestTarget('a'), '123456');
    final session = harness.sessions.single;
    session.emit(LinkConnectionState.connected);
    await pumpEventQueue();
    await _lifecycle([AppLifecycleState.hidden, AppLifecycleState.paused]);
    session.emit(
      LinkConnectionState.disconnected,
      LinkSessionIssue.unreachable,
    );
    await pumpEventQueue();
    expect(harness.state.discovery, LinkDiscoveryStatus.searching);
    harness.browser.resolve('a', '192.168.42.7');
    await pumpEventQueue();
    expect(session.server.address, 'https://192.168.42.7:47710');
    expect(session.server.connectionId, paired.connectionId);
    expect(harness.pairing.pins, ['123456']);
    session.emit(LinkConnectionState.connected);
    await pumpEventQueue();
    expect(harness.state.discovery, LinkDiscoveryStatus.idle);
  });

  test(
    'disabling a computer during certificate verification keeps its address',
    () async {
      final harness = await _started();
      final record = await harness.controller.pair(
        linkTestTarget('a'),
        '123456',
      );
      addTearDown(harness.controller.acquireDiscovery());
      await pumpEventQueue();
      harness.proof = Completer<void>();
      harness.browser.resolve('a', '192.168.42.7');
      await pumpEventQueue();
      await harness.controller.setAutoRediscovery(false, serverId: 'a');
      harness.proof!.complete();
      await pumpEventQueue();
      expect(harness.sessions.single.server.address, record.address);
      expect(harness.sessions.single.server.typedAddress, isFalse);
      await harness.controller.setAutoRediscovery(true, serverId: 'a');
      await pumpEventQueue();
      expect(
        harness.sessions.single.server.address,
        'https://192.168.42.7:47710',
      );
    },
  );

  test('the iOS Link page still waits for Wi-Fi or Ethernet', () async {
    final harness = await _started(platform: 'ios', onWifi: false);
    await harness.controller.refreshLocalNetwork();
    addTearDown(harness.controller.acquireDiscovery());
    await pumpEventQueue();
    expect(harness.browser.started, 0);
  });

  testWidgets(
    'a failed Android search off Wi-Fi retries until the page closes',
    (tester) async {
      final harness = LinkClientHarness()..onWifi = false;
      addTearDown(harness.container.dispose);
      await harness.start();
      await harness.controller.refreshLocalNetwork();
      final release = harness.controller.acquireDiscovery();
      addTearDown(release);
      await tester.pump();
      harness.browser.events!.addError(StateError('Discovery failed'));
      await tester.pump();
      await tester.pump(LinkClientController.discoveryRetryDelay);
      expect(harness.browser.started, 2);
      harness.browser.events!.addError(StateError('Discovery failed again'));
      await tester.pump();
      release();
      await tester.pump();
      await tester.pump(LinkClientController.discoveryRetryDelay * 3);
      expect(harness.browser.started, 2);
    },
  );

  test(
    'an off-Wi-Fi search does not interrupt a working public link',
    () async {
      final harness = await _started(onWifi: false);
      await harness.controller.refreshLocalNetwork();
      final paired = await harness.controller.pair(
        linkTestTarget('a'),
        '123456',
      );
      const url = 'https://music.example.net';
      await harness.controller.setPublicAddress('a', url);
      final session = harness.sessions.single..publicOrigin = Uri.parse(url);
      session.emit(LinkConnectionState.connected);
      addTearDown(harness.controller.acquireDiscovery());
      await pumpEventQueue();
      expect(harness.state.discovery, LinkDiscoveryStatus.searching);
      harness.browser.resolve('a', '192.168.42.7');
      await pumpEventQueue();
      expect(session.server.address, paired.address);
      expect(session.activeOrigin.toString(), url);
    },
  );

  test('joining Wi-Fi restarts discovery without restarting the app', () async {
    final changes = StreamController<void>.broadcast();
    addTearDown(changes.close);
    final harness = await _started(
      onWifi: false,
      networkChanges: changes.stream,
    );
    final release = harness.controller.acquireDiscovery();
    addTearDown(release);
    await pumpEventQueue();
    expect(harness.state.localNetworkAvailable, isFalse);

    harness.onWifi = true;
    changes.add(null);
    await pumpEventQueue();
    expect(harness.state.localNetworkAvailable, isTrue);
    expect(harness.state.discovery, LinkDiscoveryStatus.searching);
    harness.browser.resolve('b', '192.168.18.5');
    await pumpEventQueue();
    expect(harness.state.unpaired.single.host, '192.168.18.5');
  });

  test(
    'a new network refreshes a stale browser and disconnected session',
    () async {
      final changes = StreamController<void>.broadcast();
      addTearDown(changes.close);
      final harness = await _started(networkChanges: changes.stream);
      await harness.controller.pair(linkTestTarget('a'), '123456');
      await pumpEventQueue();
      final started = harness.browser.started;
      changes.add(null);
      await pumpEventQueue();
      expect(harness.browser.started, started + 1);
      // The session reconnects at once on its own when it is disconnected.
      expect(harness.sessions.single.calls.last, 'network');
    },
  );

  test('the session hears when Wi-Fi comes and goes', () async {
    final changes = StreamController<void>.broadcast();
    addTearDown(changes.close);
    final harness = await _started(networkChanges: changes.stream);
    await harness.controller.pair(linkTestTarget('a'), '123456');
    await pumpEventQueue();
    final session = harness.sessions.single;
    session.emit(LinkConnectionState.connected);
    await pumpEventQueue();
    expect(session.localNetworks, [true]);

    // Wi-Fi to mobile data: the session can go public at once.
    harness.onWifi = false;
    changes.add(null);
    await pumpEventQueue();
    expect(session.localNetworks, [true, false]);

    // Home again, and a move between two Wi-Fi networks, are told too.
    harness.onWifi = true;
    changes.add(null);
    await pumpEventQueue();
    changes.add(null);
    await pumpEventQueue();
    expect(session.localNetworks, [true, false, true, true]);
  });

  test('returning from Control Centre refreshes discovery', () async {
    final harness = await _started();
    final release = harness.controller.acquireDiscovery();
    addTearDown(release);
    await pumpEventQueue();
    final started = harness.browser.started;
    await _lifecycle([AppLifecycleState.inactive, AppLifecycleState.resumed]);
    expect(harness.browser.started, started + 1);
  });

  test(
    'network changes rediscover a connected desktop at its new IP',
    () async {
      final changes = StreamController<void>.broadcast();
      addTearDown(changes.close);
      final harness = await _started(networkChanges: changes.stream);
      final record = await harness.controller.pair(
        linkTestTarget('a'),
        '123456',
      );
      await pumpEventQueue();
      final session = harness.sessions.single;
      await harness.controller.setActive('a');
      await pumpEventQueue();
      session.emit(LinkConnectionState.connected);
      await pumpEventQueue();
      changes.add(null);
      await pumpEventQueue();
      // The session checks its route itself; the socket is not dropped here.
      expect(session.calls, ['start', 'network']);
      expect(harness.state.connection, LinkConnectionState.connected);
      expect(harness.state.discovery, LinkDiscoveryStatus.searching);

      harness.browser.resolve('a', '192.168.18.5');
      await pumpEventQueue();
      expect(session.server.address, 'https://192.168.18.5:47710');
      expect(harness.state.activeServer!.connectionId, record.connectionId);
      expect(harness.bridge.connections[record.connectionId]!.apiKey, 'key-1');
      expect(harness.pairing.pins, ['123456']);
      expect(harness.sessions, [session]);
      expect(
        (await LinkClientStore().servers()).single.address,
        'https://192.168.18.5:47710',
      );
    },
  );

  testWidgets('network rediscovery ends while a healthy session stays open', (
    tester,
  ) async {
    final changes = StreamController<void>.broadcast();
    addTearDown(changes.close);
    final harness = LinkClientHarness(networkChanges: changes.stream);
    addTearDown(harness.container.dispose);
    await harness.start();
    await harness.controller.pair(linkTestTarget('a'), '123456');
    await tester.pump();
    final session = harness.sessions.single;
    await harness.controller.setActive('a');
    await tester.pump();
    session.emit(LinkConnectionState.connected);
    await tester.pump();

    changes.add(null);
    await tester.pump();
    expect(harness.state.discovery, LinkDiscoveryStatus.searching);
    await tester.pump(const Duration(seconds: 31));
    expect(harness.state.discovery, LinkDiscoveryStatus.idle);
    expect(harness.state.connection, LinkConnectionState.connected);
    expect(session.calls, ['start', 'network']);
  });

  testWidgets('an unreachable desktop gets a fresh address resolution', (
    tester,
  ) async {
    final harness = LinkClientHarness();
    addTearDown(harness.container.dispose);
    await harness.start();
    await harness.controller.pair(linkTestTarget('a'), '123456');
    await tester.pump();
    harness.browser.resolve('a', '10.0.0.2');
    await tester.pump();
    final started = harness.browser.started;

    await tester.pump(const Duration(seconds: 16));
    await tester.runAsync(pumpEventQueue);
    await tester.pump();
    expect(harness.browser.started, started + 1);
    harness.browser.resolve('a', '192.168.18.5');
    await tester.pump();
    expect(
      harness.sessions.single.server.address,
      'https://192.168.18.5:47710',
    );

    harness.sessions.single.emit(LinkConnectionState.connected);
    await tester.pump();
    final connected = harness.browser.started;
    await tester.pump(const Duration(seconds: 31));
    expect(harness.browser.started, connected);
  });

  test(
    'background playback rediscovers a desktop after disconnecting',
    () async {
      final harness = await _started();
      await harness.controller.pair(linkTestTarget('a'), '123456');
      await pumpEventQueue();
      final session = harness.sessions.single;
      session.emit(LinkConnectionState.connected);
      harness.keepConnected(true);
      await _lifecycle([AppLifecycleState.hidden, AppLifecycleState.paused]);

      session.emit(
        LinkConnectionState.disconnected,
        LinkSessionIssue.unreachable,
      );
      await pumpEventQueue();
      expect(harness.state.discovery, LinkDiscoveryStatus.searching);
      harness.browser.resolve('a', '192.168.18.5');
      await pumpEventQueue();
      expect(session.server.address, 'https://192.168.18.5:47710');
    },
  );

  test(
    'a failed browser is recreated while the Link page stays open',
    () async {
      final harness = await _started();
      final release = harness.controller.acquireDiscovery();
      addTearDown(release);
      await pumpEventQueue();
      harness.browser.events!.addError(StateError('Bonjour failed'));
      await pumpEventQueue();
      expect(harness.state.discovery, LinkDiscoveryStatus.failed);
      await Future<void>.delayed(
        LinkClientController.discoveryRetryDelay +
            const Duration(milliseconds: 50),
      );
      expect(harness.browser.started, 2);
      harness.browser.resolve('b', '192.168.18.5');
      await pumpEventQueue();
      expect(harness.state.unpaired.single.host, '192.168.18.5');
    },
  );

  group('a scanned code', () {
    final code = LinkPairingCode(
      fingerprint: linkTestFingerprint('a'),
      secret: '0f' * 16,
      serverId: 'a',
      port: 47710,
      hosts: const ['10.0.0.8', '10.0.0.9', '192.168.18.5'],
    );

    test('pairs with the device it names, at any of its addresses', () async {
      final harness = await _started();
      // Another device took one of the addresses, and one is gone.
      harness.pairing.targets['10.0.0.9'] = linkTestTarget('b');
      harness.pairing.targets['192.168.18.5'] = linkTestTarget(
        'a',
        host: '192.168.18.5',
      );
      final record = await harness.controller.pairWithCode(code);
      expect(record.serverId, 'a');
      expect(record.address, 'https://192.168.18.5:47710');
      expect(record.typedAddress, isFalse);
      expect(harness.pairing.pins, [code.secret]);
      expect(harness.pairing.methods, [LinkPairingMethod.qr]);
      expect(
        harness.pairing.probes.map((probe) => probe.address.host),
        code.hosts,
      );
      for (final probe in harness.pairing.probes) {
        expect(probe.address.port, 47710);
        expect(probe.expectedFingerprint, code.fingerprint);
      }
    });

    Future<void> refused(
      LinkClientHarness harness,
      LinkPairingError error,
    ) async {
      await expectLater(
        harness.controller.pairWithCode(code),
        throwsA(
          isA<LinkPairingException>().having((e) => e.error, 'error', error),
        ),
      );
      expect(harness.state.servers, isEmpty);
    }

    test('stores nothing when no address answers as that device', () async {
      final harness = await _started();
      await refused(harness, LinkPairingError.unreachable);
      // Someone answers, but not that device: worth a warning.
      harness.pairing.targets['10.0.0.9'] = linkTestTarget('b');
      await refused(harness, LinkPairingError.certificateMismatch);
      expect(harness.pairing.pins, isEmpty);
    });

    test('stores nothing when its window is over', () async {
      final harness = await _started();
      harness.pairing.targets['10.0.0.8'] = linkTestTarget('a');
      harness.pairing.error = LinkPairingError.codeExpired;
      await refused(harness, LinkPairingError.codeExpired);
    });
  });

  test('disposing closes the session and discovery', () async {
    final harness = LinkClientHarness();
    await harness.start();
    await harness.controller.pair(linkTestTarget('a'), '123456');
    await pumpEventQueue();
    harness.container.dispose();
    await pumpEventQueue();
    expect(harness.sessions.single.disposed, isTrue);
    expect(harness.browser.stopped, 1);
  });

  test('unsupported platforms stay inert', () async {
    final harness = await _started(supported: false);
    expect(harness.state.loaded, isTrue);
    harness.controller.acquireDiscovery();
    await harness.controller.requestLocalNetworkAccess();
    await pumpEventQueue();
    expect(harness.browser.started, 0);
    expect(harness.active, isNull);
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getKeys(), isEmpty);
  });
}
