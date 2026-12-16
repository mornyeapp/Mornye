import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/radio/radio_database.dart';
import 'package:mornye/services/radio/radio_station.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

RadioStation _station(String key, {String? name}) => RadioStation(
  id: 'radio:$key',
  name: name ?? 'Station $key',
  streamUrl: 'https://$key.example.com/live',
  tags: const ['news'],
  directoryId: key,
);

void main() {
  late Database database;
  late RadioDatabase store;
  final noon = DateTime(2026, 11, 25, 12);

  setUp(() async {
    sqfliteFfiInit();
    database = await RadioDatabase.openWithFactory(
      databaseFactoryFfi,
      inMemoryDatabasePath,
    );
    store = RadioDatabase.withDatabase(database);
  });

  tearDown(() => database.close());

  List<String> ids(List<RadioStation> stations) => [
    for (final station in stations) station.id,
  ];

  test('favorites keep the order they were added in', () async {
    await store.addFavorite(_station('a'));
    await store.addFavorites([_station('b'), _station('c')]);
    await store.addFavorite(_station('a', name: 'Renamed'));

    final favorites = await store.favorites();
    expect(ids(favorites), ['radio:a', 'radio:b', 'radio:c']);
    expect(favorites.first.name, 'Renamed');
    expect(favorites.first.tags, ['news']);
  });

  test('a new order is stored and removal keeps the rest', () async {
    await store.addFavorites([_station('a'), _station('b'), _station('c')]);

    await store.setFavoriteOrder(['radio:c', 'radio:a', 'radio:b']);
    expect(ids(await store.favorites()), ['radio:c', 'radio:a', 'radio:b']);

    // Saved ids left out of the order stay after the given ones.
    await store.setFavoriteOrder(['radio:b']);
    expect(ids(await store.favorites()), ['radio:b', 'radio:c', 'radio:a']);

    await store.removeFavorite('radio:c');
    await store.addFavorite(_station('d'));
    expect(ids(await store.favorites()), ['radio:b', 'radio:a', 'radio:d']);
  });

  test('recents are newest first and capped', () async {
    for (var i = 0; i < RadioDatabase.recentLimit + 5; i++) {
      await store.recordRecent(
        _station('s$i'),
        now: noon.add(Duration(minutes: i)),
      );
    }
    await store.recordRecent(
      _station('s10'),
      now: noon.add(const Duration(hours: 2)),
    );

    final recents = await store.recents();
    expect(recents.length, RadioDatabase.recentLimit);
    expect(recents.first.id, 'radio:s10');
    expect(recents[1].id, 'radio:s34');
    expect(ids(recents), isNot(contains('radio:s4')));
    expect(ids(recents), contains('radio:s5'));
    final rows = await database.query('recents');
    expect(rows.length, RadioDatabase.recentLimit);

    await store.removeRecent('radio:s10');
    expect((await store.recents()).first.id, 'radio:s34');
    await store.clearRecents();
    expect(await store.recents(), isEmpty);
  });

  test('station updates reach both lists', () async {
    await store.addFavorite(_station('a'));
    await store.recordRecent(_station('a'), now: noon);
    await store.recordRecent(_station('b'), now: noon);

    await store.updateStations([
      _station('a').copyWith(streamUrl: 'https://moved.example.com/a'),
      _station('z'),
    ]);

    expect(
      (await store.favorites()).single.streamUrl,
      'https://moved.example.com/a',
    );
    final recents = await store.recents();
    expect(
      recents.firstWhere((s) => s.id == 'radio:a').streamUrl,
      'https://moved.example.com/a',
    );
    expect(ids(recents), isNot(contains('radio:z')));
  });

  test('replaceAll restores both lists in the given order', () async {
    await store.addFavorite(_station('old'));
    await store.recordRecent(_station('old'), now: noon);

    await store.replaceAll(
      favorites: [_station('b'), _station('a'), _station('b')],
      recents: [_station('y'), _station('x')],
      now: noon,
    );

    expect(ids(await store.favorites()), ['radio:b', 'radio:a']);
    expect(ids(await store.recents()), ['radio:y', 'radio:x']);
  });

  test('a row that does not read as a station is skipped', () async {
    await store.addFavorite(_station('a'));
    await database.insert('favorites', {
      'station_id': 'radio:broken',
      'station_json': '{not json',
      'position': 5,
      'added_at': 0,
    });
    await database.insert('favorites', {
      'station_id': 'radio:empty',
      'station_json': '{}',
      'position': 6,
      'added_at': 0,
    });

    expect(ids(await store.favorites()), ['radio:a']);
  });
}
