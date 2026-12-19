import 'dart:async';

import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/services/music_player_service.dart';

/// Records the requested first song separately from the queue that follows.
class LibraryPlaybackRecorder extends PlaybackController {
  final paths = <String>[];
  final queues = <List<String>>[];
  final starts = <int>[];

  @override
  Future<void> playWithQueue(
    PlayableMedia song,
    PlaybackQueueLoader load,
  ) async {
    paths.add(song.source);
    final queue = await load(Completer<void>().future);
    queues.add([
      for (final media in queue?.items ?? [song]) media.source,
    ]);
    starts.add(queue?.index ?? 0);
  }

  @override
  Future<void> playMediaQueue(
    Iterable<PlayableMedia> queue, {
    required int startIndex,
    required String externalPath,
  }) async {
    paths.add(externalPath);
    queues.add([for (final media in queue) media.source]);
    starts.add(startIndex);
  }
}
