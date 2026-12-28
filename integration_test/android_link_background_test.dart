import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mornye/models/app_icon_variant.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/services/app_icon_service.dart';
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/link/client/link_client_pairing.dart';
import 'package:mornye/services/link/client/link_client_session.dart';
import 'package:mornye/services/link/desktop/link_catalog_exporter.dart';
import 'package:mornye/services/link/desktop/link_catalog_index.dart';
import 'package:mornye/services/link/desktop/link_desktop_backend.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart';
import 'package:mornye/services/link/desktop/link_phone_host_backend.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/network_storage_service.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/support/link_desktop_fakes.dart';

// Keep this isolated test off discovery. Pair over loopback using the real
// Rust host, the phone's PIN exchange, pinned HTTPS and WebSocket.
class _Unlisted implements LinkHostAdvertiser {
  @override
  Future<void> start(LinkHostServer server, {required String platform}) async {}

  @override
  Future<void> stop() async {}
}

Future<void> _until(bool Function() ready, String step) async {
  final timer = Stopwatch()..start();
  while (!ready()) {
    if (timer.elapsed > const Duration(seconds: 30)) {
      throw TimeoutException(step);
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
}

/// Use android_link_background_driver.dart on a dedicated emulator with
/// --dart-define=MORNYE_TEST_LINK_BACKGROUND=true. The host never starts
/// playback. The temporary library and pairing are isolated.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const driven = bool.fromEnvironment('MORNYE_TEST_LINK_BACKGROUND');
  testWidgets('Android keeps a silent Link host and the original peer', (
    tester,
  ) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await _until(
      () => binding.lifecycleState == AppLifecycleState.resumed,
      'foreground activity',
    );
    final root = await Directory.systemTemp.createTemp('link-host-');
    addTearDown(() => root.delete(recursive: true));
    // Known bytes at different offsets exercise the player's Range requests
    // without a decoder, a playback service, or any real music.
    final bytes = List<int>.generate(16384, (i) => i % 251);
    final file = await File('${root.path}/fixture.flac').writeAsBytes(bytes);
    final backend = ChannelLinkHostBackend(
      advertiser: _Unlisted(),
      paths: () async => {
        'appSupportDir': root.path,
        'tempDir': root.path,
        'appVersion': 'test',
      },
    );
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer(
      overrides: [
        ...linkHostOverrides(
          backend: backend,
          player: FakeLinkPlayer(),
          phoneFolder: root,
          exporter: LinkCatalogExporter(
            directory: () async => root,
            loadPage: (_) async => QueueLibraryDbPage(
              rows: [
                {
                  'source': 'local',
                  'item': {
                    'id': 'fixture',
                    'filePath': file.path,
                    'trackName': 'Fixture',
                    'artistName': 'Test',
                  },
                },
              ],
              nextCursor: null,
            ),
          ),
        ),
        linkClientSupportedProvider.overrideWithValue(true),
        linkPhoneHostIdentityProvider.overrideWithValue((
          platform: 'android',
          name: () async => 'Local test',
        )),
        playbackPlayingProvider.overrideWithValue(false),
      ],
    );
    addTearDown(container.dispose);
    container.listen(linkDesktopHostProvider, (_, _) {});
    LinkDesktopHostState state() => container.read(linkDesktopHostProvider);
    await _until(() => state().loaded, 'host settings');
    final host = container.read(linkDesktopHostProvider.notifier);
    await host.setEnabled(true);
    addTearDown(() => host.setEnabled(false));
    expect(state().running, isTrue, reason: state().error);
    final server = state().server!;
    const identity = LinkDeviceIdentity(
      deviceId: 'local-peer',
      name: 'Test peer',
      platform: 'android',
      appVersion: 'test',
    );
    final client = LinkPairingClient();
    final window = await backend.beginPairing();
    final target = await client.probe(
      Uri.https('127.0.0.1:${server.port}'),
      expectedFingerprint: server.fingerprint,
    );
    final pair = await client.pair(
      target,
      secret: window.pin,
      device: identity,
    );
    final peer = LinkClientSession(
      server: LinkServerRecord(
        serverId: pair.serverId,
        name: pair.name,
        connectionId: 'local-test',
        address: target.address,
        fingerprint: pair.fingerprint,
      ),
      apiKey: pair.apiKey,
      device: identity,
    )..start();
    addTearDown(peer.dispose);
    await _until(
      () =>
          peer.connectionState == LinkConnectionState.connected &&
          state().clients.length == 1,
      'peer welcome',
    );
    final connected = state().clients.single.connectedMs;
    final changes = <LinkConnectionState>[];
    final subscription = peer.connectionStates.listen(changes.add);
    addTearDown(subscription.cancel);

    await _until(() => state().catalogSongs == 1, 'catalog loaded');
    String? saved;
    final storage = NetworkStorageService(
      read: () async => saved,
      write: (value) async => saved = value,
    );
    addTearDown(storage.dispose);
    await storage.save(
      NetworkConnection(
        id: peer.server.connectionId,
        name: pair.name,
        protocol: NetworkProtocol.subsonic,
        address: target.address,
        subsonicAuth: SubsonicAuth.apiKey,
        apiKey: pair.apiKey,
        trustedCertificateSha256: pair.fingerprint,
        onlyTrustedCertificate: true,
      ),
    );
    final source = NetworkStorageService.source(
      peer.server.connectionId,
      subsonicSongPath(linkLocalSongId('fixture'), 'flac'),
    );
    final route = Uri.parse(await storage.resolve(source, playback: true));
    final http = HttpClient();
    addTearDown(() => http.close(force: true));
    Future<void> readAt(int start) async {
      final request = await http.getUrl(route);
      final end = start + 1023;
      request.headers.set(HttpHeaders.rangeHeader, 'bytes=$start-$end');
      final response = await request.close().timeout(
        const Duration(seconds: 5),
      );
      expect(response.statusCode, HttpStatus.partialContent);
      expect(
        response.headers.value(HttpHeaders.contentRangeHeader),
        'bytes $start-$end/${bytes.length}',
      );
      final data = await response.expand((chunk) => chunk).toList();
      expect(data, bytes.sublist(start, end + 1));
    }

    await readAt(0);

    // The outgoing role can come and go independently of sharing.
    addTearDown(PlatformBridge.stopLinkConnectionService);
    expect(
      await PlatformBridge.startLinkConnectionService('Test peer'),
      isTrue,
    );
    await PlatformBridge.stopLinkConnectionService();
    for (final step in ['home', 'sleep']) {
      // A new icon removes this task on Home and must leave Link running.
      // An earlier launch may already have a seasonal icon pending.
      final icons = AppIconService.instance;
      final initial = await icons.state();
      final chooseIcon = step == 'home' && initial.supported && initial.applied;
      if (chooseIcon) {
        addTearDown(() => icons.choose(initial.icon));
        final pending = await icons.choose(
          initial.icon == AppIconVariant.green
              ? AppIconVariant.brand
              : AppIconVariant.green,
        );
        expect(pending.applied, isFalse);
      }
      debugPrint('LinkBackgroundTest ready $step');
      await _until(
        () => const {
          AppLifecycleState.paused,
          AppLifecycleState.detached,
        }.contains(binding.lifecycleState),
        'pause for $step',
      );
      // Longer than the former 10 s grace, and a full ping for screen off.
      await Future<void>.delayed(Duration(seconds: step == 'home' ? 13 : 25));
      final status = await backend.status();
      expect(status.server?.port, server.port, reason: step);
      expect(status.clients.single.connectedMs, connected, reason: step);
      expect(await peer.get(LinkOps.state), isA<Map<String, dynamic>>());
      await readAt(step == 'home' ? 4096 : 8192);
      expect(changes, isEmpty, reason: step);
      debugPrint('LinkBackgroundTest passed $step');
      await _until(
        () => const {
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        }.contains(binding.lifecycleState),
        'return from $step',
      );
      // A new window gets no focus before this empty page draws in it.
      await tester.pump();
      await _until(
        () => binding.lifecycleState == AppLifecycleState.resumed,
        'focus after $step',
      );
      if (step == 'home' && initial.supported) {
        final after = await icons.state();
        expect(after.applied, isTrue, reason: 'Link does not hold the icon');
        if (chooseIcon) {
          expect((await icons.choose(initial.icon)).applied, isTrue);
        } else {
          expect(after.icon, initial.icon);
        }
      }
    }
    expect(state().clients.single.connectedMs, connected);
    expect(changes, isEmpty);
    await readAt(bytes.length - 1024);
    await subscription.cancel();
    await peer.dispose();
    await _until(() => state().clients.isEmpty, 'last peer left');
    // The host can also leave first. Its service must continue on behalf of
    // the outgoing role, without a host lock.
    expect(
      await PlatformBridge.startLinkConnectionService('Test peer'),
      isTrue,
    );
    await host.setEnabled(false);
    expect((await backend.status()).server, isNull);
    debugPrint('LinkBackgroundTest client only');
    await Future<void>.delayed(const Duration(seconds: 3));
    await PlatformBridge.stopLinkConnectionService();
    await Future<void>.delayed(const Duration(milliseconds: 500));
  }, skip: !driven || !Platform.isAndroid);
}
