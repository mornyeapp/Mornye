import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:fake_async/fake_async.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/services/link/features/link_desktop_remote.dart';
import 'package:mornye/services/link/features/link_download_completion.dart';
import 'package:mornye/services/link/features/link_download_host.dart';
import 'package:mornye/services/link/features/link_download_jobs.dart';
import 'package:mornye/services/link/features/link_phone_client.dart';
import 'package:mornye/services/link/features/link_save_offline.dart';
import 'package:mornye/services/link/features/link_track_refs.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/link/link_transfers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/link_fakes.dart';

const _nas = LinkServerRecord(
  serverId: 'nas',
  name: 'Home NAS',
  connectionId: 'conn-nas',
  address: 'https://192.0.2.20:8443',
  fingerprint: 'ef:01',
  platform: 'linux',
  features: [LinkHostFeatures.downloads, LinkHostFeatures.downloadsJobs],
);

final _l10n = lookupAppLocalizations(const Locale('en'));

LinkDownloadJob _job(
  String id, {
  String status = 'downloading',
  int total = 12,
  int completed = 0,
  int failed = 0,
  int skipped = 0,
  int? finishedAt,
  String title = 'Road trip',
}) => LinkDownloadJob(
  id: id,
  title: title,
  status: status,
  total: total,
  completed: completed,
  failed: failed,
  skipped: skipped,
  finishedAt: finishedAt == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch(finishedAt, isUtc: true),
);

Map<String, Object?> _jobJson(
  String id, {
  String status = 'downloading',
  int completed = 0,
  int failed = 0,
  double? finishedAt,
}) => {
  'id': id,
  'title': 'Road trip',
  'kind': 'playlist',
  'status': status,
  'total': 12,
  'completed': completed,
  'failed': failed,
  'skipped': 0,
  'finished_at': finishedAt,
};

class _MemoryStore implements LinkHandledDownloadJobs {
  final lists = <String, List<String>>{};

  @override
  Future<List<String>?> load(String serverId) async => lists[serverId];

  @override
  Future<void> save(String serverId, List<String> keys) async {
    lists[serverId] = List.of(keys);
  }
}

class _Notices implements LinkDownloadNotices {
  @override
  bool foreground = false;

  final snacks = <String>[];
  final notifications = <({String key, String title, String? body})>[];

  @override
  void snack(String message) => snacks.add(message);

  @override
  Future<void> notify(String key, {required String title, String? body}) async {
    notifications.add((key: key, title: title, body: body));
  }
}

LinkDownloadFinishHandler _handler({
  required List<String> rescans,
  required _Notices notices,
  bool enabled = true,
}) => LinkDownloadFinishHandler(
  rescan: (serverId) async => rescans.add(serverId),
  notices: notices,
  noticesEnabled: () => enabled,
  l10n: () => _l10n,
  hostName: (serverId) => serverId == 'nas' ? 'Home NAS' : 'Studio PC',
);

LinkFinishedDownloadJob _finished(
  LinkDownloadJob job, {
  String serverId = 'nas',
}) => (serverId: serverId, job: job, outcome: linkDownloadJobOutcome(job)!);

void main() {
  group('LinkDownloadFinishTracker', () {
    test('the first look only records what finished before', () async {
      final store = _MemoryStore();
      final tracker = LinkDownloadFinishTracker(store: store);
      final found = await tracker.update('nas', [
        _job('b'),
        _job('a', status: 'completed', completed: 3, finishedAt: 1000),
      ]);
      expect(found, isEmpty);
      expect(store.lists['nas'], ['a@1000']);
    });

    test('a job finishes once across snapshots and updates', () async {
      final tracker = LinkDownloadFinishTracker(store: _MemoryStore());
      await tracker.update('nas', [_job('a')]);
      expect(await tracker.update('nas', [_job('a', completed: 6)]), isEmpty);

      final done = _job(
        'a',
        status: 'completed',
        completed: 12,
        finishedAt: 2000,
      );
      // A delta, then the same job in a snapshot and in another delta,
      // without waiting between them.
      final results = await Future.wait([
        tracker.update('nas', [done]),
        tracker.update('nas', [done, _job('b')]),
        tracker.update('nas', [done]),
      ]);
      expect(results.expand((found) => found).map((f) => f.job.id), ['a']);
      expect(results.first.single.outcome, LinkDownloadJobOutcome.downloaded);
    });

    test('a job retried later counts again when it finishes again', () async {
      final tracker = LinkDownloadFinishTracker(store: _MemoryStore());
      await tracker.update('nas', [_job('a')]);
      final first = await tracker.update('nas', [
        _job('a', status: 'failed', failed: 12, finishedAt: 1000),
      ]);
      expect(first.single.outcome, LinkDownloadJobOutcome.failed);
      final retried = await tracker.update('nas', [
        _job('a', status: 'completed', completed: 12, finishedAt: 5000),
      ]);
      expect(retried.single.outcome, LinkDownloadJobOutcome.downloaded);
    });

    test('the finishes handled survive a restart', () async {
      final store = _MemoryStore();
      final before = LinkDownloadFinishTracker(store: store);
      await before.update('nas', [_job('a'), _job('b')]);
      final done = _job('a', status: 'completed', completed: 4, finishedAt: 9);
      expect(await before.update('nas', [done, _job('b')]), hasLength(1));
      expect(store.lists['nas'], ['a@9']);

      // The app restarted: a new tracker on the same store.
      final after = LinkDownloadFinishTracker(store: store);
      final bDone = _job(
        'b',
        status: 'completed',
        completed: 2,
        finishedAt: 10,
      );
      final found = await after.update('nas', [bDone, done]);
      expect(found.map((f) => f.job.id), ['b']);
      expect(store.lists['nas'], ['a@9', 'b@10']);
    });

    test('keeps the finishes in shared preferences per host', () async {
      SharedPreferences.setMockInitialValues({});
      const store = LinkPreferencesHandledDownloadJobs();
      expect(await store.load('nas'), isNull);
      await store.save('nas', ['a@1']);
      expect(await store.load('nas'), ['a@1']);
      expect(await store.load('mac'), isNull);
      final preferences = await SharedPreferences.getInstance();
      expect(preferences.getStringList('link_download_handled_jobs.nas'), [
        'a@1',
      ]);
    });

    test('keeps at most its limit, dropping the oldest', () async {
      final store = _MemoryStore()..lists['nas'] = ['x', 'y'];
      final tracker = LinkDownloadFinishTracker(store: store, limit: 3);
      await tracker.update('nas', [
        _job('c', status: 'completed', completed: 1, finishedAt: 3),
        _job('b', status: 'completed', completed: 1, finishedAt: 2),
      ]);
      expect(store.lists['nas'], ['y', 'b@2', 'c@3']);
    });

    test('each host has its own list', () async {
      final store = _MemoryStore()
        ..lists['nas'] = []
        ..lists['mac'] = [];
      final tracker = LinkDownloadFinishTracker(store: store);
      final done = _job('a', status: 'completed', completed: 1, finishedAt: 1);
      expect(await tracker.update('nas', [done]), hasLength(1));
      expect(await tracker.update('mac', [done]), hasLength(1));
    });
  });

  group('linkDownloadJobOutcome', () {
    test('a partial failure brought songs, a total failure none', () {
      expect(
        linkDownloadJobOutcome(
          _job('a', status: 'failed', completed: 7, failed: 5),
        ),
        LinkDownloadJobOutcome.downloaded,
      );
      expect(
        linkDownloadJobOutcome(_job('a', status: 'failed', failed: 12)),
        LinkDownloadJobOutcome.failed,
      );
      // Completed is the job reaching its end, not every song found.
      expect(
        linkDownloadJobOutcome(_job('a', status: 'completed', failed: 12)),
        LinkDownloadJobOutcome.failed,
      );
      expect(
        linkDownloadJobOutcome(_job('a', status: 'completed', skipped: 12)),
        LinkDownloadJobOutcome.nothingNew,
      );
      expect(
        linkDownloadJobOutcome(_job('a', status: 'cancelled')),
        LinkDownloadJobOutcome.nothingNew,
      );
      expect(linkDownloadJobOutcome(_job('a', status: 'paused')), isNull);
    });

    test('the notice says what happened', () {
      ({String title, String? body})? notice(LinkDownloadJob job) =>
          linkDownloadFinishedNotice(_l10n, _finished(job), 'Home NAS');
      expect(
        notice(_job('a', status: 'completed', completed: 12))!.title,
        '12 songs downloaded on Home NAS',
      );
      expect(
        notice(_job('a', status: 'failed', completed: 7, failed: 5))!.title,
        'Download on Home NAS finished: 7 downloaded, 5 not found',
      );
      final failed = notice(_job('a', status: 'failed', failed: 3))!;
      expect(failed.title, 'Download failed on Home NAS');
      expect(failed.body, 'Road trip');
      expect(notice(_job('a', status: 'cancelled')), isNull);
    });
  });

  group('LinkDownloadFinishHandler', () {
    test('reads the host again when it does not say so itself', () {
      fakeAsync((async) {
        final rescans = <String>[];
        final handler = _handler(rescans: rescans, notices: _Notices());
        handler.handle([
          _finished(_job('a', status: 'completed', completed: 3)),
          _finished(_job('b', status: 'failed', completed: 1, failed: 1)),
        ]);
        async.elapse(const Duration(seconds: 44));
        expect(rescans, isEmpty);
        async.elapse(const Duration(seconds: 1));
        // Once for both jobs, on the host that downloaded.
        expect(rescans, ['nas']);
        handler.dispose();
      });
    });

    test('leaves the rescan to the host when it sends catalog.changed', () {
      fakeAsync((async) {
        final rescans = <String>[];
        final handler = _handler(rescans: rescans, notices: _Notices());
        handler.handle([
          _finished(_job('a', status: 'completed', completed: 3)),
        ]);
        async.elapse(const Duration(seconds: 20));
        handler.catalogChanged('nas');
        async.elapse(const Duration(minutes: 2));
        expect(rescans, isEmpty);
        handler.dispose();
      });
    });

    test('a total failure reads nothing again', () {
      fakeAsync((async) {
        final rescans = <String>[];
        final handler = _handler(rescans: rescans, notices: _Notices());
        handler.handle([_finished(_job('a', status: 'failed', failed: 3))]);
        async.elapse(const Duration(minutes: 2));
        expect(rescans, isEmpty);
        handler.dispose();
      });
    });

    test('posts a notification in the background', () {
      final notices = _Notices();
      _handler(
        rescans: [],
        notices: notices,
      ).handle([_finished(_job('a', status: 'completed', completed: 12))]);
      expect(notices.snacks, isEmpty);
      expect(
        notices.notifications.single.title,
        '12 songs downloaded on Home NAS',
      );
      expect(notices.notifications.single.body, 'Road trip');
      expect(notices.notifications.single.key, 'nas/a');
    });

    test('shows a snackbar instead while the app is open', () {
      final notices = _Notices()..foreground = true;
      _handler(
        rescans: [],
        notices: notices,
      ).handle([_finished(_job('a', status: 'failed', failed: 2))]);
      expect(notices.notifications, isEmpty);
      expect(notices.snacks, ['Download failed on Home NAS']);
    });

    test('says nothing with the switch off', () {
      fakeAsync((async) {
        final notices = _Notices();
        final rescans = <String>[];
        final handler = _handler(
          rescans: rescans,
          notices: notices,
          enabled: false,
        );
        handler.handle([
          _finished(_job('a', status: 'completed', completed: 1)),
        ]);
        notices.foreground = true;
        handler.handle([
          _finished(_job('b', status: 'completed', completed: 1)),
        ]);
        expect(notices.snacks, isEmpty);
        expect(notices.notifications, isEmpty);
        // Library still learns of the songs.
        async.elapse(const Duration(minutes: 1));
        expect(rescans, ['nas']);
        handler.dispose();
      });
    });
  });

  group('linkDownloadCompletionProvider', () {
    late FakeLinkClient nas;
    late FakeLinkClient studio;
    late ProviderContainer container;
    late List<String> rescans;
    late _Notices notices;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      nas = FakeLinkClient(
        server: _nas,
        onGet: (op, query) => {
          'jobs': [_jobJson('a')],
        },
      );
      studio = FakeLinkClient();
      rescans = [];
      notices = _Notices();
      container = ProviderContainer(
        overrides: [
          linkPhoneClientProvider.overrideWithValue(studio),
          linkDownloadHostIdProvider.overrideWithValue('nas'),
          linkDownloadClientProvider('nas').overrideWithValue(nas),
          linkDownloadRescanProvider.overrideWithValue(
            (serverId) async => rescans.add(serverId),
          ),
          linkDownloadNoticesProvider.overrideWithValue(notices),
          linkDownloadCatalogGraceProvider.overrideWithValue(Duration.zero),
        ],
      );
      addTearDown(container.dispose);
    });

    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await Future<void>.delayed(Duration.zero);
      }
    }

    test('reads the download host again, not the one that plays', () async {
      container.listen(linkDownloadCompletionProvider, (_, _) {});
      await settle();
      expect(nas.sent, [
        {'type': LinkMessageTypes.downloadsSubscribe, 'jobs': 1},
      ]);

      final done = _jobJson(
        'a',
        status: 'completed',
        completed: 12,
        finishedAt: 1765300000,
      );
      nas.push({
        'type': LinkMessageTypes.downloadsJobsDelta,
        'jobs': [done],
        'removed': <String>[],
      });
      await settle();
      // The same finish again, as a fresh snapshot.
      nas.push({
        'type': LinkMessageTypes.downloadsJobsChanged,
        'jobs': [done],
      });
      await settle();

      expect(rescans, ['nas']);
      expect(notices.notifications.map((n) => n.title), [
        '12 songs downloaded on Home NAS',
      ]);
      expect(studio.gets, isEmpty);
      final preferences = await SharedPreferences.getInstance();
      expect(preferences.getStringList('link_download_handled_jobs.nas'), [
        'a@1765300000000',
      ]);
    });

    test('the switch keeps its choice and stops the notices', () async {
      container.listen(linkDownloadCompletionProvider, (_, _) {});
      expect(container.read(linkDownloadNoticesOptionProvider), isTrue);
      await container
          .read(linkDownloadNoticesOptionProvider.notifier)
          .setEnabled(false);
      await settle();
      nas.push({
        'type': LinkMessageTypes.downloadsJobsDelta,
        'jobs': [_jobJson('a', status: 'failed', failed: 12, finishedAt: 5)],
        'removed': <String>[],
      });
      await settle();
      expect(notices.notifications, isEmpty);
      final preferences = await SharedPreferences.getInstance();
      expect(
        preferences.getBool(LinkDownloadNoticesOption.preferenceKey),
        isFalse,
      );
    });
  });

  test('the Devices sheet keeps updating while the observer follows the '
      'same host', () async {
    SharedPreferences.setMockInitialValues({
      // Not the first look, so the finish below counts.
      'link_download_handled_jobs.nas': <String>[],
    });
    final nas = FakeLinkClient(
      server: _nas,
      onGet: (op, query) => switch (op) {
        LinkOps.downloads when query['jobs'] == '1' => {
          'jobs': [_jobJson('a')],
        },
        LinkOps.downloads => {'items': <Object>[]},
        _ => null,
      },
    );
    final notices = _Notices();
    final rescans = <String>[];
    final container = ProviderContainer(
      overrides: [
        // The NAS plays and downloads.
        linkPhoneClientProvider.overrideWithValue(nas),
        linkDownloadHostIdProvider.overrideWithValue('nas'),
        linkDownloadClientProvider('nas').overrideWithValue(nas),
        linkDownloadRescanProvider.overrideWithValue(
          (serverId) async => rescans.add(serverId),
        ),
        linkDownloadNoticesProvider.overrideWithValue(notices),
        linkDownloadCatalogGraceProvider.overrideWithValue(Duration.zero),
      ],
    );
    addTearDown(container.dispose);
    container.listen(linkDownloadCompletionProvider, (_, _) {});
    container.listen(linkDesktopRemoteProvider, (_, _) {});
    await pumpEventQueue();

    // Both subscribe for whole jobs: neither takes the stream away.
    final subscribes = [
      for (final message in nas.sent)
        if (message['type'] == LinkMessageTypes.downloadsSubscribe) message,
    ];
    expect(subscribes, isNotEmpty);
    expect(subscribes.every((message) => message['jobs'] == 1), isTrue);

    // The host answers a subscription with the whole list, then updates.
    nas.push({
      'type': LinkMessageTypes.downloadsJobsChanged,
      'jobs': [_jobJson('a')],
    });
    nas.push({
      'type': LinkMessageTypes.downloadsJobsDelta,
      'jobs': [
        _jobJson('a', status: 'completed', completed: 12, finishedAt: 7),
      ],
      'removed': <String>[],
    });
    await pumpEventQueue();

    final row = container.read(linkDesktopRemoteProvider).downloads.single;
    expect(row.id, 'a');
    expect(row.finished, isTrue);
    expect(rescans, ['nas']);
    expect(notices.notifications, hasLength(1));
  });

  group('LinkDownloadJobOfflineSaver', () {
    LocalLibraryItem row(String id, String title, String path) =>
        LocalLibraryItem(
          id: id,
          trackName: title,
          artistName: 'Artist',
          albumName: 'Album',
          filePath: path,
          scannedAt: DateTime(2026),
          format: 'flac',
        );

    LinkTransfer transfer(LinkClientApi client) => LinkTransfer(
      direction: LinkTransferDirection.incoming,
      peerId: client.server.serverId,
      peerName: client.server.name,
      entries: const [],
      status: const LinkTransferStatus(
        transferId: 't1',
        state: LinkTransferState.queued,
        total: 2,
      ),
      startedAt: DateTime(2026),
    );

    test("queues the job's songs from the host's Library", () async {
      final client = FakeLinkClient(
        server: _nas,
        onGet: (op, query) => {
          'items': [
            {'id': 'a:0', 'title': 'One', 'artist': 'Artist'},
            {'id': 'a:1', 'title': 'Two', 'artist': 'Artist'},
            {'id': 'a:2', 'title': 'Lost', 'artist': 'Artist'},
            {'id': 'a:3', 'title': 'One', 'artist': 'Artist'},
            {'id': 'other:0', 'title': 'Three', 'artist': 'Artist'},
            {
              'id': 'a:4',
              'title': 'Gone',
              'artist': 'Artist',
              'status': 'failed',
            },
          ],
        },
      );
      final lookups = <String>[];
      final queued = <({LinkClientApi client, List<LinkOfflineSong> songs})>[];
      final saver = LinkDownloadJobOfflineSaver(
        client: (serverId) => serverId == 'nas' ? client : null,
        findSongs: (title, artist) async {
          lookups.add(title);
          return switch (title) {
            'One' => [
              // A file on the phone and the same song of another computer
              // are not the host's.
              row('phone', 'One', '/music/one.flac'),
              row(
                'studio',
                'One',
                linkDesktopSongSource(linkTestServer, 's1', format: 'flac'),
              ),
              row(
                'nas-one',
                'One',
                linkDesktopSongSource(_nas, 'n1', format: 'flac'),
              ),
            ],
            'Two' => [
              row(
                'nas-two',
                'Two',
                linkDesktopSongSource(_nas, 'n2', format: 'flac'),
              ),
            ],
            _ => const [],
          };
        },
        queue: (client, songs) {
          queued.add((client: client, songs: songs));
          return transfer(client);
        },
      );

      final result = await saver.save(
        _job('a', status: 'completed', completed: 2),
        serverId: 'nas',
      );

      expect(client.gets, [LinkOps.downloads]);
      expect(lookups, ['One', 'Two', 'Lost', 'One']);
      expect(result.status, LinkDownloadJobSaveStatus.queued);
      expect(result.songs, 2);
      expect(identical(queued.single.client, client), isTrue);
      expect(queued.single.songs.map((song) => song.songId), ['n1', 'n2']);
      expect(queued.single.songs.first.item.id, 'nas-one');
    });

    test('tells when nothing is in Library or the host is away', () async {
      final client = FakeLinkClient(
        server: _nas,
        onGet: (op, query) => {
          'items': [
            {'id': 'a:0', 'title': 'One', 'artist': 'Artist'},
          ],
        },
      );
      var queued = 0;
      LinkDownloadJobOfflineSaver saver(LinkClientApi? client) =>
          LinkDownloadJobOfflineSaver(
            client: (_) => client,
            findSongs: (title, artist) async => const [],
            queue: (client, songs) {
              queued++;
              return null;
            },
          );
      final job = _job('a', status: 'completed', completed: 1);
      expect(
        (await saver(client).save(job, serverId: 'nas')).status,
        LinkDownloadJobSaveStatus.nothingFound,
      );
      expect(
        (await saver(null).save(job, serverId: 'nas')).status,
        LinkDownloadJobSaveStatus.unavailable,
      );
      client.connectionState = LinkConnectionState.connecting;
      expect(
        (await saver(client).save(job, serverId: 'nas')).status,
        LinkDownloadJobSaveStatus.unavailable,
      );
      expect(queued, 0);
      expect(
        linkDownloadJobSaveMessage(
          _l10n,
          const LinkDownloadJobSave(LinkDownloadJobSaveStatus.nothingFound),
          'Home NAS',
        ),
        "These songs are not in Home NAS's library on this phone yet",
      );
    });
  });
}
