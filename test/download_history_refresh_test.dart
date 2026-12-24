import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/services/history_database.dart';

/// Rows newest first, as `getAll` orders them.
class _StoredHistory implements HistoryDatabase {
  final rows = <DownloadHistoryItem>[];
  int migrationReads = 0;
  int pageReads = 0;
  int maintenanceReads = 0;
  Completer<void>? gate;

  @override
  Future<bool> migrateFromSharedPreferences() async {
    migrationReads++;
    return false;
  }

  @override
  Future<int> getCount() async => rows.length;

  @override
  Future<List<Map<String, dynamic>>> getAll({int? limit, int? offset}) async {
    pageReads++;
    final page = rows
        .take(limit ?? rows.length)
        .map((item) => item.toJson())
        .toList();
    await gate?.future;
    return page;
  }

  @override
  Future<Map<String, dynamic>?> getById(String id) async => null;

  @override
  Future<Map<String, dynamic>?> findByFilePath(String filePath) async => null;

  @override
  Future<Map<String, dynamic>?> findByPhysicalFilePath(String filePath) async {
    for (final row in rows) {
      if (row.filePath == filePath) return row.toJson();
    }
    return null;
  }

  @override
  Future<Map<String, dynamic>?> findOfflineCopy(String origin) async {
    for (final row in rows) {
      if (row.originFilePath == origin) return row.toJson();
    }
    return null;
  }

  @override
  Future<void> upsert(Map<String, dynamic> json) async {
    final item = DownloadHistoryItem.fromJson(json);
    rows
      ..removeWhere((row) => row.id == item.id)
      ..insert(0, item);
  }

  @override
  Future<List<Map<String, dynamic>>> getEntriesWithPathsPage({
    required int limit,
    int offset = 0,
  }) async {
    maintenanceReads++;
    return const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _History extends DownloadHistoryNotifier {
  _History(HistoryDatabase database) : super(database: database);

  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

class _EmptyCollections extends LibraryCollectionsNotifier {
  @override
  LibraryCollectionsState build() => LibraryCollectionsState(isLoaded: true);
}

DownloadHistoryItem _item(int index, {String quality = 'FLAC'}) =>
    DownloadHistoryItem(
      id: 'item-$index',
      spotifyId: 'track-$index',
      trackName: 'Song $index',
      artistName: 'Example artist',
      albumName: 'Example album',
      filePath: '/music/song-$index.flac',
      service: 'example-provider',
      quality: quality,
      downloadedAt: DateTime.utc(2026, 1, 1).add(Duration(minutes: index)),
    );

Future<
  ({
    ProviderContainer container,
    DownloadHistoryNotifier notifier,
    List<DownloadHistoryState> published,
  })
>
_loadedHistory(_StoredHistory db) async {
  final container = ProviderContainer(
    overrides: [
      downloadHistoryProvider.overrideWith(() => _History(db)),
      libraryCollectionsProvider.overrideWith(_EmptyCollections.new),
    ],
  );
  addTearDown(container.dispose);
  final notifier = container.read(downloadHistoryProvider.notifier);
  await notifier.reloadFromStorage();
  final published = <DownloadHistoryState>[];
  final subscription = container.listen(
    downloadHistoryProvider,
    (_, next) => published.add(next),
  );
  addTearDown(subscription.close);
  return (container: container, notifier: notifier, published: published);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  for (final converted in [false, true]) {
    final scenario = converted
        ? 'equivalent paths still update one stored file record'
        : 'same track metadata does not merge files from different albums';
    test(scenario, () async {
      final original = _item(
        1,
      ).copyWith(filePath: '/music/Album/Song.flac', isrc: 'SAMEISRC');
      final incoming = _item(2).copyWith(
        trackName: original.trackName,
        spotifyId: original.spotifyId,
        isrc: original.isrc,
        albumName: converted ? original.albumName : 'Other album',
        filePath: converted
            ? '/music/Album/Song.opus'
            : '/music/Other/Song.flac',
      );
      final db = _StoredHistory()..rows.add(original);
      final history = await _loadedHistory(db);
      await history.notifier.addToHistory(incoming);
      final state = history.container.read(downloadHistoryProvider);
      final ids = [if (!converted) incoming.id, original.id];
      expect(db.rows.map((item) => item.id), ids);
      expect(state.items.map((item) => item.id), ids);
      expect(state.getByFilePath(incoming.filePath)?.id, ids.first);
      expect(db.rows.first.filePath, incoming.filePath);
      expect(state.totalCount, ids.length);
    });
  }

  test(
    'reusing an existing file preserves its edition on both completion paths',
    () async {
      final standard = _item(
        1,
      ).copyWith(bitDepth: 24, coverUrl: 'https://example.test/standard.jpg');
      final deluxe = _item(2).copyWith(
        trackName: standard.trackName,
        spotifyId: standard.spotifyId,
        albumName: 'Example album (Deluxe)',
        filePath: standard.filePath,
        bitDepth: 16,
        coverUrl: 'https://example.test/deluxe.jpg',
      );
      final db = _StoredHistory()..rows.add(standard);
      final history = await _loadedHistory(db);
      await history.notifier.addToHistory(deluxe, existingFile: true);
      await history.notifier.adoptNativeHistoryItem(deluxe, existingFile: true);
      expect(db.rows.single.toJson(), standard.toJson());
      final separate = deluxe.copyWith(filePath: '/music/deluxe/song-1.flac');
      await history.notifier.addToHistory(separate, existingFile: true);
      expect(db.rows.map((item) => item.albumName), [
        separate.albumName,
        standard.albumName,
      ]);
      expect(db.rows.map((item) => item.bitDepth), [16, 24]);
    },
  );

  test(
    'concurrent offline saves keep one row and retain its identity after a missing copy',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'history-offline-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final first = await File(
        '${directory.path}/first.flac',
      ).writeAsBytes([1]);
      final second = await File(
        '${directory.path}/second.flac',
      ).writeAsBytes([2]);
      final db = _StoredHistory();
      final loaded = await _loadedHistory(db);
      final a = _item(
        1,
      ).copyWith(filePath: first.path, originFilePath: 'network://nas/a.flac');
      final b = _item(
        2,
      ).copyWith(filePath: second.path, originFilePath: 'network://nas/a.flac');
      final firstSave = loaded.notifier.saveOfflineCopy(a);
      final secondSave = loaded.notifier.saveOfflineCopy(b);
      await firstSave;
      await expectLater(secondSave, throwsA(isA<OfflineCopyAlreadySaved>()));
      expect(db.rows, hasLength(1));
      expect(db.rows.single.filePath, first.path);
      await first.delete();
      await loaded.notifier.saveOfflineCopy(b);
      expect(db.rows, hasLength(1));
      expect(db.rows.single.id, a.id);
      expect(db.rows.single.filePath, second.path);
    },
  );

  test('disposed startup skips the deferred history load', () async {
    final db = _StoredHistory();
    final container = ProviderContainer(
      overrides: [
        downloadHistoryProvider.overrideWith(
          () => DownloadHistoryNotifier(database: db),
        ),
      ],
    );
    container.read(downloadHistoryProvider);
    container.dispose();

    await Future<void>.delayed(Duration.zero);

    expect(db.migrationReads, 0);
    expect(db.pageReads, 0);
  });

  testWidgets('disposal cancels pending startup history maintenance', (
    tester,
  ) async {
    final db = _StoredHistory()..rows.add(_item(1));
    final container = ProviderContainer(
      overrides: [
        downloadHistoryProvider.overrideWith(
          () => DownloadHistoryNotifier(database: db),
        ),
      ],
    );
    container.read(downloadHistoryProvider);
    await tester.pump();
    expect(db.pageReads, 1);
    container.dispose();

    await tester.pump(const Duration(seconds: 5));

    expect(db.maintenanceReads, 0);
  });

  test('an unchanged refresh notifies nobody and keeps the revision', () async {
    final db = _StoredHistory()
      ..rows.addAll([for (var i = 3; i > 0; i--) _item(i)]);
    final history = await _loadedHistory(db);
    final loaded = history.container.read(downloadHistoryProvider);
    expect(loaded.loadedIndexVersion, 1);
    expect(loaded.items.map((item) => item.id), ['item-3', 'item-2', 'item-1']);

    for (var i = 0; i < 5; i++) {
      await history.notifier.refreshFromStorage();
    }

    expect(db.pageReads, 6);
    expect(history.published, isEmpty);
    expect(
      identical(history.container.read(downloadHistoryProvider), loaded),
      isTrue,
    );
  });

  test('a refresh publishes every real change once', () async {
    final db = _StoredHistory()
      ..rows.addAll([for (var i = 101; i > 0; i--) _item(i)]);
    final history = await _loadedHistory(db);
    int revision() =>
        history.container.read(downloadHistoryProvider).loadedIndexVersion;
    expect(revision(), 1);
    expect(
      history.container.read(downloadHistoryProvider).items,
      hasLength(100),
    );

    // A native download that finished while the app was suspended.
    db.rows.insert(0, _item(102));
    await history.notifier.refreshFromStorage();
    expect(history.published, hasLength(1));
    expect(revision(), 2);
    final added = history.container.read(downloadHistoryProvider);
    expect(added.items.first.id, 'item-102');
    expect(added.lookupItems.first.id, 'item-102');
    expect(added.totalCount, 102);

    // The same row replaced in place with other metadata.
    db.rows[0] = _item(102, quality: 'MP3 320kbps');
    await history.notifier.refreshFromStorage();
    expect(history.published, hasLength(2));
    expect(revision(), 3);
    expect(
      history.container.read(downloadHistoryProvider).items.first.quality,
      'MP3 320kbps',
    );

    // A row outside the loaded page: only the count shows it.
    db.rows.removeLast();
    await history.notifier.refreshFromStorage();
    expect(history.published, hasLength(3));
    expect(revision(), 4);
    expect(history.container.read(downloadHistoryProvider).totalCount, 101);

    db.rows.removeAt(1);
    await history.notifier.refreshFromStorage();
    expect(history.published, hasLength(4));
    expect(revision(), 5);
    expect(
      history.container.read(downloadHistoryProvider).items.map((i) => i.id),
      isNot(contains('item-101')),
    );

    await history.notifier.refreshFromStorage();
    expect(history.published, hasLength(4));
    expect(revision(), 5);
  });

  test('own writes leave nothing for a later refresh to publish', () async {
    final db = _StoredHistory()..rows.add(_item(1));
    final history = await _loadedHistory(db);

    await history.notifier.addToHistory(_item(2));
    // Runs after the coalesced index bump that the write queued.
    await history.notifier.refreshFromStorage();
    await history.notifier.refreshFromStorage();

    expect(db.rows.map((item) => item.id), ['item-2', 'item-1']);
    expect(history.published, hasLength(2), reason: 'write and index bump');
    final state = history.container.read(downloadHistoryProvider);
    expect(state.loadedIndexVersion, 2);
    expect(state.items.map((item) => item.id), ['item-2', 'item-1']);
    expect(state.totalCount, 2);

    // An outside deletion of the row held in memory.
    db.rows.removeAt(0);
    await history.notifier.refreshFromStorage();
    expect(history.published, hasLength(3));
    final refreshed = history.container.read(downloadHistoryProvider);
    expect(refreshed.loadedIndexVersion, 3);
    expect(refreshed.items.map((item) => item.id), ['item-1']);
    expect(refreshed.lookupItems.map((item) => item.id), ['item-1']);
    expect(refreshed.totalCount, 1);
  });

  test('a change to any persisted field publishes', () async {
    final stored = DownloadHistoryItem(
      id: 'item-1',
      trackName: 'Song',
      artistName: 'Artist',
      albumName: 'Album',
      albumArtist: 'Album artist',
      coverUrl: 'https://example.com/cover.jpg',
      filePath: '/music/song.flac',
      originFilePath: 'network://nas/Artist/Album/song.flac',
      storageMode: 'saf',
      downloadTreeUri: 'content://tree/music',
      safRelativeDir: 'Artist/Album',
      safFileName: 'song.flac',
      safRepaired: true,
      service: 'example-provider',
      downloadedAt: DateTime.utc(2026, 1, 2, 3, 4, 5),
      isrc: 'USEX12600001',
      spotifyId: 'track-1',
      trackNumber: 1,
      totalTracks: 10,
      discNumber: 1,
      totalDiscs: 2,
      duration: 200,
      releaseDate: '2026-01-01',
      quality: 'FLAC',
      bitDepth: 24,
      sampleRate: 96000,
      bitrate: 2000,
      format: 'flac',
      genre: 'Genre',
      composer: 'Composer',
      label: 'Label',
      copyright: 'Copyright',
      explicit: true,
      hasLyrics: true,
      lyricsMetadataScanVersion: 1,
      hasReplayGain: true,
      replayGainMetadataScanVersion: 1,
    );
    final json = stored.toJson();
    expect(json.values, everyElement(isNotNull));
    final db = _StoredHistory()..rows.add(stored);
    final history = await _loadedHistory(db);

    for (final key in json.keys) {
      final value = json[key];
      final changed = Map<String, dynamic>.of(json)
        ..[key] = switch (value) {
          _ when key == 'downloadedAt' => '2027-01-01T00:00:00.000Z',
          final String text => '$text-2',
          final int number => number + 1,
          final bool flag => !flag,
          _ => fail('unexpected $key: $value'),
        };
      final item = DownloadHistoryItem.fromJson(changed);
      expect(item.toJson()[key], isNot(value), reason: key);
      db.rows[0] = item;
      final published = history.published.length;
      await history.notifier.refreshFromStorage();
      expect(history.published, hasLength(published + 1), reason: key);
      await history.notifier.refreshFromStorage();
      expect(history.published, hasLength(published + 1), reason: key);
      db.rows[0] = stored;
      await history.notifier.refreshFromStorage();
      expect(history.published, hasLength(published + 2), reason: key);
    }
  });

  test('an explicit reload still publishes an unchanged snapshot', () async {
    final db = _StoredHistory()..rows.add(_item(1));
    final history = await _loadedHistory(db);

    await history.notifier.reloadFromStorage();

    expect(history.published, hasLength(1));
    expect(history.published.single.loadedIndexVersion, 2);
  });

  test('a refresh joins a pending reload, never the other way round', () async {
    final db = _StoredHistory()..rows.add(_item(1));
    final history = await _loadedHistory(db);
    final reads = db.pageReads;

    db.gate = Completer<void>();
    final reload = history.notifier.reloadFromStorage();
    final joined = history.notifier.refreshFromStorage();
    expect(identical(joined, reload), isTrue);
    db.gate!.complete();
    await Future.wait([reload, joined]);
    expect(db.pageReads, reads + 1);
    expect(history.published, hasLength(1));

    db.gate = Completer<void>();
    final refresh = history.notifier.refreshFromStorage();
    expect(identical(history.notifier.refreshFromStorage(), refresh), isTrue);
    final explicit = history.notifier.reloadFromStorage();
    expect(identical(explicit, refresh), isFalse);
    db.gate!.complete();
    await Future.wait([refresh, explicit]);
    expect(db.pageReads, reads + 3);
    expect(history.published, hasLength(2));
    expect(
      history.container.read(downloadHistoryProvider).loadedIndexVersion,
      3,
    );
  });

  test('native completion reads past a snapshot already in flight', () async {
    final db = _StoredHistory()..rows.add(_item(1));
    final history = await _loadedHistory(db);
    final reads = db.pageReads;
    db.gate = Completer<void>();
    final previous = history.notifier.reloadFromStorage();
    while (db.pageReads == reads) {
      await Future<void>.delayed(Duration.zero);
    }
    db.rows.insert(0, _item(2));
    final completed = history.notifier.reloadAfterNativeWrite();
    db.gate!.complete();
    await Future.wait([previous, completed]);
    expect(
      history.container.read(downloadHistoryProvider).items.first.id,
      'item-2',
    );
  });

  test('app resume refreshes instead of reloading history', () {
    final source = File('lib/main.dart').readAsStringSync();
    final resumed = RegExp(
      r'if \(state == AppLifecycleState\.resumed\) \{[\s\S]*?\} else if',
    ).firstMatch(source);
    expect(resumed, isNotNull);
    expect(
      resumed!.group(0),
      contains(
        'ref.read(downloadHistoryProvider.notifier).refreshFromStorage()',
      ),
    );
    expect(
      resumed.group(0),
      isNot(contains('downloadHistoryProvider.notifier).reloadFromStorage()')),
    );
  });
}
