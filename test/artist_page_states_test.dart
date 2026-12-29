import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kSecondaryMouseButton;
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
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/repo_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/track_provider.dart';
import 'package:mornye/screens/artist_screen.dart';
import 'package:mornye/services/platform_bridge.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/collection_hero/hero_buttons.dart'
    show HeroMainButton;
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';
import 'support/menu_flow.dart';
import 'support/shelf_fixture.dart';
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
  Size size = const Size(430, 932),
  double textScale = 1,
}) async {
  SharedPreferences.setMockInitialValues({});
  // The view size, which the page takes its form from.
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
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
        builder: (context, child) => MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          child: child!,
        ),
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

  @override
  DownloadQueueState build() => const DownloadQueueState();

  @override
  void addMultipleToQueue(
    List<Track> tracks,
    String service, {
    String? qualityOverride,
    String? playlistName,
    List<int?>? playlistPositions,
  }) => services.add(service);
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

    // The one large button, in the corner of the portrait.
    await tester.tap(find.byType(HeroMainButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Download All'));
    await tester.pumpAndSettle();

    expect(
      find.text('All 2 songs are already downloaded or queued'),
      findsOneWidget,
    );
    expect(find.textContaining('0 added'), findsNothing);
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

    await tester.tap(find.byType(HeroMainButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Download All'));
    await tester.pumpAndSettle();

    // An empty service is refused by the queue as "not found".
    expect(queue.services, ['example-downloader']);
    await _disposeArtist(tester);
  });

  testWidgets('Back from where to download leads to how much of the '
      'discography', (tester) async {
    final queue = _Queue();
    final albums = Completer<Object?>();
    await _pumpArtist(
      tester,
      mornye: false,
      artistId: 'one-sheet',
      albums: const [_album],
      topTracks: _topTracks,
      settings: const AppSettings(askQualityBeforeDownload: true),
      overrides: [
        repoProvider.overrideWith(
          () => ShelfRepo(const RepoState(isInitialized: true)),
        ),
        extensionProvider.overrideWith(
          () => ShelfInstalled(
            ExtensionState(
              isInitialized: true,
              extensions: [
                shelfCopy(
                  shelfOffer('First', ['download'], installed: '1.4.0'),
                  download: true,
                ).copyWith(
                  qualityOptions: const [
                    QualityOption(id: 'full', label: 'Full'),
                  ],
                ),
              ],
            ),
          ),
        ),
        downloadQueueProvider.overrideWith(() => queue),
        downloadHistoryBatchExistsProvider.overrideWith(
          (ref, request) async => const <String>{},
        ),
      ],
      backend: (call) async {
        if (call.method != 'getProviderMetadata') return null;
        final args = call.arguments as Map<Object?, Object?>;
        return args['resource_type'] == 'album' ? albums.future : null;
      },
    );
    final all = find.text('Download All').hitTestable();
    final full = find.text('Full').hitTestable();
    await tester.tap(find.byType(HeroMainButton));
    await tester.pumpAndSettle();
    await tester.tap(all);
    await tester.pumpAndSettle();
    expect(full, findsOneWidget);
    expect(all, findsNothing);
    expect(openSurfaces(), 1);

    await tester.tap(backButton());
    await tester.pumpAndSettle();
    expect(all, findsOneWidget);
    expect(openSurfaces(), 1);

    // The albums are read on a page of the same sheet, which then closes.
    await tester.tap(all);
    await tester.pumpAndSettle();
    await tester.tap(full);
    await turnPage(tester);
    expect(find.text('Cancel').hitTestable(), findsOneWidget);
    expect(openSurfaces(), 1);
    expect(queue.services, isEmpty);
    albums.complete({
      'track_list': [
        {
          'id': 'example-track-1',
          'name': 'Example Track 1',
          'artists': 'Example Artist',
        },
      ],
    });
    await tester.pumpAndSettle();
    expect(openSurfaces(), 0);
    expect(queue.services, ['first']);
    await _disposeArtist(tester);
  });

  testWidgets('Select all takes the releases beside the discography', (
    tester,
  ) async {
    final fetched = <Object?>{};
    const album = {
      'id': 'example-album',
      'name': 'Example Album',
      'release_date': '2024',
      'total_tracks': 2,
      'album_type': 'album',
    };
    const release = {
      'id': 'example-release',
      'name': 'Example Release',
      'release_date': '2025',
      'total_tracks': 3,
      'album_type': 'single',
    };
    await _pumpArtist(
      tester,
      mornye: false,
      artistId: 'select-releases',
      settings: const AppSettings(askQualityBeforeDownload: false),
      overrides: [
        extensionProvider.overrideWith(_Extensions.new),
        downloadQueueProvider.overrideWith(_Queue.new),
        downloadHistoryBatchExistsProvider.overrideWith(
          (ref, request) async => const <String>{},
        ),
      ],
      backend: (call) async {
        if (call.method != 'getProviderMetadata') return null;
        final args = call.arguments as Map<Object?, Object?>;
        if (args['resource_type'] != 'album') {
          return {
            'albums': [album],
            // The album listed again counts once.
            'releases': [album, release],
            'top_tracks': <Object>[],
          };
        }
        fetched.add(args['resource_id']);
        return {'track_list': <Object>[]};
      },
    );

    await tester.tap(find.byType(HeroMainButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select Albums...'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select All'));
    await tester.pumpAndSettle();
    expect(find.text('2 selected'), findsOneWidget);
    await tester.tap(find.text('Download Selected'));
    await tester.pumpAndSettle();
    expect(fetched, {'example-album', 'example-release'});
    await _disposeArtist(tester);
  });

  testWidgets('albums listed without a track count never read "0 songs"', (
    tester,
  ) async {
    await _pumpArtist(
      tester,
      mornye: false,
      artistId: 'no-track-counts',
      albums: const [
        ArtistAlbum(
          id: 'example-album',
          name: 'Example Album',
          releaseDate: '2024',
          totalTracks: 0,
          albumType: 'album',
          artists: 'Example Artist',
          providerId: 'example-provider',
        ),
      ],
      topTracks: _topTracks,
    );
    await tester.tap(find.byType(HeroMainButton));
    await tester.pumpAndSettle();
    expect(find.text('Albums Only'), findsOneWidget);
    expect(find.textContaining('0 songs'), findsNothing);
    await tester.tap(find.text('Select Albums...'));
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);
    expect(find.textContaining('0 songs'), findsNothing);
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

    testWidgets('five popular songs have room for large text '
        '(Mornye=$mornye)', (tester) async {
      await _pumpArtist(
        tester,
        mornye: mornye,
        artistId: 'large-text-$mornye',
        textScale: 2,
        size: const Size(430, 1600),
        albums: const [_album],
        topTracks: [
          for (var i = 0; i < 5; i++)
            Track(
              id: 'large-$i',
              name: 'Popular $i',
              artistName: 'Example Artist',
              albumName: 'Example Album',
              duration: 180,
            ),
        ],
      );
      expect(find.text('Popular 4'), findsOneWidget);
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
      size: const Size(430, 1800),
      albums: const [
        _album,
        // Only the album in turn names itself above; this one has a shelf.
        ArtistAlbum(
          id: 'undated-album',
          name: 'Undated Album',
          releaseDate: '',
          totalTracks: 3,
          albumType: 'compilation',
          artists: 'Example Artist',
          providerId: 'example-provider',
        ),
      ],
      topTracks: _topTracks,
    );
    expect(find.text('2024 · 2 songs'), findsOneWidget);
    // No leading space when the album has no date.
    expect(find.text('3 songs'), findsOneWidget);
    await _disposeArtist(tester);
  });

  for (final desktop in [true, false]) {
    testWidgets('a wide computer pane sets Popular as two runs of five, a '
        'tablet keeps one (desktop: $desktop)', (tester) async {
      await _pumpArtist(
        tester,
        mornye: false,
        artistId: 'popular-runs-$desktop',
        size: const Size(1280, 900),
        backend: (call) async {
          if (call.method != 'getProviderMetadata') return null;
          return {
            'albums': <Object>[],
            'top_tracks': [
              for (var i = 1; i <= 8; i++) {'id': 'song-$i', 'name': 'Song $i'},
            ],
          };
        },
        topTracks: [
          for (var i = 1; i <= 8; i++)
            Track(
              id: 'song-$i',
              name: 'Song $i',
              artistName: 'Example Artist',
              albumName: 'Example Album',
              duration: 180,
            ),
        ],
      );
      // Set after loading: the page's data calls need the phone backend. A
      // new width lays the section out again.
      debugDesktopPlatformOverride = desktop;
      addTearDown(() => debugDesktopPlatformOverride = null);
      tester.view.physicalSize = Size(desktop ? 1900 : 1300, 900);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Song 5'));
      await tester.pumpAndSettle();
      Rect row(String name) =>
          tester.getRect(find.text(name).hitTestable().first);
      final one = row('Song 1');
      if (desktop) {
        // Songs 6 to 8 start a second run beside the first five.
        final six = row('Song 6');
        expect(six.top, one.top);
        expect(six.left, greaterThan(one.right));
        expect(row('Song 5').top, greaterThan(one.top));
      } else {
        final two = row('Song 2');
        expect(two.left, one.left);
        expect(two.top, greaterThan(one.top));
        expect(find.text('Song 6').hitTestable(), findsNothing);
      }
      debugDesktopPlatformOverride = null;
      await _disposeArtist(tester);
    });
  }

  for (final mornye in [false, true]) {
    testWidgets(
      'a ${mornye ? 'Mornye' : 'Material'} computer right click on '
      'a Popular song ${mornye ? 'keeps its menu' : 'also saves its cover'}',
      (tester) async {
        await _pumpArtist(
          tester,
          mornye: mornye,
          artistId: 'popular-cover-$mornye',
          size: const Size(1280, 900),
          topTracks: const [
            Track(
              id: 'song-1',
              name: 'Song 1',
              artistName: 'Example Artist',
              albumName: 'Example Album',
              duration: 180,
              coverUrl: 'https://example.com/cover.jpg',
            ),
          ],
          backend: (call) async {
            if (call.method != 'getProviderMetadata') return null;
            return {
              'albums': <Object>[],
              'top_tracks': [
                {
                  'id': 'song-1',
                  'name': 'Song 1',
                  'artists': 'Example Artist',
                  'cover_url': 'https://example.com/cover.jpg',
                },
              ],
            };
          },
        );
        debugDesktopPlatformOverride = true;
        addTearDown(() => debugDesktopPlatformOverride = null);
        tester.view.physicalSize = const Size(1300, 900);
        await tester.pumpAndSettle();
        final gesture = await tester.startGesture(
          tester.getCenter(find.text('Song 1').hitTestable().first),
          kind: PointerDeviceKind.mouse,
          buttons: kSecondaryMouseButton,
        );
        await gesture.up();
        await tester.pumpAndSettle();
        // The Material menu keeps it on its Copy page.
        expect(find.text(mornye ? 'Copy artist' : 'Copy'), findsOneWidget);
        expect(
          find.text('Save Cover Art'),
          mornye ? findsNothing : findsOneWidget,
        );
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        // The menu waits this long for the colours of its cover.
        await tester.pump(const Duration(seconds: 5));
        debugDesktopPlatformOverride = null;
        await _disposeArtist(tester);
      },
    );
  }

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
