import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/album_related_provider.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/track_provider.dart' show ArtistAlbum;
import 'package:mornye/routes/card_entrance.dart';
import 'package:mornye/routes/mornye_zoom_route.dart';
import 'package:mornye/screens/downloaded_album_screen.dart';
import 'package:mornye/screens/extension_collection_screens.dart'
    show ExtensionAlbumScreen;
import 'package:mornye/screens/library_artist_screen.dart';
import 'package:mornye/screens/library_mix_screen.dart';
import 'package:mornye/screens/library_tracks_folder_screen.dart';
import 'package:mornye/screens/local_album_screen.dart';
import 'package:mornye/screens/mornye_library_screen.dart'
    show LibraryBrowseArtwork;
import 'package:mornye/screens/tv/tv_collection.dart';
import 'package:mornye/screens/tv/tv_collection_page.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/artist_utils.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/provider_resource_ids.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_snack_bar.dart'
    show showCannotOpenFileSnackBar;
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/collection_hero/collection_press.dart';
import 'package:mornye/widgets/cover_caption.dart';
import 'package:mornye/widgets/desktop/desktop_scroll_arrows.dart';
import 'package:mornye/widgets/desktop/hover_play_button.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/late_part.dart';
import 'package:mornye/widgets/playlist_cover.dart';
import 'package:mornye/widgets/track_card.dart' show connectedRunTitleInset;
import 'package:mornye/widgets/tv/tv_room.dart' show tvRoom;
import 'package:mornye/widgets/tv_navigation.dart';

/// "More by" shelf under a catalog album's songs: the artist's other albums
/// from the album's metadata provider, read only once the shelf is built
/// near the end of the page. Nothing shows while loading, on failure, or
/// without an artist ID to read.
class CatalogAlbumRelatedShelves extends ConsumerWidget {
  const CatalogAlbumRelatedShelves({
    super.key,
    required this.albumId,
    required this.albumName,
    required this.providerId,
    required this.artistId,
    required this.artistName,
    this.extensionId,
  });

  final String albumId;
  final String albumName;

  /// The provider the album page reads from.
  final String? providerId;

  /// The album's artist IDs, comma separated as providers send them.
  final String? artistId;
  final String? artistName;

  /// The album page's own extension, which the artist page link keeps.
  final String? extensionId;

  /// The first credited artist, as the header link opens it.
  ({String id, String name})? _artist() {
    final ids = (artistId ?? '')
        .split(',')
        .map((id) => id.trim())
        .toList(growable: false);
    final id = ids.firstOrNull ?? '';
    final lower = id.toLowerCase();
    if (id.isEmpty || lower == 'unknown' || lower.endsWith(':unknown')) {
      return null;
    }
    final names = splitArtistNames(
      artistName ?? '',
      creditedArtistCount: ids.length,
    );
    final name = names.firstOrNull?.trim() ?? '';
    return name.isEmpty ? null : (id: id, name: name);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = providerId?.trim() ?? '';
    final artist = _artist();
    if (provider.isEmpty || artist == null) return const _ShelvesSliver();
    // The artist page this header opens reads the same resource, so the
    // bridge's metadata cache serves both.
    final request = CatalogArtistAlbumsRequest(
      providerId: provider,
      artistId: extensionId != null
          ? artist.id
          : stripPrefixedResourceId(artist.id),
      albumId: albumId,
      albumName: albumName,
    );
    final source = catalogArtistAlbumsProvider(request);
    if (CardEntrance.openingOf(context) && !ref.read(source.exists)) {
      return const _ShelvesSliver();
    }
    final albums = ref
        .watch(source)
        .maybeWhen(data: (value) => value, orElse: () => const <ArtistAlbum>[]);
    if (albums.isEmpty) return const _ShelvesSliver();
    final l10n = context.l10n;
    return _ShelvesSliver(
      shelves: [
        _AlbumShelf(
          key: const ValueKey('album-more-by'),
          title: l10n.albumMoreByArtist(artist.name),
          showAllLabel: artist.name,
          onShowAll: () => navigateToArtist(
            context,
            artistName: artist.name,
            artistId: artist.id,
            extensionId: extensionId,
            askFirst: false,
          ),
          items: [
            for (final album in albums)
              _ShelfItem(
                id: album.id,
                title: album.name,
                subtitle: _catalogSubtitle(context, album),
                semanticLabel: l10n.a11yOpenAlbum(album.name),
                cover: (context, size) => _CatalogCover(album: album),
                onTap: () => _openCatalogAlbum(context, album, provider),
              ),
          ],
        ),
      ],
    );
  }

  static String? _catalogSubtitle(BuildContext context, ArtistAlbum album) {
    final date = album.releaseDate.trim();
    final year = date.length >= 4 && int.tryParse(date.substring(0, 4)) != null
        ? date.substring(0, 4)
        : null;
    final type = switch (album.albumType.toLowerCase()) {
      'single' => context.l10n.releaseTypeSingle,
      'ep' => context.l10n.releaseTypeEp,
      _ => null,
    };
    final parts = [?type, ?year];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  static void _openCatalogAlbum(
    BuildContext context,
    ArtistAlbum album,
    String fallbackProvider,
  ) {
    pushCardPage<void>(
      context,
      (_) => ExtensionAlbumScreen(
        extensionId: album.providerId ?? fallbackProvider,
        albumId: album.id,
        albumName: album.name,
        coverUrl: album.coverUrl,
        initialAlbumType: album.albumType,
        initialTotalTracks: album.totalTracks,
      ),
    );
  }
}

/// Shelves under a Library album's songs, all from this device: the
/// artist's other Library albums, the user's playlists holding the album's
/// songs, and other artists' albums in the album's genre. A shelf without
/// albums is left out.
class LibraryAlbumRelatedShelves extends ConsumerWidget {
  const LibraryAlbumRelatedShelves({
    super.key,
    required this.albumName,
    required this.artistName,
    required this.tracks,
    this.genres = const [],
  });

  final String albumName;

  /// The album artist, as the Library groups albums.
  final String artistName;

  /// The album's songs, as they are added to playlists.
  final List<Track> tracks;

  /// The genre tags of the album's songs; the most common one picks the
  /// genre shelf.
  final Iterable<String?> genres;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final artist = artistName.trim();
    // Keep existing matches visible during a zoom, without starting another
    // database query for a section that has nothing to show yet.
    final opening = CardEntrance.openingOf(context);
    final byArtist = artist.isEmpty
        ? null
        : libraryBrowseProvider(libraryArtistAlbumsRequest(artist));
    final moreBy = byArtist == null || (opening && !ref.read(byArtist.exists))
        ? const <LibraryBrowseEntry>[]
        : ref
              .watch(byArtist)
              .maybeWhen(
                data: (state) => otherLibraryAlbums(
                  state.entries,
                  albumName: albumName,
                  artist: artist,
                ),
                orElse: () => const <LibraryBrowseEntry>[],
              );
    final playlists = opening && !ref.read(libraryCollectionsProvider.exists)
        ? const <UserPlaylistCollection>[]
        : playlistsWithTracks(
            ref.watch(
              libraryCollectionsProvider.select((state) => state.playlists),
            ),
            {for (final track in tracks) trackCollectionKey(track)},
          );
    final genre = mostCommonGenre(genres) ?? '';
    final byGenre = genre.isEmpty
        ? null
        : libraryGenreAlbumsProvider(
            LibraryGenreAlbumsRequest(
              genre: genre,
              albumName: albumName,
              artist: artist,
            ),
          );
    final similar = byGenre == null || (opening && !ref.read(byGenre.exists))
        ? const <LibraryBrowseEntry>[]
        : ref
              .watch(byGenre)
              .maybeWhen(
                data: (value) => value,
                orElse: () => const <LibraryBrowseEntry>[],
              );
    return _ShelvesSliver(
      shelves: [
        if (moreBy.isEmpty)
          null
        else
          _AlbumShelf(
            key: const ValueKey('album-more-by'),
            title: l10n.albumMoreByArtist(artist),
            showAllLabel: artist,
            onShowAll: () => pushPage<void>(
              context,
              (_) => LibraryArtistScreen(artist: artist),
            ),
            items: [
              for (final album in moreBy)
                _libraryAlbumItem(context, album, subtitle: album.year),
            ],
          ),
        if (playlists.isEmpty)
          null
        else
          _AlbumShelf(
            key: const ValueKey('album-featured-on'),
            title: l10n.albumFeaturedOn,
            items: [
              for (final playlist in playlists)
                _ShelfItem(
                  id: playlist.id,
                  title: playlist.name,
                  subtitle: l10n.tracksCount(playlist.trackCount),
                  semanticLabel: playlist.name,
                  onPlay: (_, ref) => playSavedPlaylist(ref, playlist.id),
                  cover: (context, size) => CollectionPress.playlist(
                    playlist.id,
                    child: PlaylistCover(playlist: playlist, size: size),
                  ),
                  onTap: () => pushCardPage<void>(
                    context,
                    (_) => LibraryTracksFolderScreen(
                      mode: LibraryTracksFolderMode.playlist,
                      playlistId: playlist.id,
                    ),
                  ),
                ),
            ],
          ),
        if (similar.isEmpty)
          null
        else
          _AlbumShelf(
            key: const ValueKey('album-you-might-also-like'),
            title: l10n.albumYouMightAlsoLike,
            items: [
              for (final album in similar)
                _libraryAlbumItem(context, album, artist: true),
            ],
          ),
      ],
    );
  }

  static _ShelfItem _libraryAlbumItem(
    BuildContext context,
    LibraryBrowseEntry album, {
    int? subtitle,
    bool artist = false,
  }) => _ShelfItem(
    id: '${album.source}:${album.key}',
    title: album.name,
    subtitle: artist ? album.artist : subtitle?.toString(),
    semanticLabel: context.l10n.a11yOpenAlbum(album.name),
    cover: (context, size) => LibraryBrowseArtwork(
      entry: album,
      cacheWidth: _decodeWidth(context, size),
    ),
    onPlay: (context, ref) => playLibraryAlbum(context, ref, album),
    onTap: () => openLibraryAlbum(context, album),
  );
}

/// Plays a Library album from its first song.
Future<void> playLibraryAlbum(
  BuildContext context,
  WidgetRef ref,
  LibraryBrowseEntry album,
) async {
  try {
    await switch (album.source) {
      'mixed' => playMixedAlbum(ref, album.key),
      'local' => playLocalAlbum(ref, await _localTracks(album)),
      _ => playDownloadedAlbum(
        ref,
        albumName: album.name,
        artistName: album.artist,
      ),
    };
  } catch (error) {
    if (context.mounted) showCannotOpenFileSnackBar(context, error);
  }
}

Future<List<LocalLibraryItem>> _localTracks(LibraryBrowseEntry album) async => [
  for (final row
      in await LibraryDatabase.instance.getQueueLocalAlbumTracksByKey(
        album.key,
      ))
    LocalLibraryItem.fromJson(row),
];

/// Opens a Library album as the Library's album grid does.
Future<void> openLibraryAlbum(BuildContext context, LibraryBrowseEntry album) =>
    tvRoom(context)
    ? openTvCollection(context, TvAlbumCollection(album)).popped
    : pushCardPage<void>(context, (_) => libraryAlbumPage(album));

/// Also used by Go to Album, which opens in the player's preferred navigator.
Widget libraryAlbumPage(LibraryBrowseEntry album) => switch (album.source) {
  'mixed' => LibraryMixScreen.album(album: album),
  'local' => LocalAlbumScreen(
    albumName: album.name,
    artistName: album.artist,
    coverPath: album.cover,
    loadTracks: () => _localTracks(album),
  ),
  _ => DownloadedAlbumScreen(
    albumName: album.name,
    artistName: album.artist,
    coverUrl: album.cover,
    sampleFile: album.samplePath,
  ),
};

int _decodeWidth(BuildContext context, double size) {
  final pixels = (size * MediaQuery.devicePixelRatioOf(context)).round();
  return ((pixels + 63) ~/ 64) * 64;
}

class _ShelfItem {
  const _ShelfItem({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.semanticLabel,
    required this.cover,
    required this.onTap,
    this.onPlay,
  });

  /// Plays it from the button on a computer's cover, null without one.
  final Future<void> Function(BuildContext context, WidgetRef ref)? onPlay;

  final String id;
  final String title;
  final String? subtitle;
  final String semanticLabel;
  final Widget Function(BuildContext context, double size) cover;
  final VoidCallback onTap;
}

/// Each shelf opens in its own place once its albums are known.
class _ShelvesSliver extends StatelessWidget {
  const _ShelvesSliver({this.shelves = const [null]});

  final List<Widget?> shelves;

  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LatePart(
          child: shelves.every((shelf) => shelf == null)
              ? null
              : const SizedBox(height: 8),
        ),
        for (final shelf in shelves) LatePart(child: shelf),
      ],
    ),
  );
}

/// Cover geometry of the shelves: the artist page's album rows in Material,
/// Home's shelf covers in Mornye.
({double cover, double gap, double radius}) _geometry(BuildContext context) {
  // A Material phone shelf card: 148 dp covers, radius 16, 12 dp apart.
  if (!context.isMornye && !isDesktopPlatform) {
    return (cover: 148.0, gap: 12.0, radius: 16.0);
  }
  if (!context.isMornye) {
    return (
      cover: artistAlbumTileSize(context),
      gap: 12,
      radius: context.tokens.radiusThumb,
    );
  }
  // Measured on the reference app's album page: 204pt covers 20pt apart,
  // as on its Home.
  if (isDesktopPlatform) return (cover: 204.0, gap: 20.0, radius: 10);
  return (cover: 160.0, gap: 16.0, radius: 10);
}

double _lineHeight(BuildContext context, TextStyle? style) =>
    MediaQuery.textScalerOf(context).scale(style?.fontSize ?? 14) *
    (style?.height ?? 1.35);

/// A Mornye computer sets the caption's lines on their own 15pt pitch.
double _subtitleGap(BuildContext context) =>
    context.isMornye && isDesktopPlatform ? 0 : 2;

class _AlbumShelf extends StatelessWidget {
  const _AlbumShelf({
    super.key,
    required this.title,
    required this.items,
    this.onShowAll,
    this.showAllLabel,
  });

  final String title;
  final List<_ShelfItem> items;

  /// Opens the page the shelf is part of, such as the artist's.
  final VoidCallback? onShowAll;
  final String? showAllLabel;

  @override
  Widget build(BuildContext context) {
    final inset = wideListInset(context);
    final mornye = context.isMornye;
    // Headings line up with the footer and the suggestions heading; Mornye
    // covers with the heading, Material covers with the song cards' edge.
    final edge =
        inset +
        (mornye ? connectedRunTitleInset : PageColumn.marginOf(context));
    final geometry = _geometry(context);
    final styles = _CaptionStyles.of(context);
    final hasSubtitle = items.any((item) => item.subtitle != null);
    final height =
        geometry.cover +
        coverCaptionGap(context) +
        2 * _lineHeight(context, styles.title) +
        (hasSubtitle
            ? _subtitleGap(context) + _lineHeight(context, styles.subtitle)
            : 0) +
        4;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          // The heading stands over the first cover.
          padding: EdgeInsetsDirectional.fromSTEB(
            edge,
            24,
            mornye ? edge : edge - 8,
            mornye ? 8 : 4,
          ),
          child: _ShelfHeading(
            title: title,
            onShowAll: onShowAll,
            showAllLabel: showAllLabel ?? title,
          ),
        ),
        SizedBox(
          height: height,
          child: DesktopScrollArrows(
            builder: (context, controller) => ListView.separated(
              controller: controller,
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: edge),
              itemCount: items.length,
              separatorBuilder: (_, _) => SizedBox(width: geometry.gap),
              itemBuilder: (context, index) => _ShelfCard(
                key: ValueKey(items[index].id),
                item: items[index],
                size: geometry.cover,
                radius: BorderRadius.circular(geometry.radius),
                styles: styles,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _CaptionStyles {
  const _CaptionStyles(this.title, this.subtitle);

  /// The artist page's album captions in Material, Home's in Mornye.
  factory _CaptionStyles.of(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final mornye = context.isMornye;
    return _CaptionStyles(
      coverCaptionStyle(
        context,
        (mornye ? theme.textTheme.labelLarge : theme.textTheme.bodyMedium)
            ?.copyWith(
              color: colors.onSurface,
              // Small regular type under a cover in Mornye, as on Home.
              fontSize: mornye ? 13 : null,
              fontWeight: mornye
                  ? FontWeight.w400
                  : isDesktopPlatform
                  ? FontWeight.w500
                  : FontWeight.w600,
            ),
      ),
      coverCaptionStyle(
        context,
        theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
      ),
    );
  }

  final TextStyle? title;
  final TextStyle? subtitle;
}

/// The shelf's title in the page's section heading style. A link to the
/// page it belongs to is the Show all button in Material and a chevron
/// after the title in Mornye.
class _ShelfHeading extends StatelessWidget {
  const _ShelfHeading({
    required this.title,
    required this.onShowAll,
    required this.showAllLabel,
  });

  final String title;
  final VoidCallback? onShowAll;
  final String showAllLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final l10n = context.l10n;
    // A computer sets the heading as Home's, as the reference app does.
    final desktop = context.isMornye && isDesktopPlatform;
    final heading = Text(
      title,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: desktop
          ? theme.textTheme.titleMedium?.copyWith(
              color: colors.onSurface,
              fontSize: 15,
              fontWeight: FontWeight.w600,
            )
          : theme.textTheme.titleLarge?.copyWith(
              color: colors.onSurface,
              fontWeight: FontWeight.bold,
            ),
    );
    final onShowAll = this.onShowAll;
    // A Material phone links with a chevron after the title, as Mornye does.
    final materialPhone = !context.isMornye && !isDesktopPlatform;
    if (onShowAll == null) {
      return Semantics(header: true, child: heading);
    }
    if (!context.isMornye && !materialPhone) {
      return Row(
        children: [
          Expanded(child: Semantics(header: true, child: heading)),
          ExpressiveButton(
            text: true,
            onPressed: onShowAll,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            child: Text(
              l10n.searchShowAll,
              semanticsLabel: l10n.searchShowAllCategory(showAllLabel),
            ),
          ),
        ],
      );
    }
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Semantics(
        button: true,
        header: true,
        label: title,
        onTap: onShowAll,
        excludeSemantics: true,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: TvTapTarget(
            behavior: HitTestBehavior.opaque,
            onTap: onShowAll,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: materialPhone ? 48 : 44),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: desktop
                    ? 1
                    : materialPhone
                    ? 2
                    : 4,
                children: [
                  Flexible(child: heading),
                  Icon(
                    materialPhone
                        ? Icons.chevron_right_rounded
                        : mornyeArrowForward,
                    size: desktop
                        ? 16
                        : materialPhone
                        ? 24
                        : 17,
                    color: colors.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ShelfCard extends StatelessWidget {
  const _ShelfCard({
    super.key,
    required this.item,
    required this.size,
    required this.radius,
    required this.styles,
  });

  final _ShelfItem item;
  final double size;
  final BorderRadius radius;
  final _CaptionStyles styles;

  @override
  Widget build(BuildContext context) {
    final subtitle = item.subtitle;
    final body = SizedBox(
      width: size,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox.square(
            dimension: size,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ClipRRect(
                  borderRadius: radius,
                  child: item.cover(context, size),
                ),
                if (item.onPlay case final play? when isDesktopPlatform)
                  Consumer(
                    builder: (context, ref, _) => DesktopCoverHover(
                      borderRadius: radius,
                      playTooltip: context.l10n.tooltipPlay,
                      onPlay: () => play(context, ref),
                    ),
                  )
                else
                  DesktopCoverHover(borderRadius: radius),
              ],
            ),
          ),
          SizedBox(height: coverCaptionGap(context)),
          Flexible(
            child: Text(
              item.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: styles.title,
            ),
          ),
          if (subtitle != null) ...[
            SizedBox(height: _subtitleGap(context)),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: styles.subtitle,
            ),
          ],
        ],
      ),
    );
    return MornyeZoomSource(
      radius: radius.topLeft.x,
      child: Semantics(
        button: true,
        label: item.semanticLabel,
        excludeSemantics: true,
        child: context.isMornye
            ? MouseRegion(
                cursor: SystemMouseCursors.click,
                child: TvTapTarget(
                  behavior: HitTestBehavior.opaque,
                  onTap: item.onTap,
                  child: body,
                ),
              )
            // A phone's card gives under a press, as Home's shelf tiles do.
            : PhonePressable(
                builder: (context, pressed) => InkWell(
                  onTap: item.onTap,
                  onHighlightChanged: pressed,
                  borderRadius: radius,
                  child: body,
                ),
              ),
      ),
    );
  }
}

class _CatalogCover extends StatelessWidget {
  const _CatalogCover({required this.album});

  final ArtistAlbum album;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final fallback = ColoredBox(
      color: colors.surfaceContainerHighest,
      child: Center(
        child: AppIcon.adaptive(
          Icons.album,
          size: 40,
          color: colors.onSurfaceVariant,
        ),
      ),
    );
    final url = album.coverUrl;
    if (url == null || url.isEmpty) return fallback;
    return LayoutBuilder(
      builder: (context, constraints) => CachedCoverImage(
        imageUrl: url,
        fit: BoxFit.cover,
        memCacheWidth: _decodeWidth(context, constraints.maxWidth),
        placeholder: (context, _) => ShimmerLoading(
          child: ColoredBox(color: colors.surfaceContainerHighest),
        ),
        errorWidget: (context, _, _) => fallback,
      ),
    );
  }
}
