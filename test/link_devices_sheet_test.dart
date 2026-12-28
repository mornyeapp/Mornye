import 'dart:async';

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/rendering.dart' show RenderAnimatedOpacity;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/link/features/link_connect_devices.dart';
import 'package:mornye/services/link/features/link_handoff.dart';
import 'package:mornye/services/link/features/link_phone_features.dart';
import 'package:mornye/services/link/features/link_phone_player.dart';
import 'package:mornye/services/link/features/link_remote_playback.dart';
import 'package:mornye/services/link/features/link_track_resolver.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/link/together/link_together_controller.dart';
import 'package:mornye/services/remote_playback.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/app_progress_indicator.dart';
import 'package:mornye/widgets/app_slider.dart';
import 'package:mornye/widgets/beta_badge.dart';
import 'package:mornye/widgets/link/link_devices_sheet.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/link_client_fakes.dart';
import 'support/link_fakes.dart';
import 'support/painted_rect.dart';
import 'support/pump_frames.dart';
import 'support/tooltip_finder.dart';

class _LocalItem extends LocalMediaItemNotifier {
  _LocalItem(this.item);

  final MediaItem? item;

  @override
  Stream<MediaItem?> build() => Stream.value(item);
}

class _PlaysOnDesktop extends LinkPlaysOnDesktop {
  _PlaysOnDesktop(this.initial);

  final bool initial;

  @override
  bool build() => initial;
}

class _DeviceController extends LinkClientController {
  _DeviceController(this.initial, this.clients);

  final LinkClientState initial;
  final Map<String, LinkClientApi> clients;

  @override
  LinkClientState build() => initial;

  @override
  LinkClientApi? clientFor(String serverId) => clients[serverId];

  @override
  Future<void> setActive(String serverId) async {
    final client = clients[serverId];
    if (client == null) return;
    state = state.copyWith(
      activeServerId: serverId,
      connection: client.connectionState,
    );
    ref.read(linkActiveClientProvider.notifier).set(client);
  }
}

class _RecordingHandoff extends LinkHandoff {
  _RecordingHandoff(LinkClientApi client, this.calls)
    : super(
        client: client,
        player: FakePhonePlayer(),
        refs: LinkTrackRefCache(lookup: FakeLibraryLookup()),
        resolver: LinkTrackResolver(lookup: FakeLibraryLookup()),
      );

  final List<String> calls;

  @override
  Future<LinkContinueResult> continueOnPhone({String? target}) async {
    calls.add('continue:${client.server.serverId}');
    return const LinkContinueResult(played: 1, skipped: []);
  }

  @override
  Future<LinkHandoffResult?> playOnDesktop({
    void Function(int sent, int total)? onSending,
    String? target,
  }) async {
    calls.add('play:${client.server.serverId}');
    return const LinkHandoffResult(queue: [], resolved: 1, missing: []);
  }
}

/// Play together without the players: records what the sheet asks for.
class _Together extends LinkPlayTogether {
  _Together({
    this.initial = const LinkTogetherState(),
    this.outcome = LinkTogetherStart.started,
  });

  final LinkTogetherState initial;
  final LinkTogetherStart outcome;
  final calls = <String>[];

  @override
  LinkTogetherState build() => initial;

  @override
  Future<LinkTogetherStart> start() async {
    calls.add('start');
    if (outcome == LinkTogetherStart.started) {
      state = state.copyWith(phase: LinkTogetherPhase.active);
    }
    return outcome;
  }

  @override
  Future<void> stop({required bool onPhone}) async {
    calls.add(onPhone ? 'stop on phone' : 'stop on desktop');
    state = state.copyWith(phase: LinkTogetherPhase.idle);
  }

  @override
  Future<void> setShift(int shiftMs) async {
    calls.add('shift $shiftMs');
    state = state.copyWith(shiftMs: shiftMs);
  }
}

const _active = LinkTogetherState(phase: LinkTogetherPhase.active);

/// A `connect.devices` list held as given, without asking the host.
class _Devices extends LinkConnectDevices {
  _Devices(super.serverId, this.initial);

  final LinkConnectDevicesState initial;

  @override
  LinkConnectDevicesState build() => initial;
}

const _listedDevices = LinkConnectDevicesState(
  enabled: true,
  activeId: 'window-1',
  transferringTo: 'cast-1',
  devices: [
    LinkConnectDevice(
      id: 'phone-1',
      name: 'Phone',
      kind: 'phone',
      canPlay: true,
      active: false,
      self: true,
    ),
    LinkConnectDevice(
      id: 'window-1',
      name: 'Studio PC',
      kind: 'window',
      canPlay: true,
      active: true,
      self: false,
    ),
    LinkConnectDevice(
      id: 'cast-1',
      name: '',
      kind: 'cast',
      canPlay: true,
      active: false,
      self: false,
    ),
    LinkConnectDevice(
      id: 'future-1',
      name: '',
      kind: 'future-kind',
      canPlay: true,
      active: false,
      self: false,
    ),
    LinkConnectDevice(
      id: 'speaker-1',
      name: 'Desk Speaker',
      kind: 'server',
      canPlay: false,
      active: false,
      self: false,
    ),
  ],
);

/// The desktop as the player screens see it; only its name and the song
/// on its way there are read.
class _Remote implements RemotePlayback {
  _Remote([this.transfer]);

  final RemoteTransfer? transfer;

  @override
  String get name => 'Studio PC';

  @override
  Stream<RemoteTransfer?> get transfers => Stream.value(transfer);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Map<String, dynamic> _desktopState() => LinkPlayerState(
  track: const TrackRef(title: 'Desk Song', artist: 'Desk Artist'),
  playing: true,
  positionMs: 30000,
  durationMs: 180000,
  updatedMs: 1,
  queue: const [TrackRef(title: 'Desk Song', artist: 'Desk Artist')],
  index: 0,
  volume: 0.5,
).toJson();

Map<String, dynamic> _downloads() => {
  'items': [
    {
      'id': 'd1',
      'title': 'Fetching',
      'artist': 'Artist',
      'status': 'downloading',
      'progress': 0.4,
    },
    {'id': 'd2', 'title': 'Fetched', 'artist': 'Artist', 'status': 'completed'},
    {'id': 'd3', 'title': 'Broken', 'artist': 'Artist', 'status': 'failed'},
  ],
};

void main() {
  // Device controls use a SAF source, avoiding filesystem I/O in widget tests.
  final phoneItem = linkMediaItem(
    linkLocalMedia('a', title: 'Phone Song'),
  ).copyWith(extras: const {'source': 'content://audio/document/a.flac'});

  Widget host({
    required ThemeData theme,
    LinkClientApi? client,
    MediaItem? item,
    bool phonePlaying = false,
    bool onDesktop = false,
    RemotePlayback? remote,
    Widget? child,
    _Together? together,
    _DeviceController? controller,
    LinkClientHarness? harness,
    Map<String, LinkHandoff>? handoffs,
    LinkConnectDevicesState? devices,
  }) {
    final player = FakePhonePlayer(
      LinkPhoneSnapshot(
        queue: [?item],
        index: item == null ? -1 : 0,
        playing: phonePlaying,
      ),
    );
    final lookup = FakeLibraryLookup();
    return ProviderScope(
      overrides: [
        if (harness != null) ...harness.overrides,
        if (harness != null)
          linkPhoneClientProvider.overrideWith(
            (ref) => ref.watch(linkActiveClientProvider),
          )
        else if (controller == null)
          linkPhoneClientProvider.overrideWithValue(client),
        if (controller != null)
          linkClientControllerProvider.overrideWith(() => controller),
        if (controller != null)
          linkPhoneClientProvider.overrideWith((ref) {
            final activeServerId = ref
                .watch(linkClientControllerProvider)
                .activeServerId;
            return activeServerId == null
                ? client
                : controller.clients[activeServerId];
          }),
        localMediaItemProvider.overrideWith(() => _LocalItem(item)),
        playbackPlayingProvider.overrideWithValue(phonePlaying),
        linkPlaysOnDesktopProvider.overrideWith(
          () => _PlaysOnDesktop(onDesktop),
        ),
        activeRemotePlaybackProvider.overrideWithValue(remote),
        linkPlayTogetherProvider.overrideWith(() => together ?? _Together()),
        if (devices != null)
          linkConnectDevicesProvider.overrideWith2(
            (serverId) => _Devices(serverId, devices),
          ),
        if (handoffs == null)
          linkHandoffProvider.overrideWithValue(
            client == null
                ? null
                : LinkHandoff(
                    client: client,
                    player: player,
                    refs: LinkTrackRefCache(lookup: lookup),
                    resolver: LinkTrackResolver(lookup: lookup),
                  ),
          )
        else
          linkHandoffProvider.overrideWith(
            (ref) =>
                handoffs[ref.watch(linkPhoneClientProvider)?.server.serverId],
          ),
      ],
      child: MaterialApp(
        theme: theme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body:
              child ??
              Builder(
                builder: (context) => TextButton(
                  onPressed: () => showLinkDevicesSheet(context),
                  child: const Text('Open'),
                ),
              ),
        ),
      ),
    );
  }

  FakeLinkClient desktop({bool desktopPlays = true}) => FakeLinkClient(
    onGet: (op, query) => switch (op) {
      LinkOps.state => desktopPlays ? _desktopState() : <String, dynamic>{},
      LinkOps.downloads => _downloads(),
      LinkOps.handoffCurrent => _desktopState(),
      _ => null,
    },
    onPost: (op, body) => {'resolved': 1, 'missing': <int>[]},
  );

  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.text('Open'));
    await tester.pump();
    await pumpFrames(tester, 40);
  }

  SettingsItem row(WidgetTester tester, String key) =>
      tester.widget<SettingsItem>(find.byKey(ValueKey(key)));

  bool playsOnDesktop(WidgetTester tester) => ProviderScope.containerOf(
    tester.element(find.byType(Scaffold).first),
  ).read(linkPlaysOnDesktopProvider);

  for (final style in ['material', 'mornye']) {
    final theme = style == 'mornye'
        ? MornyeTheme.build(Brightness.light)
        : AppTheme.light();

    group('$style Devices sheet', () {
      for (final (typed, master) in [
        (false, true),
        (true, true),
        (false, false),
        (true, false),
      ]) {
        testWidgets('recovers a PC without changing playback or preferences '
            '(typed: $typed, master: $master)', (tester) async {
          SharedPreferences.setMockInitialValues({});
          final harness = LinkClientHarness()..onWifi = false;
          final handoffs = <String, LinkHandoff>{};
          final calls = <String>[];
          await tester.pumpWidget(
            host(
              theme: theme,
              item: phoneItem,
              phonePlaying: true,
              harness: harness,
              handoffs: handoffs,
              devices: const LinkConnectDevicesState(),
            ),
          );
          final container = ProviderScope.containerOf(
            tester.element(find.byType(Scaffold).first),
          );
          final controller = container.read(
            linkClientControllerProvider.notifier,
          );
          await controller.ensureLoaded();
          await controller.refreshLocalNetwork();
          final paired = await controller.pair(
            linkTestTarget('a'),
            '123456',
            typed: typed,
          );
          if (!master) await controller.setAutoRediscovery(false);
          final needsApproval = !master || !paired.autoRediscover;
          final session = harness.sessions.single;
          handoffs['a'] = _RecordingHandoff(session, calls);
          await pumpFrames(tester, 5);
          expect(harness.browser.started, 0);
          await open(tester);
          expect(harness.browser.started, 1);
          final action = find.text('Use new address');
          expect(action, findsNothing);
          harness.browser.resolve('a', '192.168.42.7');
          await pumpFrames(tester, 5);
          expect(find.text('Find automatically'), findsNothing);
          if (needsApproval) {
            expect(session.server.address, paired.address);
            expect(row(tester, 'link-device-desktop-a').onTap, isNull);
            harness.pairing.targets['192.168.42.7'] = linkTestTarget(
              'a',
              host: '192.168.42.7',
              pairing: false,
            );
            await tester.tap(action);
            await pumpFrames(tester, 10);
            expect(
              harness.pairing.probes.single.expectedFingerprint,
              paired.fingerprint,
            );
          }
          expect(action, findsNothing);
          expect(session.server.address, 'https://192.168.42.7:47710');
          expect(session.server.typedAddress, isFalse);
          expect(session.server.connectionId, paired.connectionId);
          expect(session.server.autoRediscover, paired.autoRediscover);
          expect(
            container.read(linkClientControllerProvider).autoRediscovery,
            master,
          );
          expect(harness.pairing.pins, ['123456']);
          if (needsApproval) {
            // Accepting the first move must not approve a later one.
            harness.browser.resolve('a', '192.168.42.8');
            await pumpFrames(tester, 5);
            expect(action, findsOneWidget);
            expect(session.server.address, 'https://192.168.42.7:47710');
            session.emit(LinkConnectionState.connected);
            await pumpFrames(tester, 10);
            await tester.runAsync(pumpEventQueue);
            await tester.pump();
            expect(harness.browser.stopped, 1);
            expect(row(tester, 'link-device-desktop-a').onTap, isNotNull);
          }
          expect(calls, isEmpty);
          expect(playsOnDesktop(tester), isFalse);
          expect(row(tester, 'link-device-phone').selected, isTrue);
          Navigator.of(tester.element(find.byType(LinkDevicesSheet))).pop();
          await pumpFrames(tester, 40);
          // Stopping the browser awaits cancellation of the event stream.
          await tester.runAsync(pumpEventQueue);
          await tester.pump();
          expect(harness.browser.stopped, 1);
          await tester.pumpWidget(const SizedBox());
        });
      }

      testWidgets('lists this phone, the desktop and its downloads', (
        tester,
      ) async {
        await tester.pumpWidget(
          host(theme: theme, client: desktop(), item: phoneItem),
        );
        await open(tester);

        expect(find.text('This phone'), findsOneWidget);
        expect(find.text('Studio PC'), findsOneWidget);
        expect(find.text('Connected'), findsOneWidget);
        // This phone plays, so it is checked and does nothing on a tap.
        expect(row(tester, 'link-device-phone').selected, isTrue);
        expect(row(tester, 'link-device-phone').onTap, isNull);
        expect(row(tester, 'link-device-desktop-server-1').selected, isFalse);
        expect(row(tester, 'link-device-desktop-server-1').onTap, isNotNull);
        // The desktop's own player now lives in Now Playing.
        expect(find.text('Desk Song'), findsNothing);

        await tester.scrollUntilVisible(
          find.text('Broken'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        expect(find.text('Downloads on Studio PC'), findsOneWidget);
        expect(find.text('Artist · Downloading 40%'), findsOneWidget);
        expect(find.text('Artist · Done'), findsOneWidget);
        expect(find.text('Artist · Failed'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('uses the desktop fallback when its name is empty', (
        tester,
      ) async {
        final client = FakeLinkClient(
          server: linkTestServer.copyWith(name: ''),
        );
        await tester.pumpWidget(host(theme: theme, client: client));
        await open(tester);

        expect(row(tester, 'link-device-desktop-server-1').title, 'Mornye');
      });

      testWidgets(
        'shows all paired computers in the player without a default',
        (tester) async {
          const office = LinkServerRecord(
            serverId: 'server-2',
            name: 'Office PC',
            connectionId: 'conn-2',
            address: 'https://192.0.2.11:8443',
            fingerprint: 'ef:gh',
          );
          final studioClient = desktop();
          final officeClient = FakeLinkClient(
            server: office,
            onGet: (op, query) => switch (op) {
              LinkOps.state => <String, dynamic>{},
              LinkOps.downloads => _downloads(),
              _ => null,
            },
          );
          final controller = _DeviceController(
            const LinkClientState(
              loaded: true,
              servers: [linkTestServer, office],
              connections: {
                'server-1': LinkConnectionState.connected,
                'server-2': LinkConnectionState.connected,
              },
            ),
            {'server-1': studioClient, 'server-2': officeClient},
          );
          await tester.pumpWidget(
            host(
              theme: theme,
              controller: controller,
              child: const LinkDevicesButton(),
            ),
          );
          await tester.tap(find.byKey(const ValueKey('link-devices-button')));
          await tester.pump();
          await pumpFrames(tester, 40);

          expect(find.text('Studio PC'), findsOneWidget);
          expect(find.text('Office PC'), findsOneWidget);
          expect(row(tester, 'link-device-desktop-server-1').onTap, isNotNull);
          expect(row(tester, 'link-device-desktop-server-2').onTap, isNotNull);

          await tester.tap(find.text('Office PC'));
          await tester.pump();
          await pumpFrames(tester, 40);

          expect(controller.state.activeServerId, 'server-2');
          expect(playsOnDesktop(tester), isTrue);
          expect(find.byType(LinkDevicesSheet), findsNothing);
        },
      );

      testWidgets('a disconnected non-active computer cannot be selected', (
        tester,
      ) async {
        const offline = LinkServerRecord(
          serverId: 'server-2',
          name: '',
          connectionId: 'conn-2',
          address: 'https://192.0.2.11:8443',
          fingerprint: 'ef:gh',
        );
        final studioClient = desktop();
        final controller = _DeviceController(
          const LinkClientState(
            loaded: true,
            servers: [linkTestServer, offline],
            activeServerId: 'server-1',
            connection: LinkConnectionState.connected,
            connections: {
              'server-1': LinkConnectionState.connected,
              'server-2': LinkConnectionState.disconnected,
            },
          ),
          {'server-1': studioClient},
        );
        await tester.pumpWidget(
          host(theme: theme, client: studioClient, controller: controller),
        );
        await open(tester);

        expect(row(tester, 'link-device-desktop-server-2').onTap, isNull);
        expect(row(tester, 'link-device-desktop-server-2').title, 'Mornye');
      });

      testWidgets(
        'other computers cannot be selected while Play together is active',
        (tester) async {
          const office = LinkServerRecord(
            serverId: 'server-2',
            name: 'Office PC',
            connectionId: 'conn-2',
            address: 'https://192.0.2.11:8443',
            fingerprint: 'ef:gh',
          );
          final studioClient = desktop();
          final officeClient = FakeLinkClient(server: office);
          final controller = _DeviceController(
            const LinkClientState(
              loaded: true,
              servers: [linkTestServer, office],
              activeServerId: 'server-1',
              connection: LinkConnectionState.connected,
              connections: {
                'server-1': LinkConnectionState.connected,
                'server-2': LinkConnectionState.connected,
              },
            ),
            {'server-1': studioClient, 'server-2': officeClient},
          );
          await tester.pumpWidget(
            host(
              theme: theme,
              client: studioClient,
              controller: controller,
              together: _Together(initial: _active),
            ),
          );
          await open(tester);

          expect(row(tester, 'link-device-desktop-server-2').onTap, isNull);
        },
      );

      testWidgets(
        'selecting a computer while the phone is paused preserves its current queue',
        (tester) async {
          const office = LinkServerRecord(
            serverId: 'server-2',
            name: 'Office PC',
            connectionId: 'conn-2',
            address: 'https://192.0.2.11:8443',
            fingerprint: 'ef:gh',
          );
          final studioClient = desktop();
          final officeClient = FakeLinkClient(
            server: office,
            onGet: (op, query) => switch (op) {
              LinkOps.state => _desktopState(),
              _ => null,
            },
          );
          final controller = _DeviceController(
            const LinkClientState(
              loaded: true,
              servers: [linkTestServer, office],
              activeServerId: 'server-1',
              connection: LinkConnectionState.connected,
              connections: {
                'server-1': LinkConnectionState.connected,
                'server-2': LinkConnectionState.connected,
              },
            ),
            {'server-1': studioClient, 'server-2': officeClient},
          );
          final calls = <String>[];
          await tester.pumpWidget(
            host(
              theme: theme,
              client: studioClient,
              controller: controller,
              item: phoneItem,
              handoffs: {
                'server-1': _RecordingHandoff(studioClient, calls),
                'server-2': _RecordingHandoff(officeClient, calls),
              },
            ),
          );
          await open(tester);
          await tester.tap(find.text('Office PC'));
          await tester.pump();
          await tester.pump();

          expect(controller.state.activeServerId, 'server-2');
          expect(officeClient.gets, contains(LinkOps.state));
          expect(calls, isEmpty);
          expect(playsOnDesktop(tester), isTrue);
        },
      );

      for (final switchBack in [false, true]) {
        testWidgets(
          switchBack
              ? 'a late empty player reply cannot move music to the newly selected host'
              : 'a paused phone hands off when the selected computer has no track',
          (tester) async {
            const office = LinkServerRecord(
              serverId: 'server-2',
              name: 'Office PC',
              connectionId: 'conn-2',
              address: 'https://192.0.2.11:8443',
              fingerprint: 'ef:gh',
            );
            final studioClient = desktop();
            final pending = Completer<Map<String, dynamic>>();
            final officeClient = FakeLinkClient(
              server: office,
              onGet: (op, query) => switch (op) {
                LinkOps.state => pending.future,
                _ => null,
              },
            );
            final controller = _DeviceController(
              const LinkClientState(
                loaded: true,
                servers: [linkTestServer, office],
                activeServerId: 'server-1',
                connection: LinkConnectionState.connected,
                connections: {
                  'server-1': LinkConnectionState.connected,
                  'server-2': LinkConnectionState.connected,
                },
              ),
              {'server-1': studioClient, 'server-2': officeClient},
            );
            final calls = <String>[];
            await tester.pumpWidget(
              host(
                theme: theme,
                client: studioClient,
                controller: controller,
                item: phoneItem,
                handoffs: {
                  'server-1': _RecordingHandoff(studioClient, calls),
                  'server-2': _RecordingHandoff(officeClient, calls),
                },
              ),
            );
            await open(tester);
            await tester.tap(find.text('Office PC'));
            await tester.pump();
            await tester.pump();

            expect(controller.state.activeServerId, 'server-2');
            expect(officeClient.gets, contains(LinkOps.state));
            if (switchBack) await controller.setActive('server-1');
            pending.complete({});
            await tester.pump();
            await tester.pump();
            expect(calls, switchBack ? isEmpty : ['play:server-2']);
            expect(playsOnDesktop(tester), !switchBack);
          },
        );
      }

      testWidgets(
        'a failed desktop state read still selects the computer without handoff',
        (tester) async {
          const office = LinkServerRecord(
            serverId: 'server-2',
            name: 'Office PC',
            connectionId: 'conn-2',
            address: 'https://192.0.2.11:8443',
            fingerprint: 'ef:gh',
          );
          final studioClient = desktop();
          final officeClient = FakeLinkClient(
            server: office,
            onGet: (op, query) {
              if (op == LinkOps.state) throw StateError('connection lost');
              return null;
            },
          );
          final controller = _DeviceController(
            const LinkClientState(
              loaded: true,
              servers: [linkTestServer, office],
              activeServerId: 'server-1',
              connection: LinkConnectionState.connected,
              connections: {
                'server-1': LinkConnectionState.connected,
                'server-2': LinkConnectionState.connected,
              },
            ),
            {'server-1': studioClient, 'server-2': officeClient},
          );
          final calls = <String>[];
          await tester.pumpWidget(
            host(
              theme: theme,
              client: studioClient,
              controller: controller,
              item: phoneItem,
              handoffs: {
                'server-1': _RecordingHandoff(studioClient, calls),
                'server-2': _RecordingHandoff(officeClient, calls),
              },
            ),
          );
          await open(tester);
          await tester.tap(find.text('Office PC'));
          await tester.pump();
          await tester.pump();

          expect(controller.state.activeServerId, 'server-2');
          expect(calls, isEmpty);
          expect(playsOnDesktop(tester), isTrue);
        },
      );

      testWidgets(
        'continues the current desktop queue before handing off to another',
        (tester) async {
          const office = LinkServerRecord(
            serverId: 'server-2',
            name: 'Office PC',
            connectionId: 'conn-2',
            address: 'https://192.0.2.11:8443',
            fingerprint: 'ef:gh',
          );
          final studioClient = desktop();
          final officeClient = FakeLinkClient(server: office);
          final controller = _DeviceController(
            const LinkClientState(
              loaded: true,
              servers: [linkTestServer, office],
              activeServerId: 'server-1',
              connection: LinkConnectionState.connected,
              connections: {
                'server-1': LinkConnectionState.connected,
                'server-2': LinkConnectionState.connected,
              },
            ),
            {'server-1': studioClient, 'server-2': officeClient},
          );
          final calls = <String>[];
          await tester.pumpWidget(
            host(
              theme: theme,
              client: studioClient,
              controller: controller,
              onDesktop: true,
              phonePlaying: false,
              item: phoneItem,
              handoffs: {
                'server-1': _RecordingHandoff(studioClient, calls),
                'server-2': _RecordingHandoff(officeClient, calls),
              },
              child: const LinkDevicesButton(),
            ),
          );
          await tester.tap(find.byKey(const ValueKey('link-devices-button')));
          await tester.pump();
          await pumpFrames(tester, 40);
          await tester.tap(find.text('Office PC'));
          await tester.pump();
          await tester.pump();

          expect(calls, ['continue:server-1', 'play:server-2']);
          expect(controller.state.activeServerId, 'server-2');
          expect(playsOnDesktop(tester), isTrue);
        },
      );

      testWidgets(
        'connect.devices highlights the phone and hands off locally',
        (tester) async {
          final client = FakeLinkClient(
            server: linkTestServer.copyWith(
              features: const [LinkHostFeatures.connectDevices],
            ),
            onGet: (op, _) => switch (op) {
              LinkOps.devices => {
                'activeId': 'phone-1',
                'targetId': 'cast-1',
                'devices': [
                  {
                    'id': 'phone-1',
                    'name': 'Phone',
                    'kind': 'phone',
                    'canPlay': true,
                    'active': true,
                    'self': true,
                  },
                  {
                    'id': 'cast-1',
                    'name': 'Living Room',
                    'kind': 'cast',
                    'canPlay': true,
                    'active': false,
                    'self': false,
                  },
                  {
                    'id': 'future-1',
                    'name': 'Future Device',
                    'kind': 'future-kind',
                    'canPlay': true,
                    'active': false,
                    'self': false,
                  },
                ],
              },
              LinkOps.state => _desktopState(),
              LinkOps.downloads => _downloads(),
              _ => null,
            },
            onPost: (op, body) => op == LinkOps.transfer
                ? {
                    'activeId': 'cast-1',
                    'targetId': 'cast-1',
                    'devices': const <Object?>[],
                  }
                : {'resolved': 1, 'missing': <int>[]},
          );
          await tester.pumpWidget(
            host(
              theme: theme,
              client: client,
              item: phoneItem,
              phonePlaying: true,
            ),
          );
          await open(tester);

          expect(find.text('This phone'), findsOneWidget);
          expect(find.text('Living Room'), findsOneWidget);
          expect(find.text('Future Device'), findsOneWidget);
          final phone = tester.widget<SettingsItem>(
            find.byKey(const ValueKey('link-connect-device-phone-1')),
          );
          final cast = tester.widget<SettingsItem>(
            find.byKey(const ValueKey('link-connect-device-cast-1')),
          );
          expect(phone.selected, isTrue);
          expect(phone.onTap, isNull);
          expect(cast.onTap, isNotNull);
          final future = tester.widget<SettingsItem>(
            find.byKey(const ValueKey('link-connect-device-future-1')),
          );
          expect(future.icon, Icons.devices_other);

          await tester.tap(
            find.byKey(const ValueKey('link-connect-device-cast-1')),
          );
          await tester.pump();
          await tester.pump();

          expect(client.posts.single.op, LinkOps.handoffPlay);
          expect(client.posts.single.body['target'], 'cast-1');
          expect(client.posts.single.body['queue'], isNotEmpty);
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'connect.devices: This phone takes over the active device, not the default',
        (tester) async {
          final queries = <Map<String, String>>[];
          final client = FakeLinkClient(
            server: linkTestServer.copyWith(
              features: const [LinkHostFeatures.connectDevices],
            ),
            onGet: (op, query) {
              if (op == LinkOps.handoffCurrent) queries.add(query);
              return switch (op) {
                LinkOps.devices => {
                  'activeId': 'cast-1',
                  'targetId': 'window-1',
                  'devices': [
                    {
                      'id': 'phone-1',
                      'name': 'Phone',
                      'kind': 'phone',
                      'canPlay': true,
                      'self': true,
                    },
                    {
                      'id': 'window-1',
                      'name': 'Studio PC',
                      'kind': 'window',
                      'canPlay': true,
                    },
                    {
                      'id': 'cast-1',
                      'name': 'Living Room',
                      'kind': 'cast',
                      'canPlay': true,
                      'active': true,
                    },
                  ],
                },
                LinkOps.state => _desktopState(),
                LinkOps.downloads => _downloads(),
                LinkOps.handoffCurrent => _desktopState(),
                _ => null,
              };
            },
            onPost: (op, body) => {'resolved': 1, 'missing': <int>[]},
          );
          await tester.pumpWidget(host(theme: theme, client: client));
          await open(tester);

          await tester.tap(
            find.byKey(const ValueKey('link-connect-device-phone-1')),
          );
          await tester.pump();
          await tester.pump();

          expect(queries, [
            {'target': 'cast-1'},
          ]);
          for (final post in client.posts.where(
            (post) => post.op == LinkOps.command,
          )) {
            expect(post.body['target'], 'cast-1');
          }
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'connect.devices keeps the phone and computer rows until devices load',
        (tester) async {
          final client = FakeLinkClient(
            server: linkTestServer.copyWith(
              features: const [LinkHostFeatures.connectDevices],
            ),
            onGet: (op, _) => switch (op) {
              LinkOps.devices => throw const LinkException(
                'unavailable',
                'offline',
              ),
              LinkOps.state => _desktopState(),
              LinkOps.downloads => _downloads(),
              _ => null,
            },
            onPost: (op, body) => {'resolved': 1, 'missing': <int>[]},
          );
          await tester.pumpWidget(
            host(
              theme: theme,
              client: client,
              item: phoneItem,
              phonePlaying: true,
            ),
          );
          await open(tester);

          expect(
            find.byKey(const ValueKey('link-device-phone')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('link-device-desktop-server-1')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'connect.devices with nothing active hands the phone queue off',
        (tester) async {
          final client = FakeLinkClient(
            server: linkTestServer.copyWith(
              features: const [LinkHostFeatures.connectDevices],
            ),
            onGet: (op, _) => switch (op) {
              LinkOps.devices => {
                'activeId': null,
                'targetId': 'cast-1',
                'devices': [
                  {
                    'id': 'phone-1',
                    'name': 'Phone',
                    'kind': 'phone',
                    'canPlay': true,
                    'active': false,
                    'self': true,
                  },
                  {
                    'id': 'cast-1',
                    'name': 'Living Room',
                    'kind': 'cast',
                    'canPlay': true,
                    'active': false,
                    'self': false,
                  },
                ],
              },
              LinkOps.state => _desktopState(),
              LinkOps.downloads => _downloads(),
              _ => null,
            },
            onPost: (op, body) => op == LinkOps.handoffPlay
                ? {'resolved': 1, 'missing': <int>[]}
                : null,
          );
          await tester.pumpWidget(
            host(
              theme: theme,
              client: client,
              item: phoneItem,
              phonePlaying: true,
            ),
          );
          await open(tester);
          await tester.tap(
            find.byKey(const ValueKey('link-connect-device-cast-1')),
          );
          await tester.pump();
          await tester.pump();

          expect(client.posts.single.op, LinkOps.handoffPlay);
          expect(client.posts.single.body['target'], 'cast-1');
          expect(tester.takeException(), isNull);
        },
      );

      for (final (id, call) in [
        ('window-1', 'stop on desktop'),
        ('phone-1', 'stop on phone'),
      ]) {
        testWidgets('choosing $id in the list while together ends it there', (
          tester,
        ) async {
          final together = _Together(initial: _active);
          final client = FakeLinkClient(
            server: linkTestServer.copyWith(
              features: const [LinkHostFeatures.connectDevices],
            ),
            onGet: (op, _) => switch (op) {
              LinkOps.state => _desktopState(),
              LinkOps.downloads => _downloads(),
              _ => null,
            },
          );
          await tester.pumpWidget(
            host(
              theme: theme,
              client: client,
              item: phoneItem,
              phonePlaying: true,
              together: together,
              devices: _listedDevices.copyWith(transferringTo: () => null),
            ),
          );
          await open(tester);
          final key = 'link-connect-device-$id';
          expect(row(tester, key).selected, isFalse);
          expect(row(tester, 'link-play-together').selected, isTrue);

          await tester.tap(find.byKey(ValueKey(key)));
          await tester.pumpAndSettle();
          expect(together.calls, [call]);
          expect(client.posts, isEmpty);
          expect(find.byKey(ValueKey(key)), findsNothing);
        });
      }

      testWidgets(
        'connect.devices ends Play together before handing off to another device',
        (tester) async {
          final together = _Together(initial: _active);
          final client = FakeLinkClient(
            server: linkTestServer.copyWith(
              features: const [LinkHostFeatures.connectDevices],
            ),
            onGet: (op, _) => switch (op) {
              LinkOps.devices => {
                'activeId': 'phone-1',
                'targetId': 'cast-1',
                'devices': [
                  {
                    'id': 'phone-1',
                    'name': 'Phone',
                    'kind': 'phone',
                    'canPlay': true,
                    'active': true,
                    'self': true,
                  },
                  {
                    'id': 'cast-1',
                    'name': 'Living Room',
                    'kind': 'cast',
                    'canPlay': true,
                    'active': false,
                    'self': false,
                  },
                ],
              },
              LinkOps.state => _desktopState(),
              LinkOps.downloads => _downloads(),
              _ => null,
            },
            onPost: (op, body) => op == LinkOps.handoffPlay
                ? {'resolved': 1, 'missing': <int>[]}
                : null,
          );
          await tester.pumpWidget(
            host(
              theme: theme,
              client: client,
              item: phoneItem,
              phonePlaying: true,
              together: together,
            ),
          );
          await open(tester);
          await tester.tap(
            find.byKey(const ValueKey('link-connect-device-cast-1')),
          );
          await tester.pump();
          await tester.pump();

          expect(together.calls, ['stop on desktop']);
          expect(client.posts.single.op, LinkOps.handoffPlay);
          expect(client.posts.single.body['target'], 'cast-1');
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'connect.devices rows: kind lines, a dimmed device, one spinner',
        (tester) async {
          await tester.pumpWidget(
            host(theme: theme, client: desktop(), devices: _listedDevices),
          );
          await open(tester);

          // Material holds the busy row's spinner in place of the check.
          Finder spinnerIn(String id) => find.descendant(
            of: find.byKey(ValueKey('link-connect-device-$id')),
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is AppProgressIndicator ||
                  widget is AppLoadingIndicator,
            ),
          );
          // Only the device playback moves to spins.
          expect(spinnerIn('cast-1'), findsOneWidget);
          for (final id in ['phone-1', 'window-1', 'future-1', 'speaker-1']) {
            expect(spinnerIn(id), findsNothing);
          }
          expect(row(tester, 'link-connect-device-window-1').selected, isTrue);

          // A device without a name takes its kind, else a plain label.
          expect(
            row(tester, 'link-connect-device-cast-1').title,
            'Cast device',
          );
          // The row playback moves to says so in place of its kind.
          expect(
            row(tester, 'link-connect-device-cast-1').subtitle,
            'Waiting for it to start',
          );
          expect(
            row(tester, 'link-connect-device-future-1').title,
            'Unnamed device',
          );
          expect(
            row(tester, 'link-connect-device-window-1').subtitle,
            'Computer',
          );
          expect(
            row(tester, 'link-connect-device-phone-1').title,
            'This phone',
          );
          expect(row(tester, 'link-connect-device-phone-1').subtitle, isNull);

          final speaker = row(tester, 'link-connect-device-speaker-1');
          expect(speaker.onTap, isNull);
          expect(speaker.subtitle, "Can't play right now");
          expect(speaker.icon, Icons.speaker);
          expect(
            tester
                .widget<SettingsDimmed>(
                  find.ancestor(
                    of: find.byKey(
                      const ValueKey('link-connect-device-speaker-1'),
                    ),
                    matching: find.byType(SettingsDimmed),
                  ),
                )
                .enabled,
            isFalse,
          );
          // Pick-one rows draw no page arrow.
          expect(
            find.descendant(
              of: find.byKey(const ValueKey('link-connect-device-phone-1')),
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is AppIcon &&
                    (widget.icon == Icons.chevron_right ||
                        widget.icon == CupertinoIcons.forward),
              ),
            ),
            findsNothing,
          );
          expect(tester.takeException(), isNull);
        },
      );

      testWidgets(
        'connect.devices lists every host in one list, the phone once',
        (tester) async {
          const office = LinkServerRecord(
            serverId: 'server-2',
            name: 'Office PC',
            connectionId: 'conn-2',
            address: 'https://192.0.2.11:8443',
            fingerprint: 'ef:gh',
          );
          const den = LinkServerRecord(
            serverId: 'server-3',
            name: 'Den PC',
            connectionId: 'conn-3',
            address: 'https://192.0.2.12:8443',
            fingerprint: 'ij:kl',
          );
          final studioClient = desktop();
          final officeClient = FakeLinkClient(server: office);
          final controller = _DeviceController(
            const LinkClientState(
              loaded: true,
              servers: [linkTestServer, office, den],
              activeServerId: 'server-1',
              connection: LinkConnectionState.connected,
              connections: {
                'server-1': LinkConnectionState.connected,
                'server-2': LinkConnectionState.connected,
                'server-3': LinkConnectionState.disconnected,
              },
            ),
            {'server-1': studioClient, 'server-2': officeClient},
          );
          await tester.pumpWidget(
            host(
              theme: theme,
              client: studioClient,
              controller: controller,
              // Nothing moving, so every row can be picked.
              devices: _listedDevices.copyWith(transferringTo: () => null),
            ),
          );
          await open(tester);

          // One phone row, taken from the current host's list.
          expect(find.text('This phone'), findsOneWidget);
          expect(find.byKey(const ValueKey('link-device-phone')), findsNothing);
          // Every connected host's devices, each saying whose it is.
          final studioWindow = row(
            tester,
            'link-connect-device-server-1/window-1',
          );
          final officeWindow = row(
            tester,
            'link-connect-device-server-2/window-1',
          );
          expect(studioWindow.subtitle, 'Computer · Studio PC');
          expect(officeWindow.subtitle, 'Computer · Office PC');
          // Only the current host's playing device is checked.
          expect(studioWindow.selected, isTrue);
          expect(officeWindow.selected, isFalse);
          expect(officeWindow.onTap, isNotNull);
          // No host row where its devices are listed; an offline host keeps
          // its own row.
          expect(
            find.byKey(const ValueKey('link-device-desktop-server-1')),
            findsNothing,
          );
          expect(row(tester, 'link-device-desktop-server-3').onTap, isNull);
        },
      );

      testWidgets('connect.devices names the listed device that plays', (
        tester,
      ) async {
        await tester.pumpWidget(
          host(
            theme: theme,
            client: desktop(),
            onDesktop: true,
            remote: _Remote(),
            devices: _listedDevices.copyWith(activeId: 'speaker-1'),
            child: const LinkPlayingOnLabel(),
          ),
        );
        await tester.pump();
        expect(find.text('Playing on Desk Speaker'), findsOneWidget);
        expect(find.text('Playing on Studio PC'), findsNothing);
      });

      testWidgets('connect.devices says which device a failed move was for', (
        tester,
      ) async {
        final client = FakeLinkClient(
          server: linkTestServer.copyWith(
            features: const [LinkHostFeatures.connectDevices],
          ),
          onGet: (op, _) => switch (op) {
            LinkOps.devices => {
              'activeId': 'window-1',
              'devices': [
                {
                  'id': 'phone-1',
                  'name': 'Phone',
                  'kind': 'phone',
                  'canPlay': true,
                  'self': true,
                },
                {
                  'id': 'window-1',
                  'name': 'Studio PC',
                  'kind': 'window',
                  'canPlay': true,
                  'active': true,
                },
                {
                  'id': 'cast-1',
                  'name': 'Living Room',
                  'kind': 'cast',
                  'canPlay': true,
                },
              ],
            },
            LinkOps.state => _desktopState(),
            LinkOps.downloads => _downloads(),
            _ => null,
          },
          onPost: (op, body) => op == LinkOps.transfer
              ? const LinkException('unavailable', 'offline')
              : null,
        );
        await tester.pumpWidget(host(theme: theme, client: client));
        await open(tester);
        await tester.tap(
          find.byKey(const ValueKey('link-connect-device-cast-1')),
        );
        await tester.pump();
        await tester.pump();

        expect(client.posts.single.op, LinkOps.transfer);
        expect(
          find.text("Couldn't move playback to Living Room."),
          findsOneWidget,
        );
      });

      testWidgets('a move waits on its row with the others dimmed, then says '
          'in plain words why nothing moved', (tester) async {
        Object? answer = const LinkException(
          LinkDeviceErrors.noAnswer,
          'No answer',
        );
        final client = FakeLinkClient(
          server: linkTestServer.copyWith(
            features: const [LinkHostFeatures.connectDevices],
          ),
          onGet: (op, _) => switch (op) {
            LinkOps.devices => {
              'activeId': 'window-1',
              'targetId': 'window-1',
              'devices': [
                {'id': 'phone-1', 'name': 'Phone', 'kind': 'phone'},
                {
                  'id': 'window-1',
                  'name': 'Studio PC',
                  'kind': 'window',
                  'canPlay': true,
                  'active': true,
                },
                {
                  'id': 'phone-2',
                  'name': 'Tablet',
                  'kind': 'phone',
                  'canPlay': true,
                },
                {
                  'id': 'phone-3',
                  'name': 'Old Phone',
                  'kind': 'phone',
                  'canPlay': false,
                  'why': LinkDeviceWhy.update,
                },
                {
                  'id': 'phone-4',
                  'name': 'Shared Phone',
                  'kind': 'phone',
                  'canPlay': false,
                  'why': LinkDeviceWhy.notAllowed,
                },
              ],
            },
            LinkOps.state => _desktopState(),
            LinkOps.downloads => _downloads(),
            _ => null,
          },
          onPost: (op, body) => answer,
        )..holdPost = Completer<void>();
        await tester.pumpWidget(host(theme: theme, client: client));
        await open(tester);

        // A device that cannot play says why in a few words.
        expect(
          row(tester, 'link-connect-device-phone-3').subtitle,
          'Needs a newer app version',
        );
        expect(
          row(tester, 'link-connect-device-phone-4').subtitle,
          "Doesn't allow control",
        );

        bool lit(String id) => tester
            .widget<SettingsDimmed>(
              find.ancestor(
                of: find.byKey(ValueKey('link-connect-device-$id')),
                matching: find.byType(SettingsDimmed),
              ),
            )
            .enabled;
        await tester.tap(find.text('Tablet'));
        await tester.pump();
        // The sheet stays open while the tablet has not started.
        expect(
          row(tester, 'link-connect-device-phone-2').subtitle,
          'Waiting for it to start',
        );
        expect(row(tester, 'link-connect-device-phone-2').onTap, isNull);
        expect(lit('phone-2'), isTrue);
        expect(lit('window-1'), isFalse);
        expect(lit('phone-1'), isFalse);
        // Play together waits for the move too.
        expect(row(tester, 'link-play-together').onTap, isNull);
        expect(
          tester
              .widget<SettingsDimmed>(
                find
                    .ancestor(
                      of: find.byKey(const ValueKey('link-play-together')),
                      matching: find.byType(SettingsDimmed),
                    )
                    .first,
              )
              .enabled,
          isFalse,
        );

        client.holdPost!.complete();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.text('Waiting for it to start'), findsNothing);
        expect(
          find.text("Tablet didn't answer, so playback stayed where it was."),
          findsOneWidget,
        );

        // A refusal names it too.
        answer = const LinkException(LinkDeviceErrors.refused, 'No');
        client.holdPost = null;
        ScaffoldMessenger.of(
          tester.element(find.text('Open')),
        ).removeCurrentSnackBar();
        await open(tester);
        await tester.tap(find.text('Tablet'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(
          find.textContaining("Tablet doesn't allow this."),
          findsOneWidget,
        );

        // A locked queue, and a source that refuses, each named.
        for (final (code, text) in [
          (
            LinkDeviceErrors.locked,
            'Tablet has its queue locked, so nothing moved.',
          ),
          (
            LinkDeviceErrors.sourceRefused,
            "Studio PC doesn't let its music move. It can be allowed in "
                'Mornye Link on Studio PC.',
          ),
        ]) {
          answer = LinkException(code, 'No');
          ScaffoldMessenger.of(
            tester.element(find.text('Open')),
          ).removeCurrentSnackBar();
          await open(tester);
          await tester.tap(find.text('Tablet'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 500));
          expect(find.text(text), findsOneWidget);
        }
      });

      testWidgets('this phone takes another phone\'s music by moving it, as '
          'any other move', (tester) async {
        final client = FakeLinkClient(
          server: linkTestServer.copyWith(
            features: const [LinkHostFeatures.connectDevices],
          ),
          onGet: (op, _) => switch (op) {
            LinkOps.devices => {
              'activeId': 'phone-2',
              'targetId': 'window-1',
              'devices': [
                {
                  'id': 'phone-1',
                  'name': 'Phone',
                  'kind': 'phone',
                  'canPlay': true,
                  'self': true,
                },
                {
                  'id': 'window-1',
                  'name': 'Studio PC',
                  'kind': 'window',
                  'canPlay': true,
                },
                {
                  'id': 'phone-2',
                  'name': 'Tablet',
                  'kind': 'phone',
                  'canPlay': true,
                  'active': true,
                },
              ],
            },
            LinkOps.state => _desktopState(),
            LinkOps.downloads => _downloads(),
            _ => null,
          },
          onPost: (op, body) => op == LinkOps.transfer ? {'skipped': 0} : null,
        );
        await tester.pumpWidget(host(theme: theme, client: client));
        await open(tester);
        await tester.tap(
          find.byKey(const ValueKey('link-connect-device-phone-1')),
        );
        await tester.pump();
        await tester.pump();

        expect(client.posts.single.op, LinkOps.transfer);
        expect(client.posts.single.body['target'], 'phone-1');
        expect(client.gets, isNot(contains(LinkOps.handoffCurrent)));
        await tester.pump(const Duration(seconds: 5));
      });

      testWidgets('choosing the desktop moves what the phone plays there', (
        tester,
      ) async {
        final client = desktop();
        await tester.pumpWidget(
          host(
            theme: theme,
            client: client,
            item: phoneItem,
            phonePlaying: true,
          ),
        );
        await open(tester);
        await tester.tap(find.text('Studio PC'));
        await tester.pump();
        await tester.pump();

        expect(client.posts.single.op, LinkOps.handoffPlay);
        expect(playsOnDesktop(tester), isTrue);
        await tester.pump(const Duration(seconds: 5));
      });

      testWidgets('moving to another phone names it and keeps this phone off '
          "the host's player", (tester) async {
        final client = FakeLinkClient(
          server: linkTestServer.copyWith(
            features: const [LinkHostFeatures.connectDevices],
          ),
          onGet: (op, _) => switch (op) {
            LinkOps.devices => {
              'activeId': 'phone-1',
              'targetId': 'window-1',
              'devices': [
                {
                  'id': 'phone-1',
                  'name': 'Phone',
                  'kind': 'phone',
                  'canPlay': true,
                  'active': true,
                  'self': true,
                },
                {
                  'id': 'window-1',
                  'name': 'Studio PC',
                  'kind': 'window',
                  'canPlay': true,
                },
                {
                  'id': 'phone-2',
                  'name': 'Tablet',
                  'kind': 'phone',
                  'canPlay': true,
                },
              ],
            },
            LinkOps.state => _desktopState(),
            LinkOps.downloads => _downloads(),
            _ => null,
          },
          onPost: (op, body) => {'resolved': 1, 'missing': <int>[]},
        );
        await tester.pumpWidget(
          host(
            theme: theme,
            client: client,
            item: phoneItem,
            phonePlaying: true,
          ),
        );
        await open(tester);
        await tester.tap(find.text('Tablet'));
        await tester.pump();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        final play = client.posts.last;
        expect(play.op, LinkOps.handoffPlay);
        expect(play.body['target'], 'phone-2');
        // The host's player is not where it plays.
        expect(playsOnDesktop(tester), isFalse);
        expect(find.text('Playing on Tablet'), findsOneWidget);
        await tester.pump(const Duration(seconds: 5));
      });

      testWidgets('choosing the desktop from a paused phone only switches', (
        tester,
      ) async {
        final client = desktop();
        await tester.pumpWidget(
          host(theme: theme, client: client, item: phoneItem),
        );
        await open(tester);
        await tester.tap(find.text('Studio PC'));
        await tester.pump();

        expect(client.posts, isEmpty);
        expect(playsOnDesktop(tester), isTrue);
      });

      testWidgets('the desktop that plays is checked and not chosen again', (
        tester,
      ) async {
        final client = desktop();
        await tester.pumpWidget(
          host(theme: theme, client: client, item: phoneItem, onDesktop: true),
        );
        await open(tester);

        expect(row(tester, 'link-device-desktop-server-1').selected, isTrue);
        expect(row(tester, 'link-device-desktop-server-1').onTap, isNull);
        await tester.tap(find.text('Studio PC'), warnIfMissed: false);
        await tester.pump();
        expect(client.posts, isEmpty);
        expect(find.byType(LinkDevicesSheet), findsOneWidget);
      });

      testWidgets('choosing this phone takes over what the desktop plays', (
        tester,
      ) async {
        final client = desktop();
        await tester.pumpWidget(
          host(theme: theme, client: client, item: phoneItem, onDesktop: true),
        );
        await open(tester);
        await tester.tap(find.text('This phone'));
        await tester.pump();
        await tester.pump();

        expect(client.gets, contains(LinkOps.handoffCurrent));
        await tester.pump(const Duration(seconds: 5));
      });

      testWidgets('choosing this phone with nothing on the desktop switches', (
        tester,
      ) async {
        final client = desktop(desktopPlays: false);
        await tester.pumpWidget(
          host(theme: theme, client: client, item: phoneItem, onDesktop: true),
        );
        await open(tester);
        await tester.tap(find.text('This phone'));
        await tester.pump();

        expect(client.gets, isNot(contains(LinkOps.handoffCurrent)));
        expect(playsOnDesktop(tester), isFalse);
      });

      testWidgets('a lost connection leaves the desktop unavailable', (
        tester,
      ) async {
        final client = desktop()
          ..connectionState = LinkConnectionState.disconnected;
        await tester.pumpWidget(
          host(theme: theme, client: client, item: phoneItem),
        );
        await open(tester);

        expect(find.text('Not connected'), findsOneWidget);
        expect(row(tester, 'link-device-desktop-server-1').onTap, isNull);
      });

      testWidgets('a phone host shows as a phone, without what it lacks', (
        tester,
      ) async {
        await tester.pumpWidget(
          host(theme: theme, client: desktop(), item: phoneItem),
        );
        await open(tester);
        expect(
          row(tester, 'link-device-desktop-server-1').icon,
          Icons.computer,
        );
        expect(find.text('File changes'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());

        final phone = FakeLinkClient(
          server: linkTestServer.announced(platform: 'android', features: []),
          onGet: (op, query) => switch (op) {
            LinkOps.state => _desktopState(),
            LinkOps.downloads => throw StateError('no downloads on a phone'),
            _ => null,
          },
        );
        await tester.pumpWidget(
          host(theme: theme, client: phone, item: phoneItem),
        );
        await open(tester);
        expect(
          row(tester, 'link-device-desktop-server-1').icon,
          Icons.phone_android,
        );
        expect(find.text('File changes'), findsNothing);
        expect(find.text('Downloads on Studio PC'), findsNothing);
        expect(phone.gets, isNot(contains(LinkOps.downloads)));
        expect(tester.takeException(), isNull);
      });

      testWidgets('the Devices button appears only with a paired desktop', (
        tester,
      ) async {
        await tester.pumpWidget(
          host(theme: theme, child: const LinkDevicesButton()),
        );
        expect(findByTooltip('Devices'), findsNothing);

        await tester.pumpWidget(
          host(
            theme: theme,
            client: desktop(),
            child: const LinkDevicesButton(),
          ),
        );
        expect(findByTooltip('Devices'), findsOneWidget);
        await tester.tap(findByTooltip('Devices'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(LinkDevicesSheet), findsOneWidget);
        expect(find.text('Studio PC'), findsOneWidget);
      });

      testWidgets('the Devices button shows the device that plays', (
        tester,
      ) async {
        final mornye = style == 'mornye';
        Finder glyph(IconData icon) => find.descendant(
          of: find.byKey(const ValueKey('link-devices-button')),
          matching: find.byWidgetPredicate(
            (widget) => widget is AppIcon && widget.icon == icon,
          ),
        );
        await tester.pumpWidget(
          host(
            theme: theme,
            client: desktop(),
            child: const LinkDevicesButton(),
          ),
        );
        expect(
          glyph(
            mornye ? CupertinoIcons.device_phone_portrait : Icons.phone_android,
          ),
          findsOneWidget,
        );

        await tester.pumpWidget(
          host(
            theme: theme,
            client: desktop(),
            onDesktop: true,
            remote: _Remote(),
            child: const LinkDevicesButton(),
          ),
        );
        expect(
          glyph(mornye ? CupertinoIcons.desktopcomputer : Icons.computer),
          findsOneWidget,
        );

        // Another phone shares its music: it is drawn as a phone.
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          host(
            theme: theme,
            client: FakeLinkClient(
              server: linkTestServer.announced(
                platform: 'android',
                features: [],
              ),
            ),
            onDesktop: true,
            remote: _Remote(),
            child: const Column(
              children: [LinkDevicesButton(), LinkPlayingOnLabel()],
            ),
          ),
        );
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is AppIcon &&
                widget.icon ==
                    (mornye
                        ? CupertinoIcons.device_phone_portrait
                        : Icons.phone_android),
          ),
          findsNWidgets(2),
        );
      });

      testWidgets('the sheet is as tall as its rows', (tester) async {
        await tester.pumpWidget(
          host(
            theme: theme,
            item: phoneItem,
            client: FakeLinkClient(
              onGet: (op, query) => switch (op) {
                LinkOps.downloads => {'items': <Object>[]},
                _ => <String, dynamic>{},
              },
            ),
          ),
        );
        await open(tester);

        expect(find.text('This phone'), findsOneWidget);
        // Three choices and a jobs row, not most of the screen.
        expect(
          tester.getSize(find.byType(LinkDevicesSheet)).height,
          lessThan(400),
        );
      });

      testWidgets('offers Play together, marked Beta, next to the devices', (
        tester,
      ) async {
        await tester.pumpWidget(
          host(theme: theme, client: desktop(), item: phoneItem),
        );
        await open(tester);

        final together = row(tester, 'link-play-together');
        expect(together.title, 'Play together');
        expect(together.subtitle, 'This phone and Studio PC');
        expect(together.selected, isFalse);
        expect(together.onTap, isNotNull);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('link-play-together')),
            matching: find.byType(BetaBadge),
          ),
          findsOneWidget,
        );
        // The three choices share one group.
        final group = tester.widget<SettingsGroup>(
          find
              .ancestor(
                of: find.byKey(const ValueKey('link-play-together')),
                matching: find.byType(SettingsGroup),
              )
              .first,
        );
        expect(group.children, hasLength(3));
        expect(find.byType(AppSlider), findsNothing);
      });

      testWidgets('Play together needs a connection and a song', (
        tester,
      ) async {
        final offline = desktop()
          ..connectionState = LinkConnectionState.disconnected;
        await tester.pumpWidget(
          host(theme: theme, client: offline, item: phoneItem),
        );
        await open(tester);
        expect(row(tester, 'link-play-together').onTap, isNull);
        // The desktop row above says it is not connected.
        expect(
          row(tester, 'link-play-together').subtitle,
          'This phone and Studio PC',
        );

        // Connected, but neither device has a song: the row says so.
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          host(theme: theme, client: desktop(desktopPlays: false)),
        );
        await open(tester);
        expect(row(tester, 'link-play-together').onTap, isNull);
        expect(
          row(tester, 'link-play-together').subtitle,
          'Play a song on either device first',
        );
      });

      testWidgets('starting it keeps the sheet open and shows the timing', (
        tester,
      ) async {
        final together = _Together();
        await tester.pumpWidget(
          host(
            theme: theme,
            client: desktop(),
            item: phoneItem,
            phonePlaying: true,
            together: together,
          ),
        );
        await open(tester);
        await tester.tap(find.text('Play together'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));

        expect(together.calls, ['start']);
        expect(find.byType(LinkDevicesSheet), findsOneWidget);
        expect(row(tester, 'link-play-together').selected, isTrue);
        expect(row(tester, 'link-play-together').onTap, isNull);
        // Neither device alone is checked; either one ends it there.
        expect(row(tester, 'link-device-phone').selected, isFalse);
        expect(row(tester, 'link-device-phone').onTap, isNotNull);
        expect(row(tester, 'link-device-desktop-server-1').selected, isFalse);
        expect(row(tester, 'link-device-desktop-server-1').onTap, isNotNull);
        expect(find.text('Phone timing'), findsOneWidget);
        expect(find.text('0 ms'), findsOneWidget);
        expect(find.text('Earlier'), findsOneWidget);
        expect(find.text('Later'), findsOneWidget);
        expect(
          tester.widget<AppSlider>(find.byType(AppSlider)).centered,
          isTrue,
        );
      });

      testWidgets('starting it spins as a busy device row does', (
        tester,
      ) async {
        await tester.pumpWidget(
          host(
            theme: theme,
            client: desktop(),
            item: phoneItem,
            phonePlaying: true,
            together: _Together(
              initial: const LinkTogetherState(
                phase: LinkTogetherPhase.starting,
              ),
            ),
          ),
        );
        await open(tester);
        Finder spinner(Type type) => find.descendant(
          of: find.byKey(const ValueKey('link-play-together')),
          matching: find.byType(type),
        );
        final mornye = style == 'mornye';
        expect(spinner(AppLoadingIndicator), findsNWidgets(mornye ? 0 : 1));
        expect(spinner(AppProgressIndicator), findsNWidgets(mornye ? 1 : 0));
      });

      testWidgets('the check leaving this phone eases out in Material', (
        tester,
      ) async {
        await tester.pumpWidget(
          host(
            theme: theme,
            client: desktop(),
            item: phoneItem,
            phonePlaying: true,
            together: _Together(),
          ),
        );
        await open(tester);
        final phoneCheck = find.descendant(
          of: find.byKey(const ValueKey('link-device-phone')),
          matching: find.byWidgetPredicate(
            (widget) => widget is AppIcon && widget.icon == Icons.check,
          ),
        );
        expect(phoneCheck, findsOneWidget);
        await tester.tap(find.text('Play together'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        expect(row(tester, 'link-device-phone').selected, isFalse);
        // Material fades the shared check out; Mornye drops it at once.
        if (style == 'mornye') {
          expect(phoneCheck, findsNothing);
          return;
        }
        double opacity() => tester
            .renderObject<RenderAnimatedOpacity>(
              find.ancestor(
                of: phoneCheck,
                matching: find.byType(AnimatedOpacity),
              ),
            )
            .opacity
            .value;
        expect(opacity(), allOf(greaterThan(0), lessThan(1)));
        await tester.pump(const Duration(seconds: 1));
        expect(opacity(), 0);
      });

      for (final (label, choice) in [
        ('This phone', 'stop on phone'),
        ('Studio PC', 'stop on desktop'),
      ]) {
        testWidgets('choosing $label while together ends it there', (
          tester,
        ) async {
          final together = _Together(initial: _active);
          final client = desktop();
          await tester.pumpWidget(
            host(
              theme: theme,
              client: client,
              item: phoneItem,
              phonePlaying: true,
              together: together,
            ),
          );
          await open(tester);
          await tester.tap(find.text(label));
          await tester.pump();
          await pumpFrames(tester);

          expect(together.calls, [choice]);
          expect(find.byType(LinkDevicesSheet), findsNothing);
          // No handoff: both already hold the queue.
          expect(
            client.posts.where((post) => post.op == LinkOps.handoffPlay),
            isEmpty,
          );
        });
      }

      testWidgets('the timing shows a signed value and saves on release', (
        tester,
      ) async {
        final together = _Together(
          initial: const LinkTogetherState(
            phase: LinkTogetherPhase.active,
            shiftMs: -120,
          ),
        );
        await tester.pumpWidget(
          host(
            theme: theme,
            client: desktop(),
            item: phoneItem,
            together: together,
          ),
        );
        await open(tester);
        // A real minus sign.
        expect(find.text('−120 ms'), findsOneWidget);

        await tester.drag(find.byType(AppSlider), const Offset(60, 0));
        await tester.pump();
        final saved = together.calls.single;
        expect(saved, startsWith('shift '));
        final value = int.parse(saved.substring('shift '.length));
        expect(value, greaterThan(-120));
        expect(value % 10, 0);
      });

      testWidgets('a start that fails closes the sheet and says why', (
        tester,
      ) async {
        final together = _Together(outcome: LinkTogetherStart.needsUpdate);
        await tester.pumpWidget(
          host(
            theme: theme,
            client: desktop(),
            item: phoneItem,
            together: together,
          ),
        );
        await open(tester);
        await tester.tap(find.text('Play together'));
        await tester.pump();
        await pumpFrames(tester);

        expect(find.byType(LinkDevicesSheet), findsNothing);
        final message = find.text(
          'Update Mornye on Studio PC to play together',
        );
        expect(message, findsOneWidget);
        // The message wears the style's own chrome.
        expect(
          find.ancestor(of: message, matching: find.byType(MornyeGlassPanel)),
          style == 'mornye' ? findsOneWidget : findsNothing,
        );
      });

      testWidgets('the timing closes when Play together ends', (tester) async {
        final together = _Together(initial: _active);
        await tester.pumpWidget(
          host(
            theme: theme,
            client: desktop(),
            item: phoneItem,
            together: together,
          ),
        );
        await open(tester);
        expect(find.byType(AppSlider), findsOneWidget);

        // As when the connection drops while the sheet is open.
        await together.stop(onPhone: true);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(AppSlider), findsNothing);
        expect(row(tester, 'link-device-phone').selected, isTrue);
        expect(tester.takeException(), isNull);
      });

      testWidgets('the timing fades as it closes', (tester) async {
        final together = _Together(initial: _active);
        await tester.pumpWidget(
          host(
            theme: theme,
            client: desktop(),
            item: phoneItem,
            together: together,
          ),
        );
        await open(tester);
        await together.stop(onPhone: true);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));

        // Still painted a frame in, part faded, not cut off at once.
        final slider = find.byType(AppSlider);
        expect(paintedRect(tester, slider).height, greaterThan(0));
        final fade = tester.widget<FadeTransition>(
          find
              .ancestor(of: slider, matching: find.byType(FadeTransition))
              .first,
        );
        expect(fade.opacity.value, inExclusiveRange(0, 1));
      });

      testWidgets('the player says where the music plays', (tester) async {
        await tester.pumpWidget(
          host(
            theme: theme,
            client: desktop(),
            child: const LinkPlayingOnLabel(),
          ),
        );
        expect(find.textContaining('Playing on'), findsNothing);

        await tester.pumpWidget(
          host(
            theme: theme,
            client: desktop(),
            onDesktop: true,
            remote: _Remote(),
            child: const LinkPlayingOnLabel(),
          ),
        );
        expect(find.text('Playing on Studio PC'), findsOneWidget);
        // Mornye names the device in Music's small footnote type.
        expect(
          tester
              .widget<Text>(find.text('Playing on Studio PC'))
              .style
              ?.fontSize,
          style == 'mornye' ? 13 : 14,
        );
        await tester.tap(find.text('Playing on Studio PC'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(LinkDevicesSheet), findsOneWidget);
      });

      final fades = style != 'mornye';
      testWidgets('the player ${fades ? 'fades' : 'swaps'} the label as the '
          'desktop takes over and gives back', (tester) async {
        Widget at({required bool remote}) => host(
          theme: theme,
          client: desktop(),
          onDesktop: remote,
          remote: remote ? _Remote() : null,
          child: const LinkPlayingOnLabel(idle: Text('On this phone')),
        );
        await tester.pumpWidget(at(remote: false));
        await tester.pumpWidget(at(remote: true));
        await tester.pump(const Duration(milliseconds: 32));
        expect(find.text('Playing on Studio PC'), findsOneWidget);
        expect(
          find.text('On this phone'),
          fades ? findsOneWidget : findsNothing,
        );
        await tester.pumpAndSettle();
        expect(find.text('On this phone'), findsNothing);

        await tester.pumpWidget(at(remote: false));
        await tester.pump(const Duration(milliseconds: 32));
        expect(find.text('On this phone'), findsOneWidget);
        expect(
          find.text('Playing on Studio PC'),
          fades ? findsOneWidget : findsNothing,
        );
        await tester.pumpAndSettle();
        expect(find.text('Playing on Studio PC'), findsNothing);
      });

      testWidgets('the player shows a song on its way to the desktop', (
        tester,
      ) async {
        await tester.pumpWidget(
          host(
            theme: theme,
            client: desktop(),
            onDesktop: true,
            remote: _Remote(const RemoteTransfer(sent: 25, total: 100)),
            child: const LinkPlayingOnLabel(),
          ),
        );
        await tester.pump();
        expect(
          find.textContaining('Sending this song to Studio PC'),
          findsOneWidget,
        );
        expect(find.text('Playing on Studio PC'), findsNothing);
        expect(
          find.byKey(const ValueKey('link-sending-progress')),
          findsOneWidget,
        );
      });
    });
  }
}
