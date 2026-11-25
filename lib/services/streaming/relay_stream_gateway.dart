import 'package:flutter/foundation.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/music_player_runtime.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/services/stream_gateway.dart';
import 'package:mornye/services/streaming/icy.dart';
import 'package:mornye/services/streaming/open_http.dart';
import 'package:mornye/services/streaming/stream_playlist.dart';
import 'package:mornye/services/streaming/stream_relay.dart';
import 'package:mornye/services/streaming/stream_resolver.dart';

/// What a station link turned out to be, for the screen that adds one.
sealed class StreamProbe {
  const StreamProbe();
}

/// Audio that plays as it comes, with what its ICY headers say.
final class AudioStreamProbe extends StreamProbe {
  const AudioStreamProbe({
    required this.url,
    required this.finalUrl,
    required this.contentType,
    this.icy = const IcyHeaders(),
  });

  final Uri url;
  final Uri finalUrl;

  /// The media type the relay serves it as.
  final String contentType;
  final IcyHeaders icy;

  String? get name => icy.name;
  int? get bitrate => icy.bitrate;
  String? get genre => icy.genre;
  String? get description => icy.description;
}

final class HlsStreamProbe extends StreamProbe {
  const HlsStreamProbe({required this.url, required this.finalUrl});

  final Uri url;
  final Uri finalUrl;
}

/// A playlist, with the streams it names and the first that answered.
final class PlaylistStreamProbe extends StreamProbe {
  const PlaylistStreamProbe({
    required this.url,
    required this.format,
    required this.candidates,
    this.first,
  });

  final Uri url;
  final StreamPlaylistFormat? format;
  final List<StreamCandidate> candidates;

  /// The first entry that resolved to audio or HLS; null when none did.
  final StreamProbe? first;
}

final class FailedStreamProbe extends StreamProbe {
  const FailedStreamProbe(this.error);

  final StreamOpenException error;
}

/// The [StreamGateway] the app installs: every station and every streamed
/// episode on plain http goes through the loopback [StreamRelay]; https
/// episodes and https HLS stations reach the engine as they are.
class RelayStreamGateway implements StreamGateway {
  RelayStreamGateway({
    OpenHttp? http,
    StreamRelay? relay,
    StreamResolver? resolver,
  }) : this._(http ?? OpenHttp(), relay, resolver);

  RelayStreamGateway._(
    OpenHttp http,
    StreamRelay? relay,
    StreamResolver? resolver,
  ) : _http = http,
      _relay = relay ?? StreamRelay(http: http),
      _resolver = resolver ?? StreamResolver(http: http);

  static RelayStreamGateway? _installed;

  /// Makes one shared gateway the one the player uses.
  static RelayStreamGateway install() {
    final gateway = _installed ??= RelayStreamGateway();
    PlaybackDependencies.appStreamGateway = gateway;
    return gateway;
  }

  static const _redirectProbeTimeout = Duration(seconds: 8);

  final OpenHttp _http;
  final StreamRelay _relay;
  final StreamResolver _resolver;

  /// Throws [StreamOpenException] when a station link leads nowhere
  /// playable. Episodes never throw: when their redirects cannot be read
  /// the engine gets the address as it is (through the relay for http).
  @override
  Future<String> open(PlayableMedia media) async {
    final url = _webUrl(media.source);
    if (url == null) return media.source;
    switch (media.kind) {
      case MediaKind.radio:
        final stream = await _resolver.resolve(url);
        if (stream.isHls) {
          if (stream.finalUrl.scheme == 'https') {
            await _relay.close(media.id);
            return stream.finalUrl.toString();
          }
          return (await _relay.openHls(media.id, stream.finalUrl)).toString();
        }
        return (await _relay.openLive(media.id, stream)).toString();
      case MediaKind.episode:
        final target = await _redirectTarget(url);
        if (target.scheme == 'https') {
          await _relay.close(media.id);
          return target.toString();
        }
        return (await _relay.openFile(media.id, target)).toString();
      case MediaKind.song || MediaKind.book:
        return media.source;
    }
  }

  @override
  Future<void> close(String mediaId) => _relay.close(mediaId);

  @override
  ValueListenable<LiveStreamInfo?> get live => _relay.live;

  /// Reads what a station link is without starting a session.
  Future<StreamProbe> probe(Uri url) async {
    try {
      final inspection = await _resolver.inspect(url);
      final resource = inspection.resource;
      switch (resource.kind) {
        case StreamResourceKind.audio:
          return AudioStreamProbe(
            url: url,
            finalUrl: inspection.finalUrl,
            contentType: StreamPlaylists.audioContentType(
              inspection.contentType,
              inspection.head,
            ),
            icy: inspection.icy,
          );
        case StreamResourceKind.hls:
          return HlsStreamProbe(url: url, finalUrl: inspection.finalUrl);
        case StreamResourceKind.unknown:
          return FailedStreamProbe(
            StreamOpenException(StreamOpenFailure.notAudio, url: url),
          );
        case StreamResourceKind.playlist:
          if (resource.candidates.isEmpty) {
            return FailedStreamProbe(
              StreamOpenException(StreamOpenFailure.emptyPlaylist, url: url),
            );
          }
          StreamProbe? first;
          try {
            final stream = await _resolver.resolve(url);
            first = stream.isHls
                ? HlsStreamProbe(url: stream.url, finalUrl: stream.finalUrl)
                : AudioStreamProbe(
                    url: stream.url,
                    finalUrl: stream.finalUrl,
                    contentType: stream.contentType,
                    icy: stream.icy,
                  );
          } on StreamOpenException {
            first = null;
          }
          return PlaylistStreamProbe(
            url: url,
            format: resource.format,
            candidates: resource.candidates,
            first: first,
          );
      }
    } on StreamOpenException catch (error) {
      return FailedStreamProbe(error);
    }
  }

  /// Ends every session.
  Future<void> dispose() => _relay.dispose();

  static Uri? _webUrl(String source) {
    final url = Uri.tryParse(source.trim());
    if (url == null || url.host.isEmpty) return null;
    final scheme = url.scheme.toLowerCase();
    if (scheme == 'icy' || scheme == 'icyx') return url.replace(scheme: 'http');
    return scheme == 'http' || scheme == 'https' ? url : null;
  }

  /// Where [url] leads after redirects: a `HEAD`, or a one-byte `GET` for
  /// servers that refuse `HEAD`; [url] itself when neither answers.
  Future<Uri> _redirectTarget(Uri url) async {
    try {
      final response = await _http.head(url, timeout: _redirectProbeTimeout);
      await response.close();
      if (response.isSuccess) return response.finalUrl;
    } on OpenHttpException {
      // Some servers drop HEAD outright; the GET below decides.
    }
    try {
      final response = await _http.get(
        url,
        headers: const {'Range': 'bytes=0-0'},
        timeout: _redirectProbeTimeout,
      );
      await response.close();
      if (response.isSuccess) return response.finalUrl;
    } on OpenHttpException {
      // The engine reports the failure when it opens the address.
    }
    return url;
  }
}
