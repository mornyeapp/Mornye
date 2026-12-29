import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/utils/isrc_utils.dart';
import 'package:mornye/utils/library_artist_name.dart';

enum LibraryTracksFolderMode { wishlist, loved, playlist }

/// Shared identity for catalog, downloaded, and local playlist entries.
String libraryTrackCollectionKey({
  required String id,
  String? source,
  String? isrc,
}) {
  final trimmedIsrc = isrc?.trim();
  if (trimmedIsrc != null && trimmedIsrc.isNotEmpty) {
    return 'isrc:${trimmedIsrc.toUpperCase()}';
  }
  final trimmedSource = source?.trim();
  return '${trimmedSource?.isNotEmpty == true ? trimmedSource : 'builtin'}:$id';
}

String trackCollectionKey(Track track) => libraryTrackCollectionKey(
  id: track.id,
  source: track.source,
  isrc: track.isrc,
);

/// Stable entry keys preserve repeated positions when importing a playlist.
/// The first occurrence keeps the existing membership key, so re-importing
/// fills missing occurrences without appending the entire playlist again.
Iterable<String> playlistImportKeys(Iterable<Track> tracks) sync* {
  final occurrences = <String, int>{};
  for (final track in tracks) {
    final key = trackCollectionKey(track);
    final count = occurrences.update(
      key,
      (value) => value + 1,
      ifAbsent: () => 1,
    );
    yield count == 1 ? key : 'occurrence:$count:$key';
  }
}

final _occurrencePrefix = RegExp(r'^occurrence:\d+:');

/// The key of the song behind a playlist entry's [key], whichever of its
/// repeated positions the entry is.
String playlistEntrySongKey(String key) =>
    key.replaceFirst(_occurrencePrefix, '');

String collectionArtistId(String value) {
  final colonIndex = value.indexOf(':');
  if (colonIndex <= 0 || colonIndex == value.length - 1) {
    return value.trim();
  }
  return value.substring(colonIndex + 1).trim();
}

String artistCollectionKey({
  required String artistId,
  required String? providerId,
}) {
  final trimmedArtistId = artistId.trim();
  final trimmedProviderId = providerId?.trim();
  final source = trimmedProviderId != null && trimmedProviderId.isNotEmpty
      ? trimmedProviderId.toLowerCase()
      : (trimmedArtistId.contains(':')
            ? trimmedArtistId.split(':').first.toLowerCase()
            : 'builtin');
  return '$source:${collectionArtistId(trimmedArtistId)}';
}

class CollectionTrackEntry {
  final String key;
  final Track track;
  final DateTime addedAt;

  const CollectionTrackEntry({
    required this.key,
    required this.track,
    required this.addedAt,
  });

  Map<String, dynamic> toJson() => {
    'key': key,
    'track': track.toJson(),
    'addedAt': addedAt.toIso8601String(),
  };
}

/// What a song is called, or null without a title or an artist. The Library
/// tables keep the same words as `match_key` and the normalized album.
String? _songName(Track track) {
  String words(String value) => value.trim().toLowerCase();
  final title = words(track.name), artist = words(track.artistName);
  if (title.isEmpty || artist.isEmpty) return null;
  return '$title|$artist|${words(track.albumName)}';
}

/// Finds loved songs whose key is another one now: the file was moved or
/// tagged since, or the song was loved in a catalog and plays from a file.
class _LovedSongs {
  _LovedSongs(List<CollectionTrackEntry> loved) {
    for (final entry in loved) {
      final isrc = normalizeIsrc(entry.track.isrc);
      if (isrc.isNotEmpty) (_byIsrc[isrc] ??= []).add(entry);
      if (_songName(entry.track) case final name?) {
        (_byName[name] ??= []).add(entry);
      }
    }
  }

  // Built once for each list of loved songs, when a key alone finds none.
  static final _built = Expando<_LovedSongs>('LibraryCollectionsState.loved');
  static _LovedSongs of(List<CollectionTrackEntry> loved) =>
      _built[loved] ??= _LovedSongs(loved);

  final _byIsrc = <String, List<CollectionTrackEntry>>{};
  final _byName = <String, List<CollectionTrackEntry>>{};

  Iterable<CollectionTrackEntry> find(Track track) sync* {
    final isrc = normalizeIsrc(track.isrc);
    if (isrc.isNotEmpty) yield* _byIsrc[isrc] ?? const [];
    final name = _songName(track);
    if (name == null) return;
    for (final entry in _byName[name] ?? const <CollectionTrackEntry>[]) {
      // Two ISRCs tell recordings apart before their names do.
      final settled =
          isrc.isNotEmpty && normalizeIsrc(entry.track.isrc).isNotEmpty;
      if (!settled && _sameRecording(entry.track, track)) yield entry;
    }
  }

  /// Whether two songs of one name can be the same one: an album may repeat
  /// a title.
  static bool _sameRecording(Track one, Track two) {
    bool differ(int? a, int? b) =>
        (a ?? 0) > 0 && (b ?? 0) > 0 && (a! - b!) != 0;
    return !differ(one.trackNumber, two.trackNumber) &&
        !differ(one.discNumber, two.discNumber) &&
        (one.duration <= 0 ||
            two.duration <= 0 ||
            (one.duration - two.duration).abs() <= 5);
  }
}

class CollectionArtistEntry {
  final String key;
  final String artistId;
  final String? providerId;
  final String name;
  final String? imageUrl;
  final DateTime addedAt;

  const CollectionArtistEntry({
    required this.key,
    required this.artistId,
    required this.providerId,
    required this.name,
    this.imageUrl,
    required this.addedAt,
  });

  /// The id of a favorite known by its name alone, as a Library artist is.
  static String idByName(String name) =>
      libraryArtistKey(name).replaceAll(':', ' ');

  /// Whether no catalog stands behind this favorite, only its name.
  bool get byName => providerId == null && artistId == idByName(name);

  Map<String, dynamic> toJson() => {
    'key': key,
    'artistId': artistId,
    'providerId': providerId,
    'name': name,
    'imageUrl': imageUrl,
    'addedAt': addedAt.toIso8601String(),
  };

  factory CollectionArtistEntry.fromJson(Map<String, dynamic> json) {
    final artistId = json['artistId'] as String;
    final providerId = json['providerId'] as String?;
    final addedAtRaw = json['addedAt'] as String?;
    return CollectionArtistEntry(
      key:
          json['key'] as String? ??
          artistCollectionKey(artistId: artistId, providerId: providerId),
      artistId: artistId,
      providerId: providerId,
      name: json['name'] as String? ?? '',
      imageUrl: json['imageUrl'] as String?,
      addedAt: DateTime.tryParse(addedAtRaw ?? '') ?? DateTime.now(),
    );
  }
}

class UserPlaylistCollection {
  final String id;
  final String name;
  final String? coverImagePath;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<CollectionTrackEntry> tracks;
  final String? previewCover;
  final bool tracksLoaded;
  final Set<String> _trackKeys;

  UserPlaylistCollection({
    required this.id,
    required this.name,
    this.coverImagePath,
    required this.createdAt,
    required this.updatedAt,
    required this.tracks,
    this.previewCover,
    this.tracksLoaded = true,
    Set<String>? trackKeys,
  }) : _trackKeys = trackKeys ?? tracks.map((entry) => entry.key).toSet();

  UserPlaylistCollection copyWith({
    String? id,
    String? name,
    String? Function()? coverImagePath,
    DateTime? createdAt,
    DateTime? updatedAt,
    List<CollectionTrackEntry>? tracks,
    String? previewCover,
    bool? tracksLoaded,
    Set<String>? trackKeys,
    bool keepTrackKeys = false,
  }) {
    final nextTracks = tracks ?? this.tracks;
    final keepTrackIndex = keepTrackKeys || identical(nextTracks, this.tracks);
    return UserPlaylistCollection(
      id: id ?? this.id,
      name: name ?? this.name,
      coverImagePath: coverImagePath != null
          ? coverImagePath()
          : this.coverImagePath,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      tracks: nextTracks,
      previewCover: previewCover ?? this.previewCover,
      tracksLoaded:
          tracksLoaded ??
          (identical(nextTracks, this.tracks) ? this.tracksLoaded : true),
      trackKeys: trackKeys ?? (keepTrackIndex ? _trackKeys : null),
    );
  }

  bool containsTrackKey(String trackKey) {
    return _trackKeys.contains(trackKey);
  }

  bool sharesMembershipIndexWith(UserPlaylistCollection other) =>
      identical(_trackKeys, other._trackKeys);

  /// Publishes tracks and their index built by the hydration worker. When it
  /// verified unchanged membership, keep the original index so the enclosing
  /// collections state need not rescan every other playlist's tracks.
  UserPlaylistCollection withHydratedTracks({
    required List<CollectionTrackEntry> tracks,
    required Set<String> trackKeys,
    required bool membershipUnchanged,
  }) => UserPlaylistCollection(
    id: id,
    name: name,
    coverImagePath: coverImagePath,
    createdAt: createdAt,
    updatedAt: updatedAt,
    tracks: tracks,
    previewCover: previewCover,
    tracksLoaded: true,
    trackKeys: membershipUnchanged ? _trackKeys : trackKeys,
  );

  Set<String> get trackKeys => UnmodifiableSetView(_trackKeys);
  int get trackCount => _trackKeys.length;

  /// The stored cover of the first song, the same before and after the
  /// songs are loaded. Null when that song has none.
  String? get firstSongCover =>
      tracksLoaded ? tracks.firstOrNull?.track.coverUrl : previewCover;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    if (coverImagePath != null) 'coverImagePath': coverImagePath,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
    'tracks': tracks.map((e) => e.toJson()).toList(),
  };
}

/// A bounded database projection shared directly with playlist picker UI.
class PlaylistPickerSummary {
  final String id;
  final String name;
  final String? coverImagePath;
  final String? previewCover;
  final int trackCount;
  final bool containsAllRequestedTracks;

  /// How many of the requested songs it holds.
  final int heldTrackCount;
  final DateTime? createdAt;

  const PlaylistPickerSummary({
    required this.id,
    required this.name,
    this.coverImagePath,
    this.previewCover,
    required this.trackCount,
    required this.containsAllRequestedTracks,
    this.heldTrackCount = 0,
    this.createdAt,
  });
}

/// What a playlist drawn as a pocket shows over its front.
class PlaylistPocketSongs {
  const PlaylistPocketSongs({required this.newest, this.lastAdded});

  /// The songs added last, the newest first.
  final List<Track> newest;
  final DateTime? lastAdded;
}

/// Songs taken out of a playlist, with what puts them back in their places.
class TakenPlaylistTracks {
  const TakenPlaylistTracks({
    required this.count,
    this.entries = const [],
    this.order = const [],
  });

  static const none = TakenPlaylistTracks(count: 0);

  final int count;
  final List<CollectionTrackEntry> entries;

  /// The keys of the whole playlist as it was.
  final List<String> order;
}

class PlaylistPickerSummaryRequest {
  final List<String> trackKeys;

  PlaylistPickerSummaryRequest._(this.trackKeys);

  factory PlaylistPickerSummaryRequest.fromTracks(
    Iterable<Track> tracks, {
    bool preserveOccurrences = false,
  }) {
    final keys =
        (preserveOccurrences
                ? playlistImportKeys(tracks)
                : tracks.map(trackCollectionKey))
            .where((key) => key.trim().isNotEmpty)
            .toSet()
            .toList(growable: false)
          ..sort();
    return PlaylistPickerSummaryRequest._(List.unmodifiable(keys));
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlaylistPickerSummaryRequest &&
          listEquals(trackKeys, other.trackKeys);

  @override
  int get hashCode => Object.hashAll(trackKeys);
}

class LibraryCollectionsState {
  final List<CollectionTrackEntry> wishlist;
  final List<CollectionTrackEntry> loved;
  final List<UserPlaylistCollection> playlists;
  final List<CollectionArtistEntry> favoriteArtists;
  final bool isLoaded;
  final Set<String> _wishlistKeys;
  final Set<String> _lovedKeys;
  final Set<String> _favoriteArtistKeys;
  final Map<String, UserPlaylistCollection> _playlistsById;
  final Set<String> _allPlaylistTrackKeys;

  LibraryCollectionsState({
    this.wishlist = const [],
    this.loved = const [],
    this.playlists = const [],
    this.favoriteArtists = const [],
    this.isLoaded = false,
    Set<String>? wishlistKeys,
    Set<String>? lovedKeys,
    Set<String>? favoriteArtistKeys,
    Map<String, UserPlaylistCollection>? playlistsById,
    Set<String>? allPlaylistTrackKeys,
  }) : _wishlistKeys =
           wishlistKeys ?? wishlist.map((entry) => entry.key).toSet(),
       _lovedKeys = lovedKeys ?? loved.map((entry) => entry.key).toSet(),
       _favoriteArtistKeys =
           favoriteArtistKeys ??
           favoriteArtists.map((entry) => entry.key).toSet(),
       _playlistsById =
           playlistsById ??
           Map.fromEntries(
             playlists.map((playlist) => MapEntry(playlist.id, playlist)),
           ),
       _allPlaylistTrackKeys =
           allPlaylistTrackKeys ?? _buildPlaylistTrackKeys(playlists);

  int get wishlistCount => wishlist.length;
  int get lovedCount => loved.length;
  int get playlistCount => playlists.length;
  int get favoriteArtistCount => favoriteArtists.length;

  bool isInWishlist(Track track) {
    final key = trackCollectionKey(track);
    return _wishlistKeys.contains(key);
  }

  bool isLoved(Track track) =>
      _lovedKeys.isNotEmpty &&
      (_lovedKeys.contains(trackCollectionKey(track)) ||
          _LovedSongs.of(loved).find(track).isNotEmpty);

  /// Every key [track] is loved under; none while it is not loved.
  Set<String> lovedKeysOf(Track track) {
    if (_lovedKeys.isEmpty) return const {};
    final key = trackCollectionKey(track);
    return {
      if (_lovedKeys.contains(key)) key,
      for (final entry in _LovedSongs.of(loved).find(track)) entry.key,
    };
  }

  /// The keys and names of the loved songs, for the Library's order by star.
  /// `untagged:` names a song without an ISRC, `tagged:` one that has its own.
  Set<String> get lovedSortKeys {
    final keys = {..._lovedKeys};
    for (final entry in loved) {
      final isrc = normalizeIsrc(entry.track.isrc);
      if (isrc.isNotEmpty) keys.add('isrc:$isrc');
      if (_songName(entry.track) case final name?) {
        keys.add('untagged:$name');
        if (isrc.isEmpty) keys.add('tagged:$name');
      }
    }
    return keys;
  }

  bool containsWishlistKey(String trackKey) {
    return _wishlistKeys.contains(trackKey);
  }

  bool containsLovedKey(String trackKey) {
    return _lovedKeys.contains(trackKey);
  }

  bool isFavoriteArtist({
    required String artistId,
    required String? providerId,
  }) {
    final key = artistCollectionKey(artistId: artistId, providerId: providerId);
    return _favoriteArtistKeys.contains(key);
  }

  bool containsFavoriteArtistKey(String artistKey) {
    return _favoriteArtistKeys.contains(artistKey);
  }

  /// Every favorite of the artist called [name], whichever catalog it is of.
  Iterable<CollectionArtistEntry> favoriteArtistsNamed(String name) {
    final key = libraryArtistKey(name);
    return favoriteArtists.where(
      (entry) => libraryArtistKey(entry.name) == key,
    );
  }

  /// The favorite of [name] that its name alone stands for.
  CollectionArtistEntry? favoriteArtistByName(String name) =>
      favoriteArtistsNamed(name).where((entry) => entry.byName).firstOrNull;

  UserPlaylistCollection? playlistById(String playlistId) {
    return _playlistsById[playlistId];
  }

  bool isTrackInAnyPlaylist(String trackKey) {
    return _allPlaylistTrackKeys.contains(trackKey);
  }

  bool get hasPlaylistTracks => _allPlaylistTrackKeys.isNotEmpty;

  LibraryCollectionsState copyWith({
    List<CollectionTrackEntry>? wishlist,
    List<CollectionTrackEntry>? loved,
    List<UserPlaylistCollection>? playlists,
    List<CollectionArtistEntry>? favoriteArtists,
    bool? isLoaded,
    Set<String>? wishlistKeys,
    Set<String>? lovedKeys,
    Set<String>? favoriteArtistKeys,
    Set<String>? allPlaylistTrackKeys,
  }) {
    final nextWishlist = wishlist ?? this.wishlist;
    final nextLoved = loved ?? this.loved;
    final nextPlaylists = playlists ?? this.playlists;
    final nextFavoriteArtists = favoriteArtists ?? this.favoriteArtists;
    final keepWishlistIndex = identical(nextWishlist, this.wishlist);
    final keepLovedIndex = identical(nextLoved, this.loved);
    final keepPlaylistIndex = identical(nextPlaylists, this.playlists);
    final keepFavoriteArtistIndex = identical(
      nextFavoriteArtists,
      this.favoriteArtists,
    );

    return LibraryCollectionsState(
      wishlist: nextWishlist,
      loved: nextLoved,
      playlists: nextPlaylists,
      favoriteArtists: nextFavoriteArtists,
      isLoaded: isLoaded ?? this.isLoaded,
      wishlistKeys: wishlistKeys ?? (keepWishlistIndex ? _wishlistKeys : null),
      lovedKeys: lovedKeys ?? (keepLovedIndex ? _lovedKeys : null),
      favoriteArtistKeys:
          favoriteArtistKeys ??
          (keepFavoriteArtistIndex ? _favoriteArtistKeys : null),
      playlistsById: keepPlaylistIndex ? _playlistsById : null,
      allPlaylistTrackKeys:
          allPlaylistTrackKeys ??
          (keepPlaylistIndex || _hasSamePlaylistMembership(nextPlaylists)
              ? _allPlaylistTrackKeys
              : null),
    );
  }

  /// Exposes the loved key set for incremental updates without rescanning.
  Set<String> get lovedKeysView => UnmodifiableSetView(_lovedKeys);

  /// Exposes all playlist track keys for incremental updates.
  Set<String> get allPlaylistTrackKeysView =>
      UnmodifiableSetView(_allPlaylistTrackKeys);

  bool _hasSamePlaylistMembership(List<UserPlaylistCollection> nextPlaylists) {
    if (nextPlaylists.length != playlists.length ||
        _playlistsById.length != playlists.length) {
      return false;
    }
    final seen = <String>{};
    for (final playlist in nextPlaylists) {
      final previous = _playlistsById[playlist.id];
      if (!seen.add(playlist.id) ||
          previous == null ||
          !identical(previous._trackKeys, playlist._trackKeys)) {
        return false;
      }
    }
    return true;
  }

  Map<String, dynamic> toJson() => {
    'wishlist': wishlist.map((e) => e.toJson()).toList(),
    'loved': loved.map((e) => e.toJson()).toList(),
    'playlists': playlists.map((e) => e.toJson()).toList(),
    'favoriteArtists': favoriteArtists.map((e) => e.toJson()).toList(),
  };
}

Set<String> _buildPlaylistTrackKeys(List<UserPlaylistCollection> playlists) {
  final keys = <String>{};
  for (final playlist in playlists) {
    keys.addAll(playlist._trackKeys);
  }
  return keys;
}

class PlaylistAddBatchResult {
  final int addedCount;
  final int alreadyInPlaylistCount;

  const PlaylistAddBatchResult({
    required this.addedCount,
    required this.alreadyInPlaylistCount,
  });
}
