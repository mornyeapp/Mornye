import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/playback_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/local_track_redownload_service.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/library_database.dart' show LibraryDatabase;
import 'package:mornye/services/playable_media.dart';

/// Keeps one file lookup for an unchanged, ordered collection selection.
@immutable
class CollectionTrackFilesRequest {
  CollectionTrackFilesRequest(Iterable<Track> tracks)
    : tracks = List.unmodifiable(tracks);

  final List<Track> tracks;

  @override
  bool operator ==(Object other) =>
      other is CollectionTrackFilesRequest && listEquals(tracks, other.tracks);

  @override
  int get hashCode => Object.hashAll(tracks);
}

final collectionTrackFilesProvider = FutureProvider.autoDispose
    .family<List<PlayableMedia>, CollectionTrackFilesRequest>(
      (ref, request) => resolveCollectionTrackFiles(
        ref.watch(playbackProvider.notifier),
        request.tracks,
      ),
    );

/// Reads filenames for artwork, including unavailable NAS songs. The
/// collection keeps the same immutable track list until its contents change.
final collectionArtworkSourcesProvider = FutureProvider.autoDispose
    .family<List<String?>, List<Track>>((ref, tracks) async {
      ref.watch(localLibraryIndexRevisionProvider);
      ref.watch(downloadHistoryProvider.select((s) => s.loadedIndexVersion));
      final (local, history) = await (
        LibraryDatabase.instance.findExistingBatch([
          for (final track in tracks)
            LocalLibraryBatchLookupRequest(
              id: track.source == 'local' ? track.id : null,
              isrc: track.isrc,
              trackName: track.name,
              artistName: track.artistName,
              albumName: track.albumName,
            ),
        ]),
        HistoryDatabase.instance.findExistingTracks([
          for (final track in tracks)
            historyLookupForTrack(track, matchAlbum: true),
        ]),
      ).wait;
      return [
        for (var i = 0; i < tracks.length; i++)
          (local[i]?['filePath'] ??
                  history[i]?['originFilePath'] ??
                  history[i]?['filePath'])
              as String?,
      ];
    }, retry: (_, _) => null);

/// The playable files of [tracks] that have a download or a local copy, in
/// order; tracks without one are left out. A CUE sheet track plays from its
/// sheet's audio file but has no file of its own to delete or share.
Future<List<PlayableMedia>> resolveCollectionTrackFiles(
  PlaybackController playback,
  List<Track> tracks,
) async {
  final paths = await playback.resolveTrackFilePaths(tracks);
  return [
    for (var index = 0; index < tracks.length; index++)
      ?_playable(tracks[index], paths[index]),
  ];
}

PlayableMedia? _playable(Track track, String? path) =>
    path == null || path.isEmpty ? null : playableFromTrack(track, path);

/// Uses scanned metadata so FLAC files behind opaque SAF URIs stay excluded.
final collectionTrackFlacCandidatesProvider = FutureProvider.autoDispose
    .family<List<LocalLibraryItem>, CollectionTrackFilesRequest>((
      ref,
      request,
    ) async {
      if (!ref.watch(settingsProvider.select((s) => s.localLibraryEnabled))) {
        return const [];
      }
      ref.watch(localLibraryIndexRevisionProvider);
      return _eachFileOnce(
        await _flacCandidates(
          ref.read(localLibraryProvider.notifier),
          request.tracks,
        ),
      );
    });

/// The scanned copy of each of [tracks] that a FLAC could replace.
Future<List<LocalLibraryItem?>> _flacCandidates(
  LocalLibraryNotifier library,
  List<Track> tracks,
) async => [
  for (final item in await library.findExistingBatchAsync([
    for (final track in tracks)
      LocalLibraryBatchLookupRequest(
        id: track.source?.toLowerCase() == 'local' ? track.id : null,
        isrc: track.isrc,
        trackName: track.name,
        artistName: track.artistName,
      ),
  ]))
    item != null && LocalTrackRedownloadService.isFlacUpgradeEligible(item)
        ? item
        : null,
];

List<LocalLibraryItem> _eachFileOnce(Iterable<LocalLibraryItem?> items) {
  final seen = <String>{};
  return [
    for (final item in items)
      if (item != null && seen.add(item.filePath)) item,
  ];
}

/// The file a marked song plays from, and its copy that a FLAC could replace.
typedef MarkedSongFiles = ({PlayableMedia? media, LocalLibraryItem? flac});

/// Finds the [MarkedSongFiles] of each of [tracks], in order.
Future<List<MarkedSongFiles>> findMarkedSongFiles(
  WidgetRef ref,
  List<Track> tracks,
  bool Function() isCancelled,
) async {
  final (paths, flac) = await (
    ref
        .read(playbackProvider.notifier)
        .resolveTrackFilePaths(tracks, isCancelled: isCancelled),
    ref.read(settingsProvider).localLibraryEnabled
        ? _flacCandidates(ref.read(localLibraryProvider.notifier), tracks)
        : Future.value(const <LocalLibraryItem?>[]),
  ).wait;
  return [
    for (var i = 0; i < tracks.length; i++)
      (
        media: _playable(tracks[i], paths[i]),
        flac: i < flac.length ? flac[i] : null,
      ),
  ];
}

/// The files behind a running selection. Each song is looked up once, so
/// marking one more keeps what the others can do on show.
class MarkedSongs {
  MarkedSongs({required this.find, required this.onFound});

  final Future<List<MarkedSongFiles>> Function(
    List<Track> tracks,
    bool Function() isCancelled,
  )
  find;
  final VoidCallback onFound;

  /// A finger sliding over the rows marks many of them in this time.
  static const pause = Duration(milliseconds: 80);

  final _files = Map<Track, MarkedSongFiles>.identity();
  final _asked = Set<Track>.identity();
  List<Track> _wanted = const [];
  Timer? _timer;
  Future<void>? _running;
  int _selection = 0;
  int _round = 0;

  List<PlayableMedia> mediaOf(List<Track> tracks) => [
    for (final track in tracks) ?_files[track]?.media,
  ];

  List<LocalLibraryItem> flacOf(List<Track> tracks) =>
      _eachFileOnce([for (final track in tracks) _files[track]?.flac]);

  bool get _missing => _wanted.any((track) => !_asked.contains(track));

  /// Looks up what is not known yet of [tracks], the marked songs, soon.
  void want(List<Track> tracks) {
    _wanted = tracks;
    if (_running != null || _timer != null || !_missing) return;
    _timer = Timer(pause, () {
      _timer = null;
      unawaited(_look());
    });
  }

  /// Completes once every one of [tracks] is known: false when the selection
  /// ended before.
  Future<bool> settle(List<Track> tracks) async {
    final selection = _selection;
    _timer?.cancel();
    _timer = null;
    while (selection == _selection &&
        tracks.any((track) => !_asked.contains(track))) {
      _wanted = tracks;
      await _look();
    }
    return selection == _selection;
  }

  /// The Library changed: everything is looked up again, and the present
  /// answers stay on show until then.
  void refresh() {
    _round++;
    _asked.clear();
  }

  /// The selection ended.
  void clear() {
    if (_wanted.isEmpty && _files.isEmpty) return;
    _selection++;
    refresh();
    _timer?.cancel();
    _timer = null;
    _wanted = const [];
    _files.clear();
  }

  Future<void> _look() => _running ??= _run().whenComplete(() {
    _running = null;
    want(_wanted);
  });

  Future<void> _run() async {
    final round = _round;
    bool stale() => round != _round;
    while (!stale()) {
      final tracks = [
        for (final track in _wanted)
          if (!_asked.contains(track)) track,
      ];
      if (tracks.isEmpty) return;
      var found = const <MarkedSongFiles>[];
      try {
        found = await find(tracks, stale);
      } on Object catch (_) {
        // The songs then offer what needs no file.
      }
      if (stale()) return;
      _asked.addAll(tracks);
      for (var i = 0; i < found.length; i++) {
        _files[tracks[i]] = found[i];
      }
      onFound();
    }
  }
}
