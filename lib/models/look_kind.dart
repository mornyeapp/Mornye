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

  /// The empty page people start one of their own from.
  PlayerLook blank(LookForm form) => switch (this) {
    player => blankPlayerLook(form),
    lock => blankLockLook(form),
  };

  /// What a copy of [base] looks like before it is changed on [form], or null
  /// where this version does not know it.
  PlayerLook? startOf(String? base, LookForm form) => base == PlayerLook.blankId
      ? blank(form)
      : ready.where((look) => look.id == base).firstOrNull;

  bool knows(String? base) => startOf(base, LookForm.phone) != null;
}
