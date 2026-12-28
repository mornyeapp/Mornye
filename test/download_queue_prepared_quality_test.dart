import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:mornye/models/download_item.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/network_download_staging.dart';
import 'package:mornye/services/network_storage_service.dart';
import 'package:mornye/utils/logger.dart';

class _Dav {
  late HttpServer server;
  final files = <String, List<int>>{};
  final folders = <String>{'/music/'};

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final path = Uri.decodeComponent(request.uri.path);
      switch (request.method) {
        case 'PROPFIND':
          if (!folders.contains(path)) {
            request.response.statusCode = 404;
            break;
          }
          request.response.statusCode = 207;
          request.response.write('<d:multistatus xmlns:d="DAV:">');
          for (final name in [...folders, ...files.keys]) {
            if (!name.startsWith(path) || name == path) continue;
            final tail = name
                .substring(path.length)
                .replaceFirst(RegExp(r'/$'), '');
            if (tail.contains('/')) continue;
            final href = Uri(path: name).toString().replaceAll('&', '&amp;');
            request.response.write(
              '<d:response><d:href>$href</d:href><d:propstat><d:prop>'
              '<d:resourcetype>${folders.contains(name) ? '<d:collection/>' : ''}</d:resourcetype>'
              '<d:getcontentlength>${files[name]?.length ?? 0}</d:getcontentlength>'
              '</d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>',
            );
          }
          request.response.write('</d:multistatus>');
        case 'MKCOL':
          request.response.statusCode = folders.add(path) ? 201 : 405;
        case 'PUT':
          files[path] = await request.fold<List<int>>(
            [],
            (buffer, chunk) => buffer..addAll(chunk),
          );
          request.response.statusCode = 201;
        case 'MOVE':
          final destination = Uri.decodeComponent(
            Uri.parse(request.headers.value('destination')!).path,
          );
          if (files.containsKey(destination)) {
            request.response.statusCode = 412;
            break;
          }
          files[destination] = files.remove(path)!;
          request.response.statusCode = 201;
        case 'DELETE':
          request.response.statusCode = files.remove(path) == null ? 404 : 204;
        case 'GET':
          final bytes = files[path];
          if (bytes == null) {
            request.response.statusCode = 404;
            break;
          }
          request.response.contentLength = bytes.length;
          request.response.add(bytes);
        default:
          request.response.statusCode = 405;
      }
      await request.response.close();
    });
  }
}

class _Settings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings(
    saveDownloadHistory: true,
    saveFolderCover: false,
    saveMotionArtworkFile: false,
  );
}

class _Queue extends DownloadQueueNotifier {
  _Queue(this.item);
  final DownloadItem item;

  @override
  DownloadQueueState build() {
    super.build();
    return const DownloadQueueState().copyWith(items: [item]);
  }
}

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;

  test(
    'resuming prepared network audio restores quality and completes upload',
    () async {
      HttpOverrides.global = null;
      final directory = await Directory.systemTemp.createTemp(
        'prepared-quality-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final dav = _Dav();
      await dav.start();
      addTearDown(() => dav.server.close(force: true));
      const folder = 'network://nas/';
      FlutterSecureStorage.setMockInitialValues({
        'network_storage_connections_v1': jsonEncode([
          NetworkConnection(
            id: 'nas',
            name: 'NAS',
            protocol: NetworkProtocol.webdav,
            address: 'http://127.0.0.1:${dav.server.port}/music/',
          ).toJson(),
        ]),
      });
      SharedPreferences.setMockInitialValues({
        'app_state_migrated_queue_to_sqlite_v1': true,
      });
      final previousFactory = databaseFactoryOrNull;
      databaseFactory = databaseFactorySqflitePlugin;
      addTearDown(() => databaseFactory = previousFactory);

      const backend = MethodChannel('com.zarz.mornye/backend');
      const sqlite = MethodChannel('com.tekartik.sqflite');
      const paths = MethodChannel('plugins.flutter.io/path_provider');
      const connectivity = MethodChannel(
        'dev.fluttercommunity.plus/connectivity_status',
      );
      const progress = MethodChannel(
        'com.zarz.mornye/download_progress_stream',
      );
      final downloads = <String>[];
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
        if (call.method == 'downloadByStrategy') {
          downloads.add(call.method);
          return {
            'success': false,
            'error': 'Prepared audio must not be downloaded again',
          };
        }
        if (call.method == 'readFileMetadata') return <String, dynamic>{};
        if (call.method == 'runNativeDataJob') {
          throw MissingPluginException();
        }
        return null;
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

      final work = await NetworkDownloadStaging.instance.workDirectory('item');
      final audio = await File(
        '${work.path}/Song.flac',
      ).writeAsBytes(List.generate(3000, (index) => index % 251));
      final expectedAudio = await audio.readAsBytes();
      await File('${work.path}/ready.json').writeAsString(
        jsonEncode({
          'localPath': audio.path,
          'folder': folder,
          'relativeDir': 'Artist/Album/',
          'quality': 'LOSSLESS',
          'track': Track(
            id: 'prepared-track',
            name: 'Prepared track',
            artistName: 'Artist',
            albumName: 'Album',
            duration: 180,
          ).toJson(),
          'externalLrcWritten': false,
          'result': {'service': 'example-provider', 'audio_codec': 'flac'},
        }),
        flush: true,
      );

      final item = DownloadItem(
        id: 'item',
        service: 'example-provider',
        track: Track(
          id: 'prepared-track',
          name: 'Prepared track',
          artistName: 'Artist',
          albumName: 'Album',
          duration: 180,
        ),
        networkDownloadFolder: folder,
        createdAt: DateTime.utc(2026),
      );
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith(_Settings.new),
          downloadQueueProvider.overrideWith(() => _Queue(item)),
        ],
      );
      addTearDown(container.dispose);
      final queue = container.read(downloadQueueProvider.notifier);
      queue.pauseQueue(persistAcrossRestarts: false);
      await queue.flushQueuePersistence();
      final finished = Completer<void>();
      DownloadItem? result;
      container.listen(downloadQueueProvider, (previous, next) {
        result = next.lookup.byItemId['item'] ?? result;
        if (previous?.isProcessing == true &&
            !next.isProcessing &&
            !finished.isCompleted) {
          finished.complete();
        }
      });

      queue.resumeQueue();
      await finished.future.timeout(const Duration(seconds: 30));
      expect(result, isNotNull);
      expect(result!.status, DownloadStatus.completed);
      expect(result!.error, isNull);
      expect(dav.files['/music/Artist/Album/Song.flac'], expectedAudio);
      expect(downloads, isEmpty);
      expect(
        LogBuffer().entries.where(
          (entry) =>
              entry.level == 'ERROR' &&
              entry.reportText.contains('has not been initialized'),
        ),
        isEmpty,
      );
      await queue.flushQueuePersistence();
    },
  );
}
