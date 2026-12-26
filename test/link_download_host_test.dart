import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/link/features/link_download_host.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/widgets/link/link_actions.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/link_fakes.dart';
import 'support/link_sync_support.dart';

LinkServerRecord _server(
  String id, {
  List<String>? features = const [LinkHostFeatures.downloads],
  String platform = 'macos',
}) => LinkServerRecord(
  serverId: id,
  name: 'Host $id',
  connectionId: 'conn-$id',
  address: 'https://192.0.2.1:47710',
  fingerprint: 'ab:cd',
  platform: platform,
  features: features,
);

/// The paired computers as the client controller holds them, with a session
/// for each.
class _Controller extends LinkClientController {
  _Controller(this.initial, this.clients);

  final LinkClientState initial;
  final Map<String, LinkClientApi> clients;

  @override
  LinkClientState build() => initial;

  @override
  LinkClientApi? clientFor(String serverId) => clients[serverId];

  @override
  Future<void> setActive(String serverId) async {
    state = state.copyWith(activeServerId: serverId);
    ref.read(linkActiveClientProvider.notifier).set(clients[serverId]);
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('linkPickDownloadHost', () {
    final mac = _server('mac');
    final nas = _server('nas', platform: 'linux');

    test('is null without a host that downloads', () {
      expect(linkPickDownloadHost(const []), isNull);
      expect(
        linkPickDownloadHost([
          _server('player', features: const [LinkHostFeatures.connectDevices]),
          _server('phone', features: null, platform: 'android'),
        ], activeServerId: 'player'),
        isNull,
      );
    });

    test('takes the only host that downloads over the one that plays', () {
      final player = _server('player', features: const []);
      expect(
        linkPickDownloadHost([player, nas], activeServerId: 'player'),
        'nas',
      );
    });

    test('an older host without a feature list downloads', () {
      expect(linkPickDownloadHost([_server('old', features: null)]), 'old');
    });

    test('keeps the saved choice while it is paired and downloads', () {
      expect(
        linkPickDownloadHost([mac, nas], activeServerId: 'mac', saved: 'nas'),
        'nas',
      );
      // Forgotten, or no longer downloading: the automatic choice.
      expect(
        linkPickDownloadHost([mac, nas], activeServerId: 'mac', saved: 'gone'),
        'mac',
      );
      expect(
        linkPickDownloadHost(
          [mac, _server('nas', features: const [])],
          activeServerId: 'nas',
          saved: 'nas',
        ),
        'mac',
      );
    });

    test('with several, the one that plays, else the first paired', () {
      expect(linkPickDownloadHost([mac, nas], activeServerId: 'nas'), 'nas');
      expect(
        linkPickDownloadHost([
          mac,
          nas,
          _server('phone', platform: 'ios'),
        ], activeServerId: 'phone'),
        'mac',
      );
      expect(linkPickDownloadHost([mac, nas]), 'mac');
    });
  });

  group('providers', () {
    late FakeLinkClient mac;
    late FakeLinkClient nas;
    late ProviderContainer container;

    ProviderContainer start() {
      final started = ProviderContainer(
        overrides: [
          linkClientControllerProvider.overrideWith(
            () => _Controller(
              LinkClientState(
                loaded: true,
                servers: [mac.server, nas.server],
                activeServerId: 'mac',
              ),
              {'mac': mac, 'nas': nas},
            ),
          ),
        ],
      );
      started.read(linkActiveClientProvider.notifier).set(mac);
      return started;
    }

    setUp(() {
      mac = FakeLinkClient(server: _server('mac'));
      nas = FakeLinkClient(server: _server('nas', platform: 'linux'));
    });

    tearDown(() async {
      container.dispose();
      await mac.close();
      await nas.close();
    });

    test('the picked host stays when another one plays', () async {
      container = start();
      expect(container.read(linkDownloadHostProvider), same(mac));

      await container.read(linkDownloadHostChoiceProvider.notifier).set('nas');
      expect(container.read(linkDownloadHostIdProvider), 'nas');
      expect(container.read(linkDownloadHostProvider), same(nas));

      await container
          .read(linkClientControllerProvider.notifier)
          .setActive('nas');
      await container
          .read(linkClientControllerProvider.notifier)
          .setActive('mac');
      expect(container.read(linkDownloadHostProvider), same(nas));
      final preferences = await SharedPreferences.getInstance();
      expect(
        preferences.getString(LinkDownloadHostChoice.preferenceKey),
        'nas',
      );

      await container.read(linkDownloadHostChoiceProvider.notifier).set(null);
      expect(container.read(linkDownloadHostProvider), same(mac));
      expect(
        preferences.getString(LinkDownloadHostChoice.preferenceKey),
        isNull,
      );
    });

    test('loads the saved choice', () async {
      SharedPreferences.setMockInitialValues({
        LinkDownloadHostChoice.preferenceKey: 'nas',
      });
      container = start();
      container.listen(linkDownloadHostProvider, (_, _) {});
      await pumpEventQueue();
      expect(container.read(linkDownloadHostProvider), same(nas));
    });

    test('without a paired list, the host that plays when it downloads', () {
      container = ProviderContainer();
      expect(container.read(linkDownloadHostProvider), isNull);
      container.read(linkActiveClientProvider.notifier).set(nas);
      expect(container.read(linkDownloadHostProvider), same(nas));
    });

    testWidgets('"Download on" names and sends to the download host', (
      tester,
    ) async {
      container = start();
      await tester.runAsync(
        () =>
            container.read(linkDownloadHostChoiceProvider.notifier).set('nas'),
      );
      nas.onPost = (op, body) => {'queued': 1, 'job': 'j1'};
      String? label;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) {
                  final action = linkDownloadOnDesktopAction(context, ref, [
                    linkTestTrack('t1'),
                  ]);
                  label = action?.label;
                  return TextButton(
                    onPressed: action?.onSelected,
                    child: const Text('download'),
                  );
                },
              ),
            ),
          ),
        ),
      );
      expect(label, 'Download on Host nas');
      await tester.tap(find.text('download'));
      await tester.pump();
      expect(nas.posts.single.op, LinkOps.downloads);
      expect(mac.posts, isEmpty);
      // Let the snack bar go.
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpWidget(const SizedBox());
    });
  });
}
