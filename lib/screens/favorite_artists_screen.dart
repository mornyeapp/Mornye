import 'package:cached_network_image/cached_network_image.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/screens/artist_screen.dart';
import 'package:mornye/screens/weekly_releases_screen.dart';
import 'package:mornye/services/cover_cache_manager.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/cover_art_utils.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_shape.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/desktop/artist_album_sections.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/detail_header.dart';
import 'package:mornye/widgets/desktop/track_table.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/loaded_sliver_fade_in.dart' show fadeLoadedState;
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/shelf_tile_ink.dart';
import 'package:mornye/widgets/sliver_layout_info_builder.dart';
import 'package:mornye/widgets/track_card.dart';

class FavoriteArtistsScreen extends ConsumerWidget {
  const FavoriteArtistsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final artists = ref.watch(
      libraryCollectionsProvider.select((state) => state.favoriteArtists),
    );
    // The subtitle names the extension, not its id.
    final extensionNames = {
      for (final extension in ref.watch(
        extensionProvider.select((state) => state.extensions),
      ))
        extension.id: extension.displayName,
    };
    final colorScheme = Theme.of(context).colorScheme;
    final mornye = context.isMornye;
    String? providerName(CollectionArtistEntry artist) =>
        artist.providerId == null || artist.providerId!.isEmpty
        ? null
        : extensionNames[artist.providerId] ?? artist.providerId!;

    if (mornye && isDesktopPlatform) {
      return Scaffold(
        body: CustomScrollView(
          slivers: [
            AppSliverHeader.page(title: context.l10n.collectionFavoriteArtists),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: _desktopGridInset + wideListInset(context),
                ),
                child: _DesktopReleasesLink(
                  onTap: () => Navigator.of(context).push(
                    slidePageRoute<void>(page: const WeeklyReleasesScreen()),
                  ),
                ),
              ),
            ),
            if (artists.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _DesktopEmpty(
                  title: context.l10n.collectionFavoriteArtistsEmptyTitle,
                  message: context.l10n.collectionFavoriteArtistsEmptySubtitle,
                ),
              )
            else
              _DesktopArtistGrid(
                artists: artists,
                providerName: providerName,
                onOpen: (artist) => _openArtist(context, artist),
                onRemove: (artist) => _removeArtist(context, ref, artist),
              ),
            const SliverToBoxAdapter(
              child: SizedBox(height: desktopDetailBottomInset),
            ),
          ],
        ),
      );
    }

    if (materialPhoneLayout(context)) {
      return _phonePage(context, ref, artists, providerName);
    }

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          AppSliverHeader.page(title: context.l10n.collectionFavoriteArtists),
          SliverToBoxAdapter(
            child: SettingsGroup(
              children: [
                SettingsItem(
                  icon: Icons.new_releases_outlined,
                  showIconInMornye: true,
                  title: context.l10n.weeklyReleases,
                  subtitle: context.l10n.weeklyReleasesDescription,
                  showDivider: false,
                  onTap: () => Navigator.of(context).push(
                    slidePageRoute<void>(page: const WeeklyReleasesScreen()),
                  ),
                ),
              ],
            ),
          ),
          // The empty state fades in over the last artist taken out.
          ...fadeLoadedState(
            context,
            loading: artists.isNotEmpty,
            key: const ValueKey('favorite-artists-state'),
            [
              if (artists.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: EmptyState(
                    icon: Icons.favorite,
                    title: context.l10n.collectionFavoriteArtistsEmptyTitle,
                    message:
                        context.l10n.collectionFavoriteArtistsEmptySubtitle,
                  ),
                )
              else
                SliverPadding(
                  padding: EdgeInsets.symmetric(
                    horizontal: wideListInset(context) + (mornye ? 0 : 16),
                  ),
                  sliver: SliverList.separated(
                    itemCount: artists.length,
                    separatorBuilder: (_, _) => mornye
                        ? const Divider(height: 1)
                        : const SizedBox(height: 2),
                    itemBuilder: (context, index) {
                      final artist = artists[index];
                      final tile = ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 4,
                        ),
                        leading: _ArtistThumbnail(artist: artist),
                        title: Text(
                          artist.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle:
                            artist.providerId == null ||
                                artist.providerId!.isEmpty
                            ? null
                            : Text(
                                extensionNames[artist.providerId] ??
                                    artist.providerId!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                        trailing: AppIconButton(
                          tooltip: context.l10n.artistOptionRemoveFromFavorites,
                          icon: Icon(Icons.favorite, color: colorScheme.error),
                          onPressed: () => _removeArtist(context, ref, artist),
                        ),
                        onTap: () => _openArtist(context, artist),
                      );
                      if (mornye) return tile;
                      return Material(
                        color: settingsGroupColor(context),
                        clipBehavior: Clip.antiAlias,
                        borderRadius: connectedRowRadius(
                          context,
                          first: index == 0,
                          last: index == artists.length - 1,
                        ),
                        child: tile,
                      );
                    },
                  ),
                ),
            ],
          ),
          const NavBarSliverSpacer(),
        ],
      ),
    );
  }

  /// A Material phone: New releases as one short row, then the artists as
  /// a connected run of the Library's 52dp artist rows.
  Widget _phonePage(
    BuildContext context,
    WidgetRef ref,
    List<CollectionArtistEntry> artists,
    String? Function(CollectionArtistEntry artist) providerName,
  ) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = context.tokens;
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          AppSliverHeader.page(title: context.l10n.collectionFavoriteArtists),
          SliverToBoxAdapter(
            child: SettingsGroup(
              children: [
                SettingsItem(
                  icon: Icons.new_releases_outlined,
                  title: context.l10n.weeklyReleases,
                  showDivider: false,
                  onTap: () => Navigator.of(context).push(
                    slidePageRoute<void>(page: const WeeklyReleasesScreen()),
                  ),
                ),
              ],
            ),
          ),
          ...fadeLoadedState(
            context,
            loading: artists.isNotEmpty,
            key: const ValueKey('favorite-artists-state'),
            [
              if (artists.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: EmptyState(
                    icon: Icons.favorite,
                    title: context.l10n.collectionFavoriteArtistsEmptyTitle,
                    message:
                        context.l10n.collectionFavoriteArtistsEmptySubtitle,
                  ),
                )
              else
                SliverPadding(
                  padding: EdgeInsets.only(top: tokens.gapLg),
                  sliver: SliverList.builder(
                    itemCount: artists.length,
                    itemBuilder: (context, index) {
                      final artist = artists[index];
                      final provider = providerName(artist);
                      return TrackCardSegment.at(
                        key: ValueKey(artist.key),
                        index: index,
                        count: artists.length,
                        child: TrackCard(
                          style: TrackCardStyle.filled,
                          leading: _ArtistThumbnail(
                            artist: artist,
                            size: materialRowCoverSize,
                          ),
                          leadingWidth: materialRowCoverSize,
                          title: artist.name,
                          subtitle: provider == null
                              ? null
                              : Text(
                                  provider,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                          trailing: AppIconButton(
                            tooltip:
                                context.l10n.artistOptionRemoveFromFavorites,
                            icon: Icon(
                              Icons.favorite,
                              color: colorScheme.error,
                            ),
                            onPressed: () =>
                                _removeArtist(context, ref, artist),
                          ),
                          onTap: () => _openArtist(context, artist),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
          const NavBarSliverSpacer(),
        ],
      ),
    );
  }

  void _openArtist(BuildContext context, CollectionArtistEntry artist) {
    Navigator.of(context).push(
      slidePageRoute<void>(
        page: ArtistScreen(
          artistId: artist.artistId,
          artistName: artist.name,
          coverUrl: artist.imageUrl,
          extensionId:
              artist.providerId != null && artist.providerId!.isNotEmpty
              ? artist.providerId
              : null,
        ),
      ),
    );
  }

  Future<void> _removeArtist(
    BuildContext context,
    WidgetRef ref,
    CollectionArtistEntry artist,
  ) async {
    await ref
        .read(libraryCollectionsProvider.notifier)
        .removeFavoriteArtist(artist.key);
    if (!context.mounted) return;
    showAppSnackBar(
      context,
      content: Text(
        context.l10n.collectionRemovedFromFavoriteArtists(artist.name),
      ),
    );
  }
}

/// The grid's distance from the pane's edge on a computer, as the Library's
/// album grid.
const double _desktopGridInset = 33.5;

/// New Releases as a quiet row over the grid: 13 pt title, 11 pt gray note,
/// a gray chevron and a hairline, with no icon or fill.
class _DesktopReleasesLink extends StatelessWidget {
  const _DesktopReleasesLink({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      button: true,
      child: ShelfTileInk(
        onTap: onTap,
        borderRadius: BorderRadius.zero,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            border: Border(bottom: albumCompactSeparatorSide(scheme)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.l10n.weeklyReleases,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontSize: 13,
                        height: 16 / 13,
                        color: scheme.onSurface,
                      ),
                    ),
                    Text(
                      context.l10n.weeklyReleasesDescription,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: desktopArtistSmallStyle(theme),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Icon(
                CupertinoIcons.chevron_forward,
                size: 13,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A short centered gray line in place of the phone's illustration.
class _DesktopEmpty extends StatelessWidget {
  const _DesktopEmpty({required this.title, required this.message});

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyMedium?.copyWith(
      fontSize: 13,
      height: 18 / 13,
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              textAlign: TextAlign.center,
              style: style?.copyWith(fontWeight: FontWeight.w600),
            ),
            Text(message, textAlign: TextAlign.center, style: style),
          ],
        ),
      ),
    );
  }
}

/// The favorite artists as round photos in the Library album grid's
/// columns, each with its name and source under it. A right click, or the
/// star the pointer reveals, removes one.
class _DesktopArtistGrid extends StatelessWidget {
  const _DesktopArtistGrid({
    required this.artists,
    required this.providerName,
    required this.onOpen,
    required this.onRemove,
  });

  final List<CollectionArtistEntry> artists;
  final String? Function(CollectionArtistEntry artist) providerName;
  final ValueChanged<CollectionArtistEntry> onOpen;
  final ValueChanged<CollectionArtistEntry> onRemove;

  @override
  Widget build(BuildContext context) {
    final inset = wideListInset(context) + _desktopGridInset;
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(inset, 24, inset, 0),
      sliver: SliverLayoutInfoBuilder(
        select: (constraints) => constraints.crossAxisExtent,
        builder: (context, crossAxisExtent) {
          const spacing = 20.0;
          final columns = ((crossAxisExtent + spacing) / 221).floor().clamp(
            2,
            12,
          );
          final width = (crossAxisExtent - spacing * (columns - 1)) / columns;
          final textHeight = MediaQuery.textScalerOf(context).scale(16) * 2 + 9;
          return SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: spacing,
              mainAxisSpacing: 16,
              mainAxisExtent: width + textHeight,
            ),
            itemCount: artists.length,
            itemBuilder: (context, index) {
              final artist = artists[index];
              return _DesktopArtistTile(
                key: ValueKey(artist.key),
                artist: artist,
                provider: providerName(artist),
                onOpen: () => onOpen(artist),
                onRemove: () => onRemove(artist),
              );
            },
          );
        },
      ),
    );
  }
}

class _DesktopArtistTile extends StatefulWidget {
  const _DesktopArtistTile({
    super.key,
    required this.artist,
    required this.provider,
    required this.onOpen,
    required this.onRemove,
  });

  final CollectionArtistEntry artist;
  final String? provider;
  final VoidCallback onOpen;
  final VoidCallback onRemove;

  @override
  State<_DesktopArtistTile> createState() => _DesktopArtistTileState();
}

class _DesktopArtistTileState extends State<_DesktopArtistTile> {
  bool _hovered = false;

  void _showMenu(Offset position) => showContextMenu(
    context,
    position: position,
    groups: [
      [
        ContextMenuAction(
          icon: CupertinoIcons.star_slash,
          label: context.l10n.artistOptionRemoveFromFavorites,
          onSelected: widget.onRemove,
        ),
      ],
    ],
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // Dark grids set the name in white over a brighter gray, as the album
    // grid's captions.
    final dark = scheme.brightness == Brightness.dark;
    final removeLabel = context.l10n.artistOptionRemoveFromFavorites;
    return Semantics(
      button: true,
      customSemanticsActions: {
        CustomSemanticsAction(label: removeLabel): widget.onRemove,
      },
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: DesktopContextMenuRegion(
          onContextMenu: _showMenu,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onOpen,
            child: Column(
              children: [
                AspectRatio(
                  aspectRatio: 1,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      // The star sits on the photo's rim, 45 degrees down.
                      final rim = (constraints.maxWidth * 0.146 - 14).clamp(
                        0.0,
                        double.infinity,
                      );
                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          ClipOval(child: _DesktopArtistPhoto(widget.artist)),
                          if (_hovered)
                            PositionedDirectional(
                              end: rim,
                              bottom: rim,
                              child: _RemoveStar(
                                tooltip: removeLabel,
                                onPressed: widget.onRemove,
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  widget.artist.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    height: 16 / 13,
                    fontWeight: FontWeight.w500,
                    color: dark ? Colors.white : scheme.onSurface,
                  ),
                ),
                if (widget.provider case final provider?)
                  Text(
                    provider,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13,
                      height: 16 / 13,
                      color: dark
                          ? const Color(0xffa9a9a9)
                          : scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The filled star on a dark disc that removes the artist, shown under the
/// pointer.
class _RemoveStar extends StatelessWidget {
  const _RemoveStar({required this.tooltip, required this.onPressed});

  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: onPressed,
    icon: const Icon(CupertinoIcons.star_fill),
    style: IconButton.styleFrom(
      fixedSize: const Size.square(28),
      minimumSize: const Size.square(28),
      padding: EdgeInsets.zero,
      iconSize: 15,
      foregroundColor: Colors.white,
      backgroundColor: Colors.black.withValues(alpha: 0.45),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      splashFactory: NoSplash.splashFactory,
      overlayColor: Colors.transparent,
    ),
  );
}

class _DesktopArtistPhoto extends StatelessWidget {
  const _DesktopArtistPhoto(this.artist);

  final CollectionArtistEntry artist;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final placeholder = LayoutBuilder(
      builder: (context, constraints) => ColoredBox(
        color: Color.alphaBlend(
          scheme.onSurface.withValues(alpha: 0.06),
          scheme.surface,
        ),
        child: Center(
          child: AppIcon.adaptive(
            Icons.person,
            size: constraints.maxWidth * 0.36,
            color: scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
    final imageUrl = artist.imageUrl;
    if (imageUrl == null || imageUrl.isEmpty) return placeholder;
    return CachedNetworkImage(
      imageUrl: imageUrl,
      cacheKey: coverCacheKey(imageUrl, width: 440),
      fit: BoxFit.cover,
      memCacheWidth: 440,
      cacheManager: CoverCacheManager.instance,
      placeholder: (_, _) => placeholder,
      errorWidget: (_, _, _) => placeholder,
    );
  }
}

class _ArtistThumbnail extends StatelessWidget {
  final CollectionArtistEntry artist;

  /// The side: the phone row cover takes 52.
  final double size;

  const _ArtistThumbnail({required this.artist, this.size = 56});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final imageUrl = artist.imageUrl;
    final decoded = (size * 2).round();
    return AppShapeClip(
      kind: AppShapes.artist,
      child: imageUrl != null && imageUrl.isNotEmpty
          ? CachedNetworkImage(
              imageUrl: imageUrl,
              cacheKey: coverCacheKey(imageUrl, width: decoded),
              width: size,
              height: size,
              fit: BoxFit.cover,
              memCacheWidth: decoded,
              memCacheHeight: decoded,
              cacheManager: CoverCacheManager.instance,
              errorWidget: (_, _, _) => _placeholder(colorScheme),
            )
          : _placeholder(colorScheme),
    );
  }

  Widget _placeholder(ColorScheme colorScheme) {
    return Container(
      width: size,
      height: size,
      color: colorScheme.surfaceContainerHighest,
      child: AppIcon.adaptive(
        Icons.person,
        color: colorScheme.onSurfaceVariant,
      ),
    );
  }
}
