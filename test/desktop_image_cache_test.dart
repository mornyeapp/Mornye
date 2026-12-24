import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/utils/image_cache_utils.dart';

void main() {
  const mebibyte = 1 << 20;

  test('a small window keeps the phones\' limit, a large one is capped', () {
    expect(desktopImageCacheBytes(Size.zero), 60 * mebibyte);
    expect(desktopImageCacheBytes(const Size(2560, 1600)), 60 * mebibyte);
    // 2560 x 1440 at two pixels a point: three windows of picture.
    expect(desktopImageCacheBytes(const Size(5120, 2880)), 5120 * 2880 * 12);
    expect(desktopImageCacheBytes(const Size(7680, 4320)), 192 * mebibyte);
  });

  test('the limits follow the largest window and stay for a smaller one', () {
    final cache = ImageCache()
      ..maximumSize = 240
      ..maximumSizeBytes = 60 * mebibyte;
    growDesktopImageCache(cache, const Size(5120, 2880));
    expect(cache.maximumSize, desktopImageCacheEntries);
    expect(cache.maximumSizeBytes, 5120 * 2880 * 12);
    // The mini player.
    growDesktopImageCache(cache, const Size(720, 280));
    expect(cache.maximumSizeBytes, 5120 * 2880 * 12);
  });
}
