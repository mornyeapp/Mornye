import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/models/extension.dart';
import 'package:mornye/models/external_playlist.dart';
import 'package:mornye/services/external_playlist_source.dart';
import 'package:mornye/services/platform_bridge.dart';

const _extension = Extension(
  id: 'catalog',
  name: 'catalog',
  displayName: 'Catalog',
  version: '1',
  description: '',
  enabled: true,
  status: 'loaded',
  hasMetadataProvider: true,
);
const _url = 'https://example.org/playlist/mix';
const _info = {
  'id': 'mix',
  'name': 'Road trip',
  'provider_id': 'catalog',
  'tracks_complete': true,
};
const _song = {'name': 'Opening', 'id': 'one'};

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('com.zarz.mornye/backend');
  final source = ExternalPlaylistSource(() => [_extension]);
  late List<MethodCall> calls;
  late Map<String, dynamic> result;
  late Map<String, dynamic> metadata;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    await PlatformBridge.clearTrackCache();
    calls = [];
    result = {'type': 'playlist', 'extension_id': 'catalog', 'name': 'Mix'};
    metadata = {
      'playlist_info': _info,
      'track_list': [_song],
    };
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'findURLHandler' => 'catalog',
        'handleURLWithExtension' => result,
        'getProviderMetadata' => metadata,
        _ => null,
      };
    });
  });
  tearDown(() async {
    await PlatformBridge.clearTrackCache();
    messenger.setMockMethodCallHandler(channel, null);
  });

  test(
    'URL without an ID or tracks is verified by a fresh playlist lookup',
    () async {
      final preview = await source.resolve(
        '  $_url?si=discard&token=private#secret  ',
      );
      expect(calls.map((call) => call.method), [
        'findURLHandler',
        'handleURLWithExtension',
        'getProviderMetadata',
      ]);
      for (final call in calls.take(2)) {
        expect(call.arguments, {'url': _url});
      }
      expect(calls.last.arguments, {
        'provider_id': 'catalog',
        'resource_type': 'playlist',
        'resource_id': 'mix',
      });
      expect(preview.name, 'Road trip');
      expect(preview.remoteId, 'mix');
      expect(preview.providerName, 'Catalog');
      expect(preview.tracks.single.source, 'catalog');
      expect(preview.tracks.single.id, 'one');
      expect(
        (await SharedPreferences.getInstance()).getString(
          'bridge_metadata_lookup_cache_v1',
        ),
        isNull,
      );
    },
  );

  test(
    'an explicit provider ID works on an opaque URL with an empty playlist',
    () async {
      result['id'] = 'mix';
      metadata['track_list'] = <Object>[];
      final preview = await source.resolve('https://example.org/share/other');
      expect(preview.tracks, isEmpty);
    },
  );

  test(
    'invalid input, unsupported providers and non-playlists are rejected',
    () async {
      for (final bad in [
        '',
        'not a link',
        'file:///playlist/x',
        'https://a:b@example.org/x',
      ]) {
        await expectLater(
          source.resolve(bad),
          throwsA(PlaylistSyncFailure.invalidUrl),
        );
      }
      expect(calls, isEmpty);
      for (final extensions in [
        <Extension>[],
        [_extension.copyWith(enabled: false)],
        [_extension.copyWith(hasMetadataProvider: false)],
      ]) {
        await expectLater(
          ExternalPlaylistSource(() => extensions).resolve(_url),
          throwsA(PlaylistSyncFailure.unsupported),
        );
      }
      await expectLater(
        source.resolve('https://example.org/share/other'),
        throwsA(PlaylistSyncFailure.unsupported),
      );
      result['type'] = 'album';
      await expectLater(
        source.resolve(_url),
        throwsA(PlaylistSyncFailure.notPlaylist),
      );
      expect(
        calls.any((call) => call.method == 'getProviderMetadata'),
        isFalse,
      );
    },
  );

  test(
    'malformed, truncated and mismatched snapshots cannot update the playlist',
    () async {
      for (final bad in [
        {'playlist_info': _info},
        {
          'playlist_info': {..._info, 'id': 'different'},
          'track_list': [_song],
        },
        {
          'playlist_info': {..._info, 'provider_id': 'other'},
          'track_list': <Object>[],
        },
        {
          'playlist_info': {
            'id': 'mix',
            'name': 'Mix',
            'provider_id': 'catalog',
          },
          'track_list': <Object>[],
        },
        {
          'playlist_info': _info,
          'track_list': [
            {'name': 'No ID'},
          ],
        },
        {
          'playlist_info': _info,
          'track_list': [
            {'id': 'no-name'},
          ],
        },
      ]) {
        metadata = bad;
        await expectLater(
          source.resolve(_url),
          throwsA(PlaylistSyncFailure.incomplete),
        );
      }
    },
  );

  test('a partly returned playlist keeps its usable songs', () async {
    expect((await source.resolve(_url)).complete, isTrue);
    for (final partial in [
      {
        'playlist_info': {..._info, 'tracks_complete': false},
        'track_list': [_song],
      },
      {
        'playlist_info': _info,
        'track_list': [
          null,
          _song,
          {'name': 'No ID'},
        ],
      },
    ]) {
      metadata = partial;
      final preview = await source.resolve(_url);
      expect(preview.complete, isFalse);
      expect(preview.tracks.single.id, 'one');
    }
  });

  test('sync skips memory, persisted and in-flight browsing results', () async {
    final prefs = await SharedPreferences.getInstance();
    PlatformBridge.lookupCachePersistDebounceForTesting = Duration.zero;
    addTearDown(
      () => PlatformBridge.lookupCachePersistDebounceForTesting = null,
    );
    Future<Map<String, dynamic>> browse() =>
        PlatformBridge.getProviderMetadata('catalog', 'playlist', 'mix');
    result['type'] = 'album';
    await PlatformBridge.handleURLWithExtension(_url);
    await browse();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(
      prefs.getString('bridge_metadata_lookup_cache_v1'),
      contains('Opening'),
    );
    result = {...result, 'type': 'playlist'};
    metadata = {
      ...metadata,
      'track_list': [
        {'id': 'new', 'name': 'Fresh'},
      ],
    };
    expect((await source.resolve(_url)).tracks.single.id, 'new');
    expect(
      (await PlatformBridge.handleURLWithExtension(_url))!['type'],
      'album',
    );
    expect(jsonEncode(await browse()), contains('Opening'));
    expect(calls.where((c) => c.method == 'getProviderMetadata'), hasLength(2));
    expect(
      calls.where((c) => c.method == 'handleURLWithExtension'),
      hasLength(2),
    );

    await PlatformBridge.clearTrackCache();
    final pending = Completer<Object?>();
    var count = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'getProviderMetadata') {
        return ++count == 1 ? await pending.future : metadata;
      }
      return call.method == 'findURLHandler' ? 'catalog' : result;
    });
    final old = browse();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(
      (await source.resolve(_url).timeout(const Duration(seconds: 2)))
          .tracks
          .single
          .id,
      'new',
    );
    pending.complete({'playlist_info': _info, 'track_list': <Object>[]});
    await old;
  });

  test(
    'verification is opt-in, bounded and rate limits are not retried',
    () async {
      var code = 'VERIFY_REQUIRED';
      var attempts = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'findURLHandler') return 'catalog';
        attempts++;
        throw PlatformException(code: code);
      });
      await expectLater(
        source.resolve(_url),
        throwsA(PlaylistSyncFailure.verification),
      );
      expect(attempts, 1);
      var prompts = 0;
      await expectLater(
        source.resolve(
          _url,
          verify: (id) async {
            expect(id, 'catalog');
            prompts++;
            return true;
          },
        ),
        throwsA(PlaylistSyncFailure.verification),
      );
      expect(prompts, 1);
      expect(attempts, 3);
      code = '429';
      await expectLater(
        source.resolve(_url),
        throwsA(PlaylistSyncFailure.rateLimited),
      );
      expect(attempts, 4);
      messenger.setMockMethodCallHandler(channel, (_) async => null);
    },
  );
}
