import 'dart:io';

import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/services/romanization/kana.dart';
import 'package:mornye/services/romanization/text_romanizer.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:path_provider/path_provider.dart';

/// Generated parts by original line index. Repeats can share a reading even
/// when another occurrence already has its own timed pronunciation.
typedef JapaneseParts = Map<int, List<String>>;

/// The text whose UTF-16 offsets the player uses to restore word timing.
String romanizationSource(LyricLine line) =>
    line.hasWordTiming ? line.words.map((word) => word.text).join() : line.text;

final _whitespace = RegExp(r'\s');

/// Check the supplied timing against its own text, never against a dictionary
/// spelling. Providers may group syllables differently from the Japanese.
bool hasTimedRomaji(LyricLine line) {
  final text = line.romanization?.trim() ?? '';
  final words = line.romanizationWords;
  if (words.isEmpty || !isLatinReading(text)) return false;
  // One timestamp for a whole phrase cannot highlight individual words.
  if (words.length == 1 &&
      line.words.length > 1 &&
      _whitespace.hasMatch(text)) {
    return false;
  }
  final timed = StringBuffer();
  Duration? previous;
  final start = line.words.firstOrNull?.time ?? line.time;
  final end = line.end ?? line.words.lastOrNull?.end;
  for (final word in words) {
    final stop = word.end;
    if (word.text.trim().isEmpty ||
        word.time.isNegative ||
        (previous != null && word.time <= previous) ||
        (stop != null && (stop <= word.time || stop <= start)) ||
        (end != null && word.time >= end)) {
      return false;
    }
    timed.write(word.text);
    previous = word.time;
  }
  return timed.toString().trim() == text;
}

final _internalTsu = RegExp(r'^([^っッ]+)[っッ][^っッ]+$');

/// Share the same request between the player and previews.
/// Expando lets the dictionary results go when the song leaves memory.
class JapaneseReadingLoader {
  JapaneseReadingLoader({bool? enabled, Directory? cacheDirectory})
    : _cacheDirectory = cacheDirectory,
      enabled =
          enabled ??
          (Platform.isAndroid || Platform.isIOS || isDesktopPlatform);

  final bool enabled;
  Directory? _cacheDirectory;
  final _requests = Expando<Future<JapaneseParts>>();
  final _results = Expando<JapaneseParts>();

  JapaneseParts? cached(ParsedLyrics lyrics) => _results[lyrics];

  Future<JapaneseParts> load(
    ParsedLyrics lyrics,
    Iterable<LyricLine> lines,
    TextRomanizer romanizer,
  ) => _requests[lyrics] ??= _read(lyrics, lines, romanizer);

  Future<JapaneseParts> _read(
    ParsedLyrics lyrics,
    Iterable<LyricLine> lines,
    TextRomanizer romanizer,
  ) async {
    final results = <int, List<String>>{};
    final requests = <String, List<int>>{};
    for (final (index, line) in lines.indexed) {
      if (!writtenIn(line.text, const {LyricsScript.han, LyricsScript.kana}) ||
          hasTimedRomaji(line)) {
        continue;
      }
      (requests[romanizationSource(line)] ??= []).add(index);
    }
    try {
      if (requests.isNotEmpty) {
        final cache = _cacheDirectory ??= await getApplicationCacheDirectory();
        final rows = await PlatformBridge.runNativeDataJob({
          'operation': 'japanese_readings',
          'cache_directory': cache.path,
          'lines': requests.keys.toList(),
        });
        for (final entry in requests.entries) {
          final text = entry.key;
          final row = rows[text];
          if (row is! List<Object?> || row.any((item) => item is! String)) {
            continue;
          }
          final parts = _parts(text, row.cast<String>(), romanizer);
          if (parts == null) continue;
          for (final index in entry.value) {
            results[index] = parts;
          }
        }
      }
    } on Exception catch (error) {
      // Keep the local kana converter and any existing readings available.
      AppLogger(
        'JapaneseReadings',
      ).w('Dictionary unavailable: ${error.runtimeType}');
    }
    return _results[lyrics] = results;
  }

  // Convert joined readings so a small っ can double the consonant of the
  // next token. Then project back to the spans of the original Japanese.
  List<String>? _parts(
    String text,
    List<String> tokens,
    TextRomanizer romanizer,
  ) {
    if (tokens.isEmpty || tokens.length.isOdd) return null;
    final kana = StringBuffer();
    for (var i = 1; i < tokens.length; i += 2) {
      kana.write(tokens[i]);
    }
    final latin = romanizer.romanize(kana.toString());
    // Unknown kanji: never show a partial reading.
    if (latin == null) return null;
    final parts = List.filled(text.length, '');
    var source = 0;
    var offset = 0;
    for (var i = 0; i < tokens.length; i += 2) {
      final surface = tokens[i];
      final reading = tokens[i + 1];
      if (surface.isEmpty || !text.startsWith(surface, source)) return null;
      final end = offset + reading.length;
      // Preserve kana timing, including kana after a kanji stem (歌っ → ウタッ).
      // Keep compound readings together when there is no safe character split.
      final unchanged = reading.trimLeft() == surface;
      var tail = surface.length;
      var cut = end;
      // IPADIC can fold the honorific 様 into the preceding noun. Only
      // separate it when the dictionary confirms the suffix is read "sama".
      if (tail > 1 &&
          surface.endsWith('様') &&
          reading.endsWith('サマ') &&
          reading.trimLeft().length > 2) {
        tail--;
        cut -= 2;
        parts[source + tail] = latin.sublist(cut, end).join();
      }
      while (tail > 1 &&
          cut > offset + 1 &&
          (unchanged || isKana(surface.codeUnitAt(tail - 1)))) {
        tail--;
        cut--;
        parts[source + tail] = latin[cut];
      }
      // A unique internal small tsu marks the same break in both scripts
      // (引っ|越し → ヒッ|コシ). Leave ambiguous compounds together.
      if (tail >= 3) {
        final stem = reading.substring(0, cut - offset).trimLeft();
        final tsu = _internalTsu
            .firstMatch(surface.substring(0, tail))?[1]
            ?.length;
        final split = _internalTsu.firstMatch(stem)?[1]?.length;
        if (tsu != null && split != null) {
          final boundary = cut - stem.length + split;
          parts[source + tsu + 1] = latin.sublist(boundary + 1, cut).join();
          parts[source + tsu] = latin[boundary];
          cut = boundary;
        }
      }
      parts[source] = latin.sublist(offset, cut).join();
      source += surface.length;
      offset = end;
    }
    return source == text.length ? parts : null;
  }
}
