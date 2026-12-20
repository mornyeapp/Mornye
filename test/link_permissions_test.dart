import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/link/client/link_client_http.dart';
import 'package:mornye/services/link/client/link_client_pairing.dart';
import 'package:mornye/services/link/client/link_client_session.dart';
import 'package:mornye/services/link/desktop/link_desktop_backend.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_host_router.dart';
import 'package:mornye/services/link/link_permissions.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/link/together/link_together_protocol.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/link/link_permission_texts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/link_desktop_fakes.dart';

const _device = LinkDeviceIdentity(
  deviceId: 'phone-1',
  name: 'Test phone',
  platform: 'android',
  appVersion: '5.5.6',
);

LinkServerRecord _record(String address) => LinkServerRecord(
  serverId: 'server-1',
  name: 'Studio PC',
  connectionId: 'connection-1',
  address: address,
  fingerprint: 'f' * 64,
);

const _welcome = {
  'type': 'welcome',
  'serverId': 'server-1',
  'name': 'Studio PC',
  'protocol': 1,
};

/// A host's socket: answers the hello with [welcome] and records the rest.
class _Socket implements LinkSocket {
  _Socket(this.welcome);

  final Map<String, dynamic> welcome;
  final incoming = StreamController<dynamic>();
  final sent = <Map<String, dynamic>>[];

  @override
  Stream<dynamic> get stream => incoming.stream;

  @override
  int? get closeCode => null;

  @override
  void add(String data) {
    final message = jsonDecode(data) as Map<String, dynamic>;
    sent.add(message);
    if (message['type'] == 'hello') {
      scheduleMicrotask(() => incoming.add(jsonEncode(welcome)));
    }
  }

  void push(Map<String, dynamic> message) => incoming.add(jsonEncode(message));

  @override
  Future<void> close([int? code, String? reason]) async {
    unawaited(incoming.close());
  }
}

class _RealHttp extends HttpOverrides {}

Future<(LinkClientSession, _Socket)> _connect(
  Map<String, dynamic> welcome,
) async {
  final socket = _Socket(welcome);
  final session = LinkClientSession(
    server: _record('https://10.0.0.2:47710'),
    apiKey: 'key-1',
    device: _device,
    ensureAccess: (_) async {},
    timer: (_, _) => Timer(const Duration(days: 1), () {}),
    connectSocket: (_, _, _) async => socket,
  );
  addTearDown(session.dispose);
  session.start();
  await pumpEventQueue();
  expect(session.connectionState, LinkConnectionState.connected);
  return (session, socket);
}

void main() {
  group('the permission model', () {
    test('a permission counts only with what it needs', () {
      expect(linkEffectivePermissions({LinkPermission.transfers}), isEmpty);
      expect(
        linkEffectivePermissions({
          LinkPermission.transfers,
          LinkPermission.stream,
        }),
        isEmpty,
      );
      expect(
        linkEffectivePermissions({
          LinkPermission.catalog,
          LinkPermission.stream,
          LinkPermission.transfers,
          LinkPermission.files,
        }),
        {
          LinkPermission.catalog,
          LinkPermission.stream,
          LinkPermission.transfers,
          LinkPermission.files,
        },
      );
      expect(linkEffectivePermissions({LinkPermission.player}), {
        LinkPermission.player,
      });
    });

    test('a switch changes one choice and what counts follows', () {
      final all = LinkPermission.all;
      final noLibrary = linkWithPermission(
        all,
        LinkPermission.catalog,
        allowed: false,
      );
      expect(noLibrary, all.difference({LinkPermission.catalog}));
      expect(linkEffectivePermissions(noLibrary), {
        LinkPermission.player,
        LinkPermission.settings,
        LinkPermission.relay,
      });
      // The Library back on brings back what was chosen with it.
      expect(
        linkWithPermission(noLibrary, LinkPermission.catalog, allowed: true),
        all,
      );
      // Turning one on adds nothing it needs.
      final transfers = linkWithPermission(
        const {},
        LinkPermission.transfers,
        allowed: true,
      );
      expect(transfers, {LinkPermission.transfers});
      expect(linkEffectivePermissions(transfers), isEmpty);
    });

    test('wire names round trip and unknown names are skipped', () {
      expect(linkPermissionsToJson(LinkPermission.all), [
        'player',
        'catalog',
        'stream',
        'transfers',
        'collections',
        'settings',
        'files',
        'relay',
      ]);
      expect(linkPermissionsFromJson(['catalog', 'later', 'stream']), {
        LinkPermission.catalog,
        LinkPermission.stream,
      });
      expect(linkPermissionsFromJson(null), isNull);
      expect(linkPermissionsFromJson('player'), isNull);
      // Chosen names keep those waiting for a requirement.
      expect(linkPermissionsFromJson(['stream']), isEmpty);
      expect(linkChosenPermissionsFromJson(['stream', 'later']), {
        LinkPermission.stream,
      });
      expect(
        linkStoredPermissions({
          'permissions': ['player'],
          'chosen': ['player', 'stream'],
        }, const {}),
        {LinkPermission.player, LinkPermission.stream},
      );
      expect(
        linkStoredPermissions({
          'permissions': ['player'],
        }, const {}),
        {LinkPermission.player},
      );
      expect(linkStoredPermissions(const {}, const {LinkPermission.files}), {
        LinkPermission.files,
      });
    });

    test('paired devices carry their permissions', () {
      final narrowed = LinkPairedDevice.fromJson({
        'deviceId': 'phone-2',
        'name': 'Phone',
        'platform': 'ios',
        'permissions': ['player'],
      });
      expect(narrowed.permissions, {LinkPermission.player});
      expect(narrowed.chosen, {LinkPermission.player});
      expect(narrowed.allows(LinkPermission.player), isTrue);
      expect(narrowed.allows(LinkPermission.catalog), isFalse);
      final waiting = LinkPairedDevice.fromJson({
        'deviceId': 'phone-4',
        'name': 'Phone',
        'platform': 'android',
        'permissions': ['player'],
        'chosen': ['player', 'stream'],
      });
      expect(waiting.allows(LinkPermission.stream), isFalse);
      expect(waiting.chosen, {LinkPermission.player, LinkPermission.stream});
      final app = LinkPairedDevice.fromJson({
        'deviceId': 'app-1',
        'name': 'Player app',
        'platform': 'subsonic',
        'permissions': ['catalog', 'stream'],
        'subsonicOnly': true,
      });
      expect(app.subsonicOnly, isTrue);
      // A server from before permissions says nothing: everything.
      final old = LinkPairedDevice.fromJson({
        'deviceId': 'phone-3',
        'name': 'Old',
        'platform': 'android',
      });
      expect(old.permissions, isNull);
      expect(old.allows(LinkPermission.files), isTrue);
    });
  });

  group('refusals', () {
    test('a 403 forbidden names the permission, apart from other errors', () {
      final refused = linkResponseException(
        const LinkHttpResponse(
          statusCode: 403,
          body: {
            'error': 'forbidden',
            'permission': 'transfers',
            'message': 'Not allowed',
          },
        ),
      );
      expect(refused, isA<LinkRefused>());
      expect(refused.code, linkForbiddenCode);
      expect((refused as LinkRefused).known, LinkPermission.transfers);

      final unlisted = linkResponseException(
        const LinkHttpResponse(statusCode: 403, body: {'error': 'forbidden'}),
      );
      expect((unlisted as LinkRefused).permission, linkPermissionAll);
      expect(unlisted.known, isNull);

      // A missing ability of an older version is not a refusal.
      final missing = linkResponseException(
        const LinkHttpResponse(
          statusCode: 404,
          body: {'error': 'not_found', 'message': 'No handler'},
        ),
      );
      expect(missing, isNot(isA<LinkRefused>()));
      expect(missing.code, 'not_found');
      expect(
        linkResponseException(const LinkHttpResponse(statusCode: 403)),
        isNot(isA<LinkRefused>()),
      );
    });

    test('a request the host refuses throws the refusal', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        request.response
          ..statusCode = 403
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'error': 'forbidden',
              'permission': 'player',
              'message': 'Not allowed: player',
            }),
          );
        await request.response.close();
      });
      final session = LinkClientSession(
        server: _record('http://127.0.0.1:${server.port}'),
        apiKey: 'key-1',
        device: _device,
        // The widget tests in this file fake every other HttpClient.
        httpClient: (_) =>
            HttpOverrides.runWithHttpOverrides(HttpClient.new, _RealHttp()),
        ensureAccess: (_) async {},
      );
      addTearDown(session.dispose);
      await expectLater(
        session.post(LinkOps.command, {'action': 'pause'}),
        throwsA(
          isA<LinkRefused>().having(
            (error) => error.known,
            'known',
            LinkPermission.player,
          ),
        ),
      );
      // A refusal is not a lost key.
      expect(session.issue, isNull);
    });

    test('each refusal reads in plain words', () {
      final l10n = lookupAppLocalizations(const Locale('en'));
      String? text(String permission) =>
          linkRefusedText(l10n, 'Studio PC', LinkRefused(permission));
      expect(text('player'), l10n.linkRefusedPlayer('Studio PC'));
      expect(text('catalog'), l10n.linkRefusedCatalog('Studio PC'));
      expect(text('stream'), l10n.linkRefusedStream('Studio PC'));
      expect(text('transfers'), l10n.linkRefusedTransfers('Studio PC'));
      expect(text('collections'), l10n.linkRefusedCollections('Studio PC'));
      expect(text('settings'), l10n.linkRefusedSettings('Studio PC'));
      expect(text('files'), l10n.linkRefusedFiles('Studio PC'));
      expect(text('all'), l10n.linkRefusedOther('Studio PC'));
      expect(text('later'), l10n.linkRefusedOther('Studio PC'));
      expect(
        linkRefusedText(l10n, 'Studio PC', const LinkException('not_found')),
        isNull,
      );
      expect(
        lookupAppLocalizations(const Locale('id')).linkRefusedPlayer('PC'),
        isNot(l10n.linkRefusedPlayer('PC')),
      );
    });
  });

  group('the session', () {
    test('asks for its permissions and keeps them current', () async {
      final (session, socket) = await _connect({
        ..._welcome,
        'permissions': ['player', 'catalog', 'transfers'],
      });
      expect(socket.sent.first['features'], [linkPermissionsFeature]);
      // transfers needs stream, which is off.
      expect(session.hostPermissions, {
        LinkPermission.player,
        LinkPermission.catalog,
      });

      final changes = <Set<LinkPermission>?>[];
      session.hostPermissionChanges.listen(changes.add);
      final messages = <Map<String, dynamic>>[];
      session.messages.listen(messages.add);
      socket.push({
        'type': 'permissions',
        'permissions': ['catalog', 'stream'],
      });
      socket.push({
        'type': 'permissions',
        'permissions': ['stream', 'catalog'],
      });
      socket.push({
        'type': 'refused',
        'about': 'collections.changed',
        'permission': 'collections',
      });
      await pumpEventQueue();
      expect(changes, [
        {LinkPermission.catalog, LinkPermission.stream},
      ]);
      expect(session.hostPermissions, {
        LinkPermission.catalog,
        LinkPermission.stream,
      });
      // The refusal reaches features; the permissions stay in the session.
      expect(messages.map((message) => message['type']), ['refused']);
    });

    test('a permission given back calls for what it covers again', () async {
      final (session, socket) = await _connect({
        ..._welcome,
        'permissions': ['player', 'catalog', 'stream'],
      });
      final regained = <String>[];
      final subscriptions = [
        linkOnRegranted(session, const {
          LinkPermission.transfers,
        }, () => regained.add('transfers'))!,
        linkOnRegranted(session, const {
          LinkPermission.player,
          LinkPermission.collections,
        }, () => regained.add('player'))!,
      ];
      addTearDown(() async {
        for (final subscription in subscriptions) {
          await subscription.cancel();
        }
      });

      socket.push({
        'type': 'permissions',
        'permissions': ['catalog', 'stream'],
      });
      await pumpEventQueue();
      expect(regained, isEmpty, reason: 'only a permission given back');

      socket.push({
        'type': 'permissions',
        'permissions': ['player', 'catalog', 'stream', 'transfers'],
      });
      await pumpEventQueue();
      expect(regained, ['transfers', 'player']);
    });

    test('more allowed after a reconnect is left to the work done on '
        'connecting', () async {
      final sockets = [
        _Socket({
          ..._welcome,
          'permissions': ['player'],
        }),
        _Socket({
          ..._welcome,
          'permissions': ['player', 'catalog'],
        }),
      ];
      var next = 0;
      final session = LinkClientSession(
        server: _record('https://10.0.0.2:47710'),
        apiKey: 'key-1',
        device: _device,
        ensureAccess: (_) async {},
        // Retries at once; the rest waits.
        timer: (delay, run) => Timer(
          delay <= const Duration(minutes: 1) ? Duration.zero : delay,
          run,
        ),
        connectSocket: (_, _, _) async => sockets[next++],
      );
      addTearDown(session.dispose);
      session.start();
      await pumpEventQueue();
      expect(session.hostPermissions, {LinkPermission.player});
      var regained = 0;
      var connects = 0;
      final subscription = linkOnRegranted(session, const {
        LinkPermission.catalog,
      }, () => regained++)!;
      addTearDown(subscription.cancel);
      final states = session.connectionStates.listen((state) {
        if (state == LinkConnectionState.connected) connects++;
      });
      addTearDown(states.cancel);

      await sockets.first.close();
      await pumpEventQueue();
      expect(session.connectionState, LinkConnectionState.connected);
      expect(session.hostPermissions, {
        LinkPermission.player,
        LinkPermission.catalog,
      });
      expect(connects, 1);
      expect(regained, 0);
    });

    test('an older host says nothing and allows everything', () async {
      final (session, socket) = await _connect(_welcome);
      expect(session.hostPermissions, isNull);
      expect(socket.sent.first['type'], 'hello');
      expect(session.server.supports(LinkHostFeatures.downloads), isTrue);
    });
  });

  group('the host', () {
    late FakeLinkBackend backend;
    late ProviderContainer container;

    setUp(() {
      debugDesktopPlatformOverride = true;
      backend = FakeLinkBackend();
    });

    tearDown(() => debugDesktopPlatformOverride = null);

    Future<void> flush(WidgetTester tester) async {
      for (var i = 0; i < 10; i++) {
        await tester.pump();
      }
    }

    /// Starts a computer host with two paired phones allowed everything.
    Future<LinkDesktopHost> boot(WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({
        linkDesktopEnabledKey: true,
        linkDesktopNameKey: 'Studio',
      });
      backend.deviceList = [
        LinkPairedDevice(
          deviceId: 'p1',
          name: 'Pixel',
          platform: 'android',
          permissions: LinkPermission.all,
        ),
        LinkPairedDevice(
          deviceId: 'p2',
          name: 'Tablet',
          platform: 'android',
          permissions: LinkPermission.all,
        ),
      ];
      container = ProviderContainer(
        overrides: linkHostOverrides(
          backend: backend,
          player: FakeLinkPlayer(),
          exporter: FakeLinkCatalogExporter(songs: const []),
          openedUrls: [],
          webCovers: FakeLinkWebCovers(backend: backend),
        ),
      );
      addTearDown(container.dispose);
      container.read(linkDesktopHostProvider);
      await flush(tester);
      return container.read(linkDesktopHostProvider.notifier);
    }

    Map<String, LinkPairedDevice> devices() => {
      for (final device in container.read(linkDesktopHostProvider).devices)
        device.deviceId: device,
    };

    testWidgets('hears what a phone did not allow it, and why', (tester) async {
      final host = await boot(tester);
      final heard = <String>[];
      final subscription = host.refusals().listen(
        (refusal) => heard.add(
          '${refusal.deviceId} ${refusal.about} ${refusal.permission}',
        ),
      );
      addTearDown(subscription.cancel);
      backend
        ..message('p1', {
          'type': LinkPermissionMessages.refused,
          'about': LinkMessageTypes.command,
          'permission': 'player',
        })
        ..message('p2', {
          'type': LinkMessageTypes.filesFailed,
          'name': 'a.flac',
          'reason': linkForbiddenCode,
          'permission': 'stream',
        })
        ..message('p2', {
          'type': LinkMessageTypes.filesDeleted,
          'requestId': 'r1',
          'name': 'a.flac',
          'error': linkForbiddenCode,
          'permission': 'files',
        })
        // Not a refusal: a song that could not be sent, and lyrics, which
        // fail quietly.
        ..message('p2', {
          'type': LinkMessageTypes.filesFailed,
          'name': 'b.flac',
          'reason': 'unavailable',
        })
        ..message('p2', {
          'type': LinkMessageTypes.filesLyrics,
          'requestId': 'r2',
          'name': 'a.flac',
          'error': linkForbiddenCode,
          'permission': 'catalog',
        });
      await flush(tester);
      expect(heard, [
        'p1 command player',
        'p2 files.failed stream',
        'p2 files.deleted files',
      ]);
    });

    testWidgets('sets one device and leaves the others alone', (tester) async {
      final host = await boot(tester);
      await host.setPermissions('p1', {
        LinkPermission.player,
        LinkPermission.transfers,
      });
      await flush(tester);
      expect(backend.calls, contains('setPermissions:p1:[player, transfers]'));
      // Copying waits for the Library: chosen, but not in force.
      expect(devices()['p1']!.permissions, {LinkPermission.player});
      expect(devices()['p1']!.chosen, {
        LinkPermission.player,
        LinkPermission.transfers,
      });
      expect(devices()['p2']!.permissions, LinkPermission.all);
    });

    testWidgets('Play together ends when its phone loses the player', (
      tester,
    ) async {
      final host = await boot(tester);
      backend.connect(const [
        LinkClientInfo(deviceId: 'p1', name: 'Pixel', platform: 'android'),
        LinkClientInfo(deviceId: 'p2', name: 'Tablet', platform: 'android'),
      ]);
      backend.request(
        LinkTogetherOps.start,
        deviceId: 'p1',
        args: {'session': 'session-1', 'role': 'leader'},
      );
      await flush(tester);
      expect(container.read(linkDesktopHostProvider).togetherPhone, 'p1');

      // Another phone's permissions leave the session alone.
      await host.setPermissions('p2', {LinkPermission.catalog});
      await flush(tester);
      expect(container.read(linkDesktopHostProvider).togetherPhone, 'p1');

      await host.setPermissions('p1', {LinkPermission.player});
      await flush(tester);
      expect(container.read(linkDesktopHostProvider).togetherPhone, 'p1');

      await host.setPermissions('p1', {LinkPermission.catalog});
      await flush(tester);
      expect(container.read(linkDesktopHostProvider).togetherPhone, isNull);
    });

    testWidgets('every op the host answers is in the Rust tables', (
      tester,
    ) async {
      await boot(tester);
      final source = File(
        'rust_backend/crates/link/src/permissions.rs',
      ).readAsStringSync();
      final table = RegExp(
        r'const OPS: &\[\(&str, Need\)\] = &\[(.*?)\n\];',
        dotAll: true,
      ).firstMatch(source);
      expect(table, isNotNull, reason: 'the OPS table moved');
      final listed = {
        for (final match in RegExp(r'\("([^"]+)",').allMatches(table![1]!))
          match[1]!,
      };
      expect(listed, containsAll([LinkOps.state, 'library/jobs']));
      final ops = container.read(linkHostRouterProvider).ops.toSet();
      expect(
        ops,
        containsAll([
          LinkOps.state,
          LinkTogetherOps.start,
          'collections',
          LinkOps.devices,
          LinkOps.transfer,
        ]),
      );
      // Ops only the server sends never reach a device's request.
      final missing = {
        for (final op in ops)
          if (!op.startsWith('server/') && !listed.contains(op)) op,
      };
      expect(
        missing,
        isEmpty,
        reason:
            'list each in OPS in permissions.rs, or a narrowed device '
            'is refused it',
      );
    });
  });
}
