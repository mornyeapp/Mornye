import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/download_item.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/app_actions.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Settings extends SettingsNotifier {
  _Settings(this.directory);
  final String directory;

  @override
  AppSettings build() => AppSettings(downloadDirectory: directory);
}

DownloadItem _item(String id, DownloadStatus status, {String? operationSeed}) =>
    DownloadItem(
      id: id,
      operationSeed: operationSeed,
      track: Track(
        id: 'example:$id',
        name: 'Song $id',
        artistName: 'Artist',
        albumName: 'Album',
        source: 'example-provider',
        duration: 180,
      ),
      service: 'example-provider',
      createdAt: DateTime.utc(2026),
      status: status,
    );

class _Queue extends DownloadQueueNotifier {
  @override
  DownloadQueueState build() {
    super.build();
    return const DownloadQueueState().copyWith(
      isPaused: true,
      items: [
        _item('done', DownloadStatus.completed),
        _item('first', DownloadStatus.queued),
        _item('second', DownloadStatus.queued),
      ],
    );
  }
}

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channels = [
    MethodChannel('com.zarz.mornye/backend'),
    MethodChannel('com.tekartik.sqflite'),
    MethodChannel('plugins.flutter.io/path_provider'),
    MethodChannel('dev.fluttercommunity.plus/connectivity_status'),
    MethodChannel('com.zarz.mornye/download_progress_stream'),
    MethodChannel('dexterous.com/flutter/local_notifications'),
  ];
  setUpAll(AndroidFlutterLocalNotificationsPlugin.registerWith);

  test('native notification cancellation skips only its unfinished songs', () {
    final run = [
      _item('done', DownloadStatus.queued),
      _item('failed', DownloadStatus.queued),
      _item('active', DownloadStatus.queued),
      _item('saving', DownloadStatus.queued),
      _item('pending', DownloadStatus.queued),
      _item('removed', DownloadStatus.queued),
      _item('replaced', DownloadStatus.queued),
    ];
    final state = const DownloadQueueState().copyWith(
      isPaused: true,
      items: [
        _item('done', DownloadStatus.completed),
        _item('failed', DownloadStatus.failed),
        _item('active', DownloadStatus.downloading),
        _item('saving', DownloadStatus.finalizing),
        _item('pending', DownloadStatus.queued),
        _item('replaced', DownloadStatus.queued, operationSeed: 'new'),
        _item('later', DownloadStatus.queued),
      ],
    );

    final cancelled = state.withCancelledNativeRun(run);
    expect(cancelled.isPaused, isFalse);
    expect(cancelled.items.map((item) => item.status), [
      DownloadStatus.completed,
      DownloadStatus.failed,
      DownloadStatus.skipped,
      DownloadStatus.skipped,
      DownloadStatus.skipped,
      DownloadStatus.queued,
      DownloadStatus.queued,
    ]);
    expect(cancelled.queuedItems.map((item) => item.id), ['replaced', 'later']);
    expect(cancelled.withCancelledNativeRun(run), same(cancelled));
  });

  test('Cancel outside the app keeps the songs to be retried', () async {
    final directory = await Directory.systemTemp.createTemp('queue-controls-');
    addTearDown(() => directory.delete(recursive: true));
    SharedPreferences.setMockInitialValues({
      'app_state_migrated_queue_to_sqlite_v1': true,
    });
    for (final channel in channels) {
      messenger.setMockMethodCallHandler(channel, (call) async {
        return call.method.startsWith('getApplication') ? directory.path : null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    }
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith(() => _Settings(directory.path)),
        downloadQueueProvider.overrideWith(_Queue.new),
      ],
    );
    container.listen(downloadQueueProvider, (_, _) {});
    final control = AppActionService.instance.onDownloads!;

    expect(control(DownloadControl.pause), isTrue, reason: 'already paused');
    expect(control(DownloadControl.cancel), isTrue);
    final state = container.read(downloadQueueProvider);
    expect(state.isPaused, isFalse);
    expect(state.items.map((item) => item.status), [
      DownloadStatus.completed,
      DownloadStatus.skipped,
      DownloadStatus.skipped,
    ]);
    expect(control(DownloadControl.cancel), isFalse);
    expect(control(DownloadControl.resume), isFalse);

    container.dispose();
    expect(AppActionService.instance.onDownloads, isNull);
  });
}
