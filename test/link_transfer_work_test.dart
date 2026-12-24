import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/link/features/link_phone_features.dart';
import 'package:mornye/services/link/link_transfers.dart';

class _Settings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings();
}

LinkTransfer _transfer({required int index, int received = 0, int songs = 4}) =>
    LinkTransfer(
      direction: LinkTransferDirection.incoming,
      peerId: 'desktop',
      peerName: 'Studio',
      entries: [
        for (var i = 1; i <= songs; i++)
          LinkTransferEntry(title: 'Song $i', artist: 'Artist'),
      ],
      status: LinkTransferStatus(
        transferId: 'a' * 32,
        state: LinkTransferState.running,
        total: songs,
        index: index,
        received: received,
        size: 100,
      ),
      startedAt: DateTime(2026),
    );

void main() {
  test('a transfer names the song being copied and the whole progress', () {
    expect(linkTransferProgress(_transfer(index: 2, received: 50)), (
      percent: 62,
      body: '3/4 • Song 3',
    ));
    expect(linkTransferProgress(_transfer(index: 0, received: 78, songs: 1)), (
      percent: 78,
      body: '',
    ));
  });

  test('the work follows its transfer until it ends', () async {
    final container = ProviderContainer(
      overrides: [settingsProvider.overrideWith(_Settings.new)],
    );
    addTearDown(container.dispose);
    final transfers = container.read(linkTransfersProvider.notifier);
    final transfer = _transfer(index: 0);
    var cancelled = 0;
    transfers.add(transfer, cancel: () => cancelled++);

    final release = await container.read(linkTransferWorkProvider)(transfer);
    transfers.update(_transfer(index: 1, received: 10).status);
    await release();
    transfers.update(_transfer(index: 2).status);
    transfers.cancel(transfer.id);
    expect(cancelled, 1);
  });
}
