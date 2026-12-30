import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_host_router.dart';
import 'package:mornye/services/link/sync/link_app_settings_sync.dart';
import 'package:mornye/services/link/sync/link_sound_sync_protocol.dart';
import 'package:mornye/services/link/sync/link_sound_sync_runner.dart';
import 'package:mornye/services/link/sync/link_sound_sync_store.dart';

import 'support/link_sync_support.dart';

LinkSoundId _id(String key) => (LinkSoundKinds.appSetting, key);

/// One device's synced app settings in memory.
class _FakeAccess implements LinkSoundSettingsAccess {
  final values = <String, Object>{...linkAppSettingValues(const AppSettings())};

  @override
  LinkSoundValues get defaults => {
    for (final MapEntry(:key, :value) in linkAppSettingValues(
      const AppSettings(),
    ).entries)
      _id(key): {'value': value},
  };

  @override
  Future<LinkSoundValues?> read() async => {
    for (final MapEntry(:key, :value) in values.entries)
      _id(key): {'value': value},
  };

  @override
  int? editedMs(LinkSoundId id) => null;

  @override
  Future<void> apply(List<LinkSoundItem> winners) async {
    for (final item in winners) {
      values[item.key] = item.data!['value'] as Object;
    }
  }
}

class _Clock {
  int now = 1000;
  int call() => now++;
}

/// Routes the phone's requests to the desktop handlers over a JSON wire.
class _FakeClient implements LinkClientApi {
  _FakeClient(this._router);

  final LinkHostRouter _router;
  final states = StreamController<LinkConnectionState>.broadcast();
  final pushed = StreamController<Map<String, dynamic>>.broadcast();
  final posts = <Map<String, dynamic>>[];
  var _requests = 0;

  @override
  LinkServerRecord get server => const LinkServerRecord(
    serverId: 'desk-1',
    name: 'Desk',
    connectionId: 'connection-1',
    address: 'https://desk.local:47710',
    fingerprint: 'ab',
  );

  @override
  LinkConnectionState get connectionState => LinkConnectionState.connected;

  @override
  Stream<LinkConnectionState> get connectionStates => states.stream;

  @override
  Stream<Map<String, dynamic>> get messages => pushed.stream;

  @override
  void send(Map<String, dynamic> message) {}

  @override
  Future<Object?> get(String op, [Map<String, String> query = const {}]) =>
      throw UnimplementedError();

  @override
  Future<Object?> post(String op, Map<String, dynamic> body) async {
    final wire = linkJsonRoundTrip(body)! as Map<String, dynamic>;
    posts.add({...wire, '_op': op});
    return linkJsonRoundTrip(
      await _router.dispatch(
        LinkRequest(
          requestId: 'r${_requests++}',
          op: op,
          deviceId: 'phone-device',
          args: {...wire, '_method': 'POST'},
        ),
      ),
    );
  }

  @override
  Future<void> upload(
    String name,
    File file, {
    void Function(int sent)? onProgress,
    String? purpose,
  }) => throw UnimplementedError();

  Future<void> close() async {
    await states.close();
    await pushed.close();
  }
}

const _timing = LinkSoundSyncSettings(
  localDebounce: Duration(milliseconds: 20),
  messageDebounce: Duration(milliseconds: 10),
);

Future<void> _eventually(bool Function() condition) async {
  for (var attempt = 0; attempt < 300; attempt++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('Timed out waiting for settings sync');
}

final _deskRouter = Provider<LinkHostRouter>((ref) {
  final router = LinkHostRouter();
  registerLinkAppSettingsSyncHandlers(router, ref, notifyPhones: () {});
  return router;
});

typedef _Side = ({ProviderContainer container, _FakeAccess access});

_Side _side(_Clock clock, {bool enabled = false}) {
  final access = _FakeAccess();
  final container = ProviderContainer(
    overrides: [
      linkClientForServerProvider.overrideWith(
        (ref, _) => ref.watch(linkActiveClientProvider),
      ),
      linkAppSettingsAccessProvider.overrideWithValue(access),
      linkAppSettingsSyncProvider.overrideWithValue(
        LinkSoundSync(
          access: access,
          kinds: LinkSoundKinds.appOnly,
          storage: LinkSoundMemoryStorage(),
          clock: clock.call,
        ),
      ),
      linkSoundSyncSettingsProvider.overrideWithValue(_timing),
      linkAppSettingsSyncOptionProvider.overrideWith(
        () => LinkSoundSyncOptionNotifier(
          initial: LinkSoundSyncOption(loaded: true, enabled: enabled),
        ),
      ),
    ],
  );
  addTearDown(container.dispose);
  // Runs first: a settings read still under way when the container goes
  // away only adds noise.
  addTearDown(() => container.read(settingsProvider.notifier).ensureLoaded());
  return (container: container, access: access);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('items keep only settings this app syncs, as it stores them', () {
    LinkSoundItem? item(String key, Object? value, {bool deleted = false}) =>
        LinkSoundItem.fromJson({
          'kind': LinkSoundKinds.appSetting,
          'key': key,
          'updatedMs': 5,
          'origin': 'a',
          'deleted': deleted,
          'data': {'value': value},
        });
    expect(item('autoplay', false)!.data, {'value': false});
    expect(item('autoplay', 'no'), isNull);
    expect(item('autoplay', true, deleted: true), isNull);
    expect(item('skipBackSeconds', 10.0)!.data, {'value': 10});
    expect(item('skipBackSeconds', 7), isNull);
    expect(item('locale', 'zh_CN')!.data, {'value': 'zh_CN'});
    expect(item('locale', '../x'), isNull);
    expect(item('lyricsTranslationLanguage', ' id ')!.data, {'value': 'id'});
    expect(item('autoplayRandomness', 9)!.data, {
      'value': autoplayRandomnessFromJson(9),
    });
    // Not a synced setting: this device's own layout.
    expect(item('interfaceScale', 0.8), isNull);
    expect(item('downloadDirectory', '/x'), isNull);
    // The sound settings keep their own group.
    expect(
      LinkSoundItem.fromJson({
        'kind': LinkSoundKinds.setting,
        'key': 'autoplay',
        'updatedMs': 5,
        'origin': 'a',
        'data': {'value': true},
      }),
      isNull,
    );
  });

  test('a group drops another group\'s items', () async {
    final access = _FakeAccess();
    final sync = LinkSoundSync(
      access: access,
      kinds: LinkSoundKinds.appOnly,
      storage: LinkSoundMemoryStorage(),
    );
    final result = await sync.exchange([
      const LinkSoundItem(
        kind: LinkSoundKinds.setting,
        key: LinkSoundSettingKeys.autoMixEcho,
        updatedMs: 9000000000000,
        origin: 'peer',
        data: {'value': true},
      ),
    ]);
    expect(result.applied, 0);
    expect(result.items.every((item) => item.kind == 'appSetting'), isTrue);
  });

  test(
    'the switch gates it, then edits and notices travel both ways',
    () async {
      final clock = _Clock();
      final desk = _side(clock);
      final phone = _side(clock);
      phone.access.values[LinkAppSettingKeys.skipBackSeconds] = 30;
      desk.access.values[LinkAppSettingKeys.lyricsTranslationLanguage] = 'ja';
      final client = _FakeClient(desk.container.read(_deskRouter));
      addTearDown(client.close);
      phone.container.read(linkActiveClientProvider.notifier).set(client);
      phone.container.listen(
        linkAppSettingsSyncRunnerForServerProvider('desk-1'),
        (_, _) {},
      );
      client.pushed.add({
        'type': LinkSoundSyncMessages.preferencesChanged,
        'scope': LinkSyncScopes.app,
      });
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(client.posts, isEmpty);

      phone.container
          .read(linkAppSettingsSyncOptionProvider.notifier)
          .setEnabled(true);
      await _eventually(
        () =>
            phone.access.values[LinkAppSettingKeys.lyricsTranslationLanguage] ==
            'ja',
      );
      // A value still at its default gives way to one chosen elsewhere.
      expect(desk.access.values[LinkAppSettingKeys.skipBackSeconds], 30);
      expect(client.posts.single['_op'], 'preferences/app');
      expect(
        client.posts.single['items'],
        hasLength(LinkAppSettingKeys.all.length),
      );

      // A desktop edit arrives after its notice; a sound notice starts nothing.
      desk.access.values[LinkAppSettingKeys.skipForwardSeconds] = 60;
      await desk.container.read(linkAppSettingsSyncProvider).captureLocal();
      client.pushed.add({'type': LinkSoundSyncMessages.preferencesChanged});
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(client.posts, hasLength(1));
      client.pushed.add({
        'type': LinkSoundSyncMessages.preferencesChanged,
        'scope': LinkSyncScopes.app,
      });
      await _eventually(
        () => phone.access.values[LinkAppSettingKeys.skipForwardSeconds] == 60,
      );

      // A phone edit is sent after the quiet time.
      phone.access.values[LinkAppSettingKeys.resumeRewind] =
          !const AppSettings().resumeRewind;
      await phone.container.read(settingsProvider.notifier).ensureLoaded();
      phone.container
          .read(settingsProvider.notifier)
          .setResumeRewind(!const AppSettings().resumeRewind);
      await _eventually(
        () =>
            desk.access.values[LinkAppSettingKeys.resumeRewind] ==
            !const AppSettings().resumeRewind,
      );
    },
  );

  test('the app reads and applies its synced settings', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await container.read(settingsProvider.notifier).ensureLoaded();
    final access = container.read(linkAppSettingsAccessProvider);
    final local = (await access.read())!;
    expect(
      local.keys.map((id) => id.$2),
      unorderedEquals(LinkAppSettingKeys.all),
    );
    expect(local, access.defaults);

    LinkSoundItem item(String key, Object value) => LinkSoundItem(
      kind: LinkSoundKinds.appSetting,
      key: key,
      updatedMs: 10,
      origin: 'peer',
      data: {'value': value},
    );
    await access.apply([
      item(LinkAppSettingKeys.locale, 'id'),
      item(LinkAppSettingKeys.lyricsTranslationLanguage, 'ja'),
      item(LinkAppSettingKeys.lyricsRomanize, false),
      item(LinkAppSettingKeys.skipForwardSeconds, 60),
      item(LinkAppSettingKeys.autoplayRandomness, 0.25),
      item(LinkAppSettingKeys.queuePlaysFirst, true),
      item(LinkAppSettingKeys.queueNoDuplicates, true),
    ]);
    final settings = container.read(settingsProvider);
    expect(settings.locale, 'id');
    expect(settings.lyricsTranslationLanguage, 'ja');
    expect(settings.lyricsRomanize, isFalse);
    expect(settings.skipForwardSeconds, 60);
    expect(settings.autoplayRandomness, 0.25);
    expect(settings.queuePlaysFirst, isTrue);
    expect(settings.queueNoDuplicates, isTrue);

    // A language this build lacks stays as it is here.
    await access.apply([item(LinkAppSettingKeys.locale, 'xx')]);
    expect(container.read(settingsProvider).locale, 'id');
  });
}
