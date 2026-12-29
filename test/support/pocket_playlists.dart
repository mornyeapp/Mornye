import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/playlist_sources_provider.dart';
import 'package:mornye/services/playlist_sources.dart';

Track pocketSong(int index) => Track(
  id: 'song-$index',
  name: 'Song $index',
  artistName: 'Artist ${index % 4}',
  albumName: 'Album ${index % 5}',
  duration: 200,
);

/// A playlist holding [songs], the last one added [age] days ago.
UserPlaylistCollection pocketPlaylist(
  String name,
  List<Track> songs, {
  int age = 0,
}) {
  final last = DateTime(2026, 6, 1).subtract(Duration(days: age));
  return UserPlaylistCollection(
    id: name,
    name: name,
    createdAt: DateTime(2026),
    updatedAt: last,
    tracks: [
      for (final (index, song) in songs.indexed)
        CollectionTrackEntry(
          key: trackCollectionKey(song),
          track: song,
          addedAt: last.subtract(Duration(minutes: songs.length - index)),
        ),
    ],
  );
}

/// Folders and a playlist file kept in memory.
class PocketSources implements PlaylistSources {
  PocketSources(this.library, {this.file});

  /// Folder paths and the songs in them.
  final Map<String, List<Track>> library;

  /// What the file dialog answers with, by the picked file's name.
  ({String name, List<Track> songs})? file;

  @override
  Future<List<LibraryFolder>> folders() async => [
    for (final MapEntry(:key, :value) in library.entries)
      LibraryFolder(
        name: key.split('/').last,
        path: key,
        ids: [for (final song in value) song.id],
      ),
  ];

  @override
  Future<List<Track>> tracksOf(LibraryFolder folder) async => [
    for (final song in library[folder.path]!)
      if (folder.ids.contains(song.id)) song,
  ];

  @override
  Future<({String name, List<PlaylistImportEntry> entries})?>
  pickFile() async => switch (file) {
    null => null,
    (:final name, :final songs) => (
      name: name,
      entries: [for (final song in songs) PlaylistImportEntry(song)],
    ),
  };

  @override
  Future<({List<Track> tracks, int matched})> match(
    List<PlaylistImportEntry> entries,
  ) async => (
    tracks: [for (final entry in entries) entry.track],
    matched: entries.length,
  );
}

/// Playlists kept in memory, for the sheets that write to them.
class PocketPlaylists extends LibraryCollectionsNotifier {
  PocketPlaylists(this._first);

  final List<UserPlaylistCollection> _first;

  Object? _writeFailure;
  final names = <String>[];

  /// Fail writes until the test clears the error.
  void setWriteFailure(Object? error) => _writeFailure = error;

  @override
  LibraryCollectionsState build() =>
      LibraryCollectionsState(playlists: _first, isLoaded: true);

  List<String> songsOf(String id) => [
    for (final entry
        in state.playlistById(id)?.tracks ?? const <CollectionTrackEntry>[])
      entry.track.name,
  ];

  void _put(UserPlaylistCollection playlist) {
    state = state.copyWith(
      playlists: [
        for (final other in state.playlists)
          other.id == playlist.id ? playlist : other,
      ],
    );
    ref.invalidate(playlistPocketSongsProvider);
  }

  Future<void> _write() async {
    await null;
    if (_writeFailure case final failure?) throw failure;
  }

  @override
  Future<String> createPlaylist(String name) async {
    names.add(name);
    await _write();
    state = state.copyWith(
      playlists: [pocketPlaylist(name, const []), ...state.playlists],
    );
    return name;
  }

  @override
  Future<int> linkPlaylistFolder(
    String id,
    LibraryFolder folder,
    List<Track> tracks,
  ) async => (await addTracksToPlaylist(id, tracks)).addedCount;

  @override
  Future<PlaylistAddBatchResult> addTracksToPlaylist(
    String playlistId,
    Iterable<Track> tracks, {
    bool preserveOccurrences = false,
  }) async {
    await _write();
    final playlist = state.playlistById(playlistId)!;
    final added = [
      for (final track in tracks)
        if (!playlist.containsTrackKey(trackCollectionKey(track)))
          CollectionTrackEntry(
            key: trackCollectionKey(track),
            track: track,
            addedAt: DateTime(2026, 7),
          ),
    ];
    _put(
      playlist.copyWith(
        tracks: [...playlist.tracks, ...added],
        trackKeys: {
          for (final entry in [...playlist.tracks, ...added]) entry.key,
        },
      ),
    );
    return PlaylistAddBatchResult(
      addedCount: added.length,
      alreadyInPlaylistCount: tracks.length - added.length,
    );
  }

  @override
  Future<TakenPlaylistTracks> takeTracksOutOfPlaylist(
    String playlistId,
    Iterable<String> trackKeys, {
    bool everyPosition = false,
  }) async {
    await _write();
    final playlist = state.playlistById(playlistId)!;
    final keys = trackKeys.toSet();
    final (gone, left) = (
      [
        for (final entry in playlist.tracks)
          if (keys.contains(entry.key)) entry,
      ],
      [
        for (final entry in playlist.tracks)
          if (!keys.contains(entry.key)) entry,
      ],
    );
    _put(
      playlist.copyWith(
        tracks: left,
        trackKeys: {for (final entry in left) entry.key},
      ),
    );
    return TakenPlaylistTracks(
      count: gone.length,
      entries: gone,
      order: [for (final entry in playlist.tracks) entry.key],
    );
  }

  @override
  Future<int> putTracksBackInPlaylist(
    String playlistId,
    TakenPlaylistTracks taken,
  ) async {
    await _write();
    final playlist = state.playlistById(playlistId)!;
    final all = {
      for (final entry in [...playlist.tracks, ...taken.entries])
        entry.key: entry,
    };
    _put(
      playlist.copyWith(
        tracks: [for (final key in taken.order) ?all[key]],
        trackKeys: all.keys.toSet(),
      ),
    );
    return taken.entries.length;
  }
}

/// [playlists] behind every provider the pockets read. [cover] gives the
/// picture of a song, none by default.
List<Override> pocketOverrides(
  PocketPlaylists playlists, {
  String? Function(Track song)? cover,
}) => [
  libraryCollectionsProvider.overrideWith(() => playlists),
  libraryPlaylistPickerSummariesProvider.overrideWith((ref, request) async {
    return [
      for (final playlist in ref.read(libraryCollectionsProvider).playlists)
        PlaylistPickerSummary(
          id: playlist.id,
          name: playlist.name,
          trackCount: playlist.tracks.length,
          containsAllRequestedTracks:
              request.trackKeys.isNotEmpty &&
              request.trackKeys.every(playlist.containsTrackKey),
          heldTrackCount: request.trackKeys
              .where(playlist.containsTrackKey)
              .length,
          createdAt: playlist.createdAt,
        ),
    ];
  }),
  playlistPocketSongsProvider.overrideWith((ref) async {
    return {
      for (final playlist in ref.read(libraryCollectionsProvider).playlists)
        if (playlist.tracks.isNotEmpty)
          playlist.id: PlaylistPocketSongs(
            newest: [
              for (final entry in playlist.tracks.reversed.take(3)) entry.track,
            ],
            lastAdded: playlist.tracks.last.addedAt,
          ),
    };
  }),
  localLibraryCoverProvider.overrideWith((ref, request) async => request.cover),
  playlistCoverProvider.overrideWith((ref, request) async {
    final song = ref
        .read(libraryCollectionsProvider)
        .playlistById(request.id)
        ?.tracks
        .firstOrNull
        ?.track;
    return song == null ? null : (cover?.call(song) ?? song.coverUrl);
  }),
];
