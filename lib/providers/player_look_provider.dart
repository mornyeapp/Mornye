import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/models/lock_look_ready.dart';
import 'package:mornye/models/lock_player_look.dart';
import 'package:mornye/models/look_kind.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/look_pictures.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _log = AppLogger('PlayerLooks');

/// The player or the lock screen in use, and the ones people made.
@immutable
class PlayerLooks {
  const PlayerLooks({
    this.kind = LookKind.player,
    this.chosen = PlayerLook.classicId,
    this.own = const [],
  });

  final LookKind kind;
  final String chosen;
  final List<PlayerLook> own;

  /// Every one of them: first the ones started from an empty page, then the
  /// ready ones, each with its copies right after it.
  List<PlayerLook> get all => [
    for (final look in own)
      if (look.fromBlank) look,
    for (final ready in kind.ready) ...[
      ready,
      for (final look in own)
        if (look.base == ready.id) look,
    ],
  ];

  PlayerLook byId(String id) =>
      all.firstWhere((look) => look.id == id, orElse: () => kind.ready.first);

  PlayerLook get look => byId(chosen);

  Map<String, Object> toJson() => {
    'chosen': chosen,
    'own': [for (final look in own) look.toJson()],
  };

  static PlayerLooks fromJson(Object? json, [LookKind kind = LookKind.player]) {
    if (json is! Map) return PlayerLooks(kind: kind);
    final chosen = json['chosen'];
    final own = json['own'];
    return PlayerLooks(
      kind: kind,
      chosen: chosen is String ? chosen : PlayerLook.classicId,
      own: [
        if (own is List)
          for (final look in own)
            if (PlayerLook.fromJson(look) case final look?
                when LookKind.of(look) == kind && kind.knows(look.base))
              look,
      ],
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PlayerLooks &&
      other.kind == kind &&
      other.chosen == chosen &&
      listEquals(other.own, own);

  @override
  int get hashCode => Object.hash(kind, chosen, Object.hashAll(own));
}

final playerLooksProvider = NotifierProvider<PlayerLooksNotifier, PlayerLooks>(
  () => PlayerLooksNotifier(LookKind.player),
);

/// The lock screens. Which of the app's own three is in use is
/// [LockPlayerLook.style], see [lockLookProvider].
final lockLooksProvider = NotifierProvider<PlayerLooksNotifier, PlayerLooks>(
  () => PlayerLooksNotifier(LookKind.lock),
);

class PlayerLooksNotifier extends Notifier<PlayerLooks> {
  PlayerLooksNotifier(this.kind);

  final LookKind kind;
  Future<void>? _loading;
  bool _changed = false;

  /// Done once what was saved is read.
  Future<void> whenLoaded() async => _loading;

  @override
  PlayerLooks build() {
    _loading = _load();
    return PlayerLooks(kind: kind);
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(kind.prefsKey);
      if (saved == null || !ref.mounted || _changed) return;
      state = PlayerLooks.fromJson(jsonDecode(saved), kind);
      // The pictures of the one in use are there when it opens.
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

  void choose(String id) {
    if (LockPlayerStyle.values.asNameMap()[id] case final style?
        when kind == LookKind.lock) {
      final lock = ref.read(settingsProvider).lockPlayer;
      if (lock.style != style) {
        ref
            .read(settingsProvider.notifier)
            .setLockPlayer(lock.copyWith(style: style));
      }
    }
    _set(PlayerLooks(kind: kind, chosen: id, own: state.own));
  }

  /// A copy of [look] to change; one people made is its own copy.
  PlayerLook copyOf(PlayerLook look) {
    if (!look.ready) return look;
    return look.copyWith(
      id: '${look.id}-${DateTime.now().microsecondsSinceEpoch}',
      base: look.id,
      number: _freeNumber(look.id),
    );
  }

  int _freeNumber(String base) {
    final numbers = {
      for (final own in state.own)
        if (own.base == base && own.name == null) own.number,
    };
    var number = 1;
    while (numbers.contains(number)) {
      number++;
    }
    return number;
  }

  /// [look], one people made, as what it started from on [form]. One from a
  /// file is then no longer its maker's and loses their names.
  PlayerLook fresh(PlayerLook look, LookForm form) {
    final base = look.base;
    if (base == null) return look;
    final theirs = look.by != null;
    return kind
        .startOf(base, form)!
        .copyWith(
          id: look.id,
          base: base,
          number: theirs ? _freeNumber(base) : look.number,
          name: () => theirs ? null : look.name,
        );
  }

  /// Keeps [look], one people made, as it is now.
  void keep(PlayerLook look) {
    assert(!look.ready);
    final at = state.own.indexWhere((own) => own.id == look.id);
    _set(
      PlayerLooks(
        kind: kind,
        chosen: state.chosen,
        own: at < 0 ? [...state.own, look] : ([...state.own]..[at] = look),
      ),
    );
  }

  /// Keeps [look], which came from a file, and gives it back as it is kept.
  /// The same one opened again is the one that is here already.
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

  /// Deletes one people made. The one it was made from takes its place, or
  /// the usual one.
  void remove(PlayerLook look) {
    if (look.ready) return;
    final chosen = state.chosen == look.id;
    if (chosen) choose(look.fromBlank ? kind.ready.first.id : look.base!);
    _set(
      PlayerLooks(
        kind: kind,
        chosen: state.chosen,
        own: [
          for (final own in state.own)
            if (own.id != look.id) own,
        ],
      ),
    );
  }

  /// Replaces all of them with [saved], the stored text of a backup.
  Future<void> restoreFromBackup(String saved) async {
    await _loading;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kind.prefsKey, saved);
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
      await prefs.setString(kind.prefsKey, saved);
    } catch (error) {
      _log.w('Could not save the players: ${error.runtimeType}');
    }
  }
}

/// The store of the players, or of the lock screens.
NotifierProvider<PlayerLooksNotifier, PlayerLooks> looksProviderOf(
  LookKind kind,
) => kind == LookKind.lock ? lockLooksProvider : playerLooksProvider;

/// The lock screen in use.
final lockLookProvider = Provider<PlayerLook>((ref) {
  final look = ref.watch(lockLooksProvider.select((looks) => looks.look));
  if (lockStyleOf(look) == null) return look;
  final style = ref.watch(
    settingsProvider.select((settings) => settings.lockPlayer.style),
  );
  return readyLockLooks[style.index];
});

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
