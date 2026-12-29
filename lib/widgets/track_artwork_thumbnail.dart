import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:mornye/services/track_artwork_folder.dart';

/// A row keeps its normal cover until the first frame of its own artwork
/// is ready. Lists and grids only ever decode this still image.
class TrackArtworkThumbnail extends StatelessWidget {
  const TrackArtworkThumbnail({
    super.key,
    required this.source,
    required this.title,
    required this.artist,
    required this.album,
    required this.child,
    this.size,
    this.radius = 0,
  });

  final String source, title, artist, album;
  final Widget child;
  final double? size;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final folder = TrackArtworkFolder.instance;
    return ListenableBuilder(
      listenable: folder,
      child: child,
      builder: (context, fallback) {
        final lookup = folder.resolve(source, title, artist, album);
        if (lookup == null) return fallback!;
        return FutureBuilder<TrackArtwork?>(
          key: ObjectKey(lookup),
          future: lookup,
          initialData: folder.ready(source, title, artist, album),
          builder: (context, snapshot) {
            final artwork = snapshot.data;
            if (artwork == null) return fallback!;
            return ClipRRect(
              borderRadius: BorderRadius.circular(radius),
              child: Image.file(
                File(artwork.poster),
                width: size ?? double.infinity,
                height: size ?? double.infinity,
                cacheWidth:
                    ((size ?? 128) * MediaQuery.devicePixelRatioOf(context))
                        .round()
                        .clamp(1, 1024),
                fit: BoxFit.cover,
                frameBuilder: (context, image, frame, inMemory) => inMemory
                    ? image
                    : AnimatedSwitcher(
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : const Duration(milliseconds: 150),
                        // The normal cover stays whole under the new one.
                        switchOutCurve: const Threshold(0),
                        child: frame == null
                            ? KeyedSubtree(
                                key: const ValueKey('fallback'),
                                child: fallback!,
                              )
                            : image,
                      ),
                errorBuilder: (_, _, _) => fallback!,
              ),
            );
          },
        );
      },
    );
  }
}
