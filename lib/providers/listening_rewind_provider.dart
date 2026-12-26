import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/services/listening_rewind.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:shared_preferences/shared_preferences.dart';

final listeningRewindProvider = FutureProvider.autoDispose
    .family<ListeningRewind, ListeningRewindPeriod>((ref, period) async {
      await listeningRecorder.flush();
      final range = ListeningRewindRange.of(period, DateTime.now());
      return ListeningStatisticsStore.instance.read(
        (db) => readListeningRewind(
          db,
          range,
          yearly: period == ListeningRewindPeriod.year,
        ),
      );
    });

/// The covers that show inside a Rewind's number, most heard first.
final listeningRewindCoversProvider = FutureProvider.autoDispose
    .family<List<String>, ListeningRewindPeriod>((ref, period) async {
      final range = ListeningRewindRange.of(period, DateTime.now());
      return ListeningStatisticsStore.instance.read(
        (db) => readListeningRewindCovers(db, range),
      );
    });

/// The periods with enough listening for a story, shortest first.
final listeningRewindPeriodsProvider =
    FutureProvider.autoDispose<List<ListeningRewindPeriod>>((ref) async {
      await listeningRecorder.flush();
      final now = DateTime.now();
      return ListeningStatisticsStore.instance.read(
        (db) async => [
          for (final period in ListeningRewindPeriod.values)
            if (await listeningRewindHasStory(
              db,
              ListeningRewindRange.of(period, now),
            ))
              period,
        ],
      );
    });

/// The last year whose Rewind was opened from its Library card, which shows
/// a slim card from then on. Null until one was.
final listeningRewindWatchedProvider =
    AsyncNotifierProvider<ListeningRewindWatched, int?>(
      ListeningRewindWatched.new,
    );

class ListeningRewindWatched extends AsyncNotifier<int?> {
  static const _key = 'listening_rewind_watched_year';

  @override
  Future<int?> build() async =>
      (await SharedPreferences.getInstance()).getInt(_key);

  Future<void> mark(int year) async {
    if (state.value == year) return;
    state = AsyncData(year);
    await (await SharedPreferences.getInstance()).setInt(_key, year);
  }
}

/// Whether a Rewind plays the listener's songs behind its pages. The sound
/// button in the story remembers the last choice.
final listeningRewindMusicProvider =
    AsyncNotifierProvider<ListeningRewindMusic, bool>(ListeningRewindMusic.new);

class ListeningRewindMusic extends AsyncNotifier<bool> {
  static const _key = 'listening_rewind_music';

  @override
  Future<bool> build() async =>
      (await SharedPreferences.getInstance()).getBool(_key) ?? true;

  Future<void> set(bool on) async {
    state = AsyncData(on);
    await (await SharedPreferences.getInstance()).setBool(_key, on);
  }
}

/// The Rewind the Library advertises today, or null. A window with less
/// listening than a Rewind needs is not advertised, so the card never
/// opens an empty story.
final listeningRewindSpotlightProvider =
    FutureProvider.autoDispose<ListeningRewindSpotlight?>((ref) async {
      final now = DateTime.now();
      final tomorrow = DateTime(now.year, now.month, now.day + 1);
      final refresh = Timer(tomorrow.difference(now), ref.invalidateSelf);
      ref.onDispose(refresh.cancel);
      final spotlight = ListeningRewindSpotlight.at(now);
      if (spotlight == null) return null;
      await listeningRecorder.flush();
      final range = ListeningRewindRange.of(spotlight.period, now);
      final hasStory = await ListeningStatisticsStore.instance.read(
        (db) => listeningRewindHasStory(db, range),
      );
      return hasStory ? spotlight : null;
    });

/// What to read again once the listening history itself changed.
final listeningRewindProviders = [
  listeningRewindProvider,
  listeningRewindCoversProvider,
  listeningRewindPeriodsProvider,
  listeningRewindSpotlightProvider,
];
