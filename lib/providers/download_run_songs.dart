import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:mornye/models/download_item.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/services/outside/notice.dart';

/// The songs of a run of downloads. The queue lets go of a song once it is
/// in, while the progress outside the app still shows it.
class DownloadRunSongs {
  final _ended = <String, RunSong>{};
  List<RunSong>? _sent;

  void reset() {
    _ended.clear();
    _sent = null;
  }

  void end(String itemId, Track track, {required bool failed}) {
    // A song that is tried again comes to its end anew.
    _ended.remove(itemId);
    _ended[itemId] = _song(
      track,
      failed ? RunSongState.failed : RunSongState.done,
    );
  }

  List<RunSong> get done => _those(RunSongState.done);
  List<RunSong> get lost => _those(RunSongState.failed);

  List<RunSong> _those(RunSongState state) => [
    for (final song in _ended.values)
      if (song.state == state) song,
  ];

  /// At most [limit] songs around the ones coming in, in the run's order.
  List<RunSong> around(Iterable<DownloadItem> items, {required int limit}) {
    final now = <RunSong>[];
    final waiting = <RunSong>[];
    final again = <String>{};
    for (final item in items) {
      switch (item.status) {
        case DownloadStatus.downloading || DownloadStatus.finalizing:
          now.add(_song(item.track, RunSongState.now));
          again.add(item.id);
        case DownloadStatus.queued:
          waiting.add(_song(item.track, RunSongState.waiting));
          again.add(item.id);
        case DownloadStatus.completed ||
            DownloadStatus.failed ||
            DownloadStatus.skipped:
          break;
      }
    }
    final songs = [
      for (final MapEntry(key: id, value: song) in _ended.entries)
        if (!again.contains(id)) song,
      ...now,
      ...waiting,
    ];
    if (songs.length <= limit) return songs;
    final ended = songs.length - now.length - waiting.length;
    final skipped = min(max(0, ended - limit ~/ 2), songs.length - limit);
    return songs.skip(skipped).take(limit).toList();
  }

  /// [around], or null when it is what was asked for last.
  List<RunSong>? changed(Iterable<DownloadItem> items, {required int limit}) {
    final songs = around(items, limit: limit);
    if (listEquals(songs, _sent)) return null;
    return _sent = songs;
  }

  static RunSong _song(Track track, RunSongState state) => (
    title: track.name,
    artist: track.artistName,
    album: track.albumName,
    cover: track.coverUrl ?? '',
    state: state,
  );
}
