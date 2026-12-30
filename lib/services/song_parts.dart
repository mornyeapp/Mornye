import 'package:flutter/foundation.dart';
import 'package:mornye/services/playback_deck.dart';

/// What the mixer has a slider for. The last three are the music.
enum SongPart {
  vocals,
  drums,
  bass,

  /// Whatever else plays in the song.
  other;

  static const music = [drums, bass, other];
}

/// How loud each part of a song plays, from 0 to 1, the way it was mixed.
/// All music parts have one level where only the vocals can be told apart.
@immutable
class SongLevels {
  const SongLevels({
    this.vocals = 1,
    this.drums = 1,
    this.bass = 1,
    this.other = 1,
  });

  const SongLevels.joined({this.vocals = 1, double music = 1})
    : drums = music,
      bass = music,
      other = music;

  static const whole = SongLevels();
  static const musicOnly = SongLevels(vocals: 0);
  static const vocalsOnly = SongLevels.joined(music: 0);

  final double vocals;
  final double drums;
  final double bass;
  final double other;

  double of(SongPart part) => switch (part) {
    SongPart.vocals => vocals,
    SongPart.drums => drums,
    SongPart.bass => bass,
    SongPart.other => other,
  };

  SongLevels withPart(SongPart part, double level) => SongLevels(
    vocals: part == SongPart.vocals ? level : vocals,
    drums: part == SongPart.drums ? level : drums,
    bass: part == SongPart.bass ? level : bass,
    other: part == SongPart.other ? level : other,
  );

  /// The one level of the music, once it has only one.
  double get music => isJoined ? drums : (drums + bass + other) / 3;
  bool get isJoined => drums == bass && bass == other;
  SongLevels joined() => SongLevels.joined(vocals: vocals, music: music);

  @override
  bool operator ==(Object other) =>
      other is SongLevels &&
      other.vocals == vocals &&
      other.drums == drums &&
      other.bass == bass &&
      other.other == this.other;

  @override
  int get hashCode => Object.hash(vocals, drums, bass, other);

  @override
  String toString() => 'SongLevels($vocals, $drums, $bass, $other)';
}

/// What the listener chose in the mixer. Every deck of the music player that
/// can take a song apart ([SongPartsDeck]) applies it at once and to later
/// songs. It lasts until the app closes.
final playbackSongLevels = ValueNotifier<SongLevels>(SongLevels.whole);

/// True while a control for [playbackSongLevels] is open: decks then take the
/// song apart before anything is turned down.
final playbackSongLevelsArmed = ValueNotifier<bool>(false);

/// The downloaded model that tells all four parts apart, as a path. Null
/// where there is none: Apple devices then use what the system has built in,
/// and other decks play the whole song.
final playbackSongPartsModel = ValueNotifier<String?>(null);

/// Whether the output playing now can take songs apart, once it has what it
/// needs for it. The music player keeps it current for the deck that plays.
final playbackTakesSongsApart = ValueNotifier<bool>(false);

enum SongPartsState {
  /// Nothing asked for it.
  off,

  /// The parts are not there yet at this place of the song.
  preparing,
  ready,

  /// This song cannot be taken apart (a live stream, protected audio).
  unavailable,

  /// The device needs longer than the song lasts.
  slow,
}

/// How far the deck is with the song, and how loud its parts are right now
/// before [playbackSongLevels] turns them down: 0 to about 0.4. Where only
/// the vocals can be told apart, [other] is all of the music.
@immutable
class SongPartsReading {
  const SongPartsReading(
    this.state, {
    this.vocals = 0,
    this.drums = 0,
    this.bass = 0,
    this.other = 0,
  });

  static const off = SongPartsReading(SongPartsState.off);

  final SongPartsState state;
  final double vocals;
  final double drums;
  final double bass;
  final double other;

  /// What a native player answers: the name of its state and the loudness
  /// of each part.
  factory SongPartsReading.fromReply(Map<Object?, Object?>? reply) {
    double loudness(SongPart part) =>
        (reply?[part.name] as num?)?.toDouble() ?? 0;
    return SongPartsReading(
      SongPartsState.values.asNameMap()[reply?['state']] ?? SongPartsState.off,
      vocals: loudness(SongPart.vocals),
      drums: loudness(SongPart.drums),
      bass: loudness(SongPart.bass),
      other: loudness(SongPart.other),
    );
  }

  double of(SongPart part) => switch (part) {
    SongPart.vocals => vocals,
    SongPart.drums => drums,
    SongPart.bass => bass,
    SongPart.other => other,
  };
}

/// A deck that plays the parts of a song at levels of their own.
abstract interface class SongPartsDeck implements PlaybackDeck {
  /// Whether it can for the output it plays through now.
  bool get takesSongsApart;

  Future<SongPartsReading> readSongParts();
}

/// What a player is told about the parts: the levels, whether a control for
/// them is open, and the model.
typedef SongPartsOrder = ({SongLevels levels, bool armed, String? model});

SongPartsOrder currentSongPartsOrder() => (
  levels: playbackSongLevels.value,
  armed: playbackSongLevelsArmed.value,
  model: playbackSongPartsModel.value,
);

/// [order] as the native players take it.
Map<String, Object?> songPartsArguments(SongPartsOrder order) => {
  for (final part in SongPart.values) part.name: order.levels.of(part),
  'armed': order.armed,
  'model': order.model,
};
