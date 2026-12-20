import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/services/link/link_protocol.dart';

export 'package:mornye/services/link/link_protocol.dart'
    show LinkTransferState, LinkTransferStatus;

/// Why a Retry did not start.
enum LinkRetryRefusal {
  /// The other device is not connected.
  disconnected,

  /// The other device took none of the songs.
  refused,

  /// Mornye Link is not running here.
  off,

  /// A Retry of the same transfer is starting.
  starting,
}

/// Starts the songs at [indexes] of a stopped transfer again, as a new
/// transfer of the same direction; completes with null once it started.
typedef LinkTransferRetry =
    Future<LinkRetryRefusal?> Function(List<int> indexes);

/// Whether [error] is the storage being full.
bool isLinkNoSpaceError(Object error) {
  if (error is! FileSystemException) return false;
  // ENOSPC is 28 on Linux, Android, macOS and iOS; Windows has two codes.
  final code = error.osError?.errorCode;
  return code == 28 || (Platform.isWindows && (code == 112 || code == 39));
}

/// Which way a transfer goes for this device.
enum LinkTransferDirection {
  /// The other device's songs are copied here.
  incoming,

  /// This device's songs are copied to the other one.
  outgoing,
}

/// One song of a transfer, as the Transfers list shows it.
class LinkTransferEntry {
  const LinkTransferEntry({
    required this.title,
    required this.artist,
    this.album,
    this.coverPath,
  });

  final String title;
  final String artist;
  final String? album;

  /// A local cover file or an `http(s)` address, when this device knows one.
  final String? coverPath;
}

/// How one song of a transfer stands.
enum LinkTransferEntryState { pending, running, saved, skipped, failed }

/// A transfer between this device and a linked one (contract section 13):
/// the songs in offer order and the latest status the receiving device
/// reported, or this device's own when it receives.
class LinkTransfer {
  const LinkTransfer({
    required this.direction,
    required this.peerId,
    required this.peerName,
    required this.entries,
    required this.status,
    required this.startedAt,
    this.finishedAt,
  });

  final LinkTransferDirection direction;

  /// The other device: a phone's device id on the desktop, the desktop's
  /// server id on the phone.
  final String peerId;
  final String peerName;
  final List<LinkTransferEntry> entries;
  final LinkTransferStatus status;
  final DateTime startedAt;

  /// When the transfer stopped running (done, cancelled or failed).
  final DateTime? finishedAt;

  String get id => status.transferId;
  bool get active => status.state.active;

  LinkTransferEntryState stateOf(int index) {
    if (index < status.index) {
      if (status.failed.contains(index)) return LinkTransferEntryState.failed;
      if (status.skipped.contains(index)) {
        return LinkTransferEntryState.skipped;
      }
      return LinkTransferEntryState.saved;
    }
    if (index == status.index && status.state == LinkTransferState.running) {
      return LinkTransferEntryState.running;
    }
    return LinkTransferEntryState.pending;
  }

  /// The songs a Retry copies again: those that failed and, when the
  /// transfer failed as a whole, those it did not reach. None while it
  /// runs or after the owner stopped it.
  List<int> get retryable {
    final state = status.state;
    if (state != LinkTransferState.done && state != LinkTransferState.failed) {
      return const [];
    }
    return [
      for (var i = 0; i < status.total; i++)
        if (status.failed.contains(i) ||
            state == LinkTransferState.failed && i >= status.index)
          i,
    ];
  }

  LinkTransfer withStatus(LinkTransferStatus status, DateTime now) =>
      LinkTransfer(
        direction: direction,
        peerId: peerId,
        peerName: peerName,
        entries: entries,
        status: status,
        startedAt: startedAt,
        finishedAt: status.state.active ? null : (finishedAt ?? now),
      );
}

/// The transfers of this app run, newest first. Engines add theirs with a
/// cancel handler and report status; the UI lists them and cancels or
/// clears them. Nothing is kept across launches.
class LinkTransfers extends Notifier<List<LinkTransfer>> {
  LinkTransfers({DateTime Function()? now}) : _now = now ?? DateTime.now;

  final _cancels = <String, void Function()>{};
  final _retries = <String, LinkTransferRetry>{};
  final _retrying = <String>{};

  /// Songs of a stopped transfer already started again, one at a time.
  final _retried = <String, Set<int>>{};
  final DateTime Function() _now;

  @override
  List<LinkTransfer> build() => const [];

  LinkTransfer? byId(String id) {
    for (final transfer in state) {
      if (transfer.id == id) return transfer;
    }
    return null;
  }

  /// Adds [transfer] in front; [cancel] stops it (and tells the other
  /// device) when the listener asks to, [retry] starts its failed songs
  /// again once it stopped.
  void add(
    LinkTransfer transfer, {
    void Function()? cancel,
    LinkTransferRetry? retry,
  }) {
    if (cancel != null) _cancels[transfer.id] = cancel;
    if (retry != null) _retries[transfer.id] = retry;
    state = [
      transfer,
      for (final other in state)
        if (other.id != transfer.id) other,
    ];
  }

  /// The songs of [id] a Retry can still copy: its
  /// [LinkTransfer.retryable] ones not already retried. None without a
  /// retry handler.
  List<int> retryableOf(String id) {
    final transfer = byId(id);
    if (transfer == null || !_retries.containsKey(id)) return const [];
    final retried = _retried[id] ?? const <int>{};
    return [
      for (final index in transfer.retryable)
        if (!retried.contains(index)) index,
    ];
  }

  /// Whether [id] stopped with songs a Retry can copy again.
  bool canRetry(String id) =>
      !_retrying.contains(id) && retryableOf(id).isNotEmpty;

  /// Starts the [indexes] of [id] again (all its [retryableOf] songs
  /// without them) as a new transfer; finished songs never go again. The
  /// stopped row gives way once all its songs are retried. Completes with
  /// null once a transfer started, else why not.
  Future<LinkRetryRefusal?> retry(String id, [List<int>? indexes]) async {
    final run = _retries[id];
    if (run == null) return LinkRetryRefusal.off;
    if (!_retrying.add(id)) return LinkRetryRefusal.starting;
    // Its Retry buttons go while it starts.
    state = [...state];
    try {
      final retryable = retryableOf(id);
      final chosen = indexes == null
          ? retryable
          : [
              for (final index in indexes.toSet())
                if (retryable.contains(index)) index,
            ];
      if (chosen.isEmpty) return LinkRetryRefusal.refused;
      final refusal = await run(chosen);
      // An engine that stopped never takes it: the button goes.
      if (refusal == LinkRetryRefusal.off) _retries.remove(id);
      if (refusal != null) return refusal;
      if (chosen.length == retryable.length) {
        remove(id);
      } else {
        (_retried[id] ??= {}).addAll(chosen);
      }
      return null;
    } finally {
      _retrying.remove(id);
      // The row's Retry buttons follow.
      state = [...state];
    }
  }

  /// Removes the transfer [id] from the list.
  void remove(String id) {
    _cancels.remove(id);
    _retries.remove(id);
    _retried.remove(id);
    state = [
      for (final transfer in state)
        if (transfer.id != id) transfer,
    ];
  }

  /// Takes [status] for the transfer it names; unknown ids are ignored.
  /// [cancel] stops it again when a stopped transfer runs once more;
  /// without [keepRetry] it can no longer be retried.
  void update(
    LinkTransferStatus status, {
    void Function()? cancel,
    bool keepRetry = true,
  }) {
    if (!keepRetry) _retries.remove(status.transferId);
    var found = false;
    final next = [
      for (final transfer in state)
        if (transfer.id == status.transferId)
          () {
            found = true;
            return transfer.withStatus(status, _now());
          }()
        else
          transfer,
    ];
    if (!found) return;
    if (!status.state.active) {
      _cancels.remove(status.transferId);
    } else if (cancel != null) {
      _cancels[status.transferId] = cancel;
    }
    state = next;
  }

  /// Asks the engine running [id] to stop it.
  void cancel(String id) => _cancels[id]?.call();

  /// Removes the transfers that stopped.
  void clearFinished() {
    for (final transfer in state) {
      if (!transfer.active) {
        _retries.remove(transfer.id);
        _retried.remove(transfer.id);
      }
    }
    state = [
      for (final transfer in state)
        if (transfer.active) transfer,
    ];
  }
}

final linkTransfersProvider =
    NotifierProvider<LinkTransfers, List<LinkTransfer>>(LinkTransfers.new);
