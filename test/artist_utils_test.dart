import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/utils/artist_utils.dart';

void main() {
  test('keeps group names inside artist lists and primary tags', () {
    expect(splitArtistNames('Above & Beyond'), ['Above & Beyond']);
    expect(splitArtistNames('Above & Beyond, Zoë Johnston'), [
      'Above & Beyond',
      'Zoë Johnston',
    ]);
    expect(splitArtistTagValues('A & ABOVE & BEYOND feat. B'), [
      'A',
      'ABOVE & BEYOND',
      'B',
    ]);
    expect(primaryArtistTagValue('Above & Beyond & Guest'), 'Above & Beyond');
    expect(splitArtistNames('R&B'), ['R&B']);
    expect(splitArtistNames('New & Group', creditedArtistCount: 1), [
      'New & Group',
    ]);
    expect(splitArtistNames('New & Group, Guest', creditedArtistCount: 2), [
      'New & Group',
      'Guest',
    ]);
    expect(splitArtistNames('One & Two', creditedArtistCount: 2), [
      'One',
      'Two',
    ]);
  });

  test('artist credits deduplicate names without dropping a final X', () {
    expect(splitArtistTagValues('One, Two; one & Three feat. TWO'), [
      'One',
      'Two',
      'Three',
    ]);
    expect(splitArtistTagValues('One x Two'), ['One', 'Two']);
    expect(splitArtistTagValues('Malcolm X'), ['Malcolm X']);
    expect(splitArtistTagValues('X'), ['X']);
    expect(splitArtistTagValues('  '), isEmpty);
  });

  test('featured variants and confirmed conjunction credits are clickable', () {
    expect(splitArtistNames('One featured Two'), ['One', 'Two']);
    expect(splitArtistNames('One feature Two'), ['One', 'Two']);
    expect(primaryArtistTagValue('One featured Two'), 'One');
    expect(primaryArtistTagValue('One feature Two'), 'One');
    expect(splitArtistNames('One and Two', creditedArtistCount: 2), [
      'One',
      'Two',
    ]);
    expect(splitArtistNames('Florence and the Machine'), [
      'Florence and the Machine',
    ]);
    expect(
      splitArtistNames('Florence and the Machine', creditedArtistCount: 1),
      ['Florence and the Machine'],
    );
  });
  test('primary artist prefers the first album artist', () {
    expect(
      primaryArtistName(
        'Track Artist, Guest Artist',
        albumArtist: 'Album Artist & Collaborator',
      ),
      'Album Artist',
    );
  });

  test('primary artist handles provider separator variants', () {
    expect(primaryArtistName('One; Two & Three'), 'One');
    expect(primaryArtistName('One feat. Two'), 'One');
    expect(primaryArtistName('AC/DC'), 'AC/DC');
    expect(
      primaryArtistName('Actual Artist, Guest', albumArtist: 'Various Artists'),
      'Actual Artist',
    );
  });

  group('splitArtistNames', () {
    test('splits the common separators', () {
      for (final credit in [
        'Ana, Ben',
        'Ana; Ben',
        'Ana & Ben',
        'Ana feat. Ben',
        'Ana ft. Ben',
        'Ana featuring Ben',
        'Ana x Ben',
        'Ana\u0000Ben',
      ]) {
        expect(splitArtistNames(credit), ['Ana', 'Ben'], reason: credit);
      }
      expect(splitArtistNames('Ana feat. Ben & Cleo'), ['Ana', 'Ben', 'Cleo']);
    });

    test('keeps names whose separators have no spaces around them', () {
      expect(splitArtistNames('AC/DC'), ['AC/DC']);
      expect(splitArtistNames('R&B Collective'), ['R&B Collective']);
      expect(splitArtistNames('Malcolm X'), ['Malcolm X']);
      expect(splitArtistNames('Ana xBen'), ['Ana xBen']);
    });

    test('names with digits split like any other name', () {
      for (final name in ['U2', 'Maroon 5', '50 Cent', 'Blink-182', '2Pac']) {
        expect(splitArtistNames(name), [name], reason: name);
      }
      expect(splitArtistNames('21 Savage, Metro Boomin'), [
        '21 Savage',
        'Metro Boomin',
      ]);
      expect(splitArtistNames('Sum 41 & Ana'), ['Sum 41', 'Ana']);
      expect(splitArtistNames('Simon & Garfunkel, 2Pac'), [
        'Simon & Garfunkel',
        '2Pac',
      ]);
      expect(splitArtistNames('Earth, Wind & Fire feat. 50 Cent'), [
        'Earth, Wind & Fire',
        '50 Cent',
      ]);
      expect(primaryArtistTagValue('U2 feat. Ana'), 'U2');
      // Tag text can hold any character, private-use ones included.
      expect(splitArtistNames('Ana 9 & Ben'), ['Ana 9', 'Ben']);
    });

    test('custom tag separators and spaced slashes do not split names', () {
      // The tag writers do not split on them either, and they occur inside
      // names such as these.
      for (final name in [
        'Jay-Z',
        'a-ha',
        'AC/DC',
        'Ana / Ben',
        'Ana × Ben',
        'Ana | Ben',
      ]) {
        expect(splitArtistNames(name), [name], reason: name);
      }
    });

    test('confirmed credit counts keep comma group names whole', () {
      expect(
        splitArtistNames(
          'Tyler, The Creator & Kali Uchis',
          creditedArtistCount: 2,
        ),
        ['Tyler, The Creator', 'Kali Uchis'],
      );
      expect(
        splitArtistNames('Earth, Wind & Fire, Ana', creditedArtistCount: 2),
        ['Earth, Wind & Fire', 'Ana'],
      );
      expect(
        primaryArtistTagValue('Earth, Wind & Fire feat. Ana'),
        'Earth, Wind & Fire',
      );
      expect(splitArtistTagValues('Mumford & Sons & Ana'), [
        'Mumford & Sons',
        'Ana',
      ]);
    });

    test('group names match the Rust and Android tag writers', () {
      // The quoted names from [start] to the next blank line.
      List<String> quoted(String path, String start) {
        final source = File(path).readAsStringSync();
        final from = source.indexOf(start);
        expect(from, isNonNegative, reason: path);
        final block = source.substring(from, source.indexOf('\n\n', from));
        return [
          for (final match in RegExp(r'"([^"]+)"').allMatches(block)) match[1]!,
        ];
      }

      expect(
        quoted(
          'rust_backend/crates/core/src/tags/write/artists.rs',
          'const ARTIST_GROUP_NAMES',
        ),
        knownArtistNamesWithSeparators,
      );
      expect(
        quoted(
          'android/app/src/main/kotlin/com/zarz/mornye/'
              'NativeFinalizationPolicy.kt',
          'val artistGroupNames',
        ),
        knownArtistNamesWithSeparators,
      );
    });

    test('keeps known group names whole, also beside other artists', () {
      expect(splitArtistNames('Simon & Garfunkel'), ['Simon & Garfunkel']);
      expect(splitArtistNames('Earth, Wind & Fire'), ['Earth, Wind & Fire']);
      expect(splitArtistNames('earth,  wind & fire feat. Ana'), [
        'earth,  wind & fire',
        'Ana',
      ]);
      expect(splitArtistNames('Simon & Garfunkel, Paul Simon'), [
        'Simon & Garfunkel',
        'Paul Simon',
      ]);
      expect(splitArtistNames('Tyler, The Creator & Kali Uchis'), [
        'Tyler, The Creator',
        'Kali Uchis',
      ]);
      // Only a whole name is protected.
      expect(splitArtistNames('Simon & Garfunkelish'), [
        'Simon',
        'Garfunkelish',
      ]);
    });

    test('tag values read as one string split back into the values', () {
      // Several ARTIST values (Vorbis) or a NUL-separated ID3 frame read as
      // one comma-joined string.
      expect(splitArtistTagValues('Simon & Garfunkel, Paul Simon'), [
        'Simon & Garfunkel',
        'Paul Simon',
      ]);
      expect(splitArtistTagValues('Ana\u0000Ben\u0000ana'), ['Ana', 'Ben']);
    });
  });
}
