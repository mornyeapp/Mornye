import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/artist_picture_provider.dart';
import 'package:mornye/providers/collection_suggestions_provider.dart';
import 'package:mornye/providers/download_queue_provider.dart';
import 'package:mornye/providers/library_artist_songs_provider.dart';
import 'package:mornye/providers/library_browse_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/library_genres_provider.dart';
import 'package:mornye/providers/library_mixes_provider.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/library_mix_screen.dart';
import 'package:mornye/screens/library_tracks_folder_screen.dart';
import 'package:mornye/services/collection_suggestions.dart';
import 'package:mornye/services/library_mixes.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/collection_hero/collection_hero.dart';
import 'package:mornye/widgets/collection_hero/collection_press.dart';
import 'package:mornye/widgets/collection_hero/cover_collage.dart';

import 'support/fixed_settings.dart';

String _cover(int album) => '/covers/album-$album.png';

/// Songs of six albums, each with its own cover.
final _songs = [
  for (var i = 0; i < 12; i++)
    UnifiedLibraryItem.fromLocalLibrary(
      LocalLibraryItem(
        id: '$i',
        trackName: 'Song $i',
        artistName: 'Ana',
        albumName: 'Album ${i % 6}',
        coverPath: _cover(i % 6),
        filePath: 'network://example/$i.flac',
        scannedAt: DateTime(2026),
        duration: 200,
      ),
    ),
];

final _entries = [
  for (var i = 0; i < 12; i++)
    CollectionTrackEntry(
      key: '$i',
      track: Track(
        id: '$i',
        name: 'Song $i',
        artistName: 'Ana',
        albumName: 'Album ${i % 6}',
        coverUrl: _cover(i % 6),
        duration: 200,
      ),
      addedAt: DateTime(2026),
    ),
];

final _view = LibraryMixView(
  mix: LibraryMix(
    kind: LibraryMixKind.favorites,
    key: 'favorites',
    label: '',
    artists: const ['Ana'],
    songIds: [for (final song in _songs) song.id],
  ),
  items: _songs,
);

class _Collections extends LibraryCollectionsNotifier {
  @override
  LibraryCollectionsState build() => LibraryCollectionsState(
    isLoaded: true,
    playlists: [
      UserPlaylistCollection(
        id: 'p',
        name: 'Evening',
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
        tracks: _entries,
        trackKeys: {for (final entry in _entries) entry.key},
      ),
    ],
  );

  @override
  Future<void> ensurePlaylistLoaded(String playlistId) async {}
}

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

Widget _app(Widget home, {bool mornye = false}) => ProviderScope(
  key: UniqueKey(),
  overrides: [
    settingsProvider.overrideWith(FixedSettingsNotifier.new),
    downloadHistoryProvider.overrideWith(_History.new),
    libraryCollectionsProvider.overrideWith(_Collections.new),
    currentMediaItemProvider.overrideWithBuild(
      (_, _) => Stream<MediaItem?>.value(null),
    ),
    libraryBrowsePageLoaderProvider.overrideWithValue(
      (_) async => const LibraryBrowsePage([]),
    ),
    collectionSuggestionsProvider.overrideWith(
      (_, _) async => CollectionSuggestions.empty,
    ),
    libraryArtistPictureProvider.overrideWith((_, _) async => null),
    savedArtistPictureProvider.overrideWith((_, _) async => null),
    libraryArtistSongsProvider.overrideWith((_, _) async => _songs),
    libraryGenreSongsProvider.overrideWith((_, _) async => _songs),
    localLibraryCoverProvider.overrideWith((_, request) async => request.cover),
  ],
  child: MaterialApp(
    theme: mornye ? MornyeTheme.build(Brightness.light) : AppTheme.light(),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: home,
  ),
);

const _tile = ColoredBox(color: Colors.teal);

void main() {
  final cache = TestWidgetsFlutterBinding.ensureInitialized().imageCache;

  void start(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    cache.clear();
    cache.clearLiveImages();
  }

  final pages = <String, (Widget, Widget, int)>{
    'a mix': (
      CollectionPress.mix(_songs, child: _tile),
      LibraryMixScreen(view: _view),
      CoverCollage.most,
    ),
    'a genre': (
      CollectionPress.genre('g', child: _tile),
      const LibraryMixScreen.genre(
        genre: LibraryBrowseEntry(
          source: 'local',
          key: 'g',
          name: 'Ambient',
          artist: '',
          samplePath: '',
          trackCount: 12,
        ),
      ),
      CoverCollage.most,
    ),
    'an artist': (
      CollectionPress.artist('Ana', child: _tile),
      const LibraryMixScreen.artist(artist: 'Ana'),
      4,
    ),
    'a playlist': (
      CollectionPress.playlist('p', child: _tile),
      const LibraryTracksFolderScreen(
        mode: LibraryTracksFolderMode.playlist,
        playlistId: 'p',
      ),
      CoverCollage.most,
    ),
  };

  for (final MapEntry(key: name, value: (tile, page, most)) in pages.entries) {
    testWidgets('a rested press on $name decodes what its page shows', (
      tester,
    ) async {
      start(tester);
      await tester.pumpWidget(_app(page));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      final shown = <Object>{
        for (final image in tester.widgetList<Image>(
          find.descendant(
            of: find.byType(CollectionHero),
            matching: find.byType(Image),
          ),
        ))
          await image.image.obtainKey(ImageConfiguration.empty),
      };
      expect(shown, hasLength(most));

      await tester.pumpWidget(_app(tile));
      await tester.pump();
      cache.clear();
      cache.clearLiveImages();
      final press = await tester.startGesture(const Offset(50, 50));
      await tester.pump(const Duration(milliseconds: 20));
      expect(cache.pendingImageCount, 0);
      await tester.pump(const Duration(milliseconds: 30));
      await tester.pump();
      for (final key in shown) {
        expect(cache.statusForKey(key).tracked, isTrue, reason: '$key');
      }
      expect(cache.pendingImageCount + cache.currentSize, most);
      await press.up();
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('a slide, a cancelled touch and Mornye decode nothing', (
    tester,
  ) async {
    start(tester);
    const center = Offset(50, 50);
    const rest = Duration(milliseconds: 50);
    final tile = CollectionPress.artist('Ana', child: _tile);
    await tester.pumpWidget(_app(tile));
    final slide = await tester.startGesture(center);
    await slide.moveBy(const Offset(0, 48));
    await tester.pump(rest);
    await slide.up();
    final cancelled = await tester.startGesture(center);
    await cancelled.cancel();
    await tester.pump(rest);
    await tester.tapAt(center);
    await tester.pump(rest);
    expect(cache.pendingImageCount, 0);

    await tester.pumpWidget(_app(tile, mornye: true));
    final press = await tester.startGesture(center);
    await tester.pump(rest);
    await tester.pump();
    expect(cache.pendingImageCount, 0);
    await press.up();
  });
}
