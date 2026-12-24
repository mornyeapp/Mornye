import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/models/library_collections.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/utils/logger.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _log = AppLogger('PlaylistOrder');

/// How the Library lists the playlists. [custom] is the order the user
/// dragged them into.
enum PlaylistSort { custom, latest, oldest, nameAsc, nameDesc }

@immutable
class PlaylistOrder {
  const PlaylistOrder({this.sort, this.ids = const []});

  /// Null until one is chosen: the list then follows the sort of Songs.
  final PlaylistSort? sort;

  /// Playlist ids in the custom order. It may name playlists that are gone,
  /// which take their place again when they come back.
  final List<String> ids;

  /// [playlists] in the custom order. One that has no place yet comes first,
  /// the newest on top.
  List<UserPlaylistCollection> arrange(List<UserPlaylistCollection> playlists) {
    final places = {for (final (index, id) in ids.indexed) id: index};
    return [...playlists]..sort((a, b) {
      final first = places[a.id];
      final second = places[b.id];
      if (first == null && second == null) {
        final created = b.createdAt.compareTo(a.createdAt);
        return created != 0 ? created : a.id.compareTo(b.id);
      }
      if (first == null) return -1;
      if (second == null) return 1;
      return first.compareTo(second);
    });
  }

  /// [shown] as the new order, with the ids it does not name kept behind the
  /// playlist they followed.
  List<String> withOrder(List<String> shown) {
    final next = [...shown];
    final known = shown.toSet();
    String? before;
    for (final id in ids) {
      if (known.add(id)) {
        next.insert(before == null ? 0 : next.indexOf(before) + 1, id);
      }
      before = id;
    }
    return next;
  }
}

/// [playlists] as the Library's playlist list shows them by [sort].
List<UserPlaylistCollection> sortPlaylists(
  List<UserPlaylistCollection> playlists,
  PlaylistSort sort,
  PlaylistOrder order,
) {
  if (sort == PlaylistSort.custom) return order.arrange(playlists);
  return [...playlists]..sort(
    (a, b) => switch (sort) {
      PlaylistSort.nameAsc => a.name.toLowerCase().compareTo(
        b.name.toLowerCase(),
      ),
      PlaylistSort.nameDesc => b.name.toLowerCase().compareTo(
        a.name.toLowerCase(),
      ),
      PlaylistSort.oldest => a.createdAt.compareTo(b.createdAt),
      _ => b.updatedAt.compareTo(a.updatedAt),
    },
  );
}

final playlistOrderProvider =
    NotifierProvider<PlaylistOrderNotifier, PlaylistOrder>(
      PlaylistOrderNotifier.new,
    );

/// The sort the playlist list uses, which follows Songs until one is chosen.
final playlistSortProvider = Provider<PlaylistSort>((ref) {
  final chosen = ref.watch(playlistOrderProvider.select((o) => o.sort));
  if (chosen != null) return chosen;
  return switch (ref.watch(settingsProvider.select((s) => s.historySortMode))) {
    'a-z' => PlaylistSort.nameAsc,
    'z-a' => PlaylistSort.nameDesc,
    'oldest' => PlaylistSort.oldest,
    _ => PlaylistSort.latest,
  };
});

class PlaylistOrderNotifier extends Notifier<PlaylistOrder> {
  static const prefsKey = 'playlist_order';
  Future<void>? _loading;

  @override
  PlaylistOrder build() {
    _loading = _load();
    return const PlaylistOrder();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final json = jsonDecode(prefs.getString(prefsKey) ?? '{}');
      if (json is! Map || json.isEmpty || !ref.mounted) return;
      final ids = json['ids'];
      state = PlaylistOrder(
        sort: PlaylistSort.values.asNameMap()[json['sort']],
        ids: [
          if (ids is List)
            for (final id in ids)
              if (id is String) id,
        ],
      );
    } catch (error) {
      _log.w('Ignoring the saved playlist order: ${error.runtimeType}');
    }
  }

  /// Lists the playlists by [sort]. The first custom order starts as [shown],
  /// the ids as the list has them now, so nothing moves by itself.
  Future<void> setSort(
    PlaylistSort sort, {
    List<String> shown = const [],
  }) async {
    await _loading;
    if (!ref.mounted) return;
    final start = sort == PlaylistSort.custom && state.ids.isEmpty;
    state = PlaylistOrder(sort: sort, ids: start ? shown : state.ids);
    unawaited(_save());
  }

  /// Saves [shown], every playlist from top to bottom, as the custom order.
  Future<void> setOrder(List<String> shown) async {
    await _loading;
    if (!ref.mounted) return;
    state = PlaylistOrder(sort: state.sort, ids: state.withOrder(shown));
    unawaited(_save());
  }

  /// Replaces the order with [saved], the stored text of a backup.
  Future<void> restoreFromBackup(String saved) async {
    await _loading;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefsKey, saved);
    if (!ref.mounted) return;
    state = const PlaylistOrder();
    await (_loading = _load());
  }

  Future<void> _save() async {
    try {
      final saved = jsonEncode({'sort': ?state.sort?.name, 'ids': state.ids});
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(prefsKey, saved);
    } catch (error) {
      _log.w('Could not save the playlist order: ${error.runtimeType}');
    }
  }
}
