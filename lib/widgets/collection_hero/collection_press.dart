import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/artist_picture_provider.dart';
import 'package:mornye/providers/collection_track_sort_provider.dart';
import 'package:mornye/providers/library_artist_songs_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/library_genres_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/services/cover_cache_manager.dart';
import 'package:mornye/theme/player_artwork_theme.dart';
import 'package:mornye/utils/cover_art_utils.dart';
import 'package:mornye/utils/image_cache_utils.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/collection_hero/collection_collage.dart';
import 'package:mornye/widgets/collection_hero/collection_hero.dart';
import 'package:mornye/widgets/collection_hero/cover_collage.dart';
import 'package:mornye/widgets/library_mix_cover.dart';

/// A tile that opens a page with several covers. A finger that rests on it
/// starts what the page does first: its songs, the covers of its header at
/// their size there, then its colours.
class CollectionPress extends StatelessWidget {
  const CollectionPress._(
    this._opens, {
    super.key,
    this.enabled = true,
    required this.child,
  });

  /// A Library artist's page.
  CollectionPress.artist(String artist, {Key? key, required Widget child})
    : this._(_Artist(artist), key: key, child: child);

  /// The page of the genre with [genre] as its key.
  CollectionPress.genre(String genre, {Key? key, required Widget child})
    : this._(_Genre(genre), key: key, child: child);

  CollectionPress.mix(
    List<UnifiedLibraryItem> songs, {
    Key? key,
    required Widget child,
  }) : this._(_Mix(songs), key: key, child: child);

  CollectionPress.playlist(
    String id, {
    Key? key,
    bool enabled = true,
    required Widget child,
  }) : this._(_Playlist(id), key: key, enabled: enabled, child: child);

  const CollectionPress.loved({Key? key, required Widget child})
    : this._(const _Playlist.loved(), key: key, child: child);

  const CollectionPress.wishlist({Key? key, required Widget child})
    : this._(const _Playlist.wishlist(), key: key, child: child);

  final _Opens _opens;

  /// Off where a tap opens nothing, as while tiles are picked.
  final bool enabled;
  final Widget child;

  @override
  Widget build(BuildContext context) => RestedPress(
    subject: _opens,
    enabled: enabled,
    onRest: (context, touch) => _start(context, touch).ignore(),
    child: child,
  );

  Future<void> _start(BuildContext context, RestedTouch touch) async {
    final ahead = _Ahead(
      ProviderScope.containerOf(context, listen: false),
      // The size of the page, not of a pane of this one.
      Navigator.of(context).context,
      touch,
    );
    final (:covers, :colours) = await _opens.header(ahead);
    final readable = await ahead.isHere(colours);
    if (touch.isOver || !context.mounted) return;
    final brightness = Theme.of(context).brightness;
    decodeCoversAhead(context, covers, () {
      if (readable && !touch.isOver) {
        PlayerArtworkTheme.warm(colours, brightness);
      }
    });
  }
}

/// The pictures a page's header opens with, and the cover its colours are of.
typedef _Header = ({List<ImageProvider> covers, String? colours});

const _Header _nothing = (covers: [], colours: null);

/// What one press reads for its page.
class _Ahead {
  _Ahead(this.container, this.page, this.touch);

  final ProviderContainer container;
  final BuildContext page;
  final RestedTouch touch;

  bool get isOver => touch.isOver || !page.mounted;

  /// Reads [provider] and keeps its answer for the page.
  Future<T> keep<T>(FutureProvider<T> provider) {
    touch.hold(container.listen(provider, (_, _) {}).close);
    return container.read(provider.future);
  }

  /// The side of the header's picture; null where the page keeps it small.
  double? side(HeroPictureKind kind) =>
      isOver ? null : CollectionHero.sideOnPage(page, kind);

  /// The decode width of a cover shown across [side].
  int widthOf(double side) =>
      (side * MediaQuery.devicePixelRatioOf(page)).round();

  /// Whether [source] is on this device: a press downloads nothing.
  Future<bool> isHere(String? source) async =>
      !isOver &&
      (!isHttpCoverUrl(source) ||
          await CoverCacheManager.stored(source!) != null);

  Future<ImageProvider?> picture(String? source, int cacheWidth) async =>
      await isHere(source)
      ? coverImageProvider(source, cacheWidth: cacheWidth)
      : null;

  int get headerWidth => detailHeaderCoverCacheWidth(page);
}

/// The page a tile opens. Equal for the same page, so a rebuilt tile keeps
/// its press.
sealed class _Opens {
  const _Opens();

  Future<_Header> header(_Ahead ahead);
}

/// Pages of Library songs, as `LibraryMixScreen` sets their header.
sealed class _Songs extends _Opens {
  const _Songs();

  static String? _coverOf(UnifiedLibraryItem song) {
    final cover = (song.localCoverPath ?? song.coverUrl)?.trim();
    return cover == null || cover.isEmpty ? null : cover;
  }

  /// The cover of [songs]: four quarters or a single one.
  static Future<_Header> mixCover(
    _Ahead ahead,
    List<UnifiedLibraryItem> songs,
    HeroPictureKind kind,
  ) async {
    if (ahead.isOver) return _nothing;
    final side = ahead.side(kind);
    final tiles = side == null
        ? const <UnifiedLibraryItem>[]
        : LibraryMixCover.tilesOf(songs);
    final pictures = await covers(
      ahead,
      tiles,
      side != null && tiles.length > 1 ? side / 2 : side,
    );
    if (ahead.isOver) return _nothing;
    return (
      covers: pictures,
      colours: songs.map(_coverOf).nonNulls.firstOrNull,
    );
  }

  static Future<List<ImageProvider>> covers(
    _Ahead ahead,
    List<UnifiedLibraryItem> songs,
    double? side,
  ) async {
    if (side == null || ahead.isOver) return const [];
    final width = ahead.widthOf(side);
    return [
      ...(await Future.wait([
        for (final song in songs)
          LibraryItemArtwork.sourceOf(
            song,
            width,
          ).then((source) => ahead.picture(source, width)),
      ])).nonNulls,
    ];
  }

  /// A mix's or a genre's collage, else its one cover.
  static Future<_Header> collage(
    _Ahead ahead,
    List<UnifiedLibraryItem> songs,
  ) async {
    // The songs can arrive after a scroll has taken the touch back.
    if (ahead.isOver) return _nothing;
    final side = ahead.side(HeroPictureKind.collage);
    final picks = collagePicks(
      songs,
      album: collageItemKey,
      hasCover: (song) => _coverOf(song) != null,
    );
    if (side == null || picks.length < CoverCollage.fewest) {
      return mixCover(ahead, songs, HeroPictureKind.cover);
    }
    final playing = ahead.container.read(currentMediaItemProvider.exists)
        ? ahead.container.read(currentMediaItemProvider).value
        : null;
    final lead = playing == null
        ? null
        : songs
              .where(
                (song) => mediaItemPlaysRow(playing, (
                  id: song.localItem?.id ?? song.historyItem?.id ?? song.id,
                  path: song.filePath,
                )),
              )
              .firstOrNull;
    final pictures = await covers(
      ahead,
      leading(picks, lead, collageItemKey),
      CoverCollage.coverSide(side),
    );
    if (ahead.isOver) return _nothing;
    return (
      covers: pictures,
      colours:
          (lead == null ? null : _coverOf(lead)) ??
          songs.map(_coverOf).nonNulls.firstOrNull,
    );
  }

  /// The covers a collage of [picks] shows with [lead] in the large place.
  static List<T> leading<T>(
    List<T> picks,
    T? lead,
    String Function(T song) album,
  ) => lead == null
      ? picks
      : [
          lead,
          for (final pick in picks)
            if (album(pick) != album(lead)) pick,
        ].take(CoverCollage.most).toList();
}

class _Mix extends _Songs {
  const _Mix(this.songs);

  final List<UnifiedLibraryItem> songs;

  @override
  Future<_Header> header(_Ahead ahead) => _Songs.collage(ahead, songs);

  @override
  bool operator ==(Object other) =>
      other is _Mix && identical(other.songs, songs);

  @override
  int get hashCode => identityHashCode(songs);
}

class _Genre extends _Songs {
  const _Genre(this.genre);

  final String genre;

  @override
  Future<_Header> header(_Ahead ahead) async =>
      _Songs.collage(ahead, await ahead.keep(libraryGenreSongsProvider(genre)));

  @override
  bool operator ==(Object other) => other is _Genre && other.genre == genre;

  @override
  int get hashCode => genre.hashCode;
}

class _Artist extends _Songs {
  const _Artist(this.artist);

  final String artist;

  @override
  Future<_Header> header(_Ahead ahead) async {
    // The page needs its songs with a portrait too.
    final songs = ahead.keep(libraryArtistSongsProvider(artist));
    songs.ignore();
    final portrait = await ahead.keep(libraryArtistPictureProvider(artist));
    if (ahead.isOver) return _nothing;
    if (portrait == null) {
      return _Songs.mixCover(ahead, await songs, HeroPictureKind.portrait);
    }
    final large = ahead.side(HeroPictureKind.portrait) != null;
    return (
      covers: [
        if (large) ?await ahead.picture(portrait.uri, ahead.headerWidth),
      ],
      colours: portrait.uri,
    );
  }

  @override
  bool operator ==(Object other) => other is _Artist && other.artist == artist;

  @override
  int get hashCode => artist.hashCode;
}

/// A playlist, Loved or the wishlist, as `LibraryTracksFolderScreen` sets
/// their header.
class _Playlist extends _Opens {
  const _Playlist(String this.id) : _sort = null;
  const _Playlist.loved() : id = null, _sort = 'loved';
  const _Playlist.wishlist() : id = null, _sort = 'wishlist';

  final String? id;
  final String? _sort;

  @override
  Future<_Header> header(_Ahead ahead) async {
    final List<CollectionTrackEntry> entries;
    if (id case final id?) {
      await ahead.container
          .read(libraryCollectionsProvider.notifier)
          .ensurePlaylistLoaded(id);
      if (ahead.isOver) return _nothing;
      final playlist = ahead.container
          .read(libraryCollectionsProvider)
          .playlistById(id);
      if (playlist == null) return _nothing;
      if (playlist.coverImagePath case final chosen? when chosen.isNotEmpty) {
        return _single(ahead, chosen);
      }
      entries = playlist.tracks;
    } else {
      final state = ahead.container.read(libraryCollectionsProvider);
      entries = _sort == 'loved' ? state.loved : state.wishlist;
    }
    final sort =
        ahead.container.read(collectionTrackSortsProvider)[_sort ??
            playlistTrackSortKey(id!)] ??
        CollectionTrackSort.custom;
    final tracks = [
      for (final entry in sortCollectionEntries(entries, sort)) entry.track,
    ];
    if (tracks.isEmpty) return _nothing;
    final picks = collagePicks(
      tracks,
      album: collageTrackKey,
      hasCover: (track) => track.coverUrl?.trim().isNotEmpty ?? false,
    );
    final side = ahead.side(HeroPictureKind.collage);
    if (side == null || picks.length < CoverCollage.fewest) {
      if (_sort == 'loved') return _nothing;
      final first = LocalLibraryCoverRequest.of(tracks.first).cover;
      final cover = collectionCoverIsPortable(first)
          ? first
          : await ahead.keep(
              localLibraryFirstCoverProvider(
                LocalLibraryCoverBatchRequest(
                  tracks.map(LocalLibraryCoverRequest.of),
                ),
              ),
            );
      if (ahead.isOver) return _nothing;
      return _single(ahead, cover);
    }
    final identity = ahead.container.read(currentTrackIdentityProvider.exists)
        ? ahead.container.read(currentTrackIdentityProvider).value
        : null;
    final lead = identity == null
        ? null
        : tracks
              .where((track) => identity.matches(catalogTrackKey(track)))
              .firstOrNull;
    final sources = await Future.wait([
      for (final track in _Songs.leading(picks, lead, collageTrackKey))
        _coverHere(ahead, track),
    ]);
    if (ahead.isOver) return _nothing;
    final width = ahead.widthOf(CoverCollage.coverSide(side));
    return (
      covers: [
        ...(await Future.wait([
          for (final source in sources) ahead.picture(source, width),
        ])).nonNulls,
      ],
      colours: sources.first,
    );
  }

  /// One cover across the header.
  Future<_Header> _single(_Ahead ahead, String? cover) async => (
    covers: [
      if (ahead.side(HeroPictureKind.cover) != null)
        ?await ahead.picture(
          isHttpCoverUrl(cover) ? highResCoverUrl(cover) ?? cover : cover,
          ahead.headerWidth,
        ),
    ],
    colours: cover,
  );

  /// As [watchTrackCover] finds it.
  Future<String?> _coverHere(_Ahead ahead, Track track) async {
    final request = LocalLibraryCoverRequest.of(track);
    return collectionCoverIsPortable(request.cover)
        ? request.cover
        : ahead.keep(localLibraryCoverProvider(request));
  }

  @override
  bool operator ==(Object other) =>
      other is _Playlist && other.id == id && other._sort == _sort;

  @override
  int get hashCode => Object.hash(id, _sort);
}
