import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/music_player_service.dart';
import 'package:mornye/services/track_file_resolver.dart';
import 'package:path/path.dart' as p;

import 'support/android_storage.dart';
import 'support/fixed_settings.dart';

class _Library extends Fake implements LibraryDatabase {
  /// Scanned files by track name.
  final Map<String, String> paths = {};
  int lookups = 0;

  @override
  Future<List<Map<String, dynamic>?>> findExistingBatch(
    List<LocalLibraryBatchLookupRequest> requests,
  ) async {
    lookups++;
    return [
      for (final request in requests)
        if (paths[request.trackName] case final path?)
          {'filePath': path}
        else
          null,
    ];
  }
}

class _HistoryDatabase extends Fake implements HistoryDatabase {
  final Map<String, String> paths = {};
  final List<List<String>> deletes = [];
  bool failDelete = false;

  @override
  Future<Map<String, dynamic>?> getById(String id) async => null;

  @override
  Future<Map<String, dynamic>?> findByFilePath(String path) async => null;

  @override
  Future<List<Map<String, dynamic>?>> findExistingTracks(
    List<HistoryLookupRequest> requests,
  ) async => [
    for (final request in requests)
      {'id': request.spotifyId, 'filePath': paths[request.spotifyId]},
  ];

  @override
  Future<int> deleteByIds(List<String> ids) async {
    deletes.add(List.of(ids));
    if (failDelete) throw StateError('write failed');
    var deleted = 0;
    for (final id in ids) {
      if (paths.remove(id) != null) deleted++;
    }
    return deleted;
  }
}

class _History extends DownloadHistoryNotifier {
  _History(this.database) : super(database: database);
  final _HistoryDatabase database;

  @override
  DownloadHistoryState build() {
    final items = [
      for (final entry in database.paths.entries)
        DownloadHistoryItem(
          id: entry.key,
          trackName: 'Track ${entry.key}',
          artistName: 'Artist',
          albumName: 'Album',
          filePath: entry.value,
          service: 'example',
          downloadedAt: DateTime(2026),
        ),
    ];
    return DownloadHistoryState(
      items: items,
      lookupItems: items,
      totalCount: items.length,
    );
  }
}

/// Keeps the song it was asked to start and the loader of its queue.
class _Handler extends Fake implements MusicPlayerHandler {
  String? started;
  PlaybackQueueLoader? load;

  @override
  Future<void> playWithQueue(
    PlayableMedia song,
    PlaybackQueueLoader load,
  ) async {
    started = song.source;
    this.load = load;
  }
}

class _Player extends MusicPlayerController {
  _Player(this.handler);

  final MusicPlayerHandler handler;

  @override
  Future<MusicPlayerHandler?> ensureInitialized() async => handler;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.zarz.mornye/backend');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  List<Track> tracks(int count) => [
    for (var index = 0; index < count; index++)
      Track(
        id: '$index',
        name: 'Track $index',
        artistName: 'Artist',
        albumName: 'Album',
        duration: 180,
      ),
  ];

  test(
    'a moved download is resolved before it can be removed as an orphan',
    () async {
      final database = _HistoryDatabase()..paths['0'] = 'content://old/song';
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => jsonEncode({'content://old/song': 'missing'}),
      );
      final result = await resolveTrackFiles(
        tracks(1),
        library: _Library(),
        history: database,
        includeLocal: false,
        recoverDownload: (source, id) async {
          expect(source, 'content://old/song');
          expect(id, '0');
          return 'content://new/song';
        },
      );
      expect(result.paths, ['content://new/song']);
      expect(result.missingHistoryIds, isEmpty);
    },
  );

  test(
    'recovery access errors retain the download for a later retry',
    () async {
      final database = _HistoryDatabase()..paths['0'] = 'content://old/song';
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => jsonEncode({'content://old/song': 'missing'}),
      );
      final result = await resolveTrackFiles(
        tracks(1),
        library: _Library(),
        history: database,
        includeLocal: false,
        recoverDownload: (_, _) => throw StateError('Folder access denied'),
      );
      expect(result.paths, [null]);
      expect(result.missingHistoryIds, isEmpty);
    },
  );

  ProviderContainer containerFor(
    _HistoryDatabase history, {
    _Library? library,
    bool localLibrary = false,
    MusicPlayerHandler? handler,
  }) {
    final container = ProviderContainer(
      overrides: [
        playbackProvider.overrideWith(
          () => PlaybackController(
            library: library ?? _Library(),
            history: history,
          ),
        ),
        if (handler != null)
          musicPlayerControllerProvider.overrideWithValue(_Player(handler)),
        downloadHistoryProvider.overrideWith(() => _History(history)),
        settingsProvider.overrideWith(
          () => FixedSettingsNotifier(
            AppSettings(localLibraryEnabled: localLibrary),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('scanned files play only while Local Library is on', () async {
    final library = _Library()..paths['Track 0'] = 'content://library/0';
    final database = _HistoryDatabase()..paths['1'] = 'content://downloads/1';
    messenger.setMockMethodCallHandler(channel, (call) async {
      final uris = List<String>.from(
        jsonDecode((call.arguments as Map)['uris_json'] as String) as List,
      );
      return jsonEncode({for (final uri in uris) uri: 'found'});
    });
    for (final enabled in [false, true]) {
      final paths = await containerFor(
        database,
        library: library,
        localLibrary: enabled,
      ).read(playbackProvider.notifier).resolveTrackFilePaths(tracks(2));
      expect(paths, [
        enabled ? 'content://library/0' : null,
        'content://downloads/1',
      ]);
    }
  });

  test('a long list checks one file before its first song', () async {
    final database = _HistoryDatabase();
    for (var index = 0; index < 2000; index++) {
      database.paths['$index'] = 'content://music/$index';
    }
    final batches = <int>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      final uris = List<String>.from(
        jsonDecode((call.arguments as Map)['uris_json'] as String) as List,
      );
      batches.add(uris.length);
      return jsonEncode({for (final uri in uris) uri: 'found'});
    });
    final handler = _Handler();
    final container = containerFor(database, handler: handler);
    await container
        .read(playbackProvider.notifier)
        .playTrackList(tracks(2000), startIndex: 1500);
    expect(handler.started, 'content://music/1500');
    expect(batches, [1]);

    final queue = (await handler.load!(Completer<void>().future))!;
    expect(queue.items, hasLength(2000));
    expect(queue.index, 1500);
    expect(queue.items[queue.index].source, handler.started);
    expect(queue.items.map((song) => song.source), database.paths.values);
    expect(batches.reduce((a, b) => a + b), 2000);
  });

  test('replacing a long playlist stops looking up the rest', () async {
    final database = _HistoryDatabase();
    for (var i = 0; i < 2000; i++) {
      database.paths['$i'] = 'content://music/$i';
    }
    final cancelled = Completer<void>();
    var batches = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      final uris =
          jsonDecode((call.arguments as Map)['uris_json'] as String) as List;
      if (++batches == 2) cancelled.complete();
      return jsonEncode({for (final uri in uris) uri: 'found'});
    });
    final handler = _Handler();
    final container = containerFor(database, handler: handler);
    await container.read(playbackProvider.notifier).playTrackList(tracks(2000));
    final queue = await handler.load!(cancelled.future);
    expect(batches, 2);
    expect(queue, isNull);
    expect(database.deletes, isEmpty);
  });

  test(
    'playlist lookup keeps disconnected storage and skips empty paths',
    () async {
      final unplugged = p.join(
        p.rootPrefix(Directory.systemTemp.path),
        'mornye-unplugged-$pid',
        'song.flac',
      );
      final database = _HistoryDatabase()
        ..paths.addAll({
          '0': unplugged,
          '1': '',
          '2': 'network://share/song.flac',
        });
      final result = await resolveTrackFiles(
        tracks(3),
        library: _Library(),
        history: database,
        includeLocal: false,
        recoverDownload: (_, _) async => null,
      );
      expect(result.paths, [null, null, 'network://share/song.flac']);
      expect(result.missingHistoryIds, isEmpty);
    },
  );

  for (final granted in [false, true]) {
    test('playing a list ${granted ? 'with' : 'without'} media access removes '
        'only downloads that are surely gone', () async {
      setMediaAccess(granted: granted);
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => jsonEncode({
          'content://music/gone': 'missing',
          'content://music/revoked': 'unknown',
        }),
      );
      final database = _HistoryDatabase()
        ..paths.addAll({
          '0': '/storage/emulated/0/Music/song.flac',
          '1': '/storage/emulated/0/Android/data/app/files/song.flac',
          '2': '/data/user/0/app/files/song.flac',
          '3': 'content://music/gone',
          '4': 'content://music/revoked',
        });
      final container = containerFor(database);
      await IOOverrides.runWithIOOverrides(
        () => container
            .read(playbackProvider.notifier)
            .resolveTrackFilePaths(tracks(5)),
        AndroidStorage(),
      );
      final kept = [if (!granted) '0', '4'];
      expect(database.paths.keys, kept);
      expect(
        container.read(downloadHistoryProvider).items.map((item) => item.id),
        kept,
      );
    });
  }

  test(
    'a playlist cover prefers the first song and skips an unused scan',
    () async {
      final database = _HistoryDatabase()
        ..paths['0'] = 'content://music/download';
      final library = _Library()..paths['Track 0'] = 'content://music/scanned';
      Future<String?> cover() =>
          firstTrackSongFile(tracks(2), library: library, history: database);
      expect(await cover(), 'content://music/download');
      expect(library.lookups, 0);
      database.paths
        ..remove('0')
        ..['1'] = 'content://music/second';
      expect(await cover(), 'content://music/scanned');
      expect(library.lookups, 1);
    },
  );

  test('large SAF queues use bounded batches and deduplicate paths', () async {
    final database = _HistoryDatabase();
    for (var index = 0; index < 131; index++) {
      database.paths['$index'] = 'content://music/${index % 130}';
    }
    final batches = <List<String>>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'safExistsBatch');
      final uris = List<String>.from(
        jsonDecode((call.arguments as Map)['uris_json'] as String) as List,
      );
      batches.add(uris);
      return jsonEncode({for (final uri in uris) uri: 'found'});
    });
    final container = containerFor(database);
    final paths = await container
        .read(playbackProvider.notifier)
        .resolveTrackFilePaths(tracks(131));
    expect(paths, database.paths.values);
    expect(batches.map((batch) => batch.length), [64, 64, 2]);
    expect(database.deletes, isEmpty);
  });

  test(
    'confirmed missing rows delete once while unknown SAF rows survive',
    () async {
      final database = _HistoryDatabase()
        ..paths.addAll({
          '0': 'content://music/missing',
          '1': 'content://music/found',
          '2': 'content://music/unknown#track42#track02',
        });
      final calls = <String>[];
      final retried = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'safExists') {
          retried.add((call.arguments as Map)['uri'] as String);
          return false;
        }
        return jsonEncode({
          'content://music/missing': 'missing',
          'content://music/found': 'found',
        });
      });
      final container = containerFor(database);
      var revisions = 0;
      container.listen(
        downloadHistoryProvider.select((state) => state.loadedIndexVersion),
        (_, _) => revisions++,
      );
      final paths = await container
          .read(playbackProvider.notifier)
          .resolveTrackFilePaths(tracks(3));
      expect(paths, [null, 'content://music/found', null]);
      expect(calls, ['safExistsBatch', 'safExists']);
      expect(retried, ['content://music/unknown#track42']);
      expect(database.deletes, [
        ['0'],
      ]);
      expect(revisions, 1);
      final state = container.read(downloadHistoryProvider);
      expect(state.items.map((item) => item.id), ['1', '2']);
      expect(state.totalCount, 2);
    },
  );

  test(
    'batch deletion deduplicates IDs and a failed write keeps the snapshot',
    () async {
      final database = _HistoryDatabase()..paths['0'] = '/music/track.flac';
      final container = containerFor(database);
      final before = container.read(downloadHistoryProvider);
      database.failDelete = true;
      await container
          .read(downloadHistoryProvider.notifier)
          .removeManyFromHistory(['0', '0']);
      expect(database.deletes, [
        ['0'],
      ]);
      expect(container.read(downloadHistoryProvider), same(before));
      database.failDelete = false;
      await container
          .read(downloadHistoryProvider.notifier)
          .removeManyFromHistory(['0', '0']);
      expect(container.read(downloadHistoryProvider).items, isEmpty);
      expect(container.read(downloadHistoryProvider).loadedIndexVersion, 1);
    },
  );
}
