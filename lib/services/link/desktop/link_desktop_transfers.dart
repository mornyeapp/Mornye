import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/services/link/desktop/link_arriving_files.dart';
import 'package:mornye/services/link/desktop/link_phone_sources.dart';
import 'package:mornye/services/link/desktop/link_transfer_songs.dart';
import 'package:mornye/services/link/link_host_router.dart';
import 'package:mornye/services/link/link_permissions.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/link/link_transfers.dart';
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('LinkDesktopTransfers');

/// The whole file of the phone song `name` from the phone `deviceId`, once
/// it is in the received folder; `onProgress` hears the bytes so far.
typedef LinkPhoneSongFetch =
    Future<String> Function(
      String deviceId,
      String name, {
      void Function(int received, int size)? onProgress,
    });

LinkException _invalid(String message) => LinkException('invalid', message);

/// [refused] by the phone's owner, [withheld] by this device's.
enum _Outcome { saved, skipped, failed, noSpace, refused, withheld, stopped }

class _Stopped implements Exception {
  const _Stopped();
}

/// A phone's songs the desktop copies in, queued or running.
class _Incoming {
  _Incoming({
    required this.id,
    required this.deviceId,
    required this.songs,
    required this.canWait,
  });

  final String id;
  final String deviceId;
  final List<LinkIncomingSong> songs;

  /// Its phone keeps answering file requests through a drop, so the
  /// transfer waits for it instead of failing (contract 13.8).
  bool canWait;

  /// Whether the song in flight was asked for once more already.
  bool askedAgain = false;
  final skipped = <int>[];
  final failed = <int>[];
  var _stop = Completer<void>();
  int index = 0;
  int received = 0;
  int? size;
  int saved = 0;
  bool started = false;
  bool cancelled = false;
  bool disconnected = false;

  /// Set while its phone is gone and the transfer waits for it.
  bool waiting = false;

  /// The song in flight went through a drop: a late failure of its upload
  /// asks for it once more.
  bool dropped = false;
  Timer? waitTimer;
  DateTime? reported;

  /// Completes when the transfer is cancelled or its phone drops.
  Future<void> get stopped => _stop.future;

  void stop() {
    if (!_stop.isCompleted) _stop.complete();
  }

  /// Ready to run again after its phone came back.
  void rearm() {
    if (_stop.isCompleted) _stop = Completer<void>();
  }
}

/// Song transfers between the desktop and connected phones (contract 13).
///
/// Incoming transfers (a phone's `transfers/offer`, or the owner's "Save to
/// this computer") run one at a time in arrival order: each song the
/// desktop does not have yet is asked of the phone, waited for until whole
/// in the received folder, copied into the download folder and recorded as
/// a download, while `transfers.status` keeps the phone informed. Outgoing
/// transfers ("Send to (phone)") offer the desktop's songs to a phone,
/// which runs them and reports back.
///
/// A phone that drops does not fail its transfers at once (contract 13.8):
/// they wait up to [reconnectWindow] for it, incoming ones only when the
/// phone offered with `wait` or the owner asked here, and go on once it is
/// back. An outgoing transfer that failed this way still takes the phone's
/// later status, so one the phone finished meanwhile ends as finished.
class LinkDesktopTransfers {
  LinkDesktopTransfers({
    required LinkTransfers Function() store,
    required Future<int> Function(Map<String, dynamic> message, String deviceId)
    send,
    required LinkPhoneSongFetch fetch,
    required LinkCatalogIndex? Function() index,
    required LinkTransferDownloads Function() downloads,
    required bool Function(String deviceId) connected,
    required String Function(String deviceId) deviceName,
    Future<bool> Function(String deviceId)? isPhone,
    bool Function(String deviceId)? withheld,
    Future<Map<String, String>> Function(String deviceId)? covers,
    void Function(String deviceId)? onSaved,
    void Function(LinkTransfer transfer)? onOffer,
    DateTime Function()? now,
    String Function()? newId,
    this.progressInterval = const Duration(milliseconds: 250),
    this.reconnectWindow = linkTransferReconnectWindow,
  }) : _store = store,
       _send = send,
       _fetch = fetch,
       _index = index,
       _downloads = downloads,
       _connected = connected,
       _deviceName = deviceName,
       _isPhone = isPhone ?? ((_) async => true),
       _withheld = withheld ?? ((_) => false),
       _covers = covers ?? ((_) async => const {}),
       _onSaved = onSaved,
       _onOffer = onOffer,
       _now = now ?? DateTime.now,
       _newId = newId ?? newLinkTransferId;

  /// The shortest time between two byte progress reports (four a second).
  final Duration progressInterval;

  /// How long a transfer waits for its dropped phone.
  final Duration reconnectWindow;

  final LinkTransfers Function() _store;
  final Future<int> Function(Map<String, dynamic> message, String deviceId)
  _send;
  final LinkPhoneSongFetch _fetch;
  final LinkCatalogIndex? Function() _index;
  final LinkTransferDownloads Function() _downloads;
  final bool Function(String deviceId) _connected;
  final String Function(String deviceId) _deviceName;
  final Future<bool> Function(String deviceId) _isPhone;

  /// Whether this device no longer lets the phone [deviceId] send it songs.
  final bool Function(String deviceId) _withheld;
  final Future<Map<String, String>> Function(String deviceId) _covers;
  final void Function(String deviceId)? _onSaved;
  final void Function(LinkTransfer transfer)? _onOffer;
  final DateTime Function() _now;
  final String Function() _newId;

  /// Incoming transfers queued or running, by id.
  final _incoming = <String, _Incoming>{};
  final _waiting = <_Incoming>[];
  _Incoming? _running;

  /// Incoming transfers that gave up waiting for their phone, and when: the
  /// phone's own window may run later, and its offer takes them up again.
  final _givenUp = <String, ({_Incoming job, DateTime at})>{};

  /// Active outgoing transfers: the phone each was offered to, by id.
  final _outgoing = <String, String>{};

  /// Outgoing transfers waiting for their dropped phone, until they fail.
  final _outgoingWaits = <String, Timer>{};

  /// Outgoing transfers that failed when their phone dropped: the phone may
  /// still finish them and say so when it is back.
  final _late = <String, String>{};

  /// Cancels the phone could not hear, sent once it is back.
  final _unsentCancels = <String, String>{};
  bool _closed = false;

  /// Registers `transfers/offer` on [router].
  void register(LinkHostRouter router) =>
      router.register(LinkOps.transfersOffer, _offer);

  /// `transfers/offer`: queues the songs a phone offers.
  Future<Object?> _offer(LinkRequest request) async {
    final deviceId = request.deviceId;
    final transferId = request.args['transferId'];
    final raw = request.args['songs'];
    if (deviceId.isEmpty ||
        transferId is! String ||
        !isLinkTransferId(transferId) ||
        raw is! List) {
      throw _invalid('Pass transferId and songs');
    }
    if (!await _isPhone(deviceId)) {
      throw _invalid('Only a paired phone can send songs');
    }
    final songs = [
      for (final json in raw.take(linkTransferOfferLimit))
        ?LinkPhoneSong.fromJson(json),
    ];
    if (songs.isEmpty) throw _invalid('No song to receive');
    final covers = await _covers(deviceId);
    if (_closed) throw const LinkException('unavailable', 'Link stopped');
    final wait = request.args['wait'] == true;
    // An offer sent again (a retry, or a phone back after a drop) is the
    // same transfer.
    final known = _store().byId(transferId);
    if (known != null) {
      if (known.direction == LinkTransferDirection.incoming &&
          known.peerId == deviceId) {
        if (wait) _offeredAgain(transferId, deviceId);
        return {'accepted': known.status.total};
      }
      throw _invalid('The transfer id is taken');
    }
    final transfer = _enqueue(deviceId, transferId, [
      for (final song in songs)
        (song: song, coverPath: covers[song.coverKey] ?? song.coverUrl),
    ], canWait: wait);
    _onOffer?.call(transfer);
    return {'accepted': songs.length};
  }

  /// A phone that offered with `wait` posted [id] again after a drop: it
  /// goes on if it waits, and the phone hears where it stands.
  void _offeredAgain(String id, String deviceId) {
    final job = _incoming[id] ?? _revive(id, deviceId);
    if (job != null) {
      job.canWait = true;
      if (job.waiting) {
        _resume(job);
        return;
      }
    }
    final status = _store().byId(id)?.status;
    if (status != null) _pushTo(deviceId, status);
  }

  /// The given-up transfer [id] of [deviceId], waiting again so that its
  /// phone's offer resumes it.
  _Incoming? _revive(String id, String deviceId) {
    final now = _now();
    _givenUp.removeWhere(
      (_, given) => now.difference(given.at) > linkTransferRevivable,
    );
    final job = _givenUp[id]?.job;
    if (job == null || job.deviceId != deviceId) return null;
    _givenUp.remove(id);
    job
      ..disconnected = false
      ..waiting = true;
    _incoming[id] = job;
    _waiting.insert(0, job);
    _store().update(
      _status(job, LinkTransferState.queued),
      cancel: () => _cancelIncoming(id),
    );
    return job;
  }

  /// "Save to this computer": copies [songs] of the phone [deviceId] into
  /// the download folder, as transfers of at most [linkTransferOfferLimit]
  /// songs each; returns them.
  List<LinkTransfer> receive(String deviceId, List<LinkIncomingSong> songs) {
    if (_closed) return const [];
    return [
      for (var start = 0; start < songs.length; start += linkTransferOfferLimit)
        _enqueue(
          deviceId,
          _newId(),
          songs.sublist(
            start,
            min(start + linkTransferOfferLimit, songs.length),
          ),
          // Only file requests go to the phone, which every version answers.
          canWait: true,
          retryable: true,
        ),
    ];
  }

  LinkTransfer _enqueue(
    String deviceId,
    String id,
    List<LinkIncomingSong> songs, {
    required bool canWait,
    bool retryable = false,
  }) {
    final job = _Incoming(
      id: id,
      deviceId: deviceId,
      songs: songs,
      canWait: canWait,
    );
    final transfer = LinkTransfer(
      direction: LinkTransferDirection.incoming,
      peerId: deviceId,
      peerName: _deviceName(deviceId),
      entries: [for (final song in songs) linkIncomingEntry(song)],
      status: _status(job, LinkTransferState.queued),
      startedAt: _now(),
    );
    _incoming[id] = job;
    _waiting.add(job);
    _store().add(
      transfer,
      cancel: () => _cancelIncoming(id),
      // A phone's own offer is retried on the phone, which has its files.
      retry: retryable
          ? (indexes) async {
              if (_closed) return LinkRetryRefusal.off;
              if (!_connected(deviceId)) return LinkRetryRefusal.disconnected;
              final replaces =
                  indexes.length == _store().retryableOf(id).length;
              receive(deviceId, [for (final index in indexes) songs[index]]);
              // Replaced once every song left goes again: never taken up.
              if (replaces) _givenUp.remove(id);
              return null;
            }
          : null,
    );
    _push(job, transfer.status);
    _pump();
    return transfer;
  }

  /// Starts the first queued transfer whose phone is here, once none runs.
  void _pump() {
    if (_closed || _running != null) return;
    final next = _waiting.indexWhere((job) => !job.waiting);
    if (next < 0) return;
    final job = _running = _waiting.removeAt(next);
    unawaited(
      _run(job)
          .catchError((Object error, StackTrace stack) {
            _log.e('A song transfer stopped', error, stack);
            _finish(job, LinkTransferState.failed, reason: 'error');
          })
          .whenComplete(() {
            // A transfer waiting for its phone stays known.
            if (!_waiting.contains(job)) _incoming.remove(job.id);
            if (identical(_running, job)) _running = null;
            _pump();
          }),
    );
  }

  Future<void> _run(_Incoming job) async {
    job
      ..rearm()
      ..started = true;
    _report(job, LinkTransferState.running);
    final LinkTransferDownloads downloads;
    try {
      downloads = _downloads();
    } on Object catch (error) {
      _log.w('No download folder for a song transfer: $error');
      return _finish(job, LinkTransferState.failed, reason: 'no_folder');
    }
    // A transfer back from waiting goes on with the song it was copying.
    for (var i = job.index; i < job.songs.length; i++) {
      if (job.cancelled) {
        return _finish(job, LinkTransferState.cancelled);
      }
      if (job.disconnected || !_connected(job.deviceId)) return _lost(job);
      job
        ..index = i
        ..received = 0
        ..size = job.songs[i].song.size > 0 ? job.songs[i].song.size : null;
      switch (await _receiveSong(job, i, downloads)) {
        case _Outcome.saved:
          job.saved++;
        case _Outcome.skipped:
          job.skipped.add(i);
        case _Outcome.failed:
          job.failed.add(i);
        case _Outcome.noSpace:
          job.failed.add(i);
          job.index = i + 1;
          return _finish(
            job,
            LinkTransferState.failed,
            reason: linkTransferNoSpace,
          );
        case _Outcome.refused:
          return _refuse(job, reason: linkForbiddenCode);
        case _Outcome.withheld:
          return _refuse(job);
        case _Outcome.stopped:
          // The song in flight is discarded.
          return job.cancelled
              ? _finish(job, LinkTransferState.cancelled)
              : _lost(job);
      }
      job
        ..index = i + 1
        ..received = 0
        ..size = null
        ..dropped = false
        ..askedAgain = false;
      if (i + 1 < job.songs.length) _report(job, LinkTransferState.running);
    }
    _finish(job, LinkTransferState.done);
    if (job.saved > 0) _onSaved?.call(job.deviceId);
  }

  /// [job]'s phone dropped: it waits for the phone when it can, else it
  /// fails as today.
  void _lost(_Incoming job) {
    if (_withheld(job.deviceId)) return _refuse(job);
    if (!job.canWait || job.disconnected) {
      job.disconnected = true;
      return _finish(job, LinkTransferState.failed, reason: 'disconnected');
    }
    if (_connected(job.deviceId)) {
      // Back before the run noticed: it goes on at once.
      job.dropped = true;
      _waiting.insert(0, job);
      return;
    }
    _park(job);
  }

  /// Holds [job] until its phone is back or [reconnectWindow] ran out;
  /// meanwhile other phones' transfers run.
  void _park(_Incoming job) {
    if (job.waiting) return;
    job
      ..waiting = true
      ..dropped = true
      ..received = 0;
    // The one that ran goes on first; queued ones keep their place.
    if (!_waiting.contains(job)) _waiting.insert(0, job);
    job.waitTimer?.cancel();
    job.waitTimer = Timer(reconnectWindow, () => _giveUp(job));
    _report(
      job,
      job.started ? LinkTransferState.running : LinkTransferState.queued,
    );
  }

  /// [job]'s phone is back: it queues again, first in line.
  void _resume(_Incoming job) {
    if (!job.waiting || job.cancelled) return;
    if (_withheld(job.deviceId)) {
      _waiting.remove(job);
      _incoming.remove(job.id);
      return _refuse(job);
    }
    job
      ..waiting = false
      ..rearm();
    job.waitTimer?.cancel();
    job.waitTimer = null;
    _report(job, LinkTransferState.queued);
    _pump();
  }

  /// Ends [job] as refused, by default by this device's own setting: at
  /// once, also while it waits, the songs not copied left for a Retry.
  void _refuse(_Incoming job, {String reason = linkHostForbiddenCode}) {
    job.waitTimer?.cancel();
    job
      ..waitTimer = null
      ..waiting = false
      ..received = 0;
    _finish(job, LinkTransferState.failed, reason: reason);
  }

  /// Ends at once the queued and waiting transfers of the phones this
  /// device no longer lets send it songs; a running one ends at its next
  /// song, which is not asked for.
  void refuseWithheld() {
    for (final job in _incoming.values.toList()) {
      if (job.cancelled || !_withheld(job.deviceId)) continue;
      if (!_waiting.remove(job)) continue;
      _incoming.remove(job.id);
      _refuse(job);
    }
  }

  /// [job]'s phone did not come back in time.
  void _giveUp(_Incoming job) {
    if (!job.waiting || _closed) return;
    job
      ..waiting = false
      ..disconnected = true;
    _waiting.remove(job);
    _incoming.remove(job.id);
    _finish(job, LinkTransferState.failed, reason: 'disconnected');
    _givenUp[job.id] = (job: job, at: _now());
    // Bounded: the oldest give way.
    while (_givenUp.length > 200) {
      _givenUp.remove(_givenUp.keys.first);
    }
  }

  /// Receives song [index] of [job]: skipped when the desktop has it, else
  /// fetched whole from the phone, stored and recorded.
  Future<_Outcome> _receiveSong(
    _Incoming job,
    int index,
    LinkTransferDownloads downloads,
  ) async {
    final song = job.songs[index].song;
    final historyId = linkTransferHistoryId(job.deviceId, song.name);
    if (await _has(song, historyId, downloads)) return _Outcome.skipped;
    String? path;
    while (path == null) {
      try {
        final fetch = _fetch(
          job.deviceId,
          song.name,
          onProgress: (received, size) => _progress(job, index, received, size),
        );
        fetch.ignore();
        path = await Future.any([
          fetch,
          job.stopped.then<String>((_) => throw const _Stopped()),
        ]);
      } on _Stopped {
        return _Outcome.stopped;
      } on Object catch (error) {
        _log.w('Could not receive ${song.name}: $error');
        // A refusal, the phone's or this device's, is never asked again.
        if (!job.cancelled) {
          if (error is LinkRefused) return _Outcome.refused;
          if (error is LinkException && error.code == linkHostForbiddenCode) {
            return _Outcome.withheld;
          }
        }
        if (job.cancelled || !_connected(job.deviceId)) {
          return _Outcome.stopped;
        }
        if (error is LinkException && error.code == linkTransferNoSpace) {
          return _Outcome.noSpace;
        }
        // Asked for once more at most: an upload the drop cut off fails
        // late, and one the phone marked resumable sends only the rest.
        final cutOff = job.dropped;
        job.dropped = false;
        if (job.askedAgain ||
            !(cutOff || (error is LinkUploadBrokeOff && error.resumable))) {
          return _Outcome.failed;
        }
        job.askedAgain = true;
      }
    }
    if (job.cancelled) return _Outcome.stopped;
    try {
      await _save(song, path, historyId, downloads);
      return _Outcome.saved;
    } on Object catch (error) {
      _log.w('Could not save ${song.name}: $error');
      // The next songs would not fit either.
      return isLinkNoSpaceError(error) ? _Outcome.noSpace : _Outcome.failed;
    }
  }

  /// Whether the desktop already has [song]: its identity index resolves it
  /// (as phone songs are hidden, contract 12.3), or an earlier transfer
  /// saved it and the file is still there.
  Future<bool> _has(
    LinkPhoneSong song,
    String historyId,
    LinkTransferDownloads downloads,
  ) async {
    if (_index()?.songIdForRef(linkPhoneSongRef(song)) != null) return true;
    try {
      return await downloads.has(historyId);
    } on Object catch (error) {
      _log.w('Could not look up a received song: $error');
      return false;
    }
  }

  /// Copies the received file into the download folder and records it.
  Future<void> _save(
    LinkPhoneSong song,
    String path,
    String historyId,
    LinkTransferDownloads downloads,
  ) async {
    final item = linkReceivedHistory(
      song,
      id: historyId,
      path: path,
      downloadedAt: _now(),
    );
    final stored = await downloads.store(item);
    try {
      await downloads.record(
        item.copyWith(
          filePath: stored.filePath,
          storageMode: stored.storageMode,
          downloadTreeUri: stored.treeUri,
          safRelativeDir: stored.relativeDir,
          safFileName: stored.fileName,
        ),
      );
    } on Object {
      // A copy without its record is no download; leave nothing behind.
      try {
        await File(stored.filePath).delete();
      } on FileSystemException {
        // Already gone.
      }
      rethrow;
    }
  }

  /// Byte progress of song [index], reported at most every
  /// [progressInterval].
  void _progress(_Incoming job, int index, int received, int size) {
    if (_closed ||
        job.cancelled ||
        job.disconnected ||
        job.waiting ||
        job.index != index) {
      return;
    }
    job
      ..received = received
      ..size = size > 0 ? size : job.size;
    final now = _now();
    final last = job.reported;
    if (last != null && now.difference(last) < progressInterval) return;
    _report(job, LinkTransferState.running);
  }

  LinkTransferStatus _status(
    _Incoming job,
    LinkTransferState state, {
    String? reason,
  }) => LinkTransferStatus(
    transferId: job.id,
    state: state,
    total: job.songs.length,
    index: job.index,
    received: state.active ? job.received : 0,
    size: state.active ? job.size : null,
    skipped: List.unmodifiable(job.skipped),
    failed: List.unmodifiable(job.failed),
    reason: reason,
    waiting: job.waiting,
  );

  /// Shows [state] of [job] here and tells its phone.
  void _report(_Incoming job, LinkTransferState state, {String? reason}) {
    if (_closed) return;
    final status = _status(job, state, reason: reason);
    job.reported = _now();
    _store().update(status);
    // A phone that dropped hears nothing more.
    if (!job.disconnected && !job.waiting) _push(job, status);
  }

  void _push(_Incoming job, LinkTransferStatus status) =>
      _pushTo(job.deviceId, status);

  void _pushTo(String deviceId, LinkTransferStatus status) => unawaited(
    _send({
      'type': LinkMessageTypes.transfersStatus,
      ...status.toJson(),
    }, deviceId).catchError((Object _) => 0),
  );

  void _finish(_Incoming job, LinkTransferState state, {String? reason}) =>
      _report(job, state, reason: reason);

  /// Stops the incoming transfer [id]: a queued one at once, the running
  /// one after discarding the song in flight.
  void _cancelIncoming(String id) {
    final job = _incoming[id];
    if (job == null || job.cancelled) return;
    job.cancelled = true;
    job.waitTimer?.cancel();
    if (_waiting.remove(job)) {
      _incoming.remove(id);
      job.waiting = false;
      _finish(job, LinkTransferState.cancelled);
    } else {
      job.stop();
    }
  }

  /// "Send to (phone)": offers [songs] to the phone [deviceId], as
  /// transfers of at most [linkTransferOfferLimit] songs each; returns them.
  /// The phone runs them and reports their status.
  Future<List<LinkTransfer>> send(
    String deviceId,
    List<LinkOutgoingSong> songs,
  ) async {
    final transfers = <LinkTransfer>[];
    for (
      var start = 0;
      start < songs.length && !_closed;
      start += linkTransferOfferLimit
    ) {
      final chunk = songs.sublist(
        start,
        min(start + linkTransferOfferLimit, songs.length),
      );
      final id = _newId();
      final transfer = LinkTransfer(
        direction: LinkTransferDirection.outgoing,
        peerId: deviceId,
        peerName: _deviceName(deviceId),
        entries: [for (final song in chunk) linkOutgoingEntry(song)],
        status: LinkTransferStatus(
          transferId: id,
          state: LinkTransferState.queued,
          total: chunk.length,
        ),
        startedAt: _now(),
      );
      _outgoing[id] = deviceId;
      _store().add(
        transfer,
        cancel: () => unawaited(_cancelOutgoing(id)),
        retry: (indexes) async {
          if (_closed) return LinkRetryRefusal.off;
          if (!_connected(deviceId)) return LinkRetryRefusal.disconnected;
          // Only a Retry of every song left replaces it; the row then goes.
          final replaces = indexes.length == _store().retryableOf(id).length;
          final offered = await send(deviceId, [
            for (final index in indexes) chunk[index],
          ]);
          var started = false;
          for (final transfer in offered) {
            if (_outgoing.containsKey(transfer.id)) {
              started = true;
            } else {
              // A retry that reached no phone keeps the row it retries.
              _store().remove(transfer.id);
            }
          }
          if (!started) return LinkRetryRefusal.disconnected;
          if (!replaces) return null;
          // Replaced: a phone still running it stops, and its later status
          // no longer takes the row up.
          _late.remove(id);
          unawaited(
            _send({
              'type': LinkMessageTypes.transfersCancel,
              'transferId': id,
            }, deviceId).catchError((Object _) => 0),
          );
          return null;
        },
      );
      transfers.add(transfer);
      final delivered = await _send({
        'type': LinkMessageTypes.transfersOffer,
        'transferId': id,
        'songs': [for (final song in chunk) song.song.toJson()],
      }, deviceId).catchError((Object _) => 0);
      if (delivered == 0) _endOutgoing(id, LinkTransferState.failed);
    }
    return transfers;
  }

  /// Asks the phone to stop the outgoing transfer [id]; it reports
  /// `cancelled`. Without the phone it is marked cancelled here.
  Future<void> _cancelOutgoing(String id) async {
    final deviceId = _outgoing[id];
    if (deviceId == null) return;
    final delivered = await _send({
      'type': LinkMessageTypes.transfersCancel,
      'transferId': id,
    }, deviceId).catchError((Object _) => 0);
    if (delivered == 0) {
      // The phone may still run it: it hears the cancel once back.
      _unsentCancels[id] = deviceId;
      _endOutgoing(id, LinkTransferState.cancelled);
    }
  }

  /// Ends the outgoing transfer [id] here: `failed` means the phone is gone.
  void _endOutgoing(String id, LinkTransferState state) {
    _outgoing.remove(id);
    _outgoingWaits.remove(id)?.cancel();
    if (_closed) return;
    final store = _store();
    final transfer = store.byId(id);
    if (transfer == null || !transfer.active) return;
    store.update(
      transfer.status.copyWith(
        state: state,
        reason: state == LinkTransferState.failed ? 'disconnected' : null,
        waiting: false,
      ),
    );
  }

  /// The outgoing transfer [id]'s phone dropped: it waits for the phone,
  /// then fails, still taking the phone's later status.
  void _waitOutgoing(String id, String deviceId) {
    if (_outgoingWaits.containsKey(id)) return;
    final store = _store();
    final status = store.byId(id)?.status;
    if (status == null || !status.state.active) return;
    store.update(status.copyWith(waiting: true));
    _outgoingWaits[id] = Timer(reconnectWindow, () {
      _outgoingWaits.remove(id);
      if (_outgoing[id] != deviceId) return;
      _endOutgoing(id, LinkTransferState.failed);
      _late[id] = deviceId;
      // Bounded: the oldest give way.
      while (_late.length > 200) {
        _late.remove(_late.keys.first);
      }
    });
  }

  /// Takes `transfers.status` and `transfers.cancel` from the phone
  /// [deviceId]; returns whether [message] was one of them.
  bool onMessage(String deviceId, Map<String, dynamic> message) {
    switch (message['type']) {
      case LinkMessageTypes.transfersStatus:
        final status = LinkTransferStatus.fromJson(message);
        if (status == null || _closed) return true;
        final id = status.transferId;
        if (_outgoing[id] != deviceId) {
          // Failed here when the phone dropped; the phone went on with it.
          if (_late[id] != deviceId) return true;
          _late.remove(id);
          // Without its row it has no Stop here; the phone keeps its own.
          if (_store().byId(id) == null) return true;
          if (status.state.active) _outgoing[id] = deviceId;
          _store().update(status, cancel: () => unawaited(_cancelOutgoing(id)));
          return true;
        }
        _outgoingWaits.remove(id)?.cancel();
        if (!status.state.active) _outgoing.remove(id);
        _store().update(status);
        return true;
      case LinkMessageTypes.transfersCancel:
        final id = message['transferId'];
        if (id is String && _incoming[id]?.deviceId == deviceId) {
          _cancelIncoming(id);
        }
        // A phone that retried it replaced it: never taken up again.
        if (id is String && _givenUp[id]?.job.deviceId == deviceId) {
          _givenUp.remove(id);
        }
        return true;
    }
    return false;
  }

  /// Follows which phones are connected: the transfers of a phone that
  /// dropped wait for it ([reconnectWindow]) or, for a phone that cannot
  /// go on, fail as `disconnected`; those of a phone back go on.
  void keepConnected(Set<String> deviceIds) {
    for (final job in _incoming.values.toList()) {
      if (deviceIds.contains(job.deviceId)) {
        if (job.waiting) _resume(job);
        continue;
      }
      if (job.disconnected || job.waiting) continue;
      if (!job.canWait) {
        job.disconnected = true;
        if (_waiting.remove(job)) {
          _incoming.remove(job.id);
          _finish(job, LinkTransferState.failed, reason: 'disconnected');
        } else {
          job.stop();
        }
      } else if (_waiting.contains(job)) {
        _park(job);
      } else {
        // The run notices and parks it.
        job.stop();
      }
    }
    for (final MapEntry(key: id, value: deviceId)
        in _outgoing.entries.toList()) {
      if (deviceIds.contains(deviceId)) {
        final wait = _outgoingWaits.remove(id);
        if (wait != null) {
          wait.cancel();
          final status = _store().byId(id)?.status;
          if (status != null) _store().update(status.copyWith(waiting: false));
        }
      } else {
        _waitOutgoing(id, deviceId);
      }
    }
    for (final MapEntry(key: id, value: deviceId)
        in _unsentCancels.entries.toList()) {
      if (!deviceIds.contains(deviceId)) continue;
      _unsentCancels.remove(id);
      unawaited(
        _send({
          'type': LinkMessageTypes.transfersCancel,
          'transferId': id,
        }, deviceId).catchError((Object _) => 0),
      );
    }
  }

  /// Stops every transfer; the host is going away. Those still active end
  /// failed, without a Retry: nothing here runs them any more.
  void close() {
    if (_closed) return;
    final active = {..._incoming.keys, ..._outgoing.keys};
    _closed = true;
    for (final job in _incoming.values) {
      job.cancelled = true;
      job.waitTimer?.cancel();
      job.stop();
    }
    for (final wait in _outgoingWaits.values) {
      wait.cancel();
    }
    _outgoingWaits.clear();
    _waiting.clear();
    _outgoing.clear();
    _late.clear();
    _givenUp.clear();
    _unsentCancels.clear();
    try {
      final store = _store();
      for (final id in active) {
        final status = store.byId(id)?.status;
        if (status == null || !status.state.active) continue;
        store.update(
          status.copyWith(
            state: LinkTransferState.failed,
            reason: 'disconnected',
            waiting: false,
          ),
          keepRetry: false,
        );
      }
    } on Object catch (error) {
      // The list goes with the app when both are torn down.
      _log.d('Transfers not ended in the list: $error');
    }
  }
}

/// The latest transfer a phone offered the desktop, for its notice.
class LinkTransferOfferNotice extends Notifier<LinkTransfer?> {
  @override
  LinkTransfer? build() => null;

  void show(LinkTransfer transfer) => state = transfer;
}

final linkTransferOfferNoticeProvider =
    NotifierProvider<LinkTransferOfferNotice, LinkTransfer?>(
      LinkTransferOfferNotice.new,
    );
