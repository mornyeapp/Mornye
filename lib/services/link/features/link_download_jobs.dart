import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/services/link/features/link_download_host.dart';
import 'package:mornye/services/link/features/link_downloads.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_permissions.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Most jobs a `downloads.jobs` snapshot or update carries.
const linkDownloadJobsLimit = 100;

/// One download request on the host, with all its tracks
/// ([LinkHostFeatures.downloadsJobs]), or the tracks of one request grouped
/// from an older host's flat list ([linkGroupDownloads]).
class LinkDownloadJob {
  const LinkDownloadJob({
    required this.id,
    required this.title,
    this.kind = '',
    this.cover = '',
    required this.status,
    this.total = 0,
    this.completed = 0,
    this.failed = 0,
    this.skipped = 0,
    this.current = '',
    this.createdAt,
    this.finishedAt,
    this.error,
  });

  final String id;
  final String title;

  /// `album`, `playlist`, `artist`, `track` or `tracks`; empty when unknown.
  final String kind;

  /// The cover's URL, empty when the host has none.
  final String cover;

  /// `queued`, `downloading`, `paused`, `completed`, `failed` or
  /// `cancelled`, lower case.
  final String status;

  final int total;
  final int completed;
  final int failed;

  /// Tracks the host left out, such as ones already in its library.
  final int skipped;

  /// The title of the track downloading now, empty when none.
  final String current;
  final DateTime? createdAt;
  final DateTime? finishedAt;
  final String? error;

  /// Tracks done one way or another.
  int get done => completed + failed + skipped;

  /// 0 to 1, or null without a track count.
  double? get progress => total > 0 ? (done / total).clamp(0, 1) : null;

  bool get queued => status == 'queued';
  bool get downloading => status == 'downloading';
  bool get paused => status == 'paused';
  bool get cancelled => status == 'cancelled';
  bool get hasFailed => status == 'failed';

  /// The host is done with the job and will not touch it again by itself.
  bool get finished => status == 'completed' || hasFailed || cancelled;

  bool get canPause => queued || downloading;
  bool get canResume => paused;
  bool get canCancel => queued || downloading || paused;
  bool get canRetry => hasFailed || cancelled || (finished && failed > 0);

  static const _statuses = {
    'queued': 'queued',
    'pending': 'queued',
    'waiting': 'queued',
    'downloading': 'downloading',
    'running': 'downloading',
    'paused': 'paused',
    'completed': 'completed',
    'done': 'completed',
    'failed': 'failed',
    'error': 'failed',
    'cancelled': 'cancelled',
    'canceled': 'cancelled',
  };

  static LinkDownloadJob? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    if (id is! String && id is! num) return null;
    final key = id.toString();
    if (key.isEmpty) return null;
    final status = json['status']?.toString().trim().toLowerCase() ?? '';
    final error = json['error'];
    return LinkDownloadJob(
      id: key,
      title: _text(json['title']),
      kind: _text(json['kind']).toLowerCase(),
      cover: _text(json['cover']),
      status: _statuses[status] ?? (status.isEmpty ? 'queued' : status),
      total: _count(json['total']),
      completed: _count(json['completed']),
      failed: _count(json['failed']),
      skipped: _count(json['skipped']),
      current: _text(json['current']),
      createdAt: _time(json['created_at'] ?? json['createdAt']),
      finishedAt: _time(json['finished_at'] ?? json['finishedAt']),
      error: error is String && error.trim().isNotEmpty ? error.trim() : null,
    );
  }

  static String _text(Object? value) =>
      value is String ? value.trim() : (value is num ? '$value' : '');

  static int _count(Object? value) =>
      value is num && value.isFinite && value > 0 ? value.toInt() : 0;

  /// Epoch seconds (the Python host), epoch milliseconds or ISO 8601.
  static DateTime? _time(Object? value) {
    if (value is num && value.isFinite && value > 0) {
      final ms = value > 1e11 ? value : value * 1000;
      return DateTime.fromMillisecondsSinceEpoch(ms.round(), isUtc: true);
    }
    if (value is String) return DateTime.tryParse(value.trim())?.toUtc();
    return null;
  }
}

/// The `jobs` of a `GET downloads?jobs=1` reply or a
/// `downloads.jobs.changed` message, at most [linkDownloadJobsLimit].
List<LinkDownloadJob> linkParseDownloadJobs(Object? json) {
  final jobs = json is Map ? json['jobs'] : null;
  if (jobs is! List) return const [];
  final seen = <String>{};
  return [
    for (final value in jobs.take(linkDownloadJobsLimit))
      if (LinkDownloadJob.fromJson(value) case final job? when seen.add(job.id))
        job,
  ];
}

/// Applies a `downloads.jobs.delta` [message] to [before], as
/// [linkApplyDownloadDelta] does for tracks. Null when the update is
/// malformed: the jobs need a fresh snapshot then.
List<LinkDownloadJob>? linkApplyDownloadJobDelta(
  List<LinkDownloadJob> before,
  Map<String, dynamic> message,
) {
  const limit = linkDownloadJobsLimit;
  final jobs = message['jobs'];
  final removed = message['removed'];
  final order = message['order'];
  if (jobs is! List ||
      removed is! List ||
      jobs.length > limit ||
      removed.length > limit ||
      (order != null && (order is! List || order.length > limit))) {
    return null;
  }
  final byId = {for (final job in before) job.id: job};
  for (final id in removed) {
    if (id is! String) return null;
    byId.remove(id);
  }
  final added = <String>[];
  for (final value in jobs) {
    final job = LinkDownloadJob.fromJson(value);
    if (job == null) return null;
    if (!byId.containsKey(job.id)) added.add(job.id);
    byId[job.id] = job;
  }
  if (byId.length > limit) return null;
  if (order == null) {
    // New jobs are the newest: they go first, as in a snapshot.
    final fresh = added.toSet();
    return [
      for (final id in added) byId[id]!,
      for (final job in byId.values)
        if (!fresh.contains(job.id)) job,
    ];
  }
  final ordered = <LinkDownloadJob>[];
  final seen = <String>{};
  for (final id in order as List) {
    if (id is! String || !seen.add(id)) return null;
    final job = byId[id];
    if (job == null) return null;
    ordered.add(job);
  }
  return ordered.length == byId.length ? ordered : null;
}

/// The jobs of an older host's flat track list, whose ids are
/// `<job>:<index>`: one job for each prefix, newest first. A track without
/// a prefix is a job of its own.
List<LinkDownloadJob> linkGroupDownloads(List<LinkDesktopDownload> items) {
  final groups = <String, List<LinkDesktopDownload>>{};
  for (final item in items) {
    final cut = item.id.lastIndexOf(':');
    final job = cut > 0 ? item.id.substring(0, cut) : item.id;
    (groups[job] ??= []).add(item);
  }
  // The flat list runs oldest to newest.
  return [
    for (final entry in groups.entries.toList().reversed)
      _groupedJob(entry.key, entry.value),
  ];
}

LinkDownloadJob _groupedJob(String id, List<LinkDesktopDownload> tracks) {
  var completed = 0;
  var failed = 0;
  var skipped = 0;
  var queued = false;
  LinkDesktopDownload? current;
  for (final track in tracks) {
    if (track.failed) {
      failed++;
    } else if (track.status == 'skipped' || track.status == 'exists') {
      skipped++;
    } else if (track.finished) {
      completed++;
    } else if (track.status == 'downloading' || (track.progress ?? 0) > 0) {
      current ??= track;
    } else {
      queued = true;
    }
  }
  final first = tracks.first.title;
  return LinkDownloadJob(
    id: id,
    title: tracks.length > 1 && first.isNotEmpty
        ? '$first + ${tracks.length - 1}'
        : first,
    kind: tracks.length > 1 ? 'tracks' : 'track',
    status: current != null
        ? 'downloading'
        : queued
        ? 'queued'
        : failed > 0 && completed == 0 && skipped == 0
        ? 'failed'
        : 'completed',
    total: tracks.length,
    completed: completed,
    failed: failed,
    skipped: skipped,
    current: current?.title ?? '',
  );
}

/// [jobs] as the Devices sheet lists downloads, one row per job, for a host
/// with [LinkHostFeatures.downloadsJobs]. Such a host sends a phone either
/// jobs or the flat track list, never both, so the sheet reads jobs there
/// too. The row's second line names the track downloading.
List<LinkDesktopDownload> linkDownloadsFromJobs(List<LinkDownloadJob> jobs) => [
  for (final job in jobs)
    LinkDesktopDownload(
      id: job.id,
      title: job.title,
      artist: job.downloading ? job.current : '',
      status: job.status == 'completed'
          ? 'completed'
          : job.hasFailed || job.cancelled
          ? 'failed'
          : job.downloading
          ? 'downloading'
          // Paused shows as queued, as the flat list says it.
          : 'queued',
      progress: job.finished ? null : job.progress,
    ),
];

/// The download jobs of one paired host.
class LinkDownloadJobsState {
  const LinkDownloadJobsState({
    this.enabled = false,
    this.controls = false,
    this.connection = LinkConnectionState.disconnected,
    this.jobs = const [],
    this.hidden = const {},
    this.loading = false,
    this.error,
  });

  /// The host downloads for the phone ([LinkHostFeatures.downloads]).
  final bool enabled;

  /// The host lists whole jobs and pauses, resumes, cancels and retries
  /// them ([LinkHostFeatures.downloadsJobs]). Without it [jobs] are grouped
  /// from the flat track list and have no actions.
  final bool controls;

  final LinkConnectionState connection;

  /// Every job the host reported, newest first.
  final List<LinkDownloadJob> jobs;

  /// Finished jobs the person removed from the list on this phone. The host
  /// keeps them.
  final Set<String> hidden;

  /// The first read is still running.
  final bool loading;

  /// The last read failed with this error.
  final Object? error;

  /// [jobs] without the hidden ones. A hidden job that runs again, retried
  /// from another device, shows again.
  List<LinkDownloadJob> get visible => [
    for (final job in jobs)
      if (!job.finished || !hidden.contains(job.id)) job,
  ];

  LinkDownloadJobsState copyWith({
    LinkConnectionState? connection,
    List<LinkDownloadJob>? jobs,
    Set<String>? hidden,
    bool? loading,
    Object? error,
    bool clearError = false,
  }) => LinkDownloadJobsState(
    enabled: enabled,
    controls: controls,
    connection: connection ?? this.connection,
    jobs: jobs ?? this.jobs,
    hidden: hidden ?? this.hidden,
    loading: loading ?? this.loading,
    error: clearError ? null : error ?? this.error,
  );
}

/// The shared-preferences key of the jobs hidden for [serverId].
String linkHiddenDownloadJobsKey(String serverId) =>
    'link_download_hidden_jobs.$serverId';

/// The download jobs of the paired host [serverId], whether or not it is
/// the host that plays: `GET downloads` (with `jobs=1` when the host has
/// [LinkHostFeatures.downloadsJobs]), then `downloads.subscribe` and its
/// pushes. On an older host the flat track list is grouped by job.
class LinkDownloadJobs extends Notifier<LinkDownloadJobsState> {
  LinkDownloadJobs(this.serverId);

  final String serverId;

  LinkClientApi? _client;
  var _generation = 0;
  var _refreshRequest = 0;
  var _pushes = 0;

  /// A snapshot arrived, so deltas apply.
  var _ready = false;

  /// The flat list an older host pushes, kept to apply its deltas.
  List<LinkDesktopDownload> _tracks = const [];

  @override
  LinkDownloadJobsState build() {
    _generation++;
    _ready = false;
    _tracks = const [];
    final client = _client = ref.watch(linkDownloadClientProvider(serverId));
    if (client == null || !linkHostsDownloads(client.server)) {
      return const LinkDownloadJobsState();
    }
    final controls =
        client.server.features?.contains(LinkHostFeatures.downloadsJobs) ??
        false;
    final messages = client.messages.listen((message) {
      if (_client == client) _onMessage(message);
    });
    final connections = client.connectionStates.listen((connection) {
      if (!ref.mounted || _client != client) return;
      _generation++;
      _ready = false;
      state = state.copyWith(connection: connection);
      if (connection == LinkConnectionState.connected) unawaited(refresh());
    });
    // The queue the host held back comes again once its owner allows it.
    final regranted = linkOnRegranted(client, const {
      LinkPermission.transfers,
    }, () => _client == client && ref.mounted ? unawaited(refresh()) : null);
    ref.onDispose(() {
      _generation++;
      unawaited(messages.cancel());
      unawaited(connections.cancel());
      unawaited(regranted?.cancel());
      // The subscription stays: the host sends this phone one download
      // stream, and on this host the Devices sheet reads jobs as well
      // (linkDownloadsFromJobs).
    });
    unawaited(_loadHidden());
    if (client.connectionState == LinkConnectionState.connected) {
      Future.microtask(refresh);
    }
    return LinkDownloadJobsState(
      enabled: true,
      controls: controls,
      connection: client.connectionState,
      loading: client.connectionState == LinkConnectionState.connected,
    );
  }

  Future<void> _loadHidden() async {
    final preferences = await SharedPreferences.getInstance();
    final hidden = preferences.getStringList(
      linkHiddenDownloadJobsKey(serverId),
    );
    if (!ref.mounted || hidden == null || hidden.isEmpty) return;
    state = state.copyWith(hidden: {...state.hidden, ...hidden});
  }

  Future<void> _saveHidden(Set<String> hidden) async {
    final preferences = await SharedPreferences.getInstance();
    final key = linkHiddenDownloadJobsKey(serverId);
    if (hidden.isEmpty) {
      await preferences.remove(key);
    } else {
      await preferences.setStringList(key, hidden.toList());
    }
  }

  void _onMessage(Map<String, dynamic> message) {
    if (!ref.mounted || !state.enabled) return;
    final controls = state.controls;
    switch (message['type']) {
      case LinkMessageTypes.downloadsJobsChanged when controls:
        _ready = true;
        _snapshot(linkParseDownloadJobs(message));
      case LinkMessageTypes.downloadsJobsDelta when controls:
        if (!_ready) return;
        final jobs = linkApplyDownloadJobDelta(state.jobs, message);
        if (jobs == null) return _resubscribe();
        _pushes++;
        state = state.copyWith(jobs: jobs);
      case LinkMessageTypes.downloadsChanged when !controls:
        _ready = true;
        _tracks = linkParseDownloads(message);
        _snapshot(linkGroupDownloads(_tracks));
      case LinkMessageTypes.downloadsDelta when !controls:
        if (!_ready) return;
        final tracks = linkApplyDownloadDelta(_tracks, message);
        if (tracks == null) return _resubscribe();
        _tracks = tracks;
        _pushes++;
        state = state.copyWith(jobs: linkGroupDownloads(tracks));
    }
  }

  /// Takes a whole list of [jobs]. Hidden jobs the host no longer lists are
  /// forgotten, so the hidden list stays as short as the host's.
  void _snapshot(List<LinkDownloadJob> jobs) {
    _pushes++;
    final ids = {for (final job in jobs) job.id};
    final hidden = state.hidden.where(ids.contains).toSet();
    final pruned = hidden.length != state.hidden.length;
    state = state.copyWith(jobs: jobs, hidden: hidden, loading: false);
    if (pruned) unawaited(_saveHidden(hidden));
  }

  void _resubscribe() {
    _ready = false;
    _subscribe(_client);
  }

  void _subscribe(LinkClientApi? client) {
    if (client == null ||
        client.connectionState != LinkConnectionState.connected) {
      return;
    }
    client.send({
      'type': LinkMessageTypes.downloadsSubscribe,
      if (state.controls) 'jobs': 1 else 'deltas': 1,
    });
  }

  /// Reads the host's jobs again and subscribes to their changes.
  Future<void> refresh() async {
    final client = _client;
    if (client == null || !ref.mounted || !state.enabled) return;
    final controls = state.controls;
    final generation = _generation;
    final request = ++_refreshRequest;
    bool current() =>
        ref.mounted &&
        _client == client &&
        _generation == generation &&
        _refreshRequest == request;
    final pushes = _pushes;
    try {
      final reply = await client.get(
        LinkOps.downloads,
        controls ? const {'jobs': '1'} : const {},
      );
      if (!current()) return;
      if (_pushes == pushes) {
        if (controls) {
          _snapshot(linkParseDownloadJobs(reply));
        } else {
          _tracks = linkParseDownloads(reply);
          _snapshot(linkGroupDownloads(_tracks));
        }
      }
      state = state.copyWith(loading: false, clearError: true);
    } on Object catch (error) {
      if (!current()) return;
      state = state.copyWith(loading: false, error: error);
    } finally {
      if (current()) _subscribe(client);
    }
  }

  /// Sends [action] ([LinkDownloadJobActions]) for [jobId] and shows the job
  /// the host returns. Does nothing on a host without
  /// [LinkHostFeatures.downloadsJobs]; rethrows the host's error.
  Future<LinkDownloadJob?> act(String jobId, String action) async {
    final client = _client;
    if (client == null || !state.controls) return null;
    final reply = await client.post(LinkOps.downloadJob(jobId, action), {});
    final job = LinkDownloadJob.fromJson(reply);
    if (job == null || !ref.mounted || _client != client) return job;
    state = state.copyWith(
      jobs: [
        for (final before in state.jobs) before.id == job.id ? job : before,
      ],
    );
    return job;
  }

  Future<LinkDownloadJob?> pause(String jobId) =>
      act(jobId, LinkDownloadJobActions.pause);

  Future<LinkDownloadJob?> resume(String jobId) =>
      act(jobId, LinkDownloadJobActions.resume);

  Future<LinkDownloadJob?> cancel(String jobId) =>
      act(jobId, LinkDownloadJobActions.cancel);

  Future<LinkDownloadJob?> retry(String jobId) =>
      act(jobId, LinkDownloadJobActions.retry);

  /// "Remove completed": hides the finished jobs on this phone only. The
  /// host keeps them.
  Future<void> hideFinished() => _hide([
    for (final job in state.jobs)
      if (job.finished) job.id,
  ]);

  /// Hides the job [jobId] on this phone only, once it finished.
  Future<void> hide(String jobId) => _hide([jobId]);

  Future<void> _hide(Iterable<String> ids) async {
    final hidden = {...state.hidden, ...ids};
    if (hidden.length == state.hidden.length) return;
    state = state.copyWith(hidden: hidden);
    await _saveHidden(hidden);
  }
}

/// The download jobs of the paired host [serverId].
final linkDownloadJobsProvider = NotifierProvider.autoDispose
    .family<LinkDownloadJobs, LinkDownloadJobsState, String>(
      LinkDownloadJobs.new,
    );

/// The jobs of the host that runs the phone's downloads
/// ([linkDownloadHostIdProvider]); empty when none does.
final linkActiveDownloadJobsProvider =
    Provider.autoDispose<LinkDownloadJobsState>((ref) {
      final serverId = ref.watch(linkDownloadHostIdProvider);
      if (serverId == null) return const LinkDownloadJobsState();
      return ref.watch(linkDownloadJobsProvider(serverId));
    });
