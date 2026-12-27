import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations_en.dart';
import 'package:mornye/services/batch_work.dart';
import 'package:mornye/services/notification_service.dart';
import 'package:mornye/services/outside/notice.dart';

class _Notifications extends Fake implements NotificationService {
  final active = <String, VoidCallback>{};
  final events = <String>[];
  final results = <int, String>{};
  final updates = <int, String>{};
  final details = <int, String?>{};
  final steps = <WorkStep?>[];
  final resultCovers = <int, List<String>>{};
  Completer<void>? writing;
  bool deny = false;

  @override
  Future<void> beginBackgroundWork(
    String kind, {
    required String title,
    VoidCallback? onCancel,
  }) async {
    events.add('begin');
    if (deny) throw StateError('denied');
    active[kind] = onCancel!;
  }

  @override
  Future<void> endBackgroundWork(String kind, {bool success = true}) async {
    events.add('end $success');
    active.remove(kind);
  }

  @override
  Future<void> showBatchProgress({
    required String kind,
    required int id,
    required String title,
    required String body,
    required int progress,
    String? detail,
    WorkStep? step,
  }) async {
    if (deny) throw StateError('denied');
    await writing?.future;
    events.add('progress $progress');
    updates[id] = body;
    details[id] = detail;
    steps.add(step);
  }

  @override
  Future<void> showBatchResult({
    required int id,
    required String title,
    required String body,
    List<String> covers = const [],
  }) async {
    events.add('result');
    if (deny) throw StateError('denied');
    results[id] = '$title\n$body';
    resultCovers[id] = covers;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Notifications notifications;
  setUp(() => notifications = _Notifications());
  BatchWork batch({int total = 3, VoidCallback? onCancel}) => BatchWork(
    title: 'Converting...',
    total: total,
    l10n: AppLocalizationsEn(),
    onCancel: onCancel,
    notifications: notifications,
  );

  test(
    'progress drains before a result and does not claim 100% early',
    () async {
      notifications.writing = Completer<void>();
      final work = batch();
      final result = work.run(() async {
        work.update(current: 1, detail: 'First');
        work.update(current: 2, detail: 'Middle');
        work.update(current: 3, detail: 'Last');
        work.summary = 'Converted 2 of 3, 1 failed';
        return 2;
      });
      await Future<void>.delayed(Duration.zero);
      expect(notifications.events, ['begin']);
      expect(notifications.active, hasLength(1));
      notifications.writing!.complete();
      expect(await result, 2);
      work.update(current: 3, detail: 'late callback');
      expect(notifications.events, [
        'begin',
        'progress 0',
        'progress 66',
        'end true',
        'result',
      ]);
      expect(
        notifications.updates.values.single,
        contains('3 / 3  •  66%\nLast'),
      );
      expect(notifications.details.values.single, '3/3 • Last');
      expect(
        notifications.results.keys.single,
        notifications.updates.keys.single,
      );
      expect(
        notifications.results.values.single,
        'Finished • Converting\nConverted 2 of 3, 1 failed',
      );
    },
  );

  test(
    'system cancellation is scoped to one job and waits for current file',
    () async {
      final first = Completer<void>();
      var cancelled = 0;
      final one = batch(onCancel: () => cancelled++);
      final two = batch();
      final running = one.run(() async {
        one.update(current: 1);
        await first.future;
      });
      final cancel = notifications.active.values.single;
      await two.run(() async {
        expect(notifications.active, hasLength(2));
        cancel();
        cancel();
        expect(one.cancelled, isTrue);
        expect(two.cancelled, isFalse);
        two.update(current: 2, fraction: 0.5);
      });
      expect(cancelled, 1);
      expect(notifications.active, hasLength(1));
      expect(notifications.results.values.single, startsWith('Finished'));
      first.complete();
      await running;
      expect(notifications.results, hasLength(2));
      expect(notifications.results.values.last, startsWith('Stopped'));
      expect(notifications.active, isEmpty);
      expect(notifications.events, contains('end false'));
      expect(notifications.events, contains('progress 50'));
    },
  );

  test('errors release background work without leaking file paths', () async {
    final error = StateError('private/file.flac');
    final work = batch();
    await expectLater(
      work.run<void>(() async {
        work.update(current: 2);
        throw error;
      }),
      throwsA(same(error)),
    );
    expect(notifications.active, isEmpty);
    expect(notifications.results.values.single, startsWith('Failed'));
    expect(notifications.results.values.single, isNot(contains('private')));
    expect(notifications.events, contains('end false'));
  });

  test('denied notifications do not fail file operations', () async {
    notifications.deny = true;
    final work = batch();
    expect(
      await work.run(() async {
        work.update(current: 1);
        return 42;
      }),
      42,
    );
    expect(notifications.events, ['begin', 'end true', 'result']);
  });

  test(
    'the notice has the cover of its song, the result the last three',
    () async {
      final work = batch(total: 5);
      await work.run(() async {
        for (final (index, cover) in ['a', 'b', 'a', 'c', 'd'].indexed) {
          work.update(current: index + 1, cover: '$cover.jpg');
        }
      });
      expect(notifications.steps.first, (cover: 'a.jpg', done: 0, total: 5));
      expect(notifications.steps.last, (cover: 'd.jpg', done: 4, total: 5));
      expect(notifications.resultCovers.values.single, [
        'd.jpg',
        'c.jpg',
        'a.jpg',
      ]);
    },
  );

  test('one quick lookup stays quiet', () async {
    final work = batch(total: 1);
    await work.run(() async => work.update(current: 1));
    expect(notifications.events, isEmpty);
  });
}
