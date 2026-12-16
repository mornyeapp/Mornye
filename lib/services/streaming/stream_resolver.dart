import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:mornye/services/streaming/icy.dart';
import 'package:mornye/services/streaming/open_http.dart';
import 'package:mornye/services/streaming/stream_playlist.dart';

/// Why a stream link could not be opened.
enum StreamOpenFailure {
  /// Not an http or https link.
  invalidUrl,

  /// The server could not be reached or broke off; see the cause.
  network,

  /// The server answered with a status outside 2xx.
  unavailable,

  /// The link leads to something that is neither audio nor a playlist.
  notAudio,

  /// A playlist without one usable stream in it.
  emptyPlaylist,

  /// Playlists pointing at playlists, deeper than the resolver follows.
  tooDeep,
}

class StreamOpenException implements Exception {
  const StreamOpenException(
    this.failure, {
    required this.url,
    this.statusCode,
    this.cause,
  });

  final StreamOpenFailure failure;
  final Uri url;
  final int? statusCode;

  /// The transport failure, for [StreamOpenFailure.network].
  final OpenHttpException? cause;

  @override
  String toString() =>
      'StreamOpenException(${failure.name}, $url'
      '${statusCode == null ? '' : ', $statusCode'}'
      '${cause == null ? '' : ', $cause'})';
}

/// One level of a link: what its response holds.
@immutable
class StreamInspection {
  const StreamInspection({
    required this.url,
    required this.finalUrl,
    required this.headers,
    required this.resource,
    required this.head,
  });

  final Uri url;
  final Uri finalUrl;
  final Map<String, String> headers;
  final StreamResource resource;

  /// The first bytes of the body (the whole body for a playlist).
  final Uint8List head;

  String? get contentType => headers['content-type'];
  IcyHeaders get icy => IcyHeaders.from(headers);
}

/// A station stream ready to open.
@immutable
class ResolvedStream {
  const ResolvedStream({
    required this.url,
    required this.finalUrl,
    this.isHls = false,
    this.contentType = 'audio/mpeg',
    this.icy = const IcyHeaders(),
    this.title,
  });

  /// The address to reconnect to: the stream itself, before redirects.
  final Uri url;

  /// Where [url] led after redirects when it was resolved.
  final Uri finalUrl;
  final bool isHls;

  /// The media type for the engine, from
  /// [StreamPlaylists.audioContentType].
  final String contentType;
  final IcyHeaders icy;

  /// The entry title of the playlist that named this stream, if any.
  final String? title;
}

/// Follows a station link through its playlists to the stream.
class StreamResolver {
  StreamResolver({
    OpenHttp? http,
    this.maxDepth = 3,
    this.maxCandidates = 8,
    this.timeout = const Duration(seconds: 10),
  }) : _http = http ?? OpenHttp();

  static const _sniffBytes = 512;
  static const _playlistBytes = 512 << 10;

  final OpenHttp _http;

  /// How many playlists deep a link may lead.
  final int maxDepth;

  /// How many entries of one playlist are tried before giving up.
  final int maxCandidates;
  final Duration timeout;

  /// Opens [url] and reports what it holds, without following playlists.
  Future<StreamInspection> inspect(Uri url) async {
    if ((url.scheme != 'http' && url.scheme != 'https') || url.host.isEmpty) {
      throw StreamOpenException(StreamOpenFailure.invalidUrl, url: url);
    }
    final OpenHttpResponse response;
    try {
      response = await _http.get(
        url,
        headers: const {'Accept-Encoding': 'identity'},
        timeout: timeout,
      );
    } on OpenHttpException catch (error) {
      throw StreamOpenException(
        StreamOpenFailure.network,
        url: url,
        cause: error,
      );
    }
    final reader = StreamIterator(response.body);
    try {
      if (!response.isSuccess) {
        throw StreamOpenException(
          StreamOpenFailure.unavailable,
          url: url,
          statusCode: response.statusCode,
        );
      }
      final builder = BytesBuilder(copy: false);
      var ended = false;
      while (builder.length < _sniffBytes) {
        if (!await reader.moveNext()) {
          ended = true;
          break;
        }
        builder.add(reader.current);
      }
      var bytes = builder.toBytes();
      final encoding = response.headers['content-encoding']?.toLowerCase();
      final compressed = encoding == 'gzip' || encoding == 'x-gzip';
      final readAll =
          compressed ||
          (StreamPlaylists.sniffAudioType(bytes) == null &&
              StreamPlaylists.looksTextual(bytes));
      if (readAll && !ended) {
        while (builder.length < _playlistBytes && await reader.moveNext()) {
          builder.add(reader.current);
        }
        bytes = builder.toBytes();
      }
      if (compressed) {
        try {
          bytes = Uint8List.fromList(gzip.decode(bytes));
        } on FormatException {
          throw StreamOpenException(StreamOpenFailure.notAudio, url: url);
        } on FileSystemException {
          throw StreamOpenException(StreamOpenFailure.notAudio, url: url);
        }
      }
      return StreamInspection(
        url: url,
        finalUrl: response.finalUrl,
        headers: response.headers,
        resource: StreamPlaylists.classify(
          bytes,
          contentType: response.contentType,
          url: response.finalUrl,
        ),
        head: bytes,
      );
    } on OpenHttpException catch (error) {
      throw StreamOpenException(
        StreamOpenFailure.network,
        url: url,
        cause: error,
      );
    } finally {
      unawaited(reader.cancel());
      await response.close();
    }
  }

  /// Follows [url] through up to [maxDepth] playlists, trying each entry
  /// in order until one answers with audio or HLS.
  Future<ResolvedStream> resolve(Uri url) => _resolve(url, 0, null);

  Future<ResolvedStream> _resolve(Uri url, int depth, String? title) async {
    final inspection = await inspect(url);
    final resource = inspection.resource;
    switch (resource.kind) {
      case StreamResourceKind.audio:
        return ResolvedStream(
          url: url,
          finalUrl: inspection.finalUrl,
          contentType: StreamPlaylists.audioContentType(
            inspection.contentType,
            inspection.head,
          ),
          icy: inspection.icy,
          title: title,
        );
      case StreamResourceKind.hls:
        return ResolvedStream(
          url: url,
          finalUrl: inspection.finalUrl,
          isHls: true,
          contentType: 'application/vnd.apple.mpegurl',
          title: title,
        );
      case StreamResourceKind.unknown:
        throw StreamOpenException(StreamOpenFailure.notAudio, url: url);
      case StreamResourceKind.playlist:
        if (depth >= maxDepth) {
          throw StreamOpenException(StreamOpenFailure.tooDeep, url: url);
        }
        if (resource.candidates.isEmpty) {
          throw StreamOpenException(StreamOpenFailure.emptyPlaylist, url: url);
        }
        StreamOpenException? last;
        for (final candidate in resource.candidates.take(maxCandidates)) {
          try {
            return await _resolve(
              candidate.url,
              depth + 1,
              candidate.title ?? title,
            );
          } on StreamOpenException catch (error) {
            last = error;
          }
        }
        throw last!;
    }
  }
}
