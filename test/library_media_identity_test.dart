import 'dart:io';

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/download_history.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/services/library_database.dart' show LibraryDatabase;
import 'package:mornye/services/library_media_identity.dart';

void main() {
  test(
    'likes use the selected row when a scanned song is also a download',
    () async {
      const path = '/music/song.flac';
      final date = DateTime(2026);
      final scanned = LocalLibraryItem(
        id: 'lib_song',
        trackName: 'Song',
        artistName: 'Artist',
        albumName: 'Album',
        filePath: path,
        scannedAt: date,
      );
      final history = DownloadHistoryItem(
        id: 'download-id',
        trackName: 'Song',
        artistName: 'Artist',
        albumName: 'Album',
        filePath: path,
        service: 'example',
        downloadedAt: date,
      );
      for (final (id, expected) in [
        (scanned.id, 'local:lib_song'),
        (history.id, 'example:download-id'),
        (path, 'example:download-id'),
      ]) {
        final match = await libraryItemForMedia(
          id: id,
          source: path,
          title: 'Song',
          artist: 'Artist',
          historyByPath: (_) async => history,
          library: _Library(scanned),
        );
        expect(match?.collectionKey, expected);
      }
    },
  );
  test('a loved song keeps only a cover that outlasts this run', () {
    String? cover(String artUri) => collectionTrackForMedia(
      MediaItem(
        id: 'network://nas/Album/song.flac',
        title: 'Song',
        artUri: Uri.parse(artUri),
      ),
      null,
    ).coverUrl;

    for (final durable in [
      'file:///data/user/0/app/files/covers/a_b.image',
      'https://example.com/cover.jpg',
    ]) {
      expect(cover(durable), durable);
    }
    for (final temporary in [
      'http://127.0.0.1:41234/7f3a',
      'file:///data/user/0/app/cache/network_metadata/a1.jpg',
      Uri.file('${Directory.systemTemp.path}/cover.jpg').toString(),
    ]) {
      expect(cover(temporary), isNull, reason: temporary);
    }
  });
}

class _Library implements LibraryDatabase {
  _Library(this.row);

  final LocalLibraryItem row;

  @override
  Future<Map<String, dynamic>?> getById(String id) async =>
      id == row.id ? row.toJson() : null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
