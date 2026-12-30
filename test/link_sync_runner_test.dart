import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/services/library_collections_database.dart';
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/link/features/link_computer_permissions.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_host_router.dart';
import 'package:mornye/services/link/link_permissions.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/link/sync/link_collection_sync_store.dart';
import 'package:mornye/services/link/sync/link_history_sync_store.dart';
import 'package:mornye/services/link/sync/link_sync_handlers.dart';
import 'package:mornye/services/link/sync/link_sync_runner.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/utils/desktop_platform.dart';

import 'support/link_sync_support.dart';

const _settings = LinkSyncSettings(
  localDebounce: Duration(milliseconds: 20),
  messageDebounce: Duration(milliseconds: 10),
  historyInterval: Duration.zero,
  historyPeriod: Duration(hours: 1),
);

// Isolate manual sync counts from the desktop's independent edit notifier.
const _manual = LinkSyncSettings(localDebounce: Duration(hours: 1));

/// Routes the phone's requests to the desktop handlers over a JSON wire.
class _FakeClient implements LinkClientApi {
  _FakeClient(this._router, {this.state = LinkConnectionState.connected});

  final LinkHostRouter _router;
  final states = StreamController<LinkConnectionState>.broadcast();
  final pushed = StreamController<Map<String, dynamic>>.broadcast();
  final sent = <Map<String, dynamic>>[];
  final posts = <(String, Map<String, dynamic>)>[];
  LinkConnectionState state;
  int gets = 0;
  int? failGet;
  Future<void> Function(String op)? beforeReply;
  var _requests = 0;

  @override
  LinkServerRecord get server => const LinkServerRecord(
    serverId: 'desk-1',
    name: 'Desk',
    connectionId: 'connection-1',
    address: 'https://desk.local:47710',
    fingerprint: 'ab',
  );

  @override
  LinkConnectionState get connectionState => state;

  @override
  Stream<LinkConnectionState> get connectionStates => states.stream;

  @override
  Stream<Map<String, dynamic>> get messages => pushed.stream;

  @override
  void send(Map<String, dynamic> message) => sent.add(message);

  Future<Object?> _dispatch(String op, Map<String, dynamic> args) async =>
      linkJsonRoundTrip(
        await _router.dispatch(
          LinkRequest(
            requestId: 'r${_requests++}',
            op: op,
            deviceId: 'phone-device',
            args: args,
          ),
        ),
      );

  @override
  Future<Object?> get(String op, [Map<String, String> query = const {}]) async {
    if (gets++ == failGet) {
      throw const LinkException('timeout', 'dropped');
    }
    final reply = await _dispatch(op, {...query, '_method': 'GET'});
    await beforeReply?.call(op);
    return reply;
  }

  @override
  Future<Object?> post(String op, Map<String, dynamic> body) {
    final wire = linkJsonRoundTrip(body)! as Map<String, dynamic>;
    posts.add((op, wire));
    return _dispatch(op, {...wire, '_method': 'POST'});
  }

  @override
  Future<void> upload(
    String name,
    File file, {
    void Function(int sent)? onProgress,
    String? purpose,
  }) => throw UnimplementedError();

  Future<void> close() async {
    await states.close();
    await pushed.close();
  }
}

final _routerProvider = Provider<LinkHostRouter>((ref) {
  final router = ref.watch(linkHostRouterProvider);
  registerLinkSyncHandlers(router, ref);
  return router;
});

typedef _Side = ({
  ProviderContainer container,
  Database db,
  Database listening,
  CountingSyncDatabase collectionSync,
});

final _runner = linkSyncRunnerForServerProvider('desk-1');

extension on _Side {
  LibraryCollectionsNotifier get collections =>
      container.read(libraryCollectionsProvider.notifier);
  LinkComputerPermissionsNotifier get permissions =>
      container.read(linkComputerPermissionsProvider.notifier);
  LinkSyncStatus get status => container.read(_runner);
  Future<void> sync() => container.read(_runner.notifier).syncNow();

  _FakeClient connect(
    _Side desk, {
    LinkConnectionState state = LinkConnectionState.connected,
  }) {
    final client = _FakeClient(
      desk.container.read(_routerProvider),
      state: state,
    );
    addTearDown(client.close);
    container.read(linkActiveClientProvider.notifier).set(client);
    return client;
  }
}

Future<_Side> _side(
  String name, {
  bool desktop = false,
  LinkSyncSettings settings = _settings,
}) async {
  final directory = await linkSyncTempDirectory();
  final db = await openLinkCollectionsDatabase(directory, name);
  final collectionSync = CountingSyncDatabase(db);
  final listening = await openLinkListeningDatabase(directory, name);
  final container = ProviderContainer(
    overrides: [
      linkCollectionSyncStoreProvider.overrideWithValue(
        LinkCollectionSyncStore(() async => collectionSync),
      ),
      linkHistorySyncStoreProvider.overrideWithValue(
        LinkHistorySyncStore(() async => listening),
      ),
      libraryCollectionsProvider.overrideWith(
        () => LibraryCollectionsNotifier(
          database: LibraryCollectionsDatabase.withDatabase(db),
        ),
      ),
      linkSongTrackResolverProvider.overrideWithValue(
        (song) async => linkTrackFromSongInfo(song),
      ),
      linkSyncSettingsProvider.overrideWithValue(settings),
      linkHistoryFlushProvider.overrideWithValue(() async {}),
      linkClientForServerProvider.overrideWith(
        (ref, _) => ref.watch(linkActiveClientProvider),
      ),
    ],
  );
  addTearDown(container.dispose);
  if (desktop) container.read(_routerProvider);
  if (!desktop) {
    container.listen(_runner, (_, _) {});
  }
  return (
    container: container,
    db: db,
    listening: listening,
    collectionSync: collectionSync,
  );
}

Future<Set<String>> _keys(Database db, String table) async => {
  for (final row in await db.rawQuery('SELECT track_key FROM $table'))
    row['track_key']! as String,
};

Future<void> _eventually(Future<bool> Function() condition) async {
  for (var attempt = 0; attempt < 300; attempt++) {
    if (await condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('Timed out waiting for sync');
}

ListeningDelta _listen(String key, int milliseconds) => ListeningDelta(
  '2026-10-22',
  ListeningTrack(key: key, title: key, artist: 'Artist', album: 'Album'),
  milliseconds,
  1,
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    debugDesktopPlatformOverride = false;
  });
  tearDown(() => debugDesktopPlatformOverride = null);

  test('phone and desktop converge both ways and stay quiet after', () async {
    final desk = await _side('desk', desktop: true);
    final phone = await _side('phone');
    var announced = 0;
    desk.container
        .read(linkCollectionsChangedHookProvider.notifier)
        .set(() => announced++);
    final deskCollections = desk.collections;
    final phoneCollections = phone.collections;
    await phoneCollections.toggleLoved(linkTestTrack('a'));
    final playlistId = await phoneCollections.createPlaylist('Road');
    await phoneCollections.addTrackToPlaylist(playlistId, linkTestTrack('t1'));
    await deskCollections.toggleLoved(linkTestTrack('b'));
    await deskCollections.toggleFavoriteArtist(
      artistId: 'artist-1',
      providerId: 'example',
      name: 'Band',
    );
    await writeListeningDeltas(phone.listening, [_listen('/phone/x', 4000)]);
    await writeListeningDeltas(desk.listening, [_listen('/desk/y', 7000)]);

    final client = phone.connect(desk);
    await phone.sync();

    expect(await _keys(phone.db, 'loved_tracks'), {'example:a', 'example:b'});
    expect(await _keys(desk.db, 'loved_tracks'), {'example:a', 'example:b'});
    expect(await _keys(desk.db, 'playlist_tracks'), {'example:t1'});
    expect((await desk.db.query('playlists')).single['id'], playlistId);
    expect(await phone.db.query('favorite_artists'), hasLength(1));
    final phoneState = phone.container.read(libraryCollectionsProvider);
    expect(phoneState.containsLovedKey('example:b'), isTrue);
    expect(phoneState.favoriteArtists.single.name, 'Band');
    expect(
      client.sent,
      contains(equals({'type': LinkMessageTypes.collectionsChanged})),
    );
    expect(announced, greaterThan(0));

    // Only the phone's own changes travel up; desktop rows are not echoed.
    final phoneDevice = await phone.container
        .read(linkCollectionSyncStoreProvider)
        .deviceId();
    final pushedChanges = [
      for (final (op, body) in client.posts)
        if (op == LinkOps.collections)
          ...(body['changes'] as List).cast<Map<String, dynamic>>(),
    ];
    expect(pushedChanges.map((change) => change['origin']).toSet(), {
      phoneDevice,
    });

    final phoneTotals = await phone.listening.query('listening');
    expect(
      {for (final row in phoneTotals) row['track_key']: row['milliseconds']},
      {'/phone/x': 4000, '/desk/y': 7000},
    );
    final deskTotals = await desk.listening.query('listening');
    expect(deskTotals, hasLength(2));

    // Nothing new: a second sync pulls nothing and posts nothing.
    final posts = client.posts.length;
    final sent = client.sent.length;
    await phone.sync();
    expect(client.posts.length, posts);
    expect(client.sent.length, sent);

    // The desktop removes a song and announces it; the phone renames the
    // playlist locally. Both arrive.
    await deskCollections.removeLovedTracks(['example:a']);
    client.pushed.add({'type': LinkMessageTypes.collectionsChanged});
    await phoneCollections.renamePlaylist(playlistId, 'Coast');
    await _eventually(
      () async =>
          (await _keys(phone.db, 'loved_tracks')).length == 1 &&
          (await desk.db.query('playlists')).single['name'] == 'Coast',
    );
    expect(await _keys(phone.db, 'loved_tracks'), {'example:b'});
    await _eventually(() async => !phone.status.syncing);
    final status = phone.status;
    expect(status.serverId, 'desk-1');
    expect(status.lastSyncedMs, isNotNull);
    expect(status.error, isNull);
  });

  test('idle sync reads each collection state once and recovers from a '
      'replaced phone database', () async {
    final desk = await _side('desk', desktop: true, settings: _manual);
    final phone = await _side('phone', settings: _manual);
    final client = phone.connect(desk);
    await phone.sync();
    phone.collectionSync.reads = desk.collectionSync.reads = 0;
    await Future.wait(List.generate(8, (_) => phone.sync()));
    expect((phone.collectionSync.reads, desk.collectionSync.reads), (1, 1));
    expect(client.posts, isEmpty);

    // The saved send cursor belongs to a previous, larger phone database.
    final prefs = await SharedPreferences.getInstance();
    const cursor = 'link_sync_desk-1_collections_push';
    await prefs.setInt(cursor, 100);
    await phone.collections.toggleLoved(linkTestTrack('new'));
    await phone.sync();
    expect(await _keys(desk.db, 'loved_tracks'), {'example:new'});
    expect(prefs.getInt(cursor), 1);
    await phone.sync();
    expect(
      client.posts.where((post) => post.$1 == LinkOps.collections),
      hasLength(1),
    );
  });

  test('a change during the pull gets one follow-up sync', () async {
    final desk = await _side('desk', desktop: true, settings: _manual);
    final phone = await _side('phone', settings: _manual);
    final client = phone.connect(desk);
    await phone.sync();
    desk.collectionSync.reads = 0;
    client.beforeReply = (op) async {
      if (op != LinkOps.collections) return;
      client.beforeReply = null;
      await desk.collections.toggleLoved(linkTestTrack('during'));
      for (var i = 0; i < 8; i++) {
        unawaited(phone.sync());
      }
    };
    await phone.sync();
    expect(await _keys(phone.db, 'loved_tracks'), {'example:during'});
    // One idle page, then the sequence, changes and tracks on the next one.
    expect(desk.collectionSync.reads, 4);
  });

  test('a computer that may not sync is left alone until allowed', () async {
    final desk = await _side('desk', desktop: true);
    final phone = await _side('phone');
    await phone.collections.toggleLoved(linkTestTrack('a'));
    await phone.permissions.set('desk-1', {LinkPermission.settings});
    final client = phone.connect(desk);
    await phone.container.pump();
    expect(phone.status.serverId, client.server.serverId);
    await phone.sync();
    expect(client.posts, isEmpty);
    expect(await _keys(desk.db, 'loved_tracks'), isEmpty);

    // Given back, the sync it missed runs at once.
    await phone.permissions.set(client.server.serverId, LinkPermission.all);
    await _eventually(() async {
      final status = phone.status;
      return !status.syncing && status.lastSyncedMs != null;
    });
    expect(await _keys(desk.db, 'loved_tracks'), {'example:a'});
  });

  for (final revoke in [false, true]) {
    test(
      'a late sync stops after ${revoke ? "revocation" : "unlinking"}',
      () async {
        final desk = await _side('desk', desktop: true);
        final phone = await _side('phone');
        final client = phone.connect(desk);
        await phone.sync();
        await desk.collections.toggleLoved(linkTestTrack('late'));
        final requests = client.gets;
        client.beforeReply = (op) async {
          if (op != LinkOps.collections) return;
          if (revoke) {
            await phone.permissions.set('desk-1', {LinkPermission.settings});
          } else {
            phone.container.read(linkActiveClientProvider.notifier).set(null);
            await phone.container.pump();
          }
        };
        await phone.sync();
        expect(await _keys(phone.db, 'loved_tracks'), isEmpty);
        expect(client.gets, requests + 1);
        expect(phone.status.syncing, isFalse);
        expect(phone.status.error, isNull);

        client.beforeReply = null;
        if (revoke) {
          await phone.permissions.set('desk-1', LinkPermission.all);
        } else {
          phone.connect(desk);
        }
        await _eventually(
          () async =>
              phone.status.lastSyncedMs != null &&
              !phone.status.syncing &&
              (await _keys(phone.db, 'loved_tracks')).isNotEmpty,
        );
        expect(await _keys(phone.db, 'loved_tracks'), {'example:late'});
      },
    );
  }

  test('an interrupted pull resumes from the last applied page', () async {
    final desk = await _side('desk', desktop: true);
    final phone = await _side('phone');
    await LibraryCollectionsDatabase.withDatabase(
      desk.db,
    ).upsertLovedTracksBatch([
      for (var i = 0; i < 1200; i++)
        {
          'track_key': 'example:$i',
          'track_json': linkTestTrackJson('$i'),
          'added_at': DateTime.now().toIso8601String(),
        },
    ]);
    final client = phone.connect(desk, state: LinkConnectionState.disconnected)
      ..failGet = 1;

    // Disconnected: nothing happens.
    await phone.sync();
    expect(client.gets, 0);

    client.state = LinkConnectionState.connected;
    client.states.add(LinkConnectionState.connected);
    await _eventually(() async => phone.status.error != null);
    expect(await _keys(phone.db, 'loved_tracks'), hasLength(500));
    final prefs = await SharedPreferences.getInstance();
    final cursor = prefs.getInt('link_sync_desk-1_collections_pull');
    expect(cursor, 500);

    await phone.sync();
    expect(await _keys(phone.db, 'loved_tracks'), hasLength(1200));
    expect(phone.status.error, isNull);
    expect(
      prefs.getInt('link_sync_desk-1_collections_pull'),
      await desk.container.read(linkCollectionSyncStoreProvider).latestSeq(),
    );
  });

  test(
    'cover-only repairs run even after listening cursors have advanced',
    () async {
      final desk = await _side('desk', desktop: true);
      final phone = await _side('phone');
      await desk.container.read(linkHistorySyncStoreProvider).record([
        _listen('Song', 60000),
      ]);
      phone.connect(desk);
      await phone.sync();
      expect(
        (await phone.listening.query('listening')).single['artwork'],
        isNull,
      );
      final sequence = await desk.container
          .read(linkHistorySyncStoreProvider)
          .latestSeq();
      await desk.listening.rawUpdate('UPDATE listening SET artwork = ?', [
        'https://example.test/late.png',
      ]);
      await phone.sync();
      final row = (await phone.listening.query('listening')).single;
      expect(row['artwork'], 'https://example.test/late.png');
      expect(row['milliseconds'], 60000);
      expect(row['plays'], 1);
      expect(
        await desk.container.read(linkHistorySyncStoreProvider).latestSeq(),
        sequence,
      );
      expect(phone.status.error, isNull);
    },
  );

  test(
    'missing covers are looked for again only after new listening',
    () async {
      final desk = await _side('desk', desktop: true);
      final phone = await _side(
        'phone',
        settings: const LinkSyncSettings(
          historyPeriod: Duration(milliseconds: 20),
        ),
      );
      final desktop = desk.container.read(linkHistorySyncStoreProvider);
      await desktop.record([_listen('First', 60000)]);
      final client = phone.connect(desk);
      final ops = <String>[];
      client.beforeReply = (op) async => ops.add(op);
      int covers() => ops.where((op) => op == LinkOps.historyArtwork).length;
      int rounds() => ops.where((op) => op == LinkOps.history).length;
      await phone.sync();
      final first = covers();
      expect(first, greaterThan(0));
      final before = rounds();
      await _eventually(() async => rounds() > before + 3);
      expect(covers(), first);

      await desktop.record([_listen('Second', 60000)]);
      await _eventually(() async => covers() > first);
    },
  );

  test(
    'older desktops still sync statistics without the artwork endpoint',
    () async {
      final desk = await _side('desk', desktop: true);
      final phone = await _side('phone');
      final router = desk.container.read(_routerProvider);
      router.unregister(LinkOps.historyArtwork);
      await desk.container.read(linkHistorySyncStoreProvider).record([
        _listen('Song', 60000),
      ]);
      phone.connect(desk);
      await phone.sync();
      expect(
        (await phone.listening.query('listening')).single['milliseconds'],
        60000,
      );
      expect(phone.status.error, isNull);
    },
  );

  test('a failing history sync is not repeated by every edit', () async {
    final desk = await _side('desk', desktop: true);
    final phone = await _side(
      'phone',
      settings: const LinkSyncSettings(
        localDebounce: Duration(milliseconds: 20),
        historyInterval: Duration(hours: 1),
      ),
    );
    await phone.container.read(linkHistorySyncStoreProvider).record([
      _listen('Song', 60000),
    ]);
    final client = phone.connect(desk);
    var attempts = 0;
    client.beforeReply = (op) async {
      if (op != LinkOps.history) return;
      attempts++;
      throw const LinkException('timeout', 'dropped');
    };
    await phone.sync();
    expect(phone.status.error, isNotNull);
    final before = attempts;

    for (final id in ['first', 'second']) {
      await phone.collections.toggleLoved(linkTestTrack(id));
      await _eventually(
        () async =>
            (await _keys(desk.db, 'loved_tracks')).contains('example:$id') &&
            !phone.status.syncing,
      );
    }
    expect(attempts, before);

    // A new connection or Sync now does not wait, and nothing was skipped.
    client.beforeReply = null;
    await phone.sync();
    expect(phone.status.error, isNull);
    final heard = (await desk.listening.query('listening')).single;
    expect((heard['milliseconds'], heard['plays']), (60000, 1));
  });

  test('a replaced desktop database is pulled again from the start', () async {
    final desk = await _side('desk', desktop: true);
    final phone = await _side('phone');
    await desk.collections.toggleLoved(linkTestTrack('old'));
    phone.connect(desk);
    await phone.sync();
    expect(await _keys(phone.db, 'loved_tracks'), {'example:old'});

    // A fresh desktop database (new sync id, low sequence).
    final fresh = await _side('desk-new', desktop: true);
    await fresh.collections.toggleLoved(linkTestTrack('new'));
    phone.connect(fresh);
    await phone.sync();
    expect(await _keys(phone.db, 'loved_tracks'), {
      'example:old',
      'example:new',
    });
    expect(await _keys(fresh.db, 'loved_tracks'), {
      'example:old',
      'example:new',
    });
  });
}
