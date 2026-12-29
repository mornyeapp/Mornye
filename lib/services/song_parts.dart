import 'package:flutter/foundation.dart';
import 'package:mornye/services/playback_deck.dart';

/// How loud each part of a song plays, from 0 to 1, the way it was mixed.
@immutable
class SongLevels {
  const SongLevels({this.vocals = 1, this.music = 1});

  static const whole = SongLevels();
  static const musicOnly = SongLevels(vocals: 0);
  static const vocalsOnly = SongLevels(music: 0);

  final double vocals;
  final double music;

  double of(SongPart part) => switch (part) {
    SongPart.vocals => vocals,
    SongPart.music => music,
  };

  SongLevels withPart(SongPart part, double level) => switch (part) {
    SongPart.vocals => SongLevels(vocals: level, music: music),
    SongPart.music => SongLevels(vocals: vocals, music: level),
  };

  @override
  bool operator ==(Object other) =>
      other is SongLevels && other.vocals == vocals && other.music == music;

  @override
  int get hashCode => Object.hash(vocals, music);

  @override
  String toString() => 'SongLevels($vocals, $music)';
}

enum SongPart { vocals, music }

/// What the listener chose in the mixer. Every deck of the music player that
/// can take a song apart ([SongPartsDeck]) applies it at once and to later
/// songs. It lasts until the app closes.
final playbackSongLevels = ValueNotifier<SongLevels>(SongLevels.whole);

/// True while a control for [playbackSongLevels] is open: decks then take the
/// song apart before anything is turned down.
final playbackSongLevelsArmed = ValueNotifier<bool>(false);

/// Whether the output playing now can take songs apart. The music player
/// keeps it current for the deck that plays.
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
/// before [playbackSongLevels] turns them down: 0 to about 0.4.
@immutable
class SongPartsReading {
  const SongPartsReading(this.state, {this.vocals = 0, this.music = 0});

  static const off = SongPartsReading(SongPartsState.off);

  final SongPartsState state;
  final double vocals;
  final double music;
}

/// A deck that plays the singer and the music at levels of their own.
abstract interface class SongPartsDeck implements PlaybackDeck {
  /// Whether it can for the output it plays through now.
  bool get takesSongsApart;

  Future<SongPartsReading> readSongParts();
}
