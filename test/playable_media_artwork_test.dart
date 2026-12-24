import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/download_history.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/services/playable_media.dart';

void main() {
  LocalLibraryItem song(String? cover) => LocalLibraryItem(
    id: 'song',
    trackName: 'Song',
    artistName: 'Artist',
    albumName: 'Album',
    filePath: 'network://source/Album/song.flac',
    coverPath: cover,
    scannedAt: DateTime(2026),
  );

  test('scanned network artwork remains fetchable in the player queue', () {
    const reference = 'network://source/Album/cover.jpg';
    final media = playableFromLocal(song(reference));
    expect(media.coverReference, reference);
    final item = media.toMediaItem();
    expect(item.artUri, isNull);
    expect(item.extras?['artworkRef'], reference);
    expect(normalizeArtUri(reference), reference);
  });

  test('a downloaded song shows a cover stored as a plain path', () {
    const path = '/music/covers/cover #1.jpg';
    final fileUri = Uri.file(path);
    for (final (input, expected) in [
      (path, fileUri),
      ('$fileUri', fileUri),
      (
        'https://example.test/cover.jpg',
        Uri.parse('https://example.test/cover.jpg'),
      ),
      (
        'content://example.documents/cover',
        Uri.parse('content://example.documents/cover'),
      ),
      ('', null),
      (null, null),
    ]) {
      final download = playableFromHistory(
        DownloadHistoryItem(
          id: 'song',
          trackName: 'Song',
          artistName: 'Artist',
          albumName: 'Album',
          service: 'example',
          filePath: '/music/song.flac',
          coverUrl: input,
          downloadedAt: DateTime(2026),
        ),
      );
      final row = playableFromQueueRow({
        'id': 'song',
        'queue_source': 'history',
        'file_path': '/music/song.flac',
        'track_name': 'Song',
        'artist_name': 'Artist',
        'album_name': 'Album',
        'cover_url': input,
      });
      expect(download.toMediaItem().artUri, expected, reason: '$input');
      expect(row.toMediaItem().artUri, expected, reason: '$input');
    }
  });

  test('scanned artwork keeps existing URIs and escapes local paths once', () {
    const path = '/music/covers/cover #1.jpg';
    final fileUri = Uri.file(path).toString();
    for (final (input, expected) in [
      (path, fileUri),
      (fileUri, fileUri),
      (' $fileUri ', fileUri),
      ('https://example.test/cover.jpg', 'https://example.test/cover.jpg'),
      (
        'content://example.documents/cover',
        'content://example.documents/cover',
      ),
      ('', null),
      ('   ', null),
      (null, null),
    ]) {
      final media = playableFromLocal(song(input));
      expect(media.artUri, expected);
      expect(media.toMediaItem().artUri?.toString(), expected);
    }
  });
}
