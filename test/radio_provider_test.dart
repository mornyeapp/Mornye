import 'dart:ui' show Locale;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/radio_provider.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/services/radio/radio_database.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

RadioStation _station(String key, {String? name, String? stream}) =>
    RadioStation(
      id: 'radio:$key',
      name: name ?? 'Station $key',
      streamUrl: stream ?? 'https://$key.example.com/live',
      directoryId: key,
    );

class _Directory extends RadioDirectory {
  _Directory()
    : super(client: MockClient((_) async => http.Response('[]', 200)));

  final clicks = <String>[];
  final asked = <List<String>>[];
  List<RadioStation> answer = const [];
  bool failClicks = false;

  @override
  Future<List<RadioStation>> byUuids(Iterable<String> uuids) async {
    asked.add(uuids.toList());
    return answer;
  }

  @override
  Future<void> reportClick(String uuid) async {
    clicks.add(uuid);
    if (failClicks) {
      throw const RadioDirectoryException(RadioDirectoryFailure.offline);
    }
  }
}

class _Player implements MusicPlayerController {
  final plays = <({List<PlayableMedia> items, int index})>[];

  @override
  Future<void> playAll(
    List<PlayableMedia> items, {
    int initialIndex = 0,
    Duration? initialPosition,
  }) async {
    plays.add((items: items, index: initialIndex));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Database database;
  late RadioDatabase store;
  late _Directory directory;
  late _Player player;
  late ProviderContainer container;

  ProviderContainer open() => ProviderContainer(
    overrides: [
      radioProvider.overrideWith(
        () => RadioNotifier(database: store, directory: directory),
      ),
      musicPlayerControllerProvider.overrideWithValue(player),
    ],
  );

  Future<RadioState> loaded(ProviderContainer container) async {
    container.read(radioProvider);
    for (var i = 0; i < 50 && !container.read(radioProvider).isLoaded; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    return container.read(radioProvider);
  }

  /// Lets the fire-and-forget writes of [RadioNotifier.play] land.
  Future<void> settle() async {
    for (var i = 0; i < 10; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  setUp(() async {
    sqfliteFfiInit();
    database = await RadioDatabase.openWithFactory(
      databaseFactoryFfi,
      inMemoryDatabasePath,
    );
    store = RadioDatabase.withDatabase(database);
    directory = _Directory();
    player = _Player();
    container = open();
  });

  tearDown(() async {
    container.dispose();
    await database.close();
  });

  List<String> ids(List<RadioStation> stations) => [
    for (final station in stations) station.id,
  ];

  test('loads saved stations and toggles a favorite', () async {
    await store.addFavorite(_station('a'));
    await store.recordRecent(_station('r'));
    final state = await loaded(container);
    expect(ids(state.favorites), ['radio:a']);
    expect(ids(state.recents), ['radio:r']);

    final notifier = container.read(radioProvider.notifier);
    expect(await notifier.toggleFavorite(_station('b')), isTrue);
    expect(container.read(radioProvider).isFavorite('radio:b'), isTrue);
    expect(await notifier.toggleFavorite(_station('a')), isFalse);
    expect(ids(container.read(radioProvider).favorites), ['radio:b']);
    expect(ids(await store.favorites()), ['radio:b']);
  });

  test('custom stations, rename, remove and reorder', () async {
    await loaded(container);
    final notifier = container.read(radioProvider.notifier);

    final custom = await notifier.addCustom('https://mine.example.com/s');
    expect(custom.name, 'mine.example.com');
    final again = await notifier.addCustom(
      'https://mine.example.com/s',
      name: 'Mine',
    );
    expect(again.id, custom.id);
    expect(again.name, 'Mine');
    await expectLater(
      notifier.addCustom('file:///music/x.mp3'),
      throwsFormatException,
    );

    await notifier.toggleFavorite(_station('a'));
    await notifier.toggleFavorite(_station('b'));
    expect(await notifier.rename('radio:a', '  Alpha  '), isTrue);
    expect(await notifier.rename('radio:a', '   '), isFalse);
    await notifier.reorderFavorites(0, 2);
    expect(ids(container.read(radioProvider).favorites), [
      'radio:a',
      'radio:b',
      custom.id,
    ]);
    await notifier.remove('radio:b');

    final state = container.read(radioProvider);
    expect(ids(state.favorites), ['radio:a', custom.id]);
    expect(state.favorites.first.name, 'Alpha');
    expect(ids(await store.favorites()), ids(state.favorites));
    expect((await store.favorites()).first.name, 'Alpha');
  });

  test('import adds new stations and export writes M3U', () async {
    await loaded(container);
    final notifier = container.read(radioProvider.notifier);
    await notifier.addCustom('https://one.example.com/', name: 'One');

    final added = await notifier.importStations(
      parseStationList(
        '#EXTM3U\n'
        '#EXTINF:-1,One again\n'
        'https://one.example.com/\n'
        '#EXTINF:-1,Two\n'
        'https://two.example.com/\n',
      ),
    );

    expect(added, 1);
    expect(
      await notifier.exportFavoritesM3u(),
      '#EXTM3U\n'
      '#EXTINF:-1,One\n'
      'https://one.example.com/\n'
      '#EXTINF:-1,Two\n'
      'https://two.example.com/\n',
    );
  });

  test('play queues the given stations and records the start', () async {
    await loaded(container);
    final favorites = [_station('a'), _station('b'), _station('c')];

    await container
        .read(radioProvider.notifier)
        .play(favorites[1], among: favorites);
    await settle();

    final play = player.plays.single;
    expect(play.index, 1);
    expect(play.items.map((item) => item.id), [
      'radio:a',
      'radio:b',
      'radio:c',
    ]);
    expect(play.items.every((item) => item.kind == MediaKind.radio), isTrue);
    expect(directory.clicks, ['b']);
    expect(ids(container.read(radioProvider).recents), ['radio:b']);
    expect(ids(await store.recents()), ['radio:b']);

    // Next in the player: the integration reports the new station.
    container.read(radioProvider.notifier).noteStarted('radio:c');
    await settle();
    expect(directory.clicks, ['b', 'c']);
    expect(ids(container.read(radioProvider).recents), ['radio:c', 'radio:b']);
  });

  test(
    'a station outside among plays alone; a custom one sends no report',
    () async {
      await loaded(container);
      directory.failClicks = true;
      final custom = RadioStation.custom('https://mine.example.com/');

      await container
          .read(radioProvider.notifier)
          .play(custom, among: [_station('a')]);
      await container.read(radioProvider.notifier).play(_station('d'));
      await settle();

      expect(player.plays.first.items.single.id, custom.id);
      expect(player.plays.last.items.single.id, 'radio:d');
      expect(directory.clicks, ['d']);
      expect(ids(container.read(radioProvider).recents), [
        'radio:d',
        custom.id,
      ]);
    },
  );

  test('refresh takes moved streams and keeps the listener names', () async {
    await loaded(container);
    final notifier = container.read(radioProvider.notifier);
    await notifier.toggleFavorite(_station('a'));
    await notifier.toggleFavorite(_station('b'));
    await notifier.addCustom('https://mine.example.com/');
    await notifier.rename('radio:a', 'My Station');
    directory.answer = [
      _station(
        'a',
        name: 'Directory Name',
        stream: 'https://moved.example.com/a',
      ),
      _station('b'),
    ];

    expect(await notifier.refreshFavorites(), 1);

    expect(directory.asked.single, unorderedEquals(['a', 'b']));
    final a = container.read(radioProvider).stationById('radio:a')!;
    expect(a.name, 'My Station');
    expect(a.streamUrl, 'https://moved.example.com/a');
    expect(
      (await store.favorites()).first.streamUrl,
      'https://moved.example.com/a',
    );
  });

  test('backup JSON round trip replaces both lists', () async {
    await loaded(container);
    final notifier = container.read(radioProvider.notifier);
    await notifier.toggleFavorite(_station('a'));
    await notifier.toggleFavorite(_station('b'));
    await notifier.recordPlayed(_station('r'));
    final json = await notifier.exportJson();
    await notifier.clearRecents();
    await notifier.remove('radio:a');

    await notifier.restoreFromBackup({
      ...json,
      'favorites': [...json['favorites'] as List, 'junk'],
    });

    final state = container.read(radioProvider);
    expect(json['version'], RadioNotifier.backupVersion);
    expect(ids(state.favorites), ['radio:a', 'radio:b']);
    expect(ids(state.recents), ['radio:r']);
    expect(ids(await store.favorites()), ['radio:a', 'radio:b']);
  });

  test('the listener country comes from the locale', () {
    expect(radioCountryCodeFor(const Locale('id', 'ID')), 'ID');
    expect(radioCountryCodeFor(const Locale('en', 'gb')), 'GB');
    expect(radioCountryCodeFor(const Locale('en')), isEmpty);
    expect(radioCountryCodeFor(const Locale('es', '419')), isEmpty);
    expect(radioCountryCodeFor(null), isEmpty);
  });

  test('top stations pick the worldwide or the country call', () async {
    final calls = <Uri>[];
    final client = RadioDirectory(
      poolHost: 'all.api.example.com',
      client: MockClient((request) async {
        calls.add(request.url);
        if (request.url.path == '/json/servers') {
          return http.Response('[]', 200);
        }
        return http.Response('[]', 200);
      }),
    );
    final scope = ProviderContainer(
      overrides: [radioDirectoryProvider.overrideWithValue(client)],
    );
    addTearDown(scope.dispose);

    for (final request in const [
      RadioTopRequest(limit: 5),
      RadioTopRequest(countryCode: 'ex', order: RadioStationOrder.votes),
    ]) {
      final keep = scope.listen(radioTopStationsProvider(request), (_, _) {});
      await scope.read(radioTopStationsProvider(request).future);
      keep.close();
    }

    expect(calls[1].path, '/json/stations/topclick/5');
    expect(calls.last.path, '/json/stations/search');
    expect(calls.last.queryParameters['countrycode'], 'EX');
    expect(calls.last.queryParameters['order'], 'votes');
  });
}
