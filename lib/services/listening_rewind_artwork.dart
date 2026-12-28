import 'package:mornye/services/cover_store.dart';
import 'package:mornye/services/listening_cover_store.dart';
import 'package:mornye/services/listening_library.dart';
import 'package:mornye/services/listening_statistics.dart';
import 'package:mornye/utils/artist_utils.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:sqflite/sqflite.dart';

/// Resolves pictures for one read. Never open the audio file or contact a
/// peer while building the recap. A live URL can still load during paint.
class RewindArtwork {
  RewindArtwork({required this.includeLocal, ListeningCoverStore? store})
    : _store = store ?? ListeningCoverStore.instance;

  final bool includeLocal;
  final ListeningCoverStore _store;
  final _files = <String, Future<String?>>{};
  final _thumbnails = <String, Future<String?>>{};

  Future<String?> _file(String ref) => _files.putIfAbsent(ref, () async {
    try {
      return await ListeningCoverStore.cachedFile(ref);
    } on Object {
      return null;
    }
  });

  Future<String?> picture(
    String? original,
    String? thumbnail, {
    bool allowLink = true,
  }) async {
    final value = durableCoverReference(
      normalizeStoredCoverReference(original),
    );
    if (value != null && await _file(value) != null) return value;
    if (thumbnail != null) {
      try {
        final saved = await _thumbnails.putIfAbsent(
          thumbnail,
          () => _store.lookup(thumbnail),
        );
        if (saved != null) return saved;
      } on Object {
        // A missing app cache still leaves a remote reference usable.
      }
    }
    if ((allowLink && CoverStore.refetches(value)) ||
        normalizeRemoteHttpUrl(value) != null) {
      return value;
    }
    return null;
  }

  /// Limit disk checks to pictures the story can show. Include a few songs
  /// per featured artist in case their most heard one lost its cover.
  Future<Map<String, String?>> resolve(
    DatabaseExecutor db,
    ListeningSummary summary, {
    required Set<String> featured,
    required Set<String> artists,
  }) async {
    final wanted = <String, ListeningTrack>{};
    final remaining = {for (final artist in artists) artist: 4};
    final special = {...featured};
    for (final (index, total) in summary.tracks.indexed) {
      final track = total.track;
      var show = special.remove(track.key) || index < 60;
      if (remaining.isNotEmpty) {
        for (final name in splitArtistTagValues(track.artist)) {
          final left = remaining[name];
          if (left == null) continue;
          show = true;
          if (left > 1) {
            remaining[name] = left - 1;
          } else {
            remaining.remove(name);
          }
        }
      }
      if (show) wanted[track.key] = track;
      if (index >= 59 && remaining.isEmpty && special.isEmpty) break;
    }
    if (wanted.isEmpty) return const {};
    final rows = await db.query(
      'listening_thumbnails',
      where: 'track_key IN (${List.filled(wanted.length, '?').join(',')})',
      whereArgs: wanted.keys.toList(),
    );
    final saved = {
      for (final row in rows)
        row['track_key']! as String: row['name']! as String,
    };
    final covers = <String, String?>{};
    for (final track in wanted.values) {
      covers[track.key] = await picture(
        track.artwork,
        saved[track.key],
        allowLink: false,
      );
    }
    final missing = wanted.values
        .where((track) => covers[track.key] == null)
        .toList();
    if (missing.isEmpty) return covers;

    // Pictures survive across recap periods. The original row still owns
    // its listening time, regardless of where the picture comes from.
    await _otherPlays(db, missing, covers);
    missing.removeWhere((track) => covers[track.key] != null);
    if (missing.isEmpty) return covers;

    // Older versions only kept a reference. Look for this release in
    // the current Library, including files that have since moved.
    try {
      final copies = await findListeningCopies(
        missing,
        includeLocal: includeLocal,
      );
      for (final entry in copies.entries) {
        final item = entry.value;
        covers[entry.key] =
            await picture(item.localCoverPath, null) ??
            await picture(item.coverUrl, null);
      }
    } on Object {
      // The listening record also works while the Library is unavailable.
    }
    // A different track can supply the same album's cover, but never use
    // an artist alone or group all untagged releases together.
    final albums = <(String, String), String>{};
    (String, String) albumOf(ListeningTrack track) =>
        (track.artist.trim().toLowerCase(), track.album.trim().toLowerCase());
    for (final track in wanted.values) {
      final album = albumOf(track);
      if (album.$1.isEmpty || album.$2.isEmpty || albums.containsKey(album)) {
        continue;
      }
      if (covers[track.key] case final cover?) albums[album] = cover;
    }
    for (final track in missing) {
      covers[track.key] ??= albums[albumOf(track)];
      // Keep an uncached Link reference as a last resort. A known album
      // image works even if the device serving this song is offline.
      if (CoverStore.refetches(track.artwork)) {
        covers[track.key] ??= track.artwork;
      }
    }
    return covers;
  }

  Future<void> _otherPlays(
    DatabaseExecutor db,
    List<ListeningTrack> tracks,
    Map<String, String?> covers,
  ) async {
    final named = tracks
        .where(
          (track) =>
              track.title.trim().isNotEmpty &&
              track.artist.trim().isNotEmpty &&
              track.album.trim().isNotEmpty,
        )
        .toList();
    if (named.isEmpty) return;
    final rows = await db.rawQuery(
      '''
      WITH wanted(i, title, artist, album) AS (
        VALUES ${List.filled(named.length, '(?, ?, ?, ?)').join(', ')}
      )
      SELECT w.i, l.artwork, MAX(t.name) AS thumbnail
      FROM wanted w
      JOIN listening l ON l.title = w.title COLLATE NOCASE
        AND l.artist = w.artist COLLATE NOCASE
        AND l.album = w.album COLLATE NOCASE
      LEFT JOIN listening_thumbnails t ON t.track_key = l.track_key
      WHERE l.artwork IS NOT NULL OR t.name IS NOT NULL
      GROUP BY w.i, COALESCE(l.artwork, t.name) ORDER BY MAX(l.day) DESC
    ''',
      [
        for (final (i, track) in named.indexed) ...[
          i,
          track.title,
          track.artist,
          track.album,
        ],
      ],
    );
    for (final row in rows) {
      final track = named[row['i']! as int];
      covers[track.key] ??= await picture(
        row['artwork'] as String?,
        row['thumbnail'] as String?,
        allowLink: false,
      );
    }
  }
}
