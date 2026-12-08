import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/link/features/link_phone_client.dart';
import 'package:mornye/services/link/features/link_phone_features.dart';
import 'package:mornye/services/link/features/link_phone_player.dart';
import 'package:mornye/services/link/features/link_track_resolver.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_protocol.dart';

import 'support/link_fakes.dart';

const _other = LinkServerRecord(
  serverId: 'server-2',
  name: 'MacBook Air',
  connectionId: 'conn-2',
  address: 'https://192.0.2.11:8443',
  fingerprint: 'ef:01',
);

void main() {
  late FakeLinkClient active;
  late FakeLinkClient other;
  late FakePhonePlayer player;

  final queue = [
    for (final id in ['a', 'b'])
      linkMediaItem(linkLocalMedia(id, title: 'Song $id')),
  ];

  ProviderContainer container() {
    final lookup = FakeLibraryLookup();
    final c = ProviderContainer(
      overrides: [
        linkPhoneClientProvider.overrideWithValue(active),
        linkClientForServerProvider.overrideWith(
          (ref, serverId) => serverId == _other.serverId ? other : active,
        ),
        linkPhonePlayerProvider.overrideWithValue(player),
        linkTrackRefCacheProvider.overrideWithValue(
          LinkTrackRefCache(lookup: lookup, server: active.server),
        ),
        linkTrackResolverProvider.overrideWithValue(
          LinkTrackResolver(lookup: lookup, server: active.server),
        ),
        linkOpenUrlProvider.overrideWithValue((_) {}),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  setUp(() {
    active = FakeLinkClient();
    other = FakeLinkClient(server: _other);
    player = FakePhonePlayer(
      LinkPhoneSnapshot(
        queue: queue,
        index: 0,
        playing: true,
        positionMs: 0,
        durationMs: 200000,
      ),
    );
  });

  testWidgets('reports the phone to a paired computer that is not active', (
    tester,
  ) async {
    final c = container();
    c.listen(linkPhoneOtherSessionProvider(_other.serverId), (_, _) {});
    await tester.pump(const Duration(milliseconds: 250));

    expect(other.sentStates, hasLength(1));
    expect(other.sentStates.single.playing, isTrue);
    expect(other.sentStates.single.track?.title, 'Song a');
    c.dispose();
  });

  testWidgets("obeys the other computer's commands", (tester) async {
    final c = container();
    c.listen(linkPhoneOtherSessionProvider(_other.serverId), (_, _) {});
    other.push({
      'type': LinkMessageTypes.command,
      'action': LinkActions.pause,
      'args': <String, dynamic>{},
    });
    await tester.pump(const Duration(milliseconds: 250));

    expect(player.calls, contains('pause'));
    c.dispose();
  });

  testWidgets('leaves the active computer to the main session', (tester) async {
    final c = container();
    final sub = c.listen(
      linkPhoneOtherSessionProvider(linkTestServer.serverId),
      (_, _) {},
    );
    await tester.pump(const Duration(milliseconds: 250));

    expect(sub.read(), isNull);
    expect(active.sentStates, isEmpty);
    c.dispose();
  });
}
