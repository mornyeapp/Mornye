import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/music_playback_deck.dart';
import 'package:mornye/services/song_parts.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';

final _songPartsSupport = FutureProvider<bool>(
  (ref) => AudioplayersPlaybackDeck.songPartsSupported(),
);

/// Whether this system can take a song apart at all.
final songPartsSupportedProvider = Provider<bool>(
  (ref) => ref.watch(_songPartsSupport).value ?? false,
);

/// Whether the player offers the mixer for what plays now.
final songMixerAvailableProvider = Provider<bool>((ref) {
  if (!ref.watch(songPartsSupportedProvider)) return false;
  if (!ref.watch(settingsProvider.select((s) => s.songMixer))) return false;
  if (!ref.watch(playerMediaKindProvider).isSong) return false;
  if (ref.watch(activeRemotePlaybackProvider) != null) return false;
  void changed() => ref.invalidateSelf();
  playbackTakesSongsApart.addListener(changed);
  ref.onDispose(() => playbackTakesSongsApart.removeListener(changed));
  return playbackTakesSongsApart.value;
});

/// Follows the song's parts while a control for them is open.
final songPartsMeterProvider = Provider<SongPartsMeter>((ref) {
  final meter = SongPartsMeter(
    () async =>
        await ref.read(musicPlayerRuntimeProvider).handler?.readSongParts() ??
        SongPartsReading.off,
  );
  ref.onDispose(meter.dispose);
  return meter;
});

/// Asks the player how loud the singer and the music are, and tells it to
/// take the song apart, for as long as somebody [hold]s it.
class SongPartsMeter {
  SongPartsMeter(this._read, {@visibleForTesting Stopwatch? stopwatch})
    : _clock = (stopwatch ?? Stopwatch())..start();

  /// How often it asks. What it draws lies between two answers.
  static const _pace = Duration(milliseconds: 50);
  static const _kept = 80;

  /// About how loud a part gets, from what the player reports.
  static const _loud = 0.26;

  final Future<SongPartsReading> Function() _read;
  final Stopwatch _clock;
  final _samples = <({double at, double vocals, double music})>[];
  final state = ValueNotifier<SongPartsState>(SongPartsState.off);
  Timer? _timer;
  int _holds = 0;
  bool _asking = false;
  bool _disposed = false;

  void hold() {
    if (_holds++ == 0) _start();
  }

  void release() {
    if (--_holds > 0) return;
    _rest();
    state.value = SongPartsState.off;
  }

  /// Nobody can see the control, so the song need not be apart for it.
  void pause() => _rest();

  void resume() {
    if (_holds > 0) _start();
  }

  void _start() {
    if (_timer != null) return;
    playbackSongLevelsArmed.value = true;
    _samples.clear();
    // Set before the first answer, which only counts while it runs.
    _timer = Timer.periodic(_pace, (_) => unawaited(_ask()));
    unawaited(_ask());
  }

  void _rest() {
    _timer?.cancel();
    _timer = null;
    playbackSongLevelsArmed.value = false;
  }

  Future<void> _ask() async {
    if (_asking) return;
    _asking = true;
    try {
      final reading = await _read();
      if (_disposed || _timer == null) return;
      state.value = reading.state;
      _samples.add((
        at: _clock.elapsedMicroseconds / 1e6,
        vocals: _share(reading.vocals),
        music: _share(reading.music),
      ));
      if (_samples.length > _kept) _samples.removeAt(0);
    } finally {
      _asking = false;
    }
  }

  static double _share(double loudness) => (loudness / _loud).clamp(0.0, 1.0);

  /// How loud [part] was [ago] seconds ago, from 0 to 1.
  double loudness(SongPart part, [double ago = 0]) {
    if (_samples.isEmpty) return 0;
    double of(({double at, double vocals, double music}) sample) =>
        part == SongPart.vocals ? sample.vocals : sample.music;
    // One pace behind, so the next answer is already there.
    final at = _clock.elapsedMicroseconds / 1e6 - ago - 0.06;
    for (var i = _samples.length - 1; i > 0; i--) {
      final before = _samples[i - 1];
      if (before.at > at) continue;
      final after = _samples[i];
      final share = ((at - before.at) / (after.at - before.at)).clamp(0.0, 1.0);
      return of(before) + (of(after) - of(before)) * share;
    }
    return of(_samples.first);
  }

  /// How suddenly the music got louder [ago] seconds ago: its beats.
  double beat([double ago = 0]) =>
      ((loudness(SongPart.music, ago) - loudness(SongPart.music, ago + 0.11)) *
              3.2)
          .clamp(0.0, 1.0);

  @visibleForTesting
  int get holds => _holds;

  void dispose() {
    _disposed = true;
    if (_timer != null) _rest();
    state.dispose();
  }
}
