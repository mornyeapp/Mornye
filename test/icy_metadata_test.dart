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

  group('StreamTitle cleanup', () {
    IcyMetadata parseTitle(String value) =>
        IcyMetadata.parse(utf8.encode("StreamTitle='$value';"))!;

    test('parses iHeart/Revma structured attributes', () {
      const raw =
          'Tame Impala / Jennie - text="Dracula" song_spot="M" '
          'MediaBaseId="3164209" amgArtworkURL="https://i.iheart.com/art" '
          'length="00:03:25"';
      final metadata = parseTitle(raw);
      expect(metadata.title, 'Tame Impala / Jennie - Dracula');
      expect(metadata.fields['StreamTitle'], raw);
    });

    test('parses malformed adjacent url and song_spot=F with artist/title', () {
      const raw =
          'title="Housewife",artist="TATE MCRAE",url="song_spot="F" '
          'MediaBaseId="0" length="00:03:28"';
      expect(parseTitle(raw).title, 'TATE MCRAE - Housewife');
    });

    test('keeps song_spot=M even when length is zero', () {
      const raw =
          'The Neighbourhood - text="Sweater Weather" '
          'song_spot="M" length="00:00:00"';
      expect(parseTitle(raw).title, 'The Neighbourhood - Sweater Weather');
    });

    test('parses truncated trailing structured attribute', () {
      const raw =
          'Tame Impala / Jennie - text="Dracula" '
          'song_spot="M" MediaBaseId="31642';
      expect(parseTitle(raw).title, 'Tame Impala / Jennie - Dracula');
    });

    test(
      'drops spot blocks, zero-length non-music markers, and empty tags',
      () {
        expect(
          parseTitle(
            '- text="Spot Block End" amgTrackId="9876543" length="00:00:00"',
          ).title,
          isNull,
        );
        expect(
          parseTitle('song_spot="T" MediaBaseId="0" length="00:00:00"').title,
          isNull,
        );
        expect(
          parseTitle('title="",song_spot="F" MediaBaseId="0"').title,
          isNull,
        );
      },
    );

    test('decodes HTML entities without breaking structured quotes', () {
      expect(
        parseTitle(
          'Florence &amp; The Machine - '
          'text="Dog Days &amp; &quot;Nights&quot;" song_spot="M"',
        ).title,
        'Florence & The Machine - Dog Days & "Nights"',
      );
      expect(
        parseTitle(
          'Florence &amp; The Machine - text=&quot;Dog Days&quot;',
        ).title,
        'Florence & The Machine - Dog Days',
      );
      expect(
        parseTitle(
          'Hall &amp; Oates - text="You Make My Dreams &#x27;True&#x27;"',
        ).title,
        "Hall & Oates - You Make My Dreams 'True'",
      );
      expect(
        parseTitle('Rock &#38; Roll &ndash; Live &#999999999;').title,
        'Rock & Roll – Live &#999999999;',
      );
    });

    test(
      'fixes UTF-8 and Windows-1252 mojibake without corrupting real text',
      () {
        expect(parseTitle('CafÃ© del Mar').title, 'Café del Mar');
        expect(parseTitle('Donâ€™t Stop').title, 'Don’t Stop');
        expect(parseTitle('SÃO PAULO - Samba').title, 'SÃO PAULO - Samba');
      },
    );

    test('normalizes Unicode minus lookalikes and control characters', () {
      expect(
        parseTitle('Jason Derulo \u02D7 Breathing\u0007').title,
        'Jason Derulo - Breathing',
      );
      expect(
        parseTitle('\uFEFFArtist \u200B- Song\u0092').title,
        'Artist - Song',
      );
      expect(parseTitle('می\u200Cروم - Song').title, 'می\u200Cروم - Song');
    });

    test('handles dash-only artist, empty attrs, and adjacent keys', () {
      expect(parseTitle('- text="Song" song_spot="M"').title, 'Song');
      expect(
        parseTitle(
          'title="" artist="TATE MCRAE" text="Housewife" song_spot="F"',
        ).title,
        'TATE MCRAE - Housewife',
      );
      expect(
        parseTitle(
          'Rihanna - artist="" text="Where Have You Been?" song_spot="M"',
        ).title,
        'Rihanna - Where Have You Been?',
      );
      expect(
        parseTitle('artist="TATE MCRAE"title="Housewife" song_spot="F"').title,
        'TATE MCRAE - Housewife',
      );
      expect(
        parseTitle('Artist|text="Song" song_spot="M"').title,
        'Artist - Song',
      );
      expect(
        parseTitle(r'Artist - text="Say \"Hi\"" song_spot="M"').title,
        'Artist - Say "Hi"',
      );
    });

    test(
      'handles fallback stripped path, truncated attrs, and dangling quotes',
      () {
        expect(parseTitle('Artist - MediaBaseId="12345"').title, 'Artist');
        expect(parseTitle('Artist - text="Dracula').title, 'Artist');
        expect(parseTitle('text="Dracula').title, isNull);
        expect(
          parseTitle('&ndash; Artist - MediaBaseId="123" &ndash;').title,
          'Artist',
        );
        expect(
          parseTitle(
            'url=" song_spot="F" MediaBaseId="0" length="00:00:00"',
          ).title,
          isNull,
        );
        expect(parseTitle('url="foo bar="X"').title, isNull);
        expect(parseTitle('data-track="123" MediaBaseId="456"').title, isNull);
      },
    );

    test(
      'enforces zero-length, song_spot, and spot block guards everywhere',
      () {
        for (final junk in const [
          'title="Station Promo" length="00:00:00"',
          'title="Station Promo" song_spot="T" length="00:03:00"',
          'title="Station Promo" song_spot="F" length="00:03:00"',
          'Show Host - song_spot="T" length="00:00:00"',
          'Promo - text="" song_spot="F" length="00:00:00"',
          'Station Promo - length="00:00:00"',
          'My Show song_spot="T" MediaBaseId="0"',
          'Spot Block End',
          'Spot Block Start',
          '[Spot Block End]',
          'text="Spot Block End',
          'Artist - text="Spot Block End',
          'Artist - &lt;title=&quot;foo&quot;&gt;',
          '"NO METADATA"',
        ]) {
          expect(
            parseTitle(junk).title,
            isNull,
            reason: 'expected null: $junk',
          );
        }
      },
    );

    test(
      'decodes entities single-pass with case-insensitive hex and C1 filter',
      () {
        expect(parseTitle('&#38;quot;').title, '&quot;');
        expect(parseTitle('Rock &#X27;n&#X27; Roll').title, "Rock 'n' Roll");
        expect(parseTitle('Word&#146;s').title, 'Word&#146;s');
      },
    );

    test('handles outer StreamTitle whitespace before closing quote', () {
      final metadata = IcyMetadata.parse(
        utf8.encode("StreamTitle='Artist - Song' ;"),
      );
      expect(metadata?.title, 'Artist - Song');
      expect(metadata?.fields, {'StreamTitle': 'Artist - Song'});
    });

    test('drops raw encoder metadata, config dumps, and placeholders', () {
      for (final junk in const [
        'AAC|48000|stereo',
        'MP3|128',
        'bitrate:128;mode:stereo',
        'host:127.0.0.1;port:8000',
        'stream_status=offline;retry=5',
        'AutoDJ',
        '[NO METADATA]',
        'C:\\Music\\track01.mp3',
        '/var/audio/bumper.aac',
        '550e8400-e29b-41d4-a716-446655440000',
        '<?xml version="1.0"?><track/>',
        '<track>Artist - Song</track>',
        'Artist <br> Song',
        '192.168.1.10:8000/stream.aac',
        'https://example.com/live',
        '3164209',
        '555-1234',
        '---',
      ]) {
        expect(parseTitle(junk).title, isNull, reason: 'expected null: $junk');
      }
    });

    test('keeps legitimate titles that could look edge-case', () {
      for (final valid in const [
        'Prince - 1999',
        '4:44',
        '1999',
        '#1',
        '100%',
        '24/7/365',
        '1999 - 2000',
        'Artist - Love = Pain',
        'Artist - <3',
        'Drake - Hotline Bling <Clean>',
        'Artist - Song <Radio Edit>',
        'Depeche Mode | 101',
        'Mono | 2020',
        'Frank Ocean - Channel Orange | 2012',
        'EP: 4; Host: Jane',
        'Artist - Silence',
        'DJ Set - Live at 88',
        'The Cactus Blossoms - Mississippi',
      ]) {
        expect(parseTitle(valid).title, valid, reason: 'kept: $valid');
      }
    });
  });
}
