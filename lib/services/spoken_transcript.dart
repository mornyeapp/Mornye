import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;
import 'package:mornye/services/lyrics_sidecar.dart';
import 'package:mornye/services/lyrics_translation.dart';
import 'package:mornye/utils/lyrics_parser.dart';
import 'package:path_provider/path_provider.dart';

const maxTranscriptBytes = 8 * 1024 * 1024;

final _cue = RegExp(
  r'^(?:(\d+):)?(\d{1,2}):(\d{2})[.,](\d{1,3})\s+-->\s+'
  r'(?:(\d+):)?(\d{1,2}):(\d{2})[.,](\d{1,3})(?:\s.*)?$',
);

Duration _clock(RegExpMatch match, int start) => Duration(
  hours: int.parse(match[start] ?? '0'),
  minutes: int.parse(match[start + 1]!),
  seconds: int.parse(match[start + 2]!),
  milliseconds: int.parse(match[start + 3]!.padRight(3, '0')),
);

ParsedLyrics timedTranscript(List<LyricLine> lines) =>
    ParsedLyrics(synced: true, wordSynced: false, lines: lines, plainText: '');

/// SRT, WebVTT, Podcast Index JSON and local LRC. Untimed publisher text
/// stays readable without inventing positions to seek to.
ParsedLyrics parseTranscript(String raw, {String type = ''}) {
  final text = raw
      .replaceFirst('\uFEFF', '')
      .replaceAll(RegExp(r'\r\n?'), '\n')
      .trim();
  if (text.isEmpty) return ParsedLyrics.empty;
  final lines = <LyricLine>[];
  void add(Duration start, Duration? end, String body) {
    if (body.trim().isEmpty ||
        start.isNegative ||
        (end != null && end <= start)) {
      return;
    }
    lines.add(LyricLine(time: start, end: end, text: body.trim()));
  }

  if (type.contains('json') || text.startsWith('{')) {
    final data = jsonDecode(text);
    if (data case {'segments': final List<Object?> segments}) {
      for (final entry in segments) {
        if (entry is! Map<String, dynamic>) continue;
        final start = entry['startTime'] ?? entry['start'];
        final end = entry['endTime'] ?? entry['end'];
        final body = entry['body'] ?? entry['text'];
        if (start is! num || body is! String) continue;
        add(
          Duration(milliseconds: (1000 * start).round()),
          end is num ? Duration(milliseconds: (1000 * end).round()) : null,
          body,
        );
      }
    }
  } else if (text.contains('-->') ||
      text.startsWith('WEBVTT') ||
      type.contains('vtt') ||
      type.contains('srt') ||
      type.contains('subrip')) {
    for (final block in text.split(RegExp(r'\n[ \t]*\n+'))) {
      final rows = block.trim().split('\n');
      if (rows.first.startsWith('NOTE') || rows.first == 'STYLE') continue;
      final index = rows.first.contains('-->') ? 0 : 1;
      if (rows.length <= index + 1) continue;
      final match = _cue.firstMatch(rows[index].trim());
      if (match == null) continue;
      final body = rows.skip(index + 1).join('\n');
      add(
        _clock(match, 1),
        _clock(match, 5),
        body.contains(RegExp('[<&]'))
            ? html.parseFragment(body).text ?? ''
            : body,
      );
    }
  } else if (type.contains('html')) {
    final document = html.parse(text);
    for (final element in document.querySelectorAll(
      'script,style,nav,header,footer',
    )) {
      element.remove();
    }
    final paragraphs = document.querySelectorAll('p');
    final body = paragraphs.isEmpty
        ? document.body?.text ?? ''
        : paragraphs.map((p) => p.text).join('\n');
    return lyricsWithPlainLines(
      ParsedLyrics(
        synced: false,
        wordSynced: false,
        lines: const [],
        plainText: body.trim(),
      ),
    );
  } else {
    if (text.startsWith('<') && !text.startsWith('<tt')) {
      return ParsedLyrics.empty;
    }
    final parsed = LyricsParser.parse(text);
    if (type == 'lrc' && !parsed.synced) return ParsedLyrics.empty;
    return lyricsWithPlainLines(parsed);
  }
  lines.sort((a, b) => a.time.compareTo(b.time));
  return timedTranscript(lines);
}

Future<ParsedLyrics> decodeTranscript(String text, String type) =>
    compute(_decode, (text, type));

ParsedLyrics _decode((String, String) input) =>
    parseTranscript(input.$1, type: input.$2);

/// A manual import or completed local transcription wins over automatic
/// discovery. Keep each episode or book part independent of its file path.
class TranscriptStore {
  TranscriptStore({Future<Directory> Function()? root})
    : _root = root ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _root;
  static const selectedProvider = 'mornye:spoken:selected';

  Future<File> file(String id, String suffix) async {
    final key = sha256.convert(utf8.encode(id));
    final dir = Directory('${(await _root()).path}/transcripts');
    await dir.create(recursive: true);
    return File('${dir.path}/$key.$suffix');
  }

  Future<void> save(
    String id,
    ParsedLyrics data, {
    String suffix = 'selected',
  }) async {
    final target = await file(id, suffix);
    final tmp = File('${target.path}.tmp');
    final rows = [
      for (final line in data.lines)
        [
          line.time.inMilliseconds,
          line.end?.inMilliseconds,
          line.text,
          line.translation,
        ],
    ];
    await tmp.writeAsString(
      jsonEncode({'synced': data.synced, 'rows': rows}),
      flush: true,
    );
    await tmp.rename(target.path);
  }

  Future<ParsedLyrics?> read(String id, String suffix) async {
    final saved = await file(id, suffix);
    if (!await saved.exists()) return null;
    try {
      final json =
          jsonDecode(await saved.readAsString()) as Map<String, dynamic>;
      final lines = [
        for (final row in json['rows'] as List<Object?>)
          if (row case [
            final int start,
            final int? end,
            final String text,
            final String? translation,
          ])
            LyricLine(
              time: Duration(milliseconds: start),
              end: end == null ? null : Duration(milliseconds: end),
              text: text,
              translation: translation,
            ),
      ];
      if (lines.isEmpty && !suffix.startsWith('partial-')) return null;
      return ParsedLyrics(
        synced: json['synced'] == true,
        provider: suffix == 'selected' ? selectedProvider : null,
        wordSynced: false,
        lines: lines,
        plainText: '',
      );
    } on Object {
      return null;
    }
  }

  Future<ParsedLyrics?> load(
    String id,
    String source, {
    Map<String, String> feeds = const {},
    required http.Client client,
  }) async {
    final selected = await read(id, 'selected');
    if (selected != null) return selected;
    for (final ext in ['srt', 'vtt', 'lrc']) {
      try {
        final text = await LyricsSidecarStore(extension: ext).read(source);
        if (text == null) continue;
        final parsed = await decodeTranscript(text, ext);
        if (!parsed.isEmpty) return parsed;
      } on Object {
        // Another format or a publisher transcript may still be available.
      }
    }
    final cached = await read(id, 'publisher');
    if (cached != null) return cached;
    final candidates = feeds.entries.toList();
    int priority(MapEntry<String, String> entry) =>
        RegExp('vtt|srt|subrip|lrc|json').hasMatch(entry.value) ? 0 : 1;
    candidates.sort((a, b) => priority(a).compareTo(priority(b)));
    for (final entry in candidates.take(5)) {
      final uri = Uri.tryParse(entry.key);
      if (uri == null ||
          !['https', 'http'].contains(uri.scheme) ||
          uri.host.isEmpty) {
        continue;
      }
      try {
        final response = await client
            .send(http.Request('GET', uri))
            .timeout(const Duration(seconds: 15));
        if (response.statusCode != 200 ||
            (response.contentLength ?? 0) > maxTranscriptBytes) {
          await response.stream.listen(null).cancel();
          continue;
        }
        final bytes = BytesBuilder(copy: false);
        await for (final chunk in response.stream.timeout(
          const Duration(seconds: 15),
        )) {
          if (bytes.length + chunk.length > maxTranscriptBytes) {
            throw const FormatException();
          }
          bytes.add(chunk);
        }
        final parsed = await decodeTranscript(
          utf8.decode(bytes.takeBytes(), allowMalformed: true),
          entry.value,
        );
        if (parsed.isEmpty) continue;
        await save(id, parsed, suffix: 'publisher');
        return parsed;
      } on Exception {
        continue;
      }
    }
    return null;
  }
}
