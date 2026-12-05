import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/artist_picture_provider.dart';
import 'package:mornye/services/sqlite_helpers.dart' show normalizeLookupText;
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/library_mix_cover.dart';

/// Where each circle of a station sits on its square: the center's share
/// of the width and height, and the diameter's share of the width.
const _radioCircles = [
  (0.395, 0.35, 0.58),
  (0.745, 0.58, 0.3),
  (0.485, 0.77, 0.3),
];

/// A station's first three artists as circles on a square of [size]: its
/// own artist large at the upper start, two similar artists smaller toward
/// the lower end. Each is ringed in the field's color so they stand apart.
class LibraryRadioCircles extends StatelessWidget {
  const LibraryRadioCircles({
    super.key,
    required this.artists,
    required this.items,
    required this.size,
    required this.ring,
  });

  final List<String> artists;

  /// The station's songs, whose covers stand in for artists without a
  /// saved picture.
  final List<UnifiedLibraryItem> items;
  final double size;

  /// The ring's color for a circle whose center is [y] down the square,
  /// from 0 to 1.
  final Color Function(double y) ring;

  /// A song of [artist], else one of the station's.
  UnifiedLibraryItem? _songOf(String artist, int index) {
    final key = normalizeLookupText(artist);
    for (final item in items) {
      if (normalizeLookupText(item.artistName) == key) return item;
    }
    return items.isEmpty ? null : items[index % items.length];
  }

  @override
  Widget build(BuildContext context) {
    final ringWidth = (size * 0.012).clamp(1.5, 4.0);
    return SizedBox.square(
      dimension: size,
      child: Stack(
        children: [
          for (final (index, artist) in artists.take(3).indexed)
            if (_radioCircles[index] case (final x, final y, final share))
              PositionedDirectional(
                start: size * (x - share / 2),
                top: size * (y - share / 2),
                child: _ArtistCircle(
                  artist: artist,
                  song: _songOf(artist, index),
                  diameter: size * share,
                  ring: ring(y),
                  ringWidth: ringWidth,
                ),
              ),
        ],
      ),
    );
  }
}

/// One artist: their saved picture, or the cover of a song of theirs.
class _ArtistCircle extends ConsumerWidget {
  const _ArtistCircle({
    required this.artist,
    required this.song,
    required this.diameter,
    required this.ring,
    required this.ringWidth,
  });

  final String artist;
  final UnifiedLibraryItem? song;
  final double diameter;
  final Color ring;
  final double ringWidth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final inner = diameter - 2 * ringWidth;
    final song = this.song;
    Widget cover(BuildContext context) => song == null
        ? ColoredBox(
            color: colorScheme.surfaceContainerHighest,
            child: Center(
              child: AppIcon.adaptive(
                Icons.person,
                size: inner / 3,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          )
        : LibraryItemArtwork(item: song, size: inner, iconSize: inner / 3);
    final picture = ref.watch(libraryArtistPictureProvider(artist)).value?.uri;
    final cacheWidth = (inner * MediaQuery.devicePixelRatioOf(context)).round();
    return Container(
      key: ValueKey('radio-artist-$artist'),
      width: diameter,
      height: diameter,
      padding: EdgeInsets.all(ringWidth),
      decoration: BoxDecoration(color: ring, shape: BoxShape.circle),
      child: ClipOval(
        child: SizedBox.square(
          dimension: inner,
          child: picture == null
              ? cover(context)
              : LocalOrNetworkCoverImage(
                  url: picture,
                  width: inner,
                  height: inner,
                  localCacheWidth: cacheWidth,
                  networkCacheWidth: cacheWidth,
                  placeholder: cover,
                ),
        ),
      ),
    );
  }
}

/// A station's cover on Material shelves: its artists' circles on a field
/// running from the primary container down to the tertiary one.
class LibraryRadioCover extends StatelessWidget {
  const LibraryRadioCover({
    super.key,
    required this.artists,
    required this.items,
    required this.size,
  });

  final List<String> artists;
  final List<UnifiedLibraryItem> items;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final top = colorScheme.primaryContainer;
    final bottom = colorScheme.tertiaryContainer;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [top, bottom],
        ),
      ),
      child: LibraryRadioCircles(
        artists: artists,
        items: items,
        size: size,
        ring: (y) => Color.lerp(top, bottom, y)!,
      ),
    );
  }
}
