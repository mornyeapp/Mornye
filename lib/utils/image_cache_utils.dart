import 'package:flutter/widgets.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';

int coverCacheWidthForViewport(
  BuildContext context, {
  double widthMultiplier = 1.0,
  int min = 320,
  int max = 2048,
}) {
  final dpr = MediaQuery.devicePixelRatioOf(context);
  final logicalWidth = MediaQuery.sizeOf(context).width * widthMultiplier;
  return (logicalWidth * dpr).round().clamp(min, max);
}

/// The pictures a computer's image cache holds: a large window shows more
/// than a hundred, which the phones' limit forgets after one screen.
const int desktopImageCacheEntries = 1000;

/// The decoded bytes a computer keeps for a window of [window] physical
/// pixels: three windows of picture, from the phones' 60 MB to 192 MB, so
/// scrolling back two pages does not decode the covers again.
int desktopImageCacheBytes(Size window) =>
    (window.width * window.height * 4 * 3).round().clamp(60 << 20, 192 << 20);

/// Raises the image cache's limits to what [window] needs. They never drop,
/// so the mini player does not empty the cache of the window it replaces.
void growDesktopImageCache(ImageCache cache, Size window) {
  final bytes = desktopImageCacheBytes(window);
  if (cache.maximumSize < desktopImageCacheEntries) {
    cache.maximumSize = desktopImageCacheEntries;
  }
  if (cache.maximumSizeBytes < bytes) cache.maximumSizeBytes = bytes;
}

/// The largest side of the artwork in a desktop detail page's header.
const double desktopDetailArtworkMaxSize = 300;

/// The largest side of the cover beside a wide Material page's songs.
const double collectionPictureMaxSize = 412;

/// A landscape header cover, such as a 16:9 video thumbnail, decoded this
/// much wider still fills the square header's height.
const double _widestHeaderCoverAspect = 16 / 9;

/// The decode width of a detail page's header cover. Phones show it across
/// the screen; desktop decodes it once at its largest header size instead of
/// again for every pane width.
int detailHeaderCoverCacheWidth(BuildContext context) => isDesktopPlatform
    ? ((context.isMornye
                  ? desktopDetailArtworkMaxSize
                  : collectionPictureMaxSize) *
              _widestHeaderCoverAspect *
              MediaQuery.devicePixelRatioOf(context))
          .ceil()
    : coverCacheWidthForViewport(context);
