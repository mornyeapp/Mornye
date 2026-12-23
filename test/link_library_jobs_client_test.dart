import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/link/features/link_library_jobs_client.dart';
import 'package:mornye/services/link/features/link_library_reconcile.dart';
import 'package:mornye/services/link/features/link_phone_client.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_library_jobs.dart';
import 'package:mornye/services/link/link_protocol.dart';

import 'support/link_fakes.dart';

LinkLibraryJob _job(
  String id, {
  LinkLibraryJobStatus status = LinkLibraryJobStatus.completed,
}) => LinkLibraryJob(
  id: id,
  action: LinkLibraryAction.replayGain,
  status: status,
  total: 1,
  finished: status == LinkLibraryJobStatus.completed ? 1 : 0,
  succeeded: status == LinkLibraryJobStatus.completed ? 1 : 0,
);

void main() {
  late FakeLinkClient client;
  late ProviderContainer container;
  late List<String> reconciled;

  setUp(() {
    reconciled = [];
    client = FakeLinkClient(
      onGet: (_, _) => {
        'actions': ['replayGain'],
        'jobs': <Object?>[],
      },
    );
    container = ProviderContainer(
      overrides: [
        linkPhoneClientProvider.overrideWithValue(client),
        linkLibraryReconcileProvider.overrideWithValue((_, job) async {
          reconciled.add(job.id);
        }),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await client.close();
  });

  Future<void> settle() async {
    for (var i = 0; i < 6; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  test(
    'reconnect recovers completed work and refreshes each job once',
    () async {
      container.read(linkLibraryJobsProvider);
      await settle();
      client.setConnection(LinkConnectionState.disconnected);
      client.onGet = (_, _) => {
        'actions': ['replayGain'],
        'jobs': [_job('finished_1').toJson()],
      };
      client.setConnection(LinkConnectionState.connected);
      await settle();
      expect(container.read(linkLibraryJobsProvider).jobs.single.finished, 1);
      expect(reconciled, ['finished_1']);
      await container
          .read(
            linkLibraryJobsForServerProvider(client.server.serverId).notifier,
          )
          .refresh();
      await settle();
      expect(reconciled, ['finished_1']);
    },
  );

  test('changing the active computer detaches the old job stream', () async {
    final other = FakeLinkClient(
      server: const LinkServerRecord(
        serverId: 'server-2',
        name: 'Other PC',
        connectionId: 'conn-2',
        address: 'https://192.0.2.11:8443',
        fingerprint: '12:34',
      ),
      onGet: (_, _) => {
        'actions': ['replayGain'],
        'jobs': <Object?>[],
      },
    );
    addTearDown(other.close);
    final switching = ProviderContainer(
      overrides: [
        linkPhoneClientProvider.overrideWith(
          (ref) => ref.watch(linkActiveClientProvider),
        ),
        linkLibraryReconcileProvider.overrideWithValue((_, _) async {}),
      ],
    );
    addTearDown(switching.dispose);
    switching.read(linkActiveClientProvider.notifier).set(client);
    switching.listen(linkLibraryJobsProvider, (_, _) {});
    await settle();

    switching.read(linkActiveClientProvider.notifier).set(other);
    await settle();
    expect(switching.read(linkLibraryJobsProvider).jobs, isEmpty);

    other.push({'type': 'library.job', 'job': _job('other-job').toJson()});
    await settle();
    expect(switching.read(linkLibraryJobsProvider).jobs.single.id, 'other-job');

    client.push({'type': 'library.job', 'job': _job('stale-job').toJson()});
    await settle();
    expect(switching.read(linkLibraryJobsProvider).jobs.single.id, 'other-job');
  });

  test('a phone host that runs no file changes is not asked', () async {
    final phone = FakeLinkClient(
      server: linkTestServer.announced(platform: 'android', features: []),
      onGet: (op, _) => throw StateError('asked for $op'),
    );
    addTearDown(phone.close);
    final phoneContainer = ProviderContainer(
      overrides: [linkPhoneClientProvider.overrideWithValue(phone)],
    );
    addTearDown(phoneContainer.dispose);
    phoneContainer.read(linkLibraryJobsProvider);
    await settle();
    await phoneContainer
        .read(linkLibraryJobsForServerProvider(phone.server.serverId).notifier)
        .refresh();
    final state = phoneContainer.read(linkLibraryJobsProvider);
    expect(state.loaded, isTrue);
    expect(state.supported, isFalse);
    expect(phone.gets, isEmpty);
  });

  test('late HTTP acknowledgement cannot overwrite a completed push', () async {
    client.onPost = (_, body) {
      final id = body['id'] as String;
      client.push({'type': 'library.job', 'job': _job(id).toJson()});
      return _job(id, status: LinkLibraryJobStatus.queued).toJson();
    };
    container.listen(linkLibraryJobsProvider, (_, _) {});
    final controller = container.read(
      linkLibraryJobsForServerProvider(client.server.serverId).notifier,
    );
    await settle();
    await controller.start(LinkLibraryAction.replayGain, ['l:one'], {});
    expect(
      container.read(linkLibraryJobsProvider).jobs.single.status,
      LinkLibraryJobStatus.completed,
    );
    expect(client.posts.single.body['songIds'], ['l:one']);
    expect(client.posts.single.body, isNot(contains('filePath')));
  });

  test('stale status fetch cannot discard a newer job push', () async {
    final pending = Completer<Object?>();
    client.onGet = (_, _) => pending.future;
    container.read(linkLibraryJobsProvider);
    await Future<void>.delayed(Duration.zero);
    client.push({
      'type': 'library.job',
      'job': _job('new_job_1', status: LinkLibraryJobStatus.running).toJson(),
    });
    pending.complete({
      'actions': ['replayGain'],
      'jobs': <Object?>[],
    });
    await settle();
    expect(container.read(linkLibraryJobsProvider).jobs.single.id, 'new_job_1');
  });

  test(
    'older desktop stays usable and disconnected requests fail before POST',
    () async {
      client.onGet = (_, _) => const LinkException('not_found');
      container.listen(linkLibraryJobsProvider, (_, _) {});
      final controller = container.read(
        linkLibraryJobsForServerProvider(client.server.serverId).notifier,
      );
      await settle();
      expect(container.read(linkLibraryJobsProvider).loaded, isTrue);
      expect(container.read(linkLibraryJobsProvider).supported, isFalse);
      client.setConnection(LinkConnectionState.disconnected);
      await expectLater(
        controller.start(LinkLibraryAction.delete, ['l:one'], {}),
        throwsA(isA<LinkException>()),
      );
      expect(client.posts, isEmpty);
    },
  );
}
