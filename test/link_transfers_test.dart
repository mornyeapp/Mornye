import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/link/link_transfers.dart';

void main() {
  test('transfer ids are 32 lowercase hex characters', () {
    final id = newLinkTransferId(Random(1));
    expect(isLinkTransferId(id), isTrue);
    expect(isLinkTransferId(newLinkTransferId()), isTrue);
    expect(isLinkTransferId('ABC'), isFalse);
    expect(isLinkTransferId(null), isFalse);
  });

  test('offered desktop songs round-trip and reject bad entries', () {
    const song = LinkTransferSong(
      songId: 'l:42',
      suffix: 'flac',
      title: 'Song',
      artist: 'Artist',
      size: 1234,
      album: 'Album',
      track: 3,
      durationMs: 180000,
      explicit: true,
    );
    final back = LinkTransferSong.fromJson(song.toJson())!;
    expect(back.toJson(), song.toJson());
    expect(
      LinkTransferSong.fromJson({'songId': 'l:1', 'suffix': 'flac'}),
      isNull,
    );
    expect(
      LinkTransferSong.fromJson({
        'songId': 'l:1',
        'suffix': '../x',
        'title': 'T',
      }),
      isNull,
    );
  });

  test('status reports saved songs and the whole transfer', () {
    final id = newLinkTransferId(Random(2));
    final status = LinkTransferStatus(
      transferId: id,
      state: LinkTransferState.running,
      total: 4,
      index: 2,
      received: 50,
      size: 100,
      skipped: const [0],
    );
    expect(status.saved, 1);
    expect(status.fraction, closeTo(2.5 / 4, 1e-9));
    final back = LinkTransferStatus.fromJson(status.toJson())!;
    expect(back.toJson(), status.toJson());
    expect(
      LinkTransferStatus.fromJson({
        'transferId': id,
        'state': 'running',
        'total': 2,
        'index': 9,
      })!.index,
      2,
    );
    expect(LinkTransferStatus.fromJson({'transferId': id, 'total': 1}), isNull);
    expect(
      status.copyWith(state: LinkTransferState.done, index: 4).fraction,
      1,
    );
  });

  test('the store lists, updates, cancels and clears transfers', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final transfers = container.read(linkTransfersProvider.notifier);
    final id = newLinkTransferId(Random(3));
    var cancelled = 0;
    transfers.add(
      LinkTransfer(
        direction: LinkTransferDirection.outgoing,
        peerId: 'server',
        peerName: 'Desk',
        entries: const [
          LinkTransferEntry(title: 'One', artist: 'A'),
          LinkTransferEntry(title: 'Two', artist: 'B'),
        ],
        status: LinkTransferStatus(
          transferId: id,
          state: LinkTransferState.queued,
          total: 2,
        ),
        startedAt: DateTime(2026),
      ),
      cancel: () => cancelled++,
    );
    transfers.update(
      LinkTransferStatus(
        transferId: id,
        state: LinkTransferState.running,
        total: 2,
        index: 1,
        failed: const [0],
      ),
    );
    final running = container.read(linkTransfersProvider).single;
    expect(running.stateOf(0), LinkTransferEntryState.failed);
    expect(running.stateOf(1), LinkTransferEntryState.running);
    transfers.cancel(id);
    expect(cancelled, 1);
    transfers.update(
      running.status.copyWith(state: LinkTransferState.cancelled),
    );
    expect(container.read(linkTransfersProvider).single.finishedAt, isNotNull);
    // A finished transfer has no cancel handler left.
    transfers.cancel(id);
    expect(cancelled, 1);
    transfers.clearFinished();
    expect(container.read(linkTransfersProvider), isEmpty);
  });

  test('waiting travels only with an active state', () {
    final id = newLinkTransferId(Random(4));
    final waiting = LinkTransferStatus(
      transferId: id,
      state: LinkTransferState.running,
      total: 1,
      waiting: true,
    );
    expect(waiting.toJson()['waiting'], isTrue);
    expect(LinkTransferStatus.fromJson(waiting.toJson())!.waiting, isTrue);
    final done = waiting.copyWith(state: LinkTransferState.done);
    expect(done.waiting, isFalse);
    expect(done.toJson().containsKey('waiting'), isFalse);
    expect(
      LinkTransferStatus.fromJson({...done.toJson(), 'waiting': true})!.waiting,
      isFalse,
    );
  });

  test('Retry starts only the songs that failed or were not reached, and '
      'the row gives way once all went again', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final transfers = container.read(linkTransfersProvider.notifier);
    final id = newLinkTransferId(Random(5));
    final retried = <List<int>>[];
    LinkRetryRefusal? refusal;
    Completer<void>? hold;
    transfers.add(
      LinkTransfer(
        direction: LinkTransferDirection.incoming,
        peerId: 'phone',
        peerName: 'Phone',
        entries: [
          for (var i = 0; i < 5; i++)
            LinkTransferEntry(title: 'Song $i', artist: 'A'),
        ],
        status: LinkTransferStatus(
          transferId: id,
          state: LinkTransferState.running,
          total: 5,
          index: 2,
          failed: const [0],
        ),
        startedAt: DateTime(2026),
      ),
      retry: (indexes) async {
        retried.add(indexes);
        await hold?.future;
        return refusal;
      },
    );
    // Not while it runs.
    expect(transfers.canRetry(id), isFalse);
    expect(await transfers.retry(id), LinkRetryRefusal.refused);

    transfers.update(
      LinkTransferStatus(
        transferId: id,
        state: LinkTransferState.failed,
        total: 5,
        index: 3,
        failed: const [0, 2],
        reason: 'disconnected',
      ),
    );
    expect(transfers.byId(id)!.retryable, [0, 2, 3, 4]);
    expect(transfers.canRetry(id), isTrue);

    // One song; a song saved or not offered for retry is left out.
    expect(await transfers.retry(id, [2, 1]), isNull);
    expect(retried.last, [2]);
    expect(transfers.retryableOf(id), [0, 3, 4]);

    // The reason comes back; a second tap while one starts does nothing,
    // and the buttons are gone meanwhile.
    refusal = LinkRetryRefusal.disconnected;
    hold = Completer<void>();
    final first = transfers.retry(id);
    expect(transfers.canRetry(id), isFalse);
    expect(await transfers.retry(id), LinkRetryRefusal.starting);
    hold.complete();
    expect(await first, LinkRetryRefusal.disconnected);
    expect(retried, hasLength(2));
    expect(transfers.canRetry(id), isTrue);
    expect(transfers.retryableOf(id), [0, 3, 4]);

    refusal = null;
    expect(await transfers.retry(id), isNull);
    expect(retried.last, [0, 3, 4]);
    expect(transfers.byId(id), isNull);

    // A cancelled transfer offers no Retry.
    final cancelled = newLinkTransferId(Random(6));
    transfers.add(
      LinkTransfer(
        direction: LinkTransferDirection.outgoing,
        peerId: 'phone',
        peerName: 'Phone',
        entries: const [LinkTransferEntry(title: 'One', artist: 'A')],
        status: LinkTransferStatus(
          transferId: cancelled,
          state: LinkTransferState.cancelled,
          total: 1,
        ),
        startedAt: DateTime(2026),
      ),
      retry: (indexes) async => null,
    );
    expect(transfers.canRetry(cancelled), isFalse);

    // An engine that stopped answers off once, and its Retry goes.
    final stopped = newLinkTransferId(Random(7));
    transfers.add(
      LinkTransfer(
        direction: LinkTransferDirection.outgoing,
        peerId: 'phone',
        peerName: 'Phone',
        entries: const [LinkTransferEntry(title: 'One', artist: 'A')],
        status: LinkTransferStatus(
          transferId: stopped,
          state: LinkTransferState.failed,
          total: 1,
          reason: 'error',
        ),
        startedAt: DateTime(2026),
      ),
      retry: (indexes) async => LinkRetryRefusal.off,
    );
    expect(transfers.canRetry(stopped), isTrue);
    expect(await transfers.retry(stopped), LinkRetryRefusal.off);
    expect(transfers.canRetry(stopped), isFalse);
  });

  test('a full disk reads as no space', () {
    expect(
      isLinkNoSpaceError(
        const FileSystemException(
          'Write failed',
          '/music/a.flac',
          OSError('No space left on device', 28),
        ),
      ),
      isTrue,
    );
    expect(
      isLinkNoSpaceError(
        const FileSystemException('Write failed', '/music/a.flac'),
      ),
      isFalse,
    );
    expect(isLinkNoSpaceError(StateError('x')), isFalse);
  });
}
