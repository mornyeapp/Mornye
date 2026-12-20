import 'dart:io';

import 'package:mornye/models/download_history.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/services/downloaded_embedded_cover_resolver.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/native_file_hash.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

final _log = AppLogger('ArtworkRepair');

String _album(String? value) {
  final name = value?.trim().toLowerCase() ?? '';
  return name == 'unknown album' ? '' : name;
}

String _trackId(String? value) {
  final id = value?.trim() ?? '';
  if (id.startsWith('spotify:track:')) {
    return id.substring('spotify:track:'.length);
  }
  if (id.startsWith('https://open.spotify.com/')) {
    final parts = Uri.tryParse(id)?.pathSegments ?? const [];
    final index = parts.indexOf('track');
    if (index >= 0 && index + 1 < parts.length) return parts[index + 1];
  }
  return id;
}

/// Never repair by title alone. A recording can be on several releases with
/// different art, so ISRC matches also need the same album.
class ArtworkIndex {
  final _ids = <String, ({String album, String cover})>{};
  final _recordings = <(String, String), String>{};

  bool get isEmpty => _ids.isEmpty && _recordings.isEmpty;

  void _add(String? id, String? isrc, String? album, String? cover) {
    final image = normalizeCoverReference(cover);
    if (image == null) return;
    final key = _trackId(id);
    final release = _album(album);
    if (key.isNotEmpty && !key.startsWith('csv_')) {
      _ids.putIfAbsent(key, () => (album: release, cover: image));
    }
    final code = isrc?.trim().toUpperCase() ?? '';
    if (code.isNotEmpty && release.isNotEmpty) {
      _recordings.putIfAbsent((code, release), () => image);
    }
  }

  void addTrack(Track track) =>
      _add(track.id, track.isrc, track.albumName, track.coverUrl);

  void addDownload(DownloadHistoryItem item) {
    _add(item.spotifyId, item.isrc, item.albumName, item.coverUrl);
    // Playlists made from History use the history row's id.
    _add(item.id, null, item.albumName, item.coverUrl);
  }

  String? lookup(String? id, String? isrc, String? album) {
    final release = _album(album);
    final exact = _ids[_trackId(id)];
    if (exact != null &&
        (release.isEmpty || exact.album.isEmpty || release == exact.album)) {
      return exact.cover;
    }
    return _recordings[(isrc?.trim().toUpperCase() ?? '', release)];
  }
}

/// The preview cache evicts old images. Store a content-addressed copy in
/// the Library's cover directory before putting a path into either database.
Future<String?> recoverEmbeddedArtwork(String path) async {
  if (!DownloadedEmbeddedCoverResolver.isLocalSource(path)) return null;
  try {
    final preview = await DownloadedEmbeddedCoverResolver.resolveOrExtract(
      path,
    );
    if (preview == null) return null;
    final digest = await hashFileSha256(preview);
    final root = await getApplicationSupportDirectory();
    final file = File(
      p.join(root.path, 'library_covers', 'embedded_$digest.jpg'),
    );
    if (!await file.exists()) {
      await file.parent.create(recursive: true);
      final staging = await file.parent.createTemp('artwork_');
      try {
        final copy = await File(preview).copy(p.join(staging.path, 'cover'));
        await copy.rename(file.path);
      } finally {
        await staging.delete(recursive: true);
      }
    }
    return file.path;
  } catch (error) {
    _log.w('Cannot recover embedded artwork: $error');
    return null;
  }
}

/// Read downloads in bounded pages, including songs outside the recent
/// History window. The caller publishes the changes through the live stores.
Future<({int downloads, ArtworkIndex artwork})> repairDownloadArtwork(
  HistoryDatabase history, {
  Iterable<Track> csv = const [],
  Future<String?> Function(String) extract = recoverEmbeddedArtwork,
}) async {
  final artwork = ArtworkIndex();
  for (final track in csv) {
    artwork.addTrack(track);
  }
  var downloads = 0;
  String? after;
  while (true) {
    final page = await history.artworkPage(after);
    if (page.isEmpty) break;
    after = page.last['id'] as String;
    final changes = <String, ({String file, String cover})>{};
    final repaired = <String, DownloadHistoryItem>{};
    for (final row in page) {
      final item = DownloadHistoryItem.fromJson(row);
      if (item.coverUrl != null) {
        artwork.addDownload(item);
        continue;
      }
      final cover =
          artwork.lookup(item.spotifyId, item.isrc, item.albumName) ??
          (csv.isEmpty ? await extract(item.filePath) : null);
      if (cover == null) continue;
      changes[item.id] = (file: item.filePath, cover: cover);
      repaired[item.id] = item.copyWith(coverUrl: cover);
    }
    final updated = await history.fillMissingArtwork(changes);
    for (final id in updated) {
      artwork.addDownload(repaired[id]!);
    }
    downloads += updated.length;
  }
  return (downloads: downloads, artwork: artwork);
}
