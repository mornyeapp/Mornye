import 'dart:async';
import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/providers/music_player_provider.dart'
    show musicPlayerControllerProvider;
import 'package:mornye/services/radio/radio_database.dart';
import 'package:mornye/services/radio/radio_directory.dart';
import 'package:mornye/services/radio/radio_station.dart';
import 'package:mornye/services/radio/radio_station_lists.dart';
import 'package:mornye/utils/logger.dart';

export 'package:mornye/services/radio/radio_directory.dart';
export 'package:mornye/services/radio/radio_station.dart';
export 'package:mornye/services/radio/radio_station_lists.dart';

final _log = AppLogger('Radio');

/// The listener's favorite stations, in its order, and its recent ones,
/// newest first.
@immutable
class RadioState {
  RadioState({
    this.favorites = const [],
    this.recents = const [],
    this.isLoaded = false,
  }) : _favoriteIds = {for (final station in favorites) station.id};

  final List<RadioStation> favorites;
  final List<RadioStation> recents;
  final bool isLoaded;
  final Set<String> _favoriteIds;

  bool isFavorite(String stationId) => _favoriteIds.contains(stationId);

  /// The saved copy of [stationId], from the favorites first.
  RadioStation? stationById(String stationId) {
    for (final station in favorites) {
      if (station.id == stationId) return station;
    }
    for (final station in recents) {
      if (station.id == stationId) return station;
    }
    return null;
  }

  RadioState copyWith({
    List<RadioStation>? favorites,
    List<RadioStation>? recents,
    bool? isLoaded,
  }) => RadioState(
    favorites: favorites ?? this.favorites,
    recents: recents ?? this.recents,
    isLoaded: isLoaded ?? this.isLoaded,
  );
}

class RadioNotifier extends Notifier<RadioState> {
  RadioNotifier({RadioDatabase? database, RadioDirectory? directory})
    : _db = database ?? RadioDatabase.instance,
      _givenDirectory = directory;

  static const backupVersion = 1;

  final RadioDatabase _db;
  final RadioDirectory? _givenDirectory;
  Future<void>? _loadFuture;
  Future<void> _mutationTail = Future<void>.value();

  /// The stations of the queue [play] started last, so a station reached
  /// with Next can be recorded through [noteStarted].
  final Map<String, RadioStation> _queued = {};

  RadioDirectory get _directory =>
      _givenDirectory ?? ref.read(radioDirectoryProvider);

  /// Runs after the preceding write and publishes only what it stored. A
  /// failed write does not block the next.
  Future<T> _mutate<T>(Future<T> Function() mutation) {
    final operation = _mutationTail.then((_) async {
      await _ensureLoaded();
      if (!ref.mounted) throw StateError('Radio provider was disposed');
      return mutation();
    });
    _mutationTail = operation.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {},
    );
    return operation;
  }

  @override
  RadioState build() {
    _loadFuture = _load();
    return RadioState();
  }

  Future<void> _load() async {
    try {
      final favorites = await _db.favorites();
      final recents = await _db.recents();
      if (!ref.mounted) return;
      state = RadioState(
        favorites: List.unmodifiable(favorites),
        recents: List.unmodifiable(recents),
        isLoaded: true,
      );
    } catch (error, stack) {
      _log.e('Failed to load radio stations', error, stack);
      if (ref.mounted) state = state.copyWith(isLoaded: true);
    }
  }

  Future<void> _ensureLoaded() async {
    if (!ref.mounted || state.isLoaded) return;
    await (_loadFuture ?? _load());
  }

  /// Saves or unsaves [station]; returns whether it is a favorite now.
  Future<bool> toggleFavorite(RadioStation station) => _mutate(() async {
    if (state.isFavorite(station.id)) {
      await _db.removeFavorite(station.id);
      state = state.copyWith(favorites: _without(state.favorites, station.id));
      return false;
    }
    await _db.addFavorite(station);
    state = state.copyWith(
      favorites: List.unmodifiable([...state.favorites, station]),
    );
    return true;
  });

  /// Saves the station at [url] as a favorite and returns it. A link saved
  /// before is returned as saved, renamed when [name] is given. Throws a
  /// [FormatException] when [url] is not an http or https link.
  Future<RadioStation> addCustom(String url, {String? name}) async {
    final station = RadioStation.custom(url, name: name);
    final given = RadioStation.tidyName(name ?? '');
    return _mutate(() async {
      final saved = _favorite(station.id);
      if (saved == null) {
        await _db.addFavorite(station);
        state = state.copyWith(
          favorites: List.unmodifiable([...state.favorites, station]),
        );
        return station;
      }
      if (given.isEmpty || given == saved.name) return saved;
      final renamed = saved.copyWith(name: given);
      await _db.updateStations([renamed]);
      _publishUpdated({renamed.id: renamed});
      return renamed;
    });
  }

  /// Gives [stationId] the listener's own [name] in both lists. A blank
  /// name changes nothing. Returns whether a station was renamed.
  Future<bool> rename(String stationId, String name) => _mutate(() async {
    final tidy = RadioStation.tidyName(name);
    final saved = state.stationById(stationId);
    if (tidy.isEmpty || saved == null || saved.name == tidy) return false;
    final renamed = saved.copyWith(name: tidy);
    await _db.updateStations([renamed]);
    _publishUpdated({renamed.id: renamed});
    return true;
  });

  /// Removes [stationId] from the favorites.
  Future<void> remove(String stationId) => _mutate(() async {
    if (!state.isFavorite(stationId)) return;
    await _db.removeFavorite(stationId);
    state = state.copyWith(favorites: _without(state.favorites, stationId));
  });

  /// Removes [stationId] from the recent stations.
  Future<void> removeRecent(String stationId) => _mutate(() async {
    await _db.removeRecent(stationId);
    state = state.copyWith(recents: _without(state.recents, stationId));
  });

  /// Moves the favorite at [oldIndex] so it ends at [newIndex] in the new
  /// order (an index already adjusted for the removal).
  Future<void> reorderFavorites(int oldIndex, int newIndex) =>
      _mutate(() async {
        final favorites = [...state.favorites];
        if (oldIndex < 0 || oldIndex >= favorites.length) return;
        final target = newIndex.clamp(0, favorites.length - 1);
        if (target == oldIndex) return;
        favorites.insert(target, favorites.removeAt(oldIndex));
        await _db.setFavoriteOrder([for (final s in favorites) s.id]);
        state = state.copyWith(favorites: List.unmodifiable(favorites));
      });

  /// Adds the [stations] not saved yet to the end of the favorites, for a
  /// station list import. Returns how many were added.
  Future<int> importStations(List<RadioStation> stations) => _mutate(() async {
    final seen = {for (final station in state.favorites) station.id};
    final added = [
      for (final station in stations)
        if (seen.add(station.id)) station,
    ];
    if (added.isEmpty) return 0;
    await _db.addFavorites(added);
    state = state.copyWith(
      favorites: List.unmodifiable([...state.favorites, ...added]),
    );
    return added.length;
  });

  /// The favorites as M3U text.
  Future<String> exportFavoritesM3u() async {
    await _ensureLoaded();
    return buildStationsM3u(state.favorites);
  }

  Future<void> clearRecents() => _mutate(() async {
    await _db.clearRecents();
    state = state.copyWith(recents: const []);
  });

  /// Reads the saved directory stations again and takes over streams and
  /// icons that moved. The listener's names are kept. Returns how many
  /// stations changed; directory failures throw [RadioDirectoryException].
  Future<int> refreshFavorites() async {
    await _ensureLoaded();
    final uuids = {
      for (final station in [...state.favorites, ...state.recents])
        ?station.directoryId,
    };
    if (uuids.isEmpty) return 0;
    final fresh = {
      for (final station in await _directory.byUuids(uuids))
        station.id: station,
    };
    if (!ref.mounted) return 0;
    return _mutate(() async {
      final changed = <String, RadioStation>{};
      for (final saved in [...state.favorites, ...state.recents]) {
        final current = fresh[saved.id];
        if (current == null || changed.containsKey(saved.id)) continue;
        final updated = saved.copyWith(
          streamUrl: current.streamUrl,
          artUrl: current.artUrl.isEmpty ? null : current.artUrl,
          region: current.region.isEmpty ? null : current.region,
          codec: current.codec,
          bitrate: current.bitrate,
          hls: current.hls,
        );
        if (updated.streamUrl != saved.streamUrl ||
            updated.artUrl != saved.artUrl ||
            updated.region != saved.region ||
            updated.codec != saved.codec ||
            updated.bitrate != saved.bitrate ||
            updated.hls != saved.hls) {
          changed[saved.id] = updated;
        }
      }
      if (changed.isEmpty) return 0;
      await _db.updateStations(changed.values);
      _publishUpdated(changed);
      return changed.length;
    });
  }

  /// Puts [station] first in the recent stations.
  Future<void> recordPlayed(RadioStation station) => _mutate(() async {
    await _db.recordRecent(station);
    state = state.copyWith(
      recents: List.unmodifiable(
        [
          station,
          ...state.recents.where((saved) => saved.id != station.id),
        ].take(RadioDatabase.recentLimit),
      ),
    );
  });

  /// Plays [station]: as part of [among] (for example the favorites, so
  /// Next and Previous change station) when it holds the station, else
  /// alone. Records it in the recent stations and reports the start to the
  /// directory without waiting for either.
  Future<void> play(RadioStation station, {List<RadioStation>? among}) async {
    final queue = <RadioStation>[];
    final ids = <String>{};
    if (among != null && among.any((entry) => entry.id == station.id)) {
      for (final entry in among) {
        if (!ids.add(entry.id)) continue;
        queue.add(entry.id == station.id ? station : entry);
      }
    } else {
      queue.add(station);
    }
    _queued
      ..clear()
      ..addEntries(queue.map((entry) => MapEntry(entry.id, entry)));
    final controller = ref.read(musicPlayerControllerProvider);
    _noteStarted(station);
    await controller.playAll([
      for (final entry in queue) entry.toPlayable(),
    ], initialIndex: queue.indexWhere((entry) => entry.id == station.id));
  }

  /// Records a station the player moved to by itself (Next, Previous) and
  /// reports it to the directory. [stationId] is a queue item's
  /// collection id; unknown ids are skipped.
  void noteStarted(String stationId) {
    final station = _queued[stationId] ?? state.stationById(stationId);
    if (station != null) _noteStarted(station);
  }

  /// Records [station], started outside the app's pages (a car), and
  /// reports it to the directory.
  void noteStation(RadioStation station) => _noteStarted(station);

  void _noteStarted(RadioStation station) {
    unawaited(
      recordPlayed(station).catchError((Object error, StackTrace stack) {
        _log.w('Could not record a recent station: $error');
      }),
    );
    final uuid = station.directoryId;
    if (uuid == null) return;
    unawaited(
      _directory.reportClick(uuid).catchError((Object error) {
        // The report only feeds the directory's popularity.
      }),
    );
  }

  /// Both lists for the app's backup.
  Future<Map<String, dynamic>> exportJson() async {
    await _ensureLoaded();
    return {
      'version': backupVersion,
      'favorites': [for (final station in state.favorites) station.toJson()],
      'recents': [for (final station in state.recents) station.toJson()],
    };
  }

  /// Replaces both lists with the [json] [exportJson] wrote. Entries that
  /// do not read as stations are skipped.
  Future<void> restoreFromBackup(Map<String, dynamic> json) =>
      _mutate(() async {
        List<RadioStation> stations(Object? raw) => [
          if (raw is List)
            for (final entry in raw) ?RadioStation.fromJson(entry),
        ];
        await _db.replaceAll(
          favorites: stations(json['favorites']),
          recents: stations(json['recents']),
        );
        await _load();
      });

  RadioStation? _favorite(String stationId) {
    for (final station in state.favorites) {
      if (station.id == stationId) return station;
    }
    return null;
  }

  void _publishUpdated(Map<String, RadioStation> updated) {
    List<RadioStation> apply(List<RadioStation> stations) => List.unmodifiable([
      for (final station in stations) updated[station.id] ?? station,
    ]);
    for (final entry in updated.entries) {
      if (_queued.containsKey(entry.key)) _queued[entry.key] = entry.value;
    }
    state = state.copyWith(
      favorites: apply(state.favorites),
      recents: apply(state.recents),
    );
  }

  static List<RadioStation> _without(
    List<RadioStation> stations,
    String stationId,
  ) => List.unmodifiable(stations.where((station) => station.id != stationId));
}

final radioProvider = NotifierProvider<RadioNotifier, RadioState>(
  RadioNotifier.new,
);

/// Plays [station] through the player; see [RadioNotifier.play]. Code
/// holding a [Ref] calls `ref.read(radioProvider.notifier).play` instead.
Future<void> playStation(
  WidgetRef ref,
  RadioStation station, {
  List<RadioStation>? among,
}) => ref.read(radioProvider.notifier).play(station, among: among);

/// The one directory client of the app.
final radioDirectoryProvider = Provider<RadioDirectory>((ref) {
  final directory = RadioDirectory();
  ref.onDispose(directory.close);
  return directory;
});

/// Directory stations matching a search.
final radioSearchProvider = FutureProvider.autoDispose
    .family<List<RadioStation>, RadioStationQuery>(
      (ref, query) => ref.watch(radioDirectoryProvider).search(query),
      retry: (_, _) => null,
    );

/// What [radioTopStationsProvider] lists: the top of [countryCode], or of
/// the world when it is empty.
@immutable
class RadioTopRequest {
  const RadioTopRequest({
    this.countryCode = '',
    this.order = RadioStationOrder.clicks,
    this.limit = 50,
  });

  final String countryCode;
  final RadioStationOrder order;
  final int limit;

  @override
  bool operator ==(Object other) =>
      other is RadioTopRequest &&
      other.countryCode == countryCode &&
      other.order == order &&
      other.limit == limit;

  @override
  int get hashCode => Object.hash(countryCode, order, limit);
}

/// The most played or voted stations of a country or of the world.
final radioTopStationsProvider = FutureProvider.autoDispose
    .family<List<RadioStation>, RadioTopRequest>((ref, request) {
      final directory = ref.watch(radioDirectoryProvider);
      final country = request.countryCode.trim();
      if (country.isNotEmpty) {
        return directory.topInCountry(
          country,
          order: request.order,
          limit: request.limit,
        );
      }
      return switch (request.order) {
        RadioStationOrder.clicks => directory.topByClicks(limit: request.limit),
        RadioStationOrder.votes => directory.topByVotes(limit: request.limit),
        _ => directory.search(
          RadioStationQuery(order: request.order, limit: request.limit),
        ),
      };
    }, retry: (_, _) => null);

/// Directory stations carrying a tag, most played first.
final radioTagStationsProvider = FutureProvider.autoDispose
    .family<List<RadioStation>, String>(
      (ref, tag) => ref.watch(radioDirectoryProvider).byTag(tag),
      retry: (_, _) => null,
    );

/// Every country with stations, largest first.
final radioCountriesProvider = FutureProvider.autoDispose<List<RadioCountry>>(
  (ref) => ref.watch(radioDirectoryProvider).countries(),
  retry: (_, _) => null,
);

/// The tags carried by the most stations.
final radioTagsProvider = FutureProvider.autoDispose<List<RadioTag>>(
  (ref) => ref.watch(radioDirectoryProvider).tags(),
  retry: (_, _) => null,
);

/// The listener's country code from the device locale, or empty for
/// worldwide.
final radioListenerCountryProvider = Provider<String>(
  (ref) => radioCountryCodeFor(PlatformDispatcher.instance.locale),
);

/// The upper-case country code of [locale], or empty (worldwide) when it
/// names none.
String radioCountryCodeFor(Locale? locale) {
  final code = locale?.countryCode?.trim().toUpperCase() ?? '';
  return RegExp(r'^[A-Z]{2}$').hasMatch(code) ? code : '';
}
