import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/services/song_value_store.dart';

/// The speed, Keep pitch and pitch one song plays at in place of the
/// app's settings.
@immutable
class SongTempo {
  const SongTempo({this.speed = 1, this.keepPitch = true, this.pitch = 0});

  SongTempo.of(AppSettings settings)
    : speed = settings.playbackSpeed,
      keepPitch = settings.playbackKeepPitch,
      pitch = settings.playbackPitch;

  final double speed;
  final bool keepPitch;
  final double pitch;

  SongTempo copyWith({double? speed, bool? keepPitch, double? pitch}) =>
      SongTempo(
        speed: speed ?? this.speed,
        keepPitch: keepPitch ?? this.keepPitch,
        pitch: pitch ?? this.pitch,
      );

  Map<String, Object> toJson() => {'s': speed, 'k': keepPitch, 'p': pitch};

  /// Null for anything that is not a stored tempo.
  static SongTempo? fromJson(Object? json) {
    if (json is! Map) return null;
    final speed = json['s'], keepPitch = json['k'], pitch = json['p'];
    if (speed is! num || keepPitch is! bool || pitch is! num) return null;
    return SongTempo(
      speed: playbackSpeedFromJson(speed),
      keepPitch: keepPitch,
      pitch: playbackPitchFromJson(pitch),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SongTempo &&
      other.speed == speed &&
      other.keepPitch == keepPitch &&
      other.pitch == pitch;

  @override
  int get hashCode => Object.hash(speed, keepPitch, pitch);

  @override
  String toString() => 'SongTempo($speed, keepPitch: $keepPitch, $pitch)';
}

/// The songs that keep their own speed and pitch.
class SongTempoStore extends SongValueStore<SongTempo> {
  SongTempoStore({super.read, super.write}) : super(backupKey);

  static final instance = SongTempoStore();

  static const limit = SongValueStore.limit;

  /// The name of [exportJson]'s entry in the app's backup.
  static const backupKey = 'song_tempo_v1';

  /// The key of [media]: its source, as listening statistics count it,
  /// or the network address it came from once a local copy plays.
  static String keyFor(PlayableMedia media) => sha256
      .convert(utf8.encode('song:${media.originSource ?? media.source}'))
      .toString();

  /// The tempo the song [key] keeps, or null when it follows the settings.
  SongTempo? tempoFor(String key) => valueFor(key);

  @override
  Object encodeValue(SongTempo value) => value.toJson();

  @override
  SongTempo? decodeValue(Object? json) => SongTempo.fromJson(json);
}
