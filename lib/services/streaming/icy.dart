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

  /// `StreamTitle`, usually "artist - song"; null when empty.
  final String? title;

  /// `StreamUrl`; null when empty.
  final String? url;

  /// Every `Key='value'` field of the block.
  final Map<String, String> fields;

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
    final matches = RegExp(
      r"(?:^|;)\s*([A-Za-z][A-Za-z0-9_]*)='",
    ).allMatches(text).toList();
    if (matches.isEmpty) return null;
    final fields = <String, String>{};
    for (var i = 0; i < matches.length; i++) {
      final valueEnd = i + 1 < matches.length
          ? matches[i + 1].start
          : text.length;
      var value = text.substring(matches[i].end, valueEnd).trimRight();
      if (value.endsWith(';')) value = value.substring(0, value.length - 1);
      if (value.endsWith("'")) value = value.substring(0, value.length - 1);
      fields[matches[i].group(1)!] = value;
    }
    String? field(String name) {
      final value = fields[name]?.trim();
      return value == null || value.isEmpty ? null : value;
    }

    return IcyMetadata(
      title: field('StreamTitle'),
      url: field('StreamUrl'),
      fields: Map.unmodifiable(fields),
    );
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
