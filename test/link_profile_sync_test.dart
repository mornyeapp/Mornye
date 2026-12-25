import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/providers/user_profile_provider.dart';
import 'package:mornye/services/link/client/link_client_controller.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_host_router.dart';
import 'package:mornye/services/link/sync/link_profile_sync.dart';
import 'package:mornye/services/link/sync/link_sound_sync_protocol.dart';
import 'package:mornye/services/link/sync/link_sound_sync_runner.dart';
import 'package:mornye/services/link/sync/link_sound_sync_store.dart';
import 'package:mornye/services/user_profile_store.dart';

import 'support/link_sync_support.dart';

/// A PNG header of [side] pixels followed by [fill], enough for the checks
/// a picture gets on its way.
Uint8List _png(int fill, {int side = 512, int length = 64}) {
  final bytes = Uint8List(length)..fillRange(24, length, fill);
  bytes.setAll(0, [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
  ByteData.sublistView(bytes)
    ..setUint32(8, 13)
    ..setUint32(12, 0x49484452)
    ..setUint32(16, side)
    ..setUint32(20, side);
  return bytes;
}

/// One device's profile in memory, its picture in [directory].
class _ProfileStore extends UserProfileStore {
  _ProfileStore(this.directory, this.clock);

  final Directory directory;
  final int Function() clock;
  UserProfile profile = const UserProfile();
  var _files = 0;

  @override
  Future<UserProfile> read() async => profile;

  @override
  Future<UserProfile> save({
    required String name,
    Uint8List? photo,
    bool removePhoto = false,
    String? shape,
    int? nameEditedMs,
    int? photoEditedMs,
    int? shapeEditedMs,
  }) async {
    var path = removePhoto ? null : profile.photoPath;
    if (photo != null) {
      final file = File('${directory.path}/avatar-${_files++}.png');
      await file.writeAsBytes(photo, flush: true);
      path = file.path;
    }
    return profile = UserProfile(
      name: name.trim(),
      photoPath: path,
      shape: shape ?? profile.shape,
      nameEditedMs:
          nameEditedMs ??
          (name.trim() == profile.name ? profile.nameEditedMs : clock()),
      photoEditedMs:
          photoEditedMs ??
          (path == profile.photoPath ? profile.photoEditedMs : clock()),
      shapeEditedMs:
          shapeEditedMs ??
          (shape == null || shape == profile.shape
              ? profile.shapeEditedMs
              : clock()),
    );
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
  final replies = <Map<String, dynamic>>[];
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
    final reply =
        linkJsonRoundTrip(
              await _router.dispatch(
                LinkRequest(
                  requestId: 'r${_requests++}',
                  op: op,
                  deviceId: 'phone-device',
                  args: {...wire, '_method': 'POST'},
                ),
              ),
            )!
            as Map<String, dynamic>;
    replies.add(reply);
    return reply;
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

Future<void> _eventually(FutureOr<bool> Function() condition) async {
  for (var attempt = 0; attempt < 300; attempt++) {
    if (await condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('Timed out waiting for profile sync');
}

class _Counter extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

final _notified = NotifierProvider<_Counter, int>(_Counter.new);

final _deskRouter = Provider<LinkHostRouter>((ref) {
  final router = LinkHostRouter();
  registerLinkProfileSyncHandlers(
    router,
    ref,
    notifyPhones: () => ref.read(_notified.notifier).bump(),
  );
  return router;
});

typedef _Side = ({ProviderContainer container, _ProfileStore store});

Future<_Side> _side(_Clock clock, {bool enabled = false}) async {
  final store = _ProfileStore(await linkSyncTempDirectory(), clock.call);
  final container = ProviderContainer(
    overrides: [
      linkClientForServerProvider.overrideWith(
        (ref, _) => ref.watch(linkActiveClientProvider),
      ),
      userProfileStoreProvider.overrideWithValue(store),
      linkProfileSyncProvider.overrideWith(
        (ref) => LinkSoundSync(
          access: ref.watch(linkProfileAccessProvider),
          kinds: LinkSoundKinds.profileOnly,
          storage: LinkSoundMemoryStorage(),
          clock: clock.call,
        ),
      ),
      linkSoundSyncSettingsProvider.overrideWithValue(_timing),
      linkProfileSyncOptionProvider.overrideWith(
        () => LinkSoundSyncOptionNotifier(
          initial: LinkSoundSyncOption(loaded: true, enabled: enabled),
        ),
      ),
    ],
  );
  addTearDown(container.dispose);
  return (container: container, store: store);
}

Future<Uint8List?> _photo(_Side side) async {
  final path = side.store.profile.photoPath;
  return path == null ? null : File(path).readAsBytes();
}

Future<void> _edit(
  _Side side, {
  String? name,
  Uint8List? photo,
  bool removePhoto = false,
  String? shape,
}) => side.container
    .read(userProfileProvider.notifier)
    .save(
      name: name ?? side.store.profile.name,
      photo: photo,
      removePhoto: removePhoto,
      shape: shape,
    );

_FakeClient _connect(_Side phone, _Side desk) {
  final client = _FakeClient(desk.container.read(_deskRouter));
  addTearDown(client.close);
  phone.container.read(linkActiveClientProvider.notifier).set(client);
  phone.container.listen(
    linkProfileSyncRunnerForServerProvider('desk-1'),
    (_, _) {},
  );
  return client;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('items', () {
    LinkSoundItem? item(String key, Object? data, {bool deleted = false}) =>
        LinkSoundItem.fromJson({
          'kind': LinkSoundKinds.profile,
          'key': key,
          'updatedMs': 5,
          'origin': 'a',
          'deleted': deleted,
          'data': ?data,
        });
    final hash = 'ab' * 32;

    test('a name is trimmed, may be empty and is never deleted', () {
      expect(item('name', {'value': '  Ann  '})!.data, {'value': 'Ann'});
      expect(item('name', {'value': ''})!.data, {'value': ''});
      expect(item('name', {'value': 'x' * 51}), isNull);
      expect(item('name', {'value': 3}), isNull);
      expect(item('name', null, deleted: true), isNull);
    });

    test('a photo names its file by hash and size, or is removed', () {
      expect(item('photo', {'sha256': hash, 'size': 900})!.data, {
        'sha256': hash,
        'size': 900,
      });
      expect(item('photo', null, deleted: true)!.deleted, isTrue);
      expect(item('photo', {'sha256': 'AB' * 32, 'size': 900}), isNull);
      expect(item('photo', {'sha256': hash, 'size': 0}), isNull);
      expect(
        item('photo', {'sha256': hash, 'size': linkProfilePhotoMaxBytes + 1}),
        isNull,
      );
      expect(item('bio', {'value': 'x'}), isNull);
    });

    test('only a PNG of a profile size counts as a picture', () {
      expect(isProfilePng(_png(1)), isTrue);
      expect(isProfilePng(_png(1, side: 4096)), isFalse);
      expect(isProfilePng(Uint8List(64)), isFalse);
      expect(isProfilePng(Uint8List.sublistView(_png(1), 0, 20)), isFalse);
      final photo = LinkProfilePhoto(_png(7));
      final copy = LinkProfilePhoto.fromJson(linkJsonRoundTrip(photo.toJson()));
      expect(copy!.sha256, photo.sha256);
      expect(copy.bytes, photo.bytes);
      expect(LinkProfilePhoto.fromJson({'png': 'not base64 !'}), isNull);
      // The hash is counted from the bytes, whatever the peer claims.
      expect(
        LinkProfilePhoto.fromJson({...photo.toJson(), 'sha256': hash})!.sha256,
        photo.sha256,
      );
    });
  });

  group('phone and desktop', () {
    test('nothing travels while the switch is off', () async {
      final clock = _Clock();
      final desk = await _side(clock);
      final phone = await _side(clock);
      await _edit(phone, name: 'Ann', photo: _png(1));
      final client = _connect(phone, desk);
      await phone.container
          .read(linkProfileSyncRunnerForServerProvider('desk-1').notifier)
          .syncNow();
      client.pushed.add({
        'type': LinkSoundSyncMessages.preferencesChanged,
        'scope': LinkSyncScopes.profile,
      });
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(client.posts, isEmpty);
      expect(desk.store.profile.name, isEmpty);
    });

    test('the phone profile reaches a computer that has none', () async {
      final clock = _Clock();
      final desk = await _side(clock);
      final phone = await _side(clock, enabled: true);
      await _edit(phone, name: 'Ann', photo: _png(1));
      final client = _connect(phone, desk);
      await _eventually(() => desk.store.profile.photoPath != null);
      expect(desk.store.profile.name, 'Ann');
      expect(await _photo(desk), _png(1));
      // The picture is sent only once the computer asks for it.
      expect(client.posts, hasLength(2));
      expect(
        client.posts.every((post) => post['_op'] == 'preferences/profile'),
        isTrue,
      );
      expect(client.posts.first.containsKey('photo'), isFalse);
      expect(client.replies.first[linkSyncResendField], isTrue);
      expect(client.posts.last.containsKey('photo'), isTrue);
      expect(desk.container.read(_notified), greaterThan(0));

      // A second round moves no picture.
      await phone.container
          .read(linkProfileSyncRunnerForServerProvider('desk-1').notifier)
          .syncNow();
      expect(client.posts, hasLength(3));
      expect(client.posts.last.containsKey('photo'), isFalse);
      expect(client.replies.last.containsKey('photo'), isFalse);
      expect(client.replies.last.containsKey(linkSyncResendField), isFalse);
    });

    test('a computer edit arrives with its picture after its notice', () async {
      final clock = _Clock();
      final desk = await _side(clock);
      final phone = await _side(clock, enabled: true);
      await _edit(phone, name: 'Ann', photo: _png(1));
      final client = _connect(phone, desk);
      await _eventually(() => desk.store.profile.photoPath != null);

      await _edit(desk, name: 'Ann B', photo: _png(2));
      await desk.container.read(linkProfileSyncProvider).captureLocal();
      // A notice for another group starts nothing here.
      final posts = client.posts.length;
      client.pushed.add({'type': LinkSoundSyncMessages.preferencesChanged});
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(client.posts, hasLength(posts));

      client.pushed.add({
        'type': LinkSoundSyncMessages.preferencesChanged,
        'scope': LinkSyncScopes.profile,
      });
      await _eventually(() => phone.store.profile.name == 'Ann B');
      expect(await _photo(phone), _png(2));
      expect(client.posts, hasLength(posts + 1));
      expect(client.replies.last.containsKey('photo'), isTrue);
    });

    test('a phone edit is sent after the quiet time', () async {
      final clock = _Clock();
      final desk = await _side(clock);
      final phone = await _side(clock, enabled: true);
      await _edit(phone, name: 'Ann', photo: _png(1));
      _connect(phone, desk);
      await _eventually(() => desk.store.profile.photoPath != null);

      await _edit(phone, name: 'Ann C');
      await _eventually(() => desk.store.profile.name == 'Ann C');
      expect(await _photo(desk), _png(1));

      await _edit(phone, removePhoto: true);
      await _eventually(() => desk.store.profile.photoPath == null);
      expect(desk.store.profile.name, 'Ann C');
    });

    test('the shape of the photo travels both ways', () async {
      final clock = _Clock();
      final desk = await _side(clock);
      final phone = await _side(clock, enabled: true);
      await _edit(phone, name: 'Ann', shape: 'clover');
      final client = _connect(phone, desk);
      await _eventually(() => desk.store.profile.shape == 'clover');

      await _edit(desk, shape: 'sun');
      await desk.container.read(linkProfileSyncProvider).captureLocal();
      client.pushed.add({
        'type': LinkSoundSyncMessages.preferencesChanged,
        'scope': LinkSyncScopes.profile,
      });
      await _eventually(() => phone.store.profile.shape == 'sun');
      expect(phone.store.profile.name, 'Ann');
    });

    test('of two pictures the one set later stays on both', () async {
      final clock = _Clock();
      final desk = await _side(clock);
      final phone = await _side(clock, enabled: true);
      await _edit(desk, name: 'Desk name', photo: _png(3));
      await _edit(phone, name: 'Phone name', photo: _png(4));
      _connect(phone, desk);
      await _eventually(
        () async =>
            desk.store.profile.name == 'Phone name' &&
            orderedEquals(_png(4)).matches(await _photo(desk), {}),
      );
      expect(await _photo(desk), _png(4));
      expect(phone.store.profile.name, 'Phone name');
      expect(await _photo(phone), _png(4));
    });

    test('a photo whose bytes did not come is not taken', () async {
      final clock = _Clock();
      final desk = await _side(clock);
      final router = desk.container.read(_deskRouter);
      final reply =
          await router.dispatch(
                LinkRequest(
                  requestId: 'r',
                  op: LinkSoundSyncOps.profile,
                  deviceId: 'phone-device',
                  args: {
                    '_method': 'POST',
                    'device': 'phone',
                    'items': [
                      {
                        'kind': 'profile',
                        'key': 'photo',
                        'updatedMs': 50,
                        'origin': 'phone',
                        'data': {'sha256': 'cd' * 32, 'size': 64},
                      },
                    ],
                    // Bytes of some other picture.
                    'photo': LinkProfilePhoto(_png(9)).toJson(),
                  },
                ),
              )
              as Map;
      expect(reply[linkSyncResendField], isTrue);
      expect([
        for (final item in reply['items'] as List) (item as Map)['key'],
      ], isNot(contains('photo')));
      expect(desk.store.profile.photoPath, isNull);
    });
  });

  test('the profile store dates a changed name and picture', () async {
    final directory = await linkSyncTempDirectory();
    final store = UserProfileStore(documents: () async => directory);
    final first = await store.save(name: 'Ann', photo: _png(1));
    expect(first.nameEditedMs, isNotNull);
    expect(first.photoEditedMs, isNotNull);
    // An unchanged value keeps its date; one set elsewhere takes that date.
    final second = await store.save(name: 'Ann', photoEditedMs: 77);
    expect(second.nameEditedMs, first.nameEditedMs);
    expect(second.photoEditedMs, 77);
    final read = await store.read();
    expect(read.nameEditedMs, first.nameEditedMs);
    expect(read.photoEditedMs, 77);
    final renamed = await store.save(name: 'Bea', nameEditedMs: 12);
    expect(renamed.nameEditedMs, 12);
    expect(renamed.photoEditedMs, 77);

    // The shape is dated once it is chosen, and stays with the photo.
    expect(renamed.shape, isNull);
    expect(renamed.shapeEditedMs, isNull);
    final shaped = await store.save(name: 'Bea', shape: 'clover');
    expect(shaped.shape, 'clover');
    expect(shaped.shapeEditedMs, isNotNull);
    final kept = await store.save(name: 'Bea', photo: _png(2));
    expect(kept.shape, 'clover');
    expect((await store.read()).shapeEditedMs, shaped.shapeEditedMs);
  });
}
