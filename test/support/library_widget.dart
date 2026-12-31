import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/download_item.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/sqlite_helpers.dart'
    show debugReturnFreePagesLater, ensureAppDatabaseFactory;
import 'package:mornye/utils/desktop_platform.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

/// Empty pages leave the in-memory history visible. Paging tests supply
/// only the queries they need. No plugin writes to the user's library.
void setUpLibraryWidget({
  Map<String, Object?>? Function(String sql, List<Object?> args)? query,
}) {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  setUpAll(() {
    // Let Windows and Linux install FFI before substituting the test plugin.
    debugDesktopPlatformOverride = true;
    ensureAppDatabaseFactory();
    debugDesktopPlatformOverride = null;
    debugReturnFreePagesLater = false;
    root = Directory.systemTemp.createTempSync('library-widget-');
    addTearDown(() => root.deleteSync(recursive: true));
  });
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    final previousFactory = databaseFactoryOrNull;
    databaseFactory = databaseFactorySqflitePlugin;
    addTearDown(() => databaseFactory = previousFactory);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    messenger.setMockMethodCallHandler(paths, (_) async => root.path);
    addTearDown(() => messenger.setMockMethodCallHandler(paths, null));
    const sqlite = MethodChannel('com.tekartik.sqflite');
    final versions = <int, int>{};
    messenger.setMockMethodCallHandler(sqlite, (call) async {
      final args = (call.arguments as Map?) ?? {};
      if (call.method == 'openDatabase') {
        final id = versions.length + 1;
        versions[id] = (args['path'] as String).endsWith('history.db')
            ? HistoryDatabase.schemaVersion
            : LibraryDatabase.schemaVersion;
        return {'id': id};
      }
      final sql = args['sql'] as String? ?? '';
      if (call.method == 'execute' && sql.contains('CREATE VIRTUAL TABLE')) {
        throw PlatformException(code: 'sqlite_error', message: 'no fts5');
      }
      if (call.method != 'query') return null;
      if (sql.toLowerCase().contains('pragma user_version')) {
        return {
          'columns': ['user_version'],
          'rows': [
            [versions[args['id']]],
          ],
        };
      }
      return query?.call(
            sql,
            args['arguments'] as List<Object?>? ?? const [],
          ) ??
          {'columns': <String>[], 'rows': <List<Object?>>[]};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(sqlite, null));
  });
  tearDown(() => debugDesktopPlatformOverride = null);
}

List<Override> librarySources({
  LocalLibraryState? local,
  LibraryCollectionsNotifier Function()? collections,
}) => [
  localLibraryProvider.overrideWithBuild(
    (ref, notifier) => local ?? LocalLibraryState(),
  ),
  if (collections != null)
    libraryCollectionsProvider.overrideWith(collections)
  else
    libraryCollectionsProvider.overrideWithBuild(
      (ref, notifier) => LibraryCollectionsState(isLoaded: true),
    ),
  downloadQueueProvider.overrideWithBuild(
    (ref, notifier) => DownloadQueueState(),
  ),
];

DownloadItem completedLibraryDownload() => DownloadItem(
  id: 'completed',
  track: const Track(
    id: 'song',
    name: 'Song',
    artistName: 'Artist',
    albumName: 'Album',
    duration: 1000,
  ),
  service: 'example-provider',
  status: DownloadStatus.completed,
  createdAt: DateTime(2026),
);
