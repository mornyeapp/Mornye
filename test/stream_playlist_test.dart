import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/streaming/stream_playlist.dart';

void main() {
  final base = Uri.parse('http://radio.example.com/lists/station.m3u');

  StreamResource classify(String text, {String? contentType, Uri? url}) =>
      StreamPlaylists.classify(
        utf8.encode(text),
        contentType: contentType,
        url: url ?? base,
      );

  test('reads M3U entries with titles and relative paths', () {
    final resource = classify(
      '#EXTM3U\r\n'
      '#EXTINF:-1 group="a,b",Main Stream\r\n'
      'http://stream.example.com:8000/live\r\n'
      '\r\n'
      '#EXTINF:-1,Backup\r\n'
      '../backup/live.aac\r\n'
      'C:\\Music\\local.mp3\r\n'
      'http://stream.example.com:8000/live\r\n',
      contentType: 'audio/x-mpegurl',
    );
    expect(resource.kind, StreamResourceKind.playlist);
    expect(resource.format, StreamPlaylistFormat.m3u);
    expect(resource.candidates, [
      StreamCandidate(
        Uri.parse('http://stream.example.com:8000/live'),
        title: 'Main Stream',
      ),
      StreamCandidate(
        Uri.parse('http://radio.example.com/backup/live.aac'),
        title: 'Backup',
      ),
    ]);
  });

  test('reads a plain list without a header as M3U', () {
    final resource = classify(
      'https://stream.example.com/a\nhttps://stream.example.com/b\n',
      contentType: 'text/plain',
      url: Uri.parse('https://radio.example.com/listen'),
    );
    expect(resource.kind, StreamResourceKind.playlist);
    expect(resource.candidates.map((c) => '${c.url}'), [
      'https://stream.example.com/a',
      'https://stream.example.com/b',
    ]);
  });

  test('reads PLS entries in the order of their numbers', () {
    final resource = classify(
      '[playlist]\n'
      'NumberOfEntries=2\n'
      'File2=http://stream.example.com/second\n'
      'Title2=Second\n'
      'file1=icy://stream.example.com/first\n'
      'Title1=First (128k)\n'
      'Version=2\n',
      contentType: 'audio/x-scpls',
    );
    expect(resource.format, StreamPlaylistFormat.pls);
    expect(resource.candidates, [
      StreamCandidate(
        Uri.parse('http://stream.example.com/first'),
        title: 'First (128k)',
      ),
      StreamCandidate(
        Uri.parse('http://stream.example.com/second'),
        title: 'Second',
      ),
    ]);
  });

  test('reads ASX refs leniently, with their entry titles', () {
    final resource = classify(
      '<ASX version="3.0">\n'
      '  <Title>Station</Title>\n'
      '  <Entry>\n'
      '    <Title>Live &amp; Loud</Title>\n'
      '    <Ref HREF="http://stream.example.com/live?a=1&amp;b=2" />\n'
      '    <ref href=\'mms://stream.example.com/old\'/>\n'
      '  </Entry>\n'
      '  <EntryRef href="more.asx"/>\n'
      '</ASX>',
      contentType: 'video/x-ms-asf',
    );
    expect(resource.format, StreamPlaylistFormat.asx);
    expect(resource.candidates, [
      StreamCandidate(
        Uri.parse('http://stream.example.com/live?a=1&b=2'),
        title: 'Live & Loud',
      ),
      StreamCandidate(
        Uri.parse('http://stream.example.com/old'),
        title: 'Live & Loud',
      ),
      StreamCandidate(Uri.parse('http://radio.example.com/lists/more.asx')),
    ]);
  });

  test('reads XSPF track locations and titles', () {
    final resource = classify(
      '<?xml version="1.0" encoding="UTF-8"?>\n'
      '<playlist version="1" xmlns="http://xspf.org/ns/0/">\n'
      '  <trackList>\n'
      '    <track>\n'
      '      <title><![CDATA[Night & Day]]></title>\n'
      '      <location>https://stream.example.com/night</location>\n'
      '    </track>\n'
      '    <track><location>relative/day.ogg</location></track>\n'
      '  </trackList>\n'
      '</playlist>',
      contentType: 'application/xspf+xml',
    );
    expect(resource.format, StreamPlaylistFormat.xspf);
    expect(resource.candidates, [
      StreamCandidate(
        Uri.parse('https://stream.example.com/night'),
        title: 'Night & Day',
      ),
      StreamCandidate(
        Uri.parse('http://radio.example.com/lists/relative/day.ogg'),
      ),
    ]);
  });

  test('tells HLS by its tags, whatever the content type', () {
    const media =
        '#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-TARGETDURATION:10\n'
        '#EXTINF:10,\nsegment1.aac\n';
    expect(
      classify(media, contentType: 'audio/x-mpegurl').kind,
      StreamResourceKind.hls,
    );
    expect(
      classify(media, contentType: 'application/octet-stream').kind,
      StreamResourceKind.hls,
    );
    expect(
      classify(
        '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=128000\nlow/index.m3u8\n',
        contentType: 'application/vnd.apple.mpegurl',
      ).kind,
      StreamResourceKind.hls,
    );
    // Plain M3U served under an HLS type is still a playlist.
    expect(
      classify(
        '#EXTM3U\nhttp://stream.example.com/live\n',
        contentType: 'application/x-mpegurl',
      ).kind,
      StreamResourceKind.playlist,
    );
    expect(
      StreamPlaylists.classify(
        const [],
        contentType: 'application/vnd.apple.mpegurl',
        url: base,
      ).kind,
      StreamResourceKind.hls,
    );
  });

  test('takes binary bytes for audio and a web page for neither', () {
    expect(
      StreamPlaylists.classify(
        [0xFF, 0xFB, 0x90, 0x00, 0x01, 0x02, 0x00, 0x03],
        contentType: 'text/html',
        url: base,
      ).kind,
      StreamResourceKind.audio,
    );
    expect(
      StreamPlaylists.classify(
        [...latin1.encode('ID3'), 4, 0, 0, 0, 0, 0],
        contentType: 'application/octet-stream',
        url: base,
      ).kind,
      StreamResourceKind.audio,
    );
    expect(
      classify(
        '<!DOCTYPE html><html><body>Listen live</body></html>',
        contentType: 'text/html',
        url: Uri.parse('http://radio.example.com/'),
      ).kind,
      StreamResourceKind.unknown,
    );
  });

  test('says when a response may be a playlist', () {
    final plain = Uri.parse('http://radio.example.com/live');
    expect(StreamPlaylists.mayBePlaylist('audio/mpeg', plain), isFalse);
    expect(StreamPlaylists.mayBePlaylist('audio/x-scpls', plain), isTrue);
    expect(StreamPlaylists.mayBePlaylist(null, plain), isTrue);
    expect(
      StreamPlaylists.mayBePlaylist(
        'audio/mpeg',
        Uri.parse('http://radio.example.com/listen.pls'),
      ),
      isTrue,
    );
  });

  test('folds audio type aliases and sniffs a missing type', () {
    String type(String? contentType, [List<int> head = const []]) =>
        StreamPlaylists.audioContentType(contentType, head);
    expect(type('audio/aacp'), 'audio/aac');
    expect(type('audio/x-aac'), 'audio/aac');
    expect(type('audio/mp3'), 'audio/mpeg');
    expect(type('audio/mpeg; charset=binary'), 'audio/mpeg');
    expect(type('application/ogg'), 'audio/ogg');
    expect(type('audio/x-flac'), 'audio/flac');
    expect(type('audio/opus'), 'audio/opus');
    expect(type(null, latin1.encode('OggS\x00\x02')), 'audio/ogg');
    expect(
      type('application/octet-stream', [0xFF, 0xF1, 0x50, 0x80]),
      'audio/aac',
    );
    expect(type('text/plain', [0xFF, 0xFB, 0x90, 0x00]), 'audio/mpeg');
    expect(type(null), 'audio/mpeg');
    expect(StreamPlaylists.extensionFor('audio/aac'), 'aac');
    expect(StreamPlaylists.extensionFor('audio/ogg'), 'ogg');
  });
}
