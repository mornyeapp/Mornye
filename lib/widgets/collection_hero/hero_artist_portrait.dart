import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/providers/artist_picture_provider.dart';
import 'package:mornye/utils/artist_utils.dart';
import 'package:mornye/widgets/app_shape.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/late_part.dart';

/// The artist's portrait beside their name under a wide cover. It takes no
/// room while no picture of them is known.
class HeroArtistPortrait extends ConsumerWidget {
  const HeroArtistPortrait({super.key, required this.artist})
    : _online = false,
      artistId = null,
      extensionId = null;

  /// The artist of an online page. It shows a picture already saved and
  /// never searches for one by name, and opens the artist at [extensionId].
  const HeroArtistPortrait.online({
    super.key,
    required this.artist,
    this.artistId,
    this.extensionId,
  }) : _online = true;

  static const size = 44.0;

  /// The credit, whose first artist it shows.
  final String artist;
  final String? artistId;
  final String? extensionId;
  final bool _online;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = primaryArtistName(artist);
    final picture = name.isEmpty
        ? null
        : _online
        ? ref.watch(savedArtistPictureProvider(name)).value
        : ref.watch(libraryArtistPictureProvider(name)).value?.uri;
    return LatePart(
      child: picture == null ? null : _portrait(context, name, picture),
    );
  }

  Widget _portrait(BuildContext context, String name, String picture) {
    final width = (size * MediaQuery.devicePixelRatioOf(context)).round();
    // The id names the whole credit.
    final id = name == artist.trim() ? artistId : null;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 12),
      child: GestureDetector(
        // The name beside it opens the same page and is read out.
        excludeFromSemantics: true,
        onTap: () => navigateToArtist(
          context,
          artistName: name,
          artistId: id,
          extensionId: extensionId,
        ),
        child: SizedBox.square(
          dimension: size,
          child: AppShapeClip(
            kind: AppShapes.artist,
            child: LocalOrNetworkCoverImage(
              url: picture,
              localCacheWidth: width,
              networkCacheWidth: width,
              placeholder: (context) => ColoredBox(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
