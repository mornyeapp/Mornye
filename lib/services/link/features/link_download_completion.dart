import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/l10n/supported_locales.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/app_navigation_service.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/link/features/link_download_host.dart';
import 'package:mornye/services/link/features/link_download_jobs.dart';
import 'package:mornye/services/link/features/link_downloads.dart';
import 'package:mornye/services/link/features/link_phone_features.dart';
import 'package:mornye/services/link/features/link_save_offline.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/link/link_transfers.dart';
import 'package:mornye/services/notification_service.dart';
import 'package:mornye/utils/logger.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _log = AppLogger('LinkDownloadCompletion');

// What the phone does once a download on the server finishes: the server's
// songs show in Library, a notice says so, and "Save offline" copies them to
// this phone.
//
// Everything this file needs from the download host and its jobs goes
// through the functions below, so a change there stays in one place.

/// The paired host that runs the phone's downloads, or null.
String? _watchDownloadHostId(Ref ref) => ref.watch(linkDownloadHostIdProvider);

/// The jobs of a paired host, by its serverId, kept subscribed while
/// listened.
final _downloadJobs = linkDownloadJobsProvider;

/// The live session of the paired host [serverId], or null.
LinkClientApi? _downloadClient(Ref ref, String serverId) =>
    ref.read(linkDownloadClientProvider(serverId));

/// The jobs of [state] when they are whole jobs from a host that announces
/// them, and loaded: null otherwise. A list grouped from an older host's
/// flat queue has no lasting job ids, so it starts no notice.
List<LinkDownloadJob>? _finishableJobs(LinkDownloadJobsState state) =>
    state.enabled && state.controls && !state.loading ? state.jobs : null;

/// How a job that finished on the host ended for the phone.
enum LinkDownloadJobOutcome {
  /// At least one song was downloaded: Library has something new.
  downloaded,

  /// Nothing was downloaded and some songs could not be found.
  failed,

  /// Nothing new: every song was on the server already, or the job was
  /// cancelled before any.
  nothingNew,
}

/// How [job] ended, or null while the host still works on it.
LinkDownloadJobOutcome? linkDownloadJobOutcome(LinkDownloadJob job) {
  if (!job.finished) return null;
  if (job.completed > 0) return LinkDownloadJobOutcome.downloaded;
  if (!job.cancelled && (job.hasFailed || job.failed > 0)) {
    return LinkDownloadJobOutcome.failed;
  }
  return LinkDownloadJobOutcome.nothingNew;
}

/// The key a finish of [job] is remembered by: the job and when it
/// finished, so the same finish counts once however often it is reported,
/// and a job retried later counts again when it finishes again.
String linkDownloadJobFinishKey(LinkDownloadJob job) {
  final finishedAt = job.finishedAt;
  return finishedAt == null
      ? job.id
      : '${job.id}@${finishedAt.millisecondsSinceEpoch}';
}

/// The finishes already handled for each host, kept on this phone.
abstract interface class LinkHandledDownloadJobs {
  /// The keys handled for [serverId], oldest first, or null when this phone
  /// never looked at that host's jobs.
  Future<List<String>?> load(String serverId);

  Future<void> save(String serverId, List<String> keys);
}

/// [LinkHandledDownloadJobs] in shared preferences, one list per host.
class LinkPreferencesHandledDownloadJobs implements LinkHandledDownloadJobs {
  const LinkPreferencesHandledDownloadJobs();

  static String key(String serverId) => 'link_download_handled_jobs.$serverId';

  @override
  Future<List<String>?> load(String serverId) async =>
      (await SharedPreferences.getInstance()).getStringList(key(serverId));

  @override
  Future<void> save(String serverId, List<String> keys) async {
    await (await SharedPreferences.getInstance()).setStringList(
      key(serverId),
      keys,
    );
  }
}

/// A job of the host [serverId] that has just finished, once.
typedef LinkFinishedDownloadJob = ({
  String serverId,
  LinkDownloadJob job,
  LinkDownloadJobOutcome outcome,
});

/// Finds the jobs that finished since the last look, once each, across
/// restarts: the finishes handled are kept per host in [store], at most
/// [limit] of them (more than a host lists, so a finish the host still
/// shows is not forgotten).
///
/// The first look at a host only records what finished before: those jobs
/// ran while this phone was not following that host, and a notice for each
/// would be noise.
class LinkDownloadFinishTracker {
  LinkDownloadFinishTracker({required this.store, this.limit = defaultLimit});

  /// Twice the jobs a host lists (`downloads.jobs`).
  static const defaultLimit = 2 * linkDownloadJobsLimit;

  final LinkHandledDownloadJobs store;
  final int limit;

  final _handled = <String, List<String>>{};
  Future<void> _last = Future.value();

  /// Takes the jobs the host [serverId] lists now and returns those that
  /// finished since the last call, oldest first. Calls run one after the
  /// other, so snapshots and updates in quick succession count a finish
  /// once.
  Future<List<LinkFinishedDownloadJob>> update(
    String serverId,
    List<LinkDownloadJob> jobs,
  ) {
    final result = _last.then((_) => _update(serverId, jobs));
    _last = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<List<LinkFinishedDownloadJob>> _update(
    String serverId,
    List<LinkDownloadJob> jobs,
  ) async {
    var handled = _handled[serverId];
    if (handled == null) {
      List<String>? stored;
      try {
        stored = await store.load(serverId);
      } on Object catch (error) {
        _log.w('Could not read the finished downloads: $error');
      }
      if (stored == null) {
        // The first look: what finished already is history.
        handled = _handled[serverId] = [
          for (final job in jobs.reversed)
            if (job.finished) linkDownloadJobFinishKey(job),
        ];
        await _save(serverId, handled);
        return const [];
      }
      handled = _handled[serverId] = [...stored];
    }
    final known = handled.toSet();
    final finished = <LinkFinishedDownloadJob>[];
    // The host lists the newest first.
    for (final job in jobs.reversed) {
      final outcome = linkDownloadJobOutcome(job);
      if (outcome == null) continue;
      final key = linkDownloadJobFinishKey(job);
      if (!known.add(key)) continue;
      handled.add(key);
      finished.add((serverId: serverId, job: job, outcome: outcome));
    }
    if (finished.isEmpty) return const [];
    if (handled.length > limit) {
      handled.removeRange(0, handled.length - limit);
    }
    await _save(serverId, handled);
    return finished;
  }

  Future<void> _save(String serverId, List<String> handled) async {
    try {
      await store.save(serverId, List.of(handled));
    } on Object catch (error) {
      _log.w('Could not keep the finished downloads: $error');
    }
  }
}

/// Where a finished download's notice goes.
abstract interface class LinkDownloadNotices {
  /// Whether the app is on screen, where a snackbar says it instead of a
  /// notification.
  bool get foreground;

  void snack(String message);

  /// Posts a notification; [key] tells notices of different jobs apart.
  Future<void> notify(String key, {required String title, String? body});
}

/// The notice for a finished job: a title, and the job's name as the body.
/// Null when [finished] says nothing worth a notice.
({String title, String? body})? linkDownloadFinishedNotice(
  AppLocalizations l10n,
  LinkFinishedDownloadJob finished,
  String hostName,
) {
  final job = finished.job;
  final title = switch (finished.outcome) {
    LinkDownloadJobOutcome.downloaded =>
      job.failed > 0
          ? l10n.linkServerDownloadPartial(job.completed, hostName, job.failed)
          : l10n.linkServerDownloadDone(job.completed, hostName),
    LinkDownloadJobOutcome.failed => l10n.linkServerDownloadFailed(hostName),
    LinkDownloadJobOutcome.nothingNew => null,
  };
  if (title == null) return null;
  return (title: title, body: job.title.isEmpty ? null : job.title);
}

/// Acts on the jobs [LinkDownloadFinishTracker] finds finished:
///
/// - when one brought songs, Library reads that host again ([rescan]),
///   unless the host says by itself that its catalog changed
///   (`catalog.changed`) within [catalogGrace]: the phone rescans on that
///   message already, and a host only sends it once its own scan has the
///   new files;
/// - while [noticesEnabled], a snackbar in the app or else a notification
///   says how it ended.
class LinkDownloadFinishHandler {
  LinkDownloadFinishHandler({
    required this.rescan,
    required this.notices,
    required this.noticesEnabled,
    required this.l10n,
    required this.hostName,
    this.catalogGrace = defaultCatalogGrace,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  /// Long enough for a server to notice the new files and scan them.
  static const defaultCatalogGrace = Duration(seconds: 45);

  /// Reads the Library of host [serverId] again.
  final Future<void> Function(String serverId) rescan;
  final LinkDownloadNotices notices;
  final bool Function() noticesEnabled;
  final AppLocalizations Function() l10n;

  /// The name of host [serverId] for the notice.
  final String Function(String serverId) hostName;
  final Duration catalogGrace;
  final DateTime Function() _now;

  final _catalogChanged = <String, DateTime>{};
  final _timers = <String, Timer>{};
  bool _disposed = false;

  /// The host [serverId] sent `catalog.changed`.
  void catalogChanged(String serverId) {
    if (_disposed) return;
    _catalogChanged[serverId] = _now();
    // The phone's own rescan on that message covers what finished before.
    _timers.remove(serverId)?.cancel();
  }

  void handle(List<LinkFinishedDownloadJob> finished) {
    if (_disposed) return;
    for (final job in finished) {
      if (job.outcome == LinkDownloadJobOutcome.downloaded) {
        _refreshLater(job.serverId);
      }
      _notice(job);
    }
  }

  void _refreshLater(String serverId) {
    final since = _now();
    // One rescan covers every job of the host that finished meanwhile.
    _timers.remove(serverId)?.cancel();
    _timers[serverId] = Timer(catalogGrace, () {
      _timers.remove(serverId);
      if (_disposed) return;
      final changed = _catalogChanged[serverId];
      if (changed != null && !changed.isBefore(since)) return;
      unawaited(
        rescan(serverId).catchError(
          (Object error) => _log.w('Could not read the server again: $error'),
        ),
      );
    });
  }

  void _notice(LinkFinishedDownloadJob finished) {
    if (!noticesEnabled()) return;
    final notice = linkDownloadFinishedNotice(
      l10n(),
      finished,
      hostName(finished.serverId),
    );
    if (notice == null) return;
    if (notices.foreground) {
      notices.snack(notice.title);
      return;
    }
    unawaited(
      notices
          .notify(
            '${finished.serverId}/${finished.job.id}',
            title: notice.title,
            body: notice.body,
          )
          .catchError(
            (Object error) => _log.w('Could not post the notice: $error'),
          ),
    );
  }

  void dispose() {
    _disposed = true;
    for (final timer in _timers.values) {
      timer.cancel();
    }
    _timers.clear();
  }
}

/// Settings → Mornye Link → "Server download alerts": whether a finished
/// download on the server shows a notice. On until turned off.
class LinkDownloadNoticesOption extends Notifier<bool> {
  static const preferenceKey = 'link_download_finished_notices';

  var _changed = false;

  @override
  bool build() {
    unawaited(_load());
    return true;
  }

  Future<void> _load() async {
    try {
      final saved = (await SharedPreferences.getInstance()).getBool(
        preferenceKey,
      );
      // A choice made while loading wins over the stored one.
      if (ref.mounted && !_changed && saved != null) state = saved;
    } on Object catch (error) {
      _log.w('Could not read the download alerts choice: $error');
    }
  }

  Future<void> setEnabled(bool enabled) async {
    _changed = true;
    state = enabled;
    try {
      await (await SharedPreferences.getInstance()).setBool(
        preferenceKey,
        enabled,
      );
    } on Object catch (error) {
      _log.w('Could not save the download alerts choice: $error');
    }
  }
}

final linkDownloadNoticesOptionProvider =
    NotifierProvider<LinkDownloadNoticesOption, bool>(
      LinkDownloadNoticesOption.new,
    );

/// The app's snackbars and notifications.
class LinkAppDownloadNotices implements LinkDownloadNotices {
  const LinkAppDownloadNotices();

  @override
  bool get foreground =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
      (AppNavigationService.rootNavigatorKey.currentContext?.mounted ?? false);

  @override
  void snack(String message) {
    final context = AppNavigationService.rootNavigatorKey.currentContext;
    if (context == null || !context.mounted) return;
    showAppSnackBar(context, content: Text(message));
  }

  @override
  Future<void> notify(String key, {required String title, String? body}) =>
      NotificationService().showLinkServerDownload(
        key: key,
        title: title,
        body: body,
      );
}

/// Where the finished jobs are kept; tests override it.
final linkHandledDownloadJobsProvider = Provider<LinkHandledDownloadJobs>(
  (ref) => const LinkPreferencesHandledDownloadJobs(),
);

/// Where the notices go; tests override it.
final linkDownloadNoticesProvider = Provider<LinkDownloadNotices>(
  (ref) => const LinkAppDownloadNotices(),
);

/// How long a finished job waits for the host's own `catalog.changed`
/// before the phone reads the host's Library again; tests override it.
final linkDownloadCatalogGraceProvider = Provider<Duration>(
  (ref) => LinkDownloadFinishHandler.defaultCatalogGrace,
);

/// The paired host [serverId], from its live session or the paired list.
LinkServerRecord? _pairedServer(Ref ref, String serverId) =>
    _downloadClient(ref, serverId)?.server ??
    ref
        .read(linkClientControllerProvider)
        .servers
        .where((server) => server.serverId == serverId)
        .firstOrNull;

/// Reads the Library of paired host [serverId] again; tests override it.
final linkDownloadRescanProvider = Provider<Future<void> Function(String)>(
  (ref) => (serverId) async {
    final server = _pairedServer(ref, serverId);
    if (server == null) return;
    await ref.read(linkLibraryBridgeProvider).rescan(server.connectionId);
  },
);

/// Follows the jobs of the host that runs the phone's downloads and acts
/// when one finishes ([LinkDownloadFinishHandler]). Watched at the app root
/// on phones.
final linkDownloadCompletionProvider = Provider<void>((ref) {
  final serverId = _watchDownloadHostId(ref);
  if (serverId == null) return;
  final tracker = LinkDownloadFinishTracker(
    store: ref.watch(linkHandledDownloadJobsProvider),
  );
  final handler = LinkDownloadFinishHandler(
    rescan: ref.watch(linkDownloadRescanProvider),
    notices: ref.watch(linkDownloadNoticesProvider),
    noticesEnabled: () => ref.read(linkDownloadNoticesOptionProvider),
    l10n: () => appLocalizationsFor(ref.read(settingsProvider).locale),
    hostName: (serverId) => switch (_pairedServer(ref, serverId)) {
      final server? => linkServerName(server),
      null => 'Mornye',
    },
    catalogGrace: ref.watch(linkDownloadCatalogGraceProvider),
  );
  ref.onDispose(handler.dispose);
  // Loads the choice now, so it is known when the first job finishes.
  ref.read(linkDownloadNoticesOptionProvider);

  StreamSubscription<Object?>? messages;
  void follow(LinkClientApi? client) {
    unawaited(messages?.cancel());
    messages = client?.messages.listen((message) {
      if (message['type'] == LinkMessageTypes.catalogChanged) {
        handler.catalogChanged(serverId);
      }
    });
  }

  follow(_downloadClient(ref, serverId));
  ref.listen(
    linkDownloadClientProvider(serverId),
    (_, client) => follow(client),
  );
  ref.onDispose(() => unawaited(messages?.cancel()));

  // Listened, not watched: a change of jobs must not rebuild this provider,
  // which would drop the rescans waiting for the host.
  ref.listen(_downloadJobs(serverId), (_, state) {
    final jobs = _finishableJobs(state);
    if (jobs == null) return;
    unawaited(
      tracker.update(serverId, jobs).then((finished) {
        if (ref.mounted) handler.handle(finished);
      }),
    );
  }, fireImmediately: true);
});

// "Save offline" of a finished job.

/// How "Save offline" of a job went.
enum LinkDownloadJobSaveStatus {
  /// The songs are queued; [LinkDownloadJobSave.transfer] follows them.
  queued,

  /// The host is not connected.
  unavailable,

  /// None of the job's songs is in the host's Library on this phone yet.
  nothingFound,
}

class LinkDownloadJobSave {
  const LinkDownloadJobSave(this.status, {this.songs = 0, this.transfer});

  final LinkDownloadJobSaveStatus status;

  /// The songs queued.
  final int songs;
  final LinkTransfer? transfer;
}

/// The songs a job downloaded, as the host's flat queue lists them
/// (`GET downloads`: ids `<job>:<index>`, or the job's own id for one
/// track). The host lists its newest 200
/// songs there, so an old, large job may come back in part.
List<LinkDesktopDownload> linkDownloadJobTracks(
  String jobId,
  List<LinkDesktopDownload> queue,
) => [
  for (final item in queue)
    if ((item.id.startsWith('$jobId:') || item.id == jobId) && !item.failed)
      item,
];

/// Saves the songs of a finished download job to this phone with the saver
/// of "Save to this phone" ([LinkOfflineSaver]): the job's songs are looked
/// up by title and artist among the host's songs in Library and queued as
/// one transfer.
class LinkDownloadJobOfflineSaver {
  const LinkDownloadJobOfflineSaver({
    required this.client,
    required this.findSongs,
    required this.queue,
  });

  /// The live session of host [serverId], or null.
  final LinkClientApi? Function(String serverId) client;

  /// Library songs with this title and artist.
  final Future<List<LocalLibraryItem>> Function(String title, String artist)
  findSongs;

  /// Queues [songs] of [client]'s host, as "Save to this phone" does.
  final LinkTransfer? Function(
    LinkClientApi client,
    List<LinkOfflineSong> songs,
  )
  queue;

  /// [tracks] are the job's tracks when the caller has them already, as
  /// the job's page does; else they are read from the host.
  Future<LinkDownloadJobSave> save(
    LinkDownloadJob job, {
    required String serverId,
    List<LinkDesktopDownload>? tracks,
  }) async {
    final client = this.client(serverId);
    if (client == null ||
        client.connectionState != LinkConnectionState.connected) {
      return const LinkDownloadJobSave(LinkDownloadJobSaveStatus.unavailable);
    }
    final jobTracks = linkDownloadJobTracks(
      job.id,
      tracks == null || tracks.isEmpty
          ? linkParseDownloads(await client.get(LinkOps.downloads))
          : tracks,
    );
    final seen = <String>{};
    final songs = <LinkOfflineSong>[];
    for (final track in jobTracks) {
      if (track.title.trim().isEmpty) continue;
      final found = linkOfflineSongs(
        await findSongs(track.title, track.artist),
        client.server,
      );
      // One copy of each song, whichever track of the job names it.
      final song = found.where((song) => seen.add(song.songId)).firstOrNull;
      if (song != null) songs.add(song);
    }
    if (songs.isEmpty) {
      return const LinkDownloadJobSave(LinkDownloadJobSaveStatus.nothingFound);
    }
    final transfer = queue(client, songs);
    return transfer == null
        ? const LinkDownloadJobSave(LinkDownloadJobSaveStatus.unavailable)
        : LinkDownloadJobSave(
            LinkDownloadJobSaveStatus.queued,
            songs: songs.length,
            transfer: transfer,
          );
  }
}

final linkDownloadJobOfflineSaverProvider =
    Provider<LinkDownloadJobOfflineSaver>(
      (ref) => LinkDownloadJobOfflineSaver(
        client: (serverId) => _downloadClient(ref, serverId),
        findSongs: (title, artist) async => [
          for (final row in await LibraryDatabase.instance.findByTrackAndArtist(
            title,
            artist,
          ))
            LocalLibraryItem.fromJson(row),
        ],
        queue: (client, songs) {
          final receiver = ref.read(linkPhoneReceiverProvider);
          if (identical(ref.read(linkPhoneClientProvider), client)) {
            return receiver.save(songs);
          }
          // Another host than the one that plays: its own saver, the same
          // queue.
          return receiver.saveFrom(
            client,
            linkOfflineSaverFor(
              client.server,
              settings: ref.read(settingsProvider),
              history: ref.read(downloadHistoryProvider.notifier),
            ),
            songs,
          );
        },
      ),
    );

/// "Save offline" on a finished job of the download host: copies the songs
/// it downloaded from the host's Library to this phone, as one transfer on
/// the Transfers page. [serverId] is the host that ran [job], the download
/// host by default; [tracks] are the job's tracks when already loaded.
/// Tell the result with [linkDownloadJobSaveMessage].
Future<LinkDownloadJobSave> linkSaveDownloadJobOffline(
  WidgetRef ref,
  LinkDownloadJob job, {
  String? serverId,
  List<LinkDesktopDownload>? tracks,
}) async {
  final host = serverId ?? ref.read(linkDownloadHostIdProvider);
  if (host == null) {
    return const LinkDownloadJobSave(LinkDownloadJobSaveStatus.unavailable);
  }
  try {
    return await ref
        .read(linkDownloadJobOfflineSaverProvider)
        .save(job, serverId: host, tracks: tracks);
  } on Object catch (error) {
    _log.w('Could not save the download offline: $error');
    return const LinkDownloadJobSave(LinkDownloadJobSaveStatus.unavailable);
  }
}

/// What to tell the person after [linkSaveDownloadJobOffline], in a
/// snackbar; [hostName] is the host's name.
String linkDownloadJobSaveMessage(
  AppLocalizations l10n,
  LinkDownloadJobSave result,
  String hostName,
) => switch (result.status) {
  LinkDownloadJobSaveStatus.queued => switch (result.transfer) {
    final transfer? => linkTransferTitle(l10n, transfer),
    null => l10n.linkServerDownloadSaveNothing(hostName),
  },
  LinkDownloadJobSaveStatus.unavailable => l10n.linkRequestFailed(hostName),
  LinkDownloadJobSaveStatus.nothingFound => l10n.linkServerDownloadSaveNothing(
    hostName,
  ),
};
