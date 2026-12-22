import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/track_provider.dart';
import 'package:mornye/screens/artist_screen.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';
import 'support/tooltip_finder.dart';

const _album = ArtistAlbum(
  id: 'example-album',
  name: 'Example Album',
  releaseDate: '2024',
  totalTracks: 2,
  albumType: 'album',
  artists: 'Example Artist',
  providerId: 'example-provider',
);

const _topTracks = [
  Track(
    id: 'example-song',
    name: 'Example Song',
    artistName: 'Example Artist',
    albumName: 'Example Album',
    duration: 180,
  ),
];

Future<void> _pumpArtist(
  WidgetTester tester, {
  required bool mornye,
  required String artistId,
  List<ArtistAlbum>? albums,
  List<Track>? topTracks,
  AppSettings settings = const AppSettings(),
  List<Override> overrides = const [],
  Future<Object?> Function(MethodCall)? backend,
}) async {
  SharedPreferences.setMockInitialValues({});
  await tester.binding.setSurfaceSize(const Size(430, 932));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  const channel = MethodChannel('com.zarz.mornye/backend');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, backend ?? (_) async => null);
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  await PlatformBridge.clearTrackCache();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(() => FixedSettingsNotifier(settings)),
        ...overrides,
      ],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.light) : AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: ArtistScreen(
          artistId: artistId,
          artistName: 'Example Artist',
          extensionId: 'example-provider',
          albums: albums,
          topTracks: topTracks,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => ExtensionState(
    extensions: [
      Extension.fromJson({
        'id': 'example-downloader',
        'name': 'Example Downloader',
        'enabled': true,
        'has_download_provider': true,
      }),
    ],
  );

  @override
  Future<void> ensureInitialized() async {}
}

class _Queue extends DownloadQueueNotifier {
  final services = <String>[];
  final added = <String>[];

  @override
  DownloadQueueState build() => const DownloadQueueState();

  @override
  void addMultipleToQueue(
    List<Track> tracks,
    String service, {
    String? qualityOverride,
    String? playlistName,
    List<int?>? playlistPositions,
  }) {
    services.add(service);
    added.addAll(tracks.map((track) => track.name));
  }
}

/// A Local Library holding only the first example track.
class _LibraryRows extends Fake implements LibraryDatabase {
  @override
  Future<List<Map<String, dynamic>?>> findExistingBatch(
    List<LocalLibraryBatchLookupRequest> tracks,
  ) async => [
    for (final track in tracks)
      if (track.trackName == 'Example Track 1')
        {
          'id': 'local-1',
          'trackName': 'Example Track 1',
          'artistName': 'Example Artist',
          'albumName': 'Example Album',
          'filePath': '/music/Example Track 1.flac',
          'scannedAt': '2026-11-01T00:00:00.000',
        }
      else
        null,
  ];
}

class _Library extends LocalLibraryNotifier {
  _Library() : super(database: _LibraryRows());

  @override
  LocalLibraryState build() => LocalLibraryState();
}

class _NoSongs extends MusicPlayerController {
  @override
  Future<bool> shuffleLibrary({String? artist}) async => false;
}

Future<void> _disposeArtist(WidgetTester tester) async {
  expect(tester.takeException(), isNull);
  await tester.pumpWidget(const SizedBox());
  await tester.pumpAndSettle();
  await PlatformBridge.clearTrackCache();
}

void main() {
  testWidgets('a discography download with every song already there '
      'says so instead of "0 added"', (tester) async {
    await _pumpArtist(
      tester,
      mornye: false,
      artistId: 'all-downloaded',
      albums: const [_album],
      topTracks: _topTracks,
      settings: const AppSettings(askQualityBeforeDownload: false),
      overrides: [
        extensionProvider.overrideWith(_Extensions.new),
        downloadHistoryBatchExistsProvider.overrideWith(
          (ref, request) async => {
            for (final track in request.tracks) track.lookupKey,
          },
        ),
      ],
      backend: (call) async {
        if (call.method != 'getProviderMetadata') return null;
        final args = call.arguments as Map<Object?, Object?>;
        if (args['resource_type'] != 'album') return null;
        return {
          'track_list': [
            for (final n in [1, 2])
              {
                'id': 'example-track-$n',
                'name': 'Example Track $n',
                'artists': 'Example Artist',
              },
          ],
        };
      },
    );

    await tester.tap(findByTooltip('Download Discography'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Download All'));
    await tester.pumpAndSettle();

    expect(
      find.text('All 2 tracks are already downloaded or queued'),
      findsOneWidget,
    );
    expect(find.textContaining('0 added'), findsNothing);
    await _disposeArtist(tester);
  });

  testWidgets('a discography download skips songs in the Local Library', (
    tester,
  ) async {
    final queue = _Queue();
    await _pumpArtist(
      tester,
      mornye: false,
      artistId: 'in-local-library',
      albums: const [_album],
      topTracks: _topTracks,
      settings: const AppSettings(
        askQualityBeforeDownload: false,
        localLibraryEnabled: true,
      ),
      overrides: [
        extensionProvider.overrideWith(_Extensions.new),
        downloadQueueProvider.overrideWith(() => queue),
        localLibraryProvider.overrideWith(_Library.new),
        downloadHistoryBatchExistsProvider.overrideWith(
          (ref, request) async => const <String>{},
        ),
      ],
      backend: (call) async {
        if (call.method != 'getProviderMetadata') return null;
        final args = call.arguments as Map<Object?, Object?>;
        if (args['resource_type'] != 'album') return null;
        return {
          'track_list': [
            for (final n in [1, 2])
              {
                'id': 'example-track-$n',
                'name': 'Example Track $n',
                'artists': 'Example Artist',
              },
          ],
        };
      },
    );

    await tester.tap(findByTooltip('Download Discography'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Download All'));
    await tester.pumpAndSettle();

    expect(queue.added, ['Example Track 2']);
    expect(
      find.text('1 added, 1 already downloaded or queued'),
      findsOneWidget,
    );
    await _disposeArtist(tester);
  });

  testWidgets('a discography download with no service chosen in Settings '
      'goes to the installed one', (tester) async {
    final queue = _Queue();
    await _pumpArtist(
      tester,
      mornye: false,
      artistId: 'no-default-service',
      albums: const [_album],
      topTracks: _topTracks,
      settings: const AppSettings(askQualityBeforeDownload: false),
      overrides: [
        extensionProvider.overrideWith(_Extensions.new),
        downloadQueueProvider.overrideWith(() => queue),
        downloadHistoryBatchExistsProvider.overrideWith(
          (ref, request) async => const <String>{},
        ),
      ],
      backend: (call) async {
        if (call.method != 'getProviderMetadata') return null;
        final args = call.arguments as Map<Object?, Object?>;
        if (args['resource_type'] != 'album') return null;
        return {
          'track_list': [
            {
              'id': 'example-track-1',
              'name': 'Example Track 1',
              'artists': 'Example Artist',
            },
          ],
        };
      },
    );

    await tester.tap(findByTooltip('Download Discography'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Download All'));
    await tester.pumpAndSettle();

    // An empty service is refused by the queue as "not found".
    expect(queue.services, ['example-downloader']);
    await _disposeArtist(tester);
  });

  for (final mornye in [false, true]) {
    testWidgets('an artist with nothing to list says so '
        '(Mornye=$mornye)', (tester) async {
      await _pumpArtist(
        tester,
        mornye: mornye,
        artistId: 'empty-artist-$mornye',
        backend: (call) async {
          if (call.method != 'getProviderMetadata') return null;
          return {'albums': <Object>[], 'top_tracks': <Object>[]};
        },
      );
      expect(find.text('No releases found'), findsOneWidget);
      expect(
        find.text('This source has no albums or songs by this artist.'),
        findsOneWidget,
      );
      await _disposeArtist(tester);
    });

    testWidgets('an artist with only popular songs has no empty note '
        '(Mornye=$mornye)', (tester) async {
      await _pumpArtist(
        tester,
        mornye: mornye,
        artistId: 'songs-only-$mornye',
        topTracks: _topTracks,
        backend: (call) async {
          if (call.method != 'getProviderMetadata') return null;
          return {
            'albums': <Object>[],
            'top_tracks': [
              {'id': 'example-song', 'name': 'Example Song'},
            ],
          };
        },
      );
      expect(find.text('Example Song'), findsWidgets);
      expect(find.text('No releases found'), findsNothing);
      await _disposeArtist(tester);
    });
  }

  testWidgets('an album caption separates the year from the song count', (
    tester,
  ) async {
    await _pumpArtist(
      tester,
      mornye: false,
      artistId: 'captions',
      albums: const [
        _album,
        ArtistAlbum(
          id: 'undated-album',
          name: 'Undated Album',
          releaseDate: '',
          totalTracks: 3,
          albumType: 'album',
          artists: 'Example Artist',
          providerId: 'example-provider',
        ),
      ],
      topTracks: _topTracks,
    );
    expect(find.text('2024 · 2 tracks'), findsOneWidget);
    // No leading space when the album has no date.
    expect(find.text('3 tracks'), findsOneWidget);
    await _disposeArtist(tester);
  });

  testWidgets('the Mornye popular pager keeps its page when album '
      'selection starts', (tester) async {
    await _pumpArtist(
      tester,
      mornye: true,
      artistId: 'popular-pager',
      albums: const [_album],
      topTracks: [
        for (var i = 1; i <= 12; i++)
          Track(
            id: 'example-song-$i',
            name: 'Example Song $i',
            artistName: 'Example Artist',
            albumName: 'Example Single',
            duration: 180,
          ),
      ],
    );
    final pager = find.ancestor(
      of: find.text('Example Song 1'),
      matching: find.byType(PageView),
    );
    await tester.ensureVisible(pager);
    await tester.pumpAndSettle();
    await tester.drag(pager, const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(find.text('Example Song 6'), findsOneWidget);

    // Selecting hides the featured album card above the pager.
    final albumTile = find.text('Example Album').last;
    await tester.ensureVisible(albumTile);
    await tester.pumpAndSettle();
    await tester.longPress(albumTile);
    await tester.pumpAndSettle();

    // The pager stays on the page its dots mark.
    expect(find.text('Example Song 6'), findsOneWidget);
    expect(find.text('Example Song 1'), findsNothing);
    await _disposeArtist(tester);
  });

  testWidgets('Mornye artist Shuffle with no Library songs says so on glass', (
    tester,
  ) async {
    await _pumpArtist(
      tester,
      mornye: true,
      artistId: 'shuffle-empty',
      albums: const [_album],
      topTracks: _topTracks,
      overrides: [musicPlayerControllerProvider.overrideWithValue(_NoSongs())],
    );
    await tester.tap(findByTooltip('Shuffle'));
    await tester.pumpAndSettle();
    expect(
      find.ancestor(
        of: find.text('No songs by this artist in your Library yet'),
        matching: find.byType(MornyeGlassPanel),
      ),
      findsOneWidget,
    );
    await _disposeArtist(tester);
  });

  for (final player in ['internal', 'external']) {
    testWidgets('Mornye artist Shuffle follows the built-in player '
        '(player=$player)', (tester) async {
      await _pumpArtist(
        tester,
        mornye: true,
        artistId: 'shuffle-$player',
        albums: const [_album],
        topTracks: _topTracks,
        settings: AppSettings(playerMode: player),
      );
      expect(
        findByTooltip('Shuffle'),
        player == 'internal' ? findsOneWidget : findsNothing,
      );
      await _disposeArtist(tester);
    });
  }

  for (final desktop in [false, true]) {
    testWidgets('Mornye discography options are panel rows only on a '
        'computer (desktop=$desktop)', (tester) async {
      await _pumpArtist(
        tester,
        mornye: true,
        artistId: 'discography-options-$desktop',
        albums: const [_album],
        topTracks: _topTracks,
      );
      // Set after loading: the page's data calls need the phone backend.
      debugDesktopPlatformOverride = desktop;
      addTearDown(() => debugDesktopPlatformOverride = null);
      await tester.tap(find.byIcon(CupertinoIcons.arrow_down).first);
      await tester.pumpAndSettle();

      expect(find.text('Download All'), findsOneWidget);
      // All, albums only and select; no singles in this discography.
      expect(find.byType(AppSheetOption), findsNWidgets(desktop ? 3 : 0));
      expect(find.byType(AppSheetOptions), findsNWidgets(desktop ? 1 : 0));
      final title = tester.widget<Text>(find.text('Download Discography').last);
      expect(title.style?.fontSize, desktop ? 15 : isNot(15));
      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();
      debugDesktopPlatformOverride = null;
      await _disposeArtist(tester);
    });
  }
}
