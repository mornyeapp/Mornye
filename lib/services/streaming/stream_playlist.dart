import 'dart:convert';

import 'package:flutter/foundation.dart';

/// What a remote resource holds, as far as opening a stream goes.
enum StreamResourceKind {
  /// Audio bytes to play as they come.
  audio,

  /// An HLS playlist, which the platform players read themselves.
  hls,

  /// A small list pointing at the real stream.
  playlist,

  /// Text that is no playlist, such as a web page.
  unknown,
}

enum StreamPlaylistFormat { m3u, pls, asx, xspf }

/// One stream a playlist points at.
@immutable
class StreamCandidate {
  const StreamCandidate(this.url, {this.title});

  final Uri url;
  final String? title;

  @override
  bool operator ==(Object other) =>
      other is StreamCandidate && other.url == url && other.title == title;

  @override
  int get hashCode => Object.hash(url, title);

  @override
  String toString() => 'StreamCandidate($url, $title)';
}

/// What [StreamPlaylists.classify] found.
@immutable
class StreamResource {
  const StreamResource(this.kind, {this.format, this.candidates = const []});

  final StreamResourceKind kind;

  /// The playlist format, for [StreamResourceKind.playlist].
  final StreamPlaylistFormat? format;

  /// The streams a playlist points at, in its order, without repeats.
  final List<StreamCandidate> candidates;
}

/// Pure parsers for the small playlists a station link often is.
abstract final class StreamPlaylists {
  static const hlsTypes = {
    'application/vnd.apple.mpegurl',
    'application/x-mpegurl',
    'audio/x-mpegurl',
    'audio/mpegurl',
  };
  static const _playlistTypes = {
    ...hlsTypes,
    'audio/x-scpls',
    'audio/scpls',
    'application/pls+xml',
    'video/x-ms-asf',
    'video/x-ms-asx',
    'application/vnd.ms-asf',
    'application/xspf+xml',
    'text/plain',
    'text/html',
    'application/xml',
    'text/xml',
    'application/octet-stream',
  };
  static const _playlistExtensions = {'m3u', 'm3u8', 'pls', 'asx', 'xspf'};

  /// The media type of [contentType] in lower case, without parameters.
  static String mimeOf(String? contentType) =>
      (contentType ?? '').split(';').first.trim().toLowerCase();

  /// Whether a response with [contentType] from [url] may be a playlist,
  /// so its body is worth reading past the first bytes.
  static bool mayBePlaylist(String? contentType, Uri url) {
    final mime = mimeOf(contentType);
    return mime.isEmpty ||
        _playlistTypes.contains(mime) ||
        mime.startsWith('text/') ||
        _playlistExtensions.contains(_extensionOf(url));
  }

  /// Decides what [bytes] (all of a small body, or the first bytes of a
  /// stream) from [url] served as [contentType] are. HLS is told by its
  /// `#EXT-X-` tags, since some servers send plain M3U under the HLS types.
  static StreamResource classify(
    List<int> bytes, {
    String? contentType,
    required Uri url,
  }) {
    final mime = mimeOf(contentType);
    if (bytes.isEmpty) {
      if (hlsTypes.contains(mime) && mime != 'audio/x-mpegurl') {
        return const StreamResource(StreamResourceKind.hls);
      }
      if (mime.startsWith('audio/') && !_playlistTypes.contains(mime)) {
        return const StreamResource(StreamResourceKind.audio);
      }
      return const StreamResource(StreamResourceKind.unknown);
    }
    if (sniffAudioType(bytes) != null || !looksTextual(bytes)) {
      return const StreamResource(StreamResourceKind.audio);
    }
    final text = decodeText(bytes);
    final lower = text.toLowerCase();
    final start = lower.trimLeft();
    final extension = _extensionOf(url);
    if (start.startsWith('[playlist]') ||
        RegExp(r'^\s*file\d+\s*=', multiLine: true).hasMatch(lower)) {
      return _playlist(StreamPlaylistFormat.pls, parsePls(text, url));
    }
    if (lower.contains('<asx')) {
      return _playlist(StreamPlaylistFormat.asx, parseAsx(text, url));
    }
    if (lower.contains('<playlist') &&
        (lower.contains('xspf') || lower.contains('<tracklist'))) {
      return _playlist(StreamPlaylistFormat.xspf, parseXspf(text, url));
    }
    if (lower.contains('#ext-x-')) {
      return const StreamResource(StreamResourceKind.hls);
    }
    final candidates = parseM3u(text, url);
    if (start.startsWith('#extm3u') ||
        hlsTypes.contains(mime) ||
        extension == 'm3u' ||
        extension == 'm3u8' ||
        candidates.isNotEmpty && !_looksLikeMarkup(start)) {
      return _playlist(StreamPlaylistFormat.m3u, candidates);
    }
    return const StreamResource(StreamResourceKind.unknown);
  }

  static StreamResource _playlist(
    StreamPlaylistFormat format,
    List<StreamCandidate> candidates,
  ) => StreamResource(
    StreamResourceKind.playlist,
    format: format,
    candidates: candidates,
  );

  static bool _looksLikeMarkup(String start) =>
      start.startsWith('<!doctype') ||
      start.startsWith('<html') ||
      start.startsWith('<?xml');

  /// Whether [bytes] read as text rather than as encoded audio.
  static bool looksTextual(List<int> bytes) {
    final end = bytes.length < 1024 ? bytes.length : 1024;
    var control = 0;
    for (var i = 0; i < end; i++) {
      final byte = bytes[i];
      if (byte == 0) return false;
      if (byte < 0x09 || (byte > 0x0D && byte < 0x20 && byte != 0x1B)) {
        control++;
      }
    }
    return control * 100 <= end;
  }

  /// Utf-8 text, latin1 when the bytes are not valid utf-8.
  static String decodeText(List<int> bytes) {
    final body =
        bytes.length >= 3 &&
            bytes[0] == 0xEF &&
            bytes[1] == 0xBB &&
            bytes[2] == 0xBF
        ? bytes.sublist(3)
        : bytes;
    try {
      return utf8.decode(body);
    } on FormatException {
      return latin1.decode(body, allowInvalid: true);
    }
  }

  /// M3U and plain-list M3U8: one entry per line, `#EXTINF` titles.
  static List<StreamCandidate> parseM3u(String text, Uri base) {
    final out = <StreamCandidate>[];
    String? title;
    for (final raw in const LineSplitter().convert(text)) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      if (line.startsWith('#')) {
        if (line.toUpperCase().startsWith('#EXTINF:')) {
          title = _extinfTitle(line.substring(8));
        }
        continue;
      }
      final url = resolveEntry(base, line);
      if (url != null) out.add(StreamCandidate(url, title: title));
      title = null;
    }
    return _unique(out);
  }

  static String? _extinfTitle(String rest) {
    var quoted = false;
    for (var i = 0; i < rest.length; i++) {
      final char = rest[i];
      if (char == '"') quoted = !quoted;
      if (char == ',' && !quoted) return _nonEmpty(rest.substring(i + 1));
    }
    return null;
  }

  /// PLS: `FileN=` and `TitleN=` lines, in the order of N.
  static List<StreamCandidate> parsePls(String text, Uri base) {
    final files = <int, String>{};
    final titles = <int, String>{};
    final pattern = RegExp(
      r'^\s*(file|title)(\d+)\s*=(.*)$',
      caseSensitive: false,
    );
    for (final raw in const LineSplitter().convert(text)) {
      final match = pattern.firstMatch(raw);
      if (match == null) continue;
      final index = int.parse(match.group(2)!);
      final value = match.group(3)!.trim();
      if (match.group(1)!.toLowerCase() == 'file') {
        files[index] = value;
      } else {
        titles[index] = value;
      }
    }
    final out = <StreamCandidate>[];
    for (final index in files.keys.toList()..sort()) {
      final url = resolveEntry(base, files[index]!);
      if (url != null) {
        out.add(StreamCandidate(url, title: _nonEmpty(titles[index])));
      }
    }
    return _unique(out);
  }

  /// ASX: `<ref href>` and `<entryref href>`, titled by their entry. Read
  /// leniently, since these files are often not well-formed XML.
  static List<StreamCandidate> parseAsx(String text, Uri base) {
    final entries = [
      for (final match in RegExp(
        r'<entry\b[^>]*>(.*?)</entry\s*>',
        caseSensitive: false,
        dotAll: true,
      ).allMatches(text))
        (match.start, match.end, _tagText(match.group(1)!, 'title')),
    ];
    final out = <StreamCandidate>[];
    for (final match in RegExp(
      r'''<(?:ref|entryref)\b[^>]*?\bhref\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))''',
      caseSensitive: false,
    ).allMatches(text)) {
      final href = match.group(1) ?? match.group(2) ?? match.group(3) ?? '';
      final url = resolveEntry(base, _unescapeXml(href));
      if (url == null) continue;
      String? title;
      for (final entry in entries) {
        if (match.start >= entry.$1 && match.start < entry.$2) title = entry.$3;
      }
      out.add(StreamCandidate(url, title: title));
    }
    return _unique(out);
  }

  /// XSPF: each track's `<location>` with its `<title>`.
  static List<StreamCandidate> parseXspf(String text, Uri base) {
    final out = <StreamCandidate>[];
    for (final track in RegExp(
      r'<track\b[^>]*>(.*?)</track\s*>',
      caseSensitive: false,
      dotAll: true,
    ).allMatches(text)) {
      final body = track.group(1)!;
      final title = _tagText(body, 'title');
      for (final location in RegExp(
        r'<location\b[^>]*>(.*?)</location\s*>',
        caseSensitive: false,
        dotAll: true,
      ).allMatches(body)) {
        final url = resolveEntry(base, _cdata(location.group(1)!));
        if (url != null) out.add(StreamCandidate(url, title: title));
      }
    }
    return _unique(out);
  }

  /// [entry] as an absolute http or https URL against [base]. The schemes
  /// old servers advertise for the same stream are read as http.
  static Uri? resolveEntry(Uri base, String entry) {
    final value = entry.trim();
    if (value.isEmpty ||
        value.startsWith(r'\') ||
        RegExp(r'^[a-zA-Z]:[\\/]').hasMatch(value)) {
      return null;
    }
    final parsed = Uri.tryParse(value) ?? Uri.tryParse(Uri.encodeFull(value));
    if (parsed == null) return null;
    Uri resolved;
    try {
      resolved = base.resolveUri(parsed);
    } on FormatException {
      return null;
    }
    const legacy = {'mms', 'mmsh', 'icy', 'icyx'};
    if (legacy.contains(resolved.scheme.toLowerCase())) {
      resolved = resolved.replace(scheme: 'http');
    }
    if ((resolved.scheme != 'http' && resolved.scheme != 'https') ||
        resolved.host.isEmpty) {
      return null;
    }
    return resolved.removeFragment();
  }

  /// The media type the first [bytes] of a stream show, if they show one.
  static String? sniffAudioType(List<int> bytes) {
    bool at(int offset, String ascii) {
      if (bytes.length < offset + ascii.length) return false;
      for (var i = 0; i < ascii.length; i++) {
        if (bytes[offset + i] != ascii.codeUnitAt(i)) return false;
      }
      return true;
    }

    if (at(0, 'ID3')) return 'audio/mpeg';
    if (at(0, 'OggS')) return 'audio/ogg';
    if (at(0, 'fLaC')) return 'audio/flac';
    if (at(0, 'RIFF') && at(8, 'WAVE')) return 'audio/wav';
    if (at(4, 'ftyp')) return 'audio/mp4';
    if (bytes.length >= 4 &&
        bytes[0] == 0x1A &&
        bytes[1] == 0x45 &&
        bytes[2] == 0xDF &&
        bytes[3] == 0xA3) {
      return 'audio/webm';
    }
    if (bytes.length >= 2 && bytes[0] == 0xFF) {
      // ADTS has layer bits 00; MPEG audio layers are 01 to 11.
      if (bytes[1] & 0xF6 == 0xF0) return 'audio/aac';
      if (bytes[1] & 0xE0 == 0xE0 && bytes[1] & 0x06 != 0) return 'audio/mpeg';
    }
    return null;
  }

  /// The media type the relay hands an engine for an audio stream: the
  /// upstream type with its common aliases folded (`audio/aacp` and
  /// `audio/x-aac` become `audio/aac`, mp3 aliases become `audio/mpeg`,
  /// `application/ogg` becomes `audio/ogg`), or the type the first bytes
  /// show when the upstream names none.
  static String audioContentType(String? contentType, List<int> head) {
    final mime = mimeOf(contentType);
    switch (mime) {
      case 'audio/aacp' ||
          'audio/x-aacp' ||
          'audio/x-aac' ||
          'audio/aac-adts' ||
          'audio/aac':
        return 'audio/aac';
      case 'audio/mpeg' ||
          'audio/mp3' ||
          'audio/mpeg3' ||
          'audio/x-mpeg' ||
          'audio/x-mp3' ||
          'audio/mpg':
        return 'audio/mpeg';
      case 'application/ogg' || 'audio/x-ogg' || 'audio/vorbis':
        return 'audio/ogg';
      case 'audio/x-flac':
        return 'audio/flac';
    }
    final sniffed = sniffAudioType(head);
    if (mime.startsWith('audio/') && !_playlistTypes.contains(mime)) {
      return mime;
    }
    if (mime.startsWith('video/') && !_playlistTypes.contains(mime)) {
      return sniffed ?? mime;
    }
    return sniffed ?? 'audio/mpeg';
  }

  /// A file extension for a relay path serving [mediaType], so engines that
  /// look at the path see the right kind of file.
  static String extensionFor(String mediaType) => switch (mimeOf(mediaType)) {
    'audio/mpeg' => 'mp3',
    'audio/aac' => 'aac',
    'audio/ogg' || 'audio/opus' => 'ogg',
    'audio/flac' => 'flac',
    'audio/mp4' || 'audio/x-m4a' || 'audio/m4a' => 'm4a',
    'audio/wav' || 'audio/x-wav' || 'audio/wave' => 'wav',
    'audio/webm' => 'webm',
    _ => 'audio',
  };

  static String _extensionOf(Uri url) {
    final segments = url.pathSegments;
    final last = segments.isEmpty ? '' : segments.last.toLowerCase();
    final dot = last.lastIndexOf('.');
    return dot < 0 ? '' : last.substring(dot + 1);
  }

  static String? _tagText(String body, String tag) {
    final match = RegExp(
      '<$tag\\b[^>]*>(.*?)</$tag\\s*>',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(body);
    return match == null ? null : _nonEmpty(_cdata(match.group(1)!));
  }

  static String _cdata(String value) {
    final match = RegExp(
      r'^\s*<!\[CDATA\[(.*?)\]\]>\s*$',
      dotAll: true,
    ).firstMatch(value);
    return match != null ? match.group(1)! : _unescapeXml(value);
  }

  static String _unescapeXml(String value) => value.replaceAllMapped(
    RegExp(r'&(#x[0-9a-fA-F]+|#\d+|amp|lt|gt|quot|apos);'),
    (match) {
      final name = match.group(1)!;
      if (name.startsWith('#')) {
        final code = name.startsWith('#x')
            ? int.tryParse(name.substring(2), radix: 16)
            : int.tryParse(name.substring(1));
        return code != null && code > 0 && code <= 0x10FFFF
            ? String.fromCharCode(code)
            : match.group(0)!;
      }
      return const {
        'amp': '&',
        'lt': '<',
        'gt': '>',
        'quot': '"',
        'apos': "'",
      }[name]!;
    },
  );

  static String? _nonEmpty(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  static List<StreamCandidate> _unique(List<StreamCandidate> candidates) {
    final seen = <Uri>{};
    return [
      for (final candidate in candidates)
        if (seen.add(candidate.url)) candidate,
    ];
  }
}
