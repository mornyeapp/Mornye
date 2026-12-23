import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/dlna/catalog.dart';
import 'package:mornye/services/dlna/discovery.dart';
import 'package:mornye/services/dlna/server.dart';
import 'package:mornye/services/dlna/upnp.dart';
import 'package:xml/xml.dart';

DlnaSong? song(String path, {String? format, int number = 1}) =>
    DlnaSong.fromHistory({
      'file_path': path,
      'format': format,
      'track_name': 'Día & <♫> $number',
      'album_name': 'Album',
      'artist_name': 'Artist',
      'track_number': number,
      'duration': 121,
    });

String browse(
  String id, {
  int start = 0,
  int count = 0,
  bool metadata = false,
}) =>
    '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/">'
    '<s:Body><u:Browse xmlns:u="$contentDirectory">'
    '<ObjectID>$id</ObjectID><BrowseFlag>${metadata ? 'BrowseMetadata' : 'BrowseDirectChildren'}</BrowseFlag>'
    '<Filter>*</Filter><StartingIndex>$start</StartingIndex>'
    '<RequestedCount>$count</RequestedCount><SortCriteria/>'
    '</u:Browse></s:Body></s:Envelope>';

XmlDocument items(XmlDocument result) =>
    XmlDocument.parse(result.findAllElements('Result').single.innerText);

void main() {
  test('limits discovery to the Wi-Fi subnet and supported targets', () {
    final wifi = WifiSubnet(InternetAddress('192.168.1.141'), 25);
    expect(wifi.contains(InternetAddress('192.168.1.130')), isTrue);
    expect(wifi.contains(InternetAddress('192.168.1.2')), isFalse);
    expect(wifi.contains(InternetAddress.loopbackIPv6), isFalse);
    final discovery = DlnaDiscovery(
      'uuid:test',
      'http://192.168.1.141/device.xml',
    );
    Iterable<String> search(String target) => discovery.answers(
      'M-SEARCH * HTTP/1.1\r\nman: "ssdp:discover"\r\nST: $target\r\n\r\n',
    );
    expect(search('ssdp:all'), hasLength(5));
    expect(
      search(mediaServerType).single,
      contains('USN: uuid:test::$mediaServerType\r\n'),
    );
    expect(search('urn:schemas-upnp-org:device:MediaRenderer:1'), isEmpty);
    expect(discovery.answers('M-SEARCH * HTTP/1.1\r\nST: ssdp:all'), isEmpty);
  });

  test('recognizes Android documents and skips unsupported paths', () {
    expect(song('/music/album.alac')!.mime, 'audio/mp4');
    expect(song('/music/album.m4a')!.mime, 'audio/mp4');
    expect(song('/music/album.wave')!.mime, 'audio/wav');
    expect(song('content://storage/doc/42', format: 'ALAC')!.mime, 'audio/mp4');
    expect(song('content://storage/doc/Disk%2Ffile.WAV')!.mime, 'audio/wav');
    expect(song('https://example.org/song.flac'), isNull);
    expect(song('relative.mp3'), isNull);
    expect(song('/storage/private.db'), isNull);
  });

  group('Wi-Fi music server', () {
    late Directory directory;
    late DlnaServer server;
    late HttpClient client;
    late Uri audio;
    final bytes = List.generate(270000, (index) => index % 256);

    setUp(() async {
      directory = await Directory.systemTemp.createTemp('dlna-test-');
      final file = await File(
        '${directory.path}/private.flac',
      ).writeAsBytes(bytes);
      final track = song(file.path, number: 2)!;
      final catalog = DlnaCatalog([
        track,
        track,
        song('${directory.path}/other.m4a')!,
      ]);
      server = DlnaServer(catalog, open: LocalAudioInput.open);
      await server.start(
        WifiSubnet(InternetAddress.loopbackIPv4, 8),
        () => fail('lost server'),
      );
      client = HttpClient()..findProxy = (_) => 'DIRECT';
      audio = Uri.parse('${server.base}/audio/${track.resource}');
    });
    tearDown(() async {
      client.close(force: true);
      await server.close();
      await directory.delete(recursive: true);
    });

    Future<XmlDocument> xml(
      String endpoint, {
      String? body,
      int status = 200,
    }) async {
      final request = await client.openUrl(
        body == null ? 'GET' : 'POST',
        Uri.parse('${server.base}/$endpoint'),
      );
      if (body != null) request.add(utf8.encode(body));
      final response = await request.close();
      expect(response.statusCode, status);
      return XmlDocument.parse(await response.transform(utf8.decoder).join());
    }

    test(
      'advertises services, pages and escapes songs without paths',
      () async {
        final root = await xml('device.xml');
        expect(
          root.findAllElements('deviceType').single.innerText,
          mediaServerType,
        );
        for (final endpoint in root.findAllElements('SCPDURL')) {
          await xml(Uri.parse(endpoint.innerText).pathSegments.last);
        }
        final folders = items(await xml('content', body: browse('0')));
        expect(
          folders.findAllElements('container').map((e) => e.getAttribute('id')),
          ['songs', 'albums', 'artists'],
        );
        final page = await xml('content', body: browse('songs', count: 1));
        expect(page.findAllElements('TotalMatches').single.innerText, '2');
        expect(page.toXmlString(), isNot(contains(directory.path)));
        final item = items(page).findAllElements('item').single;
        expect(item.innerText, contains('Día & <♫> 2'));
        expect(item.findElements('res').single.innerText, audio.toString());
        final id = item.getAttribute('id')!;
        final metadata = items(
          await xml('content', body: browse(id, metadata: true)),
        );
        expect(metadata.findAllElements('item').single.getAttribute('id'), id);
        final albums = items(await xml('content', body: browse('albums')));
        final album = albums
            .findAllElements('container')
            .single
            .getAttribute('id')!;
        final tracks = items(
          await xml('content', body: browse(album, start: 1)),
        );
        expect(
          tracks.findAllElements('res').single.innerText,
          audio.toString(),
        );
        final fault = await xml(
          'content',
          body: browse('missing'),
          status: 500,
        );
        expect(fault.findAllElements('errorCode').single.innerText, '701');
      },
    );

    test(
      'streams unchanged audio, supports seek and returns lengths for HEAD',
      () async {
        final head = await (await client.headUrl(audio)).close();
        expect(head.contentLength, bytes.length);
        expect(head.headers.contentType!.mimeType, 'audio/flac');
        expect(await head.isEmpty, isTrue);
        final response = await (await client.getUrl(audio)).close();
        expect(await response.expand((chunk) => chunk).toList(), bytes);
        for (final entry in {
          'bytes=1-4': bytes.sublist(1, 5),
          'bytes=-3': bytes.sublist(bytes.length - 3),
          'bytes=269995-': bytes.sublist(269995),
          'bytes=269998-999999': bytes.sublist(269998),
          'bytes=270000-': <int>[],
        }.entries) {
          final request = await client.getUrl(audio);
          request.headers.set('Range', entry.key);
          final part = await request.close();
          expect(part.statusCode, entry.value.isEmpty ? 416 : 206);
          expect(
            part.headers.value('Content-Range'),
            endsWith('/${bytes.length}'),
          );
          expect(await part.expand((chunk) => chunk).toList(), entry.value);
        }
      },
    );

    test(
      'unknown and removed IDs are unavailable and stop closes the port',
      () async {
        server.update(DlnaCatalog([]));
        for (final url in [
          audio,
          audio.resolve('private.flac'),
          audio.resolve('/device.xml'),
        ]) {
          final result = await (await client.getUrl(url)).close();
          expect(result.statusCode, 404);
          await result.drain<void>();
        }
        final page = await xml('content', body: browse('songs'));
        expect(page.findAllElements('UpdateID').single.innerText, '2');
        await server.close();
        await expectLater(
          Socket.connect(audio.host, audio.port),
          throwsA(isA<SocketException>()),
        );
      },
    );
  });
}
