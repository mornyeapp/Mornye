import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:mornye/models/external_playlist.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/extension_auto_update_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/playlist_sync_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/backup_service.dart';
import 'package:mornye/services/external_playlist_store.dart';
import 'package:mornye/services/library_collections_database.dart';
import 'package:mornye/services/link/sync/link_collection_sync_store.dart';

import 'support/fixed_settings.dart';
import 'support/link_sync_support.dart';

const _catalog = Extension(
  id: 'catalog',
  name: 'catalog',
  displayName: 'Catalog',
  version: '1',
  description: '',
  enabled: true,
  status: 'loaded',
  hasMetadataProvider: true,
);

class _Updates extends ExtensionAutoUpdateNotifier {
  Completer<void>? _installation;
  final _waiting = Completer<void>();

  @override
  Future<void>? latestInstallation(String id) {
    if (id != 'catalog' || _installation == null) return null;
    if (!_waiting.isCompleted) _waiting.complete();
    return _installation!.future;
  }
}

class _Extensions extends ExtensionNotifier {
  Completer<void>? _gate;
  int _starts = 0;
  @override
  ExtensionState build() => const ExtensionState(extensions: [_catalog]);
  @override
  Future<void> ensureInitialized() async {
    _starts++;
    await _gate?.future;
    state = state.copyWith(isInitialized: true);
  }
}

Track _song(String id, {String? isrc, String source = 'catalog'}) => Track(
  id: id,
  name: 'Song $id',
  source: source,
  artistName: 'Band',
  albumName: 'Record',
  duration: 180,
  isrc: isrc,
);

Track _tagged(
  String id, {
  String source = 'catalog',
  String title = 'Same Song!',
  String artist = 'Band, Guest',
  int duration = 180,
  String? isrc,
}) => Track(
  id: id,
  name: title,
  source: source,
  artistName: artist,
  albumName: 'Record',
  duration: duration,
  isrc: isrc,
);

ExternalPlaylist _remote(List<Track> tracks, {String id = 'mix'}) =>
    ExternalPlaylist(
      providerId: 'catalog',
      providerName: 'Catalog',
      remoteId: id,
      name: 'Road trip',
      tracks: tracks,
    );

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('com.zarz.mornye/backend');
  late Database db;
  late ProviderContainer container;
  late LibraryCollectionsNotifier collections;
  late PlaylistSyncNotifier sync;
  late _Extensions extensions;
  late _Updates updates;
  late String local;
  late DateTime clock;
  late List<String> remote;
  late int fetches;
  late bool complete;
  late String path;
  Completer<void>? started;
  Completer<void>? release;
  Object? failure;

  Future<void> open() async {
    db = await LibraryCollectionsDatabase.openWithFactory(
      databaseFactoryFfi,
      path,
    );
    extensions = _Extensions();
    updates = _Updates();
    container = ProviderContainer(
      overrides: [
        libraryCollectionsDatabaseProvider.overrideWithValue(
          LibraryCollectionsDatabase.withDatabase(db),
        ),
        extensionProvider.overrideWith(() => extensions),
        extensionAutoUpdateProvider.overrideWith(() => updates),
        settingsProvider.overrideWith(FixedSettingsNotifier.new),
        playlistSyncProvider.overrideWith(
          () => PlaylistSyncNotifier(clock: () => clock),
        ),
      ],
    );
    sync = container.read(playlistSyncProvider.notifier);
    collections = container.read(libraryCollectionsProvider.notifier);
    await collections.ensureLoaded();
  }

  Future<void> close() async {
    container.dispose();
    await db.close();
  }

  Future<ExternalPlaylistLink> link() async =>
      (await readExternalPlaylistLinks(db))[local]!;
  UserPlaylistCollection playlist() =>
      container.read(libraryCollectionsProvider).playlistById(local)!;
  List<String> ids() => playlist().tracks.map((e) => e.track.id).toList();
  Future<int> refresh() async => sync.sync(await link());
  void hold() {
    started = Completer<void>();
    release = Completer<void>();
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    sqfliteFfiInit();
    clock = DateTime(2026);
    remote = ['a', 'b', 'c'];
    fetches = 0;
    complete = true;
    started = null;
    release = null;
    failure = null;
    path = '${(await linkSyncTempDirectory()).path}/library_collections.db';
    await open();
    addTearDown(close);
    local = await collections.createPlaylist('My mix');
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'findURLHandler') return 'catalog';
      if (call.method == 'handleURLWithExtension') {
        return {
          'type': 'playlist',
          'extension_id': 'catalog',
          'name': 'Road trip',
        };
      }
      if (call.method != 'getProviderMetadata') return null;
      fetches++;
      if (started != null && !started!.isCompleted) started!.complete();
      await release?.future;
      if (failure case final error?) throw error;
      return {
        'playlist_info': {
          'id': (call.arguments as Map)['resource_id'],
          'provider_id': 'catalog',
          'name': 'Road trip',
          'tracks_complete': complete,
        },
        'track_list': [
          for (final id in remote) {'id': id, 'name': 'Song $id'},
        ],
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  });

  test(
    'startup restores missing tracks in source order and keeps local extras',
    () async {
      final preview = await sync.preview(
        'https://example.org/playlist/mix?si=private',
      );
      expect(await readExternalPlaylistLinks(db), isEmpty);
      expect(await sync.link(local, preview), 3);
      expect(ids(), ['a', 'b', 'c']);
      expect((await link()).remoteId, 'mix');
      expect(
        (await db.query('external_playlist_links')).toString(),
        isNot(contains('private')),
      );
      expect(await refresh(), 0);
      await collections.removeTracksFromPlaylist(local, ['catalog:b']);
      await close();
      await open();
      expect(playlist().tracksLoaded, isFalse);
      remote.add('d');
      await sync.checkAfterStartup();
      expect(playlist().tracksLoaded, isFalse);
      expect(playlist().trackCount, 4);
      await collections.ensurePlaylistLoaded(local);
      expect(ids(), ['a', 'c', 'b', 'd']);
      expect(await refresh(), 0);
      remote = ['d'];
      expect(await refresh(), 0);
      remote = ['b', 'a', 'd', 'e'];
      expect(await refresh(), 1);
      expect(ids(), ['a', 'c', 'b', 'd', 'e']);
      await collections.unlinkExternalPlaylist(await link());
      expect(await readExternalPlaylistLinks(db), isEmpty);
      expect(ids(), ['a', 'c', 'b', 'd', 'e']);
      await collections.removeTracksFromPlaylist(local, ['catalog:b']);
      expect(
        await collections.applyExternalPlaylist(local, _remote([_song('b')])),
        1,
      );
      await collections.deletePlaylists([local]);
      expect(await readExternalPlaylistLinks(db), isEmpty);
      expect(await db.query('playlist_tracks'), isEmpty);
    },
  );

  test(
    'manual sync restores only missing tracks still in the source',
    () async {
      await collections.applyExternalPlaylist(
        local,
        _remote(remote.map(_song).toList()),
      );
      await collections.removeTracksFromPlaylist(local, [
        'catalog:b',
        'catalog:c',
      ]);
      remote.remove('c');
      expect(await refresh(), 1);
      expect(ids(), ['a', 'b']);
      expect(await refresh(), 0);
      remote.insert(0, 'c');
      expect(await refresh(), 1);
      expect(ids(), ['a', 'b', 'c']);
    },
  );

  test('a surviving repeat counts when the remote list shrinks', () async {
    remote = ['a', 'a'];
    await collections.applyExternalPlaylist(
      local,
      _remote(remote.map(_song).toList()),
    );
    await collections.removeTracksFromPlaylist(local, ['catalog:a']);
    remote.removeLast();
    expect(await refresh(), 0);
    expect(ids(), ['a']);
    remote.add('a');
    expect(await refresh(), 1);
    expect(ids(), ['a', 'a']);
    expect(await refresh(), 0);
  });

  test(
    'a lazy playlist matches a provider ID when an ISRC disappears',
    () async {
      await collections.applyExternalPlaylist(
        local,
        _remote([_song('a', isrc: 'AB12')]),
      );
      await close();
      await open();
      remote = ['a'];
      expect(await refresh(), 0);
      expect(playlist().tracksLoaded, isFalse);
      await collections.removeTracksFromPlaylist(local, ['isrc:AB12']);
      expect(await refresh(), 1);
      expect(await refresh(), 0);
      expect(
        await collections.applyExternalPlaylist(
          local,
          _remote([_song('a', isrc: 'AB12')]),
          previous: await link(),
        ),
        0,
      );
    },
  );

  for (final gainsCode in [true, false]) {
    test(
      'shared ISRC ${gainsCode ? "appears" : "disappears"} on one copy',
      () async {
        final a = _song('a');
        final coded = _song('a', isrc: 'X');
        final b = _song('b', isrc: 'X');
        await collections.applyExternalPlaylist(
          local,
          _remote([gainsCode ? a : coded, b]),
        );
        final first = gainsCode ? coded : a;
        Future<int> apply(List<Track> tracks) async =>
            collections.applyExternalPlaylist(
              local,
              _remote(tracks),
              previous: await link(),
            );
        await close();
        await open();
        expect(await apply([first, b]), 0);
        expect(await apply([b, first]), 0);
        expect(await apply([coded, a]), 0);
        expect(await apply([a, coded]), 0);
        expect(playlist().tracksLoaded, isFalse);
        await collections.ensurePlaylistLoaded(local);
        expect(await apply([first, b]), 0);
        expect(await apply([first, b, b]), 1);
        expect(await apply([first, b, b]), 0);
        expect(ids(), ['a', 'b', 'b']);
      },
    );
  }

  test('lazy provider matches consume each local copy only once', () async {
    final originals = List.generate(
      260,
      (i) => _song('song-$i', isrc: 'ISRC$i'),
    );
    await collections.applyExternalPlaylist(local, _remote(originals));
    await close();
    await open();
    remote = ['song-259', 'song-259', 'song-0', 'new'];
    expect(await refresh(), 2);
    expect(playlist().tracksLoaded, isFalse);
    expect(await refresh(), 0);
    await collections.ensurePlaylistLoaded(local);
    expect(ids(), [...originals.map((track) => track.id), 'song-259', 'new']);
    expect(playlist().tracks[260].key, 'occurrence:2:catalog:song-259');
  });

  test('a copy from another service is matched by its tags', () async {
    await collections.addTracksToPlaylist(local, [
      _tagged('1', source: 'other', isrc: 'ISRC1', artist: 'Band'),
      _tagged('2', source: 'other', title: 'Second', duration: 200),
    ]);
    await close();
    await open();
    final source = [
      _tagged('a', title: 'same song', duration: 182),
      _tagged('b', title: 'Second', isrc: 'ISRC2', duration: 200),
    ];
    expect(await collections.applyExternalPlaylist(local, _remote(source)), 0);
    expect(playlist().tracksLoaded, isFalse);
    await collections.ensurePlaylistLoaded(local);
    Future<int> apply(List<Track> tracks) async => collections
        .applyExternalPlaylist(local, _remote(tracks), previous: await link());
    expect(await apply(source), 0);
    // Each local copy stands for one song, and near misses are other songs.
    expect(await apply([...source, source.first]), 1);
    expect(await apply([...source, source.first]), 0);
    expect(
      await apply([
        _tagged('c', title: 'Second', duration: 240),
        _tagged('d', title: 'Second', artist: 'Someone', duration: 200),
        _tagged('e', title: 'Second (Live)', duration: 200),
        _tagged('f', title: 'Second', duration: 0),
        _tagged('g', isrc: 'ISRC9'),
      ]),
      5,
    );
  });

  test(
    'a partial result is applied and remembered until a whole one',
    () async {
      complete = false;
      await collections.applyExternalPlaylist(local, _remote([]));
      expect((await link()).complete, isTrue);
      expect(await refresh(), 3);
      expect((await link()).complete, isFalse);
      complete = true;
      expect(await refresh(), 0);
      expect((await link()).complete, isTrue);
    },
  );

  test('a failed check is retried early, only for the failed link', () async {
    failure = PlatformException(code: 'offline');
    await collections.applyExternalPlaylist(local, _remote([]));
    await sync.checkAfterStartup();
    expect(fetches, 1);
    failure = null;
    final second = await collections.createPlaylist('Second');
    await collections.applyExternalPlaylist(second, _remote([], id: 'fine'));
    await sync.checkOnResume();
    expect(fetches, 1);
    clock = clock.add(PlaylistSyncNotifier.retryCooldown);
    await sync.checkOnResume();
    expect(fetches, 2);
    expect(ids(), remote);
    clock = clock.add(PlaylistSyncNotifier.retryCooldown);
    await sync.checkOnResume();
    expect(fetches, 2);
    // The retry does not postpone the next full check.
    clock = clock.add(
      PlaylistSyncNotifier.cooldown - PlaylistSyncNotifier.retryCooldown * 2,
    );
    await sync.checkOnResume();
    expect(fetches, 4);
  });

  test('a rate limit skips the rest of that provider', () async {
    await collections.applyExternalPlaylist(local, _remote([]));
    final second = await collections.createPlaylist('Second');
    await collections.applyExternalPlaylist(second, _remote([], id: 'other'));
    failure = PlatformException(code: '429');
    await sync.checkAfterStartup();
    expect(fetches, 1);
    clock = clock.add(PlaylistSyncNotifier.retryCooldown);
    await sync.checkOnResume();
    expect(fetches, 1);
  });

  test('a pending refresh uses the latest local edits', () async {
    await collections.applyExternalPlaylist(
      local,
      _remote(remote.map(_song).toList()),
    );
    remote.add('d');
    hold();
    final pending = refresh();
    await started!.future;
    await collections.removeTracksFromPlaylist(local, ['catalog:b']);
    await collections.addTrackToPlaylist(local, _song('d'));
    release!.complete();
    expect(await pending, 1);
    expect(ids(), ['a', 'c', 'd', 'b']);
    expect(await refresh(), 0);
  });

  test(
    'overlap, cross-provider ISRC and repeated occurrences survive reorder',
    () async {
      await collections.addTracksToPlaylist(local, [
        _song('local', isrc: ' AB12 ', source: 'device'),
        _song('other'),
      ]);
      final a = _song('a', isrc: 'ab12');
      final b = _song('b');
      final tracks = [a, b, a, b];
      expect(
        await collections.applyExternalPlaylist(local, _remote(tracks)),
        3,
      );
      expect(ids(), ['local', 'other', 'b', 'a', 'b']);
      expect(
        playlist().trackKeys,
        containsAll([
          'isrc:AB12',
          'occurrence:2:isrc:AB12',
          'occurrence:2:catalog:b',
        ]),
      );
      await collections.removeTracksFromPlaylist(local, [
        'occurrence:2:catalog:b',
      ]);
      await collections.reorderPlaylistTracks(
        local,
        playlist().tracks.reversed.map((e) => e.key).toList(),
      );
      expect(
        await collections.applyExternalPlaylist(
          local,
          _remote([...tracks, b]),
          previous: await link(),
        ),
        2,
      );
      expect(ids(), ['a', 'b', 'other', 'local', 'b', 'b']);
      expect(playlist().tracks.last.key, 'occurrence:3:catalog:b');
      expect(
        await collections.applyExternalPlaylist(
          local,
          _remote([_song('a'), b, b, b]),
          previous: await link(),
        ),
        0,
      );
    },
  );

  test('empty link, failed append and retry are atomic', () async {
    expect(await collections.applyExternalPlaylist(local, _remote([])), 0);
    final initial = await link();
    await db.execute(
      "CREATE TRIGGER fail BEFORE INSERT ON playlist_tracks WHEN new.track_key='catalog:b' BEGIN SELECT RAISE(ABORT,'disk full'); END",
    );
    await expectLater(refresh(), throwsA(PlaylistSyncFailure.storage));
    expect((await link()).revision, initial.revision);
    expect(ids(), isEmpty);
    expect(await db.query('playlist_tracks'), isEmpty);
    await db.execute('DROP TRIGGER fail');
    failure = PlatformException(code: '429');
    await expectLater(refresh(), throwsA(PlaylistSyncFailure.rateLimited));
    expect((await link()).revision, initial.revision);
    failure = null;
    expect(await refresh(), 3);
    expect((await link()).revision, isNot(initial.revision));
    expect(ids(), remote);
  });

  test(
    'startup waits for a provider installation already in progress',
    () async {
      await collections.applyExternalPlaylist(local, _remote([]));
      updates._installation = Completer<void>();
      final scan = sync.checkAfterStartup();
      await updates._waiting.future;
      expect(fetches, 0);
      updates._installation!.complete();
      await scan;
      expect(fetches, 1);
      expect(ids(), remote);
    },
  );

  for (final code in ['unavailable', '429']) {
    test('provider replacement during a request with error $code', () async {
      await collections.applyExternalPlaylist(local, _remote([]));
      hold();
      final scan = sync.checkAfterStartup();
      await started!.future;
      updates._installation = Completer<void>();
      failure = PlatformException(code: code);
      release!.complete();
      if (code == 'unavailable') {
        await updates._waiting.future;
        failure = null;
      }
      updates._installation!.complete();
      await scan;
      expect(fetches, code == 'unavailable' ? 2 : 1);
      expect(ids(), code == 'unavailable' ? remote : isEmpty);
    });
  }

  test(
    'startup waits for extensions, shares work and throttles only automatic checks',
    () async {
      await collections.applyExternalPlaylist(local, _remote([]));
      final current = await link();
      extensions._gate = Completer<void>();
      final first = sync.checkAfterStartup();
      expect(sync.checkAfterStartup(), same(first));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(fetches, 0);
      hold();
      extensions._gate!.complete();
      await started!.future;
      final manual = sync.sync(current);
      expect(sync.sync(current), same(manual));
      // The pending network request never occupies the collection mutation queue.
      await collections.renamePlaylist(local, 'Renamed');
      await collections.addTrackToPlaylist(local, _song('manual'));
      release!.complete();
      expect(await manual, 3);
      await first;
      expect(fetches, 1);
      expect(ids(), ['manual', ...remote]);
      expect(playlist().name, 'Renamed');
      await sync.checkOnResume();
      expect(fetches, 1);
      expect(await refresh(), 0);
      clock = clock.add(PlaylistSyncNotifier.cooldown);
      await Future.wait([sync.checkOnResume(), sync.checkOnResume()]);
      expect(fetches, 3);
    },
  );

  test(
    'no links need no extension initialization and a cold launch ignores prior cooldown',
    () async {
      await sync.checkAfterStartup();
      expect(extensions._starts, 0);
      await collections.applyExternalPlaylist(local, _remote([]));
      await close();
      await open();
      await sync.checkAfterStartup();
      expect(fetches, 1);
      await close();
      await open();
      await sync.checkAfterStartup();
      expect(fetches, 2);
    },
  );

  for (final operation in ['unlink', 'relink', 'delete']) {
    test('a late response is discarded after $operation', () async {
      await collections.applyExternalPlaylist(local, _remote([]));
      hold();
      final pending = refresh();
      await started!.future;
      if (operation == 'delete') {
        await collections.deletePlaylists([local]);
      } else {
        await collections.unlinkExternalPlaylist(await link());
        if (operation == 'relink') {
          await collections.applyExternalPlaylist(
            local,
            _remote([_song('other')]),
          );
        }
      }
      release!.complete();
      await expectLater(pending, throwsA(PlaylistSyncFailure.changed));
      if (operation == 'relink') {
        expect(ids(), ['other']);
      } else {
        expect(await readExternalPlaylistLinks(db), isEmpty);
        expect(await db.query('playlist_tracks'), isEmpty);
      }
    });
  }

  test(
    'a failed provider cannot block later playlists or open authentication on startup',
    () async {
      await collections.applyExternalPlaylist(local, _remote([]));
      final second = await collections.createPlaylist('Second');
      await collections.applyExternalPlaylist(
        second,
        _remote([], id: 'another'),
      );
      failure = PlatformException(code: 'VERIFY_REQUIRED');
      hold();
      final pending = sync.checkAfterStartup();
      await started!.future;
      expect(fetches, 1);
      release!.complete();
      await pending;
      expect(fetches, 2);
      expect(
        container.read(playlistSyncProvider).values.map((e) => e.error),
        everyElement(PlaylistSyncFailure.verification),
      );
      expect(ids(), isEmpty);
      failure = null;
      expect(await refresh(), 3);
    },
  );

  test(
    'large imports stay lazy after restart and retain links through restore',
    () async {
      remote = List.generate(2200, (i) => 'song-$i');
      await collections.applyExternalPlaylist(local, _remote([_song('first')]));
      await close();
      await open();
      expect(await refresh(), 2200);
      expect(playlist().tracksLoaded, isFalse);
      expect(playlist().trackCount, 2201);
      expect(await refresh(), 0);
      await collections.ensurePlaylistLoaded(local);
      expect(ids(), ['first', ...remote]);
      final backup = await collections.exportCollectionsJson();
      final before = await link();
      expect(backup, isNot(contains(before.revision)));
      await LibraryCollectionsDatabase.replaceDatabaseFromBackup(
        db,
        jsonDecode(backup) as Map<String, dynamic>,
      );
      final restored = await link();
      expect(restored.toBackupJson(), before.toBackupJson());
      expect(restored.revision, isNot(before.revision));
      expect(
        await db.query('playlist_tracks', columns: ['track_key']),
        hasLength(2201),
      );
    },
  );

  test(
    'ZIP restores links offline and keeps them out of Mornye Link',
    () async {
      final directory = await linkSyncTempDirectory();
      final other = await collections.createPlaylist('Unlinked');
      await collections.applyExternalPlaylist(local, _remote([_song('a')]));
      final before = await link();
      final archive = await BackupService.writeBackupArchive(
        settings: const {},
        collections: const {},
        collectionsJson: await collections.exportCollectionsJson(),
        playlistCoverFiles: const {},
        extensions: const {},
        loadHistoryPage: (_, _) async => [],
        includeHistory: false,
        outputDirectory: directory,
        temporaryDirectory: directory,
      );
      final bundle = await BackupService.parseFile(
        archive.path,
        temporaryDirectory: directory,
      );
      addTearDown(bundle!.cleanup);
      final playlists = (bundle.collections['playlists'] as List)
          .cast<Map<String, dynamic>>();
      final unlinked = playlists.singleWhere((p) => p['id'] == other);
      expect(unlinked.containsKey('externalPlaylistLink'), isFalse);
      final linked = playlists.singleWhere((p) => p['id'] == local);
      expect(linked['externalPlaylistLink'], {
        'providerId': 'catalog',
        'providerName': 'Catalog',
        'remoteId': 'mix',
        'name': 'Road trip',
        'lastSync': before.lastSync.toUtc().toIso8601String(),
      });
      await collections.deletePlaylists([local, other]);
      await LibraryCollectionsDatabase.replaceDatabaseFromBackup(
        db,
        bundle.collections,
      );
      expect(fetches, 0);
      expect(extensions._starts, 0);
      expect((await readExternalPlaylistLinks(db)).keys, [local]);
      final page = await LinkCollectionSyncStore(
        () async => db,
      ).changesSince(0);
      final wire = jsonEncode(page.toJson('changes'));
      expect(wire, contains('My mix'));
      expect(wire, isNot(contains('Road trip')));
      expect(wire, isNot(contains('externalPlaylistLink')));
      await close();
      await open();
      expect((await link()).toBackupJson(), before.toBackupJson());
      await sync.checkAfterStartup();
      await collections.ensurePlaylistLoaded(local);
      expect(ids(), remote);
    },
  );

  test('legacy or invalid links restore the playlist unlinked', () async {
    await collections.applyExternalPlaylist(local, _remote([_song('a')]));
    final data =
        jsonDecode(await collections.exportCollectionsJson())
            as Map<String, dynamic>;
    final entry = (data['playlists'] as List).single as Map;
    final saved = entry.remove('externalPlaylistLink') as Map;
    for (final invalid in [
      null,
      'invalid',
      {...saved, 'remoteId': 'https://invalid'},
      {...saved, 'lastSync': 'bad'},
    ]) {
      if (invalid != null) entry['externalPlaylistLink'] = invalid;
      await LibraryCollectionsDatabase.replaceDatabaseFromBackup(db, data);
      expect(await readExternalPlaylistLinks(db), isEmpty);
      expect(
        (await db.query('playlist_tracks')).single['track_key'],
        'catalog:a',
      );
    }
  });

  test(
    'restore rejects an earlier in-flight sync with the same playlist ID',
    () async {
      await collections.applyExternalPlaylist(local, _remote([]));
      final data =
          jsonDecode(await collections.exportCollectionsJson())
              as Map<String, dynamic>;
      hold();
      final pending = refresh();
      await started!.future;
      await LibraryCollectionsDatabase.replaceDatabaseFromBackup(db, data);
      release!.complete();
      await expectLater(pending, throwsA(PlaylistSyncFailure.changed));
      expect(await db.query('playlist_tracks'), isEmpty);
      expect(await refresh(), 3);
    },
  );

  test('a failed link insert rolls back the whole restore', () async {
    await collections.applyExternalPlaylist(local, _remote([_song('a')]));
    final data =
        jsonDecode(await collections.exportCollectionsJson())
            as Map<String, dynamic>;
    await collections.addTrackToPlaylist(local, _song('kept'));
    final before = await link();
    await db.execute('''
      CREATE TRIGGER fail_link BEFORE INSERT ON external_playlist_links
      BEGIN SELECT RAISE(ABORT, 'disk full'); END
    ''');
    await expectLater(
      LibraryCollectionsDatabase.replaceDatabaseFromBackup(db, data),
      throwsA(isA<DatabaseException>()),
    );
    expect((await link()).revision, before.revision);
    final rows = await db.query('playlist_tracks', orderBy: 'rowid');
    expect(rows.map((row) => row['track_key']), ['catalog:a', 'catalog:kept']);
  });

  test(
    'a v3 database upgrades with playlist, cover and track intact',
    () async {
      await collections.addTrackToPlaylist(local, _song('kept'));
      await db.update('playlists', {'cover_image_path': 'cover.jpg'});
      await db.execute('DROP TABLE external_playlist_links');
      await db.execute('PRAGMA user_version = 3');
      await close();
      await open();
      expect(await db.getVersion(), 4);
      final columns = await db.rawQuery(
        'PRAGMA table_info(external_playlist_links)',
      );
      expect(columns.map((row) => row['name']), isNot(contains('observed')));
      expect(await readExternalPlaylistLinks(db), isEmpty);
      await collections.applyExternalPlaylist(local, _remote([_song('new')]));
      await collections.ensurePlaylistLoaded(local);
      expect(ids(), ['kept', 'new']);
      expect(playlist().coverImagePath, 'cover.jpg');
      expect(await db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
    },
  );
}
