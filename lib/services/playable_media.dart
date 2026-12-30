import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:mornye/models/download_history.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/services/cover_store.dart';
import 'package:mornye/services/media_kind.dart';
import 'package:mornye/services/music_player_runtime.dart';
import 'package:mornye/services/playback_metadata.dart';
import 'package:mornye/services/sqlite_helpers.dart' show libraryAlbumKey;
import 'package:mornye/utils/file_access.dart' show isContentUri;
import 'package:mornye/utils/int_utils.dart';
import 'package:mornye/utils/ios_container_paths.dart';
import 'package:mornye/utils/string_utils.dart';

class PlayableMedia {
  final String id;
  final String source;
  final String? originSource;
  final String title;
  final String artist;
  final String album;

  /// The album's credit when its tags name one; [artist] otherwise.
  final String? albumArtist;

  /// Position on its album, from the tags; null or 0 when unknown.
  final int? trackNumber;
  final int? discNumber;
  final String? artUri;
  final String? networkArtworkSource;
  final Duration? duration;
  final int? bitDepth;
  final int? sampleRate;
  final int? bitrate;
  final String? format;
  final bool explicit;
  final String? genre;
  final bool autoplay;

  /// Queued to play before the rest of the list, with `queuePlaysFirst`:
  /// the next song added goes behind it.
  final bool queuedAhead;
  final Map<String, dynamic> displayMetadata;

  /// A song unless it is a station, an episode or an audiobook file.
  final MediaKind kind;

  /// The station, show or book this item belongs to; null for a song.
  final String? collectionId;

  const PlayableMedia({
    required this.id,
    required this.source,
    this.originSource,
    required this.title,
    required this.artist,
    this.album = '',
    this.albumArtist,
    this.trackNumber,
    this.discNumber,
    this.artUri,
    this.networkArtworkSource,
    this.duration,
    this.bitDepth,
    this.sampleRate,
    this.bitrate,
    this.format,
    this.explicit = false,
    this.genre,
    this.autoplay = false,
    this.queuedAhead = false,
    this.displayMetadata = const {},
    this.kind = MediaKind.song,
    this.collectionId,
  });

  /// This song as one the listener queued: an Autoplay addition loses its
  /// [autoplay] mark, so Autoplay never replaces or reorders the copy.
  PlayableMedia get chosenByListener => _marked(false, queuedAhead);

  /// This song with its [queuedAhead] mark set to [ahead].
  PlayableMedia markQueuedAhead(bool ahead) => _marked(autoplay, ahead);

  PlayableMedia _marked(bool autoplay, bool queuedAhead) =>
      autoplay == this.autoplay && queuedAhead == this.queuedAhead
      ? this
      : PlayableMedia(
          id: id,
          source: source,
          originSource: originSource,
          title: title,
          artist: artist,
          album: album,
          albumArtist: albumArtist,
          trackNumber: trackNumber,
          discNumber: discNumber,
          artUri: artUri,
          networkArtworkSource: networkArtworkSource,
          duration: duration,
          bitDepth: bitDepth,
          sampleRate: sampleRate,
          bitrate: bitrate,
          format: format,
          explicit: explicit,
          genre: genre,
          autoplay: autoplay,
          queuedAhead: queuedAhead,
          displayMetadata: displayMetadata,
          kind: kind,
          collectionId: collectionId,
        );

  /// The `network://` cover the cover store keeps for this song:
  /// [networkArtworkSource], or [artUri] when it names one, as a cover
  /// reference listening statistics recorded does.
  String? get coverReference =>
      networkArtworkSource ?? (CoverStore.fetches(artUri) ? artUri : null);

  bool get isContentUri => source.startsWith('content://');
  bool get isNetwork =>
      const {'network', 'http', 'https'}.contains(Uri.tryParse(source)?.scheme);

  Map<String, dynamic> toJson() => {
    'id': id,
    'source': source,
    if (originSource != null) 'originSource': originSource,
    'title': title,
    'artist': artist,
    'album': album,
    if (albumArtist != null && albumArtist!.isNotEmpty)
      'albumArtist': albumArtist,
    if (trackNumber != null && trackNumber! > 0) 'trackNumber': trackNumber,
    if (discNumber != null && discNumber! > 0) 'discNumber': discNumber,
    if (artUri != null && artUri!.isNotEmpty && networkArtworkSource == null)
      'artUri': artUri,
    if (networkArtworkSource != null)
      'networkArtworkSource': networkArtworkSource,
    if (duration != null) 'durationMs': duration!.inMilliseconds,
    if (bitDepth != null && bitDepth! > 0) 'bitDepth': bitDepth,
    if (sampleRate != null && sampleRate! > 0) 'sampleRate': sampleRate,
    if (bitrate != null && bitrate! > 0) 'bitrate': bitrate,
    if (format != null && format!.trim().isNotEmpty) 'format': format,
    if (explicit) 'explicit': true,
    if (genre != null) 'genre': genre,
    if (autoplay) 'autoplay': true,
    if (queuedAhead) 'queuedAhead': true,
    if (displayMetadata.isNotEmpty) 'displayMetadata': displayMetadata,
    if (!kind.isSong) 'kind': kind.name,
    if (collectionId != null) 'collectionId': collectionId,
  };

  static PlayableMedia? fromJson(
    Map<String, dynamic> json, {
    String? iosDocumentsPath,
  }) {
    final id = json['id'] as String?;
    final source = json['source'] as String?;
    if (id == null || id.isEmpty || source == null || source.isEmpty) {
      return null;
    }
    final durationMs = (json['durationMs'] as num?)?.toInt();
    var artwork = json['artUri'] as String?;
    if (artwork != null && iosDocumentsPath != null) {
      final uri = Uri.tryParse(artwork);
      if (uri != null && uri.scheme == 'file' && uri.host.isEmpty) {
        try {
          final path = uri.toFilePath();
          final rebased = rebaseIosSandboxPath(path, iosDocumentsPath);
          if (rebased != path) artwork = Uri.file(rebased).toString();
        } on UnsupportedError {
          // Leave malformed or non-local artwork URIs to the image fallback.
        }
      }
    }
    return PlayableMedia(
      id: id,
      source: source,
      originSource: json['originSource'] as String?,
      title: json['title'] as String? ?? '',
      artist: json['artist'] as String? ?? '',
      album: json['album'] as String? ?? '',
      albumArtist: json['albumArtist'] as String?,
      trackNumber: readPositiveInt(json['trackNumber']),
      discNumber: readPositiveInt(json['discNumber']),
      artUri: artwork,
      networkArtworkSource: json['networkArtworkSource'] as String?,
      duration: (durationMs != null && durationMs > 0)
          ? Duration(milliseconds: durationMs)
          : null,
      bitDepth: readPositiveInt(json['bitDepth']),
      sampleRate: readPositiveInt(json['sampleRate']),
      bitrate: readPositiveInt(json['bitrate']),
      format: json['format']?.toString(),
      explicit: parseExplicitFlag(json['explicit']) == true,
      genre: json['genre'] as String?,
      autoplay: json['autoplay'] == true,
      queuedAhead: json['queuedAhead'] == true,
      displayMetadata: playbackDisplayMetadata(json['displayMetadata']),
      kind: MediaKind.parse(json['kind']),
      collectionId: json['collectionId'] as String?,
    );
  }

  /// The item players show. A network song shows the file [covers] stored
  /// for it, the same on every play: the cover from its tags once read,
  /// else its network cover ([coverReference]), which travels as
  /// `extras['artworkRef']`, the reference to keep instead of the file. A
  /// `network://` string is never the item's artUri.
  MediaItem toMediaItem({
    String? resolvedSource,
    String? resolvedArtwork,
    String? unknownTitle,
    String? unknownArtist,
    CoverStore? covers,
    int? playbackInstance,
  }) {
    final reference = coverReference;
    final stored = resolvedArtwork == null
        ? (covers ?? musicPlayerRuntime.dependencies.coverStore).songCover(
            source,
            reference,
          )
        : null;
    final artwork =
        resolvedArtwork ?? (CoverStore.fetches(artUri) ? null : artUri);
    return MediaItem(
      id: id,
      title: title.isEmpty
          ? unknownTitle ?? musicPlayerRuntime.unknownTitle
          : title,
      // A station has no artist: its second line is what is on air.
      artist: artist.isNotEmpty
          ? artist
          : kind.isLive
          ? ''
          : unknownArtist ?? musicPlayerRuntime.unknownArtist,
      album: album.isEmpty ? null : album,
      duration: duration,
      artUri: stored != null
          ? Uri.file(stored.path)
          : (artwork != null && artwork.isNotEmpty)
          ? Uri.tryParse(artwork)
          : null,
      isLive: kind.isLive ? true : null,
      extras: {
        'source': source,
        if (!kind.isSong) 'kind': kind.name,
        'collectionId': ?collectionId,
        if (originSource != null) 'originSource': originSource,
        if (displayMetadata.isNotEmpty) 'displayMetadata': displayMetadata,
        if (resolvedSource != null && resolvedSource.isNotEmpty)
          'resolvedSource': resolvedSource,
        'artworkRef': ?reference,
        if (bitDepth != null && bitDepth! > 0) 'bit_depth': bitDepth,
        if (sampleRate != null && sampleRate! > 0) 'sample_rate': sampleRate,
        if (bitrate != null && bitrate! > 0) 'bitrate': bitrate,
        if (format != null && format!.trim().isNotEmpty)
          'format': format!.trim(),
        if (explicit) 'explicit': true,
        if (autoplay) 'autoplay': true,
        'playbackInstance': ?playbackInstance,
      },
    );
  }
}

/// A cover path or URL as a media artwork URI.
String? normalizeArtUri(String cover) {
  final value = cover.trim();
  if (value.isEmpty) return null;
  if (value.startsWith('http') ||
      CoverStore.fetches(value) ||
      isContentUri(value) ||
      value.startsWith('file://')) {
    return value;
  }
  return Uri.file(value).toString();
}

/// A collection or catalog [track] that plays the file at [path]. A
/// `network://` cover stays the reference, its [PlayableMedia.coverReference],
/// while a network [path] plays; a local file shows its own cover instead.
PlayableMedia playableFromTrack(Track track, String path) {
  final cover = track.coverUrl ?? '';
  return PlayableMedia(
    id: path,
    source: path,
    title: track.name,
    artist: track.artistName,
    album: track.albumName,
    albumArtist: track.albumArtist,
    trackNumber: track.trackNumber,
    discNumber: track.discNumber,
    artUri: !CoverStore.fetches(cover)
        ? normalizeArtUri(cover)
        : path.startsWith('network://')
        ? cover
        : null,
    duration: track.duration > 0 ? Duration(seconds: track.duration) : null,
    explicit: track.isExplicit,
    genre: track.genre,
  );
}

PlayableMedia playableFromLibrary(UnifiedLibraryItem item) {
  final history = item.historyItem;
  if (history != null) return playableFromHistory(history);
  final local = item.localItem;
  if (local != null) return playableFromLocal(local);
  return PlayableMedia(
    id: item.id,
    source: item.filePath,
    title: item.trackName,
    artist: item.artistName,
    album: item.albumName,
    artUri: normalizeArtUri(item.coverUrl ?? item.localCoverPath ?? ''),
  );
}

/// Reads a playback-only SQL row. Keep the same tag and artwork handling
/// as [playableFromLocal] and [playableFromHistory] without decoding dates
/// or building the quality labels of Library display rows.
PlayableMedia playableFromQueueRow(Map<String, Object?> row) {
  final local = row['queue_source'] == 'local';
  final albumArtist = row['album_artist'] as String?;
  final seconds = (row['duration'] as num?)?.toInt() ?? 0;
  return PlayableMedia(
    id: row['id'] as String,
    source: row['file_path'] as String,
    originSource: row['origin_file_path'] as String?,
    title: composeUnicode(row['track_name'] as String),
    artist: row['artist_name'] as String,
    album: composeUnicode(row['album_name'] as String),
    albumArtist: local ? albumArtist : normalizeOptionalString(albumArtist),
    trackNumber: (row['track_number'] as num?)?.toInt(),
    discNumber: (row['disc_number'] as num?)?.toInt(),
    artUri: local
        ? normalizeArtUri(row['cover_path'] as String? ?? '')
        : normalizeArtUri(
            normalizeCoverReference(row['cover_url'] as String?) ?? '',
          ),
    duration: seconds > 0 ? Duration(seconds: seconds) : null,
    bitDepth: (row['bit_depth'] as num?)?.toInt(),
    sampleRate: (row['sample_rate'] as num?)?.toInt(),
    bitrate: (row['bitrate'] as num?)?.toInt(),
    format: row['format'] as String?,
    explicit: parseExplicitFlag(row['explicit']) == true,
    genre: row['genre'] as String?,
  );
}

PlayableMedia playableFromHistory(DownloadHistoryItem item) {
  return PlayableMedia(
    id: item.id,
    source: item.filePath,
    originSource: item.originFilePath,
    title: item.trackName,
    artist: item.artistName,
    album: item.albumName,
    albumArtist: item.albumArtist,
    trackNumber: item.trackNumber,
    discNumber: item.discNumber,
    artUri: normalizeArtUri(normalizeStoredCoverReference(item.coverUrl) ?? ''),
    duration: (item.duration != null && item.duration! > 0)
        ? Duration(seconds: item.duration!)
        : null,
    bitDepth: item.bitDepth,
    sampleRate: item.sampleRate,
    bitrate: item.bitrate,
    format: item.format,
    explicit: item.explicit,
    genre: item.genre,
  );
}

PlayableMedia playableFromLocal(LocalLibraryItem item) {
  return PlayableMedia(
    id: item.id,
    source: item.filePath,
    title: item.trackName,
    artist: item.artistName,
    album: item.albumName,
    albumArtist: item.albumArtist,
    trackNumber: item.trackNumber,
    discNumber: item.discNumber,
    artUri: normalizeArtUri(item.coverPath ?? ''),
    duration: (item.duration != null && item.duration! > 0)
        ? Duration(seconds: item.duration!)
        : null,
    bitDepth: item.bitDepth,
    sampleRate: item.sampleRate,
    bitrate: item.bitrate,
    format: item.format,
    explicit: item.explicit,
    genre: item.genre,
  );
}

/// Whether [next] is the song after [current] on one album: the Library's
/// album identity, then the next track of the disc or the first of the next.
/// A song without a track number or album name never continues one.
bool continuesAlbum(PlayableMedia current, PlayableMedia next) {
  if (!current.kind.isSong || !next.kind.isSong) return false;
  final track = current.trackNumber ?? 0;
  final nextTrack = next.trackNumber ?? 0;
  if (track <= 0 || nextTrack <= 0 || current.album.trim().isEmpty) {
    return false;
  }
  if (libraryAlbumKey(current.album, current.albumArtist, current.artist) !=
      libraryAlbumKey(next.album, next.albumArtist, next.artist)) {
    return false;
  }
  // An untagged disc is the first.
  final disc = (current.discNumber ?? 0) > 0 ? current.discNumber! : 1;
  final nextDisc = (next.discNumber ?? 0) > 0 ? next.discNumber! : 1;
  if (nextDisc == disc) return nextTrack == track + 1;
  return nextDisc == disc + 1 && nextTrack == 1;
}
