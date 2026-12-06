import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:mornye/services/cover_store.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/local_library_artwork_builder.dart';
import 'package:mornye/widgets/player_artwork.dart';
import 'package:mornye/widgets/track_artwork_thumbnail.dart';
import 'package:mornye/services/media_kind.dart';

/// Queue entries may not have artwork yet, as for files a phone sent through
/// Link. Recover only visible rows through the shared bounded cover cache.
class PlayerQueueArtwork extends StatelessWidget {
  const PlayerQueueArtwork({
    super.key,
    required this.item,
    required this.colorScheme,
    required this.cacheWidth,
    this.iconSize = 22,
  });

  final MediaItem item;
  final ColorScheme colorScheme;
  final int cacheWidth;
  final double iconSize;

  String? get _localSource {
    var source = item.extras?['source']?.toString() ?? item.id;
    if (source.startsWith('file://')) {
      try {
        source = Uri.parse(source).toFilePath();
      } on FormatException {
        return null;
      } on UnsupportedError {
        return null;
      }
    }
    return p.isAbsolute(source) || source.startsWith('content://')
        ? source
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final child = _fallback(context);
    if (!mediaKindOf(item).isSong) return child;
    return TrackArtworkThumbnail(
      source:
          (item.extras?['originSource'] ?? item.extras?['source'] ?? item.id)
              .toString(),
      title: item.title,
      artist: item.artist ?? '',
      album: item.album ?? '',
      child: child,
    );
  }

  Widget _fallback(BuildContext context) {
    // A network cover not stored yet shows once a visible row fetched it.
    final artwork =
        item.artUri?.toString() ?? item.extras?['artworkRef']?.toString();
    final source = _localSource;
    Widget image(String? uri, {String? songFile}) => PlayerArtwork(
      artUri: uri,
      colorScheme: colorScheme,
      cacheWidth: cacheWidth,
      iconSize: iconSize,
      songFile: songFile,
    );
    if (source == null ||
        isHttpCoverUrl(artwork) ||
        CoverStore.fetches(artwork)) {
      return image(artwork, songFile: isHttpCoverUrl(artwork) ? source : null);
    }
    return LocalLibraryArtworkBuilder(
      coverPath: artwork,
      filePath: source,
      builder: (_, cover) => image(cover),
    );
  }
}
