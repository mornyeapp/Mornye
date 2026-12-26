import 'package:flutter/widgets.dart';
import 'package:mornye/utils/cover_art_utils.dart';
import 'package:mornye/widgets/cached_cover_image.dart';

/// The width or height, in pixels, of the largest copy of the web cover
/// [url] in memory, with its picture. Null without one.
({int extent, bool wide, ImageProvider<Object> image})? _inMemory(String? url) {
  if (!isHttpCoverUrl(url)) return null;
  ({int extent, bool wide, ImageProvider<Object> image})? best;
  for (final (width, height) in lateCoverSizes(url!).toList()) {
    final extent = width ?? height ?? 0;
    if (best != null && best.extent >= extent) continue;
    final image = coverImageProvider(
      url,
      cacheWidth: width,
      cacheHeight: height,
    );
    if (image == null) continue;
    Object? key;
    // Answers at once: a resized web cover has no asset to look up.
    image.obtainKey(ImageConfiguration.empty).then((value) => key = value);
    if (key == null) continue;
    final status = PaintingBinding.instance.imageCache.statusForKey(key!);
    if (status.pending || !(status.keepAlive || status.live)) continue;
    best = (extent: extent, wide: width != null, image: image);
  }
  return best;
}

/// The decode width a card shows [url] at now, or null.
int? shownCoverWidth(String? url) {
  final shown = _inMemory(url);
  return shown == null || !shown.wide ? null : shown.extent;
}

/// What stands in a page's picture while it decodes: the first of [urls]
/// that is in memory at any size, as the card the page was opened from has
/// it, and [orElse] without one.
class CoverStandIn extends StatelessWidget {
  const CoverStandIn(
    this.urls, {
    super.key,
    this.alignment = Alignment.center,
    required this.orElse,
  });

  final List<String?> urls;
  final Alignment alignment;
  final Widget orElse;

  @override
  Widget build(BuildContext context) {
    for (final url in urls) {
      final shown = _inMemory(url);
      if (shown == null) continue;
      return Image(
        image: shown.image,
        width: double.infinity,
        height: double.infinity,
        fit: BoxFit.cover,
        alignment: alignment,
        gaplessPlayback: true,
        filterQuality: FilterQuality.low,
        errorBuilder: (_, _, _) => orElse,
      );
    }
    return orElse;
  }
}
