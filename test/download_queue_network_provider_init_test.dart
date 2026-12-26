import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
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
import 'package:mornye/utils/logger.dart';

class _Settings extends SettingsNotifier {
  _Settings(this._directory);
  final String _directory;

  @override
  AppSettings build() => AppSettings(
    downloadDirectory: _directory,
    downloadFallbackExtensionIds: const [],
    embedMetadata: false,
    saveDownloadHistory: false,
  );
}

class _Extensions extends ExtensionNotifier {
  final Completer<void> _ready = Completer<void>();
  bool _requested = false;

  @override
  ExtensionState build() => const ExtensionState();

  @override
  Future<void> ensureInitialized() async {
    _requested = true;
    await _ready.future;
    state = ExtensionState(
      isInitialized: true,
      extensions: [
        Extension.fromJson({
          'id': 'example-provider',
          'name': 'Example Provider',
          'enabled': true,
          'has_download_provider': true,
          'skip_metadata_enrichment': true,
        }),
      ],
    );
  }
}

class _Queue extends DownloadQueueNotifier {
  @override
  DownloadQueueState build() {
    super.build();
    return const DownloadQueueState().copyWith(
      items: [
        DownloadItem(
          id: 'network-item',
          track: const Track(
            id: 'extension:example:network-item',
            name: 'network-item',
            artistName: 'Artist',
            albumName: 'Album',
            duration: 180,
          ),
          service: 'example-provider',
          networkDownloadFolder: 'smb://example.test/music',
          createdAt: DateTime.utc(2026),
        ),
      ],
    );
  }
}

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;

  test(
    'a network-only queue waits for extension providers before processing',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'network-provider-init-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final previousFactory = databaseFactoryOrNull;
      databaseFactory = databaseFactorySqflitePlugin;
      addTearDown(() => databaseFactory = previousFactory);
      SharedPreferences.setMockInitialValues({
        'app_state_migrated_queue_to_sqlite_v1': true,
      });
      const backend = MethodChannel('com.zarz.mornye/backend');
      const sqlite = MethodChannel('com.tekartik.sqflite');
      const paths = MethodChannel('plugins.flutter.io/path_provider');
      const connectivity = MethodChannel(
        'dev.fluttercommunity.plus/connectivity_status',
      );
      const progress = MethodChannel(
        'com.zarz.mornye/download_progress_stream',
      );
      final attempts = <String>[];
      messenger.setMockMethodCallHandler(paths, (_) async => directory.path);
      messenger.setMockMethodCallHandler(connectivity, (_) async => null);
      messenger.setMockMethodCallHandler(progress, (_) async => null);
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
      messenger.setMockMethodCallHandler(backend, (call) async {
        if (call.method == 'resetDownloadCancel') return null;
        if (call.method != 'downloadByStrategy') return null;
        final request = jsonDecode(call.arguments as String) as Map;
        attempts.add(request['item_id'] as String);
        return {
          'success': false,
          'error': 'Fixture track unavailable',
          'error_type': 'not_found',
        };
      });
      addTearDown(() {
        for (final channel in [
          backend,
          sqlite,
          paths,
          connectivity,
          progress,
        ]) {
          messenger.setMockMethodCallHandler(channel, null);
        }
      });

      final extensions = _Extensions();
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(() => _Settings(directory.path)),
          extensionProvider.overrideWith(() => extensions),
          downloadQueueProvider.overrideWith(_Queue.new),
        ],
      );
      addTearDown(container.dispose);
      final queue = container.read(downloadQueueProvider.notifier);
      queue.pauseQueue(persistAcrossRestarts: false);
      await queue.flushQueuePersistence();
      final finished = Completer<void>();
      container.listen(downloadQueueProvider, (previous, next) {
        if (previous?.isProcessing == true &&
            !next.isProcessing &&
            !finished.isCompleted) {
          finished.complete();
        }
      });

      queue.resumeQueue();
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(extensions._requested, isTrue);
      expect(attempts, isEmpty);
      expect(
        container
            .read(downloadQueueProvider)
            .lookup
            .byItemId['network-item']!
            .status,
        DownloadStatus.queued,
      );

      extensions._ready.complete();
      await finished.future.timeout(const Duration(seconds: 10));
      expect(attempts, ['network-item']);
      expect(
        container
            .read(downloadQueueProvider)
            .lookup
            .byItemId['network-item']!
            .error,
        isNot(contains('provider is no longer available')),
      );
      expect(
        LogBuffer().entries.where(
          (entry) => entry.message.contains(
            'Download provider is no longer available',
          ),
        ),
        isEmpty,
      );
      await queue.flushQueuePersistence();
    },
  );
}
