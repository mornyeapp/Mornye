import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/services/platform_bridge.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  group('download storage recovery', () {
    test('requires reauthorization instead of redirecting SAF downloads', () {
      expect(
        storageWriteRecoveryFor(useSaf: true),
        StorageWriteRecovery.requestSafAccess,
      );
    });

    test('keeps automatic fallback for app-managed folders', () {
      expect(
        storageWriteRecoveryFor(useSaf: false),
        StorageWriteRecovery.useAppFolderFallback,
      );
    });
  });

  group('foreground download start policy', () {
    test(
      'a rejected service start leaves preparation and cleanup alone',
      () async {
        final startup = AndroidDownloadPreparation(isRunning: () async => true);
        await expectLater(
          startup.run(
            lifecycle: AppLifecycleState.resumed,
            start: () async => throw PlatformException(
              code: foregroundServiceStartNotAllowedCode,
            ),
            prepare: () async => fail('prepared a deferred batch'),
            stop: () async => fail('stopped a service we did not start'),
          ),
          throwsA(predicate<Object>(isForegroundServiceStartNotAllowed)),
        );
        expect(startup.holdingService, isFalse);
      },
    );

    test(
      'SAF and metadata preparation can finish after switching apps',
      () async {
        final calls = <String>[];
        final startup = AndroidDownloadPreparation(
          isRunning: () async {
            calls.add('check');
            return true;
          },
        );
        await startup.run(
          lifecycle: AppLifecycleState.resumed,
          start: () async => calls.add('start'),
          prepare: () async {
            calls.add('prepare');
            expect(await startup.canContinue(AppLifecycleState.paused), isTrue);
            startup.handOff();
            calls.add('worker');
          },
          stop: () async => calls.add('stop'),
        );
        expect(calls, ['start', 'prepare', 'check', 'worker']);
        expect(startup.holdingService, isFalse);
        expect(await startup.canContinue(AppLifecycleState.paused), isFalse);
      },
    );

    test('a hidden app never starts a new download service', () async {
      final startup = AndroidDownloadPreparation(isRunning: () async => true);
      await startup.run(
        lifecycle: AppLifecycleState.paused,
        start: () async => fail('started a service'),
        prepare: () async => fail('started preparation'),
        stop: () async => fail('stopped an unrelated service'),
      );
    });

    test('a lost service cannot start a background worker', () async {
      final startup = AndroidDownloadPreparation(isRunning: () async => false);
      var stops = 0;
      await startup.run(
        lifecycle: AppLifecycleState.resumed,
        start: () async {},
        prepare: () async {
          expect(
            await startup.canContinue(AppLifecycleState.inactive),
            isFalse,
          );
          expect(await startup.canContinue(AppLifecycleState.paused), isFalse);
          expect(
            await startup.canContinue(AppLifecycleState.detached),
            isFalse,
          );
        },
        stop: () async {
          stops++;
        },
      );
      expect(stops, 1);
    });

    test('failed storage checks release the preparation service', () async {
      final startup = AndroidDownloadPreparation(isRunning: () async => true);
      var stops = 0;
      await expectLater(
        startup.run(
          lifecycle: AppLifecycleState.resumed,
          start: () async {},
          prepare: () async => throw StateError('storage unavailable'),
          stop: () async {
            stops++;
          },
        ),
        throwsStateError,
      );
      expect(stops, 1);
      expect(startup.holdingService, isFalse);
    });

    test('allows service launch only while the app is resumed', () {
      expect(
        canStartForegroundDownloadForLifecycle(AppLifecycleState.resumed),
        isTrue,
      );
      expect(
        canStartForegroundDownloadForLifecycle(AppLifecycleState.inactive),
        isFalse,
      );
      expect(
        canStartForegroundDownloadForLifecycle(AppLifecycleState.paused),
        isFalse,
      );
      expect(canStartForegroundDownloadForLifecycle(null), isFalse);
    });

    test('recognizes the typed platform denial', () {
      expect(
        isForegroundServiceStartNotAllowed(
          PlatformException(code: foregroundServiceStartNotAllowedCode),
        ),
        isTrue,
      );
      expect(
        isForegroundServiceStartNotAllowed(PlatformException(code: 'ERROR')),
        isFalse,
      );
    });
  });

  group('native download handoff', () {
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    const backend = MethodChannel('com.zarz.mornye/backend');
    const requests = [
      {'item_id': 'track'},
    ];
    late Directory payloads;

    setUp(() async {
      final temp = await Directory.systemTemp.createTemp('queue-handoff-');
      addTearDown(() => temp.delete(recursive: true));
      payloads = Directory('${temp.path}/native_worker_payloads');
      messenger.setMockMethodCallHandler(paths, (_) async => temp.path);
    });
    tearDown(() {
      messenger.setMockMethodCallHandler(paths, null);
      messenger.setMockMethodCallHandler(backend, null);
    });

    test(
      'cancelling during payload writes never submits or leaks files',
      () async {
        final commands = <String>[];
        messenger.setMockMethodCallHandler(backend, (call) async {
          commands.add(call.method);
          return null;
        });
        final started = await PlatformBridge.startNativeDownloadWorker(
          requests: requests,
          shouldStart: () {
            expect(payloads.listSync(), hasLength(2));
            return false;
          },
        );
        expect(started, isFalse);
        expect(payloads.listSync(), isEmpty);
        final appended =
            await PlatformBridge.appendNativeDownloadWorkerRequests(
              runId: 'run',
              requests: requests,
              shouldAppend: () {
                expect(payloads.listSync(), hasLength(1));
                return false;
              },
            );
        expect(appended, isFalse);
        expect(commands, isEmpty);
        expect(payloads.listSync(), isEmpty);
      },
    );

    test(
      'only a successful handoff gives Android ownership of files',
      () async {
        final commands = <String>[];
        messenger.setMockMethodCallHandler(backend, (call) async {
          commands.add(call.method);
          if (call.method == 'appendNativeDownloadWorkerRequests') {
            throw PlatformException(code: 'service_stopped');
          }
          return null;
        });
        expect(
          await PlatformBridge.startNativeDownloadWorker(
            requests: requests,
            shouldStart: () => true,
          ),
          isTrue,
        );
        expect(payloads.listSync(), hasLength(2));
        await expectLater(
          PlatformBridge.appendNativeDownloadWorkerRequests(
            runId: 'run',
            requests: requests,
            shouldAppend: () => true,
          ),
          throwsA(isA<PlatformException>()),
        );
        expect(commands, [
          'startNativeDownloadWorker',
          'appendNativeDownloadWorkerRequests',
        ]);
        expect(payloads.listSync(), hasLength(2));
      },
    );
  });

  group('native worker stop recovery', () {
    test('requeues every in-flight snapshot state after the worker stops', () {
      for (final status in const ['preparing', 'downloading', 'finalizing']) {
        expect(
          nativeWorkerStatusAfterSnapshotStop(
            workerRunning: false,
            status: status,
          ),
          'queued',
        );
      }
    });

    test('preserves terminal states and live worker progress', () {
      expect(
        nativeWorkerStatusAfterSnapshotStop(
          workerRunning: false,
          status: 'completed',
        ),
        'completed',
      );
      expect(
        nativeWorkerStatusAfterSnapshotStop(
          workerRunning: false,
          status: 'failed',
        ),
        'failed',
      );
      expect(
        nativeWorkerStatusAfterSnapshotStop(
          workerRunning: true,
          status: 'downloading',
        ),
        'downloading',
      );
    });
  });
}
