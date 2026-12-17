import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:mornye/services/connectivity_monitor.dart';
import 'package:mornye/services/media_progress.dart';
import 'package:mornye/services/folder_path_template.dart';
import 'package:mornye/services/notification_service.dart';
import 'package:mornye/services/podcasts/podcast_database.dart';
import 'package:mornye/services/podcasts/podcast_feed_parser.dart';
import 'package:mornye/services/podcasts/podcast_folder.dart';
import 'package:mornye/services/podcasts/podcast_models.dart';
import 'package:mornye/utils/mime_utils.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

enum PodcastDownloadPhase { none, queued, running, done, failed }

enum PodcastDownloadFailure {
  /// The connection failed, stalled or ended early. A retry resumes.
  network,

  /// The server answered with an error status.
  httpStatus,

  /// The server sent a web page instead of audio.
  notAudio,

  /// The file could not be written, as on a full disk.
  storage,
}

/// Where one episode's download stands.
@immutable
class PodcastDownloadState {
  const PodcastDownloadState({
    this.phase = PodcastDownloadPhase.none,
    this.received = 0,
    this.total,
    this.failure,
    this.status,
    this.path,
    this.waitingForWifi = false,
  });

  static const none = PodcastDownloadState();

  final PodcastDownloadPhase phase;
  final int received;

  /// Null while the length is unknown.
  final int? total;
  final PodcastDownloadFailure? failure;

  /// The HTTP status of an [PodcastDownloadFailure.httpStatus] failure.
  final int? status;

  /// The finished file.
  final String? path;

  /// Queued and held back by the Wi-Fi only download setting.
  final bool waitingForWifi;

  bool get isActive =>
      phase == PodcastDownloadPhase.queued ||
      phase == PodcastDownloadPhase.running;

  double? get fraction {
    if (phase == PodcastDownloadPhase.done) return 1;
    final length = total;
    if (length == null || length <= 0) return null;
    return (received / length).clamp(0.0, 1.0);
  }

  @override
  bool operator ==(Object other) =>
      other is PodcastDownloadState &&
      other.phase == phase &&
      other.received == received &&
      other.total == total &&
      other.failure == failure &&
      other.status == status &&
      other.path == path &&
      other.waitingForWifi == waitingForWifi;

  @override
  int get hashCode => Object.hash(
    phase,
    received,
    total,
    failure,
    status,
    path,
    waitingForWifi,
  );
}

/// All episode downloads together.
@immutable
class PodcastDownloadsSummary {
  const PodcastDownloadsSummary({
    this.queued = 0,
    this.running = 0,
    this.waitingForWifi = false,
    this.received = 0,
    this.total = 0,
  });

  final int queued;
  final int running;
  final bool waitingForWifi;

  /// Bytes of the running downloads so far and in all, where known.
  final int received;
  final int total;

  bool get isIdle => queued == 0 && running == 0;

  @override
  bool operator ==(Object other) =>
      other is PodcastDownloadsSummary &&
      other.queued == queued &&
      other.running == running &&
      other.waitingForWifi == waitingForWifi &&
      other.received == received &&
      other.total == total;

  @override
  int get hashCode =>
      Object.hash(queued, running, waitingForWifi, received, total);
}

/// An open download answer: its status, headers and body bytes.
class PodcastByteResponse {
  const PodcastByteResponse({
    required this.status,
    required this.headers,
    required this.body,
  });

  final int status;

  /// Header names in lower case.
  final Map<String, String> headers;
  final Stream<List<int>> body;
}

typedef PodcastByteOpener =
    Future<PodcastByteResponse> Function(
      Uri url, {
      Map<String, String> headers,
    });

/// Opens [url] with `package:http`, following redirects.
PodcastByteOpener httpPodcastByteOpener([http.Client? client]) {
  final shared = client ?? http.Client();
  return (url, {headers = const {}}) async {
    // Podcast analytics and ad services can add several hops before the CDN.
    final request = http.Request('GET', url)
      ..maxRedirects = 10
      ..headers.addAll(headers);
    final response = await shared
        .send(request)
        .timeout(const Duration(seconds: 20));
    return PodcastByteResponse(
      status: response.statusCode,
      headers: response.headers,
      body: response.stream,
    );
  };
}

/// Downloads episodes to `<root>/podcasts/<show hash>/<episode hash>.<ext>`,
/// at most [maxRunning] at a time. Each one is written to a `.part` file
/// that a later attempt resumes with a range request. With a [folder] set,
/// a finished file moves to `<folder>/<show title>/<episode title>.<ext>`.
class PodcastDownloads {
  PodcastDownloads({
    PodcastDatabase? database,
    PodcastByteOpener? open,
    Future<Directory> Function()? root,
    Future<List<ConnectivityResult>> Function()? connectivity,
    Stream<List<ConnectivityResult>>? connectivityChanges,
    Future<void> Function(String title)? beginWork,
    Future<void> Function()? endWork,
    MediaProgressStore? progress,
    PodcastFolderWriter? folderWriter,
    this.maxRunning = 2,
    this.idleTimeout = const Duration(seconds: 60),
  }) : _database = database ?? PodcastDatabase.instance,
       _open = open ?? httpPodcastByteOpener(),
       _root = root ?? getApplicationSupportDirectory,
       _connectivity = connectivity,
       _connectivityChanges = connectivityChanges,
       _beginWork = beginWork ?? _beginBackgroundWork,
       _endWork = endWork ?? _endBackgroundWork,
       _progress = progress ?? MediaProgressStore.instance,
       _files = folderWriter ?? const PodcastFolderWriter();

  static final instance = PodcastDownloads();

  /// The kind of the Android foreground work that keeps downloads alive.
  static const workKind = 'podcast_download';

  final PodcastDatabase _database;
  final PodcastByteOpener _open;
  final Future<Directory> Function() _root;
  final Future<List<ConnectivityResult>> Function()? _connectivity;
  final Stream<List<ConnectivityResult>>? _connectivityChanges;
  final Future<void> Function(String title) _beginWork;
  final Future<void> Function() _endWork;
  final MediaProgressStore _progress;
  final PodcastFolderWriter _files;
  final int maxRunning;
  final Duration idleTimeout;

  /// The app's `podcastFolder`: empty keeps finished files in the app's own
  /// folder. Files already saved stay where they are when it changes.
  String folder = '';
  Future<Object?> _placing = Future.value();

  final _states = <String, ValueNotifier<PodcastDownloadState>>{};
  final _summary = ValueNotifier(const PodcastDownloadsSummary());
  final _queue = <_Job>[];
  final _running = <String, _Job>{};
  final _idle = <Completer<void>>[];
  String _networkMode = 'any';
  bool _pumping = false;
  bool _pumpAgain = false;
  bool _workHeld = false;
  bool _waitingForWifi = false;
  StreamSubscription<List<ConnectivityResult>>? _networkWatch;
  Future<void>? _loaded;

  /// The app's `downloadNetworkMode`: `any` or `wifi_only`.
  String get networkMode => _networkMode;

  set networkMode(String mode) {
    if (mode == _networkMode) return;
    _networkMode = mode;
    if (mode != 'wifi_only') {
      _waitingForWifi = false;
      for (final job in _queue) {
        _set(
          job.episode.id,
          _state(job.episode.id).copy(waitingForWifi: false),
        );
      }
    }
    unawaited(_pump());
  }

  ValueListenable<PodcastDownloadsSummary> get summary => _summary;

  /// The download of [episodeId]; stays the same listenable for its life.
  ValueListenable<PodcastDownloadState> stateOf(String episodeId) => _states
      .putIfAbsent(episodeId, () => ValueNotifier(PodcastDownloadState.none));

  PodcastDownloadState _state(String id) =>
      _states[id]?.value ?? PodcastDownloadState.none;

  /// Rises when a download changes phase, not on byte progress.
  ValueListenable<int> get changes => _changes;
  final _changes = ValueNotifier<int>(0);

  /// The current state of [episodeId] without keeping a listenable.
  PodcastDownloadState current(String episodeId) => _state(episodeId);

  void _set(String id, PodcastDownloadState state) {
    final notifier = _states[id];
    final before = notifier?.value.phase ?? PodcastDownloadPhase.none;
    if (notifier == null) {
      _states[id] = ValueNotifier(state);
    } else {
      notifier.value = state;
    }
    if (before != state.phase) _changes.value++;
  }

  /// Reads saved downloads once: finished ones whose file still exists, and
  /// queued ones, which start again where their `.part` file stopped.
  Future<void> load() => _loaded ??= _load();

  Future<void> _load() async {
    for (final record in await _database.downloads()) {
      final id = record.id;
      switch (record.downloadState) {
        case 'done':
          final path = record.downloadedPath;
          final size = path == null ? null : await _files.size(path);
          if (path != null && size != null) {
            _set(
              id,
              PodcastDownloadState(
                phase: PodcastDownloadPhase.done,
                path: path,
                received: size,
              ),
            );
          } else {
            await _database.setDownload(id);
          }
        case 'queued':
          if (!_running.containsKey(id) && !_queue.any((j) => j.id == id)) {
            _queue.add(_Job(record.episode));
            _set(
              id,
              const PodcastDownloadState(phase: PodcastDownloadPhase.queued),
            );
          }
        case 'failed':
          _set(
            id,
            const PodcastDownloadState(
              phase: PodcastDownloadPhase.failed,
              failure: PodcastDownloadFailure.network,
            ),
          );
      }
    }
    await _pump();
  }

  /// The finished file of [episodeId], when it still exists.
  Future<String?> downloadedPath(String episodeId) async {
    final state = _state(episodeId);
    final path = state.phase == PodcastDownloadPhase.done
        ? state.path
        : (await _database.episode(episodeId))?.downloadedPath;
    if (path == null || !await _files.exists(path)) return null;
    return path;
  }

  /// The folder of [showId]'s downloads.
  Future<Directory> showDirectory(String showId) async => Directory(
    p.join((await _root()).path, 'podcasts', podcastShowHash(showId)),
  );

  /// Where [episode] is saved once complete.
  Future<File> fileFor(PodcastEpisode episode) async {
    final folder = await showDirectory(episode.showId);
    return File(
      p.join(
        folder.path,
        '${podcastEpisodeHash(episode.id)}.${podcastFileExtension(episode)}',
      ),
    );
  }

  /// Queues [episode]. A finished or active download is left alone.
  Future<void> enqueue(PodcastEpisode episode) async {
    final id = episode.id;
    final current = _state(id);
    if (current.isActive || _running.containsKey(id)) return;
    if (current.phase == PodcastDownloadPhase.done &&
        await downloadedPath(id) != null) {
      return;
    }
    _queue.add(_Job(episode));
    _set(id, const PodcastDownloadState(phase: PodcastDownloadPhase.queued));
    await _database.setDownload(id, state: 'queued');
    await _pump();
  }

  /// Stops and forgets the download of [episodeId], its partial file too.
  Future<void> cancel(String episodeId) async {
    _Job? job = _running[episodeId];
    if (job != null) {
      job.stop(_Stop.cancel);
    } else {
      final index = _queue.indexWhere((j) => j.id == episodeId);
      if (index < 0) return;
      job = _queue.removeAt(index);
    }
    await _deletePart(job.episode);
    _set(episodeId, PodcastDownloadState.none);
    await _database.setDownload(episodeId);
    _publish();
    await _pump();
  }

  /// Deletes the download of [episode], finished or not.
  Future<void> remove(PodcastEpisode episode) async {
    await cancel(episode.id);
    final file = await fileFor(episode);
    final saved = (await _database.episode(episode.id))?.downloadedPath;
    for (final path in {file.path, ?saved, ?_state(episode.id).path}) {
      await _deletePath(path);
    }
    await _deletePart(episode);
    _set(episode.id, PodcastDownloadState.none);
    await _database.setDownload(episode.id);
  }

  /// Stops and deletes every download of [showId], as when it is unfollowed.
  Future<void> removeShow(String showId) async {
    final ids = [
      for (final job in [..._queue, ..._running.values])
        if (job.episode.showId == showId) job.id,
    ];
    for (final id in ids) {
      await cancel(id);
    }
    // Files saved to the listener's folder live outside the show folder.
    final saved = await _database.downloadedPathsOfShow(showId);
    for (final path in saved.values) {
      await _deletePath(path);
    }
    for (final entry in _states.entries) {
      final hash = podcastShowHash(showId);
      if (entry.key.startsWith('episode:$hash:')) {
        entry.value.value = PodcastDownloadState.none;
      }
    }
    final folder = await showDirectory(showId);
    try {
      if (await folder.exists()) await folder.delete(recursive: true);
    } on FileSystemException catch (error) {
      debugPrint('Podcast folder could not be deleted: $error');
    }
  }

  /// Deletes the downloads of episodes the progress store marks finished.
  /// Returns how many were deleted.
  Future<int> removePlayed() async {
    final records = await _database.downloads(state: 'done');
    final byShow = <String, List<PodcastEpisodeRecord>>{};
    for (final record in records) {
      (byShow[record.episode.showId] ??= []).add(record);
    }
    var removed = 0;
    for (final entry in byShow.entries) {
      final progress = await _progress.forCollection(entry.key);
      for (final record in entry.value) {
        if (progress[record.id]?.finished ?? false) {
          await remove(record.episode);
          removed++;
        }
      }
    }
    return removed;
  }

  /// Bytes all episode downloads take on disk, partial files and those in
  /// the listener's folder included.
  Future<int> sizeOnDisk() async {
    final folder = Directory(p.join((await _root()).path, 'podcasts'));
    var total = 0;
    if (await folder.exists()) {
      await for (final entity in folder.list(recursive: true)) {
        if (entity is File) {
          try {
            total += await entity.length();
          } on FileSystemException {
            // Removed while counting.
          }
        }
      }
    }
    for (final record in await _database.downloads(state: 'done')) {
      final path = record.downloadedPath;
      if (path == null || p.isWithin(folder.path, path)) continue;
      total += await _files.size(path) ?? 0;
    }
    return total;
  }

  /// Completes once nothing is queued or running.
  Future<void> whenIdle() {
    if (_queue.isEmpty && _running.isEmpty) return Future.value();
    final waiter = Completer<void>();
    _idle.add(waiter);
    return waiter.future;
  }

  Future<bool> _networkAllows() async {
    if (_networkMode != 'wifi_only') return true;
    try {
      final results =
          await (_connectivity ?? ConnectivityMonitor.instance.check)();
      return _onWifi(results);
    } catch (error) {
      debugPrint('Podcast downloads could not read the network: $error');
      return true;
    }
  }

  static bool _onWifi(List<ConnectivityResult> results) =>
      results.contains(ConnectivityResult.wifi) ||
      results.contains(ConnectivityResult.ethernet);

  /// Follows the network while downloads wait for Wi-Fi or run on it.
  void _watchNetwork() {
    if (_networkWatch != null) return;
    final changes =
        _connectivityChanges ?? ConnectivityMonitor.instance.changes;
    _networkWatch = changes.listen((results) {
      if (_networkMode != 'wifi_only') return;
      if (_onWifi(results)) {
        unawaited(_pump());
      } else {
        for (final job in [..._running.values]) {
          job.stop(_Stop.pause);
        }
      }
    }, onError: (Object _) {});
  }

  void _stopWatchingNetwork() {
    unawaited(_networkWatch?.cancel());
    _networkWatch = null;
  }

  Future<void> _pump() async {
    if (_pumping) {
      _pumpAgain = true;
      return;
    }
    _pumping = true;
    try {
      do {
        _pumpAgain = false;
        while (_running.length < maxRunning && _queue.isNotEmpty) {
          if (!await _networkAllows()) {
            _waitingForWifi = true;
            for (final job in _queue) {
              _set(job.id, _state(job.id).copy(waitingForWifi: true));
            }
            break;
          }
          _waitingForWifi = false;
          final job = _queue.removeAt(0);
          _running[job.id] = job;
          unawaited(_runJob(job));
        }
      } while (_pumpAgain);
    } finally {
      _pumping = false;
    }
    if (_networkMode == 'wifi_only' &&
        (_queue.isNotEmpty || _running.isNotEmpty)) {
      _watchNetwork();
    } else {
      _stopWatchingNetwork();
    }
    _publish();
    await _updateWork();
  }

  void _publish() {
    var received = 0;
    var total = 0;
    for (final job in _running.values) {
      final state = _state(job.id);
      received += state.received;
      total += state.total ?? 0;
    }
    _summary.value = PodcastDownloadsSummary(
      queued: _queue.length,
      running: _running.length,
      waitingForWifi: _waitingForWifi && _queue.isNotEmpty,
      received: received,
      total: total,
    );
    if (_queue.isEmpty && _running.isEmpty) {
      for (final waiter in _idle) {
        if (!waiter.isCompleted) waiter.complete();
      }
      _idle.clear();
    }
  }

  Future<void> _updateWork() async {
    final busy = _running.isNotEmpty;
    if (busy && !_workHeld) {
      _workHeld = true;
      await _beginWork(_running.values.first.episode.title);
    } else if (!busy && _workHeld) {
      _workHeld = false;
      await _endWork();
    }
  }

  Future<void> _runJob(_Job job) async {
    try {
      await _transfer(job, retry: true);
    } finally {
      _running.remove(job.id);
      if (job.stopped == _Stop.pause) {
        _queue.insert(0, _Job(job.episode));
        _set(
          job.id,
          _state(
            job.id,
          ).copy(phase: PodcastDownloadPhase.queued, waitingForWifi: true),
        );
      }
      _publish();
      await _pump();
    }
  }

  Future<void> _transfer(_Job job, {required bool retry}) async {
    final episode = job.episode;
    final id = episode.id;
    final target = await fileFor(episode);
    final part = File('${target.path}.part');
    IOSink? sink;
    try {
      await part.parent.create(recursive: true);
      var offset = await part.exists() ? await part.length() : 0;
      final url = Uri.parse(episode.audioUrl);
      final response = await _open(
        url,
        headers: {
          'User-Agent': podcastUserAgent,
          if (offset > 0) 'Range': 'bytes=$offset-',
        },
      );
      if (job.stopped != null) return;
      final status = response.status;
      final headers = response.headers;
      if (status == 416 && offset > 0) {
        unawaited(response.body.listen(null).cancel());
        final whole = _rangeTotal(headers['content-range']);
        if (whole != null && whole == offset) {
          await _finish(job, part, target, offset);
          return;
        }
        await _deleteFile(part);
        if (retry) return await _transfer(job, retry: false);
        return await _fail(
          job,
          PodcastDownloadFailure.httpStatus,
          status: status,
        );
      }
      var append = false;
      if (status == 206 && offset > 0) {
        final start = _rangeStart(headers['content-range']);
        if (start != offset) {
          unawaited(response.body.listen(null).cancel());
          await _deleteFile(part);
          if (retry) return await _transfer(job, retry: false);
          return await _fail(
            job,
            PodcastDownloadFailure.httpStatus,
            status: status,
          );
        }
        append = true;
      } else if (status == 200 || status == 206) {
        offset = 0;
      } else {
        unawaited(response.body.listen(null).cancel());
        return await _fail(
          job,
          PodcastDownloadFailure.httpStatus,
          status: status,
        );
      }
      final type = headers['content-type']?.toLowerCase() ?? '';
      if (type.startsWith('text/html')) {
        unawaited(response.body.listen(null).cancel());
        return await _fail(
          job,
          PodcastDownloadFailure.notAudio,
          status: status,
        );
      }
      final length = int.tryParse(headers['content-length'] ?? '');
      final total =
          _rangeTotal(headers['content-range']) ??
          (length == null ? episode.sizeBytes : length + offset);
      sink = part.openWrite(mode: append ? FileMode.append : FileMode.write);
      var received = offset;
      var lastPublished = DateTime.fromMillisecondsSinceEpoch(0);
      _set(
        id,
        PodcastDownloadState(
          phase: PodcastDownloadPhase.running,
          received: received,
          total: total,
        ),
      );
      final ended = await job.consume(response.body, idleTimeout, (chunk) {
        sink!.add(chunk);
        received += chunk.length;
        final now = DateTime.now();
        if (now.difference(lastPublished) >=
            const Duration(milliseconds: 250)) {
          lastPublished = now;
          _set(
            id,
            PodcastDownloadState(
              phase: PodcastDownloadPhase.running,
              received: received,
              total: total,
            ),
          );
          _publish();
        }
      });
      await sink.flush();
      await sink.close();
      sink = null;
      if (job.stopped != null) return;
      // A stall, an error or a body shorter than announced: the part stays
      // for a resume.
      if (ended != null ||
          (total != null && length != null && received < total)) {
        return await _fail(
          job,
          PodcastDownloadFailure.network,
          received: received,
        );
      }
      await _finish(job, part, target, received);
    } on FileSystemException {
      return _fail(job, PodcastDownloadFailure.storage);
    } on Exception {
      if (job.stopped != null) return;
      return _fail(job, PodcastDownloadFailure.network);
    } finally {
      try {
        await sink?.close();
      } on Object {
        // Already failed above.
      }
    }
  }

  Future<void> _finish(_Job job, File part, File target, int size) async {
    if (await target.exists()) await target.delete();
    await part.rename(target.path);
    final path = await _place(job.episode, target);
    _set(
      job.id,
      PodcastDownloadState(
        phase: PodcastDownloadPhase.done,
        received: size,
        total: size,
        path: path,
      ),
    );
    await _database.setDownload(job.id, state: 'done', path: path);
  }

  /// Moves [file] into the listener's [folder] when one is set. A folder
  /// that cannot take it leaves the file in the app's own folder.
  Future<String> _place(PodcastEpisode episode, File file) {
    // One at a time, so two episodes of one title get distinct names.
    final placed = _placing.then((_) => _placeNow(episode, file));
    _placing = placed;
    return placed;
  }

  Future<String> _placeNow(PodcastEpisode episode, File file) async {
    final destination = folder;
    if (destination.isEmpty) return file.path;
    final name = podcastEpisodeFileName(episode);
    try {
      final show = await _database.show(episode.showId);
      return await _files.place(
        file,
        folder: destination,
        showName: FolderPathTemplate.sanitizeComponent(show?.title ?? ''),
        fileName: name,
        mimeType: audioMimeTypeForPath(name),
      );
    } on Object catch (error) {
      debugPrint('Episode stays in the app folder: $error');
      return file.path;
    }
  }

  Future<void> _fail(
    _Job job,
    PodcastDownloadFailure failure, {
    int? status,
    int? received,
  }) async {
    _set(
      job.id,
      PodcastDownloadState(
        phase: PodcastDownloadPhase.failed,
        failure: failure,
        status: status,
        received: received ?? _state(job.id).received,
        total: _state(job.id).total,
      ),
    );
    await _database.setDownload(job.id, state: 'failed');
  }

  Future<void> _deletePart(PodcastEpisode episode) async {
    final target = await fileFor(episode);
    await _deleteFile(File('${target.path}.part'));
  }

  static Future<void> _deleteFile(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } on FileSystemException catch (error) {
      debugPrint('Podcast file could not be deleted: $error');
    }
  }

  /// Deletes [path], a file or a content URI in the listener's folder.
  Future<void> _deletePath(String path) async {
    try {
      await _files.delete(path);
    } on Object catch (error) {
      debugPrint('Podcast file could not be deleted: $error');
    }
  }

  static int? _rangeStart(String? header) {
    final match = RegExp(r'bytes\s+(\d+)-').firstMatch(header ?? '');
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  static int? _rangeTotal(String? header) {
    final match = RegExp(r'/(\d+)\s*$').firstMatch(header ?? '');
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  static Future<void> _beginBackgroundWork(String title) =>
      NotificationService().beginBackgroundWork(workKind, title: title);

  static Future<void> _endBackgroundWork() =>
      NotificationService().endBackgroundWork(workKind);
}

/// The file extension for [episode]: from its URL when that names an audio
/// extension, else from its mime type.
String podcastFileExtension(PodcastEpisode episode) {
  final fromUrl = podcastUrlExtension(episode.audioUrl);
  if (fromUrl != null && podcastAudioExtensions.contains(fromUrl)) {
    return fromUrl;
  }
  final mime = episode.mimeType?.toLowerCase() ?? '';
  return switch (mime) {
    'audio/mp4' || 'audio/x-m4a' || 'audio/m4a' || 'audio/aacp' => 'm4a',
    'audio/x-m4b' => 'm4b',
    'audio/aac' || 'audio/x-aac' => 'aac',
    'audio/ogg' || 'audio/vorbis' => 'ogg',
    'audio/opus' => 'opus',
    'audio/flac' || 'audio/x-flac' => 'flac',
    'audio/wav' || 'audio/x-wav' || 'audio/wave' => 'wav',
    _ => 'mp3',
  };
}

/// The readable file name of [episode] in the listener's folder.
String podcastEpisodeFileName(PodcastEpisode episode) =>
    '${FolderPathTemplate.sanitizeComponent(episode.title)}'
    '.${podcastFileExtension(episode)}';

enum _Stop { cancel, pause }

class _Job {
  _Job(this.episode);

  final PodcastEpisode episode;
  _Stop? stopped;
  StreamSubscription<List<int>>? _subscription;
  Completer<Object?>? _ended;

  String get id => episode.id;

  void stop(_Stop how) {
    stopped ??= how;
    unawaited(_subscription?.cancel());
    final ended = _ended;
    if (ended != null && !ended.isCompleted) ended.complete(null);
  }

  /// Feeds [body] to [onChunk]. Completes with null at the end or on a
  /// stop, else with the error or stall that ended it.
  Future<Object?> consume(
    Stream<List<int>> body,
    Duration idleTimeout,
    void Function(List<int> chunk) onChunk,
  ) {
    final ended = _ended = Completer<Object?>();
    Timer? idle;
    void arm() {
      idle?.cancel();
      idle = Timer(idleTimeout, () {
        unawaited(_subscription?.cancel());
        if (!ended.isCompleted) ended.complete(TimeoutException('stalled'));
      });
    }

    arm();
    _subscription = body.listen(
      (chunk) {
        arm();
        onChunk(chunk);
      },
      onError: (Object error) {
        unawaited(_subscription?.cancel());
        if (!ended.isCompleted) ended.complete(error);
      },
      onDone: () {
        if (!ended.isCompleted) ended.complete(null);
      },
      cancelOnError: true,
    );
    if (stopped != null) stop(stopped!);
    return ended.future.whenComplete(() => idle?.cancel());
  }
}

extension on PodcastDownloadState {
  PodcastDownloadState copy({
    PodcastDownloadPhase? phase,
    bool? waitingForWifi,
  }) => PodcastDownloadState(
    phase: phase ?? this.phase,
    received: received,
    total: total,
    failure: failure,
    status: status,
    path: path,
    waitingForWifi: waitingForWifi ?? this.waitingForWifi,
  );
}
