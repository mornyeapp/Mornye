import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/link/features/link_desktop_remote.dart';
import 'package:mornye/services/link/features/link_download_jobs.dart';
import 'package:mornye/services/link/features/link_phone_client.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_permissions.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/link_fakes.dart';

Map<String, dynamic> _desktopState({
  bool playing = true,
  int positionMs = 10000,
  int updatedMs = 5,
}) => LinkPlayerState(
  track: const TrackRef(title: 'Desk', artist: 'Artist', durationMs: 180000),
  playing: playing,
  positionMs: positionMs,
  durationMs: 180000,
  updatedMs: updatedMs,
  queue: const [
    TrackRef(title: 'Desk', artist: 'Artist', durationMs: 180000),
    TrackRef(title: 'Next', artist: 'Artist', durationMs: 120000),
  ],
  index: 0,
).toJson();

void main() {
  late FakeLinkClient client;
  late ProviderContainer container;
  var now = 1000000;

  Future<LinkDesktopRemote> start() async {
    final remote = container.read(linkDesktopRemoteProvider.notifier);
    container.listen(linkDesktopRemoteProvider, (_, _) {});
    await pumpEventQueue();
    return remote;
  }

  LinkRemoteState read() => container.read(linkDesktopRemoteProvider);

  setUp(() {
    now = 1000000;
    client = FakeLinkClient(
      onGet: (op, query) => switch (op) {
        LinkOps.state => _desktopState(),
        LinkOps.downloads => {
          'items': [
            {
              'id': 'd1',
              'title': 'Queued',
              'artist': 'Artist',
              'status': 'Downloading',
              'progress': 40,
            },
          ],
        },
        _ => null,
      },
    );
    container = ProviderContainer(
      overrides: [
        linkPhoneClientProvider.overrideWith(
          (ref) => ref.watch(linkActiveClientProvider),
        ),
        linkDesktopRemoteProvider.overrideWith(
          () => LinkDesktopRemote(nowMs: () => now),
        ),
      ],
    );
    container.read(linkActiveClientProvider.notifier).set(client);
  });

  tearDown(() async {
    container.dispose();
    await client.close();
  });

  test('reads the desktop state and downloads on the phone clock', () async {
    await start();
    final state = read();
    expect(client.gets, [LinkOps.state, LinkOps.downloads]);
    expect(state.loading, isFalse);
    expect(state.connection, LinkConnectionState.connected);
    expect(state.player?.track?.title, 'Desk');
    // The desktop's clock is replaced by the time the state arrived.
    expect(state.player?.updatedMs, now);
    now += 3000;
    expect(read().player?.positionAt(now), 13000);
    final download = state.downloads.single;
    expect(download.status, 'downloading');
    expect(download.progress, closeTo(0.4, 1e-9));
  });

  test('counts the time a state spent on the way from the desktop', () async {
    // The desktop's clock runs 5 s ahead. Each read takes 200 ms there and
    // back, and the desktop stamps its reply halfway.
    client.onGet = (op, query) {
      if (op != LinkOps.state) return null;
      now += 100;
      final stamp = now + 5000;
      now += 100;
      return _desktopState(updatedMs: stamp);
    };
    await start();

    // A state the desktop read at its 5 s ahead time arrives 150 ms later.
    final readAt = now;
    final arrived = now += 150;
    client.push({
      'type': LinkMessageTypes.playerState,
      'state': _desktopState(positionMs: 20000, updatedMs: readAt + 5000),
    });
    expect(read().player?.updatedMs, readAt);
    expect(read().player?.positionAt(arrived), 20150);
    await pumpEventQueue();
    expect(
      client.gets.where((op) => op == LinkOps.state),
      hasLength(2),
      reason: 'The push reads the clock once more while samples are few',
    );

    // A stamp from long ago, as after the desktop's clock was set, counts
    // as read when it arrived.
    final late = now;
    client.push({
      'type': LinkMessageTypes.playerState,
      'state': _desktopState(positionMs: 30000, updatedMs: readAt - 60000),
    });
    expect(read().player?.updatedMs, late);
    expect(read().player?.positionAt(late), 30000);
  });

  test('follows player.state and downloads.changed pushes', () async {
    await start();
    client.push({
      'type': LinkMessageTypes.playerState,
      'state': _desktopState(playing: false, positionMs: 77000),
    });
    expect(read().player?.playing, isFalse);
    expect(read().player?.positionMs, 77000);
    client.push({
      'type': LinkMessageTypes.downloadsChanged,
      'items': [
        {'id': 'd1', 'title': 'Queued', 'status': 'completed'},
        {'id': 'd2', 'title': 'Broken', 'status': 'failed'},
      ],
    });
    expect(read().downloads.first.finished, isTrue);
    expect(read().downloads.last.failed, isTrue);

    client.setConnection(LinkConnectionState.disconnected);
    expect(read().connection, LinkConnectionState.disconnected);
  });

  test(
    'ignores player and download pushes from hosts that are not the destination',
    () async {
      await start();
      final other = FakeLinkClient(
        server: const LinkServerRecord(
          serverId: 'server-2',
          name: 'Other PC',
          connectionId: 'conn-2',
          address: 'https://192.0.2.11:8443',
          fingerprint: '12:34',
        ),
      );
      addTearDown(other.close);

      container.read(linkActiveClientProvider.notifier).set(other);
      await pumpEventQueue();
      expect(read().downloads, isEmpty);

      other.push({
        'type': LinkMessageTypes.playerState,
        'state': _desktopState(playing: false, positionMs: 90000),
      });
      other.push({
        'type': LinkMessageTypes.downloadsChanged,
        'items': [
          {'id': 'other', 'title': 'Other queue', 'status': 'completed'},
        ],
      });
      await pumpEventQueue();
      expect(read().player?.playing, isFalse);
      expect(read().player?.positionMs, 90000);
      expect(read().downloads.map((download) => download.id), ['other']);

      client.push({
        'type': LinkMessageTypes.playerState,
        'state': _desktopState(playing: false, positionMs: 91000),
      });
      client.push({
        'type': LinkMessageTypes.downloadsChanged,
        'items': [
          {'id': 'stale', 'title': 'Stale queue', 'status': 'completed'},
        ],
      });
      client.push({
        'type': LinkMessageTypes.downloadsDelta,
        'items': [
          {'id': 'stale-delta', 'title': 'Stale delta', 'status': 'completed'},
        ],
        'removed': <String>[],
        'order': ['stale-delta'],
      });
      await pumpEventQueue();
      expect(read().player?.positionMs, 90000);
      expect(read().downloads.map((download) => download.id), ['other']);
    },
  );

  test('maps each control to a POST command', () async {
    final remote = await start();
    await remote.play();
    await remote.pause();
    await remote.toggle();
    await remote.next();
    await remote.previous();
    await remote.seek(const Duration(seconds: 42));
    await remote.setVolume(1.4);
    await remote.setShuffle(true);
    await remote.setRepeat(LinkRepeatMode.one);
    await remote.setAutoplay(true);
    await remote.setAutoMix(true);
    await remote.jump(1);
    expect(client.posts.map((post) => post.op).toSet(), {LinkOps.command});
    expect(
      [for (final post in client.posts) post.body],
      [
        {'action': 'play', 'args': <String, dynamic>{}},
        {'action': 'pause', 'args': <String, dynamic>{}},
        {'action': 'toggle', 'args': <String, dynamic>{}},
        {'action': 'next', 'args': <String, dynamic>{}},
        {'action': 'previous', 'args': <String, dynamic>{}},
        {
          'action': 'seek',
          'args': {'positionMs': 42000},
        },
        {
          'action': 'volume',
          'args': {'value': 1.0},
        },
        {
          'action': 'shuffle',
          'args': {'enabled': true},
        },
        {
          'action': 'repeat',
          'args': {'mode': 'one'},
        },
        {
          'action': 'autoplay',
          'args': {'enabled': true},
        },
        {
          'action': 'auto_mix',
          'args': {'enabled': true},
        },
        {
          'action': 'jump',
          'args': {'index': 1},
        },
      ],
    );
    final player = read().player!;
    expect(player.index, 1);
    expect(player.track?.title, 'Next');
    expect(player.positionMs, 0);
    expect(player.shuffle, isTrue);
    expect(player.repeat, LinkRepeatMode.one);
    expect(player.volume, 1.0);
  });

  test('reorders and trims the queue at once', () async {
    client.onGet = (op, query) => op == LinkOps.state
        ? LinkPlayerState(
            track: const TrackRef(title: 'B', artist: 'Artist'),
            playing: true,
            positionMs: 0,
            updatedMs: 5,
            queue: const [
              TrackRef(title: 'A', artist: 'Artist'),
              TrackRef(title: 'B', artist: 'Artist'),
              TrackRef(title: 'C', artist: 'Artist'),
              TrackRef(title: 'D', artist: 'Artist'),
            ],
            index: 1,
          ).toJson()
        : null;
    final remote = await start();
    List<String> titles() => [
      for (final ref in read().player!.queue) ref.title,
    ];

    await remote.move(3, 0);
    expect(titles(), ['D', 'A', 'B', 'C']);
    expect(read().player!.index, 2);
    await remote.move(2, 3);
    expect(titles(), ['D', 'A', 'C', 'B']);
    expect(read().player!.index, 3);
    await remote.remove(0);
    expect(titles(), ['A', 'C', 'B']);
    expect(read().player!.index, 2);
    expect(read().player!.track?.title, 'B');
    expect(
      [for (final post in client.posts) post.body],
      [
        {
          'action': 'move',
          'args': {'from': 3, 'to': 0},
        },
        {
          'action': 'move',
          'args': {'from': 2, 'to': 3},
        },
        {
          'action': 'remove',
          'args': {'index': 0},
        },
      ],
    );
  });

  test('shows a command at once and takes it back when it fails', () async {
    final remote = await start();
    await remote.pause();
    expect(read().player?.playing, isFalse);

    client.onPost = (op, body) => const LinkException('unavailable');
    await expectLater(remote.play(), throwsA(isA<LinkException>()));
    expect(read().player?.playing, isFalse);
  });

  test('keeps the player when the download queue cannot be read', () async {
    client.onGet = (op, query) =>
        op == LinkOps.state ? _desktopState() : const LinkException('missing');
    await start();
    expect(read().player, isNotNull);
    expect(read().downloads, isEmpty);
    expect(read().error, isNull);
  });

  test('reports a failed state read', () async {
    client.onGet = (op, query) => const LinkException('offline');
    await start();
    expect(read().loading, isFalse);
    expect(read().error, isA<LinkException>());
  });

  test(
    'negotiates deltas after a full GET and again after reconnect',
    () async {
      await start();
      expect(client.sent, [
        {'type': LinkMessageTypes.downloadsSubscribe, 'deltas': 1},
      ]);
      client.setConnection(LinkConnectionState.disconnected);
      client.setConnection(LinkConnectionState.connected);
      await pumpEventQueue();
      expect(client.sent, hasLength(2));
      expect(client.gets, [
        LinkOps.state,
        LinkOps.downloads,
        LinkOps.state,
        LinkOps.downloads,
      ]);
      expect(read().downloads.single.id, 'd1');
    },
  );

  test(
    'reads and subscribes again when the host gives the queue back',
    () async {
      client.hostPermissions = {LinkPermission.player, LinkPermission.catalog};
      await start();
      client.sent.clear();
      client.gets.clear();

      // Nothing the remote follows came back.
      client.setHostPermissions({
        LinkPermission.player,
        LinkPermission.catalog,
        LinkPermission.stream,
      });
      await pumpEventQueue();
      expect(client.gets, isEmpty);

      client.setHostPermissions(LinkPermission.all);
      await pumpEventQueue();
      expect(client.gets, [LinkOps.state, LinkOps.downloads]);
      expect(client.sent, [
        {'type': LinkMessageTypes.downloadsSubscribe, 'deltas': 1},
      ]);

      // Not while the session is away; the connection reads it all again.
      client
        ..setConnection(LinkConnectionState.disconnected)
        ..setHostPermissions({LinkPermission.catalog});
      client.setHostPermissions(LinkPermission.all);
      await pumpEventQueue();
      expect(client.gets, hasLength(2));
    },
  );

  test(
    'applies changed rows, removals and ordering after a WS baseline',
    () async {
      await start();
      client.push({
        'type': LinkMessageTypes.downloadsChanged,
        'items': [
          {'id': 'd1', 'title': 'Original', 'progress': 0.4},
        ],
      });
      final retained = read().downloads.single;
      client.push({
        'type': LinkMessageTypes.downloadsDelta,
        'items': [
          {'id': 'd2', 'title': 'New'},
        ],
        'removed': <String>[],
        'order': ['d2', 'd1'],
      });
      expect(read().downloads.map((item) => item.id), ['d2', 'd1']);
      expect(read().downloads.last, same(retained));
      client.push({
        'type': LinkMessageTypes.downloadsDelta,
        'items': [
          {'id': 'd2', 'title': 'Renamed', 'status': 'completed'},
        ],
        'removed': ['d1'],
        'order': ['d2'],
      });
      expect(read().downloads.single.title, 'Renamed');
      expect(read().downloads.single.finished, isTrue);
    },
  );

  test(
    'ignores deltas before a baseline and requests recovery for invalid data',
    () async {
      await start();
      client.push({
        'type': LinkMessageTypes.downloadsDelta,
        'items': <Object?>[],
        'removed': ['d1'],
        'order': <String>[],
      });
      expect(read().downloads.single.id, 'd1');
      client.push({
        'type': LinkMessageTypes.downloadsChanged,
        'items': [
          {'id': 'd1', 'title': 'Original'},
        ],
      });
      client.push({
        'type': LinkMessageTypes.downloadsDelta,
        'items': <Object?>[],
        'removed': <String>[],
        'order': ['missing'],
      });
      expect(read().downloads.single.title, 'Original');
      expect(client.sent, hasLength(2));
      client.push({
        'type': LinkMessageTypes.downloadsChanged,
        'items': <Object?>[],
      });
      expect(read().downloads, isEmpty);
    },
  );

  test('a late GET cannot replace newer download pushes', () async {
    final remote = await start();
    final reply = Completer<Object?>();
    client.onGet = (op, _) =>
        op == LinkOps.state ? _desktopState() : reply.future;
    final refresh = remote.refresh();
    await pumpEventQueue();
    client.push({
      'type': LinkMessageTypes.downloadsChanged,
      'items': [
        {'id': 'new', 'title': 'Newer'},
      ],
    });
    reply.complete({'items': <Object?>[]});
    await refresh;
    expect(read().downloads.single.id, 'new');
  });

  test(
    'a previous connection GET cannot overwrite the reconnect snapshot',
    () async {
      final remote = await start();
      final old = Completer<Object?>();
      client.onGet = (op, _) =>
          op == LinkOps.state ? _desktopState() : old.future;
      final stale = remote.refresh();
      await pumpEventQueue();
      client.setConnection(LinkConnectionState.disconnected);
      client.onGet = (op, _) => op == LinkOps.state
          ? _desktopState()
          : {
              'items': [
                {'id': 'reconnected'},
              ],
            };
      client.setConnection(LinkConnectionState.connected);
      await pumpEventQueue();
      old.complete({
        'items': [
          {'id': 'obsolete'},
        ],
      });
      await stale;
      expect(read().downloads.single.id, 'reconnected');
    },
  );

  group('on a host with downloads.jobs', () {
    Map<String, dynamic> job(String id, String status, {int completed = 0}) => {
      'id': id,
      'title': 'Album $id',
      'status': status,
      'total': 4,
      'completed': completed,
      'current': status == 'downloading' ? 'Track $id' : '',
    };

    late FakeLinkClient host;
    late ProviderContainer phone;

    /// What the host would push: like Mornye-Python, one download stream
    /// per phone, whole jobs once it subscribed with `jobs`.
    var jobsSubscriber = false;
    void hostPush(List<Map<String, dynamic>> jobs) {
      if (jobsSubscriber) {
        host.push({
          'type': LinkMessageTypes.downloadsJobsDelta,
          'jobs': jobs,
          'removed': <String>[],
        });
      } else {
        host.push({
          'type': LinkMessageTypes.downloadsDelta,
          'items': <Object>[],
          'removed': <String>[],
        });
      }
    }

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      jobsSubscriber = false;
      host = FakeLinkClient(
        server: const LinkServerRecord(
          serverId: 'server-1',
          name: 'NAS',
          connectionId: 'conn-1',
          address: 'https://192.0.2.10:47710',
          fingerprint: 'ab:cd',
          platform: 'linux',
          features: [
            LinkHostFeatures.downloads,
            LinkHostFeatures.downloadsJobs,
          ],
        ),
        onGet: (op, query) => switch (op) {
          LinkOps.state => _desktopState(),
          LinkOps.downloads when query['jobs'] == '1' => {
            'jobs': [job('a', 'queued')],
          },
          LinkOps.downloads => {'items': <Object>[]},
          _ => null,
        },
      );
      phone = ProviderContainer(
        overrides: [
          linkPhoneClientProvider.overrideWith(
            (ref) => ref.watch(linkActiveClientProvider),
          ),
        ],
      );
      phone.read(linkActiveClientProvider.notifier).set(host);
    });

    tearDown(() async {
      phone.dispose();
      await host.close();
    });

    test(
      'the Devices sheet follows jobs while the jobs list is open',
      () async {
        phone.listen(linkDownloadJobsProvider('server-1'), (_, _) {});
        phone.listen(linkDesktopRemoteProvider, (_, _) {});
        await pumpEventQueue();

        final subscribes = [
          for (final message in host.sent)
            if (message['type'] == LinkMessageTypes.downloadsSubscribe) message,
        ];
        // Neither view takes the stream away from the other.
        expect(subscribes, isNotEmpty);
        expect(subscribes.every((message) => message['jobs'] == 1), isTrue);
        jobsSubscriber = subscribes.last['jobs'] == 1;
        host.push({
          'type': LinkMessageTypes.downloadsJobsChanged,
          'jobs': [job('a', 'queued')],
        });
        expect(
          phone.read(linkDesktopRemoteProvider).downloads.single.status,
          'queued',
        );

        hostPush([job('a', 'downloading', completed: 2), job('b', 'queued')]);
        final rows = phone.read(linkDesktopRemoteProvider).downloads;
        expect(rows.map((row) => (row.id, row.status)), [
          ('b', 'queued'),
          ('a', 'downloading'),
        ]);
        expect(rows.last.artist, 'Track a');
        expect(rows.last.progress, closeTo(0.5, 1e-9));
        expect(
          phone
              .read(linkDownloadJobsProvider('server-1'))
              .jobs
              .map((j) => j.id),
          ['b', 'a'],
        );

        // The jobs list closing leaves the sheet on jobs.
        host.sent.clear();
        phone.invalidate(linkDownloadJobsProvider('server-1'));
        await pumpEventQueue();
        expect(
          host.sent.where(
            (message) =>
                message['type'] == LinkMessageTypes.downloadsSubscribe &&
                message['jobs'] != 1,
          ),
          isEmpty,
        );
        hostPush([job('a', 'completed', completed: 4)]);
        expect(
          phone
              .read(linkDesktopRemoteProvider)
              .downloads
              .firstWhere((row) => row.id == 'a')
              .finished,
          isTrue,
        );
      },
    );
  });
}
