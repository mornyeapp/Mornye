import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/home_pin.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/collection_track_sort_provider.dart';
import 'package:mornye/providers/library_artist_songs_provider.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/library_song_reads.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/widgets/collection_hero/collection_collage.dart';
import 'package:mornye/widgets/collection_queue_actions.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/hover_play_button.dart';
import 'package:mornye/widgets/desktop/library_track_menu.dart';
import 'package:mornye/widgets/home_pin_action.dart';
import 'package:mornye/widgets/library_mix_cover.dart';
import 'package:mornye/widgets/playlist_cover.dart';
import 'package:mornye/widgets/track_collection_quick_actions.dart';
import 'package:mornye/widgets/tv/tv_art.dart';

/// A song as a row of a collection shows it.
class TvSong {
  const TvSong({
    required this.title,
    required this.artist,
    required this.album,
    required this.seconds,
    required this.playback,
    required this.onMenu,
  });

  final String title;
  final String artist;
  final String album;
  final int seconds;
  final ProviderListenable<MediaPlaybackUi> playback;

  /// The song's menu; [onPlay] is what OK on the row does.
  final void Function(
    BuildContext context,
    WidgetRef ref,
    Offset position,
    VoidCallback onPlay,
  )
  onMenu;

  static TvSong library(UnifiedLibraryItem song) => TvSong(
    title: song.trackName,
    artist: song.artistName,
    album: song.albumName,
    seconds: song.historyItem?.duration ?? song.localItem?.duration ?? 0,
    playback: mediaItemPlaybackUiProvider((id: song.id, path: song.filePath)),
    onMenu: (context, ref, position, onPlay) =>
        showLibrarySongMenu(context, ref, song, position, onPlay: onPlay),
  );

  static TvSong track(Track track) => TvSong(
    title: track.name,
    artist: track.artistName,
    album: track.albumName,
    seconds: track.duration,
    playback: catalogTrackPlaybackUiProvider(catalogTrackKey(track)),
    onMenu: (context, ref, position, _) =>
        TrackCollectionQuickActions.showTrackOptionsSheet(
          context,
          ref,
          track,
          position: position,
        ),
  );
}

/// What the page of a collection says beside its songs.
typedef TvCollectionHead = ({
  String title,
  String subtitle,
  String? year,
  String? cover,
  Widget Function(BuildContext context, double size) art,
});

/// Songs the television shows as one page: an album, a playlist, a mix or an
/// artist's songs.
sealed class TvCollection {
  const TvCollection();

  /// An artist's round picture.
  bool get round => false;

  TvCollectionHead head(BuildContext context, WidgetRef ref);

  /// Reads what [songs] needs and nothing else asks for.
  Future<void> prepare(WidgetRef ref) async {}

  /// The songs, or null while they are read.
  List<TvSong>? songs(WidgetRef ref);

  /// Plays from the song [from], or from the first.
  Future<void> play(
    BuildContext context,
    WidgetRef ref, {
    int from = 0,
    bool shuffle = false,
  });

  /// What More holds.
  List<List<ContextMenuAction>> more(BuildContext context, WidgetRef ref);
}

/// An album of the Library, from downloads, scanned folders or both.
class TvAlbumCollection extends TvCollection {
  const TvAlbumCollection(this.album);

  final LibraryBrowseEntry album;

  @override
  TvCollectionHead head(BuildContext context, WidgetRef ref) => (
    title: album.name.isEmpty ? context.l10n.unknownTitle : album.name,
    subtitle: album.artist,
    year: album.year?.toString(),
    cover: tvEntryCover(album),
    art: (_, size) => TvEntryArt(album, size: size),
  );

  @override
  List<TvSong>? songs(WidgetRef ref) =>
      _librarySongs(ref.watch(libraryAlbumSongsProvider(album.key)));

  @override
  Future<void> play(
    BuildContext context,
    WidgetRef ref, {
    int from = 0,
    bool shuffle = false,
  }) => playMixedAlbum(ref, album.key, shuffle: shuffle, from: from);

  @override
  List<List<ContextMenuAction>> more(BuildContext context, WidgetRef ref) => [
    _libraryQueueActions(
      context,
      ref,
      () => ref.read(libraryAlbumSongsProvider(album.key).future),
    ),
    [
      homePinMenuAction(
        context,
        ref,
        homePinOfBrowseEntry(album, HomePinKind.album),
      ),
    ],
  ];
}

/// An artist's songs in the Library.
class TvArtistCollection extends TvCollection {
  const TvArtistCollection(this.artist);

  /// The artist [name], from a place that knows no more of them.
  TvArtistCollection.named(String name)
    : artist = LibraryBrowseEntry(
        source: '',
        key: name,
        name: name,
        artist: name,
        cover: null,
        samplePath: '',
        trackCount: 0,
      );

  final LibraryBrowseEntry artist;

  @override
  bool get round => true;

  @override
  TvCollectionHead head(BuildContext context, WidgetRef ref) => (
    title: artist.name,
    subtitle: '',
    year: null,
    cover: tvEntryCover(artist),
    art: (_, size) =>
        TvEntryArt(artist, size: size, icon: Icons.person_outline),
  );

  @override
  List<TvSong>? songs(WidgetRef ref) =>
      _librarySongs(ref.watch(libraryArtistSongsProvider(artist.name)));

  @override
  Future<void> play(
    BuildContext context,
    WidgetRef ref, {
    int from = 0,
    bool shuffle = false,
  }) async => playTvSongs(
    ref,
    await ref.read(libraryArtistSongsProvider(artist.name).future),
    from: from,
    shuffle: shuffle,
  );

  @override
  List<List<ContextMenuAction>> more(BuildContext context, WidgetRef ref) => [
    _libraryQueueActions(
      context,
      ref,
      () => ref.read(libraryArtistSongsProvider(artist.name).future),
    ),
    [
      homePinMenuAction(
        context,
        ref,
        homePinOfBrowseEntry(artist, HomePinKind.artist),
      ),
    ],
  ];
}

/// A playlist, or Loved without an [id].
class TvPlaylistCollection extends TvCollection {
  const TvPlaylistCollection(String this.id);
  const TvPlaylistCollection.loved() : id = null;

  final String? id;

  UserPlaylistCollection? _playlist(WidgetRef ref) => id == null
      ? null
      : ref.watch(
          libraryCollectionsProvider.select((s) => s.playlistById(id!)),
        );

  @override
  TvCollectionHead head(BuildContext context, WidgetRef ref) {
    if (id == null) {
      final first = ref.watch(
        libraryCollectionsProvider.select((s) => s.loved.firstOrNull?.track),
      );
      final cover = first == null ? null : watchTrackCover(ref, first);
      return (
        title: context.l10n.collectionLoved,
        subtitle: '',
        year: null,
        cover: cover,
        art: (_, size) => TvArt(cover, size: size, icon: Icons.favorite),
      );
    }
    final playlist = _playlist(ref);
    return (
      title: playlist?.name ?? '',
      subtitle: '',
      year: null,
      cover: playlist == null ? null : watchPlaylistCover(ref, playlist),
      art: (_, size) => playlist == null
          ? TvArtIcon(Icons.queue_music, size: size)
          : PlaylistCover(playlist: playlist, size: size),
    );
  }

  @override
  Future<void> prepare(WidgetRef ref) async {
    if (id case final id?) {
      await ref
          .read(libraryCollectionsProvider.notifier)
          .ensurePlaylistLoaded(id);
    }
  }

  @override
  List<TvSong>? songs(WidgetRef ref) {
    final List<CollectionTrackEntry> entries;
    if (id == null) {
      final (loaded, loved) = ref.watch(
        libraryCollectionsProvider.select((s) => (s.isLoaded, s.loved)),
      );
      if (!loaded) return null;
      entries = loved;
    } else {
      final playlist = _playlist(ref);
      if (playlist == null) return const [];
      if (!playlist.tracksLoaded) return null;
      entries = playlist.tracks;
    }
    final sort = ref.watch(
      collectionTrackSortsProvider.select(
        (sorts) => sorts[id == null ? 'loved' : playlistTrackSortKey(id!)],
      ),
    );
    return [
      for (final entry in sortCollectionEntries(
        entries,
        sort ?? CollectionTrackSort.custom,
      ))
        TvSong.track(entry.track),
    ];
  }

  @override
  Future<void> play(
    BuildContext context,
    WidgetRef ref, {
    int from = 0,
    bool shuffle = false,
  }) async {
    final tracks = await savedPlaylistTracks(ref, id);
    if (tracks.isEmpty) return;
    await playSavedPlaylist(
      ref,
      id,
      shuffle: shuffle,
      from: tracks[math.min(from, tracks.length - 1)],
    );
  }

  @override
  List<List<ContextMenuAction>> more(BuildContext context, WidgetRef ref) {
    final playlist = id == null
        ? null
        : ref.read(libraryCollectionsProvider).playlistById(id!);
    return [
      trackListQueueActions(context, ref, () => savedPlaylistTracks(ref, id)),
      [
        homePinMenuAction(
          context,
          ref,
          playlist == null
              ? HomePin.loved
              : HomePin.playlist(
                  id: playlist.id,
                  name: playlist.name,
                  cover: playlist.firstSongCover,
                ),
        ),
      ],
    ];
  }
}

/// One of the day's mixes, which Home plays.
class TvMixCollection extends TvCollection {
  const TvMixCollection({
    required this.items,
    required this.title,
    required this.subtitle,
    required this.onPlay,
  });

  final List<UnifiedLibraryItem> items;
  final String title;
  final String subtitle;
  final Future<void> Function(
    BuildContext context, {
    required int from,
    required bool shuffle,
  })
  onPlay;

  @override
  TvCollectionHead head(BuildContext context, WidgetRef ref) => (
    title: title,
    subtitle: subtitle,
    year: null,
    cover: tvSongCover(items.first),
    art: (_, size) => LibraryMixCover(items: items, size: size),
  );

  @override
  List<TvSong>? songs(WidgetRef ref) => [
    for (final item in items) TvSong.library(item),
  ];

  @override
  Future<void> play(
    BuildContext context,
    WidgetRef ref, {
    int from = 0,
    bool shuffle = false,
  }) => onPlay(context, from: from, shuffle: shuffle);

  @override
  List<List<ContextMenuAction>> more(BuildContext context, WidgetRef ref) => [
    _libraryQueueActions(context, ref, () async => items),
  ];
}

List<TvSong>? _librarySongs(AsyncValue<List<UnifiedLibraryItem>> songs) =>
    switch (songs.value) {
      final songs? => [for (final song in songs) TvSong.library(song)],
      null when songs.hasError => const [],
      null => null,
    };

List<ContextMenuAction> _libraryQueueActions(
  BuildContext context,
  WidgetRef ref,
  Future<List<UnifiedLibraryItem>> Function() load,
) => listQueueActions(context, ref, () async {
  final songs = _withFile(await load());
  return (media: [...songs.map(playableFromLibrary)], skipped: 0);
});

List<UnifiedLibraryItem> _withFile(List<UnifiedLibraryItem> songs) => [
  for (final song in songs)
    if (song.filePath.trim().isNotEmpty) song,
];

/// Plays Library [songs] from the one at [from].
Future<void> playTvSongs(
  WidgetRef ref,
  List<UnifiedLibraryItem> songs, {
  int from = 0,
  bool shuffle = false,
}) async {
  final playable = _withFile(songs);
  if (playable.isEmpty) return;
  final start = shuffle
      ? math.Random().nextInt(playable.length)
      : math.max(0, playable.indexOf(songs[from]));
  final controller = ref.read(musicPlayerControllerProvider);
  await ref
      .read(playbackProvider.notifier)
      .playMappedQueue(playable, playableFromLibrary, startIndex: start);
  if (shuffle) await controller.setShuffle(true);
}
