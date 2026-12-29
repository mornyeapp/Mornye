import 'package:audio_service/audio_service.dart' show AudioServiceRepeatMode;
import 'package:flutter/foundation.dart';

/// A song as the lock screen player shows it.
@immutable
class LockPlayerSong {
  const LockPlayerSong({
    required this.id,
    required this.title,
    required this.artist,
    this.cover = '',
    this.length = Duration.zero,
  });

  factory LockPlayerSong.fromMap(Map<Object?, Object?> map) => LockPlayerSong(
    id: map['id'] as String? ?? '',
    title: map['title'] as String? ?? '',
    artist: map['artist'] as String? ?? '',
    cover: map['cover'] as String? ?? '',
    length: Duration(milliseconds: (map['length'] as num? ?? 0).toInt()),
  );

  final String id;
  final String title;
  final String artist;

  /// The path of the cover's file, or empty.
  final String cover;
  final Duration length;

  Map<String, Object?> toMap() => {
    'id': id,
    'title': title,
    'artist': artist,
    'cover': cover,
    'length': length.inMilliseconds,
  };

  @override
  bool operator ==(Object other) =>
      other is LockPlayerSong &&
      other.id == id &&
      other.title == title &&
      other.artist == artist &&
      other.cover == cover &&
      other.length == length;

  @override
  int get hashCode => Object.hash(id, title, artist, cover, length);
}

/// A sung line: when it starts, and when each of its words does.
@immutable
class LockPlayerLine {
  const LockPlayerLine(this.start, this.text, [this.words = const []]);

  /// Seconds into the song.
  final double start;
  final String text;

  /// Where each word starts: seconds, and its first letter in [text].
  final List<(double, int)> words;
}

/// The lyrics of the song [id]. Without timing there are no lines.
@immutable
class LockPlayerLyrics {
  const LockPlayerLyrics(this.id, this.lines);

  factory LockPlayerLyrics.fromMap(Map<Object?, Object?> map) =>
      LockPlayerLyrics(map['id'] as String? ?? '', [
        for (final line in map['lines'] as List<Object?>? ?? const [])
          if (line is List<Object?> && line.length == 3)
            LockPlayerLine((line[0]! as num) / 1000, line[1]! as String, [
              for (
                var i = 0, words = line[2]! as List<Object?>;
                i + 1 < words.length;
                i += 2
              )
                ((words[i]! as num) / 1000, (words[i + 1]! as num).toInt()),
            ]),
      ]);

  static const none = LockPlayerLyrics('', []);

  final String id;
  final List<LockPlayerLine> lines;

  Map<String, Object?> toMap() => {
    'id': id,
    'lines': [
      for (final line in lines)
        [
          (line.start * 1000).round(),
          line.text,
          [
            for (final (start, letter) in line.words) ...[
              (start * 1000).round(),
              letter,
            ],
          ],
        ],
    ],
  };
}

/// What plays, and where it is: [position] at the wall clock time [at],
/// moving on at [speed].
@immutable
class LockPlayerState {
  const LockPlayerState({
    this.song,
    this.previous,
    this.next,
    this.later = const [],
    this.index = 0,
    this.playing = false,
    this.position = Duration.zero,
    this.at = 0,
    this.speed = 0,
    this.loved = false,
    this.canLove = false,
    this.shuffled = false,
    this.repeat = AudioServiceRepeatMode.none,
  });

  factory LockPlayerState.fromMap(Map<Object?, Object?> map) {
    LockPlayerSong? song(String key) => switch (map[key]) {
      final Map<Object?, Object?> value => LockPlayerSong.fromMap(value),
      _ => null,
    };
    return LockPlayerState(
      song: song('song'),
      previous: song('previous'),
      next: song('next'),
      later: [
        for (final song in map['later'] as List<Object?>? ?? const [])
          if (song is Map<Object?, Object?>) LockPlayerSong.fromMap(song),
      ],
      index: (map['index'] as num? ?? 0).toInt(),
      playing: map['playing'] == true,
      position: Duration(milliseconds: (map['position'] as num? ?? 0).toInt()),
      at: (map['at'] as num? ?? 0).toInt(),
      speed: (map['speed'] as num? ?? 0).toDouble(),
      loved: map['loved'] == true,
      canLove: map['canLove'] == true,
      shuffled: map['shuffled'] == true,
      repeat:
          AudioServiceRepeatMode.values.asNameMap()[map['repeat']] ??
          AudioServiceRepeatMode.none,
    );
  }

  final LockPlayerSong? song;
  final LockPlayerSong? previous;
  final LockPlayerSong? next;

  /// The songs after [next], for a page that lists them, and the place of
  /// [song] in the queue.
  final List<LockPlayerSong> later;
  final int index;
  final bool playing;
  final Duration position;

  /// Milliseconds since the epoch.
  final int at;
  final double speed;
  final bool loved;

  /// Only songs go to Loved, not episodes or stations.
  final bool canLove;
  final bool shuffled;
  final AudioServiceRepeatMode repeat;

  /// Seconds into the song at the wall clock time [now].
  double secondsAt(int now) {
    final moved = speed == 0 ? 0 : (now - at) * speed;
    final seconds = (position.inMilliseconds + moved) / 1000;
    final end = (song?.length.inMilliseconds ?? 0) / 1000;
    return end > 0 ? seconds.clamp(0, end) : (seconds < 0 ? 0 : seconds);
  }

  /// The same song, changed here before the player answers.
  LockPlayerState changed({
    bool? playing,
    bool? loved,
    Duration? position,
    bool? shuffled,
    AudioServiceRepeatMode? repeat,
    required int at,
  }) {
    final plays = playing ?? this.playing;
    return LockPlayerState(
      song: song,
      previous: previous,
      next: next,
      later: later,
      index: index,
      playing: plays,
      position:
          position ?? Duration(milliseconds: (secondsAt(at) * 1000).round()),
      at: at,
      speed: !plays
          ? 0
          : speed == 0
          ? 1
          : speed,
      loved: loved ?? this.loved,
      canLove: canLove,
      shuffled: shuffled ?? this.shuffled,
      repeat: repeat ?? this.repeat,
    );
  }

  /// The song [way] places from this one at its start, before the player
  /// answers. Null where none is known there.
  LockPlayerState? skipped(int way, {required int at}) {
    final songs = [?previous, ?song, ?next, ...later];
    final to = (previous == null ? 0 : 1) + way;
    if (song == null || way == 0 || to < 0 || to >= songs.length) return null;
    return LockPlayerState(
      song: songs[to],
      previous: to == 0 ? null : songs[to - 1],
      next: songs.elementAtOrNull(to + 1),
      later: songs.skip(to + 2).toList(),
      index: index + way,
      playing: playing,
      at: at,
      speed: !playing || speed > 0 ? speed : 1,
      canLove: canLove,
      shuffled: shuffled,
      repeat: repeat,
    );
  }

  Map<String, Object?> toMap() => {
    'song': song?.toMap(),
    'previous': previous?.toMap(),
    'next': next?.toMap(),
    'later': [for (final song in later) song.toMap()],
    'index': index,
    'playing': playing,
    'position': position.inMilliseconds,
    'at': at,
    'speed': speed,
    'loved': loved,
    'canLove': canLove,
    'shuffled': shuffled,
    'repeat': repeat.name,
  };
}
