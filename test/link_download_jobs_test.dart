import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/link/features/link_download_jobs.dart';
import 'package:mornye/services/link/features/link_downloads.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/link_fakes.dart';

Map<String, dynamic> _job(
  String id, {
  String status = 'downloading',
  int total = 12,
  int completed = 0,
  int failed = 0,
  String current = '',
}) => {
  'id': id,
  'title': 'Album $id',
  'kind': 'album',
  'cover': 'https://covers.example/$id.jpg',
  'status': status,
  'total': total,
  'completed': completed,
  'failed': failed,
  'skipped': 0,
  'current': current,
  'created_at': 1765290000.5,
  'finished_at': null,
  'error': null,
};

LinkServerRecord _host(List<String>? features) => LinkServerRecord(
  serverId: linkTestServer.serverId,
  name: 'NAS',
  connectionId: 'conn-1',
  address: 'https://192.0.2.10:47710',
  fingerprint: 'ab:cd',
  platform: 'linux',
  features: features,
);

LinkDesktopDownload _track(String id, String status, {String? title}) =>
    LinkDesktopDownload(
      id: id,
      title: title ?? 'Song $id',
      artist: 'Artist',
      status: status,
    );

void main() {
  group('LinkDownloadJob', () {
    test('reads the host job and its progress', () {
      final job = LinkDownloadJob.fromJson({
        ..._job('j1', completed: 6, failed: 1, current: 'Track 8'),
        'skipped': 1,
        'finished_at': 1765290100,
      })!;
      expect(job.id, 'j1');
      expect(job.title, 'Album j1');
      expect(job.kind, 'album');
      expect(job.cover, 'https://covers.example/j1.jpg');
      expect(job.downloading, isTrue);
      expect(job.done, 8);
      expect(job.progress, closeTo(8 / 12, 1e-9));
      expect(job.current, 'Track 8');
      expect(job.createdAt, DateTime.utc(2025, 12, 9, 14, 20, 0, 500));
      expect(job.finishedAt, DateTime.utc(2025, 12, 9, 14, 21, 40));
      expect(job.canPause && job.canCancel, isTrue);
      expect(job.canResume || job.canRetry || job.finished, isFalse);
    });

    test('is tolerant of what it reads', () {
      expect(LinkDownloadJob.fromJson(null), isNull);
      expect(LinkDownloadJob.fromJson({'title': 'No id'}), isNull);
      expect(LinkDownloadJob.fromJson({'id': ''}), isNull);
      final job = LinkDownloadJob.fromJson({
        'id': 7,
        'status': 'Running',
        'total': -3,
        'completed': 'many',
        'createdAt': '2026-12-09T10:00:00Z',
        'finishedAt': 1765290000000,
        'error': '  ',
      })!;
      expect(job.id, '7');
      expect(job.title, isEmpty);
      expect(job.status, 'downloading');
      expect(job.total, 0);
      expect(job.completed, 0);
      expect(job.progress, isNull);
      expect(job.createdAt, DateTime.utc(2026, 12, 9, 10));
      expect(job.finishedAt, DateTime.utc(2025, 12, 9, 14, 20));
      expect(job.error, isNull);
      expect(LinkDownloadJob.fromJson({'id': 'x'})!.status, 'queued');
    });

    test('says what can be done with it', () {
      LinkDownloadJob of(String status, {int failed = 0}) =>
          LinkDownloadJob.fromJson(_job('j', status: status, failed: failed))!;
      expect(of('paused').canResume, isTrue);
      expect(of('paused').canCancel, isTrue);
      expect(of('paused').canPause, isFalse);
      expect(of('failed').canRetry, isTrue);
      expect(of('cancelled').canRetry, isTrue);
      expect(of('canceled').cancelled, isTrue);
      expect(of('done').canRetry, isFalse);
      expect(of('completed', failed: 2).canRetry, isTrue);
      expect(of('completed').finished, isTrue);
      expect(of('completed').canCancel, isFalse);
    });
  });

  test('parses a snapshot without repeats, at most 100 jobs', () {
    expect(linkParseDownloadJobs(null), isEmpty);
    expect(linkParseDownloadJobs({'jobs': 'no'}), isEmpty);
    final jobs = linkParseDownloadJobs({
      'jobs': [
        _job('a'),
        {'nope': true},
        _job('a', status: 'failed'),
        _job('b'),
      ],
    });
    expect(jobs.map((job) => job.id), ['a', 'b']);
    expect(jobs.first.downloading, isTrue);
    final many = linkParseDownloadJobs({
      'jobs': [for (var i = 0; i < 150; i++) _job('j$i')],
    });
    expect(many, hasLength(100));
  });

  group('linkApplyDownloadJobDelta', () {
    final before = linkParseDownloadJobs({
      'jobs': [_job('b'), _job('a')],
    });

    test('updates, removes and orders', () {
      final after = linkApplyDownloadJobDelta(before, {
        'jobs': [_job('a', status: 'completed', completed: 12), _job('c')],
        'removed': ['b'],
        'order': ['c', 'a'],
      })!;
      expect(after.map((job) => job.id), ['c', 'a']);
      expect(after.last.status, 'completed');
    });

    test('puts new jobs first without an order', () {
      final after = linkApplyDownloadJobDelta(before, {
        'jobs': [_job('a', status: 'paused'), _job('c')],
        'removed': <String>[],
      })!;
      expect(after.map((job) => job.id), ['c', 'b', 'a']);
      expect(after.last.paused, isTrue);
    });

    test('refuses a malformed update', () {
      for (final message in <Map<String, dynamic>>[
        {'removed': <String>[]},
        {'jobs': <Object>[]},
        {
          'jobs': [
            {'title': 'no id'},
          ],
          'removed': <String>[],
        },
        {
          'jobs': <Object>[],
          'removed': [1],
        },
        {
          'jobs': <Object>[],
          'removed': <String>[],
          'order': ['a', 'a'],
        },
        {
          'jobs': <Object>[],
          'removed': <String>[],
          'order': ['a'],
        },
        {
          'jobs': <Object>[],
          'removed': <String>[],
          'order': ['a', 'b', 'x'],
        },
        {
          'jobs': [for (var i = 0; i < 101; i++) _job('n$i')],
          'removed': <String>[],
        },
      ]) {
        expect(linkApplyDownloadJobDelta(before, message), isNull);
      }
    });
  });

  test('groups an older host flat list by job, newest first', () {
    final jobs = linkGroupDownloads([
      _track('old:0', 'completed', title: 'First'),
      _track('old:1', 'failed'),
      _track('new:0', 'completed', title: 'Opener'),
      _track('new:1', 'downloading', title: 'Second'),
      _track('new:2', 'queued'),
      _track('new:3', 'exists'),
      _track('lone', 'failed', title: 'Alone'),
    ]);
    expect(jobs.map((job) => job.id), ['lone', 'new', 'old']);
    final lone = jobs[0];
    expect(lone.title, 'Alone');
    expect(lone.kind, 'track');
    expect(lone.status, 'failed');
    final latest = jobs[1];
    expect(latest.title, 'Opener + 3');
    expect(latest.status, 'downloading');
    expect(latest.current, 'Second');
    expect(
      (latest.total, latest.completed, latest.skipped, latest.failed),
      (4, 1, 1, 0),
    );
    final older = jobs[2];
    expect(older.status, 'completed');
    expect((older.completed, older.failed), (1, 1));
    expect(
      linkGroupDownloads([
        _track('q:0', 'queued'),
        _track('q:1', 'completed'),
      ]).single.status,
      'queued',
    );
  });

  group('linkDownloadJobsProvider', () {
    late FakeLinkClient client;
    late ProviderContainer container;
    final serverId = linkTestServer.serverId;
    final queries = <Map<String, String>>[];

    Future<void> start(List<String>? features, {Object? reply}) async {
      client = FakeLinkClient(
        server: _host(features),
        onGet: (op, query) {
          if (op != LinkOps.downloads) return null;
          queries.add(query);
          return reply;
        },
      );
      container = ProviderContainer();
      container.read(linkActiveClientProvider.notifier).set(client);
      container.listen(linkDownloadJobsProvider(serverId), (_, _) {});
      await pumpEventQueue();
    }

    LinkDownloadJobsState read() =>
        container.read(linkDownloadJobsProvider(serverId));

    LinkDownloadJobs notifier() =>
        container.read(linkDownloadJobsProvider(serverId).notifier);

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      queries.clear();
    });

    tearDown(() async {
      container.dispose();
      await client.close();
    });

    test('reads whole jobs and follows their pushes', () async {
      await start(
        const [LinkHostFeatures.downloads, LinkHostFeatures.downloadsJobs],
        reply: {
          'jobs': [_job('b'), _job('a', status: 'queued')],
        },
      );
      expect(queries, [
        {'jobs': '1'},
      ]);
      expect(client.sent.last, {
        'type': LinkMessageTypes.downloadsSubscribe,
        'jobs': 1,
      });
      expect(read().enabled && read().controls, isTrue);
      expect(read().loading, isFalse);
      expect(read().jobs.map((job) => job.id), ['b', 'a']);

      // The flat stream is not this one's.
      client.push({
        'type': LinkMessageTypes.downloadsChanged,
        'items': <Object>[],
      });
      expect(read().jobs, hasLength(2));

      client.push({
        'type': LinkMessageTypes.downloadsJobsChanged,
        'jobs': [_job('a', status: 'queued')],
      });
      expect(read().jobs.map((job) => job.id), ['a']);
      client.push({
        'type': LinkMessageTypes.downloadsJobsDelta,
        'jobs': [_job('c')],
        'removed': <String>[],
      });
      expect(read().jobs.map((job) => job.id), ['c', 'a']);

      // A broken update asks for a fresh snapshot and waits for it.
      client.sent.clear();
      client.push({
        'type': LinkMessageTypes.downloadsJobsDelta,
        'jobs': <Object>[],
        'removed': [3],
      });
      expect(client.sent, [
        {'type': LinkMessageTypes.downloadsSubscribe, 'jobs': 1},
      ]);
      client.push({
        'type': LinkMessageTypes.downloadsJobsDelta,
        'jobs': [_job('d')],
        'removed': <String>[],
      });
      expect(read().jobs.map((job) => job.id), ['c', 'a']);
    });

    test('pauses, resumes, cancels and retries on the host', () async {
      await start(
        const [LinkHostFeatures.downloads, LinkHostFeatures.downloadsJobs],
        reply: {
          'jobs': [_job('j/1')],
        },
      );
      client.onPost = (op, body) =>
          _job('j/1', status: op.endsWith('/pause') ? 'paused' : 'queued');
      final paused = await notifier().pause('j/1');
      expect(paused?.paused, isTrue);
      expect(read().jobs.single.paused, isTrue);
      await notifier().resume('j/1');
      await notifier().cancel('j/1');
      await notifier().retry('j/1');
      expect(client.posts.map((post) => post.op), [
        'downloads/j%2F1/pause',
        'downloads/j%2F1/resume',
        'downloads/j%2F1/cancel',
        'downloads/j%2F1/retry',
      ]);
      expect(read().jobs.single.queued, isTrue);

      client.onPost = (_, _) => Exception('conflict');
      await expectLater(notifier().pause('j/1'), throwsException);
    });

    test('groups the flat list of a host without whole jobs', () async {
      await start(
        const [LinkHostFeatures.downloads],
        reply: {
          'items': [
            {'id': 'j1:0', 'title': 'One', 'status': 'completed'},
            {'id': 'j1:1', 'title': 'Two', 'status': 'downloading'},
          ],
        },
      );
      expect(queries, [<String, String>{}]);
      expect(client.sent.last, {
        'type': LinkMessageTypes.downloadsSubscribe,
        'deltas': 1,
      });
      expect(read().controls, isFalse);
      final job = read().jobs.single;
      expect(
        (job.id, job.status, job.done, job.total),
        ('j1', 'downloading', 1, 2),
      );

      client.push({
        'type': LinkMessageTypes.downloadsChanged,
        'items': [
          {'id': 'j1:0', 'title': 'One', 'status': 'completed'},
          {'id': 'j1:1', 'title': 'Two', 'status': 'completed'},
        ],
      });
      client.push({
        'type': LinkMessageTypes.downloadsDelta,
        'items': [
          {'id': 'j2:0', 'title': 'New', 'status': 'queued'},
        ],
        'removed': <String>[],
      });
      expect(read().jobs.map((job) => (job.id, job.status)), [
        ('j2', 'queued'),
        ('j1', 'completed'),
      ]);

      // No actions on such a host.
      expect(await notifier().pause('j2'), isNull);
      expect(client.posts, isEmpty);
    });

    test('is off for a host that does not download', () async {
      await start(const [LinkHostFeatures.open]);
      expect(read().enabled, isFalse);
      expect(queries, isEmpty);
      expect(client.sent, isEmpty);
    });

    test('hides finished jobs on this phone only, per host', () async {
      SharedPreferences.setMockInitialValues({
        linkHiddenDownloadJobsKey(serverId): ['gone', 'old'],
        linkHiddenDownloadJobsKey('other'): ['x'],
      });
      await start(
        const [LinkHostFeatures.downloads, LinkHostFeatures.downloadsJobs],
        reply: {
          'jobs': [
            _job('run'),
            _job('done', status: 'completed'),
            _job('old', status: 'failed'),
          ],
        },
      );
      expect(read().visible.map((job) => job.id), ['run', 'done']);
      // What the host sends after downloads.subscribe.
      client.push({
        'type': LinkMessageTypes.downloadsJobsChanged,
        'jobs': [
          _job('run'),
          _job('done', status: 'completed'),
          _job('old', status: 'failed'),
        ],
      });

      await notifier().hideFinished();
      expect(read().visible.map((job) => job.id), ['run']);
      expect(client.posts, isEmpty);
      final preferences = await SharedPreferences.getInstance();
      expect(
        preferences.getStringList(linkHiddenDownloadJobsKey(serverId))!.toSet(),
        // 'gone' is no longer on the host, so it was forgotten.
        {'old', 'done'},
      );
      expect(preferences.getStringList(linkHiddenDownloadJobsKey('other')), [
        'x',
      ]);

      // Retried from another device, a hidden job shows again.
      client.push({
        'type': LinkMessageTypes.downloadsJobsDelta,
        'jobs': [_job('old', status: 'queued')],
        'removed': <String>[],
      });
      expect(read().visible.map((job) => job.id), ['run', 'old']);

      // A snapshot forgets hidden jobs the host no longer lists.
      client.push({
        'type': LinkMessageTypes.downloadsJobsChanged,
        'jobs': [_job('done', status: 'completed')],
      });
      await pumpEventQueue();
      expect(read().hidden, {'done'});
      expect(read().visible, isEmpty);
      expect(preferences.getStringList(linkHiddenDownloadJobsKey(serverId)), [
        'done',
      ]);
    });

    test('keeps the jobs stream when it stops', () async {
      await start(
        const [LinkHostFeatures.downloads, LinkHostFeatures.downloadsJobs],
        reply: {'jobs': <Object>[]},
      );
      client.sent.clear();
      container.dispose();
      // A flat subscribe would cut the Devices sheet off the jobs it reads.
      expect(client.sent, isEmpty);
      container = ProviderContainer();
    });

    test('lists jobs as the Devices sheet rows', () {
      final rows = linkDownloadsFromJobs(
        linkParseDownloadJobs({
          'jobs': [
            _job('run', completed: 3, current: 'Song four'),
            _job('wait', status: 'paused'),
            _job('done', status: 'completed', completed: 12),
            _job('stop', status: 'cancelled'),
          ],
        }),
      );
      expect(rows.map((row) => (row.id, row.title, row.artist, row.status)), [
        ('run', 'Album run', 'Song four', 'downloading'),
        ('wait', 'Album wait', '', 'queued'),
        ('done', 'Album done', '', 'completed'),
        ('stop', 'Album stop', '', 'failed'),
      ]);
      expect(rows.first.progress, closeTo(0.25, 1e-9));
      expect(rows[2].finished && rows[3].failed, isTrue);
      expect(rows[2].progress, isNull);
    });
  });
}
