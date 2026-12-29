import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';
import 'package:mornye/widgets/sleep_timer/sleep_flower.dart'
    show sleepFlowerMaxMinutes;

/// The minutes the flower shows for an item that ends the timer: its whole
/// length opens every petal, and they fold at most once a minute.
double sleepFlowerMinutesOf(({Duration left, Duration total})? rest) {
  if (rest == null) return 60;
  final steps = (rest.total.inSeconds / 60).ceil().clamp(1, 12);
  final share = rest.left.inMicroseconds / rest.total.inMicroseconds;
  return 60 * (share * steps).ceil() / steps;
}

/// "11:47 PM", in the clock the system uses.
String sleepTimerClock(BuildContext context, DateTime time) =>
    MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(time),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );

/// What the sleep timer shows around its flower: the player's own values, or
/// the minutes a hand that still turns it is at.
class SleepTimerReading {
  const SleepTimerReading(this.player, {this.turned, this.rest});

  final MusicPlayerController player;
  final int? turned;

  /// [playerSleepRestProvider]'s value.
  final ({Duration left, Duration total})? rest;

  bool get runs => player.sleepTimerMode != SleepTimerMode.off;

  /// Null without a timed one.
  int? get minutesLeft {
    final end = player.sleepTimerEndsAt;
    return end == null ? null : (sleepTimerLeft(end).inSeconds / 60).ceil();
  }

  double get petals {
    if (turned case final turned?) return turned.toDouble();
    final end = player.sleepTimerEndsAt;
    if (end != null) return sleepTimerLeft(end).inSeconds / 60;
    return runs ? sleepFlowerMinutesOf(rest) : 0;
  }

  /// The middle of the flower.
  ({String number, String unit}) words(AppLocalizations l10n) {
    if (turned case final turned?) {
      return (
        number: '$turned',
        unit: l10n.nowPlayingSleepTimerUnitMinutes(turned),
      );
    }
    final end = player.sleepTimerEndsAt;
    final left = end != null ? sleepTimerLeft(end) : rest?.left;
    if (!runs || left == null) {
      return (number: '0', unit: l10n.nowPlayingSleepTimerUnitOff);
    }
    if (end != null && left > const Duration(minutes: 1)) {
      return (
        number: '${left.inMinutes}',
        unit: l10n.nowPlayingSleepTimerUnitMinutes(left.inMinutes),
      );
    }
    return (
      number: formatPlayerClock(left.inSeconds),
      unit: l10n.nowPlayingSleepTimerUnitLeft,
    );
  }

  /// "Music stops at 11:47 PM", null without a time to stop at.
  String? stopsAt(BuildContext context, MediaKind kind) {
    final end = turned == null
        ? player.sleepTimerEndsAt
        : DateTime.now().add(Duration(minutes: turned!));
    if (end == null) return null;
    final time = sleepTimerClock(context, end);
    return kind.isSong
        ? context.l10n.nowPlayingSleepTimerMusicStopsAt(time)
        : context.l10n.nowPlayingSleepTimerStopsAt(time);
  }

  /// The choice a step of five minutes up or down leads to; 0 turns the
  /// timer off.
  static int step(int minutes, int petals) {
    final next = petals > 0
        ? minutes ~/ 5 + petals
        : (minutes + 4) ~/ 5 + petals;
    return (next * 5).clamp(0, sleepFlowerMaxMinutes);
  }
}
