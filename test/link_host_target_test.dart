import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/link/desktop/link_desktop_backend.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart';
import 'package:mornye/services/link/desktop/link_host_files.dart';
import 'package:mornye/services/link/features/link_computer_permissions.dart';
import 'package:mornye/services/link/features/link_handoff.dart';
import 'package:mornye/services/link/features/link_phone_player.dart';
import 'package:mornye/services/link/features/link_track_resolver.dart';
import 'package:mornye/services/link/link_host_router.dart';
import 'package:mornye/services/link/link_permissions.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/link/together/link_together_coordinator.dart';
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

class _Playing extends Notifier<bool> {
  @override
  bool build() => false;
}

final _playingProvider = NotifierProvider<_Playing, bool>(_Playing.new);

const _requester = LinkClientInfo(
  deviceId: 'p1',
  name: 'Pixel',
  platform: 'android',
);
const _target = LinkClientInfo(
  deviceId: 'p2',
  name: 'Tablet',
  platform: 'android',
);
const _older = LinkClientInfo(
  deviceId: 'p3',
  name: 'Old phone',
  platform: 'android',
);

/// The requester's own song, which the target has too.
final _mine = _song('mine', title: 'Mine', artist: 'Band');

/// A phone's song by a content URI: naming it reads no file.
PlayableMedia _song(String id, {required String title, String? artist}) =>
    PlayableMedia(
      id: id,
      source: 'content://media/$id',
      title: title,
      artist: artist ?? 'Band',
      album: 'Album',
    );

void main() {
  for (final phoneHost in [false, true]) {
    group(phoneHost ? 'a phone as host' : 'a computer as host', () {
      late FakeLinkBackend backend;
      late FakeLinkPlayer player;
      late ProviderContainer container;
      final phones = <LinkBridgedPhone>[];

      setUp(() {
        debugDesktopPlatformOverride = !phoneHost;
        backend = FakeLinkBackend()
          ..catalogSongs = 1
          ..deviceList = [
            for (final client in const [_requester, _target, _older])
              LinkPairedDevice(
                deviceId: client.deviceId,
                name: client.name,
                platform: client.platform,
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
        WidgetsBinding.instance.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
      });

      /// Runs what is due now, the phones' state reports included.
      Future<void> flush(WidgetTester tester) async {
        for (var i = 0; i < 20; i++) {
          await tester.pump(Duration.zero);
        }
      }

      Future<void> boot(WidgetTester tester) async {
        SharedPreferences.setMockInitialValues({
          if (phoneHost) linkPhoneHostEnabledKey: true,
          if (phoneHost) linkPhoneHostNameKey: 'Studio',
          if (!phoneHost) linkDesktopEnabledKey: true,
          if (!phoneHost) linkDesktopNameKey: 'Studio',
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
            if (phoneHost) ...[
              linkClientSupportedProvider.overrideWithValue(true),
              linkPhoneHostIdentityProvider.overrideWithValue((
                name: () async => 'Studio',
                platform: 'android',
              )),
              playbackPlayingProvider.overrideWith(
                (ref) => ref.watch(_playingProvider),
              ),
              linkHostFilesProvider.overrideWithValue(
                LinkHostFiles(
                  open: (uri) async => (path: '/dev/null', token: 'token'),
                  close: (_) async {},
                ),
              ),
            ],
          ],
        );
        container.listen(linkDesktopHostProvider, (_, _) {});
        await flush(tester);
        expect(container.read(linkDesktopHostProvider).running, isTrue);
      }

      /// The requester and the target run the phone session; the older
      /// phone only reports its player.
      Future<({LinkBridgedPhone requester, LinkBridgedPhone target})> connect(
        WidgetTester tester, {
        LinkComputerAllows? targetAllows,
      }) async {
        backend.connect(const [_requester, _target, _older]);
        await flush(tester);
        final requester = LinkBridgedPhone(
          backend,
          'p1',
          hostFeatures: const [LinkHostFeatures.connectDevices],
          tracks: [
            LinkLocalTrack(_mine),
            LinkLocalTrack(
              _song('theirs-on-1', title: 'Theirs', artist: 'Band'),
            ),
          ],
        );
        final target = LinkBridgedPhone(
          backend,
          'p2',
          hostFeatures: const [LinkHostFeatures.connectDevices],
          allows: targetAllows,
          tracks: [
            LinkLocalTrack(_song('mine-on-2', title: 'Mine', artist: 'Band')),
          ],
        );
        phones.addAll([requester, target]);
        requester.player.update(
          LinkPhoneSnapshot(queue: [linkMediaItem(_mine)], index: 0),
        );
        await requester.player.play();
        target.player.update(
          LinkPhoneSnapshot(
            queue: [
              linkMediaItem(_song('theirs', title: 'Theirs', artist: 'Band')),
            ],
            index: 0,
          ),
        );
        await flush(tester);
        return (requester: requester, target: target);
      }

      Future<T> run<T>(WidgetTester tester, Future<T> request) async {
        var done = false;
        request.whenComplete(() => done = true).ignore();
        await flush(tester);
        expect(done, isTrue, reason: 'no answer came');
        return request;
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

      Future<Object> refusal(
        WidgetTester tester,
        Future<Object?> request,
      ) async {
        Object? error;
        request
            .then(
              (_) {},
              onError: (Object e) {
                error = e;
              },
            )
            .ignore();
        await flush(tester);
        expect(error, isA<LinkException>());
        return error!;
      }

      LinkHandoff handoffWithTarget(LinkBridgedPhone phone, String target) {
        final refs = LinkTrackRefCache(
          lookup: phone.lookup,
          server: phone.client.server,
        );
        return LinkHandoff(
          client: phone.client,
          player: phone.player,
          refs: refs,
          resolver: LinkTrackResolver(
            lookup: phone.lookup,
            server: phone.client.server,
          ),
          target: target,
        );
      }

      testWidgets('every request a phone can send with a target acts on that '
          'device or is refused, and nothing sounds here', (tester) async {
        await boot(tester);
        // This host announces the list, so phones send `target` to it.
        expect(
          backend.startFeatures,
          contains(LinkHostFeatures.connectDevices),
        );
        final (:requester, :target) = await connect(tester);
        final relayed = <String>{};

        // Play on: the requester's queue starts on the target, which says
        // so; only then does the requester pause.
        final moved = await run(
          tester,
          requester.handoff.playOnDesktop(target: 'p2'),
        );
        relayed.add(LinkOps.handoffPlay);
        expect(moved!.started, isTrue);
        expect(target.player.played!.items.single.title, 'Mine');
        expect(target.player.played!.playing, isTrue);
        expect(requester.player.calls, contains('pause'));

        // Continue here: the requester takes the target's queue, then the
        // target is paused.
        requester.player.calls.clear();
        target.player.calls.clear();
        final taken = await run(
          tester,
          requester.handoff.continueOnPhone(target: 'p2'),
        );
        relayed.addAll([LinkOps.handoffCurrent, LinkOps.command]);
        expect(taken.started, isTrue);
        expect(requester.player.played!.items.single.title, 'Mine');
        expect(target.player.calls, contains('pause'));

        // Add to its queue, through a handoff routed there.
        target.player.calls.clear();
        final routed = handoffWithTarget(requester, 'p2');
        final added = await run(
          tester,
          routed.addToDesktopQueue([linkMediaItem(_mine)]),
        );
        relayed.add(LinkOps.queueAdd);
        expect(added, 1);
        expect(target.player.calls, contains('enqueue 1'));

        // A queue shared paused for Play together, and a pick played there.
        final shared = await run(tester, routed.shareQueueWithDesktop());
        expect(shared!.started, isTrue);
        expect(target.player.played!.playing, isFalse);
        final picked = await run(
          tester,
          routed.playItemsOnDesktop([linkMediaItem(_mine)], index: 0),
        );
        expect(picked!.started, isTrue);
        expect(target.player.played!.playing, isTrue);

        // Play together's commands.
        target.player.calls.clear();
        await run(
          tester,
          LinkClientTogetherPeer(
            requester.client,
            'session-1',
            target: 'p2',
          ).command(const LinkCommand(LinkActions.pause)),
        );
        expect(target.player.calls, contains('pause'));

        // Its queue is not the requester's to change, nor to send here.
        for (final action in [
          LinkActions.playOnDesktop,
          LinkActions.playQueue,
          LinkActions.jump,
          LinkQueueControl.enqueue,
        ]) {
          final error =
              await refusal(
                    tester,
                    requester.client.post(LinkOps.command, {
                      ...LinkCommand(action).toJson(),
                      'target': 'p2',
                    }),
                  )
                  as LinkException;
          expect(error.code, LinkDeviceErrors.unsupported, reason: action);
        }

        // A file check asks for no song files: they would land here.
        final check =
            await run(
                  tester,
                  requester.client.post(LinkOps.handoffPlay, {
                    'queue': [
                      const TrackRef(title: 'Mine', artist: 'Band').toJson(),
                    ],
                    'index': 0,
                    'check': true,
                    'target': 'p2',
                  }),
                )
                as Map;
        expect(check['missing'], isEmpty);

        // Every other op refuses a target in plain words.
        final ops = container.read(linkHostRouterProvider).ops.toSet();
        expect(ops, containsAll(relayed));
        for (final op in ops) {
          if (op.startsWith(LinkOps.subsonicPrefix) ||
              relayed.contains(op) ||
              op == LinkOps.devices ||
              op == LinkOps.transfer) {
            continue;
          }
          for (final get in [false, true]) {
            final error =
                await refusal(
                      tester,
                      get
                          ? requester.client.get(op, {'target': 'p2'})
                          : requester.client.post(op, {'target': 'p2'}),
                    )
                    as LinkException;
            expect(error.code, LinkDeviceErrors.unsupported, reason: op);
          }
        }

        // A target nobody knows is refused for every op.
        for (final op in [...relayed, LinkOps.state]) {
          final error =
              await refusal(
                    tester,
                    requester.client.post(op, {
                      'action': LinkActions.play,
                      'queue': const <Object>[],
                      'target': 'nobody',
                    }),
                  )
                  as LinkException;
          expect(error.code, LinkDeviceErrors.away, reason: op);
        }

        // An older phone granted nothing: nothing reaches it, not even a
        // pause, a skip or the volume.
        for (final (op, args) in [
          (LinkOps.handoffPlay, const <String, Object>{}),
          (LinkOps.queueAdd, const <String, Object>{}),
          (LinkOps.handoffCurrent, const <String, Object>{}),
          for (final action in [
            LinkActions.pause,
            LinkActions.next,
            LinkActions.volume,
          ])
            (LinkOps.command, {'action': action, 'value': 0.0}),
        ]) {
          final error =
              await refusal(
                    tester,
                    requester.client.post(op, {
                      'queue': [
                        const TrackRef(title: 'Mine', artist: 'Band').toJson(),
                      ],
                      ...args,
                      'target': 'p3',
                    }),
                  )
                  as LinkException;
          expect(error.code, LinkDeviceErrors.cannotPlay, reason: op);
        }
        expect(
          backend.sent.where(
            (sent) =>
                sent.deviceId == 'p3' &&
                sent.message['type'] == LinkMessageTypes.command,
          ),
          isEmpty,
        );

        // This host's own player never moved.
        expect(player.calls, isEmpty);
        await finish(tester);
      });

      testWidgets('a phone that does not let this host control its player '
          'hands no queue on, also once it withdrew that', (tester) async {
        var grants = false;
        await boot(tester);
        final (:requester, :target) = await connect(
          tester,
          targetAllows: (_, permission) =>
              permission != LinkPermission.player || grants,
        );
        target.player.update(
          LinkPhoneSnapshot(
            queue: [linkMediaItem(_mine)],
            index: 0,
            playing: true,
          ),
        );
        await flush(tester);
        requester.player.calls.clear();

        Future<void> refused() async {
          final asked = requester.client.asked.length;
          final error =
              await refusal(
                    tester,
                    requester.handoff.continueOnPhone(target: 'p2'),
                  )
                  as LinkException;
          expect(error.code, LinkDeviceErrors.refused);
          // The one answer it got carries no queue, and nothing played.
          expect(requester.client.asked.sublist(asked), hasLength(1));
          expect(requester.player.calls, isEmpty);
          expect(target.player.calls, isNot(contains('pause')));
        }

        await refused();
        final list =
            await run(tester, requester.client.get(LinkOps.devices)) as Map;
        expect(
          (list['devices'] as List).cast<Map<String, dynamic>>().firstWhere(
            (device) => device['id'] == 'p2',
          ),
          containsPair('canPlay', false),
        );

        // Granted, the queue moves; withdrawn again, it stays.
        grants = true;
        target.session!.announceAllows();
        await flush(tester);
        final taken = await run(
          tester,
          requester.handoff.continueOnPhone(target: 'p2'),
        );
        expect(taken.started, isTrue);
        grants = false;
        target.session!.announceAllows();
        await flush(tester);
        requester.player.calls.clear();
        target.player.calls.clear();
        await refused();
        await finish(tester);
      });

      testWidgets('a target that has none of the songs leaves the requester '
          'playing', (tester) async {
        await boot(tester);
        final (:requester, :target) = await connect(tester);
        target.lookup.tracks.clear();
        requester.player.calls.clear();

        final moved = await run(
          tester,
          requester.handoff.playOnDesktop(target: 'p2'),
        );
        expect(moved!.started, isFalse);
        expect(moved.missing, [0]);
        expect(requester.player.calls, isNot(contains('pause')));
        expect(requester.player.snapshot.playing, isTrue);
        expect(target.player.calls, isNot(contains('playQueue')));
        expect(player.calls, isEmpty);
        await finish(tester);
      });

      testWidgets('a target that does not answer in time leaves the requester '
          'playing; its late start is paused again', (tester) async {
        await boot(tester);
        final (:requester, :target) = await connect(tester);
        requester.player.calls.clear();
        // The target looks its songs up slowly, past this host's wait.
        final hold = target.player.holdPlayQueue = Completer<void>();
        final moving = requester.handoff.playOnDesktop(target: 'p2');
        Object? error;
        moving
            .then(
              (_) {},
              onError: (Object e) {
                error = e;
              },
            )
            .ignore();
        await flush(tester);

        // A second move meanwhile is refused.
        final busy =
            await refusal(
                  tester,
                  requester.client.post(LinkOps.handoffPlay, {
                    'queue': [
                      const TrackRef(title: 'Mine', artist: 'Band').toJson(),
                    ],
                    'target': 'p2',
                  }),
                )
                as LinkException;
        expect(busy.code, LinkDeviceErrors.busy);

        await tester.pump(LinkDesktopHost.commandTimeout);
        await flush(tester);
        expect((error! as LinkException).code, LinkDeviceErrors.noAnswer);
        expect(requester.player.snapshot.playing, isTrue);
        expect(requester.player.calls, isNot(contains('pause')));

        // It starts after all: only the requester sounds.
        hold.complete();
        await flush(tester);
        expect(target.player.calls, containsAllInOrder(['playQueue', 'pause']));
        expect(target.player.snapshot.playing, isFalse);
        expect(player.calls, isEmpty);
        await finish(tester);
      });
    });
  }
}
