import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/song_parts_model_provider.dart';
import 'package:mornye/services/song_parts.dart';
import 'package:mornye/widgets/player_kinds/player_kind_state.dart';

/// Whether this device can take a song apart, by itself or with the model.
final songPartsSupportedProvider = Provider<bool>((ref) {
  final fits = ref.watch(songPartsModelProvider.select((s) => s.fits));
  return fits || ref.watch(songPartsBuiltInProvider);
});

/// Whether the music has a slider for each of its parts.
final songMixerSplitProvider = Provider<bool>((ref) {
  if (!ref.watch(settingsProvider.select((s) => s.songMixerSplit))) {
    return false;
  }
  void changed() => ref.invalidateSelf();
  playbackSongPartsModel.addListener(changed);
  ref.onDispose(() => playbackSongPartsModel.removeListener(changed));
  return playbackSongPartsModel.value != null;
});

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

/// How loud the parts of a song were a moment ago, from 0 to 1.
abstract interface class SongPartsSound {
  double loudness(SongPart part, [double ago = 0]);

  /// The strokes of the drums.
  double beat([double ago = 0]);
}

/// Asks the player how loud the parts are, and tells it to take the song
/// apart, for as long as somebody [hold]s it.
class SongPartsMeter implements SongPartsSound {
  SongPartsMeter(this._read, {@visibleForTesting Stopwatch? stopwatch})
    : _clock = (stopwatch ?? Stopwatch())..start();

  /// How often it asks. What it draws lies between two answers.
  static const _pace = Duration(milliseconds: 50);
  static const _kept = 80;

  /// About how loud a part gets, from what the player reports. An instrument
  /// alone stays below the whole music.
  static const _loud = 0.26;
  static const _loudAlone = 0.2;

  final Future<SongPartsReading> Function() _read;
  final Stopwatch _clock;
  final _samples = <({double at, List<double> parts})>[];

  /// Only the vocals can be told apart, so the instruments share a loudness.
  bool _joined = true;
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
      _joined = playbackSongPartsModel.value == null;
      _samples.add((
        at: _clock.elapsedMicroseconds / 1e6,
        parts: [
          for (final part in SongPart.values)
            part == SongPart.vocals || !_joined
                ? _share(
                    reading.of(part),
                    part == SongPart.vocals ? _loud : _loudAlone,
                  )
                : _share(reading.other, _loud),
        ],
      ));
      if (_samples.length > _kept) _samples.removeAt(0);
    } finally {
      _asking = false;
    }
  }

  static double _share(double loudness, double loud) =>
      (loudness / loud).clamp(0.0, 1.0);

  @override
  double loudness(SongPart part, [double ago = 0]) {
    if (_samples.isEmpty) return 0;
    double of(({double at, List<double> parts}) sample) =>
        sample.parts[part.index];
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

  /// Without the drums alone, how suddenly the music got louder.
  @override
  double beat([double ago = 0]) => _joined
      ? ((loudness(SongPart.drums, ago) -
                    loudness(SongPart.drums, ago + 0.11)) *
                3.2)
            .clamp(0.0, 1.0)
      : loudness(SongPart.drums, ago);

  @visibleForTesting
  int get holds => _holds;

  void dispose() {
    _disposed = true;
    if (_timer != null) _rest();
    state.dispose();
  }
}
