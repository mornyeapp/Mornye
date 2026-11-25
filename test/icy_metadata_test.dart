import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/streaming/icy.dart';

/// One metadata block: a length byte, then the text padded to 16 bytes.
List<int> block(List<int> text) {
  final length = (text.length + 15) ~/ 16;
  return [length, ...text, ...List.filled(length * 16 - text.length, 0)];
}

void main() {
  const metaInt = 8;
  final audio = List.generate(40, (i) => 100 + i);
  // 8 audio bytes, a title, 8 audio, an empty block, 8 audio, a latin1
  // title, 8 audio, a title with quotes and a URL, 8 audio.
  final wire = <int>[
    ...audio.sublist(0, 8),
    ...block(utf8.encode("StreamTitle='First Artist - Song';")),
    ...audio.sublist(8, 16),
    0,
    ...audio.sublist(16, 24),
    ...block(latin1.encode("StreamTitle='Café del Mar';")),
    ...audio.sublist(24, 32),
    ...block(
      utf8.encode(
        "StreamTitle='Band N' Friends - Don't Stop; Now';"
        "StreamUrl='http://radio.example.com/now';",
      ),
    ),
    ...audio.sublist(32, 40),
  ];
  const titles = [
    'First Artist - Song',
    'Café del Mar',
    "Band N' Friends - Don't Stop; Now",
  ];

  ({List<int> audio, List<IcyMetadata> metadata}) run(
    Iterable<List<int>> chunks,
  ) {
    final metadata = <IcyMetadata>[];
    final demuxer = IcyDemuxer(metaInt, onMetadata: metadata.add);
    final out = <int>[];
    for (final chunk in chunks) {
      out.addAll(demuxer.add(chunk));
    }
    return (audio: out, metadata: metadata);
  }

  test('takes the metadata out and keeps exactly the audio', () {
    final result = run([wire]);
    expect(result.audio, audio);
    expect(result.metadata.map((m) => m.title), titles);
    expect(result.metadata.last.url, 'http://radio.example.com/now');
  });

  test('is right when blocks are split across chunks anywhere', () {
    final bytes = [
      for (final byte in wire) <int>[byte],
    ];
    final single = run(bytes);
    expect(single.audio, audio);
    expect(single.metadata.map((m) => m.title), titles);
    final random = Random(7);
    for (var round = 0; round < 50; round++) {
      final chunks = <List<int>>[];
      var at = 0;
      while (at < wire.length) {
        final size = min(1 + random.nextInt(13), wire.length - at);
        chunks.add(wire.sublist(at, at + size));
        at += size;
      }
      final result = run(chunks);
      expect(result.audio, audio, reason: 'round $round');
      expect(result.metadata.map((m) => m.title), titles);
    }
  });

  test('skips blocks that hold nothing', () {
    final result = run([
      ...[
        audio.sublist(0, 8),
        [0],
        audio.sublist(8, 16),
        block(const [0, 0, 0]),
        audio.sublist(16, 24),
      ],
    ]);
    expect(result.audio, audio.sublist(0, 24));
    expect(result.metadata, isEmpty);
  });

  test('reports an emptied title as no title', () {
    final metadata = IcyMetadata.parse(utf8.encode("StreamTitle='';\x00\x00"));
    expect(metadata, isNotNull);
    expect(metadata!.title, isNull);
    expect(metadata.fields, {'StreamTitle': ''});
  });

  test('reads the icy headers', () {
    final headers = IcyHeaders.from({
      'icy-name': latin1.decode(utf8.encode('Radio München')),
      'icy-genre': 'Jazz',
      'icy-br': '128, 128',
      'icy-description': ' Late night ',
      'icy-metaint': '16000',
    });
    expect(headers.name, 'Radio München');
    expect(headers.genre, 'Jazz');
    expect(headers.bitrate, 128);
    expect(headers.description, 'Late night');
    expect(headers.metaInt, 16000);
    expect(IcyHeaders.from({'icy-name': 'Café'}).name, 'Café');
    expect(IcyHeaders.from({'icy-metaint': '0'}).metaInt, isNull);
  });
}
