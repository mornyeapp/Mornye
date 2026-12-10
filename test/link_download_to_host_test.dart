import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/link/features/link_download_host.dart';
import 'package:mornye/services/link/link_client_api.dart';
import 'package:mornye/services/link/link_protocol.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/service_track_link.dart';
import 'package:mornye/widgets/collection_header_actions.dart';
import 'package:mornye/widgets/library_selection_playback_actions.dart';
import 'package:mornye/widgets/link/link_download_to_host.dart';
import 'package:mornye/widgets/link/server_downloads/link_server_downloads_view.dart';
import 'package:mornye/widgets/track_collection_quick_actions.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/link_fakes.dart';

const _nas = LinkServerRecord(
  serverId: 'nas',
  name: 'NAS',
  connectionId: 'conn-nas',
  address: 'https://192.0.2.20:8443',
  fingerprint: 'ef:01',
  platform: 'linux',
  features: [LinkHostFeatures.downloads],
);

Track _track(String id) => Track(
  id: id,
  name: 'Song $id',
  artistName: 'Artist',
  albumName: 'Album',
  duration: 180,
);

class _Settings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings();
}

class _Collections extends LibraryCollectionsNotifier {
  @override
  LibraryCollectionsState build() => LibraryCollectionsState(isLoaded: true);
}

/// A host that answers `POST downloads` with how many tracks it queued.
FakeLinkClient _host([LinkServerRecord server = _nas]) => FakeLinkClient(
  server: server,
  onPost: (op, body) => {
    'queued':
        (body['tracks'] as List?)?.length ?? (body['url'] != null ? 7 : 0),
  },
);

List<String> _sentIds(FakeLinkClient client) => [
  for (final post in client.posts)
    for (final track in post.body['tracks'] as List)
      (track as Map<String, dynamic>)['id'] as String,
];

Widget _app(Widget child, {LinkClientApi? host, bool mornye = false}) =>
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(_Settings.new),
        libraryCollectionsProvider.overrideWith(_Collections.new),
        linkDownloadHostProvider.overrideWithValue(host),
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.light) : ThemeData(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: child),
      ),
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  setUpAll(() async {
    await (FontLoader('packages/cupertino_icons/CupertinoIcons')..addFont(
          rootBundle.load('packages/cupertino_icons/assets/CupertinoIcons.ttf'),
        ))
        .load();
  });

  group('track menu', () {
    for (final mornye in [false, true]) {
      testWidgets('queues the song on the download host (Mornye: $mornye)', (
        tester,
      ) async {
        final host = _host();
        await tester.pumpWidget(
          _app(
            TrackCollectionQuickActions(track: _track('a')),
            host: host,
            mornye: mornye,
          ),
        );
        await tester.tap(find.byType(TrackCollectionQuickActions));
        await tester.pumpAndSettle();
        final action = find.text('Download on NAS');
        expect(action, findsOneWidget);
        await tester.ensureVisible(action);
        await tester.tap(action);
        await tester.pumpAndSettle();
        expect(host.posts.single.op, LinkOps.downloads);
        expect(_sentIds(host), ['a']);
        expect(find.text('Queued 1 track on NAS'), findsOneWidget);
      });
    }

    for (final (name, host) in <(String, LinkClientApi?)>[
      ('no download host', null),
      (
        'a host without downloads',
        FakeLinkClient(server: _nas.copyWith(features: const <String>[])),
      ),
      ('a phone host', FakeLinkClient(server: _nas.copyWith(platform: 'ios'))),
    ]) {
      testWidgets('hides the action with $name', (tester) async {
        await tester.pumpWidget(
          _app(TrackCollectionQuickActions(track: _track('a')), host: host),
        );
        await tester.tap(find.byType(TrackCollectionQuickActions));
        await tester.pumpAndSettle();
        expect(find.textContaining('Download on'), findsNothing);
      });
    }

    testWidgets('desktop menu offers the download host', (tester) async {
      List<String> labels = const [];
      Widget probe() => Consumer(
        builder: (context, ref, _) {
          labels = [
            for (final group in trackOptionMenuGroups(
              context,
              ref,
              _track('a'),
            ))
              for (final action in group) action.label,
          ];
          return const SizedBox();
        },
      );
      await tester.pumpWidget(_app(probe(), host: _host()));
      expect(labels, contains('Download on NAS'));
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_app(probe()));
      expect(labels, isNot(contains('Download on NAS')));
    });
  });

  group('Download all', () {
    Future<({List<int> local, FakeLinkClient host})> pump(
      WidgetTester tester, {
      bool withHost = true,
    }) async {
      final local = <int>[];
      final host = _host();
      await tester.pumpWidget(
        _app(
          CollectionHeaderActions(
            tracks: [_track('a'), _track('b')],
            onLoveAll: () {},
            downloadIcon: Icons.download,
            onDownloadAll: () => local.add(1),
            addToPlaylistIcon: Icons.add,
            onAddToPlaylist: () {},
            downloadService: 'qobuz',
            playlistName: 'Mix',
          ),
          host: withHost ? host : null,
        ),
      );
      return (local: local, host: host);
    }

    final button = find.text('Download All (2)');

    testWidgets('a tap still downloads on this device', (tester) async {
      final state = await pump(tester);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(state.local, [1]);
      expect(state.host.posts, isEmpty);
      expect(find.text('Download to'), findsNothing);
    });

    testWidgets('a long press asks for the destination', (tester) async {
      final state = await pump(tester);
      await tester.longPress(button);
      await tester.pumpAndSettle();
      expect(find.text('Download to'), findsOneWidget);
      await tester.tap(find.text('This device'));
      await tester.pumpAndSettle();
      expect(state.local, [1]);
      expect(state.host.posts, isEmpty);

      await tester.longPress(button);
      await tester.pumpAndSettle();
      await tester.tap(find.text('NAS'));
      await tester.pumpAndSettle();
      expect(state.local, [1]);
      expect(_sentIds(state.host), ['a', 'b']);
      expect(state.host.posts.single.body['service'], 'qobuz');
      expect(state.host.posts.single.body['playlistName'], 'Mix');
      expect(find.text('Queued 2 tracks on NAS'), findsOneWidget);
    });

    testWidgets('no destination choice without a download host', (
      tester,
    ) async {
      final state = await pump(tester, withHost: false);
      await tester.longPress(button, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.text('Download to'), findsNothing);
      expect(state.host.posts, isEmpty);
    });
  });

  group('selection', () {
    UnifiedLibraryItem item(String id) => UnifiedLibraryItem.fromLocalLibrary(
      LocalLibraryItem(
        id: id,
        trackName: id,
        artistName: 'Artist',
        albumName: 'Album',
        filePath: '/music/$id.flac',
        scannedAt: DateTime(2026),
      ),
    );

    testWidgets('sends only the chosen songs and closes the selection', (
      tester,
    ) async {
      final host = _host();
      final chosen = [item('first'), item('third')];
      var closed = 0;
      await tester.pumpWidget(
        _app(
          LibrarySelectionPlaybackActions(
            items: chosen,
            onClose: () => closed++,
          ),
          host: host,
        ),
      );
      final action = find.byKey(
        const ValueKey('link-download-to-host-selection'),
      );
      expect(find.text('Download on NAS (2)'), findsOneWidget);
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(closed, 1);
      expect(host.posts, hasLength(1));
      expect(_sentIds(host), [for (final item in chosen) item.toTrack().id]);
    });

    testWidgets('no action without a download host', (tester) async {
      await tester.pumpWidget(
        _app(
          LibrarySelectionPlaybackActions(items: [item('a')], onClose: () {}),
        ),
      );
      expect(
        find.byKey(const ValueKey('link-download-to-host-selection')),
        findsNothing,
      );
    });
  });

  group('500 tracks per request', () {
    test('splits the tracks into batches of 500', () {
      final tracks = [for (var i = 0; i < 1201; i++) _track('$i')];
      final batches = linkDownloadTrackBatches(tracks);
      expect([for (final b in batches) b.length], [500, 500, 201]);
      expect([for (final b in batches) ...b], tracks);
      expect(linkDownloadTrackBatches(tracks.sublist(0, 500)), hasLength(1));
    });

    Widget sender(List<Track> tracks, LinkClientApi host) => _app(
      Consumer(
        builder: (context, ref, _) => TextButton(
          onPressed: () => linkDownloadTracksToHost(context, ref, tracks),
          child: const Text('send'),
        ),
      ),
      host: host,
    );

    testWidgets('a large selection goes in several requests', (tester) async {
      final host = _host();
      final tracks = [for (var i = 0; i < 1201; i++) _track('$i')];
      await tester.pumpWidget(sender(tracks, host));
      await tester.tap(find.text('send'));
      await tester.pumpAndSettle();
      expect(
        [for (final post in host.posts) (post.body['tracks'] as List).length],
        [500, 500, 201],
      );
      expect(_sentIds(host), [for (final t in tracks) t.id]);
      expect(find.text('Queued 1201 tracks on NAS'), findsOneWidget);
    });

    testWidgets('a failed batch keeps the count of those already queued', (
      tester,
    ) async {
      var calls = 0;
      final host = FakeLinkClient(
        server: _nas,
        onPost: (op, body) => ++calls == 2
            ? Exception('full')
            : {'queued': (body['tracks'] as List).length},
      );
      final tracks = [for (var i = 0; i < 700; i++) _track('$i')];
      await tester.pumpWidget(sender(tracks, host));
      await tester.tap(find.text('send'));
      await tester.pump();
      expect(host.posts, hasLength(2));
      expect(find.text('Queued 500 tracks on NAS'), findsOneWidget);
    });
  });

  group('a failed download says why', () {
    Future<void> send(WidgetTester tester, Object failure) async {
      final host = FakeLinkClient(server: _nas, onPost: (op, body) => failure);
      await tester.pumpWidget(
        _app(
          Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () =>
                  linkDownloadUrlToHost(context, ref, 'https://example.com/a'),
              child: const Text('send'),
            ),
          ),
          host: host,
        ),
      );
      await tester.tap(find.text('send'));
      await tester.pump();
    }

    for (final (label, failure, text) in [
      (
        'unreachable',
        const LinkException('unavailable', 'The computer could not be reached'),
        'Could not reach NAS',
      ),
      ('not a Link error', Exception('socket'), 'Could not reach NAS'),
      (
        'turned off',
        const LinkException(
          'not_found',
          'Downloads are turned off on this computer',
        ),
        'Downloads are turned off on NAS',
      ),
      (
        'link not resolved',
        const LinkException('not_found', 'Could not resolve that link'),
        'NAS could not open this link. '
            'Check that it has an extension for this service',
      ),
      (
        'refused',
        const LinkException('invalid', 'Too many tracks in one request'),
        'NAS refused the download: Too many tracks in one request',
      ),
    ]) {
      testWidgets(label, (tester) async {
        await send(tester, failure);
        expect(find.text(text), findsOneWidget);
      });
    }
  });

  testWidgets('View opens Downloads on its Server segment', (tester) async {
    final links = <String>[];
    final owner = Object();
    ShellNavigationService.registerTabSelectionHandler(
      owner: owner,
      handler: (_) {},
      libraryLinkHandler: (id) {
        links.add(id);
        return true;
      },
    );
    addTearDown(
      () => ShellNavigationService.unregisterTabSelectionHandler(owner),
    );
    await tester.pumpWidget(
      _app(
        Consumer(
          builder: (context, ref, _) => TextButton(
            onPressed: () =>
                linkDownloadTracksToHost(context, ref, [_track('a')]),
            child: const Text('send'),
          ),
        ),
        host: _host(),
      ),
    );
    await tester.tap(find.text('send'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('View'));
    await tester.pump();
    expect(links, ['downloads']);
    final container = ProviderScope.containerOf(
      tester.element(find.text('send')),
    );
    expect(container.read(linkDownloadsShowServerProvider), isTrue);
  });

  test('artist catalog pages', () {
    expect(
      serviceArtistUrlFor('0OdUWJ0sBjDrqHygGUXeCF'),
      'https://open.spotify.com/artist/0OdUWJ0sBjDrqHygGUXeCF',
    );
    expect(
      serviceArtistUrlFor('deezer:27'),
      'https://www.deezer.com/artist/27',
    );
    expect(
      serviceArtistUrlFor('https://open.spotify.com/artist/abc'),
      'https://open.spotify.com/artist/abc',
    );
    expect(serviceArtistUrlFor('ext-artist-42'), isNull);
    expect(serviceArtistUrlFor(''), isNull);
  });
}
