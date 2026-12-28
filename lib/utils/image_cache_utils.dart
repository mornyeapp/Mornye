import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/collection_hero/hero_scope.dart';
import 'package:mornye/widgets/mornye_tablet_scope.dart';

int coverCacheWidthForViewport(
  BuildContext context, {
  double widthMultiplier = 1.0,
  int min = 320,
  int max = 2048,
}) {
  final dpr = MediaQuery.devicePixelRatioOf(context);
  // A tablet's sidebar takes room from the page. The same decode width keeps
  // its pictures from being read again as it comes and goes.
  final viewport =
      MornyeTabletScope.maybeOf(context)?.width ?? MediaQuery.widthOf(context);
  return (viewport * widthMultiplier * dpr).round().clamp(min, max);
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

/// The largest side of the cover in a Material header that keeps it small: a
/// phone on its side and a television.
const double _smallHeaderCoverMaxSize = 240;

/// A landscape header cover, such as a 16:9 video thumbnail, decoded this
/// much wider still fills the square header's height.
const double _widestHeaderCoverAspect = 16 / 9;

/// The decode width of a detail page's header cover, for the page and all
/// that warms its picture. An upright phone shows it across the screen; a
/// Material header that keeps it small decodes its largest side there. A
/// picture across the page, as a banner is, takes
/// [coverCacheWidthForViewport]. Desktop decodes it once at its largest header
/// size instead of again for every pane width.
int detailHeaderCoverCacheWidth(BuildContext context) {
  int decodeWidth(double side) =>
      (side * _widestHeaderCoverAspect * MediaQuery.devicePixelRatioOf(context))
          .ceil();
  if (isDesktopPlatform) {
    return decodeWidth(
      context.isMornye ? desktopDetailArtworkMaxSize : collectionPictureMaxSize,
    );
  }
  final viewport = coverCacheWidthForViewport(context);
  return context.isMornye || collectionHeroLayout(context)
      ? viewport
      : math.min(viewport, decodeWidth(_smallHeaderCoverMaxSize));
}
