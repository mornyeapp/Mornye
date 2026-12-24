import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/utils/logger.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _log = AppLogger('PodcastEpisodeSort');

/// The episode order chosen for a show, by show id. A show without one uses
/// [podcastOwnSort].
final podcastEpisodeSortsProvider =
    NotifierProvider<PodcastEpisodeSorts, Map<String, PodcastEpisodeSort>>(
      PodcastEpisodeSorts.new,
    );

/// A story told in order starts at its first episode.
PodcastEpisodeSort podcastOwnSort(PodcastShow show) =>
    show.serial ? PodcastEpisodeSort.oldest : PodcastEpisodeSort.newest;

class PodcastEpisodeSorts extends Notifier<Map<String, PodcastEpisodeSort>> {
  static const prefsKey = 'podcast_episode_sorts';
  Future<void>? _loading;

  @override
  Map<String, PodcastEpisodeSort> build() {
    _loading = _load();
    return const {};
  }

  static Map<String, PodcastEpisodeSort> _parse(String? saved) {
    final Object? json;
    try {
      json = jsonDecode(saved ?? '{}');
    } on FormatException {
      return const {};
    }
    if (json is! Map) return const {};
    final sorts = PodcastEpisodeSort.values.asNameMap();
    return {
      for (final MapEntry(:key, :value) in json.entries)
        if (key is String && sorts[value] != null) key: sorts[value]!,
    };
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = _parse(prefs.getString(prefsKey));
    if (saved.isEmpty || !ref.mounted) return;
    state = {...saved, ...state};
  }

  void setSort(PodcastShow show, PodcastEpisodeSort sort) {
    if ((state[show.id] ?? podcastOwnSort(show)) == sort) return;
    state = {...state, show.id: sort};
    unawaited(_save());
  }

  /// Adds the orders of a backup; a show it does not name keeps its own.
  Future<void> restoreFromBackup(String saved) async {
    final sorts = _parse(saved);
    if (sorts.isEmpty) return;
    await _loading;
    if (!ref.mounted) return;
    state = {...state, ...sorts};
    await _save();
  }

  Future<void> _save() async {
    try {
      await _loading;
      if (!ref.mounted) return;
      final saved = jsonEncode({
        for (final MapEntry(:key, :value) in state.entries) key: value.name,
      });
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(prefsKey, saved);
    } catch (error) {
      _log.w('Could not save the episode order: ${error.runtimeType}');
    }
  }
}
