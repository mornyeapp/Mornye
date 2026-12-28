import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/home_recommendations_provider.dart';
import 'package:mornye/providers/library_counts_provider.dart';
import 'package:mornye/providers/library_mixes_provider.dart';
import 'package:mornye/providers/listening_rewind_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/played_songs_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/home_tab.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/library_mixes.dart';
import 'package:mornye/services/library_row_mapper.dart';
import 'package:mornye/services/link/link_source_names.dart';
import 'package:mornye/services/listening_rewind.dart';
import 'package:mornye/services/listening_rewind_artwork.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/services/music_player_runtime.dart';
import 'package:mornye/services/sqlite_helpers.dart' as sqlite;
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/file_access.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_riverpod/misc.dart' show Override, ProviderListenable;
import 'package:sqflite/sqflite.dart';
// The app reaches sqflite_common through sqflite and sqflite_common_ffi.
// ignore: depend_on_referenced_packages
import 'package:sqflite_common/sqflite_logger.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show databaseFactoryFfi, sqfliteFfiInit;

import 'support/fixed_settings.dart';

/// Every read the databases ran, in order.
final _statements = <String>[];

int _ran(String fragment) =>
    _statements.where((sql) => sql.contains(fragment)).length;

/// Statistics reads, one per On Repeat load.
const _statisticsRead = 'FROM listening WHERE day >= ?';

/// The one-by-one Library lookups of a played file.
const _lookups = [
  'JOIN history_path_keys hpk',
  'SELECT DISTINCT item.id, item.file_path',
  'FROM library_visible WHERE id',
];

int _lookupsRan() => _lookups.fold(0, (sum, sql) => sum + _ran(sql));

/// The unfiltered Library count.
const _countRead = 'SUM(track_count)';

late Directory _root;

String _path(String name) => '${_root.path}/music/$name';

Map<String, dynamic> _download(String id, String path, {int number = 1}) => {
  'id': id,
  'trackName': 'Download $id',
  'artistName': 'Artist',
  'albumName': 'Album $id',
  'filePath': path,
  'service': 'example-provider',
  'downloadedAt': DateTime.utc(2026, 9, number + 1).toIso8601String(),
  'isrc': 'ISRC-$id',
};

Future<void> _addScanned(
  String id,
  String path, {
  String? source,
  String? album,
}) async {
  final db = await LibraryDatabase.instance.database;
  await db.insert(
    'library',
    LibraryRowMapper.encode(
      LocalLibraryItem(
        id: id,
        sourceId: source ?? LibraryDatabase.legacySourceId,
        trackName: 'Scanned $id',
        artistName: 'Artist',
        albumName: album ?? 'Album $id',
        filePath: path,
        scannedAt: DateTime.utc(2026, 10, 1),
      ).toJson(),
    ),
  );
  final batch = db.batch();
  sqlite.putPathKeysInBatch(batch, 'library_path_keys', id, path);
  await batch.commit(noResult: true);
}

/// [plays] plays of [key] for [milliseconds] in total, [daysAgo] days ago.
Future<void> _played(
  String key,
  int milliseconds, {
  int plays = 1,
  int daysAgo = 1,
  String? artwork,
}) async {
  final now = DateTime.now();
  await writeListeningDeltas(await ListeningStatisticsStore.instance.database, [
    ListeningDelta(
      listeningDay(DateTime(now.year, now.month, now.day - daysAgo)),
      ListeningTrack(
        key: key,
        title: 'Title of $key',
        artist: 'Artist',
        album: 'Album',
        artwork: artwork,
      ),
      milliseconds,
      plays,
    ),
  ]);
}

class _History extends DownloadHistoryNotifier {
  _History(this.initial);

  final DownloadHistoryState initial;

  @override
  DownloadHistoryState build() => initial;

  void set(DownloadHistoryState next) => state = next;

  void bump() =>
      state = state.copyWith(loadedIndexVersion: state.loadedIndexVersion + 1);
}

class _Revision extends LocalLibraryIndexRevision {
  void bumpForTest() => state++;
}

final _media = StreamController<MediaItem?>.broadcast();

ProviderContainer _container({
  required bool includeLocal,
  bool recordListening = true,
  List<DownloadHistoryItem> inMemory = const [],
  List<Override> overrides = const [],
}) {
  final container = ProviderContainer(
    overrides: [
      settingsProvider.overrideWith(
        () => FixedSettingsNotifier(
          AppSettings(
            localLibraryEnabled: includeLocal,
            listeningStatisticsEnabled: recordListening,
          ),
        ),
      ),
      downloadHistoryProvider.overrideWith(
        () => _History(DownloadHistoryState(items: inMemory)),
      ),
      localLibraryIndexRevisionProvider.overrideWith(_Revision.new),
      currentMediaItemProvider.overrideWithBuild(
        (ref, notifier) => _media.stream,
      ),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  return container;
}

/// Lets a provider rerun after a change.
Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 50));

/// Reruns of [provider] after its first load.
ProviderSubscription<AsyncValue<T>> _countReloads<T>(
  ProviderContainer container,
  ProviderListenable<AsyncValue<T>> provider,
  void Function() onReload,
) => container.listen(provider, (previous, next) {
  if (next.isLoading) onReload();
});

/// The shelf as the old provider made it: each statistics track in turn,
/// matched one lookup at a time.
Future<List<Object?>> _oneByOne(
  ProviderContainer container, {
  required bool includeLocal,
}) async {
  final now = DateTime.now();
  final summary = await ListeningStatisticsStore.instance.load(
    DateTime(now.year, now.month, now.day - 27),
    DateTime(now.year, now.month, now.day + 1),
  );
  final history = container.read(downloadHistoryProvider.notifier);
  final database = LibraryDatabase.instance;
  final tracks = <Object?>[];
  for (final total in summary.tracks) {
    if (tracks.length == 10) break;
    final key = total.track.key;
    if (total.plays <= 0 ||
        key.startsWith('http://') ||
        key.startsWith('https://')) {
      continue;
    }
    final track = [key, total.track.title, total.track.artwork];
    final downloaded = await history.getByFilePathAsync(key);
    if (downloaded != null) {
      tracks.add([...track, 'dl:${downloaded.id}']);
      continue;
    }
    final ids = await database.getPhysicalFileIds([key]);
    if (ids.isNotEmpty && !includeLocal) continue;
    final row = ids.isEmpty ? null : await database.getById(ids.first);
    if (row != null) {
      tracks.add([...track, 'local:${row['id']}']);
      continue;
    }
    if (await fileExists(key)) tracks.add([...track, null]);
  }
  return tracks;
}

List<Object?> _describe(List<HomeRepeatTrack> tracks) => [
  for (final (:track, :item) in tracks)
    [
      track.key,
      track.title,
      track.artwork,
      switch (item) {
        null => null,
        UnifiedLibraryItem(:final historyItem?) => 'dl:${historyItem.id}',
        UnifiedLibraryItem(:final localItem?) => 'local:${localItem.id}',
        _ => 'other',
      },
    ],
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  const backend = MethodChannel('com.zarz.mornye/backend');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUpAll(() async {
    _root = await Directory.systemTemp.createTemp('home-shelves-');
    await Directory('${_root.path}/music').create();
    sqfliteFfiInit();
    // ignore: experimental_member_use
    databaseFactory = SqfliteDatabaseFactoryLogger(
      databaseFactoryFfi,
      options: SqfliteLoggerOptions(
        type: SqfliteDatabaseFactoryLoggerType.all,
        log: (event) {
          if (event is SqfliteLoggerSqlEvent) _statements.add(event.sql);
        },
      ),
    );
    messenger.setMockMethodCallHandler(paths, (_) async => _root.path);
  });

  tearDownAll(() async {
    await LibraryDatabase.instance.close();
    await HistoryDatabase.instance.close();
    messenger.setMockMethodCallHandler(paths, null);
    await _root.delete(recursive: true);
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await LibraryDatabase.instance.clearAll();
    await HistoryDatabase.instance.clearAll();
    await ListeningStatisticsStore.instance.clear();
    _statements.clear();
  });

  group('Recently added', () {
    test(
      'recommendation seeds keep download tags and omit local file IDs',
      () async {
        await HistoryDatabase.instance.upsert(
          _download('d0', _path('d0.flac')),
        );
        await _addScanned('s0', _path('s0.m4a'));
        final container = _container(
          includeLocal: true,
          recordListening: false,
        );
        final songs = await container.read(homeRecommendationSeedsProvider)();
        expect(songs.map((song) => song.name), ['Scanned s0', 'Download d0']);
        expect(songs.first.id, isEmpty);
        expect(songs.first.albumName, 'Album s0');
        expect(songs.last.isrc, 'ISRC-d0');
      },
    );

    for (final includeLocal in [true, false]) {
      test('reloads per Library revision, not per History change '
          '(Local Library ${includeLocal ? 'on' : 'off'})', () async {
        await HistoryDatabase.instance.upsertBatch([
          for (var index = 0; index < 4; index++)
            _download('d$index', _path('d$index.flac'), number: index),
        ]);
        await _addScanned('s0', _path('s0.flac'));
        final container = _container(includeLocal: includeLocal);
        var reloads = 0;
        _countReloads<HomeRecentlyAdded>(
          container,
          homeRecentlyAddedProvider,
          () => reloads++,
        );
        final first = await container.read(homeRecentlyAddedProvider.future);
        expect(first.items, hasLength(includeLocal ? 5 : 4));
        expect(first.trackCount, includeLocal ? 5 : 4);

        // Each completed download lands in memory first; the coalesced
        // revision follows.
        final history =
            container.read(downloadHistoryProvider.notifier) as _History;
        for (var index = 0; index < 5; index++) {
          history.set(
            history.state.copyWith(
              items: [
                DownloadHistoryItem.fromJson(
                  _download('m$index', _path('m$index.flac')),
                ),
                ...history.state.items,
              ],
            ),
          );
          await _settle();
        }
        expect(reloads, 0);

        history.bump();
        final same = await container.read(homeRecentlyAddedProvider.future);
        expect(reloads, 1);
        // Nothing changed in the Library: the same songs, so Home does not
        // rebuild.
        expect(same, first);
        expect(identical(same.items, first.items), isTrue);

        (container.read(localLibraryIndexRevisionProvider.notifier)
                as _Revision)
            .bumpForTest();
        await _settle();
        expect(reloads, includeLocal ? 2 : 1);

        await HistoryDatabase.instance.upsertBatch([
          // Added after the scanned song.
          _download('d9', _path('d9.flac'), number: 40),
        ]);
        history.bump();
        final added = await container.read(homeRecentlyAddedProvider.future);
        expect(added.items.first.historyItem?.id, 'd9');
        expect(added.trackCount, includeLocal ? 6 : 5);
        // The Library index loads with its own startup warmup.
        expect(container.read(localLibraryProvider.exists), isFalse);
      });
    }

    test('shares one count with the Library badges per revision', () async {
      await HistoryDatabase.instance.upsertBatch([
        _download('d0', _path('d0.flac')),
      ]);
      final container = _container(includeLocal: true);
      container.listen(homeRecentlyAddedProvider, (_, _) {});
      final badges = libraryCountsProvider(
        const LibraryCountsRequest(
          searchQuery: '',
          filterSource: null,
          filterQuality: null,
          filterFormat: null,
          filterMetadata: null,
          localLibraryEnabled: true,
        ),
      );
      container.listen(badges, (_, _) {});
      await container.read(homeRecentlyAddedProvider.future);
      await container.read(badges.future);
      expect(_ran(_countRead), 1);

      (container.read(downloadHistoryProvider.notifier) as _History).bump();
      await container.read(homeRecentlyAddedProvider.future);
      await container.read(badges.future);
      expect(_ran(_countRead), 2);
    });
  });

  group('Without a listening record', () {
    test('the played shelves stay empty and read no statistics', () async {
      await HistoryDatabase.instance.upsertBatch([
        _download('d0', _path('d0.flac')),
      ]);
      await _played(_path('d0.flac'), 600000);

      final recording = _container(includeLocal: true);
      expect(await recording.read(homeOnRepeatProvider.future), hasLength(1));
      expect(
        await recording.read(homeRecentlyPlayedProvider.future),
        hasLength(1),
      );

      _statements.clear();
      final off = _container(includeLocal: true, recordListening: false);
      expect(await off.read(homeOnRepeatProvider.future), isEmpty);
      expect(await off.read(homeRecentlyPlayedProvider.future), isEmpty);
      expect(_ran(_statisticsRead), 0);
    });

    for (final includeLocal in [true, false]) {
      test('the day\'s albums are the Library\'s albums '
          '(Local Library ${includeLocal ? 'on' : 'off'})', () async {
        await HistoryDatabase.instance.upsertBatch([
          for (final (index, album) in ['First', 'First', 'Second'].indexed)
            {
              ..._download('d$index', _path('d$index.flac'), number: index),
              'albumName': album,
            },
        ]);
        for (var index = 0; index < 2; index++) {
          await _addScanned('s$index', _path('s$index.flac'), album: 'Scanned');
        }

        final container = _container(
          includeLocal: includeLocal,
          recordListening: false,
        );
        final albums = await container.read(homeLibraryAlbumsProvider.future);
        // An album of one song is a single, not an album.
        expect(
          {for (final album in albums) '${album.source}:${album.name}'},
          {'downloaded:First', if (includeLocal) 'local:Scanned'},
        );
      });
    }
  });

  test(
    'Rewind repairs old artwork without changing rankings or mixing releases',
    () async {
      final db = await ListeningStatisticsStore.instance.database;
      const current = 'https://example.test/current.jpg';
      const previous = 'https://example.test/previous.jpg';
      await HistoryDatabase.instance.upsertBatch([
        {..._download('new', _path('new.flac')), 'coverUrl': current},
      ]);
      ListeningDelta heard(
        String key,
        String title,
        String album,
        int minutes, {
        String? artwork,
        String day = '2026-12-02',
      }) => ListeningDelta(
        day,
        ListeningTrack(
          key: key,
          title: title,
          artist: 'Artist',
          album: album,
          artwork: artwork,
        ),
        minutes * 60000,
        minutes,
      );
      await writeListeningDeltas(db, [
        heard(
          'old',
          'Download new',
          'Album new',
          10,
          artwork: '/missing/old.jpg',
        ),
        heard(
          'same',
          'Other title',
          'Album new',
          8,
          artwork: 'network://phone/old.jpg',
        ),
        heard('different', 'Download new', 'Different album', 7),
        heard(
          'earlier',
          'Long ago',
          'First release',
          6,
          artwork: '/missing/current.jpg',
        ),
        heard(
          'earlier',
          'Long ago',
          'First release',
          1,
          artwork: previous,
          day: '2025-12-30',
        ),
        heard(
          'live',
          'Link only',
          'No other source',
          1,
          artwork: 'network://phone/live.jpg',
        ),
      ]);
      final range = ListeningRewindRange.of(
        ListeningRewindPeriod.year,
        DateTime(2026, 12, 18),
      );
      final story = await readListeningRewind(
        db,
        range,
        yearly: true,
        artwork: RewindArtwork(includeLocal: false),
      );
      expect(story.summary.plays, 32);
      expect(story.summary.tracks.map((s) => (s.track.key, s.track.artwork)), [
        ('old', current),
        ('same', current),
        ('different', null),
        ('earlier', previous),
        ('live', 'network://phone/live.jpg'),
      ]);
      expect(story.summary.artistArtwork['Artist'], current);
      expect(story.replay?.track.artwork, current);
      expect(story.year?.firstPlay?.track.artwork, current);
      expect(story.topAlbums.first.artwork, current);
    },
  );

  for (final includeLocal in [true, false]) {
    // These tests populate the real indexes directly. Keep startup scans
    // and persisted settings from changing the fixture during a lookup.
    ProviderContainer forRecord() => _container(
      includeLocal: includeLocal,
      overrides: [
        localLibraryProvider.overrideWithBuild(
          (ref, notifier) => LocalLibraryState(),
        ),
        linkSourceNamesProvider.overrideWithValue(const {
          'desktop': 'Computer',
          'peer': 'Phone',
        }),
      ],
    );

    test('Rewind reopens only locally played unindexed Link tracks '
        '(Local Library ${includeLocal ? 'on' : 'off'})', () async {
      const own = 'network://desktop/music/song.raw';
      const other = 'network://peer/other.raw';
      const removed = 'network://unpaired/music/song.raw';
      await _played(own, 60000);
      await _played(removed, 60000);
      final db = await ListeningStatisticsStore.instance.database;
      await db.insert('listening_sync', {
        'origin': 'peer-$includeLocal',
        'day': '2026-03-03',
        'track_key': other,
        'local_key': other,
        'title': 'Another',
        'artist': 'Artist',
        'album': 'Album',
        'milliseconds': 60000,
        'plays': 1,
        'seq': 1,
      });
      final shown = ShownSongs([
        for (final key in [
          own,
          other,
          removed,
          'https://example.org/song',
          '/missing',
        ])
          ListeningTotal(
            ListeningTrack(
              key: key,
              title: 'Title of $key',
              artist: 'Artist',
              album: 'Album',
            ),
            60000,
            1,
          ),
      ]);
      final container = forRecord();
      final songs = await container.read(
        listeningRewindSongsProvider(shown).future,
      );
      expect(songs.keys, [if (includeLocal) own]);
      if (includeLocal) expect(songs[own]?.source, own);
      expect(
        await container.read(shownSongsInLibraryProvider(shown).future),
        isEmpty,
      );
    });

    test('Rewind finds relocated and synced songs by the same release '
        '(Local Library ${includeLocal ? 'on' : 'off'})', () async {
      await HistoryDatabase.instance.upsertBatch([
        _download('new', _path('new.flac')),
      ]);
      await _addScanned('scan', _path('scan.flac'));
      final shown = ShownSongs([
        for (final (key, title, artist, album) in [
          ('network://phone/1.flac', 'download NEW', 'Artist', 'Album new'),
          ('/old/song.flac', 'Scanned scan', 'Artist', 'Album scan'),
          ('/other/1', 'Download new', 'Artist', 'Live'),
          ('/other/2', 'Download new', 'Someone else', 'Album new'),
          ('/other/3', 'Download new', '', 'Album new'),
          ('/other/4', 'Download new', 'Artist', ''),
        ])
          ListeningTotal(
            ListeningTrack(
              key: key,
              title: title,
              artist: artist,
              album: album,
            ),
            60000,
            1,
          ),
      ]);
      final songs = await forRecord().read(
        shownSongsInLibraryProvider(shown).future,
      );
      expect(
        [for (final song in songs) (song.track.key, song.item?.filePath)],
        [
          ('network://phone/1.flac', _path('new.flac')),
          if (includeLocal) ('/old/song.flac', _path('scan.flac')),
        ],
      );
    });

    test('a list of the record keeps its songs in the Library, in order '
        '(Local Library ${includeLocal ? 'on' : 'off'})', () async {
      final probes = <String>[];
      messenger.setMockMethodCallHandler(backend, (call) async {
        if (call.method.startsWith('safExists')) probes.add(call.method);
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(backend, null));
      await HistoryDatabase.instance.upsertBatch([
        _download('d0', _path('d0.flac')),
      ]);
      await _addScanned('s0', _path('s0.flac'));
      // Played from outside the Library: it exists, but is not one of it.
      await File(_path('outside0.flac')).writeAsString('audio');
      final shown = ShownSongs([
        for (final name in ['s0', 'outside0', 'gone', 'd0', 'document'])
          ListeningTotal(
            ListeningTrack(
              key: name == 'document'
                  ? 'content://music/1'
                  : _path('$name.flac'),
              title: name,
              artist: 'Artist',
              album: 'Album',
            ),
            60000,
            1,
          ),
      ]);
      final songs = await forRecord().read(
        shownSongsInLibraryProvider(shown).future,
      );
      expect(
        [for (final song in songs) song.track.title],
        [if (includeLocal) 's0', 'd0'],
      );
      expect(songs.every((song) => song.item != null), isTrue);
      expect(probes, isEmpty);
      expect(_ran('JOIN library_path_keys keys'), includeLocal ? 1 : 0);
    });
  }

  group('On Repeat', () {
    test('outside files check each document once and retry unknowns', () async {
      final calls = <String>[];
      messenger.setMockMethodCallHandler(backend, (call) async {
        if (!call.method.startsWith('safExists')) return null;
        calls.add(call.method);
        if (call.method == 'safExists') {
          return (call.arguments as Map)['uri'] == 'content://music/unknown';
        }
        final uris = jsonDecode((call.arguments as Map)['uris_json'] as String);
        expect(uris, [
          'content://music/album.cue',
          'content://music/unknown',
          'content://music/gone',
        ]);
        return jsonEncode({
          'content://music/album.cue': 'found',
          'content://music/gone': 'missing',
        });
      });
      addTearDown(() => messenger.setMockMethodCallHandler(backend, null));
      const files = [
        'album.cue#track01',
        'album.cue#track02',
        'unknown',
        'gone',
      ];
      for (final (i, file) in files.indexed) {
        await _played('content://music/$file', 100000 - i);
      }
      final container = _container(includeLocal: false);
      final songs = await container.read(homeOnRepeatProvider.future);
      expect(calls, ['safExistsBatch', 'safExists']);
      expect(songs.map((song) => song.track.key), [
        for (final file in files.take(3)) 'content://music/$file',
      ]);
    });

    test(
      'outside files on older bindings keep CUE positions and skip desktop',
      () async {
        // The document name itself ends in digits. Strip only the added track.
        const source = 'content://music/sheet#track42';
        final checks = <String>[];
        messenger.setMockMethodCallHandler(backend, (call) async {
          if (call.method == 'safExistsBatch') throw MissingPluginException();
          if (call.method != 'safExists') return null;
          final path = (call.arguments as Map)['uri'] as String;
          checks.add(path);
          return path == source;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(backend, null));
        await _played('$source#track01', 100000);
        await _played('$source#track02', 90000);
        final phone = _container(includeLocal: false);
        final songs = await phone.read(homeOnRepeatProvider.future);
        expect(checks, [source]);
        expect(songs.map((song) => song.track.key), [
          '$source#track01',
          '$source#track02',
        ]);

        debugDesktopPlatformOverride = true;
        addTearDown(() => debugDesktopPlatformOverride = null);
        final desktop = _container(includeLocal: false);
        expect(await desktop.read(homeOnRepeatProvider.future), isEmpty);
        expect(checks, [source]);
      },
    );

    /// Downloads, scanned files (one on an offline source), files outside
    /// the Library that exist or are gone, streams, songs never counted as
    /// played and equal listening times; more matches than the shelf holds.
    Future<List<DownloadHistoryItem>> seed() async {
      final library = await LibraryDatabase.instance.database;
      await library.insert('library_sources', {
        'id': 'offline',
        'path': _path('offline'),
        'display_name': 'Offline',
        'enabled': 1,
        'available': 0,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      final downloads = [
        for (var index = 0; index < 8; index++)
          _download('d$index', _path('d$index.flac'), number: index),
        // Another format of a scanned file: the download wins.
        _download('dcopy', _path('s0.opus'), number: 9),
      ];
      await HistoryDatabase.instance.upsertBatch(downloads);
      for (var index = 0; index < 7; index++) {
        await _addScanned('s$index', _path('s$index.flac'));
      }
      await _addScanned('off', _path('off.flac'), source: 'offline');
      await _addScanned('offgone', _path('offgone.flac'), source: 'offline');
      for (final name in ['outside0.flac', 'outside1.flac', 'off.flac']) {
        await File(_path(name)).writeAsString('audio');
      }
      final played = <(String, int)>[
        ('https://stream.example/a', 900000),
        (_path('d0.flac'), 800000),
        (_path('s0.flac'), 700000),
        (_path('gone0.flac'), 650000),
        (_path('s1.flac'), 600000),
        (_path('outside0.flac'), 600000),
        (_path('d1.flac'), 600000),
        ('http://stream.example/b', 550000),
        (_path('off.flac'), 500000),
        (_path('offgone.flac'), 480000),
        (_path('s2.flac'), 450000),
        (_path('d2.flac'), 400000),
        (_path('gone1.flac'), 380000),
        (_path('s3.flac'), 350000),
        (_path('outside1.flac'), 300000),
        (_path('d3.flac'), 300000),
        (_path('s4.flac'), 250000),
        (_path('d4.flac'), 200000),
        (_path('s5.flac'), 150000),
        (_path('d5.flac'), 120000),
        (_path('d6.flac'), 100000),
        (_path('d7.flac'), 90000),
      ];
      for (final (index, (key, milliseconds)) in played.indexed) {
        await _played(
          key,
          milliseconds,
          artwork: index.isEven ? 'https://covers.example/$index.jpg' : null,
        );
      }
      // Listened to, never for 30 seconds in one go.
      await _played(_path('s6.flac'), 990000, plays: 0, daysAgo: 2);
      // Days add up.
      await _played(_path('d4.flac'), 5000, plays: 0, daysAgo: 3);
      // Older than four weeks.
      await _played(_path('d3.flac'), 2000000, daysAgo: 40);
      return [
        for (final json in downloads.take(2))
          DownloadHistoryItem.fromJson(json),
      ];
    }

    for (final includeLocal in [true, false]) {
      test('matches the one-by-one shelf '
          '(Local Library ${includeLocal ? 'on' : 'off'})', () async {
        final inMemory = await seed();
        final container = _container(
          includeLocal: includeLocal,
          inMemory: inMemory,
        );
        container.listen(homeOnRepeatProvider, (_, _) {});
        final shelf = await container.read(homeOnRepeatProvider.future);
        final expected = await _oneByOne(container, includeLocal: includeLocal);
        expect(expected, hasLength(10));
        expect(_describe(shelf), expected);
      });
    }

    test('a song after none follows no play; one after another may', () async {
      await seed();
      final container = _container(includeLocal: true);
      var reloads = 0;
      _countReloads<List<HomeRepeatTrack>>(
        container,
        homeOnRepeatProvider,
        () => reloads++,
      );
      await container.read(homeOnRepeatProvider.future);

      // The restored session's song, then the next one after it plays.
      _media.add(const MediaItem(id: 'a', title: 'A'));
      await _settle();
      expect(reloads, 0);
      _media.add(const MediaItem(id: 'b', title: 'B'));
      await _settle();
      expect(reloads, 1);
      _media.add(null);
      await _settle();
      expect(reloads, 2);
      _media.add(const MediaItem(id: 'c', title: 'C'));
      await _settle();
      expect(reloads, 2);
    });

    test('continues past missing candidates to fill the shelf', () async {
      for (var index = 0; index < 55; index++) {
        final path = _path('candidate-$index.flac');
        await _played(path, 1000000 - index * 1000);
        if (index >= 45) await File(path).writeAsString('audio');
      }
      final container = _container(includeLocal: false);
      container.listen(homeOnRepeatProvider, (_, _) {});
      final tracks = await container.read(homeOnRepeatProvider.future);
      expect(tracks.map((entry) => entry.track.key), [
        for (var index = 45; index < 55; index++)
          _path('candidate-$index.flac'),
      ]);
      expect(_ran(_statisticsRead), 2);
    });

    test('songs that cannot play cost few reads and lookups', () async {
      final now = DateTime.now();
      final day = listeningDay(DateTime(now.year, now.month, now.day - 1));
      String path(int index) => _path('server-off-$index.flac');
      await writeListeningDeltas(
        await ListeningStatisticsStore.instance.database,
        [
          for (var index = 0; index < 600; index++)
            ListeningDelta(
              day,
              ListeningTrack(
                key: path(index),
                title: 'Song $index',
                artist: 'Artist',
                album: 'Album',
              ),
              1000000 - index * 1000,
              1,
            ),
        ],
      );
      await File(path(599)).writeAsString('audio');
      _statements.clear();
      final container = _container(includeLocal: true);
      container.listen(homeOnRepeatProvider, (_, _) {});
      final tracks = await container.read(homeOnRepeatProvider.future);
      expect(tracks.map((entry) => entry.track.key), [path(599)]);
      // Pages of 40, 80, 160, 320 and an empty last one.
      expect(_ran(_statisticsRead), 5);
      expect(_lookupsRan(), lessThan(60));
    });

    test(
      'rechecks memoized files outside the Library after deletion',
      () async {
        final path = _path('outside.flac');
        await File(path).writeAsString('audio');
        await _played(path, 100000);
        final container = _container(includeLocal: false);
        container.listen(homeOnRepeatProvider, (_, _) {});
        expect(await container.read(homeOnRepeatProvider.future), hasLength(1));

        await File(path).delete();
        container.invalidate(homeOnRepeatProvider);
        expect(await container.read(homeOnRepeatProvider.future), isEmpty);
      },
    );

    test(
      'a new song reads the statistics again and looks nothing up',
      () async {
        await seed();
        final container = _container(includeLocal: true);
        container.listen(homeOnRepeatProvider, (_, _) {});
        _media.add(const MediaItem(id: 'a', title: 'A'));
        final first = await container.read(homeOnRepeatProvider.future);
        final lookups = _lookupsRan();
        expect(lookups, greaterThan(0));
        expect(_ran(_statisticsRead), 1);

        _media.add(const MediaItem(id: 'b', title: 'B'));
        await _settle();
        final next = await container.read(homeOnRepeatProvider.future);
        expect(_ran(_statisticsRead), 2);
        expect(_lookupsRan(), lookups);
        expect(identical(next, first), isTrue);

        // A play that moves a song up changes the shelf.
        await _played(_path('s3.flac'), 5000000);
        _media.add(const MediaItem(id: 'c', title: 'C'));
        await _settle();
        final moved = await container.read(homeOnRepeatProvider.future);
        expect(_lookupsRan(), lookups);
        expect(moved.first.track.key, _path('s3.flac'));

        // A Library change looks the songs up again; the same matches keep
        // the shelf as it was.
        final before = _lookupsRan();
        (container.read(downloadHistoryProvider.notifier) as _History).bump();
        await _settle();
        final again = await container.read(homeOnRepeatProvider.future);
        expect(_lookupsRan(), greaterThan(before));
        expect(identical(again, moved), isTrue);
      },
    );
  });

  group('Mixes', () {
    test(
      'keep their views while a Library change leaves their songs',
      () async {
        final downloads = [
          for (var index = 0; index < 30; index++)
            _download('d$index', _path('d$index.flac'), number: index % 25),
        ];
        await HistoryDatabase.instance.upsertBatch(downloads);
        final mix = LibraryMix(
          kind: LibraryMixKind.artist,
          key: 'artist',
          label: 'Artist',
          artists: const ['Artist'],
          songIds: [for (var index = 0; index < 12; index++) 'dl_d$index'],
        );
        SharedPreferences.setMockInitialValues({
          'home_library_mixes_v4': jsonEncode({
            'day': listeningDay(DateTime.now()),
            'includeLocal': false,
            'count': 30,
            'mixes': [mix.toJson()],
          }),
        });
        final runtime = MusicPlayerRuntime();
        addTearDown(runtime.dispose);
        final container = _container(
          includeLocal: false,
          overrides: [
            libraryMixesStartupProvider.overrideWithBuild(
              (ref, notifier) => true,
            ),
            musicPlayerRuntimeProvider.overrideWithValue(runtime),
          ],
        );
        var reloads = 0;
        _countReloads<List<LibraryMixView>>(
          container,
          libraryMixesProvider,
          () => reloads++,
        );
        final first = await container.read(libraryMixesProvider.future);
        expect(first.single.items, hasLength(12));

        final history =
            container.read(downloadHistoryProvider.notifier) as _History;
        // A download outside the mixes, in memory before its revision.
        await HistoryDatabase.instance.upsertBatch([
          _download('d30', _path('d30.flac')),
        ]);
        history.set(
          history.state.copyWith(
            items: [
              DownloadHistoryItem.fromJson(_download('d30', _path('d30.flac'))),
            ],
          ),
        );
        await _settle();
        expect(reloads, 0);
        history.bump();
        await _settle();
        final kept = await container.read(libraryMixesProvider.future);
        expect(reloads, 1);
        expect(identical(kept, first), isTrue);

        // A mix song renamed.
        await HistoryDatabase.instance.upsertBatch([
          {...downloads[3], 'trackName': 'Renamed'},
        ]);
        history.bump();
        await _settle();
        final renamed = await container.read(libraryMixesProvider.future);
        expect(identical(renamed, first), isFalse);
        expect(renamed.single.items[3].trackName, 'Renamed');
      },
    );
  });
}
