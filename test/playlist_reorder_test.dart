import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/services/library_collections_database.dart';

import 'support/link_sync_support.dart';

ProviderContainer _container(LibraryCollectionsDatabase database) {
  final container = ProviderContainer(
    overrides: [
      libraryCollectionsProvider.overrideWith(
        () => LibraryCollectionsNotifier(database: database),
      ),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

List<String> _order(ProviderContainer container, String playlistId) => [
  for (final entry
      in container
          .read(libraryCollectionsProvider)
          .playlistById(playlistId)!
          .tracks)
    entry.track.id,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('a reorder persists, syncs and keeps later additions last', () async {
    final directory = await linkSyncTempDirectory();
    final db = await openLinkCollectionsDatabase(directory, 'reorder');
    final database = LibraryCollectionsDatabase.withDatabase(db);
    final container = _container(database);
    final notifier = container.read(libraryCollectionsProvider.notifier);

    final id = await notifier.createPlaylist('Mix');
    // One batch shares a single stamp, so only rowid orders these tracks.
    await notifier.addTracksToPlaylist(id, [
      for (final id in ['a', 'b', 'c', 'd']) linkTestTrack(id),
    ]);
    final keys = [
      for (final entry
          in container
              .read(libraryCollectionsProvider)
              .playlistById(id)!
              .tracks)
        entry.key,
    ];
    final syncedBefore =
        (await db.rawQuery(
              'SELECT MAX(seq) AS seq FROM link_sync_changes',
            )).first['seq']!
            as int;

    expect(
      await notifier.reorderPlaylistTracks(id, [
        keys[2],
        keys[0],
        keys[3],
        keys[1],
      ]),
      isTrue,
    );
    expect(_order(container, id), ['c', 'a', 'd', 'b']);
    await notifier.addTrackToPlaylist(id, linkTestTrack('e'));
    expect(_order(container, id), ['c', 'a', 'd', 'b', 'e']);

    final reloaded = _container(database);
    await reloaded
        .read(libraryCollectionsProvider.notifier)
        .ensurePlaylistLoaded(id);
    expect(_order(reloaded, id), ['c', 'a', 'd', 'b', 'e']);

    final stamps = (await db.rawQuery(
      'SELECT added_at FROM playlist_tracks WHERE playlist_id = ? '
      'ORDER BY added_at, rowid',
      [id],
    )).map((row) => row['added_at']! as String).toList();
    expect(stamps.toSet(), hasLength(5));
    final changes = await db.rawQuery(
      "SELECT key FROM link_sync_changes WHERE kind = 'playlistTrack' "
      'AND scope = ? AND seq > ?',
      [id, syncedBefore],
    );
    expect(changes, hasLength(5));
  });

  test('songs taken out go back to their places', () async {
    final directory = await linkSyncTempDirectory();
    final db = await openLinkCollectionsDatabase(directory, 'taken');
    final database = LibraryCollectionsDatabase.withDatabase(db);
    final container = _container(database);
    final notifier = container.read(libraryCollectionsProvider.notifier);
    final id = await notifier.createPlaylist('Mix');
    // One batch shares a single stamp, so only rowid orders these tracks.
    await notifier.addTracksToPlaylist(id, [
      for (final id in ['a', 'b', 'c', 'd', 'e']) linkTestTrack(id),
    ]);
    List<String> keys(Iterable<String> ids) => [
      for (final id in ids) trackCollectionKey(linkTestTrack(id)),
    ];

    final taken = await notifier.takeTracksOutOfPlaylist(
      id,
      keys(['b', 'd', 'missing']),
    );
    expect(taken.count, 2);
    expect(_order(container, id), ['a', 'c', 'e']);
    // One arrives in the meantime, one is put back by hand.
    await notifier.addTrackToPlaylist(id, linkTestTrack('f'));
    await notifier.addTrackToPlaylist(id, linkTestTrack('d'));

    expect(await notifier.putTracksBackInPlaylist(id, taken), 1);
    expect(_order(container, id), ['a', 'b', 'c', 'd', 'e', 'f']);
    expect(await notifier.putTracksBackInPlaylist(id, taken), 0);
    expect(
      (await notifier.takeTracksOutOfPlaylist(id, keys(['missing']))).count,
      0,
    );

    final reloaded = _container(database);
    await reloaded
        .read(libraryCollectionsProvider.notifier)
        .ensurePlaylistLoaded(id);
    expect(_order(reloaded, id), ['a', 'b', 'c', 'd', 'e', 'f']);
  });

  test('a song can leave every position it has', () async {
    final directory = await linkSyncTempDirectory();
    final db = await openLinkCollectionsDatabase(directory, 'positions');
    final container = _container(LibraryCollectionsDatabase.withDatabase(db));
    final notifier = container.read(libraryCollectionsProvider.notifier);
    final id = await notifier.createPlaylist('Set');
    await notifier.addTracksToPlaylist(id, [
      for (final id in ['a', 'b', 'a', 'c', 'a']) linkTestTrack(id),
    ], preserveOccurrences: true);
    expect(_order(container, id), ['a', 'b', 'a', 'c', 'a']);

    final taken = await notifier.takeTracksOutOfPlaylist(id, [
      trackCollectionKey(linkTestTrack('a')),
    ], everyPosition: true);
    expect(taken.count, 3);
    expect(_order(container, id), ['b', 'c']);
    expect(await notifier.putTracksBackInPlaylist(id, taken), 3);
    expect(_order(container, id), ['a', 'b', 'a', 'c', 'a']);
  });

  test('a pocket shows the songs added last', () async {
    final directory = await linkSyncTempDirectory();
    final db = await openLinkCollectionsDatabase(directory, 'newest');
    final database = LibraryCollectionsDatabase.withDatabase(db);
    final notifier = _container(
      database,
    ).read(libraryCollectionsProvider.notifier);
    final long = await notifier.createPlaylist('Long');
    final short = await notifier.createPlaylist('Short');
    final empty = await notifier.createPlaylist('Empty');
    await notifier.addTracksToPlaylist(long, [
      for (var i = 0; i < 40; i++) linkTestTrack('l$i'),
    ]);
    await notifier.addTracksToPlaylist(short, [linkTestTrack('s')]);
    await db.update(
      'playlist_tracks',
      {'track_json': 'unreadable'},
      where: 'track_key = ?',
      whereArgs: [trackCollectionKey(linkTestTrack('l38'))],
    );

    final songs = await database.loadPlaylistPocketSongs();
    expect(songs.keys, unorderedEquals([long, short]));
    expect(songs[long]!.newest.map((song) => song.id), ['l39', 'l37']);
    expect(songs[short]!.newest.single.id, 's');
    expect(songs[short]!.lastAdded, isNotNull);
    expect(songs[empty], isNull);
  });

  test('a reorder must name every track exactly once', () async {
    final directory = await linkSyncTempDirectory();
    final db = await openLinkCollectionsDatabase(directory, 'invalid');
    final container = _container(LibraryCollectionsDatabase.withDatabase(db));
    final notifier = container.read(libraryCollectionsProvider.notifier);
    final id = await notifier.createPlaylist('Mix');
    await notifier.addTracksToPlaylist(id, [
      linkTestTrack('a'),
      linkTestTrack('b'),
    ]);
    final keys = [
      for (final entry
          in container
              .read(libraryCollectionsProvider)
              .playlistById(id)!
              .tracks)
        entry.key,
    ];

    for (final order in [
      [keys[1]],
      [keys[1], keys[1]],
      [keys[1], 'missing'],
      keys,
    ]) {
      expect(await notifier.reorderPlaylistTracks(id, order), isFalse);
    }
    expect(_order(container, id), ['a', 'b']);
  });

  for (final mode in [
    LibraryTracksFolderMode.loved,
    LibraryTracksFolderMode.wishlist,
  ]) {
    test(
      '${mode.name} order survives reload, syncs and keeps new songs first',
      () async {
        final directory = await linkSyncTempDirectory();
        final db = await openLinkCollectionsDatabase(directory, mode.name);
        final database = LibraryCollectionsDatabase.withDatabase(db);
        final container = _container(database);
        final notifier = container.read(libraryCollectionsProvider.notifier);
        final tracks = [
          for (final id in ['a', 'b', 'c', 'd']) linkTestTrack(id),
        ];
        if (mode == LibraryTracksFolderMode.loved) {
          await notifier.toggleLovedTracks(tracks);
        } else {
          for (final track in tracks) {
            await notifier.toggleWishlist(track);
          }
        }
        List<CollectionTrackEntry> entries(ProviderContainer c) =>
            mode == LibraryTracksFolderMode.loved
            ? c.read(libraryCollectionsProvider).loved
            : c.read(libraryCollectionsProvider).wishlist;
        final byId = {
          for (final entry in entries(container)) entry.track.id: entry,
        };
        final before =
            (await db.rawQuery(
                  'SELECT MAX(seq) AS seq FROM link_sync_changes',
                )).first['seq']!
                as int;
        expect(
          await notifier.reorderSavedTracks(mode, [
            for (final id in ['c', 'a', 'd', 'b']) byId[id]!.key,
          ]),
          isTrue,
        );
        expect(entries(container).map((e) => e.track.id), ['c', 'a', 'd', 'b']);
        if (mode == LibraryTracksFolderMode.loved) {
          await notifier.toggleLovedTracks([linkTestTrack('e')]);
        } else {
          await notifier.toggleWishlist(linkTestTrack('e'));
        }
        final reloaded = _container(database);
        await reloaded
            .read(libraryCollectionsProvider.notifier)
            .ensurePlaylistLoaded('unused');
        expect(entries(reloaded).map((e) => e.track.id), [
          'e',
          'c',
          'a',
          'd',
          'b',
        ]);
        final changes = await db.rawQuery(
          'SELECT key FROM link_sync_changes WHERE kind = ? AND seq > ?',
          [mode.name, before],
        );
        expect(changes, hasLength(5));
        final stable = entries(reloaded).map((e) => e.key).toList();
        final restored = reloaded.read(libraryCollectionsProvider.notifier);
        expect(
          await restored.reorderSavedTracks(mode, [stable.first]),
          isFalse,
        );
        expect(
          await restored.reorderSavedTracks(mode, [
            for (final _ in stable) stable.first,
          ]),
          isFalse,
        );
        expect(await restored.reorderSavedTracks(mode, stable), isFalse);
        expect(entries(reloaded).map((e) => e.track.id), [
          'e',
          'c',
          'a',
          'd',
          'b',
        ]);
      },
    );
  }
}
