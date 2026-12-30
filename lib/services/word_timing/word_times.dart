import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:path_provider/path_provider.dart';

final _log = AppLogger('WordTimes');

/// When the words of one song's lyrics are sung, as heard on this device.
class WordTimes {
  const WordTimes(this.lines, {this.shown = true});

  /// The start in milliseconds of each part of each line, on the lyrics'
  /// own clock; null for a line that stays whole.
  final List<List<int>?> lines;

  /// Whether the player shows them; hidden ones stay for later.
  final bool shown;

  /// The song was heard but its voice could not be followed.
  bool get missed => lines.every((line) => line == null);

  WordTimes withShown(bool shown) => WordTimes(lines, shown: shown);

  Object toJson() => {'lines': lines, if (!shown) 'shown': false};

  static WordTimes? fromJson(Object? json) {
    if (json case {'lines': final List<Object?> lines}) {
      final times = <List<int>?>[];
      for (final line in lines) {
        if (line == null) {
          times.add(null);
        } else if (line is List && line.every((time) => time is int)) {
          times.add(line.cast<int>().toList(growable: false));
        } else {
          return null;
        }
      }
      return WordTimes(times, shown: json['shown'] != false);
    }
    return null;
  }
}

/// Whether [lyrics] have a time for every line and none for a word, so that
/// listening to the song could add them.
bool lyricsWantWordTimes(ParsedLyrics lyrics) =>
    lyrics.synced &&
    !lyrics.wordSynced &&
    lyrics.lines.any((line) => line.text.trim().isNotEmpty) &&
    !lyrics.lines.any((line) => line.hasWordTiming);

final _keys = Expando<String>();

/// Names [lyrics] by their lines and the times of those.
String wordTimesKey(ParsedLyrics lyrics) => _keys[lyrics] ??= sha256
    .convert(
      utf8.encode(
        [
          for (final line in lyrics.lines)
            '${line.time.inMilliseconds} ${line.text}',
        ].join('\n'),
      ),
    )
    .toString()
    .substring(0, 32);

// Scripts written without spaces light up a character at a time.
final _unspaced = RegExp(
  r'[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Thai}'
  r'\p{Script=Lao}\p{Script=Khmer}\p{Script=Myanmar}]',
  unicode: true,
);
final _letter = RegExp(r'[\p{L}\p{N}]', unicode: true);
final _space = RegExp(r'\s');

/// [text] in the parts that light up one after another. Joined they are the
/// text again: spaces and signs belong to the part before them.
List<String> wordTimingParts(String text) {
  final parts = <String>[];
  var part = StringBuffer();
  var hasLetter = false;
  var spaced = false;
  void close() {
    parts.add(part.toString());
    part = StringBuffer();
    hasLetter = spaced = false;
  }

  for (final character in text.characters) {
    if (_space.hasMatch(character)) {
      part.write(character);
      spaced = true;
      continue;
    }
    final letter = _letter.hasMatch(character);
    if (letter && hasLetter && (spaced || _unspaced.hasMatch(character))) {
      close();
    } else if (letter && hasLetter && _unspaced.hasMatch(part.toString())) {
      // A Latin word right after a character of such a script.
      close();
    }
    part.write(character);
    // Spaces before the first letter do not end the word they lead to.
    if (letter && !hasLetter) spaced = false;
    hasLetter |= letter;
  }
  if (part.isNotEmpty) {
    // A line that ends in signs keeps them with its last word.
    if (hasLetter || parts.isEmpty) {
      close();
    } else {
      parts.last += part.toString();
    }
  }
  return parts;
}

/// [lyrics] with [times] on their words. A line whose parts do not match
/// stays whole, as does one that was not heard well.
ParsedLyrics lyricsWithWordTimes(ParsedLyrics lyrics, WordTimes times) {
  if (!times.shown || times.missed) return lyrics;
  if (times.lines.length != lyrics.lines.length) return lyrics;
  var timed = false;
  final lines = <LyricLine>[];
  for (final (index, line) in lyrics.lines.indexed) {
    final starts = times.lines[index];
    final parts = starts == null
        ? const <String>[]
        : wordTimingParts(line.text);
    if (starts == null || parts.isEmpty || parts.length != starts.length) {
      lines.add(line);
      continue;
    }
    timed = true;
    lines.add(
      LyricLine(
        time: line.time,
        end: line.end,
        text: line.text,
        words: List.unmodifiable([
          for (final (word, text) in parts.indexed)
            LyricWord(
              time: Duration(milliseconds: starts[word]),
              text: text,
            ),
        ]),
        romanization: line.romanization,
        romanizationWords: line.romanizationWords,
        translation: line.translation,
        translationWords: line.translationWords,
        voice: line.voice,
        isBackground: line.isBackground,
        vocalGroup: line.vocalGroup,
      ),
    );
  }
  if (!timed) return lyrics;
  return ParsedLyrics(
    synced: lyrics.synced,
    wordSynced: true,
    lines: List.unmodifiable(lines),
    plainText: lyrics.plainText,
    writers: lyrics.writers,
    provider: lyrics.provider,
  );
}

/// Keeps the word times of songs in one file of this device, apart from the
/// lyrics themselves. The songs played longest ago leave first.
class WordTimesStore {
  WordTimesStore({Future<Directory> Function()? root, this.maxSongs = 1000})
    : _root = root ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _root;
  final int maxSongs;
  Future<Map<String, WordTimes>>? _loading;
  Future<void> _writes = Future.value();

  Future<File> get _file async =>
      File('${(await _root()).path}/word_times.json');

  Future<Map<String, WordTimes>> _songs() => _loading ??= () async {
    final songs = <String, WordTimes>{};
    try {
      final file = await _file;
      if (await file.exists()) {
        final json = jsonDecode(await file.readAsString());
        if (json case {'songs': final Map<String, dynamic> stored}) {
          for (final MapEntry(:key, :value) in stored.entries) {
            final times = WordTimes.fromJson(value);
            if (times != null) songs[key] = times;
          }
        }
      }
    } catch (error) {
      _log.w('Ignoring unreadable word times: ${error.runtimeType}');
    }
    return songs;
  }();

  Future<WordTimes?> read(String key) async {
    final songs = await _songs();
    final times = songs.remove(key);
    // The last one of the map is the one used last.
    if (times != null) songs[key] = times;
    return times;
  }

  Future<void> write(String key, WordTimes times) async {
    final songs = await _songs();
    songs.remove(key);
    songs[key] = times;
    while (songs.length > maxSongs) {
      songs.remove(songs.keys.first);
    }
    await (_writes = _writes.then((_) => _save(songs)));
  }

  static List<int> _encode(Map<String, WordTimes> songs) =>
      JsonUtf8Encoder().convert({
        'version': 1,
        'songs': {
          for (final MapEntry(:key, :value) in songs.entries)
            key: value.toJson(),
        },
      });

  static Future<List<int>> _encodeAside(Map<String, WordTimes> songs) =>
      Isolate.run(() => _encode(songs));

  Future<void> _save(Map<String, WordTimes> songs) async {
    try {
      final file = await _file;
      await file.parent.create(recursive: true);
      final fresh = File('${file.path}.tmp');
      // A few hundred songs are megabytes of text, while the lyrics move.
      final bytes = songs.length < 40
          ? _encode(songs)
          : await _encodeAside(Map.of(songs));
      await fresh.writeAsBytes(bytes, flush: true);
      await fresh.rename(file.path);
    } catch (error) {
      _log.w('Could not save word times: ${error.runtimeType}');
    }
  }
}
