import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

/// What a station says about itself in its `icy-*` response headers.
@immutable
class IcyHeaders {
  const IcyHeaders({
    this.name,
    this.genre,
    this.bitrate,
    this.description,
    this.url,
    this.metaInt,
  });

  /// Reads [headers] whose names are in lower case.
  factory IcyHeaders.from(Map<String, String> headers) {
    final metaInt = int.tryParse(headers['icy-metaint']?.trim() ?? '');
    return IcyHeaders(
      name: _text(headers['icy-name']),
      genre: _text(headers['icy-genre']),
      bitrate: int.tryParse((headers['icy-br'] ?? '').split(',').first.trim()),
      description: _text(headers['icy-description']),
      url: _text(headers['icy-url']),
      metaInt: metaInt != null && metaInt > 0 ? metaInt : null,
    );
  }

  final String? name;
  final String? genre;

  /// Kilobits per second.
  final int? bitrate;
  final String? description;
  final String? url;

  /// Audio bytes between two metadata blocks; null when the stream sends
  /// none.
  final int? metaInt;

  /// Header text arrives read as latin1; most stations send utf-8.
  static String? _text(String? value) {
    final trimmed = value?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    try {
      return utf8.decode(latin1.encode(trimmed));
    } on FormatException {
      return trimmed;
    } on ArgumentError {
      return trimmed;
    }
  }
}

/// One metadata block of an ICY stream.
@immutable
class IcyMetadata {
  const IcyMetadata({this.title, this.url, this.fields = const {}});

  /// `StreamTitle`, usually "artist - song"; null when empty or filtered as
  /// spot-block, zero-length non-music, or encoder junk metadata.
  final String? title;

  /// `StreamUrl`; null when empty.
  final String? url;

  /// Every `Key='value'` field of the block.
  final Map<String, String> fields;

  static final _fieldStartPattern = RegExp(
    r"(?:^|;)\s*([A-Za-z][A-Za-z0-9_]*)='",
  );

  /// Reads one block's bytes; null when it holds no field.
  static IcyMetadata? parse(List<int> block) {
    var end = block.length;
    while (end > 0 && (block[end - 1] == 0 || block[end - 1] == 0x20)) {
      end--;
    }
    if (end == 0) return null;
    final bytes = block.sublist(0, end);
    String text;
    try {
      text = utf8.decode(bytes);
    } on FormatException {
      text = latin1.decode(bytes);
    }
    final matches = _fieldStartPattern.allMatches(text).toList();
    if (matches.isEmpty) return null;
    final fields = <String, String>{};
    for (var i = 0; i < matches.length; i++) {
      final valueEnd = i + 1 < matches.length
          ? matches[i + 1].start
          : text.length;
      var value = text.substring(matches[i].end, valueEnd).trimRight();
      if (value.endsWith(';')) {
        value = value.substring(0, value.length - 1).trimRight();
      }
      if (value.endsWith("'")) value = value.substring(0, value.length - 1);
      fields[matches[i].group(1)!] = value;
    }
    String? field(String name) {
      final value = fields[name]?.trim();
      return value == null || value.isEmpty ? null : value;
    }

    final rawTitle = field('StreamTitle');
    return IcyMetadata(
      title: rawTitle == null ? null : _cleanStreamTitle(rawTitle),
      url: field('StreamUrl'),
      fields: Map.unmodifiable(fields),
    );
  }

  static final _mojibakeTrigger = RegExp(r'[ÃÂâð]');
  static final _controlChars = RegExp(r'[\x00-\x1F\x7F-\x9F]+');
  static final _invisibleFormatChars = RegExp(
    r'[\u200B\u200E\u200F\u202A-\u202E\u2060\uFEFF]+',
  );
  static final _minusLookalikes = RegExp(r'[\u02D7\u2212\uFE63\uFF0D]');
  static final _whitespace = RegExp(r'[\s\u00A0]+');
  static final _escapedAttrChar = RegExp(r'\\(["\\])');

  static final _structuredKeyPattern = RegExp(
    r'\b(?:text|title|artist|song_spot|MediaBaseId|amgArtworkURL|'
    r'amgTrackId|amgArtistId|spotInstanceId|itunesTrackId|cartcutId|length)="'
    r'(?:\\.|[^"\\])*(?:"|$)',
    caseSensitive: false,
  );
  static final _titleAttrPattern = RegExp(
    r'(?:^|[\s,;|"-])title="\s*((?:\\.|[^"\\\s])(?:\\.|[^"\\])*)"',
    caseSensitive: false,
  );
  static final _textAttrPattern = RegExp(
    r'(?:^|[\s,;|"-])text="\s*((?:\\.|[^"\\\s])(?:\\.|[^"\\])*)"',
    caseSensitive: false,
  );
  static final _artistAttrPattern = RegExp(
    r'(?:^|[\s,;|"-])artist="\s*((?:\\.|[^"\\\s])(?:\\.|[^"\\])*)"',
    caseSensitive: false,
  );
  static final _prefixArtistPattern = RegExp(
    r'^([^"=]+?)\s*[-\u2013\u2014|]\s*'
    r'(?:[A-Za-z_][A-Za-z0-9_-]*=""[,;\s]*)*(?:text|title)="',
    caseSensitive: false,
  );
  static final _songSpotPattern = RegExp(
    r'\bsong_spot="([A-Za-z])"',
    caseSensitive: false,
  );
  static final _lengthPattern = RegExp(
    r'\blength="(\d{2}:\d{2}:\d{2})"',
    caseSensitive: false,
  );
  static final _danglingKeyPrefix = RegExp(
    r',?\s*\b[A-Za-z_][A-Za-z0-9_-]*="\s*(?=[A-Za-z_][A-Za-z0-9_-]*=")',
  );
  static final _kvQuotedAttr = RegExp(
    r',?\s*\b[A-Za-z_][A-Za-z0-9_-]*="(?:\\.|[^"\\])*"',
  );
  static final _kvUnclosedAttr = RegExp(
    r',?\s*\b[A-Za-z_][A-Za-z0-9_-]*="(?:\\.|[^"\\])*$',
  );
  static final _danglingFlagQuote = RegExp(r'\b[A-Z]"\s*$');
  static final _outerSeparators = RegExp(
    r'^[\s,;:|\-\u2013\u2014]+|[\s,;:|\-\u2013\u2014]+$',
  );
  static final _onlyDashes = RegExp(r'^[\s\-\u2013\u2014]+$');
  static final _spotBlockPattern = RegExp(
    r'\bspot\s+block\b',
    caseSensitive: false,
  );
  static final _spotBlockMarkerPattern = RegExp(
    r'\bspot\s+block\s+(?:start|end|begin|break|in|out)\b',
    caseSensitive: false,
  );

  static final _htmlEntity = RegExp(
    r'&#[xX]([0-9a-fA-F]+);|&#(\d+);|&([A-Za-z]+);',
  );
  static const _namedEntities = <String, String>{
    'amp': '&',
    'lt': '<',
    'gt': '>',
    'quot': '"',
    'apos': "'",
    'nbsp': ' ',
    'ndash': '\u2013',
    'mdash': '\u2014',
    'rsquo': '\u2019',
    'lsquo': '\u2018',
    'rdquo': '\u201D',
    'ldquo': '\u201C',
  };

  /// Windows-1252 printable characters mapped from Unicode back to 0x80..0x9F.
  static const _cp1252Reverse = <int, int>{
    0x20AC: 0x80,
    0x201A: 0x82,
    0x0192: 0x83,
    0x201E: 0x84,
    0x2026: 0x85,
    0x2020: 0x86,
    0x2021: 0x87,
    0x02C6: 0x88,
    0x2030: 0x89,
    0x0160: 0x8A,
    0x2039: 0x8B,
    0x0152: 0x8C,
    0x017D: 0x8E,
    0x2018: 0x91,
    0x2019: 0x92,
    0x201C: 0x93,
    0x201D: 0x94,
    0x2022: 0x95,
    0x2013: 0x96,
    0x2014: 0x97,
    0x02DC: 0x98,
    0x2122: 0x99,
    0x0161: 0x9A,
    0x203A: 0x9B,
    0x0153: 0x9C,
    0x017E: 0x9E,
    0x0178: 0x9F,
  };

  static final _markupPattern = RegExp(
    r'<\?xml|<!\[CDATA\[|<>|'
    r'</[A-Za-z][A-Za-z0-9_:-]*\s*>|'
    r'<[A-Za-z][A-Za-z0-9_:-]*(?:\s+[^<>]*)?/>|'
    r'<[A-Za-z][A-Za-z0-9_:-]*\s+[A-Za-z_][A-Za-z0-9_:-]*\s*=\s*[^<>]*>|'
    r'<(?:html|head|body|title|meta|link|script|style|div|span|br|hr|img|font|'
    r'center|xml)\b[^<>]*>',
    caseSensitive: false,
  );
  static final _filePathPattern = RegExp(
    r'^[A-Za-z]:\\|^/(?:var|usr|home|tmp|opt|stream|audio|radio)/',
    caseSensitive: false,
  );
  static final _mediaExtPattern = RegExp(
    r'\.(?:mp3|aac|m3u8?|pls|ogg|opus|flac|wav|wma|xml|json)(?:\?|$|\b)',
    caseSensitive: false,
  );
  static final _bareIpPattern = RegExp(
    r'^\d{1,3}(?:\.\d{1,3}){3}(?::\d+)?(?:/\S*)?$',
  );
  static final _bareUuidPattern = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
    caseSensitive: false,
  );
  static final _bareUrlPattern = RegExp(
    r'^(?:https?://|www\.)\S+$',
    caseSensitive: false,
  );
  static final _knownKvPattern = RegExp(
    r'\b(?:stream_status|song_spot|MediaBaseId|amgTrackId|amgArtistId|'
    r'amgArtworkURL|spotInstanceId|itunesTrackId|cartcutId|bitrate|'
    r'samplerate|sample_rate|trackid|codec|retry)\s*=\s*\S+',
    caseSensitive: false,
  );
  static final _anyKvPairPattern = RegExp(
    r'\b[A-Za-z_][A-Za-z0-9_.-]{1,28}\s*=\s*[^\s;,]+',
  );
  static final _segmentSplitPattern = RegExp(r'[|;]');
  static final _unambiguousTechSegment = RegExp(
    r'^(?:mp3|aac\+?|ogg|opus|flac|wav|wma|bitrate|samplerate|'
    r'sample_rate|codec|encoder|icecast|shoutcast|autodj|auto_dj|'
    r'radioboss|azuracast|centovacast|trackid|metadata|buffer)$',
    caseSensitive: false,
  );
  static final _techSegment = RegExp(
    r'^(?:mp3|aac\+?|ogg|opus|flac|wav|wma|bitrate|samplerate|'
    r'sample_rate|codec|encoder|icecast|shoutcast|autodj|auto_dj|'
    r'radioboss|azuracast|centovacast|trackid|metadata|buffer|'
    r'stereo|mono|channels?|mode)$',
    caseSensitive: false,
  );
  static final _unambiguousTechUnit = RegExp(
    r'\b\d+(?:\.\d+)?\s*(?:kbps|khz|hz|bps)\b',
    caseSensitive: false,
  );
  static final _techKvColonSegment = RegExp(
    r'^(?:bitrate|samplerate|sample_rate|codec|channels?|encoder|'
    r'icecast|shoutcast|autodj|auto_dj|radioboss|azuracast|centovacast|'
    r'trackid|metadata|buffer|host|port|mode|format|status|retry|br|sr|ch)'
    r'\s*:\s*\S+',
    caseSensitive: false,
  );
  static final _numericSegment = RegExp(
    r'^\d+(?:\.\d+)?(?:\s*(?:kbps|hz|khz|ch|bps))?$',
    caseSensitive: false,
  );
  static final _encoderPlaceholderPattern = RegExp(
    r'^(?:no\s*meta(?:data)?|stream\s*(?:offline|title|name|error|down)|'
    r'spot\s+block(?:\s+(?:start|end|begin|break|in|out|id|\d+))?|'
    r'auto\s*dj|autodj|test\s*tone|default\s*title|placeholder|'
    r'unknown\s*(?:artist|title|track)|n/a|null|undefined|station\s*id|'
    r'legal\s*id|icecast|shoutcast|sam\s+broadcaster|radioboss|azuracast|'
    r'centovacast)$',
    caseSensitive: false,
  );
  static final _wrappedBrackets = RegExp(r'^[\[\(]\s*(.*?)\s*[\]\)]$');
  static final _hasLetter = RegExp(r'\p{L}', unicode: true);
  static final _simpleNumericTitle = RegExp(
    r'^(?:#\d{1,3}|\d{1,3}%|\d{1,4}(?:[:/]\d{1,2}(?:/365)?)?|'
    r'(?:19|20)\d{2}\s*-\s*(?:19|20)\d{2})$',
  );

  static String? _cleanStreamTitle(String raw, {bool allowEntityRetry = true}) {
    final normalized = _normalizeText(_fixMojibake(raw));
    if (normalized.isEmpty) return null;

    if (!_structuredKeyPattern.hasMatch(normalized)) {
      final decoded = _normalizeText(_decodeHtmlEntities(normalized));
      if (decoded.isEmpty) return null;
      if (allowEntityRetry && _structuredKeyPattern.hasMatch(decoded)) {
        return _cleanStreamTitle(decoded, allowEntityRetry: false);
      }
      if (_isJunkOrPlaceholder(decoded)) return null;
      return decoded;
    }

    // Parse structured key="value" payloads before decoding HTML entities so
    // escaped quotes (&quot;) do not break attribute boundaries.
    final titleMatch =
        _titleAttrPattern.firstMatch(normalized) ??
        _textAttrPattern.firstMatch(normalized);
    final artistMatch = _artistAttrPattern.firstMatch(normalized);
    final prefixArtistMatch = _prefixArtistPattern.firstMatch(normalized);
    final songSpot =
        _songSpotPattern.firstMatch(normalized)?.group(1)?.toUpperCase() ?? '';
    final length = _lengthPattern.firstMatch(normalized)?.group(1) ?? '';

    final title = _normalizeText(
      _decodeHtmlEntities(_unescapeAttrValue(titleMatch?.group(1) ?? '')),
    );
    final rawArtist = _normalizeText(
      _decodeHtmlEntities(
        _unescapeAttrValue(
          artistMatch?.group(1) ?? prefixArtistMatch?.group(1) ?? '',
        ),
      ),
    );
    final artist = _onlyDashes.hasMatch(rawArtist) ? '' : rawArtist;

    if (title.isNotEmpty) {
      if (_spotBlockPattern.hasMatch(title)) return null;
      final hasPair = artist.isNotEmpty && title.isNotEmpty;
      if (length == '00:00:00' && songSpot != 'M' && !hasPair) return null;
      if ((songSpot == 'T' || songSpot == 'F') && !hasPair) return null;
      final display = hasPair ? '$artist - $title' : title;
      return _isJunkOrPlaceholder(display) ? null : display;
    }

    if (length == '00:00:00' && songSpot != 'M') return null;
    if (songSpot == 'T' || songSpot == 'F') return null;
    if (_spotBlockPattern.hasMatch(normalized)) return null;

    var stripped = _normalizeText(
      _decodeHtmlEntities(
        normalized
            .replaceAll(_danglingKeyPrefix, ' ')
            .replaceAll(_kvQuotedAttr, '')
            .replaceAll(_kvUnclosedAttr, ''),
      ),
    );
    if (_danglingFlagQuote.hasMatch(stripped) &&
        '"'.allMatches(stripped).length.isOdd) {
      stripped = stripped.replaceAll(_danglingFlagQuote, '');
    }
    stripped = _normalizeText(stripped.replaceAll(_outerSeparators, ''));
    if (stripped.isEmpty ||
        _spotBlockPattern.hasMatch(stripped) ||
        _isJunkOrPlaceholder(stripped)) {
      return null;
    }
    return stripped;
  }

  static String _unescapeAttrValue(String value) => value.contains(r'\')
      ? value.replaceAllMapped(_escapedAttrChar, (m) => m.group(1)!)
      : value;

  static String _fixMojibake(String value) {
    if (!_mojibakeTrigger.hasMatch(value)) return value;
    final bytes = Uint8List(value.length);
    for (var i = 0; i < value.length; i++) {
      final unit = value.codeUnitAt(i);
      if (unit <= 0xFF) {
        bytes[i] = unit;
      } else {
        final mapped = _cp1252Reverse[unit];
        if (mapped == null) return value;
        bytes[i] = mapped;
      }
    }
    try {
      return utf8.decode(bytes);
    } on FormatException {
      return value;
    }
  }

  static String _decodeHtmlEntities(String value) {
    if (!value.contains('&')) return value;
    return value.replaceAllMapped(_htmlEntity, (match) {
      final hex = match.group(1);
      if (hex != null) {
        final code = int.tryParse(hex, radix: 16);
        return _entityChar(code) ?? match.group(0)!;
      }
      final dec = match.group(2);
      if (dec != null) {
        final code = int.tryParse(dec);
        return _entityChar(code) ?? match.group(0)!;
      }
      final name = match.group(3)!;
      return _namedEntities[name.toLowerCase()] ?? match.group(0)!;
    });
  }

  static String? _entityChar(int? code) {
    if (code == null ||
        code < 0x20 ||
        (code >= 0x7F && code <= 0x9F) ||
        code > 0x10FFFF ||
        (code >= 0xD800 && code <= 0xDFFF)) {
      return null;
    }
    if (code == 0xA0) return ' ';
    return String.fromCharCode(code);
  }

  static String _normalizeText(String value) => value
      .replaceAll(_controlChars, ' ')
      .replaceAll(_invisibleFormatChars, '')
      .replaceAll(_minusLookalikes, '-')
      .replaceAll(_whitespace, ' ')
      .trim();

  static String _unwrapPlaceholder(String value) {
    final wrapped = _wrappedBrackets.firstMatch(value);
    if (wrapped != null) return wrapped.group(1)!.trim();
    if (value.length >= 2) {
      final first = value[0];
      final last = value[value.length - 1];
      if ((first == '"' && last == '"') || (first == "'" && last == "'")) {
        return value.substring(1, value.length - 1).trim();
      }
    }
    return value;
  }

  static bool _isJunkOrPlaceholder(String value) {
    if (_markupPattern.hasMatch(value)) return true;
    if (_spotBlockMarkerPattern.hasMatch(value)) return true;
    if (_filePathPattern.hasMatch(value) || _mediaExtPattern.hasMatch(value)) {
      return true;
    }
    if (_bareUrlPattern.hasMatch(value) ||
        _bareIpPattern.hasMatch(value) ||
        _bareUuidPattern.hasMatch(value)) {
      return true;
    }
    if (_knownKvPattern.hasMatch(value)) return true;
    if (value.contains('=') &&
        _anyKvPairPattern.allMatches(value).length >= 2) {
      return true;
    }

    final segments = value
        .split(_segmentSplitPattern)
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList();
    if (segments.length >= 2) {
      final unambiguousTechCount = segments
          .where(_unambiguousTechSegment.hasMatch)
          .length;
      final techSegCount = segments.where(_techSegment.hasMatch).length;
      final hasUnit = _unambiguousTechUnit.hasMatch(value);
      final techKvCount = segments.where(_techKvColonSegment.hasMatch).length;
      final numericCount = segments.where(_numericSegment.hasMatch).length;
      if (techKvCount >= 2 ||
          (techKvCount >= 1 && (techSegCount >= 1 || hasUnit)) ||
          (hasUnit && segments.length >= 2) ||
          techSegCount >= 2 ||
          (unambiguousTechCount >= 1 && numericCount >= 1) ||
          (segments.length >= 3 &&
              (unambiguousTechCount >= 1 || numericCount >= 2)) ||
          numericCount >= 2) {
        return true;
      }
    }

    final inner = _unwrapPlaceholder(value);
    if (_encoderPlaceholderPattern.hasMatch(inner)) return true;

    if (!_hasLetter.hasMatch(value) && !_simpleNumericTitle.hasMatch(value)) {
      return true;
    }
    return false;
  }

  @override
  bool operator ==(Object other) =>
      other is IcyMetadata && other.title == title && other.url == url;

  @override
  int get hashCode => Object.hash(title, url);
}

/// Splits an ICY stream into audio bytes and metadata blocks. Every
/// [metaInt] audio bytes come one length byte, then that many times 16
/// bytes of metadata. Blocks may be split across [add] calls.
class IcyDemuxer {
  IcyDemuxer(this.metaInt, {required this.onMetadata})
    : assert(metaInt > 0),
      _audioLeft = metaInt;

  final int metaInt;

  /// Called for each block that holds a field; empty blocks are skipped.
  final void Function(IcyMetadata metadata) onMetadata;

  int _audioLeft;
  bool _atLength = false;
  Uint8List? _block;
  int _blockFilled = 0;

  /// The audio bytes of [chunk], metadata taken out.
  Uint8List add(List<int> chunk) {
    final out = BytesBuilder(copy: false);
    final data = chunk is Uint8List ? chunk : Uint8List.fromList(chunk);
    var i = 0;
    while (i < data.length) {
      final block = _block;
      if (block != null) {
        final take = math.min(block.length - _blockFilled, data.length - i);
        block.setRange(_blockFilled, _blockFilled + take, data, i);
        _blockFilled += take;
        i += take;
        if (_blockFilled == block.length) {
          _block = null;
          _audioLeft = metaInt;
          final metadata = IcyMetadata.parse(block);
          if (metadata != null) onMetadata(metadata);
        }
      } else if (_atLength) {
        final length = data[i++] * 16;
        _atLength = false;
        if (length == 0) {
          _audioLeft = metaInt;
        } else {
          _block = Uint8List(length);
          _blockFilled = 0;
        }
      } else {
        final take = math.min(_audioLeft, data.length - i);
        out.add(Uint8List.sublistView(data, i, i + take));
        i += take;
        _audioLeft -= take;
        if (_audioLeft == 0) _atLength = true;
      }
    }
    return out.takeBytes();
  }
}
