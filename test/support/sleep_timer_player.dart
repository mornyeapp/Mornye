import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';

/// A player whose sleep timer the tests set and let run out.
class SleepTimerPlayer extends MusicPlayerController {
  final mode = ValueNotifier(SleepTimerMode.off);
  final end = ValueNotifier<DateTime?>(null);
  final paused = ValueNotifier(false);
  final calls = <String>[];

  @override
  bool get canSleepAtItemEnd => true;

  @override
  SleepTimerMode get sleepTimerMode => mode.value;

  @override
  bool get sleepAtEndOfSong => mode.value == SleepTimerMode.endOfItem;

  @override
  DateTime? get sleepTimerEndsAt => end.value;

  /// Half a second less, as a timer a moment old.
  void run(Duration left) {
    paused.value = false;
    end.value = DateTime.now().add(left - const Duration(milliseconds: 500));
    mode.value = SleepTimerMode.timed;
  }

  void stop([SleepTimerMode next = SleepTimerMode.off]) {
    end.value = null;
    mode.value = next;
  }

  void fallAsleep() {
    stop();
    paused.value = true;
  }

  @override
  void setSleepTimer(Duration duration) {
    calls.add('sleep:${duration.inMinutes}');
    run(duration);
  }

  @override
  void extendSleepTimer(Duration more) {
    calls.add('more:${more.inMinutes}');
    end.value = end.value!.add(more);
  }

  @override
  void setSleepTimerEndOfSong() {
    calls.add('sleepItem');
    stop(SleepTimerMode.endOfItem);
  }

  @override
  void setSleepTimerEndOfChapter() {
    calls.add('sleepChapter');
    stop(SleepTimerMode.endOfChapter);
  }

  @override
  void cancelSleepTimer() {
    calls.add('sleepOff');
    stop();
  }

  /// What the app reads this player's timer from.
  List<Override> get overrides => [
    musicPlayerControllerProvider.overrideWithValue(this),
    playerSleepModeProvider.overrideWith((ref) => following(ref, mode)),
    playerSleepEndProvider.overrideWith((ref) => following(ref, end)),
    playerPausedBySleepProvider.overrideWith((ref) => following(ref, paused)),
  ];
}

/// [value] now, for a provider that is read again when it changes.
T following<T>(Ref ref, ValueNotifier<T> value) {
  void changed() => ref.invalidateSelf();
  value.addListener(changed);
  ref.onDispose(() => value.removeListener(changed));
  return value.value;
}
