import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/services/link/features/link_phone_client.dart';
import 'package:mornye/services/link/features/link_phone_files.dart';
import 'package:mornye/services/link/features/link_phone_library.dart';
import 'package:mornye/services/link/features/link_phone_receiver.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_permissions.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/link/link_transfers.dart';
import 'package:mornye/utils/file_access.dart';
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('LinkPhoneSender');

/// The `reason` codes of a failed transfer (contract section 13.1).
const _reasons = {
  'disconnected',
  'no_folder',
  'busy',
  'error',
  linkForbiddenCode,
};

/// Whether [item] plays from a file on this phone (a path or a content
/// URI), which the desktop can receive. The paired desktop's songs and
/// network sources stream instead.
bool isLinkPhoneSongItem(UnifiedLibraryItem item) {
  final path = item.filePath;
  return path.startsWith('/') || isContentUri(path);
}

/// The Library Songs row of [item], as [mapLinkPhoneRows] maps it.
Map<String, dynamic> linkPhoneRowOf(UnifiedLibraryItem item) => {
  'source': item.source == LibraryItemSource.local ? 'local' : 'downloaded',
  'item':
      item.localItem?.toJson() ??
      item.historyItem?.toJson() ??
      {
        'trackName': item.trackName,
        'artistName': item.artistName,
        'albumName': item.albumName,
        'filePath': item.filePath,
      },
};

/// The songs of [items] the desktop can take, named as the phone's song
/// list names them (contract section 12.1), mapped off the UI isolate:
/// it reads every file's size.
Future<LinkPhoneSongPage> linkPhoneSongsOf(
  Iterable<UnifiedLibraryItem> items, {
  LinkPhoneRowMapper map = _mapInIsolate,
}) => map([
  for (final item in items)
    if (isLinkPhoneSongItem(item)) linkPhoneRowOf(item),
]);

Future<LinkPhoneSongPage> _mapInIsolate(List<Map<String, dynamic>> rows) =>
    compute(mapLinkPhoneRows, rows);

/// One outgoing transfer: the files it offered and what holds it running.
class _Outgoing {
  _Outgoing({required this.client, required this.files, required this.offer});

  final LinkClientApi client;

  /// The file of each offered song, by [LinkPhoneSong.fileId].
  final Map<String, LinkPhoneFile> files;

  /// The offered songs as sent, posted again after a drop.
  final List<Map<String, dynamic>> offer;

  /// Its row as added, and that row's Retry: a row cleared meanwhile comes
  /// back when the transfer runs again.
  late LinkTransfer transfer;
  late LinkTransferRetry retry;

  /// Set once this phone asked the desktop to stop it.
  Timer? cancelTimer;

  /// Runs while the session is gone and the transfer waits for it.
  Timer? waitTimer;
  Future<void> Function()? release;
}

/// Sends this phone's songs to the paired desktop (contract section 13.3).
/// [send] offers a choice with `POST transfers/offer`, at most
/// [linkTransferOfferLimit] songs a transfer, each added to [transfers] as
/// an outgoing transfer. The desktop then pulls the files with
/// `files.request`: until a transfer stops, [fileNamed] gives
/// [LinkPhoneFileRequests] the files it offered, even when this phone's
/// song list is not shared. The desktop's `transfers.status` keeps each
/// transfer current. When the session drops, a transfer to a desktop that
/// announces [LinkTransferFeatures.wait] waits up to [reconnectWindow] and
/// is offered again once the session is back (contract 13.8); to any other
/// desktop it fails as `disconnected`, as before. One that gave up waiting
/// keeps its files for [linkTransferRevivable], and the desktop's status
/// for it takes it up again: that desktop's own window may have run later.
class LinkPhoneSender {
  LinkPhoneSender({
    required this.transfers,
    this.acquireWork,
    String Function()? newId,
    DateTime Function()? now,
    this.cancelTimeout = const Duration(seconds: 10),
    this.reconnectWindow = linkTransferReconnectWindow,
  }) : _newId = newId ?? newLinkTransferId,
       _now = now ?? DateTime.now;

  final LinkTransfers transfers;
  final LinkTransferWork? acquireWork;

  /// How long a transfer this phone cancelled waits for the desktop's
  /// `cancelled` before it is marked so here.
  final Duration cancelTimeout;

  /// How long a transfer waits for a dropped session.
  final Duration reconnectWindow;
  final String Function() _newId;
  final DateTime Function() _now;

  LinkClientApi? _client;
  final _subscriptions = <StreamSubscription<Object?>>[];
  final _jobs = <String, _Outgoing>{};

  /// Transfers that gave up waiting for the desktop, and when.
  final _givenUp = <String, ({_Outgoing job, DateTime at})>{};

  /// Cancels made while the session was gone, told once it is back.
  final _unsentCancels = <String, LinkClientApi>{};
  bool _disposed = false;

  /// Follows [client], the paired desktop's session, or none. Transfers to
  /// the session before stop as `disconnected`.
  void attach(LinkClientApi? client) {
    if (_disposed || identical(client, _client)) return;
    _unsubscribe();
    final previous = _client;
    _client = client;
    if (previous != null) _drop(previous, waits: false);
    // Only that session's desktop could take them up again.
    _givenUp.clear();
    if (client == null) return;
    _subscriptions
      ..add(client.messages.listen(_handle))
      ..add(
        client.connectionStates.listen((state) {
          if (state == LinkConnectionState.connected) {
            _back(client);
          } else {
            _drop(client);
          }
        }),
      );
  }

  void dispose() {
    _disposed = true;
    _unsubscribe();
    _unsentCancels.clear();
    _givenUp.clear();
    for (final id in [..._jobs.keys]) {
      _stop(id, LinkTransferState.failed, reason: 'disconnected');
    }
  }

  void _unsubscribe() {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
  }

  /// Offers [songs] to [client]'s desktop, split into transfers of at most
  /// [linkTransferOfferLimit] songs; a file listed twice goes once. Returns
  /// the transfers the desktop took. Throws the error of the first offer
  /// when it took none, [LinkException] `disconnected` while the session
  /// is not connected.
  Future<List<LinkTransfer>> send(
    LinkClientApi client,
    LinkPhoneSongPage songs,
  ) => _send(client, songs, retry: false);

  /// [send]; a [retry] offer the desktop refuses leaves no row behind.
  Future<List<LinkTransfer>> _send(
    LinkClientApi client,
    LinkPhoneSongPage songs, {
    required bool retry,
  }) async {
    if (_disposed || songs.songs.isEmpty) return const [];
    if (client.connectionState != LinkConnectionState.connected) {
      throw const LinkException('disconnected', 'The computer is offline');
    }
    final picked = <int>[];
    final seen = <String>{};
    for (var i = 0; i < songs.songs.length; i++) {
      if (seen.add(songs.songs[i].fileId)) picked.add(i);
    }
    final started = <LinkTransfer>[];
    Object? firstError;
    for (
      var start = 0;
      start < picked.length;
      start += linkTransferOfferLimit
    ) {
      final end = math.min(start + linkTransferOfferLimit, picked.length);
      try {
        started.add(
          await _offer(client, songs, picked.sublist(start, end), retry: retry),
        );
      } on Object catch (error) {
        firstError ??= error;
      }
    }
    if (started.isEmpty && firstError != null) throw firstError;
    return started;
  }

  Future<LinkTransfer> _offer(
    LinkClientApi client,
    LinkPhoneSongPage songs,
    List<int> chunk, {
    required bool retry,
  }) async {
    final id = _newId();
    final offered = [for (final i in chunk) songs.songs[i].toJson()];
    final job = _Outgoing(
      client: client,
      files: {for (final i in chunk) songs.songs[i].fileId: songs.files[i]},
      offer: offered,
    );
    final transfer = LinkTransfer(
      direction: LinkTransferDirection.outgoing,
      peerId: client.server.serverId,
      peerName: linkDesktopName(client),
      entries: [
        for (final i in chunk)
          LinkTransferEntry(
            title: songs.songs[i].title,
            artist: songs.songs[i].artist,
            album: songs.songs[i].album,
            coverPath: songs.covers[i]?.path ?? songs.songs[i].coverUrl,
          ),
      ],
      status: LinkTransferStatus(
        transferId: id,
        state: LinkTransferState.queued,
        total: chunk.length,
      ),
      startedAt: _now(),
    );
    // Known before the offer goes, so the desktop's first status and file
    // requests find it.
    _jobs[id] = job;
    final serverId = client.server.serverId;
    job
      ..transfer = transfer
      ..retry = (indexes) => _retry(
        serverId,
        _pageOf(songs, [for (final i in indexes) chunk[i]]),
        // Only a Retry of every song left replaces it; the row then goes.
        replaces: indexes.length == transfers.retryableOf(id).length
            ? id
            : null,
      );
    transfers.add(transfer, cancel: () => cancel(id), retry: job.retry);
    unawaited(_hold(id, job, transfer));
    try {
      final reply = await client.post(LinkOps.transfersOffer, {
        'transferId': id,
        'songs': offered,
        if (_waits(client)) 'wait': true,
      });
      final accepted = reply is Map ? reply['accepted'] : null;
      if (accepted is num && accepted <= 0) {
        throw const LinkException('invalid', 'The computer took no song');
      }
      return transfer;
    } on Object catch (error) {
      _log.w('Could not offer songs to the desktop: $error');
      if (retry) {
        // The row it retries stays, with its Retry.
        _stop(id, LinkTransferState.failed);
        transfers.remove(id);
        rethrow;
      }
      _stop(
        id,
        LinkTransferState.failed,
        reason: error is LinkException && _reasons.contains(error.code)
            ? error.code
            : 'error',
      );
      rethrow;
    }
  }

  Future<void> _hold(String id, _Outgoing job, LinkTransfer transfer) async {
    final Future<void> Function()? release;
    try {
      release = await acquireWork?.call(transfer);
    } on Object catch (error) {
      _log.w('Could not keep a transfer running in the background: $error');
      return;
    }
    if (identical(_jobs[id], job)) {
      job.release = release;
    } else {
      await release?.call();
    }
  }

  /// The file a running transfer offered as [name] (`<fileId>.<suffix>`).
  LinkPhoneFile? fileNamed(String name) {
    final dot = name.indexOf('.');
    final fileId = dot < 0 ? name : name.substring(0, dot);
    for (final job in _jobs.values) {
      if (job.files[fileId] case final file?) return file;
    }
    _forgetOldGivenUp();
    for (final (:job, at: _) in _givenUp.values) {
      if (job.files[fileId] case final file?) return file;
    }
    return null;
  }

  void _forgetOldGivenUp() {
    final now = _now();
    _givenUp.removeWhere(
      (_, given) => now.difference(given.at) > linkTransferRevivable,
    );
  }

  /// Asks the desktop to stop [transferId], and marks it cancelled when the
  /// desktop does not answer within [cancelTimeout] or is not connected.
  void cancel(String transferId) {
    final job = _jobs[transferId];
    if (job == null || job.cancelTimer != null) return;
    if (job.client.connectionState != LinkConnectionState.connected) {
      // A desktop that waits for this phone hears it once the session is
      // back.
      if (_waits(job.client)) _unsentCancels[transferId] = job.client;
      _stop(transferId, LinkTransferState.cancelled);
      return;
    }
    job.client.send({
      'type': LinkMessageTypes.transfersCancel,
      'transferId': transferId,
    });
    job.cancelTimer = Timer(
      cancelTimeout,
      () => _stop(transferId, LinkTransferState.cancelled),
    );
  }

  void _handle(Map<String, dynamic> message) {
    if (_disposed || message['type'] != LinkMessageTypes.transfersStatus) {
      return;
    }
    final status = LinkTransferStatus.fromJson(message);
    if (status == null) return;
    final job = _jobs[status.transferId] ?? _revive(status);
    if (job == null) return;
    job.waitTimer?.cancel();
    job.waitTimer = null;
    transfers.update(status);
    if (!status.state.active) {
      _jobs.remove(status.transferId);
      _release(job);
    }
  }

  /// The given-up transfer [status] names, running again when the desktop
  /// went on with it; its last word otherwise ends it.
  _Outgoing? _revive(LinkTransferStatus status) {
    final id = status.transferId;
    _forgetOldGivenUp();
    final job = _givenUp[id]?.job;
    if (job == null || !identical(job.client, _client)) return null;
    if (!status.state.active) {
      _givenUp.remove(id);
      transfers.update(status);
      return null;
    }
    _givenUp.remove(id);
    _jobs[id] = job;
    if (transfers.byId(id) == null) {
      // Cleared meanwhile: the row comes back, with its Stop.
      transfers.add(
        job.transfer.withStatus(status, _now()),
        cancel: () => cancel(id),
        retry: job.retry,
      );
    } else {
      transfers.update(status, cancel: () => cancel(id));
    }
    unawaited(_hold(id, job, transfers.byId(id)!));
    return job;
  }

  /// Whether [client]'s desktop keeps this phone's transfers through a
  /// drop.
  static bool _waits(LinkClientApi client) => linkHostHasTransferFeature(
    client.server.features,
    LinkTransferFeatures.wait,
  );

  /// The session to [client] dropped: its transfers wait for it when its
  /// desktop does too ([waits]), else they fail.
  void _drop(LinkClientApi client, {bool waits = true}) {
    final wait = waits && _waits(client);
    for (final MapEntry(key: id, value: job) in _jobs.entries.toList()) {
      if (!identical(job.client, client)) continue;
      if (!wait) {
        _stop(id, LinkTransferState.failed, reason: 'disconnected');
        continue;
      }
      if (job.waitTimer != null) continue;
      job.waitTimer = Timer(reconnectWindow, () {
        if (!identical(_jobs[id], job)) return;
        _stop(id, LinkTransferState.failed, reason: 'disconnected');
        _givenUp[id] = (job: job, at: _now());
      });
      final status = transfers.byId(id)?.status;
      if (status != null && status.state.active) {
        transfers.update(status.copyWith(waiting: true));
      }
    }
  }

  /// The session to [client] is back: cancels made meanwhile go out, and
  /// the transfers that waited are offered again, which brings the
  /// desktop's status.
  void _back(LinkClientApi client) {
    for (final MapEntry(key: id, value: owner)
        in _unsentCancels.entries.toList()) {
      if (!identical(owner, client)) continue;
      _unsentCancels.remove(id);
      client.send({'type': LinkMessageTypes.transfersCancel, 'transferId': id});
    }
    for (final MapEntry(key: id, value: job) in _jobs.entries.toList()) {
      if (!identical(job.client, client) || job.waitTimer == null) continue;
      unawaited(_offerAgain(id, job));
    }
  }

  Future<void> _offerAgain(String id, _Outgoing job) async {
    try {
      await job.client.post(LinkOps.transfersOffer, {
        'transferId': id,
        'songs': job.offer,
        'wait': true,
      });
      if (!identical(_jobs[id], job)) return;
      // The desktop's status follows; until then it reads as running.
      final status = transfers.byId(id)?.status;
      if (status != null && status.waiting && !_dropped(job)) {
        job.waitTimer?.cancel();
        job.waitTimer = null;
        transfers.update(status.copyWith(waiting: false));
      }
    } on Object catch (error) {
      _log.w('Could not offer a waiting transfer again: $error');
      // Dropped again: it keeps waiting. Refused: it cannot go on.
      if (!_dropped(job)) {
        _stop(
          id,
          LinkTransferState.failed,
          reason: error is LinkRefused ? linkForbiddenCode : 'disconnected',
        );
      }
    }
  }

  static bool _dropped(_Outgoing job) =>
      job.client.connectionState != LinkConnectionState.connected;

  /// Retry: offers the [songs] again to the paired desktop [serverId], as a
  /// new transfer; refused while it is not connected or takes none. Once
  /// it started, the transfer it [replaces] (one whose every song left goes
  /// again) ends on both devices: it is never taken up again, and a desktop
  /// still running it stops.
  Future<LinkRetryRefusal?> _retry(
    String serverId,
    LinkPhoneSongPage songs, {
    String? replaces,
  }) async {
    final client = _client;
    if (_disposed) return LinkRetryRefusal.off;
    if (client == null ||
        client.server.serverId != serverId ||
        client.connectionState != LinkConnectionState.connected) {
      return LinkRetryRefusal.disconnected;
    }
    try {
      final sent = await _send(client, songs, retry: true);
      if (sent.isEmpty) return LinkRetryRefusal.refused;
      if (replaces != null) {
        _givenUp.remove(replaces);
        client.send({
          'type': LinkMessageTypes.transfersCancel,
          'transferId': replaces,
        });
      }
      return null;
    } on Object catch (error) {
      _log.w('Could not retry songs for the desktop: $error');
      return client.connectionState == LinkConnectionState.connected
          ? LinkRetryRefusal.refused
          : LinkRetryRefusal.disconnected;
    }
  }

  static LinkPhoneSongPage _pageOf(LinkPhoneSongPage page, List<int> picked) =>
      LinkPhoneSongPage(
        songs: [for (final i in picked) page.songs[i]],
        files: [for (final i in picked) page.files[i]],
        covers: [for (final i in picked) page.covers[i]],
        lines: [for (final i in picked) page.lines[i]],
      );

  void _stop(String id, LinkTransferState state, {String? reason}) {
    final job = _jobs.remove(id);
    if (job == null) return;
    _release(job);
    final status = transfers.byId(id)?.status;
    if (status == null || !status.state.active) return;
    transfers.update(
      status.copyWith(state: state, reason: reason, waiting: false),
    );
  }

  void _release(_Outgoing job) {
    job.cancelTimer?.cancel();
    job.waitTimer?.cancel();
    job.waitTimer = null;
    final release = job.release;
    job.release = null;
    if (release != null) unawaited(release());
  }
}
