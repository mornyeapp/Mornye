import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/models/player_look_ready.dart';
import 'package:mornye/services/look_pictures.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _log = AppLogger('PlayerLooks');

/// The player in use, and the ones people made.
@immutable
class PlayerLooks {
  const PlayerLooks({this.chosen = PlayerLook.classicId, this.own = const []});

  final String chosen;
  final List<PlayerLook> own;

  /// Every player, the copies of a ready one right after it.
  List<PlayerLook> get all => [
    for (final ready in readyPlayerLooks) ...[
      ready,
      for (final look in own)
        if (look.base == ready.id) look,
    ],
  ];

  PlayerLook byId(String id) => all.firstWhere(
    (look) => look.id == id,
    orElse: () => readyPlayerLooks.first,
  );

  PlayerLook get look => byId(chosen);

  Map<String, Object> toJson() => {
    'chosen': chosen,
    'own': [for (final look in own) look.toJson()],
  };

  static PlayerLooks fromJson(Object? json) {
    if (json is! Map) return const PlayerLooks();
    final chosen = json['chosen'];
    final own = json['own'];
    return PlayerLooks(
      chosen: chosen is String ? chosen : PlayerLook.classicId,
      own: [
        if (own is List)
          for (final look in own)
            if (PlayerLook.fromJson(look) case final look?
                when readyPlayerLooks.any((ready) => ready.id == look.base))
              look,
      ],
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PlayerLooks &&
      other.chosen == chosen &&
      listEquals(other.own, own);

  @override
  int get hashCode => Object.hash(chosen, Object.hashAll(own));
}

final playerLooksProvider = NotifierProvider<PlayerLooksNotifier, PlayerLooks>(
  PlayerLooksNotifier.new,
);

class PlayerLooksNotifier extends Notifier<PlayerLooks> {
  static const prefsKey = 'player_looks';
  Future<void>? _loading;
  bool _changed = false;

  @override
  PlayerLooks build() {
    _loading = _load();
    return const PlayerLooks();
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(prefsKey);
      if (saved == null || !ref.mounted || _changed) return;
      state = PlayerLooks.fromJson(jsonDecode(saved));
      // The chosen player's pictures are there when it opens.
      for (final id in state.look.pictures) {
        unawaited(LookPictures.instance.load(id));
      }
    } catch (error) {
      _log.w('Ignoring saved players: ${error.runtimeType}');
    }
  }

  void _set(PlayerLooks looks) {
    if (looks == state) return;
    _changed = true;
    state = looks;
    unawaited(_save());
  }

  void choose(String id) => _set(PlayerLooks(chosen: id, own: state.own));

  /// A copy of [look] to change; a player people made is its own copy.
  PlayerLook copyOf(PlayerLook look) {
    if (!look.ready) return look;
    final numbers = {
      for (final own in state.own)
        if (own.base == look.id && own.name == null) own.number,
    };
    var number = 1;
    while (numbers.contains(number)) {
      number++;
    }
    return look.copyWith(
      id: '${look.id}-${DateTime.now().microsecondsSinceEpoch}',
      base: look.id,
      number: number,
    );
  }

  /// Keeps [look], one people made, as it is now.
  void keep(PlayerLook look) {
    assert(!look.ready);
    final at = state.own.indexWhere((own) => own.id == look.id);
    _set(
      PlayerLooks(
        chosen: state.chosen,
        own: at < 0 ? [...state.own, look] : ([...state.own]..[at] = look),
      ),
    );
  }

  /// Keeps [look], which came from a file, and gives it back as it is kept.
  /// The same player opened again is the one that is here already.
  Future<PlayerLook> take(PlayerLook look) async {
    await _loading;
    for (final own in state.own) {
      if (own == look.copyWith(id: own.id, number: own.number)) return own;
    }
    final taken = look.copyWith(
      id: '${look.base}-${DateTime.now().microsecondsSinceEpoch}',
      number: 1,
    );
    keep(taken);
    return taken;
  }

  /// Deletes a player people made. The one it was made from takes its place.
  void remove(PlayerLook look) {
    if (look.ready) return;
    _set(
      PlayerLooks(
        chosen: state.chosen == look.id ? look.base! : state.chosen,
        own: [
          for (final own in state.own)
            if (own.id != look.id) own,
        ],
      ),
    );
  }

  /// Replaces the players with [saved], the stored text of a backup.
  Future<void> restoreFromBackup(String saved) async {
    await _loading;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefsKey, saved);
    if (!ref.mounted) return;
    _changed = false;
    await (_loading = _load());
  }

  Future<void> _save() async {
    try {
      await _loading;
      if (!ref.mounted) return;
      final saved = jsonEncode(state.toJson());
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(prefsKey, saved);
    } catch (error) {
      _log.w('Could not save the players: ${error.runtimeType}');
    }
  }
}

/// The player that takes the place of the app's usual one: null for the
/// classic one, and for radio, podcasts and audiobooks, whose own controls
/// only that one has.
final shownPlayerLookProvider = Provider<PlayerLook?>((ref) {
  if (isAndroidTv) return null;
  final look = ref.watch(playerLooksProvider.select((looks) => looks.look));
  if (look.isClassic || !ref.watch(playerMediaKindProvider).isSong) return null;
  return look;
});

/// [shownPlayerLookProvider] while it docks beside the app's pages.
final dockedPlayerLookProvider = Provider<PlayerLook?>((ref) {
  final look = ref.watch(shownPlayerLookProvider);
  return look?.layout == LookLayout.panel ? look : null;
});
