import 'dart:io';

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/track.dart';
import 'package:mornye/models/unified_library_item.dart';
import 'package:mornye/providers/audiobook_provider.dart';
import 'package:mornye/providers/collection_track_sort_provider.dart';
import 'package:mornye/providers/download_history_provider.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/home_recommendations_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/library_mixes_provider.dart';
import 'package:mornye/providers/library_song_reads.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/providers/recent_access_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/weekly_releases_provider.dart';
import 'package:mornye/screens/home_tab.dart';
import 'package:mornye/services/history_database.dart';
import 'package:mornye/services/library_database.dart';
import 'package:mornye/services/library_mixes.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/services/weekly_releases.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/page_choices.dart';
import 'package:mornye/widgets/home_stage/home_stage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/fixed_settings.dart';

UnifiedLibraryItem _song(Directory folder, String name) =>
    UnifiedLibraryItem.fromLocalLibrary(
      LocalLibraryItem(
        id: name,
        trackName: name,
        artistName: 'Artist of $name',
        albumName: 'Album of $name',
        filePath: '${folder.path}/$name.flac',
        coverPath: '${folder.path}/$name.png',
        scannedAt: DateTime.utc(2026, 10, 1),
        duration: 180,
      ),
    );

Future<void> _open(
  WidgetTester tester,
  _Player player,
  List<UnifiedLibraryItem> songs, {
  required Size size,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  debugDesktopPlatformOverride = true;
  addTearDown(() => debugDesktopPlatformOverride = null);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        settingsProvider.overrideWith(
          () => FixedSettingsNotifier(
            const AppSettings(
              homeFeedProvider: AppSettings.homeFeedProviderOff,
            ),
          ),
        ),
        extensionProvider.overrideWith(_Extensions.new),
        exploreProvider.overrideWith(_Explore.new),
        downloadHistoryProvider.overrideWith(_History.new),
        recentAccessProvider.overrideWith(_Recent.new),
        libraryCollectionsProvider.overrideWith(() => _Collections(const [])),
        homeRecommendationsProvider.overrideWith(
          (ref) async => const <Track>[],
        ),
        homeNewReleasesProvider.overrideWith(
          (ref) => Stream.value(const <WeeklyRelease>[]),
        ),
        homeOnRepeatProvider.overrideWith((ref) async => const []),
        homeQuickSongsProvider.overrideWith((ref) async => const []),
        homeRecentlyAddedProvider.overrideWith(
          (ref) async => (items: const <UnifiedLibraryItem>[], trackCount: 0),
        ),
        libraryMixesProvider.overrideWith(
          (ref) async => [
            LibraryMixView(
              mix: LibraryMix(
                kind: LibraryMixKind.genre,
                key: 'rock',
                label: 'Rock',
                artists: const ['One', 'Two'],
                songIds: [for (final song in songs) song.id],
              ),
              items: songs,
            ),
          ],
        ),
        homeLibraryAlbumsProvider.overrideWith((ref) async => const []),
        podcastInProgressProvider.overrideWith((ref) async => const []),
        podcastLatestProvider.overrideWith((ref) async => const []),
        audiobooksInProgressProvider.overrideWith((ref) async => const []),
        playbackResumeKnownProvider.overrideWith((ref) async => true),
        playbackResumeProvider.overrideWith((ref) async => null),
        playerUiEnabledProvider.overrideWithValue(true),
        musicPlayerControllerProvider.overrideWithValue(player),
        currentMediaItemProvider.overrideWithBuild(
          (ref, notifier) => Stream<MediaItem?>.value(null),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const HomeTab(mode: HomeTabMode.browse),
      ),
    ),
  );
  for (var frame = 0; frame < 12; frame++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;

  setUp(() async {
    root = Directory.systemTemp.createTempSync('home-stage-songs-');
    SharedPreferences.setMockInitialValues({});
    PageChoices.restore(await SharedPreferences.getInstance());
  });

  tearDown(() {
    PageChoices.debugReset();
    root.deleteSync(recursive: true);
  });

  group('a mix on Home', () {
    late _Player player;
    late List<UnifiedLibraryItem> songs;

    setUp(() {
      player = _Player();
      songs = [
        for (final name in ['First', 'Second', 'Third', 'Fourth'])
          _song(root, name),
      ];
    });

    Future<void> press(WidgetTester tester, String song) async {
      await tester.runAsync(() async {
        await tester.tap(find.text(song));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('starts at the song that is pressed', (tester) async {
      for (final song in songs) {
        File(song.filePath).createSync();
      }
      await _open(tester, player, songs, size: const Size(1200, 900));
      expect(find.byType(HomeStage), findsOneWidget);
      expect(find.text('Third'), findsOneWidget);
      expect(find.text('Fourth'), findsNothing);
      await press(tester, 'Second');
      expect(player.started, ['Second of 4']);
    });

    testWidgets('leaves out a song whose file is gone', (tester) async {
      for (final song in songs.skip(1)) {
        File(song.filePath).createSync();
      }
      await _open(tester, player, songs, size: const Size(1200, 900));
      await press(tester, 'Third');
      // One that is gone itself starts the next one.
      await press(tester, 'First');
      expect(player.started, ['Third of 3', 'Second of 3']);
    });
  });

  test('Loved is named by its first songs that have a file', () async {
    sqfliteFfiInit();
    final previous = databaseFactoryOrNull;
    databaseFactory = databaseFactoryFfi;
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(paths, (_) async => root.path);
    final loved = [
      for (var i = 0; i < 40; i++)
        CollectionTrackEntry(
          key: 'song$i',
          track: Track(
            id: 'song$i',
            name: 'Song $i',
            artistName: 'Artist',
            albumName: 'Album',
            duration: 180,
            isrc: 'USABC26${'$i'.padLeft(5, '0')}',
          ),
          addedAt: DateTime.utc(2026, 11, 40 - i),
        ),
    ];
    // Only these are on the device, some of them far down the list.
    await HistoryDatabase.instance.upsertBatch([
      for (final i in [4, 9, 30, 35])
        {
          'id': 'song$i',
          'trackName': 'Song $i',
          'artistName': 'Artist',
          'albumName': 'Album',
          'isrc': loved[i].track.isrc,
          'filePath': (File('${root.path}/$i.flac')..createSync()).path,
          'service': 'example-provider',
          'downloadedAt': DateTime.utc(2026, 11, 1).toIso8601String(),
        },
    ]);
    final container = ProviderContainer(
      overrides: [
        settingsProvider.overrideWith(
          () => FixedSettingsNotifier(const AppSettings()),
        ),
        downloadHistoryProvider.overrideWith(_History.new),
        libraryCollectionsProvider.overrideWith(() => _Collections(loved)),
        collectionTrackSortsProvider.overrideWithBuild(
          (ref, notifier) => const {},
        ),
      ],
    );
    final reading = container.listen(lovedOpeningProvider, (_, _) {});
    addTearDown(() async {
      reading.close();
      container.dispose();
      await LibraryDatabase.instance.close();
      await HistoryDatabase.instance.close();
      messenger.setMockMethodCallHandler(paths, null);
      databaseFactory = previous;
    });
    final songs = await container.read(lovedOpeningProvider.future);
    expect(
      [for (final song in songs) song.name],
      ['Song 4', 'Song 9', 'Song 30'],
    );
  });
}

class _Player implements MusicPlayerController {
  final started = <String>[];

  @override
  Future<void> setShuffle(bool enabled) async {}

  @override
  Future<void> playMix(
    LibraryMixKind kind,
    List<PlayableMedia> items, {
    int initialIndex = 0,
  }) async => started.add('${items[initialIndex].title} of ${items.length}');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Extensions extends ExtensionNotifier {
  @override
  ExtensionState build() => const ExtensionState();
}

class _Explore extends ExploreNotifier {
  @override
  ExploreState build() => const ExploreState();

  @override
  Future<void> fetchHomeFeed({bool forceRefresh = false}) async {}
}

class _History extends DownloadHistoryNotifier {
  @override
  DownloadHistoryState build() => DownloadHistoryState();
}

class _Recent extends RecentAccessNotifier {
  @override
  RecentAccessState build() => const RecentAccessState(isLoaded: true);
}

class _Collections extends LibraryCollectionsNotifier {
  _Collections(this.loved);

  final List<CollectionTrackEntry> loved;

  @override
  LibraryCollectionsState build() =>
      LibraryCollectionsState(isLoaded: true, loved: loved);
}
