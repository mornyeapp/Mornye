import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/services/downloaded_embedded_cover_resolver.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/local_library_artwork_builder.dart';
import 'package:mornye/widgets/tv/tv_room.dart';

/// What stands in the place of a cover that is missing or still loading.
class TvArtIcon extends StatelessWidget {
  const TvArtIcon(this.icon, {super.key, required this.size});

  final IconData icon;

  /// The side of the cover.
  final double size;

  @override
  Widget build(BuildContext context) => Center(
    child: AppIcon(icon, size: size * 0.36, color: TvInk.of(context).quiet),
  );
}

/// A cover at [source], an address or a file, filling a square of [size].
class TvArt extends StatelessWidget {
  const TvArt(
    this.source, {
    super.key,
    required this.size,
    this.icon = Icons.music_note,
  });

  final String? source;
  final double size;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final source = this.source?.trim() ?? '';
    final width = tvArtWidth(context, size);
    return source.isEmpty
        ? TvArtIcon(icon, size: size)
        : LocalOrNetworkCoverImage(
            url: source,
            placeholder: (_) => TvArtIcon(icon, size: size),
            localCacheWidth: width,
            networkCacheWidth: width,
          );
  }
}

/// The cover of a Library album or artist, filling a square of [size].
class TvEntryArt extends StatelessWidget {
  const TvEntryArt(
    this.entry, {
    super.key,
    required this.size,
    this.icon = Icons.album_outlined,
  });

  final LibraryBrowseEntry entry;
  final double size;
  final IconData icon;

  @override
  Widget build(BuildContext context) => entry.source == 'local'
      ? LocalLibraryArtworkBuilder(
          coverPath: entry.cover,
          filePath: entry.samplePath,
          original: size > 200,
          builder: (context, cover) => TvArt(cover, size: size, icon: icon),
        )
      : DownloadedAlbumCover(
          songFile: entry.samplePath,
          storedCover: entry.cover,
          cacheWidth: tvArtWidth(context, size),
          placeholder: (_) => TvArtIcon(icon, size: size),
        );
}

/// How wide a cover [size] wide is decoded.
int tvArtWidth(BuildContext context, double size) {
  final pixels = (size * MediaQuery.devicePixelRatioOf(context)).round();
  return ((pixels + 63) ~/ 64) * 64;
}

/// The picture the room takes the colour of [entry] from.
String? tvEntryCover(LibraryBrowseEntry entry) => entry.source == 'local'
    ? entry.cover
    : DownloadedEmbeddedCoverResolver.resolve(
            entry.samplePath,
            width: listCoverSize,
          ) ??
          entry.cover;

/// The picture the room takes the colour of [song] from.
String? tvSongCover(UnifiedLibraryItem song) {
  final history = song.historyItem;
  if (history == null) return song.localCoverPath;
  return DownloadedEmbeddedCoverResolver.resolve(
        history.filePath,
        width: listCoverSize,
      ) ??
      history.coverUrl;
}
