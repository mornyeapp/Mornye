import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/utils/cover_art_utils.dart';

void main() {
  group('sizedCoverUrl', () {
    const base = 'https://covers.example.invalid/art/hash';

    test('asks for the picture at the wanted size', () {
      expect(
        sizedCoverUrl('$base/3000x3000bb.jpg', 640),
        '$base/640x640bb.jpg',
      );
      expect(
        sizedCoverUrl('$base/1000x1000-000000-80-0-0.jpg', 640),
        '$base/640x640-000000-80-0-0.jpg',
      );
      expect(
        sizedCoverUrl('$base/3000x3000SC.ART04.jpg?l=en-US', 1280),
        '$base/1280x1280SC.ART04.jpg?l=en-US',
      );
    });

    test('keeps the proportions of a wide or tall picture', () {
      expect(
        sizedCoverUrl('$base/3840x2160mv.jpg', 640),
        '$base/1138x640mv.jpg',
      );
      expect(
        sizedCoverUrl('$base/2160x3840mv.jpg', 640),
        '$base/640x1138mv.jpg',
      );
    });

    test('never enlarges, and leaves other addresses alone', () {
      for (final url in [
        '$base/600x600bb.jpg',
        '$base/700x700bb.jpg',
        '$base/cover.jpg',
        '$base/logo-1500x1500.png',
        '$base/3000x3000/cover.jpg',
        '$base/3000x3000',
        '$base/3000x3000bb.jpg?${'signature=' * 8}',
        '/storage/art/3000x3000bb.jpg',
      ]) {
        expect(sizedCoverUrl(url, 640), isNull, reason: url);
      }
    });

    test('the cache key carries the size the decode needs', () {
      const url = '$base/3000x3000bb.jpg';
      expect(coverSideOf(url, coverCacheKey(url, width: 112)), 640);
      expect(coverSideOf(url, coverCacheKey(url, width: 640)), 640);
      expect(coverSideOf(url, coverCacheKey(url, height: 641)), 1280);
      expect(coverCacheKey(url, width: 1281), isNull);
      expect(coverCacheKey(url), isNull);
      expect(coverCacheKey('$base/cover.jpg', width: 112), isNull);
      // Hardly larger than the wide size, so that decode takes it as it is.
      expect(coverCacheKey('$base/1400x1400bb.jpg', width: 1080), isNull);
      expect(coverSideOf(url, url), isNull);
      expect(coverSideOf('$base/cover.jpg', '$url#cover-640'), isNull);
    });
  });

  group('highResCoverUrl', () {
    test('upgrades a small Deezer cover to display quality', () {
      expect(
        highResCoverUrl(
          'https://cdn-images.dzcdn.net/images/cover/hash/'
          '250x250-000000-80-0-0.jpg',
        ),
        'https://cdn-images.dzcdn.net/images/cover/hash/'
        '1000x1000-000000-80-0-0.jpg',
      );
    });

    test('does not downgrade provider-supplied Deezer artwork', () {
      const url =
          'https://cdn-images.dzcdn.net/images/cover/hash/'
          '1400x1400-000000-80-0-0.jpg';
      expect(highResCoverUrl(url), url);
    });

    test('still upgrades a Spotify 300px cover to 640px', () {
      expect(
        highResCoverUrl('https://i.scdn.co/image/ab67616d00001e02abcdef'),
        'https://i.scdn.co/image/ab67616d0000b273abcdef',
      );
    });
  });
}
