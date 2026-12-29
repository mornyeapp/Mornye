import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/providers/album_related_provider.dart';
import 'package:mornye/providers/collection_suggestions_provider.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/track_provider.dart' show ArtistAlbum;
import 'package:mornye/routes/material_card_route.dart';
import 'package:mornye/routes/mornye_zoom_route.dart';
import 'package:mornye/screens/album_screen.dart';
import 'package:mornye/screens/library_tracks_folder_screen.dart';
import 'package:mornye/screens/local_album_screen.dart';
import 'package:mornye/screens/playlist_screen.dart';
import 'package:mornye/services/collection_suggestions.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/widgets/settled_blur.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _song = Track(
  id: 'example-song',
  isrc: 'EXAMP2600001',
  name: 'Example Song',
  artistName: 'Example Artist',
  albumName: 'Example Album',
  duration: 180,
);

class _Collections extends LibraryCollectionsNotifier {
  _Collections(this.cover);

  final String? cover;

  @override
  LibraryCollectionsState build() => LibraryCollectionsState(
    isLoaded: true,
    playlists: [
      UserPlaylistCollection(
        id: 'playlist',
        name: 'Playlist',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
        coverImagePath: cover,
        tracks: [
          CollectionTrackEntry(
            key: trackCollectionKey(_song),
            track: _song,
            addedAt: DateTime(2026),
          ),
        ],
      ),
    ],
  );

  void replaceCover(String next) => state = state.copyWith(
    playlists: [state.playlists.single.copyWith(coverImagePath: () => next)],
  );

  void reloadSongs() {
    final playlist = state.playlists.single;
    state = state.copyWith(
      playlists: [
        playlist.copyWith(tracks: [...playlist.tracks]),
      ],
    );
  }

  @override
  Future<void> ensurePlaylistLoaded(String playlistId) async {}
}

enum _Page {
  album,
  playlist,
  library;

  Widget screen({String? cover}) => switch (this) {
    album => AlbumScreen(
      albumId: 'example-album',
      albumName: 'Example Album',
      artistId: 'example-artist',
      extensionId: 'example',
      tracks: const [_song],
      coverUrl: cover,
    ),
    playlist => PlaylistScreen(
      playlistName: 'Playlist',
      tracks: const [_song],
      coverUrl: cover,
    ),
    library => LibraryTracksFolderScreen(
      mode: LibraryTracksFolderMode.playlist,
      playlistId: 'playlist',
    ),
  };
}

void main() {
  for (final page in _Page.values) {
    late int suggestions;
    late int related;
    late _Collections collections;
    Future<NavigatorState> mount(
      WidgetTester tester, {
      bool mornye = false,
      String? cover,
      bool withResults = false,
      MaterialMotionTier tier = MaterialMotionTier.flagship,
    }) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(430, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      suggestions = related = 0;
      collections = _Collections(cover);
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            libraryCollectionsProvider.overrideWith(() => collections),
            libraryBrowsePageLoaderProvider.overrideWithValue((_) async {
              related++;
              return const LibraryBrowsePage([]);
            }),
            collectionSuggestionsProvider.overrideWith((_, _) async {
              suggestions++;
              if (withResults) {
                return const CollectionSuggestions(
                  tracks: [
                    Track(
                      id: 'another-song',
                      name: 'Another Song',
                      artistName: 'Another Artist',
                      albumName: 'Other',
                      duration: 150,
                    ),
                  ],
                  related: true,
                );
              }
              return CollectionSuggestions.empty;
            }),
            catalogArtistAlbumsProvider.overrideWith((_, _) async {
              related++;
              if (withResults) {
                return const [
                  ArtistAlbum(
                    id: 'another-album',
                    name: 'Another Album',
                    releaseDate: '2026',
                    totalTracks: 3,
                    albumType: 'album',
                    artists: 'Example Artist',
                  ),
                ];
              }
              return const [];
            }),
          ],
          child: MaterialApp(
            navigatorKey: navigator,
            builder: (_, child) =>
                MaterialMotionScope(tier: tier, child: child!),
            theme: mornye
                ? MornyeTheme.build(Brightness.dark)
                : AppTheme.light(),
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(),
          ),
        ),
      );
      return navigator.currentState!;
    }

    for (final mornye in [false, true]) {
      for (final reduced in [false, true]) {
        testWidgets('a ${page.name} slide defers fresh suggestions only '
            'while moving (Mornye: $mornye, reduced: $reduced)', (
          tester,
        ) async {
          if (reduced) {
            tester.platformDispatcher.accessibilityFeaturesTestValue =
                const FakeAccessibilityFeatures(disableAnimations: true);
            addTearDown(
              tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
            );
          }
          final navigator = await mount(
            tester,
            mornye: mornye,
            tier: mornye ? MaterialMotionTier.flagship : MaterialMotionTier.low,
          );
          final route = SteadyPageRoute<void>(builder: (_) => page.screen());
          unawaited(navigator.push(route));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 16));
          if (!reduced) {
            expect(route.animation!.status, AnimationStatus.forward);
          }
          final first = tester.element(find.text(_song.name));
          final reads = (1, page == _Page.album ? 1 : 0);
          expect((suggestions, related), reduced ? reads : (0, 0));
          await tester.pumpAndSettle();
          expect((suggestions, related), reads);
          expect(tester.element(find.text(_song.name)), same(first));
        });
      }
    }

    if (page == _Page.album) {
      Future<(NavigatorState, SteadyPageRoute<void>)> slide(
        WidgetTester tester,
      ) async {
        final navigator = await mount(tester, tier: MaterialMotionTier.low);
        final route = SteadyPageRoute<void>(builder: (_) => page.screen());
        unawaited(navigator.push(route));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 16));
        expect(route.animation!.status, AnimationStatus.forward);
        expect((suggestions, related), (0, 0));
        return (navigator, route);
      }

      testWidgets('a Material page covered while it slides is whole once it '
          'is back', (tester) async {
        final (navigator, _) = await slide(tester);
        unawaited(
          navigator.push(
            SteadyPageRoute<void>(builder: (_) => const Scaffold()),
          ),
        );
        await tester.pumpAndSettle();
        navigator.pop();
        await tester.pumpAndSettle();
        expect((suggestions, related), (1, 1));
        expect(find.text(_song.name), findsOneWidget);
      });

      testWidgets('a Material page that takes a sliding page\'s place fills '
          'itself', (tester) async {
        final (navigator, _) = await slide(tester);
        unawaited(
          navigator.pushReplacement(
            SteadyPageRoute<void>(builder: (_) => page.screen()),
          ),
        );
        await tester.pumpAndSettle();
        expect((suggestions, related), (1, 1));
      });

      testWidgets('a Material page opened without animation is whole at '
          'once', (tester) async {
        final navigator = await mount(tester, tier: MaterialMotionTier.low);
        unawaited(
          navigator.push(
            PageRouteBuilder<void>(
              transitionDuration: Duration.zero,
              pageBuilder: (_, _, _) => page.screen(),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();
        expect((suggestions, related), (1, 1));
      });
    }

    for (final mornye in [false, true]) {
      PageRoute<void> open(NavigatorState navigator, WidgetBuilder builder) {
        Rect bounds() => const Rect.fromLTWH(12, 450, 160, 160);
        final route = mornye
            ? MornyeZoomPageRoute<void>(cardBounds: bounds, builder: builder)
            : MaterialCardPageRoute<void>(cardBounds: bounds, builder: builder);
        unawaited(navigator.push(route));
        return route;
      }

      if (page == _Page.album) {
        testWidgets(
          'a local album shows a matching playlist before fresh reads (Mornye: $mornye)',
          (tester) async {
            final nav = await mount(tester, mornye: mornye);
            ProviderScope.containerOf(
              nav.context,
              listen: false,
            ).read(libraryCollectionsProvider);
            Widget build(BuildContext context) => LocalAlbumScreen(
              albumName: _song.albumName,
              artistName: _song.artistName,
              tracks: [
                LocalLibraryItem(
                  id: _song.id,
                  trackName: _song.name,
                  artistName: _song.artistName,
                  albumName: _song.albumName,
                  isrc: _song.isrc,
                  filePath: 'network://library/song.flac',
                  scannedAt: DateTime(2026),
                ),
              ],
            );
            final route = open(nav, build);
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 16));
            expect(route.animation!.status, AnimationStatus.forward);
            expect((suggestions, related), (0, 0));
            final featured = find.byKey(const ValueKey('album-featured-on'));
            expect(featured, findsOneWidget);
            final shelf = tester.element(featured);
            await tester.pumpAndSettle();
            expect(tester.element(featured), same(shelf));
            expect((suggestions, related), (1, 1));
          },
        );
        testWidgets(
          'a short album shows cached rows mid-zoom (Mornye: $mornye)',
          (tester) async {
            final nav = await mount(tester, mornye: mornye, withResults: true);
            final container = ProviderScope.containerOf(
              nav.context,
              listen: false,
            );
            final songs = collectionSuggestionsProvider(
              const CollectionSuggestionsRequest(
                key: 'album:example:example-album',
                round: 0,
                tracks: [_song],
              ),
            );
            final albums = catalogArtistAlbumsProvider(
              const CatalogArtistAlbumsRequest(
                providerId: 'example',
                artistId: 'example-artist',
                albumId: 'example-album',
                albumName: 'Example Album',
              ),
            );
            final warmSongs = container.listen(songs, (_, _) {});
            final warmAlbums = container.listen(albums, (_, _) {});
            addTearDown(warmSongs.close);
            addTearDown(warmAlbums.close);
            await tester.pump();
            expect((suggestions, related), (1, 1));
            final route = open(nav, (_) => page.screen());
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 16));
            expect(route.animation!.status, AnimationStatus.forward);
            final song = tester.element(find.text('Another Song'));
            final album = tester.element(find.text('Another Album'));
            await tester.pumpAndSettle();
            expect(tester.element(find.text('Another Song')), same(song));
            expect(tester.element(find.text('Another Album')), same(album));
            expect((suggestions, related), (1, 1));
          },
        );
      }

      testWidgets('${page.name} shows songs first and reads suggestions after '
          'the card opens (Mornye: $mornye)', (tester) async {
        final navigator = await mount(tester, mornye: mornye);
        final route = open(navigator, (_) => page.screen());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 75));
        expect(route.animation!.isCompleted, isFalse);
        final first = tester.element(find.text(_song.name));
        expect((suggestions, related), (0, 0));
        await tester.pumpAndSettle();
        expect((suggestions, related), (1, page == _Page.album ? 1 : 0));
        expect(tester.element(find.text(_song.name)), same(first));
        expect(tester.takeException(), isNull);
      });
    }

    // Only a phone on its side still opens with the blurred cover.
    testWidgets(
      'Material ${page.name} keeps its blur until the cover changes',
      (tester) async {
        var cover = 'https://example.com/first.jpg';
        final navigator = await mount(tester, cover: cover);
        tester.view.physicalSize = const Size(900, 430);
        late StateSetter rebuild;
        unawaited(
          navigator.push(
            MaterialCardPageRoute<void>(
              cardBounds: () => const Rect.fromLTWH(12, 450, 160, 160),
              builder: (_) => StatefulBuilder(
                builder: (_, update) {
                  rebuild = update;
                  return page.screen(cover: cover);
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final blur = tester.renderObject<RenderSettledBlur>(
          find.byType(SettledBlur),
        );
        final image = blur.debugImage;
        expect(image, isNotNull);
        if (page == _Page.library) collections.reloadSongs();
        rebuild(() {});
        await tester.pump(const Duration(milliseconds: 16));
        expect(identical(blur.debugImage, image), isTrue);
        rebuild(() => cover = 'https://example.com/second.jpg');
        if (page == _Page.library) collections.replaceCover(cover);
        await tester.pump(const Duration(milliseconds: 16));
        expect(identical(blur.debugImage, image), isFalse);
        await tester.pumpAndSettle();
        // An idle page needs another painted frame for SettledBlur to see
        // the new picture stay still, then one to draw its snapshot.
        for (var frame = 0; frame < 2; frame++) {
          tester.binding.scheduleFrame();
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(blur.attached, isTrue);
        expect(blur.debugImage, isNotNull);
        await tester.pump(const Duration(seconds: 5));
        expect(tester.takeException(), isNull);
      },
    );
  }
}
