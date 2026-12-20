import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/link/desktop/link_library_jobs_host.dart';
import 'package:mornye/services/link/link_host_router.dart';
import 'package:mornye/services/link/link_library_jobs.dart';
import 'package:mornye/services/link/link_protocol.dart';

void main() {
  late LinkLibraryJobsHost host;
  late LinkHostRouter router;
  late List<String> executed;
  late List<LinkLibraryJob> updates;
  late int changes;
  LinkLibraryExecute? run;

  setUp(() {
    executed = [];
    updates = [];
    changes = 0;
    run = null;
    router = LinkHostRouter();
    host = LinkLibraryJobsHost(
      isPaired: (id) async => id != 'unpaired',
      execute: (work, id) async {
        executed.add('$id:${work.action.name}');
        return await run?.call(work, id) ?? {};
      },
      notify: (_, job) => updates.add(job),
      onChanged: () async {
        changes++;
      },
    )..register(router);
  });
  tearDown(() => host.close());

  Future<Object?> call(Map<String, dynamic> args, {String device = 'phone'}) =>
      router.dispatch(
        LinkRequest(
          requestId: 'request',
          op: LinkOps.libraryJobs,
          deviceId: device,
          args: args,
        ),
      );
  Map<String, dynamic> request({
    String id = 'request_1',
    List<String> songs = const ['l:one', 'd:two'],
    String action = 'replayGain',
  }) => {'id': id, 'action': action, 'songIds': songs};
  Future<void> complete() async {
    for (var i = 0; i < 30; i++) {
      await Future<void>.delayed(Duration.zero);
      if (updates.isNotEmpty && !updates.last.active) return;
    }
    fail('Work did not complete');
  }

  Matcher error(String code) =>
      throwsA(isA<LinkException>().having((e) => e.code, 'code', code));

  test(
    'accepts quickly and executes sequentially with per-song outcomes',
    () async {
      final first = Completer<Map<String, dynamic>>();
      run = (_, id) async =>
          id == 'l:one' ? first.future : {'error': 'read_failed'};
      final accepted = linkLibraryMap(await call(request()));
      expect(accepted['status'], 'queued');
      await Future<void>.delayed(Duration.zero);
      expect(executed, ['l:one:replayGain']);
      first.complete({});
      await complete();
      expect(executed, ['l:one:replayGain', 'd:two:replayGain']);
      expect(updates.last.finished, 2);
      expect(updates.last.succeeded, 1);
      expect(updates.last.failed, 1);
      expect(changes, 1);
    },
  );

  test(
    'retry is idempotent and a reused ID with different work is rejected',
    () async {
      await call(request());
      await call(request());
      await complete();
      expect(executed.length, 2);
      await expectLater(call(request(action: 'delete')), error('invalid'));
    },
  );

  test(
    'local activity includes both phones but remote lists stay scoped',
    () async {
      await call(request(id: 'phone_one'), device: 'one');
      await complete();
      await call(request(id: 'phone_two'), device: 'two');
      await complete();
      expect(host.jobs.map((entry) => entry.deviceId), ['one', 'two']);
      expect(host.jobs.every((entry) => !entry.job.active), isTrue);
      final remote = linkLibraryMap(
        await router.dispatch(
          const LinkRequest(
            requestId: 'list',
            op: LinkOps.libraryJobs,
            deviceId: 'one',
            args: {'_method': 'GET'},
          ),
        ),
      );
      expect((remote['jobs'] as List).map((job) => (job as Map)['id']), [
        'phone_one',
      ]);
    },
  );

  test('local cancellation stops after the current song', () async {
    final first = Completer<Map<String, dynamic>>();
    run = (_, _) => first.future;
    await call(request());
    await Future<void>.delayed(Duration.zero);
    host.cancel('phone', 'request_1');
    first.complete({});
    await complete();
    expect(executed, ['l:one:replayGain']);
    expect(host.jobs.single.job.status, LinkLibraryJobStatus.cancelled);
  });

  test(
    'completed work is recovered on reconnect and isolated per phone',
    () async {
      await call(request());
      await complete();
      final own = linkLibraryMap(await call({'_method': 'GET'}));
      final other = linkLibraryMap(
        await call({'_method': 'GET'}, device: 'other'),
      );
      expect((own['jobs'] as List).single, updates.last.toJson());
      expect(other['jobs'], isEmpty);
      await expectLater(
        call({'id': 'request_1', 'cancel': true}, device: 'other'),
        error('not_found'),
      );
    },
  );

  test(
    'cancel finishes current file and does not start remaining songs',
    () async {
      final first = Completer<Map<String, dynamic>>();
      run = (_, _) => first.future;
      await call(request());
      await Future<void>.delayed(Duration.zero);
      await call({'id': 'request_1', 'cancel': true});
      first.complete({});
      await complete();
      expect(executed.length, 1);
      expect(updates.last.status, LinkLibraryJobStatus.cancelled);
      expect(updates.last.succeeded, 1);
    },
  );

  test('cancelled queued jobs never touch a file', () async {
    await call(request());
    await call({'id': 'request_1', 'cancel': true});
    await complete();
    expect(executed, isEmpty);
  });

  test('unpaired callers and raw filesystem paths are rejected', () async {
    await expectLater(call(request(), device: 'unpaired'), error('forbidden'));
    for (final id in [
      '/music/song.flac',
      'l:../file',
      'd:C:\\music\\song',
      'other:one',
    ]) {
      await expectLater(call(request(songs: [id])), error('invalid'));
    }
    expect(executed, isEmpty);
  });

  test(
    'failed file does not prevent the next one or falsely count success',
    () async {
      run = (_, id) async {
        if (id == 'l:one') throw StateError('decoder');
        return {};
      };
      await call(request());
      await complete();
      expect(updates.last.succeeded, 1);
      expect(updates.last.failed, 1);
    },
  );

  test(
    'preview does not refresh catalog and apply requires its owner',
    () async {
      await call(request(action: 'reEnrichPreview'));
      await complete();
      expect(changes, 0);
      final apply = {
        ...request(id: 'apply_123', action: 'reEnrich'),
        'options': {'previewJobId': 'request_1'},
      };
      await expectLater(call(apply, device: 'other'), error('invalid'));
      await call(apply);
      await complete();
      expect(changes, 1);
    },
  );

  test('a phone that may no longer change files has its work stopped and can '
      'still cancel and read it', () async {
    host.close();
    var allowed = <String>{'phone', 'other'};
    final heard = <(String, LinkLibraryJob)>[];
    final first = Completer<Map<String, dynamic>>();
    router = LinkHostRouter();
    host = LinkLibraryJobsHost(
      isPaired: (_) async => true,
      mayChange: (id) async => allowed.contains(id),
      execute: (work, id) async {
        executed.add('${work.deviceId}:$id');
        return id == 'l:one' && work.id == 'request_1' ? first.future : {};
      },
      notify: (device, job) => heard.add((device, job)),
      onChanged: () async {},
    )..register(router);
    await call(request());
    await call(request(id: 'request_2'));
    await call(request(id: 'request_3'), device: 'other');
    await Future<void>.delayed(Duration.zero);
    expect(executed, ['phone:l:one']);

    allowed = {'other'};
    first.complete({});
    for (var i = 0; i < 30; i++) {
      await Future<void>.delayed(Duration.zero);
      if (heard.any((u) => u.$2.id == 'request_3' && !u.$2.active)) break;
    }
    expect(executed, ['phone:l:one', 'other:l:one', 'other:d:two']);
    LinkLibraryJob last(String id) =>
        heard.lastWhere((update) => update.$2.id == id).$2;
    for (final id in ['request_1', 'request_2']) {
      expect(last(id).status, LinkLibraryJobStatus.cancelled, reason: id);
      expect(last(id).reason, 'forbidden', reason: id);
      expect(LinkLibraryJob.fromJson(last(id).toJson()).reason, 'forbidden');
    }
    expect(last('request_1').succeeded, 1);
    expect(last('request_2').finished, 0);
    expect(last('request_3').status, LinkLibraryJobStatus.completed);
    expect(last('request_3').reason, isNull);
    expect(last('request_3').toJson().containsKey('reason'), isFalse);

    // Its own jobs stay its to read and cancel.
    final own = linkLibraryMap(await call({'_method': 'GET'}));
    expect(own['jobs'], hasLength(2));
    expect(
      linkLibraryMap(await call({'id': 'request_1', 'cancel': true}))['reason'],
      'forbidden',
    );
  });

  test('a check that fails ends its job as failed and the next runs', () async {
    host.close();
    var broken = true;
    final heard = <LinkLibraryJob>[];
    router = LinkHostRouter();
    host = LinkLibraryJobsHost(
      isPaired: (_) async => true,
      mayChange: (_) async {
        if (broken) {
          broken = false;
          throw StateError('The device list could not be read');
        }
        return true;
      },
      execute: (work, id) async {
        executed.add('${work.id}:$id');
        return {};
      },
      notify: (_, job) => heard.add(job),
      onChanged: () async {},
    )..register(router);
    await call(request());
    await call(request(id: 'request_2'));
    for (var i = 0; i < 30; i++) {
      await Future<void>.delayed(Duration.zero);
      if (heard.any((job) => job.id == 'request_2' && !job.active)) break;
    }
    LinkLibraryJob last(String id) => heard.lastWhere((job) => job.id == id);
    expect(last('request_1').status, LinkLibraryJobStatus.completed);
    expect(last('request_1').finished, 2);
    expect(last('request_1').succeeded, 0);
    expect(executed, ['request_2:l:one', 'request_2:d:two']);
    expect(last('request_2').succeeded, 2);
    // No longer counted among the active jobs.
    final own = linkLibraryMap(await call({'_method': 'GET'}));
    expect(
      [for (final job in own['jobs'] as List) (job as Map)['status']],
      ['completed', 'completed'],
    );
  });

  test(
    'queue bounds reject excess jobs while allowing existing retries',
    () async {
      final blocker = Completer<Map<String, dynamic>>();
      run = (_, _) => blocker.future;
      for (var i = 0; i < 10; i++) {
        await call(request(id: 'request_$i'));
      }
      await expectLater(call(request(id: 'overflow_1')), error('busy'));
      await call(request(id: 'request_0'));
      host.close();
      blocker.complete({});
    },
  );
}
