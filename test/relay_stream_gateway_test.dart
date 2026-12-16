import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/music_player_runtime.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/services/streaming/open_http.dart';
import 'package:mornye/services/streaming/relay_stream_gateway.dart';
import 'package:mornye/services/streaming/stream_playlist.dart';
import 'package:mornye/services/streaming/stream_relay.dart';
import 'package:mornye/services/streaming/stream_resolver.dart';

Future<List<int>> readAll(Stream<List<int>> body) => body
    .fold(<int>[], (bytes, chunk) => bytes..addAll(chunk))
    .timeout(const Duration(seconds: 10));

void main() {
  late HttpServer server;
  late RelayStreamGateway gateway;
  late HttpClient client;
  final audio = [
    for (var i = 0; i < 250; i++) ...[0xFF, 0xF1, 0x50, 0x80, i, 1, 2, 3],
  ];
  final episode = List.generate(300, (i) => i % 256);
  final hosts = <String>[];

  Uri local(String path) => Uri.parse('http://127.0.0.1:${server.port}$path');

  setUp(() async {
    hosts.clear();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final out = request.response;
      final host = request.headers.host ?? '';
      hosts.add('$host ${request.method} ${request.uri.path}');
      switch ((host, request.uri.path)) {
        case ('127.0.0.1', '/station.pls'):
          out.headers.set('content-type', 'audio/x-scpls');
          out.write(
            '[playlist]\nFile1=${local('/dead')}\n'
            'File2=${local('/stream')}\nTitle2=Test Stream\n',
          );
        case ('127.0.0.1', '/stream'):
          out.headers
            ..set('content-type', 'audio/aacp')
            ..set('icy-name', 'Test FM')
            ..set('icy-br', '128');
          out.add(audio);
        case ('127.0.0.1', '/page'):
          out.headers.set('content-type', 'text/html');
          out.write('<!DOCTYPE html><html><body>Listen</body></html>');
        case ('hls.example.com', '/hls/live.m3u8'):
          out.headers.set('content-type', 'application/vnd.apple.mpegurl');
          out.write('#EXTM3U\n#EXT-X-TARGETDURATION:6\n#EXTINF:6,\na.aac\n');
        case ('127.0.0.1', '/ep/redirect'):
          out
            ..statusCode = 302
            ..headers.set('location', 'https://cdn.example.com/ep.mp3');
        case ('cdn.example.com', '/ep.mp3'):
          out.contentLength = episode.length;
          if (request.method != 'HEAD') out.add(episode);
        case ('127.0.0.1', '/ep/plain.mp3'):
          if (request.method == 'HEAD') {
            out.statusCode = 405;
            break;
          }
          out.headers.set('content-type', 'audio/mpeg');
          if (request.headers.value('range') == 'bytes=0-0') {
            out
              ..statusCode = 206
              ..headers.set('content-range', 'bytes 0-0/${episode.length}')
              ..contentLength = 1;
            out.add(episode.sublist(0, 1));
          } else {
            out.contentLength = episode.length;
            out.add(episode);
          }
        default:
          out.statusCode = 404;
      }
      await out.close();
    });
    final http = OpenHttp(
      connector: (url, timeout) => url.host == '127.0.0.1'
          ? openHttpSocket(url, timeout)
          // Stands in for TLS: the loopback server answers for every host.
          : Socket.connect(InternetAddress.loopbackIPv4, server.port),
    );
    gateway = RelayStreamGateway(
      http: http,
      relay: StreamRelay(http: http, reconnectDelays: const []),
    );
    client = HttpClient();
  });

  tearDown(() async {
    client.close(force: true);
    await gateway.dispose();
    await server.close(force: true);
  });

  PlayableMedia media(MediaKind kind, String source) => PlayableMedia(
    id: '${kind.name}:test',
    source: source,
    title: 'Test',
    artist: 'Test',
    kind: kind,
    collectionId: '${kind.name}:collection',
  );

  Future<HttpClientResponse> fetch(String url) async =>
      (await client.getUrl(Uri.parse(url))).close();

  test('a station behind a playlist plays through the relay', () async {
    final url = await gateway.open(
      media(MediaKind.radio, local('/station.pls').toString()),
    );
    final relayed = Uri.parse(url);
    expect(relayed.host, '127.0.0.1');
    expect(relayed.port, isNot(server.port));
    expect(relayed.path, endsWith('/live.aac'));
    expect(gateway.live.value?.mediaId, 'radio:test');
    expect(gateway.live.value?.station, 'Test FM');

    final response = await fetch(url);
    expect(response.statusCode, 200);
    expect(response.headers.contentType?.mimeType, 'audio/aac');
    expect(await readAll(response), audio);
    expect(hosts, contains('127.0.0.1 GET /dead'));

    await gateway.close('radio:test');
    expect(gateway.live.value, isNull);
  });

  test('a station on https HLS goes to the engine as it is', () async {
    final url = await gateway.open(
      media(MediaKind.radio, 'https://hls.example.com/hls/live.m3u8'),
    );
    expect(url, 'https://hls.example.com/hls/live.m3u8');
  });

  test('a station link that leads to a web page fails typed', () async {
    await expectLater(
      gateway.open(media(MediaKind.radio, local('/page').toString())),
      throwsA(
        isA<StreamOpenException>().having(
          (error) => error.failure,
          'failure',
          StreamOpenFailure.notAudio,
        ),
      ),
    );
  });

  test('an http episode that redirects to https opens directly', () async {
    final url = await gateway.open(
      media(MediaKind.episode, local('/ep/redirect').toString()),
    );
    expect(url, 'https://cdn.example.com/ep.mp3');
    expect(hosts, contains('127.0.0.1 HEAD /ep/redirect'));
  });

  test('a plain http episode plays through a file session', () async {
    final url = await gateway.open(
      media(MediaKind.episode, local('/ep/plain.mp3').toString()),
    );
    final relayed = Uri.parse(url);
    expect(relayed.host, '127.0.0.1');
    expect(relayed.path, endsWith('/file.mp3'));
    // HEAD was refused, so the one-byte GET found the address.
    expect(hosts, contains('127.0.0.1 GET /ep/plain.mp3'));
    final response = await fetch(url);
    expect(response.statusCode, 200);
    expect(response.headers.contentLength, episode.length);
    expect(await readAll(response), episode);
  });

  test('songs, books and local sources pass unchanged', () async {
    expect(
      await gateway.open(media(MediaKind.song, local('/song.flac').toString())),
      local('/song.flac').toString(),
    );
    expect(
      await gateway.open(media(MediaKind.book, '/books/part1.m4b')),
      '/books/part1.m4b',
    );
    expect(
      await gateway.open(media(MediaKind.radio, '/not/a/stream')),
      '/not/a/stream',
    );
  });

  test('probes a direct stream with its icy headers', () async {
    final probe = await gateway.probe(local('/stream'));
    expect(probe, isA<AudioStreamProbe>());
    probe as AudioStreamProbe;
    expect(probe.contentType, 'audio/aac');
    expect(probe.name, 'Test FM');
    expect(probe.bitrate, 128);
  });

  test(
    'probes a playlist with its candidates and the first that answers',
    () async {
      final probe = await gateway.probe(local('/station.pls'));
      expect(probe, isA<PlaylistStreamProbe>());
      probe as PlaylistStreamProbe;
      expect(probe.format, StreamPlaylistFormat.pls);
      expect(probe.candidates.map((c) => c.url), [
        local('/dead'),
        local('/stream'),
      ]);
      expect(probe.candidates.last.title, 'Test Stream');
      final first = probe.first;
      expect(first, isA<AudioStreamProbe>());
      expect((first as AudioStreamProbe).url, local('/stream'));
    },
  );

  test('probes report failures typed', () async {
    final missing = await gateway.probe(local('/missing'));
    expect(missing, isA<FailedStreamProbe>());
    final error = (missing as FailedStreamProbe).error;
    expect(error.failure, StreamOpenFailure.unavailable);
    expect(error.statusCode, 404);

    final hls = await gateway.probe(
      Uri.parse('https://hls.example.com/hls/live.m3u8'),
    );
    expect(hls, isA<HlsStreamProbe>());

    final invalid = await gateway.probe(Uri.parse('ftp://example.com/a'));
    expect(
      (invalid as FailedStreamProbe).error.failure,
      StreamOpenFailure.invalidUrl,
    );
  });

  test('install makes one shared gateway the app one', () {
    final previous = PlaybackDependencies.appStreamGateway;
    addTearDown(() => PlaybackDependencies.appStreamGateway = previous);
    final installed = RelayStreamGateway.install();
    expect(PlaybackDependencies.appStreamGateway, same(installed));
    expect(RelayStreamGateway.install(), same(installed));
  });
}
