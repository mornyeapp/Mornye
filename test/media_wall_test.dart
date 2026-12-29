import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/radio/radio_genres.dart';
import 'package:mornye/services/radio/radio_station.dart';
import 'package:mornye/widgets/radio/media_wall.dart';
import 'package:mornye/widgets/radio/radio_station_logo.dart';
import 'package:mornye/widgets/radio/radio_tuner.dart';

RadioStation _station(String key) => RadioStation(
  id: RadioStation.directoryIdFor(key),
  name: 'Station $key',
  streamUrl: 'https://$key.example.com/live',
);

/// [width] by [height] pixels, each told by [colorAt].
Uint8List _pixels(int width, int height, Color Function(int x, int y) colorAt) {
  final bytes = Uint8List(width * height * 4);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final color = colorAt(x, y).toARGB32();
      final at = (y * width + x) * 4;
      bytes[at] = color >> 16 & 0xff;
      bytes[at + 1] = color >> 8 & 0xff;
      bytes[at + 2] = color & 0xff;
      bytes[at + 3] = color >> 24 & 0xff;
    }
  }
  return bytes;
}

void main() {
  group('the order of a wall', () {
    List<String> order(
      List<String> items,
      String? lead, [
      List<String> before = const [],
    ]) => mediaWallOrder(items, lead, idOf: (item) => item, before: before);

    test('leads with one item, the rest as they come', () {
      expect(order(['a', 'b', 'c'], null), ['a', 'b', 'c']);
      expect(order(['a', 'b', 'c'], 'c'), ['c', 'a', 'b']);
      expect(order(['a', 'b'], 'x'), ['x', 'a', 'b']);
    });

    test('a new lead trades places and moves nothing else', () {
      final before = order(['a', 'b', 'c', 'd'], 'a');
      expect(order(['a', 'b', 'c', 'd'], 'c', before), ['c', 'b', 'a', 'd']);
    });

    test('items that arrive join at the end, gone ones leave', () {
      expect(order(['z', 'a', 'c', 'y'], 'a', ['a', 'b', 'c']), [
        'a',
        'c',
        'z',
        'y',
      ]);
    });
  });

  group('the places of a wall', () {
    Rect at(MediaWallLayout layout, int index) {
      final tile = layout.getGeometryForChildIndex(index);
      return Rect.fromLTWH(
        tile.crossAxisOffset,
        tile.scrollOffset,
        tile.crossAxisExtent,
        tile.mainAxisExtent,
      );
    }

    for (final (width, count) in [(1000.0, 40), (430.0, 17), (300.0, 7)]) {
      test('no tile of $count overlaps or leaves a pane $width wide', () {
        final layout = MediaWallLayout.of(width);
        final tiles = [for (var i = 0; i < count; i++) at(layout, i)];
        for (final (index, tile) in tiles.indexed) {
          expect(tile.left, greaterThanOrEqualTo(0));
          expect(tile.right, lessThanOrEqualTo(width + 0.01));
          for (final other in tiles.skip(index + 1)) {
            expect(tile.deflate(0.01).overlaps(other), isFalse);
          }
        }
        expect(
          layout.computeMaxScrollOffset(count),
          closeTo(
            tiles.map((tile) => tile.bottom).reduce((a, b) {
              return a > b ? a : b;
            }),
            0.01,
          ),
        );
      });
    }

    test('asks for every tile that a stretch of the wall shows', () {
      final layout = MediaWallLayout.of(1000);
      const count = 60;
      for (var top = 0.0; top < 700; top += 37) {
        final first = layout.getMinChildIndexForScrollOffset(top);
        final last = layout.getMaxChildIndexForScrollOffset(top + 300);
        for (var i = 0; i < count; i++) {
          final tile = at(layout, i);
          if (tile.bottom <= top || tile.top >= top + 300) continue;
          expect(i, inInclusiveRange(first, last));
        }
      }
    });

    test('the first tile stands at the right in a right to left layout', () {
      final layout = MediaWallLayout.of(1000, rtl: true);
      expect(at(layout, 0).right, closeTo(1000, 0.01));
      expect(at(layout, 1).right, lessThan(at(layout, 0).left));
    });
  });

  group('a name in place of a logo', () {
    test('drops what any station says', () {
      expect(radioStationMark('Harbour FM 98.4'), ['Harbour']);
      expect(radioStationMark('Radio Lantern Jazz (EU) 320k AAC'), [
        'Lantern',
        'Jazz',
      ]);
      expect(radioStationMark('RADIO 101'), ['Radio', '101']);
    });

    test('drops the place unless nothing else is left', () {
      expect(radioStationMark('Lantern Oslo', place: 'Norway Oslo'), [
        'Lantern',
      ]);
      expect(radioStationMark('Radio Oslo', place: 'Norway Oslo'), isNotEmpty);
    });

    test('always takes the same colour, dark enough for white', () {
      for (var i = 0; i < 40; i++) {
        final color = nameMarkColor('radio:$i');
        expect(nameMarkColor('radio:$i'), same(color));
        expect(1.05 / (color.computeLuminance() + 0.05), greaterThan(4.5));
      }
    });
  });

  group('the tile behind a logo', () {
    const red = Color(0xffcc2222);
    const white = Color(0xffffffff);

    test('goes on in the background a logo brings', () {
      final look = radioLogoLookOf(
        _pixels(40, 40, (x, y) => (x - 20).abs() < 8 ? white : red),
        40,
        40,
      )!;
      expect(look.floats, isFalse);
      expect(look.side, 40);
      final edge = radioLogoLookOf(_pixels(40, 40, (_, _) => red), 40, 40)!;
      expect(edge.fill, red);
    });

    test('keeps the inset corners and the 95 percent background cutoff', () {
      // The sample ring is 11 by 9 with each corner on both of its edges.
      // Two of forty samples are translucent and two are white.
      RadioLogoLook sample(int gaps) => radioLogoLookOf(
        _pixels(13, 11, (x, y) {
          if (y == 1 && x > 1 && x <= gaps + 1) {
            return const Color(0xe6000000);
          }
          if (x == 1 && y == 1) return white;
          return red;
        }),
        13,
        11,
      )!;
      expect(sample(2).floats, isFalse);
      expect(sample(2).fill, const Color(0xffcf2e2e));
      expect(sample(3).floats, isTrue);
    });

    test('parts from a logo without one', () {
      Color shape(int x, int y, Color ink) =>
          (x - 20).abs() < 10 && (y - 20).abs() < 10
          ? ink
          : const Color(0x00000000);
      final dark = radioLogoLookOf(
        _pixels(40, 40, (x, y) => shape(x, y, const Color(0xff101010))),
        40,
        40,
      )!;
      final light = radioLogoLookOf(
        _pixels(40, 40, (x, y) => shape(x, y, white)),
        40,
        40,
      )!;
      expect((dark.floats, light.floats), (true, true));
      expect(dark.fill.computeLuminance(), greaterThan(0.7));
      expect(light.fill.computeLuminance(), lessThan(0.1));
    });

    test('has none to follow where nothing is drawn', () {
      final clear = _pixels(8, 8, (_, _) => const Color(0x00000000));
      expect(radioLogoLookOf(clear, 8, 8), isNull);
      expect(radioLogoLookOf(Uint8List(3), 8, 8), isNull);
    });

    test('a tiny logo is not blown up', () {
      final look = radioLogoLookOf(_pixels(16, 16, (_, _) => red), 16, 16)!;
      expect(look.tooSmallFor(300), isTrue);
      expect(look.tooSmallFor(48), isFalse);
    });
  });

  test('the dial takes a station from elsewhere in once, before the rest', () {
    final [a, b, c] = [_station('a'), _station('b'), _station('c')];
    expect(radioDialOf([a, b], const []), [a, b]);
    expect(radioDialOf([a, b, a], [c, c, b]), [c, a, b]);
  });

  test('a station names its genres, not its place or language', () {
    const station = RadioStation(
      id: 'radio:one',
      name: 'Station',
      streamUrl: 'https://one.example.com/live',
      country: 'Norway',
      countryCode: 'NO',
      language: 'norwegian',
      tags: ['norway', 'Jazz', 'norwegian music', 'music', 'folk'],
    );
    expect(radioStationGenres(station), ['Jazz', 'folk']);
  });
}
