import 'package:mornye/models/lock_look_ready.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/models/player_look_ready.dart';

/// What people can put together from parts.
enum LookKind {
  player('player_looks'),

  /// The lock screen, and the page of a computer that is left alone.
  lock('lock_looks');

  const LookKind(this.prefsKey);

  static LookKind of(PlayerLook look) => look.isLock ? lock : player;

  final String prefsKey;

  /// The ones that come with the app, the usual one first.
  List<PlayerLook> get ready => switch (this) {
    player => readyPlayerLooks,
    lock => readyLockLooks,
  };
}
