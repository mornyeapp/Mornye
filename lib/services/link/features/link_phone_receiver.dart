import 'dart:async';
import 'dart:collection';
import 'dart:math' show min;

import 'package:flutter/foundation.dart';
import 'package:mornye/services/link/features/link_computer_permissions.dart';
import 'package:mornye/services/link/features/link_phone_client.dart';
import 'package:mornye/services/link/features/link_save_offline.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_permissions.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/link/link_transfers.dart';
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('LinkPhoneReceiver');

/// Keeps the app working on [transfer] (Android's foreground service, an
/// iOS background task) until the returned callback releases it.
typedef LinkTransferWork =
    Future<Future<void> Function()> Function(LinkTransfer transfer);

/// One incoming transfer: desktop songs this phone saves.
class _Incoming {
  _Incoming({
    required this.client,
    required this.saver,
    required this.songs,
    required this.transfer,
    this.onFinished,
  }) : status = transfer.status;

  /// The desktop session its status goes to.
  final LinkClientApi client;

  /// Taken when it was queued, with the folder settings of that moment.
  final LinkOfflineSaver saver;
  final List<LinkOfflineSong> songs;
  final LinkTransfer transfer;

  /// Learns the last status once the transfer stopped, however it stopped.
  void Function(LinkTransferStatus status)? onFinished;
  final cancel = LinkOfflineCancel();
  final skipped = <int>[];
  final failed = <int>[];

  /// Songs finished: saved, skipped or failed.
  int done = 0;

  /// Fetches of the song in flight that broke off.
  int retries = 0;

  /// Whether the try in flight brought any byte.
  bool delivered = false;

  /// When the try in flight began.
  DateTime tryStarted = DateTime.now();

  /// Since when the session has been connected without a break; null while
  /// it is not.
  DateTime? upSince;

  /// Tries in a row that brought nothing while the session stayed up, and
  /// when the first of them began.
  int silent = 0;
  DateTime? silentSince;

  /// Why the run stopped when it was not the owner's cancel.
  String? stopReason;
  LinkTransferStatus status;

  /// When the last status went out; byte progress waits a while after it.
  DateTime? reportedAt;

  String get id => status.transferId;

  void finish() {
    final onFinished = this.onFinished;
    this.onFinished = null;
    onFinished?.call(status);
  }
}

/// Receives the paired desktop's songs on this phone (contract section
/// 13.2). "Save to this phone" and the desktop's `transfers.offer` become
/// incoming transfers that run one at a time, in arrival order. Each one
/// copies its songs with [LinkOfflineSaver], which skips the songs this
/// phone already has, keeps its [LinkTransfers] entry current, and tells
/// the desktop `transfers.status`: once queued, as it starts, after each
/// song, when it stops, and at most every [progressInterval] for the bytes
/// of the song in flight. A drop of the session does not stop it: songs
/// download over Subsonic, and a song whose download breaks off waits up
/// to [reconnectWindow] for the session and is fetched again (contract
/// 13.8), at most [maxRetries] times; the status goes out again once the
/// session is back, the last one too when the transfer ended meanwhile.
/// When downloads bring nothing for two tries or more while the session
/// stays up for longer than it takes to notice a dead link
/// ([sessionProof]), the download address does not answer: the transfer
/// stops for a Retry.
class LinkPhoneReceiver {
  LinkPhoneReceiver({
    required this.transfers,
    required this.saver,
    this.acquireWork,
    this.allows,
    this.ready,
    String Function()? newId,
    DateTime Function()? now,
    this.progressInterval = const Duration(milliseconds: 250),
    this.reconnectWindow = linkTransferReconnectWindow,
    this.retryDelay = const Duration(seconds: 2),
    this.maxRetries = 6,
    this.sessionProof = const Duration(seconds: 45),
  }) : _newId = newId ?? newLinkTransferId,
       _now = now ?? DateTime.now;

  final LinkTransfers transfers;

  /// Whether a computer may send songs here; null allows every computer.
  final LinkComputerAllows? allows;

  /// Completes once [allows] can answer; the computer's messages wait for
  /// it, in order.
  final Future<void> Function()? ready;
  bool _ready = false;
  int _held = 0;
  Future<void> _inbox = Future.value();

  /// Saves the paired desktop's songs, or null while none is paired.
  final LinkOfflineSaver? Function() saver;
  final LinkTransferWork? acquireWork;

  /// The shortest time between two byte progress reports.
  final Duration progressInterval;

  /// How long a broken-off song waits for the session to come back.
  final Duration reconnectWindow;

  /// The pause before a song is fetched again while the session is up.
  final Duration retryDelay;

  /// How often one song is fetched again before it fails.
  final int maxRetries;

  /// How long the session must stay up before silent tries count against
  /// the download address: two of its 20 s pings, so a dead link shows.
  final Duration sessionProof;
  final String Function() _newId;
  final DateTime Function() _now;

  LinkClientApi? _client;
  final _subscriptions = <StreamSubscription<Object?>>[];
  final _jobs = <String, _Incoming>{};
  final _waiting = Queue<_Incoming>();

  /// Transfers that ended while the session was gone; their last status
  /// goes out once it is back.
  final _unsent = <String, _Incoming>{};
  final _offers = StreamController<LinkTransfer>.broadcast();
  _Incoming? _running;
  Future<void>? _loop;
  bool _disposed = false;

  /// The transfers the desktop starts (`transfers.offer`), as they queue.
  Stream<LinkTransfer> get offers => _offers.stream;

  /// Completes when no transfer runs or waits.
  @visibleForTesting
  Future<void> get idle => _loop ?? Future.value();

  /// Follows [client], the paired desktop's session, or none.
  void attach(LinkClientApi? client) {
    if (_disposed || identical(client, _client)) return;
    _unsubscribe();
    _client = client;
    if (client == null) return;
    _subscriptions
      ..add(client.messages.listen((message) => _handle(client, message)))
      ..add(
        client.connectionStates.listen((state) {
          if (state == LinkConnectionState.connected) _resend(client);
        }),
      );
  }

  void dispose() {
    _disposed = true;
    _running?.cancel.cancel();
    for (final job in _waiting) {
      job.finish();
    }
    _waiting.clear();
    _unsent.clear();
    _unsubscribe();
    unawaited(_offers.close());
  }

  void _unsubscribe() {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
  }

  /// Queues "Save to this phone" for [songs] of the paired desktop. Null
  /// when none is paired or there is nothing to save. [onFinished] learns
  /// the last status once the transfer stopped (done, cancelled or failed).
  LinkTransfer? save(
    List<LinkOfflineSong> songs, {
    void Function(LinkTransferStatus status)? onFinished,
  }) {
    final client = _client;
    final saver = this.saver();
    if (_disposed || client == null || saver == null || songs.isEmpty) {
      return null;
    }
    return _queue(client, saver, _newId(), songs, onFinished: onFinished);
  }

  /// Queues "Save to this phone" for [songs] of the paired host [client],
  /// saved with [saver], when that host is not the one this receiver
  /// follows, such as the server that downloads while a Mac plays. The
  /// transfer runs in the same queue and shows on the same Transfers page.
  /// Null when there is nothing to save.
  LinkTransfer? saveFrom(
    LinkClientApi client,
    LinkOfflineSaver saver,
    List<LinkOfflineSong> songs, {
    void Function(LinkTransferStatus status)? onFinished,
  }) {
    if (_disposed || songs.isEmpty) return null;
    return _queue(client, saver, _newId(), songs, onFinished: onFinished);
  }

  /// Stops [transferId]: a waiting transfer at once, the running one once
  /// it has discarded the song in flight.
  void cancel(String transferId) {
    final job = _jobs[transferId];
    if (job == null) return;
    if (identical(job, _running)) {
      job.cancel.cancel();
      return;
    }
    _waiting.remove(job);
    _jobs.remove(transferId);
    _report(job, _status(job, LinkTransferState.cancelled));
    job.finish();
  }

  void _handle(LinkClientApi client, Map<String, dynamic> message) {
    if (_disposed) return;
    final ready = this.ready;
    if (ready == null || (_ready && _held == 0)) {
      _dispatch(client, message);
      return;
    }
    _held++;
    _inbox = _inbox.then((_) async {
      try {
        await ready();
        _ready = true;
        if (!_disposed && identical(client, _client)) {
          _dispatch(client, message);
        }
      } on Object catch (error) {
        _log.w('Dropped a message from the computer: $error');
      } finally {
        _held--;
      }
    });
  }

  void _dispatch(LinkClientApi client, Map<String, dynamic> message) {
    switch (message['type']) {
      case LinkMessageTypes.transfersOffer:
        _offer(client, message);
      case LinkMessageTypes.transfersCancel:
        // Only incoming transfers are here; the desktop stops its own.
        final id = message['transferId'];
        if (id is String) cancel(id);
    }
  }

  void _offer(LinkClientApi client, Map<String, dynamic> message) {
    final id = message['transferId'];
    if (id is! String || !isLinkTransferId(id)) return;
    if (_jobs[id] case final known?) {
      // Offered again: say where it stands.
      _say(known);
      return;
    }
    if (!(allows?.call(client.server.serverId, LinkPermission.transfers) ??
        true)) {
      _log.i('Refused a transfer offer this computer may not make');
      client.send({
        'type': LinkMessageTypes.transfersStatus,
        ...LinkTransferStatus(
          transferId: id,
          state: LinkTransferState.failed,
          total: 0,
          reason: linkForbiddenCode,
        ).toJson(),
      });
      return;
    }
    final raw = message['songs'];
    final songs = [
      if (raw is List)
        for (final json in raw.take(linkTransferOfferLimit))
          if (LinkTransferSong.fromJson(json) case final song?)
            LinkOfflineSong.offered(song, client.server),
    ];
    final saver = this.saver();
    if (songs.isEmpty || saver == null) {
      _log.w('Refused a transfer offer without songs to save');
      client.send({
        'type': LinkMessageTypes.transfersStatus,
        ...LinkTransferStatus(
          transferId: id,
          state: LinkTransferState.failed,
          total: songs.length,
          reason: 'error',
        ).toJson(),
      });
      return;
    }
    _offers.add(_queue(client, saver, id, songs));
  }

  LinkTransfer _queue(
    LinkClientApi client,
    LinkOfflineSaver saver,
    String id,
    List<LinkOfflineSong> songs, {
    void Function(LinkTransferStatus status)? onFinished,
  }) {
    final transfer = LinkTransfer(
      direction: LinkTransferDirection.incoming,
      peerId: client.server.serverId,
      peerName: linkDesktopName(client),
      entries: [
        for (final song in songs)
          LinkTransferEntry(
            title: song.item.trackName,
            artist: song.item.artistName,
            album: song.item.albumName.trim().isEmpty
                ? null
                : song.item.albumName,
            coverPath: song.item.coverPath,
          ),
      ],
      status: LinkTransferStatus(
        transferId: id,
        state: LinkTransferState.queued,
        total: songs.length,
      ),
      startedAt: _now(),
    );
    final job = _Incoming(
      client: client,
      saver: saver,
      songs: songs,
      transfer: transfer,
      onFinished: onFinished,
    );
    _jobs[id] = job;
    _waiting.add(job);
    final serverId = client.server.serverId;
    transfers.add(
      transfer,
      cancel: () => cancel(id),
      retry: (indexes) async {
        // Only the same paired desktop's songs are fetched again.
        final client = _client;
        final saver = this.saver();
        if (_disposed) return LinkRetryRefusal.off;
        if (client == null ||
            saver == null ||
            client.server.serverId != serverId ||
            saver.serverId != serverId ||
            client.connectionState != LinkConnectionState.connected) {
          return LinkRetryRefusal.disconnected;
        }
        _queue(client, saver, _newId(), [
          for (final index in indexes) songs[index],
        ]);
        return null;
      },
    );
    _say(job);
    _pump();
    return transfer;
  }

  void _pump() {
    if (_disposed || _loop != null || _waiting.isEmpty) return;
    _loop = _drain().whenComplete(() {
      _loop = null;
      // Queued while the last run was finishing.
      _pump();
    });
  }

  Future<void> _drain() async {
    while (!_disposed && _waiting.isNotEmpty) {
      final job = _waiting.removeFirst();
      _running = job;
      try {
        await _run(job);
      } finally {
        _running = null;
        _jobs.remove(job.id);
        job.finish();
      }
    }
  }

  Future<void> _run(_Incoming job) async {
    Future<void> Function()? release;
    try {
      release = await acquireWork?.call(job.transfer);
    } on Object catch (error) {
      _log.w('Could not keep a transfer running in the background: $error');
    }
    final up = job.client.connectionState == LinkConnectionState.connected;
    job
      ..tryStarted = _now()
      ..upSince = up ? _now() : null;
    // Silent tries count only while the session stays up.
    final connections = job.client.connectionStates.listen((state) {
      if (state != LinkConnectionState.connected) {
        job
          ..upSince = null
          ..silent = 0;
      } else {
        job.upSince ??= _now();
      }
    });
    try {
      _report(job, _status(job, LinkTransferState.running));
      final result = await job.saver.save(
        job.songs,
        cancel: job.cancel,
        onProgress: (progress) => _progress(job, progress),
        retry: (error) => _retry(job, error),
        onSong: (index, outcome) {
          switch (outcome) {
            case LinkOfflineOutcome.skipped:
              job.skipped.add(index);
            case LinkOfflineOutcome.failed:
              job.failed.add(index);
            case LinkOfflineOutcome.saved:
              break;
          }
          job
            ..done = index + 1
            ..retries = 0
            ..tryStarted = _now()
            ..delivered = false;
          // After the last song the final state says it.
          if (job.done < job.songs.length) {
            _report(
              job,
              _status(job, LinkTransferState.running, index: job.done),
            );
          }
        },
      );
      final stopReason = job.stopReason;
      _report(
        job,
        _status(
          job,
          stopReason != null
              ? LinkTransferState.failed
              : result.cancelled
              ? LinkTransferState.cancelled
              : LinkTransferState.done,
          index: job.done,
          reason: stopReason,
        ),
      );
    } on LinkOfflineNoFolder {
      _report(
        job,
        _status(
          job,
          LinkTransferState.failed,
          index: job.done,
          reason: 'no_folder',
        ),
      );
    } on Object catch (error) {
      _log.w('A transfer from the desktop failed: $error');
      _report(
        job,
        _status(
          job,
          LinkTransferState.failed,
          index: job.done,
          reason: 'error',
        ),
      );
    } finally {
      await connections.cancel();
      await release?.call();
    }
  }

  /// A song of [job] failed with [error]: a full disk stops the transfer, a
  /// download that broke off is fetched again once the session is up, and
  /// anything else fails the song. Two or more tries in a row that brought
  /// nothing, with the session up from the first of them for [sessionProof]
  /// on, stop the transfer: the session reaches the desktop, its download
  /// address does not.
  Future<bool> _retry(_Incoming job, Object error) async {
    if (isLinkNoSpaceError(error)) {
      job.stopReason = linkTransferNoSpace;
      job.cancel.stop();
      return false;
    }
    if (!isLinkConnectionError(error)) return false;
    final upSince = job.upSince;
    if (job.delivered) {
      job.silent = 0;
    } else if (upSince != null && !upSince.isAfter(job.tryStarted)) {
      if (job.silent++ == 0) job.silentSince = job.tryStarted;
    }
    // The session has to outlive the silence by [sessionProof]: a dead link
    // it has not noticed yet waits for it instead.
    final silentSince = job.silentSince;
    if (job.silent >= 2 &&
        silentSince != null &&
        _now().difference(silentSince) >= sessionProof) {
      _log.w('The desktop\'s downloads do not get through; transfer stopped');
      job.stopReason = 'disconnected';
      // What the song fetched stays for a Retry.
      job.cancel.stop();
      return false;
    }
    if (job.retries >= maxRetries) return false;
    job.retries++;
    final client = job.client;
    final connected = client.connectionState == LinkConnectionState.connected;
    if (!connected) {
      _report(
        job,
        _status(job, LinkTransferState.running, index: job.done, waiting: true),
      );
      final back = await _connectedWithin(job, reconnectWindow);
      if (job.cancel.cancelled) return false;
      if (!back) {
        _log.w('The desktop did not come back in time for a transfer');
        job.stopReason = 'disconnected';
        // What the song fetched stays for a Retry.
        job.cancel.stop();
        return false;
      }
      _report(job, _status(job, LinkTransferState.running, index: job.done));
    }
    // A session that has not noticed the drop yet gets longer each time.
    final pause = connected
        ? retryDelay * (1 << min(job.retries - 1, 4))
        : retryDelay;
    await Future.any([
      Future<void>.delayed(pause > _maxPause ? _maxPause : pause),
      job.cancel.whenCancelled,
    ]);
    job
      ..tryStarted = _now()
      ..delivered = false;
    return !job.cancel.cancelled;
  }

  static const _maxPause = Duration(seconds: 30);

  /// Whether [job]'s session is connected now or within [timeout]; false
  /// once [job] is cancelled.
  Future<bool> _connectedWithin(_Incoming job, Duration timeout) async {
    final client = job.client;
    if (client.connectionState == LinkConnectionState.connected) return true;
    if (timeout <= Duration.zero) return false;
    final back = Completer<bool>();
    final subscription = client.connectionStates.listen((state) {
      if (state == LinkConnectionState.connected && !back.isCompleted) {
        back.complete(true);
      }
    });
    final timer = Timer(timeout, () {
      if (!back.isCompleted) back.complete(false);
    });
    unawaited(
      job.cancel.whenCancelled.then((_) {
        if (!back.isCompleted) back.complete(false);
      }),
    );
    try {
      return await back.future;
    } finally {
      timer.cancel();
      await subscription.cancel();
    }
  }

  /// Reports the bytes of the song in flight, at most every
  /// [progressInterval].
  void _progress(_Incoming job, LinkOfflineProgress progress) {
    if (progress.received <= 0) return;
    job
      ..delivered = true
      ..silent = 0;
    final last = job.reportedAt;
    if (last != null && _now().difference(last) < progressInterval) return;
    _report(
      job,
      _status(
        job,
        LinkTransferState.running,
        index: progress.done,
        received: progress.received,
        size: progress.size,
      ),
    );
  }

  LinkTransferStatus _status(
    _Incoming job,
    LinkTransferState state, {
    int index = 0,
    int received = 0,
    int? size,
    String? reason,
    bool waiting = false,
  }) => LinkTransferStatus(
    transferId: job.id,
    state: state,
    total: job.songs.length,
    index: index,
    received: received,
    size: size,
    skipped: List.unmodifiable(job.skipped),
    failed: List.unmodifiable(job.failed),
    reason: reason,
    waiting: waiting,
  );

  void _report(_Incoming job, LinkTransferStatus status) {
    job
      ..status = status
      ..reportedAt = _now();
    transfers.update(status);
    _say(job);
  }

  /// Sends [job]'s status to its desktop; dropped while disconnected, and
  /// a last status then waits for the session to come back.
  void _say(_Incoming job) {
    if (!job.status.state.active &&
        job.client.connectionState != LinkConnectionState.connected) {
      _unsent[job.id] = job;
      while (_unsent.length > 100) {
        _unsent.remove(_unsent.keys.first);
      }
    }
    job.client.send({
      'type': LinkMessageTypes.transfersStatus,
      ...job.status.toJson(),
    });
  }

  /// Tells [client]'s desktop again where its transfers stand, after the
  /// session came back, and how those that ended meanwhile ended.
  void _resend(LinkClientApi client) {
    for (final job in [?_running, ..._waiting]) {
      if (identical(job.client, client)) _say(job);
    }
    for (final job in [..._unsent.values]) {
      if (!identical(job.client, client)) continue;
      _unsent.remove(job.id);
      _say(job);
    }
  }
}
