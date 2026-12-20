import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/link/features/link_auto_keep.dart';
import 'package:mornye/services/link/features/link_computer_permissions.dart';
import 'package:mornye/services/link/features/link_handoff.dart';
import 'package:mornye/services/link/features/link_library_jobs_client.dart';
import 'package:mornye/services/link/features/link_phone_features.dart';
import 'package:mornye/services/link/features/link_phone_receiver.dart';
import 'package:mornye/services/link/features/link_phone_sender.dart';
import 'package:mornye/services/link/features/link_phone_session.dart';
import 'package:mornye/services/link/features/link_track_resolver.dart';
import 'package:mornye/services/link/link_permissions.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/link_fakes.dart';

class _Settings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings();
}

class _Jobs extends LinkLibraryJobsClient {
  @override
  LinkLibraryJobsState build() => const LinkLibraryJobsState();
}

class _Receiver extends Fake implements LinkPhoneReceiver {}

class _Sender extends Fake implements LinkPhoneSender {}

class _Keeper extends Fake implements LinkAutoKeeper {}

void main() {
  test('the phone tells the computer again when the person changes what '
      'it may do with the player', () async {
    SharedPreferences.setMockInitialValues({});
    final client = FakeLinkClient(
      server: linkTestServer.copyWith(
        features: const [LinkHostFeatures.connectDevices],
      ),
    );
    final player = FakePhonePlayer();
    final lookup = FakeLibraryLookup(const []);
    final refs = LinkTrackRefCache(lookup: lookup, server: client.server);
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith(_Settings.new),
        linkPhoneClientProvider.overrideWithValue(client),
        linkHandoffProvider.overrideWithValue(
          LinkHandoff(
            client: client,
            player: player,
            refs: refs,
            resolver: LinkTrackResolver(lookup: lookup, server: client.server),
          ),
        ),
        linkComputerPermissionsProvider.overrideWith(
          () => LinkComputerPermissionsNotifier(
            initial: const LinkComputerPermissions(loaded: true),
          ),
        ),
        linkLibraryJobsProvider.overrideWith(_Jobs.new),
        linkPhoneLibraryProvider.overrideWithValue(null),
        linkPhoneReceiverProvider.overrideWithValue(_Receiver()),
        linkPhoneSenderProvider.overrideWithValue(_Sender()),
        linkAutoKeepProvider.overrideWithValue(_Keeper()),
        linkOpenUrlProvider.overrideWithValue((_) {}),
      ],
    );
    addTearDown(container.dispose);
    container.listen(linkPhoneFeaturesProvider, (_, _) {});

    List<bool> allowsPlayer() => [
      for (final message in client.sent)
        if (message['type'] == LinkQueueControl.clientFeatures)
          (message[LinkQueueControl.allows] as List).contains(
            LinkPermission.player.wire,
          ),
    ];
    expect(allowsPlayer(), [true]);

    await container
        .read(linkComputerPermissionsProvider.notifier)
        .setOne(client.server.serverId, LinkPermission.player, allowed: false);
    expect(allowsPlayer(), [true, false]);

    // Other phones reaching this one is its own entry, on for a computer
    // and only with the player.
    await container
        .read(linkComputerPermissionsProvider.notifier)
        .setOne(client.server.serverId, LinkPermission.player, allowed: true);
    List<Object?> lastAllows() =>
        client.sent.lastWhere(
              (message) => message['type'] == LinkQueueControl.clientFeatures,
            )[LinkQueueControl.allows]
            as List;
    expect(lastAllows(), contains(LinkPermission.relay.wire));
    await container
        .read(linkComputerPermissionsProvider.notifier)
        .setOne(client.server.serverId, LinkPermission.relay, allowed: false);
    expect(lastAllows(), isNot(contains(LinkPermission.relay.wire)));
  });

  test('a host that does not list devices hears no allows', () {
    final client = FakeLinkClient();
    final player = FakePhonePlayer();
    final lookup = FakeLibraryLookup(const []);
    final refs = LinkTrackRefCache(lookup: lookup, server: client.server);
    final session = LinkPhoneSession(
      client: client,
      player: player,
      refs: refs,
      handoff: LinkHandoff(
        client: client,
        player: player,
        refs: refs,
        resolver: LinkTrackResolver(lookup: lookup, server: client.server),
      ),
      openUrl: (_) {},
      debounce: Duration.zero,
    )..start();
    addTearDown(session.dispose);
    session.announceAllows();
    final features = [
      for (final message in client.sent)
        if (message['type'] == LinkQueueControl.clientFeatures) message,
    ];
    expect(features, hasLength(1));
    expect(features.single.containsKey(LinkQueueControl.allows), isFalse);
  });
}
