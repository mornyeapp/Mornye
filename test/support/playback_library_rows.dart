import 'package:mornye/services/history_row_mapper.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/library_row_mapper.dart';

/// Serve the same fixture as a browser page or a full playback read.
mixin PlaybackLibraryRows implements LibraryDatabase {
  List<Map<String, dynamic>> get songs;
  final playbackRequests = <QueueLibraryDbQuery>[];

  @override
  Future<QueueLibraryDbPage> getQueueTrackPageResult(
    QueueLibraryDbQuery request,
  ) async => QueueLibraryDbPage(
    rows: songs.skip(request.offset).take(request.limit).toList(),
    nextCursor: null,
  );

  @override
  Future<List<T>> readPlaybackTracks<T extends Object>(
    QueueLibraryDbQuery request,
    T Function(Map<String, Object?> row) decode, {
    bool Function()? isCancelled,
  }) async {
    playbackRequests.add(request);
    final tracks = <T>[];
    for (final song in songs) {
      final item = song['item'] as Map<String, dynamic>;
      if ((item['filePath'] as String).trim().isEmpty) continue;
      final local = song['source'] == 'local';
      if (local && !request.includeLocal) continue;
      tracks.add(
        decode({
          'queue_source': song['source'],
          if (local)
            ...LibraryRowMapper.encode(item)
          else
            ...HistoryRowMapper.jsonToDbRow(item),
        }),
      );
    }
    return tracks;
  }
}
