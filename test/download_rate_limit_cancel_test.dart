import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:mornye/models/download_item.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/settings_provider.dart';

class _Settings extends SettingsNotifier {
  _Settings(this.directory, this.concurrency);
  final String directory;
  final int concurrency;

  @override
  AppSettings build() => AppSettings(
    downloadDirectory: directory,
    saveDownloadHistory: false,
    autoFallback: false,
    concurrentDownloads: concurrency,
  );
}

class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => ExtensionState(
    extensions: [
      for (final id in ['example-provider', 'other-provider'])
        Extension.fromJson({
          'id': id,
          'name': id,
          'enabled': true,
          'has_download_provider': true,
          'skip_metadata_enrichment': true,
        }),
    ],
  );

  @override
  Future<void> ensureInitialized() async {}
}

class _Queue extends DownloadQueueNotifier {
  _Queue(this.ids, this.services);
  final List<String> ids;
  final Map<String, String> services;

  @override
  DownloadQueueState build() {
    super.build();
    return const DownloadQueueState().copyWith(
      isPaused: true,
      items: [
        for (final id in ids)
          DownloadItem(
            id: id,
            track: Track(
              id: 'example:$id',
              name: id,
              artistName: 'Artist',
              albumName: 'Album',
              source: 'example-provider',
              duration: 1,
            ),
            service: services[id] ?? 'example-provider',
            createdAt: DateTime.utc(2026),
          ),
      ],
    );
  }
}

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const backend = MethodChannel('com.zarz.mornye/backend');
  const sqlite = MethodChannel('com.tekartik.sqflite');
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  const notifications = MethodChannel(
    'dexterous.com/flutter/local_notifications',
  );
  const connectivity = MethodChannel(
    'dev.fluttercommunity.plus/connectivity_status',
  );
  const progress = MethodChannel('com.zarz.mornye/download_progress_stream');
  final previousFactory = databaseFactoryOrNull;
  setUpAll(() {
    databaseFactory = databaseFactorySqflitePlugin;
    AndroidFlutterLocalNotificationsPlugin.registerWith();
  });
  tearDownAll(() => databaseFactory = previousFactory);
  late Directory directory;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('backoff-');
    addTearDown(() => directory.delete(recursive: true));
    SharedPreferences.setMockInitialValues({
      'app_state_migrated_queue_to_sqlite_v1': true,
    });
    messenger.setMockMethodCallHandler(paths, (_) async => directory.path);
    messenger.setMockMethodCallHandler(connectivity, (_) async => null);
    messenger.setMockMethodCallHandler(progress, (_) async => null);
    messenger.setMockMethodCallHandler(
      notifications,
      (call) async => call.method == 'initialize' ? true : null,
    );
    messenger.setMockMethodCallHandler(sqlite, (call) async {
      if (call.method == 'openDatabase') return {'id': 1};
      if (call.method != 'query') return null;
      final sql = (call.arguments as Map)['sql'] as String;
      return sql.toLowerCase().contains('pragma user_version')
          ? {
              'columns': ['user_version'],
              'rows': [
                [4],
              ],
            }
          : {'columns': <String>[], 'rows': <List<Object?>>[]};
    });
  });

  ProviderContainer makeContainer({
    List<String> ids = const ['song'],
    Map<String, String> services = const {},
    int concurrency = 1,
  }) {
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith(
          () => _Settings(directory.path, concurrency),
        ),
        extensionProvider.overrideWith(_Extensions.new),
        downloadQueueProvider.overrideWith(() => _Queue(ids, services)),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  tearDown(() {
    for (final channel in [
      backend,
      sqlite,
      paths,
      notifications,
      connectivity,
      progress,
    ]) {
      messenger.setMockMethodCallHandler(channel, null);
    }
  });

  test('a daily limit stops a batch with the remaining songs intact', () async {
    final attempts = <String>[];
    messenger.setMockMethodCallHandler(backend, (call) async {
      if (call.method == 'getProviderMetadata') {
        return {'album_artist': 'Artist'};
      }
      if (call.method != 'downloadByStrategy') return null;
      final request = jsonDecode(call.arguments as String) as Map;
      attempts.add(request['item_id'] as String);
      return {
        'success': false,
        'error_type': 'rate_limited',
        'error': 'Too many requests',
        'retry_after_seconds': 86400,
      };
    });
    final container = makeContainer(ids: ['one', 'two', 'three']);
    final queue = container.read(downloadQueueProvider.notifier);
    await queue.flushQueuePersistence();

    for (var run = 0; run < 2; run++) {
      final stopped = Completer<void>();
      final listener = container.listen(downloadQueueProvider, (
        previous,
        next,
      ) {
        if (previous?.isProcessing == true && !next.isProcessing) {
          stopped.complete();
        }
      });
      queue.resumeQueue();
      await stopped.future.timeout(const Duration(seconds: 3));
      listener.close();
      final state = container.read(downloadQueueProvider);
      expect(state.isPaused, isTrue);
      expect(state.items.first.status, DownloadStatus.failed);
      expect(state.queuedItems.map((item) => item.id), ['two', 'three']);
      expect(attempts, ['one']);
    }
    await queue.flushQueuePersistence();
  });

  test('a free slot skips a provider already waiting to retry', () async {
    final attempts = <String>[];
    final waiting = Completer<void>();
    final otherStarted = Completer<void>();
    final stopped = Completer<void>();
    messenger.setMockMethodCallHandler(backend, (call) async {
      if (call.method == 'getProviderMetadata') {
        return {'album_artist': 'Artist'};
      }
      if (call.method != 'downloadByStrategy') return null;
      final request = jsonDecode(call.arguments as String) as Map;
      final id = request['item_id'] as String;
      attempts.add(id);
      if (id == 'one') {
        return {
          'success': false,
          'error_type': 'rate_limit',
          'error': 'Busy retry-after: 300',
        };
      }
      if (id == 'two') await waiting.future;
      if (id == 'other') otherStarted.complete();
      return {'success': false, 'error_type': 'not_found', 'error': 'Missing'};
    });
    final container = makeContainer(
      ids: ['one', 'two', 'three', 'other'],
      services: {'other': 'other-provider'},
      concurrency: 2,
    );
    final queue = container.read(downloadQueueProvider.notifier);
    await queue.flushQueuePersistence();
    container.listen(downloadQueueProvider, (previous, next) {
      if (!waiting.isCompleted &&
          next.items.firstOrNull?.errorType == DownloadErrorType.rateLimit) {
        waiting.complete();
      }
      if (previous?.isProcessing == true && !next.isProcessing) {
        stopped.complete();
      }
    });
    queue.resumeQueue();
    await otherStarted.future.timeout(const Duration(seconds: 3));
    final beforeDismiss = attempts.toList();
    queue.dismissItem('one');
    await stopped.future.timeout(const Duration(seconds: 3));
    await queue.flushQueuePersistence();
    expect(beforeDismiss, unorderedEquals(['one', 'two', 'other']));
    expect(attempts.last, 'three');
  });

  test(
    'retries transient gateway rate limit and provider failures automatically',
    () async {
      final directory = await Directory.systemTemp.createTemp('backoff-');
      addTearDown(() => directory.delete(recursive: true));
      SharedPreferences.setMockInitialValues({
        'app_state_migrated_queue_to_sqlite_v1': true,
      });
      messenger.setMockMethodCallHandler(paths, (_) async => directory.path);
      messenger.setMockMethodCallHandler(connectivity, (_) async => null);
      messenger.setMockMethodCallHandler(progress, (_) async => null);
      messenger.setMockMethodCallHandler(
        notifications,
        (call) async => call.method == 'initialize' ? true : null,
      );
      messenger.setMockMethodCallHandler(sqlite, (call) async {
        if (call.method == 'openDatabase') return {'id': 1};
        if (call.method != 'query') return null;
        final sql = (call.arguments as Map)['sql'] as String;
        return sql.toLowerCase().contains('pragma user_version')
            ? {
                'columns': ['user_version'],
                'rows': [
                  [4],
                ],
              }
            : {'columns': <String>[], 'rows': <List<Object?>>[]};
      });
      var attempts = 0;
      messenger.setMockMethodCallHandler(backend, (call) async {
        if (call.method == 'getProviderMetadata') {
          return {'album_artist': 'Artist'};
        }
        if (call.method != 'downloadByStrategy') return null;
        attempts++;
        if (attempts == 1) {
          return {
            'success': false,
            'error_type': 'rate_limited',
            'error':
                'Download rate limit reached, retry shortly retry-after: 1',
          };
        }
        if (attempts == 2) {
          return {
            'success': false,
            'error_type': 'unknown',
            'error':
                'All providers failed. deezer reported Provider temporarily unavailable retry-after: 1',
          };
        }
        return {
          'success': false,
          'error_type': 'not_found',
          'error': 'Fresh attempt reached provider',
        };
      });
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(() => _Settings(directory.path, 1)),
          extensionProvider.overrideWith(_Extensions.new),
          downloadQueueProvider.overrideWith(
            () => _Queue(const ['song'], const {}),
          ),
        ],
      );
      addTearDown(container.dispose);
      final queue = container.read(downloadQueueProvider.notifier);
      await queue.flushQueuePersistence();
      final settled = Completer<void>();
      container.listen(downloadQueueProvider, (previous, next) {
        final item = next.items.firstOrNull;
        if (item?.errorType == DownloadErrorType.notFound &&
            !next.isProcessing &&
            !settled.isCompleted) {
          settled.complete();
        }
      });
      queue.resumeQueue();
      await settled.future.timeout(const Duration(seconds: 25));
      expect(attempts, 3);
      await queue.flushQueuePersistence();
    },
    timeout: const Timeout(Duration(seconds: 40)),
  );

  for (final synchronous in [true, false]) {
    for (final action in ['retry', 'retryAll', 'pause', 'dismiss', 'clear']) {
      test(
        '$action releases 300s backoff (synchronous: $synchronous)',
        () async {
          var attempts = 0;
          var resets = 0;
          messenger.setMockMethodCallHandler(backend, (call) async {
            if (call.method == 'getProviderMetadata') {
              return {'album_artist': 'Artist'};
            }
            if (call.method == 'resetDownloadCancel' ||
                call.method == 'resetDownloadCancels') {
              resets++;
            }
            if (call.method != 'downloadByStrategy') return null;
            final request = jsonDecode(call.arguments as String) as Map;
            expect(request['item_id'], 'song');
            attempts++;
            return attempts == 1
                ? {
                    'success': false,
                    'error_type': 'rate_limit',
                    'error': 'Busy retry-after: 300',
                  }
                : {
                    'success': false,
                    'error_type': 'not_found',
                    'error': 'Fresh attempt reached provider',
                  };
          });
          final container = makeContainer();
          final queue = container.read(downloadQueueProvider.notifier);
          await queue.flushQueuePersistence();
          final acted = Completer<void>();
          final settled = Completer<void>();
          var interrupted = false;
          Future<void>? retried;
          void interrupt() {
            switch (action) {
              case 'retry':
              case 'retryAll':
                queue.cancelItem('song');
                retried = action == 'retry'
                    ? queue.retryItem('song')
                    : queue.retryAllFailed();
              case 'pause':
                queue.pauseQueue(persistAcrossRestarts: false);
                queue.resumeQueue();
              case 'dismiss':
                queue.dismissItem('song');
              case 'clear':
                queue.clearAll();
            }
            acted.complete();
          }

          container.listen(downloadQueueProvider, (previous, next) {
            final item = next.items.firstOrNull;
            if (!interrupted &&
                item?.errorType == DownloadErrorType.rateLimit) {
              interrupted = true;
              if (synchronous) {
                interrupt();
              } else {
                scheduleMicrotask(interrupt);
              }
            }
            if (interrupted &&
                previous?.isProcessing == true &&
                !next.isProcessing &&
                (next.items.isEmpty ||
                    item?.errorType == DownloadErrorType.notFound) &&
                !settled.isCompleted) {
              settled.complete();
            }
          });
          queue.resumeQueue();
          await acted.future.timeout(const Duration(seconds: 3));
          await settled.future.timeout(const Duration(seconds: 3));
          if (retried != null) await retried;
          expect(attempts, action == 'dismiss' || action == 'clear' ? 1 : 2);
          expect(resets, action == 'dismiss' || action == 'clear' ? 0 : 1);
          await queue.flushQueuePersistence();
        },
      );
    }
  }

  test(
    'does not retry local filesystem unavailable errors as rate limits',
    () async {
      final directory = await Directory.systemTemp.createTemp('backoff-');
      addTearDown(() => directory.delete(recursive: true));
      SharedPreferences.setMockInitialValues({
        'app_state_migrated_queue_to_sqlite_v1': true,
      });
      messenger.setMockMethodCallHandler(paths, (_) async => directory.path);
      messenger.setMockMethodCallHandler(connectivity, (_) async => null);
      messenger.setMockMethodCallHandler(progress, (_) async => null);
      messenger.setMockMethodCallHandler(
        notifications,
        (call) async => call.method == 'initialize' ? true : null,
      );
      messenger.setMockMethodCallHandler(sqlite, (call) async {
        if (call.method == 'openDatabase') return {'id': 1};
        if (call.method != 'query') return null;
        final sql = (call.arguments as Map)['sql'] as String;
        return sql.toLowerCase().contains('pragma user_version')
            ? {
                'columns': ['user_version'],
                'rows': [
                  [4],
                ],
              }
            : {'columns': <String>[], 'rows': <List<Object?>>[]};
      });
      var attempts = 0;
      messenger.setMockMethodCallHandler(backend, (call) async {
        if (call.method == 'getProviderMetadata') {
          return {'album_artist': 'Artist'};
        }
        if (call.method != 'downloadByStrategy') return null;
        attempts++;
        throw FileSystemException(
          'Resource temporarily unavailable',
          '${directory.path}/song.m4a',
        );
      });
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(() => _Settings(directory.path, 1)),
          extensionProvider.overrideWith(_Extensions.new),
          downloadQueueProvider.overrideWith(
            () => _Queue(const ['song'], const {}),
          ),
        ],
      );
      addTearDown(container.dispose);
      final queue = container.read(downloadQueueProvider.notifier);
      await queue.flushQueuePersistence();
      final settled = Completer<void>();
      container.listen(downloadQueueProvider, (previous, next) {
        final item = next.items.firstOrNull;
        if (item?.errorType == DownloadErrorType.unknown &&
            !next.isProcessing &&
            !settled.isCompleted) {
          settled.complete();
        }
      });
      queue.resumeQueue();
      await settled.future.timeout(const Duration(seconds: 10));
      expect(attempts, 1);
      final item = container.read(downloadQueueProvider).items.first;
      expect(item.errorType, DownloadErrorType.unknown);
      expect(item.error, isNot(contains('Rate limited')));
      await queue.flushQueuePersistence();
    },
  );
}
