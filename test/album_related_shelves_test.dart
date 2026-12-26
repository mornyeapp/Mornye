import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/album_related_provider.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/library_genres_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/extension_collection_screens.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/album_related_shelves.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fixed_settings.dart';

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

class _Collections extends LibraryCollectionsNotifier {
  _Collections(this.playlists);

  final List<UserPlaylistCollection> playlists;

  @override
  LibraryCollectionsState build() =>
      LibraryCollectionsState(isLoaded: true, playlists: playlists);
}

class _Pushes extends NavigatorObserver {
  final routes = <Route<dynamic>>[];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      routes.add(route);
}

Map<String, dynamic> _album(String id, String name, String date) => {
  'id': id,
  'name': name,
  'release_date': date,
  'album_type': 'album',
};

LibraryBrowseEntry _entry(String name, {String artist = 'Example Artist'}) =>
    LibraryBrowseEntry(
      source: 'downloaded',
      key: '$artist:$name',
      name: name,
      artist: artist,
      samplePath: '',
      trackCount: 8,
      year: 2021,
    );

void main() {
  late AppLocalizations l10n;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    l10n = lookupAppLocalizations(const Locale('en'));
  });

  Future<_Pushes> pump(
    WidgetTester tester,
    Widget sliver, {
    List<Override> overrides = const [],
    bool mornye = false,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final pushes = _Pushes();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(FixedSettingsNotifier.new),
          downloadHistoryProvider.overrideWith(_History.new),
          ...overrides,
        ],
        child: MaterialApp(
          theme: mornye ? MornyeTheme.build(Brightness.dark) : AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          navigatorObservers: [pushes],
          home: Scaffold(body: CustomScrollView(slivers: [sliver])),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    // The shelves open in their own place.
    await tester.pump(const Duration(seconds: 1));
    return pushes;
  }

  const catalog = CatalogAlbumRelatedShelves(
    albumId: 'album-1',
    albumName: 'Shown',
    providerId: 'example-provider',
    artistId: 'artist-1',
    artistName: 'Example Artist',
    extensionId: 'example-provider',
  );

  Override artistAnswer(
    Future<Map<String, dynamic>> Function() answer, {
    void Function()? onRead,
  }) => providerArtistLoaderProvider.overrideWithValue((_, _) {
    onRead?.call();
    return answer();
  });

  for (final mornye in [false, true]) {
    testWidgets('catalog More by lists the other albums, '
        '${mornye ? 'Mornye' : 'Material'}', (tester) async {
      await pump(
        tester,
        catalog,
        mornye: mornye,
        overrides: [
          artistAnswer(
            () async => {
              'albums': [
                _album('album-1', 'Shown', '2024'),
                _album('album-2', 'Earlier', '2019'),
                {
                  ..._album('album-3', 'Latest', '2025'),
                  'album_type': 'single',
                },
              ],
            },
          ),
        ],
      );
      expect(find.text(l10n.albumMoreByArtist('Example Artist')), findsOne);
      expect(find.text('Latest'), findsOne);
      expect(find.text('Earlier'), findsOne);
      expect(find.text('Shown'), findsNothing);
      expect(find.text('${l10n.releaseTypeSingle} · 2025'), findsOne);
      expect(find.text('2019'), findsOne);
      // A phone links the shelf with a chevron after its heading.
      expect(find.text(l10n.searchShowAll), findsNothing);
      expect(
        find.bySemanticsLabel(l10n.albumMoreByArtist('Example Artist')),
        findsOne,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a Mornye computer sets the shelf as Home\'s', (tester) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    await pump(
      tester,
      catalog,
      mornye: true,
      overrides: [
        artistAnswer(
          () async => {
            'albums': [
              _album('album-2', 'Earlier', '2019'),
              _album('album-3', 'Latest', '2025'),
            ],
          },
        ),
      ],
    );
    final heading = l10n.albumMoreByArtist('Example Artist');
    expect(tester.widget<Text>(find.text(heading)).style?.fontSize, 15);
    // 204pt covers 20pt apart, as on the reference app's album page.
    expect(
      tester.getTopLeft(find.text('Earlier')).dx -
          tester.getTopLeft(find.text('Latest')).dx,
      224,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('catalog album tap opens the album page', (tester) async {
    final pushes = await pump(
      tester,
      catalog,
      overrides: [
        artistAnswer(
          () async => {
            'albums': [_album('album-2', 'Earlier', '2019')],
          },
        ),
      ],
    );
    final before = pushes.routes.length;
    await tester.tap(find.text('Earlier'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(pushes.routes.length, before + 1);
    final page = tester.widget<ExtensionAlbumScreen>(
      find.byType(ExtensionAlbumScreen, skipOffstage: false),
    );
    expect(page.albumId, 'album-2');
    expect(page.extensionId, 'example-provider');
    // Leave the page's own lookup to fail on its own.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a failed or empty catalog lookup shows nothing', (tester) async {
    await pump(
      tester,
      catalog,
      overrides: [artistAnswer(() async => throw StateError('offline'))],
    );
    expect(find.text(l10n.albumMoreByArtist('Example Artist')), findsNothing);
    expect(find.byType(ListView), findsNothing);

    await pump(
      tester,
      catalog,
      overrides: [
        artistAnswer(
          () async => {
            'albums': [_album('album-1', 'Shown', '2024')],
          },
        ),
      ],
    );
    expect(find.text(l10n.albumMoreByArtist('Example Artist')), findsNothing);
    expect(find.byType(ListView), findsNothing);
  });

  testWidgets('without an artist ID nothing is read', (tester) async {
    var reads = 0;
    await pump(
      tester,
      const CatalogAlbumRelatedShelves(
        albumId: 'album-1',
        albumName: 'Shown',
        providerId: 'example-provider',
        artistId: 'unknown',
        artistName: 'Example Artist',
      ),
      overrides: [artistAnswer(() async => {}, onRead: () => reads++)],
    );
    expect(reads, 0);
    expect(find.byType(ListView), findsNothing);
  });

  List<Override> library({
    List<LibraryBrowseEntry> artistAlbums = const [],
    List<UserPlaylistCollection> playlists = const [],
    List<LibraryBrowseEntry> genreAlbums = const [],
  }) => [
    libraryBrowsePageLoaderProvider.overrideWithValue(
      (request) async => LibraryBrowsePage(
        request.browse.artist == 'Example Artist' ? artistAlbums : const [],
      ),
    ),
    libraryCollectionsProvider.overrideWith(() => _Collections(playlists)),
    libraryGenreTagsProvider.overrideWith(
      (ref) async => {
        'rock': ['rock'],
      },
    ),
    libraryGenreAlbumsLoaderProvider.overrideWithValue(
      (tags, {required includeLocal}) async => genreAlbums,
    ),
  ];

  const albumTrack = Track(
    id: 'song-1',
    name: 'Song',
    artistName: 'Example Artist',
    albumName: 'Shown',
    duration: 200,
    source: 'local',
  );

  for (final mornye in [false, true]) {
    testWidgets('Library album shows its three shelves in order, '
        '${mornye ? 'Mornye' : 'Material'}', (tester) async {
      await pump(
        tester,
        const LibraryAlbumRelatedShelves(
          albumName: 'Shown',
          artistName: 'Example Artist',
          tracks: [albumTrack],
          genres: ['Rock', 'Rock', null],
        ),
        mornye: mornye,
        overrides: library(
          artistAlbums: [_entry('Shown'), _entry('Second')],
          playlists: [
            UserPlaylistCollection(
              id: 'p1',
              name: 'Evening',
              createdAt: DateTime(2026),
              updatedAt: DateTime(2026),
              tracks: const [],
              tracksLoaded: false,
              trackKeys: {trackCollectionKey(albumTrack)},
            ),
            UserPlaylistCollection(
              id: 'p2',
              name: 'Unrelated',
              createdAt: DateTime(2026),
              updatedAt: DateTime(2026),
              tracks: const [],
              tracksLoaded: false,
              trackKeys: const {'example-provider:other'},
            ),
          ],
          genreAlbums: [
            _entry('Own'),
            _entry('Neighbour', artist: 'Other Artist'),
          ],
        ),
      );
      final moreBy = find.text(l10n.albumMoreByArtist('Example Artist'));
      final featured = find.text(l10n.albumFeaturedOn);
      final similar = find.text(l10n.albumYouMightAlsoLike);
      expect(moreBy, findsOne);
      expect(featured, findsOne);
      expect(similar, findsOne);
      expect(
        tester.getTopLeft(moreBy).dy,
        lessThan(tester.getTopLeft(featured).dy),
      );
      expect(
        tester.getTopLeft(featured).dy,
        lessThan(tester.getTopLeft(similar).dy),
      );
      expect(find.text('Second'), findsOne);
      expect(find.text('Shown'), findsNothing);
      expect(find.text('Evening'), findsOne);
      expect(find.text('Unrelated'), findsNothing);
      expect(find.text('Neighbour'), findsOne);
      expect(find.text('Own'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a Library album without related albums shows nothing', (
    tester,
  ) async {
    await pump(
      tester,
      const LibraryAlbumRelatedShelves(
        albumName: 'Shown',
        artistName: 'Example Artist',
        tracks: [albumTrack],
        genres: ['Rock'],
      ),
      overrides: library(artistAlbums: [_entry('Shown')]),
    );
    expect(find.text(l10n.albumMoreByArtist('Example Artist')), findsNothing);
    expect(find.text(l10n.albumFeaturedOn), findsNothing);
    expect(find.text(l10n.albumYouMightAlsoLike), findsNothing);
    expect(find.byType(ListView), findsNothing);
  });

  testWidgets('shelves fit large text without overflow', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pump(
      tester,
      catalog,
      overrides: [
        artistAnswer(
          () async => {
            'albums': [
              _album('album-2', 'A long album title that wraps twice', '2019'),
            ],
          },
        ),
      ],
    );
    expect(find.text('A long album title that wraps twice'), findsOne);
    expect(tester.takeException(), isNull);
  });
}
