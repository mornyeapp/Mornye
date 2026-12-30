import 'dart:async';
import 'dart:math';

import 'package:mornye/utils/audio_format_utils.dart'
    show fileExtension, replayGainMetadataWasRead;

typedef _Gains = ({double? track, double? album});

/// The linear volume of a gain of [db] decibels.
double volumeOfGain(double db) => pow(10.0, db / 20.0).toDouble();

final _gainNumber = RegExp(r'-?\d+(\.\d+)?');

/// The decibels of a gain tag such as `-6.20 dB`; null without a number.
double? replayGainDb(Object? value) {
  final match = _gainNumber.firstMatch(value?.toString() ?? '');
  return match == null ? null : double.tryParse(match.group(0)!);
}

/// Caches successful tag reads by stable media identity. Descriptor paths are
/// short-lived and require their display-name hint to select the audio parser.
class PlaybackNormalizationCache {
  final Future<Map<String, dynamic>> Function(String, {String? displayName})
  readMetadata;
  final void Function(Object)? onReadError;
  final _gains = <String, _Gains>{};
  final _pending = <String, Future<_Gains?>>{};

  PlaybackNormalizationCache({
    required this.readMetadata,
    this.onReadError,
    this.playedLoudness,
  });

  /// The loudness, in LUFS, at which the player will play a song, where it
  /// knows better than the song's tags; null where the tags decide. Windows'
  /// Dolby decoders scale each song to their own level, so its tags, if any,
  /// do not tell how loud it plays.
  final FutureOr<double?> Function(String path)? playedLoudness;

  /// The loudness ReplayGain 2.0 tags bring songs to.
  static const referenceLoudness = -18.0;

  void invalidate(String source) {
    _gains.remove(source);
    _pending.remove(source);
  }

  /// The player volume for [path]. [preampDb] shifts the -18 LUFS reference
  /// the tags were written against, so -7 dB targets -25 LUFS. Volume stays
  /// at or below 1.0 unless [boost] lets quiet songs rise, up to +12 dB. A
  /// song whose [playedLoudness] is known goes to the same reference, with
  /// no album gain of its own. A song without a gain follows the pre-amp and
  /// [untaggedGainDb], the gain it would likely have, but never rises.
  Future<double> volumeFor(
    String path, {
    String? cacheKey,
    String? displayName,
    double preampDb = 0,
    double untaggedGainDb = 0,
    bool preferAlbumGain = false,
    bool boost = false,
  }) async {
    // Answered at once for songs it has no say about, which keeps their
    // tag read as prompt as before.
    final pending = playedLoudness?.call(path);
    final double? played = pending is Future<double?> ? await pending : pending;
    final double? gain;
    if (played != null) {
      gain = referenceLoudness - played;
    } else {
      final gains = await _gainsFor(
        path,
        cacheKey: cacheKey,
        displayName: displayName,
      );
      gain = gains == null
          ? null
          : preferAlbumGain
          ? gains.album ?? gains.track
          : gains.track ?? gains.album;
    }
    if (gain == null) return untaggedVolume(preampDb + untaggedGainDb);
    return volumeOfGain(
      gain + preampDb,
    ).clamp(0.0, boost ? maxBoostVolume : 1.0);
  }

  /// The volume of a song whose own gain is unknown, at [db] or full volume,
  /// whichever is lower.
  static double untaggedVolume(double db) => volumeOfGain(min(db, 0));

  /// The highest volume [boost] allows: +12 dB, the equalizer's input range.
  static final maxBoostVolume = pow(10.0, 12 / 20.0).toDouble();

  Future<_Gains?> _gainsFor(
    String path, {
    String? cacheKey,
    String? displayName,
  }) async {
    final key = cacheKey ?? path;
    final cached = _gains[key];
    if (cached != null) return cached;
    final reading = _pending.putIfAbsent(key, () async {
      final document = key != path && key.startsWith('content://');
      if (document &&
          path.startsWith('/proc/self/fd/') &&
          fileExtension(displayName).isEmpty) {
        return _readGains(key, null);
      }
      final gains = await _readGains(path, displayName);
      // A decoder can play an open descriptor even when the tag reader
      // cannot reopen it. The document reader can stage a copy if needed.
      if (gains == null && document) return _readGains(key, null);
      return gains;
    });
    final gains = await reading;
    // An edit invalidates just this document, including its in-flight read.
    if (!identical(_pending[key], reading)) {
      return _gains[key] ?? await _pending[key];
    }
    _pending.remove(key);
    if (gains != null) {
      if (_gains.length >= 128) _gains.remove(_gains.keys.first);
      _gains[key] = gains;
    }
    return gains;
  }

  Future<_Gains?> _readGains(String path, String? displayName) async {
    try {
      final metadata = await readMetadata(path, displayName: displayName);
      if (metadata['error'] != null) {
        onReadError?.call(metadata['error'] as Object);
        return null;
      }
      if (!replayGainMetadataWasRead(metadata)) return null;
      return (
        track: replayGainDb(metadata['replaygain_track_gain']),
        album: replayGainDb(metadata['replaygain_album_gain']),
      );
    } catch (error) {
      onReadError?.call(error);
      return null;
    }
  }
}
